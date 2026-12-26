// router_script_integrity.dart - the scripts the app puts on the router are whole, and a broken one
// is never silent (ID-482 to ID-487).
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
// On 2026-10-29 an update from ABOUT left watchdog_wgc5.sh at 7,940 of its 49 KB: the write sent
// the file in pieces straight over the live one, the connection dropped after the second, and the
// size check that caught it could only throw, with the damaged file already in place. Cron ran it
// every five minutes; it stopped at a syntax error before its first log line, its output went to
// /dev/null, and its header still read build 553. Nothing said anything for a day.
//
// So: a file is written beside the live one and renamed over it only once it is whole (ID-482);
// every script that checks itself ends with a known last line (ID-484); and the app reads those last
// lines, with the cron entries and the faults the scripts recorded, whenever it first reaches a
// router (ID-486), replacing what is damaged or older in paid versions (ID-487).
// Plan: .claude/plans/plan_script-integrity.md

import 'dart:async';
import 'app_language.dart' show knownLanguage;
import 'l10n.dart';
import 'plain_error.dart';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';

import 'firmware.dart';
import 'router_watchdog.dart'
    show buildLoggerCommand, heredocWriteCommands, writtenByteCount, parseScriptVersion, RouterWatchdog, watchdogFingerprint;
import 'fail_closed_guard.dart' show kGuardFingerprint, kGuardScriptPath;
import 'script_fingerprint.dart' show parseScriptFingerprint;

/// Stock's guard, by file name.
const String _kGuardFile = 'guard.sh';

/// The last line of a script that checks itself (ID-484): the watchdog scripts and guard.sh. The
/// script compares its own last line with this before it does anything else, and the app reads it
/// to tell a whole script from one cut short.
String scriptEndLine(String fileName) => '# end of $fileName';

/// The first build whose watchdog scripts and guard.sh end with [scriptEndLine]. A script from an
/// earlier build has no such line and is out of date, not damaged.
const int kFirstBuildWithEndLine = 554;

/// Shell printing each slot that has a device pinned to its WireGuard tunnel, once: the slots the
/// fail-closed guard protects, whose watchdogs email about the guard's faults (ID-484, Andrew's
/// decision 2026-10-31). The same reading of `vpnc_clientlist` the guard itself makes: a record is
/// desc>protocol>slot>...>table, the table 7th, and a pin names that table in its 4th field.
const String kGuardedSlotsShell = r'''CL="$(nvram get vpnc_clientlist)"; export CL; '''
    r'''nvram get vpnc_dev_policy_list | tr '<' '\n' | awk -F'>' 'BEGIN { n = split(ENVIRON["CL"], r, "<"); '''
    r'''for (i = 1; i <= n; i++) { split(r[i], f, ">"); if (f[2] == "WireGuard" && f[3] != "" && f[7] != "") s[f[7]] = f[3] } } '''
    r'''$1 == "1" && $2 != "" && ($4 in s) && !(s[$4] in seen) { seen[s[$4]] = 1; print s[$4] }' ''';

/// The build number in a version label, `v0.8.183 build 553` -> 553, or null.
int? scriptBuild(String? version) {
  final m = RegExp(r'build (\d+)').firstMatch(version ?? '');
  return m == null ? null : int.parse(m.group(1)!);
}

/// Where a write goes before it replaces [path] (ID-482). Unique per write, so two phones writing
/// the same file at once can't add their pieces to one another's.
String tempWritePath(String path, [Random? random]) {
  final r = random ?? Random.secure();
  return '$path.new.${List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join()}';
}

/// The line `tail -n 1` reports for [body] once written: the heredoc ends every file with a newline.
String lastLineOf(String body) {
  final b = body.endsWith('\n') ? body.substring(0, body.length - 1) : body;
  return b.split('\n').last;
}

/// [e] as a sentence can carry it: without Dart's own "Exception: " in front.
String plainReason(Object e) => e.toString().replaceFirst(RegExp(r'^Exception: '), '');

/// [plainReason] for a sentence said in both languages.
Msg _reasonFor(Object e) => Msg((l) => e is MsgException ? e.msg.text(l) : plainReason(e));

