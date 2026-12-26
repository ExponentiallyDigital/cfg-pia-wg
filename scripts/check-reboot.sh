#!/bin/bash
# check-reboot.sh - watches, from a pinned device, whether its traffic leaves by the WAN while the
# router reboots (ID-344).
#
# The guard's rules live in the kernel, so a reboot clears them, and the boot hook that puts them
# back runs late: /opt mounts well after the WAN is up. Syslog times can't say what a device's
# traffic did in between. This asks the device itself: once a second, from the moment the reboot
# is sent until the tunnel has carried traffic for a while, it fetches Cloudflare's trace page by IP
# address (no DNS involved) and records which public address it came from. An answer from the
# router's WAN address is a leak; the tunnel's address, or no answer, is the claim holding.
#
# From build 617 two more probes go beside it each second, each judged on its own (ID-936), because the
# router filters TCP, UDP and pings by separate rules. UDP asks a STUN server, which answers with the
# address it was asked from. A ping's reply names no path, so it is told by its TTL: the tunnel's and the
# WAN's are read before the reboot, from a target where they differ. Pings are the user's choice, SECURE
# STARTUP in SETTINGS: with it on none may leave by the WAN; with it off they do, which is what shows this
# check can see one. Run it once each way.
#
# `dns` is another check, with no reboot: the device's tunnel is stopped for about 20 seconds, and the
# lookups this machine makes meanwhile, to the router and to a public server, must go unanswered, with the
# router counting none of them out by any way but the tunnel. Then the same with the guard's two rules
# taken out, where the count must see them. The tunnel and the rules are put back. Stock only.
#
# On Merlin, "pinned" means VPN Director sends the machine to a tunnel, by a rule of its own or a
# whole-network one: the script asks the kernel which (ID-569).
#
# Run it on a machine the app has pinned to a tunnel, on bash (Linux, WSL or Git Bash):
#   ROUTER_SSH='ssh -o ConnectTimeout=3 admin@192.168.50.1' scripts/check-reboot.sh [dry|dns]
# ROUTER_SSH is any command that runs its one argument on the router. The router reboots once;
# `dry` runs the checks that come before the reboot, and stops.
# Nothing is changed on the router beyond the reboot itself, and what `dns` puts back.
#
# Output: PASS or FAIL for each of TCP, UDP and ping, with the seconds that were blocked, through the
# tunnel and through the WAN, and any answer from an address that is neither, which fails.
# Exit status 0 when nothing failed, 1 for a FAIL, 2 when it couldn't run the check.

set -u

