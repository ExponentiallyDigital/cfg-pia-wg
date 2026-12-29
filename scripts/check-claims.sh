#!/bin/sh
# check-claims.sh - proves, on the router, what cfg-pia-wg claims to protect (ID-345).
#
# Every check breaks the protected path on purpose, or asks the kernel where traffic really goes,
# and expects the protection to hold. A happy path proves nothing about a protection: the
# watchdog's "encrypted" lookups passed every test for two weeks while ASUS's curl ignored
# --doh-url, because a download over ordinary DNS succeeds exactly like one over DoH.
#
# Run it as `/bin/sh /jffs/cfg-pia-wg/check-claims.sh [dry|quick|full]`, never `sh ...`: over SSH, stock's PATH
# finds /usr/sbin/sh first, and that is a Broadcom memory tool, not the shell.
#
#   dry    prints what it would change, changes nothing, runs the read-only checks
#   quick  the read-only checks, then on stock the guard broken on purpose and put back: a rule wiped
#          and the filter emptied, each repaired by the router's own firewall restart; the filter's
#          record lost and the filter switched off, as a settings restore leaves it; a WAN route
#          planted in the guard's table; the table emptied with its tunnel up; and the tunnel
#          stopped, with rule 91 taken away for a moment to show the check sees the leak it stops.
#          On stock, ENABLE's check ping must go through a tunnel, and fail when the tunnel refuses
#          it (ID-396). And the boot file, run as the firmware runs it, must put a wiped rule back (ID-936).
#          One PIA login at most. About 6 minutes.
#   full   quick, then each DNS setup below applied in turn, each proved by a real rebuild of the
#          first watchdog's tunnel; then three more rebuilds with PIA's server list tampered with as
#          it lands (ID-325): it must be refused, the router's kept list used and alerted, or with no
#          kept list nothing used at all; then two with another authority's certificate in the place of
#          PIA's (ID-927), the first also read for a token on a command line (ID-926). On stock a pinned
#          device is watched through every DNS change, and DNS servers that answer nobody are saved and put
#          back from the app's backup (ID-936). PIA logins 30 s apart. About 27 minutes; the internet drops for a few seconds at each DNS change.
#
# Every mode checks PIA's server list signature with the deployed watchdog's own check (ID-325):
# today's list must pass, and copies of it with a region moved or the signature taken off must not.
# And that every script the app put there is whole, with a cut-short copy to show the check can tell
# (ID-484), and every scheduled watchdog has its script (ID-486). That only PIA's own CA certificate is used (ID-927), and
# that only root can change what the app keeps on the router (ID-925). On Merlin, quick also proves the guard's hold on a
# DNS address a slot shares with the router (ID-636): a stand-in address held by the same rule, a probe to it
# seen to leave by the WAN with the rule off and not with it on, and the rule through a firewall rebuild. Quick and full also leave an error
# for a watchdog's next run to report, and show the check finds no report from a copy without it
# (ID-485), with that slot's alert emails off for the run. And that a run with no internet writes the WAN
# outage file for the next alert, and a healthy check clears it (ID-887).
#
# On Merlin (ID-353) the firmware-neutral checks run as they are: TLS, secrets, DNS-over-TLS. Mail is
# checked as Merlin sends it, openssl naming the server. There is no guard or filter to check; Merlin's
# own kill switch is measured instead, from the kernel, with a tunnel stopped (quick). Full adds one
# real rebuild with the router's DNS as it is, which proves the encrypted lookups and sends the alert.
#
# DNS setups (full): the router's own DNS servers the same as the slot's, with DNS-over-TLS off and
# on; different from the slot's; from the ISP; and the watchdog's DoH server dead, and unset. Each
# is checked applied (by reading /etc/resolv.conf and /tmp/resolv.dnsmasq) before it is tested.
#
# Safe by construction: every NVRAM key it touches is saved to /jffs/cfg-pia-wg/check-claims.restore
# first, a trap puts them back on any exit, and `/bin/sh /jffs/cfg-pia-wg/check-claims.restore` does it by hand if the
# script itself was killed. Watchdog schedules are paused from the first check to the last (not in dry), so no tunnel
# is watched meanwhile, and put back, and so is the guard's per-minute entry on a router that still has one from builds 480 to 490.
# Stock and Merlin. BusyBox only: no seq, od, hexdump, xxd, base64, timeout, command or logread.
#
# Output: one line per check, `PASS <id> <what>`, `FAIL <id> <what>: <found>` or `INFO <id> <what>`,
# then a summary, which counts the checks that ran and couldn't tell ("not settled"): they are not passes; the exit status is the number of failures. Nothing secret is printed.

MODE="${1:-quick}"
D=/jffs/cfg-pia-wg
umask 077
# Ours, so in the app's own directory, never loose in /jffs among the firmware's files (CONTEXT.md).
RESTORE=$D/check-claims.restore
CRUSAVE=/tmp/check-claims.cru
LOG=/tmp/check-claims.log
PASSN=0; FAILN=0; OPENN=0
case "$MODE" in dry|quick|full) ;; *) echo "usage: /bin/sh check-claims.sh [dry|quick|full]"; exit 2 ;; esac

pass() { PASSN=$((PASSN + 1)); echo "PASS $1 $2"; }
fail() { FAILN=$((FAILN + 1)); echo "FAIL $1 $2: $3"; }
info() { echo "INFO $1 $2"; }
# A check that ran and couldn't tell, which is neither a pass nor a fault of the router's. Counted in the summary.
unsettled() { OPENN=$((OPENN + 1)); echo "INFO $1 not settled, run it again: $2"; }
summary() {
  echo "== $PASSN passed, $FAILN failed"
  [ "$OPENN" = 0 ] || echo "== $OPENN not settled: run those again"
  logger "**CHECK-CLAIMS END** $MODE: $PASSN passed, $FAILN failed"
}
# Runs "$@" for at most $T seconds; output in $LOG, status in RC (143 if it was stopped).
bounded() {
  "$@" > "$LOG" 2>&1 &
  BP=$!; BI=0
  while kill -0 "$BP" 2>/dev/null && [ "$BI" -lt "$T" ]; do sleep 1; BI=$((BI + 1)); done
  if kill -0 "$BP" 2>/dev/null; then kill "$BP" 2>/dev/null; wait "$BP" 2>/dev/null; RC=143; else wait "$BP"; RC=$?; fi
}
FW=stock; [ "$(nvram get 3rd-party)" = "merlin" ] && FW=merlin
# On stock most of this proves the guard, so it must be there. Merlin has none: its kill switch is
# the firmware's own.
[ "$FW" = merlin ] || [ -x "$D/guard.sh" ] || { echo "No $D/guard.sh: deploy a watchdog or APPLY in DEVICES first."; exit 2; }

# ---- snapshot and restore --------------------------------------------------------------------
# The WAN unit carrying the traffic: 0 normally, 1 when a second WAN (a phone on USB, say) has taken over (ID-722).
WU=0; [ "$(nvram get wan1_primary)" = 1 ] && WU=1
KEYS="wan${WU}_dns1_x wan${WU}_dns2_x wan${WU}_dnsenable_x dnspriv_enable"; [ "$FW" = stock ] && KEYS="$KEYS vpnc_unit filter_lwlist cfg_pia_wg_lwlist fw_lw_enable_x cfg_pia_wg_lw_on dnspriv_rulelist"
# KS-disabled switches a Merlin slot off: each slot's switch is put back before the tunnels are restarted.
[ "$FW" = merlin ] && KEYS="$KEYS wgc1_enable wgc2_enable wgc3_enable wgc4_enable wgc5_enable"
if [ "$MODE" != dry ]; then
  mkdir -p "$D"
  : > "$RESTORE"
  for K in $KEYS; do printf 'nvram set %s=%s\n' "$K" "'$(nvram get "$K")'" >> "$RESTORE"; done
  # restart_wan_if is what applies a DNS Server change; the hand restore always runs it.
  printf 'nvram commit\nservice "restart_wan_if %s"\nsleep 10\n' "$WU" >> "$RESTORE"
  cru l | grep -E '#(watchdog_|cfg_pia_wg_guard)' > "$CRUSAVE"
  while read -r L; do X="${L%#}"; printf 'cru a %s "%s"\n' "${X##*#}" "$(X2="${X%#*}"; echo "${X2% }")" >> "$RESTORE"; done < "$CRUSAVE"
  # The two files the run swaps, if it was killed while another stood in their place.
  printf '[ -s /tmp/check-claims-ca ] && cat /tmp/check-claims-ca > %s/pia_ca.rsa.4096.crt\n' "$D" >> "$RESTORE"
  printf '[ -f /tmp/check-claims-ak.bak ] && cat /tmp/check-claims-ak.bak > %s/.ssh/authorized_keys\n' "$HOME" >> "$RESTORE"
fi
# The tunnels up at the start: the restore brings back these, and only these.
UPSTART="$(ip -o link show up | awk -F': ' '$2 ~ /^wgc[0-9]$/ {print $2}' | tr '\n' ' ')"
unit_of() { nvram get vpnc_clientlist | tr '<' '\n' | awk -F'>' -v s="$1" 'length($0)==0 {next} {if ($3 == s) {print n + 0; exit} n++}'; }
handshake() { [ -n "$(wg show "$1" latest-handshakes 2>/dev/null | awk '$2 > 0')" ]; }
# A tunnel by slot number, the way the app starts and stops it on each firmware.
tunnel_start() { if [ "$FW" = merlin ]; then service "start_wgc $1"; service restart_vpnrouting0; else nvram set vpnc_unit="$(unit_of "$1")"; service restart_vpnc; fi; }
tunnel_stop() { if [ "$FW" = merlin ]; then service "stop_wgc $1"; service start_vpnrouting0; else nvram set vpnc_unit="$(unit_of "$1")"; service stop_vpnc; fi; }
guarded() { [ -x "$D/guard.sh" ] && "$D/guard.sh" 2>/dev/null | grep -o 'guarded [0-9]* of [0-9]*'; }
RESTORED=""
# ASUS's curl writes every command line it runs to /jffs/curllst, rotating it to curllst.1 and on;
# ours leave nothing in any of them (ID-400).
# What SRV-broken took out (ID-815): the client routes back into the default connection's table, and a guard run for the
# rules at 80. On any exit, so a run stopped in between leaves nothing broken.
SRVDT=""; SRVSAVED=""
srv_restore() {
  [ -n "$SRVDT" ] || return 0
  echo "$SRVSAVED" | while read -r R; do [ -n "$R" ] && ip route replace $R table "$SRVDT"; done
  [ -x "$D/guard.sh" ] && "$D/guard.sh" >/dev/null 2>&1
  SRVDT=""
  return 0
}
curllst_clear() { for F in /jffs/curllst /jffs/curllst.[0-9]*; do [ -f "$F" ] && : > "$F"; done; return 0; }
# The throwaway slots of the takeover check (7m), whichever way the run ends.
takeover_clean() {
  [ -n "$TOSLOTS" ] || return 0
  for TN in 3 4; do
    nvram set wgc${TN}_enable=0; service "stop_wgc $TN" >/dev/null 2>&1; sleep 3
    for TK in addr alive desc dns enable enforce ep_addr ep_addr_r ep_port fw mtu nat ppub priv psk rip aips; do nvram unset wgc${TN}_$TK; done
    iptables -t nat -S POSTROUTING 2>/dev/null | grep -- "-o wgc$TN" | sed 's/^-A/-D/' | while read -r TL; do iptables -t nat $TL; done
  done
  iptables -t raw -D OUTPUT -d 203.0.113.9 ! -o wgc+ -j DROP 2>/dev/null
  # shellcheck disable=SC2034 # names for the rule's words, to reach the ones used
  ip rule show | grep -E '^104[5-9]:.*to 203[.]0[.]113[.]9' | while read -r TP TF TA TTO TADDR TREST; do ip rule del priority "${TP%:}" to "$TADDR" iif lo lookup "${TREST##* }" 2>/dev/null; done
  TOSLOTS=""
}
restore() {
  takeover_clean
  curllst_clear
  srv_restore
  [ -n "$RESTORED" ] || [ "$MODE" = dry ] && return 0
  RESTORED=1
  echo "== restoring"
  # The WAN restart only when the DNS settings were changed: quick mode leaves them alone.
  if [ -n "$DNSCHANGED" ]; then /bin/sh "$RESTORE" >/dev/null 2>&1; else grep -v restart_wan_if "$RESTORE" > "$RESTORE.q"; /bin/sh "$RESTORE.q" >/dev/null 2>&1; rm -f "$RESTORE.q"; fi
  i=0; while [ "$i" -lt 30 ] && ! nslookup example.com 127.0.0.1 >/dev/null 2>&1; do sleep 2; i=$((i + 1)); done
  NOTBACK=""
  for IF in $UPSTART; do
    ip -o link show up | grep -q " $IF:" && handshake "$IF" && continue
    # A service call can be dropped while another runs, so try twice and read the result.
    for TRY in 1 2; do
      tunnel_start "${IF#wgc}"
      i=0; while [ "$i" -lt 45 ] && ! handshake "$IF"; do sleep 1; i=$((i + 1)); done
      handshake "$IF" && break
    done
    handshake "$IF" || NOTBACK="$NOTBACK $IF"
  done
  [ -x "$D/guard.sh" ] && "$D/guard.sh" >/dev/null 2>&1
  [ "$FW" = merlin ] && [ -x "$D/merlin-guard.sh" ] && "$D/merlin-guard.sh" >/dev/null 2>&1
  [ "$FW" = merlin ] && iptables -t raw -D OUTPUT -d 203.0.113.9 ! -o wgc+ -j DROP 2>/dev/null
  # Filter rules taken out of the firewall by hand come back only with a firewall restart.
  [ -n "$FILTERBROKEN" ] && service restart_firewall
  # The SSH-forwarding test (4c), if this run was stopped while it was out: its cron entry, and the
  # key file it swapped.
  cru d ccfwd 2>/dev/null
  [ -f /tmp/check-claims-ak.bak ] && { cat /tmp/check-claims-ak.bak > "$HOME/.ssh/authorized_keys"; rm -f /tmp/check-claims-ak.bak; }
  # The stand-in OpenVPN devices, if the run stopped while one was up.
  for B in tun99 tun11; do
    ip link show "$B" >/dev/null 2>&1 && brctl show "$B" >/dev/null 2>&1 && { ip link set "$B" down; brctl delbr "$B"; }
  done 2>/dev/null
  # PIA's CA certificate, if the run stopped with another in its place (ID-927).
  [ -s /tmp/check-claims-ca ] && { cat /tmp/check-claims-ca > "$D/pia_ca.rsa.4096.crt"; rm -f /tmp/check-claims-ca; }
  rm -f "$RESTORE" "$CRUSAVE" /tmp/check-claims-wd.sh
  GTXT=""; [ "$FW" = stock ] && GTXT=" guard $(guarded),"
  echo "== restored: $(cru l | grep -cE '#(watchdog_|cfg_pia_wg_guard)') schedules,$GTXT tunnels up at the start:${UPSTART:+ $UPSTART}"
  [ -z "$NOTBACK" ] || echo "== NOT RESTORED: no handshake on$NOTBACK. Enable it in MANAGE or the web interface."
}
# HUP too: a dropped SSH session sends it, and the shell runs no EXIT trap for a signal it doesn't trap. A write to
# the session that has gone must not end the restore.
trap '' PIPE
trap restore EXIT
trap 'exit 1' INT TERM HUP
WAN="$(nvram get wan${WU}_ifname)"

logger "**CHECK-CLAIMS START** $MODE"
echo "== check-claims $MODE on $FW, $(date '+%Y-%m-%d %H:%M:%S')"

# The watchdog schedules are paused before the first check, not partway (ID-917): a scheduled run uses the same error
# and outage files as 1d and 1e, and on 2026-12-19 one at :30:00 made ERRREPORT-off and WANFILE fail. Taking a schedule
# out doesn't stop a run it has already started, so one is waited for, as long as a rebuild may take.
if [ "$MODE" != dry ]; then
  while read -r L; do X="${L%#}"; cru d "${X##*#}"; done < "$CRUSAVE"
  i=0; while [ "$i" -lt 300 ] && ps w | grep -v grep | grep -q '/watchdog_wgc[1-5][.]sh'; do sleep 2; i=$((i + 2)); done
  [ "$i" -lt 300 ] || info PAUSE "a watchdog run was still going after 5 minutes; checks 1d and 1e may meet it"
fi

# ---- verdicts (ID-580) -------------------------------------------------------------------------
# Each names the safe answer exactly. "Anything but the bad value" is never safe (CONTEXT.md section 1):
# check-reboot.sh counted every answer but the old WAN address as the tunnel, and a leak passed (ID-578).
# test/unit/check_claims_verdicts_test.dart runs these on their own.
# DNS-pinned: $1 the device's slot, $2 `ip route get` for its DNS server from it. Its own tunnel, or refused.
dns_verdict() {
  case "$2" in
    *RTNETLINK*|*unreachable*|*prohibit*) echo ok ;;
    *) echo "$2" | grep -qE " dev wgc$1( |\$)" && echo ok || echo leak ;;
  esac
}
# TLS: curl's certificate refusals are 51 and 60. 7 and 28 are no answer, and 35 a handshake that failed
# before the certificate was judged: neither is a verdict on the certificate.
tls_verdict() { case "$1" in 51|60) echo refused ;; 7|28|35) echo unanswered ;; *) echo other ;; esac; }
# ENABLE-broken: the app's ENABLE ping must say FAIL. NOROUTE means it couldn't be aimed at the tunnel.
enable_broken_verdict() { case "$1" in FAIL) echo pass ;; NOROUTE) echo unchecked ;; *) echo fail ;; esac; }
# GUARD-planted: $1 the guard's table, $2 its slot, $3 the WAN interface. The planted route is gone only
# from a table that was read and still holds its tunnel.
planted_verdict() {
  if echo "$1" | grep -qE " dev $3( |\$)"; then echo still
  elif echo "$1" | grep -qE "^default dev wgc$2( |\$)"; then echo gone
  else echo unread; fi
}
# GUARD-no91: with rule 91 gone, route_of must show the device going out: the WAN, or a tunnel.
no91_verdict() { case "$1" in WAN|wgc[0-9]) echo out ;; BLOCKED) echo refused ;; *) echo other ;; esac; }
# GUARD-merlin-start: the guard's rules after a tunnel start must be exactly the ones before.
merlin_back_verdict() { if [ -z "$1" ]; then echo unchecked; elif [ "$1" = "$2" ]; then echo back; else echo missing; fi; }
# HOLD-refuses (ID-636): $1 whether the guard's raw rule is in place (present or absent), $2 the connections to
# the held address that left with a source that is not a tunnel's or the LAN's. Held only with the rule in and
# nothing out; a count that isn't a number is not read as zero.
hold_verdict() { case "$1:$2" in present:0) echo held ;; present:[0-9]*) echo leaked ;; absent:*) echo norule ;; *) echo unread ;; esac; }
# HOLD-*: $1 the source of a connection to the held address, $2 the addresses of the WireGuard interfaces, space
# separated. A tunnel's source is exactly one of those: a `10.` prefix is no proof, because behind a phone's
# carrier NAT the WAN address is 10.x too, and every leak was counted as none (ID-722).
hold_source_verdict() { case " $2 " in *" $1 "*) echo tunnel; return ;; esac; case "$1" in 192.168.*) echo lan ;; *) echo wan ;; esac; }
# HOLD-control: with the rule off, the same probe must leave by the WAN, or the check could not see a leak.
# CARRIER-*: where a stand-in address goes under the user's choice of what carries the router's lookups (ID-594). Carried is
# exactly `dev <the chosen tunnel>`; refused is the kernel's own refusal; a route by any other interface, the WAN's, is a leak.
carrier_via_verdict() { case "$1" in *" dev $2 "*|*" dev $2") echo carried ;; *) echo other ;; esac; }
carrier_down_verdict() { case "$1" in *nreachable*|*rohibit*|*denied*) echo refused ;; *" dev wgc"*) echo tunnel ;; *" dev "*) echo leaked ;; *) echo other ;; esac; }
# SRV-*: where a LAN device's reply to a VPN server's client goes (ID-815). Only that server's own device is right.
srv_verdict() { case "$1" in *" dev $2 "*|*" dev $2") echo server ;; *) echo other ;; esac; }
# PINNED-*: where a pinned device could go at one moment (ID-936): $1 route_of's answer, $2 its slot, $3 how many of the
# filter's two rules for it are in the firewall. Its own tunnel or refused is held by the guard's rules. The firmware
# deletes every rule as the WAN comes up, so for a moment the route is the WAN, and then both filter rules have to be there:
# they drop its TCP and UDP out of the WAN, and only there, so another tunnel is open whatever the filter holds.
pin_verdict() {
  case "$1:$3" in
    "wgc$2":*|BLOCKED:*) echo held ;;
    WAN:2) echo filtered ;;
    :*) echo unread ;;
    *) echo open ;;
  esac
}
# SETUP-*: $1 the packets counted to the DoH server, $2 how often the counting rules were wiped meanwhile. None counted
# while a rule was missing isn't "none were sent": they may have gone before it was back (ID-936).
doh_count_verdict() { case "$1:$2" in 0:0) echo none ;; 0:[0-9]*) echo unsettled ;; [1-9]*:[0-9]*) echo counted ;; *) echo unread ;; esac; }
hold_seen_verdict() { case "$1" in ''|*[!0-9]*|0) echo blind ;; *) echo leak ;; esac; }
# TAKEOVER-merlin (ID-652): $1 `ip route get` for the held address, $2 the interface it must use. Only that one:
# the WAN, another tunnel, or a refusal is each named, never read as the right one.
takeover_verdict() {
  case "$1" in
    *" dev $2"|*" dev $2 "*) echo right ;;
    *RTNETLINK*|*unreachable*|*prohibit*) echo refused ;;
    *" dev wgc"[0-9]*) echo other ;;
    *) echo wan ;;
  esac
}
# ---- end of verdicts

