// test/unit/router_file_modes_test.dart - only root can change what the app keeps on the router (ID-925).
//
// On 2026-12-19 the app's folder on a stock router was drwxrwxrwx and the watchdogs in it -rwxrwxrwx,
// because the router's SSH sessions have a umask of 0000 and the app asked for +x. These hold each write to
// 700, the read-back that goes with it, and the command that closes what is already there. The check that
// sees the real router's files is check-claims.sh FILES-modes.
import 'dart:io';

import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/router_script_integrity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;
import '../watchdog_test_utils.dart';

void main() {
  group('a write', () {
    Future<int> write(String path, {String shown = '-rwx------ 1 root root 4 x'}) {
      final c = RecordingSSHClient(responder: (cmd) => cmd.startsWith('ls -ld') ? shown : '');
      return writeRouterFile(
        path: path,
        body: 'a\nb\n',
        what: 'watchdog script',
        mode: kRouterScriptMode,
        run: (cmd) async => String.fromCharCodes(await c.run(cmd)),
        read: (cmd) async => String.fromCharCodes(await c.run(cmd)),
      );
    }

    test('fails when the file can still be changed by others', () async {
      await expectLater(write('$kRouterAppDir/watchdog_wgc1.sh', shown: '-rwxrwxrwx 1 root root 4 x'),
          throwsA(predicate((e) => '$e'.contains("read back as '-rwxrwxrwx' where '-rwx------' was asked for"))));
    });

    test('passes when the mode is the one asked for', () async {
      expect(await write('$kRouterAppDir/watchdog_wgc1.sh'), 4);
    });

    test('does not ask the USB disk for modes it may not have', () async {
      expect(await write(kS50Path, shown: '-rwxrwxrwx 1 root root 4 x'), 4);
    });
  });

  test('a mode as ls shows it', () {
    expect(modeText('700'), '-rwx------');
    expect(modeText('600'), '-rw-------');
    expect(modeText('755'), '-rwxr-xr-x');
  });

  // The real command, against a folder with the modes measured on 2026-12-19. `ls` and `chmod` are stand-ins that keep the
  // modes in files, since a Windows disk has none; on Linux the same stand-ins are used, so both run the same test.
  group('putting right what is already there', () {
    final shell = findShell();
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('modes_'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<(String, Map<String, String>)> run(Map<String, String> modes, {bool chmodWorks = true}) async {
      final d = Directory('${dir.path}/app')..createSync();
      final m = Directory('${dir.path}/modes')..createSync();
      for (final e in modes.entries) {
        if (e.key != 'app') File('${d.path}/${e.key}').writeAsStringSync('x');
        File('${m.path}/${e.key}').writeAsStringSync(e.value);
      }
      final ms = shPath(m.path);
      final script = '''
ls() { echo "\$(cat "$ms/\${2##*/}") 1 root root 1 \$2"; }
chmod() {
  ${chmodWorks ? '' : 'return 1'}
  case "\$1" in 700) X=-rwx------ ;; 600) X=-rw------- ;; 755) X=drwxr-xr-x ;; esac
  echo "\$X" > "$ms/\${2##*/}"
}
${kFileModesCommand.replaceFirst("D='$kRouterAppDir'", "D='${shPath(d.path)}'")}
''';
      File('${dir.path}/t.sh').writeAsStringSync(script);
      final r = await runSh(shell!, ['${dir.path}/t.sh']);
      return (
        '${r.stdout}${r.stderr}'.trim(),
        {for (final f in m.listSync().whereType<File>()) f.uri.pathSegments.last: f.readAsStringSync().trim()}
      );
    }

    const asFound = {
      'app': 'drwxrwxrwx',
      'watchdog_wgc1.sh': '-rwxrwxrwx',
      'S50downloadmaster': '-rwxrwxrwx',
      'jq': '-rwxr-xr-x',
      'dns-backup': '-rw-rw-rw-',
      'pia_ca.rsa.4096.crt': '-rw-rw-rw-',
      'guard.sh': '-rwx------',
    };

    test('the folder is closed, scripts and helpers are 700, data is 600, and the count is right', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final (out, modes) = await run(asFound);
      expect(parseFileModes(out), (fixed: 6, wrong: 0), reason: out);
      expect(modes, {
        'app': 'drwxr-xr-x',
        'watchdog_wgc1.sh': '-rwx------',
        'S50downloadmaster': '-rwx------',
        'jq': '-rwx------',
        'dns-backup': '-rw-------',
        'pia_ca.rsa.4096.crt': '-rw-------',
        'guard.sh': '-rwx------',
      });
    });

    test('a second run finds nothing to do', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final (out, _) = await run({'app': 'drwxr-xr-x', 'guard.sh': '-rwx------', 'dns-carrier': '-rw-------'});
      expect(parseFileModes(out), (fixed: 0, wrong: 0), reason: out);
    });

    test('what chmod could not change is counted as still wrong', () async {
      if (shell == null) return markTestSkipped('no POSIX shell');
      final (out, _) = await run(asFound, chmodWorks: false);
      expect(parseFileModes(out), (fixed: 6, wrong: 6), reason: out);
    });
  });

  group('at the first connection', () {
    setUp(useStock);
    Future<(List<String>, List<String>)> connect(String answer, {bool paid = true}) async {
      final c = RecordingSSHClient(responder: (cmd) => cmd == kFileModesCommand ? answer : '');
      final app = <String>[];
      await checkRouterScripts(c, canUpdate: paid, onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => app.add(m));
      return (app, c.commands);
    }

    test('both logs say how many were put right', () async {
      final (app, commands) = await connect('@@MODES 12 0');
      const said = "Permissions put right on 12 of the app's files on the router.";
      expect(app, contains(said));
      expect(commands.where((c) => c.startsWith('logger') && c.contains('Permissions put right on 12 of')), hasLength(1));
    });

    test('nothing to do says nothing', () async {
      final (app, commands) = await connect('@@MODES 0 0');
      expect(app, isEmpty);
      expect(commands.where((c) => c.startsWith('logger')), isEmpty);
    });

    test('what could not be put right is a warning in both', () async {
      final (app, commands) = await connect('@@MODES 3 2');
      expect(app.single, startsWith('Permissions could not be put right on 2 of'));
      expect(commands.where((c) => c.startsWith('logger') && c.contains('could not be put right on 2')), hasLength(1));
    });

    test('a free version, which changes nothing on the router, does not ask', () async {
      final (_, commands) = await connect('@@MODES 12 0', paid: false);
      expect(commands, isNot(contains(kFileModesCommand)));
    });
  });
}
