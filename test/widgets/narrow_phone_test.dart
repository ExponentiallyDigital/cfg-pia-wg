// What shrinks or wraps on a narrow phone instead of being cut (ID-1232). Every whole screen, in every language at 320, 360 and
// 412 wide, is checked by the picture test in scripts/full-test.sh, which needs fonts a build server doesn't have.
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/widgets/app_scaffold.dart';
import 'package:cfg_pia_wg/widgets/common_fields.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  /// As wide as the app's monospace face draws it: the test's own font is a full square for each character.
  void phone(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 780);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 0.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('the header fits a 320 wide phone in $locale, and the maker line stays clear of the version', (tester) async {
      PackageInfo.setMockInitialValues(appName: 'cfg-pia-wg', packageName: 'cfg_pia_wg', version: '0.8.263', buildNumber: '633', buildSignature: '');
      phone(tester, 320);
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: AppHeaderBar(onMenu: () {})),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final maker = tester.getRect(find.text('Exponentially Digital')), version = tester.getRect(find.text('v0.8.263 (633)'));
      expect(maker.overlaps(version), isFalse);
    });
  }

  testWidgets('a field label too long for its field shrinks and is whole; a short one keeps its size', (tester) async {
    const long = 'Öffentlicher Schlüssel des Servers', short = 'MTU';
    phone(tester, 200);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          TextField(decoration: InputDecoration(label: FittedLabel(long))),
          TextField(decoration: InputDecoration(label: FittedLabel(short))),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    double scale(String text) => tester.getRect(find.text(text)).width / tester.getSize(find.text(text)).width;
    expect(tester.renderObject<RenderParagraph>(find.descendant(of: find.text(long), matching: find.byType(RichText))).didExceedMaxLines, isFalse);
    expect(tester.getRect(find.text(long)).right, lessThanOrEqualTo(200));
    expect(scale(long), lessThan(0.95));
    expect(scale(short), closeTo(1, 0.01));
  });
}
