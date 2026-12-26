// Runs the real, generated watchdog script under a POSIX shell against a fake stock router.
//
// BACKLOG ID-205. The script is ~800 lines of shell that until now was tested only by checking
// that its text contained certain lines - which is how ID-192 (a two-strike rule that could never
// fire) passed CI and was found by hand. Here it runs: every command it calls is a stand-in on the
// PATH that reads and writes a state folder, and every fixed path it touches (/tmp, /jffs, /etc) is
// moved into a private folder, so a test sets the router up, runs a check, and reads the result.
//
// What the stand-ins model, and only as far as the script needs it:
//
//   nvram    one file per key; get, set, unset, commit
//   ip       `ip rule` add/del/show kept in a file; `ip route get` answers from the priority-1000
//            and firmware `iif lo` rules the way the kernel would, and `-o link show up` from a list
//   wg       handshakes and peers per interface; genkey and pubkey
//   service  records each call; restart_vpnc brings the slot `vpnc_unit` names up on the key in
//            NVRAM - or drops the call, as the router does when it is busy (ID-214)
//   ping     per interface, and the WAN, on or off; server pings answer with a latency
//   nslookup answers, fails, or records which tunnel the lookup would have left by
//   curl     as MEASURED on ASUS: ignores --doh-url, honours --resolve and --cacert (see _curl);
//            the server list is PIA's real one, as PIA signed it (ID-325), unless a test changes it
//   openssl  the certificate check and DoH's base64 stand in; the server list's signature check is
//            the real openssl, so a list that passes here passes PIA's key
//   jq       canned PIA answers: a token, a one-server list, an addKey reply
//   logger   appends to a syslog file; `sleep` returns at once unless a test asks for real time
//
// Skipped where no `sh` is on the PATH. The shell's own /usr/bin goes ahead of Windows' so that
// `sort`, `awk` and friends are the Unix ones (ID-216). On Windows the shell runs in WSL when there
// is one, about ten times faster, and Git Bash otherwise (test/posix_shell.dart, ID-355).
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/pia_ca.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'posix_shell.dart';
import 'server_list_test_key.dart' show kRealServerListFixture;

/// Finds a POSIX shell, or null.
String? findShell() {
  if (usesWsl) return 'sh';
  for (final candidate in ['sh', 'bash']) {
    try {
      if (Process.runSync(candidate, ['-c', 'exit 0']).exitCode == 0) return candidate;
    } catch (_) {}
  }
  return null;
}

const String _nvram = r'''#!/bin/sh
D="$STATE/nv"; mkdir -p "$D"
case "$1" in
  # A key named in $STATE/nvram_hang never answers, as `nvram get wgc1_dns` did on stock on 2026-12-23 (ID-1095).
  get) [ "$(cat "$STATE/nvram_hang" 2>/dev/null)" = "$2" ] && kill -STOP $$; cat "$D/$2" 2>/dev/null; exit 0 ;;
  set) k="${2%%=*}"; v="${2#*=}"; printf '%s' "$v" > "$D/$k"; echo "set $2" >> "$STATE/nvram_writes"; exit 0 ;;
  unset) rm -f "$D/$2"; exit 0 ;;
  commit) echo commit >> "$STATE/nvram_writes"; exit 0 ;;
esac
exit 0
''';

const String _logger = r'''#!/bin/sh
shift 2
echo "$*" >> "$STATE/syslog"
''';

// A twentieth of a second, not nothing. The DNS probe waits for its background nslookup with up to
// six `sleep 1`s, and a sleep that returned at once gave the lookup no time at all: on a Linux runner,
// where starting a process is quick, the six "seconds" passed before it had run, and the probe killed
// it. Windows was slow enough to hide that. Every wait in the script is short in these tests anyway.
//
// And while the shell that called it has another child, it waits for that first, up to two real
// seconds. The script starts only its two nslookups with `&`, so that child is a lookup on its way.
// A Mac under the full suite's load was slower again: the six twentieths passed before the
// background shell had even started the stand-in nslookup (traced 2026-10-24: 26 sleeps, then the
// resolver check's nslookup, and the probe's never), so the probe found no answer. A mark the
// stand-in made itself was tried first and missed exactly that. Without pgrep (Git Bash), no wait.
const String _sleep = r'''#!/bin/sh
echo "$*" >> "$STATE/sleeps"
[ -f "$STATE/realsleep" ] && exec "$REALSLEEP" "$@"
if command -v pgrep >/dev/null 2>&1; then
  i=0
  while [ "$i" -lt 40 ] && [ -n "$(pgrep -P "$PPID" | grep -vx "$$")" ]; do
    "$REALSLEEP" 0.05; i=$((i + 1))
  done
fi
exec "$REALSLEEP" 0.05
''';

