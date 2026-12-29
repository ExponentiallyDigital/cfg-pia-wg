// test/unit/app_alert_used_test.dart - every pop-up scrolls when its text is taller than the phone (ID-1304).
//
// Twenty pop-ups lost the end of their text on small phones, because each was an AlertDialog of its own and Flutter's
// doesn't scroll. One had been put right and the rest left, so this reads all of lib/: a pop-up is an AppAlert, or a
// Dialog in one of the two files named here, which scroll themselves.
import 'dart:io';

import 'package:cfg_pia_wg/widgets/app_alert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Each file that may use [pattern], and how many times.
Map<String, int> _uses(String pattern) {
  final found = <String, int>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    final code = f.readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');
    final n = RegExp(pattern).allMatches(code).length;
    if (n > 0) found[f.path.replaceAll('\\', '/')] = n;
  }
  return found;
}

void main() {
  test('no pop-up is an AlertDialog of its own', () {
    expect(_uses(r'\b(AlertDialog(\.adaptive)?|SimpleDialog|CupertinoAlertDialog|AboutDialog)\('), {'lib/widgets/app_alert.dart': 1},
        reason: 'use AppAlert, which scrolls');
    // What should be there is: the search finds the pop-ups themselves.
    expect(_uses(r'\bAppAlert\(').values.fold<int>(0, (a, b) => a + b), greaterThan(25));
  });

  // FormCard scrolls whole. SETTINGS has the maximum VPNs form, which does too, and WIDGET KEY and SECURE STARTUP, whose
  // text scrolls between a heading and their buttons.
  test('a bare Dialog is only where it scrolls itself', () {
    expect(_uses(r'(?<![A-Za-z_])Dialog\('), {'lib/widgets/common_fields.dart': 1, 'lib/screens/settings_screen.dart': 3},
        reason: 'a new one needs its text to scroll: use AppAlert, or add it here once a test has reached its last line');
  });

  testWidgets('AppAlert: long text scrolls to its last line, with the title and the button in view', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: AppAlert(
        title: const Text('Title'),
        content: Column(children: [for (var i = 0; i < 60; i++) Text('line $i')]),
        actions: [TextButton(onPressed: () {}, child: const Text('OK'))],
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('line 59').hitTestable(), findsNothing);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    for (final text in ['Title', 'line 59', 'OK']) {
      expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
    }
  });
}