/// How long [writeRouterFile] waits, and where its temporary name comes from.
class WriteOptions {
  const WriteOptions({
    this.chunkTimeout = const Duration(seconds: 30),
    this.tidyTimeout = const Duration(seconds: 10),
    this.random,
  });

  /// Each piece of the write.
  final Duration chunkTimeout;

  /// Removing the temporary file after a failure: on a connection that has gone without closing, a
  /// command can wait for minutes.
  final Duration tidyTimeout;

  /// For the temporary file's name; a secure one when null. A test passes a seeded one.
  final Random? random;
}

/// Writes [body] to [path] on the router so that [path] only ever holds the old file, whole, or the
/// new one, whole (ID-482). Returns the size written.
///
/// The pieces go to a uniquely named file beside it ([tempWritePath]); its size and last line are
/// checked; then it is given [mode] and renamed over [path], which on one filesystem is a single
/// step. [mode] is read back for a file in the app's folder (ID-925), and not for the boot script: that sits on the USB
/// disk, and one formatted as NTFS or FAT has no modes of its own. A run of the old script in progress keeps reading the file it opened, so replacing a
/// watchdog part-way through a rebuild no longer changes the script under it either. Any failure
/// leaves [path] as it was and throws, saying so; the temporary file is removed when the router can
/// still be reached, and otherwise by the next write to [path].
///
/// [run] throws on a non-zero exit; [read] never throws. [options] bounds the waits.
/// [what], a file's name in the app's language, in [l]'s.
String _whatIn(AppLocalizations l, String what) {
  for (final name in <String Function(AppLocalizations)>[(x) => x.whatBootStub, (x) => x.whatBootScript, (x) => x.whatWatchdogScript]) {
    if (name(currentL10n) == what) return name(l);
  }
  return what;
}

Future<int> writeRouterFile({
  required String path,
  required String body,
  required String what,
  required String mode,
  required Future<String> Function(String cmd) run,
  required Future<String> Function(String cmd) read,
  WriteOptions options = const WriteOptions(),
}) async {
  final chunkTimeout = options.chunkTimeout;
  final tmp = tempWritePath(path, options.random);
  final expected = writtenByteCount(body);
  final last = lastLineOf(body).trim();
  final kept = Msg((l) => l.writeKept(_whatIn(l, what)));
  Future<Never> fail(String Function(AppLocalizations l) why) async {
    // Tidying up is worth trying, not worth losing the reason for, or waiting on: when the connection
    // has gone this fails too, or hangs on a socket nobody answers, and the next write to this path
    // removes the pieces instead.
    try {
      await read("rm -f '$tmp'").timeout(options.tidyTimeout);
    } catch (_) {}
    throw MsgException(Msg((l) => l.writeFailed(path, why(l), kept.text(l))));
  }

  try {
    for (final cmd in heredocWriteCommands(tmp, body)) {
      await run(cmd).timeout(chunkTimeout);
    }
  } on TimeoutException {
    await fail((l) => l.writeTooSlow(chunkTimeout.inSeconds));
  } catch (e) {
    final error = _reasonFor(e);
    await fail((l) => l.writeDropped(error.text(l)));
  }
  final size = int.tryParse((await read("wc -c < '$tmp' 2>/dev/null | tr -d ' '")).trim()) ?? 0;
  if (size != expected) {
    // Short and long are different faults (ID-136).
    await fail((l) => size < expected ? l.writeShort(size, expected) : l.writeLong(size, expected));
  }
  if ((await read("tail -n 1 '$tmp' 2>/dev/null")).trim() != last) {
    await fail((l) => l.writeLastLine);
  }
  try {
    await run("chmod $mode '$tmp' && mv -f '$tmp' '$path'");
  } catch (e) {
    final error = _reasonFor(e);
    await fail((l) => l.writeNotPlaced(error.text(l)));
  }
  final placed = int.tryParse((await read("wc -c < '$path' 2>/dev/null | tr -d ' '")).trim()) ?? 0;
  if (placed != expected) {
    throw MsgException(Msg((l) => l.writeWrongSize(path, placed, expected)));
  }
  if (path.startsWith('$kRouterAppDir/')) {
    final shown = (await read("ls -ld '$path' 2>/dev/null")).trim().split(' ').first;
    if (shown != modeText(mode)) {
      throw MsgException(Msg((l) => l.writeWrongMode(path, shown, modeText(mode))));
    }
  }
  // Pieces a failed write left behind, here or from another phone, go now that this one is in place.
  await read("rm -f '$path'.new.*");
  return placed;
}