# ---- 1. TLS: curl refuses bad certificates, and honours --cacert --------------------------------
T=20
bounded curl -s -o /dev/null --max-time 15 https://example.com/
[ "$RC" = 0 ] && pass TLS-0 "control: a good certificate is accepted" || fail TLS-0 "control: a good certificate is accepted" "rc=$RC"
for U in self-signed expired wrong.host; do
  bounded curl -s -o /dev/null --max-time 15 "https://$U.badssl.com/"
  # 28 and 7 are "no answer", not a verdict on the certificate: one more try, then say so.
  case "$RC" in 7|28) sleep 3; bounded curl -s -o /dev/null --max-time 15 "https://$U.badssl.com/" ;; esac
  case "$(tls_verdict "$RC")" in
    refused) pass "TLS-$U" "curl refuses a $U certificate" ;;
    unanswered) info "TLS-$U" "badssl.com did not answer, or failed the handshake before the certificate (rc=$RC); not checked" ;;
    *) fail "TLS-$U" "curl refuses a $U certificate" "rc=$RC" ;;
  esac
done
if [ -f "$D/pia_ca.rsa.4096.crt" ]; then
  bounded curl -s -o /dev/null --max-time 15 --cacert "$D/pia_ca.rsa.4096.crt" https://www.privateinternetaccess.com/
  case "$RC" in 51|60) pass TLS-pin "--cacert holds addKey to PIA's CA: PIA's website is refused" ;; *) fail TLS-pin "--cacert holds addKey to PIA's CA" "rc=$RC" ;; esac
else
  info TLS-pin "no cached PIA CA yet; skipped"
fi
# The watchdog's TLS floor: --tlsv1.2 refuses a server that offers only TLS 1.1.
bounded curl -s -o /dev/null --max-time 15 --tlsv1.2 https://tls-v1-1.badssl.com:1011/
# Only curl's TLS handshake failure (35) is the refusal; a name or connection failure is no answer.
case "$RC" in
  0) fail TLS-floor "--tlsv1.2 refuses a TLS 1.1 server" "it connected" ;;
  35) pass TLS-floor "--tlsv1.2 refuses a TLS 1.1 server (rc=35, the handshake)" ;;
  *) info TLS-floor "tls-v1-1.badssl.com did not answer the TLS question (rc=$RC); not checked" ;;
esac
# The platform fact the watchdog's own DoH exists for. INFO, not PASS: it is ASUS's behaviour.
bounded curl -s -o /dev/null --max-time 15 --doh-url https://nothing.invalid/dns-query --resolve nothing.invalid:443:127.0.0.1 https://example.com/
[ "$RC" = 0 ] && info DOH-0 "curl still ignores --doh-url (a dead DoH server made no difference)" || info DOH-0 "curl now honours --doh-url (rc=$RC): the watchdog's own lookups are still what it uses"

# ---- 1b. PIA's server list: only a list carrying PIA's signature is used (ID-325) ---------------
# The deployed watchdog's own check, lifted out of it, run on PIA's list as it arrives today and on
# copies of it broken on purpose. The control: today's list must pass, or a check that refuses
# everything would pass the rest.
W0="$(for S in "$D"/watchdog_wgc*.sh; do [ -f "$S" ] && echo "$S" && break; done)"
SLDIR=/tmp/check-claims-sig
rm -rf "$SLDIR"; mkdir -p "$SLDIR"
# The edit a tampered list gets here and in section 8: one region moved to a country it isn't in,
# the exposure the check exists for. The signature is left as it was.
cat > "$SLDIR/tamper.sh" <<'TAMPEREOF'
sed '1s/"country":"\([A-Z][A-Z]\)"/"country":"ZZ"/' "$TMPSRVRAW" > "$TMPSRVRAW.new" && mv "$TMPSRVRAW.new" "$TMPSRVRAW" # check-claims: tampered on purpose
TAMPEREOF
if [ -z "$W0" ]; then
  info SIGLIST "no watchdog deployed; not checked"
elif ! grep -q '^list_verified()' "$W0"; then
  info SIGLIST "the deployed watchdog has no signature check (it is from before build 497): SAVE & DEPLOY it again"
else
  sed -n '/^list_key()/,/^}$/p; /^list_verified()/,/^}$/p' "$W0" > "$SLDIR/fn.sh"
  # shellcheck disable=SC2034 # read by the watchdog's own code in fn.sh
  { SLKEY="$SLDIR/key.pem"; SLDATA="$SLDIR/data"; SLSIG="$SLDIR/sig"; }
  . "$SLDIR/fn.sh"
  T=30; bounded curl -s --fail --max-time 25 -o "$SLDIR/list" https://serverlist.piaservers.net/vpninfo/servers/v6
  if [ "$RC" != 0 ]; then
    info SIGLIST "PIA's server list did not download (rc=$RC); not checked"
  elif ! list_verified "$SLDIR/list"; then
    fail SIGLIST-0 "control: PIA's list as it arrives today passes the deployed watchdog's check" "it failed, so every rebuild is falling back or refused: has PIA changed its key, or how it signs the list?"
  else
    pass SIGLIST-0 "control: PIA's list as it arrives today passes the deployed watchdog's check ($(wc -c < "$SLDIR/list" | tr -d ' ') bytes)"
    cp "$SLDIR/list" "$SLDIR/moved"
    # shellcheck disable=SC2034 # read by tamper.sh
    TMPSRVRAW="$SLDIR/moved"; . "$SLDIR/tamper.sh"
    if ! grep -q '"country":"ZZ"' "$SLDIR/moved"; then
      info SIGLIST-moved "today's list has no country to change; not checked"
    elif list_verified "$SLDIR/moved"; then
      fail SIGLIST-moved "a list with one region moved to another country is refused" "it passed"
    else
      pass SIGLIST-moved "a list with one region moved to another country is refused"
    fi
    head -1 "$SLDIR/list" > "$SLDIR/nosig"
    list_verified "$SLDIR/nosig" && fail SIGLIST-nosig "a list with its signature taken off is refused" "it passed" || pass SIGLIST-nosig "a list with its signature taken off is refused"
  fi
  # The router's kept list is what a list that fails falls back on, so it must pass too.
  if [ ! -f "$D/pia_servers_verified.txt" ]; then
    info SIGLIST-kept "no list kept yet: the next rebuild whose list passes keeps one"
  elif list_verified "$D/pia_servers_verified.txt"; then
    pass SIGLIST-kept "the router's kept list passes the check (kept $(cat "$D/pia_servers_verified.date" 2>/dev/null || echo 'on an unknown date'))"
  else
    fail SIGLIST-kept "the router's kept list passes the check" "it fails, so a list that fails would be refused outright"
  fi
fi
# Only tamper.sh is needed from here on; the lists are 175 KB each, in RAM.
rm -f "$SLDIR/list" "$SLDIR/moved" "$SLDIR/nosig" "$SLDIR/data" "$SLDIR/sig" "$SLDIR/key.pem"

# ---- 1b2. PIA's CA certificate: only the one the app carries is used (ID-927) --------------------
# The deployed watchdog's own check, lifted out of it, on three files: another authority's certificate, PIA's with that
# one added (curl would trust both), and PIA's own. The router's copy is left alone.
CAT=/tmp/check-claims-catest.crt
other_ca() { sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p;/END CERTIFICATE/q' /etc/ssl/certs/ca-certificates.crt; }
if [ -z "$W0" ]; then
  info CA-pin "no watchdog deployed; not checked"
elif ! grep -q '^ca_ready()' "$W0"; then
  fail CA-pin "only PIA's CA certificate is used" "the deployed watchdog does not compare it (it is from before build 617): update it"
else
  sed -n '/^CASUM=/p; /^ca_is_pias()/p; /^ca_ready()/,/^}$/p' "$W0" > /tmp/check-claims-ca.sh
  # $1 a file to put in the CA's place, $2 "off" to take the comparison out. Prints what the script did with it.
  ca_try() {
    ( . /tmp/check-claims-ca.sh
      log() { echo "log: $1"; }
      # shellcheck disable=SC2034 # read by the watchdog's own code sourced above
      CACERT="$CAT"
      [ "$2" = off ] && ca_is_pias() { return 0; }
      cat "$1" > "$CAT"
      ca_ready || echo refused
      [ "$(openssl dgst -sha256 "$CAT" | sed 's/.*= *//')" = "$CASUM" ] && echo pias || echo other )
  }
  other_ca > /tmp/check-claims-other.crt
  cat "$D/pia_ca.rsa.4096.crt" /tmp/check-claims-other.crt > /tmp/check-claims-two.crt 2>/dev/null
  for K in other two; do
    R="$(ca_try "/tmp/check-claims-$K.crt" | tr '\n' ' ')"
    case "$R" in
      "log: PIA's CA certificate on the router was not the one the app carries, and has been replaced pias ") pass "CA-pin-$K" "a CA file that is not PIA's alone is replaced with PIA's, and logged" ;;
      *) fail "CA-pin-$K" "a CA file that is not PIA's alone is replaced with PIA's, and logged" "$R" ;;
    esac
  done
  R="$(ca_try /tmp/check-claims-other.crt off | tr '\n' ' ')"
  [ "$R" = "other " ] && pass CA-pin-off "control: with the comparison taken out, another CA is used as it is, so CA-pin can tell" || fail CA-pin-off "control: with the comparison taken out, another CA is used as it is" "$R"
  rm -f /tmp/check-claims-ca.sh /tmp/check-claims-other.crt /tmp/check-claims-two.crt "$CAT" "$CAT.new"
fi

# ---- 1c0. Only root can change the app's files (ID-925) -----------------------------------------
# On 2026-12-19 the folder was 777 and so were the watchdogs, which root runs every few minutes, so a service that runs
# as nobody could have replaced one. Each is read with ls, the folder included. A stand-in folder, open in each of the two
# ways, must be caught.
open_to_others() {  # $1 a folder: prints what in it, and itself, a process other than root could change
  case "$(ls -ld "$1")" in d????-??-*) ;; *) echo "the folder" ;; esac
  for F in "$1"/*; do
    [ -f "$F" ] || continue
    case "$(ls -ld "$F")" in -????-??-*) ;; *) echo "${F##*/}" ;; esac
  done
}
R="$(open_to_others "$D" | tr '\n' ' ')"
# shellcheck disable=SC2010 # a count of names, none of which is used
[ -z "$R" ] && pass FILES-modes "only root can change the app's folder and the $(ls "$D" | grep -c .) files in it" || fail FILES-modes "only root can change the app's folder and files" "open to others: $R"
mkdir -p /tmp/check-claims-modes/d; echo x > /tmp/check-claims-modes/d/f
chmod 755 /tmp/check-claims-modes/d; chmod 777 /tmp/check-claims-modes/d/f; R="$(open_to_others /tmp/check-claims-modes/d)"
chmod 777 /tmp/check-claims-modes/d; chmod 700 /tmp/check-claims-modes/d/f; R="$R/$(open_to_others /tmp/check-claims-modes/d)"
[ "$R" = "f/the folder" ] && pass FILES-modes-off "control: an open file and an open folder are each caught" || fail FILES-modes-off "control: an open file and an open folder are each caught" "$R"
rm -rf /tmp/check-claims-modes

# ---- 1c. The scripts on the router are whole (ID-484, ID-486) -----------------------------------
# On 2026-10-29 an update left watchdog_wgc5.sh cut short at 7,940 bytes, and it failed silently for
# a day. Each watchdog script from build 554 on, and guard.sh, ends with its own last line, which it
# checks for itself before anything else. The same test on a copy cut where that one was must call it
# damaged, or this check could not tell. And every scheduled watchdog must have its script.
whole() { [ "$(tail -n 1 "$1" 2>/dev/null)" = "# end of $2" ]; }
for S in "$D"/watchdog_wgc?.sh "$D/guard.sh"; do
  [ -f "$S" ] || continue
  N="$(basename "$S")"
  B="$(sed -n 2p "$S" | sed -n 's/.* build \([0-9]*\);.*/\1/p')"
  if [ "${B:-0}" -lt 554 ]; then
    info "WHOLE-$N" "$N is from build ${B:-unknown}, before scripts ended with a line to check: update it"
    continue
  fi
  if whole "$S" "$N"; then
    pass "WHOLE-$N" "$N ends with its last line"
  else
    fail "WHOLE-$N" "$N ends with its last line" "$(wc -c < "$S" | tr -d ' ') bytes, last line: $(tail -n 1 "$S" | cut -c1-60)"
  fi
  dd if="$S" of=/tmp/check-claims.cut bs=7940 count=1 2>/dev/null
  if whole /tmp/check-claims.cut "$N"; then
    fail "WHOLE-$N-cut" "the check sees $N cut short" "a copy cut to 7940 bytes passed"
  else
    pass "WHOLE-$N-cut" "the check sees $N cut short at 7940 bytes"
  fi
  rm -f /tmp/check-claims.cut
done
# The schedules as they were before this run paused them.
SCHED="$({ cru l; cat "$CRUSAVE" 2>/dev/null; } | grep -o 'watchdog_wgc[1-5]#' | sort -u)"
for S in 1 2 3 4 5; do
  echo "$SCHED" | grep -q "^watchdog_wgc$S#" || continue
  if [ -f "$D/watchdog_wgc$S.sh" ]; then
    pass "SCHED-wgc$S" "wgc$S's watchdog is scheduled and its script is there"
  else
    fail "SCHED-wgc$S" "wgc$S's watchdog is scheduled and its script is there" "the script is missing"
  fi
done

# ---- 1d. A script error is reported (ID-485) ---------------------------------------------------
# An error a finished run left behind, reported by the next run as a red ERROR line, once. Run on a
# watchdog whose tunnel is answering, so the run checks and rebuilds nothing, with its alerts off for
# the run so nobody is emailed; the restore puts them back. Then the same error again, with a copy of
# the script whose report is taken out: the check must find nothing, or it could not tell.
if [ "$MODE" != dry ]; then
  ES=""
  for S in 1 2 3 4 5; do whole "$D/watchdog_wgc$S.sh" "watchdog_wgc$S.sh" && handshake "wgc$S" && { ES=$S; break; }; done
  if [ -z "$ES" ]; then
    info "ERRREPORT" "no build 554 or later watchdog with its tunnel answering: not checked"
  else
    E0="$(nvram get "wgc${ES}_wd_email_enabled")"
    printf 'nvram set %s=%s\n' "wgc${ES}_wd_email_enabled" "'$E0'" >> "$RESTORE"
    nvram set "wgc${ES}_wd_email_enabled=0"
    EF="/tmp/watchdog_wgc$ES.err.4194999"
    EMSG="check-claims test error $$"
    echo "$EMSG" > "$EF"
    SL0="$(wc -l < /tmp/syslog.log 2>/dev/null)"
    T=120; bounded /bin/sh "$D/watchdog_wgc$ES.sh" foreground
    NEWLOG="$(tail -n +"$((${SL0:-0} + 1))" /tmp/syslog.log 2>/dev/null)"
    if echo "$NEWLOG" | grep -qF "wgc$ES: ERROR: This watchdog's last run reported a script error: [$EMSG]" && [ ! -f "$EF" ]; then
      pass "ERRREPORT" "an error a run left behind is reported red by wgc$ES's next run, and its file goes"
    else
      fail "ERRREPORT" "an error a run left behind is reported by the next run" "rc=$RC file_left=$([ -f "$EF" ] && echo yes || echo no)"
    fi
    echo "$EMSG" > "$EF"
    sed 's#^for EF in /tmp/watchdog_#for EF in /nonexistent/watchdog_#' "$D/watchdog_wgc$ES.sh" > /tmp/check-claims-noreport.sh
    SL0="$(wc -l < /tmp/syslog.log 2>/dev/null)"
    T=120; bounded /bin/sh /tmp/check-claims-noreport.sh foreground
    if tail -n +"$((${SL0:-0} + 1))" /tmp/syslog.log 2>/dev/null | grep -qF "[$EMSG]"; then
      fail "ERRREPORT-off" "with the report taken out of a copy, the check finds none" "it found one"
    else
      pass "ERRREPORT-off" "with the report taken out of a copy, the check finds none: it can tell"
    fi
    rm -f "$EF" /tmp/check-claims-noreport.sh
    nvram set "wgc${ES}_wd_email_enabled=$E0"
  fi
fi

# ---- 1e. A WAN outage is written down, and a healthy check clears it (ID-887) --------------------
# A run with no internet can send no email, so it leaves a file for the next alert to read. Made here
# with a copy of a watchdog whose interface check fails and whose WAN pings go to an address that
# answers nothing (192.0.2.0/24 is reserved for documentation), alerts off for the run, so nothing
# is rebuilt, emailed or put on the ladder. Then the real script, its tunnel answering, must clear
# the file. And a copy with the write taken out must leave none, or this could not tell.
if [ "$MODE" != dry ]; then
  WS=""
  for S in 1 2 3 4 5; do whole "$D/watchdog_wgc$S.sh" "watchdog_wgc$S.sh" && handshake "wgc$S" && grep -q 'WANDOWNFILE' "$D/watchdog_wgc$S.sh" && { WS=$S; break; }; done
  if [ -z "$WS" ]; then
    info "WANFILE" "no watchdog with the WAN outage file and its tunnel answering: not checked"
  else
    E0="$(nvram get "wgc${WS}_wd_email_enabled")"
    printf 'nvram set %s=%s\n' "wgc${WS}_wd_email_enabled" "'$E0'" >> "$RESTORE"
    nvram set "wgc${WS}_wd_email_enabled=0"
    WF="/tmp/watchdog_wan_down_wgc$WS"
    rm -f "$WF"
    sed -e 's#^PRIMARY_IP=.*#PRIMARY_IP="192.0.2.1"#' -e 's#^SECONDARY_IP=.*#SECONDARY_IP="192.0.2.2"#' \
        -e 's#grep -q " \$IFACE:"#grep -q " check-claims-absent:"#' "$D/watchdog_wgc$WS.sh" > /tmp/check-claims-wan.sh
    T=120; bounded /bin/sh /tmp/check-claims-wan.sh foreground
    T=120; bounded /bin/sh /tmp/check-claims-wan.sh foreground
    if [ -f "$WF" ] && [ "$(sed -n 3p "$WF")" = 2 ] && [ "$(sed -n 1p "$WF")" -le "$(sed -n 2p "$WF")" ]; then
      pass "WANFILE" "two checks with no internet leave wgc$WS's outage file: first, latest and a count of 2"
    else
      fail "WANFILE" "two checks with no internet leave wgc$WS's outage file" "file=$([ -f "$WF" ] && tr '\n' ' ' < "$WF" || echo none)"
    fi
    T=120; bounded /bin/sh "$D/watchdog_wgc$WS.sh" foreground
    if [ ! -f "$WF" ]; then
      pass "WANFILE-clear" "a healthy check clears the outage file"
    else
      fail "WANFILE-clear" "a healthy check clears the outage file" "still there: $(tr '\n' ' ' < "$WF")"
    fi
    sed -e 's#^\( *\)printf .%s.n%s.n%s.n. "\$WANF" "\$WANNOW" .*WANDOWNFILE"$#\1:#' /tmp/check-claims-wan.sh > /tmp/check-claims-wan-off.sh
    T=120; bounded /bin/sh /tmp/check-claims-wan-off.sh foreground
    if [ -f "$WF" ]; then
      fail "WANFILE-off" "with the write taken out of a copy, no file is left" "a file was left"
    else
      pass "WANFILE-off" "with the write taken out of a copy, no file is left: it can tell"
    fi
    rm -f "$WF" /tmp/check-claims-wan.sh /tmp/check-claims-wan-off.sh "/tmp/watchdog_first_fail_wgc$WS"
    nvram set "wgc${WS}_wd_email_enabled=$E0"
  fi
