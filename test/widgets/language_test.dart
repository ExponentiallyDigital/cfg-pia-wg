// The language the app shows, the pick in SETTINGS and what the app does with it (ID-1047).

import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/language_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory dir;
  LanguagePrefs prefs() => LanguagePrefs(directory: () async => dir);

  setUp(() => dir = Directory.systemTemp.createTempSync('language'));
  tearDown(() {
    currentL10n = englishL10n;
    dir.deleteSync(recursive: true);
  });

  // Andrew, 2026-12-24: alphabetical by their own names, with the phone's language first.
  test('the languages are listed by their own names, in alphabetical order', () {
    expect(languageCodesByName({'en': 'English', 'es': 'Español', 'fr': 'Français', 'de': 'Deutsch'}), ['de', 'en', 'es', 'fr']);
    expect(languageCodesByName(), [...kAppLanguages.keys]..sort((a, b) => kAppLanguages[a]!.compareTo(kAppLanguages[b]!)));
  });

  test("a pick wins, then the first of the phone's languages the app has, then English", () {
    const french = Locale('fr', 'FR'), spanish = Locale('es', 'MX'), english = Locale('en', 'AU'), finnish = Locale('fi');
    expect(resolveLanguage('es', [english]).languageCode, 'es');
    expect(resolveLanguage('en', [spanish]).languageCode, 'en');
    expect(resolveLanguage('', [french, spanish, english]).languageCode, 'fr');
    expect(resolveLanguage('', [finnish, spanish]).languageCode, 'es');
    expect(resolveLanguage('', [finnish]).languageCode, 'en');
    expect(resolveLanguage('xx', []).languageCode, 'en');
  });

  // A phone names Chinese by its script, its region or both, and an app that took the language alone would show a reader
  // in Taiwan the simplified script (ID-1050).
  test('Chinese follows the script the phone names, and the region when it names none', () {
    Locale chinese({String? script, String? region}) => Locale.fromSubtags(languageCode: 'zh', scriptCode: script, countryCode: region);
    String shown(Locale phone) => resolveLanguageCode('', [phone]);
    for (final l in [chinese(script: 'Hant'), chinese(region: 'TW'), chinese(region: 'HK'), chinese(region: 'MO'), chinese(script: 'Hant', region: 'TW')]) {
      expect(shown(l), 'zh_Hant', reason: '$l');
    }
    for (final l in [chinese(), chinese(region: 'CN'), chinese(region: 'SG'), chinese(script: 'Hans'), chinese(script: 'Hans', region: 'HK')]) {
      expect(shown(l), 'zh', reason: '$l');
    }
    for (final code in kAppLanguages.keys) {
      expect(languageLocale(code).toString(), code);
      expect(resolveLanguageCode(code, const []), code);
    }
  });

  test('a pick is kept, and the phone\'s language is no file at all', () async {
    expect(await prefs().load(), '');
    expect(await prefs().save('es'), isTrue);
    expect(await prefs().load(), 'es');
    expect(await prefs().save(''), isTrue);
    expect(dir.listSync(), isEmpty);
  });

  test('a file holding something else reads as the phone\'s language', () async {
    File('${dir.path}/$kLanguageFile').writeAsStringSync('nonsense');
    expect(await prefs().load(), '');
  });

  test('with no widgets, as in the background refresh, the saved language is the one used', () async {
    await prefs().save('es');
    await loadLanguageWithoutUi(prefs: prefs(), phone: const [Locale('en')]);
    expect(currentL10n.localeName, 'es');
  });

  test('with nothing picked, the background refresh uses what the app last showed', () async {
    await loadLanguageWithoutUi(prefs: prefs(), phone: const [Locale('es')]);
    expect(currentL10n.localeName, 'es', reason: 'never shown: the phone');
    await prefs().saveShown('es');
    await loadLanguageWithoutUi(prefs: prefs(), phone: const []);
    expect(currentL10n.localeName, 'es');
    await prefs().save('en');
    await loadLanguageWithoutUi(prefs: prefs(), phone: const []);
    expect(currentL10n.localeName, 'en', reason: 'a pick wins');
  });

  test('a pick that cannot be saved changes nothing', () async {
    final controller = SessionController(languagePrefs: LanguagePrefs(directory: () async => throw const FileSystemException('full')));
    expect(await controller.setLanguage('es'), isFalse);
    expect(controller.language.value, '');
    controller.dispose();
  });

  testWidgets('the app changes language at once, on the screen it is on, and back again', (tester) async {
    final controller = SessionController();
    await tester.pumpWidget(PiaWgApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS'), findsOneWidget);

    controller.language.value = 'es';
    await tester.pumpAndSettle();
    expect(find.text('AJUSTES'), findsOneWidget);
    expect(find.text('SETTINGS'), findsNothing);
    expect(currentL10n.localeName, 'es');

    controller.language.value = 'en';
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  // Material's own words come from the delegates the app passes: a dialog and a text field under Spanish.
  testWidgets('a dialog and a text field are built under Spanish', (tester) async {
    currentL10n = lookupAppLocalizations(const Locale('es'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(children: [
            const TextField(),
            TextButton(onPressed: () => showLanguageDialog(context, ''), child: const Text('open')),
          ]),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Idioma'), findsOneWidget);
    expect(find.text('Español'), findsOneWidget);
    expect(find.text('CANCELAR'), findsOneWidget);
  });

  // ID-1264: the space between two names is half of the platform's list row, and the whole row can still be tapped.
  testWidgets('the languages are listed close together, and each can be picked', (tester) async {
    String? picked;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(children: [
            const ListTile(title: Text('plain', style: TextStyle(fontSize: 13))),
            TextButton(onPressed: () async => picked = await showLanguageDialog(context, ''), child: const Text('open')),
          ]),
        ),
      ),
    ));
    final text = tester.getSize(find.text('plain')).height;
    final before = tester.getSize(find.byType(ListTile)).height - text;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final names = [for (final code in languageCodesByName()) tester.getRect(find.text(kAppLanguages[code]!))];
    expect(names, hasLength(kAppLanguages.length));
    for (var i = 1; i < names.length; i++) {
      expect(names[i].top - names[i - 1].bottom, closeTo(before / 2, 1), reason: 'between names ${i - 1} and $i');
    }
    await tester.tapAt(tester.getRect(find.byKey(const Key('language_de'))).topRight + const Offset(-4, 4));
    await tester.pumpAndSettle();
    expect(picked, 'de');
  });
}
