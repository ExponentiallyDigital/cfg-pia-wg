// The command DNS STATUS sends for the resolver files, run for real (ID-1115): the forwarder's file is the one the
// running stubby was started with, read from its command line, and the usual path when none is running.
library;

import 'dart:io';

import 'package:cfg_pia_wg/router_dns.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posix_shell.dart';
import '../watchdog_harness.dart' show findShell;

void main() {
  final shell = findShell();
  final skip = shell == null ? 'no POSIX shell on the PATH' : null;

  /// The file markers the command prints where `pidof stubby` answers [pid] and that process was started as [argv].
  Future<String> run({String pid = '', List<String> argv = const []}) async {
    final dir = Directory.systemTemp.createTempSync('resolver_cmd_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final root = shPath(dir.path);
    Directory('${dir.path}/proc/4750').createSync(recursive: true);
    if (argv.isNotEmpty) File('${dir.path}/proc/4750/cmdline').writeAsStringSync('${argv.join('\u0000')}\u0000');
    File('${dir.path}/other.yml').writeAsStringSync('upstream: here\n');
    final command = resolverFilesCommand().replaceAll('/proc/', '$root/proc/').replaceAll('OTHER', '$root/other.yml');
    File('${dir.path}/c.sh').writeAsStringSync('pidof() { echo "$pid"; }\n$command\n');
    final r = await runSh(shell!, ['-c', 'sh "\$1"', 'sh', '$root/c.sh']);
    return '${r.stdout}';
  }

  test('the file named by -C is read, wherever it is', () async {
    final dir = Directory.systemTemp.createTempSync('resolver_conf_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final conf = File('${dir.path}/s.yml')..writeAsStringSync('upstream: here\n');
    final out = await run(pid: '4750 4751', argv: ['/usr/sbin/stubby', '-g', '-C', shPath(conf.path)]);
    final files = parseResolverFiles(out);
    final found = files.singleWhere((f) => f.path == shPath(conf.path));
    expect(found.content, contains('upstream: here'));
    expect(files.map((f) => f.path), isNot(contains(kStubbyConf)));
  }, skip: skip);

  test('with no forwarder running, or one started without -C, the usual path is read', () async {
    for (final out in [await run(), await run(pid: '4750', argv: ['/usr/sbin/stubby', '-g'])]) {
      expect(parseResolverFiles(out).map((f) => f.path), contains(kStubbyConf), reason: out);
    }
  }, skip: skip);
}