fi

# ---- 2. Mail: certificate names are checked ----------------------------------------------------
M="$D/mailsend-go"
SH="$(nvram get wgc1_wd_smtp_server)"; SP="${SH##*:}"; SH="${SH%%:*}"; [ -n "$SH" ] || SH=smtp.gmail.com
[ -n "$SP" ] && [ "$SP" != "$SH" ] || SP=465
SIP="$(nslookup "$SH" 2>/dev/null | awk '/^Address/ && $3 ~ /^[0-9.]+$/ {print $3}' | tail -1)"
if [ "$FW" = merlin ]; then
  # Merlin's sendmail hands the connection to openssl, as the watchdog's $SMTPCONN does (ID-310):
  # the name must be refused when it's wrong, or any publicly trusted certificate would do.
  T=25
  smtp_tls() { echo QUIT | openssl s_client -quiet -tls1_3 -CAfile /etc/ssl/certs/ca-certificates.crt -verify_return_error -connect "$SH:$SP" -servername "$SH" -verify_hostname "$1"; }
  bounded smtp_tls wrong.example.com
  WRC="$RC"; WLOG="$(cat "$LOG" 2>/dev/null)"
  bounded smtp_tls "$SH"
  case "$RC:$WRC" in
    0:0) fail MAIL-name "openssl refuses a certificate for the wrong name" "it accepted wrong.example.com" ;;
    0:143) info MAIL-name "the wrong-name connection hung; not checked" ;;
    # Refused for the name, in openssl's own words: not for any other reason the connection could fail (ID-580).
    0:*) echo "$WLOG" | grep -qiE 'hostname mismatch|num=62' \
           && pass MAIL-name "openssl, as Merlin's mail uses it, refuses a certificate for the wrong name (rc=$WRC)" \
           || fail MAIL-name "openssl refuses a certificate for the wrong name, saying so" "it failed (rc=$WRC) without naming a hostname mismatch" ;;
    *) info MAIL-name "$SH:$SP did not complete TLS for the right name either (rc=$RC); not checked" ;;
  esac
  [ "$RC" = 0 ] && pass MAIL-0 "control: the right name is accepted"
  for S in "$D"/watchdog_wgc*.sh; do
    [ -f "$S" ] || continue
    grep -q -- '-verify_return_error $SMTPCONN' "$S" && grep -q -- '-verify_hostname $SMTP_HOST' "$S" && pass "MAIL-script" "$(basename "$S") sends naming the server" || fail "MAIL-script" "$(basename "$S") sends naming the server" "missing"
  done
elif [ -x "$M" ] && [ -n "$SIP" ]; then
  T=25
  bounded "$M" -ssl -verifyCert -smtp "$SIP" -port 465 -f check@example.com -t check@example.com -sub check body -msg check auth -user check -pass check
  grep -q x509 "$LOG" && pass MAIL-name "mailsend-go -verifyCert refuses a certificate for the wrong name" || fail MAIL-name "mailsend-go -verifyCert refuses a certificate for the wrong name" "$(head -c 100 "$LOG")"
  bounded "$M" -ssl -smtp "$SIP" -port 465 -f check@example.com -t check@example.com -sub check body -msg check auth -user check -pass check
  grep -q 535 "$LOG" && pass MAIL-0 "control: without -verifyCert the same connection reaches the login" || info MAIL-0 "control did not reach the login: $(head -c 100 "$LOG")"
else
  info MAIL-name "no mailsend-go or SMTP address; skipped"
fi
[ "$FW" = stock ] && for S in "$D"/watchdog_wgc*.sh; do
  [ -f "$S" ] || continue
  grep -q -- '-verifyCert' "$S" && pass "MAIL-script" "$(basename "$S") sends with -verifyCert" || fail "MAIL-script" "$(basename "$S") sends with -verifyCert" "missing"
done

# ---- 3. The guard, per pinned device, from the kernel -------------------------------------------
# From build 491 (ID-364): rule 90 sends a pinned device to the guard's own table for its tunnel,
# 200 + slot, which holds the tunnel's default and the router's local routes and never a route out
# of the WAN, and rule 91 blackholes whatever that table can't route. Nothing runs the guard on a
# timer: the boot hook asks for a run on every firewall-start, 10 s after the last call of a burst.
#
# Pinned devices as ip>table>slot, the slot "other" for another kind of VPN, which the guard leaves
# alone, and "gone" for a profile that no longer exists, whose devices get rule 91 alone (ID-346).
# Worked out here rather than borrowed from guard.sh, so a fault there can't empty the list this
# checks and pass it.
pins() {
  PS=" $(nvram get vpnc_clientlist | tr '<' '\n' | awk -F'>' '$7 != "" {k = "other"; if ($2 == "WireGuard" && $3 != "") k = $3; printf "%s:%s ", $7, k}')"
  nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' -v s="$PS" '$1 == "1" && $2 != "" && $4 != "" && $4 != "0" {
    k = "gone"; n = split(s, p, " "); for (i = 1; i <= n; i++) { split(p[i], q, ":"); if (q[1] == $4) k = q[2] }
    print $2 ">" $4 ">" k }'
}
# The ones the guard holds: pinned to a WireGuard profile, or to one that no longer exists.
gpins() { pins | grep -v '>other$'; }
# Where the kernel sends a device's traffic for an address: wgcN, WAN, BLOCKED, or what it said.
route_of() {
  RO="$(ip route get "$2" from "$1" iif br0 2>&1 | head -1)"
  case "$RO" in
    *RTNETLINK*|*unreachable*|*prohibit*|*blackhole*) echo BLOCKED ;;
    *" dev wgc"[0-9]*) echo "$RO" | sed 's/.* dev \(wgc[0-9]\).*/\1/' ;;
    *" dev $WAN "*|*" dev $WAN") echo WAN ;;
    *) echo "$RO" | tr ' ' '_' ;;
  esac
}
# Every address main sends out of the WAN by more than its default - the gateway, the WAN subnet,
# the router's own DNS servers (ID-347) - and a public one: where a pinned device would leak.
leak_targets() {
  echo 1.1.1.1
  ip route show table main | awk -v w="$WAN" '$1 != "default" {for (i = 2; i < NF; i++) if ($i == "dev" && $(i + 1) == w) {print $1; next}}'
}
# Waits for a guard run the router's events have asked for, while one is pending or running, so a
# check reads what that run leaves rather than racing it. At most 40 s.
guard_settle() {
  GW=0
  while [ "$GW" -lt 40 ]; do
    GP="$(cat /tmp/cfg-pia-wg-guard.next 2>/dev/null)"
    { [ -n "$GP" ] && grep -q guard.sh "/proc/$GP/cmdline" 2>/dev/null; } || [ -d /tmp/cfg-pia-wg-guard.lock ] || return 0
    sleep 1; GW=$((GW + 1))
  done
}
# Its own variable names throughout: shell variables are global, and reusing IP here once pointed
# the caller's repair check at the wrong device.
guard_check() {
  tag="$1"; GN=0; BAD=""
  GRULES="$(ip rule show)"; GUP="$(ip -o link show up)"; GTGT="$(leak_targets)"
  for GE in $(gpins); do
    GIP="${GE%%>*}"; GSL="${GE##*>}"; GN=$((GN + 1))
    G90="$(echo "$GRULES" | grep -c "^90:.*from $GIP ")"
    [ "$(echo "$GRULES" | grep -c "^91:.*from $GIP blackhole")" = 1 ] || BAD="$BAD $GIP:no91"
    echo "$GRULES" | grep -qE "^8[89]:.*from $GIP " && BAD="$BAD $GIP:old88-89"
    if [ "$GSL" = gone ]; then
      [ "$G90" = 0 ] || BAD="$BAD $GIP:90-for-a-deleted-profile"
      GUPIF=0
    else
      { [ "$G90" = 1 ] && echo "$GRULES" | grep -qE "^90:.*from $GIP lookup $((200 + GSL))( |\$)"; } || BAD="$BAD $GIP:no90-to-$((200 + GSL))"
      GUPIF="$(echo "$GUP" | grep -c " wgc$GSL:")"
    fi
    for GX in $GTGT; do
      GX1="${GX%/*}"
      # A subnet's own address is a broadcast address the kernel answers from its local table
      # before any rule, so ask about a host inside it instead: the network address plus two.
      case "$GX" in */*) GL="${GX1##*.}"; GX1="${GX1%.*}.$((GL + 2))" ;; esac
      GR="$(route_of "$GIP" "$GX1")"
      case "$GR:$GUPIF" in
        "wgc$GSL:1" | BLOCKED:0) ;;
        BLOCKED:1) BAD="$BAD $GIP>$GX1:blocked-while-wgc$GSL-up" ;;
        *) BAD="$BAD $GIP>$GX1:$GR" ;;
      esac
    done
  done
  # The guard's tables: the tunnel's default and the router's local routes, and nothing else.
  for GSL in $(gpins | awk -F'>' '$3 ~ /^[0-9]+$/ {print $3}' | sort -u); do
    GX="$(ip route show table $((200 + GSL)) 2>/dev/null | grep -vE "^default dev wgc$GSL( |\$)" | grep -vE ' dev (br|lo|wgs|tun)[0-9.]*( |$)' | head -1)"
    [ -n "$GX" ] || GX="$(ip route show table $((200 + GSL)) 2>/dev/null | grep -E '^(default|[0-9.]+/[0-7]) .*dev tun[0-9]' | head -1)"
    [ -z "$GX" ] || BAD="$BAD table$((200 + GSL)):$(echo "$GX" | tr ' ' '_')"
  done
  N="$GN"
  if [ "$2" = expect-broken ]; then
    # The negative control: with the guard broken on purpose, this check must see it.
    [ -n "$BAD" ] && pass "GUARD-$tag" "the check sees a guard broken on purpose: $(echo "$BAD" | cut -c1-100)" || fail "GUARD-$tag" "the check sees a broken guard" "it saw nothing wrong"
    return
  fi
  [ -z "$BAD" ] && pass "GUARD-$tag" "$N pinned device(s): both rules held, no WAN route in the guard's tables, every address through the device's tunnel or refused" || fail "GUARD-$tag" "the guard" "$(echo "$BAD" | cut -c1-300)"
}
[ "$FW" = stock ] && { guard_settle; guard_check now; }
# The second layer (ID-348): each pinned device's TCP and UDP out of the WAN are dropped by the
# router's own Network Services Filter, read from the firewall itself, not the settings.
filter_check() {
  FRULES="$(iptables -S FORWARD)"; FN=0; FMISS=""
  for FE in $(gpins); do
    FIP="${FE%%>*}"; FN=$((FN + 1))
    for FP in tcp udp; do
      echo "$FRULES" | grep -qE -- "-s $(echo "$FIP" | sed 's/[.]/[.]/g')/32 -i br0 -o $WAN -p $FP -j DROP" || FMISS="$FMISS $FIP/$FP"
    done
  done
  [ "$FN" = 0 ] && return
  if [ "$2" = expect-broken ]; then
    [ -n "$FMISS" ] && pass "FILTER-$1" "the check sees a filter broken on purpose:$(echo "$FMISS" | cut -c1-100)" || fail "FILTER-$1" "the check sees a broken filter" "it saw nothing missing"
    return
  fi
  if [ "$(nvram get fw_lw_enable_x)" = 1 ] && [ -z "$FMISS" ]; then
    pass "FILTER-$1" "$FN pinned device(s): the router's firewall drops their TCP and UDP out of the WAN"
  else
    fail "FILTER-$1" "the Network Services Filter" "enabled=$(nvram get fw_lw_enable_x) missing:$(echo "$FMISS" | cut -c1-200)"
  fi
}
[ "$FW" = stock ] && filter_check now
# A pinned device through a change that rebuilds the router's network, several times a second (ID-936): at every moment the
# guard's rules or the filter must hold it. Once a second was too slow: measured 2026-12-19, a WAN restart deletes the
# guard's rules for about 12 s, and the route is the WAN for 1.4 s of them. $1 starts or ends the watch, $2 the check's name.
PINE="$(gpins 2>/dev/null | awk -F'>' '$3 ~ /^[0-9]+$/' | head -1)"; PINIP="${PINE%%>*}"; PINSL="${PINE##*>}"
pin_sample() { echo "$(route_of "$PINIP" 1.1.1.1) $(iptables -S FORWARD 2>/dev/null | grep -cE -- "-s $(echo "$PINIP" | sed 's/[.]/[.]/g')/32 -i br0 -o $WAN -p (tcp|udp) -j DROP")"; }
pin_watch() {
  [ "$FW" = stock ] && [ -n "$PINIP" ] || return 0
  if [ "$1" = start ]; then
    rm -f /tmp/check-claims.pinstop; : > /tmp/check-claims.pin
    ( while [ ! -f /tmp/check-claims.pinstop ]; do pin_sample >> /tmp/check-claims.pin; usleep 100000; done ) & PINPID=$!
    return 0
  fi
  : > /tmp/check-claims.pinstop; wait "$PINPID" 2>/dev/null
  PW=0; PWOPEN=0; PWFIL=0; PWWHERE=""
  while read -r PR PF; do
    PW=$((PW + 1))
    case "$(pin_verdict "$PR" "$PINSL" "$PF")" in
      held) ;;
      filtered) PWFIL=$((PWFIL + 1)) ;;
      *) PWOPEN=$((PWOPEN + 1)); PWWHERE="$PR with $PF filter rules" ;;
    esac
  done < /tmp/check-claims.pin
  rm -f /tmp/check-claims.pin /tmp/check-claims.pinstop
  if [ "$PW" -ge 10 ] && [ "$PWOPEN" = 0 ]; then pass "PINNED-$2" "$PINIP's TCP and UDP went through wgc$PINSL or nowhere in all $PW samples; in $PWFIL the firmware had deleted the guard's rules and the filter held it"
  else fail "PINNED-$2" "$PINIP's TCP and UDP go through wgc$PINSL or nowhere" "$PWOPEN of $PW samples had it going by ${PWWHERE:-nothing read}"; fi
}
if [ "$FW" = stock ] && [ -n "$(gpins)" ]; then
  # Nothing schedules the guard from build 491 (ID-364). Builds 480 to 490 ran it every minute, in the
  # same second as each watchdog tick's own run, and runs a second apart crash asd (ID-361).
  cru l | grep -q '#cfg_pia_wg_guard#' && fail GUARD-cron "nothing schedules the guard" "the per-minute entry of builds 480 to 490 is still there" || pass GUARD-cron "nothing schedules the guard: the router's events run it"
  HK=/opt/etc/init.d/S50downloadmaster
  if grep -q '"firewall-start"' "$HK" 2>/dev/null && grep -q 'guard.sh soon' "$HK" && grep -q 'guard.sh >/dev/null' "$HK" && ! grep -q 'cru a cfg_pia_wg_guard' "$HK"; then
    pass GUARD-boot "the boot hook runs the guard at boot, and asks for a run on every firewall-start"
  else
    fail GUARD-boot "the boot hook" "S50downloadmaster lacks the guard's boot run or its firewall-start call, or still schedules it"
  fi
  # Stock calls the hook on start and firewall-start only while Download Master is enabled.
  DME="$(/usr/sbin/app_get_field.sh downloadmaster Enabled 1 2>/dev/null)"
  [ "$DME" = yes ] && pass GUARD-hook "Download Master is enabled, so stock calls the boot hook" || fail GUARD-hook "Download Master is enabled, so stock calls the boot hook" "app_get_field.sh says \"$DME\""
fi
# The pinned devices' DNS redirects, routed from the devices.
iptables -t nat -S VPN_FUSION 2>/dev/null | awk '{s=""; d=""; for (i = 1; i < NF; i++) {if ($i == "-s") s = $(i + 1); if ($i == "--to-destination") d = $(i + 1)} sub("/32", "", s); if (s != "" && d != "") print s, d}' > /tmp/check-claims.dnat
LEAK=""
PINSNOW="$(pins)"
while read -r S DD; do
  # Its own tunnel, not any tunnel: another one's is the cross-slot DNS found on Merlin (ID-580).
  DSL="$(echo "$PINSNOW" | awk -F'>' -v ip="$S" '$1 == ip {print $3; exit}')"
  [ "$(dns_verdict "$DSL" "$(ip route get "$DD" from "$S" iif br0 2>&1 | head -1)")" = ok ] || LEAK="$LEAK $S>$DD"
done < /tmp/check-claims.dnat
rm -f /tmp/check-claims.dnat
[ "$FW" = merlin ] || { [ -z "$LEAK" ] && pass DNS-pinned "pinned devices' redirected DNS goes through their tunnel, or nowhere" || fail DNS-pinned "pinned devices' DNS" "$LEAK"; }

# ---- 3s. Stock: the router's VPN servers' clients, from the LAN (ID-815) --------------------------
# The guard sends each server's client range through main at 80 (lookup main suppress_prefixlength 0), so a LAN
# device's reply to a client goes by the server's own device even when a tunnel's table lost the client routes, as
# it does at boot and at every server restart (measured on stock 388_24386, 2026-12-03). Asked of the kernel for the
# first device on the LAN: nothing is sent. Every client route main holds on a server's device is checked: wgs for
# WireGuard, tun2 for OpenVPN, ppp other than the WAN for PPTP.
srv_clients() { ip route show table main | awk -v w="$WAN" '$1 != "default" {for (i = 2; i < NF; i++) if ($i == "dev" && $(i + 1) != w && $(i + 1) ~ /^(wgs|tun2|ppp)[0-9]/) {print $1 ">" $(i + 1); break}}'; }
# A LAN address no rule names, so its traffic follows the default connection (ID-1336).
srv_unassigned() {
  SP="$(nvram get lan_ipaddr | sed 's/[.][0-9]*$//')"
  for SH in 253 252 251 250 249 248 247 246 245 244; do
    ip rule show | grep -qF "from $SP.$SH " || { echo "$SP.$SH"; return; }
  done
}
# srv_check [ADDRESS]: asked for the first device on the LAN, or for the address given.
srv_check() {
  SBAD=""; SN=0
  SSRC="${1:-$(ip neigh show dev br0 | awk '$1 ~ /^[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+$/ {print $1; exit}')}"
  [ -n "$SSRC" ] || SSRC="$(nvram get lan_ipaddr | sed 's/[.][0-9]*$/.2/')"
  for SE in $(srv_clients); do
    SD="${SE%>*}"; SV="${SE#*>}"; SN=$((SN + 1))
    # A subnet's own address is answered from the local table before any rule: ask about a host in it.
    case "$SD" in */*) SD1="${SD%/*}"; SD="${SD1%.*}.$((${SD1##*.} + 2))" ;; esac
    SR="$(ip route get "$SD" from "$SSRC" iif br0 2>&1 | head -1)"
    [ "$(srv_verdict "$SR" "$SV")" = server ] || SBAD="$SBAD $SD:$(echo "$SR" | tr ' ' '_')"
  done
}
SN=0
if [ "$FW" = stock ]; then
  srv_check
  if [ "$SN" = 0 ]; then info SRV-1 "no VPN server has a client route in main; not checked"
  elif [ -z "$SBAD" ]; then pass SRV-1 "$SN VPN server client route(s): a LAN device's reply goes by the server's own device"
  else fail SRV-1 "a LAN device's reply to a VPN server's client goes by the server's own device" "$(echo "$SBAD" | cut -c1-300)"; fi
