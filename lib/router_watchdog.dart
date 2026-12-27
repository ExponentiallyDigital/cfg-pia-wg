// router_watchdog.dart - Self-healing VPN watchdog deployment & control for ASUS Merlin routers.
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

export 'watchdog_email_html.dart';
export 'watchdog_email_layout.dart';
import 'app_language.dart' show knownLanguage, languageWords;
import 'input_checks.dart';
import 'l10n.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dartssh2/dartssh2.dart';

import 'dns_wording.dart' show DnsWording;
import 'fail_closed_guard.dart';
import 'merlin_guard.dart';
import 'router_command.dart';
import 'router_ops.dart';
import 'router_service_queue.dart';
import 'firmware.dart';
import 'router_slot_service.dart'
    show
        RouterSlotService,
        kDefaultStockMaxActiveSlots,
        fetchSlotLabel,
        kUpInterfacesCommand,
        parseVpncClientlist,
        slotDescFor,
        slotKeysFor,
        slotLabel;
import 's50_template.dart';
import 'router_script_integrity.dart';
import 'watchdog_email_html.dart';
import 'watchdog_email_layout.dart';
import 'watchdog_email_words.dart';
import 'script_fingerprint.dart' show kFingerprintPlaceholder, scriptFingerprint;
import 'pia_ca.dart' show kPiaCaPem, kPiaCaSha256;
import 'server_list_signature.dart' show kPiaServerListKeyPem;
import 'watchdog_email.dart';
import 'plain_error.dart';

// ─── PIA negotiation endpoints (mirrored from pia_service.dart) ─────────────────
// Kept in one place so the Bash re-negotiation and the Dart app stay in sync.
const String kPiaServerListUrl = 'https://serverlist.piaservers.net/vpninfo/servers/v6';
const String kPiaTokenUrl = 'https://www.privateinternetaccess.com/gtoken/generateToken';

/// Where the router caches the PIA CA. Under the app's own directory so a stale copy can be
/// deleted from the ABOUT screen without touching anything else in /jffs.
const String kPiaCaCertPath = '$kRouterAppDir/pia_ca.rsa.4096.crt';

const String kPiaCaCertUrl = 'https://raw.githubusercontent.com/pia-foss/manual-connections/master/ca.rsa.4096.crt';

/// The last PIA server list that passed PIA's signature check on this router, as it was downloaded,
/// and the date it passed (ID-325). Shared by every slot's watchdog. A list that fails the check is
/// refused and this one is used instead, and checked again first. SETTINGS -> REMOVE CACHED PIA
/// SERVERS deletes both.
const String kPiaServerListPath = '$kRouterAppDir/pia_servers_verified.txt';
const String kPiaServerListDatePath = '$kRouterAppDir/pia_servers_verified.date';

// Syslog tag used by every router-side log line (Bash scripts + Dart deploy/delete).
const String kWatchdogLogTag = 'cfg-pia-wg';

/// The most a single `logger` call should carry. BusyBox syslogd truncates a long message - the
/// SMTP probe output was cut mid-word in the router log - and the limit is not worth discovering
/// per-firmware, so keep each line comfortably short and let [splitForSyslog] number the parts.
const int kSyslogChunkChars = 200;

/// Splits [message] into pieces small enough for syslog to keep whole.
///
/// One piece comes back unchanged; several come back prefixed `(n/total)` so the router log can be
/// reassembled by eye. Breaks at the last `|` or space near the limit: `|` is what the diagnostics
/// use to join the lines of a command's output, so parts land on line boundaries where they can.
List<String> splitForSyslog(String message, {int max = kSyslogChunkChars}) {
  if (message.length <= max) return [message];
  final pieces = <String>[];
  var rest = message;
  while (rest.isNotEmpty) {
    if (rest.length <= max) {
      pieces.add(rest);
      break;
    }
    // Prefer a line boundary, then a word boundary.
    var cut = rest.lastIndexOf('|', max);
    if (cut > 0) cut += 1; // keep the separator with the part it ends
    if (cut < max - (max ~/ 4)) cut = rest.lastIndexOf(' ', max);
    // Neither near the limit: a solid run (a URL, base64), so cut it square.
    if (cut < max - (max ~/ 4)) cut = max;
    pieces.add(rest.substring(0, cut).trimRight());
    rest = rest.substring(cut).trimLeft();
  }
  final total = pieces.length;
  return [for (var i = 0; i < total; i++) '(${i + 1}/$total) ${pieces[i]}'];
}

/// The `logger` invocation(s) for [message], joined so a split message still costs one SSH call.
String buildLoggerCommand(String message) =>
    splitForSyslog(message).map((p) => 'logger -t $kWatchdogLogTag ${shellSingleQuote(p)}').join('; ');

// ─── Validation helpers (pure) ──────────────────────────────────────────────────

// Validates a dotted-quad IPv4 address (0-255 per octet).
bool isValidIpv4(String ip) {
  final m = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(ip.trim());
  if (m == null) return false;
  for (var i = 1; i <= 4; i++) {
    if (int.parse(m.group(i)!) > 255) return false;
  }
  return true;
}

// Loose RFC-5322 email check for UI validation.
// The local part without `$`, backtick, quote, backslash or space, and a real hostname after the @:
// the address is handed to the mail command, and no address in use needs those (ID-237).
bool isValidEmail(String email) {
  // Not one that starts like an option: the address is an argument of the mailer's.
  final m = RegExp(r"^(?!-)([A-Za-z0-9.!#%&'*+/=?^_{|}~-]+)@([^@]+)$").firstMatch(email.trim());
  return m != null && isHostname(m.group(2)!) && m.group(2)!.contains('.');
}

// Parses the router status file timestamp ("YYYY-MM-DD HH:MM:SS") to a DateTime.
DateTime? parseLastPing(String raw) {
  var t = raw.trim();
  if (t.isEmpty) return null;
  // The status file leads with an epoch so the script can compute an outage duration; the
  // human-readable stamp follows it. Older files hold the stamp alone, so the prefix is optional.
  final epoch = RegExp(r'^\d{9,}\s+').firstMatch(t);
  if (epoch != null) t = t.substring(epoch.end);
  return DateTime.tryParse(t);
}

// POSIX single-quote shell escaping: wraps in '...' and escapes embedded quotes.
String shellSingleQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

// ─── Models ─────────────────────────────────────────────────────────────────────

class WatchdogConfig {
  final int slotIndex; // WireGuard slot (1-5)
  final int cronIntervalMinutes; // how often the check runs
  final String primaryIp, secondaryIp; // ping targets (both required)
  final String piaUsername, piaPassword; // stored in GLOBAL nvram, reused from main-screen login
  final bool emailAlertsEnabled;
  final String emailFrom, emailTo, emailSubject;

  /// The language of this watchdog's emails, a code from [kAppLanguages] (ID-1051). Empty only for a watchdog not yet set up, where the
  /// form starts on the phone's language; everything else reads empty as English.
  final String emailLanguage;
  final String smtpServer; // host:port
  final String smtpUsername, smtpPassword;

  /// Where the watchdog's OWN name lookups go, encrypted (ID-076). The URL always carries a
  /// hostname and [dohIp] is the address `--resolve` pins it to; empty means lookups stay in the
  /// clear, which is what every watchdog deployed before build 454 does.
  final String dohUrl, dohIp;

  /// The slot's own DNS servers (`wgcN_dns`), asked for on the watchdog form since ID-126.
  ///
  /// Not a watchdog setting at all - it belongs to the slot - but the watchdog form is the only
  /// place that builds a slot without going through MANAGE CREATE, and without it that slot gets
  /// none. Empty means "leave whatever is there alone", so an existing slot's choice survives a
  /// watchdog edit.
  final String slotDns;

  const WatchdogConfig({
    required this.slotIndex,
    this.cronIntervalMinutes = 5,
    required this.primaryIp,
    required this.secondaryIp,
    this.piaUsername = '',
    this.piaPassword = '',
    this.emailAlertsEnabled = false,
    this.emailFrom = '',
    this.emailTo = '',
    this.emailSubject = '',
    this.emailLanguage = '',
    this.smtpServer = '',
    this.smtpUsername = '',
    this.smtpPassword = '',
    this.slotDns = '',
    this.dohUrl = '',
    this.dohIp = '',
    this.storeBought = false,
  });

  /// Whether this copy of the app was bought from a store, written to the router with the rest and read by the script, whose
  /// alert email then ends with the review ask (true) or the donation ask (false) (ID-888).
  final bool storeBought;

  // Human-readable validation errors; an empty list means the config is valid. In the form's order:
  // the checks, the PIA login, then the email settings.
  List<String> validate() => [..._checkErrors(), ..._loginErrors(), if (emailAlertsEnabled) ..._emailErrors()];

  /// The interval, the two ping targets, the slot's DNS and the encrypted lookup.
  List<String> _checkErrors() {
    final errors = <String>[];
    // Above 59, `*/N` in the cron line no longer means every N minutes (ID-237).
    if (cronIntervalMinutes < 1 || cronIntervalMinutes > 59) {
      errors.add(currentL10n.vInterval);
    }
    for (final (name, value) in [(currentL10n.vPrimary, primaryIp), (currentL10n.vSecondary, secondaryIp)]) {
      if (value.trim().isEmpty) {
        errors.add(currentL10n.vPingRequired(name));
      } else if (!isValidIpv4(value)) {
        errors.add(currentL10n.vPingInvalid(name));
      }
    }
    // The slot's DNS, when the form has one: a mistyped address makes the watchdog rebuild a healthy
    // tunnel on every check, because nothing ever answers it (ID-237).
    if (slotDns.trim().isNotEmpty) {
      if (checkIpv4List(slotDns, field: currentL10n.fieldDnsServers) case final e?) errors.add(e);
    }
    // Both or neither, each the right shape: swapped, the script built no encrypted lookup and said
    // nothing (ID-221, 2026-09-27).
    errors.addAll(checkDohPair(dohUrl, dohIp));
    return errors;
  }

  /// The PIA login, and no line break in any field that ends up in an email header or the log (ID-237).
  List<String> _loginErrors() => [
        if (piaUsername.trim().isEmpty) currentL10n.standaloneUsernameRequired,
        if (piaPassword.isEmpty) currentL10n.standalonePasswordRequired,
        ..._controlErrors([(currentL10n.fieldPiaUsername, piaUsername), (currentL10n.fieldPiaPassword, piaPassword)]),
        ..._emailControlErrors(),
      ];

  List<String> _emailControlErrors() => _controlErrors([
        (currentL10n.vEmailSubjectName, emailSubject),
        (currentL10n.emailSmtpUser, smtpUsername),
        (currentL10n.emailSmtpPass, smtpPassword),
      ]);

  static List<String> _controlErrors(List<(String, String)> fields) => [
        for (final (name, value) in fields)
          if (hasControlCharacter(value)) currentL10n.vControlChar(name),
      ];

  /// The problems TEST EMAIL has to clear: those of the email fields alone.
  List<String> emailProblems() => [..._emailControlErrors(), ..._emailErrors()];

  /// What email alerts need, when they are on.
  List<String> _emailErrors() {
    final errors = <String>[];
    for (final (name, value) in [(currentL10n.emailFrom, emailFrom), (currentL10n.emailTo, emailTo)]) {
      if (value.trim().isEmpty) {
        errors.add(currentL10n.vEmailRequired(name));
      } else if (!isValidEmail(value)) {
        errors.add(currentL10n.vEmailInvalid(name));
      }
    }
    if (emailSubject.trim().isEmpty) {
      errors.add(currentL10n.vSubjectRequired);
    }
    if (smtpServer.trim().isEmpty) {
      errors.add(currentL10n.vSmtpServerRequired);
    } else if (checkHostPort(smtpServer, field: currentL10n.vSmtpServerName) case final e?) {
      // The port has to be real: the test email fell back to 465, the script used the text as typed,
      // so a test could pass while every real alert failed (ID-237).
      errors.add(e);
    }
    if (smtpUsername.trim().isEmpty) {
      errors.add(currentL10n.vSmtpUserRequired);
    }
    if (smtpPassword.isEmpty) {
      errors.add(currentL10n.vSmtpPassRequired);
    }
    return errors;
  }

  // Per-slot watchdog nvram keys (wgcN_wd_*). PIA creds are global and written separately.
  Map<String, String> toNvram() => {
        'wgc${slotIndex}_wd_check_interval': '$cronIntervalMinutes',
        'wgc${slotIndex}_wd_primary_ip': primaryIp.trim(),
        'wgc${slotIndex}_wd_secondary_ip': secondaryIp.trim(),
        'wgc${slotIndex}_wd_email_enabled': emailAlertsEnabled ? '1' : '0',
        'wgc${slotIndex}_wd_email_from': emailFrom.trim(),
        'wgc${slotIndex}_wd_email_to': emailTo.trim(),
        'wgc${slotIndex}_wd_email_subject': emailSubject.trim(),
        'wgc${slotIndex}_wd_email_lang': knownLanguage(emailLanguage),
        'wgc${slotIndex}_wd_smtp_server': smtpServer.trim(),
        'wgc${slotIndex}_wd_smtp_user': smtpUsername.trim(),
        'wgc${slotIndex}_wd_smtp_pass': smtpPassword,
        // ID-076. Written even when empty, so clearing the resolver on the form clears it on the
        // router rather than leaving the old one in place.
        'wgc${slotIndex}_wd_doh_url': dohUrl.trim(),
        'wgc${slotIndex}_wd_doh_ip': normaliseAddressList(dohIp),
        'wgc${slotIndex}_wd_store_bought': storeBought ? '1' : '0',
      };

  static String _savedEmailLanguage(String saved, {required bool deployed}) {
    if (saved.isEmpty && !deployed) return '';
    return knownLanguage(saved);
  }

  // Rebuilds a config from a map of nvram values (per-slot wgcN_wd_* + global PIA keys).
  static WatchdogConfig fromNvram(int slot, Map<String, String> nv) {
    String g(String k) => nv['wgc${slot}_wd_$k'] ?? '';
    final interval = int.tryParse(g('check_interval'));
    return WatchdogConfig(
      slotIndex: slot,
      cronIntervalMinutes: (interval == null || interval <= 0) ? 5 : interval,
      primaryIp: g('primary_ip'),
      secondaryIp: g('secondary_ip'),
      piaUsername: nv['cfg_pia_wg_user'] ?? '',
      piaPassword: nv['cfg_pia_wg_password'] ?? '',
      emailAlertsEnabled: g('email_enabled') == '1',
      emailFrom: g('email_from'),
      emailTo: g('email_to'),
      emailSubject: g('email_subject'),
      // A watchdog set up before this was saved sends English; a slot with no watchdog has no language yet.
      emailLanguage: _savedEmailLanguage(g('email_lang'), deployed: interval != null),
      smtpServer: g('smtp_server'),
      smtpUsername: g('smtp_user'),
      smtpPassword: g('smtp_pass'),
      slotDns: nv['wgc${slot}_dns'] ?? '',
      dohUrl: g('doh_url'),
      dohIp: g('doh_ip'),
      storeBought: g('store_bought') == '1',
    );
  }

  WatchdogConfig copyWith({
    int? slotIndex,
    int? cronIntervalMinutes,
    String? primaryIp,
    String? secondaryIp,
    String? piaUsername,
    String? piaPassword,
    bool? emailAlertsEnabled,
    String? emailFrom,
    String? emailTo,
    String? emailSubject,
    String? emailLanguage,
    String? smtpServer,
    String? smtpUsername,
    String? smtpPassword,
    String? slotDns,
    String? dohUrl,
    String? dohIp,
    bool? storeBought,
  }) =>
      WatchdogConfig(
        slotIndex: slotIndex ?? this.slotIndex,
        cronIntervalMinutes: cronIntervalMinutes ?? this.cronIntervalMinutes,
        primaryIp: primaryIp ?? this.primaryIp,
        secondaryIp: secondaryIp ?? this.secondaryIp,
        piaUsername: piaUsername ?? this.piaUsername,
        piaPassword: piaPassword ?? this.piaPassword,
        emailAlertsEnabled: emailAlertsEnabled ?? this.emailAlertsEnabled,
        emailFrom: emailFrom ?? this.emailFrom,
        emailTo: emailTo ?? this.emailTo,
        emailSubject: emailSubject ?? this.emailSubject,
        emailLanguage: emailLanguage ?? this.emailLanguage,
        smtpServer: smtpServer ?? this.smtpServer,
        smtpUsername: smtpUsername ?? this.smtpUsername,
        smtpPassword: smtpPassword ?? this.smtpPassword,
        slotDns: slotDns ?? this.slotDns,
        dohUrl: dohUrl ?? this.dohUrl,
        dohIp: dohIp ?? this.dohIp,
        storeBought: storeBought ?? this.storeBought,
      );

  // Splits "host:port" on the LAST colon; defaults the port to 465 (implicit TLS).
  (String host, int port) get smtpHostPort {
    final idx = smtpServer.lastIndexOf(':');
    if (idx < 0) return (smtpServer.trim(), 465);
    final host = smtpServer.substring(0, idx).trim();
    final port = int.tryParse(smtpServer.substring(idx + 1).trim()) ?? 465;
    return (host, port);
  }
}

class WatchdogStatus {
  final bool isEnabled; // derived from `cru l`, never stored
  final DateTime? lastSuccessfulPing; // null if none recorded yet

  /// The app version stamped into the DEPLOYED script's header, or null when there is no script
  /// or its header is not one of ours. Updating the app does not update the router - the script
  /// only changes when a watchdog is deployed - so the two drift silently, and a fix shipped in
  /// the app can look like it did not work. [scriptIsCurrent] is the question worth asking.
  final String? scriptVersion;

  const WatchdogStatus({required this.isEnabled, this.lastSuccessfulPing, this.scriptVersion});

  /// False only when both versions are known AND differ. An unknown version is not a mismatch:
  /// tests and older deployments have no marker, and crying wolf there would train it to be
  /// ignored.
  bool get scriptIsCurrent =>
      scriptVersion == null || appVersionLabel.isEmpty || scriptVersion == appVersionLabel;
}

/// Every NVRAM key the app writes, unset in one round trip.
///
/// The five globals plus ten per-slot watchdog keys for each of wgc1..wgc5. `nvram unset` on a key
/// that was never set is not an error, so this needs no probing first.
///
/// `wgcN_*` TUNNEL keys are deliberately absent: an uninstall removes the app from the router, not
/// the user's VPNs, and those stay manageable from the web interface.
/// Every per-slot watchdog key, as `wgcN_<field>`. One list for a watchdog DELETE and for UNINSTALL:
/// the DELETE kept its own copy, and when 454 added the two DoH keys only the uninstall's was updated,
/// so deleting a slot left them behind (ID-150).
const List<String> kWatchdogSlotNvramFields = [
  'wd_check_interval',
  'wd_doh_ip',
  'wd_doh_url',
  'wd_email_enabled',
  'wd_email_from',
  'wd_email_lang',
  'wd_email_subject',
  'wd_email_to',
  'wd_primary_ip',
  'wd_secondary_ip',
  'wd_smtp_pass',
  'wd_smtp_server',
  'wd_smtp_user',
  'wd_store_bought',
];

String get kUninstallNvramCommand {
  const globals = [
    'cfg_pia_wg_max_conn_prev',
    'cfg_pia_wg_password',
    'cfg_pia_wg_reconfig_fail',
    'cfg_pia_wg_reconfig_ok',
    'cfg_pia_wg_sdate',
    'cfg_pia_wg_user',
  ];
  final keys = [
    ...globals,
    for (var slot = 1; slot <= 5; slot++)
      for (final k in kWatchdogSlotNvramFields) 'wgc${slot}_$k',
  ];
  return '${keys.map((k) => 'nvram unset $k').join('; ')}; nvram commit';
}

/// Every deployed watchdog script's header line, each with its filename (`grep -H`), for the ABOUT
/// screen. One command rather than a probe per slot.
///
/// Every script, not the first: slots are deployed separately, so they can be on different builds,
/// and a script put there by hand can carry no version at all. Reading only the first one showed
/// "not deployed" for a router running two watchdogs, because wgc1's header had no version
/// (2026-10-01).
const String kDeployedScriptHeaderCommand =
    'grep -H "auto-generated by cfg-pia-wg" $kRouterAppDir/watchdog_wgc*.sh 2>/dev/null';

/// What ABOUT says about the deployed watchdog scripts, from [kDeployedScriptHeaderCommand]'s
/// output: the version when every slot has the same one; otherwise each slot's, as
/// `wgc1: version not recorded, wgc5: v0.8.105 build 475`; and null only when no script is there.
String? summariseScriptVersions(String grepOutput) {
  final bySlot = <int, String?>{};
  for (final line in grepOutput.split('\n')) {
    final m = RegExp(r'watchdog_wgc(\d)\.sh:').firstMatch(line);
    if (m != null) bySlot[int.parse(m.group(1)!)] = parseScriptVersion(line);
  }
  if (bySlot.isEmpty) return null;
  final versions = bySlot.values.toSet();
  if (versions.length == 1 && versions.first != null) return versions.first;
  final slots = bySlot.keys.toList()..sort();
  return [for (final s in slots) 'wgc$s: ${bySlot[s] ?? currentL10n.versionNotRecorded}'].join(', ');
}

/// Router log lines the app could not write because the router couldn't be reached, oldest first
/// (ID-483). Written at the next connection by [RouterWatchdog.flushKeptRouterLog]. In memory only:
/// the app log already holds each one, and a phone restarted in the meantime loses the router copy.
final List<String> _keptRouterLog = [];

/// Keeps [msg] for the router's log, marked with the time it happened, since it reaches the log
/// later than that.
void keepForRouterLog(String msg, {DateTime? at}) {
  final t = at ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  _keptRouterLog.add('$msg (at ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}, '
      'logged late: the router could not be reached then)');
}

/// How many router log lines are waiting for a connection. For tests.
int get keptRouterLogCount => _keptRouterLog.length;

/// Forgets the kept lines. For tests.
void clearKeptRouterLog() => _keptRouterLog.clear();

/// Pulls the version out of a deployed script's header line, which reads
/// `# watchdog_wgcN.sh - auto-generated by cfg-pia-wg v0.8.46 build 416; *do* *not* edit.`
///
/// Returns null for anything else, including the pre-415 scripts that carry no version at all.
String? parseScriptVersion(String headerLine) =>
    RegExp(r'auto-generated by cfg-pia-wg (v[0-9][^;]*?)\s*;').firstMatch(headerLine)?.group(1);

// ─── Pure Bash-template generators ───────────────────────────────────────────────

// `cat > '<path>' <<'EOF'` heredoc write. The single-quoted tag prevents the router
// shell from expanding anything in the body during deployment.
/// Dropbear's `MAX_CMD_LEN`. A single exec request longer than this is refused outright and the
/// connection closes - the watchdog script crossed it at 9055 bytes and every deploy died with
/// "SSH connection closed" after the slot had already been enabled.
const int kMaxSshCommandBytes = 9000;

/// Splits a file write into heredoc commands that each stay well clear of [kMaxSshCommandBytes].
///
/// The first truncates (`>`), the rest append (`>>`), so the script can grow without ever
/// approaching the limit again. Splitting only ever happens at a line boundary.
/// How many bytes the router will report for [body] once written - what `wc -c` counts.
///
/// UTF-8 BYTES, not `String.length`, which counts UTF-16 code units and agrees only for plain ASCII.
/// The difference failed every watchdog deploy on hardware on 2026-09-20: 77 box-drawing characters,
/// three bytes each, left the router holding 154 bytes more than the app expected (ID-136). The
/// trailing newline is the one the heredoc always adds.
int writtenByteCount(String body) => utf8.encode(body.endsWith('\n') ? body : '$body\n').length;

List<String> heredocWriteCommands(String path, String body, {int maxBytes = 4000}) {
  final b = body.endsWith('\n') ? body : '$body\n';
  final lines = b.split('\n')..removeLast(); // trailing '' from the final newline
  final commands = <String>[];
  final buf = StringBuffer();
  var bufBytes = 0;
  var first = true;

  void flush() {
    if (buf.isEmpty) return;
    commands.add("cat ${first ? '>' : '>>'} '$path' <<'WATCHDOG_EOF'\n${buf}WATCHDOG_EOF\n");
    first = false;
    buf.clear();
    bufBytes = 0;
  }

  // A line that is the delimiter would end the heredoc early and run the rest as commands.
  if (lines.contains('WATCHDOG_EOF')) throw ArgumentError('the text holds a line the upload cannot carry');
  for (final line in lines) {
    // Bytes, as dropbear measures its limit. Counting characters under-counted anything non-ASCII
    // (ID-136) - harmless at this margin, but the same mistake as the size check it sat beside.
    final lineBytes = utf8.encode(line).length + 1;
    if (bufBytes + lineBytes > maxBytes) flush();
    buf.writeln(line);
    bufBytes += lineBytes;
  }
  flush();
  return commands.isEmpty ? ["cat > '$path' <<'WATCHDOG_EOF'\nWATCHDOG_EOF\n"] : commands;
}

String heredocWrite(String path, String body) {
  final b = body.endsWith('\n') ? body : '$body\n';
  // The delimiter needs its own newline-terminated line. Without the trailing newline BusyBox
  // ash reaches EOF before it recognises the delimiter and writes WATCHDOG_EOF into the file -
  // which is how it ended up as the last line of S50downloadmaster and inside the test email.
  return "cat > '$path' <<'WATCHDOG_EOF'\n${b}WATCHDOG_EOF\n";
}

// The watchdog check cron job line (added via `cru a`).
String buildCronCheckLine(int slot, int intervalMin) =>
    'cru a watchdog_wgc$slot "*/$intervalMin * * * *" ${watchdogScriptPath(slot)}';

// The daily log-rotation cron job line.
String buildCronRotateLine(int slot) => 'cru a watchdog_log_rotate_wgc$slot "0 0 * * *" '
    '"mv /tmp/watchdog_wgc$slot.log /tmp/watchdog_wgc$slot.log.old && touch /tmp/watchdog_wgc$slot.log"';

// The two cru lines appended to /jffs/scripts/services-start for reboot persistence.
String buildServicesStartBlock(int slot, int intervalMin) =>
    '${buildCronCheckLine(slot, intervalMin)}\n${buildCronRotateLine(slot)}\n';

// RFC-822 date for the one-off "Test Email"
String _rfc2822Date(DateTime dt) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final utc = dt.toUtc();
  return '${days[utc.weekday - 1]}, '
      '${utc.day.toString().padLeft(2, '0')} '
      '${months[utc.month - 1]} '
      '${utc.year} '
      '${utc.hour.toString().padLeft(2, '0')}:'
      '${utc.minute.toString().padLeft(2, '0')}:'
      '${utc.second.toString().padLeft(2, '0')} +0000';
}

/// Seconds to wait before the next reconfigure attempt, indexed by how many consecutive attempts
/// have already failed: the 1st failure waits 2 minutes, the 2nd 4, then 8, 16, 30, 60, and every
/// one after that the 90-minute cap.
///
/// PIA answers HTTP 403 after sustained re-registration and clears on its own after tens of
/// minutes. Retrying every 120 s indefinitely is what provokes and prolongs that - with two
/// watchdogs it was a request a minute between them. A single failure, which is the common case,
/// is exactly as responsive as it was.
const List<int> kBackoffLadder = [120, 240, 480, 960, 1800, 3600, 5400];

/// The wait after [failures] consecutive failed attempts. The last rung is the cap, and 0 failures
/// answers the first rung so a caller never has to special-case it.
int backoffSeconds(int failures) => kBackoffLadder[failures.clamp(1, kBackoffLadder.length) - 1];

/// The ladder as a POSIX `case`, so the script and [backoffSeconds] cannot drift apart. Kept as a
/// lookup rather than arithmetic: the rungs are not a clean doubling past 16 minutes, and a table
/// is the one form that stays obvious in `sh`.
String buildBackoffCase() {
  final arms = <String>[];
  for (var i = 0; i < kBackoffLadder.length - 1; i++) {
    arms.add('    ${i == 0 ? '0|1' : '${i + 1}'}) echo ${kBackoffLadder[i]} ;;');
  }
  arms.add('    *) echo ${kBackoffLadder.last} ;;');
  return 'backoff_for() {\n  case "\$1" in\n${arms.join('\n')}\n  esac\n}';
}

/// Seeds the lifetime counters the moment the app first touches a router, so `Since <date>` is the
/// date the user actually started rather than the date of their first reconfigure.
const String kSeedCountersCommand = '[ -n "\$(nvram get cfg_pia_wg_sdate)" ] || { '
    "nvram set cfg_pia_wg_sdate=\"\$(date '+%Y-%m-%d')\"; "
    'nvram set cfg_pia_wg_reconfig_ok=0; nvram set cfg_pia_wg_reconfig_fail=0; nvram commit; }';

/// One round trip for every router fact an email needs. Each field is marker-prefixed so an empty
/// one survives the trim that [RouterWatchdog._run] applies.
String kEmailFactsCommand(int slot) => "printf '|%s\\n' "
    '"\$(nvram get ddns_hostname_x)" "\$(nvram get lan_hostname)" "\$(nvram get lan_ipaddr)" '
    '"\$(nvram get productid)" "\$(nvram get firmver).\$(nvram get buildno)_\$(nvram get extendno)" '
    '"\$(date \'+%Y-%m-%d %H:%M:%S %z\')" "\$(uptime | sed \'s/^ *//\')" '
    '"\$(nvram get cfg_pia_wg_sdate)" "\$(nvram get cfg_pia_wg_reconfig_ok)" '
    '"\$(nvram get cfg_pia_wg_reconfig_fail)" '
    '"\$(nvram get wgc${slot}_desc)" "\$(nvram get wgc${slot}_wd_check_interval)"';

/// `<your subject>: STATUS - wgcN:region`. The subject field stays the user's, so anyone who
/// changed it from the `cfg-pia-wg alert` default keeps their own prefix and their mail rules.
/// The app sends the test email alone: the script writes its own subjects.
String buildTestMailSubject(WatchdogConfig c, {String desc = ''}) {
  final l = languageWords(c.emailLanguage);
  // The default words are translated while they are still the default; the user's own are never changed.
  final own = c.emailSubject.trim();
  final prefix = own.isEmpty || own == englishL10n.mailSubjectDefault ? l.mailSubjectDefault : own;
  return '$prefix: ${l.mailStatusTest} - ${emailSlotLabel(c.slotIndex, desc)}';
}

