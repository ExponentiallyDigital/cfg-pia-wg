// test/unit/help_anchors_test.dart - every HELP button opens a README section that exists, and every screen and dialog has one
// (ID-739). The outcome: a user gets help for what they are doing, from the documentation that already exists.
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/help_anchors.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ids README.md writes for the HELP buttons, as `<a id="..."></a>` on a line of their own.
List<String> _readmeAnchors() => [
      for (final line in File('README.md').readAsLinesSync())
        if (RegExp(r'^<a id="[a-z0-9-]+"></a>$').hasMatch(line)) RegExp(r'"([^"]+)"').firstMatch(line)!.group(1)!,
    ];

void main() {
  // A section added to README.md and not to a translated copy is found here (ID-1055, ID-443).
  for (final code in kAppLanguages.keys.where((c) => c != 'en')) {
  test('README.$code.md has the sections README.md has, level for level', () {
    List<int> levels(String path) {
      var fenced = false;
      final found = <int>[];
      for (final line in File(path).readAsLinesSync()) {
        if (line.startsWith('```')) fenced = !fenced;
        final heading = RegExp('^(#{1,6}) ').firstMatch(line);
        if (!fenced && heading != null) found.add(heading.group(1)!.length);
      }
      return found;
    }

    expect(levels('README.$code.md'), levels('README.md'));
  });

  // HELP opens the translated README at the same anchors (ID-1055).
  test('README.$code.md has every id README.md has, and each of its own links lands on one', () {
    final theirs = File('README.$code.md').readAsStringSync();
    final ids = {for (final m in RegExp('<a id="([^"]+)"').allMatches(theirs)) m.group(1)};
    final english = {for (final m in RegExp('<a id="([^"]+)"').allMatches(File('README.md').readAsStringSync())) m.group(1)};
    expect(english.difference(ids), isEmpty);
    expect({for (final m in RegExp(r'\]\(#([^)]+)\)').allMatches(theirs)) m.group(1)}.difference(ids), isEmpty);
    for (final doc in ['QUICKSTART.$code.md']) {
      final linked = RegExp('README\\.$code\\.md#([^)]+)\\)').allMatches(File(doc).readAsStringSync()).map((m) => m.group(1));
      expect(linked.toSet().difference(ids), isEmpty, reason: doc);
    }
  });
  }

  test('every anchor in help_anchors.dart is an id in README.md, and no id is written twice', () {
    final all = _readmeAnchors();
    expect(all.toSet().length, all.length, reason: 'a duplicate id opens the first one');
    final anchors = all.toSet();
    final source = File('lib/help_anchors.dart').readAsStringSync();
    final used = RegExp(r"const String kHelp\w+ = '([^']+)';").allMatches(source).map((m) => m.group(1)!).toList();
    expect(used.length, greaterThan(20), reason: 'the constants were read');
    final missing = [for (final a in used) if (!anchors.contains(a)) a];
    expect(missing, isEmpty, reason: 'a README id was removed: its HELP buttons would open the top of the page');
  });

  test('every destination has a section of its own', () {
    for (final d in AppDestination.values) {
      expect(kDestinationHelp[d], isNotNull, reason: d.title);
    }
    final screens = [for (final d in AppDestination.values) if (d != AppDestination.menu) kDestinationHelp[d]];
    expect(screens.toSet().length, screens.length, reason: 'no two screens share a section');
  });

  // Counted by file, so a new dialog without HELP fails here, whichever screen it belongs to. The exceptions are the dialogs that
  // only show progress: they have no buttons at all, and nothing to be helped with until they end.
  test('every dialog has a HELP button', () {
    // FormCard (ID-859) is the frame three dialogs share: each use is a dialog that needs HELP, and its own definition in
    // common_fields.dart (the class's constructor and the Dialog inside it) is not one. AppAlert (ID-1304) is the same in app_alert.dart.
    const progressOnly = {'lib/widgets/applying_panel.dart': 1, 'lib/screens/settings_screen.dart': 1, 'lib/widgets/common_fields.dart': 2, 'lib/widgets/app_alert.dart': 2};
    final dialog = RegExp(r'\b(AppAlert|AlertDialog|Dialog|FormCard)\(');
    final help = RegExp(r'\b(dialogActions|dialogButtons|HelpButton)\(');
    final short = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll('\\', '/');
      final text = f.readAsStringSync();
      final dialogs = dialog.allMatches(text).length - (progressOnly[path] ?? 0);
      final helps = help.allMatches(text).length;
      if (dialogs > 0 && helps < dialogs) short.add('$path: $dialogs dialogs, $helps HELP');
    }
    expect(short, isEmpty);
  });

  test('every screen that draws its own buttons instead of the scaffold\'s HOME has a HELP button', () {
    final help = RegExp(r'\b(HelpButton|logHelpButton)\(');
    final short = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll('\\', '/');
      if (path == 'lib/screens/main_menu_screen.dart') continue; // its HELP is a row of the menu
      final text = f.readAsStringSync();
      if (text.contains('showClose: false') && !help.hasMatch(text)) short.add(path);
    }
    expect(short, isEmpty);
  });

  // ID-993: the list of where each HELP goes, so a new or changed one is looked at. A target is right when its section is
  // about what the button sits on. `destination` is the shared MANAGE and WATCHDOG screen's own, and `helpAnchor` is passed in
  // by whoever opens the popup.
  test('every HELP button opens the section on the list', () {
    final target = RegExp(r'(?:dialogActions\(|dialogButtons\(|logHelpButton\(|[Aa]nchor: )\s*(_helpAnchor|[\w.]*[Aa]nchor\b|kHelp\w+)');
    final found = <String, Set<String>>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll('\\', '/').substring(4);
      if (path == 'help_anchors.dart' || path == 'widgets/help_button.dart') continue;
      final targets = target.allMatches(f.readAsStringSync()).map((m) => m.group(1)!).toSet();
      if (targets.isNotEmpty) found[path] = targets;
    }
    expect(found, {
      'screens/about_screen.dart': {'kHelpAbout'},
      'screens/dns_options_screen.dart': {'kHelpDns'},
      'screens/dns_screen.dart': {'kHelpDns'},
      'screens/log_screen.dart': {'kHelpAppLog'},
      'screens/network_screen.dart': {'kHelpNetwork'},
      'screens/report_screen.dart': {'kHelpAbout'},
      'screens/router_dns_screen.dart': {'kHelpDns'},
      'screens/router_log_screen.dart': {'kHelpRouterLog'},
      'screens/settings_screen.dart': {'kHelpSettings', 'kHelpWidgetKey'},
      'screens/slot_params_editor.dart': {'kHelpManage'},
      'screens/standalone_config_screen.dart': {'kHelpStandalone'},
      'watchdog_dialog.dart': {'kHelpWatchdog'},
      'widgets/app_drawer.dart': {'kHelpExit'},
      'widgets/app_scaffold.dart': {'helpAnchor'},
      'widgets/device_assignment_screen.dart': {'kHelpDevices', 'kHelpDevicesDelete'},
      'widgets/error_presenter.dart': {'kHelpNotes'},
      'widgets/firmware_notice.dart': {'kHelpPrerequisites'},
      'widgets/install_binaries_dialog.dart': {'kHelpBinaries'},
      'widgets/log_copy.dart': {'helpAnchor'},
      'widgets/log_frame.dart': {'widget.helpAnchor'},
      'widgets/log_size_dialog.dart': {'kHelpSettings'},
      'widgets/paywall.dart': {'kHelpUnlock'},
      'widgets/language_dialog.dart': {'kHelpSettings'},
      'widgets/quickstart_offer.dart': {'kHelpContents'},
      'widgets/region_picker_sheet.dart': {'widget.helpAnchor', 'helpAnchor'},
      'widgets/slot_modal.dart': {'_helpAnchor', 'kHelpManage', 'kHelpWatchdog', 'helpAnchor'},
      'widgets/ssh_creds_dialog.dart': {'widget.helpAnchor', 'helpAnchor'},
    });
  });

  test('the main menu has HELP too, opening the place to start', () {
    expect(File('lib/screens/main_menu_screen.dart').readAsStringSync(), contains("keyValue: 'menu_help'"));
    expect(kDestinationHelp[AppDestination.menu], kHelpContents, reason: 'the table of contents');
  });
}
