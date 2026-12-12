// test/unit/help_anchors_test.dart - every HELP button opens a README section that exists, and every screen and dialog has one
// (ID-739). The outcome: a user gets help for what they are doing, from the documentation that already exists.
import 'dart:io';

import 'package:cfg_pia_wg/help_anchors.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ids README.md writes for the HELP buttons, as `<a id="..."></a>` on a line of their own.
List<String> _readmeAnchors() => [
      for (final line in File('README.md').readAsLinesSync())
        if (RegExp(r'^<a id="[a-z0-9-]+"></a>$').hasMatch(line)) RegExp(r'"([^"]+)"').firstMatch(line)!.group(1)!,
    ];

void main() {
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
    // common_fields.dart (the class's constructor and the Dialog inside it) is not one.
    const progressOnly = {'lib/widgets/applying_panel.dart': 1, 'lib/screens/settings_screen.dart': 1, 'lib/widgets/common_fields.dart': 2};
    final dialog = RegExp(r'\b(AlertDialog|Dialog|FormCard)\(');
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

  test('the main menu has HELP too, opening the place to start', () {
    expect(File('lib/screens/main_menu_screen.dart').readAsStringSync(), contains("keyValue: 'menu_help'"));
    expect(kDestinationHelp[AppDestination.menu], kHelpContents, reason: 'the table of contents');
  });
}
