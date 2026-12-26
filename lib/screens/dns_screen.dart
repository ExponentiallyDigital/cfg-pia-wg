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
// Three buttons: DNS SETTINGS, which reads the router's DNS settings and can change them, and the two read-only
// windows that used to be on SETTINGS, DNS STATUS and DNS PATHS. Reading is free; the options
// screen's writes are paywalled. Each button has a line under it saying what it does, as SETTINGS does.

import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_links.dart';
import '../l10n.dart';
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import '../widgets/app_button.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/ssh_creds_dialog.dart';
import 'dns_options_screen.dart';
import 'router_dns_screen.dart';
import '../help_anchors.dart';

class DnsScreen extends StatefulWidget {
  const DnsScreen({super.key, this.testClientFactory, this.open});

  /// The screen under DNS to go straight on to, as a link asks (ID-882): the same step as tapping its row, the router
  /// login included.
  final DnsPage? open;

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

  @override
  void initState() {
    super.initState();
    final page = widget.open;
    if (page == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openPage(page));
    });
  }

  Future<void> _openPage(DnsPage page) => _open((client, onLoaded) => switch (page) {
        DnsPage.settings => DnsOptionsScreen(client: client, onLoaded: onLoaded),
        DnsPage.status => DnsReportScreen.resolver(client: client, onLoaded: onLoaded),
        DnsPage.paths => DnsReportScreen.routing(client: client, onLoaded: onLoaded),
      });

  /// The router login, asked for when the session has none; null when the user dismisses the prompt, which is a decision
  /// and not a failure to report.
  Future<(String, String, String)?> _credentials() =>
      routerCredentials(context, _c, helpAnchor: kHelpDns, testClientFactory: widget.testClientFactory);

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
          currentL10n.dnsSettingsName,
          currentL10n.dnsSettingsNote,
          Icons.tune,
          () => _openPage(DnsPage.settings),
        ),
        _row(
          'dns_resolver_status',
          currentL10n.dnsStatusName,
          currentL10n.dnsStatusNote,
          Icons.troubleshoot_outlined,
          () => _openPage(DnsPage.status),
        ),
        _row(
          'dns_routing',
          currentL10n.dnsPathsName,
          currentL10n.dnsPathsNote,
          Icons.alt_route_outlined,
          () => _openPage(DnsPage.paths),
        ),
      ]),
    );
  }

  Widget _row(String key, String label, String note, IconData icon, VoidCallback onTap) {
    final edge = AppButton.tint(ButtonRole.action, enabled: true);
    final tint = kDnsRowColours[key] ?? edge;
    return NotedButton(keyValue: key, label: label, note: note, icon: icon, onTap: onTap, edge: edge, tint: tint);
  }
}