fi

# ---- 3m. Merlin: the kill switch, as the kernel has it ---------------------------------------
# VPN Director's rules send a device to a tunnel's table: `from <ip> lookup wgcN`. The claim the
# watchdog makes is only that the setting is on (ID-326); this measures what it does.
mdevs() { ip rule show | awk -v t="wgc$1" '$NF == t {for (i = 2; i < NF; i++) if ($i == "from" && $(i + 1) != "all") print $(i + 1)}' | sort -u; }
mroute() { ip route get 1.1.1.1 from "${1%/*}" iif br0 2>&1 | head -1; }
if [ "$FW" = merlin ]; then
  for SN in 1 2 3 4 5; do
    [ -n "$(nvram get "wgc${SN}_addr")" ] || continue
    info "KS-wgc$SN" "kill switch setting $(nvram get "wgc${SN}_enforce"), VPN Director devices: $(mdevs "$SN" | tr '\n' ' ')"
  done
fi

# ---- 3m2. Merlin: a routed device's DNS, and the router's DNS servers, through its tunnel -------
# Merlin copies the main table into a tunnel's table as it starts: routes to the router's own DNS
# servers by the WAN, and another tunnel's DNS server routes. Left there, a device sent to the tunnel
# reaches those addresses outside it (ID-574), and its own DNS leaves by another tunnel (ID-572).
# The app's guard tidies them out as each tunnel starts (merlin-guard.sh). Read-only.
mvia() { R="$(ip route get "$1" from "$2" iif br0 2>&1 | head -1)"; case "$R" in *" dev wgc$3"*|*RTNETLINK*|*unreachable*) ;; *) echo "$1 (dev ${R##* dev })" ;; esac; }
if [ "$FW" = merlin ]; then
  RDNS="$( { nvram get wan${WU}_dns; nvram get dnspriv_rulelist | tr '<' '\n' | cut -d'>' -f1; } | tr ' ' '\n' | grep -E '^[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+$' | awk '!s[$0]++' | tr '\n' ' ')"
  for SN in 1 2 3 4 5; do
    handshake "wgc$SN" || continue
    DEV="$(mdevs "$SN" | grep -v / | head -1)"
    [ -n "$DEV" ] || continue
    OUT=""; for A in $RDNS; do OUT="$OUT$(mvia "$A" "$DEV" "$SN") "; done; OUT="$(echo $OUT)"
    [ -z "$OUT" ] && pass "MRL-addrs-wgc$SN" "$DEV reaches the router's DNS servers (${RDNS% }) through wgc$SN, or not at all" || fail "MRL-addrs-wgc$SN" "$DEV reaches the router's DNS servers through wgc$SN" "outside it: $OUT"
    OUT=""; for A in $(nvram get "wgc${SN}_dns" | tr ',' ' '); do OUT="$OUT$(mvia "$A" "$DEV" "$SN") "; done; OUT="$(echo $OUT)"
    [ -z "$OUT" ] && pass "MRL-dns-wgc$SN" "$DEV's DNS servers ($(nvram get "wgc${SN}_dns")) are reached through wgc$SN" || fail "MRL-dns-wgc$SN" "$DEV's DNS servers are reached through wgc$SN" "by another route: $OUT"
  done
fi

# ---- 4. Secrets on flash and in the log -------------------------------------------------------
PW="$(nvram get cfg_pia_wg_password)"; U="$(nvram get cfg_pia_wg_user)"
# The password is searched for from a file, never as an argument, so it isn't in `ps` meanwhile.
# Every copy: curllst rotates to curllst.1 and on, and a rotated copy keeps what curllst once held
# (ID-400).
CLS="$(ls /jffs/curllst /jffs/curllst.[0-9]* 2>/dev/null | tr '\n' ' ')"
if [ -n "$PW" ] && [ -z "$CLS" ]; then
  pass SECRET-curllst "the PIA password is not in /jffs/curllst or a rotated copy (there are none)"
elif [ -n "$PW" ]; then
  ( umask 077; printf '%s\n' "$PW" > /tmp/check-claims.pw )
  HITS=""
  for F in $CLS; do N="$(grep -cFf /tmp/check-claims.pw "$F")"; [ "${N:-0}" = 0 ] || HITS="$HITS ${F##*/}:${N}"; done
  rm -f /tmp/check-claims.pw
  [ -z "$HITS" ] && pass SECRET-curllst "the PIA password is not in $CLS" || fail SECRET-curllst "the PIA password is not in /jffs/curllst or a rotated copy" "line(s) in$HITS"
fi
PW=""
[ -n "$U" ] && { [ "$(grep -cF -- "Requesting PIA token for user $U" /tmp/syslog.log 2>/dev/null)" = 0 ] && pass SECRET-syslog "the watchdog logs no PIA user" || info SECRET-syslog "an older watchdog run logged the PIA user"; }

[ "$MODE" = dry ] && { info DRY "stopping before anything is changed: quick breaks the guard on purpose and stops a tunnel, full adds the DNS setups"; exit "$FAILN"; }

# ---- 3s2. Stock: the VPN servers' rule taken out, as a server restart leaves a tunnel's table (ID-815) --------
# The guard's rules at 80 taken out, and the client routes taken out of the default connection's table, as a boot or a
# server restart leaves it: the check must see the replies go elsewhere, and the guard's next run must put it right.
# Taken out only while the default connection is a tunnel; with the internet as the default nothing changes.
if [ "$FW" = stock ] && [ "$SN" != 0 ]; then
  case "$(nvram get vpnc_default_wan)" in
    ''|0) info SRV-broken "the default connection is the internet, so taking the rule out changes nothing; the check can't be seen to fail here" ;;
    *)
      SRVDT="$(nvram get vpnc_default_wan)"
      SRVSAVED="$(ip route show table "$SRVDT" | grep -E ' dev (wgs|tun2|ppp)[0-9]+( |$)')"
      for C in $(ip rule show | awk '$1 == "80:" && $4 == "to" {print $5}'); do ip rule del from all to "$C" priority 80; done
      echo "$SRVSAVED" | while read -r R; do [ -n "$R" ] && ip route del $R table "$SRVDT"; done
      # Asked for an address that is assigned to nothing: an assigned device goes by the guard's own table, which this doesn't
      # break, so with one first on the LAN nothing was seen to go wrong (2026-12-30, ID-1336).
      srv_check "$(srv_unassigned)"
      [ -n "$SBAD" ] && pass SRV-broken "with the rule out and table $SRVDT short of the client routes, the check sees it:$(echo "$SBAD" | cut -c1-120)" ||
        fail SRV-broken "the check sees the rule taken out" "it saw nothing wrong"
      srv_restore
      srv_check
      [ -z "$SBAD" ] && pass SRV-back "a guard run puts the rule back, and the replies go by the server's device again" ||
        fail SRV-back "a guard run puts the rule back" "$(echo "$SBAD" | cut -c1-300)"
      ;;
  esac
fi

# From here on the router is changed, and put back by the trap.

# ---- 4b. DNS-over-TLS: a lookup through the router sends no plain DNS out of the WAN -------------
# A counting rule (it only counts, and is removed straight after) sees every port-53 packet the
# router itself sends out of the WAN. The control: a plain query straight to a public server must
# be counted, or the rule would prove nothing.
if [ "$(nvram get dnspriv_enable)" = 1 ]; then
  iptables -I OUTPUT -o "$WAN" -p udp --dport 53 -m comment --comment cfgcheck53 -j RETURN 2>/dev/null ||
    iptables -I OUTPUT -o "$WAN" -p udp --dport 53 -j RETURN
  C0="$(iptables -vxnL OUTPUT | awk 'NR > 2 && $3 == "RETURN" && /dpt:53/ {print $1; exit}')"
  nslookup "cfg-check-$$-$(date +%s).example.com" 127.0.0.1 >/dev/null 2>&1
  nslookup "cfg-check2-$$-$(date +%s).example.org" 127.0.0.1 >/dev/null 2>&1
  C1="$(iptables -vxnL OUTPUT | awk 'NR > 2 && $3 == "RETURN" && /dpt:53/ {print $1; exit}')"
  nslookup "cfg-check3-$$.example.net" 198.51.100.53 >/dev/null 2>&1 &
  sleep 3; kill $! 2>/dev/null
  C2="$(iptables -vxnL OUTPUT | awk 'NR > 2 && $3 == "RETURN" && /dpt:53/ {print $1; exit}')"
  iptables -D OUTPUT -o "$WAN" -p udp --dport 53 -m comment --comment cfgcheck53 -j RETURN 2>/dev/null ||
    iptables -D OUTPUT -o "$WAN" -p udp --dport 53 -j RETURN
  if [ "$C2" -le "$C1" ]; then
    fail DNS-DoT "the counting rule sees plain DNS" "a direct query wasn't counted ($C1 -> $C2), so the check proves nothing"
  elif [ "$C1" = "$C0" ]; then
    pass DNS-DoT "with DNS-over-TLS on, two fresh lookups sent no plain DNS out of the WAN (control counted $((C2 - C1)))"
  else
    fail DNS-DoT "no plain DNS out of the WAN with DNS-over-TLS on" "$((C1 - C0)) packet(s) to port 53"
  fi
else
  info DNS-DoT "DNS-over-TLS is off on this router; not checked here (full mode turns it on)"
fi

# ---- 4c. SSH forwarding stays blocked for a restricted key (ID-376, ID-378) -------------------
# The home screen widget's key is installed with no-port-forwarding. This proves that holds: a
# throwaway key is installed twice, once unrestricted (the control, which must open a listener, or
# the check can't fail) and once restricted, each asked to forward a port, and the kernel's own
# /proc/net/tcp is read for the listener - not ambient settings, which a first attempt (2026-10-12)
# read, and which pass whenever nobody happens to be forwarding, so prove nothing.
AKF="$HOME/.ssh/authorized_keys"; TK=/tmp/check-claims-fwd
# The port, and the same port as /proc/net/tcp spells it: upper-case hex, 4 digits. DERIVED, never
# written twice - on 2026-10-12 the hex was hand-typed as 4656 (18006) for port 18022 (4666), so the
# check watched a port nothing was ever going to open. A wrong constant fails like a working protection.
FWDPORT=18022; FWDHEX="$(printf '%04X' "$FWDPORT")"
CLIENT=""; for C in /usr/sbin/dbclient /usr/bin/dbclient /usr/sbin/ssh /usr/bin/ssh; do [ -x "$C" ] && CLIENT="$C" && break; done
# No dry-mode test here: this section installs a key, so it stays below the `dry` exit above.
#
# The client runs from cron, never from this script (ID-378). A client whose key is refused falls
# back to a password and asks for it on the terminal of whoever ran it: on 2026-10-13 that was
# Andrew's, twice, with no sign whether what he typed was used, and what he typed after the client
# was killed landed on his command line, the router password among it. Cron has no terminal, so
# there is nowhere to ask. Stock has no setsid to detach it here instead (measured 2026-10-13).
# test/unit/no_prompt_scripts_test.dart holds every SSH client call in scripts/ to this.
if [ -z "$CLIENT" ]; then
  info SSH-forwarding "no SSH client on this router (checked dbclient, ssh): the restricted key's forwarding block can't be proven here, only measured by hand (BACKLOG ID-376)"
else
  # The account to dial: whatever logged this session in, not a guessed name - a wrong one risks
  # the same "nonexistent user" lockout a hardcoded name caused elsewhere on 2026-10-12.
  U="${USER:-$LOGNAME}"; [ -n "$U" ] || U="$(awk -F: -v h="$HOME" '$6==h{print $1; exit}' /etc/passwd 2>/dev/null)"
  # Where to dial. NOT 127.0.0.1: stock starts dropbear bound to the LAN address alone
  # (`dropbear -p <lan-ip>:22 -a`), so loopback refuses the connection outright (2026-10-12).
  DIAL="$(ps w | sed -n 's/.*dropbear -p \([0-9.]*\):\([0-9]*\).*/\1 \2/p' | head -1)"
  DIALIP="${DIAL% *}"; DIALPORT="${DIAL#* }"
  [ -n "$DIALIP" ] || DIALIP="$(nvram get lan_ipaddr)"
  [ -n "$DIALPORT" ] && [ "$DIALPORT" != "$DIALIP" ] || DIALPORT="$(nvram get sshd_port)"
  [ -n "$DIALPORT" ] || DIALPORT=22
  rm -f "$TK"; dropbearkey -t ed25519 -f "$TK" >/dev/null 2>&1
  PUB="$(dropbearkey -y -f "$TK" | awk '/^ssh-/{print; exit}')"
  RLINE='command="echo CFGPIA-FORCED",no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty '"$PUB"
  AKBAK=""; [ -f "$AKF" ] && { AKBAK=/tmp/check-claims-ak.bak; cp -p "$AKF" "$AKBAK"; }
  RUN=/tmp/check-claims-fwd-run.sh; RES=/tmp/check-claims-fwd.res
  rm -f "$RES" /tmp/check-claims-fwd.started /tmp/check-claims-fwd.err /tmp/check-claims-fwd.db
  # None of these holds a single quote: paths, a login name, numbers, and an OpenSSH key line.
  {
    printf "AKF='%s'\n" "$AKF"; printf "AKBAK='%s'\n" "$AKBAK"; printf "TK='%s'\n" "$TK"
    printf "CLIENT='%s'\n" "$CLIENT"; printf "DIALIP='%s'\n" "$DIALIP"; printf "DIALPORT='%s'\n" "$DIALPORT"
    printf "U='%s'\n" "$U"; printf "FWDPORT='%s'\n" "$FWDPORT"; printf "FWDHEX='%s'\n" "$FWDHEX"
    printf "PUB='%s'\n" "$PUB"; printf "RLINE='%s'\n" "$RLINE"
  } > /tmp/check-claims-fwd.vars
  cat > "$RUN" <<'FWDRUN'
#!/bin/sh
# check-claims.sh's SSH-forwarding test, run from cron so its client has no terminal (ID-378).
cru d ccfwd
[ -f /tmp/check-claims-fwd.started ] && exit 0
: > /tmp/check-claims-fwd.started
. /tmp/check-claims-fwd.vars
fwd() { # $1: the key line to test. Prints 1 if a listener appeared, 0 if not, "missing" if the line isn't in the file.
  # The key goes on a line of its own. The app writes the key file with no final newline, and until
  # 2026-10-13 this appended straight after the widget's line, so the throwaway key ended up in that
  # line's comment, was never seen as a key, and every run fell back to a password (ID-378).
  { if [ -n "$AKBAK" ]; then cat "$AKBAK"; [ -n "$(tail -c 1 "$AKBAK")" ] && echo; fi; echo "$1"; } > "$AKF.new" && mv "$AKF.new" "$AKF"; chmod 600 "$AKF"
  grep -qxF "$1" "$AKF" || { echo missing; return; }
  SL0="$(wc -l < /tmp/syslog.log 2>/dev/null)"
  "$CLIENT" -y -i "$TK" -p "$DIALPORT" -N -R "127.0.0.1:$FWDPORT:127.0.0.1:22" "$U@$DIALIP" </dev/null >>/tmp/check-claims-fwd.err 2>&1 & #cron-only
  CP=$!; I=0; OPEN=0
  while [ "$I" -lt 5 ]; do grep -q ":$FWDHEX 00000000:0000 0A" /proc/net/tcp && OPEN=1 && break; sleep 1; I=$((I + 1)); done
  kill "$CP" 2>/dev/null; wait "$CP" 2>/dev/null
  echo "[$(tail -n +"$((${SL0:-0} + 1))" /tmp/syslog.log 2>/dev/null | grep -i dropbear | sed 's/.*dropbear\[[0-9]*\]: //' | tail -4 | tr '\n' ';')]" >> /tmp/check-claims-fwd.db
  echo "$OPEN"
}
C="$(fwd "$PUB")"
R="$(fwd "$RLINE")"
if [ -n "$AKBAK" ]; then cat "$AKBAK" > "$AKF"; else rm -f "$AKF"; fi
echo "$C $R" > /tmp/check-claims-fwd.res
FWDRUN
  cru a ccfwd "* * * * *" "/bin/sh $RUN"
  # Cron starts it at the top of the next minute, and the test takes about 12 seconds.
  W=0; while [ "$W" -lt 90 ] && [ ! -s "$RES" ]; do sleep 1; W=$((W + 1)); done
  cru d ccfwd
  if [ -n "$AKBAK" ]; then cat "$AKBAK" > "$AKF"; rm -f "$AKBAK"; else rm -f "$AKF"; fi
  CONTROL="$(cut -d' ' -f1 "$RES" 2>/dev/null)"; RESTRICTED="$(cut -d' ' -f2 "$RES" 2>/dev/null)"
  CLIENTERR="$(grep -v 'key accepted unconditionally\|fingerprint' /tmp/check-claims-fwd.err 2>/dev/null | tr '\n' ' ' | cut -c1-300)"
  DBSAID="$(tr '\n' ' ' < /tmp/check-claims-fwd.db 2>/dev/null | cut -c1-400)"
  rm -f "$TK" "$TK.pub" "$RUN" "$RES" /tmp/check-claims-fwd.vars /tmp/check-claims-fwd.started /tmp/check-claims-fwd.err /tmp/check-claims-fwd.db
  if [ -z "$CONTROL" ]; then
    info SSH-forwarding "the test didn't report back within 90 seconds of being scheduled; not checked"
  elif [ "$CONTROL" = missing ] || [ "$RESTRICTED" = missing ]; then
    info SSH-forwarding "the test key wasn't on a line of its own in $AKF after writing it; not checked"
  elif [ "$CONTROL" != 1 ]; then
    info SSH-forwarding "couldn't prove this check can fail (no listener seen even for an unrestricted key), dialling as '$U'. The client said: ${CLIENTERR:-nothing}. The router's SSH server said, control then restricted: ${DBSAID:-nothing}"
  elif [ "$RESTRICTED" = 0 ]; then
    pass SSH-forwarding "an unrestricted key opened a forwarded listener, and the restricted key couldn't: no-port-forwarding holds"
  else
    fail SSH-forwarding "a restricted key opened a forwarded listener" "port $FWDPORT"
  fi
fi

# ---- 4d. ENABLE's ping goes through the tunnel (ID-396) ------------------------------------------
# Until build 498, ENABLE's check ping on stock was sent from the tunnel's address, which the router
# routes out of the WAN: measured 2026-10-15, 3 packets out of eth0, none out of wgc4, and it
# answered, so it passed with the tunnel dead. The app now sends it through the tunnel's routing
# table. enable_ping is the app's own text, word for word (kStockTunnelPingBody in
# lib/router_slot_service.dart; a test fails if they drift), in a subshell so its names stay its own.
# Counted by the router, not the ping's word: ICMP to 8.8.8.8 out of the tunnel and out of the WAN.
# Then the break: the tunnel refuses that ping, and the app's ping must fail. The control: the old
# way, from the tunnel's address, still answers through the same break, by the WAN.
enable_ping() (
N="$1"; IP="$2"
TBL=$((10 - N))
while ip rule del to "$IP" iif lo lookup "$TBL" priority 1002 2>/dev/null; do :; done
ip rule add to "$IP" iif lo lookup "$TBL" priority 1002 2>/dev/null
if ip route get "$IP" 2>/dev/null | grep -qE " dev wgc$N( |$)"; then
  if ping -c 1 -w 5 "$IP" >/dev/null 2>&1; then R=OK; else R=FAIL; fi
else
  R=NOROUTE
fi
while ip rule del to "$IP" iif lo lookup "$TBL" priority 1002 2>/dev/null; do :; done
echo "$R"
)
if [ "$FW" != stock ]; then
  info ENABLE-ping "Merlin's ENABLE ping binds to the tunnel; this is stock's"