/// [mode], `700`, as `ls -l` shows it for a file: `-rwx------`.
String modeText(String mode) {
  const bits = ['---', '--x', '-w-', '-wx', 'r--', 'r-x', 'rw-', 'rwx'];
  return '-${mode.split('').map((d) => bits[int.parse(d)]).join()}';
}

/// Puts right the modes of the app's folder and of the files in it (ID-925), and prints `@@MODES <put right> <still wrong>`.
/// The folder is 755. What root runs there is 700 and the rest, data, is 600; nothing in it is for another program. Prints
/// nothing when there is no folder.
const String kFileModesCommand = "D='$kRouterAppDir'; "
    r'''[ -d "$D" ] || exit 0; N=0; B=0; '''
    r'''case "$(ls -ld "$D")" in d????-??-*) ;; *) chmod 755 "$D"; N=1 ;; esac; '''
    r'''for F in "$D"/*; do [ -f "$F" ] || continue; case "$(ls -ld "$F")" in -???------*) continue ;; esac; N=$((N + 1)); '''
    r'''case "$F" in *.sh|*/S50*|*/jq|*/mailsend-go) chmod 700 "$F" ;; *) chmod 600 "$F" ;; esac; '''
    r'''case "$(ls -ld "$F")" in -???------*) ;; *) B=$((B + 1)) ;; esac; done; '''
    r'''case "$(ls -ld "$D")" in d????-??-*) ;; *) B=$((B + 1)) ;; esac; echo "@@MODES $N $B"''';

/// What [kFileModesCommand] printed, or null.
({int fixed, int wrong})? parseFileModes(String out) {
  final m = RegExp(r'@@MODES (\d+) (\d+)').firstMatch(out);
  return m == null ? null : (fixed: int.parse(m.group(1)!), wrong: int.parse(m.group(2)!));
}

// ─── What is on the router (ID-486) ──────────────────────────────────────────────────────────────

/// One script the app put on the router, as [kScriptHealthCommand] read it.
class DeployedScript {
  const DeployedScript({
    required this.fileName,
    this.slot,
    this.scheduled = false,
    required this.exists,
    this.size = 0,
    this.version,
    this.fingerprint,
    this.lastLine = '',
  });

  /// The fingerprint at the end of its header (ID-839), or null for one written before it had one.
  final String? fingerprint;

  /// `watchdog_wgc5.sh`, or `guard.sh`.
  final String fileName;

  /// The watchdog's slot; null for guard.sh.
  final int? slot;

  /// A watchdog cron entry names it.
  final bool scheduled;
  final bool exists;
  final int size;

  /// From its header, or null when it carries none.
  final String? version;
  final String lastLine;

  int? get build => scriptBuild(version);

  /// Scheduled, but not on the router at all.
  bool get missing => !exists && scheduled;

  /// Missing, or from a build that ends its scripts with [scriptEndLine] and not ending with it.
  bool get damaged =>
      missing || (exists && (build ?? 0) >= kFirstBuildWithEndLine && lastLine.trim() != scriptEndLine(fileName));

  /// From an earlier build than this app, or carrying no version at all. Unknown when the app's own
  /// version is (tests), so never claimed then.
  bool get olderThanApp {
    final app = scriptBuild(appVersionLabel);
    if (!exists || app == null) return false;
    final b = build;
    return b == null || b < app;
  }

  bool get newerThanApp {
    final app = scriptBuild(appVersionLabel);
    final b = build;
    return exists && app != null && b != null && b > app;
  }

  /// Whether the app should replace it: damaged, or older than the app. Never only for being
  /// newer: two phones on different builds would otherwise rewrite each other's scripts at every
  /// connection. A damaged one is replaced even then, since a script that can't run protects
  /// nothing.
  bool get needsUpdate => damaged || olderThanApp;

  /// [needsUpdate], or this app's build with code other than [expected], this binary's fingerprint (ID-839). A build in
  /// progress keeps its number through many binaries, so the number alone kept an older guard of build 607 on the router.
  bool needsUpdateFrom(String expected) => needsUpdate || (sameBuildAsApp && fingerprint != expected);

