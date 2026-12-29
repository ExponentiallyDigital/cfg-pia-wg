// tool/helper_pins.dart - reads and moves the pins of the stock router's helper programs, jq and mailsend-go, in
// lib/binary_installer.dart, for the weekly helper check (ID-834).
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// Run by .github/workflows/weekly_updates.yml:
//   `dart run tool/helper_pins.dart --check --jq-tag jq-1.8.3 --mailsend-tag v1.0.16`
//       compares the releases' tags with the pins, writes changed=, jq= and mailsend= (empty when not newer) to
//       $GITHUB_OUTPUT, and helpers.json for tool/bot_pr.dart
//   `dart run tool/helper_pins.dart --set --name mailsend-go --version v1.0.16 --asset aarch64=URL,SHA,BYTES,MEMBER ...`
//       rewrites that helper's version and assets in lib/binary_installer.dart
// The downloads, the checksum and the option checks are the workflow's, in shell, before --set: this only edits text,
// and a test reads every pin back.

import 'dart:convert';
import 'dart:io';

import 'flutter_pin.dart' show checkedVersion;
import 'patient_save.dart';

/// Where the pins live.
const String kInstallerPath = 'lib/binary_installer.dart';

/// Each helper: its GitHub repository, and how its release tags spell a version (`jq-1.8.2`, `v1.0.15`).
const Map<String, ({String repo, String tagPrefix})> kHelpers = {
  'jq': (repo: 'jqlang/jq', tagPrefix: 'jq-'),
  'mailsend-go': (repo: 'muquit/mailsend-go', tagPrefix: ''),
};

/// One architecture's asset, as `HelperAsset` takes it.
class AssetPin {
  const AssetPin(this.url, this.sha256, this.bytes, [this.memberName]);
  final String url, sha256;
  final int bytes;
  final String? memberName;

  /// `URL,SHA,BYTES[,MEMBER]`, as the workflow passes it.
  factory AssetPin.parse(String raw) {
    final p = raw.split(',');
    if (p.length < 3 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(p[1]) || int.tryParse(p[2]) == null) {
      throw ArgumentError('an asset is URL,SHA256,BYTES[,MEMBER], with a 64-hex hash: $raw');
    }
    return AssetPin(p[0], p[1], int.parse(p[2]), p.length > 3 && p[3].isNotEmpty ? p[3] : null);
  }
}

RegExp _block(String name) => RegExp("const HelperBinary \\w+ = HelperBinary\\(\\n  name: '${RegExp.escape(name)}',[\\s\\S]*?\\n\\);");

/// The pinned version of each helper in [source], by name.
Map<String, String> pinnedVersions(String source) => {
      for (final name in kHelpers.keys)
        if (_block(name).firstMatch(source) case final m?)
          name: RegExp(r"\n  version: '([^']+)',").firstMatch(m.group(0)!)!.group(1)!,
    };

/// The version a release tag names, in the pin's own spelling: `jq-1.8.3` is `1.8.3` for jq. Throws when it is not a version (ID-923).
String versionFromTag(String name, String tag) {
  final prefix = kHelpers[name]!.tagPrefix;
  return checkedVersion(name, tag.startsWith(prefix) ? tag.substring(prefix.length) : tag);
}

int _compare(String a, String b) {
  List<int> parts(String v) => [for (final p in v.replaceFirst(RegExp('^v'), '').split('.')) int.tryParse(p) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Whether [latest] is newer than [pinned]; a pin is never moved backwards.
bool isNewer(String pinned, String latest) => _compare(latest, pinned) > 0;

String _asset(String arch, AssetPin a) => [
      "    '$arch': HelperAsset(",
      "      url: '${a.url}',",
      "      sha256: '${a.sha256}',",
      '      bytes: ${a.bytes},',
      if (a.memberName != null) "      memberName: '${a.memberName}',",
      '    ),',
    ].join('\n');

/// [source] with helper [name] moved to [version] and its [assets], each replacing the asset of the same architecture.
String withPin(String source, {required String name, required String version, required Map<String, AssetPin> assets}) {
  final m = _block(name).firstMatch(source);
  if (m == null) throw ArgumentError('no HelperBinary named $name in $kInstallerPath');
  var block = m.group(0)!.replaceFirst(RegExp(r"\n  version: '[^']+',"), "\n  version: '$version',");
  for (final e in assets.entries) {
    final arch = RegExp("    '${RegExp.escape(e.key)}': HelperAsset\\([\\s\\S]*?\\n    \\),");
    if (!arch.hasMatch(block)) throw ArgumentError('$name has no ${e.key} asset to replace');
    block = block.replaceFirst(arch, _asset(e.key, e.value));
  }
  return source.replaceRange(m.start, m.end, block);
}

String _arg(List<String> args, String name) {
  final i = args.indexOf(name);
  if (i < 0 || i + 1 >= args.length) {
    stderr.writeln('missing $name');
    exit(64);
  }
  return args[i + 1];
}

void main(List<String> args) {
  final source = File(kInstallerPath).readAsStringSync();
  if (args.contains('--set')) {
    final assets = <String, AssetPin>{
      for (var i = 0; i < args.length - 1; i++)
        if (args[i] == '--asset') args[i + 1].split('=').first: AssetPin.parse(args[i + 1].substring(args[i + 1].indexOf('=') + 1)),
    };
    savePatiently(File(kInstallerPath), withPin(source, name: _arg(args, '--name'), version: _arg(args, '--version'), assets: assets));
    stdout.writeln('${_arg(args, '--name')} pinned at ${_arg(args, '--version')}');
    return;
  }
  if (!args.contains('--check')) {
    stderr.writeln('usage: --check --jq-tag T --mailsend-tag T | --set --name N --version V --asset ARCH=URL,SHA,BYTES[,MEMBER]...');
    exit(64);
  }
  final pinned = pinnedVersions(source);
  final tags = {'jq': _arg(args, '--jq-tag'), 'mailsend-go': _arg(args, '--mailsend-tag')};
  final helpers = [
    for (final name in kHelpers.keys)
      {
        'name': name,
        'current': pinned[name],
        'latest': versionFromTag(name, tags[name]!),
        'notes': 'https://github.com/${kHelpers[name]!.repo}/releases/tag/${tags[name]}',
      },
  ];
  final newer = {for (final h in helpers) h['name']: isNewer(h['current']!, h['latest']!) ? h['latest']! : ''};
  File('helpers.json').writeAsStringSync('${const JsonEncoder.withIndent('  ').convert({'helpers': helpers})}\n');
  final out = ['changed=${newer.values.any((v) => v.isNotEmpty)}', 'jq=${newer['jq']}', 'mailsend=${newer['mailsend-go']}'];
  final output = Platform.environment['GITHUB_OUTPUT'];
  if (output != null) File(output).writeAsStringSync('${out.join('\n')}\n', mode: FileMode.append);
  stdout.writeln(out.join('\n'));
}
