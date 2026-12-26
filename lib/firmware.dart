// firmware.dart - Router firmware detection flag + the stock-only paths that hang off it.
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
// Detection runs once per app session, on entry to either router screen (see
// widgets/router_slots_screen.dart), and the answer is cached here for the life of the process.
// The cache is a library global rather than a SessionController field because RouterSlotService
// and RouterWatchdog have no controller — threading a parameter through their four factories
// would cost more churn than this interim step is worth. It disappears when the planned
// FirmwareService / RouterCommandStrategy abstraction lands.

import 'package:flutter/foundation.dart';
import 'help_anchors.dart';
import 'l10n.dart';

enum RouterFirmware { merlin, stock }

RouterFirmware? _cached;

/// The detected firmware. Defaults to [RouterFirmware.merlin] until detection sets it, so every
/// pre-existing code path keeps its original behaviour.
RouterFirmware get routerFirmware => _cached ?? RouterFirmware.merlin;

/// True once detection has succeeded this session. A failed probe deliberately leaves this false
/// so the next navigation re-runs the check.
bool get firmwareDetected => _cached != null;

bool get isStockFirmware => routerFirmware == RouterFirmware.stock;

void setRouterFirmware(RouterFirmware firmware) => _cached = firmware;

@visibleForTesting
void resetRouterFirmware() => _cached = null;

/// Maps raw `nvram get 3rd-party` output to a firmware, or null when it names something we do not
/// support. Empty output is stock: the key simply does not exist on stock firmware.
RouterFirmware? classifyFirmwareTag(String raw) {
  final tag = raw.trim();
  if (tag.toLowerCase().contains('merlin')) return RouterFirmware.merlin;
  if (tag.isEmpty) return RouterFirmware.stock;
  return null;
}

/// How a firmware is named to a person: `stock` or `Merlin`, or empty when it is not known.
String firmwareLabel(RouterFirmware? firmware) => switch (firmware) {
      RouterFirmware.stock => 'stock',
      RouterFirmware.merlin => 'Merlin',
      null => '',
    };

// ─── Paths ───────────────────────────────────────────────────────────────────────
// Stock has no jq or mail binary on $PATH; the user installs both here (README §4).
/// The app's own directory on the router. Holds the binaries the user installs for stock
/// (`jq`, `mailsend-go`) and the cached PIA CA certificate, on both firmwares.
const String kRouterAppDir = '/jffs/cfg-pia-wg';

/// Every script, boot file and helper program the app puts on the router can be read, changed and run by root alone
/// (ID-925). A number and never `+x`: the router's SSH sessions have a umask of 0000, so `+x` gave 777.
const String kRouterScriptMode = '700';

/// Makes the app's folder on the router, and closes it to every process but root, whatever made it (ID-925): until build
/// 617 it was 777, as that umask leaves it.
const String kMakeRouterAppDir = "mkdir -p '$kRouterAppDir' && chmod 755 '$kRouterAppDir'";
const String kStockJqPath = '$kRouterAppDir/jq';
const String kStockMailsendPath = '$kRouterAppDir/mailsend-go';

/// Where the watchdog script for [slot] lives. Not /jffs/scripts: that is Merlin's hook directory,
/// and everything else the app puts on the router is already under [kRouterAppDir].
String watchdogScriptPath(int slot) => '$kRouterAppDir/watchdog_wgc$slot.sh';

/// Stamped into a deployed watchdog script and reported in its alert emails, e.g.
/// `v0.8.34 build 404`. Set once at startup from PackageInfo; empty in tests and until that
/// completes, where the provenance line is simply omitted rather than guessed at.
String appVersionLabel = '';

/// Merlin runs cron entries from services-start; stock has no equivalent, so the app replaces an
/// unused init script that the firmware already executes at boot and on firewall restart
/// (ARCHITECTURE 4.1.4 and 7.4; the stock hook read from stock's source and measured on 2026-10-03).
const String kServicesStartPath = '/jffs/scripts/services-start';
/// The directory stock runs at boot, and the whole of the app's boot persistence on that firmware.
///
/// It exists because Download Master was installed. Without it a watchdog's cron entries do not
/// survive a reboot, so its absence is a precondition failure rather than a runtime one.
/// Prints `NONVRAM` only when `nvram` gives not even the model, which it always has. An empty `3rd-party` is stock's
/// normal answer, so on its own it can't tell stock from a read that failed (ID-1181).
const String kNvramAnswersCommand = r'[ -n "$(nvram get productid)" ] || echo NONVRAM';

const String kStockBootDir = '/opt/etc/init.d';

const String kS50Path = '$kStockBootDir/S50downloadmaster';

/// Shown when stock has no [kStockBootDir]. Names the cause in the user's terms rather than the
/// directory: nobody installs Download Master for its own sake, and "/opt/etc/init.d is missing"
/// sends them looking in the wrong place.
String get kBootDirMissingMessage => currentL10n.bootDirMissing;

/// The sibling init script, replaced by a do-nothing stub - see [kS50AsusLighttpdTemplate].
const String kS50LighttpdPath = '$kStockBootDir/S50asuslighttpd';

/// Where an original init script is kept before the app replaces it. The uninstall feature
/// renames these back, so a router can be returned to how it was found.
String originalScriptBackupPath(String path) => '$path.old';

String get kReadmePrereqUrl => helpUrl('4-prerequisites--requirements');

/// How to invoke jq for [firmware] (defaults to the detected one).
String jqCommand([RouterFirmware? firmware]) => (firmware ?? routerFirmware) == RouterFirmware.stock ? kStockJqPath : 'jq';