  bool get sameBuildAsApp {
    final app = scriptBuild(appVersionLabel);
    return exists && app != null && build == app;
  }

  /// The red line for both logs, or null when nothing is wrong with it.
  String? get problem => problemIn(currentL10n);

  String? problemIn(AppLocalizations l) {
    if (missing) return l.scriptMissing(slot!, fileName);
    if (!damaged) return null;
    return slot == null ? l.scriptDamagedGuard(fileName, size) : l.scriptDamagedWatchdog(fileName, size);
  }
}

/// A fault a watchdog recorded on the router (ID-484, ID-485): when, and what it logged.
class ScriptFault {
  const ScriptFault({required this.slot, required this.at, required this.message});
  final int slot;
  final DateTime at;
  final String message;
}

class RouterScriptHealth {
  const RouterScriptHealth({this.watchdogs = const [], this.guard, this.faults = const []});
  final List<DeployedScript> watchdogs;
  final DeployedScript? guard;
  final List<ScriptFault> faults;

  List<DeployedScript> get all => [...watchdogs, ?guard];
  List<DeployedScript> get damaged => [for (final s in all) if (s.damaged) s];
}

/// Every watchdog script and guard.sh with its size, header and last line, every watchdog cron entry
/// with no script, and the last fault each watchdog recorded: one round trip, one line each.
final String kScriptHealthCommand = r'''C="$(cru l 2>/dev/null)"; for S in 1 2 3 4 5; do F=__DIR__/watchdog_wgc$S.sh; P=0; '''
        r'''echo "$C" | grep -qw "watchdog_wgc$S" && P=1; if [ -f "$F" ]; then '''
        r'''echo "wgc$S|$P|1|$(wc -c < "$F" | tr -d ' ')|$(sed -n 2p "$F")|$(tail -n 1 "$F")"; '''
        r'''elif [ "$P" = 1 ]; then echo "wgc$S|1|0|0||"; fi; done; G=__DIR__/guard.sh; [ -f "$G" ] && '''
        r'''echo "guard|0|1|$(wc -c < "$G" | tr -d ' ')|$(sed -n 2p "$G")|$(tail -n 1 "$G")"; '''
        r'''for S in 1 2 3 4 5; do L=/tmp/watchdog_lastfault_wgc$S; [ -f "$L" ] && '''
        r'''echo "fault|$S|$(sed -n 1p "$L")|$(sed -n 2p "$L")"; done; true'''
    .replaceAll('__DIR__', kRouterAppDir);

RouterScriptHealth parseScriptHealth(String out) {
  final watchdogs = <DeployedScript>[];
  DeployedScript? guard;
  final faults = <ScriptFault>[];
  for (final raw in out.split('\n')) {
    final f = raw.trimRight().split('|');
    final fault = _faultLine(f);
    if (fault != null) {
      faults.add(fault);
      continue;
    }
    final script = _scriptLine(f);
    if (script == null) continue;
    if (script.slot == null) {
      guard = script;
    } else {
      watchdogs.add(script);
    }
  }
  return RouterScriptHealth(watchdogs: watchdogs, guard: guard, faults: faults);
}

/// `fault|<slot>|<epoch>|<message>`, or null.
ScriptFault? _faultLine(List<String> f) {
  if (f.length < 4 || f[0] != 'fault') return null;
  final slot = int.tryParse(f[1]);
  final epoch = int.tryParse(f[2].trim());
  if (slot == null || epoch == null) return null;
  return ScriptFault(slot: slot, at: DateTime.fromMillisecondsSinceEpoch(epoch * 1000), message: f.sublist(3).join('|').trim());
}

/// `wgcN|scheduled|exists|size|header|last line` or the same for `guard`, or null. The last line can
/// hold a `|` of its own, so it is everything after the fifth.
DeployedScript? _scriptLine(List<String> f) {
  if (f.length < 6) return null;
  final m = RegExp(r'^wgc([1-5])$').firstMatch(f[0]);
  if (m == null && f[0] != 'guard') return null;
  return DeployedScript(
    fileName: m == null ? _kGuardFile : 'watchdog_wgc${m.group(1)}.sh',
    slot: m == null ? null : int.parse(m.group(1)!),
    scheduled: f[1] == '1',
    exists: f[2] == '1',
    size: int.tryParse(f[3].trim()) ?? 0,
    version: parseScriptVersion(f[4]),
    fingerprint: parseScriptFingerprint(f[4]),
    lastLine: f.sublist(5).join('|'),
  );
}