/// [text] as a mail header carries it (RFC 2047): as it is when it is plain ASCII, and otherwise in encoded words of
/// at most 45 bytes each, never splitting a letter (ID-1074).
String encodedHeaderWords(String text) {
  if (text.runes.every((r) => r >= 0x20 && r < 0x7f)) return text;
  final words = <String>[];
  var chunk = <int>[];
  for (final rune in text.runes) {
    final letter = utf8.encode(String.fromCharCode(rune));
    if (chunk.length + letter.length > 45) {
      words.add(base64.encode(chunk));
      chunk = <int>[];
    }
    chunk.addAll(letter);
  }
  words.add(base64.encode(chunk));
  return words.map((w) => '=?UTF-8?B?$w?=').join(' ');
}

/// The RFC-822 headers BusyBox sendmail needs inline. mailsend-go builds its own from flags.
String buildMailHeaders(WatchdogConfig c, {required String subject, DateTime? now}) {
  final t = now ?? DateTime.now();
  final (host, _) = c.smtpHostPort;
  return 'From: ${c.emailFrom}\n'
      'To: ${c.emailTo}\n'
      'Subject: ${encodedHeaderWords(subject)}\n'
      'Date: ${_rfc2822Date(t)}\n'
      'Message-ID: <${t.millisecondsSinceEpoch ~/ 1000}.${c.slotIndex}@$host>\n'
      'MIME-Version: 1.0\n'
      'Content-Type: text/html; charset=utf-8\n'
      'Content-Transfer-Encoding: 8bit\n'
      '\n';
}

// The mailsend-go implicit-TLS command used on stock, where BusyBox sendmail is not viable.
// Credentials on the command line are an accepted risk here (see .claude/CONTEXT.md 4.12).
// No -debug: it writes the whole argument parse to stderr, which buried the actual error in the
// captured output. Nothing else here differs from scripts/mailsend-go_test.sh.
String buildMailsendGoCommand(String host, int port, WatchdogConfig c, {required String subject}) =>
    '$kStockMailsendPath -ssl -verifyCert '
    '-smtp ${shellSingleQuote(host)} -port $port -sub ${shellSingleQuote(subject)} '
    '-f ${shellSingleQuote(c.emailFrom)} -t ${shellSingleQuote(c.emailTo)} '
    'auth -user ${shellSingleQuote(c.smtpUsername)} -pass ${shellSingleQuote(c.smtpPassword)} '
    'body -mime-type text/html -file /tmp/mail.txt';

/// The command that asks the mailer for the certificate the SMTP server presents (ID-305): `-info` connects, says EHLO and
/// quits, sending no mail and no login, and `-printCerts` adds the TLS version and the chain, without `-verifyCert` so an untrusted
/// certificate is shown and not refused (read on stock with v1.0.13, which
/// prints it for a good connection; a failed login or a failed verification prints none of it). Reduced to the lines that identify
/// the certificate, one line, so a failed send's diagnosis names who it was talking to.
String buildMailsendCertProbe(String host, int port) =>
    '$kStockMailsendPath -info -ssl -printCerts -smtp ${shellSingleQuote(host)} -port $port 2>&1 | '
    "grep -E '^(TLS Version|Server Name|Subject|Issuer|Not Before|Not After|DNS Names|Status|SHA-256|ERROR)' | head -24 | tr '\\n' '|'";

// The BusyBox sendmail implicit-TLS command for the one-off test email (concrete values).
String buildSendmailCommand(String host, int port, WatchdogConfig c) => '/usr/sbin/sendmail '
    '-H "exec openssl s_client -quiet -tls1_3 '
    '-CAfile /etc/ssl/certs/ca-certificates.crt '
    '-verify_return_error '
    // The chain alone is not enough: without these, any publicly trusted certificate for any other
    // host is accepted, and it receives the SMTP login (ID-310, measured 2026-09-30).
    '-servername $host -verify_hostname $host '
    '-connect $host:$port" '
    '-au${shellSingleQuote(c.smtpUsername)} '
    '-ap${shellSingleQuote(c.smtpPassword)} '
    '-f${shellSingleQuote(c.emailFrom)} '
    '${shellSingleQuote(c.emailTo)} '
    '< /tmp/mail.txt';

// The router-side mail blocks, substituted into the template at build time. Conditional logic
// inside the script itself is not an option: the firmware is already known here.
//
// mailsend-go builds its own headers from flags, so on stock the body file starts empty.
const String _kMailHdrStock = r'''  : > "$TMPMAIL"
''';

const String _kMailHdrMerlin = r'''  {
    echo "From: $EMAIL_FROM"
    echo "To: $EMAIL_TO"
    HSUBJ="$EMAIL_SUBJECT: $STATUSW"
    case "$HSUBJ" in *[!\ -~]*) HSUBJ="=?UTF-8?B?$(printf '%s' "$HSUBJ" | openssl base64 -A)?=" ;; esac
    echo "Subject: $HSUBJ - $IFACE:$DESC"
    echo "Date: $(date -R 2>/dev/null || date)"
    echo "Message-ID: <$(date +%s).$SLOT@$(uname -n)>"
    echo "MIME-Version: 1.0"
    echo "Content-Type: text/html; charset=utf-8"
    echo "Content-Transfer-Encoding: 8bit"
    echo ""
  } > "$TMPMAIL"
''';

// The kill switch has three states, not two: on, available-but-disabled (Merlin), and absent
// (stock, which has none).
//
// Each also needs three tenses, because the same fact reads wrong in the wrong one: UP for a deploy
// run where the tunnel is fine, FIXED for a recovery that is over, DOWN for a failure that is not.
//
// Stock has no kill switch of its own (ARCHITECTURE 5.1), so what the line reports is the app's fail-closed guard
// (fail_closed_guard.dart, ID-213): two rules per pinned device that keep it off the internet while
// its tunnel is down. It is counted from the rules the router actually holds, never assumed, so a
// guard that a reboot cleared and nothing has put back yet is reported as missing rather than as on.
//
// Before the guard this line said the pinned devices "fell through to the default connection, so
// they stayed on a VPN". Measured 2026-09-20 and 2026-09-24, that was wrong for the failure the
// watchdog exists to catch: a tunnel whose server stops answering blocks its devices outright. And
// where they did fall through - a rebuild, a DISABLE - it was a leak, not a reassurance (ID-198).
//
// The guard covers PINNED devices only. When this tunnel is also the default connection, a device
// pinned to nothing uses it and is not covered, and the email says so in a paragraph of its own,
// DEFNOTE, rather than implying such devices are covered.
const String _kKillSwitchStock = r'''DEFIDX="$(nvram get vpnc_default_wan)"
[ -n "$DEFIDX" ] || DEFIDX=0
# Index 2 of a vpnc_clientlist record is the slot, index 6 the table its devices are routed by.
MYIDX="$(nvram get vpnc_clientlist | tr '<' '\n' | awk -F'>' -v s="$SLOT" '$3==s && !f {print $7; f=1}')"
PINNED="$(nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' -v i="$MYIDX" '$1=="1" && $4==i {n++} END {print n+0}')"
# Per pinned device, from the kernel (ID-320): its 90 rule into the guard's own table for this slot,
# 200 + slot (ID-364), and its 91 blackhole. Counting 90 rules alone said "guarded" for a device
# whose blocking rule was gone.
GUARDED=0
GRULES="$(ip rule show)"
for GIP in $(nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' -v i="$MYIDX" '$1=="1" && $4==i {print $2}'); do
  echo "$GRULES" | grep -qE "^90:.*from $GIP lookup $((200 + SLOT))( |\$)" &&
    echo "$GRULES" | grep -q "^91:.*from $GIP blackhole" && GUARDED=$((GUARDED + 1))
done
DEVS="{{mailDeviceMany}}"
[ "$PINNED" = "1" ] && DEVS="{{mailDeviceOne}}"
# Named as DEVICES names them (ID-242); a name two of them share also carries the address's last number (ID-1113).
pinned_names() {
  SL="$(nvram get dhcp_staticlist | tr '<' '\n')"
  CL="$(nvram get custom_clientlist | tr '<' '\n')"
  for IP in $(nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' -v i="$MYIDX" '$1=="1" && $4==i {print $2}'); do
    MAC="$(echo "$SL" | awk -F'>' -v a="$IP" '$2==a && !f {print toupper($1); f=1}')"
    D=""
    [ -n "$MAC" ] && D="$(echo "$CL" | awk -F'>' -v m="$MAC" 'toupper($2)==m && $1!="" && !f {print $1; f=1}')"
    [ -z "$D" ] && [ -n "$MAC" ] && D="$("$JQ" -r --arg m "$MAC" 'to_entries[] | select((.key|ascii_upcase)==$m) | .value.name // empty' 2>/dev/null < /jffs/nmp_cl_json.js | head -1)"
    printf '%s\t%s\n' "${D:-$IP}" "$IP"
  done | awk -F'\t' '{n[NR] = $1; a[NR] = $2; c[$1]++} END {for (i = 1; i <= NR; i++) {s = n[i]; if (c[s] > 1) {m = split(a[i], o, "."); s = s " (" o[m] ")"} printf "%s%s", (i > 1 ? ", " : ""), s}}'
}
[ "$PINNED" = "0" ] || NAMES="$(pinned_names)"
if [ "$PINNED" = "0" ]; then
  KILLSW_UP="{{mailKillNone}}"
  KILLSW_FIXED="$KILLSW_UP"
  KILLSW_DOWN="$KILLSW_UP"
elif [ "$GUARDED" -ge "$PINNED" ]; then
  KILLSW_UP="{{mailKillUp}}"
  KILLSW_FIXED="{{mailKillFixed}}"
  KILLSW_DOWN="{{mailKillDown}}"
else
  # Up and not answering, every pinned device has no internet; only a tunnel switched off takes its rule with it and
  # lets an unguarded one out by the WAN (ARCHITECTURE, 2026-09-08). Until ID-844 this said the others "can reach the
  # internet with no VPN while it is down", true only of the second.
  KILLSW_UP="{{mailKillPartial}}"
  KILLSW_FIXED="$KILLSW_UP"
  KILLSW_DOWN="$KILLSW_UP"
fi
# Its own paragraph, below the rows, not added to the kill switch line: added there, straight after
# the pinned devices' names, it read as doubt about them, when every device on the router was pinned
# (Andrew, 2026-11-01). It is about the devices pinned to nothing, which use the default connection.
# By tense, as the kill switch line is (ID-844): the one sentence said they "can reach the internet without a VPN while
# this tunnel is down", which is true only of a tunnel switched off. Up and not answering, as on 2026-12-12 when PIA
# rotated its credentials, they have no internet at all.
ISDEF=0
DEFNOTE=""
DEFNOTE_UP=""
DEFNOTE_FIXED=""
DEFNOTE_DOWN=""
if [ -n "$MYIDX" ] && [ "$DEFIDX" = "$MYIDX" ]; then
  ISDEF=1
  DEFUSE="{{mailDefaultUse}}"
  DEFNOTE_UP="$DEFUSE {{mailDefaultUp}}"
  DEFNOTE_FIXED="$DEFUSE {{mailDefaultFixed}}"
  DEFNOTE_DOWN="$DEFUSE {{mailDefaultDown}}"
fi''';

const String _kKillSwitchMerlin = r'''# The default connection's note is stock's (ID-844): what a switched-off default does on Merlin is unmeasured.
ISDEF=0
if [ "$ENFORCE" = "1" ]; then
  # The setting, not a traffic claim (ID-326): the script reads wgcN_enforce and nothing else, and
  # the old wording promised that nothing at all left the router, more than a per-client kill
  # switch covers.
  KILLSW_UP="{{mailKillMerlinUp}}"
  KILLSW_FIXED="{{mailKillMerlinFixed}}"
  KILLSW_DOWN="{{mailKillMerlinDown}}"
else
  KILLSW_UP="{{mailKillMerlinOff}}"
  KILLSW_FIXED="$KILLSW_UP"
  KILLSW_DOWN="$KILLSW_UP"
fi
# The app's guard, after Merlin's own setting (ID-608). Merlin's kill switch goes when a slot is
# switched off; what keeps a device VPN Director sends here by a rule of its own offline then is the
# guard's prohibit, at the top of this slot's range (merlin-guard.sh). Counted from the rules the
# router actually holds, as stock's line is (ID-320), and the devices named as DEVICES names them
# (ID-242). A record is enable>description>local>remote>interface; the echo gives the last one,
# which the file doesn't end with a newline, a line of its own.
VDF='/jffs/openvpn/vpndirector_rulelist'
PINIPS=""
[ -f "$VDF" ] && PINIPS="$({ tr '<' '\n' < "$VDF"; echo; } | awk -F'>' -v i="WGC$SLOT" '$1 == "1" && $3 != "" && $3 !~ /\// && $4 == "" && $5 == i && !($3 in s) { s[$3] = 1; print $3 }')"
PINNED=0
GUARDED=0
GRULES="$(ip rule show)"
for GIP in $PINIPS; do
  PINNED=$((PINNED + 1))
  echo "$GRULES" | grep -qE "^$((11209 + 200 * SLOT)):[[:space:]]*from $GIP prohibit" && GUARDED=$((GUARDED + 1))
done
pinned_names() {
  SL="$(nvram get dhcp_staticlist | tr '<' '\n')"
  CL="$(nvram get custom_clientlist | tr '<' '\n')"
  for IP in $PINIPS; do
    MAC="$(echo "$SL" | awk -F'>' -v a="$IP" '$2==a && !f {print toupper($1); f=1}')"
    D=""
    [ -n "$MAC" ] && D="$(echo "$CL" | awk -F'>' -v m="$MAC" 'toupper($2)==m && $1!="" && !f {print $1; f=1}')"
    [ -z "$D" ] && [ -n "$MAC" ] && [ -r /jffs/nmp_cl_json.js ] && D="$("$JQ" -r --arg m "$MAC" 'to_entries[] | select((.key|ascii_upcase)==$m) | .value.name // empty' 2>/dev/null < /jffs/nmp_cl_json.js | head -1)"
    printf '%s\t%s\n' "${D:-$IP}" "$IP"
  done | awk -F'\t' '{n[NR] = $1; a[NR] = $2; c[$1]++} END {for (i = 1; i <= NR; i++) {s = n[i]; if (c[s] > 1) {m = split(a[i], o, "."); s = s " (" o[m] ")"} printf "%s%s", (i > 1 ? ", " : ""), s}}'
}
if [ "$PINNED" != "0" ]; then
  DEVS="{{mailDeviceMany}}"
  [ "$PINNED" = "1" ] && DEVS="{{mailDeviceOne}}"
  NAMES="$(pinned_names)"
  if [ "$GUARDED" -ge "$PINNED" ]; then
    KILLSW_UP="$KILLSW_UP. {{mailKillGuardUp}}"
    KILLSW_FIXED="$KILLSW_FIXED. {{mailKillGuardFixed}}"
    KILLSW_DOWN="$KILLSW_DOWN. {{mailKillGuardDown}}"
  else
    GNOTE="{{mailKillGuardPartial}}"
    KILLSW_UP="$KILLSW_UP. $GNOTE"
    KILLSW_FIXED="$KILLSW_FIXED. $GNOTE"
    KILLSW_DOWN="$KILLSW_DOWN. $GNOTE"
  fi
fi''';

/// The Merlin script's kill switch block, for the test that runs it in a shell (ID-608).
const String kKillSwitchMerlinShell = _kKillSwitchMerlin;

/// The Merlin mail command and its exit status, for the test that runs it in a shell (ID-758).
const String kMailCmdMerlinShell = _kMailCmdMerlin;

/// True when a Merlin mailer that exited [exitCode] with [stderr] had in fact had the message accepted: the one exit 1 that
/// is only the mail server closing the TLS connection without a close_notify after QUIT (see [_kMailCmdMerlin]). [stderr] is
/// the mailer's, with its lines on separate lines or joined by `|` as the log keeps them.
bool mailAcceptedDespiteEof(int exitCode, String stderr) {
  if (exitCode != 1 || !stderr.contains('error:0A000126')) return false;
  const helper = 'sendmail: helper exited (1)';
  final lines = [for (final l in stderr.split(RegExp(r'[\n|]'))) l.trim()];
  return lines.contains(helper) && lines.where((l) => l.startsWith('sendmail:') && l != helper).isEmpty;
}

// Gmail closes the TLS connection after QUIT without a close_notify. OpenSSL 3 reports that as an error (`0A000126`, "unexpected
// eof while reading") and `s_client` exits 1, BusyBox sendmail then says "helper exited (1)", and a mail that had been accepted
// was logged as "Email FAILED", left a "missed" mark that the next alert reported, and made TEST EMAIL say it had failed
// (found 2026-11-29: the alert arrived at 3:26 am and the log said it failed at 3:26:21). Anything else sendmail itself says, a
// refused login, a rejected recipient, a bad reply, is still a failure, and so is that error without the "helper exited" line.
const String _kMailCmdMerlin = r'''  /usr/sbin/sendmail \
    -H "exec openssl s_client -quiet -tls1_3 -CAfile /etc/ssl/certs/ca-certificates.crt \
    -verify_return_error $SMTPCONN" \
    -au"$SMTP_USER" \
    -ap"$SMTP_PASS" \
    -f"$EMAIL_FROM" \
    "$EMAIL_TO" < "$TMPMAIL" 2>"$TMPERR"
  MAILRC=$?
  if [ "$MAILRC" -eq 1 ] && grep -q 'error:0A000126' "$TMPERR" 2>/dev/null \
    && grep -q '^sendmail: helper exited (1)$' "$TMPERR" 2>/dev/null \
    && ! grep '^sendmail:' "$TMPERR" 2>/dev/null | grep -qv '^sendmail: helper exited (1)$'; then
    MAILRC=0
  fi
  (exit $MAILRC)''';

// No -debug: it writes the whole argument parse to stderr, burying the actual error in the
// captured output - the same reason it came off buildMailsendGoCommand.
const String _kMailCmdStock = '''  $kStockMailsendPath -ssl -verifyCert \\
    -smtp "\$SMTP_HOST" -port "\$SMTP_PORT" -sub "\$EMAIL_SUBJECT: \$STATUSW - \$IFACE:\$DESC" \\
    -f "\$EMAIL_FROM" -t "\$EMAIL_TO" \\
    auth -user "\$SMTP_USER" -pass "\$SMTP_PASS" \\
    body -mime-type text/html -file "\$TMPMAIL" 2>"\$TMPERR"''';

// The fault email, "this watchdog could not do its job", stays plain text: it is a few lines that sit inside the script's first
// 7,940 bytes (ID-484), where the HTML pieces do not, and a client shows plain text as it is written.
final String _kMailCmdStockText = _kMailCmdStock.replaceFirst('body -mime-type text/html -file', 'body -file');
final String _kMailHdrMerlinText = _kMailHdrMerlin.replaceFirst('text/html', 'text/plain');

/// How the script restarts a rewritten tunnel on MERLIN: the commands it has always used.
const String _kRestartMerlin = r'''
# Increase sleeps on slow routers
log "Stopping $IFACE"
service "stop_wgc $SLOT"
sleep 2
log "Starting $IFACE"
service "start_wgc $SLOT"
log "Restarting VPN routing"
service restart_vpnrouting0''';

/// How the script restarts a rewritten tunnel on STOCK: the app's own path (ID-070).
///
/// Stock drives WireGuard through VPN Fusion, where a tunnel is started by naming its profile in
/// `vpnc_unit` and calling `restart_vpnc`; there is no `start_vpnc`. The script used the Merlin
/// commands on both firmwares, which CONTEXT described as inert on stock - a claim taken from one
/// log of a rebuild on a router whose service queue was stuck, so it proved nothing either way.
///
/// `vpnc_unit` is the 0-BASED ROW INDEX of the slot's record in `vpnc_clientlist`, not the slot
/// number and not `5 - slot`: the same rule [vpncUnitForSlot] implements in the app, measured
/// against the router's own web interface. Records are separated by `<` and fields by `>`, with
/// the slot number in field 3.
///
/// A slot with no row of its own falls back to the interface commands rather than poking a unit
/// that does not exist - which is what produced the mystifying "did not come up" failures before
/// the app learnt this rule.
const String _kRestartStock = r'''
UNIT="$(nvram get vpnc_clientlist | tr '<' '\n' | awk -F'>' -v s="$SLOT" 'length($0) == 0 { next } { if ($3 + 0 == s + 0 && !f) { print n + 0; f = 1 } n++ }')"
if [ -n "$UNIT" ]; then
  log "Restarting $IFACE through VPN Fusion (vpnc_unit=$UNIT)"
  nvram set vpnc_unit="$UNIT"
  service restart_vpnc
else
  log "No vpnc_clientlist row for $IFACE; restarting the interface directly"
  service "stop_wgc $SLOT"
  sleep 2
  service "start_wgc $SLOT"
  service restart_vpnrouting0
fi''';

/// The awk program that reads a DoH answer, given as base64 on stdin (`openssl base64 -A`), and
/// prints the first IPv4 address in it, or nothing and exits 1 (ID-307).
///
/// It checks the response bit and a zero RCODE, skips the question, and walks the answers, so a
/// CNAME first and a name ending in a compression pointer are both handled; it never reads past the
/// data it decoded. BusyBox awk, so no gawk extensions. It holds no single quote, because the script
/// carries it in one: a test checks that.
const String kDohAnswerAwk = r'''
function skipname(p,   l) {
  while (p < n) { l = b[p]; if (l == 0) return p + 1; if (l >= 192) return p + 2; if (l > 63) return -1; p += l + 1 }
  return -1
}
{ s = s $0 }
END {
  k = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  for (i = 0; i < 64; i++) v[substr(k, i + 1, 1)] = i
  n = 0; bits = 0; acc = 0
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1); if (c == "=") break; if (!(c in v)) continue
    acc = acc * 64 + v[c]; bits += 6
    if (bits >= 8) { bits -= 8; d = 2 ^ bits; b[n++] = int(acc / d); acc = acc % d }
  }
  if (n < 12 || b[2] < 128 || b[3] % 16 != 0) exit 1
  qd = b[4] * 256 + b[5]; an = b[6] * 256 + b[7]; p = 12
  for (q = 0; q < qd; q++) { p = skipname(p); if (p < 0) exit 1; p += 4 }
  for (a = 0; a < an; a++) {
    p = skipname(p); if (p < 0 || p + 10 > n) exit 1
    t = b[p] * 256 + b[p + 1]; cl = b[p + 2] * 256 + b[p + 3]; len = b[p + 8] * 256 + b[p + 9]; p += 10
    if (p + len > n) exit 1
    if (t == 1 && cl == 1 && len == 4) { print b[p] "." b[p + 1] "." b[p + 2] "." b[p + 3]; exit 0 }
    p += len
  }
  exit 1
}''';

/// Where the watchdog sends its own DNS queries: the DoH URL, its hostname, and the address(es)
/// curl's `--resolve` pins that hostname to. Null when none is configured or the pair is unusable.
///
/// The script does the lookup itself (`doh_a`) because ASUS's curl ignores `--doh-url` on both
/// firmwares - measured 2026-09-30, a DoH server pointed at nothing still fetched the page, so
/// every lookup since ID-076 had gone out as ordinary DNS (ID-307).
({String url, String host, String addresses})? dohEndpoint(String url, String ip) {
  // Checked again here, not only on the form: this goes into the script, and a router can hold a
  // value saved before the check existed (ID-237).
  if (checkDohPair(url, ip).isNotEmpty) return null;
  final host = Uri.tryParse(url.trim())?.host ?? '';
  final addresses = normaliseAddressList(ip);
  if (host.isEmpty || addresses.isEmpty) return null;
  // One or two addresses, comma-separated with no spaces: curl tries them in order (ID-221). A space,
  // as a router saved before the check held, split the option in two and broke every download.
  return (url: url.trim(), host: host, addresses: addresses);
}

/// One real lookup through [doh], for SAVE & DEPLOY to try before anything is written (ID-612): a
/// DNS query for example.com posted as the script's `doh_a` posts its own, printing the HTTP status.
/// The query goes in a file, and the firmware's record of the command is emptied, as there.
String dohCheckCommand(({String url, String host, String addresses}) doh) =>
    r'''Q="/tmp/cfg_pia_wg_doh_q.$$"; printf '\000\000\001\000\000\001\000\000\000\000\000\000\007example\003com\000\000\001\000\001' > "$Q"; '''
    "curl -s --max-time 15 --connect-timeout 8 --tlsv1.2 -o /dev/null -w '%{http_code}' "
    "-H 'content-type: application/dns-message' -H 'accept: application/dns-message' "
    '--data-binary @"\$Q" --resolve ${shellSingleQuote('${doh.host}:443:${doh.addresses}')} ${shellSingleQuote(doh.url)}; '
    'rm -f "\$Q"; [ -f /jffs/curllst ] && : > /jffs/curllst';

/// What [dohCheckCommand]'s answer [code] means for the server [desc], as a sentence for the form, or
/// null when the router can use it. 505 is Quad9's answer to a curl without HTTP/2, which is the
/// router's on Merlin 388.13 (8.17.0), measured 2026-11-15.
String? dohCheckProblem(String desc, String code) {
  final c = code.trim();
  if (c == '200') return null;
  final why = switch (c) {
    '505' => currentL10n.dohNoHttp2,
    '' || '000' => currentL10n.dohNoAnswer,
    _ => currentL10n.dohHttp(c),
  };
  return currentL10n.dohCannotUse(desc, why);
}

/// What the script logs once per run, so a reader can see which way lookups went.
String dohDescription(String url, String ip) {
  if (checkDohPair(url, ip).isNotEmpty) return '';
  final host = Uri.tryParse(url.trim())?.host ?? '';
  final addresses = addressesIn(ip);
  if (host.isEmpty || addresses.isEmpty) return '';
  return '$host (${addresses.join(', ')})';
}

/// What the script logs when encrypted DNS is set but cannot be used, or '' when it is fine or unset.
/// The fields were once stored the wrong way round, and the run said "no DoH resolver configured" and
/// looked names up in the clear (ID-221). The values are not quoted back: a bad one may hold anything.
String dohUnusableNote(String url, String ip) {
  if (url.trim().isEmpty && ip.trim().isEmpty) return '';
  if (dohDescription(url, ip).isNotEmpty) return '';
  return 'encrypted DNS is set on the WATCHDOG form but cannot be used (the URL needs https:// and a '
      'hostname, the address one or two IPv4 addresses). Fix it there and SAVE & DEPLOY';
}

/// Where the watchdog sends its own name lookups, encrypted (ID-076).
///
/// Each entry is a hostname URL and the address to reach it at. BOTH halves are load-bearing on
/// stock: ASUS's `curl` refuses any URL whose host is an IP literal - silently, exit 0, with only
/// `Invalid DL URL(<ip>)` in `/jffs/curllst` (ARCHITECTURE section 2) - so the URL must carry a
/// name; and `--resolve` then supplies the address, so no name has to be looked up in the clear
/// before the encrypted lookup can start. Measured on hardware 2026-09-19: the pair returns 200,
/// the IP-literal URL returns nothing at all.
///
/// The addresses are chosen to be ones a PIA slot is unlikely to use, because an address a slot
/// owns is routed INTO that slot's tunnel by the firmware - which would send the watchdog's
/// lookups through the tunnel it exists to repair (ID-001).
class DohResolver {
  const DohResolver(this.label, this.url, this.ip);

  /// What the form shows.
  final String label;

  /// The DoH endpoint, always a hostname.
  final String url;

  /// The address `--resolve` pins that hostname to.
  final String ip;
}

/// The ones offered, in the order the form lists them, plus whatever the user types. The addresses
/// are those in ROUTER-DNS.md's table. One address each: a second can be typed in (ID-221), and a
/// router already holding one of these keeps showing it by name.
const List<DohResolver> kDohResolvers = [
  DohResolver('Cloudflare (blocks malware)', 'https://security.cloudflare-dns.com/dns-query', '1.1.1.2'),
  DohResolver('Google', 'https://dns.google/dns-query', '8.8.8.8'),
  DohResolver('Quad9 (blocks malware)', 'https://dns.quad9.net/dns-query', '9.9.9.9'),
  // Added in build 470 (ID-226). Mullvad answers only encrypted lookups, so no slot can be using
  // it for DNS: the one choice here that can never clash.
  DohResolver('Control D (blocks malware)', 'https://freedns.controld.com/p1', '76.76.2.1'),
  DohResolver('AdGuard (blocks ads and trackers)', 'https://dns.adguard-dns.com/dns-query', '94.140.14.14'),
  DohResolver('Mullvad (blocks ads, trackers and malware)', 'https://base.dns.mullvad.net/dns-query', '194.242.2.4'),
];

/// The default: Cloudflare's malware-filtering resolver. Chosen because it is the address the DNS
/// advice recommends for the router's own DNS Server setting, so it is the one least likely to be
/// sitting on a slot, and because it filters - the watchdog makes few lookups, and a filtering
/// resolver is one more thing in the way of anything on the router misbehaving.
const DohResolver kDefaultDohResolver =
    DohResolver('Cloudflare (blocks malware)', 'https://security.cloudflare-dns.com/dns-query', '1.1.1.2');

// The full watchdog_wgcN.sh body (see watchdogScriptPath). Slot-parameterised via __SLOT__; the jq path and
// the two mail blocks are resolved from [firmware] (the detected one by default).
String buildWatchdogScript(WatchdogConfig c, {RouterFirmware? firmware}) {
  final fw = firmware ?? routerFirmware;
  return watchdogScriptIn(languageWords(c.emailLanguage), c, fw)
      .replaceAll(kFingerprintPlaceholder, '[${watchdogFingerprint(fw, language: c.emailLanguage)}]');
}

/// The settings the fingerprint is taken with: the code is what it identifies, so every binary of a build takes it the same
/// way, whatever a router's own settings are.
const WatchdogConfig _kFingerprintConfig = WatchdogConfig(slotIndex: 1, primaryIp: '192.0.2.1', secondaryIp: '192.0.2.2');

/// The fingerprint of this binary's watchdog script on [firmware], at the end of its header (ID-839): a script of the same
/// build with another one is replaced at the first connection, as an older build's is. Not cached: the text carries the
/// app's version label, which is read at start-up, after a cache could have been filled.
String watchdogFingerprint(RouterFirmware firmware, {String language = 'en'}) =>
    scriptFingerprint(watchdogScriptIn(languageWords(language), _kFingerprintConfig, firmware));

