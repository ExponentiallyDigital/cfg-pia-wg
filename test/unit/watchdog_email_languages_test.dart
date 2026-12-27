// The watchdog's emails in every language the app has, English included, and in one it doesn't (ID-1092).
//
// The script's words are filled in from the language files. These hold that it stays a script whatever the words are, that no
// English is left in an email in another language, that the router's log is the same in all of them, and that a new script reads
// what an older one left. The emails are the ones the script sends, run for real against a fake stock router
// (test/watchdog_harness.dart). Merlin's script is built and parsed, not run.

@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_script_integrity.dart' show kEmailLanguagesCommand;
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:cfg_pia_wg/watchdog_email_words.dart';
import 'package:flutter_test/flutter_test.dart';

import '../made_up_language.dart';
import '../posix_shell.dart';
import '../watchdog_harness.dart';

const WatchdogConfig _config = WatchdogConfig(
  slotIndex: 1,
  cronIntervalMinutes: 5,
  primaryIp: '8.8.8.8',
  secondaryIp: '1.1.1.1',
  piaUsername: 'p123456789',
  piaPassword: 'secret',
  emailAlertsEnabled: true,
);

final Map<String, AppLocalizations> _languages = {
  for (final code in kAppLanguages.keys) code: languageWords(code),
  'made up': MadeUpLanguage(),
};

/// The strings of a language file whose names start with `mail`.
Map<String, String> _mailStrings(String code) => {
      for (final e in (jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync()) as Map<String, dynamic>).entries)
        if (e.key.startsWith(RegExp('mail[A-Z]'))) e.key: e.value as String,
    };

/// [text] without what is the same in every language: addresses, the names of the app, its maker, PIA's servers and the VPN,
/// and the router's own `uptime`.
String _withoutNames(String text) => text
    .replaceAll(kPunctuation, ' ')
    .replaceAll(RegExp(r'https?://\S+|www\.[\w.]+|\bup .*load average.*'), '')
    .replaceAll(RegExp(r'cfg-pia-wg|Exponentially Digital|\bwgc\d(:pia-nz)?|server-[\w-]+|New Zealand|Auckland'), '')
    // A length of time, `5m 06s`; and a script's own file name.
    .replaceAll(RegExp(r'\b\d+[dhms]\b|\b[\w-]+\.sh\b'), '');

final RegExp _englishWord = RegExp('[A-Za-z]{2,}');

/// A run to make an email of: its name, the script's mode, and how the router is set up for it.
typedef _Case = (String, String, void Function(WatchdogHarness));

void _pin(WatchdogHarness h, {required bool guarded}) {
  h
    ..set('vpnc_dev_policy_list', '1>192.168.1.20>>9')
    ..set('vpnc_default_wan', '9');
  if (guarded) {
    h
      ..addRule('90:\tfrom 192.168.1.20 lookup 201')
      ..addRule('91:\tfrom 192.168.1.20 blackhole');
  }
}

