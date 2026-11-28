// screens/dns_screen.dart - DNS (ID-594): where the router's lookups go, and every option for them.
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
// Three buttons: ROUTER DNS OPTIONS, which reads the router's DNS settings and can change them, and the two read-only
// windows that used to be on SETTINGS, ROUTER RESOLVER STATUS and ROUTER DNS ROUTING. Reading is free; the options
// screen's writes are paywalled. Each button has a line under it saying what it does, as SETTINGS does.

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import '../widgets/app_button.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/ssh_creds_dialog.dart';
import 'dns_options_screen.dart';
import 'router_dns_screen.dart';
import '../help_anchors.dart';

class DnsScreen extends StatefulWidget {
  const DnsScreen({super.key, this.testClientFactory});

  /// Replaces the SSH connection in tests.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;

  @override
  State<DnsScreen> createState() => _DnsScreenState();
}

class _DnsScreenState extends State<DnsScreen> {
  late SessionController _c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c = SessionScope.of(context);
  }

  /// The router login, asked for when the session has none; null when the user dismisses the prompt, which is a decision
  /// and not a failure to report.
  Future<(String, String, String)?> _credentials() async {
    final ip = _c.routerIp.trim(), user = _c.sshUsername.trim(), pass = _c.sshPassword;
    if (_c.canReuseRouterSession) return (ip, user, pass);
    final entered = await showDialog<(String, String, String)?>(
      context: context,
      builder: (_) => SshCredsDialog(
        helpAnchor: kHelpDns,
        initialIp: _c.routerIpPrefill,
        initialUser: user,
        initialPass: pass,
        verify: (ip, user, pass) => verifyRouterLogin(_c, ip, user, pass, testClientFactory: widget.testClientFactory),
      ),
    );
    if (entered == null || !mounted) return null;
    _c
      ..routerIp = entered.$1
      ..sshUsername = entered.$2
      ..sshPassword = entered.$3;
    return entered;
  }

  /// Opens a window on the shared router session, built by [screen] from the connection and the call that counts the
  /// session as connected once a read has reached the router.
  Future<void> _open(Widget Function(SSHClient client, VoidCallback onLoaded) screen) async {
    final creds = await _credentials();
    if (creds == null || !mounted) return;
    final (ip, user, pass) = creds;
    final client = _c.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
    await Navigator.of(context).push<void>(MaterialPageRoute(
      settings: RouteSettings(name: AppDestination.dns.routeName),
      builder: (_) => screen(client, () async {
        _c.routerConnected = true;
        await _c.rememberRouterIp(ip);
      }),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        destinationHeading(AppDestination.dns, key: const Key('dns_heading')),
        const SizedBox(height: 8),
        _row(
          'dns_options',
          'ROUTER DNS OPTIONS',
          'Shows where the router\'s own lookups go, and sets the resolver, the encryption, the protections and who carries them. '
              'Saving is paid; looking is free.',
          Icons.tune,
          () => _open((client, onLoaded) => DnsOptionsScreen(client: client, onLoaded: onLoaded)),
        ),
        _row(
          'dns_resolver_status',
          'ROUTER RESOLVER STATUS',
          'Checks the router is answering name lookups, and shows the files and settings behind them. Changes nothing.',
          Icons.troubleshoot_outlined,
          () => _open((client, onLoaded) => DnsReportScreen.resolver(client: client, onLoaded: onLoaded)),
        ),
        _row(
          'dns_routing',
          'ROUTER DNS ROUTING',
          "Shows where each device's, the router's and the watchdogs' lookups go: through a tunnel, or to the Internet. Changes nothing.",
          Icons.alt_route_outlined,
          () => _open((client, onLoaded) => DnsReportScreen.routing(client: client, onLoaded: onLoaded)),
        ),
      ]),
    );
  }

  Widget _row(String key, String label, String note, IconData icon, VoidCallback onTap) {
    final edge = AppButton.tint(ButtonRole.action, enabled: true);
    final tint = kDnsRowColours[key] ?? edge;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          key: Key(key),
          style: OutlinedButton.styleFrom(
            foregroundColor: tint,
            side: BorderSide(color: edge),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            alignment: Alignment.centerLeft,
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 18, color: tint),
          label: Text(label, style: TextStyle(color: tint, fontSize: 12)),
        ),
        const SizedBox(height: 6),
        Text(note, style: const TextStyle(color: kMuted, fontSize: 12)),
      ]),
    );
  }
}