// `cru l` lists the schedule kept in $STATE/cru, so a run can see whether its entry is still there.
const String _cru = r'''#!/bin/sh
[ "$1" = "l" ] && cat "$STATE/cru" 2>/dev/null
exit 0
''';

// Rules are kept as `<prio>:<TAB><text>`, the way `ip rule show` prints them.
const String _ip = r'''#!/bin/sh
R="$STATE/rules"; touch "$R"
if [ "$1" = "-o" ] && [ "$2" = "link" ]; then
  n=2; while read -r i; do [ -n "$i" ] && { n=$((n + 1)); echo "$n: $i: <POINTOPOINT,NOARP,UP,LOWER_UP> mtu 1420"; }; done < "$STATE/up" 2>/dev/null
  exit 0
fi
if [ "$1" = "route" ] && [ "$2" = "get" ]; then
  dst="$3"
  t="$(sort -s -t: -k1,1n "$R" | awk -v d="$dst" '!f {for (i = 2; !f && i < NF; i++) if ($i == "to" && $(i + 1) == d) {for (j = 2; !f && j < NF; j++) if ($j == "lookup") {print $(j + 1); f = 1}}}')"
  if [ -n "$t" ]; then echo "$dst dev wgc$((10 - t)) table $t src 10.0.0.2"; else echo "$dst via 192.0.2.1 dev eth0 src 192.0.2.10"; fi
  exit 0
fi
[ "$1" = "rule" ] || exit 1
op="$2"; shift 2
case "$op" in
  show) sort -s -t: -k1,1n "$R"; exit 0 ;;
esac
from="all"; to=""; iif=""; tbl=""; prio=""; bh=0; sup=""
while [ $# -gt 0 ]; do
  case "$1" in
    from) from="$2"; shift ;; to) to="$2"; shift ;; iif) iif="$2"; shift ;;
    lookup) tbl="$2"; shift ;; priority|pref) prio="$2"; shift ;;
    suppress_prefixlength) sup="$2"; shift ;; blackhole) bh=1 ;;
  esac
  shift
done
text="from $from"
[ -n "$to" ] && text="$text to $to"
[ -n "$iif" ] && text="$text iif $iif"
if [ "$bh" = 1 ]; then text="$text blackhole"; else text="$text lookup $tbl"; fi
[ -n "$sup" ] && text="$text suppress_prefixlength $sup"
case "$op" in
  add) printf '%s:\t%s\n' "$prio" "$text" >> "$R" ;;
  del)
    awk -v p="$prio:" -v f="$from" -v to="$to" -v t="$tbl" '
      !d && (p == ":" || $1 == p) && $3 == f {
        ok = 1
        if (to != "") { ok = 0; for (i = 2; i < NF; i++) if ($i == "to" && $(i + 1) == to) ok = 1 }
        if (ok && t != "") { ok = 0; for (i = 2; i < NF; i++) if ($i == "lookup" && $(i + 1) == t) ok = 1 }
        if (ok) { d = 1; next }
      }
      {print}
      END {exit !d}' "$R" > "$R.new"
    rc=$?; mv "$R.new" "$R"; exit $rc ;;
esac
''';

const String _wg = r'''#!/bin/sh
case "$1" in
  genkey) echo "priv-$$"; exit 0 ;;
  pubkey) read -r k; echo "pub-$k"; exit 0 ;;
esac
[ "$1" = "show" ] || exit 1
if [ "$2" = "interfaces" ]; then tr '\n' ' ' < "$STATE/up" 2>/dev/null; echo; exit 0; fi
IF="$2"
case "$3" in
  latest-handshakes) [ -f "$STATE/peer_$IF" ] && printf '%s\t%s\n' "$(cat "$STATE/peer_$IF")" "$(cat "$STATE/hs_$IF" 2>/dev/null || echo 0)"; exit 0 ;;
  peers) cat "$STATE/peer_$IF" 2>/dev/null; exit 0 ;;
esac
exit 0
''';

// restart_vpnc starts the slot vpnc_unit names, on the peer key now in NVRAM, and it handshakes -
// unless the test has asked for the router to be busy, when it drops the call, as stock does.
const String _service = r'''#!/bin/sh
echo "$*" >> "$STATE/services"
case "$1" in
  restart_vpnc)
    if [ -f "$STATE/skip_restarts" ]; then
      n="$(cat "$STATE/skip_restarts")"
      if [ "$n" -gt 0 ]; then echo $((n - 1)) > "$STATE/skip_restarts"; echo "rc_service: skip the event: restart_vpnc." >> "$STATE/syslog"; exit 0; fi
    fi
    unit="$(cat "$STATE/nv/vpnc_unit" 2>/dev/null)"
    slot="$(tr '<' '\n' < "$STATE/nv/vpnc_clientlist" | awk -F'>' -v u="$unit" 'length($0) == 0 {next} {if (n == u && !f) {print $3; f = 1} n++}')"
    [ -n "$slot" ] || exit 0
    IF="wgc$slot"
    cat "$STATE/nv/${IF}_ppub" > "$STATE/peer_$IF" 2>/dev/null
    if [ -f "$STATE/no_handshake" ]; then echo 0 > "$STATE/hs_$IF"; else date +%s > "$STATE/hs_$IF"; fi
    grep -qx "$IF" "$STATE/up" 2>/dev/null || echo "$IF" >> "$STATE/up"
    [ -f "$STATE/dns_fix_on_restart" ] && echo ok > "$STATE/dns"
    ;;
esac
exit 0
''';