// ─── The widget (ID-488) ─────────────────────────────────────────────────────────────────────────

/// For the home screen widget's read, which is also its key's `command="…"` restriction: each
/// watchdog script's header line and last line, one after the other. No double quotes, which that
/// restriction would have to escape.
const String kWatchdogHeadsAndTailsCommand =
    'for f in $kRouterAppDir' r'/watchdog_wgc?.sh; do sed -n 2p $f; tail -n 1 $f; done 2>/dev/null';

/// The slots whose watchdog is damaged or missing, from `cru l` and [kWatchdogHeadsAndTailsCommand].
Set<int> brokenWatchdogSlots({required String cronList, required String headsAndTails}) {
  final scheduled = {for (final m in RegExp(r'#watchdog_wgc([1-5])#').allMatches(cronList)) int.parse(m.group(1)!)};
  final lines = headsAndTails.split('\n');
  final scripts = <int, DeployedScript>{};
  for (var i = 0; i < lines.length; i++) {
    final m = RegExp(r'^# watchdog_wgc([1-5])\.sh - auto-generated').firstMatch(lines[i].trim());
    if (m == null) continue;
    final slot = int.parse(m.group(1)!);
    scripts[slot] = DeployedScript(
      fileName: 'watchdog_wgc$slot.sh',
      slot: slot,
      scheduled: scheduled.contains(slot),
      exists: true,
      version: parseScriptVersion(lines[i]),
      lastLine: i + 1 < lines.length ? lines[i + 1].trim() : '',
    );
  }
  return {
    for (final s in scripts.values)
      if (s.damaged) s.slot!,
    for (final slot in scheduled)
      if (!scripts.containsKey(slot)) slot,
  };
}

// ─── The check at the first connection (ID-486, ID-487) ─────────────────────────────────────────

/// Says in the app log and the router log that the guard on the router was replaced by this app's (ID-675): [file]
/// is `guard.sh` on stock and `merlin-guard.sh` on Merlin. Called by each guard's install, so every path that
/// replaces it says so, and only when it replaced a copy that was there and differed: never for a first install
/// and never for a copy that already matched. Never throws: a line the router can't take must not undo the update.
Future<void> logGuardReplaced(
  String file, {
  required Future<String> Function(String cmd) run,
  void Function(String message, {bool isError, bool isSuccess, bool isWarning})? onLog,
}) async {
  final message = Msg((l) => l.fileUpdatedTo(file, appVersionLabel.isEmpty ? l.thisAppVersion : appVersionLabel));
  onLog?.call('${message.shown}.', isSuccess: true);
  try {
    await run(buildLoggerCommand(message.english));
  } catch (_) {
    // The app log has it.
  }
}

/// What [checkRouterScripts] found and did.
class RouterScriptCheck {
  const RouterScriptCheck({this.updated = const [], this.unfixed = const [], this.stickMissing = false, this.locked = const []});

  /// File names replaced, `watchdog_wgc5.sh`, `guard.sh` or `merlin-guard.sh`.
  final List<String> updated;

  /// One sentence for each problem still on the router, for the main menu's banner.
  final List<String> unfixed;

  /// Download Master's folder is gone while something depends on it: its own banner (ID-1177).
  final bool stickMissing;

  /// The scripts a copy that isn't unlocked can't bring up to date: their own banner (ID-1177).
  final List<String> locked;
}

typedef ScriptLog = void Function(String message, {bool isError, bool isSuccess, bool isWarning});

