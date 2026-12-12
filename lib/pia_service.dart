// pia_service.dart - WireGuard provisioning engine. Native HttpClient, concurrent probing.
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:x25519/x25519.dart' as x25519;

import 'default_connection.dart';
import 'server_list_signature.dart';
import 'plain_error.dart';

class WgServer {
  final String ip, cn;
  const WgServer({required this.ip, required this.cn});
}

class Region {
  final String id;
  final List<WgServer> wgServers;
  const Region({required this.id, required this.wgServers});
}

class ProbeResult {
  final WgServer server;
  final Duration? latency;
  const ProbeResult({required this.server, this.latency});
  bool get failed => latency == null;
}

class RegResponse {
  final String status, serverKey, peerIP;
  final int serverPort;
  const RegResponse({
    required this.status,
    required this.serverKey,
    required this.peerIP,
    required this.serverPort,
  });

  factory RegResponse.fromJson(Map<String, dynamic> json) => RegResponse(
        status: json['status'] ?? '',
        serverKey: json['server_key'] ?? '',
        peerIP: json['peer_ip'] ?? '',
        serverPort: json['server_port'] ?? 0,
      );
}

/// What the app says when PIA turns down a username and password (ID-120).
///
/// PIA answers 401 or 403 for a wrong account, and its body is a JSON blob nobody should have to
/// read: the watchdog's own alert for this was `exit 0, HTTP 403, body 66B: {`. The cause is
/// nearly always that something other than the PIA account went into the field - the router login,
/// or the email address the PIA account was bought with.
const String kPiaCredentialsRejected =
    'PIA rejected this username and password. The PIA username is the one PIA issued for the VPN '
    '(it is not your email address, and not your router login).';

/// True for a token request PIA REFUSED, as opposed to one that never arrived. Only a refusal says
/// anything about the credentials: a phone with no internet proves nothing about them.
/// How long PIA's login gets to answer. It answers in about a second; during PIA's outage of
/// 2026-09-28 it answered HTTP 504 after 61 s, Cloudflare's own limit, and every login in the app
/// sat silent for that minute (ID-245).
const Duration kPiaTokenTimeout = Duration(seconds: 20);

/// What to show when PIA's login service is down, rather than the login being wrong (ID-245).
/// "Auth error: HTTP 504 - error code: 504" read as the app failing.
String piaLoginUnavailable(String what) =>
    "PIA's login service isn't answering ($what). This is at PIA's end, not the app or your router; "
    'try again later.';

/// What the app says when the server list fails PIA's signature check and there is no earlier list
/// that passed to fall back on (ID-325).
const String kServerListRefused =
    "PIA's server list failed its signature check, so it isn't used: it might have been tampered with. "
    "There's no earlier list on this phone that passed to fall back on. Try again later.";

/// A date as the server list messages give it, 2026-10-14, on the phone's own clock.
String listDay(DateTime d) => d.toLocal().toIso8601String().substring(0, 10);

/// What the screen says when the list in use is the last one that passed, not today's (ID-325).
String serverListFallbackNotice(DateTime verifiedOn) =>
    "PIA's server list failed its signature check, so it isn't used: a list that fails PIA's check might "
    'have been tampered with.\n\nThe regions and servers offered are from the last list that passed, verified '
    'on ${listDay(verifiedOn)}. PIA servers added or moved since then are not seen until a new list passes.';

bool isPiaAuthRejection(Object error) {
  final text = error.toString();
  return text.contains('HTTP 401') || text.contains('HTTP 403');
}

class PiaService {
  // ─── PIA negotiation endpoints (mirrored from router_watchdog.dart) ─────────────────
  static const _serverListUrl = 'https://serverlist.piaservers.net/vpninfo/servers/v6';
  static const _tokenUrl = 'https://www.privateinternetaccess.com/gtoken/generateToken';
  static const _caCertUrl = 'https://raw.githubusercontent.com/pia-foss/manual-connections/master/ca.rsa.4096.crt';

  // PIA WireGuard servers listen on 1337; probeLatency measures TCP connect time to it.
  static const int defaultProbePort = 1337;

  // Injectable purely as a test seam. Faking a "responding" server means binding the probe port
  // on loopback, and `flutter test` runs test files in parallel workers — with a hard-coded port
  // the files collide (errno 10048 / EADDRINUSE). Tests bind port 0 and pass the ephemeral port
  // back in, so no two workers ever contend.
  final int probePort;

  /// How long [getToken] waits for PIA's answer. Injectable so a test need not wait 20 seconds.
  final Duration tokenTimeout;

  /// The port addKey is sent to: PIA's 1337. A test seam, as [probePort] is.
  final int registerPort;

  /// Where PIA's CA certificate comes from. A test seam: a test serves its own CA.
  final Future<String> Function()? caCertLoader;