const String _ping = r'''#!/bin/sh
IF=""; last=""
while [ $# -gt 0 ]; do
  case "$1" in -I) IF="$2"; shift ;; -c|-W) shift ;; *) last="$1" ;; esac
  shift
done
if [ -n "$IF" ]; then [ -f "$STATE/ping_$IF" ] && exit 0; exit 1; fi
[ -f "$STATE/wan" ] || exit 1
echo "64 bytes from $last: seq=0 ttl=58 time=12.0 ms"
exit 0
''';

// Records which way the lookup would leave, then answers according to the test.
const String _nslookup = r'''#!/bin/sh
# The router's own resolver (ID-194) answers apart from the slot's DNS, and is not counted with it.
if [ "$2" = "127.0.0.1" ]; then
  [ -f "$STATE/resolver_down" ] && exit 1
  echo "Name: $1"; echo "Address 1: 192.0.2.81"; exit 0
fi
# PIA's own host, asked of the router's resolver for the exit lookup (ID-886): an address below 128.0.0.0, which a tunnel carries.
if [ -z "$2" ] && [ "$1" = "www.privateinternetaccess.com" ]; then echo "Name: $1"; echo "Address 1: 104.16.8.9 a.example"; exit 0; fi
echo "$(ip route get "$2")" >> "$STATE/lookups"
case "$(cat "$STATE/dns" 2>/dev/null)" in
  fail) exit 1 ;;
esac
echo "Name: $1"; echo "Address 1: 192.0.2.80"
exit 0
''';