/// Reads what the app has put on the router and says what is wrong, in red in both logs. In a paid
/// version ([canUpdate]) it then replaces every watchdog script and guard.sh that is damaged or older
/// than this app, never one that is only newer (ID-487).
///
/// [seenFaults] holds the faults already shown this run of the app, so each is logged once. Only
/// faults from the last day are shown: the router's own log and the alert email carry older ones.
/// Never throws: a check that fails must not stop the action that opened the connection.
Future<RouterScriptCheck> checkRouterScripts(
  SSHClient client, {
  required bool canUpdate,
  ScriptLog? onLog,
  Set<String>? seenFaults,
  DateTime Function() clock = DateTime.now,
}) async {
  final w = RouterWatchdog(client, onLog: onLog);
  final RouterScriptHealth health;
  final RouterFirmware? firmware;
  try {
    firmware = classifyFirmwareTag((await w.read('nvram get 3rd-party')).trim());
    if (firmware == null) return const RouterScriptCheck();
    health = parseScriptHealth(await w.read(kScriptHealthCommand));
  } catch (e) {
    onLog?.call(currentL10n.scriptsCheckFailed(plainError(e)), isWarning: true);
    return const RouterScriptCheck();
  }
  for (final s in health.damaged) {
    onLog?.call(s.problem!, isError: true);
    await w.logRouterQuietly(s.problemIn(englishL10n)!);
  }
  _logFaults(health.faults, onLog: onLog, seenFaults: seenFaults, now: clock());

  final (:hook, :stickMissing) = firmware == RouterFirmware.stock ? await _downloadMasterOff(w, onLog) : (hook: null, stickMissing: false);
  // Read before the guard is replaced: its first run gives each device its tunnel back (ID-930).
  final guardBlocked = await _blockedByDamage(w, health.guard);

  // By the build in each header, and within this app's build by the fingerprint of its code (ID-839).
  final slots = await _staleWatchdogSlots(w, firmware, health.watchdogs);
  final guard = firmware == RouterFirmware.stock && (health.guard?.needsUpdateFrom(kGuardFingerprint) ?? false);
  final broken = [for (final s in health.damaged) s.problem!.replaceFirst('ERROR: ', '')];
  if (!canUpdate) {
    final locked = await _sayOutOfDate(w, onLog, firmware, health, slots: slots, guard: guard);
    return RouterScriptCheck(unfixed: [...broken, ?hook], stickMissing: stickMissing, locked: locked);
  }
  final check = slots.isEmpty && !guard
      ? RouterScriptCheck(updated: await _merlinGuardUpdate(w, firmware), unfixed: broken)
      : await _updateScripts(w, slots: slots, guard: guard, broken: broken);
  if (guardBlocked != null && check.updated.contains(_kGuardFile)) await _logDamageReplaced(w, onLog, guardBlocked);
  await _putModesRight(w, onLog);
  return RouterScriptCheck(updated: check.updated, unfixed: [...check.unfixed, ?hook], stickMissing: stickMissing);
}

/// What a copy that isn't unlocked can't bring up to date, named in both logs (ID-1170): a refunded purchase leaves a
/// watchdog on the router that no later fix reaches. A damaged script has been reported already.
Future<List<String>> _sayOutOfDate(RouterWatchdog w, ScriptLog? onLog, RouterFirmware firmware, RouterScriptHealth health,
    {required Set<int> slots, required bool guard}) async {
  final damaged = {for (final s in health.damaged) s.slot};
  final old = [
    for (final s in slots)
      if (!damaged.contains(s)) 'watchdog_wgc$s.sh',
    if (guard && !(health.guard?.damaged ?? false)) _kGuardFile,
    if (firmware == RouterFirmware.merlin && await w.merlinGuardIsOld()) 'merlin-guard.sh',
  ];
  if (old.isEmpty) return old;
  final said = Msg((l) => l.scriptsOutOfDate(old.length, old.join(', ')));
  onLog?.call(said.shown, isError: true);
  await w.logRouterQuietly('ERROR: ${said.english}');
  return old;
}

/// The slots whose watchdog script is to be replaced. Each script is in its slot's email language, so is compared with that
/// language's code (ID-1051).
Future<Set<int>> _staleWatchdogSlots(RouterWatchdog w, RouterFirmware firmware, List<DeployedScript> watchdogs) async {
  if (watchdogs.isEmpty) return <int>{};
  final languages = await _emailLanguages(w);
  // Each fingerprint is worked out from a whole script, so once for each language in use.
  final expected = <String, String>{};
  String expectedFor(int? slot) {
    final language = knownLanguage(languages[slot] ?? '');
    return expected[language] ??= watchdogFingerprint(firmware, language: language);
  }

  return {
    for (final s in watchdogs)
      if (s.needsUpdateFrom(expectedFor(s.slot))) s.slot!,
  };
}

