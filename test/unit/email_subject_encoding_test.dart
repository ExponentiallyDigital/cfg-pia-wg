// test/unit/email_subject_encoding_test.dart - a subject with accented letters is encoded in the headers the app and
// the Merlin script write, and a plain one is left as it was (ID-1074).
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';

const _config = WatchdogConfig(
    slotIndex: 1,
    primaryIp: '1.1.1.1',
    secondaryIp: '9.9.9.9',
    emailAlertsEnabled: true,
    emailFrom: 'a@example.test',
    emailTo: 'b@example.test',
    smtpServer: 'smtp.example.test:465');

/// [header]'s encoded words read back, as a mail reader does: the space between two of them is not part of the text.
String _decoded(String header) => utf8.decode([
      for (final m in RegExp(r'=\?UTF-8\?B\?([A-Za-z0-9+/=]+)\?=').allMatches(header)) ...base64.decode(m[1]!),
    ]);

/// The subject line the Merlin script writes for [subject], its own lines run in a shell.
Future<String> _scriptSubject(String subject, {String status = 'SUCCESS'}) async {
  final script = buildWatchdogScript(_config, firmware: RouterFirmware.merlin);
  final lines = script.split('\n');
  final from = lines.indexWhere((l) => l.trim() == r'HSUBJ="$EMAIL_SUBJECT: $STATUSW"');
  expect(from, greaterThan(0));
  final dir = await Directory.systemTemp.createTemp('subj');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/s.sh')
    ..writeAsStringSync('EMAIL_SUBJECT=\'$subject\'\nSTATUSW=$status\nIFACE=wgc1\nDESC=pia-uk\n${lines.sublist(from, from + 3).join('\n')}\n');
  final result = await runSh('sh', [shPath(file.path)]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return '${result.stdout}'.trim();
}

void main() {
  test('a plain subject is written as it is', () async {
    expect(encodedHeaderWords('cfg-pia-wg alert: SUCCESS - wgc1'), 'cfg-pia-wg alert: SUCCESS - wgc1');
    expect(await _scriptSubject('My alert'), 'Subject: My alert: SUCCESS - wgc1:pia-uk');
  });

  test('an accented subject is encoded by the script, and reads back', () async {
    final line = await _scriptSubject('Señal del router');
    expect(line, matches(r'^Subject: =\?UTF-8\?B\?[A-Za-z0-9+/=]+\?= - wgc1:pia-uk$'));
    expect(_decoded(line), 'Señal del router: SUCCESS');
  });

  // The status word used to be left out of the encoded part, so a language whose word has an accent sent raw bytes (ID-1092).
  test('an accented status word is encoded too, after a plain subject', () async {
    final line = await _scriptSubject('My alert', status: 'RÉUSSI');
    expect(line.runes.every((r) => r < 127), isTrue, reason: line);
    expect(_decoded(line), 'My alert: RÉUSSI');
  });

  test('the app encodes its test email headers, in words of a safe length that never split a letter', () {
    final subject = '${'ñandú ' * 20}- wgc1';
    final encoded = encodedHeaderWords(subject);
    expect(encoded.split(' ').every((w) => w.length <= 75), isTrue);
    expect(_decoded(encoded), subject);
    expect(buildMailHeaders(_config, subject: 'Señal'), contains('Subject: =?UTF-8?B?'));
  });
}
