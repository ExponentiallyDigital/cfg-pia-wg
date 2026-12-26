// help_anchors.dart - Where each screen's and dialog's HELP button opens the README (ID-739).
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
// Every anchor is an id written into README.md as `<a id="help-..."></a>` above its heading, not the id GitHub makes from the
// heading's words and number: those moved when DNS became 5.6, and every screen below it opened the top of the page. These do
// not move when a section is renumbered or renamed. test/unit/help_anchors_test.dart reads README.md and fails when an anchor
// here has no id there, and when a screen or a dialog has no HELP button.

import 'l10n.dart';
import 'session_controller.dart';

const String _repoDocs = 'https://github.com/ExponentiallyDigital/cfg-pia-wg/blob/main';

/// `.es` when the app is in Spanish, and so on: each language's README and quick start keep the English ones' anchors (ID-1055).
String get _docLanguage => currentL10n.localeName == englishL10n.localeName ? '' : '.${currentL10n.localeName}';

String get kReadmeUrl => '$_repoDocs/README$_docLanguage.md';

/// The short guide the first-start pop-up offers (ID-866).
String get kQuickStartUrl => '$_repoDocs/QUICKSTART$_docLanguage.md';

// The README's table of contents, which the main menu's HELP opens, then the preparation the app needs from the router.
const String kHelpContents = 'contents';
const String kHelpPrerequisites = 'help-prerequisites';
const String kHelpBinaries = 'help-binaries';

/// HOME's notice that Download Master's folder is gone (ID-1177).
const String kHelpDownloadMaster = 'help-download-master';

// One for each screen of the menu.
const String kHelpStandalone = 'help-standalone';
const String kHelpManage = 'help-manage';
const String kHelpWatchdog = 'help-watchdog';
const String kHelpDevices = 'help-devices';

/// DEVICES' DELETE popup: what deleting a stale device record also takes with it (ID-971).
const String kHelpDevicesDelete = 'help-devices-delete';
const String kHelpNetwork = 'help-network';
const String kHelpDns = 'help-dns';
const String kHelpRouterLog = 'help-router-log';
const String kHelpAppLog = 'help-app-log';
const String kHelpSettings = 'help-settings';
const String kHelpAbout = 'help-about';
const String kHelpExit = 'help-exit';

// The parts of a screen that have a section of their own.
const String kHelpSlotChoice = 'help-slot-choice';
const String kHelpEmail = 'help-email';
const String kHelpGuard = 'help-guard';
const String kHelpRename = 'help-rename';
const String kHelpRules = 'help-rules';
const String kHelpWidgetKey = 'help-widget-key';

/// The purchase screen's: what the unlock gives, what stays free and Restore (ID-989).
const String kHelpUnlock = 'help-unlock';

// What the app does to the router, and what to do when something goes wrong.
const String kHelpNotes = 'help-notes';
const String kHelpWhatItDoes = 'help-what-it-does';

/// The README section for each destination's screen. HOME is the place to start.
const Map<AppDestination, String> kDestinationHelp = {
  AppDestination.menu: kHelpContents,
  AppDestination.standalone: kHelpStandalone,
  AppDestination.manageRouter: kHelpManage,
  AppDestination.watchdog: kHelpWatchdog,
  AppDestination.deviceAssignment: kHelpDevices,
  AppDestination.network: kHelpNetwork,
  AppDestination.dns: kHelpDns,
  AppDestination.routerLog: kHelpRouterLog,
  AppDestination.log: kHelpAppLog,
  AppDestination.settings: kHelpSettings,
  AppDestination.about: kHelpAbout,
};

/// The README opened at [anchor], or at the top when there is none.
String helpUrl(String anchor) => anchor.isEmpty ? kReadmeUrl : '$kReadmeUrl#$anchor';