// curl as ASUS's was MEASURED on 2026-09-30 (stock 7.84, Merlin 8.17), not as its manual says:
//   --doh-url  IGNORED. A DoH server pointed at nothing still fetched the page; every lookup went to
//              the router's ordinary resolver. Until then this stand-in honoured it, and every
//              behaviour test inherited the bug it was meant to catch (ID-341).
//   --resolve  honoured: a host listed there is never looked up.
//   --cacert   honoured: addKey fails with 60 unless the file holds PIA's own CA.
//   -G -K -    a config's data-urlencode lines make the query (ID-926, stock, 2026-12-19): addKey without the token is refused.
// A hostname not in --resolve goes to the router's resolver, which a test can take down.
//
// It is also the DoH server the script's own lookup (doh_a) POSTs to: it keeps each query it is
// sent, and answers it in DNS wire format with 192.0.2.53 - or is down, or answers FORMERR, or
// answers an HTML error page, as a test asks (ID-307).
const String _curl = r'''#!/bin/sh
out=""; fmt=""; url=""; res=""; ca=""; data=""; user=""; cfg=""
# Every call's whole command line, which ASUS's curl writes to /jffs/curllst and ps shows.
echo "$*" >> "$STATE/curl_argv"
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;; -w) fmt="$2"; shift ;;
    --resolve) res="$res $2"; shift ;;
    --cacert) ca="$2"; shift ;;
    --doh-url) shift ;;
    --data-binary) data="${2#@}"; shift ;;
    -u) user="$2"; shift ;;
    -K) [ "$2" = - ] && cfg="$(cat)"; shift ;;
    --data-urlencode|--max-time|--connect-timeout|-H) shift ;;
    https://*) url="$1" ;;
  esac
  shift
done
echo "$url" >> "$STATE/curls"
host="${url#https://}"; host="${host%%/*}"; host="${host%%:*}"
case "$host" in
  *[!0-9.]*)
    listed=0
    for r in $res; do [ "${r%%:*}" = "$host" ] && listed=1; done
    if [ "$listed" = 1 ]; then
      echo "$host" >> "$STATE/resolved_by_resolve"
    else
      echo "$host" >> "$STATE/resolved_by_system"
      if [ -f "$STATE/sysdns_down" ]; then
        echo "curl: (6) Could not resolve host: $host" >&2
        [ -n "$fmt" ] && printf '000 exit=6 connects=0 err='
        exit 6
      fi
    fi ;;
esac
case "$url" in
  *dns-query*|*/p1)
    [ -f "$STATE/doh_down" ] && { echo "curl: (7) Failed to connect" >&2; exit 7; }
    [ -n "$data" ] && [ -f "$data" ] || exit 0
    n="$(ls "$STATE"/doh_q_*.bin 2>/dev/null | wc -l | tr -d ' ')"
    cp "$data" "$STATE/doh_q_$((n + 1)).bin"
    od -An -v -tu1 "$data" | awk '{for (i = 1; i <= NF; i++) a[n++] = $i} END {p = 12; s = ""; while (p < n && a[p] != 0) {l = a[p]; w = ""; for (i = 1; i <= l; i++) w = w sprintf("%c", a[p + i]); s = s (s == "" ? "" : ".") w; p += l + 1} print s}' >> "$STATE/doh_names"
    if [ -f "$STATE/doh_formerr" ]; then printf '\000\000\201\001\000\000\000\000\000\000\000\000' > "$out"; exit 0; fi
    if [ -f "$STATE/doh_html" ]; then printf '<html>400 Bad Request</html>\r\n' > "$out"; exit 0; fi
    q="$(od -An -v -tu1 "$data" | awk '{for (i = 1; i <= NF; i++) a[n++] = $i} END {for (i = 12; i < n; i++) printf "\\%03o", a[i]}')"
    printf "\000\000\201\200\000\001\000\001\000\000\000\000${q}\300\014\000\001\000\001\000\000\000\074\000\004\300\000\002\065" > "$out"
    exit 0 ;;
  *generateToken*)
    # The login as curl would send it: -u, or a `user = "u:p"` line of a -K config, unescaped as
    # curl's config parser does. None at all is PIA's 401.
    auth="$user"
    [ -z "$auth" ] && auth="$(echo "$cfg" | sed -n 's/^user = "\(.*\)"$/\1/p' | sed 's/\\"/"/g; s/\\\\/\\/g')"
    echo "$auth" >> "$STATE/token_auth"
    if [ -z "$auth" ]; then
      [ -n "$out" ] && echo '{"message":"unauthorized"}' > "$out"; [ -n "$fmt" ] && printf '401 exit=0 connects=1 err='; exit 0
    fi
    if [ -f "$STATE/pia_down" ]; then
      [ -n "$out" ] && echo 'error code: 504' > "$out"; [ -n "$fmt" ] && printf '504 exit=0 connects=1 err='; exit 0
    fi
    if [ -f "$STATE/pia_rejects" ]; then
      [ -n "$out" ] && echo '{"message":"authentication failed"}' > "$out"; [ -n "$fmt" ] && printf '403 exit=0 connects=1 err='; exit 0
    fi
    [ -n "$out" ] && echo '{"token":"tok123"}' > "$out"; [ -n "$fmt" ] && printf '200 exit=0 connects=1 err='; exit 0 ;;
  *serverlist*) [ -n "$out" ] && cp "$STATE/serverlist" "$out"; exit 0 ;;
  *get-location-info*)
    # PIA's lookup of the caller's address, asked through the tunnel (ID-886); a test can make it fail.
    [ -f "$STATE/no_exit_lookup" ] && { echo "curl: (22) The requested URL returned error: 503" >&2; exit 22; }
    echo '{"ip":"203.0.113.27","cty":"Auckland","cn":"New Zealand","isp":"x"}'; exit 0 ;;
  *addKey*)
    # A DELETE made while the rebuild is under way (ID-331): the watchdog's settings go now.
    [ -f "$STATE/delete_during_rebuild" ] && rm -f "$STATE"/nv/*_wd_check_interval
    if ! grep -q 'MIIHqzCCBZOgAwIBAgIJAJ0u+vODZJntMA0GCSqGSIb3DQEBDQUAMIHoMQswCQYD' "$ca" 2>/dev/null; then
      echo "curl: (60) SSL certificate problem: unable to get local issuer certificate" >&2; exit 60
    fi
    echo "$cfg" > "$STATE/addkey_cfg"
    echo "$cfg" | grep -q '^data-urlencode = "pt=tok123"$' || { echo "curl: (22) The requested URL returned error: 401" >&2; exit 22; }
    echo '{"status":"OK"}'; exit 0 ;;
  *ca.rsa.4096.crt*) echo "curl: the app no longer downloads PIA's CA (ID-927)" >&2; exit 6 ;;
esac
exit 0
''';

