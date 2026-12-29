// widgets/helper_offer.dart - Finding out which of stock's helper programs are missing, and offering to install them.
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
// MANAGE and WATCHDOG ask this when they connect. While the app is locked they don't, since nobody is asked to install
// something for a feature they can't use, so the slot list asks it after an unlock instead (ID-1290). Both use what is here,
// and each decides what comes next.

import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../binary_installer.dart';
import '../l10n.dart';
import '../plain_error.dart';
import '../router_slot_service.dart';
import '../session_controller.dart';
import 'error_presenter.dart';
import 'firmware_notice.dart';
import 'install_binaries_dialog.dart';

/// The helper programs that are absent, or older than the app's pin.
class MissingHelpers {
  const MissingHelpers(this.paths, this.installed);
  static const none = MissingHelpers([], {});

  final List<String> paths;

  /// The version the router has of each of [paths] that is there but older, by path (ID-838).
  final Map<String, String> installed;

  bool get isEmpty => paths.isEmpty;

  static Future<MissingHelpers> read(RouterSlotService svc, {required bool needMailsend}) async {
    final paths = await svc.missingStockBinaries(needMailsend: needMailsend);
    return paths.isEmpty ? none : MissingHelpers(paths, await svc.installedHelperVersions(paths));
  }
}

/// What came of the offer.
enum HelperOutcome {
  /// Installed. The caller reads the router again rather than assuming it.
  installed,

  /// INSTALL was chosen on the notice that follows an earlier refusal: read the router again, and offer again.
  askAgain,

  /// The user said no, now or on the notice.
  declined,

  /// The install failed, and has said so.
  failed,
}

/// Offers to install [missing], and does it if the user agrees. [busy] is told when the router is being changed.
///
/// A refusal is an informed choice - the dialog said what happens and where to read more - so it isn't followed by the same
/// information again. The next time in the session the notice is shown instead of the dialog, where it stops being a repeat
/// and starts being a reminder, and it has INSTALL on it.
Future<HelperOutcome> offerHelpers(
  BuildContext context,
  SessionController c,
  MissingHelpers missing, {
  required Future<SSHClient> Function() connect,
  required void Function(bool busy) busy,
}) async {
  final key = missing.paths.join(',');
  if (c.declinedBinaryInstalls.contains(key)) {
    if (!await showMissingBinariesNotice(context, c, missing.paths)) return HelperOutcome.declined;
    c.declinedBinaryInstalls.remove(key);
    return HelperOutcome.askAgain;
  }
  if (await showInstallBinariesDialog(context, c, missing.paths, installed: missing.installed) != InstallChoice.install) {
    c.declinedBinaryInstalls.add(key);
    return HelperOutcome.declined;
  }
  if (!context.mounted) return HelperOutcome.failed;
  FocusScope.of(context).unfocus(); // the dialog just handed focus back to a field
  busy(true);
  final String? failure;
  try {
    failure = await _install(missing.paths, connect, c);
  } finally {
    busy(false);
  }
  if (failure == null) return HelperOutcome.installed;
  // Not remembered as a refusal - the user said yes, the install failed, and trying again after fixing the cause is a
  // reasonable thing to want to do. The error names the cause, so nothing follows it: "Unable to locate" after it read as a
  // second, separate fault (ID-097).
  if (context.mounted) await AppErrors.system(context, c, currentL10n.installFailed(failure));
  return HelperOutcome.failed;
}

/// Installs each of [paths]. What went wrong, as a phrase that follows a colon, or null.
Future<String?> _install(List<String> paths, Future<SSHClient> Function() connect, SessionController c) async {
  try {
    final client = await connect();
    final installer = BinaryInstaller((cmd) async => utf8.decode(await client.run(cmd)).trim(), onLog: c.onLog);
    for (final path in paths) {
      final binary = kHelperBinaries[path];
      if (binary == null) continue;
      final result = await installer.install(binary);
      // No point installing the second one if the first failed for a shared reason.
      if (!result.ok) return '${binary.name}: ${result.error}';
    }
    return null;
  } catch (e) {
    return plainError(e);
  }
}
