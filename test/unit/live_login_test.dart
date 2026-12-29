// test/unit/live_login_test.dart - how the live tests log in to the router (ID-1282): the key unless a password is set, one try
// for a refused login, the router's identity checked, and neither secret in anything printed or thrown.
import 'dart:io';

import 'package:cfg_pia_wg/widget_key.dart' show generateWidgetKeyPair, openSshPrivateKeyPem;
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/live_login.dart';
import '../watchdog_test_utils.dart' show RecordingSSHClient;

const _password = 'planted-password';
const _identity = 'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

void main() {
  late Directory dir;
  late File file, refused;
  late String pem;

  setUpAll(() {
    final pair = generateWidgetKeyPair();
    pem = openSshPrivateKeyPem(pair.seed, pair.publicKeyBytes);
  });
  setUp(() {
    dir = Directory.systemTemp.createTempSync('live_login_');
    file = File('${dir.path}/router-login');
    refused = File('${file.path}.refused');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void saved([String text = 'ROUTER_LOGIN=someone@192.0.2.1\n']) => file.writeAsStringSync(text);
  LiveLogin login([Map<String, String> env = const {}]) => LiveLogin.from(env, file: file);

  /// The shell beside the key: `cat` gives [key], ssh-keygen the router's [identity]. Notes each line it ran.
  Future<ProcessResult> Function(String) shell(List<String> ran, {String? key, int code = 0, String identity = _identity}) => (line) async {
        ran.add(line);
        if (line.startsWith('ssh-keygen')) return ProcessResult(0, identity.isEmpty ? 1 : 0, identity.isEmpty ? '' : '# Host found: line 3\n192.0.2.1 ED25519 $identity\n', '');
        return ProcessResult(0, code, key ?? pem, key ?? pem);
      };

  Future<Object> thrown(Future<Object?> Function() run) async {
    try {
      await run();
    } catch (e) {
      return e;
    }
    fail('nothing was thrown');
  }

  test('the password wins when it is set, and the key is used when it is not', () async {
    saved();
    final byPassword = login({'CFG_LIVE_PASS': _password, 'CFG_LIVE_ROUTER': '192.0.2.9:22', 'CFG_LIVE_USER': 'other'});
    expect(byPassword.how, 'the password');
    expect(byPassword.missing, isEmpty);
    final asked = <String>[];
    final ran = <String>[];
    final client = RecordingSSHClient();
    expect(await byPassword.open(shell: shell(ran), withPassword: (r, u, p) async {
      asked.add('$u@$r $p');
      return client;
    }), same(client));
    expect(asked, ['other@192.0.2.9:22 $_password']);
    expect(ran, isEmpty, reason: 'the key is not read');

    final byKey = login();
    expect((byKey.how, byKey.router, byKey.user), ('the SSH key', '192.0.2.1', 'someone'));
    expect(byKey.missing, isEmpty);
    expect(await byKey.open(shell: shell(ran), withKey: ({required ip, required user, required pem}) async {
      asked.add('$user@$ip ${pem.contains('PRIVATE KEY')}');
      return client;
    }), same(client));
    expect(asked.last, 'someone@192.0.2.1 true');
    expect(ran, ["ssh-keygen -lF '192.0.2.1'", 'cat ~/.ssh/id_ed25519']);
  });

  test('with neither it says what is missing, and cannot be opened', () async {
    final none = login();
    expect(none.missing.join(), allOf(contains('CFG_LIVE_ROUTER'), contains('CFG_LIVE_USER'), contains('CFG_LIVE_PASS'), contains('ROUTER_LOGIN')));
    expect(await thrown(none.open), isA<StateError>());
    expect(login({'CFG_LIVE_PASS': 'x', 'CFG_LIVE_ROUTER': 'r'}).missing, ['CFG_LIVE_USER']);
  });

  test('another port and another key path are used, and a path that is not a plain one is refused', () async {
    saved('ROUTER_LOGIN=someone@192.0.2.1\r\nROUTER_KEY=/home/x/key\r\n');
    final ran = <String>[];
    await login({'CFG_LIVE_ROUTER': '192.0.2.1:2222'}).open(shell: shell(ran), withKey: ({required ip, required user, required pem}) async => RecordingSSHClient());
    expect(ran, ["ssh-keygen -lF '[192.0.2.1]:2222'", 'cat /home/x/key']);
    saved('ROUTER_LOGIN=someone@192.0.2.1\nROUTER_KEY=x; rm y\n');
    ran.clear();
    expect('${await thrown(() => login().open(shell: shell(ran)))}', contains('not a plain path'));
    expect(ran, hasLength(1), reason: 'only the identity was asked for');
  });

  test('a router with no identity on record is not tried', () async {
    saved();
    final ran = <String>[];
    final e = await thrown(() => login().open(shell: shell(ran, identity: ''), withKey: ({required ip, required user, required pem}) async => fail('it connected')));
    expect('$e', contains('identity is not on record'));
    expect(ran, hasLength(1), reason: 'the key was not read');
  });

  test('a refused login is noted and not tried again until the login file is changed', () async {
    saved();
    var tries = 0;
    Future<Object> tryIt() => thrown(() => login().open(shell: shell([]), withKey: ({required ip, required user, required pem}) async {
          tries++;
          throw SSHAuthFailError('All authentication methods failed');
        }));
    expect('${await tryIt()}', contains('refused the SSH key'));
    expect(refused.existsSync(), isTrue);
    expect('${await tryIt()}', contains('not tried again'));
    expect(tries, 1);
    file.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
    await tryIt();
    expect(tries, 2);
  });

  test('a router that cannot be reached is not noted as a refusal', () async {
    saved();
    await thrown(() => login().open(shell: shell([]), withKey: ({required ip, required user, required pem}) async => throw const SocketException('no route')));
    expect(refused.existsSync(), isFalse);
  });

  test('neither secret is in what is thrown or said', () async {
    saved();
    final body = pem.split('\n')[1];
    expect(body.length, greaterThan(30));
    final said = <String>[
      login().how,
      login({'CFG_LIVE_PASS': _password}).how,
      '${login({'CFG_LIVE_PASS': _password})}',
      // The key can't be read, but some of it was printed; what is there isn't a key; and the login is refused.
      '${await thrown(() => login().open(shell: shell([], code: 1)))}',
      '${await thrown(() => login().open(shell: shell([], key: 'BEGIN PRIVATE KEY $body')))}',
      '${await thrown(() => login().open(shell: shell([]), withKey: ({required ip, required user, required pem}) async => throw SSHAuthFailError('no')))}',
      refused.readAsStringSync(),
    ];
    for (final s in said) {
      expect(s, allOf(isNot(contains(body)), isNot(contains(_password))));
    }
  });

  test('every live test logs in through it, and none says a secret', () {
    final files = [for (final f in Directory('live').listSync().whereType<File>()) if (f.path.endsWith('.dart')) f];
    final tests = files.where((f) => f.path.endsWith('_live_test.dart')).toList();
    expect(tests, hasLength(7));
    for (final f in tests) {
      expect(f.readAsStringSync(), allOf(contains('LiveLogin.from('), contains('login.open()')), reason: f.path);
    }
    for (final f in files.where((f) => !f.path.endsWith('live_login.dart'))) {
      expect(f.readAsStringSync(), allOf(isNot(contains('openSshClient')), isNot(contains("env['CFG_LIVE_PASS']"))), reason: f.path);
    }
  });
}
