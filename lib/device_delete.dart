// device_delete.dart - deleting a stale device record over SSH, on stock (ID-971).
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
// A device's record lives in the scanner's (`networkmap`) table in memory, which writes `/jffs/nmp_cl_json.js` every five minutes
// and after a scan, and from which the web server builds `/tmp/nmp_cache.js` when a page asks. The router's own delete is a web page
// that puts the MAC in the scanner's shared memory, which a shell can't write, and the app never drives the web interface
// (CONTEXT.md section 1). Measured on stock 3.0.0.4.388_24386 on 2026-12-20 (ARCHITECTURE 6.11): an edit of the file alone is written
// back within 30 seconds, and what lasts is stopping the scanner, replacing the file by rename and letting the router start it again,
// which its program reads the file at start for. This builds that as one bounded command, because the router starts the scanner
// again within about 26 seconds and a second round trip could let the new one load the old file.
//
// The edit is `sed` on the router: both files are flat (no nested object, no brace inside a value, checked on the real files), so
// `"MAC":{[^}]*}` is one record. The test runs the command on fixture files; only the router proves BusyBox's `sed`.

import 'l10n.dart';

/// The scanner's database, and the web server's cache of it.
const String kInventoryPath = '/jffs/nmp_cl_json.js';
const String kClientCachePath = '/tmp/nmp_cache.js';

/// Where the edited copy waits before it replaces the inventory: the same filesystem, so the rename is atomic, and the app's own
/// folder (CONTEXT.md section 1).
const String kDeleteWorkDir = '/jffs/cfg-pia-wg';

/// How long the app waits for the router to start its scanner again: a poll every five scan-poll intervals, this many times.
const int kScannerBackPolls = 18;

final RegExp _macShape = RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$');

/// The delete went wrong in a way the screen should say as it is: the router did not change as expected, or its scanner has not come
/// back.
class DeviceDeleteException extends MsgException {
  const DeviceDeleteException(super.msg);
  String get message => msg.shown;

  @override
  String toString() => msg.english;
}

/// What the command printed on its last line.
enum DeleteOutcome { done, nofile, refused, stuck }

/// The command's answer: [outcome], how many of the MACs were in the inventory and the cache, and how the scanner was stopped
/// (`none`, `term` or `kill`).
class DeleteResult {
  const DeleteResult(this.outcome, {this.inInventory = 0, this.inCache = 0, this.stopped = 'none', this.detail = ''});

  final DeleteOutcome outcome;
  final int inInventory, inCache;
  final String stopped, detail;

  /// The scanner was stopped, so it has to be waited for.
  bool get scannerStopped => outcome == DeleteOutcome.done && stopped != 'none';
}

/// Reads the last `RESULT` line of [output]; anything else is a refusal naming what was seen.
DeleteResult parseDeleteResult(String output) {
  final lines = output.split('\n').map((l) => l.trim()).where((l) => l.startsWith('RESULT ')).toList();
  if (lines.isEmpty) return DeleteResult(DeleteOutcome.refused, detail: 'no answer from the router: ${output.trim()}');
  final words = lines.last.substring(7).split(' ');
  int field(String key) => int.tryParse(words.firstWhere((w) => w.startsWith('$key='), orElse: () => '$key=0').substring(key.length + 1)) ?? 0;
  String text(String key) => words.firstWhere((w) => w.startsWith('$key='), orElse: () => '$key=none').substring(key.length + 1);
  return switch (words.first) {
    'done' => DeleteResult(DeleteOutcome.done, inInventory: field('inv'), inCache: field('cache'), stopped: text('stopped')),
    'nofile' => const DeleteResult(DeleteOutcome.nofile),
    'stuck' => const DeleteResult(DeleteOutcome.stuck),
    _ => DeleteResult(DeleteOutcome.refused, detail: lines.last.substring(7)),
  };
}

/// The `sed` program that removes [macs] from the inventory (`inventory`) or from the cache (`!inventory`), one line each, in the
/// three places a record can sit: with a comma after it, with one before it, and alone. The cache's `maclist` array is edited too.
List<String> deleteSedLines(List<String> macs, {required bool inventory}) => [
      for (final m in macs) ...[
        's/"$m":{[^}]*},//',
        's/,"$m":{[^}]*}//',
        's/{"$m":{[^}]*}}/{}/',
        if (!inventory) ...['s/"$m",//', 's/,"$m"]/]/', r's/\["' + m + r'"\]/[]/'],
      ],
    ];

String _printfArgs(List<String> lines) => lines.map((l) => "'$l'").join(' ');