// `openssl x509 -in FILE`, the certificate check: real openssl parses the certificate, so a file that
// merely contains the BEGIN line fails, and here only the stand-in CA passes (ID-341). And
// `openssl base64 -A -in FILE`, which the DoH lookup reads its binary answer with (ID-307).
// The server list's signature check, `base64 -d` and `dgst -verify` (ID-325), is the real openssl:
// the test machine's, not the router's, which check-claims.sh SIGLIST proves on the router itself.
const String _openssl = r'''#!/bin/sh
if [ "$1" = dgst ] || { [ "$1" = base64 ] && [ "$2" = -d ]; }; then
  for R in /usr/bin/openssl /bin/openssl /mingw64/bin/openssl /ucrt64/bin/openssl; do [ -x "$R" ] && exec "$R" "$@"; done
  echo "no real openssl for the signature check" >&2; exit 127
fi
mode="$1"; f=""
while [ $# -gt 0 ]; do [ "$1" = "-in" ] && f="$2"; shift; done
if [ "$mode" = "base64" ]; then [ -f "$f" ] && base64 < "$f" | tr -d '\n' && echo; exit $?; fi
[ -n "$f" ] && grep -q 'BEGIN CERTIFICATE' "$f" 2>/dev/null && grep -q 'MIIHqzCCBZOgAwIBAgIJAJ0u+vODZJntMA0GCSqGSIb3DQEBDQUAMIHoMQswCQYD' "$f" 2>/dev/null
''';

// Canned answers, chosen by the filter, for the four things the rebuild asks of jq.
const String _jq = r'''#!/bin/sh
IN="$(cat)"
case "$*" in
  *"'.ip // empty'"*|*'.ip // empty'*) case "$IN" in *203.0.113.27*) echo 203.0.113.27 ;; esac ;;
  *'.cty // empty'*) case "$IN" in *Auckland*) echo Auckland ;; esac ;;
  *'.cn // empty'*) case "$IN" in *"New Zealand"*) echo "New Zealand" ;; esac ;;
  *'.token'*) case "$IN" in *tok123*) echo tok123 ;; esac ;;
  *'.servers.wg'*) case "$IN" in *FORGED-SERVER*) echo "198.51.100.66 FORGED-SERVER" ;; *) echo "192.0.2.51 server-51" ;; esac ;;
  *'.regions[].id'*) echo nz ;;
  *'.status'*) echo OK ;;
  *'@tsv'*) printf '10.0.0.2\tNEWSERVERKEY\t1337\n' ;;
esac
exit 0
''';

/// [html] without its tags and with the five escapes undone, as a reader sees the words.
String mailPlain(String html) => html
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&zwnj;', '')
    .replaceAll('&ldquo;', '“')
    .replaceAll('&rdquo;', '”')
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m.group(1)!)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&amp;', '&');

final RegExp _mailRowPattern = RegExp(r'<tr><td width="110"[^>]*>(.*?)</td><td[^>]*>(.*?)</td></tr>', dotAll: true);

/// The rows of an alert email's tables, WHAT HAPPENED and ROUTER, as `Label: value` lines (the email is HTML, ID-885).
List<String> mailRows(String html) => [
      for (final m in _mailRowPattern.allMatches(html.replaceAll('\n style=', ' style=')))
        '${mailPlain(m.group(1)!)}: ${mailPlain(m.group(2)!)}',
    ];

/// An alert email as lines of text: its rows as `Label: value`, and a line for each other block, so a test can ask where one sits.
List<String> mailLines(String html) {
  final flat = html.replaceAll('\n style=', ' style=');
  final withRows = flat.replaceAllMapped(_mailRowPattern, (m) => '${m.group(1)}: ${m.group(2)}\n');
  return mailPlain(withRows.replaceAll(RegExp(r'</div>|</tr>|<br>|</li>'), '\n')).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
}

/// One fake router and one generated script. Build a fresh one per test.
class WatchdogHarness {
  WatchdogHarness._(this.shell, this.root, this.slot);

  final String shell;
  final Directory root;
  final int slot;

  Directory get state => Directory('${root.path}/state');
  String get iface => 'wgc$slot';