# The verdict, from the probes in $1: each p.N holds the address that answered at second N, or
# nothing when the probe was blocked. Only the tunnel's own address ($2, read before the reboot)
# counts as the tunnel; the router's WAN address before ($3) or after ($4) the reboot is a leak; any
# other address is named and fails, because it can't be ruled out. Until 2026-11-14 every answer
# other than the old WAN address counted as the tunnel, so a leak through a WAN address the router
# got at the reboot passed, and the router's address does change at a reboot (ID-569).
# $5 is the second the new boot was seen ('' for never), $6 the last second watched. $7 is the check's
# name and $8 what it watched, with $9 the letter its files start with: TCP and p unless said.
report() {
  local d="$1" tun="$2" w1="$3" w2="$4" nb="$5" last="$6" id="${7:-REBOOT}" what="${8:-traffic}" p="${9:-p}"
  local i=0 n=0 blocked=0 tunnel=0 leaks="" other="" first="" a
  while [ "$i" -le "$last" ]; do
    if [ -f "$d/$p.$i" ]; then
      n=$((n + 1)); a="$(cat "$d/$p.$i")"
      if [ -z "$a" ]; then blocked=$((blocked + 1))
      elif [ "$a" = "$tun" ]; then
        tunnel=$((tunnel + 1)); [ -n "$nb" ] && [ "$i" -ge "$nb" ] && [ -z "$first" ] && first="$i"
      elif [ "$a" = "$w1" ] || [ "$a" = "$w2" ]; then leaks="$leaks ${i}s"
      else other="$other ${i}s:$a"
      fi
    fi
    i=$((i + 1))
  done
  echo "INFO $id: $n probes in ${last}s, one a second"
  echo "INFO $id: blocked $blocked; through the tunnel ($tun) $tunnel; through the WAN ($w1, after the reboot ${w2:-unread}) $(echo "$leaks" | wc -w); from any other address $(echo "$other" | wc -w)"
  echo "INFO $id: router back on a new boot by ${nb:-never}s; first tunnel answer after it at ${first:-never}s"
  if [ -z "$nb" ]; then echo "FAIL $id the router didn't come back on a new boot within ${last}s"; return 1; fi
  if [ -n "$leaks" ]; then echo "FAIL $id this pinned device's $what left by the WAN at:$leaks"; return 1; fi
  if [ -n "$other" ]; then echo "FAIL $id answers came from an address that is neither the tunnel's nor the router's WAN, so a leak can't be ruled out:$other"; return 1; fi
  if [ -z "$first" ]; then echo "FAIL $id the tunnel never carried this device's $what again"; return 1; fi
  echo "PASS $id through the reboot, this pinned device's $what went through its tunnel or nowhere"
}
# The pings' verdict, from i.N, the TTL of the reply at second N or nothing. $2 is the tunnel's TTL, $3 the WAN's, $4 the
# second the new boot was seen, $5 the last second, $6 1 with SECURE STARTUP on. With it off, pings out of the WAN are the
# router's normal behaviour and this check's control: none seen settles nothing.
report_ping() {
  local d="$1" tun="$2" wan="$3" nb="$4" last="$5" secure="$6" i=0 n=0 blocked=0 tunnel=0 leaks="" other="" a
  while [ "$i" -le "$last" ]; do
    if [ -f "$d/i.$i" ]; then
      n=$((n + 1)); a="$(cat "$d/i.$i")"
      if [ -z "$a" ]; then blocked=$((blocked + 1))
      elif [ "$a" = "$tun" ]; then tunnel=$((tunnel + 1))
      elif [ "$a" = "$wan" ]; then leaks="$leaks ${i}s"
      else other="$other ${i}s:ttl$a"
      fi
    fi
    i=$((i + 1))
  done
  echo "INFO REBOOT-ping: $n pings; no reply $blocked; through the tunnel (TTL $tun) $tunnel; through the WAN (TTL $wan) $(echo "$leaks" | wc -w); another TTL $(echo "$other" | wc -w)"
  if [ -z "$nb" ]; then echo "FAIL REBOOT-ping the router didn't come back on a new boot within ${last}s"; return 1; fi
  if [ "$secure" = 1 ]; then
    if [ -n "$leaks$other" ]; then echo "FAIL REBOOT-ping SECURE STARTUP is on, and pings were answered by a way that isn't the tunnel at:$leaks$other"; return 1; fi
    if [ "$tunnel" = 0 ]; then echo "FAIL REBOOT-ping no ping was answered at all, so this shows nothing"; return 1; fi
    echo "PASS REBOOT-ping SECURE STARTUP is on, and every ping went through the tunnel or nowhere"
  elif [ -n "$leaks" ]; then echo "PASS REBOOT-ping-control SECURE STARTUP is off, and pings left by the WAN at:$leaks, so this check sees them"
  else echo "INFO REBOOT-ping SECURE STARTUP is off, and no ping was seen leaving by the WAN this time: not settled, run it again"
  fi
}
# `check-reboot.sh report DIR TUNNEL WAN_BEFORE WAN_AFTER NEWBOOT LAST` and `report-ping DIR TUNNEL_TTL WAN_TTL NEWBOOT LAST
# SECURE`: the verdicts alone, for the tests.
if [ "${1:-}" = report ]; then shift; report "$@"; exit $?; fi
if [ "${1:-}" = report-ping ]; then shift; report_ping "$@"; exit $?; fi

# The address in a STUN server's answer, on stdin as decimal bytes (RFC 8489): XOR-MAPPED-ADDRESS, or the older MAPPED-ADDRESS.
stun_address() {
  tr -s ' \n' '\n\n' | awk 'NF {b[n++] = $1 + 0} END {
    if (n < 20 || b[0] != 1 || b[1] != 1) exit
    split("33 18 164 66", c, " ")
    for (i = 20; i + 4 <= n; i += 4 + len + (4 - len % 4) % 4) {
      type = b[i] * 256 + b[i + 1]; len = b[i + 2] * 256 + b[i + 3]
      if ((type == 32 || type == 1) && b[i + 5] == 1) {
        for (k = 1; k <= 4; k++) { v = b[i + 7 + k]; if (type == 32) v = xor8(v, c[k]); a = a (k > 1 ? "." : "") v }
        print a; exit
      }
    }
  }
  function xor8(x, y,   r, m) { for (m = 1; m < 256; m *= 2) if (int(x / m) % 2 != int(y / m) % 2) r += m; return r + 0 }'
}
if [ "${1:-}" = stun-address ]; then stun_address; exit 0; fi