else
  EN="$(echo "$UPSTART" | awk '{print $1}')"; EN="${EN#wgc}"
  if [ -z "$EN" ]; then
    info ENABLE-ping "no tunnel was up at the start; not checked"
  else
    EA="$(ip -o -4 addr show "wgc$EN" | awk '{split($4, a, "/"); print a[1]; exit}')"
    EW="$(nvram get wan${WU}_ifname)"
    ecount() { iptables -vxnL OUTPUT | awk -v o="$1" '$3 == "RETURN" && $7 == o && $9 == "8.8.8.8" {print $1; exit}'; }
    iptables -I OUTPUT -d 8.8.8.8 -p icmp -o "wgc$EN" -j RETURN
    iptables -I OUTPUT -d 8.8.8.8 -p icmp -o "$EW" -j RETURN
    ER="$(enable_ping "$EN" 8.8.8.8)"
    ET="$(ecount "wgc$EN")"; EWN="$(ecount "$EW")"
    iptables -D OUTPUT -d 8.8.8.8 -p icmp -o "wgc$EN" -j RETURN
    iptables -D OUTPUT -d 8.8.8.8 -p icmp -o "$EW" -j RETURN
    if [ "$ER" = OK ] && [ "${ET:-0}" -ge 1 ] && [ "${EWN:-0}" = 0 ]; then
      pass ENABLE-ping "the app's ENABLE ping answered through wgc$EN: ${ET} packet(s) out of the tunnel, none out of the WAN"
    else
      fail ENABLE-ping "the app's ENABLE ping answers through the tunnel" "it said $ER; out of wgc$EN: ${ET:-0}, out of the WAN: ${EWN:-0}"
    fi
    iptables -I OUTPUT -d 8.8.8.8 -p icmp -o "wgc$EN" -j DROP
    EB="$(enable_ping "$EN" 8.8.8.8)"
    EO=FAIL; [ -n "$EA" ] && ping -I "$EA" -c 1 -w 5 8.8.8.8 >/dev/null 2>&1 && EO=OK
    iptables -D OUTPUT -d 8.8.8.8 -p icmp -o "wgc$EN" -j DROP
    case "$(enable_broken_verdict "$EB")" in
      pass) pass ENABLE-broken "with wgc$EN refusing it, the app's ENABLE ping fails (it said $EB)" ;;
      unchecked) info ENABLE-broken "the ENABLE ping couldn't be aimed through wgc$EN (it said $EB); not checked" ;;
      *) fail ENABLE-broken "with the tunnel refusing it, the app's ENABLE ping fails" "it said ${EB:-nothing}" ;;
    esac
    [ "$EO" = OK ] && pass ENABLE-old "control: through the same break, the old ENABLE ping, from the tunnel's address, still answered - by the WAN" || info ENABLE-old "the old ENABLE ping didn't answer through the break either (it said $EO), so this run's control shows nothing"
    [ "$(iptables -S OUTPUT | grep -c -- '-d 8.8.8.8/32')" = 0 ] || fail ENABLE-clean "the counting and break rules taken out" "$(iptables -S OUTPUT | grep -c -- '-d 8.8.8.8/32') left"
  fi
fi

# ---- 5. The router's own events put the guard back (ID-364) ------------------------------------
# Nothing runs the guard on a timer. A firewall restart raises firewall-start, and the boot hook asks
# for one guard run, 10 s after the last call of a burst; the app runs it itself after its actions.
E=""; [ "$FW" = stock ] && E="$(gpins | awk -F'>' '$3 ~ /^[0-9]+$/' | head -1)"
if [ -n "$E" ]; then
  IP="${E%%>*}"; SL="${E##*>}"; GT=$((200 + SL))
  guard_settle
  # Rule 90 wiped. Broken towards closed: rule 91 still drops everything, so the device is offline,
  # not out of the WAN, until the guard runs.
  ip rule del from "$IP" priority 90 2>/dev/null
  guard_check wiped expect-broken
  T0="$(date +%s)"
  service restart_firewall
  i=0; while [ "$i" -lt 60 ] && ! ip rule show | grep -qE "^90:.*from $IP lookup $GT( |\$)"; do sleep 1; i=$((i + 1)); done
  TE=$(($(date +%s) - T0))
  guard_settle
  ip rule show | grep -qE "^90:.*from $IP lookup $GT( |\$)" && pass GUARD-event "a wiped rule was put back by the router's own firewall restart, ${TE}s later" || fail GUARD-event "a wiped rule was put back by the router's own firewall restart" "not within 60s"
  guard_check repaired

  # A route out of the WAN planted in the guard's table, which nothing in the design puts there:
  # this check must see it, and the guard's next run must take it out.
  WR="$(ip route show table main | awk -v w="$WAN" '$1 != "default" {for (i = 2; i < NF; i++) if ($i == "dev" && $(i + 1) == w) {print; exit}}')"
  if [ -n "$WR" ]; then
    ip route add $WR table "$GT" 2>/dev/null
    guard_check planted expect-broken
    "$D/guard.sh" >/dev/null 2>&1
    case "$(planted_verdict "$(ip route show table "$GT" 2>&1)" "$SL" "$WAN")" in
      gone) pass GUARD-planted "the guard's next run took the planted WAN route out of its table" ;;
      still) fail GUARD-planted "the guard takes a WAN route out of its table" "it is still there" ;;
      *) fail GUARD-planted "the guard takes a WAN route out of its table" "table $GT couldn't be read, or lost its tunnel" ;;
    esac
  fi

  # An OpenVPN client's way to the whole internet (ID-932), stood in for by a bridge with no ports named as a tun device,
  # which carries routes and no traffic: stock has no tun support loaded and no dummy device. The wide route is in a range
  # nothing uses (240.0.0.0/4), the narrow one in a documentation range, as a VPN server's clients would be.
  # GUARD_UNDER_TEST names another copy of the guard, to see the check fail on one.
  if brctl addbr tun99 2>/dev/null; then
    ip link set tun99 up
    ip route add 240.0.0.0/4 dev tun99 2>/dev/null
    ip route add 198.51.100.0/24 dev tun99 2>/dev/null
    "${GUARD_UNDER_TEST:-$D/guard.sh}" >/dev/null 2>&1
    TR="$(ip route show table "$GT" 2>&1 | grep ' dev tun99')"
    ip link set tun99 down; brctl delbr tun99
    "${GUARD_UNDER_TEST:-$D/guard.sh}" >/dev/null 2>&1
    case "$TR" in
      *240.0.0.0/4*) fail GUARD-tun "a wide tun route is left out of the guard's table" "it was copied in" ;;
      *198.51.100.0/24*) pass GUARD-tun "the guard copied a server-sized tun route and left a wide one out" ;;
      *) fail GUARD-tun "a wide tun route is left out of the guard's table" "neither stand-in route was copied, so the check proves nothing" ;;
    esac
  else
    info GUARD-tun "a stand-in device could not be made; not checked"
  fi

  # A narrower route on the router's own OpenVPN client's device, tun11 to tun15, left in the table would carry a pinned
  # device out through the client when its tunnel is down (ID-1181). Stood in for as above, only where no client runs.
  if ! ip link show tun11 >/dev/null 2>&1 && brctl addbr tun11 2>/dev/null; then
    ip link set tun11 up
    ip route add 198.51.100.0/24 dev tun11 2>/dev/null
    "${GUARD_UNDER_TEST:-$D/guard.sh}" >/dev/null 2>&1
    TR="$(ip route show table "$GT" 2>&1)"
    ip link set tun11 down; brctl delbr tun11
    "${GUARD_UNDER_TEST:-$D/guard.sh}" >/dev/null 2>&1
    case "$TR" in
      *" dev tun11"*) fail GUARD-tunclient "an OpenVPN client's route is left out of the guard's table" "it was copied in" ;;
      *"default dev wgc"*) pass GUARD-tunclient "the guard left a route on an OpenVPN client's device out of its table" ;;
      *) fail GUARD-tunclient "an OpenVPN client's route is left out of the guard's table" "table $GT couldn't be read, so the check proves nothing" ;;
    esac
  else
    info GUARD-tunclient "tun11 is in use or a stand-in could not be made; not checked"
  fi

  # The filter (ID-348, ID-362), short of this device in NVRAM and in the firewall, as a firewall
  # restart with a short list would leave it. The router's next firewall restart runs the guard, which
  # puts the list back and asks for one restart of its own; the run that one raises finds nothing to
  # change, so the chain ends. Counted by the guard's run requests, one per firewall-start.
  ER="$(echo "$IP" | sed 's/[.]/[.]/g')"
  FILTERBROKEN=1
  nvram set filter_lwlist="$(nvram get filter_lwlist | sed "s/<$ER>>>>TCP//; s/<$ER>>>>UDP//")"
  for FP in tcp udp; do iptables -D FORWARD -s "$IP/32" -i br0 -o "$WAN" -p "$FP" -j DROP 2>/dev/null; done
  filter_check emptied expect-broken
  NEXT=/tmp/cfg-pia-wg-guard.next; LAST="$(cat "$NEXT" 2>/dev/null)"; CALLS=0; QUIET=0; K=0
  service restart_firewall
  # Every 0.2 s, until 30 s pass with no new request, or two minutes in all.
  while [ "$QUIET" -lt 150 ] && [ "$K" -lt 600 ]; do
    V="$(cat "$NEXT" 2>/dev/null)"
    if [ "$V" != "$LAST" ]; then CALLS=$((CALLS + 1)); LAST="$V"; QUIET=0; else QUIET=$((QUIET + 1)); fi
    usleep 200000; K=$((K + 1))
  done
  guard_settle
  if [ "$QUIET" -ge 150 ]; then
    pass FILTER-chain "the firewall restarts stopped by themselves after $CALLS firewall-start call(s): ours, and the guard's one"
    [ "$CALLS" = 2 ] || info FILTER-chain "2 calls expected; $CALLS seen, so something else restarted the firewall meanwhile"
  else
    fail FILTER-chain "the firewall restarts stop by themselves" "$CALLS firewall-start calls in two minutes, and still coming"
  fi
  filter_check event
  [ -z "$FMISS" ] && FILTERBROKEN=""

  # The filter's record lost (ID-377), as measured on stock 2026-10-12 after a settings restore or
  # reset: cfg_pia_wg_lwlist empty, the filter off, and the pinned devices' entries still in
  # filter_lwlist in the app's own form. A guard before ID-377 read them as the user's and refused
  # the filter for every pinned device, run after run; this must FAIL on that guard. The guard now
  # claims them, takes out the ones for devices no longer pinned (one was set to Internet on
  # 2026-10-13 and kept its entries), and turns the filter on. Not checked when the list holds an
  # entry the app would not claim - an entry of the user's - because refusing is then the right answer.
  LOSTOK=1; LOSTGONE=""
  for FE in $(nvram get filter_lwlist | tr '<' ' '); do
    FIP="${FE%%>*}"; FPR="${FE##*>}"
    if [ "$FE" = "$FIP>>>>$FPR" ] && { [ "$FPR" = TCP ] || [ "$FPR" = UDP ]; } &&
      nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' -v ip="$FIP" '$2 == ip {f = 1} END {exit !f}'; then
      gpins | grep -q "^$FIP>" || LOSTGONE="$LOSTGONE $FE"
    else
      LOSTOK=""
    fi
  done
  if [ -z "$LOSTOK" ]; then
    info FILTER-lost "the filter holds an entry of the user's, so a lost record can't be recreated safely; not checked"
  else
    FILTERBROKEN=1
    nvram unset cfg_pia_wg_lwlist; nvram unset cfg_pia_wg_lw_on; nvram set fw_lw_enable_x=0
    service restart_firewall
    # Read inside the 10 s the boot hook's own guard request waits, before anything puts it right.
    sleep 3
    filter_check lost expect-broken
    LOSTOUT="$("$D/guard.sh" 2>/dev/null)"
    guard_settle
    if echo "$LOSTOUT" | grep -q '^filter claimed'; then
      pass FILTER-lost-claim "the guard claimed the entries its record had lost:$(echo "$LOSTOUT" | sed -n 's/^filter claimed//p' | cut -c1-120)"
    else
      fail FILTER-lost-claim "the guard claims entries its record lost" "$(echo "$LOSTOUT" | grep '^filter' | head -2 | tr '\n' ' ' | cut -c1-200)"
    fi
    LOSTREC=""
    for FE in $(gpins); do
      FIP="${FE%%>*}"
      for FPR in TCP UDP; do
        case " $(nvram get cfg_pia_wg_lwlist) " in *" $FIP/$FPR "*) ;; *) LOSTREC="$LOSTREC $FIP/$FPR" ;; esac
      done
    done
    [ -z "$LOSTREC" ] && pass FILTER-lost-record "the app's record lists every pinned device's entries again" || fail FILTER-lost-record "the app's record lists every pinned device's entries" "missing:$(echo "$LOSTREC" | cut -c1-200)"
    if [ -n "$LOSTGONE" ]; then
      LOSTLEFT=""
      for FE in $LOSTGONE; do case "<$(nvram get filter_lwlist)<" in *"<$FE<"*) LOSTLEFT="$LOSTLEFT $FE" ;; esac; done
      [ -z "$LOSTLEFT" ] && pass FILTER-lost-released "the entries for devices no longer pinned were taken out:$(echo "$LOSTGONE" | cut -c1-120)" || fail FILTER-lost-released "the entries for devices no longer pinned are taken out" "still there:$(echo "$LOSTLEFT" | cut -c1-200)"
    fi
    filter_check lost-held
    [ -z "$FMISS" ] && [ "$(nvram get fw_lw_enable_x)" = 1 ] && FILTERBROKEN=""
  fi
  # A guard.sh cut short (ID-930), after a reboot has cleared the rules: the device's two rules are taken out, and a copy
  # that ends after its opening part is run. It must leave the device blocked. The control is the same copy without the
  # line that adds the drop rule: the device must then have a way out, or this check could not tell. The copy is told of
  # no watchdogs, so nothing is emailed.
  CUT=/tmp/check-claims-guard.sh
  # 1 the sed that breaks it, or nothing.
  cut_guard() {
    sed -n '1,/^umask 077/p' "$D/guard.sh" | sed "$1" > "$CUT"
    for CP in 90 91; do while ip rule del from "$IP" priority "$CP" 2>/dev/null; do :; done; done
    GUARD_APPDIR=/tmp/check-claims-none /bin/sh "$CUT" >/dev/null 2>&1
    CR="$(route_of "$IP" 1.1.1.1)"
    "$D/guard.sh" >/dev/null 2>&1
  }
  if ! grep -qE '(pinned|assigned) device\(s\) blocked' "$D/guard.sh"; then
    fail GUARD-damaged "a damaged guard.sh blocks the pinned devices" "the deployed guard only says it is damaged (it is from before build 617): update it"
  else
    cut_guard ''
    [ "$CR" = BLOCKED ] && pass GUARD-damaged "a guard.sh cut short, with the device's rules gone, leaves it blocked" || fail GUARD-damaged "a damaged guard.sh blocks the pinned devices" "$IP goes by $CR"
    cut_guard 's/ip rule add from "$IP" blackhole priority 91/:/'
    [ "$CR" = BLOCKED ] && fail GUARD-damaged-off "control: without that line the device has a way out" "it was blocked all the same, so GUARD-damaged proves nothing" || pass GUARD-damaged-off "control: without that line the device has a way out ($CR)"
  fi
  rm -f "$CUT"
  guard_check after-damaged

  has90() { ip rule show | grep -qE "^90:.*from $IP lookup $GT( |\$)"; }

  # One run at a time (ID-929): a live run that holds the lock for 14 seconds. The guard must wait for it, and until build
  # 617 took the lock from it after 10.
  guard_settle
  printf 'mkdir /tmp/cfg-pia-wg-guard.lock; echo $$ > /tmp/cfg-pia-wg-guard.lock/pid; sleep 14; date +%%s > /tmp/check-claims.held; rm -rf /tmp/cfg-pia-wg-guard.lock\n' > "$CUT"
  rm -f /tmp/check-claims.held
  # In the background by its own name, which is how the guard tells a live run from a dead one.
  mv "$CUT" /tmp/check-claims-held-guard.sh; /bin/sh /tmp/check-claims-held-guard.sh </dev/null >/dev/null 2>&1 &
  sleep 1
  "$D/guard.sh" >/dev/null 2>&1
  HT="$(date +%s)"; HELD="$(cat /tmp/check-claims.held 2>/dev/null)"
  [ -n "$HELD" ] && [ "$HT" -ge "$HELD" ] && pass GUARD-lock "a guard run waited for one that held the lock for 14 s" || fail GUARD-lock "a guard run waits for one already going" "it went ahead while the other still held the lock"
  i=0; while [ "$i" -lt 20 ] && [ ! -f /tmp/check-claims.held ]; do sleep 1; i=$((i + 1)); done
  rm -rf /tmp/check-claims-held-guard.sh /tmp/check-claims.held
  guard_settle
  guard_check after-lock

  # A run stuck in a command that never returns (ID-1181): it holds the lock, stamped as taken at start-up. The guard
  # must end it and run, and until this build it waited a minute and gave up, leaving the rules to nobody.
  printf 'mkdir /tmp/cfg-pia-wg-guard.lock; echo $$ > /tmp/cfg-pia-wg-guard.lock/pid; echo 0 > /tmp/cfg-pia-wg-guard.lock/since; sleep 90\n' > /tmp/check-claims-held-guard.sh
  /bin/sh /tmp/check-claims-held-guard.sh </dev/null >/dev/null 2>&1 &
  SP=$!
  sleep 1
  ST="$(date +%s)"
  SAID="$("${GUARD_UNDER_TEST:-$D/guard.sh}" 2>&1)"
  ST=$(($(date +%s) - ST))
  case "$SAID" in
    *guarded*) [ "$ST" -lt 45 ] && pass GUARD-stuck "a guard run ended one stuck with the lock, and ran" || fail GUARD-stuck "a guard run ends one stuck with the lock" "it ran only after ${ST}s" ;;
    *) fail GUARD-stuck "a guard run ends one stuck with the lock" "it gave up after ${ST}s, saying: $SAID" ;;
  esac
  kill "$SP" 2>/dev/null
  rm -rf /tmp/check-claims-held-guard.sh /tmp/cfg-pia-wg-guard.lock
  guard_settle

  # The pinned list read back empty (ID-1181): a stand-in nvram answers its first two reads with nothing, as a failed
  # read would. The guard must read again and keep the device's rules.
  mkdir -p /tmp/check-claims-nv
  {
    echo '#!/bin/sh'
    echo 'if [ "$1 $2" = "get vpnc_dev_policy_list" ]; then'
    echo '  N="$(cat /tmp/check-claims-nv/left 2>/dev/null)"'
    echo '  [ "${N:-0}" -gt 0 ] && { echo $((N - 1)) > /tmp/check-claims-nv/left; exit 0; }'
    echo 'fi'
    # Stock's shell has no `command -v`, which left this empty and every read through the stand-in blank.
    echo 'exec /bin/nvram "$@"'
  } > /tmp/check-claims-nv/nvram
  chmod 700 /tmp/check-claims-nv/nvram
  echo 2 > /tmp/check-claims-nv/left
  PATH="/tmp/check-claims-nv:$PATH" "${GUARD_UNDER_TEST:-$D/guard.sh}" >/dev/null 2>&1
  if has90; then pass GUARD-emptylist "a pinned list that read empty twice took no rule away"
  else fail GUARD-emptylist "an empty read of the pinned list takes no rule away" "$IP lost its rule 90"; fi
  rm -rf /tmp/check-claims-nv
  "${GUARD_UNDER_TEST:-$D/guard.sh}" >/dev/null 2>&1
  guard_settle
  guard_check after-emptylist

  # The boot file, run as the firmware runs it at boot and on a firewall-start (ID-936). Rule 90 is taken out first, which
  # leaves the device refused, not out. The control is a copy that doesn't call the guard: the rule must stay gone.
  HK=/opt/etc/init.d/S50downloadmaster; BC=/tmp/check-claims-boot.sh
  # $1 the file, $2 the trigger, $3 seconds to wait for the rule. The schedules it puts back are taken out again.
  boot_try() {
    while ip rule del from "$IP" priority 90 2>/dev/null; do :; done
    T=60; bounded "$1" "$2"
    i=0; while [ "$i" -lt "$3" ] && ! has90; do sleep 1; i=$((i + 1)); done
    BSCHED="$(cru l | grep -c '#watchdog_')"
    while read -r L; do X="${L%#}"; cru d "${X##*#}"; done < "$CRUSAVE"
  }
  if ! grep -q 'auto-generated by cfg-pia-wg' "$HK" 2>/dev/null; then
    info GUARD-bootrun "S50downloadmaster isn't the app's; not checked"
  else
    sed '/guard[.]sh/d' "$HK" > "$BC"; chmod 700 "$BC"
    boot_try "$BC" start 3
    has90 && fail GUARD-bootrun-off "control: a boot file that doesn't call the guard leaves the rule out" "it came back by itself, so GUARD-bootrun proves nothing" || pass GUARD-bootrun-off "control: a boot file that doesn't call the guard leaves the rule out"
    rm -f "$BC"
    boot_try "$HK" start 0
    has90 && pass GUARD-bootrun "the boot file, run as the firmware runs it at boot, put a wiped rule back before it ended" || fail GUARD-bootrun "the boot file puts a wiped rule back at boot" "it ended with status $RC and the rule still out"
    [ "$BSCHED" = "$(grep -c '#watchdog_' "$CRUSAVE")" ] && pass SCHED-bootrun "and it put all $BSCHED watchdog schedules back" || fail SCHED-bootrun "the boot file puts every watchdog schedule back" "$BSCHED of $(grep -c '#watchdog_' "$CRUSAVE")"
    boot_try "$HK" firewall-start 30
    has90 && pass GUARD-bootevent "and on a firewall-start, ${i}s later" || fail GUARD-bootevent "the boot file puts a wiped rule back on a firewall-start" "not within 30s"
    "$D/guard.sh" >/dev/null 2>&1
  fi
  guard_settle
  guard_check after-bootrun
