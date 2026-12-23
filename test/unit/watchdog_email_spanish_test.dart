// The watchdog's emails in Spanish (ID-1051). The Spanish script is the English one with the email's words swapped, so these
// hold three things: every piece being swapped is still there, the English script is untouched, and the emails a Spanish script
// sends, run for real against a fake stock router (test/watchdog_harness.dart), have no English left in them.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/router_script_integrity.dart' show kSpanishEmailSlotsCommand;
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:cfg_pia_wg/watchdog_email_spanish.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart';

const WatchdogConfig _english = WatchdogConfig(slotIndex: 1, primaryIp: '8.8.8.8', secondaryIp: '1.1.1.1');

String _built(RouterFirmware fw, {String language = 'en'}) =>
    buildWatchdogScript(_english.copyWith(emailLanguage: language), firmware: fw);

/// English words that would only be in an email left untranslated. The router's log, which the FAILED email ends with, stays
/// English and is cut off before looking; "router", "handshake", "ping" and names are Spanish usage too.
final RegExp _englishLeft = RegExp(
    r'\b(the|and|was|is|are|not|no handshake|tunnel|watchdog|with|from|this|your|you|since|attempt|attempts|failed|rebuild|rebuilt|'
    r'down|time|model|name|uptime|interval|event|check|minutes|connectivity|lost|connected|history|successful|review|thank|'
    r'recovered|success|answer|answering|server|username|password|try|again|earlier)\b',
    caseSensitive: false);

/// What a reader of [mail] sees above the router's own log.
String _read(String mail) {
  final text = mailLines(mail).join('\n');
  final log = text.indexOf('REGISTRO DEL ROUTER (');
  final end = text.indexOf('Gracias,');
  return log < 0 ? text : '${text.substring(0, log)}\n${end < 0 ? '' : text.substring(end)}';
}

/// [text] without the words that are the same in every language: the app's and PIA's names, addresses, and what the router
/// itself is called.
String _withoutNames(String text) => text
    .replaceAll(RegExp(r'cfg-pia-wg[^\s]*'), '')
    .replaceAll(RegExp(r'https?://\S+'), '')
    .replaceAll(RegExp(r'PIA|PLAY STORE|APP STORE|PayPal|PAYPAL|PATREON|Exponentially Digital|New Zealand|Auckland'), '')
    .replaceAll(RegExp(r'server-\d+'), '');

