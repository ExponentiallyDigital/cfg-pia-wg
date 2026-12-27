// In Arabic the screens read from the right, and what comes from the router stays left to right (ID-1050).
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/watchdog_email_html.dart';
import 'package:cfg_pia_wg/watchdog_email_layout.dart';
import 'package:cfg_pia_wg/watchdog_email_words.dart';
import 'package:cfg_pia_wg/widgets/common_fields.dart';
import 'package:cfg_pia_wg/widgets/slot_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => currentL10n = englishL10n);

  Future<void> home(WidgetTester tester, Locale phone) async {
    tester.view.physicalSize = const Size(1236, 2700);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localesTestValue = [phone];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final c = SessionController(tickInterval: const Duration(hours: 1));
    addTearDown(c.dispose);
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();
  }

  for (final (phone, rtl) in [(const Locale('en'), false), (const Locale('ar'), true)]) {
    testWidgets('on a phone in ${phone.languageCode} the menu reads from the ${rtl ? 'right' : 'left'}', (tester) async {
      await home(tester, phone);
      final word = tester.getCenter(find.text(currentL10n.screenDevices).first).dx;
      final arrow = tester.getCenter(find.byIcon(Icons.chevron_right).first).dx;
      expect(word > arrow, rtl, reason: 'the arrow is at the end of the row');
      expect(tester.getCenter(find.byIcon(Icons.menu)).dx > tester.view.physicalSize.width / 6, rtl, reason: 'the drawer button');
      expect(spacedLetters(1.5), rtl ? 0 : 1.5, reason: 'a gap between letters breaks an Arabic word');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('text from the router stays left to right', (tester) async {
    await tester.pumpWidget(const Directionality(textDirection: TextDirection.rtl, child: RouterText(Text('server=/#/10.0.0.243'))));
    expect(Directionality.of(tester.element(find.byType(Text))), TextDirection.ltr);
  });

  group('an address in a sentence keeps its own order', () {
    final arabic = lookupAppLocalizations(const Locale('ar'));
    const parts = ['05:04:03:0A:0B:0C', '2001:db8::1', 'fe80::/10', '/jffs/cfg-pia-wg/watchdog_wgc5.sh', 'https://dns.example/dns-query'];

    test('in Arabic, and nothing else in the sentence changes', () {
      currentL10n = arabic;
      for (final part in parts) {
        expect(leftToRight('العنوان $part.'), 'العنوان \u2066$part\u2069.');
        expect(leftToRight(part), '\u2066$part\u2069');
      }
      for (final plain in ['14:05:02', '10.0.0.243:1337', 'wgc1:pia-nz', '10.0.0.0/24', 'تشغيل/إيقاف', '5:25']) {
        expect(leftToRight(plain), plain);
      }
      expect(withoutDirectionMarks(leftToRight('العنوان ${parts.first}')), 'العنوان ${parts.first}');
    });

    test('in every other language the text is left as it is', () {
      for (final code in ['en', 'es', 'fr']) {
        currentL10n = lookupAppLocalizations(Locale(code));
        for (final part in parts) {
          expect(leftToRight(part), part, reason: code);
        }
      }
    });

    testWidgets('a line of the app log and a message carry it', (tester) async {
      currentL10n = arabic;
      await tester.pumpWidget(const Directionality(textDirection: TextDirection.rtl, child: SlotText('العنوان 2001:db8::1')));
      expect(find.text('العنوان \u20662001:db8::1\u2069'), findsOneWidget);
    });
  });

  group('an alert email', () {
    const email = AlertEmail(
      status: EmailStatus.failed,
      slot: 1,
      slotLabel: 'wgc1:pia-nz',
      opening: 'x',
      whatHappened: ['a: 13:41 up 15 days', 'b: خط'],
      router: [],
      routerLog: 'Oct 1 10:00:00 watchdog_wgc1: ERROR',
    );

    test('reads from the right in Arabic, with its log left to right', () {
      final l = lookupAppLocalizations(const Locale('ar'));
      final html = buildEmailHtml(email, l);
      expect(html, contains('<html dir="rtl" lang="ar">'));
      expect(html, contains('<body dir="rtl" '));
      expect(html, contains('<table dir="rtl" role="presentation" width="600"'));
      expect('<td dir="ltr"'.allMatches(html), hasLength(1), reason: 'the log');
      expect(html, contains('<bdi dir="ltr">13:41 up 15 days</bdi>'));
      expect('<bdi'.allMatches(html), hasLength(1), reason: 'a value in Arabic is left alone');
      expect(html.indexOf('<td dir="ltr"'), lessThan(html.indexOf('Oct 1 10:00:00')));
      expect(html, isNot(contains('letter-spacing')));
      expect(html, contains('padding:10px 0 0 12px;'), reason: "a row's label has its gap on the left");
      expect(html, isNot(contains('padding:10px 12px 0 0;')));
      final shell = emailShellFunctions(1, l);
      expect(shell, contains('<html dir="rtl" lang="ar">'));
      expect(shell, contains('<td dir="ltr"'));
      expect(shell, isNot(contains('letter-spacing')));
      expect(shell, contains('hxv "\$2"'));
    });

    test('is not touched in a language read from the left', () {
      for (final code in ['en', 'es', 'fr']) {
        final html = buildEmailHtml(email, lookupAppLocalizations(Locale(code)));
        expect(html, isNot(contains('dir=')), reason: code);
        expect(html, contains('letter-spacing:1.5px'), reason: code);
        expect(emailShellFunctions(1, lookupAppLocalizations(Locale(code))), isNot(contains('hxv')), reason: code);
        expect(html, contains('padding:10px 12px 0 0;'), reason: code);
      }
    });
  });

  test('a run of Arabic, Russian or Japanese letters is written once, and any other script is left as it is', () {
    String ascii(String t) => compactLetters(shellText(t));
    expect(ascii('خطأ'), '~6:2e3723~');
    expect(ascii('ab خطأ، خط.'), 'ab ~6:2e37230c 2e37~.');
    expect(ascii('Да'), '~4:1430~');
    expect(ascii('é ü'), '~233~ ~252~');
    expect(ascii('中文'), '~20013~~25991~');
    // Japanese kana are a run too, and Chinese, whose full stop and quotes are in the kana's block, is as it was.
    expect(ascii('アプリ'), '~48:a2d7ea~');
    expect(ascii('「アプリ」中。'), '~48:0ca2d7ea0d~~20013~~48:02~');
    expect(ascii('「中」。'), '~12300~~20013~~12301~~12290~');
    expect(ascii('«خط»'), '~171~~6:2e37~~187~');
  });
}