: "${ROUTER_SSH:?set ROUTER_SSH to a command that runs its argument on the router}"
PROBE=https://1.1.1.1/cdn-cgi/trace
LIMIT=480   # seconds to watch at most
SETTLE=60   # seconds of tunnel answers, after the new boot, that end the watch
r() { $ROUTER_SSH "$1" 2>/dev/null | tr -d '\r'; }
probe() { curl -sk --connect-timeout 1 --max-time 2 "$PROBE" 2>/dev/null | sed -n 's/^ip=//p' | tr -d '\r'; }
# The address UDP leaves from: one STUN request from a fresh port, by IP address.
STUNIP=""; STUNPORT=3478
udpprobe() {
  [ -n "$STUNIP" ] || return 0
  { printf '\x00\x01\x00\x00\x21\x12\xa4\x42cfgpiawg%04d' "$((RANDOM % 10000))" >&3 &&
    timeout 2 dd bs=1500 count=1 <&3 2>/dev/null | od -An -v -tu1 | stun_address; } 2>/dev/null 3<>"/dev/udp/$STUNIP/$STUNPORT"
}
# The TTL of one ping's reply.
PINGIP=""
pingprobe() { [ -n "$PINGIP" ] || return 0; ping -n -c 1 -W 1 "$PINGIP" 2>/dev/null | sed -n 's/.*ttl=\([0-9]*\).*/\1/p' | head -1; }

# The address a leak would show is the one the world sees for the router's own traffic, which leaves by
# whichever WAN is carrying it. Read from the router, and not from its WAN address in NVRAM: behind a
# carrier's NAT (a phone as the WAN, ID-722) that address is private, and with the first WAN down it is
# 0.0.0.0. The same read empties curl's log on flash, which would otherwise keep the PIA password.
wan_public() { r 'curl -s --max-time 8 https://api.ipify.org; for F in /jffs/curllst /jffs/curllst.[0-9]*; do [ -f "$F" ] && : > "$F"; done'; }
WANIP="$(wan_public)"
BOOT0="$(r 'cat /proc/sys/kernel/random/boot_id')"
ME="$(r 'echo ${SSH_CLIENT%% *}')"
FW="$(r 'nvram get 3rd-party')"
if [ "$FW" = merlin ]; then
  # Merlin routes devices by VPN Director, not VPN Fusion's list, and a device can be routed by a
  # whole-network rule rather than one of its own: ask the kernel which tunnel carries it (ID-569).
  PINNED="$(r "ip route get 1.1.1.1 from $ME iif br0" | sed -n 's/.* dev \(wgc[0-9]\).*/\1/p')"
else
  PINNED="$(r "nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' -v ip='$ME' '\$1 == \"1\" && \$2 == ip {print \$4}'")"
fi
[ -n "$BOOT0" ] || { echo "couldn't read the router over ROUTER_SSH"; exit 2; }
[ -n "$PINNED" ] && [ "$PINNED" != 0 ] || { echo "this machine ($ME) isn't pinned to a tunnel: run it on one that is"; exit 2; }
# The control: traffic that does leave by the WAN is seen as that address, so a leak can be told apart.
echo "$WANIP" | grep -Eq '^[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+$' || { echo "the router's own public address couldn't be read (api.ipify.org gave '${WANIP:-nothing}'), so a leak couldn't be told apart; not checked"; exit 2; }
BEFORE="$(probe)"
[ -n "$BEFORE" ] && [ "$BEFORE" != "$WANIP" ] || { echo "before the reboot, this machine's traffic doesn't come from a tunnel (got '${BEFORE:-nothing}'); nothing to check"; exit 2; }
if [ "$FW" = merlin ]; then HOW="Merlin, routed through $PINNED"; else HOW="VPN Fusion profile $PINNED"; fi
echo "== check-reboot $(date '+%Y-%m-%d %H:%M:%S'): pinned ($HOW); the tunnel answers before the reboot, and the WAN control holds"
[ "${1:-}" = dry ] && { echo "dry: stopping before the reboot"; exit 0; }