/// The script with its emails in the words of [l], before its fingerprint is written in. Every language takes this one path,
/// English too (ID-1092); a test gives it words of its own.
String watchdogScriptIn(AppLocalizations l, WatchdogConfig c, RouterFirmware fw) {
  final stock = fw == RouterFirmware.stock;
  final doh = dohEndpoint(c.dohUrl, c.dohIp);
  final script = _kWatchdogScriptTemplate
      // The last line it checks itself for (ID-484). First, before __SLOT__ is filled in everywhere.
      .replaceAll('__ENDLINE__', scriptEndLine('watchdog_wgc${c.slotIndex}.sh'))
      // The slots whose devices the guard holds, which email about its faults: by VPN Fusion's list on
      // stock, by VPN Director's rules on Merlin. Merlin's was empty until build 581, from before it
      // had a guard, so its guard's errors were logged and emailed by nobody (ID-607).
      .replaceAll(r'$(__GUARDEDSLOTS__)', '\$(${stock ? kGuardedSlotsShell : kMerlinGuardedSlotsShell})')
      .replaceAll('__APPDIR__', kRouterAppDir)
      .replaceAll('__SLOT__', '${c.slotIndex}')
      .replaceAll('__JQ__', jqCommand(fw))
      .replaceAll('__CACERT__', kPiaCaCertPath)
      .replaceAll('__SLGOOD__', kPiaServerListPath)
      .replaceAll('__SLGOODDATE__', kPiaServerListDatePath)
      .replaceAll('__PIALISTKEY__', kPiaServerListKeyPem)
      .replaceAll('__PIACA__', kPiaCaPem.trimRight())
      .replaceAll('__PIACASUM__', kPiaCaSha256)
      // enforce / fw / rip / ep_addr_r are Merlin-only (kMerlinOnlySlotKeys). Writing them on
      // stock creates keys nothing reads and DELETE does not clean up.
      .replaceAll('__MERLINONLY__', stock ? '' : _kMerlinOnlyNvsets)
      .replaceAll('__RESTART__', stock ? _kRestartStock : _kRestartMerlin)
      // The table the name check asks through: stock numbers it 10 - slot, Merlin names it wgcN
      // (116 to 120). Stock's number on Merlin is an empty table, so every lookup was "Could not aim"
      // there, for the slot that started second (ID-572, 2026-11-13).
      .replaceAll('__DNSTABLE__', stock ? r'$((10 - SLOT))' : 'wgc\$SLOT')
      .replaceAll('__DOHAWK__', kDohAnswerAwk)
      .replaceAll('__DOHURL__', doh?.url ?? '')
      // Whether there is one, without its length: that line has to end within the first 7,940 bytes.
      .replaceAll('__DOHFLAG__', doh == null ? '' : '1')
      .replaceAll('__DOHHOST__', doh?.host ?? '')
      .replaceAll('__DOHIPS__', doh?.addresses ?? '')
      .replaceAll('__DOHDESC__', doh == null ? '' : dohDescription(c.dohUrl, c.dohIp))
      .replaceAll('__DOHBAD__', dohUnusableNote(c.dohUrl, c.dohIp))
      .replaceAll('__MGUARD__', kMerlinGuardScriptPath)
      .replaceAll('__BACKOFF__', buildBackoffCase())
      // What fails when the router's resolver does depends on the firmware (ID-640): see dns_wording.dart.
      .replaceAll('__RRTAIL__', DnsWording(fw).watchdogResolverTail)
      .replaceAll('__APPVER__', appVersionLabel)
      .replaceAll('__KILLSW__', stock ? _kKillSwitchStock : _kKillSwitchMerlin)
      .replaceAll('__FAULTHDR__', stock ? _kMailHdrStock : _kMailHdrMerlinText)
      .replaceAll('__FAULTCMD__', stock ? _kMailCmdStockText : _kMailCmdMerlin)
      .replaceAll('__MAILHDR__', stock ? _kMailHdrStock : _kMailHdrMerlin)
      // The email's pieces and the texts it hands them, from the same builders the test email uses (ID-885).
      .replaceAll('__EMAILFUNCS__', emailShellFunctions(c.slotIndex, l))
      .replaceAll('__MAILCMD__', stock ? _kMailCmdStock : _kMailCmdMerlin);
  return _withoutEarlyComments(fillEmailWords(script, l));
}

/// Where the part of the script that reports a damaged one ends.
const String _kFaultsEnd = '# The slots whose devices the guard protects';

/// [script] without the comments of its first part, which are for a reader of this file. That part has to end within the first
/// 7,940 bytes, where an update once cut a script short (ID-484), in every language (ID-1092). The header and the headings stay.
String _withoutEarlyComments(String script) {
  // From just after the header's last line, whose own newline stays.
  final from = script.indexOf('\n\n') + 1, to = script.indexOf(_kFaultsEnd);
  // Nor its indentation or blank lines, which a Chinese fault email needs the room of (ID-1124); there is no
  // here-document in it.
  final early = script
      .substring(from, to)
      .replaceAll(RegExp(r'^ *# (?!-- ).*\n', multiLine: true), '')
      .replaceAll(RegExp(r'^ +', multiLine: true), '')
      .replaceAll(RegExp(r'^\n', multiLine: true), '')
      .replaceAll(RegExp(r' -{4,}$', multiLine: true), '');
  return '${script.substring(0, from)}${compactLetters(early)}${script.substring(to)}';
}

// ─── Service ─────────────────────────────────────────────────────────────────────

/// Why a watchdog run's alert email failed, from the log lines that run wrote, or null if none
/// failed (ID-300). The mailer's own first line, which is the useful part: "535 5.7.8 Username and
/// Password not accepted." rather than everything after it.
String? deployEmailFailure(String runLog) {
  final lines = runLog.split('\n');
  // The two ways a run decides not to send at all (ID-328). Until build 481 only "Email FAILED" was
  // looked for, so a deploy with a malformed or missing SMTP server reported no email problem.
  final notSent = lines.lastWhere((l) => l.contains('Email not sent: '), orElse: () => '');
  if (notSent.isNotEmpty) return notSent.substring(notSent.indexOf('Email not sent: ') + 16).trim();
  if (lines.any((l) => l.contains('Email enabled but SMTP server is not configured'))) {
    return currentL10n.emailNoServer;
  }
  final line = lines.lastWhere((l) => l.contains('Email FAILED'), orElse: () => '');
  if (line.isEmpty) return null;
  final m = RegExp(r'stderr=\[(.*)\]').firstMatch(line);
  var reason = (m?.group(1) ?? '').split('|').map((p) => p.trim()).firstWhere((p) => p.isNotEmpty, orElse: () => '');
  reason = reason.replaceFirst(RegExp(r'^ERROR:\s*'), '').replaceFirst(RegExp(r'\s*For more information.*$'), '');
  return reason.isEmpty || reason == 'none' ? currentL10n.emailNoReason : reason;
}

/// Why a deploy run built and checked nothing, from the log lines it wrote, or null if it did its
/// work (ID-327). Both of these runs exit 0 - "no internet on the WAN" and "backing off" - so until
/// build 481 the app reported "Watchdog deployed" after either, with no tunnel checked, nothing
/// rebuilt and no email sent.
String? deployDidNothing(String runLog, [AppLocalizations? l]) {
  final words = l ?? currentL10n;
  if (runLog.contains('no Internet on WAN interface, exiting.')) {
    return words.didNothingWan;
  }
  if (runLog.contains('Backing off after ')) {
    return words.didNothingBackoff;
  }
  return null;
}

/// Whether a line of the UNINSTALL report says nothing was done: nothing there to remove, or left
/// alone because it is not the app's (ID-287). The report shows these apart, and a run where every
/// line is one of them does not ask for a restart.
bool uninstallStepDidNothing(String line) =>
    line.startsWith(currentL10n.uninstallNonePrefix) || line.startsWith(currentL10n.uninstallLeftPrefix);

class RouterWatchdog {
  /// Why the last [deployWatchdog]'s run built and checked nothing, or null if it did its work - for
  /// the WATCHDOG form's popup (ID-327).
  String? lastDeployDidNothing;

  final SSHClient client;
  final void Function(String, {bool isError, bool isSuccess, bool isWarning})? onLog;

  /// Interface-up polling, matching RouterSlotService's cadence. Injectable so a test does not
  /// wait on real time.
  final Duration verifyPollInterval;
  final int verifyMaxAttempts;

  RouterWatchdog(
    this.client, {
    this.onLog,
    this.verifyPollInterval = const Duration(seconds: 2),
    this.verifyMaxAttempts = 5,
  });

  /// Polls until `wgcN` is actually UP, or the attempts run out.
  ///
  /// [kUpInterfacesCommand], not `wg show interfaces` - the latter lists configured devices and
  /// says nothing about link state, so a downed interface reported as up (2026-09-09).
  ///
  /// Checks before waiting, so an interface that is already up costs nothing.
  /// Guards service calls against the router's own queue. See router_service_queue.dart: a marker
  /// left behind by a hung service makes the router discard everything sent to it afterwards, and
  /// the discard looks exactly like the command having worked.
  RouterServiceQueue get _serviceQueue => RouterServiceQueue(
        read: (cmd) => _read(cmd),
        run: (cmd) => _run(cmd),
        onLog: onLog,
        logRouter: _logRouter,
        pollInterval: verifyPollInterval,
        maxPolls: verifyMaxAttempts,
      );

  /// Waits for wgc[slot] to be up, and to STILL be up on a second look.
  ///
  /// One sighting is not evidence. Measured 2026-09-10: the app reported "wgc1 enabled" a second
  /// after `service restart_vpnc`, because it caught the interface during the restart - and then
  /// ran the deploy script against a tunnel that was on its way back down. Requiring two
  /// consecutive sightings costs one poll interval and rules that out.
  Future<bool> _awaitInterfaceUp(int slot) async {
    var seen = false;
    for (var i = 0; i < verifyMaxAttempts; i++) {
      final up = (await _read(kUpInterfacesCommand)).contains('wgc$slot');
      if (up && seen) return true;
      seen = up;
      await Future.delayed(verifyPollInterval);
    }
    // A single final sighting on the last poll counts: the alternative is reporting a working
    // tunnel as failed because the loop ran out one poll early.
    return seen && (await _read(kUpInterfacesCommand)).contains('wgc$slot');
  }

  // Run a command and return trimmed stdout (mirrors router_push.dart `_run`).
  /// Runs [cmd] and returns its **stdout only**. Throws on a non-zero exit unless [allowFailure];
  /// see router_command.dart for why writes are strict and reads are not.
  Future<String> _run(String cmd, {bool allowFailure = false}) async {
    final r = await runRouterCommand(client, cmd, allowFailure: allowFailure, onLog: onLog);
    return r.stdout;
  }

  /// A read: returns stdout and never throws, whatever the exit code.
  Future<String> _read(String cmd) => _run(cmd, allowFailure: true);

  // For [RouterOps], which holds the calls that differ by firmware (ID-451): this watchdog's own
  // command, read, and stock's boot script and its stand-ins.
  Future<String> run(String cmd) => _run(cmd);
  Future<String> read(String cmd) => _read(cmd);
  Future<void> backupOriginalS50() => _backupOriginal(kS50Path, ours: _kOurScriptSignature);
  Future<bool> writeS50(int slot, {List<String> extra = const []}) => _writeS50(slot, extra: extra);
  Future<void> writeLighttpdStub() => _writeLighttpdStub();

  /// Runs [read] over [path] only when the file exists. A file the watchdog has not created yet - no
  /// ping has succeeded, no script is deployed - is an ordinary answer, and logging it as "router
  /// command failed" alarmed people who had done nothing wrong. A file that IS there but cannot be
  /// read still fails, and still says so.
  Future<String> _readIfExists(String path, {String read = 'cat'}) =>
      _read("if [ -f '$path' ]; then $read '$path'; fi");

  /// The one way to put a file on the router: [writeRouterFile], which writes it beside the live one
  /// and renames it over only once it is whole and checked (ID-482).
  ///
  /// Chunked because dropbear refuses an exec request over [kMaxSshCommandBytes] and drops the
  /// connection. Written beside the live file because on 2026-10-29 a write straight over it was cut
  /// short when the connection dropped, and the damaged watchdog ran, and failed, for a day. Verified
  /// because a write that fails silently is worse than one that fails loudly. [what] names the file
  /// in the message the user sees.
  Future<void> _writeFile(String path, String body, {required String what}) async {
    final size = await writeRouterFile(path: path, body: body, what: what, mode: kRouterScriptMode, run: _run, read: _read);
    // "updated" rather than "written to": the boot script is rewritten on a PAUSE as well as a
    // deploy, and "written to" read as though a pause had redeployed something.
    onLog?.call(currentL10n.fileWritten(what, path, '$size'), isSuccess: true);
  }

  Future<void> _writeScript(int slot, String body) async {
    await _run(kMakeRouterAppDir);
    await _writeFile(watchdogScriptPath(slot), body, what: currentL10n.whatWatchdogScript);
  }

  /// Replaces every deployed watchdog script with this build's, and changes nothing else.
  ///
  /// The script reads its settings from NVRAM on every run, so bringing it up to date needs only the
  /// file: no tunnel is restarted, no schedule changes and no setting is rewritten. A slot is touched
  /// if its script is there, or if a watchdog cron entry names it and the script is missing (ID-486):
  /// one with settings but neither is a watchdog someone removed, not an old one. [only] narrows it to
  /// those slots, for the check at the first connection (ID-487), which also asks for guard.sh by
  /// [refreshGuard] when it is the only thing out of date. The firmware is read afresh rather than
  /// assumed, because ABOUT can be opened without ever visiting a router screen, and the Merlin script
  /// on a stock router would break the very watchdog it was meant to update. Returns the slots updated.
  ///
  /// Success and failure both go to both logs (ID-483): on 2026-10-29 a failed update reached the app
  /// alone, and only if ABOUT was still open.
  Future<List<int>> redeployScripts({Set<int>? only, bool refreshGuard = false, bool automatic = false}) =>
      _guard('update of the watchdog scripts', () async {
        final firmware = classifyFirmwareTag(await _read('nvram get 3rd-party'));
        if (firmware == null) {
          throw MsgException(Msg((l) => l.unsupportedFirmwareScripts));
        }
        final deployed = await _slotsToRedeploy(only);
        for (final slot in deployed) {
          await _writeScript(slot, buildWatchdogScript(await loadConfig(slot), firmware: firmware));
          // One sentence for both logs. The app log said only the path and its size, the router log the
          // version, so the two did not read as the same event (ID-190).
          final label = await _label(slot);
          await _logUpdated(Msg((l) => l.wdScriptUpdated(
              automatic ? 'yes' : 'no', appVersionLabel.isEmpty ? l.thisAppVersion : appVersionLabel, label)));
        }
        await _refreshGuardAfterRedeploy(firmware, deployed: deployed, refreshGuard: refreshGuard);
        return deployed;
      });

  /// Whether the Merlin guard is on the router and is not this app's.
  Future<bool> merlinGuardIsOld() async {
    final current = (await _read("cat '$kMerlinGuardScriptPath' 2>/dev/null || true")).trim();
    return current.isNotEmpty && current != kMerlinGuardScript.trim();
  }

  /// The Merlin guard, brought up to this build's when one is installed and differs from it (ID-668). The check at
  /// the first connection reads watchdog scripts and stock's guard.sh, and used to refresh the Merlin guard only
  /// as a side effect of updating a watchdog script, so a router with the guard and no watchdog kept an old one
  /// after the app was updated. Nothing is written when there is no guard: a router that never had one is not
  /// given one here. True when it was replaced.
  Future<bool> refreshMerlinGuardIfInstalled() => _guard('update of the Merlin guard', () async {
        if (!await merlinGuardIsOld()) return false;
        // The guard's install says in both logs that it replaced the copy (ID-675).
        await _merlinGuard.ensure(quiet: true);
        return true;
      });

  /// The guard and the boot hook that restores it came with 460. A router updated from an older build
  /// has neither until something writes them, and a script update is what the user is prompted for.
  Future<void> _refreshGuardAfterRedeploy(RouterFirmware firmware,
      {required List<int> deployed, required bool refreshGuard}) async {
    final merlin = firmware == RouterFirmware.merlin;
    if (merlin ? deployed.isEmpty : (deployed.isEmpty && !refreshGuard)) return;
    final (file, path, body) = merlin
        ? ('merlin-guard.sh', kMerlinGuardScriptPath, kMerlinGuardScript)
        : ('guard.sh', kGuardScriptPath, kGuardScript);
    final wasCurrent = (await _read("cat '$path' 2>/dev/null || true")).trim() == body.trim();
    // The guard's install says in both logs when it replaces the copy on the router (ID-675).
    if (merlin) {
      await _merlinGuard.ensure(quiet: true);
    } else {
      await _guardService.ensure();
      await _refreshS50();
    }
    // A copy already this build's is not replaced, so nothing else says it was looked at (ID-700).
    if (wasCurrent) {
      await _logUpdated(
          Msg((l) => l.guardChecked(file, appVersionLabel.isEmpty ? l.versionThisApps : l.versionOf(appVersionLabel))));
    }
  }

  /// The slots [redeployScripts] touches: [only]'s valid ones, or each whose script is there or
  /// that a watchdog cron entry names.
  Future<List<int>> _slotsToRedeploy(Set<int>? only) async {
    if (only != null) return only.where((s) => s >= 1 && s <= 5).toList()..sort();
    final probes = [
      for (var s = 1; s <= 5; s++) "{ [ -s '${watchdogScriptPath(s)}' ] || cru l 2>/dev/null | grep -qw watchdog_wgc$s; } && echo $s"
    ].join('; ');
    return RegExp(r'\d+').allMatches(await _read('$probes; true')).map((m) => int.parse(m.group(0)!)).toList();
  }

  Future<void> _logUpdated(Msg updated) async {
    onLog?.call('${updated.shown}.', isSuccess: true);
    await _logRouter(updated.english);
  }

  /// [_logRouter] for a line that must not stop what follows: one the router can't take now is
  /// kept, and written at the next connection (ID-483).
  Future<void> logRouterQuietly(String msg) async {
    try {
      // Bounded: on a connection that has gone without closing, a command can wait for minutes, and
      // the screen with it.
      await _logRouter(msg).timeout(const Duration(seconds: 15));
    } catch (_) {
      keepForRouterLog(msg);
    }
  }

  /// Writes the router log lines kept while the router couldn't be reached, oldest first, each with
  /// the time it happened. Those that still can't be written stay kept.
  Future<void> flushKeptRouterLog() async {
    while (_keptRouterLog.isNotEmpty) {
      final line = _keptRouterLog.first;
      try {
        await _logRouter(line);
      } catch (_) {
        return;
      }
      _keptRouterLog.removeAt(0);
    }
  }