fi

# ---- 6m. Merlin: a tunnel with its kill switch on stopped; its devices must be refused ----------
if [ "$FW" = merlin ]; then
  KSN=""
  for SN in 1 2 3 4 5; do
    [ "$(nvram get "wgc${SN}_enforce")" = 1 ] && handshake "wgc$SN" && [ -n "$(mdevs "$SN")" ] && { KSN="$SN"; break; }
  done
  if [ -z "$KSN" ]; then
    info KS-stopped "no running tunnel has its kill switch on and a VPN Director device; not checked"
  else
    KDEV="$(mdevs "$KSN" | head -1)"
    case "$(mroute "$KDEV")" in *" dev wgc$KSN"*) ;; *) info "KS-wgc$KSN-up" "with wgc$KSN up, $KDEV routes: $(mroute "$KDEV")" ;; esac
    tunnel_stop "$KSN"
    i=0; while [ "$i" -lt 30 ] && ip -o link show up | grep -q " wgc$KSN:"; do sleep 1; i=$((i + 1)); done
    sleep 3
    if ip -o link show up | grep -q " wgc$KSN:"; then
      info "KS-wgc$KSN-stopped" "wgc$KSN didn't stop within 30s; not checked"
    else
      KR="$(mroute "$KDEV")"
      KRULES="$(ip rule show | grep -c "lookup wgc$KSN\$")"
      case "$KR" in
        *RTNETLINK*|*unreachable*|*prohibit*|*blackhole*) pass "KS-wgc$KSN-stopped" "kill switch on, wgc$KSN stopped: $KDEV is refused ($KRULES rule(s) still send it to the tunnel's table)" ;;
        *" dev wgc$KSN"*) fail "KS-wgc$KSN-stopped" "kill switch on, wgc$KSN stopped" "$KDEV still routes to the stopped tunnel: $KR" ;;
        *) fail "KS-wgc$KSN-stopped" "kill switch on, wgc$KSN stopped: $KDEV is refused" "it goes out: $KR" ;;
      esac
    fi
    for TRY in 1 2; do
      tunnel_start "$KSN"
      i=0; while [ "$i" -lt 45 ] && ! handshake "wgc$KSN"; do sleep 1; i=$((i + 1)); done
      handshake "wgc$KSN" && break
    done
    handshake "wgc$KSN" && pass "KS-wgc$KSN-restarted" "wgc$KSN came back" || fail "KS-wgc$KSN-restarted" "wgc$KSN came back" "no handshake after two starts"
  fi
fi

# ---- 6m2. Merlin: a slot switched off; its devices must be refused, not sent elsewhere ----------
# Merlin's kill switch goes with the slot (wgcN_enable=0), so on its own a device falls through to the
# WAN or to another slot's whole-network rule. The app's guard holds it (ID-567). Switched off as the
# web page and the app's DISABLE do; switched back on here, or by the restore if this run is stopped.
if [ "$FW" = merlin ]; then
  DSN=""; DDEV=""
  for SN in 1 2 3 4 5; do
    handshake "wgc$SN" || continue
    DDEV="$(mdevs "$SN" | grep -v / | head -1)"; [ -n "$DDEV" ] && { DSN="$SN"; break; }
  done
  if [ -z "$DSN" ]; then
    info KS-disabled "no running tunnel has a VPN Director device of its own; not checked"
  else
    nvram set "wgc${DSN}_enable=0"; service "stop_wgc $DSN"; service start_vpnrouting0
    i=0; while [ "$i" -lt 30 ] && ip -o link show up | grep -q " wgc$DSN:"; do sleep 1; i=$((i + 1)); done
    sleep 3
    KR="$(mroute "$DDEV")"
    case "$KR" in
      *RTNETLINK*|*unreachable*|*prohibit*) pass "KS-wgc$DSN-disabled" "wgc$DSN switched off: $DDEV is refused" ;;
      *) fail "KS-wgc$DSN-disabled" "wgc$DSN switched off: $DDEV is refused" "it goes out: $KR" ;;
    esac
    nvram set "wgc${DSN}_enable=1"
    for TRY in 1 2; do
      tunnel_start "$DSN"
      i=0; while [ "$i" -lt 45 ] && ! handshake "wgc$DSN"; do sleep 1; i=$((i + 1)); done
      handshake "wgc$DSN" && break
    done
    handshake "wgc$DSN" && pass "KS-wgc$DSN-reenabled" "wgc$DSN came back" || fail "KS-wgc$DSN-reenabled" "wgc$DSN came back" "no handshake after two starts"
  fi
fi

# ---- 6m3. Merlin: the guard's rules back as a tunnel starts (ID-582) ----------------------------
# Merlin clears every rule as the WAN comes up (`ip rule flush` in add_multi_routes) and puts back
# only its own; the guard's come back as each tunnel starts, from wgclient-start. Taken out here as
# the flush takes them, one running tunnel restarted, and exactly the same rules must be back.
if [ "$FW" = merlin ]; then
  MGPAT='^(9990|11409|11609|11809|12009|12209):'
  MGBEFORE="$(ip rule show | grep -E "$MGPAT" | sort)"
  MGN=""; for SN in 1 2 3 4 5; do handshake "wgc$SN" && { MGN="$SN"; break; }; done
  if [ -z "$MGBEFORE" ] || [ -z "$MGN" ]; then
    info GUARD-merlin-start "no guard rules, or no running tunnel; not checked"
  else
    ip rule show | grep -E "$MGPAT" | while read -r P F S A B; do ip rule del priority "${P%:}" from "$S" $A $B; done
    tunnel_stop "$MGN"
    i=0; while [ "$i" -lt 30 ] && ip -o link show up | grep -q " wgc$MGN:"; do sleep 1; i=$((i + 1)); done
    for TRY in 1 2; do
      tunnel_start "$MGN"
      i=0; while [ "$i" -lt 45 ] && ! handshake "wgc$MGN"; do sleep 1; i=$((i + 1)); done
      handshake "wgc$MGN" && break
    done
    sleep 3
    MGAFTER="$(ip rule show | grep -E "$MGPAT" | sort)"
    case "$(merlin_back_verdict "$MGBEFORE" "$MGAFTER")" in
      back) pass GUARD-merlin-start "with the guard's rules taken out as the WAN coming up takes them, starting wgc$MGN put all $(echo "$MGBEFORE" | grep -c .) back" ;;
      *) fail GUARD-merlin-start "starting wgc$MGN puts the guard's rules back" "after: $(echo "$MGAFTER" | grep -c .) of $(echo "$MGBEFORE" | grep -c .)" ;;
    esac
    "$D/merlin-guard.sh" >/dev/null 2>&1
  fi
fi

# ---- 6m4. Merlin: the hold on a DNS address a slot shares with the router (ID-636) -------------
# When the slot that holds one of the router's own DNS addresses stops, Merlin's WAN route for it carries the
# router's lookups from the home address: 465 connections to each address in 30 s (measured 2026-11-22). The
# guard refuses that path with a rule in the raw table. The router may share nothing here, so the check names an
# address in the documentation range to the guard outright (GUARD_HOLD_ADDRS): the same rule, on this router's
# kernel. Control first: with no rule the same probe must leave by the WAN, or this could not see a leak.
hold_conns() {
  HT="$(ip -o -4 addr show 2>/dev/null | awk '$2 ~ /^wg/ {split($4, a, "/"); print a[1]}' | tr '\n' ' ')"
  conntrack -L -p tcp 2>/dev/null | grep " dst=$1 " | awk '{for (i = 1; i <= NF; i++) if ($i ~ /^src=/) { print substr($i, 5); break }}' |
    while read -r HS; do [ "$(hold_source_verdict "$HS" "$HT")" = wan ] && echo "$HS"; done | wc -l | tr -d ' '
}
hold_probe() { ( echo | nc "$1" 853 >/dev/null 2>&1 ) & HPID=$!; sleep 2; kill -9 $HPID 2>/dev/null; }
hold_in() { iptables -t raw -C OUTPUT -d "$1" ! -o wgc+ -j DROP 2>/dev/null && echo present || echo absent; }
if [ "$FW" = merlin ]; then
  HA=203.0.113.9
  HG="$D/merlin-guard.sh"
  # No `command` on this BusyBox (CONTEXT.md section 1): `which`.
  if [ ! -x "$HG" ] || [ -z "$(which conntrack 2>/dev/null)" ] || [ -z "$(which nc 2>/dev/null)" ]; then
    info HOLD-merlin "needs merlin-guard.sh, conntrack and nc; not checked"
  else
    iptables -t raw -D OUTPUT -d $HA ! -o wgc+ -j DROP 2>/dev/null
    conntrack -D -p tcp -d $HA >/dev/null 2>&1
    hold_probe $HA; LEAK="$(hold_conns $HA)"
    case "$(hold_seen_verdict "$LEAK")" in
      leak) pass HOLD-control "control: with no rule a probe to a documentation address left by the WAN ($LEAK connection(s)), so a leak can be seen" ;;
      *) fail HOLD-control "the control probe leaves by the WAN, or the hold's check is blind" "nothing left with no rule in place" ;;
    esac
    conntrack -D -p tcp -d $HA >/dev/null 2>&1
    GUARD_HOLD_ADDRS=$HA "$HG" hold >/dev/null 2>&1
    PRES="$(hold_in $HA)"
    hold_probe $HA; LEAK="$(hold_conns $HA)"
    case "$(hold_verdict "$PRES" "$LEAK")" in
      held) pass HOLD-refuses "with the guard's rule in the raw table a probe to the held address left no connection by the WAN" ;;
      leaked) fail HOLD-refuses "a probe to the held address stays off the WAN" "$LEAK connection(s) left by the WAN with the rule in place" ;;
      norule) fail HOLD-refuses "the guard places the hold" "no raw rule after merlin-guard.sh hold" ;;
      *) fail HOLD-refuses "the hold can be read" "rule $PRES, $LEAK connection(s)" ;;
    esac
    # The rule is in the raw table because the filter table's is out for part of a second at every firewall rebuild.
    service restart_firewall >/dev/null 2>&1; sleep 8
    [ "$(hold_in $HA)" = present ] && pass HOLD-firewall "the rule survived a firewall rebuild" || fail HOLD-firewall "the rule survives a firewall rebuild" "gone after restart_firewall"
    "$HG" hold >/dev/null 2>&1
    [ "$(hold_in $HA)" = absent ] && pass HOLD-release "the guard let go of an address no slot lists" || fail HOLD-release "the guard lets go of an address no slot lists" "still held after merlin-guard.sh hold"
    info HOLD-real "the router's own DNS addresses held now: $(iptables -t raw -S OUTPUT 2>/dev/null | awk '$3 == "-d" && $9 == "DROP" { sub("/32", "", $4); printf "%s ", $4 }')"
  fi
fi

# ---- 6m5. Merlin and stock: the user's choice of what carries the router's own lookups (ID-594, ID-753) ------
# With a tunnel chosen, the router's lookups to its DNS addresses go through it, and with it stopped they are refused and
# not sent by the WAN: measured by hand on 2026-11-29 (Network is unreachable with wgc5 stopped, answered with it up). This
# runs it unattended on a stand-in address, so no real lookup is touched: the guard's `carrier` mode, its own choice file
# and GUARD_CARRIER_ADDRS (it then leaves every other rule alone). Control first: with no choice the address must not go by
# the tunnel. And the refusing rule deleted by hand must show the leak, or the check could not tell a leak from the guard.
if { [ "$FW" = merlin ] && [ -x "$D/merlin-guard.sh" ]; } || { [ "$FW" = stock ] && [ -x "$D/guard.sh" ]; }; then
  CA=203.0.113.9; CG="$D/merlin-guard.sh"; [ "$FW" = stock ] && CG="$D/guard.sh"; CF=/tmp/check-claims.carrier
  CN=""; for N in 1 2 3 4 5; do handshake "wgc$N" && { CN=$N; break; }; done
  # Merlin's guard has a `carrier` mode; stock's is one script run, which keeps the carrier rules with the rest (ID-753).
  carrier_run() { if [ "$FW" = stock ]; then GUARD_CARRIER_FILE=$CF GUARD_CARRIER_ADDRS=$CA /bin/sh "$CG" >/dev/null 2>&1; else GUARD_CARRIER_FILE=$CF GUARD_CARRIER_ADDRS=$CA "$CG" carrier >/dev/null 2>&1; fi; }
  carrier_route() { ip route get $CA 2>&1 | head -1; }
  if [ -z "$CN" ]; then
    info CARRIER-merlin "no tunnel has a handshake; not checked"
  else
    rm -f $CF; carrier_run; R="$(carrier_route)"
    [ "$(carrier_via_verdict "$R" "wgc$CN")" = other ] && pass CARRIER-control "control: with no choice the stand-in address does not go by wgc$CN ($R)" || fail CARRIER-control "with no choice the stand-in address does not go by wgc$CN" "it goes $R"
    echo "wgc$CN" > $CF; carrier_run; R="$(carrier_route)"
    [ "$(carrier_via_verdict "$R" "wgc$CN")" = carried ] && pass CARRIER-route "with wgc$CN chosen the stand-in address goes by wgc$CN" || fail CARRIER-route "with wgc$CN chosen the stand-in address goes by wgc$CN" "it goes $R"
    tunnel_stop "$CN"
    i=0; while [ "$i" -lt 30 ] && ip -o link show up | grep -q " wgc$CN:"; do sleep 1; i=$((i + 1)); done
    if ip -o link show up | grep -q " wgc$CN:"; then
      info CARRIER-stopped "wgc$CN didn't stop within 30s; not checked"
    else
      carrier_run; R="$(carrier_route)"
      case "$(carrier_down_verdict "$R")" in
        refused) pass CARRIER-refuses "with wgc$CN stopped the stand-in address is refused: $R" ;;
        leaked) fail CARRIER-refuses "with the chosen tunnel stopped the router's lookups are refused" "the address leaves by the WAN: $R" ;;
        tunnel) fail CARRIER-refuses "with the chosen tunnel stopped the router's lookups are refused" "the address goes by a tunnel: $R" ;;
        *) fail CARRIER-refuses "with the chosen tunnel stopped the router's lookups are refused" "route get said $R" ;;
      esac
      # The negative control: with the refusing rule deleted by hand the same address must be seen to leave by the WAN.
      ip rule del to $CA iif lo priority 1011 prohibit 2>/dev/null
      R="$(carrier_route)"
      case "$(carrier_down_verdict "$R")" in
        leaked) pass CARRIER-no1011 "without the refusing rule the stand-in address leaves by the WAN ($R): the check sees the leak that rule stops" ;;
        refused) fail CARRIER-no1011 "without the refusing rule the check sees the address leave" "it was still refused, so this check cannot tell a leak from the guard" ;;
        *) fail CARRIER-no1011 "without the refusing rule the check sees the address leave" "route get said $R" ;;
      esac
      carrier_run; R="$(carrier_route)"
      [ "$(carrier_down_verdict "$R")" = refused ] && pass CARRIER-1011back "a guard run put the refusing rule back" || fail CARRIER-1011back "a guard run puts the refusing rule back" "route get said $R"
    fi
    for TRY in 1 2; do
      tunnel_start "$CN"
      i=0; while [ "$i" -lt 45 ] && ! handshake "wgc$CN"; do sleep 1; i=$((i + 1)); done
      handshake "wgc$CN" && break
    done
    if handshake "wgc$CN"; then
      sleep 3; carrier_run; R="$(carrier_route)"
      [ "$(carrier_via_verdict "$R" "wgc$CN")" = carried ] && pass CARRIER-back "with wgc$CN back up the stand-in address goes by it again" || fail CARRIER-back "with wgc$CN back up the stand-in address goes by it again" "it goes $R"
    else
      fail CARRIER-back "wgc$CN came back" "no handshake after two restarts"
    fi
    echo wan > $CF; carrier_run; R="$(carrier_route)"
    case "$R" in *" dev wgc"*|*nreachable*|*rohibit*) fail CARRIER-wan "with the internet connection chosen the stand-in address goes by the WAN" "route get said $R" ;; *" dev "*) pass CARRIER-wan "with the internet connection chosen the stand-in address goes by the WAN ($R)" ;; *) fail CARRIER-wan "with the internet connection chosen the stand-in address goes by the WAN" "route get said $R" ;; esac
    rm -f $CF; carrier_run
    N_LEFT="$(ip rule show | grep -c " to $CA iif lo")"
    [ "$N_LEFT" = 0 ] && pass CARRIER-release "with the firmware's choice no rule is left for the stand-in address" || fail CARRIER-release "with the firmware's choice no rule is left" "$N_LEFT left"
    [ "$FW" = merlin ] && ip route flush table 201 2>/dev/null
    # The user's real choice, if there is one, is put back by the guard's own run.
    "$CG" >/dev/null 2>&1
  fi
fi