final List<_Case> _cases = [
  ('a rebuild that works', 'foreground', (h) => h.tunnelDown()),
  ('a deploy', 'deploy', (h) {}),
  (
    'a login PIA turns down, with alerts missed before it',
    'foreground',
    (h) {
      h
        ..tunnelDown()
        ..piaRejects();
      h.tmp('watchdog_unsent_wgc1').writeAsStringSync('2\n2026-12-01 01:02:03\n');
    }
  ),
  (
    'a login with no answer, and the router\'s own lookups dead',
    'foreground',
    (h) => h
      ..tunnelDown()
      ..systemDnsDown()
      ..routerResolverDown()
  ),
  (
    'a server that never answers the new key',
    'foreground',
    (h) => h
      ..tunnelDown()
      ..neverHandshakes()
  ),
  (
    'a server list that fails its signature',
    'foreground',
    (h) => h
      ..tunnelDown()
      ..tamperedServerList()
  ),
  ('a tunnel that mends itself', 'foreground', (h) => h.backoff(3, 120)),
  (
    'a pinned device the guard holds',
    'foreground',
    (h) {
      _pin(h, guarded: true);
      h.tunnelDown();
    }
  ),
  (
    'a pinned device the guard misses, on a rebuild that fails',
    'foreground',
    (h) {
      _pin(h, guarded: false);
      h
        ..tunnelDown()
        ..piaDown();
    }
  ),
  ('an error the last run left', 'foreground', (h) => h.tmp('watchdog_wgc1.err.4194999').writeAsStringSync('[8]\n')),
];

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;

  group('the script, on both firmwares', () {
    for (final MapEntry(key: name, value: l) in _languages.entries) {
      for (final fw in RouterFirmware.values) {
        final script = watchdogScriptIn(l, _config, fw);

        test('$name, ${fw.name}: valid shell, all ASCII, every word filled in', () async {
          expect(script.runes.where((r) => r > 126), isEmpty);
          expect(script, isNot(contains('{{')));
          expect(RegExp(r'__[A-Z0-9]+__').allMatches(script).map((m) => m[0]).toSet(), {'__FP__'}, reason: 'the fingerprint is put in last');
          final dir = Directory.systemTemp.createTempSync('wd_lang_');
          addTearDown(() => dir.deleteSync(recursive: true));
          final file = File('${dir.path}/s.sh')..writeAsStringSync(script);
          final r = await runSh(shell!, ['-n', shPath(file.path)]);
          expect(r.exitCode, 0, reason: '${r.stderr}');
        }, skip: skip);

        // ID-484: an update once left a script cut short at 7,940 bytes. What reports that has to sit above the cut, email and all;
        // build 626's Spanish script had it end at about 17,000 (ID-1094). A language in another alphabet takes more of it, and
        // the made-up one, all Cyrillic, would not fit.
        // Measured as a router gets it: a DoH server set, as the form starts, a long version and the fingerprint. Without
        // them the Chinese script on Merlin passed here at 7,938 and was over once filled in (ID-1124).
        test('$name, ${fw.name}: the part that reports a damaged script ends in its first 7,940 bytes', () {
          final was = appVersionLabel;
          appVersionLabel = 'v10.10.1000 build 10000';
          addTearDown(() => appVersionLabel = was);
          var doh = kDohResolvers.first;
          for (final d in kDohResolvers) {
            if (d.url.length > doh.url.length) doh = d;
          }
          final real = buildWatchdogScript(
              WatchdogConfig(
                  slotIndex: 5,
                  cronIntervalMinutes: 59,
                  primaryIp: '8.8.8.8',
                  secondaryIp: '1.1.1.1',
                  piaUsername: 'p123456789',
                  piaPassword: 'secret',
                  emailAlertsEnabled: true,
                  dohUrl: doh.url,
                  dohIp: doh.ip,
                  emailLanguage: name),
              firmware: fw);
          final end = real.indexOf('# The slots whose devices the guard protects');
          expect(end, inExclusiveRange(0, 7940));
        }, skip: kAppLanguages.containsKey(name) ? null : 'not a language the app has');
      }
    }

    test('its log lines are the same in every language', () {
      for (final fw in RouterFirmware.values) {
        List<String> logged(AppLocalizations l) => [
              for (final line in watchdogScriptIn(l, _config, fw).split('\n'))
                if (RegExp(r'^\s*(.*\blog "|.*\blogger )').hasMatch(line)) line,
              for (final m in RegExp(r'\b(?:abort|CURLL=|ENDL=) ?"((?:[^"\\]|\\.)*)"').allMatches(watchdogScriptIn(l, _config, fw))) m[1]!,
            ];
        final english = logged(englishL10n);
        expect(english.length, greaterThan(100));
        for (final MapEntry(key: name, value: l) in _languages.entries) {
          expect(logged(l), english, reason: '$name, ${fw.name}');
        }
      }
    });

    // The runs below reach some failures; this reads the email's half of every one.
    test('no failure, cause or event is written into it in English', () {
      for (final fw in RouterFirmware.values) {
        final script = watchdogScriptIn(MadeUpLanguage(), _config, fw);
        final said = [
          for (final m in RegExp(r'\babort "(?:[^"\\]|\\.)*" "((?:[^"\\]|\\.|\$\((?:[^()]|\([^()]*\))*\))*)"').allMatches(script)) m[1]!,
          for (final m in RegExp(r'\b(?:CURLE|ENDE|LIKELY|DETAILV|OPENING|NEXTV|ATTEMPTV|KILLSW_\w+|DEFNOTE_\w+)="((?:[^"\\]|\\.)*)"').allMatches(script)) m[1]!,
        ];
        expect(said.length, greaterThan(50));
        final english = [
          for (final s in said)
            if (_englishWord.hasMatch(s
                .replaceAll(shellText(kPunctuation), ' ')
                .replaceAll(r'${K}desc', ' ')
                .replaceAll(RegExp(r'\$\((?:[^()]|\([^()]*\))*\)|\$\{[^}]*\}|\$\w+'), ' ')
                .replaceAll('cfg-pia-wg', '')))
              s,
        ];
        expect(english, isEmpty, reason: fw.name);
      }
    });
  });

  group('the language files', () {
    test('every mail string is used, and each word the script is given is one it asks for', () {
      final code = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') && !f.path.contains('generated')) f.readAsStringSync(),
      ].join('\n');
      expect([for (final key in _mailStrings('en').keys) if (!RegExp('\\.$key\\b').hasMatch(code)) key], isEmpty);
      expect([for (final key in emailWords(englishL10n).keys) if (!code.contains('{{$key}}') && !code.contains('{{en:$key}}')) key], isEmpty);
    });

    test('a phrase drawn in bold or as a link is in its own sentence, or it would be drawn plain', () {
      for (final code in kAppLanguages.keys) {
        final l = languageWords(code);
        expect(l.mailReviewAsk, contains(l.mailReviewAskBold), reason: code);
        expect(l.mailReport('x'), contains(l.mailReportLink), reason: code);
      }
    });

    test('no mail string was left in English', () {
      final english = _mailStrings('en');
      // The same word in both: names, and what Spanish, German and Dutch call these too.
      const same = {'mailRouter', 'mailRowRouter', 'mailModelValue', 'mailStatusError', 'mailRowName', 'mailRowWatchdog', 'mailRowKillSwitch', 'mailRowInterval', 'mailRowModel', 'mailTileWasServer'};
      for (final code in kAppLanguages.keys.where((c) => c != 'en')) {
        final theirs = _mailStrings(code);
        expect([for (final e in english.entries) if (theirs[e.key] == e.value && !same.contains(e.key)) e.key], isEmpty, reason: code);
      }
    });
  });

  // ID-1113: the test email the app sends is drawn here, and every alert the script sends goes through h_close.
  test('every email ends with the login reminder, in every language', () {
    for (final MapEntry(key: name, value: l) in _languages.entries) {
      for (final status in EmailStatus.values) {
        final html = buildEmailHtml(
            AlertEmail(status: status, slotLabel: 'wgc1:pia-nz', opening: 'x', whatHappened: const [], router: const []), l);
        final said = escapeHtml(l.mailLoginReminder);
        expect(html, contains(said), reason: '$name, $status');
        expect(html.substring(html.indexOf(said)), isNot(contains(escapeHtml(l.mailThanks))), reason: '$name: after the sign-off');
      }
    }
  });

  group('run for real', () {
    late WatchdogHarness h;
    setUp(() {
      if (shell != null) h = WatchdogHarness.create(shell: shell)!..captureMail();
    });
    tearDown(() {
      if (shell != null) h.dispose();
    });

    /// Runs the script in [l]'s words on [w].
    Future<ProcessResult> run(WatchdogHarness w, AppLocalizations l, {String mode = 'foreground', List<String> args = const [], String Function(String)? edit}) =>
        w.run(
            mode: mode,
            args: args,
            edit: (_) {
              final r = shPath(w.root.path);
              final s = watchdogScriptIn(l, _config, RouterFirmware.stock);
              return (edit ?? (t) => t)(s).replaceAll('/tmp/', '$r/tmp/').replaceAll('/jffs/', '$r/jffs/').replaceAll('/etc/', '$r/etc/');
            });

    /// The lines of [mail] above the router's own log, and after it, that have an English word in them.
    List<String> englishIn(String mail, AppLocalizations l) {
      final lines = mail.contains('<html') ? mailLines(mail) : const LineSplitter().convert(mail);
      final log = lines.indexWhere((line) => line.startsWith(l.mailRouterLog));
      final thanks = lines.indexWhere((line) => line.contains(l.mailThanks));
      final read = log < 0 ? lines : [...lines.sublist(0, log), if (thanks > log) ...lines.sublist(thanks)];
      return [for (final line in read) if (_englishWord.hasMatch(_withoutNames(line))) line];
    }

    for (final (name, mode, set) in _cases) {
      test('no English in an email made up of other words: $name', () async {
        final l = MadeUpLanguage();
        // What the router reports of itself, with no words in it.
        for (final key in ['productid', 'firmver', 'buildno', 'extendno', 'lan_hostname', 'ddns_hostname_x']) {
          h.set(key, '7');
        }
        set(h);
        final r = await run(h, l, mode: mode);
        expect(h.mails, hasLength(1), reason: '${r.stdout}${r.stderr}');
        expect('${r.stderr}'.trim(), isEmpty, reason: 'nothing the shell tripped on');
        expect(englishIn(h.mails.single, l), isEmpty);
        expect(mailPlain(h.mails.single), contains(l.mailLoginReminder), reason: 'ID-1113');
        // The fault email is plain text, and names no language.
        if (h.mails.single.contains('<html')) expect(h.mails.single, contains('lang="xx"'));
      }, skip: skip);
    }

    // The same runs in English and in the made-up language write the same router log.
    for (final (name, mode, set) in _cases) {
      test('the router log is the same in any language: $name', () async {
        Future<List<String>> logged(AppLocalizations l) async {
          final w = WatchdogHarness.create(shell: shell)!..captureMail();
          try {
            set(w);
            await run(w, l, mode: mode);
            return [...w.log, ...w.syslog]
                .map((line) => line.replaceAll(shPath(w.root.path), '').replaceAll(RegExp(r'\[script [^\]]*\]|\d+'), '#'))
                .toList();
          } finally {
            w.dispose();
          }
        }

        final both = await Future.wait([logged(englishL10n), logged(MadeUpLanguage())]);
        expect(both[0], isNotEmpty);
        expect(both[1], both[0]);
      }, skip: skip);
    }

    group('a fault', () {
      test('is said in the slot\'s language for each kind the scripts report', () async {
        final l = MadeUpLanguage();
        for (final kind in [
          ['guard', '900', '2'],
          ['merlin-guard', '900'],
          ['guard-errors', '[8]'],
          ['boot-errors', '[8]'],
          ['run-errors', '[8]'],
        ]) {
          final w = WatchdogHarness.create(shell: shell)!..captureMail();
          addTearDown(w.dispose);
          final r = await run(w, l, mode: 'fault', args: ['The English sentence', ...kind]);
          expect(w.mails, hasLength(1), reason: '$kind: ${r.stdout}${r.stderr}');
          final mail = w.mails.single;
          expect(mail, isNot(contains('The English sentence')), reason: '$kind');
          expect(mail, isNot(contains('~')), reason: '$kind: an accent not turned into its letter');
          expect(mail, contains(kPunctuation), reason: '$kind: the punctuation came through as it was');
          expect(mail, contains(l.mailLoginReminder), reason: '$kind: ID-1113');
          final event = const LineSplitter().convert(mail).firstWhere((line) => line.startsWith(l.mailRowEvent));
          expect(_englishWord.hasMatch(_withoutNames(event)), isFalse, reason: event);
        }
      }, skip: skip);

      test('from a damaged script is said in its own language', () async {
        final l = MadeUpLanguage();
        await run(h, l, edit: (s) => s.substring(0, s.indexOf('# The slots whose devices the guard protects')));
        expect(h.mails, hasLength(1));
        final event = const LineSplitter().convert(h.mails.single).firstWhere((line) => line.startsWith(l.mailRowEvent));
        expect(_englishWord.hasMatch(_withoutNames(event)), isFalse, reason: event);
        expect(h.syslog.first, contains('watchdog_wgc1.sh is damaged ('), reason: 'the router log is English');
      }, skip: skip);

      for (final code in kAppLanguages.keys) {
        test('$code: a script cut at 7,940 bytes, as one was, still emails', () async {
          final l = languageWords(code);
          await run(h, l, edit: (s) => s.substring(0, 7940));
          expect(h.mails, hasLength(1));
          expect(h.mails.single, contains(l.mailFaultOpening));
          expect(h.mails.single, contains(l.mailLoginReminder));
          expect(h.mails.single, contains('watchdog_wgc1.sh'));
          expect(h.mails.single, isNot(contains('~')));
        }, skip: skip);
      }

      // A script of another build may call this one with the sentence alone, or with a kind this one has never heard of.
      test('of no kind, or one not known, is said as it was given', () async {
        for (final kind in [<String>[], ['a-later-kind', '1']]) {
          final w = WatchdogHarness.create(shell: shell)!..captureMail();
          addTearDown(w.dispose);
          await run(w, languageWords('es'), mode: 'fault', args: ['guard.sh is damaged (900 bytes)', ...kind]);
          expect(w.mails.single, contains('guard.sh is damaged (900 bytes)'), reason: '$kind');
        }
      }, skip: skip);
    });

    // The app replaces a script at its first connection after an update, which can be in the middle of an outage. What the old one
    // left in /tmp is read by the new one: the first failure as a sentence, and the backoff file.
    group('an update in the middle of an outage', () {
      const oldSentence = 'no handshake, and both pings failed (8.8.8.8, 1.1.1.1)';
      final started = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 900;

      for (final code in kAppLanguages.keys) {
        test('$code: a rebuild after it gives the old script\'s first failure, and clears up', () async {
          h
            ..tunnelDown()
            ..backoffRaw('2\n${started + 60}\n');
          h.tmp('watchdog_first_fail_wgc1').writeAsStringSync('$started\n$oldSentence\n');
          h.tmp('watchdog_last_ping_success_wgc1').writeAsStringSync('${started - 60} 2026-12-01 01:02:03\n');
          final r = await run(h, languageWords(code));
          expect(h.mails, hasLength(1), reason: '${r.stdout}${r.stderr}');
          expect(mailPlain(h.mails.single), contains(oldSentence));
          expect('${r.stderr}'.trim(), isEmpty);
          expect(h.tmp('watchdog_first_fail_wgc1').existsSync(), isFalse, reason: 'the outage is over');
        }, skip: skip);

        test('$code: a failure after it keeps the old script\'s first failure for the next email', () async {
          h
            ..tunnelDown()
            ..piaDown()
            ..backoffRaw('2\n${started + 60}\n');
          h.tmp('watchdog_first_fail_wgc1').writeAsStringSync('$started\n$oldSentence\n');
          await run(h, languageWords(code));
          expect(mailPlain(h.mails.single), contains(oldSentence));
          expect(h.tmp('watchdog_first_fail_wgc1').readAsStringSync(), '$started\n$oldSentence\n');
        }, skip: skip);
      }

      test('and one with nothing readable in the old file still emails', () async {
        h.tunnelDown();
        h.tmp('watchdog_first_fail_wgc1').writeAsStringSync('not a time\n');
        final r = await run(h, englishL10n);
        expect(h.mails, hasLength(1));
        expect('${r.stderr}'.trim(), isEmpty);
      }, skip: skip);
    });

    test('Spanish: a rebuild says so', () async {
      h.tunnelDown();
      await run(h, languageWords('es'));
      final read = mailPlain(h.mails.single);
      expect(read, contains('Se perdió la conexión y el túnel se ha reconstruido.'));
      expect(read, contains('reconfigurado correctamente en el intento 1'));
      expect(h.mails.single, contains('lang="es"'));
    }, skip: skip);

    test('the app asks the router which language each slot sends', () async {
      h
        ..set('wgc1_wd_email_lang', 'es')
        ..set('wgc3_wd_email_lang', 'en');
      final r = await h.runSnippet('$kEmailLanguagesCommand\n');
      expect('${r.stdout}'.trim().split('\n'), ['@@LANG 1 es', '@@LANG 3 en']);
      expect(r.exitCode, 0);
    }, skip: skip);
  });

  test('the fingerprint is one for each language, and an unknown language reads as English', () {
    for (final fw in RouterFirmware.values) {
      final prints = [for (final code in kAppLanguages.keys) watchdogFingerprint(fw, language: code)];
      expect(prints.toSet(), hasLength(kAppLanguages.length));
      expect(watchdogFingerprint(fw, language: ''), watchdogFingerprint(fw));
      expect(watchdogFingerprint(fw, language: 'xx'), watchdogFingerprint(fw));
    }
  });
}
