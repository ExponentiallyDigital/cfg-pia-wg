// widget_status_service.dart - the widget's status read, over the app's existing session (ID-376).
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
// [kWidgetStatusCommand] is two things at once, deliberately: it is what [WidgetStatusService.read]
// runs over the app's own (password or key) session today, AND it is what the widget's restricted
// key will be allowed to run once ID-376's next step installs it - the same command either way, so
// what the app reads with your login is exactly what the widget would read with its own. Built with
// single quotes around the separator on purpose: a restricted key's `command="…"` value sits inside
// double quotes in `authorized_keys`, and this string is meant to go there unescaped (see
// widget_key.dart's `widgetKeyRestriction`, which still escapes defensively in case that ever
// changes).
import 'package:dartssh2/dartssh2.dart';

import 'default_connection.dart' show defaultSlotFrom;
import 'device_assignment.dart';
import 'firmware.dart' show kRouterAppDir;
import 'merlin_vpn_director.dart';
import 'router_command.dart';
import 'router_script_integrity.dart' show brokenWatchdogSlots, kWatchdogHeadsAndTailsCommand;
import 'router_slot_service.dart' show kHandshakeAgesCommand, kUpInterfacesCommand;
import 'widget_status.dart';

/// The marker itself, as it appears in the command's OUTPUT - `echo` strips the shell quoting
/// that gets it there safely, so this is what [WidgetStatusService.read] splits on.
const String _marker = '@@CFGPIAWG-WIDGET@@';

/// The same marker, single-quoted for use as a shell word - see this file's header for why single
/// quotes, not double.
const String _sep = "'$_marker'";

/// Stock's profile list with each profile's user name and password blanked: a phone holding the widget's key reads
/// nothing it could log in with (ID-1181). The app's parser uses neither.
const String _kProfilesWithoutLogins = r"""nvram get vpnc_clientlist | awk 'BEGIN { RS = "<"; ORS = ""; FS = ">"; OFS = ">" } { sub(/\n$/, ""); if (NF > 4) { $4 = ""; $5 = "" } print (NR > 1 ? "<" : "") $0 } END { print "\n" }'""";

/// One round trip: everything [buildWidgetStatus] needs, in the order [WidgetStatusService.read]
/// expects it back. Merlin's part comes last (ID-570, ID-571), so a widget key made before it reads
/// the stock part as it always has; on stock, that part is empty.
const String kWidgetStatusCommand = 'echo $_sep; $_kProfilesWithoutLogins; '
    'echo $_sep; nvram get vpnc_dev_policy_list; '
    'echo $_sep; $kUpInterfacesCommand; '
    'echo $_sep; $kHandshakeAgesCommand; '
    'echo $_sep; nvram get dhcp_staticlist; '
    'echo $_sep; nvram get custom_clientlist; '
    'echo $_sep; nvram get cfg_device_list; '
    // A device names itself in these, so the marker is taken out of them: one in a name would shift every later section.
    'echo $_sep; cat /jffs/nmp_cl_json.js 2>/dev/null | sed \'s/$_marker//g\'; '
    'echo $_sep; cat /tmp/nmp_cache.js 2>/dev/null | sed \'s/$_marker//g\'; '
    // ID-488: the watchdogs' schedules and scripts, so a broken watchdog shows. A key made before
    // this build runs the read without them, which reads as nothing broken until GENERATE is run again.
    'echo $_sep; cru l 2>/dev/null; '
    'echo $_sep; $kWatchdogHeadsAndTailsCommand; '
    'echo $_sep; nvram get 3rd-party; '
    'echo $_sep; $kMerlinSlotsCommand; '
    'echo $_sep; cat $kVpnDirectorRulelistPath 2>/dev/null; '
    // Stock's AiMesh client list and paired nodes (ID-807), last, so a key made before them reads as it did.
    'echo $_sep; cat /tmp/clientlist.json 2>/dev/null; '
    'echo $_sep; nvram get cfg_relist; '
    // The default connection (ID-844): stock's vpnc_default_wan, and the LAN Merlin's whole-network rule is for. The
    // app rewrites widget-read.sh on every connection (ID-467), so every widget key reads these after one.
    'echo $_sep; nvram get vpnc_default_wan; '
    'echo $_sep; nvram get lan_ipaddr; '
    'echo $_sep; nvram get lan_netmask; '
    'echo $_sep';