/// The one command that deletes [macs]' records from the inventory file and the cache file. Prints `RESULT done inv=N cache=N
/// stopped=none|term|kill`, `RESULT nofile`, `RESULT stuck` or `RESULT refused ...`. A refusal changes nothing.
///
/// - The inventory is refused unless it holds a non-empty edited copy with exactly the right number fewer records (`"mac":"` counted
///   before and after), and the same for the cache.
/// - The scanner is stopped only if the inventory holds one of the MACs: SIGTERM, up to 6 seconds for it to go, then SIGKILL, and only
///   then is the file swapped, since an exit that wrote the file would put the record back. A record in neither file (a name in
///   `custom_clientlist`) restarts nothing.
/// - Nothing starts the scanner: the router does, and the caller waits for it.
String buildDeleteRecordsCommand(
  Iterable<String> macs, {
  String inventory = kInventoryPath,
  String cache = kClientCachePath,
  String workDir = kDeleteWorkDir,
}) {
  final list = [for (final m in macs) m.toUpperCase()];
  if (list.isEmpty) throw ArgumentError.value(macs, 'macs', currentL10n.deleteNoMac);
  for (final m in list) {
    if (!_macShape.hasMatch(m)) throw ArgumentError.value(m, 'macs', currentL10n.deleteNotMac);
  }
  return 'INV=$inventory; CACHE=$cache; D=$workDir; MACS="${list.join(' ')}"; '
      r'''[ -f "$INV" ] || { echo "RESULT nofile"; exit 0; }; '''
      r'mkdir -p "$D"; '
      "printf '%s\\n' ${_printfArgs(deleteSedLines(list, inventory: true))} > \"\$D/del-inv.sed\"; "
      "printf '%s\\n' ${_printfArgs(deleteSedLines(list, inventory: false))} > \"\$D/del-cache.sed\"; "
      r'IN=0; for M in $MACS; do grep -q "\"$M\":{" "$INV" && IN=$((IN + 1)); done; '
      r'''B=$(grep -o '"mac":"' "$INV" | wc -l); '''
      r'sed -f "$D/del-inv.sed" "$INV" > "$D/nmp_cl_json.js.new"; '
      r'''A=$(grep -o '"mac":"' "$D/nmp_cl_json.js.new" | wc -l); '''
      r'if [ ! -s "$D/nmp_cl_json.js.new" ] || [ "$A" -ne $((B - IN)) ]; then '
      r'rm -f "$D/nmp_cl_json.js.new" "$D"/del-*.sed; echo "RESULT refused inventory before=$B after=$A present=$IN"; exit 0; fi; '
      r'CIN=0; if [ -f "$CACHE" ]; then '
      r'for M in $MACS; do grep -q "\"$M\":{" "$CACHE" && CIN=$((CIN + 1)); done; '
      r'''CB=$(grep -o '"mac":"' "$CACHE" | wc -l); '''
      r'sed -f "$D/del-cache.sed" "$CACHE" > "$CACHE.new"; '
      r'''CA=$(grep -o '"mac":"' "$CACHE.new" | wc -l); '''
      r'if [ ! -s "$CACHE.new" ] || [ "$CA" -ne $((CB - CIN)) ]; then '
      r'rm -f "$D/nmp_cl_json.js.new" "$CACHE.new" "$D"/del-*.sed; echo "RESULT refused cache before=$CB after=$CA present=$CIN"; exit 0; fi; '
      r'fi; '
      r'alive() { for q in $(pidof networkmap); do for p in $P; do [ "$q" = "$p" ] && return 0; done; done; return 1; }; '
      r'HOW=none; P=""; '
      r'if [ "$IN" -gt 0 ]; then P=$(pidof networkmap); if [ -n "$P" ]; then '
      r'kill $P; HOW=term; i=0; while [ $i -lt 6 ] && alive; do sleep 1; i=$((i + 1)); done; '
      r'if alive; then kill -9 $P; HOW=kill; sleep 1; fi; '
      r'if alive; then rm -f "$D/nmp_cl_json.js.new" "$CACHE.new" "$D"/del-*.sed; echo "RESULT stuck"; exit 0; fi; '
      r'fi; fi; '
      r'if [ "$IN" -gt 0 ]; then chmod 644 "$D/nmp_cl_json.js.new"; mv "$D/nmp_cl_json.js.new" "$INV"; '
      r'else rm -f "$D/nmp_cl_json.js.new"; fi; '
      r'if [ -f "$CACHE.new" ]; then if [ "$CIN" -gt 0 ]; then mv "$CACHE.new" "$CACHE"; else rm -f "$CACHE.new"; fi; fi; '
      r'rm -f "$D"/del-*.sed; '
      r'echo "RESULT done inv=$IN cache=$CIN stopped=$HOW"';
}