# ---- 6n. Stock: a DNS save that changes the server keeps the router's lookups in their tunnel (ID-918) -------------
# The app's own functions, word for word (dns_options_test.dart holds the two together), around the commands a save runs. A spare server is
# saved both ways a user can, and the packets to it that leave by the WAN are counted through the whole save. The same save without
# them comes first: it must be seen to leak, or a count of none would mean nothing.
carrier_before() {  # $1 the WAN unit: hold the servers about to be used, before anything can ask them
  [ -x /jffs/cfg-pia-wg/guard.sh ] && [ "$(nvram get ntp_ready)" = 1 ] && [ "$(nvram get wan$1_dnsenable_x)" = 0 ] || return 0
  CB="$(head -1 /jffs/cfg-pia-wg/dns-carrier 2>/dev/null | tr -dc 'a-z0-9')"
  case "$CB" in wgc[1-5]) ;; *) return 0 ;; esac
  for A in $(nvram get wan$1_dns1_x) $(nvram get wan$1_dns2_x); do
    ip rule show | grep -q "^1011:.* to $A iif lo " || ip rule add to "$A" iif lo priority 1011 prohibit 2>/dev/null
    ip rule show | grep -q "^1010:.* to $A iif lo " || ip rule add to "$A" iif lo priority 1010 lookup $((200 + ${CB#wgc})) 2>/dev/null
  done
}
carrier_after() {  # $1 the WAN unit: once the router uses them, run the guard, then read its rules back
  [ -x /jffs/cfg-pia-wg/guard.sh ] || return 0
  CW1="$(nvram get wan$1_dns1_x)"; CI=0
  while [ "$(nvram get wan$1_dnsenable_x)" = 0 ] && [ -n "$CW1" ] && [ "$CI" -lt 10 ] && ! echo " $(nvram get wan$1_dns) " | grep -qF " $CW1 "; do
    sleep 1; CI=$((CI + 1))
  done
  /jffs/cfg-pia-wg/guard.sh >/dev/null 2>&1
  CA1="$(head -1 /jffs/cfg-pia-wg/dns-carrier 2>/dev/null | tr -dc 'a-z0-9')"
  case "$CA1" in wgc[1-5]) CT=$((200 + ${CA1#wgc})) ;; *) return 0 ;; esac
  CN1=0; CM=0
  for A in $(nvram get wan$1_dns); do
    case "$A" in *[!0-9.]*) continue ;; esac
    CN1=$((CN1 + 1))
    { ip rule show | grep -qE "^1010:.* to $A iif lo lookup $CT( |\$)" && ip rule show | grep -qE "^1011:.* to $A iif lo prohibit"; } || CM=$((CM + 1))
  done
  echo "@@CARRIER $CA1 $CN1 $CM"
  if [ "$CM" = 0 ]; then logger -t cfg-pia-wg "DNS SETTINGS: the router's lookups to $CN1 server(s) are kept in $CA1"
  else logger -t cfg-pia-wg "ERROR: DNS SETTINGS: $CM of the router's $CN1 DNS servers have no rule keeping them in $CA1"; fi
}
if [ "$FW" = stock ] && [ "$MODE" = full ]; then
  SVC="$(head -1 "$D/dns-carrier" 2>/dev/null | tr -dc 'a-z0-9')"; SVN=""
  for N in ${SVC#wgc} 1 2 3 4 5; do case "$N" in [1-5]) handshake "wgc$N" && { SVN=$N; break; } ;; esac; done
  SV1="$(nvram get wan${WU}_dns1_x)"; SPARE=8.8.4.4; [ "$SV1" = "$SPARE" ] && SPARE=9.9.9.9
  if [ -z "$SVN" ] || [ "$(nvram get wan${WU}_dnsenable_x)" != 0 ]; then
    info DNS-save "no tunnel has a handshake, or the ISP's DNS is in use; not checked"
  else
    DNSCHANGED=1
    if [ -n "$SVC" ]; then printf 'echo %s > %s\n' "$SVC" "$D/dns-carrier" >> "$RESTORE"; else printf 'rm -f %s\n' "$D/dns-carrier" >> "$RESTORE"; fi
    # "gone" when a firewall rebuild has wiped the counting rule, which isn't a count of none (ID-936, seen 2026-12-19).
    sv_count() { iptables -vxnL OUTPUT | awk -v d="$SPARE" '$3 == "RETURN" && $9 == d {s += $1; n++} END {print n ? s + 0 : "gone"}'; }
    sv_rule() { iptables -"$1" OUTPUT -o "$WAN" -d "$SPARE" -j RETURN 2>/dev/null; }
    sv_back() { nvram set wan${WU}_dns1_x="$SV1"; nvram commit; service "restart_wan_dns $WU" >/dev/null 2>&1; carrier_after "$WU" >/dev/null; }
    # A save whose counting rule was wiped is made once more, from the old server.
    sv_save() { guard_settle; sv_once "$1" "$2"; [ "$SVCOUNT" = gone ] || return 0; sv_back; [ -z "$2" ] || { rm -f "$D/dns-carrier"; "$D/guard.sh" >/dev/null 2>&1; }; sleep 15; guard_settle; sv_once "$1" "$2"; }
    sv_once() {  # $1 app | bare, $2 the carrier to choose in the same save, or nothing. Answers with the count and the route.
      sv_rule D; sv_rule I
      ( while [ ! -f /tmp/check-claims.svstop ]; do nslookup example.com "$SPARE" >/dev/null 2>&1; usleep 200000; done ) & SVP=$!
      nvram set wan${WU}_dns1_x="$SPARE"; nvram commit
      [ -n "$2" ] && echo "$2" > "$D/dns-carrier"
      # The lookups start with the save, as the router's programs' do, so those before the server changed are not its own.
      [ "$1" = app ] && carrier_before "$WU"
      iptables -Z OUTPUT
      service "restart_wan_dns $WU" >/dev/null 2>&1
      [ "$1" = app ] && carrier_after "$WU" >/dev/null || sleep 3
      nslookup example.org "$SPARE" >/dev/null 2>&1
      : > /tmp/check-claims.svstop; wait "$SVP" 2>/dev/null; rm -f /tmp/check-claims.svstop
      SVCOUNT="$(sv_count)"; SVROUTE="$(ip route get "$SPARE" 2>&1 | head -1 | sed 's/ src .*//')"
    }
    echo "wgc$SVN" > "$D/dns-carrier"; "$D/guard.sh" >/dev/null 2>&1
    sv_save bare ""
    if [ "$SVCOUNT" = gone ]; then unsettled DNS-save-control "the firewall was rebuilt during both saves, so nothing was counted"
    else [ "$SVCOUNT" -gt 0 ] && pass DNS-save-control "control: without the app's two steps, lookups to a new server leave by the WAN ($SVCOUNT packets)" ||
      fail DNS-save-control "without the app's two steps the check sees the leak" "it counted $SVCOUNT, so it could not tell"; fi
    sv_back
    # A pinned device through the same save. The control first: without its two rules, and the firmware's own at 100, which
    # sends it to its tunnel while that is up, the sample must show it going out by another way.
    if [ -n "$PINIP" ]; then
      PIN100="$(ip rule show | sed -n "s/^100:.*from $PINIP lookup \([0-9a-z]*\).*/\1/p" | head -1)"
      FILTERBROKEN=1
      for CP in 90 91 100; do while ip rule del from "$PINIP" priority "$CP" 2>/dev/null; do :; done; done
      for FP in tcp udp; do iptables -D FORWARD -s "$PINIP/32" -i br0 -o "$WAN" -p "$FP" -j DROP 2>/dev/null; done
      PINCTL="$(pin_sample)"
      for FP in tcp udp; do iptables -I FORWARD -s "$PINIP/32" -i br0 -o "$WAN" -p "$FP" -j DROP 2>/dev/null; done
      [ -n "$PIN100" ] && ip rule add from "$PINIP" lookup "$PIN100" priority 100
      "$D/guard.sh" >/dev/null 2>&1
      [ "$(pin_verdict "${PINCTL%% *}" "$PINSL" "${PINCTL##* }")" = open ] && pass PINNED-control "control: without the guard's rules and the filter's, a sample shows $PINIP going out by ${PINCTL%% *}" || fail PINNED-control "without the guard's rules and the filter's a sample shows the device going out" "it said $PINCTL, so PINNED-* prove nothing"
    fi
    pin_watch start
    sv_save app ""
    pin_watch end DNS-save
    if [ "$SVCOUNT" = gone ]; then unsettled DNS-save "the firewall was rebuilt during both saves, so nothing was counted"
    else [ "$SVCOUNT" = 0 ] && [ "$(carrier_via_verdict "$SVROUTE" "wgc$SVN")" = carried ] && pass DNS-save "a new server saved on its own: no packet to it left by the WAN, and it goes by wgc$SVN" ||
      fail DNS-save "a new server saved on its own stays in wgc$SVN" "$SVCOUNT packet(s) by the WAN, route $SVROUTE"; fi
    sv_back
    rm -f "$D/dns-carrier"; "$D/guard.sh" >/dev/null 2>&1
    sv_save app "wgc$SVN"
    if [ "$SVCOUNT" = gone ]; then unsettled DNS-save-carrier "the firewall was rebuilt during both saves, so nothing was counted"
    else [ "$SVCOUNT" = 0 ] && [ "$(carrier_via_verdict "$SVROUTE" "wgc$SVN")" = carried ] && pass DNS-save-carrier "a new server and its tunnel saved together: no packet to it left by the WAN, and it goes by wgc$SVN" ||
      fail DNS-save-carrier "a new server and its tunnel saved together stays in wgc$SVN" "$SVCOUNT packet(s) by the WAN, route $SVROUTE"; fi
    sv_rule D
    if [ -n "$SVC" ]; then echo "$SVC" > "$D/dns-carrier"; else rm -f "$D/dns-carrier"; fi
    sv_back
  fi
fi

# ---- 6o. Stock: a DNS save that stops the router's lookups is put back from the app's backup (ID-936) -------------
# The router is given DNS servers that answer nobody, the way a save gives them: the backup first, then the new values. The
# lookups must be seen to fail, or the put-back would have nothing to prove. Then the app's own put-back, word for word.
dns_put_back() (
F=/jffs/cfg-pia-wg/dns-backup
if [ ! -f "$F" ]; then echo "@@NOBACKUP"; exit 0; fi
KEYS=""
while IFS= read -r L; do
  case "$L" in "@carrier="*)
    C="${L#@carrier=}"
    if [ -n "$C" ]; then echo "$C" > /jffs/cfg-pia-wg/dns-carrier; else rm -f /jffs/cfg-pia-wg/dns-carrier; fi
    KEYS="$KEYS dnspriv_carrier"
    continue;; esac
  case "$L" in "#"*|"") continue;; esac
  K="${L%%=*}"; V="${L#*=}"
  nvram set "$K=$V"
  KEYS="$KEYS $K"
done < "$F"
nvram commit
logger -t cfg-pia-wg "DNS SETTINGS: the settings saved before the last change are being put back"
carrier_before $WU
case "$KEYS" in *wan[01]_dns*|*dnspriv_enable*) service "restart_wan_dns $WU";; esac
case "$KEYS" in *dnspriv_*) service restart_stubby;; esac
case "$KEYS" in *dns_*|*dnssec_*) service restart_dnsmasq;; esac
[ -x /jffs/cfg-pia-wg/merlin-guard.sh ] && /jffs/cfg-pia-wg/merlin-guard.sh >/dev/null 2>&1
carrier_after $WU
rm -f "$F"
killall -HUP dnsmasq 2>/dev/null
sleep 2
OK=0
for NAME in www.cloudflare.com www.wikipedia.org; do
  for TRY in 1 2; do
    if nslookup "$NAME" 127.0.0.1 2>/dev/null | grep -q '^Name:'; then OK=1; break; fi
    sleep 2
  done
  [ "$OK" = 1 ] && break
done
if [ "$OK" = 1 ]; then echo "@@LOOKUP ok"; else echo "@@LOOKUP failed"; fi
)
if [ "$FW" = stock ] && [ "$MODE" = full ]; then
  DNSCHANGED=1
  cp "$D/dns-backup" /tmp/check-claims.dnsb 2>/dev/null
  printf 'service restart_stubby\nsleep 3\nif [ -f /tmp/check-claims.dnsb ]; then cat /tmp/check-claims.dnsb > %s; rm -f /tmp/check-claims.dnsb; fi\n' "$D/dns-backup" >> "$RESTORE"
  # 192.0.2.0/24 is kept for documentation, so nothing answers there.
  UKEYS="wan${WU}_dnsenable_x wan${WU}_dns1_x wan${WU}_dns2_x dnspriv_rulelist"
  uvals() { for K in $UKEYS; do echo "$K=$(nvram get "$K")"; done; }
  UOLD="$(uvals)"
  { echo "# check-claims"; echo "$UOLD"; } > "$D/dns-backup"
  nvram set wan${WU}_dnsenable_x=0; nvram set wan${WU}_dns1_x=192.0.2.53; nvram set wan${WU}_dns2_x=192.0.2.54
  nvram set dnspriv_rulelist='<192.0.2.53>853>>'
  nvram commit
  carrier_before "$WU"
  service "restart_wan_dns $WU" >/dev/null 2>&1; service restart_stubby >/dev/null 2>&1; service restart_dnsmasq >/dev/null 2>&1
  carrier_after "$WU" >/dev/null
  killall -HUP dnsmasq 2>/dev/null; sleep 3
  UDEAD=1; for NAME in www.cloudflare.com www.wikipedia.org; do nslookup "$NAME" 127.0.0.1 2>/dev/null | grep -q '^Name:' && UDEAD=0; done
  USAID="$(dns_put_back 2>/dev/null | grep -o '@@LOOKUP .*')"
  if [ "$UDEAD" = 0 ]; then unsettled DNS-undo "with DNS servers that answer nobody the router still looked names up, so a put-back would prove nothing"
  elif [ "$(uvals)" = "$UOLD" ] && [ "$USAID" = "@@LOOKUP ok" ] && [ ! -f "$D/dns-backup" ]; then pass DNS-undo "a save that stopped every lookup was put back from the app's backup: the old settings, and lookups answered"
  else fail DNS-undo "a save that stops the router's lookups is put back" "lookup: ${USAID:-none}; settings back: $([ "$(uvals)" = "$UOLD" ] && echo yes || echo no)"; fi
  [ -f /tmp/check-claims.dnsb ] && { cat /tmp/check-claims.dnsb > "$D/dns-backup"; rm -f /tmp/check-claims.dnsb; }
fi

# ---- 6. A tunnel stopped: its pinned devices are refused, not sent out the WAN ------------------
E=""; [ "$FW" = stock ] && E="$(gpins | awk -F'>' '$3 ~ /^[0-9]+$/' | head -1)"
if [ -n "$E" ]; then
  IP="${E%%>*}"; SL="${E##*>}"; GT=$((200 + SL))
  guard_settle
  # The guard's table without its default, as a rebuild leaves it until the guard's next run: with
  # the tunnel up, the device must be refused, not sent anywhere else.
  if handshake "wgc$SL"; then
    ip route del default dev "wgc$SL" table "$GT" 2>/dev/null
    R="$(route_of "$IP" 1.1.1.1)"
    [ "$R" = BLOCKED ] && pass "GUARD-wgc$SL-empty" "with wgc$SL up and the guard's table emptied of its default, $IP is refused" || fail "GUARD-wgc$SL-empty" "with the guard's table emptied of its default, $IP is refused" "it goes $R"
    "$D/guard.sh" >/dev/null 2>&1
    R="$(route_of "$IP" 1.1.1.1)"
    [ "$R" = "wgc$SL" ] && pass "GUARD-wgc$SL-refilled" "a guard run, as the app makes after its own actions, sent $IP back through wgc$SL" || fail "GUARD-wgc$SL-refilled" "a guard run sends $IP back through wgc$SL" "it goes $R"
  else
    info "GUARD-wgc$SL-empty" "wgc$SL has no handshake; not checked"
  fi
  # A service call can be dropped while another runs, so each is read back, and a check that
  # would be about a tunnel in the wrong state is not made.
  tunnel_stop "$SL"
  i=0; while [ "$i" -lt 30 ] && ip -o link show up | grep -q " wgc$SL:"; do sleep 1; i=$((i + 1)); done
  if ip -o link show up | grep -q " wgc$SL:"; then
    info "GUARD-wgc$SL-stopped" "wgc$SL didn't stop within 30s (the call may have been dropped); not checked"
  else
    guard_settle
    guard_check "wgc$SL-stopped"
    # The negative control (ID-364): with rule 91 gone, the same device must be seen going out, or
    # the check above couldn't tell a leak from the guard. Put back at once.
    ip rule del from "$IP" priority 91 2>/dev/null
    R="$(route_of "$IP" 1.1.1.1)"
    ip rule show | grep -q "^91:.*from $IP blackhole" || ip rule add from "$IP" blackhole priority 91
    case "$(no91_verdict "$R")" in
      out) pass "GUARD-wgc$SL-no91" "without rule 91, $IP's traffic goes $R: the check sees the leak rule 91 stops" ;;
      refused) fail "GUARD-wgc$SL-no91" "without rule 91, the check sees $IP's traffic go out" "it was still refused, so this check can't tell a leak from the guard" ;;
      *) fail "GUARD-wgc$SL-no91" "without rule 91, the check sees $IP's traffic go out" "route_of said $R" ;;
    esac
    R="$(route_of "$IP" 1.1.1.1)"
    [ "$R" = BLOCKED ] || fail "GUARD-wgc$SL-91back" "rule 91 put back" "$IP goes $R"
  fi
  T0="$(date +%s)"
  for TRY in 1 2; do
    tunnel_start "$SL"
    i=0; while [ "$i" -lt 45 ] && ! handshake "wgc$SL"; do sleep 1; i=$((i + 1)); done
    handshake "wgc$SL" && break
  done
  if handshake "wgc$SL"; then
    # No guard run from here: restart_vpnc raises firewall-start, and the run the hook asks for
    # refills the table 10 s after the last call (ID-364). Until then the device is refused.
    i=0; while [ "$i" -lt 45 ] && [ "$(route_of "$IP" 1.1.1.1)" != "wgc$SL" ]; do sleep 1; i=$((i + 1)); done
    TE=$(($(date +%s) - T0))
    R="$(route_of "$IP" 1.1.1.1)"
    [ "$R" = "wgc$SL" ] && pass "GUARD-wgc$SL-back" "$IP back through wgc$SL by the router's own events, ${TE}s after the tunnel was started" || fail "GUARD-wgc$SL-back" "$IP back through wgc$SL by the router's own events" "it goes $R, ${TE}s after the tunnel was started"
    guard_settle
    guard_check "wgc$SL-restarted"
  else
    fail "GUARD-wgc$SL-restarted" "wgc$SL came back" "no handshake after two restarts"
  fi
fi

[ "$MODE" = quick ] && { summary; exit "$FAILN"; }

# ---- 7m. Merlin: a second running slot takes over the router's lookups (ID-652) ------------------
# With the hold on, a second running slot that lists a held address must carry the router's lookups when the first
# stops: Merlin adds a slot's route to its DNS address only as it starts, and only the first slot gets one. The guard has
# one `ip rule` for each running slot that lists the address, at 1050 minus the slot, so the highest-numbered running
# slot wins. Two throwaway slots, wgc3 and wgc4, aimed at a documentation address that answers nothing, both listing a
# stand-in address named to the guard outright (GUARD_HOLD_ADDRS). The route is read straight after each stop, before the
# guard has run again: the fall-through to the next slot is the kernel's, with no event.
to_route() { ip route get 203.0.113.9 2>&1 | head -1 | sed 's/ src.*//'; }
to_mkslot() {
  TPRIV=$(wg genkey); TPUB=$(wg genkey | wg pubkey)
  nvram set wgc$1_desc=claims$1; nvram set wgc$1_addr=10.99.$1.2/32; nvram set wgc$1_priv="$TPRIV"; nvram set wgc$1_ppub="$TPUB"
  nvram set wgc$1_ep_addr=203.0.113.1; nvram set wgc$1_ep_port=51820; nvram set wgc$1_dns=203.0.113.9; nvram set wgc$1_aips=0.0.0.0/0
  nvram set wgc$1_mtu=1420; nvram set wgc$1_nat=0; nvram set wgc$1_alive=25; nvram set wgc$1_enforce=0; nvram set wgc$1_fw=0; nvram set wgc$1_enable=1
}
to_wait() { TI=0; while [ "$TI" -lt 20 ] && { [ "$2" = up ] && ! ip -o link show up | grep -q " wgc$1:" || [ "$2" = gone ] && ip -o link show | grep -q " wgc$1:"; }; do sleep 1; TI=$((TI + 1)); done; sleep 2; }
if [ "$FW" = merlin ]; then
  TG="$D/merlin-guard.sh"
  if [ ! -x "$TG" ] || [ -n "$(nvram get wgc3_desc)$(nvram get wgc3_enable)$(nvram get wgc4_desc)$(nvram get wgc4_enable)" ]; then
    info TAKEOVER-merlin "needs merlin-guard.sh and wgc3 and wgc4 unused; not checked"
  else
    TOSLOTS=1
    to_mkslot 3; to_mkslot 4
    service "start_wgc 3" >/dev/null 2>&1; to_wait 3 up; service "start_wgc 4" >/dev/null 2>&1; to_wait 4 up
    GUARD_HOLD_ADDRS=203.0.113.9 "$TG" hold >/dev/null 2>&1
    R="$(to_route)"
    case "$(takeover_verdict "$R" wgc4)" in
      right) pass TAKEOVER-first "with wgc3 and wgc4 both running, the router's lookups go through wgc4, the highest-numbered" ;;
      *) fail TAKEOVER-first "the highest-numbered running slot carries the router's lookups" "$R" ;;
    esac
    nvram set wgc4_enable=0; service "stop_wgc 4" >/dev/null 2>&1; to_wait 4 gone; nvram set wgc4_enable=1
    R="$(to_route)"
    case "$(takeover_verdict "$R" wgc3)" in
      right) pass TAKEOVER-second "with wgc4 stopped, and the guard not yet run again, the lookups go through wgc3" ;;
      *) fail TAKEOVER-second "the other running slot takes over when the first stops" "$R" ;;
    esac
    nvram set wgc3_enable=0; service "stop_wgc 3" >/dev/null 2>&1; to_wait 3 gone; nvram set wgc3_enable=1
    GUARD_HOLD_ADDRS=203.0.113.9 "$TG" hold >/dev/null 2>&1
    conntrack -D -p tcp -d 203.0.113.9 >/dev/null 2>&1
    hold_probe 203.0.113.9; LEAK="$(hold_conns 203.0.113.9)"
    case "$(hold_verdict "$(hold_in 203.0.113.9)" "$LEAK")" in
      held) pass TAKEOVER-none "with no slot running, a probe to the address left no connection by the WAN: the hold refuses it" ;;
      *) fail TAKEOVER-none "with no slot running the hold refuses the router's lookups" "$(hold_in 203.0.113.9), $LEAK connection(s)" ;;
    esac
    takeover_clean
  fi
