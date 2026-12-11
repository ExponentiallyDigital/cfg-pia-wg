// test/widgets/install_binaries_dialog_test.dart - consent to put an executable on a router.
//
// The dialog's job is not to look right, it is to make the choice an informed one. So the tests
// are about what it discloses and what it treats as consent: the user must see what is being
// downloaded and where it lands, must be told that declining leaves the screen unusable, and a
// dismissal must never be read as agreement.
import 'package:cfg_pia_wg/binary_installer.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/install_binaries_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SessionController controller;
  setUp(() => controller = SessionController(clipboardWriter: (_) async {}));
  tearDown(() => controller.dispose());

  /// The choice the dialog will report, completed once the user acts on it.
  late Future<InstallChoice> pending;

  /// Opens the dialog. The result is read from [pending] after acting on it - returning it from
  /// here would mean awaiting a future that only completes once the test has tapped something.
  Future<void> open(WidgetTester tester, List<String> missing, {Map<String, String> installed = const {}}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => pending = showInstallBinariesDialog(context, controller, missing, installed: installed),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('names each binary, its version and where it will be written', (tester) async {
    await open(tester, [kStockJqPath, kStockMailsendPath]);
    await tester.pumpAndSettle();

    // Provenance in full - the user is agreeing to run an executable on their own hardware.
    expect(find.textContaining('jq ${kJqBinary.version}'), findsOneWidget);
    expect(find.textContaining('mailsend-go ${kMailsendBinary.version}'), findsOneWidget);
    expect(find.textContaining(kStockJqPath), findsOneWidget);
    expect(find.textContaining(kStockMailsendPath), findsOneWidget);
    expect(find.textContaining('github.com'), findsWidgets);

    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });

  testWidgets('shows the checksum it will hold the download to', (tester) async {
    // Asked for on hardware: "where can I find what our known checksum is?" Saying a checksum is
    // verified without showing which one asks the user to take on trust the very thing being
    // verified. Shown in full so it can be compared against the project's published checksums.
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    expect(find.textContaining(kJqBinary.assets['aarch64']!.sha256), findsOneWidget);

    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });

  testWidgets('says the download is checksum-checked', (tester) async {
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    expect(find.textContaining('checksum'), findsOneWidget);
    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });

  testWidgets('the README reference is a real link, not just words', (tester) async {
    // Reported on hardware: users tap it, because the same words ARE a link on the notice that
    // follows this dialog. Plain text there and a link there is the kind of inconsistency that
    // reads as a broken link rather than a deliberate difference.
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();

    final rich = tester.widget<Text>(find.byKey(const Key('install_binaries_readme_link')));
    final spans = (rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    final link = spans.firstWhere((s) => s.text == 'Prerequisites in README.md');
    expect(link.recognizer, isNotNull, reason: 'the link text must be tappable');

    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });

  testWidgets('states up front that declining leaves the screen unusable', (tester) async {
    // The whole point of saying this before the choice rather than after it.
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    expect(find.textContaining('remain unavailable'), findsOneWidget);
    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });

  testWidgets('INSTALL returns install, NOT NOW returns decline', (tester) async {
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('install_binaries_confirm')));
    await tester.pumpAndSettle();
    expect(await pending, InstallChoice.install);

    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    expect(await pending, InstallChoice.decline);
  });

  testWidgets('DISMISSING the dialog is a decline, never consent', (tester) async {
    // A stray back gesture must not be read as permission to write to someone's router.
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byKey(const Key('install_binaries')))).pop();
    await tester.pumpAndSettle();
    expect(await pending, InstallChoice.decline);
  });

  testWidgets('modal depth is balanced, so the error presenter is not left confused', (tester) async {
    expect(controller.modalsOpen, isFalse);
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    expect(controller.modalsOpen, isTrue);
    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
    expect(controller.modalsOpen, isFalse);
  });

  testWidgets('a path with no known binary declines instead of showing an empty dialog', (tester) async {
    await open(tester, ['/jffs/cfg-pia-wg/something-else']);
    expect(await pending, InstallChoice.decline);
    expect(find.byKey(const Key('install_binaries')), findsNothing);
    expect(controller.modalsOpen, isFalse, reason: 'no dialog was opened, so none may be counted');
  });

  // ID-838: on 2026-12-11 an update to mailsend-go v1.0.13 read "Your router is missing this program, which are required".
  group('an update reads as one, and every sentence agrees in number', () {
    final jq = kJqBinary, ms = kMailsendBinary;

    test('a program the router lacks is offered to install, singular and plural', () {
      final one = InstallWording([jq], const {});
      expect(one.title, 'Install jq?');
      expect(one.intro, "Your router doesn't have this program, which this function needs. I can download it for you.");
      expect(one.selfInstallStart, 'If you would rather install it yourself, see ');
      expect(one.selfInstallEnd, ' - this function will remain unavailable until it is installed.');
      final two = InstallWording([jq, ms], const {});
      expect(two.title, 'Install helper programs?');
      expect(two.intro, "Your router doesn't have these programs, which this function needs. I can download them for you.");
      expect(two.selfInstallEnd, ' - this function will remain unavailable until they are installed.');
    });

    test('a program the router has, older, is offered as an update, with both versions', () {
      final installed = {kStockMailsendPath: 'v1.0.13'};
      final one = InstallWording([ms], installed);
      expect(one.title, 'Update mailsend-go?');
      expect(one.intro, 'Your router has an older version of this program than this function needs. '
          'I can download the version below for you.');
      expect(one.selfInstallStart, 'If you would rather update it yourself, see ');
      expect(one.selfInstallEnd, ' - this function will remain unavailable until it is updated.');
      expect(installLine(ms, installed), 'mailsend-go v1.0.13 → ${ms.version}');
      expect(installLine(jq, installed), 'jq ${jq.version}', reason: 'not installed, so no "from" version');
      final both = InstallWording([jq, ms], {kStockJqPath: '1.7.1', kStockMailsendPath: 'v1.0.13'});
      expect(both.title, 'Update helper programs?');
      expect(both.intro, contains('the versions below'));
    });

    test('one missing and one older says which is which in one sentence', () {
      final mixed = InstallWording([jq, ms], {kStockMailsendPath: 'v1.0.13'});
      expect(mixed.title, 'Install helper programs?');
      expect(mixed.intro, "Your router doesn't have one of these programs and has an older version of the other, "
          'which this function needs. I can download them for you.');
    });

    testWidgets('the dialog shows the update, the versions and no "missing"', (tester) async {
      await open(tester, [kStockMailsendPath], installed: {kStockMailsendPath: 'v1.0.13'});
      expect(find.text('Update mailsend-go?'), findsOneWidget);
      expect(find.text('mailsend-go v1.0.13 → ${ms.version}'), findsOneWidget);
      expect(find.textContaining('missing'), findsNothing);
      expect(find.textContaining('which are required'), findsNothing);
      await tester.tap(find.byKey(const Key('install_binaries_decline')));
      await tester.pumpAndSettle();
      await pending;
    });
  });

  testWidgets('the offer is phrased in the first person', (tester) async {
    // "The app can download them for you" reads like a product describing itself; "I can" reads
    // like the thing you are talking to offering to help. Small, and it is the sentence the user
    // is deciding against.
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    expect(find.textContaining('I can download it for you'), findsOneWidget);

    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });

  testWidgets('the singular case does not read as plural', (tester) async {
    await open(tester, [kStockJqPath]);
    await tester.pumpAndSettle();
    expect(find.text('Install jq?'), findsOneWidget);
    expect(find.textContaining('this program'), findsOneWidget);
    await tester.tap(find.byKey(const Key('install_binaries_decline')));
    await tester.pumpAndSettle();
    await pending;
  });
}
