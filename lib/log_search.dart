// log_search.dart - what a search finds in APP LOG, ROUTER LOG and the watchdog log (ID-1342).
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
// Pure, so it can be tested without a screen.

/// The types of line a log can be narrowed to. Each log offers its own few.
enum LogKind { error, warning, success, info, app, watchdog, router, routine }

const List<LogKind> kAppLogKinds = [LogKind.error, LogKind.warning, LogKind.success, LogKind.info];
const List<LogKind> kRouterLogKinds = [LogKind.error, LogKind.app, LogKind.watchdog, LogKind.router];
const List<LogKind> kWatchdogLogKinds = [LogKind.error, LogKind.success, LogKind.routine];

/// What the search box holds: the words and the ticked types. Kept until the app closes, and never saved.
class LogQuery {
  String words = '';
  final Set<LogKind> kinds = {};

  /// The ticks that mean something in a log that offers [offered].
  Set<LogKind> ticked(List<LogKind> offered) => kinds.intersection(offered.toSet());

  /// Whether there is anything to look for.
  bool isEmpty(List<LogKind> offered) => words.isEmpty && ticked(offered).isEmpty;
}

/// One thing found: the line [line] of chunk [chunk], from [start] to [end]. A null [start] is the whole line.
class LogHit {
  const LogHit(this.chunk, this.line, [this.start, this.end]);
  final int chunk, line;
  final int? start, end;
}

/// The invisible marks [leftToRight] puts round an address in Arabic, which no search should trip over.
final RegExp _marks = RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// Where [words] are in [text], as `(start, end)` pairs in [text]'s own characters. Capitals don't matter.
List<(int, int)> findWords(String text, String words) {
  if (words.isEmpty) return const [];
  final needle = words.toLowerCase();
  if (!text.contains(_marks)) return _places(text.toLowerCase(), needle, text.length).toList();
  // The text without the marks, and where each of its characters was in [text].
  final plain = StringBuffer();
  final at = <int>[];
  for (var i = 0; i < text.length; i++) {
    if (_marks.hasMatch(text[i])) continue;
    plain.write(text[i]);
    at.add(i);
  }
  return [for (final (start, end) in _places(plain.toString().toLowerCase(), needle, at.length)) (at[start], at[end - 1] + 1)];
}

/// Each [needle] in [hay], up to [length]: a few letters change length when lowered, and nothing past the end is read.
Iterable<(int, int)> _places(String hay, String needle, int length) sync* {
  for (var i = hay.indexOf(needle); i >= 0 && i + needle.length <= length; i = hay.indexOf(needle, i + needle.length)) {
    yield (i, i + needle.length);
  }
}

/// What [words] find in the line [line] of chunk [chunk]: the whole line when there are no words.
Iterable<LogHit> _inLine(int chunk, int line, String text, String words) => words.isEmpty
    ? [LogHit(chunk, line)]
    : findWords(text, words).map((at) => LogHit(chunk, line, at.$1, at.$2));

/// Everything [query] finds, in reading order, oldest first. [chunks] is each chunk's lines as `(text, kind)`.
List<LogHit> findInLog(List<List<(String, LogKind)>> chunks, LogQuery query, List<LogKind> offered) {
  if (query.isEmpty(offered)) return const [];
  final ticked = query.ticked(offered);
  bool wanted(LogKind kind) => ticked.isEmpty || ticked.contains(kind);
  return [
    for (var c = 0; c < chunks.length; c++)
      for (var l = 0; l < chunks[c].length; l++)
        if (wanted(chunks[c][l].$2)) ..._inLine(c, l, chunks[c][l].$1, query.words),
  ];
}