void main() {
  group('the script', () {
    final scripts = [for (final fw in RouterFirmware.values) _built(fw)];

    test('every piece swapped is in an English script', () {
      final missing = [
        for (final p in [
          ...kSpanishFaultPairs,
          ...kSpanishScriptPairs,
          ...kSpanishFirmwarePairs,
          ...kSpanishHeadlinePairs,
          ...kSpanishPagePairs,
        ])
          if (!scripts.any((s) => s.contains(p.$1))) p.$1,
      ];
      expect(missing, isEmpty);
    });

    test('every script and heading pair is swapped on both firmwares', () {
      for (final fw in RouterFirmware.values) {
        final spanish = _built(fw, language: 'es');
        for (final p in [...kSpanishScriptPairs, ...kSpanishHeadlinePairs]) {
          expect(spanish, contains(p.$2), reason: '$fw: ${p.$1}');
        }
      }
    });

    test('English is the script it was, whether the language is unsaved or English', () {
      for (final fw in RouterFirmware.values) {
        expect(buildWatchdogScript(_english, firmware: fw), _built(fw));
        expect(_built(fw), isNot(contains('ev_es')));
        expect(watchdogFingerprint(fw, language: ''), watchdogFingerprint(fw));
        expect(watchdogFingerprint(fw, language: 'es'), isNot(watchdogFingerprint(fw)));
      }
    });

    test('every piece an English script holds is swapped in its Spanish one', () {
      // The page's shorter pieces sit inside some of the script's sentences: an order that lets one break another shows here.
      for (final fw in RouterFirmware.values) {
        final english = _built(fw);
        final spanish = _built(fw, language: 'es');
        for (final p in [...kSpanishFaultPairs, ...kSpanishScriptPairs, ...kSpanishFirmwarePairs, ...kSpanishHeadlinePairs, ...kSpanishPagePairs]) {
          if (!english.contains(p.$1)) continue;
          final said = p.$2.replaceAll('__UTF8_SED__', kUtf8SedCommand);
          expect(spanish, contains(said), reason: '$fw: ${p.$1}');
        }
      }
    });

    test('the Spanish script stays ASCII, and converts its accents before each mailer', () {
      for (final fw in RouterFirmware.values) {
        final spanish = _built(fw, language: 'es');
        expect(spanish.runes.where((r) => r > 127), isEmpty, reason: '$fw');
        final mailer = fw == RouterFirmware.stock ? '/jffs/cfg-pia-wg/mailsend-go -ssl' : r'/usr/sbin/sendmail \';
        expect(mailer.allMatches(spanish).length, kEntitySedCommand.allMatches(spanish).length, reason: '$fw');
        expect(spanish, contains(kUtf8SedCommand), reason: '$fw');
      }
    });
  });

  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;

  group('run for real', () {
    late WatchdogHarness h;
    setUp(() {
      if (shell != null) h = WatchdogHarness.create(shell: shell)!..captureMail();
    });
    tearDown(() {
      if (shell != null) h.dispose();
    });

    const spanish = WatchdogConfig(
      slotIndex: 1,
      cronIntervalMinutes: 5,
      primaryIp: '8.8.8.8',
      secondaryIp: '1.1.1.1',
      piaUsername: 'p123456789',
      piaPassword: 'secret',
      emailAlertsEnabled: true,
      emailLanguage: 'es',
    );

    Future<String> mailAfter({String mode = 'foreground'}) async {
      final r = await h.run(mode: mode, config: spanish);
      expect(h.mails, hasLength(1), reason: '${r.stdout}${r.stderr}');
      return h.mails.single;
    }

    void expectSpanish(String mail) {
      expect(mail, contains('lang="es"'));
      expect(mail, isNot(contains('~')), reason: 'a marker the script did not turn into an entity');
      final text = _withoutNames(_read(mail));
      final found = [for (final line in text.split('\n')) if (_englishLeft.hasMatch(line)) line];
      expect(found, isEmpty, reason: text);
    }

    test('a rebuild that works', () async {
      h.tunnelDown();
      final mail = await mailAfter();
      expectSpanish(mail);
      expect(_read(mail), contains('Se perdió la conexión y el túnel se ha reconstruido.'));
      expect(_read(mail), contains('reconfigurado correctamente en el intento 1'));
    }, skip: skip);

    test('a deploy', () async {
      final mail = await mailAfter(mode: 'deploy');
      expectSpanish(mail);
      expect(_read(mail), contains('vigilante instalado'));
    }, skip: skip);

    test('PIA turns the login down, with its cause and what to do', () async {
      h.tunnelDown();
      h.piaRejects();
      final mail = await mailAfter();
      expectSpanish(mail);
      expect(_read(mail), contains('PIA rechazó el usuario y la contraseña guardados en este router'));
      expect(_read(mail), contains('CAUSA PROBABLE'));
      expect(mailPlain(mail), contains('CREAR/EDITAR'));
    }, skip: skip);

    test('PIA is down', () async {
      h.tunnelDown();
      h.piaDown();
      expectSpanish(await mailAfter());
    }, skip: skip);

    test('the server never answers the new key', () async {
      h.tunnelDown();
      h.neverHandshakes();
      final mail = await mailAfter();
      expectSpanish(mail);
      expect(_read(mail), contains('el servidor de PIA no respondió'));
    }, skip: skip);

    test('a tunnel that mends itself', () async {
      h.tunnelUp(handshakeAgo: 30);
      h.backoff(3, 120);
      final mail = await mailAfter();
      expectSpanish(mail);
      expect(_read(mail), contains('3 intentos anteriores de reconstruirlo fallaron'));
    }, skip: skip);

    for (final (name, rules) in [
      ('guarded', ['90:\tfrom 192.168.1.20 lookup 201', '91:\tfrom 192.168.1.20 blackhole']),
      ('not fully guarded', <String>[]),
    ]) {
      test('a pinned device, $name, on the default connection', () async {
        h.set('vpnc_dev_policy_list', '1>192.168.1.20>>9');
        h.set('vpnc_default_wan', '9');
        rules.forEach(h.addRule);
        h.tunnelDown();
        final mail = await mailAfter();
        expectSpanish(mail);
        expect(_read(mail), contains('192.168.1.20'));
        expect(_read(mail), contains('Conexión predeterminada.'));
        expect(_read(mail), contains(name == 'guarded' ? 'la protección de la app mantuvo' : 'incompleto: la protección'));
      }, skip: skip);
    }

    // The router log stays English: the same run in each language writes the same lines.
    for (final (name, set) in <(String, void Function(WatchdogHarness))>[
      ('healthy', (w) {}),
      ('rebuilt', (w) => w.tunnelDown()),
      (
        'turned down',
        (w) {
          w.tunnelDown();
          w.piaRejects();
        }
      ),
      ('recovered', (w) => w.backoff(3, 120)),
      (
        'a tampered list',
        (w) {
          w.tunnelDown();
          w.tamperedServerList();
        }
      ),
    ]) {
      test('the router log is the same in either language: $name', () async {
        Future<List<String>> logged(String language) async {
          final w = WatchdogHarness.create(shell: shell)!..captureMail();
          set(w);
          await w.run(config: spanish.copyWith(emailLanguage: language));
          final lines = [...w.log, ...w.syslog]
              .map((l) => l.replaceAll(w.root.path, '').replaceAll(RegExp(r'wd_harness_\w+|\[script [^\]]*\]|\d+'), '#'))
              .toList();
          w.dispose();
          return lines;
        }

        expect(await logged('es'), await logged('en'));
      }, skip: skip);
    }

    test('a script fault is a plain email with its accents in UTF-8', () async {
      final r = await h.run(mode: 'fault', config: spanish, args: ["The boot script reported a script error: [x]"]);
      expect(h.mails, hasLength(1), reason: '${r.stdout}${r.stderr}');
      final mail = h.mails.single;
      expect(mail, contains('QUÉ PASÓ'));
      expect(mail, contains('Suceso: El script de arranque informó de un error de script: [x]'));
      expect(mail, isNot(contains('~')));
    }, skip: skip);

    test('every failure the script can record has its Spanish', () async {
      final english = _built(RouterFirmware.stock);
      // Each abort's words, with the shell's variables and command substitutions cut out: what is left is what a phrase matches.
      final reasons = RegExp(r'abort "((?:[^"$\\]|\$\{K\}|\$\((?:[^()]|\([^()]*\))*\)|\$\w+|\$\{[^}]*\}|\\.)*)"')
          .allMatches(english)
          .map((m) => m.group(1)!.replaceAll(RegExp(r'\$\((?:[^()]|\([^()]*\))*\)|\$\{[^}]*\}|\$\w+'), 'X'))
          .toList();
      expect(reasons.length, greaterThan(15));
      final left = <String>[];
      for (final reason in reasons) {
        final r = await h.runSnippet('$kSpanishEventFunction\nev_es \'${reason.replaceAll("'", r"'\''")}\'\n');
        final said = _withoutNames('${r.stdout}'.replaceAll(RegExp(r'~\d+~'), 'x').replaceAll(RegExp(r'curl|jq|/jffs|HTTP|DEVICES|ABOUT'), ''));
        if (_englishLeft.hasMatch(said)) left.add('$reason => ${r.stdout}');
      }
      expect(left, isEmpty);
    }, skip: skip);

    test('every result of a rebuild, curl failure and whose-end sentence has its Spanish', () async {
      final english = _built(RouterFirmware.stock);
      final from = english.indexOf('curl_words() {');
      final helpers = english.substring(from, english.indexOf('# -- Encrypted lookups', from));
      final said = [
        for (final m in RegExp(r'echo "((?:[^"\\]|\\.)*)"').allMatches(helpers)) m.group(1)!,
        for (final m in RegExp(r'DETAILV="((?:[^"\\]|\\.)*)"').allMatches(english)) m.group(1)!,
      ].map((s) => s.replaceAll(RegExp(r'\$DETAILV|\$\w+|\$\{[^}]*\}'), 'X')).toList();
      expect(said.length, greaterThan(12));
      final left = <String>[];
      for (final sentence in said) {
        final r = await h.runSnippet('$kSpanishEventFunction\nev_es \'${sentence.replaceAll("'", r"'\''")}\'\n');
        final text = '${r.stdout}'.replaceAll(RegExp(r'~\d+~'), 'x').replaceAll(RegExp(r'PIA|curl|HTTP|DNS|server-\d+'), '');
        if (_englishLeft.hasMatch(text)) left.add('$sentence => ${r.stdout}');
      }
      expect(left, isEmpty);
    }, skip: skip);

    test('the app asks the router which slots send Spanish', () async {
      h.set('wgc1_wd_email_lang', 'es');
      h.set('wgc3_wd_email_lang', 'en');
      h.set('wgc5_wd_email_lang', 'es');
      final r = await h.runSnippet('$kSpanishEmailSlotsCommand\n');
      expect('${r.stdout}'.trim().split('\n'), ['@@ES 1', '@@ES 5']);
      expect(r.exitCode, 0);
    }, skip: skip);

    test('a subject the user wrote is kept; the default is translated, with the status word', () async {
      h.tunnelDown();
      final r = await h.runSnippet('$kSpanishStatusFunction\nst_es SUCCESS\nst_es FAILED\nst_es RECOVERED\nst_es OTHER\n');
      expect('${r.stdout}'.split('\n').take(4), ['CORRECTO', 'FALLO', 'RECUPERADO', 'OTHER']);
      final spanishScript = _built(RouterFirmware.stock, language: 'es');
      expect(spanishScript, contains(r'-sub "$EMAIL_SUBJECT: $(st_es "$STATUS") - $IFACE:$DESC"'));
      expect(spanishScript, contains('EMAIL_SUBJECT="Alerta de cfg-pia-wg"'));
      expect(_built(RouterFirmware.merlin, language: 'es'), contains(r'echo "Subject: $HSUBJ $(st_es "$STATUS") - $IFACE:$DESC"'));
    }, skip: skip);

    test('both Spanish scripts are valid shell', () async {
      for (final fw in RouterFirmware.values) {
        final path = '${h.root.path}/syntax.sh';
        File(path).writeAsStringSync(_built(fw, language: 'es'));
        final r = await runSh(shell!, ['-n', shPath(path)]);
        expect(r.exitCode, 0, reason: '$fw: ${r.stderr}');
      }
    }, skip: skip);
  });
}