/// Where the widget's read lives on the router (ID-467). The widget's key runs this script and
/// nothing else, so its `authorized_keys` line is about 210 characters, not 750: the web interface's
/// Authorized Keys box takes 2999, and four of the long lines filled 3503 (measured 2026-11-04).
const String kWidgetReadScriptPath = '$kRouterAppDir/widget-read.sh';

/// The widget key's forced command: the script, read by the shell. Only root can change the script,
/// and root can already change the keys, so the restriction is as strong as the inline read was.
const String kWidgetKeyCommand = '/bin/sh $kWidgetReadScriptPath';

/// The script itself: [kWidgetStatusCommand], under a header saying what it is. The app puts it back
/// as this version has it on every connection, paid or not, wherever a widget key uses it.
const String kWidgetReadScript = '#!/bin/sh\n'
    "# widget-read.sh - auto-generated by cfg-pia-wg: the home screen widget's read (ID-467).\n"
    '# Its key may run this and nothing else. The app keeps it as its version has it.\n'
    '$kWidgetStatusCommand\n';

/// Reads [kWidgetStatusCommand] over [client] and turns it into [WidgetStatus] - the I/O half;
/// widget_status.dart's [buildWidgetStatus] is the pure half this hands off to, and is what the
/// unit tests exercise in bulk. This class only has to be trusted to read the right things and
/// split them apart correctly, which is what its own tests check with a canned reply.
class WidgetStatusService {
  WidgetStatusService(this.client, {this.onLog, this.clock = DateTime.now});

  final SSHClient client;
  final void Function(String message, {bool isError, bool isSuccess, bool isWarning})? onLog;

  /// Where [WidgetStatus.checkedAt] comes from. Injected so a caller that also stamps its own
  /// "now" - widget_refresh.dart does, for the widget's age line - can hand both the same clock
  /// rather than reading it twice and getting two answers.
  final DateTime Function() clock;

  Future<WidgetStatus> read() async {
    final parts = (await runRouterCommand(client, kWidgetStatusCommand, allowFailure: true, onLog: onLog)).stdout.split(_marker);
    String at(int i) => i + 1 < parts.length ? parts[i + 1].trim() : '';

    // Merlin has neither of stock's lists: its slots and VPN Director's rules, in the same shapes
    // (ARCHITECTURE 6.10, measured on Merlin 3004.388.13_0, 2026-11-12 to 2026-11-14).
    final merlin = at(11) == 'merlin';
    final devices = buildDeviceList(
      nmpClJson: at(7),
      nmpCache: at(8),
      customClientlist: at(5),
      dhcpStaticlist: at(4),
      cfgDeviceList: at(6),
      // Stock's own reads only on stock (ID-807); Merlin's list is right without them.
      mesh: (clientlist: merlin ? '' : at(14), nodes: merlin ? '' : at(15)),
    );
    return buildWidgetStatus(
      vpncClientlist: merlin ? parseMerlinSlots(at(12)).map((r) => r.serialise()).join('<') : at(0),
      devicePolicyList: merlin ? serialiseDevicePolicyList(merlinPolicies(parseVpnDirectorRules(at(13)))) : at(1),
      live: (upInterfaces: at(2), handshakeAges: at(3)),
      devices: devices,
      checkedAt: clock(),
      brokenWatchdogs: brokenWatchdogSlots(cronList: at(9), headsAndTails: at(10)),
      defaultSlot: defaultSlotFrom(
          merlin: merlin, defaultWan: at(16), clientlist: at(0), rulelist: at(13), lanIp: at(17), lanMask: at(18)),
    );
  }
}