  FailClosedGuard get _guardService => FailClosedGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog);

  MerlinGuard get _merlinGuard => MerlinGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog);

  /// Rewrites S50downloadmaster from this build's template, keeping the cru lines it already holds.
  /// Only a copy the app wrote is touched; the router's own script, or none at all, is left alone.
  Future<void> _refreshS50() async {
    final existing = await _read("cat '$kS50Path' 2>/dev/null");
    if (!existing.contains(_kOurScriptSignature)) return;
    await _guardService.install();
    final rebuilt = buildS50Script(extractS50CruLines(existing));
    if (rebuilt.trim() == existing.trim()) return;
    await _writeFile(kS50Path, rebuilt, what: currentL10n.whatBootScript);
  }

  Future<String> _runHeredoc(String cmd, String path) async {
    try {
      return await _run(cmd).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw MsgException(Msg((l) => l.writeTimeout(path)));
    }
  }

  // The slot's stored description, used to keep the stock clientlist row named.
  Future<String?> _descFor(int slot) async {
    final desc = (await _read('nvram get wgc${slot}_desc')).trim();
    return desc.isEmpty ? null : desc;
  }

  // 'wgcN:<description>' for log lines; cached, since a service instance serves one action.
  final Map<int, String> _labelCache = {};
  Future<String> _label(int slot) async => _labelCache[slot] ??= await fetchSlotLabel(slot, _run);

  // Best-effort native syslog entry on the router.
  Future<void> _logRouter(String msg) async => _run(buildLoggerCommand(msg));

  /// [action], which the router log names in English, as the app log names it.
  static String _actionName(String action) =>
      {
        'update of the watchdog scripts': currentL10n.actUpdateScripts,
        'update of the Merlin guard': currentL10n.actUpdateGuard,
        'deploy': currentL10n.actDeploy,
        'enable VPN slot': currentL10n.actEnableSlot,
        'disable VPN slot': currentL10n.actDisableSlot,
        'uninstall from router': currentL10n.actUninstall,
        'disable watchdog': currentL10n.actDisableWatchdog,
        'enable watchdog': currentL10n.actEnableWatchdog,
        'disable': currentL10n.actDisable,
        'test email': currentL10n.actTestEmail,
      }[action] ??
      action;

  // Wraps a mutating action so failures are surfaced to the app log AND the router syslog.
  Future<T> _guard<T>(String action, Future<T> Function() body) async {
    try {
      return await body();
    } catch (e) {
      // Dart's own "Exception: " prefix is noise in a sentence written for the user (2026-10-01).
      final said = e.toString().replaceFirst(RegExp(r'^Exception: '), '');
      onLog?.call(currentL10n.watchdogActionFailed(_actionName(action), plainError(e)), isError: true);
      // The session reconnects once on its own. If the router still can't be reached, the line is
      // kept and written at the next connection, with the time it happened (ID-483): on 2026-10-29
      // a failed update was dropped here, and the router's log never said anything about it.
      await logRouterQuietly('ERROR during $action: $said');
      rethrow;
    }
  }

  Future<bool> isMerlinRouter() async => (await _read('nvram get 3rd-party')) == 'merlin';

  /// Deletes the router's copy of PIA's CA certificate. The watchdog's next rebuild writes its own copy again (ID-927).
  ///
  /// Returns true if a file was there to delete. The test is done on the router in one command:
  /// two round trips could disagree, and `rm -f` alone cannot tell "removed" from "never there".
  Future<bool> deleteCachedPiaCert() async {
    final out = await _run("[ -f '$kPiaCaCertPath' ] && rm -f '$kPiaCaCertPath' && echo DELETED || echo ABSENT");
    final deleted = out.contains('DELETED');
    onLog?.call(deleted ? currentL10n.certDeleted(kPiaCaCertPath) : currentL10n.certNone,
        isSuccess: deleted);
    // The router's own log records it too, like every other change the app makes there (ID-046).
    if (deleted) await _logRouter("Cached PIA certificate deleted from the app; the watchdog's next rebuild writes its own copy again");
    return deleted;
  }

  /// Deletes the router's copy of the last PIA server list that passed (ID-325), and its date.
  ///
  /// Returns true if there was one to delete, read back in the same command, and throws if it is
  /// still there. The next watchdog rebuild whose list passes keeps a new one; until then a list that
  /// fails has nothing to fall back on, and is refused.
  Future<bool> deleteCachedServerList() async {
    final out = await _run("if [ -f '$kPiaServerListPath' ]; then rm -f '$kPiaServerListPath' '$kPiaServerListDatePath'; "
        "[ -f '$kPiaServerListPath' ] && echo STILL || echo DELETED; else rm -f '$kPiaServerListDatePath'; echo ABSENT; fi");
    if (out.contains('STILL')) throw MsgException(Msg((l) => l.listStillThere(kPiaServerListPath)));
    final deleted = out.contains('DELETED');
    onLog?.call(deleted ? currentL10n.listDeleted(kPiaServerListPath) : currentL10n.listNone,
        isSuccess: deleted);
    if (deleted) {
      await _logRouter('Cached PIA server list deleted from the app; the next list that passes its signature check is kept');
    }
    return deleted;
  }

  // Merlin ships jq on $PATH; on stock it lives under /jffs/cfg-pia-wg, put there by the app's own
  // installer (README, "Prerequisites & requirements").
  Future<bool> isJqInstalled() async =>
      isStockFirmware ? (await _run("[ -x '$kStockJqPath' ] && echo 1 || echo 0")) == '1' : (await _read('which jq')).isNotEmpty;

  /// True when stock has the init directory the app's boot persistence depends on.
  ///
  /// **Merlin always passes**: it has `/jffs/scripts/services-start` and needs nothing here
  /// (ARCHITECTURE 4.1.4; the app switches the custom-scripts partition on itself).
  ///
  /// On stock the directory comes from Download Master, and without it a watchdog is not durable.
  /// Which way that fails depends on the router, and neither is any use to the person in front of
  /// it: with no `/opt/etc/init.d` at all the script write fails and reports a byte-count mismatch
  /// that reads like a full filesystem, and with the directory present but no working Download
  /// Master the write succeeds, cron installs, and nothing runs it at the next boot. Checking
  /// first turns both into one sentence the user can act on.
  Future<bool> isBootPersistenceReady() => routerOps().bootPersistenceReady(this);

  // Ensures the watchdog script has somewhere to live. jffs2_scripts / jffs2_on are a Merlin
  // custom-scripts feature; on stock only the directory matters (ARCHITECTURE 4.1.4).
  Future<void> enableJffsScripts() async {
    if (isStockFirmware) {
      // The app's own directory holds the watchdog script; /jffs/scripts is Merlin's hook
      // directory and stock has no use for it.
      await _run(kMakeRouterAppDir);
      return;
    }
    final scripts = await _read('nvram get jffs2_scripts');
    final on = await _read('nvram get jffs2_on');
    if (scripts == '1' && on == '1') return;
    await _run('nvram set jffs2_scripts=1');
    await _run('nvram set jffs2_on=1');
    await _run('nvram commit');
  }

  // Writes the per-slot watchdog NVRAM + global PIA creds (and optionally wgcN_desc), then commits.
  // Called only by deployWatchdog, the single create-or-update path.
  Future<void> _writeWatchdogNvram(WatchdogConfig config, {String? desc}) async {
    for (final e in config.toNvram().entries) {
      await _run('nvram set ${e.key}=${shellSingleQuote(e.value)}');
    }
    // The slot's own DNS (ID-126). Written here because the watchdog form is the only path that
    // builds a slot without MANAGE CREATE, and a slot with no DNS gets no VPN_FUSION redirect - so
    // a device pinned to it sends its traffic through the tunnel and its lookups over the WAN.
    // Empty leaves whatever is there alone, so a slot built in MANAGE keeps its own choice.
    if (config.slotDns.trim().isNotEmpty) {
      await _run('nvram set wgc${config.slotIndex}_dns=${shellSingleQuote(config.slotDns.trim())}');
    }
    await _run('nvram set cfg_pia_wg_user=${shellSingleQuote(config.piaUsername.trim())}');
    await _run('nvram set cfg_pia_wg_password=${shellSingleQuote(config.piaPassword)}');
    if (desc != null && desc.isNotEmpty) {
      await _run('nvram set wgc${config.slotIndex}_desc=${shellSingleQuote(slotDescFor(desc))}');
      // Stock reads the region name from vpnc_clientlist, not wgcN_desc. Without this row a
      // watchdog-created slot reads as unconfigured, and the slot modal greys out everything
      // except CREATE - including VIEW ROUTER WATCHDOG LOG.
      await RouterSlotService(client).writeVpncProfile(config.slotIndex, desc: slotDescFor(desc));
      // Named by the new region from here on. The name was remembered from before, so a region change
      // logged "pia-aus_perth" from the router and "pia-nz" from this cache in the same run (ID-224).
      _labelCache[config.slotIndex] = slotLabel(config.slotIndex, slotDescFor(desc));
    }
    await _run('nvram commit');
  }

  /// Why the router can't use [config]'s encrypted DNS, from one real lookup through it, or null
  /// when it can or none is set (ID-612). The form asks before SAVE & DEPLOY writes anything: a
  /// server the router can't reach, or can't speak to, used to be saved and to fail on every run.
  Future<String?> dohProblem(WatchdogConfig config) async {
    final doh = dohEndpoint(config.dohUrl, config.dohIp);
    if (doh == null) return null;
    return dohCheckProblem(dohDescription(config.dohUrl, config.dohIp), await _read(dohCheckCommand(doh)));
  }

  /// Whether saving [newDns] as [slot]'s DNS servers means restarting it (ID-609): the slot is
  /// running, and the servers differ from the ones it has. Both firmwares build a slot's DNS redirect
  /// only as the slot starts, so a running tunnel left alone keeps sending its devices to the old
  /// servers while `wgcN_dns` names the new ones (seen on Merlin 388.13_0, 2026-11-15). An empty
  /// field changes nothing, and a stopped slot reads its servers when it starts. The form asks this
  /// before SAVE & DEPLOY, to say the tunnel restarts; the deploy asks it again.
  Future<bool> dnsChangeRestartsSlot(int slot, String newDns) async {
    if (newDns.trim().isEmpty) return false;
    if (!(await _read(kUpInterfacesCommand)).contains('wgc$slot')) return false;
    return normaliseAddressList(newDns) != normaliseAddressList(await _read('nvram get wgc${slot}_dns'));
  }

  // The single CREATE/EDIT path: persist the watchdog params, enable the VPN slot, then deploy
  // every runtime artifact (script, both cron jobs, services-start persistence) and run the script
  // once so the watchdog is live immediately rather than at its next scheduled interval.
  //
  // Concurrent watchdogs are allowed, so this no longer tears down the other slots. How many may
  // run at once is a firmware limit (vpnc_max_conn on stock), enforced by the caller before it
  // gets here - the same gate the MANAGE ENABLE path applies.
  /// Deploys [config], and puts the slot back as it was if any of it fails (ID-121).
  ///
  /// MANAGE CREATE has always been transactional; this was not. It writes the slot's keys, adds the
  /// profile row, sets the slot enabled and schedules the checks BEFORE running the script, and a
  /// region change blanks the old server's keys first - so an abort left a slot the app read as
  /// configured while the router's own web interface showed nothing at all (ID-096). The two views
  /// now agree, because on a failure there is nothing half-written left to disagree about.
  ///
  /// On a slot that already had a tunnel, what is deliberately NOT rolled back is the SCHEDULE. On
  /// 2026-09-17 it was the scheduled check that finished the build after a reboot; taking it away
  /// would remove the retry that rescued the deploy. The watchdog settings and the shared PIA login
  /// stay for the same reason - the retry needs them.
  ///
  /// On a slot that was EMPTY, the whole deploy is undone, watchdog and PIA login included: the
  /// clean-up removes the description the watchdog takes its region from, so a retry there could
  /// never work (2026-10-01).
  ///
  /// Returns why the deploy's alert email could not be sent, or null when it was sent or none was
  /// due (ID-300): the deploy itself worked either way, and only the router's log said so.
  Future<String?> deployWatchdog(WatchdogConfig config, {String? desc}) => _guard('deploy', () async {
        await enableJffsScripts();
        // Both read before the NVRAM write replaces the description. A slot that is already up and
        // keeps its region needs no restart. A changed region is a rebuild: the running tunnel belongs
        // to the old region, so it is cleared first and the deploy run below builds the new one.
        final slot = config.slotIndex;
        final regionChanged = desc != null && desc.isNotEmpty && slotDescFor(desc) != await _read('nvram get wgc${slot}_desc');
        final up = (await _read(kUpInterfacesCommand)).contains('wgc$slot');
        // A running slot that keeps its region but changes its DNS servers is restarted, or its
        // devices go on being sent to the old ones (ID-609). A rebuild starts the slot anyway.
        final dnsRestart = !regionChanged && await dnsChangeRestartsSlot(slot, config.slotDns);
        // Taken before anything is written, and after the reads above, which need the slot as
        // it is now.
        final before = await _snapshotSlot(slot);
        // The watchdog's own settings, for a save that fails before its schedule is written. They
        // went in first and stayed, and settings with no schedule is what the app shows as PAUSED,
        // under an error saying the watchdog "stays scheduled" (ID-196).
        final settingsBefore = {
          for (final f in kWatchdogSlotNvramFields) 'wgc${slot}_$f': await _read('nvram get wgc${slot}_$f'),
        };
        // The PIA login every watchdog shares, which the write below replaces. A deploy onto an
        // empty slot that fails puts it back: otherwise the password stayed on a router with no
        // watchdog, or a login typed into a failed deploy replaced the one the others use. Held in
        // memory only; the log filter keeps it out of the app log.
        final loginBefore = {
          for (final k in ['cfg_pia_wg_user', 'cfg_pia_wg_password']) k: await _read('nvram get $k'),
        };
        final progress = _DeployProgress();
        try {
          await _deploySteps(config, desc, progress, regionChanged: regionChanged, up: up, dnsRestart: dnsRestart);
        } catch (e) {
          throw await _undoFailedDeploy(config, e, progress, before: before, settingsBefore: settingsBefore, loginBefore: loginBefore);
        }
        return _reportDeploy(config, progress);
      });

  /// SAVE & DEPLOY's steps, [progress] recording how far they got for [_undoFailedDeploy].
  Future<void> _deploySteps(WatchdogConfig config, String? desc, _DeployProgress progress,
      {required bool regionChanged, required bool up, bool dnsRestart = false}) async {
    final slot = config.slotIndex;
    if (regionChanged) await _clearForRebuild(slot, running: up, region: desc!);
    await _writeWatchdogNvram(config, desc: desc);
    await enableVpnSlot(slot, alreadyUp: !regionChanged && up, rebuilding: regionChanged, restarting: dnsRestart);
    if (dnsRestart) await _restartForNewDns(slot);
    await _writeScript(config.slotIndex, buildWatchdogScript(config));
    // On Merlin, the app's guard tidies each tunnel's table as it starts, so the name check asks
    // through this tunnel and not another one's copied route (ID-572).
    await (isStockFirmware ? _guardService.ensure() : _merlinGuard.ensure(quiet: true));
    await _run(buildCronCheckLine(config.slotIndex, config.cronIntervalMinutes));
    await _run(buildCronRotateLine(config.slotIndex));
    progress.scheduled = true;
    await _ensureServicesStart(config.slotIndex, config.cronIntervalMinutes);
    onLog?.call(currentL10n.settingsSaved(await _label(config.slotIndex)), isSuccess: true);
    await _run(kSeedCountersCommand);
    await _logRouter('Running ${watchdogScriptPath(config.slotIndex)} deploy');
    // Where the log stands, so what this run writes can be read back on its own.
    final logFile = '/tmp/watchdog_wgc$slot.log';
    final linesBefore = int.tryParse((await _read("wc -l < $logFile 2>/dev/null || echo 0")).trim()) ?? 0;
    // A deploy is the user asking for a run now: a backoff left by earlier failures would make
    // this one exit at once, having done nothing (ID-327).
    await _read('rm -f /tmp/watchdog_backoff_wgc$slot');
    // `deploy` makes this run report itself as a deployment rather than a re-configuration,
    // and makes it email even when it finds the tunnel already healthy.
    await _run('${watchdogScriptPath(config.slotIndex)} deploy');
    final runLog = await _read('tail -n +${linesBefore + 1} $logFile 2>/dev/null');
    progress.emailProblem = deployEmailFailure(runLog) ?? '';
    progress.didNothing = deployDidNothing(runLog);
    progress.didNothingEnglish = deployDidNothing(runLog, englishL10n);
  }

  /// Restarts [slot] so the DNS servers just written reach its devices (ID-609), the way EDIT's SAVE
  /// restarts a slot and with its checks: the interface back, on the same peer, with a handshake.
  Future<void> _restartForNewDns(int slot) async {
    final label = await _label(slot);
    onLog?.call(currentL10n.newDnsRestarting(label));
    await _logRouter('$label DNS servers changed; restarting it so its devices use them');
    await RouterSlotService(client, onLog: onLog, verifyPollInterval: verifyPollInterval, verifyMaxAttempts: verifyMaxAttempts)
        .restartSlot(slot);
  }

  /// A failed SAVE & DEPLOY, put back as far as it can be, and the error saying what failed and what was
  /// done about it.
  Future<Exception> _undoFailedDeploy(WatchdogConfig config, Object e, _DeployProgress progress,
    {required ({Map<String, String>? keys, String? vpnc}) before,
    required Map<String, String> settingsBefore,
    required Map<String, String> loginBefore}) async {
    final slot = config.slotIndex;
    final hadWatchdog = (settingsBefore['wgc${slot}_wd_check_interval'] ?? '').isNotEmpty;
    // A slot that was EMPTY goes back to empty, and its watchdog with it. Keeping the schedule
    // is what rescued a slot that had a tunnel to go back to (2026-09-17), but the clean-up
    // below deletes the description the watchdog takes its region from, so on an empty slot
    // the retry could never build anything: it failed every five minutes and emailed, on a
    // slot the app couldn't delete (2026-10-01).
    final emptied = before.keys == null;
    if (emptied && progress.scheduled) {
      await _removeWatchdogArtifacts(slot);
      progress.scheduled = false;
    }
    if (!progress.scheduled) await _restoreWatchdogSettings(settingsBefore);
    if (emptied) await _restoreWatchdogSettings(loginBefore);
    final undone = await _restoreSlot(slot, before);
    var cause = e is MsgException ? e.msg : Msg.both(() => plainError(e).trim());
    // When it was the watchdog's first run that failed, its own log says why in plain words:
    // "router command failed (exit 1): /jffs/cfg-pia-wg/watchdog_wgc3.sh deploy" said nothing
    // the user could act on (2026-10-01).
    if (cause.english.contains('${watchdogScriptPath(config.slotIndex)} deploy')) {
      final err = (await _read("grep 'ERROR: ' /tmp/watchdog_wgc$slot.log 2>/dev/null | tail -1 | cut -c21-"))
          .trim()
          .replaceFirst(RegExp(r'^ERROR: '), '');
      // Its first sentence only: the rest ("the watchdog will try again") is the run's view,
      // and whether it does try again is decided below.
      if (err.isNotEmpty) {
        final why = err.split('. ').first.replaceFirst(RegExp(r'\.$'), '');
        cause = Msg((l) => l.firstRunFailed(why));
      }
    }
    // Names the cause AND what was done about it: a failure that silently leaves a router in
    // an unknown state is the thing this whole item is about.
    final scheduled = progress.scheduled, minutes = config.cronIntervalMinutes;
    final watchdog = Msg((l) => switch ((scheduled, hadWatchdog, emptied)) {
          (true, _, _) => l.staysScheduled(minutes),
          (_, true, _) => l.settingsPutBack,
          (_, _, true) => l.noWatchdogSetUpRetry,
          _ => l.noWatchdogSetUp,
        });
    return MsgException(Msg((l) => '${cause.text(l)} ${undone.text(l)} ${watchdog.text(l)}'));
  }

  /// What a SAVE & DEPLOY that finished says: scheduled but not proved, deployed, or deployed with its
  /// alert email failing, which is returned for the form to show.
  Future<String?> _reportDeploy(WatchdogConfig config, _DeployProgress progress) async {
    onLog?.call(currentL10n.ran(watchdogScriptPath(config.slotIndex)), isSuccess: true);
    lastDeployDidNothing = progress.didNothing;
    if (progress.didNothing != null) {
      // Scheduled, but not proved: say so rather than "deployed" (ID-327).
      await _logRouter('Watchdog scheduled for ${await _label(config.slotIndex)}, but ${progress.didNothingEnglish}');
      onLog?.call(
          currentL10n.scheduledButNothing(await _label(config.slotIndex), progress.didNothing!, config.cronIntervalMinutes),
          isWarning: true);
      return null;
    }
    await _logRouter(
        'Watchdog deployed for ${await _label(config.slotIndex)} (check interval is ${config.cronIntervalMinutes}m)');
    onLog?.call(currentL10n.deployed(await _label(config.slotIndex)), isSuccess: true);
    if (progress.emailProblem.isEmpty) return null;
    onLog?.call(currentL10n.deployEmailNotSent(progress.emailProblem), isError: true);
    return progress.emailProblem;
  }

  /// Takes away what a deploy added for [slot]'s watchdog: its two schedule entries, its lines in
  /// the boot hook, its script and its files in /tmp. Settings are the caller's to put back. Best
  /// effort, as [_restoreSlot] is: the caller is already reporting a failure.
  Future<void> _removeWatchdogArtifacts(int slot) async {
    try {
      await _run('cru d watchdog_wgc$slot', allowFailure: true);
      await _run('cru d watchdog_log_rotate_wgc$slot', allowFailure: true);
      await _removeCronPersistence(slot);
      await _run('rm -f ${watchdogScriptPath(slot)} /tmp/watchdog_backoff_wgc$slot /tmp/watchdog_unsent_wgc$slot '
          '/tmp/watchdog_last_ping_success_wgc$slot');
      await _logRouter('Deploy failed; the watchdog for wgc$slot removed, as the slot was empty');
    } catch (_) {
      onLog?.call(currentL10n.couldNotRemoveWatchdog(slot), isError: true);
    }
  }

  /// Puts the watchdog's settings back as [before] held them, unsetting any that were empty (ID-196).
  /// Best effort, as [_restoreSlot] is: the caller is already reporting the failure.
  Future<void> _restoreWatchdogSettings(Map<String, String> before) async {
    try {
      for (final e in before.entries) {
        await _run(e.value.isEmpty ? 'nvram unset ${e.key}' : 'nvram set ${e.key}=${shellSingleQuote(e.value)}',
            allowFailure: true);
      }
    } catch (_) {
      onLog?.call(currentL10n.settingsNotPutBack, isError: true);
    }
  }

  /// The slot's tunnel configuration as it stands, for [_restoreSlot] to put back (ID-121).
  ///
  /// Null keys mean the slot was EMPTY, which is a state worth restoring exactly: a deploy onto an
  /// empty slot that fails has to leave an empty slot, not a shell of one.
  Future<({Map<String, String>? keys, String? vpnc})> _snapshotSlot(int slot) async {
    final keys = <String, String>{};
    for (final key in slotKeysFor(routerFirmware)) {
      keys['wgc${slot}_$key'] = await _read('nvram get wgc${slot}_$key');
    }
    final vpnc = isStockFirmware ? await _read('nvram get vpnc_clientlist') : null;
    // On stock a slot built in the router's own web interface has no `desc` mirror, so the
    // clientlist row is what says it exists.
    final occupied = (keys['wgc${slot}_desc'] ?? '').isNotEmpty ||
        (vpnc != null && parseVpncClientlist(vpnc).any((r) => r.slot == slot));
    return (keys: occupied ? keys : null, vpnc: vpnc);
  }

  /// Puts [slot] back to [before], and returns the sentence describing what it did.
  ///
  /// Best effort by design: the caller is already reporting a failure, and a restore that itself
  /// fails must say so rather than replace the original cause.
  Future<Msg> _restoreSlot(int slot, ({Map<String, String>? keys, String? vpnc}) before) async {
    // Named as it was, since that is what it is being put back to (ID-224).
    final previous = before.keys?['wgc${slot}_desc'] ?? '';
    final label = previous.isEmpty ? await _label(slot) : slotLabel(slot, previous);
    if (previous.isNotEmpty) _labelCache[slot] = label;
    try {
      if (before.keys != null) {
        onLog?.call(currentL10n.puttingBack(label), isError: true);
        for (final entry in before.keys!.entries) {
          await _run('nvram set ${entry.key}=${shellSingleQuote(entry.value)}');
        }
        if (before.vpnc != null) await _run('nvram set vpnc_clientlist=${shellSingleQuote(before.vpnc!)}');
        await _run('nvram commit');
        await _logRouter('Deploy failed; $label restored to its previous configuration');
        return Msg((l) => l.leftAsItWas(slot));
      }
      onLog?.call(currentL10n.clearingHalfBuilt(slot), isError: true);
      // The deploy enabled the slot, so the firmware brought its interface up; clearing the keys and
      // the profile row left that interface running with nothing behind it, which MANAGE rightly
      // showed as "up, no answer" (2026-10-01). DELETE stops it first, while the row the stop
      // command finds the slot by is still there, waits for it to go, then clears the keys, the row
      // and the firmware's runtime keys. The lines below are the backstop if it couldn't.
      try {
        await RouterSlotService(client, onLog: onLog, verifyPollInterval: verifyPollInterval, verifyMaxAttempts: verifyMaxAttempts)
            .deleteSlot(slot, requireGuard: false);
      } catch (e) {
        onLog?.call(currentL10n.couldNotStopClearing(slot, plainError(e)), isWarning: true);
      }
      for (final key in slotKeysFor(routerFirmware)) {
        await _run('nvram unset wgc${slot}_$key', allowFailure: true);
      }
      if (before.vpnc != null) await _run('nvram set vpnc_clientlist=${shellSingleQuote(before.vpnc!)}');
      await _run('nvram commit');
      _labelCache.remove(slot);
      await _logRouter('Deploy failed; wgc$slot cleared back to empty');
      return Msg((l) => l.clearedBack(slot));
    } catch (_) {
      onLog?.call(currentL10n.putBackCritical(slot), isError: true);
      return Msg((l) => l.notPutBack(slot));
    }
  }

  /// Leaves [slot] as the empty-slot watchdog shortcut finds it, so the deploy run builds it on [region].
  ///
  /// A region change is a rebuild, not an edit. New settings never reach an interface that is already
  /// up, and the script's deploy run leaves a tunnel with a recent handshake alone - so the old server
  /// kept running under the new region's name, the fault CREATE had (measured 2026-09-14). Restarting
  /// does not help either: it reloads the old server's keys. So a running tunnel is stopped, waiting
  /// for the interface to go (on stock `restart_vpnc` alone leaves it up), and the old server's keys
  /// and endpoint are blanked so nothing can bring it back before the deploy run rebuilds the slot.
  Future<void> _clearForRebuild(int slot, {required bool running, required String region}) async {
    final label = await _label(slot);
    if (running) {
      onLog?.call(currentL10n.stoppingForRebuild(label, region));
      await RouterSlotService(client, onLog: onLog, verifyPollInterval: verifyPollInterval, verifyMaxAttempts: verifyMaxAttempts)
          .disableSlot(slot);
    }
    for (final key in const ['priv', 'ppub', 'ep_addr']) {
      await _run("nvram set wgc${slot}_$key=''");
    }
    await _logRouter('Cleared $label so its watchdog rebuilds it on $region');
  }

  // Enables the underlying WireGuard slot.
  //
  // [alreadyUp] is a deploy onto a tunnel that is running on the region it keeps. The flags are still
  // written, so the router and this app both read the slot as enabled, but no service call is made.
  // On stock that call is `restart_vpnc`, which rebuilds VPN routing for every tunnel: measured
  // 2026-09-13, adding a watchdog to an already-running wgc4 ran it.
  //
  // [rebuilding] is a slot `_clearForRebuild` has just emptied. It takes the full enable - the same
  // sequence the empty-slot shortcut has always used, VPN Fusion's setup on stock included - but
  // does not wait for an interface: there are no keys to bring one up until the deploy run writes them.
  //
  // [restarting] is an [alreadyUp] slot the deploy restarts next, for new DNS servers (ID-609): the
  // flags are written the same way, and it isn't said to have been left running.
  Future<void> enableVpnSlot(int slot, {bool alreadyUp = false, bool rebuilding = false, bool restarting = false}) =>
      _guard('enable VPN slot', () async {
        final slots = RouterSlotService(client, onLog: onLog);
        await _run('nvram set wgc${slot}_enable=1');
        // Stock shows a profile as connected from its clientlist flag, not wgcN_enable - and the
        // row has to exist before the service call, since vpnc_unit is that row's index.
        await slots.writeVpncProfile(slot, desc: await _descFor(slot), active: true);
        await _run('nvram commit');
        if (alreadyUp && restarting) return;
        if (alreadyUp) {
          await _logRouter('${await _label(slot)} is already up; its tunnel was left running');
          onLog?.call(currentL10n.alreadyUpLeft(await _label(slot)), isSuccess: true);
          return;
        }
        // Same calls MANAGE makes, so a watchdog-managed tunnel comes up the same way as a
        // hand-enabled one, and through the router's service queue on both firmwares.
        await routerOps().startSlot(slots, slot, queued: true);
        if (rebuilding) {
          await _logRouter('Enabled ${await _label(slot)}; its watchdog builds the tunnel next');
          onLog?.call(currentL10n.enabledWatchdogBuilds(await _label(slot)), isSuccess: true);
          return;
        }
        // `notify_rc` queues the service call and returns at once, so the interface is NOT up
        // when this returns. deployWatchdog used to exec the script about a second later, which
        // found "Interface wgcN is down or absent" and performed a full reconfigure - a needless
        // PIA token and addKey on every single deploy. MANAGE's enableSlot has always waited.
        final up = await _awaitInterfaceUp(slot);
        await _logRouter('Enabled ${await _label(slot)} via watchdog interface');
        if (up) {
          onLog?.call(currentL10n.slotEnabled(await _label(slot)), isSuccess: true);
        } else {
          // Not fatal: the script's own check rebuilds the tunnel, which is what it is for.
          onLog?.call(currentL10n.enabledNotUp(await _label(slot)), isError: true);
        }
      });

  // Disables the underlying WireGuard slot (mirrors RouterSlotService.disableSlot). Clearing
  // the enable flag matters as much as stopping the service: without it the slot comes back on
  // the next start_vpnrouting0 or reboot.
  Future<void> disableVpnSlot(int slot) => _guard('disable VPN slot', () => _disableVpnSlot(slot));

  // Unguarded body, so stopWatchdog can reuse it without nesting _guard (which would log the
  // same failure twice).
  Future<void> _disableVpnSlot(int slot) async {
    final slots = RouterSlotService(client, onLog: onLog);
    await _run('nvram set wgc${slot}_enable=0');
    await slots.writeVpncProfile(slot, active: false);
    await _run('nvram commit');
    await routerOps().stopSlot(slots, slot);
    await _logRouter('Disabled ${await _label(slot)}');
    onLog?.call(currentL10n.slotDisabled(await _label(slot)), isSuccess: true);
  }

  // True for any cru line belonging to [slot], on either firmware.
  static bool _cruLineForSlot(String line, int slot) =>
      line.contains('watchdog_wgc$slot ') || line.contains('watchdog_log_rotate_wgc$slot ');

  // Makes the two cron entries survive a reboot, wherever this firmware keeps them (RouterOps).
  Future<void> _ensureServicesStart(int slot, int intervalMin) => routerOps().persistSchedule(this, slot, intervalMin);

  /// A line that appears in the app's copy of an init script and never in the router's own, so a
  /// backup is only ever taken of the ORIGINAL.
  /// The header BOTH replacement scripts carry, so "is this ours?" is one question with one
  /// answer. Added to `S50downloadmaster` in 428: it previously had to be recognised by its
  /// REPLACEMENT markers, which meant the uninstall could not tell the router's own script from
  /// ours after a restore and deleted the original on a second run. Reported 2026-09-10.
  static const String _kOurScriptSignature = 'auto-generated by cfg-pia-wg';

  /// Copies an init script to `<path>.old` before the app replaces it, once and only once.
  ///
  /// Three guards, and each one matters. The file has to EXIST - on a router where it does not,
  /// there is nothing to preserve and an empty `.old` would be restored over a working setup by
  /// the uninstall feature. `.old` must not already exist, or a second deploy would overwrite a
  /// good backup. And the file must not already be OURS, or the backup would preserve the app's
  /// own script as though it were the router's; if `.old` is missing at that point the original is
  /// already gone, and writing a false one is worse than admitting there is none.
  ///
  /// Best-effort. A router that will not take the copy still gets a working watchdog, and failing
  /// the deploy over a backup would trade the feature for the ability to undo it.
  Future<void> _backupOriginal(String path, {required String ours}) async {
    final backup = originalScriptBackupPath(path);
    final result = await _read("[ -f '$path' ] && [ ! -f '$backup' ] && "
        "! grep -q '$ours' '$path' && cp -p '$path' '$backup' && echo SAVED || echo SKIP");
    if (result.contains('SAVED')) {
      onLog?.call(currentL10n.originalSaved(path.split('/').last, backup.split('/').last), isSuccess: true);
      await _logRouter('Original ${path.split('/').last} saved as $backup');
    }
  }

  /// Puts the router back the way the app found it, and reports what it actually did.
  ///
  /// Three steps, in this order: restore each init script the app took over from its `.old` copy,
  /// then remove the app's own directory. Restoring first means that if the directory removal
  /// fails, the boot scripts are already back - the reverse order could leave a router with no
  /// init script AND the app's files still on it.
  ///
  /// A missing `.old` is not an error. It means the original was already gone before the app ever
  /// wrote a backup - true for anyone who installed before 419 - so the app's own copy is removed
  /// instead of being left behind pretending to be the router's. Each step reports which of the
  /// two happened, because "restored yours" and "removed ours" are different outcomes and the user
  /// is entitled to know which they got.
  ///
  /// Deliberately does NOT touch cron entries, NVRAM or the tunnels. Those belong to the watchdog
  /// and the slots, which have their own DELETE; an uninstall that silently tore down a working VPN
  /// would be a much bigger action than the button says.
  Future<List<String>> uninstallFromRouter() => _guard('uninstall from router', () async {
        // In this order: every schedule first, so nothing puts back what the later steps take away.
        final done = [await _uninstallSchedules(), ...await _uninstallGuard(), ...await _uninstallInitScripts()];
        // Every slot's schedule for the next boot, where the firmware keeps it. Left there, the next
        // boot put it back, pointing at scripts about to be deleted (ID-303). Stock's is in the S50
        // script, dealt with above, so there is nothing more to say.
        final schedules = await routerOps().removeAllSchedules(this);
        if (schedules != null) done.add(schedules);
        done.add(await _uninstallVpnCap());
        done.add(await _uninstallSettings());
        done.add(await _uninstallAppDir());
        for (final line in done) {
          onLog?.call(line);
        }
        await _logRouter('cfg-pia-wg uninstalled from this router');
        return done;
      });

  /// UNINSTALL: every schedule first, then any run already going.
  Future<String> _uninstallSchedules() async {
    // Every schedule FIRST, the guard's own every-minute entry included (ID-330): a watchdog or
    // guard run that fires mid-uninstall puts back rules and settings the steps below have just
    // removed. Then any run already going is stopped, for the same reason. Each step is counted
    // again afterwards, and a step that left something behind says so (ID-330).
    final crons = await _read('cru l');
    final tags = [
      for (final line in crons.split('\n'))
        if (RegExp('#((watchdog_[a-z_0-9]+)|$kLegacyGuardCronTag)#').firstMatch(line) case final m?) m.group(1)!
    ];
    for (final tag in tags) {
      await _read('cru d $tag');
    }
    await _read("for P in \$(ps | grep -E '[w]atchdog_wgc[1-9][.]sh|[g]uard[.]sh' | awk '{print \$1}'); do kill \$P 2>/dev/null; done");
    final cronLeft = int.tryParse((await _read("cru l | grep -cE '#(watchdog_|$kLegacyGuardCronTag)' || true")).trim()) ?? 0;
    final watchdogTags = tags.where((t) => t.startsWith('watchdog_')).length;
    return switch (cronLeft) {
      > 0 => currentL10n.unSchedulesLeft(cronLeft),
      _ when watchdogTags == 0 => currentL10n.unNoSchedules,
      _ => currentL10n.unSchedulesRemoved(watchdogTags),
    };
  }

  /// UNINSTALL: the fail-closed guard and its Network Services Filter entries.
  Future<List<String>> _uninstallGuard() async {
    final done = <String>[];
    // The guard, while its script is still there to do it; then any rule it left, directly, in
    // case the script was missing or failed. Left behind, the rules would keep every pinned
    // device off the internet whenever its tunnel is down, with no app left to explain why.
    // Every rule is counted before and after, from the one list of them (ID-935).
    final rulesHad = await _guardRulesLeft();
    final filterHad = (await _read('nvram get cfg_pia_wg_lwlist')).trim().isNotEmpty;
    await _guardService.clear();
    await MerlinGuard(read: _read, run: (cmd) => _run(cmd), onLog: onLog).clear();
    // The guard's second layer, the router's Network Services Filter (ID-348): the app's own
    // entries out, and the filter and its ping setting put back as the app found them. Run
    // directly as well, in case the script was missing; it touches nothing that isn't the app's.
    await _read(kFilterClearCommand);
    final filterLeft = (await _read('nvram get cfg_pia_wg_lwlist')).trim().isNotEmpty;
    done.add(switch ((filterLeft, filterHad)) {
      (true, _) => currentL10n.unFilterLeft,
      (_, true) => currentL10n.unFilterRemoved,
      _ => currentL10n.unNoFilter,
    });
    await _read(removeGuardRulesCommand(kAllGuardRules));
    await _read(kRemoveRawHoldsCommand);
    await _read('for T in 201 202 203 204 205; do ip route flush table \$T 2>/dev/null; done');
    final rulesLeft = await _guardRulesLeft();
    final said = Msg((l) => switch (rulesLeft) {
          > 0 => l.unRulesLeft(rulesLeft, rulesHad),
          _ when rulesHad == 0 => l.unNoRules,
          _ => l.unRulesRemoved(rulesHad),
        });
    await _logRouter('UNINSTALL: ${said.english}');
    done.add(said.shown);
    return done;
  }

  /// How many of the app's rules the router holds, with Merlin's holds in the firewall's raw table (ID-636). Both
  /// firmwares' rules are looked for, since UNINSTALL can run before the firmware is known. VPN Director's own rules are the
  /// user's routing, and stay.
  Future<int> _guardRulesLeft() async {
    final rules = int.tryParse((await _read(countGuardRulesCommand(kAllGuardRules))).trim()) ?? 0;
    return rules + (int.tryParse((await _read(kCountRawHoldsCommand)).trim()) ?? 0);
  }

  /// UNINSTALL: stock's two init scripts, put back as the router had them.
  Future<List<String>> _uninstallInitScripts() async {
    final done = <String>[];
    for (final path in [kS50Path, kS50LighttpdPath]) {
      final name = path.split('/').last;
      final backup = originalScriptBackupPath(path);
      // The `grep` is the whole fix for the 425 bug. Uninstall run twice deleted the ROUTER'S
      // OWN scripts the second time: the first run restored them, and the second saw a file it
      // did not recognise and removed it. Never touch a file without our header on it.
      final result = await _read("[ -f '$backup' ] && mv -f '$backup' '$path' && echo RESTORED || "
          "{ [ -f '$path' ] && grep -q '$_kOurScriptSignature' '$path' && rm -f '$path' && echo REMOVED || "
          "{ [ -f '$path' ] && echo NOTOURS || echo ABSENT; }; }");
      if (result.contains('RESTORED')) {
        done.add(currentL10n.unRestored(name));
      } else if (result.contains('REMOVED')) {
        done.add(currentL10n.unRemovedOurs(name));
      } else if (result.contains('NOTOURS')) {
        done.add(currentL10n.unLeftNotOurs(name));
      } else {
        done.add(currentL10n.unNoFile(name));
      }
    }
    return done;
  }

  /// UNINSTALL: stock's cap on simultaneous VPNs back to ASUS's default of 2 (ID-783).
  ///
  /// Whatever it is now, and whether or not the app raised it: it was put back only to the value recorded before the app's first raise
  /// (ID-098), so a cap that was unset, or changed some other way, stayed where it was, and an uninstalled router kept the raised limit.
  /// Merlin has no such key and no cap, so nothing is written there.
  Future<String> _uninstallVpnCap() async {
    if (!isStockFirmware) return currentL10n.unCapNone;
    final now = int.tryParse((await _read('nvram get vpnc_max_conn')).trim());
    if (now == kDefaultStockMaxActiveSlots) return currentL10n.unCapAlready(kDefaultStockMaxActiveSlots);
    await _read('nvram set vpnc_max_conn=$kDefaultStockMaxActiveSlots; nvram commit');
    return currentL10n.unCapReset(kDefaultStockMaxActiveSlots);
  }

  /// UNINSTALL: every setting the app wrote to NVRAM.
  Future<String> _uninstallSettings() async {
    // Every key the app ever writes, so an uninstalled router carries none of our settings.
    // The wgcN_* TUNNEL configuration is deliberately NOT touched: the tunnels keep working and
    // the user manages them from the web interface.
    const countKeys = r"nvram show 2>/dev/null | grep -cE '^(cfg_pia_wg_|wgc[1-5]_wd_)' || true";
    final appKeys = int.tryParse((await _read(countKeys)).trim());
    await _read(kUninstallNvramCommand);
    // And by pattern, for a key the list above does not name - a newer build's, say (ID-330).
    await _read(r"for K in $(nvram show 2>/dev/null | grep -oE '^(cfg_pia_wg_|wgc[1-5]_wd_)[^=]*'); do nvram unset $K; done; "
        'nvram commit');
    final keysLeft = int.tryParse((await _read(countKeys)).trim()) ?? 0;
    return switch (keysLeft) {
      > 0 => currentL10n.unSettingsLeft(keysLeft),
      _ when appKeys == 0 => currentL10n.unNoSettings,
      _ => currentL10n.unSettingsRemoved,
    };
  }

  /// UNINSTALL: the app's own directory.
  Future<String> _uninstallAppDir() async {
    final dir = await _read("[ -d '$kRouterAppDir' ] && rm -rf '$kRouterAppDir' && echo REMOVED || echo ABSENT");
    final dirLeft = (await _read("[ -d '$kRouterAppDir' ] && echo LEFT || echo GONE")).contains('LEFT');
    return switch ((dirLeft, dir.contains('REMOVED'))) {
      (true, _) => currentL10n.unDirLeft(kRouterAppDir),
      (_, true) => currentL10n.unDirRemoved(kRouterAppDir),
      _ => currentL10n.unNoFile(kRouterAppDir),
    };
  }

  /// Replaces S50asuslighttpd with a stub that returns immediately on any trigger.
  ///
  /// The stock script runs at boot and again on every VPN up or down, and it sleeps - which stalls
  /// the boot outright when the router starts with a VPN already enabled. Nothing the app needs is
  /// in it. Written on every deploy rather than once, so a firmware update that restores the
  /// original is undone the next time a watchdog is deployed.
  Future<void> _writeLighttpdStub() async {
    await _backupOriginal(kS50LighttpdPath, ours: _kOurScriptSignature);
    await _writeFile(kS50LighttpdPath, kS50AsusLighttpdTemplate, what: currentL10n.whatBootStub);
  }

  // Rebuilds S50downloadmaster from the embedded template: drops [slot]'s existing cru lines,
  // keeps every other slot's (a later release runs several watchdogs at once), then appends
  // [extra]. Rebuilding rather than grep -v is what keeps the template scaffolding intact.
  //
  // The guard goes in first, so the hook is never newer than the guard it calls: a hook that says
  // `guard.sh soon` to a guard from before build 491 would run it on every firewall-start of a
  // burst, a second or so apart, which is what crashes the firmware's asd (ID-361, ID-364).
  //
  // Only over a hook that is already the app's, or after the router's own script is kept as `.old` (ID-785). Until then
  // a DELETE, a DISABLE or a failed deploy's clean-up, run while the router's own script was in place (after an
  // UNINSTALL had put it back, say), wrote the app's hook over it with no backup, and the next UNINSTALL, finding no
  // `.old` and a file with the app's header, deleted it: how the router lost its S50downloadmaster on 2026-11-30.
  // A removal from a script that isn't the app's has nothing of the app's to take out, so it writes nothing.
  // Returns whether it wrote.
  Future<bool> _writeS50(int slot, {List<String> extra = const []}) async {
    final existing = await _run("cat '$kS50Path' 2>/dev/null");
    if (!existing.contains(_kOurScriptSignature)) {
      if (extra.isEmpty) return false;
      await _backupOriginal(kS50Path, ours: _kOurScriptSignature);
    }
    await _guardService.install();
    final lines = [
      for (final line in extractS50CruLines(existing))
        if (!_cruLineForSlot(line, slot)) line,
      ...extra,
    ];
    await _writeFile(kS50Path, buildS50Script(lines), what: currentL10n.whatBootScript);
    return true;
  }

  // Cron entries only: removes this slot's two cru jobs and its boot-persistence lines, and
  // leaves everything else alone - the script, the NVRAM settings and the tunnel itself.
  //
  // This is the difference between DISABLE and DELETE. DELETE (stopWatchdog) tears the whole
  // thing down; DISABLE stops the supervision and keeps the configuration, so ENABLE can put the
  // schedule back without asking the user for the settings again.
  Future<void> disableWatchdog(int slot) => _guard('disable watchdog', () async {
        final label = await _label(slot);
        await _run('cru d watchdog_wgc$slot', allowFailure: true);
        await _run('cru d watchdog_log_rotate_wgc$slot', allowFailure: true);
        await _removeCronPersistence(slot);
        await _logRouter('Watchdog schedule removed for $label (settings kept)');
        onLog?.call(currentL10n.wdDisabledKept(label), isSuccess: true);
      });

  // Puts the schedule back from the settings already in NVRAM. The interval is read from the
  // router rather than passed in, so ENABLE cannot silently reschedule at a different interval
  // from the one the user configured.
  Future<void> enableWatchdog(int slot) => _guard('enable watchdog', () async {
        final label = await _label(slot);
        final stored = await _read('nvram get wgc${slot}_wd_check_interval');
        final interval = int.tryParse(stored);
        if (interval == null || interval <= 0) {
          throw MsgException(Msg((l) => l.noStoredSettings(slot)));
        }
        await enableJffsScripts();
        await _run(buildCronCheckLine(slot, interval));
        await _run(buildCronRotateLine(slot));
        await _ensureServicesStart(slot, interval);
        await _logRouter('Watchdog schedule restored for $label (check interval is ${interval}m)');
        onLog?.call(currentL10n.wdEnabledEvery(label, interval), isSuccess: true);
      });

  // Drops [slot]'s cron lines from whichever boot-persistence file this firmware uses.
  Future<void> _removeCronPersistence(int slot) => routerOps().unpersistSchedule(this, slot);

  /// True if any slot other than [slot] still has a watchdog cron entry.
  ///
  /// cfg_pia_wg_user / cfg_pia_wg_password are GLOBAL keys shared by every watchdog script, so a
  /// teardown may only unset them once it is the last one standing. Getting this wrong leaves a
  /// surviving watchdog unable to authenticate with PIA at its next renegotiation.
  Future<bool> _otherWatchdogsRemain(int slot) async {
    for (var other = 1; other <= 5; other++) {
      if (other == slot) continue;
      if ((await _read('cru l | grep -qw watchdog_wgc$other && echo 1 || echo 0')) == '1') return true;
    }
    // A PAUSED watchdog has no cron entry and still needs the shared PIA credentials: its settings
    // are on the router and ENABLE is meant to put it straight back to work. Asking `cru` alone
    // meant deleting the last SCHEDULED watchdog unset `cfg_pia_wg_user` and `_password` under a
    // paused one, whose next reconfigure then aborted with "PIA username is not set" (ID-065).
    // More likely since ID-095, where MANAGE DISABLE pauses instead of tearing down.
    // Ends with `true`: the last test is the answer, not a failure. Without it, a last slot with no
    // watchdog made the command exit 1, logged as "router command failed" (ID-247).
    final probe = [
      for (var other = 1; other <= 5; other++)
        if (other != slot) '[ -n "\$(nvram get wgc${other}_wd_check_interval)" ] && echo 1',
      'true',
    ].join('; ');
    return (await _read(probe)).contains('1');
  }

  // Full disable: unset NVRAM, remove cron jobs and service-start script
  // JFFS is intentionally left enabled.
  Future<void> stopWatchdog(int slot) => _guard('disable', () async {
        // Read before the nvram unsets below wipe the description.
        final label = await _label(slot);
        await _run('cru d watchdog_wgc$slot', allowFailure: true);
        await _run('cru d watchdog_log_rotate_wgc$slot', allowFailure: true);
        await _run('rm -f ${watchdogScriptPath(slot)}');
        // strip out cron jobs added when watchdog installed, reinstate 700 permission. On stock
        // the file itself stays: it is a replaced init script, so removing it is worse than
        // leaving an empty replacement block.
        await _removeCronPersistence(slot);
        await _run(
          'rm -f /tmp/watchdog_wgc$slot.log /tmp/watchdog_wgc$slot.log.old /tmp/watchdog_unsent_wgc$slot '
          '/tmp/watchdog_last_ping_success_wgc$slot /tmp/watchdog_backoff_wgc$slot',
        );
        // nvram command doesn't allow multiple values in one command
        for (final field in kWatchdogSlotNvramFields) {
          await _run('nvram unset wgc${slot}_$field', allowFailure: true);
        }
        // GLOBAL keys, shared by every watchdog script. With concurrent watchdogs allowed, only
        // the last one out may clear them - otherwise the survivor cannot authenticate with PIA
        // at its next renegotiation. The cru entries for this slot are already gone above, so
        // this sees the state after the removal.
        if (await _otherWatchdogsRemain(slot)) {
          onLog?.call(currentL10n.keepingCreds);
        } else {
          await _run('nvram unset cfg_pia_wg_password', allowFailure: true);
          await _run('nvram unset cfg_pia_wg_user', allowFailure: true);
        }
        await _run('nvram commit');
        onLog?.call(currentL10n.nvramCommitted, isSuccess: true);
        // Bring the tunnel down too, otherwise disabling the watchdog leaves an unsupervised VPN
        // running. This previously issued `service "stop_wgc wgc$slot"` — the service expects the
        // bare slot index (see ARCHITECTURE.md), so the interface was never actually stopped.
        await _disableVpnSlot(slot);
        await _logRouter('Watchdog disabled for $label');
        onLog?.call(currentL10n.wdDisabledFor(label), isSuccess: true);
      });

  // Enabled state requires both the watchdog cron entry and the actual WireGuard interface.
  Future<WatchdogStatus> getWatchdogStatus(int slot) async {
    // The script has to exist too: a deploy that failed to write it still left the cron entries,
    // and reporting that as enabled is how a broken watchdog looked healthy.
    final cronEnabled = (await _run("cru l | grep -qw watchdog_wgc$slot && [ -s '${watchdogScriptPath(slot)}' ] "
            '&& echo 1 || echo 0')) ==
        '1';
    final interfaceEnabled = (await _read('nvram get wgc${slot}_enable')) == '1';
    final interfacePresent = (await _read(kUpInterfacesCommand)).contains('wgc$slot');
    final enabled = cronEnabled && interfaceEnabled && interfacePresent;
    final ping = await _readIfExists('/tmp/watchdog_last_ping_success_wgc$slot');

    // Which script is actually on the router. The app updates from the store; the script only
    // changes when a watchdog is deployed, so someone can run a build whose fixes have never
    // reached their router and have no way to tell. Both versions go to both logs.
    final scriptVersion = parseScriptVersion(await _readIfExists(watchdogScriptPath(slot), read: "sed -n '2p'"));
    final status = WatchdogStatus(
      isEnabled: enabled,
      lastSuccessfulPing: parseLastPing(ping),
      scriptVersion: scriptVersion,
    );
    if (cronEnabled) {
      final current = status.scriptIsCurrent ? 'yes' : 'no';
      final line = Msg((l) => l.wdScriptStatus(
          current, slot, scriptVersion ?? l.versionUnknown, appVersionLabel.isEmpty ? l.versionUnknown : appVersionLabel));
      onLog?.call('${line.shown}.');
      await _logRouter(line.english);
    }
    return status;
  }

  /// The version stamped into the deployed watchdog script, or null when none is deployed.
  ///
  /// Read for the ABOUT screen, which has no slot in mind - it is asking what is on the router
  /// at all, so that a user running a newer app than their router can see the gap.
  Future<String?> deployedScriptVersion() async => summariseScriptVersions(await _read(kDeployedScriptHeaderCommand));

  /// The deployed script's version and the reconfigure history, in ONE round trip.
  ///
  /// Both rows on ABOUT come from the router and neither is worth a handshake of its own, so the
  /// screen asks once and fills in both - which is also why tapping either row's login link fills
  /// in the other.
  Future<({String? version, String? history, String model, String firmware, String type})> aboutRouterFacts() async {
    final raw = await _read('$kDeployedScriptHeaderCommand; echo "$_aboutSep"; '
        r'''printf '%s@@%s@@%s@@%s@@%s@@%s' "$(nvram get cfg_pia_wg_sdate)" "$(nvram get cfg_pia_wg_reconfig_ok)" '''
        r'''"$(nvram get cfg_pia_wg_reconfig_fail)" "$(nvram get productid)" '''
        r'''"$(nvram get firmver).$(nvram get buildno)_$(nvram get extendno)" "$(nvram get 3rd-party)"''');
    final parts = raw.split(_aboutSep);
    final counters = (parts.length > 1 ? parts[1] : '').trim().split('@@');
    String at(int i) => i < counters.length ? counters[i].trim() : '';
    final facts = RouterEmailFacts(
      sinceDate: at(0),
      okCount: at(1).isEmpty ? '0' : at(1),
      failCount: at(2).isEmpty ? '0' : at(2),
    );
    return (
      version: summariseScriptVersions(parts.first),
      history: facts.shortHistoryLine(currentL10n),
      model: at(3),
      firmware: at(4),
      // Only when the facts came back at all. An empty 3rd-party tag means stock, but an empty reply
      // means nothing was read, and calling that stock would be a guess.
      type: parts.length > 1 ? firmwareLabel(classifyFirmwareTag(at(5))) : '',
    );
  }

  static const String _aboutSep = '@@CFGPIAWGABOUT@@';

  /// Reboots the router.
  ///
  /// **A ghost `rc_service` marker discards a reboot request like any other event.** Measured
  /// 2026-09-10: the web interface reported the router rebooting and it was not, and a power cycle
  /// was the only way out. So the queue is cleared first, or this button can silently do nothing -
  /// which is the worst possible outcome for a control whose whole purpose is recovery.
  ///
  /// The connection dies as the command runs, so a dropped session here IS the success case and
  /// nothing waits for a reply.
  /// The kernel's id for this boot: it changes on every restart, and on nothing else (ID-335).
  Future<String> bootId() async => (await _read('cat /proc/sys/kernel/random/boot_id 2>/dev/null')).trim();

  Future<void> rebootRouter() async {
    await _logRouter('reboot requested from the app');
    await _serviceQueue.clearIfStale();
    try {
      // Flush first. The firmware's own reboot path does an emergency sync on stock, but the app
      // should not depend on each firmware's shutdown sequence to get the watchdog scripts and the
      // boot hook in /jffs onto flash. No `nvram commit`: every app write already commits, and
      // committing here would also persist whatever else is pending that the app did not write.
      await _read('sync; reboot');
    } catch (_) {
      // The router went down mid-command, which is what was asked for.
    }
    // The router's own log has the request, but that log is on the device that is about to go dark.
    // The app log is the one the user can still read while it comes back.
    onLog?.call(currentL10n.rebootRequested, isWarning: true);
  }

  /// The slot's watchdog log as one text: yesterday's rotated copy first, then today's.
  ///
  /// The log rotates into `.log.old` at midnight, and reading only the live file showed nothing from
  /// before then - which, for an alert emailed overnight, was usually the part worth reading. Either
  /// file may be missing: there is no `.old` before the first rotation and no log before the first run.
  /// Neither is a failure, so neither is logged as one.
  Future<String> getWatchdogLog(int slot) {
    final log = '/tmp/watchdog_wgc$slot.log';
    return _read("if [ -f '$log.old' ]; then cat '$log.old'; fi; if [ -f '$log' ]; then cat '$log'; fi");
  }

  /// Empties the slot's watchdog log, leaving the file in place, and deletes yesterday's rotated copy.
  ///
  /// Truncated rather than deleted: the script appends to it on every run and never creates it,
  /// so removing the file outright would lose every line until the next reboot. `:` writes
  /// nothing and is a shell builtin, so this needs no binary the router might not have.
  ///
  /// The rotated copy goes too, because the viewer shows it: clearing only today's file would refill
  /// the screen with yesterday's lines the moment it reopened.
  Future<void> clearWatchdogLog(int slot) async {
    await _run(': > /tmp/watchdog_wgc$slot.log; rm -f /tmp/watchdog_wgc$slot.log.old');
    await _logRouter('Watchdog log cleared for wgc$slot');
  }

  /// Every slot's email settings, in one round trip (ID-050). Only read when the form has no settings of
  /// its own slot's or the session's to start from.
  Future<Map<int, EmailSettings>> readEmailSettings() async => parseEmailSettings(await _read(kEmailSettingsCommand));

  // Reads the full watchdog config (per-slot + global PIA) back from NVRAM for the dialog.
  Future<WatchdogConfig> loadConfig(int slot) async {
    const keys = [
      'check_interval',
      'primary_ip',
      'secondary_ip',
      'email_enabled',
      'email_from',
      'email_to',
      'email_subject',
      'email_lang',
      'smtp_server',
      'smtp_user',
      'smtp_pass',
      'doh_url',
      'doh_ip',
    ];
    final nv = <String, String>{};
    for (final k in keys) {
      nv['wgc${slot}_wd_$k'] = await _read('nvram get wgc${slot}_wd_$k');
    }
    nv['cfg_pia_wg_user'] = await _read('nvram get cfg_pia_wg_user');
    nv['cfg_pia_wg_password'] = await _read('nvram get cfg_pia_wg_password');
    // The slot's own key, not a watchdog one, so the form can show what is really there (ID-126).
    nv['wgc${slot}_dns'] = await _read('nvram get wgc${slot}_dns');
    return WatchdogConfig.fromNvram(slot, nv);
  }

  // Sends a one-off test email (subject "config test") using the supplied SMTP settings.
  /// Sends the one-off test email. Returns true if the mailer exited 0.
  ///
  /// Every diagnostic goes to BOTH logs. It used to write only to the router syslog and tell the
  /// user to go and read it there, which is a poor thing to ask of someone holding a phone - and
  /// the one line it did put in the app log was styled as a success.
  /// Reads every router fact an email carries, seeding the lifetime counters first so the
  /// `Since ...` date is the day the user started, not the day of their first reconfigure.
  Future<RouterEmailFacts> emailFacts(int slot) async {
    await _run(kSeedCountersCommand);
    return RouterEmailFacts.parse(await _run(kEmailFactsCommand(slot)));
  }

  /// [desc] is the region on the form, as the slot will carry it (`pia-<region>`). Before the first deploy,
  /// or after the region is changed on the form, the router's own `wgcN_desc` is empty or the old region, so
  /// the subject and the Watchdog row take the form's instead, as the deployed email will (ID-049).
  Future<bool> testEmail(WatchdogConfig config, {String desc = ''}) => _guard('test email', () async {
        // The host goes into a command line, and on Merlin into a helper a shell runs: checked here
        // as well as on the form (ID-237).
        if (checkHostPort(config.smtpServer, field: 'SMTP server') case final e?) throw ArgumentError(e);
        final (host, port) = config.smtpHostPort;
        final stock = isStockFirmware;
        final facts = await emailFacts(config.slotIndex);
        final region = desc.trim().isNotEmpty ? desc.trim() : facts.desc;
        final subject = buildTestMailSubject(config, desc: region);

        final body = _testEmailBody(config, facts, region);
        // sendmail wants the RFC-822 headers inline; mailsend-go takes them as flags.
        final file = stock ? body : '${buildMailHeaders(config, subject: subject)}$body';
        for (final cmd in heredocWriteCommands('/tmp/mail.txt', file)) {
          await _runHeredoc(cmd, '/tmp/mail.txt');
        }

        final sendCmd =
            stock ? buildMailsendGoCommand(host, port, config, subject: subject) : buildSendmailCommand(host, port, config);

        // Redirect stderr to file; echo exit code into stdout so _run can return it.
        final result = await _run('$sendCmd 2>/tmp/wd_smtp_err; echo "EXITCODE:\$?"');

        final exitCode = _parseExitCode(result);
        final accepted = exitCode == 0 || (!stock && mailAcceptedDespiteEof(exitCode, await _read('cat /tmp/wd_smtp_err 2>/dev/null | tail -20')));

        if (accepted) {
          await _run('rm -f /tmp/mail.txt /tmp/wd_smtp_err');
          await _logRouter('Test email sent to ${config.emailTo}');
          onLog?.call(currentL10n.testEmailSent(config.emailTo), isSuccess: true);
          return true;
        }

        onLog?.call(currentL10n.testEmailFailed(exitCode, config.emailTo, '$host:$port'), isError: true);
        await _diagnoseFailedEmail(host, port, exitCode);
        await _run('rm -f /tmp/mail.txt /tmp/wd_smtp_err');
        return false;
      });

  /// The test email as the router will send it: the same layout as an alert, ASCII only.
  String _testEmailBody(WatchdogConfig config, RouterEmailFacts facts, String region) {
    final l = languageWords(config.emailLanguage);
    return emailAscii(buildEmailHtml(
        AlertEmail(
          status: EmailStatus.test,
          slot: config.slotIndex,
          slotLabel: emailSlotLabel(config.slotIndex, region),
          opening: l.mailTestOpening,
          whatHappened: ['${l.mailRowEvent}: ${l.mailTestEvent}', facts.intervalRow(l)],
          router: facts.routerRows(config.slotIndex, l, desc: region, sentBy: appVersionLabel),
          historyCounts: facts.historyCounts(l),
          howToDisable: false,
          ending: config.storeBought ? EmailEnding.review : EmailEnding.donation,
        ),
        l));
  }

  /// Why a test email failed, as far as the router can tell: the mailer's own errors, then one
  /// openssl probe of [host]:[port] that says whether it can be reached and how its TLS answers.
  Future<void> _diagnoseFailedEmail(String host, int port, int exitCode) async {
    // Layer 1: mailer stderr
    final stderrRaw = await _read('cat /tmp/wd_smtp_err 2>/dev/null | tail -20 | tr "\\n" "|"');
    await _logRouter('Email FAILED (exit=$exitCode) stderr=[${stderrRaw.trim()}]');
    if (stderrRaw.trim().isNotEmpty) onLog?.call(currentL10n.mailerSaid(stderrRaw.trim()), isError: true);

    // Layer 2: connect and hand-shake in one probe.
    //
    // There is no `nc` layer any more. BusyBox on stock builds nc as `nc IPADDR PORT` with no
    // options at all, so `nc -w 5` failed on a usage error and reported UNREACHABLE for every
    // host - including ones that were demonstrably delivering mail seconds later. openssl is
    // already needed for the handshake, tells us the same thing about reachability, and says
    // considerably more when it does fail.
    final tlsOut = await _run(
      'printf "QUIT\\r\\n" | openssl s_client '
      '-connect $host:$port '
      '-CAfile /etc/ssl/certs/ca-certificates.crt '
      '2>&1 | tail -20 | tr "\\n" "|"',
    );
    final probe = tlsOut.trim();
    await _logRouter('SMTP probe $host:$port: ${probe.isEmpty ? 'no output' : probe}');
    if (probe.isNotEmpty) onLog?.call(currentL10n.probeSaid('$host:$port', probe), isError: true);

    // Layer 3, stock only (ID-305): the certificate the server presented, from the mailer itself. `-info` sends no mail and
    // no login; `-printCerts` prints the chain, with the name, the issuer, the dates and the fingerprint.
    if (isStockFirmware) {
      final certs = (await _run(buildMailsendCertProbe(host, port))).trim();
      if (certs.isNotEmpty) {
        await _logRouter('SMTP certificate $host:$port: $certs');
        onLog?.call(currentL10n.certificateSaid('$host:$port', certs), isError: true);
      }
    }
  }

  int _parseExitCode(String output) {
    final match = RegExp(r'EXITCODE:(\d+)').firstMatch(output);
    return match != null ? int.tryParse(match.group(1)!) ?? -1 : -1;
  }

  // Reachability probe over the WAN (no interface binding) — used during pre-save validation.
  /// One line to ROUTER LOG, where the rest of a deploy is recorded (ID-255).
  Future<void> logToRouter(String msg) => _logRouter(msg);

  Future<bool> pingHostViaWan(String ip) async {
    try {
      final out = await _read('ping -c 1 -W 2 ${shellSingleQuote(ip)} >/dev/null 2>&1 && echo OK || echo FAIL');
      return out == 'OK';
    } catch (_) {
      return false;
    }
  }

  // Reachability probe bound to the VPN interface — used by any test-from-app functionality.
  Future<bool> pingHostViaVpn(String ip, int slot) async {
    try {
      final out = await _read('ping -I wgc$slot -c 1 -W 2 ${shellSingleQuote(ip)} >/dev/null 2>&1 && echo OK || echo FAIL');
      return out == 'OK';
    } catch (_) {
      return false;
    }
  }
}