  /// Where the last server list that passed PIA's signature check is kept (ID-325). A test seam.
  final ServerListStore serverListStore;

  /// When the list [fetchRegions] last returned is NOT today's download but the last one that passed
  /// PIA's signature check, the date that one was saved; null when the download passed. Set by every
  /// [fetchRegions], for the screen to say so (ID-325).
  DateTime? fallbackListDate;

  /// The router's default connection, for saying whose end a request with no answer failed at (ID-844); null when
  /// there is no router session to ask. defaultConnectionOf gives the screens theirs.
  final Future<DefaultTunnel?> Function()? defaultConnection;

  /// This device's name lookup. A test seam.
  final Future<List<InternetAddress>> Function(String host)? hostLookup;

  PiaService({
    this.probePort = defaultProbePort,
    this.tokenTimeout = kPiaTokenTimeout,
    this.registerPort = defaultProbePort,
    this.caCertLoader,
    ServerListStore? serverListStore,
    this.defaultConnection,
    this.hostLookup,
  }) : serverListStore = serverListStore ?? ServerListStore();

  /// What to say when [what] (PIA's login, its server list) gave no answer (ID-844). Blaming PIA was right during a spate
  /// of PIA's login being down (ID-245), and wrong on 2026-12-12, when the router's default connection was up and not
  /// answering and the request never reached PIA. So, from evidence: the default connection first, then this device's
  /// own lookup of [host]; only when both are fine is the fault at PIA's end.
  Future<String> whyNoAnswer({required String what, required String host, required String detail}) async {
    final dflt = await defaultConnection?.call();
    if (dflt?.problem != null) {
      return "Couldn't reach $what ($detail): ${dflt!.problem}, which leaves every device not pinned to another tunnel "
          'with no internet. This is not at PIA\'s end; try again once it answers.';
    }
    try {
      await (hostLookup ?? InternetAddress.lookup)(host).timeout(const Duration(seconds: 5));
    } catch (_) {
      return "Couldn't reach $what ($detail): this device couldn't look up $host, as DNS didn't answer. This device may "
          'have no internet connection right now; try again once it has.';
    }
    return "${what[0].toUpperCase()}${what.substring(1)} isn't answering ($detail). This is at PIA's end, not the app or "
        'your router; try again later.';
  }