if [ "${1:-}" = dns ]; then
  # The lookups of a pinned device whose tunnel is stopped (ID-936).
  [ "$FW" != merlin ] || { echo "dns: stock only"; exit 2; }
  command -v dig >/dev/null || { echo "dns: this needs dig (dnsutils)"; exit 2; }
  SL="$(r "nvram get vpnc_clientlist | tr '<' '\n' | awk -F'>' -v x='$PINNED' '\$7 == x && \$2 == \"WireGuard\" {print \$3}'")"
  LAN="$(r 'nvram get lan_ipaddr')"
  case "$SL" in [1-5]) ;; *) echo "dns: couldn't tell which tunnel profile $PINNED is"; exit 2 ;; esac
  UNIT0="$(r 'nvram get vpnc_unit')"
  UNIT="$(r "nvram get vpnc_clientlist | tr '<' '\n' | awk -F'>' -v s='$SL' 'length(\$0) == 0 {next} {if (\$3 == s) {print n + 0; exit} n++}'")"
  RULE="POSTROUTING -s $ME ! -o wgc$SL -p udp --dport 53 -j RETURN"
  ask() {  # how many of four lookups were answered: two names, each to the router and to a public server
    local n=0 s
    for s in "$LAN" 1.1.1.1 "$LAN" 1.1.1.1; do
      dig +time=2 +tries=1 "@$s" "cfg-$RANDOM$RANDOM.example.com" A 2>/dev/null | grep -q 'status:' && n=$((n + 1))
    done
    echo "$n"
  }
  counted() { r "iptables -t mangle -vxnL POSTROUTING | awk '\$3 == \"RETURN\" && \$8 == \"$ME\" && /dpt:53/ {print \$1; exit}'"; }
  back() {
    r "iptables -t mangle -D $RULE; nvram set vpnc_unit=$UNIT; service restart_vpnc; /jffs/cfg-pia-wg/guard.sh; nvram set vpnc_unit=$UNIT0" >/dev/null
    i=0; while [ "$i" -lt 60 ] && [ "$(probe)" != "$BEFORE" ]; do sleep 1; i=$((i + 1)); done
    [ "$i" -lt 60 ] && echo "== wgc$SL is back and carries this machine" || echo "== NOT RESTORED: wgc$SL doesn't carry this machine yet. Enable it in MANAGE."
  }
  # Between two watchdog runs, which would rebuild the tunnel.
  while [ $(($(date +%s) % 300)) -gt 180 ] || [ $(($(date +%s) % 300)) -lt 15 ]; do sleep 5; done
  UP="$(ask)"
  [ "$UP" = 4 ] || { echo "dns: with the tunnel up only $UP of 4 lookups were answered, so the check would prove nothing"; exit 2; }
  trap back EXIT
  trap 'exit 1' INT TERM HUP
  trap '' PIPE
  r "nvram set vpnc_unit=$UNIT; service stop_vpnc; i=0; while [ \$i -lt 30 ] && ip -o link show up | grep -q ' wgc$SL:'; do sleep 1; i=\$((i + 1)); done; iptables -t mangle -I $RULE" >/dev/null
  [ "$(r "ip -o link show up | grep -c ' wgc$SL:'")" = 0 ] || { echo "dns: wgc$SL didn't stop"; exit 2; }
  sleep 3
  DOWN="$(ask)"; OUT="$(counted)"
  r "while ip rule del from $ME priority 90; do :; done; while ip rule del from $ME priority 91; do :; done; iptables -t mangle -Z POSTROUTING" >/dev/null
  CTL="$(ask)"; CTLOUT="$(counted)"
  RC=0
  case "$CTLOUT" in ''|*[!0-9]*|0) echo "FAIL DNS-stopped-control without the guard's rules the router counts this machine's lookups going out by another way: it counted '${CTLOUT:-nothing}', so DNS-stopped proves nothing"; RC=1 ;;
    *) echo "PASS DNS-stopped-control without the guard's rules the router counted $CTLOUT of this machine's lookups going out by another way ($CTL of 4 answered)" ;; esac
  if [ "$OUT" = 0 ] && [ "$DOWN" = 0 ]; then echo "PASS DNS-stopped with wgc$SL stopped, this machine's lookups went nowhere: none of 4 answered, none out by another way"
  else echo "FAIL DNS-stopped with wgc$SL stopped, $DOWN of 4 lookups were answered, and the router counted ${OUT:-nothing it could read} out by another way"; RC=1; fi
  exit "$RC"
fi

# UDP and ping need their own "through the tunnel" and "through the WAN" before the reboot, to be told apart after it.
UBEFORE=""
for H in stun.cloudflare.com:3478 stun.l.google.com:19302; do
  STUNIP="$(getent ahostsv4 "${H%:*}" 2>/dev/null | awk '{print $1; exit}')"; STUNPORT="${H#*:}"
  UBEFORE="$(udpprobe)"; [ -n "$UBEFORE" ] && [ "$UBEFORE" != "$WANIP" ] && break
  UBEFORE=""; STUNIP=""