/// Prints `@@LANG <slot> <language>` for each watchdog with an email language saved.
const String kEmailLanguagesCommand =
    r'for s in 1 2 3 4 5; do L="$(nvram get wgc${s}_wd_email_lang)"; [ -n "$L" ] && echo "@@LANG $s $L"; done; true';

/// The language of each slot's watchdog emails, by slot. Never throws: one that can't be read counts as English, and its script
/// is then replaced by the same language's, from its own settings.
Future<Map<int, String>> _emailLanguages(RouterWatchdog w) async {
  try {
    final out = await w.read(kEmailLanguagesCommand);
    return {
      for (final m in RegExp(r'^@@LANG ([1-5]) (\S+)\s*$', multiLine: true).allMatches(out)) int.parse(m.group(1)!): m.group(2)!,
    };
  } catch (_) {
    return const {};
  }
}

/// Says in both logs that a damaged guard.sh was replaced, and that devices had been [blocked] by it if any had (ID-930).
Future<void> _logDamageReplaced(RouterWatchdog w, ScriptLog? onLog, int blocked) async {
  final said = Msg((l) => blocked == 0 ? l.guardReplacedDamaged : l.guardReplacedBlocked);
  onLog?.call(said.shown, isSuccess: true);
  await w.logRouterQuietly(said.english);
}

/// How many devices the guard's drop rule, 91, holds with no rule to send them into a tunnel: what a damaged guard.sh
/// leaves behind after a reboot (ID-930). Null when [guard] isn't damaged.
Future<int?> _blockedByDamage(RouterWatchdog w, DeployedScript? guard) async {
  if (guard == null || !guard.damaged) return null;
  final rules = await w.read('ip rule show');
  Set<String> at(int priority) =>
      {for (final m in RegExp('^$priority:\\s+from (\\S+)', multiLine: true).allMatches(rules)) m.group(1)!};
  return at(91).difference(at(90)).length;
}

/// Reads whether Download Master is enabled, and prints `@@DM <value>`, only on a router that has it and where something
/// depends on it: a device the guard holds, the user's choice of what carries the router's lookups, or a watchdog. Stock
/// brings the app's scripts back after a restart only while it is (ID-934). The command is the firmware's own, as
/// `check-claims.sh` reads it (GUARD-hook).
const String kDownloadMasterCommand =
    "{ [ -n \"\$($kGuardedSlotsShell)\" ] || [ -s '$kRouterAppDir/dns-carrier' ] || cru l | grep -q '#watchdog_wgc[1-5]#'; } && "
    "{ if [ -d '$kStockBootDir' ]; then "
    r'echo "@@DM $(/usr/sbin/app_get_field.sh downloadmaster Enabled 1 2>/dev/null)"; else echo "@@DM missing"; fi; }; true';

/// What [kStickBackCommand] prints when the stick's start-up folder is there again. Matched exactly, so a read that fails
/// keeps the notice up (ID-1195).
const String kStickBack = '@@STICK back';
const String kStickBackCommand = "[ -d '$kStockBootDir' ] && echo '$kStickBack'; true";

/// Runs the guard the router already has, which puts the blocks back: it replaces no script.
const String kRunGuardCommand = "[ -f '$kGuardScriptPath' ] && sh '$kGuardScriptPath' >/dev/null 2>&1; true";

/// The warning for both logs and the main menu's banner, or null when Download Master is enabled, nothing depends on it, or
/// it couldn't be asked. Exactly `yes` is enabled; anything else is said as it was read. A missing folder is said apart,
/// for its own banner. Never throws.
Future<({String? hook, bool stickMissing})> _downloadMasterOff(RouterWatchdog w, ScriptLog? onLog) async {
  final String out;
  try {
    out = await w.read(kDownloadMasterCommand);
  } catch (e) {
    onLog?.call(currentL10n.dmCheckFailed(plainError(e)), isWarning: true);
    return (hook: null, stickMissing: false);
  }
  final value = RegExp(r'^@@DM ?(.*)$', multiLine: true).firstMatch(out)?.group(1)?.trim();
  if (value == null || value == 'yes') return (hook: null, stickMissing: false);
  if (value == 'missing') {
    await _sayStickMissing(w, onLog);
    return (hook: null, stickMissing: true);
  }
  final said = Msg((l) => value == 'no' ? l.dmOff : l.dmOdd(value));
  onLog?.call(said.shown, isWarning: true);
  await w.logRouterQuietly('WARNING: ${said.english}');
  return (hook: said.shown, stickMissing: false);
}