// The per-slot keys only Merlin uses; omitted from the stock script (kMerlinOnlySlotKeys; ARCHITECTURE 5.1).
const String _kMerlinOnlyNvsets = r'''nvset "enforce=$ENFORCE"
nvset "ep_addr_r="
nvset "fw=1"
nvset "rip="''';

// ─── Bash script template ────────────────────────────────────────────────────────
// POSIX sh. __SLOT__ is the only placeholder; everything else is literal shell.
// Logs to both /jffs/watchdog_wgcN.log and the router syslog (logger -t cfg-pia-wg).
//
// The payload has no size limit: [heredocWriteCommands] uploads it in ~4 KB heredoc chunks.
//
// NB /usr/sbin/curl creates /jffs/curllst with 666 permissions, this file contains every
// curl command line executed (!) and there is no way to disable this, so after every
// curl invocation, the curllst log file is flushed with ": > /jffs/curllst" :)
// The same file records each caller's process ancestry, and that is what exposed the caller
// check curl enforces - see the detach guard at the top of the template.
//
const String _kWatchdogScriptTemplate = r'''#!/bin/sh
# watchdog_wgc__SLOT__.sh - auto-generated by cfg-pia-wg __APPVER__; *do* *not* edit. [__FP__]
# Re-negotiates PIA WireGuard on ping failure.

# `deploy`: the app's run after writing it. `foreground`: a cron run that stays attached, for tests
# and by hand (ID-199). `fault "<sentence>" <kind> <details>`: another script reporting a fault through
# this slot's email settings, and nothing else (ID-484): the kind lets this slot say it in its own
# language. Read here: send_alert() shadows $1.
RUNMODE="${1:-cron}"
FAULTARG="$2"
FAULTKIND="$3"
FAULT1="$4"
FAULT2="$5"
# ASUS's curl refuses to run with crond in its process ancestry, silently, so a cron run re-execs
# itself and only the reparented copy works (ARCHITECTURE 7.8).
if [ "$RUNMODE" = "cron" ]; then
  "$0" detached >/dev/null 2>&1 &
  exit 0
fi
if [ "$RUNMODE" = "detached" ]; then
  # Every error this run writes is kept, and the next run reports it (ID-485). It went to /dev/null
  # with the rest of the detached copy's output, so on 2026-10-29 a script cut short stopped at a
  # syntax error every five minutes for a day and nothing anywhere said so. A redirection inside the
  # process adds nothing to its ancestry, which is what the detach above is about.
  exec 2>>"/tmp/watchdog_wgc__SLOT__.err.$$"
  # Waiting for the parent to exit is what reparents us to init, and is load-bearing: a curl that
  # runs before the handover is rejected exactly as before. Downstream still reads "cron".
  DN=0
  while [ "$(awk '/^PPid:/{print $2}' /proc/$$/status 2>/dev/null)" != "1" ] && [ "$DN" -lt 10 ]; do
    sleep 1
    DN=$((DN + 1))
  done
  # 15 s apart by slot: runs packed into seconds crash asd, which restarts the firewall (ID-227).
  [ __SLOT__ -gt 1 ] && sleep $(( (__SLOT__ - 1) * 15 ))
  RUNMODE="cron"
  WAITED=1
fi
# The app's deploy run too: what it writes reaches the app only as a failed command.
[ "$RUNMODE" = "deploy" ] && exec 2>>"/tmp/watchdog_wgc__SLOT__.err.$$"
[ "$RUNMODE" = "foreground" ] && RUNMODE="cron"
APPVER="__APPVER__"
SLOT=__SLOT__
IFACE="wgc__SLOT__"
K="${IFACE}_"
LOGTAG="cfg-pia-wg"
LOGFILE="/tmp/watchdog_${IFACE}.log"
ERRNOW="/tmp/watchdog_${IFACE}.err.$$"
# An empty error file goes on the way out; one with something in it waits for the next run.
trap '[ -s "$ERRNOW" ] || rm -f "$ERRNOW"' EXIT

# Whole? A script cut short ends without its last line (ID-484). Said here, in as few lines as it can
# be, so it is said however early the cut falls; the email and the record for the app follow below.
SELFEND="__ENDLINE__"
DAMAGED=""
if [ "$RUNMODE" != "fault" ] && [ "$(tail -n 1 "$0" 2>/dev/null)" != "$SELFEND" ]; then
  DAMBYTES="$(wc -c < "$0" 2>/dev/null | tr -d ' ')"
  DAMAGED="{{en:mailFaultWatchdog}}"
  logger -t "$LOGTAG" "$IFACE: ERROR: $DAMAGED"
  echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: $DAMAGED" >> "$LOGFILE"
fi

# -- Faults: a damaged script, and errors a run left behind (ID-484, ID-485) ----------------------
# Near the top, so it runs even when much of the script is missing. Each fault is a red ERROR line
# in the router log and this watchdog's log, is kept for the app to read, and emails when this
# slot's alerts are on, spaced by the backoff ladder while it lasts.
FAULTFILE="/tmp/watchdog_fault_${IFACE}"
LASTFAULT="/tmp/watchdog_lastfault_${IFACE}"

__BACKOFF__

fault_log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: $1" >> "$LOGFILE"
  logger -t "$LOGTAG" "$IFACE: ERROR: $1"
  printf '%s\n%s\n' "$(date +%s)" "$1" > "$LASTFAULT"
}

# Accents, kept as a code point between tildes, as the UTF-8 a subject and a plain email need.
__U8__

# A fault in the email's words: $1 the log's English, said as it is for a kind not known here, $2 the
# kind, $3 and $4 its details (ID-1092).
fault_words() {
  case "$2" in
    self) FW="{{mailFaultWatchdog}}" ;;
    guard) FW="{{mailFaultGuard}}" ;;
    merlin-guard) FW="{{mailFaultMerlinGuard}}" ;;
    guard-errors) FW="{{mailFaultGuardErrors}}" ;;
    boot-errors) FW="{{mailFaultBootErrors}}" ;;
    run-errors) FW="{{mailFaultRunErrors}}" ;;
    *) FW="$1" ;;
  esac
  printf '%s\n' "$FW"
}

# The fuller alert further down can't be relied on here, and nor can its encrypted lookup of the mail
# server: a damaged script may never reach either. So this one asks ordinary DNS.
# Takes what fault_words does.
fault_mail() {
  [ "$(nvram get ${K}wd_email_enabled)" = "1" ] || return 0
  FN=0
  FL=0
  [ -f "$FAULTFILE" ] && { read -r FN; read -r FL; } < "$FAULTFILE"
  case "$FN" in ''|*[!0-9]*) FN=0 ;; esac
  case "$FL" in ''|*[!0-9]*) FL=0 ;; esac
  FNOW="$(date +%s)"
  if [ "$FL" -gt 0 ] && [ $((FNOW - FL)) -ge 0 ] && [ $((FNOW - FL)) -lt "$(backoff_for "$FN")" ]; then return 0; fi
  printf '%s\n%s\n' "$((FN + 1))" "$FNOW" > "$FAULTFILE"
  EMAIL_FROM="$(nvram get ${K}wd_email_from)"
  EMAIL_TO="$(nvram get ${K}wd_email_to)"
  EMAIL_SUBJECT="$(nvram get ${K}wd_email_subject)"
  [ "$EMAIL_SUBJECT" != "{{en:mailSubjectDefault}}" ] || EMAIL_SUBJECT="$(echo "{{mailSubjectDefault}}" | u8)"
  SMTP_SERVER="$(nvram get ${K}wd_smtp_server)"
  SMTP_USER="$(nvram get ${K}wd_smtp_user)"
  SMTP_PASS="$(nvram get ${K}wd_smtp_pass)"
  SMTP_HOST="${SMTP_SERVER%:*}"
  SMTP_PORT="${SMTP_SERVER##*:}"
  case "$SMTP_HOST" in ''|*[!A-Za-z0-9.-]*) logger -t "$LOGTAG" "$IFACE: Fault email not sent: the SMTP server setting is not a plain host:port"; return 0 ;; esac
  case "$SMTP_PORT" in ''|*[!0-9]*) logger -t "$LOGTAG" "$IFACE: Fault email not sent: the SMTP server setting is not a plain host:port"; return 0 ;; esac
  DESC="$(nvram get ${K}desc)"
  STATUSW="$(echo "{{mailStatusError}}" | u8)"
  TMPMAIL="/tmp/mail_fault_${IFACE}.txt"
  TMPERR="/tmp/mail_fault_${IFACE}.err"
  SMTPCONN="-connect $SMTP_HOST:$SMTP_PORT -servername $SMTP_HOST -verify_hostname $SMTP_HOST"
  [ -z "__DOHFLAG__" ] || logger -t "$LOGTAG" "$IFACE: Looking up $SMTP_HOST in ordinary DNS for a fault email"
__FAULTHDR__
  {
    echo "{{mailFaultOpening}}"
    echo ""
    echo "{{mailWhatHappened}}"
    echo "{{mailRowEvent}}: $(fault_words "$@")"
    echo "{{mailRowRouter}}: $(nvram get lan_hostname) ($(nvram get lan_ipaddr))"
    echo "{{mailRowTime}}: $(date '+%Y-%m-%d %H:%M:%S %z')"
    if [ -n "$APPVER" ]; then echo "{{mailRowWatchdog}}: {{mailDeployedBy}}"; else echo "{{mailRowWatchdog}}: $IFACE:$DESC"; fi
    echo ""
    echo "{{mailWhatToDo}}"
    echo "{{mailFaultWhatToDo}}"
    echo ""
    echo "{{mailFaultLater}}"
    echo ""
    echo "{{mailLoginReminder}}"
  } | u8 >> "$TMPMAIL"
__FAULTCMD__
  FRC=$?
  rm -f "$TMPMAIL"
  if [ "$FRC" -eq 0 ]; then
    logger -t "$LOGTAG" "$IFACE: Fault alert email sent"
  else
    logger -t "$LOGTAG" "$IFACE: Fault alert email FAILED (mailer exit=$FRC)"
  fi
  rm -f "$TMPERR"
}

# Another script's fault, emailed through this slot's settings: the guard asks each slot it protects.
if [ "$RUNMODE" = "fault" ]; then
  [ -n "$FAULTARG" ] && fault_mail "$FAULTARG" "$FAULTKIND" "$FAULT1" "$FAULT2"
  exit 0
fi

# Damaged, as found above: kept for the app, emailed, and nothing else done.
if [ -n "$DAMAGED" ]; then
  printf '%s\n%s\n' "$(date +%s)" "$DAMAGED" > "$LASTFAULT"
  fault_mail "$DAMAGED" self
  exit 1
fi

# Whole, so from here on what this script writes is for root only (ID-925): the router's own default lets every process
# change it. Not set any higher up, where a damaged copy says so in files the app reads.
umask 077

# The slots whose devices the guard protects: each emails about the guard's faults, in its own language.
fault_slots() {
  for FS in $(__GUARDEDSLOTS__); do
    if [ "$FS" = "$SLOT" ]; then
      fault_mail "$@"
    else
      FSW="__APPDIR__/watchdog_wgc$FS.sh"
      [ -x "$FSW" ] && "$FSW" fault "$@" </dev/null >/dev/null 2>&1
    fi
  done
}

# A run whose `nvram get` never answers is ended, and says so (ID-1095): on stock one was still waiting on
# `nvram get wgc1_dns` 11 hours later (build 626, 2026-12-23). Stock's BusyBox has no `timeout`, so a second
# process looks for an `nvram get` of this run's that has waited NVWAIT seconds. The run's kill is queued before
# that child is ended, so the run exits rather than act on the empty answer. Started below the part that reports a
# damaged script, which has to stay short (ID-484); nothing above here asks nvram unless there is a fault to email.
NVWAIT="${CFG_NVRAM_WAIT:-60}"
nv_waiting() {
  for D in /proc/[0-9]*; do
    case "$(tr '\0' ' ' < "$D/cmdline" 2>/dev/null)" in *"nvram get "*) ;; *) continue ;; esac
    A="${D#/proc/}"
    while [ "${A:-0}" -gt 1 ]; do
      A="$(awk '/^PPid:/{print $2}' "/proc/$A/status" 2>/dev/null)"
      [ "$A" = "$$" ] && { echo "${D#/proc/}"; return; }
    done
  done
}
nv_guard() {
  cd /
  NVSTEP=$((NVWAIT / 4)); [ "$NVSTEP" -gt 0 ] || NVSTEP=1
  NVHUNG=""; NVFOR=0
  while /bin/sleep "$NVSTEP" && kill -0 $$ 2>/dev/null; do
    NVP="$(nv_waiting)"
    if [ -z "$NVP" ] || [ "$NVP" != "$NVHUNG" ]; then NVHUNG="$NVP"; NVFOR=0; continue; fi
    NVFOR=$((NVFOR + NVSTEP))
    [ "$NVFOR" -ge "$NVWAIT" ] || continue
    NVMSG="ERROR: the router did not answer 'nvram get' within $NVWAIT seconds, so this run was ended; the next run checks again"
    echo "$(date '+%Y-%m-%d %H:%M:%S') $NVMSG" >> "$LOGFILE"
    logger -t "$LOGTAG" "$IFACE: $NVMSG"
    kill $$ 2>/dev/null
    kill -9 "$NVP" 2>/dev/null
    NVHUNG=""; NVFOR=0
  done
}
trap 'exit 1' TERM
# Detached from this shell, so nothing that waits for the run's own children waits for it. The redirect is exec'd
# inside it: put on the call, the shell keeps a copy of the run's output open until the guard ends (ID-1120).
( { exec < /dev/null > /dev/null 2>&1; nv_guard; } & )

# Errors left by runs that have finished: this watchdog's own, and the guard's and the boot script's,
# which the first watchdog to see them claims with a rename. A run still going is left alone.
FAULTED=0
for EF in /tmp/watchdog_${IFACE}.err.* /tmp/cfg-pia-wg-guard.err.* /tmp/cfg-pia-wg-boot.err.*; do
  [ -f "$EF" ] || continue
  EP="${EF##*.}"
  [ "$EP" = "$$" ] && continue
  kill -0 "$EP" 2>/dev/null && continue
  mv "$EF" "$EF.$$" 2>/dev/null || continue
  if [ -s "$EF.$$" ]; then
    ERRS="$(tail -n 5 "$EF.$$" | tr '\n' '|' | sed 's/|$//' | cut -c1-400)"
    case "$EF" in
      */cfg-pia-wg-guard.*) EK="guard-errors"; FMSG="{{en:mailFaultGuardErrors}}" ;;
      */cfg-pia-wg-boot.*) EK="boot-errors"; FMSG="{{en:mailFaultBootErrors}}" ;;
      *) EK="run-errors"; FMSG="{{en:mailFaultRunErrors}}" ;;
    esac
    fault_log "$FMSG"
    case "$EF" in
      */watchdog_*) fault_mail "$FMSG" "$EK" "$ERRS" ;;
      *) fault_slots "$FMSG" "$EK" "$ERRS" ;;
    esac
    FAULTED=1
  fi
  rm -f "$EF.$$"
done
# No fault this run, so the next one emails at once.
[ "$FAULTED" = "1" ] || rm -f "$FAULTFILE"

STATUSFILE="/tmp/watchdog_last_ping_success_${IFACE}"
BACKOFFFILE="/tmp/watchdog_backoff_${IFACE}"
# What the alert email says about an outage (ID-886, ID-887), each kept in /tmp and gone at a reboot, and each left out of the
# email when it is not there: when the tunnel came up, the server it was on, the first failed check of this outage and why, and the
# WAN outage that stopped a run before it could rebuild (first check, last check, checks).
UPFILE="/tmp/watchdog_up_since_${IFACE}"
SERVERFILE="/tmp/watchdog_last_server_${IFACE}"
FIRSTFAILFILE="/tmp/watchdog_first_fail_${IFACE}"
WANDOWNFILE="/tmp/watchdog_wan_down_${IFACE}"
# The backoff file has three lines: the attempts made (the ladder), when the last was made, and the
# FAILED alerts sent since the outage began (ID-650). The first two climb with every attempt and are
# cleared only by a healthy check, so a tunnel that is rebuilt and fails again keeps climbing. The
# third is cleared by a SUCCESS as well, because that closes the outage: read as "failed rebuilds on
# record", the attempt count made the next healthy check after a successful rebuild email RECOVERED
# for a failure that never happened. A file from an older script has two lines, and reads as no alerts.
fails_get() {
  FAILN=0
  [ -f "$BACKOFFFILE" ] && { read -r FAILA; read -r FAILB; read -r FAILN; } < "$BACKOFFFILE"
  case "$FAILN" in ''|*[!0-9]*) FAILN=0 ;; esac
}
fails_set() {
  FAILA=0
  FAILB=0
  [ -f "$BACKOFFFILE" ] && { read -r FAILA; read -r FAILB; } < "$BACKOFFFILE"
  case "$FAILA" in ''|*[!0-9]*) FAILA=0 ;; esac
  case "$FAILB" in ''|*[!0-9]*) FAILB=0 ;; esac
  printf '%s\n%s\n%s\n' "$FAILA" "$FAILB" "$1" > "$BACKOFFFILE"
}
# Alerts not delivered, so the next email that gets through says how many were missed.
UNSENTFILE="/tmp/watchdog_unsent_${IFACE}"
CACERT="__CACERT__"
JQ="__JQ__"
# tlsv1.2 is a MINIMUM; requiring 1.3 failed addKey with curl 35 (handshake).
CURLPLAIN="curl -s --max-time 15 --connect-timeout 8 --tlsv1.2"
# Encrypted name lookups (ID-307). ASUS's curl IGNORES --doh-url on both firmwares - measured
# 2026-09-30, a DoH server pointed at nothing still fetched the page - so the script asks the DoH
# server itself (doh_a, below) and hands curl the answer with --resolve. DOHURL is empty when none
# is set; DOHHOST:443 is pinned to DOHIPS, so finding the DoH server needs no lookup of its own.
DOHURL="__DOHURL__"
DOHHOST="__DOHHOST__"
DOHIPS="__DOHIPS__"
DOHDESC="__DOHDESC__"
DOHBAD="__DOHBAD__"
CURLB="$CURLPLAIN"
CURL="$CURLB --fail"
TMPMAIL="/tmp/mail_${IFACE}.txt"
TMPSRV="/tmp/${IFACE}_servers.txt"
TMPSRVRAW="/tmp/${IFACE}_servers_raw.json"
# PIA's signature on its server list (ID-325): the key, the JSON the signature covers, and the
# signature. Then the last list that passed, kept so a list that fails can be refused without
# stopping every rebuild, and the date it passed.
SLKEY="/tmp/${IFACE}_serverlist_key.pem"
SLDATA="/tmp/${IFACE}_serverlist.json"
SLSIG="/tmp/${IFACE}_serverlist.sig"
SLGOOD="__SLGOOD__"
SLGOODDATE="__SLGOODDATE__"
# The date of the list in use when it isn't today's download; empty when the download passed.
SLFALLBACK=""
TMPERR="/tmp/${IFACE}_curl.err"
TMPTOK="/tmp/${IFACE}_token.json"
SERVERLIST_URL="https://serverlist.piaservers.net/vpninfo/servers/v6"
TOKEN_URL="https://www.privateinternetaccess.com/gtoken/generateToken"
CASUM="__PIACASUM__"

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOGFILE"
  logger -t "$LOGTAG" "$IFACE: $1"
}

# Said before a name is looked up in ordinary DNS although a DoH server was chosen (ID-928). With none chosen, the run has
# already said that no lookup is encrypted.
in_the_clear() { [ -z "$DOHURL" ] || log "Looking up $1 in ordinary DNS, $2"; }

nvset() { nvram set "${K}$1"; }

# PIA's key for its server list, from PIA's own desktop client (ID-325).
list_key() {
  cat > "$SLKEY" <<'SLKEYEOF'
__PIALISTKEY__
SLKEYEOF
}

# PIA's certificate authority, the only one the key registration trusts, carried here and never downloaded (ID-927). The whole
# file is compared, not the certificate's fingerprint: curl trusts every certificate in the file, and a fingerprint is the first
# one's. 0 when $CACERT is PIA's, written from the copy below if it was missing or anything else.
ca_is_pias() { [ "$(openssl dgst -sha256 "$CACERT" 2>/dev/null | sed 's/.*= *//')" = "$CASUM" ]; }
ca_ready() {
  ca_is_pias && return 0
  CAWAS=0
  [ -f "$CACERT" ] && CAWAS=1
  mkdir -p "${CACERT%/*}"
  cat > "$CACERT.new" <<'CAEOF' && mv "$CACERT.new" "$CACERT"
__PIACA__
CAEOF
  ca_is_pias || return 1
  if [ "$CAWAS" = 1 ]; then
    log "PIA's CA certificate on the router was not the one the app carries, and has been replaced"
  else
    log "PIA's CA certificate written to $CACERT"
  fi
}

# 0 when $1, a server list as PIA sends it, carries PIA's signature. PIA sends the JSON on one line, a
# blank line, then the signature in base64. The JSON the signature covers is left in $SLDATA, and
# that, never the download, is what the rebuild reads.
list_verified() {
  rm -f "$SLDATA" "$SLSIG"
  [ -s "$1" ] || return 1
  list_key
  head -1 "$1" | tr -d '\n' > "$SLDATA"
  sed '1d;/^$/d' "$1" | openssl base64 -d > "$SLSIG" 2>/dev/null
  [ -s "$SLDATA" ] && [ -s "$SLSIG" ] && openssl dgst -sha256 -verify "$SLKEY" -signature "$SLSIG" "$SLDATA" >/dev/null 2>&1
}

# Read NVRAM config
PRIMARY_IP="$(nvram get ${K}wd_primary_ip)"
SECONDARY_IP="$(nvram get ${K}wd_secondary_ip)"
EMAIL_ON="$(nvram get ${K}wd_email_enabled)"
EMAIL_FROM="$(nvram get ${K}wd_email_from)"
EMAIL_TO="$(nvram get ${K}wd_email_to)"
EMAIL_SUBJECT="$(nvram get ${K}wd_email_subject)"
# The default words follow the email's language; the user's own are never changed.
[ "$EMAIL_SUBJECT" != "{{en:mailSubjectDefault}}" ] || EMAIL_SUBJECT="$(echo "{{mailSubjectDefault}}" | u8)"
SMTP_SERVER="$(nvram get ${K}wd_smtp_server)"
SMTP_USER="$(nvram get ${K}wd_smtp_user)"
SMTP_PASS="$(nvram get ${K}wd_smtp_pass)"
SMTP_HOST="${SMTP_SERVER%:*}"
SMTP_PORT="${SMTP_SERVER##*:}"
# The host reaches sendmail's -H helper, which a shell runs, so only a plain name and port go
# through, whatever NVRAM holds (ID-237).
SMTP_BAD=0
case "$SMTP_HOST" in ''|*[!A-Za-z0-9.-]*) SMTP_BAD=1 ;; esac
case "$SMTP_PORT" in ''|*[!0-9]*) SMTP_BAD=1 ;; esac
DESC="$(nvram get ${K}desc)"
# PIA region ids carry no prefix; strip the app's for the lookup (tolerates older names).
REGION="${DESC#pia-}"
# Kill switch: put back what the user set. Empty (always, on stock) means off.
ENFORCE="$(nvram get ${K}enforce)"
[ -n "$ENFORCE" ] || ENFORCE=0
INTERVAL="$(nvram get ${K}wd_check_interval)"
# Whether this copy of the app was bought from a store, written when it deployed this script (ID-888): "1" ends the email with a
# review ask, anything else with a donation ask.
STOREBOUGHT="$(nvram get ${K}wd_store_bought)"
__KILLSW__
PIA_USER="$(nvram get cfg_pia_wg_user)"
PIA_PASS="$(nvram get cfg_pia_wg_password)"

log "Watchdog started for $IFACE${APPVER:+ [script $APPVER]}"

# A tunnel the user turned off stays off. Only an explicit "0" stands down; a deploy runs anyway.
ENABLED="$(nvram get ${K}enable)"
if [ "$RUNMODE" != "deploy" ] && [ "$ENABLED" = "0" ]; then
  log "$IFACE is disabled in the router; standing down until it is enabled again"
  exit 0
fi

# Still wanted? A DISABLE or DELETE during the cron wait must win; the open script runs on regardless,
# and a deleted slot's enable flag is empty, not "0" (ID-240).
if [ "$WAITED" = "1" ] && ! cru l 2>/dev/null | grep -qw "watchdog_$IFACE"; then
  log "$IFACE's watchdog was paused or removed while this run waited; standing down"
  exit 0
fi
if [ "$RUNMODE" != "deploy" ] && [ -z "$(nvram get ${K}wd_check_interval)" ]; then
  log "$IFACE has no watchdog settings; standing down"
  exit 0
fi
# Until NTP has set the router's clock, every certificate looks "not yet valid", so PIA, the CA
# download and the alert email all fail, and Merlin starts no WireGuard client at all. Only an
# explicit "0" waits: firmware without the setting carries on (ID-583).
if [ "$RUNMODE" != "deploy" ] && [ "$(nvram get ntp_ready)" = "0" ]; then
  log "Waiting for the router's clock (NTP hasn't set it yet); not checking $IFACE until it has"
  exit 0
fi

# Lifetime counters. Reconfigures are rare, so one nvram commit per event is an acceptable flash
# cost; a broken tunnel retrying forever is what the token backoff is for.
bump() {
  # A deploy run is not a reconfigure, even when it had to rebuild the tunnel to get started.
  # Counting it as one made "N successful reconfigurations" climb every time a watchdog was saved.
  [ "$RUNMODE" = "deploy" ] && return 0
  [ -n "$(nvram get cfg_pia_wg_sdate)" ] || nvram set cfg_pia_wg_sdate="$(date '+%Y-%m-%d')"
  BN="$(nvram get $1)"
  case "$BN" in ''|*[!0-9]*) BN=0 ;; esac
  nvram set "$1=$((BN + 1))"
  nvram commit
}

__EMAILFUNCS__

# Seconds since midnight, on this router's clock, at the epoch time $1. Worked out from today's clock, so BusyBox's date needs no -d.
tod_secs() {
  TS_E="$1"
  TS_N="$(date +%s)"
  set -- $(date '+%H %M %S')
  TS_H="${1#0}"
  TS_M="${2#0}"
  TS_S="${3#0}"
  TS_T=$(( (${TS_H:-0} * 3600 + ${TS_M:-0} * 60 + ${TS_S:-0} + TS_E - TS_N) % 86400 ))
  [ "$TS_T" -ge 0 ] || TS_T=$((TS_T + 86400))
  echo "$TS_T"
}

# HH:MM:SS at the epoch time $1.
clk() {
  CK_T="$(tod_secs "$1")"
  printf '%02d:%02d:%02d' $((CK_T / 3600)) $((CK_T % 3600 / 60)) $((CK_T % 60))
}

# "5m 06s", "2h 05m" or "3d 4h" for $1 seconds.
dur() {
  DU_S="$1"
  if [ "$DU_S" -ge 86400 ]; then
    printf '%dd %dh' $((DU_S / 86400)) $((DU_S % 86400 / 3600))
  elif [ "$DU_S" -ge 3600 ]; then
    printf '%dh %02dm' $((DU_S / 3600)) $((DU_S % 3600 / 60))
  else
    printf '%dm %02ds' $((DU_S / 60)) $((DU_S % 60))
  fi
}

# HH:MM of the first cron tick at or after the epoch time $1: the schedule is */INTERVAL, so a tick is a minute of the hour that
# INTERVAL divides. NEXTIN is how many minutes away that is.
next_tick() {
  NT_T="$(tod_secs "$1")"
  NT_NOW="$(tod_secs "$(date +%s)")"
  case "$INTERVAL" in ''|*[!0-9]*|0) NT_I=1 ;; *) NT_I="$INTERVAL" ;; esac
  NT_MIN=$(( (NT_T + 59) / 60 ))
  NT_H=$((NT_MIN / 60))
  NT_M=$(( (NT_MIN % 60 + NT_I - 1) / NT_I * NT_I ))
  if [ "$NT_M" -ge 60 ]; then NT_H=$((NT_H + 1)); NT_M=0; fi
  NT_AT=$(( (NT_H * 3600 + NT_M * 60) % 86400 ))
  NEXTIN=$(( ((NT_AT - NT_NOW + 86400) % 86400 + 30) / 60 ))
  NEXTAT="$(printf '%02d:%02d' $((NT_AT / 3600)) $((NT_AT % 3600 / 60)))"
}

# What is known of the outage, from the status file (/tmp, gone at a reboot, and one written by an older build carries no epoch):
# DOWNDUR how long, LASTGOODE and LASTGOODT when the tunnel was last seen good, UPFOR how long it had been up before that.
# All empty when unknown, and the email then leaves them out rather than print a made-up duration.
down_calc() {
  DOWNDUR=""
  LASTGOODE=""
  LASTGOODT=""
  UPFOR=""
  [ -f "$STATUSFILE" ] || return 1
  read -r LGE LGD < "$STATUSFILE"
  case "$LGE" in ''|*[!0-9]*) return 1 ;; esac
  DN_S=$(( $(date +%s) - LGE ))
  [ "$DN_S" -ge 0 ] || DN_S=0
  DOWNDUR="$(dur "$DN_S")"
  LASTGOODE="$LGE"
  LASTGOODT="$LGD $(date '+%z')"
  if [ -f "$UPFILE" ]; then
    read -r UPE < "$UPFILE"
    case "$UPE" in ''|*[!0-9]*) UPE="" ;; esac
    if [ -n "$UPE" ] && [ $((LGE - UPE)) -ge 60 ]; then UPFOR="$(dur $((LGE - UPE)))"; fi
  fi
  return 0
}

# The address traffic through the tunnel leaves from, and where that is, from PIA's own lookup asked through the tunnel, as NETWORK
# asks it (network_lookup.dart): no one else is told anything. The request is aimed by a rule for its one address into the tunnel's
# table, read back before anything is sent (a route not through the tunnel is never used), and taken out after. EXITIP and EXITPLACE
# stay empty when any step fails, and EXITASKED says a request went out, so a failure of it can be told from a skipped one.
exit_info() {
  EXITIP=""
  EXITPLACE=""
  EXITASKED=0
  XR=""
  XH="www.privateinternetaccess.com"
  XA="$(doh_a "$XH" 2>/dev/null)" || XA=""
  # An exit address in an email isn't worth a lookup in the clear when the user chose encrypted ones (ID-928).
  if [ -z "$XA" ] && [ -n "$DOHURL" ]; then
    log "Encrypted lookup of $XH via $DOHDESC failed, so the email leaves out the address the tunnel leaves from"
    return 0
  fi
  if [ -z "$XA" ]; then
    XA="$(nslookup "$XH" 2>/dev/null | awk '/^Name:/ {n = 1} n && /^Address/ {for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) print $i}' | awk -F. '$1 < 128 && !f {print; f = 1}')"
  fi
  case "$XA" in ''|*[!0-9.]*) return 0 ;; esac
  while ip rule del to "$XA" iif lo lookup "$DNSTABLE" priority 1004 2>/dev/null; do :; done
  ip rule add to "$XA" iif lo lookup "$DNSTABLE" priority 1004 2>/dev/null
  if ip route get "$XA" 2>/dev/null | grep -qE " dev $IFACE( |\$)"; then
    EXITASKED=1
    XR="$($CURLPLAIN --fail --resolve "$XH:443:$XA" "https://$XH/site-api/get-location-info" 2>/dev/null)"
  fi
  while ip rule del to "$XA" iif lo lookup "$DNSTABLE" priority 1004 2>/dev/null; do :; done
  [ -n "$XR" ] || return 0
  EXITIP="$(echo "$XR" | $JQ -r '.ip // empty' 2>/dev/null)"
  case "$EXITIP" in ''|*[!0-9.]*) EXITIP=""; return 0 ;; esac
  XC="$(echo "$XR" | $JQ -r '.cty // empty' 2>/dev/null)"
  XN="$(echo "$XR" | $JQ -r '.cn // empty' 2>/dev/null)"
  EXITPLACE="${XC}${XC:+${XN:+, }}${XN}"
}

# The server the tunnel was on before this rebuild, "name address:port", or empty.
prev_server() {
  PREVSERVER=""
  [ -f "$SERVERFILE" ] && read -r PREVSERVER < "$SERVERFILE"
}

# A likely cause, set where a failure has one (ID-886); empty otherwise, and the email says nothing of a cause.
LIKELY=""

# Why the first check of an outage failed, from the word the run that found it left. A script from before build 627 left the
# whole sentence, in English, which is shown as it is.
first_why() {
  case "$1" in
    down) echo "{{mailWhyDown}}" ;;
    silent) echo "{{mailWhySilent}}" ;;
    "dns "*) echo "{{mailWhyDns}}" ;;
    other) echo "{{mailWhyOther}}" ;;
    *) echo "$1" ;;
  esac
}

# The email's body is HTML, written by the functions above, one for each piece of the page and each filling in what it is passed
# (ID-885). A row or a bullet with no value is dropped rather than printed empty, and a fact the script could not read is simply
# not passed: the email never says what the script does not know (ID-886).
lrow() { [ -n "$2" ] && h_lrow "$1" "$2"; return 0; }
BUL=""
addli() { [ -n "$1" ] && BUL="$BUL$(h_li "$1")"; return 0; }
bul_html() { [ -n "$BUL" ] && h_ul "$BUL"; return 0; }
TLN=0
tl() {
  [ "$TLN" -gt 0 ] && h_tl_rule
  h_tl_row "$1" "$2" "$3" "$4" "${5:-$C_MUTED}"
  TLN=$((TLN + 1))
}

# The tile for how long the tunnel was down: the figure, then when it was last seen good and how long it had been up before.
tile_down() {
  BUL=""
  if [ -n "$DOWNDUR" ]; then
    addli "{{mailTileLastGood}}"
    [ -n "$UPFOR" ] && addli "{{mailTileUpFor}}"
    h_tile "$1" "$DOWNDUR" "$2" "$(bul_html)" "$TW"
  else
    addli "{{mailTileNoCheck}}"
    h_tile "$1" "{{mailTileUnknown}}" "$2" "$(bul_html)" "$TW"
  fi
}

# The tile for the server the tunnel is on, with what is known of it.
tile_server() {
  BUL=""
  [ -n "$SRVRTT" ] && addli "{{mailTilePing}}"
  [ -n "$SRVNAME" ] && addli "$SRVADDR"
  [ -z "$SRVNAME" ] && [ -n "$HSDESC" ] && addli "{{mailTileHandshake}}"
  [ -n "$PREVSERVER" ] && addli "{{mailTileWasServer}}"
  [ -n "$EXITIP" ] && addli "{{mailTileExit}}"
  h_tile "$1" "${SRVNAME:-$SRVADDR}" "$C_OK" "$(bul_html)" "$TW"
}

# The line an inbox shows beside the subject.
preheader_line() {
  PREDUR="$DOWNDUR"
  case "$STATUS" in
    SUCCESS)
      [ -n "$PREDUR" ] || PREDUR="{{mailForUnknownTime}}"
      if [ "$RUNMODE" = "deploy" ]; then echo "{{mailPreDeployed}}"; else echo "{{mailPreRebuilt}}"; fi ;;
    RECOVERED)
      [ -n "$PREDUR" ] || PREDUR="{{mailAfterUnknownTime}}"
      echo "{{mailPreRecovered}}" ;;
    *)
      if [ "$RUNMODE" = "deploy" ]; then echo "{{mailPreDeployFailed}}"
      elif [ -n "$NEXTAT" ]; then echo "{{mailPreFailedNext}}"
      else echo "{{mailPreFailed}}"; fi ;;
  esac
}

# The headline tiles under the banner.
alert_tiles() {
  TW="50%"
  BUL=""
  if [ "$RUNMODE" = "deploy" ]; then
    TW="100%"
    [ "$STATUS" = "SUCCESS" ] || return 0
    h_tiles_open
    tile_server "{{mailTileConnected}}"
  elif [ "$STATUS" = "RECOVERED" ]; then
    h_tiles_open
    tile_down "{{mailTileWasDown}}" "$C_WARN"
    h_tiles_gap
    BUL=""
    addli "{{mailTileRecoveredBefore}}"
    h_tile "{{mailTileFailedRebuilds}}" "$PRIORFAILS" "$C_WARN" "$(bul_html)" "$TW"
  elif [ "$STATUS" = "SUCCESS" ]; then
    h_tiles_open
    tile_down "{{mailTileWasDown}}" "$C_WARN"
    h_tiles_gap
    tile_server "{{mailTileReconnected}}"
  else
    h_tiles_open
    tile_down "{{mailTileIsDown}}" "$C_ERR"
    h_tiles_gap
    BUL=""
    addli "{{mailTileSinceSuccess}}"
    h_tile "{{mailRowAttempt}}" "#${CNT:-1}" "$C_WARN" "$(bul_html)" "$TW"
  fi
  h_tiles_close
}

# What the script itself checked after a rebuild, each ticked or crossed, and only the ones it ran.
alert_checks() {
  [ "$STATUS" = "SUCCESS" ] && [ "$RUNMODE" != "deploy" ] || return 0
  h_sec_open "{{mailChecks}}"
  if [ -n "$SRVNAME" ]; then h_check "$C_OK" "$TICK" "{{mailCheckHandshake}}"; else h_check "$C_OK" "$TICK" "{{mailCheckHandshakeUnnamed}}"; fi
  case "$POSTDNS" in
    0) h_check "$C_OK" "$TICK" "{{mailCheckDnsOk}}" ;;
    1) h_check "$C_ERR" "$CROSS" "{{mailCheckDnsBad}}" ;;
  esac
  if [ -n "$EXITIP" ]; then
    h_check "$C_OK" "$TICK" "{{mailCheckExitOk}}"
  elif [ "$EXITASKED" = "1" ]; then
    h_check "$C_ERR" "$CROSS" "{{mailCheckExitBad}}"
  fi
  h_sec_close
}

# Times the script holds: the last good check, the first failed one, a WAN outage on the way, this attempt, and how it ended.
alert_timeline() {
  [ "$RUNMODE" != "deploy" ] || return 0
  h_sec_open "{{mailTimeline}}"
  TLN=0
  # A second sentence, when the length of the outage is known.
  TLDOWN=""
  [ -n "$DOWNDUR" ] && TLDOWN=" {{mailTimeDownFor}}"
  [ -n "$LASTGOODE" ] && tl "$(clk "$LASTGOODE")" "{{mailTimeLastGood}}" "$C_OK" "$DOT"
  [ -n "$FIRSTE" ] && tl "$(clk "$FIRSTE")" "{{mailTimeFirstFail}}" "$C_WARN" "$DOT"
  if [ -n "$WANF" ]; then
    tl "$(clk "$WANF")" "{{mailTimeWan}}" "$C_WARN" "$DOT"
  fi
  if [ "$STATUS" != "RECOVERED" ] && [ -n "$ATTSTART" ]; then
    if [ "$DNSDEAD" = "1" ]; then ATTWORD="{{mailTimeNamesLost}}"; else ATTWORD="{{mailTimeLost}}"; fi
    tl "$(clk "$ATTSTART")" "$ATTWORD" "$C_ERR" "$DOT"
  fi
  NOWC="$(clk "$(date +%s)")"
  case "$STATUS" in
    SUCCESS) tl "$NOWC" "{{mailTimeRebuilt}}$TLDOWN" "$C_OK" "$DOT" ;;
    RECOVERED) tl "$NOWC" "{{mailTimeRecovered}}$TLDOWN" "$C_OK" "$DOT" ;;
    *)
      tl "$NOWC" "{{mailTimeFailed}}" "$C_ERR" "$DOT"
      [ -n "$NEXTAT" ] && tl "$NEXTAT" "{{mailTimeNext}}" "$C_WARN" "$DOTP" "$C_WARN" ;;
  esac
  h_sec_close
}

# The last lines of the router log, each in the tone the watchdog log screen gives it.
alert_log() {
  [ "$UPSTATUS" != "1" ] || return 0
  h_log_open
  LOGFIRST=1
  tail -10 "$LOGFILE" | while IFS= read -r LOGL; do
    [ "$LOGFIRST" = "1" ] || printf '\n'
    LOGFIRST=0
    if echo "$LOGL" | grep -qiE "$LOGERR"; then h_log_error "$LOGL"
    elif echo "$LOGL" | grep -qE "$LOGOK"; then h_log_success "$LOGL"
    else h_log_normal "$LOGL"; fi
  done
  h_log_close
}

# The whole message, in the order buildEmailHtml puts the pieces.
alert_body() {
  case "$STATUS" in
    SUCCESS) BANNER=h_banner_success; HL="$HL_SUCCESS"; [ "$RUNMODE" = "deploy" ] && HL="$HL_DEPLOYED" ;;
    RECOVERED) BANNER=h_banner_recovered; HL="$HL_RECOVERED" ;;
    *) BANNER=h_banner_failed; HL="$HL_FAILED"; [ "$RUNMODE" = "deploy" ] && HL="$HL_DEPLOYFAIL" ;;
  esac
  CAUSE=""
  [ "$STATUS" = "FAILED" ] && [ "$RUNMODE" != "deploy" ] && CAUSE="$LIKELY"
  # The first failed check of this outage, and the WAN outage that stopped any run before a rebuild.
  FIRSTE=""
  FIRSTWHY=""
  WANF=""
  WANL=""
  WANC=""
  if [ "$RUNMODE" != "deploy" ]; then
    [ -f "$FIRSTFAILFILE" ] && { read -r FIRSTE; read -r FIRSTWHY; } < "$FIRSTFAILFILE"
    case "$FIRSTE" in ''|*[!0-9]*) FIRSTE=""; FIRSTWHY="" ;; *) FIRSTWHY="$(first_why "$FIRSTWHY")" ;; esac
    [ -f "$WANDOWNFILE" ] && { read -r WANF; read -r WANL; read -r WANC; } < "$WANDOWNFILE"
    case "$WANF$WANL$WANC" in *[!0-9]*) WANF=""; WANL=""; WANC="" ;; esac
    [ -n "$WANF" ] && [ -n "$WANL" ] && [ -n "$WANC" ] || { WANF=""; WANL=""; WANC=""; }
  fi
  h_open "$(preheader_line)" "$IFACE:$DESC"
  $BANNER "$HL" "$IFACE:$DESC" "$OPENING"
  [ -n "$CAUSE" ] && h_cause "$CAUSE"
  h_banner_end
  alert_tiles
  h_sec_open "{{mailWhatHappened}}"
  lrow "{{mailRowEvent}}" "$DETAIL"
  lrow "{{mailRowFailedCheck}}" "$FIRSTWHY"
  lrow "{{mailRowKillSwitch}}" "$KILLSW"
  lrow "{{mailRowAttempt}}" "$ATTEMPTV"
  lrow "{{mailRowNextAttempt}}" "$NEXTV"
  lrow "{{mailRowInterval}}" "$INTERVALV"
  h_sec_close
  # Only when this tunnel is the default connection; never set on Merlin.
  [ -n "$DEFNOTE" ] && h_note "{{mailNoteDefault}}" "$DEFNOTE"
  # Every run that falls back says so, in the email it sends anyway (ID-325).
  if [ -n "$SLFALLBACK" ]; then
    h_note "{{mailNoteList}}" "{{mailListFallback}}"
  fi
  alert_checks
  [ "$UPSTATUS" = "1" ] || h_whattodo
  alert_timeline
  h_sec_open "{{mailRouter}}"
  lrow "{{mailRowName}}" "$RNAME ($LANIP)"
  lrow "{{mailRowModel}}" "{{mailModelValue}}"
  lrow "{{mailRowTime}}" "$(date '+%Y-%m-%d %H:%M:%S %z')"
  lrow "{{mailRowUptime}}" "$(uptime | sed 's/^ *//')"
  lrow "{{mailRowWatchdog}}" "$WDROW"
  h_sec_close
  MISSLINE=""
  if [ "$MISSED" -gt 0 ]; then
    [ -n "$MISSEDAT" ] || MISSEDAT="{{mailUnknownMoment}}"
    MISSLINE="$(h_missed "{{mailMissed}}")"
  fi
  h_history "$OKN" "$FAILN" "$SDATE" "$MISSLINE"
  alert_log
  # The ask at the end follows how this copy of the app was got (ID-888): a store's review ask for a store purchase, a donation
  # ask for any other. The app wrote it when it deployed this script.
  if [ "$STOREBOUGHT" = "1" ]; then h_ending_review; else h_ending_donation; fi
  h_signoff
  h_footer "$IFACE:$DESC"
  h_close
}

# Email alert
send_alert() {
  STATUS="$1"
  DETAIL="$2"
  # SUCCESS and RECOVERED report a tunnel that is up, so they read in the past tense and carry
  # neither the steps to take nor the log; FAILED and ERROR report one that is not (ID-628).
  UPSTATUS=0
  case "$STATUS" in SUCCESS|RECOVERED) UPSTATUS=1 ;; esac
  # The status as the subject says it. $STATUS itself is what this script and its log go by, and stays as it is.
  case "$STATUS" in
    SUCCESS) STATUSW="{{mailStatusSuccess}}" ;;
    RECOVERED) STATUSW="{{mailStatusRecovered}}" ;;
    *) STATUSW="{{mailStatusFailed}}" ;;
  esac
  STATUSW="$(echo "$STATUSW" | u8)"
  [ "$EMAIL_ON" = "1" ] || return 0
  if [ "$SMTP_BAD" = 1 ]; then
    log "Email not sent: the SMTP server setting is not a plain host:port. Fix it on the WATCHDOG form and SAVE & DEPLOY"
    return 0
  fi
  [ -n "$SMTP_HOST" ] || { log "Email enabled but SMTP server is not configured"; return 0; }

  if [ "$UPSTATUS" != "1" ]; then
    KILLSW="$KILLSW_DOWN"
    DEFNOTE="$DEFNOTE_DOWN"
  elif [ "$RUNMODE" = "deploy" ]; then
    KILLSW="$KILLSW_UP"
    DEFNOTE="$DEFNOTE_UP"
  else
    KILLSW="$KILLSW_FIXED"
    DEFNOTE="$DEFNOTE_FIXED"
  fi

  if [ "$RUNMODE" = "deploy" ]; then
    if [ "$STATUS" = "SUCCESS" ]; then
      OPENING="{{mailOpenDeployed}}"
    else
      OPENING="{{mailOpenDeployFailed}}"
    fi
  else
    if [ "$STATUS" = "RECOVERED" ]; then
      OPENING="{{mailOpenRecovered}}"
    elif [ "$STATUS" = "SUCCESS" ]; then
      OPENING="{{mailOpenRebuilt}}"
    else
      OPENING="{{mailOpenFailed}}"
    fi
  fi

  RNAME="$(nvram get ddns_hostname_x)"
  LANIP="$(nvram get lan_ipaddr)"
  [ -n "$RNAME" ] || RNAME="$(nvram get lan_hostname)"
  [ -n "$RNAME" ] || RNAME="$LANIP"
  SDATE="$(nvram get cfg_pia_wg_sdate)"
  [ -n "$SDATE" ] || SDATE="$(date '+%Y-%m-%d')"
  OKN="$(nvram get cfg_pia_wg_reconfig_ok)"
  FAILN="$(nvram get cfg_pia_wg_reconfig_fail)"
  case "$OKN" in ''|*[!0-9]*) OKN=0 ;; esac
  case "$FAILN" in ''|*[!0-9]*) FAILN=0 ;; esac
  WDROW="$IFACE:$DESC"
  [ -n "$APPVER" ] && WDROW="{{mailDeployedBy}}"
  MISSED=0
  MISSEDAT=""
  if [ -f "$UNSENTFILE" ]; then
    { read -r MISSED; read -r MISSEDAT; } < "$UNSENTFILE"
    case "$MISSED" in ''|*[!0-9]*) MISSED=0 ;; esac
  fi

__MAILHDR__
  alert_body >> "$TMPMAIL"

  TMPERR="/tmp/wd_smtp_err_$$"
  # ID-077: the address first, then the mailer, then the entry goes straight back out.
  resolve_smtp
  if [ -n "$SMTP_IP" ]; then
    SMTPCONN="-connect $SMTP_IP:$SMTP_PORT -servername $SMTP_HOST -verify_hostname $SMTP_HOST"
    hosts_add
    log "SMTP host resolved privately to $SMTP_IP"
  else
    # The name is checked on this path too (ID-310). -verify_return_error alone checks the chain,
    # not the name: measured 2026-09-30, openssl accepted www.cloudflare.com's certificate for an
    # SMTP connection, and refused it with -verify_hostname ("Hostname mismatch").
    SMTPCONN="-connect $SMTP_HOST:$SMTP_PORT -servername $SMTP_HOST -verify_hostname $SMTP_HOST"
  fi
__MAILCMD__

  MAIL_EXIT=$?
  hosts_clean
  rm -f "$TMPMAIL"

  if [ "$MAIL_EXIT" -ne 0 ]; then
    # Remember it, so the next email that gets through can say one was missed.
    printf '%s\n%s\n' "$((MISSED + 1))" "$(date '+%Y-%m-%d %H:%M:%S')" > "$UNSENTFILE"
    SMTP_ERR=$(cat "$TMPERR" 2>/dev/null | tail -20 | tr '\n' '|')
    log "Email FAILED (mailer exit=$MAIL_EXIT) stderr=[${SMTP_ERR:-none}]"
    # How name resolution looked then (the 2026-09-06 alert failed with no record of it). The
    # route's interface only: this log is quoted in emails, and the full route names the WAN address.
    NS="$(awk '/^nameserver/ {printf "%s ", $2}' /etc/resolv.conf 2>/dev/null)"
    NSDEV="$(ip route get "${NS%% *}" 2>/dev/null | awk '!f {for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); f = 1; break}}')"
    in_the_clear "$SMTP_HOST" "to record why the email failed"
    LOOKUP="$(nslookup "$SMTP_HOST" 2>&1 | tail -n +3 | grep -m 2 -E 'Address|resolve' | tr '\n' ' ')"
    log "Email diag: resolv.conf [${NS:-none}] via ${NSDEV:-unknown}; $SMTP_HOST resolves to [${LOOKUP:-nothing}]"

    # No nc probe: BusyBox here is `nc IPADDR PORT` with no options, so `nc -w 5` failed on a
    # usage error and called every host unreachable. openssl answers the same question honestly.
    TMPDIAG="/tmp/wd_smtp_diag_$$"
    printf 'QUIT\r\n' | openssl s_client \
      -connect "$SMTP_HOST:$SMTP_PORT" \
      -CAfile /etc/ssl/certs/ca-certificates.crt \
      2>&1 | tail -20 > "$TMPDIAG"
    TLS_OUT=$(cat "$TMPDIAG" 2>/dev/null | tr '\n' '|')
    log "Email diag: SMTP probe [${TLS_OUT:-none}]"
    rm -f "$TMPDIAG"
  else
    # Delivered, so the backlog has been reported and can go.
    rm -f "$UNSENTFILE"
    log "Alert email sent ($STATUS)"
  fi

  rm -f "$TMPERR"
}

# -- Does this tunnel resolve names? (ID-078) ------------------------------------------------------
# Asks the slot's first DNS server, through this tunnel only: via the WAN a stopped slot would pass.
DNS1="$(nvram get ${K}dns | tr ',' ' ' | awk '{print $1}')"
DNSTABLE=__DNSTABLE__
DNSFAILFILE="/tmp/watchdog_dnsfail_${IFACE}"
DNSRULE=0
DNSDEAD=0

# A rule this script added, removed. Priority 1000 is the marker: nothing else on the router uses it.
dns_rule_clean() {
  [ "$DNSRULE" = "1" ] || return 0
  ip rule del to "$DNS1" iif lo lookup "$DNSTABLE" priority 1000 2>/dev/null
  DNSRULE=0
}

# Anything left behind by a run of THIS slot that was killed mid-probe. Only this slot's table:
# sweeping them all deleted the rule another slot's watchdog was using that second, and its
# lookup went out the wrong way (ID-193).
dns_rule_sweep() {
  ip rule show 2>/dev/null | awk -v t="$DNSTABLE" '$1 == "1000:" && $NF == t {print $5}' | while read -r A; do
    [ -n "$A" ] && ip rule del to "$A" iif lo lookup "$DNSTABLE" priority 1000 2>/dev/null
  done
}

# One probe at a time across every slot. The firmware's own DNS rules send the router's lookups
# out of the highest-numbered tunnel, so two watchdogs probing the same server in the same second
# share one route, and one of them asks through the other's tunnel (ID-193).
DNSLOCK="/tmp/cfg-pia-wg-dnsprobe.lock"
DNSLOCKED=0
dns_lock() {
  DLW=0
  until mkdir "$DNSLOCK" 2>/dev/null; do
    DLW=$((DLW + 1))
    # A probe takes at most eight seconds, so a lock this old was left by a killed run.
    if [ "$DLW" -ge 20 ]; then rm -rf "$DNSLOCK"; mkdir "$DNSLOCK" 2>/dev/null; break; fi
    sleep 1
  done
  DNSLOCKED=1
}
dns_unlock() {
  [ "$DNSLOCKED" = "1" ] || return 0
  rmdir "$DNSLOCK" 2>/dev/null
  DNSLOCKED=0
}

# 0 the server answered, 1 it did not, 2 the question could not be asked through this tunnel.
dns_probe() {
  [ -n "$DNS1" ] || { log "No DNS server set on $IFACE; skipping the name check"; return 2; }
  dns_lock
  if ! ip route get "$DNS1" 2>/dev/null | grep -q " dev $IFACE"; then
    ip rule add to "$DNS1" iif lo lookup "$DNSTABLE" priority 1000 2>/dev/null
    DNSRULE=1
    if ! ip route get "$DNS1" 2>/dev/null | grep -q " dev $IFACE"; then
      # The stopped-slot case. Asking anyway would send the lookup out of the WAN and pass.
      log "Could not aim a lookup at $DNS1 through $IFACE; skipping the name check"
      dns_rule_clean
      dns_unlock
      return 2
    fi
  fi
  # Bounded by hand: this BusyBox has no `timeout`, and its nslookup waits 20 seconds. A healthy
  # lookup through a tunnel measured 0.5s, a cold one 2.1s.
  nslookup example.com "$DNS1" >/dev/null 2>&1 &
  NSPID=$!
  NSW=0
  while [ "$NSW" -lt 6 ] && kill -0 "$NSPID" 2>/dev/null; do
    sleep 1
    NSW=$((NSW + 1))
  done
  if kill -0 "$NSPID" 2>/dev/null; then
    kill -9 "$NSPID" 2>/dev/null
    wait "$NSPID" 2>/dev/null
    DNSRC=1
  else
    wait "$NSPID"
    DNSRC=$?
  fi
  dns_rule_clean
  dns_unlock
  return "$DNSRC"
}

# The router's own resolver (ID-194): logged, never a reason to rebuild, since a dead dnsmasq or
# stubby is not this tunnel's fault. Bounded like dns_probe.
router_resolver_check() {
  nslookup example.com 127.0.0.1 >/dev/null 2>&1 &
  RRPID=$!
  RRW=0
  while [ "$RRW" -lt 6 ] && kill -0 "$RRPID" 2>/dev/null; do
    sleep 1
    RRW=$((RRW + 1))
  done
  if kill -0 "$RRPID" 2>/dev/null; then
    kill -9 "$RRPID" 2>/dev/null
    wait "$RRPID" 2>/dev/null
    log "Router resolver FAILED: no answer from 127.0.0.1 in 6s, __RRTAIL__"
  elif wait "$RRPID"; then
    log "Router resolver OK"
  else
    log "Router resolver FAILED: 127.0.0.1 could not look up example.com, __RRTAIL__"
  fi
}

# curl's exit code in words, for the email (ID-844): "curl exit 28" told a reader nothing. curl's own line stays in the
# router log, which the FAILED email carries the end of. Left in two readings, as abort takes them: CURLL and CURLE.
curl_words() {
  case "$1" in
    6) CURLL="{{en:mailCurlLookup}}"; CURLE="{{mailCurlLookup}}" ;;
    7) CURLL="{{en:mailCurlConnect}}"; CURLE="{{mailCurlConnect}}" ;;
    22) CURLL="{{en:mailCurlRefused}}"; CURLE="{{mailCurlRefused}}" ;;
    28) CURLL="{{en:mailCurlSlow}}"; CURLE="{{mailCurlSlow}}" ;;
    35) CURLL="{{en:mailCurlSecure}}"; CURLE="{{mailCurlSecure}}" ;;
    60) CURLL="{{en:mailCurlTrust}}"; CURLE="{{mailCurlTrust}}" ;;
    *) CURLL="{{en:mailCurlOther}}"; CURLE="{{mailCurlOther}}" ;;
  esac
}

# Whether the router can look a host up itself, through its own resolver (ID-844). Bounded like dns_probe.
router_can_look_up() {
  in_the_clear "$1" "to find out whether the router's own lookups work"
  nslookup "$1" 127.0.0.1 >/dev/null 2>&1 &
  RLPID=$!
  RLW=0
  while [ "$RLW" -lt 6 ] && kill -0 "$RLPID" 2>/dev/null; do
    sleep 1
    RLW=$((RLW + 1))
  done
  if kill -0 "$RLPID" 2>/dev/null; then
    kill -9 "$RLPID" 2>/dev/null
    wait "$RLPID" 2>/dev/null
    return 1
  fi
  wait "$RLPID"
}

# Whose end a request to a host with no answer failed at (ID-844). The router's own lookups go through the running
# tunnels' DNS rules (ARCHITECTURE table row 8), so a dead tunnel that carries them stops a rebuild reaching PIA, and
# the email blamed PIA. An address already found (encrypted, in $RES) or a lookup that answers leaves it at PIA's end.
# Left in two readings: ENDL for the log and ENDE for the email.
no_answer_why() {
  if [ -n "$RES" ] || router_can_look_up "$1"; then
    ENDL="{{en:mailEndPia}}"
    ENDE="{{mailEndPia}}"
    return 0
  fi
  ENDL="{{en:mailEndRouter}}"
  ENDE="{{mailEndRouter}}"
  # Stock only (DEFIDX is stock's): the firmware's rule for a DNS address this slot uses sends the router's lookups through it.
  if [ -n "$DEFIDX" ] && ip rule show 2>/dev/null | grep -qE "to [0-9.]+ iif lo lookup $((10 - SLOT))( |\$)"; then
    ENDL="{{en:mailEndRouterTunnel}}"
    ENDE="{{mailEndRouterTunnel}}"
  fi
}

# -- Encrypted lookups, done here because curl will not (ID-307) --------------------------------
#
# One DNS query for an A record (RFC 1035), POSTed to the DoH server as RFC 8484 says every DoH
# server must accept, at the address the form gave. The answer is binary, and stock has no
# hexdump or od (ARCHITECTURE 7.8, measured on stock 2026-09-30), so openssl turns it into base64 and awk reads that. Prints the first IPv4
# address, or nothing: an empty answer is what every failure looks like, and the caller then
# falls back to ordinary DNS and says so. Nothing here names the looked-up host on curl's
# command line, so /jffs/curllst never records it.
DOHQ="/tmp/${IFACE}_doh_q.bin"
DOHA="/tmp/${IFACE}_doh_a.bin"
# base64 to bytes, then: QR set and RCODE 0, skip the question, walk the answers (a CNAME may come
# first; a name may end in a compression pointer) and print the first class IN, type A, 4-byte one.
DOH_AWK='__DOHAWK__'
doh_a() {
  [ -n "$DOHURL" ] || return 1
  # A hostname only: letters, digits, dots and hyphens, no empty or over-long label.
  case "$1" in ''|*[!A-Za-z0-9.-]*|.*|*..*) return 1 ;; esac
  {
    printf '\000\000\001\000\000\001\000\000\000\000\000\000'
    for L in $(echo "${1%.}" | tr '.' ' '); do
      [ "${#L}" -le 63 ] || return 1
      printf "\\$(printf '%03o' "${#L}")%s" "$L"
    done
    printf '\000\000\001\000\001'
  } > "$DOHQ" || return 1
  $CURLPLAIN --fail -H 'content-type: application/dns-message' -H 'accept: application/dns-message' \
    --data-binary @"$DOHQ" --resolve "$DOHHOST:443:$DOHIPS" -o "$DOHA" "$DOHURL" 2>/dev/null
  DOHRC=$?
  : > /jffs/curllst
  DOHIP=""
  [ "$DOHRC" -eq 0 ] && DOHIP="$(openssl base64 -A -in "$DOHA" 2>/dev/null | awk "$DOH_AWK")"
  rm -f "$DOHQ" "$DOHA"
  case "$DOHIP" in ''|*[!0-9.]*) return 1 ;; esac
  echo "$DOHIP"
}

# Sets RES to curl's --resolve for host $1 on port $2, from an encrypted lookup, and logs how the
# name was found. RES is empty when there is no DoH server or the lookup failed: curl then asks the
# router's ordinary resolver, and the log says that too.
lookup() {
  RES=""
  if [ -z "$DOHURL" ]; then return 1; fi
  if LKA="$(doh_a "$1")"; then
    RES="--resolve $1:$2:$LKA"
    log "Looked up $1 over encrypted DNS via $DOHDESC"
    return 0
  fi
  log "Encrypted lookup of $1 via $DOHDESC failed; it will be looked up with ordinary DNS"
  return 1
}

# The SMTP host's address, resolved the encrypted way (ID-077): it names the user's email provider,
# so it is the lookup worth hiding.
resolve_smtp() {
  SMTP_IP=""
  [ -n "$DOHURL" ] || return 0
  [ -n "$SMTP_HOST" ] || return 0
  SMTP_IP="$(doh_a "$SMTP_HOST")" || SMTP_IP=""
  [ -n "$SMTP_IP" ] || log "Could not resolve $SMTP_HOST over encrypted DNS via $DOHDESC; the mailer will look it up itself"
}

# /etc/hosts gives the mailer an address and keeps certificate checks on the name; marked for cleanup.
HOSTSMARK="cfg-pia-wg-$IFACE"
hosts_clean() {
  grep -q "$HOSTSMARK" /etc/hosts 2>/dev/null || return 0
  grep -v "$HOSTSMARK" /etc/hosts > "/tmp/hosts_$IFACE" 2>/dev/null || return 0
  cat "/tmp/hosts_$IFACE" > /etc/hosts 2>/dev/null
  rm -f "/tmp/hosts_$IFACE"
}
hosts_add() {
  [ -n "$SMTP_IP" ] || return 0
  hosts_clean
  echo "$SMTP_IP $SMTP_HOST # $HOSTSMARK" >> /etc/hosts 2>/dev/null ||
    log "Could not write /etc/hosts; $SMTP_HOST will be looked up in the clear"
}

# Stops the rebuild: $1 is why in English, for the log, and $2 the same in the email's language.
abort() {
  log "ERROR: $1"
  # The token fetch passes -u user:password, and curl logs every command line to world-readable
  # /jffs/curllst. Success paths flush it; without this one a failure left the password on flash.
  : > /jffs/curllst
  bump cfg_pia_wg_reconfig_fail
  # A deploy that could not bring the tunnel up has no outage and no attempt history to report -
  # it is the first run. Both rows are left out rather than filled with nonsense.
  if [ "$RUNMODE" != "deploy" ]; then
    down_calc
    prev_server
    # The next attempt is whichever comes later: the backoff expiring, or the next cron tick, and the clock time is that
    # tick's: this attempt began at ATTSTART, and the backoff counts from it.
    NEXTWAIT="$(backoff_for "${CNT:-1}")"
    case "$INTERVAL" in ''|*[!0-9]*) TICK=300 ;; *) TICK=$((INTERVAL * 60)) ;; esac
    [ "$NEXTWAIT" -ge "$TICK" ] || NEXTWAIT="$TICK"
    ATTEMPTV="{{mailAttemptValue}}"
    if [ -n "$ATTSTART" ]; then
      next_tick $((ATTSTART + NEXTWAIT))
      NEXTV="{{mailNextValue}}"
    fi
    # One more FAILED alert on record, for the RECOVERED that follows if the tunnel mends itself.
    fails_get
    fails_set "$((FAILN + 1))"
  fi
  send_alert FAILED "$2"
  rm -f "$TMPSRV"
  hosts_clean
  dns_rule_clean
  dns_unlock
  exit 1
}

# Anything left behind by a run that was killed: a hosts entry (ID-077) or a routing rule (ID-078).
hosts_clean
dns_rule_sweep

# Connectivity check
FAIL=1
log "Checking $IFACE $DESC connectivity"

# Only the UP flag counts: `ifconfig` passes a device that is down, and WireGuard reads
# `state UNKNOWN` while up. Measured 2026-09-09.
if ! ip -o link show up 2>/dev/null | grep -q " $IFACE:"; then
  # A deploy run starts before the tunnel exists: there that is the expected state, not a fault (ID-048).
  if [ "$RUNMODE" = "deploy" ]; then log "Interface $IFACE is not up yet"; else log "Interface $IFACE is down or absent"; fi
  FAILWHY="down"
else
  # A handshake is the peer answering; ping -I is not a liveness test on stock, where the
  # router's own traffic is not routed into wgcN. Ping kept as a fallback for Merlin.
  HS="$(wg show "$IFACE" latest-handshakes 2>/dev/null | awk '{if ($2 > m) m = $2} END {print m + 0}')"
  AGE=$(( $(date +%s) - HS ))
  # Within five minutes either way: a handshake far in the future is one from before the clock was put back, and a tunnel
  # that is alive makes a new one within two minutes (ID-1155).
  if [ "$HS" -gt 0 ] && [ "$AGE" -lt 300 ] && [ "$AGE" -gt -300 ]; then
    log "Handshake ${AGE}s ago"
    HSDESC=" {{mailHandshakeNote}}"
    FAIL=0
  elif ping -I "$IFACE" -c 3 -W 2 "$PRIMARY_IP" >/dev/null 2>&1; then
    log "Primary ping OK ($PRIMARY_IP)"
    FAIL=0
  elif ping -I "$IFACE" -c 3 -W 2 "$SECONDARY_IP" >/dev/null 2>&1; then
    log "Secondary ping OK ($SECONDARY_IP)"
    FAIL=0
  elif [ "$RUNMODE" = "deploy" ]; then
    log "Not connected yet: no handshake, and no answer from $PRIMARY_IP or $SECONDARY_IP"
  else
    log "No handshake and both pings failed ($PRIMARY_IP, $SECONDARY_IP)"
    FAILWHY="silent"
  fi
fi

# Names, not just packets (ID-078 / ID-006). Only when everything cheaper has passed: this exists
# to catch what those miss, and a tunnel that is already down is not a DNS problem.
if [ "$FAIL" = "0" ]; then
  if dns_probe; then
    rm -f "$DNSFAILFILE"
  else
    DNSPRC=$?
    if [ "$DNSPRC" != "2" ]; then
      DNSFAILS=0
      [ -f "$DNSFAILFILE" ] && read -r DNSFAILS < "$DNSFAILFILE"
      case "$DNSFAILS" in ''|*[!0-9]*) DNSFAILS=0 ;; esac
      DNSFAILS=$((DNSFAILS + 1))
      echo "$DNSFAILS" > "$DNSFAILFILE"
      # Two in a row before acting: one lost packet must not bounce a working tunnel.
      if [ "$DNSFAILS" -ge 2 ]; then
        log "$IFACE is up and handshaking, but $DNS1 has answered nothing twice in a row"
        FAILWHY="dns $DNS1"
        DNSDEAD=1
        FAIL=1
      else
        log "no answer from $DNS1; one more and it counts as broken"
      fi
    fi
  fi
fi

router_resolver_check

# Success: update status
if [ "$FAIL" = "0" ]; then
  # FAILED alerts on record mean an outage no SUCCESS closed. A tunnel that mends itself between
  # attempts rebuilds nothing, so no SUCCESS follows, and on 2026-11-18 four FAILED emails were
  # never closed (ID-628). Read before the reset below, and the outage measured before the status
  # file is stamped, or it always reads zero. The count is the third line, not the attempts made:
  # a successful rebuild leaves the attempts at 1 and used to read as a failure (ID-650).
  PRIORFAILS=0
  if [ "$RUNMODE" != "deploy" ]; then
    fails_get
    PRIORFAILS="$FAILN"
  fi
  # The outage and the uptime before it are worked out before the status file is stamped, or they always read zero.
  if [ "$PRIORFAILS" -gt 0 ]; then down_calc; prev_server; fi
  date '+%s %Y-%m-%d %H:%M:%S' > "$STATUSFILE"
  printf '0\n0\n' > "$BACKOFFFILE"
  # Not the DNS strike file: the check above already cleared it on an answer (ID-192).
  # A deploy run always emails: it proves alerting works. No addKey here, so the endpoint is NVRAM's.
  if [ "$RUNMODE" = "deploy" ]; then
    SRVNAME=""
    SRVADDR="$(nvram get ${K}ep_addr):$(nvram get ${K}ep_port)"
    SRVRTT=""
    INTERVALV="{{mailMinutes}}"
    send_alert SUCCESS "{{mailEventDeployed}}"
  elif [ "$PRIORFAILS" -gt 0 ]; then
    # Once: the reset above clears the count, so the next pass finds nothing to report.
    RECOV="{{mailEventRecoveredMany}}"
    [ "$PRIORFAILS" = "1" ] && RECOV="{{mailEventRecoveredOne}}"
    ATTEMPTV="{{mailAttemptsRecovered}}"
    INTERVALV="{{mailMinutes}}"
    send_alert RECOVERED "$RECOV"
    # The outage is over, so what the alert said about it goes, and the tunnel is up from now.
    date +%s > "$UPFILE"
  fi
  # A healthy check closes any outage on record, and the first one after a boot or an update starts the clock on the uptime.
  rm -f "$FIRSTFAILFILE" "$WANDOWNFILE"
  [ -f "$UPFILE" ] || date +%s > "$UPFILE"
  exit 0
fi

# The first failed check of an outage, and why, for the alert's timeline (ID-886): kept until a healthy check ends the outage.
if [ "$RUNMODE" != "deploy" ] && [ ! -f "$FIRSTFAILFILE" ]; then
  printf '%s\n%s\n' "$(date +%s)" "${FAILWHY:-other}" > "$FIRSTFAILFILE"
fi

# The WAN first, above the backoff ladder: a WAN outage is not the tunnel's fault and must not
# climb the ladder (ID-064).
if ping -c 1 -W 2 "$PRIMARY_IP" >/dev/null 2>&1 || ping -c 1 -W 2 "$SECONDARY_IP" >/dev/null 2>&1; then
  log "WAN has internet connectivity"
else
  log "no Internet on WAN interface, exiting."
  # A run with no internet can send no email, so the outage is written down for the next one that can (ID-887): when it began,
  # the latest check that found it, and how many did. Accurate to one check interval.
  if [ "$RUNMODE" != "deploy" ]; then
    WANNOW="$(date +%s)"
    WANF=""
    WANC=""
    [ -f "$WANDOWNFILE" ] && { read -r WANF; read -r WANL; read -r WANC; } < "$WANDOWNFILE"
    case "$WANF" in ''|*[!0-9]*) WANF="$WANNOW" ;; esac
    case "$WANC" in ''|*[!0-9]*) WANC=0 ;; esac
    printf '%s\n%s\n%s\n' "$WANF" "$WANNOW" "$((WANC + 1))" > "$WANDOWNFILE"
  fi
  exit 0
fi

# Backoff. CNT counts attempts made, so the wait grows the same at any check interval.
CNT=0
LAST=0
if [ -f "$BACKOFFFILE" ]; then
  { read -r CNT; read -r LAST; } < "$BACKOFFFILE"
  case "$CNT" in ''|*[!0-9]*) CNT=0 ;; esac
  case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac
fi
NOW="$(date +%s)"
ATTSTART="$NOW"
WAIT="$(backoff_for "$CNT")"
# Time since the router started, which setting the clock doesn't move, so a jump neither stretches the wait nor skips it
# (ID-1155, ID-1181). The file is in /tmp, so a restart clears it with the count.
UPNOW="$(cut -d. -f1 /proc/uptime)"
ELAPSED=$((UPNOW - LAST))
if [ "$LAST" -ne 0 ] && [ "$ELAPSED" -ge 0 ] && [ "$ELAPSED" -lt "$WAIT" ]; then
  # Say why nothing is happening; a long quiet gap otherwise reads as a stopped watchdog.
  log "Backing off after $CNT failed attempts: ${ELAPSED}s of ${WAIT}s elapsed"
  exit 0
fi
CNT=$((CNT + 1))
fails_get
printf '%s\n%s\n%s\n' "$CNT" "$UPNOW" "$FAILN" > "$BACKOFFFILE"
if [ "$RUNMODE" = "deploy" ]; then
  # First run after SAVE: the tunnel not being up yet is expected, not an outage.
  log "Deploying: bringing $IFACE up for the first time${APPVER:+ [script $APPVER]}"
else
  if [ "$DNSDEAD" = "1" ]; then
    log "Name resolution lost on $IFACE; reconfiguring (attempt #$CNT)${APPVER:+ [script $APPVER]}"
  else
    log "Connectivity lost; reconfiguring (attempt #$CNT)${APPVER:+ [script $APPVER]}"
  fi
fi
# A rebuild is about to look names up (ID-653), and the check above has long since passed. The functions sit here, not at
# the top: the script's self-check and its fault email must stay inside the first 7,940 bytes, as a script cut
# short on 2026-10-29 was (test/unit/watchdog_integrity_test.dart).
# On Merlin the app's guard refuses the router's lookups to a DNS address this slot shares with the router
# while the slot is down (ID-636). A rebuild with no DoH server of its own looks PIA's names up through the
# router's resolver, and so does the alert email's mail server, so the hold is lifted for this slot's
# addresses from the start of the rebuild and put back as the script ends, whichever way it ends, after the
# email has gone (ID-653). A slot with a DoH server keeps the hold on: its rebuild doesn't use the resolver.
# No such guard on stock, where each is a no-op.
HOLDLIFTED=""
HOLDFREED=""
hold_lift() {
  [ -z "$DOHURL" ] || return 0
  [ -x "__MGUARD__" ] || return 0
  # Only a hold on this slot's own addresses stalled the resolver, so only that earns the restart below.
  for HA in $(nvram get "${K}dns" | tr ',' ' '); do
    iptables -t raw -S OUTPUT 2>/dev/null | grep -q -- "-d $HA/32 " && HOLDFREED=1
  done
  "__MGUARD__" lift "$SLOT" </dev/null >/dev/null 2>&1 || return 0
  HOLDLIFTED=1
  log "No DoH server of its own: the router's DNS hold is lifted for this rebuild, and put back when it ends"
}
hold_back() {
  [ -n "$HOLDLIFTED" ] || return 0
  HOLDLIFTED=""
  "__MGUARD__" restore </dev/null >/dev/null 2>&1
  log "The router's DNS hold is back"
}
# The router's encrypted resolver (stubby) stalls for about 15 s after the slot comes up if it was refused
# while the hold was on, long enough for the alert email's name lookup to fail (measured 2026-11-22: 3 of 3
# without this, 0 of 2 with it: ID-663). Restarting it once the tunnel has its handshake clears that.
resolver_fresh() {
  [ -n "$HOLDLIFTED" ] && [ -n "$HOLDFREED" ] || return 0
  service restart_stubby </dev/null >/dev/null 2>&1
  log "Restarted the router's encrypted resolver: it stalls for a while after a hold that refused it is lifted"
}
trap 'hold_back; [ -s "$ERRNOW" ] || rm -f "$ERRNOW"' EXIT
hold_lift

# Preflight checks
[ -n "$DESC" ] || abort "{{en:mailFailNoDesc}}" "{{mailFailNoDesc}}"
# Merlin's BusyBox has no `command`, so a bare jq is found with which.
[ -x "$JQ" ] || JQ=$(which "$JQ" 2>/dev/null)
[ -x "$JQ" ] || abort "{{en:mailFailNoJq}}" "{{mailFailNoJq}}"
[ -n "$PIA_USER" ] || abort "{{en:mailFailNoUser}}" "{{mailFailNoUser}}"

# PIA re-negotiation
ca_ready || abort "{{en:mailFailCert}}" "{{mailFailCert}}"

# Said once, and only for the case where nothing is tried: each lookup logs its own outcome.
if [ -z "$DOHURL" ]; then
  if [ -n "$DOHBAD" ]; then log "Name lookups are NOT encrypted: $DOHBAD"; else log "Name lookups are NOT encrypted (no DoH resolver configured)"; fi
fi
TOKHOST="${TOKEN_URL#https://}"; TOKHOST="${TOKHOST%%/*}"
lookup "$TOKHOST" 443
# Not the username: this log goes into every FAILED email and syslog (ID-322).
log "Requesting PIA token"
# Body to a file, status code to a second file, curl as the condition of an `if`. exit 0 with no
# status, no body and no stderr is the caller-rejection signature (see the detach at the top); if
# it is ever seen again, the detach is not working. %{exitcode}/%{errormsg} need curl 7.75+.
TMPHTTP="/tmp/${IFACE}_http.txt"
# The login goes to curl on stdin (-K -), never on its command line: ASUS's curl writes its whole
# command line to /jffs/curllst, on flash, and ps shows it to anything on the router. Here-documents
# only, because printf and echo are programs on stock, not shell builtins, and their arguments would
# show the same way. Quotes and backslashes are escaped for curl's config parser. Measured on stock
# 2026-10-01: the login arrived intact, and curllst held only "-K -".
cfgesc() { tr -d '\r\n' <<CFGEOF | sed 's/\\/\\\\/g; s/"/\\"/g'
$1
CFGEOF
}
PIA_AUTH="user = \"$(cfgesc "$PIA_USER"):$(cfgesc "$PIA_PASS")\""
if $CURLB $RES -S -o "$TMPTOK" -w '%{http_code} exit=%{exitcode} connects=%{num_connects} err=%{errormsg}' \
     -K - "$TOKEN_URL" >"$TMPHTTP" 2>"$TMPERR" <<CFGEOF
$PIA_AUTH
CFGEOF
then
  RC=0
else
  RC=$?
fi
WRITEOUT="$(cat "$TMPHTTP" 2>/dev/null)"
HTTP="$(echo "$WRITEOUT" | cut -d' ' -f1)"
# One retry. "The network was still coming back up" is a real possibility for the first call after
# an outage, and three seconds is nothing against a tunnel that otherwise stays down for hours.
if [ -z "$HTTP" ] || [ "$HTTP" = "000" ]; then
  # The retry drops the address the encrypted lookup found. If that address is what failed, this
  # keeps the tunnel repairable, and the log says plainly that the lookup was in the clear.
  if [ -n "$RES" ]; then log "token fetch produced [$WRITEOUT]; retrying once in 3s with ordinary DNS"; else log "token fetch produced [$WRITEOUT]; retrying once in 3s"; fi
  sleep 3
  if $CURLPLAIN -S -o "$TMPTOK" -w '%{http_code} exit=%{exitcode} connects=%{num_connects} err=%{errormsg}' \
     -K - "$TOKEN_URL" >"$TMPHTTP" 2>"$TMPERR" <<CFGEOF
$PIA_AUTH
CFGEOF
  then
    RC=0
  else
    RC=$?
  fi
  WRITEOUT="$(cat "$TMPHTTP" 2>/dev/null)"
  HTTP="$(echo "$WRITEOUT" | cut -d' ' -f1)"
fi
# Kept, not deleted, when the fetch fails: these files are the whole evidence base for a failure
# that only happens under cron and has never been reproduced by hand.
[ -n "$HTTP" ] && [ "$HTTP" != "000" ] && rm -f "$TMPHTTP"
TOKEN=""
# `< "$TMPTOK"` fails in the SHELL, before the command runs, so the command's own 2>/dev/null
# cannot suppress it - curl that could not resolve the host printed two errors to the console.
[ -f "$TMPTOK" ] && TOKEN="$("$JQ" -r '.token // empty' < "$TMPTOK" 2>/dev/null)"
if [ -z "$TOKEN" ]; then
  # No --fail, so exit 0 WITH an HTTP code is an answer that was not a token. Exit 0 with NO code
  # and NO stderr is curl producing nothing at all, seen once during a WAN restart.
  BSZ=0
  BODY=""
  if [ -f "$TMPTOK" ]; then
    BSZ="$(wc -c < "$TMPTOK" 2>/dev/null | tr -d ' ')"
    BODY="$(head -n 1 "$TMPTOK" 2>/dev/null | cut -c1-60)"
  fi
  rm -f "$TMPTOK"
  ERRLINE="$(head -n 1 "$TMPERR" 2>/dev/null | cut -c1-80)"
  if [ "$RC" = "0" ] && [ -z "$HTTP" ] && [ -z "$ERRLINE" ]; then
    abort "{{en:mailFailNothing}}" "{{mailFailNothing}}"
  fi
  # A refusal is not a network fault, and saying "exit 0, HTTP 403, body 66B: {" sent the reader
  # looking for one. PIA answers 401 or 403 when the account is wrong (ID-120).
  if [ "$HTTP" = "401" ] || [ "$HTTP" = "403" ]; then
    LIKELY="{{mailCauseLogin}}"
    abort "{{en:mailFailLogin}}" "{{mailFailLogin}}"
  fi
  # PIA's login service down, not the login wrong (ID-245): a 5xx, or curl's own timeout, 28.
  case "$HTTP" in 5??) LIKELY="{{mailCauseDown}}"; abort "{{en:mailFailLoginDown}}" "{{mailFailLoginDown}}" ;; esac
  # curl's own words stay in the router log; the email says them plainly (ID-844).
  log "Token fetch: curl exit $RC, HTTP ${HTTP:-none}, body ${BSZ:-0}B: ${BODY:-empty} $ERRLINE"
  curl_words "$RC"
  case "$RC" in
    28)
      no_answer_why "$TOKHOST"
      abort "{{en:mailFailLoginSlow}}" "{{mailFailLoginSlow}}" ;;
    6|7)
      no_answer_why "$TOKHOST"
      abort "{{en:mailFailLoginUnreached}}" "{{mailFailLoginUnreached}}" ;;
    0)
      [ -n "$HTTP" ] || abort "{{en:mailFailLoginEmpty}}" "{{mailFailLoginEmpty}}"
      abort "{{en:mailFailLoginOdd}}" "{{mailFailLoginOdd}}" ;;
  esac
  abort "{{en:mailFailLoginOther}}" "{{mailFailLoginOther}}"
fi
rm -f "$TMPTOK"
: > /jffs/curllst
log "PIA token obtained (len=$(printf %s "$TOKEN" | wc -c))"

log "Fetching server list for region $REGION"
SLHOST="${SERVERLIST_URL#https://}"; SLHOST="${SLHOST%%/*}"
lookup "$SLHOST" 443
# Fetch and parse as separate steps. As one pipeline, `$?` was jq's and curl's failure was
# invisible - so a router with no working DNS was told "no servers found for region X", which
# blames the one thing that was fine. The three causes need three different messages.
# (Not `if ! curl; then SRC=$?`: after `!`, $? is always 0, and the message said "exit 0".)
$CURLB $RES -S --fail "$SERVERLIST_URL" -o "$TMPSRVRAW" 2>"$TMPERR"
SRC=$?
if [ "$SRC" -ne 0 ] && [ -n "$RES" ]; then
  log "Server list download failed at the address found over encrypted DNS; retrying once with ordinary DNS"
  $CURLPLAIN -S --fail "$SERVERLIST_URL" -o "$TMPSRVRAW" 2>"$TMPERR"
  SRC=$?
fi
if [ "$SRC" -ne 0 ]; then
  log "Server list: curl exit $SRC: $(head -n 1 "$TMPERR" | cut -c1-120)"
  curl_words "$SRC"
  no_answer_why "$SLHOST"
  abort "{{en:mailFailList}}" "{{mailFailList}}"
fi
# Only a list that carries PIA's signature is used (ID-325). One that fails gives way to the last
# list that passed, checked again first, and every run that does that says so in the log and the
# email. A router that has never had a list pass refuses outright.
if list_verified "$TMPSRVRAW"; then
  log "Server list verified: it carries PIA's signature"
  # Written beside the old copy and moved over it, so a run never reads half of one.
  if cp "$TMPSRVRAW" "$SLGOOD.new" 2>/dev/null && mv "$SLGOOD.new" "$SLGOOD"; then
    date '+%Y-%m-%d %H:%M %z' > "$SLGOODDATE"
  else
    rm -f "$SLGOOD.new"
    log "Could not keep a copy of the verified server list in $SLGOOD"
  fi
else
  log "The server list failed PIA's signature check, so it is not used: it might have been tampered with"
  rm -f "$TMPSRVRAW"
  if [ -f "$SLGOOD" ] && list_verified "$SLGOOD"; then
    SLFALLBACK="$(cat "$SLGOODDATE" 2>/dev/null)"
    SLDATE="$SLFALLBACK"
    [ -n "$SLFALLBACK" ] || { SLFALLBACK="{{en:mailUnknownDate}}"; SLDATE="{{mailUnknownDate}}"; }
    log "Using the last server list that passed, verified on $SLFALLBACK"
  else
    rm -f "$SLDATA" "$SLSIG" "$SLKEY"
    abort "{{en:mailFailListForged}}" "{{mailFailListForged}}"
  fi
fi
rm -f "$TMPSRVRAW" "$SLSIG" "$SLKEY"
# The JSON the signature covers, one line; jq reads only that.
SERVERS="$("$JQ" -r --arg id "$REGION" '.regions[] | select(.id==$id) | .servers.wg[] | "\(.ip) \(.cn)"' < "$SLDATA" 2>"$TMPERR")"
if [ -z "$SERVERS" ]; then
  # Distinguish "the list did not parse" from "the list is fine and your region is not in it".
  ALLIDS="$("$JQ" -r '.regions[].id' < "$SLDATA" 2>/dev/null | wc -l | tr -d ' ')"
  rm -f "$SLDATA"
  case "$ALLIDS" in
    ''|0) abort "{{en:mailFailListUnread}}" "{{mailFailListUnread}}" ;;
    *) abort "{{en:mailFailRegion}}" "{{mailFailRegion}}" ;;
  esac
fi
rm -f "$SLDATA"
SRVCOUNT="$(echo "$SERVERS" | wc -l | tr -d ' ')"
log "Servers: $SRVCOUNT candidates"
: > /jffs/curllst

# Latency sweep
echo "$SERVERS" > "$TMPSRV"
BEST_IP=""
BEST_CN=""
BEST_RTT=999999
while read -r SIP SCN; do
  [ -n "$SIP" ] || continue
  RTT="$(ping -c 1 -W 2 "$SIP" 2>/dev/null | sed -n 's/.*time=\([0-9.]*\).*/\1/p' | head -1)"
  RTT_INT="${RTT%.*}"; : "${RTT_INT:=999998}"
  log "Latency to $SIP ($SCN): ${RTT_INT}ms"
  if [ "$RTT_INT" -lt "$BEST_RTT" ]; then
    BEST_RTT="$RTT_INT"
    BEST_IP="$SIP"
    BEST_CN="$SCN"
  fi
done < "$TMPSRV"
rm -f "$TMPSRV"
if [ -z "$BEST_IP" ]; then
  BEST_IP="$(echo "$SERVERS" | head -1 | awk '{print $1}')"
  BEST_CN="$(echo "$SERVERS" | head -1 | awk '{print $2}')"
fi
[ -n "$BEST_IP" ] || abort "{{en:mailFailNoPing}}" "{{mailFailNoPing}}"
log "Selected server $BEST_IP ($BEST_CN) for region $DESC"

log "Generating WireGuard keypair"
PRIV="$(wg genkey)"
PUB="$(echo "$PRIV" | wg pubkey)"
log "Registering public key with $BEST_IP ($BEST_CN)"

# exit 35 TLS, 60 CA, 22 HTTP, 7 connect. -S so -s does not swallow the reason. The token goes in on stdin, as the login
# does (ID-926): a config file's data-urlencode with -G was measured on stock on 2026-12-19, encoded as it should be.
REG="$($CURL -S --cacert "$CACERT" --resolve "$BEST_CN:1337:$BEST_IP" -G -K - "https://$BEST_CN:1337/addKey" 2>"$TMPERR" <<CFGEOF
data-urlencode = "pt=$(cfgesc "$TOKEN")"
data-urlencode = "pubkey=$PUB"
CFGEOF
)"
RC=$?
if [ $RC -ne 0 ]; then
  log "addKey: curl exit $RC: $(head -n 1 "$TMPERR" | cut -c1-160)"
  curl_words "$RC"
  abort "{{en:mailFailRegister}}" "{{mailFailRegister}}"
fi
: > /jffs/curllst
log "addKey response received"
RSTATUS="$(echo "$REG" | "$JQ" -r '.status // empty')"
[ "$RSTATUS" = "OK" ] || abort "{{en:mailFailAddKey}}" "{{mailFailAddKey}}"
read -r PEER_IP SERVER_KEY SERVER_PORT <<EOF
$(echo "$REG" | "$JQ" -r '[(.peer_ip // "" | split("/")[0]), (.server_key // ""), (.server_port // "")] | @tsv')
EOF
[ -n "$PEER_IP" ] && [ -n "$SERVER_KEY" ] && [ -n "$SERVER_PORT" ] || abort "{{en:mailFailAddKeyShort}}" "{{mailFailAddKeyShort}}"

# Write new config to NVRAM
# Still wanted, now, just before anything is written (ID-331)? A rebuild takes a minute or more,
# and a DELETE or a DISABLE made meanwhile was undone by it: this run wrote enable=1 and restarted
# the tunnel after the user had removed it. The checks at the top only see what was true then.
if [ "$RUNMODE" != "deploy" ]; then
  [ -n "$(nvram get ${K}wd_check_interval)" ] || { log "$IFACE's watchdog was deleted while this run was rebuilding; stopping before writing anything"; exit 0; }
  [ "$(nvram get ${K}enable)" = "0" ] && { log "$IFACE was disabled while this run was rebuilding; stopping before writing anything"; exit 0; }
fi
log "Writing config to NVRAM"
nvset "addr=$PEER_IP/32"
nvset "alive=25"
nvset "desc=$DESC"
nvset "enable=1"
nvset "ep_addr=$BEST_IP"
nvset "ep_port=$SERVER_PORT"
nvset "mtu=1420"
nvset "nat=1"
nvset "ppub=$SERVER_KEY"
nvset "priv=$PRIV"
nvset "psk="
nvset "aips=0.0.0.0/0"
__MERLINONLY__
nvram commit
log "NVRAM write complete"

# Restart interface
restart_tunnel() {
__RESTART__
}

# A service call made while another is running waits 15s and is then dropped without a word. Wait
# for the queue, and clear a marker unchanged for 10s with its pid gone: a ghost (ID-214).
rc_idle() {
  RCW=0
  RCSAME=0
  RCLAST=""
  while [ "$RCW" -lt 30 ]; do
    RCS="$(nvram get rc_service)"
    [ -z "$RCS" ] && return 0
    RCP="$(nvram get rc_service_pid)"
    if [ "$RCS@$RCP" = "$RCLAST" ]; then RCSAME=$((RCSAME + 1)); else RCSAME=0; fi
    RCLAST="$RCS@$RCP"
    if [ "$RCSAME" -ge 5 ] && ! kill -0 "$RCP" 2>/dev/null; then
      log "Cleared a stale rc_service marker ($RCS, pid $RCP) that would have swallowed the restart"
      nvram set rc_service=""
      return 0
    fi
    RCW=$((RCW + 1))
    sleep 2
  done
  log "The router is still busy with $RCS after 60s; restarting anyway"
}

# A skipped restart leaves the old peer, whose old handshake passes every later check (ID-214).
restart_took() {
  wg show "$IFACE" peers 2>/dev/null | grep -qxF "$SERVER_KEY"
}

rc_idle
restart_tunnel

log "Waiting for $IFACE to initialise"
sleep 3
if ! restart_took; then
  log "The router skipped the restart of $IFACE; trying once more"
  rc_idle
  restart_tunnel
  sleep 3
  restart_took || abort "{{en:mailFailSkipped}}" "{{mailFailSkipped}}"
fi
if ! ip -o link show up 2>/dev/null | grep -q " $IFACE:"; then
  WGFOUND="$(wg show interfaces 2>/dev/null | tr -s ' ' | cut -c1-60)"
  abort "{{en:mailFailNotUp}}" "{{mailFailNotUp}}"
fi
log "Interface $IFACE is up"

# Up is not answering: an expired registration still gives a wgcN that sends and never receives
# (ID-063). Handshakes came about 4s after a restart (2026-09-19), so 20s is generous; ARCHITECTURE 7.2.
log "Waiting for a handshake on $IFACE"
HSOK=0
HSTRY=0
while [ "$HSTRY" -lt 10 ]; do
  HSNEW="$(wg show "$IFACE" latest-handshakes 2>/dev/null | awk '{if ($2 > m) m = $2} END {print m + 0}')"
  if [ "$HSNEW" -gt 0 ]; then
    HSAGE=$(( $(date +%s) - HSNEW ))
    log "Handshake ${HSAGE}s ago after $(( HSTRY * 2 ))s"
    HSOK=1
    break
  fi
  HSTRY=$((HSTRY + 1))
  sleep 2
done
[ "$HSOK" = "1" ] || abort "{{en:mailFailNoHandshake}}" "{{mailFailNoHandshake}}"
resolver_fresh
# The guard's table for this tunnel went with the old interface; one run, coalesced with the
# firewall-start the restart raised, puts it back (ID-364). In case the boot hook isn't there.
[ -x /jffs/cfg-pia-wg/guard.sh ] && /jffs/cfg-pia-wg/guard.sh soon </dev/null >/dev/null 2>&1 &

if [ "$RUNMODE" = "deploy" ]; then
  log "Deploy SUCCESS: region $DESC via $BEST_IP:$SERVER_PORT"
else
  log "Reconfig SUCCESS: region $DESC via $BEST_IP:$SERVER_PORT"
fi
bump cfg_pia_wg_reconfig_ok
rm -f "$DNSFAILFILE"
SRVNAME="$BEST_CN"
SRVADDR="$BEST_IP:$SERVER_PORT"
SRVRTT="$BEST_RTT"
# The server before this one, read before it is replaced below.
prev_server
if [ "$RUNMODE" = "deploy" ]; then
  # No outage to report: the tunnel was simply not up yet when the watchdog was saved. The server
  # and its latency are real and stay - only the event and the outage line change.
  DETAILV="{{mailEventDeployed}}"
else
  # The name check after a rebuild, ticked or crossed in the email (ID-886): 0 answered, 1 did not, 2 could not be asked.
  dns_probe
  POSTDNS=$?
  if [ "$DNSDEAD" = "1" ]; then
    # Rebuilt because its DNS server stopped answering: ask it again before saying that is fixed
    # (ID-329). A new key and a handshake prove the tunnel, not that its DNS server answers.
    case $POSTDNS in
      0) DETAILV="{{mailEventDnsFixed}}" ;;
      1) DETAILV="{{mailEventDnsDead}}"
         # The default connection's DNS is every unpinned device's too (ID-844).
         [ "$ISDEF" = "1" ] && DETAILV="{{mailEventDnsDeadDefault}}"
         log "Rebuilt $IFACE, but $DNS1 still does not answer through it" ;;
      *) DETAILV="{{mailEventDnsUnknown}}" ;;
    esac
  else
    DETAILV="{{mailEventRebuilt}}"
  fi
  # Measure the outage before stamping the status file, or it always reads zero.
  down_calc
fi
date '+%s %Y-%m-%d %H:%M:%S' > "$STATUSFILE"
INTERVALV="{{mailMinutes}}"
# Where traffic through the tunnel now leaves from, for the email. Only when an email will be sent: it is one request to PIA.
[ "$EMAIL_ON" = "1" ] && exit_info
# This SUCCESS closes the outage and any FAILED alerts before it: the attempts stay on record for the
# backoff ladder, the next healthy check emails nothing (ID-650).
fails_set 0
send_alert SUCCESS "$DETAILV"
# The tunnel is up from now, on this server, and the outage is over.
date +%s > "$UPFILE"
printf '%s %s\n' "$BEST_CN" "$SRVADDR" > "$SERVERFILE"
rm -f "$FIRSTFAILFILE" "$WANDOWNFILE"
exit 0
__ENDLINE__
''';

/// How far a SAVE & DEPLOY got: whether its schedule was written, and what its first run said.
class _DeployProgress {
  bool scheduled = false;
  String emailProblem = '';
  String? didNothing;

  /// [didNothing] in English, for the router log.
  String? didNothingEnglish;
}