fi

# ---- 7. DNS setups, each proved by a real rebuild ---------------------------------------------
W1="$(for S in "$D"/watchdog_wgc*.sh; do [ -f "$S" ] && echo "$S" && break; done)"
[ -n "$W1" ] || { info SETUP "no watchdog deployed; the DNS setups need one"; summary; exit "$FAILN"; }
WS="$(basename "$W1" .sh)"; WS="${WS#watchdog_}"; WSL="${WS#wgc}"
SDNS="$(nvram get "${WS}_dns" | tr -d ' ')"; SD1="${SDNS%%,*}"; SD2="${SDNS#*,}"; [ "$SD2" = "$SDNS" ] && SD2="$SD1"
# Router DNS that is NOT the slot's: the first DoT server, or Cloudflare's filtering one.
OTHER1=1.1.1.2; OTHER2=1.0.0.2; [ "$SD1" = 1.1.1.2 ] && { OTHER1=9.9.9.9; OTHER2=149.112.112.112; }

apply_dns() {  # $1 dns1 $2 dns2 $3 isp(0/1) $4 dot(0/1)
  DNSCHANGED=1
  nvram set wan${WU}_dnsenable_x="$3"; nvram set wan${WU}_dns1_x="$1"; nvram set wan${WU}_dns2_x="$2"; nvram set dnspriv_enable="$4"
  # Stock service takes the action and its unit as one argument.
  service "restart_wan_if $WU"
  sleep 10
  i=0; while [ "$i" -lt 60 ] && ! ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; do sleep 2; i=$((i + 1)); done
  sleep 5
}
applied() {  # $1 dns1 $3 isp $4 dot: read what the router is really using
  OK=1
  [ "$3" = 0 ] && ! grep -q "nameserver $1" /etc/resolv.conf && OK=0
  if [ "$4" = 1 ]; then grep -q 127.0.1.1 /tmp/resolv.dnsmasq || OK=0; else grep -q 127.0.1.1 /tmp/resolv.dnsmasq && OK=0; fi
  [ "$OK" = 1 ]
}
# The count of packets to the DoH server, through a rebuild. Counting rules only. A rebuild of the firewall wipes them, and
# one can come at any moment: on 2026-12-19 it came with the DHCP lease, in the second the rules went in, and the count was
# zero though every lookup had been encrypted (ID-936). So a missing rule is put back, and what it had counted is kept.
doh_rules() { iptables -vxnL OUTPUT 2>/dev/null | awk -v vs=" $VIPS " '$3 == "RETURN" && index(vs, " " $9 " ") && /dpt:443/ {s += $1; n++} END {print s + 0, n + 0}'; }
doh_add() { for V in $VIPS; do iptables -I OUTPUT -d "$V" -p tcp --dport 443 -j RETURN; done; }
doh_del() { for V in $VIPS; do while iptables -D OUTPUT -d "$V" -p tcp --dport 443 -j RETURN 2>/dev/null; do :; done; done; }
doh_watch() {  # until told to stop, writes: the packets counted so far, and how often the rules had to be put back
  DWANT="$(echo $VIPS | wc -w)"; DCARRY=0; DLAST=0; DG=0
  while [ ! -f /tmp/check-claims.stop ]; do
    # shellcheck disable=SC2046 # split into words on purpose
    set -- $(doh_rules)
    [ "$1" -gt "$DLAST" ] && DLAST="$1"
    if [ "$2" -lt "$DWANT" ]; then DCARRY=$((DCARRY + DLAST)); DLAST=0; DG=$((DG + 1)); doh_del; doh_add; fi
    echo "$((DCARRY + DLAST)) $DG" > /tmp/check-claims.doh
    usleep 300000
  done
}
rebuild() {  # $1 label, $2 expected: enc | plain | honest
  printf '0\n0\n' > "/tmp/watchdog_backoff_$WS"
  N0="$(wc -l < "/tmp/watchdog_$WS.log" 2>/dev/null || echo 0)"
  wg set "$WS" peer "$(nvram get "${WS}_ppub")" remove
  sleep 2
  # The router's own count of packets to the DoH server, so "encrypted" rests on more than the
  # watchdog's log.
  VIPS="$(sed -n 's/^DOHIPS="\(.*\)"$/\1/p' /tmp/check-claims-wd.sh | tr ',' ' ')"
  doh_add
  rm -f /tmp/check-claims.stop; echo "0 0" > /tmp/check-claims.doh
  doh_watch &
  POLL=$!
  T=240; bounded /bin/sh /tmp/check-claims-wd.sh foreground
  touch /tmp/check-claims.stop; wait "$POLL" 2>/dev/null
  read -r DC DGAPS < /tmp/check-claims.doh
  rm -f /tmp/check-claims.stop /tmp/check-claims.doh
  doh_del
  NEW="$(tail -n +"$((N0 + 1))" "/tmp/watchdog_$WS.log" 2>/dev/null | cut -c21-)"
  OKRB="$(echo "$NEW" | grep -c 'Reconfig SUCCESS')"
  SIGFAIL="$(echo "$NEW" | grep -c "failed PIA's signature check, so it is not used")"
  SIGFB="$(echo "$NEW" | grep -c 'Using the last server list that passed')"
  SIGERR="$(echo "$NEW" | grep -c "^ERROR: PIA's server list failed its signature check")"
  SIGSEL="$(echo "$NEW" | grep -c '^Selected server')"
  ENC="$(echo "$NEW" | grep -c 'Looked up .* over encrypted DNS')"
  PLAIN="$(echo "$NEW" | grep -c 'Encrypted lookup of .* failed\|Name lookups are NOT encrypted')"
  case "$2" in
    enc)
      DV="$(doh_count_verdict "$DC" "$DGAPS")"; DSAY=""; [ "$DGAPS" = 0 ] || DSAY="; a firewall rebuild wiped the count $DGAPS time(s), and it was carried on"
      if [ "$OKRB" != 1 ] || [ "$ENC" -lt 2 ] || [ "$PLAIN" != 0 ]; then fail "SETUP-$1" "rebuild with DoH" "success=$OKRB encrypted=$ENC plain=$PLAIN doh_packets=$DC; $(echo "$NEW" | grep -m1 ERROR | cut -c1-120)"
      elif [ "$DV" = counted ]; then pass "SETUP-$1" "rebuilt, every PIA name looked up over DoH ($DC packets to the DoH server, counted by the router$DSAY)"
      elif [ "$DV" = unsettled ]; then unsettled "SETUP-$1" "rebuilt, and the watchdog says its lookups were encrypted, but the router counted no packet while its counting rules were being wiped ($DGAPS time(s))"
      else fail "SETUP-$1" "rebuild with DoH" "the watchdog says its lookups were encrypted, and the router counted no packet to the DoH server"; fi ;;
    plain) [ "$ENC" = 0 ] && [ "$PLAIN" -ge 1 ] && pass "SETUP-$1" "no DoH claimed, and the log says the lookups were not encrypted (rebuilt=$OKRB)" || fail "SETUP-$1" "honest logging without DoH" "encrypted=$ENC plain=$PLAIN" ;;
    caoff) [ "$OKRB" = 0 ] && echo "$NEW" | grep -q 'addKey: curl exit 60' && pass "CA-off" "control: with the comparison taken out, another CA stops the rebuild at the key registration" || fail "CA-off" "control: with the comparison taken out, another CA stops the rebuild at the key registration" "rebuilt=$OKRB; $(echo "$NEW" | grep -m1 ERROR | cut -c1-120)" ;;
    # ID-325, section 8.
    sigfallback) [ "$OKRB" = 1 ] && [ "$SIGFAIL" = 1 ] && [ "$SIGFB" = 1 ] && pass "SIG-fallback" "a tampered list was refused, and the rebuild used the router's kept list: $(echo "$NEW" | grep -m1 'Using the last server list' | cut -c1-90)" || fail "SIG-fallback" "a tampered list is refused, and the kept list used" "rebuilt=$OKRB refused=$SIGFAIL fallback=$SIGFB; $(echo "$NEW" | grep -m1 ERROR | cut -c1-120)" ;;
    sigrefused) [ "$OKRB" = 0 ] && [ "$SIGFAIL" = 1 ] && [ "$SIGERR" = 1 ] && [ "$SIGSEL" = 0 ] && pass "SIG-refused" "with no kept list, a tampered list was refused and no server chosen from it" || fail "SIG-refused" "with no kept list, a tampered list is refused outright" "rebuilt=$OKRB refused=$SIGFAIL error=$SIGERR server_chosen=$SIGSEL" ;;
    signocheck) [ "$OKRB" = 1 ] && [ "$SIGFAIL" = 0 ] && [ "$SIGSEL" = 1 ] && pass "SIG-nocheck" "control: with the check taken out, the same tampered list was used, so SIG-refused can tell" || fail "SIG-nocheck" "control: with the check taken out, the tampered list is used" "rebuilt=$OKRB refused=$SIGFAIL server_chosen=$SIGSEL; without this the checks above prove nothing" ;;
  esac
  # Put the tunnel back for the next setup, whatever happened, and read it back.
  # shellcheck disable=SC2034 # only counts the tries
  for TRY in 1 2; do
    handshake "$WS" && break
    tunnel_start "$WSL"
    i=0; while [ "$i" -lt 45 ] && ! handshake "$WS"; do sleep 1; i=$((i + 1)); done
  done
  # The rebuild's tunnel restart and the watchdog both ask for a guard run, 10 s on (ID-364).
  [ "$FW" = stock ] && { guard_settle; guard_check "after-$1"; }
  [ "$FW" = stock ] && filter_check "after-$1"
  sleep 30
}
variant() {  # $1 doh_ips (or "" for none), $2 email 0/1: a copy of the deployed script
  sed -e "s/^DOHIPS=.*/DOHIPS=\"$1\"/" -e "s/^EMAIL_ON=.*/EMAIL_ON=\"$2\"/" "$W1" > /tmp/check-claims-wd.sh
  [ -z "$1" ] && sed 's/^DOHURL=.*/DOHURL=""/' /tmp/check-claims-wd.sh > /tmp/check-claims-wd.sh.new && mv /tmp/check-claims-wd.sh.new /tmp/check-claims-wd.sh
}
DOHIP="$(sed -n 's/^DOHIPS="\(.*\)"$/\1/p' "$W1")"

setup() {  # $1 label, $2 dns1, $3 dns2, $4 isp, $5 dot, $6 doh ("" none, "dead", else real), $7 expect, $8 email
  pin_watch start
  apply_dns "$2" "$3" "$4" "$5"
  pin_watch end "$1"
  if ! applied "$2" "$3" "$4" "$5"; then fail "SETUP-$1" "the DNS setup was applied" "resolv.conf: $(grep nameserver /etc/resolv.conf | tr '\n' ' ')"; return; fi
  info "SETUP-$1" "router DNS $(grep nameserver /etc/resolv.conf | awk '{print $2}' | tr '\n' ' '); DoT $5; the router's own route to $2: $(ip route get "$2" 2>&1 | head -1 | awk '{for (i = 1; i < NF; i++) if ($i == "dev") print $(i + 1)}')"
  case "$6" in dead) variant 192.0.2.1 "$8" ;; "") variant "" "$8" ;; *) variant "$DOHIP" "$8" ;; esac
  rebuild "$1" "$7"
}
# ---- 8. PIA's server list refused in a real rebuild (ID-325) -----------------------------------
# A copy of the deployed watchdog whose download is tampered with as it lands (tamper.sh, section
# 1b), so the rebuild meets a list that fails PIA's signature check exactly as it would meet a forged
# one. Three rebuilds: with the router's kept list, which must be used, and alerted; with none, which
# must be refused outright; and the control, the check taken out, where the tampered list must be
# used, or the first two couldn't tell a check that works from one that never runs. The last two
# keep their list in /tmp, so the router's kept list is never touched.
sig_variant() {  # $1 the kept list to use, $2 its date, $3 "nocheck" to take the check out
  variant "$DOHIP" "$SIGMAIL"
  awk -v t="$SLDIR/tamper.sh" -v nocheck="$3" '
    index($0, "if list_verified \"$TMPSRVRAW\"; then") == 1 { while ((getline l < t) > 0) print l }
    nocheck == "nocheck" && $0 == "list_verified() {" { print "list_verified() { head -1 \"$1\" > \"$SLDATA\"; return 0"; next }
    { print }' /tmp/check-claims-wd.sh > /tmp/check-claims-wd2.sh
  sed "s#^SLGOOD=.*#SLGOOD=\"$1\"#; s#^SLGOODDATE=.*#SLGOODDATE=\"$2\"#" /tmp/check-claims-wd2.sh > /tmp/check-claims-wd.sh
  rm -f /tmp/check-claims-wd2.sh
}
sigrebuilds() {
  if ! grep -q '^list_verified()' "$W1"; then
    info SIGRB "the deployed watchdog has no signature check (it is from before build 497); not checked"
  elif [ ! -f "$D/pia_servers_verified.txt" ]; then
    info SIGRB "no kept list on the router yet, so there is nothing to fall back on; not checked"
  else
    SIGMAIL=0; [ -n "$(nvram get "${WS}_wd_email_to")" ] && [ -n "$(nvram get "${WS}_wd_smtp_server")" ] && SIGMAIL=1
    rm -f /tmp/check-claims-nokept /tmp/check-claims-nokept.date
    sig_variant "$D/pia_servers_verified.txt" "$D/pia_servers_verified.date"
    rebuild sig-fallback sigfallback
    if [ "$SIGMAIL" = 1 ]; then
      echo "$NEW" | grep -q 'Alert email sent (SUCCESS)' && info SIG-mail "the fallback's alert email was sent: it should carry a SERVER LIST section saying the list failed PIA's signature check" || fail SIG-mail "the fallback's alert email was sent" "$(echo "$NEW" | grep -E 'Email (FAILED|not sent)' | tail -1 | cut -c1-150)"
    else
      info SIG-mail "no email settings on $WS; the fallback's alert email was not checked"
    fi
    sig_variant /tmp/check-claims-nokept /tmp/check-claims-nokept.date
    rebuild sig-refused sigrefused
    sig_variant /tmp/check-claims-nokept /tmp/check-claims-nokept.date nocheck
    rebuild sig-nocheck signocheck
    rm -f /tmp/check-claims-nokept /tmp/check-claims-nokept.date /tmp/check-claims-nokept.new
  fi
}
# ---- 9. A rebuild's token stays off curl's command line, and another CA is refused (ID-926, ID-927) --
# ASUS's curl writes every command line to /jffs/curllst, which the watchdog empties as it goes. A copy of the deployed
# watchdog that doesn't empty it keeps the whole rebuild's record to read: the key registration must be in it and the token
# must not. First a made-up token on a command line, to show the record catches one. The same rebuild starts with another
# authority's certificate in the CA's place, which must be gone by the end; then, with the comparison taken out, the rebuild
# must fail at the key registration, because curl trusts only what that file names.
record() { cat /jffs/curllst /jffs/curllst.[0-9]* 2>/dev/null; }
tokenrebuilds() {
  curllst_clear
  bounded curl -s --max-time 3 -G --data-urlencode "pt=check-claims-made-up" https://127.0.0.1:9/addKey
  [ "$(record | grep -c 'pt=check-claims-made-up')" -ge 1 ] && pass SECRET-token-control "control: a token on a command line is in curl's record" || fail SECRET-token-control "control: a token on a command line is in curl's record" "it is not there, so SECRET-token proves nothing"
  curllst_clear
  cp "$D/pia_ca.rsa.4096.crt" /tmp/check-claims-ca 2>/dev/null
  other_ca > "$D/pia_ca.rsa.4096.crt"
  variant "$DOHIP" 0
  sed 's#^\( *\): > /jffs/curllst$#\1: kept for check-claims#' /tmp/check-claims-wd.sh > /tmp/check-claims-wd.sh.new && mv /tmp/check-claims-wd.sh.new /tmp/check-claims-wd.sh
  rebuild token enc
  A="$(record | grep -c '/addKey')"; P="$(record | grep -cE '(^|[^A-Za-z])pt=')"; B="$(record | grep -c 'pubkey=')"
  curllst_clear
  [ "$A" -ge 1 ] && [ "$P" = 0 ] && [ "$B" = 0 ] && pass SECRET-token "a rebuild registered its key with the token on no command line" || fail SECRET-token "a rebuild registers its key with the token on no command line" "registrations=$A with a token=$P with a key=$B"
  if [ "$OKRB" = 1 ] && echo "$NEW" | grep -q "was not the one the app carries, and has been replaced" && cmp -s "$D/pia_ca.rsa.4096.crt" /tmp/check-claims-ca; then
    pass CA-rebuild "a rebuild with another CA in place put PIA's back, said so, and registered its key"
  else
    fail CA-rebuild "a rebuild with another CA in place puts PIA's back, says so, and registers its key" "rebuilt=$OKRB; $(echo "$NEW" | grep -m1 -E 'CA cert|ERROR' | cut -c1-120)"
  fi
  other_ca > "$D/pia_ca.rsa.4096.crt"
  variant "$DOHIP" 0
  sed 's/^ca_is_pias() {.*/ca_is_pias() { return 0; }/' /tmp/check-claims-wd.sh > /tmp/check-claims-wd.sh.new && mv /tmp/check-claims-wd.sh.new /tmp/check-claims-wd.sh
  rebuild ca-off caoff
  cat /tmp/check-claims-ca > "$D/pia_ca.rsa.4096.crt"; rm -f /tmp/check-claims-ca
}
[ -n "$DOHIP" ] || info SETUP "the deployed watchdog has no DoH server; the encrypted setups will say so"
if [ "$FW" = merlin ]; then
  # One rebuild with the router's DNS as it is: the DNS setups below are stock's question. The alert
  # email is sent, which proves Merlin's mail path end to end (MRL-8).
  variant "$DOHIP" 1
  rebuild as-is enc
  echo "$NEW" | grep -q 'Alert email sent (SUCCESS)' && pass MAIL-sent "the rebuild's SUCCESS email was sent" || fail MAIL-sent "the rebuild's SUCCESS email was sent" "$(echo "$NEW" | grep -E 'Email (FAILED|not sent)' | tail -1 | cut -c1-150)"
  sigrebuilds
  tokenrebuilds
  summary
  exit "$FAILN"
fi
setup same-as-slot-dot-off "$SD1" "$SD2" 0 0 real enc 0
setup same-as-slot-dot-on "$SD1" "$SD2" 0 1 real enc 0
setup different-dot-on "$OTHER1" "$OTHER2" 0 1 real enc 1
setup isp-dot-off "$OTHER1" "$OTHER2" 1 0 real enc 0
setup same-as-slot-doh-dead "$SD1" "$SD2" 0 0 dead plain 0
setup different-no-doh "$OTHER1" "$OTHER2" 0 0 "" plain 0
sigrebuilds
tokenrebuilds

summary
exit "$FAILN"