  /// A stock router with [slot] configured, enabled, up and handshaking, a WAN, and a DNS server
  /// that answers. Tests change what they need from there.
  static WatchdogHarness? create({int slot = 1, String? shell}) {
    shell ??= findShell();
    if (shell == null) return null;
    final root = Directory.systemTemp.createTempSync('wd_harness_');
    final h = WatchdogHarness._(shell, root, slot);
    for (final d in ['state/nv', 'bin', 'tmp', 'jffs/cfg-pia-wg', 'etc']) {
      Directory('${root.path}/$d').createSync(recursive: true);
    }
    const stubs = {
      'nvram': _nvram,
      'logger': _logger,
      'sleep': _sleep,
      'cru': _cru,
      'ip': _ip,
      'wg': _wg,
      'service': _service,
      'ping': _ping,
      'nslookup': _nslookup,
      'curl': _curl,
      'openssl': _openssl,
    };
    for (final e in stubs.entries) {
      File('${root.path}/bin/${e.key}').writeAsStringSync(e.value);
    }
    File('${root.path}/jffs/cfg-pia-wg/jq').writeAsStringSync(_jq);
    File('${root.path}/jffs/cfg-pia-wg/pia_ca.rsa.4096.crt')
        .writeAsStringSync(kPiaCaPem);
    File('${root.path}/etc/hosts').writeAsStringSync('127.0.0.1 localhost\n');
    File(kRealServerListFixture).copySync('${root.path}/state/serverlist');
    if (!Platform.isWindows) {
      Process.runSync('chmod',
          ['+x', ...Directory('${root.path}/bin').listSync().map((f) => f.path), '${root.path}/jffs/cfg-pia-wg/jq']);
    }
    h
      ..set(
          'vpnc_clientlist',
          'pia-nz>WireGuard>1>>password>1>9>>>0>0>cfg-pia-wg'
              '<pia-uk>WireGuard>5>>password>1>5>>>0>0>cfg-pia-wg')
      ..set('vpnc_default_wan', '0')
      ..set('vpnc_dev_policy_list', '')
      ..set('${h.iface}_desc', 'pia-nz')
      ..set('${h.iface}_enable', '1')
      ..set('${h.iface}_dns', '9.9.9.9, 149.112.112.112')
      ..set('${h.iface}_ppub', 'OLDSERVERKEY')
      ..set('${h.iface}_wd_primary_ip', '8.8.8.8')
      ..set('${h.iface}_wd_secondary_ip', '1.1.1.1')
      ..set('${h.iface}_wd_check_interval', '5')
      ..set('cfg_pia_wg_user', 'p123456789')
      ..set('cfg_pia_wg_password', 'secret')
      ..tunnelUp(handshakeAgo: 30)
      ..wan(true)
      ..dns('ok');
    // Scheduled, as a deployed watchdog is (ID-240).
    File('${h.state.path}/cru')
        .writeAsStringSync('*/5 * * * * /jffs/cfg-pia-wg/watchdog_${h.iface}.sh #watchdog_${h.iface}#\n');
    return h;
  }

  void dispose() => root.deleteSync(recursive: true);