  final HttpClient _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  // Helper for native GET request strings
  Future<String> _httpGet(String url) async {
    final request = await _client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }
    return response.transform(utf8.decoder).join();
  }

  // The bytes as sent: the signature is over bytes, and a decode and re-encode needn't give them back.
  Future<Uint8List> _httpGetBytes(String url) async {
    final request = await _client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }
    final b = BytesBuilder(copy: false);
    await response.forEach(b.add);
    return b.takeBytes();
  }

  // Fetch and map the system regions list. Only a list that carries PIA's signature is used; one
  // that fails gives way to the last list that passed, and [fallbackListDate] says so (ID-325).
  Future<List<Region>> fetchRegions({void Function(String)? onProgress}) async {
    onProgress?.call('Fetching PIA server list...');
    fallbackListDate = null;
    try {
      final body = await _httpGetBytes(_serverListUrl);
      var json = verifiedServerListJson(body);
      if (json != null) {
        onProgress?.call("Server list verified: it carries PIA's signature.");
        await serverListStore.write(body);
      } else {
        onProgress?.call("The server list failed PIA's signature check, so it isn't used: it might have been tampered with.");
        final saved = await serverListStore.read();
        json = saved == null ? null : verifiedServerListJson(saved.body);
        if (json == null) throw Exception(kServerListRefused);
        fallbackListDate = saved!.savedAt;
        onProgress?.call('Using the last server list that passed, verified on ${listDay(saved.savedAt)}.');
      }

      final decoded = jsonDecode(utf8.decode(json)) as Map<String, dynamic>;
      final rawRegions = decoded['regions'] as List? ?? [];

      final regions = rawRegions
          .map((r) {
            final servers = r['servers'] as Map<String, dynamic>? ?? {};
            return Region(
              id: r['id'] ?? '',
              wgServers: (servers['wg'] as List? ?? []).map((s) => WgServer(ip: s['ip'] ?? '', cn: s['cn'] ?? '')).toList(),
            );
          })
          .where((r) => r.wgServers.isNotEmpty)
          .toList();

      return regions..sort((a, b) => a.id.compareTo(b.id));
    } catch (e) {
      // No answer is said with whose end it is at (ID-844); anything else, in plain words.
      if (isNetworkFailure(e)) {
        throw Exception(await whyNoAnswer(what: "PIA's server list", host: Uri.parse(_serverListUrl).host, detail: plainError(e)));
      }
      throw Exception('Server list error: ${plainError(e)}');
    }
  }

  // Measures TCP latency concurrently to maximize execution speed
  Future<List<ProbeResult>> probeLatency(List<WgServer> servers,
      {required String regionId, void Function(String)? onProgress}) async {
    onProgress?.call('Probing $regionId latency...');

    final tasks = servers.map((server) async {
      try {
        final start = DateTime.now();
        final socket = await Socket.connect(server.ip, probePort, timeout: const Duration(seconds: 2));
        final latency = DateTime.now().difference(start);
        await socket.close();
        onProgress?.call(' ${server.ip} responded in ${latency.inMilliseconds}ms');
        return ProbeResult(server: server, latency: latency);
      } catch (e) {
        onProgress?.call('  ${server.ip} failed: $e');
        return ProbeResult(server: server);
      }
    });

    final results = await Future.wait(tasks);
    return results
      ..sort((a, b) {
        if (a.failed) {
          return 1;
        }
        if (b.failed) {
          return -1;
        }
        return a.latency!.compareTo(b.latency!);
      });
  }

  // Request operational token via HTTP Basic Auth
  Future<String> getToken(String username, String password, {void Function(String)? onProgress}) async {
    onProgress?.call('Authenticating with PIA...');
    try {
      final request = await _client.postUrl(Uri.parse(_tokenUrl));
      final credentials = base64Encode(utf8.encode('$username:$password'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Basic $credentials');
      // The connection timeout covers connecting only. The wait for an answer had no limit, so a
      // PIA that accepted the connection and never answered held every login for a minute (ID-245).
      final (status, body) = await () async {
        final response = await request.close();
        return (response.statusCode, await response.transform(utf8.decoder).join());
      }()
          .timeout(tokenTimeout, onTimeout: () => throw _PiaUnavailable('no answer in ${tokenTimeout.inSeconds} s', answered: false));
      // A server error is PIA's service failing, not the login: say so, and keep what it sent in
      // the log for anyone who wants it.
      if (status >= 500) {
        onProgress?.call('PIA login answered HTTP $status: ${body.trim()}');
        throw _PiaUnavailable('HTTP $status');
      }
      // A refused login says so in plain words, on every screen that asks: STANDALONE and MANAGE's
      // CREATE showed "Auth error: HTTP 403 - authentication failed." (ID-253). The code stays in
      // brackets, which is what isPiaAuthRejection recognises.
      if (status == 401 || status == 403) throw _PiaRejected(status);
      // Handle other non-200 status codes with the response body included
      if (status != 200) {
        String detailedError = body;
        try {
          // Attempt to extract cleaner text if the server responds with a JSON message
          final parsedJson = jsonDecode(body);
          if (parsedJson is Map && parsedJson.containsKey('message')) {
            detailedError = parsedJson['message'];
          } else if (parsedJson is Map && parsedJson.containsKey('error')) {
            detailedError = parsedJson['error'];
          }
        } catch (_) {
          // If body is not JSON (plain text or HTML), keep it as-is
        }
        throw Exception('HTTP $status - $detailedError');
      }

      final token = (jsonDecode(body) as Map<String, dynamic>)['token'] as String? ?? '';
      if (token.isEmpty) {
        throw Exception('Empty token received');
      }

      onProgress?.call('Authentication successful.');
      return token;
    } catch (e) {
      throw await _tokenFailure(e);
    }
  }

  /// What a failed login says. PIA answering with a server error is its end, said so; no answer at all, or no
  /// connection, is found out from evidence (ID-844); a refusal names the account.
  Future<String> _tokenFailure(Object e) async {
    const what = "PIA's login service";
    final host = Uri.parse(_tokenUrl).host;
    if (e is _PiaUnavailable) {
      return e.answered ? piaLoginUnavailable(e.what) : whyNoAnswer(what: what, host: host, detail: e.what);
    }
    if (e is _PiaRejected) return '$kPiaCredentialsRejected (HTTP ${e.status})';
    if (isNetworkFailure(e)) return whyNoAnswer(what: what, host: host, detail: plainError(e));
    return 'Auth error: ${plainError(e)}';
  }

  // Generates WireGuard keypair using secure random bytes and scalar clamping
  (String, String) generateWgKeypair() {
    final priv = Uint8List.fromList(List.generate(32, (_) => Random.secure().nextInt(256)));
    priv[0] &= 248;
    priv[31] &= 127;
    priv[31] |= 64;
    return (base64Encode(priv), base64Encode(x25519.X25519(priv, x25519.basePoint)));
  }

  /// Registers the WireGuard public key with [server], trusting only PIA's own CA (ID-309).
  ///
  /// The server is reached by address, but its certificate is checked against PIA's CA for its
  /// NAME ([WgServer.cn]): the connection factory opens TCP to the address and runs TLS for the name,
  /// so an address that is not the named server, or a certificate PIA's CA did not sign, is refused.
  /// Until build 478 a `badCertificateCallback` did this job, and Dart calls that callback for ANY
  /// certificate that fails - an untrusted chain included - so a self-signed certificate that merely
  /// named the server was accepted (claims audit #3). There is no callback now, and no fallback.
  Future<RegResponse> registerKey(WgServer server, String token, String publicKeyB64, {void Function(String)? onProgress}) async {
    final caCertPem = await (caCertLoader ?? () => _httpGet(_caCertUrl))();
    onProgress?.call('Registering key with ${server.ip}...');

    final secCtx = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(utf8.encode(caCertPem));
    final localClient = HttpClient(context: secCtx)
      ..connectionTimeout = const Duration(seconds: 10)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (uri, proxyHost, proxyPort) async {
        final tcp = await Socket.startConnect(server.ip, registerPort);
        return ConnectionTask.fromSocket(
          tcp.socket.then((s) => SecureSocket.secure(s, host: server.cn, context: secCtx)),
          tcp.cancel,
        );
      };

    try {
      // The name, not the address, so the Host header and the certificate check agree; the factory
      // above decides where the connection actually goes.
      final uri = Uri.parse(
        'https://${server.cn}:$registerPort/addKey?pt=${Uri.encodeQueryComponent(token)}&pubkey=${Uri.encodeQueryComponent(publicKeyB64)}',
      );
      final request = await localClient.getUrl(uri);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}\n$body');
      }

      final reg = RegResponse.fromJson(jsonDecode(body));
      if (reg.status != 'OK') {
        throw Exception('Status: "${reg.status}"');
      }

      onProgress?.call('Key registered. Peer IP: ${reg.peerIP}');
      return reg;
    } finally {
      localClient.close(force: true);
    }
  }

  // Compiles parameters into a unified system WireGuard string payload
  String buildConfig({
    required String privateKey,
    required String peerIP,
    required String dns,
    required String serverKey,
    required String serverIP,
    required int serverPort,
  }) {
    final cleanIP = peerIP.split('/').first;
    return '[Interface]\nPrivateKey = $privateKey\nAddress = $cleanIP/32\nDNS = $dns\nMTU = 1420\n\n'
        '[Peer]\nPublicKey = $serverKey\nEndpoint = $serverIP:$serverPort\nPersistentKeepalive = 25\nAllowedIPs = 0.0.0.0/0\n';
  }

  // Main system engine pipeline flow orchestrator
  Future<String> generateConfig({
    required String region,
    required String username,
    required String password,
    required String dns,
    Region? selected,
    void Function(String)? onProgress,
  }) async {
    // Resolving the region a SECOND time is what produced "Region not found" on a region the picker
    // had just offered: the picker's list and this one are two snapshots of a live endpoint, taken
    // seconds apart, and fetchRegions drops any region that momentarily has no WireGuard servers.
    // When the caller already holds the record the user chose, use it rather than asking again.
    // [selected] is ignored if it does not match [region] - the region field is free text, so a
    // typed id must still be resolved against a fetch.
    final Region resolved;
    if (selected != null && selected.id == region) {
      resolved = selected;
    } else {
      final regions = await fetchRegions(onProgress: onProgress);
      resolved = regions.firstWhere((r) => r.id == region, orElse: () {
        throw Exception('Region "$region" not found.');
      });
    }
    if (resolved.wgServers.isEmpty) {
      throw Exception('No WG servers in region.');
    }

    final probeResults = await probeLatency(resolved.wgServers, regionId: region, onProgress: onProgress);
    final responding = probeResults.where((r) => !r.failed).toList();
    if (responding.isEmpty) {
      throw Exception('All latency probes failed.');
    }

    final bestServer = responding.first.server;
    final bestLatency = responding.first.latency?.inMilliseconds ?? 0;
    onProgress?.call('Selected ${bestServer.ip} ${bestServer.cn.toLowerCase()} ${bestLatency}ms');

    final token = await getToken(username, password, onProgress: onProgress);

    onProgress?.call('Generating WireGuard keypair...');
    final (privateKey, publicKey) = generateWgKeypair();
    final reg = await registerKey(bestServer, token, publicKey, onProgress: onProgress);

    return buildConfig(
      privateKey: privateKey,
      peerIP: reg.peerIP,
      dns: dns.isEmpty ? '9.9.9.9, 149.112.112.112' : dns,
      serverKey: reg.serverKey,
      serverIP: bestServer.ip,
      serverPort: reg.serverPort,
    );
  }
}

/// PIA refusing the login: the wrong username or password (ID-253).
class _PiaRejected implements Exception {
  const _PiaRejected(this.status);
  final int status;
}

/// PIA's login service failing, as opposed to refusing the login (ID-245).
class _PiaUnavailable implements Exception {
  const _PiaUnavailable(this.what, {this.answered = true});
  final String what;

  /// PIA answered (a server error), rather than giving no answer at all.
  final bool answered;
}