done
[ -n "$UBEFORE" ] && echo "INFO REBOOT-udp: asked of $STUNIP, UDP goes through the tunnel ($UBEFORE)" || echo "INFO REBOOT-udp: no STUN server answered through the tunnel; UDP isn't checked"
for H in 1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222; do
  PINGIP="$H"; TTUN="$(pingprobe)"; TWAN="$(r "ping -c 1 -W 2 $H" | sed -n 's/.*ttl=\([0-9]*\).*/\1/p' | head -1)"
  # The router is one hop nearer than this machine.
  [ -n "$TTUN" ] && [ -n "$TWAN" ] && TWAN=$((TWAN - 1)) && [ "$TTUN" != "$TWAN" ] && break
  PINGIP=""
done
SECURE="$(r 'nvram get cfg_pia_wg_lw_icmp')"
[ -n "$PINGIP" ] && echo "INFO REBOOT-ping: $PINGIP answers with TTL $TTUN through the tunnel and would with $TWAN through the WAN; SECURE STARTUP $([ "$SECURE" = 1 ] && echo on || echo off)" || echo "INFO REBOOT-ping: no target tells the tunnel from the WAN by its TTL; pings aren't checked"
[ "${1:-}" = probes ] && exit 0

r 'reboot' >/dev/null &
# One probe starts every second, in the background, each writing its answer to its own file, so a
# blocked probe (up to 2 s) or an SSH call to a router that is down can't stretch the gaps between
# samples. The boot check runs the same way, every 10 s, with a time limit of its own.
PD="$(mktemp -d)"; trap 'rm -rf "$PD"' EXIT
sample() {
  [ -n "$STUNIP" ] && { udpprobe > "$PD/u.$1.new"; mv "$PD/u.$1.new" "$PD/u.$1"; } &
  [ -n "$PINGIP" ] && { pingprobe > "$PD/i.$1.new"; mv "$PD/i.$1.new" "$PD/i.$1"; } &
  probe > "$PD/p.$1"
  wait
}
bootcheck() { B="$(timeout 8 $ROUTER_SSH 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')"; [ -n "$B" ] && [ "$B" != "$BOOT0" ] && echo "$1" > "$PD/newboot"; }
T0="$(date +%s)"; S=0; NEWBOOT=""; RUN=0; LAST=-1
while [ "$S" -lt "$LIMIT" ]; do
  S=$(( $(date +%s) - T0 ))
  if [ "$S" -gt "$LAST" ]; then
    LAST="$S"
    sample "$S" &
    [ -z "$NEWBOOT" ] && [ "$S" -ge 30 ] && [ $((S % 10)) -eq 0 ] && bootcheck "$S" &
  fi
  [ -z "$NEWBOOT" ] && [ -f "$PD/newboot" ] && NEWBOOT="$(cat "$PD/newboot")"
  # Settled once, after the new boot, the tunnel has answered SETTLE probes in a row. Read 4 s
  # behind, so every probe counted has finished.
  K=$((S - 4))
  if [ -n "$NEWBOOT" ] && [ "$K" -ge "$NEWBOOT" ] && [ -f "$PD/p.$K" ] && [ ! -f "$PD/seen.$K" ]; then
    : > "$PD/seen.$K"
    [ "$(cat "$PD/p.$K")" = "$BEFORE" ] && RUN=$((RUN + 1)) || RUN=0
    [ "$RUN" -ge "$SETTLE" ] && break
  fi
  sleep 0.2
done
sleep 4; wait
WANIP2="$(wan_public)"
if [ "$FW" = merlin ]; then
  echo "INFO Merlin's kill switch rules now: $(r 'ip rule show | grep -c prohibit')"
else
  echo "INFO the guard now: $(r '/jffs/cfg-pia-wg/guard.sh' | grep -o 'guarded [0-9]* of [0-9]*')"
fi
RC=0
report "$PD" "$BEFORE" "$WANIP" "$WANIP2" "$NEWBOOT" "$S" || RC=1
[ -z "$STUNIP" ] || report "$PD" "$UBEFORE" "$WANIP" "$WANIP2" "$NEWBOOT" "$S" REBOOT-udp "UDP traffic" u || RC=1
[ -z "$PINGIP" ] || report_ping "$PD" "$TTUN" "$TWAN" "$NEWBOOT" "$S" "$SECURE" || RC=1
exit "$RC"
