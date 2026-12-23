// widgets/ssh_creds_dialog.dart - the router login prompt used away from the router screens.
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
// ABOUT, SETTINGS and the router log are all reachable without ever visiting a router screen, so
// each needs a way to ask for credentials rather than sending the user away to fetch them. This is
// that ask, shared so the three cannot drift apart. Returns (ip, user, password), or null if
// dismissed; the caller writes them back to the session before connecting.

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_button.dart';
import 'help_button.dart';

import '../app_colors.dart';
import '../l10n.dart';
import '../router_session.dart' show routerConnectMessage;
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import 'common_fields.dart';
import '../plain_error.dart';

/// Logs in to the router with these credentials over the session's shared connection, and on
/// success records them the way the router screens do: the session counts as connected, so every
/// other screen reuses the login, and the address is remembered. Returns null on success, else
/// the reason in plain English. The [SshCredsDialog.verify] every caller passes (ID-155).
Future<String?> verifyRouterLogin(
  SessionController c,
  String ip,
  String user,
  String pass, {
  Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory,
}) async {
  c
    ..routerIp = ip
    ..sshUsername = user
    ..sshPassword = pass;
  try {
    await c.routerSession(() => testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass)).authenticated;
  } catch (e) {
    // Plain English in the dialog, the raw exception in the log (ID-108).
    c.logEntry(currentL10n.loginFailedLog(plainError(e)), isError: true);
    return routerConnectMessage(e, ip) ?? currentL10n.loginFailed(plainError(e));
  }
  c.routerConnected = true;
  await c.rememberRouterIp(ip);
  return null;
}

/// The router login for a screen that needs one: the session's own when it can be reused, else asked for with
/// [SshCredsDialog], its HELP at [helpAnchor]. Null when [prompt] is false and there is none, or when the user dismisses
/// the prompt, which every caller treats as a decision and not a failure to report. [reuse] false always asks, for a
/// link that is there to log in again. One copy for the router screens, which had five (ID-853).
Future<(String, String, String)?> routerCredentials(
  BuildContext context,
  SessionController c, {
  required String helpAnchor,
  bool prompt = true,
  bool reuse = true,
  Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory,
}) async {
  final user = c.sshUsername.trim(), pass = c.sshPassword;
  if (reuse && c.canReuseRouterSession) return (c.routerIp.trim(), user, pass);
  if (!prompt) return null;
  final entered = await showDialog<(String, String, String)?>(
    context: context,
    builder: (_) => SshCredsDialog(
      helpAnchor: helpAnchor,
      initialIp: c.routerIpPrefill,
      initialUser: user,
      initialPass: pass,
      verify: (ip, user, pass) => verifyRouterLogin(c, ip, user, pass, testClientFactory: testClientFactory),
    ),
  );
  if (entered == null || !context.mounted) return null;
  c
    ..routerIp = entered.$1
    ..sshUsername = entered.$2
    ..sshPassword = entered.$3;
  return entered;
}

class SshCredsDialog extends StatefulWidget {
  final String initialIp, initialUser, initialPass;

  /// Proves the login before the dialog closes, returning null when the router accepted it or the
  /// reason when it did not. Only then is the password manager told to save: the fields have to
  /// still be on screen for that, and a login that failed must not be offered for saving. Without
  /// it, closing the dialog cancelled the save, which is why ABOUT's login was never offered (ID-155).
  final Future<String?> Function(String ip, String user, String pass)? verify;

  /// The README section HELP opens: the one for the screen that asked for the login (ID-739).
  final String helpAnchor;

  const SshCredsDialog({
    super.key,
    required this.initialIp,
    required this.initialUser,
    required this.initialPass,
    required this.helpAnchor,
    this.verify,
  });

  @override
  State<SshCredsDialog> createState() => SshCredsDialogState();
}

class SshCredsDialogState extends State<SshCredsDialog> {
  // Same starting points as the router screens: session value if there is one, else the defaults.
  // initialIp already carries the precedence (session, then remembered, then factory default),
  // resolved by SessionController.routerIpPrefill at the call site.
  late final TextEditingController _ipCtrl = TextEditingController(text: widget.initialIp);
  // Username is left BLANK rather than defaulted to 'admin', for the reason the router screens
  // give: a password manager will not overwrite a field that already has content.
  late final TextEditingController _userCtrl = TextEditingController(text: widget.initialUser);
  late final TextEditingController _passCtrl = TextEditingController(text: widget.initialPass);
  bool _visible = false;
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _ipCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _onContinue() async {
    final ip = _ipCtrl.text.trim(), user = _userCtrl.text.trim(), pass = _passCtrl.text;
    if (ip.isEmpty || user.isEmpty || pass.isEmpty) {
      setState(() => _error = currentL10n.loginAllRequired);
      return;
    }
    final verify = widget.verify;
    if (verify != null) {
      // iOS offers to save a login only when its fields leave the screen, and Flutter's iOS engine
      // puts a still-focused field's view straight back after the save request, so let go of the
      // keyboard while the router is asked. The autofill context survives it (ID-441).
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _checking = true;
        _error = null;
      });
      final failure = await verify(ip, user, pass);
      if (!mounted) return;
      if (failure != null) {
        setState(() {
          _checking = false;
          _error = failure;
        });
        return;
      }
      // The router accepted these credentials: offer to save them, and only here.
      TextInput.finishAutofillContext();
    }
    Navigator.of(context).pop((ip, user, pass));
  }

  @override
  Widget build(BuildContext context) {
    // A Dialog with its own scroll view, not an AlertDialog: an AlertDialog puts its content in a
    // Flexible, and inside the app chrome (where the Scaffold has already taken the keyboard's
    // height off the body) that Flexible collapses to zero and the fields spill out of the card.
    // This is the same structure SlotParamsEditor uses.
    return FormCard(
      children: [
        Text(context.l10n.loginTitle, style: const TextStyle(color: kHighlight, fontSize: 14)),
        const SizedBox(height: 16),
        RouterIpField(controller: _ipCtrl),
        const SizedBox(height: 10),
        // Its own group, and the router IP is deliberately outside it - see
        // plan_autofill-credentials.md. cancel: dismissing the dialog asks nothing.
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SshUsernameField(controller: _userCtrl),
              const SizedBox(height: 10),
              SshPasswordField(controller: _passCtrl, visible: _visible, onToggle: () => setState(() => _visible = !_visible)),
            ],
          ),
        ),
        if (_error != null) ...[const SizedBox(height: 14), Text(_error!, style: const TextStyle(color: kError, fontSize: 12))],
        const SizedBox(height: 16),
        dialogButtons(widget.helpAnchor, [
          AppButton(
            keyValue: 'about_ssh_cancel',
            label: context.l10n.buttonCancel,
            role: ButtonRole.dismiss,
            onPressed: _checking ? null : () => Navigator.pop(context, null),
          ),
          AppButton(
            keyValue: 'about_ssh_continue',
            label: context.l10n.buttonContinue,
            busy: _checking,
            onPressed: _checking ? null : _onContinue,
          ),
        ]),
      ],
    );
  }
}