/// The stick is out (ID-1172): said loudly, and the guard is run at once, since nothing else will until it is back.
Future<void> _sayStickMissing(RouterWatchdog w, ScriptLog? onLog) async {
  final said = Msg((l) => '${l.dmStickWhat} ${l.dmStickEffect} ${l.dmStickDo}');
  onLog?.call(said.shown, isError: true);
  await w.logRouterQuietly('ERROR: ${said.english}');
  try {
    await w.read(kRunGuardCommand);
  } catch (e) {
    onLog?.call(currentL10n.guardNotPlaced(plainError(e)), isError: true);
  }
}

/// Closes the app's folder and files on the router to every process but root, where they are still open (ID-925): a file
/// written before build 617, by an older app on another phone, or by a script as it ran. Says how many in both logs, and
/// nothing when there was nothing to do. Never throws.
Future<void> _putModesRight(RouterWatchdog w, ScriptLog? onLog) async {
  final ({int fixed, int wrong})? modes;
  try {
    modes = parseFileModes(await w.read(kFileModesCommand));
  } catch (e) {
    onLog?.call(currentL10n.modeCheckFailed(plainError(e)), isWarning: true);
    return;
  }
  if (modes == null || modes.fixed == 0) return;
  final (:fixed, :wrong) = modes;
  final said = Msg((l) => wrong == 0 ? l.modesFixed(fixed) : l.modesNotFixed(wrong));
  onLog?.call(said.shown, isSuccess: wrong == 0, isWarning: wrong > 0);
  await w.logRouterQuietly(said.english);
}

/// With no watchdog script to update, the Merlin guard on its own: the file name when it was replaced (ID-668). A
/// watchdog script's update carries the guard with it, so this runs only when there is none. Never throws.
Future<List<String>> _merlinGuardUpdate(RouterWatchdog w, RouterFirmware firmware) async {
  if (firmware != RouterFirmware.merlin) return const [];
  try {
    return await w.refreshMerlinGuardIfInstalled() ? const ['merlin-guard.sh'] : const [];
  } catch (_) {
    // refreshMerlinGuardIfInstalled has said what failed, in both logs.
    return const [];
  }
}

/// [checkRouterScripts]'s update of [slots], and of guard.sh if [guard].
Future<RouterScriptCheck> _updateScripts(RouterWatchdog w,
    {required Set<int> slots, required bool guard, required List<String> broken}) async {
  try {
    final done = await w.redeployScripts(only: slots, refreshGuard: guard, automatic: true);
    return RouterScriptCheck(updated: [
      for (final s in done) 'watchdog_wgc$s.sh',
      if (guard) _kGuardFile,
    ]);
  } catch (e) {
    // redeployScripts has said what failed, in both logs.
    return RouterScriptCheck(unfixed: [
      ...broken,
      currentL10n.scriptsNotCurrent(plainError(e)),
    ]);
  }
}

/// Each fault from the last day that the app log does not already hold, red. Older ones are in the
/// router's own log and the alert emails.
void _logFaults(List<ScriptFault> faults, {ScriptLog? onLog, Set<String>? seenFaults, required DateTime now}) {
  for (final f in faults) {
    final key = '${f.slot}@${f.at.millisecondsSinceEpoch}';
    if (now.difference(f.at) > const Duration(days: 1) || !(seenFaults?.add(key) ?? true)) continue;
    final at = '${f.at.year}-${_two(f.at.month)}-${_two(f.at.day)} ${_two(f.at.hour)}:${_two(f.at.minute)}';
    onLog?.call(currentL10n.faultReported(f.slot, at, f.message), isError: true);
  }
}

String _two(int v) => v.toString().padLeft(2, '0');
