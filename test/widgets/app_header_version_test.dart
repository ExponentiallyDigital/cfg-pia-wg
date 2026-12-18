// The header line of every screen shows the version with its build number in brackets (ID-877): "v0.8.242 (612)",
// where it said "v0.8.242". Only that line changes; ABOUT's own label is a separate string.
import 'package:cfg_pia_wg/widgets/app_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  void mockPackage({String version = '0.8.242', String build = '612'}) {
    PackageInfo.setMockInitialValues(
      appName: 'cfg-pia-wg',
      packageName: 'cfg_pia_wg',
      version: version,
      buildNumber: build,
      buildSignature: '',
    );
  }

  Future<void> pumpHeader(WidgetTester tester) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AppHeaderBar(onMenu: () {}))),
      );

  testWidgets('the header shows the version and the build number in brackets', (tester) async {
    mockPackage();
    await pumpHeader(tester);
    await tester.pump();
    expect(find.text('v0.8.242 (612)'), findsOneWidget);
    expect(find.text('v0.8.242'), findsNothing, reason: 'the old text, without the build');
  });

  testWidgets('it follows the package, not a fixed string', (tester) async {
    mockPackage(version: '1.2.3', build: '45');
    await pumpHeader(tester);
    await tester.pump();
    expect(find.text('v1.2.3 (45)'), findsOneWidget);
  });

  testWidgets('it says v... until the version has loaded', (tester) async {
    mockPackage();
    await pumpHeader(tester);
    expect(find.text('v...'), findsOneWidget);
    await tester.pump();
    expect(find.text('v...'), findsNothing);
  });
}
