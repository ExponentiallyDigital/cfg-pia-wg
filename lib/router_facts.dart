// lib/router_facts.dart - the router's own identity, for the box at the top of NETWORK (ID-706).
//
// Read from the router's NVRAM over the session the app already has; nothing is sent to anyone else, which is
// NETWORK's rule. Read-only. Measured on a Merlin router, 2026-11-25: `wan0_ipaddr` is the WAN address,
// `lan_hostname` the router's name (`computer_name` was empty), `lan_domain` the domain, `ddns_enable_x` 1 and
// `ddns_hostname_x` the DDNS name. Stock uses the same keys; that is ID-711's to check on a stock router.
//
// The WAN is the one carrying the traffic (ID-720): the unit whose `wanN_primary` is 1 is the one in use (`wan_primary` can be stale: it read 1 with the first WAN in use after a reboot that followed a failover), and `wans_dualwan` lists
// each unit's kind in order (`wan usb`). Measured the same day with the first WAN down and a phone on USB taking
// over: `wan1_primary` was 1, `wan0_ipaddr` read 0.0.0.0 and the address in use was `wan1_ipaddr`.

import 'l10n.dart';

/// What the router calls itself and where it is.
class RouterFacts {
  const RouterFacts({
    this.wanIp = '',
    this.wanUnit = 0,
    this.wanKind = '',
    this.ddns = '',
    this.hostname = '',
    this.domain = '',
    this.lanIp = '',
    this.reconfigOk = '',
    this.reconfigFail = '',
    this.reconfigSince = '',
  });

  /// The router's address on the WAN side, which behind a modem's NAT is not the public one.
  final String wanIp;

  /// The WAN unit carrying the traffic: 0 for the first, 1 when a second (a phone on USB, say) has taken over.
  final int wanUnit;

  /// The kind of that unit as the router lists it (`wan`, `usb`), or empty when not read.
  final String wanKind;

  /// The DDNS name, or empty when DDNS is off or has no name.
  final String ddns;
  final String hostname, domain, lanIp;

  /// The watchdogs' counts of reconfigures that worked and that failed, and the date they have been counted from
  /// (`cfg_pia_wg_reconfig_ok`, `cfg_pia_wg_reconfig_fail` and `cfg_pia_wg_sdate`, ID-740). Empty when not read.
  final String reconfigOk, reconfigFail, reconfigSince;

  /// What NETWORK shows for the WAN: the address alone for the first, and for a second the address with what it is,
  /// so a card that reads 10.x is not taken for the home connection.
  String get wanText {
    if (wanUnit == 0) return wanIp;
    final kind = switch (wanKind) {
      '' => '',
      'usb' => ', USB',
      _ => ', $wanKind',
    };
    final label = currentL10n.factsSecondaryWan(kind);
    return wanIp.isEmpty ? '($label)' : '$wanIp ($label)';
  }

  /// What the Router card says about the reconfigures, or empty when either count was not read as a number.
  String get reconfigText {
    if (int.tryParse(reconfigOk) == null || int.tryParse(reconfigFail) == null) return '';
    return reconfigSince.isEmpty
        ? currentL10n.factsReconfigs(reconfigOk, reconfigFail)
        : currentL10n.factsReconfigsSince(reconfigOk, reconfigFail, reconfigSince);
  }
}

/// One read-only command, a `KEY=value` line each. The unit is read first, and the address is that unit's.
const String kRouterFactsCommand = r'''U=0; [ "$(nvram get wan1_primary)" = 1 ] && U=1
echo "UNIT=$U"
echo "WAN=$(nvram get wan${U}_ipaddr)"
echo "WANKIND=$(nvram get wans_dualwan | awk -v n="$U" '{print $(n + 1)}')"
echo "DDNSON=$(nvram get ddns_enable_x)"
echo "DDNS=$(nvram get ddns_hostname_x)"
echo "HOST=$(nvram get lan_hostname)"
echo "DOMAIN=$(nvram get lan_domain)"
echo "LAN=$(nvram get lan_ipaddr)"
echo "RECOK=$(nvram get cfg_pia_wg_reconfig_ok)"
echo "RECFAIL=$(nvram get cfg_pia_wg_reconfig_fail)"
echo "RECSINCE=$(nvram get cfg_pia_wg_sdate)"''';

/// [raw] from [kRouterFactsCommand]. The DDNS name counts only when DDNS is switched on, since the router keeps
/// the name it had after DDNS is turned off. A unit that isn't 0 or 1 is not believed. Anything not given is empty.
RouterFacts parseRouterFacts(String raw) {
  final values = <String, String>{};
  for (final line in raw.split('\n')) {
    final i = line.indexOf('=');
    if (i > 0) values[line.substring(0, i).trim()] = line.substring(i + 1).trim();
  }
  final unit = int.tryParse(values['UNIT'] ?? '');
  return RouterFacts(
    wanIp: values['WAN'] ?? '',
    wanUnit: unit == 1 ? 1 : 0,
    wanKind: values['WANKIND'] ?? '',
    ddns: values['DDNSON'] == '1' ? values['DDNS'] ?? '' : '',
    hostname: values['HOST'] ?? '',
    domain: values['DOMAIN'] ?? '',
    lanIp: values['LAN'] ?? '',
    reconfigOk: values['RECOK'] ?? '',
    reconfigFail: values['RECFAIL'] ?? '',
    reconfigSince: values['RECSINCE'] ?? '',
  );
}
