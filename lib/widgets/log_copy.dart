// widgets/log_copy.dart - COPY on ROUTER LOG and APP LOG, with what identifies this network taken out.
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

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../router_command.dart';
import '../router_log_scrub.dart';
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import 'ssh_creds_dialog.dart';

/// Puts [text] on the clipboard with its credentials and the network's identifiers taken out (ID-937, ID-994), and says
/// what was done. The device names are read from the router only when the session already has a login: copying never
/// asks for one. [helpAnchor] is the screen's, for [routerCredentials].
///
/// armAutoClear: false - a log is not a credential, and the 60-second wipe would take back what was just copied.
Future<void> copyScrubbedLog(
  BuildContext context,
  SessionController c,
  String text, {
  required String helpAnchor,
  Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory,
}) async {
  final creds = await routerCredentials(context, c, helpAnchor: helpAnchor, prompt: false, testClientFactory: testClientFactory);
  NetworkNames? names;
  if (creds != null) {
    final (ip, user, pass) = creds;
    try {
      final client = c.routerSession(() => testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
      names = parseNetworkNames((await runRouterCommand(client, kNetworkNamesCommand)).stdout);
    } catch (_) {
      // Said to the user below: the names are still in the copy.
    }
  }
  final log = scrubRouterLog(text, names: names ?? (devices: {}, hosts: {}), secrets: c.secretForms);
  await c.copyToClipboard(log.text, armAutoClear: false);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(copiedLogMessage(log.count, namesRead: names != null))));
}