  void set(String key, String value) => File('${state.path}/nv/$key').writeAsStringSync(value);
  String get(String key) {
    final f = File('${state.path}/nv/$key');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  static const int _uptime = 1000000;

  /// The interface is up with [peer], last handshake [handshakeAgo] seconds ago (null: never).
  void tunnelUp({int? handshakeAgo, String peer = 'OLDSERVERKEY'}) {
    final up = _lines('up').toSet()..add(iface);
    File('${state.path}/up').writeAsStringSync('${up.join('\n')}\n');
    File('${state.path}/peer_$iface').writeAsStringSync(peer);
    File('${state.path}/hs_$iface').writeAsStringSync('${handshakeAgo == null ? 0 : _now - handshakeAgo}');
  }

  void tunnelDown() {
    final up = _lines('up').where((l) => l != iface);
    File('${state.path}/up').writeAsStringSync('${up.join('\n')}\n');
  }

  void wan(bool on) => _flag('wan', on);
  void dns(String mode) => File('${state.path}/dns').writeAsStringSync(mode);
  /// The watchdog is DELETEd while a rebuild is under way, at the moment it registers its key (ID-331).
  void deletedDuringRebuild() => _flag('delete_during_rebuild', true);

  /// NVRAM writes the run made, in order.
  List<String> get nvramWrites => _lines('nvram_writes');

  /// The slot's DNS server answers nothing until the tunnel is rebuilt, then answers (ID-329).
  void dnsFailsUntilRebuild() {
    dns('fail');
    _flag('dns_fix_on_restart', true);
  }

  void skipRestarts(int n) => File('${state.path}/skip_restarts').writeAsStringSync('$n');

  /// PIA answers the token request with HTTP 403, as it does for a wrong username or password.
  void piaRejects() => _flag('pia_rejects', true);

  /// PIA's login service is down: Cloudflare's 504 page, as on 2026-09-28 (ID-245).
  void piaDown() => _flag('pia_down', true);

  /// The watchdog's cron entry is gone, as DISABLE and DELETE leave it (ID-240).
  void unschedule() => File('${state.path}/cru').writeAsStringSync('');

  /// The router's own resolver, dnsmasq at 127.0.0.1, answers nothing (ID-194).
  void routerResolverDown() => _flag('resolver_down', true);

  /// The server list PIA serves next, as it would arrive: [body] bytes, signature and all (ID-325).
  void serverList(List<int> body) => File('${state.path}/serverlist').writeAsBytesSync(body);

  /// PIA's real list with one server's name changed to FORGED-SERVER and its signature left as it
  /// was: a list someone tampered with. The jq stand-in offers FORGED-SERVER from any list that holds it.
  void tamperedServerList() {
    final real = File(kRealServerListFixture).readAsStringSync();
    final cn = RegExp(r'"cn":"([a-z0-9-]+)"').firstMatch(real)!.group(0)!;
    serverList(utf8.encode(real.replaceFirst(cn, '"cn":"FORGED-SERVER"')));
  }

  /// Alert emails on, sent by a stand-in for stock's mailer that keeps each body in the state folder.
  void captureMail() {
    set('${iface}_wd_email_enabled', '1');
    set('${iface}_wd_email_from', 'router@example.com');
    set('${iface}_wd_email_to', 'me@example.com');
    set('${iface}_wd_smtp_server', 'smtp.example.com:465');
    final mailer = File('${root.path}$kStockMailsendPath')
      ..writeAsStringSync(r'''#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = -file ] && cp "$2" "$STATE/mail_$(ls "$STATE" | grep -c '^mail_')"; shift; done
exit 0
''');
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', mailer.path]);
  }

  /// The bodies of the alert emails sent, in order, once [captureMail] is on.
  List<String> get mails {
    final files = state.listSync().whereType<File>().where((f) => RegExp(r'mail_\d+$').hasMatch(f.path)).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    return [for (final f in files) f.readAsStringSync()];
  }

  /// The router's copy of the last list that passed, and the date it passed (ID-325).
  File get savedServerList => File('${root.path}$kPiaServerListPath');
  File get savedServerListDate => File('${root.path}$kPiaServerListDatePath');

  /// No certificate on the router yet, so a rebuild has to download it first.
  void noCachedCert() => File('${root.path}/jffs/cfg-pia-wg/pia_ca.rsa.4096.crt').deleteSync();

  /// The router's ordinary resolver answers nothing, as when its DNS servers are routed into the
  /// dead tunnel (MRL-8, 2026-09-30). curl ignores `--doh-url`, so only a `--resolve` gets through.
  void systemDnsDown() => _flag('sysdns_down', true);

  /// The DoH server: down, answering FORMERR, or answering an HTML error page (ID-307).
  void dohDown() => _flag('doh_down', true);
  void dohFormErr() => _flag('doh_formerr', true);
  void dohHtml() => _flag('doh_html', true);

  /// The names the script asked the DoH server for, and the raw queries it sent, in order.
  List<String> get dohNames => _lines('doh_names');
  List<List<int>> get dohQueries {
    int number(File f) => int.parse(RegExp(r'doh_q_(\d+)\.bin$').firstMatch(f.path)!.group(1)!);
    final files = state.listSync().whereType<File>().where((f) => RegExp(r'doh_q_\d+\.bin$').hasMatch(f.path)).toList()
      ..sort((a, b) => number(a).compareTo(number(b)));
    return [for (final f in files) f.readAsBytesSync()];
  }

  /// Hosts curl found through `--resolve`, and hosts it had to ask the router's resolver for.
  List<String> get resolvedByResolve => _lines('resolved_by_resolve');
  List<String> get resolvedBySystem => _lines('resolved_by_system');

  /// A restart brings the interface up on the new key, and the server never answers it.
  void neverHandshakes() => _flag('no_handshake', true);

  /// The server answers the new key again.
  void handshakesAgain() => _flag('no_handshake', false);

  bool get isUp => _lines('up').contains(iface);
  void realSleep(bool on) => _flag('realsleep', on);
  /// The backoff file as a run leaves it: the attempts made, when the last was, and the FAILED alerts
  /// sent since the outage began, which defaults to the attempts (every one failed).
  void backoff(int count, int secondsAgo, {int? failed}) => File('${root.path}/tmp/watchdog_backoff_$iface')
      .writeAsStringSync('$count\n${_uptime - secondsAgo}\n${failed ?? count}\n');

  /// The backoff file as written, for the two-line one an older script left.
  void backoffRaw(String content) => File('${root.path}/tmp/watchdog_backoff_$iface').writeAsStringSync(content);
  void addRule(String rule) => File('${state.path}/rules').writeAsStringSync('$rule\n', mode: FileMode.append);

  void _flag(String name, bool on) {
    final f = File('${state.path}/$name');
    if (on) {
      f.writeAsStringSync('1');
    } else if (f.existsSync()) {
      f.deleteSync();
    }
  }

  List<String> _lines(String name) {
    final f = File('${state.path}/$name');
    return f.existsSync()
        ? [
            for (final l in f.readAsLinesSync())
              if (l.trim().isNotEmpty) l
          ]
        : [];
  }

  /// The watchdog's own log, without the timestamps.
  List<String> get log {
    final f = File('${root.path}/tmp/watchdog_$iface.log');
    if (!f.existsSync()) return [];
    return [
      for (final l in f.readAsLinesSync())
        if (l.length > 20) l.substring(20)
    ];
  }

  List<String> get services => _lines('services');
  List<String> get sleeps => _lines('sleeps');
  List<String> get curls => _lines('curls');

  /// Every curl call's whole command line: what ASUS's curl writes to /jffs/curllst.
  List<String> get curlArgv => _lines('curl_argv');

  /// The login each token request carried, as curl would send it.
  List<String> get tokenAuth => _lines('token_auth');
  List<String> get lookups => _lines('lookups');
  List<String> get rules => [for (final l in _lines('rules')) l.replaceAll('\t', ' ')];
  String get backoffFile {
    final f = File('${root.path}/tmp/watchdog_backoff_$iface');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  String get dnsFailFile {
    final f = File('${root.path}/tmp/watchdog_dnsfail_$iface');
    return f.existsSync() ? f.readAsStringSync().trim() : '';
  }

  /// The script as deployed, with its fixed paths moved into this harness's folder.
  String script([WatchdogConfig? config]) {
    final body = buildWatchdogScript(
      config ??
          WatchdogConfig(
            slotIndex: slot,
            cronIntervalMinutes: 5,
            primaryIp: '8.8.8.8',
            secondaryIp: '1.1.1.1',
            piaUsername: 'p123456789',
            piaPassword: 'secret',
          ),
      firmware: RouterFirmware.stock,
    );
    final r = shPath(root.path);
    // The router's time since it started, which the retry wait is counted by.
    File('${root.path}/tmp/uptime').writeAsStringSync('$_uptime.00 0\n');
    // The uptime file last, or its own /tmp/ would be moved a second time.
    return body
        .replaceAll('/tmp/', '$r/tmp/')
        .replaceAll('/jffs/', '$r/jffs/')
        .replaceAll('/etc/', '$r/etc/')
        .replaceAll('/proc/uptime', '$r/tmp/uptime');
  }

  /// Runs one check in the foreground and waits for it. [edit] changes the script first, for a
  /// control that takes a protection out to show a test can tell. [args] follow the mode: `fault`
  /// takes the sentence to email (ID-484).
  Future<ProcessResult> run(
      {String mode = 'foreground', WatchdogConfig? config, String Function(String)? edit, List<String> args = const []}) async {
    final path = '${root.path}/watchdog_$iface.sh';
    File(path).writeAsStringSync((edit ?? (s) => s)(script(config)));
    return runSh(shell, ['-c', _unixToolsFirst, 'sh', path, mode, ...args], environment: _env);
  }

  /// Lines the script sent to the router's log, through `logger`.
  List<String> get syslog => _lines('syslog');

  /// A file in the router's /tmp, as this harness has moved it.
  File tmp(String name) => File('${root.path}/tmp/$name');

  /// The router's /tmp, by name, for tests about what a run leaves there.
  List<String> get tmpFiles =>
      [for (final f in Directory('${root.path}/tmp').listSync()) f.uri.pathSegments.where((s) => s.isNotEmpty).last];

  /// Runs [body], a piece of the script, against this fake router, for a test of one part alone.
  Future<ProcessResult> runSnippet(String body) async {
    final r = shPath(root.path);
    final path = '${root.path}/snippet.sh';
    File(path).writeAsStringSync(body.replaceAll('/tmp/', '$r/tmp/').replaceAll('/jffs/', '$r/jffs/'));
    return runSh(shell, ['-c', _unixToolsFirst, 'sh', path], environment: _env);
  }

  /// Starts a run without waiting, for tests about two watchdogs at once.
  Future<Process> start({String mode = 'foreground'}) async {
    final path = '${root.path}/watchdog_$iface.sh';
    File(path).writeAsStringSync(script());
    return startSh(shell, ['-c', _unixToolsFirst, 'sh', path, mode], environment: _env);
  }

  /// More variables for the runs, over the harness's own.
  final Map<String, String> environment = {};

  Map<String, String> get _env {
    final sep = Platform.isWindows ? ';' : ':';
    return {
      'PATH': '${root.path}/bin$sep${Platform.environment['PATH']}',
      'STATE': state.path,
      'REALSLEEP': 'sleep',
      ...environment,
    };
  }

  // The stand-ins first, then the shell's own Unix tools, then everything else (ID-216). The real
  // `sleep` is reached by its path, for the one stand-in that sometimes needs it.
  static const _unixToolsFirst =
      r'P="${PATH%%:*}"; PATH="$P:/usr/bin:/bin:$PATH"; REALSLEEP=/usr/bin/sleep; [ -x "$REALSLEEP" ] || REALSLEEP=/bin/sleep; '
      r'export PATH REALSLEEP; exec sh "$@"';
}
