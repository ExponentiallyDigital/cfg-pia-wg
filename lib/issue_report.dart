// issue_report.dart - what ABOUT's GitHub issue report holds and how it is cut to size (ID-1159).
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
// The report goes on a public page, so everything in it is redacted before any of it is cut into blocks: the build
// details, the app log and the whole router log go through scrubRouterLog as one text, which gives an address the same
// label wherever it is.

import 'router_log_paging.dart' show kRouterLogFiles;
import 'router_log_scrub.dart';

/// Router log lines in one block, and the most a range chosen by hand takes.
const int kReportBlockLines = 200, kReportMostLines = 500;

/// GitHub refuses an issue body over 65,536 characters; the report stays under it with room for what is typed around it.
const int kReportMostChars = 60000;

/// The newest part of the app log that goes in, in characters.
const int kReportAppLogChars = 20000;

/// Both router log files, the older first, so the lines come in the order they were written.
final String kReportRouterLogCommand = kRouterLogFiles.reversed.map((f) => 'cat $f 2>/dev/null').join('; ');

const String _cut = '\u0001\u0002\u0001';
const List<String> _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
final RegExp _stamp = RegExp(r'^([A-Z][a-z]{2}) +(\d{1,2}) (\d{2}):(\d{2}):(\d{2}) ');

/// When a syslog line was written, or null for a line with no time. The log names no year: it is this one, unless that
/// would put the line more than a day ahead of [now].
DateTime? syslogTime(String line, DateTime now) {
  final m = _stamp.firstMatch(line);
  final month = m == null ? 0 : _months.indexOf(m[1]!) + 1;
  if (month == 0) return null;
  DateTime at(int year) => DateTime(year, month, int.parse(m![2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!));
  final here = at(now.year);
  return here.isAfter(now.add(const Duration(days: 1))) ? at(now.year - 1) : here;
}

/// The router's log, redacted, with the time of each line. A line with none takes the one above it.
class ReportRouterLog {
  ReportRouterLog(this.lines, DateTime now) : times = _timesOf(lines, now);

  final List<String> lines;
  final List<DateTime?> times;

  static List<DateTime?> _timesOf(List<String> lines, DateTime now) {
    DateTime? last;
    return [for (final line in lines) last = syslogTime(line, now) ?? last];
  }

  bool get isEmpty => lines.isEmpty;

  /// The earliest and latest times in the log, or null when no line has one.
  DateTime? get first => _extreme((a, b) => a.isBefore(b));
  DateTime? get last => _extreme((a, b) => a.isAfter(b));

  DateTime? _extreme(bool Function(DateTime a, DateTime b) better) {
    DateTime? found;
    for (final t in times) {
      if (t != null && (found == null || better(t, found))) found = t;
    }
    return found;
  }

  /// The index of the first line of the newest block.
  int get newestStart => lines.length > kReportBlockLines ? lines.length - kReportBlockLines : 0;

  /// The block that starts at [start], held inside the log.
  ReportBlock block(int start) {
    final from = start.clamp(0, newestStart);
    final to = from + kReportBlockLines > lines.length ? lines.length : from + kReportBlockLines;
    return ReportBlock(this, [for (var i = from; i < to; i++) i], to - from);
  }

  /// Every line written from [from] to the end of the minute [to] is in, the newest [kReportMostLines] of them.
  ReportBlock range(DateTime from, DateTime to) {
    final end = DateTime(to.year, to.month, to.day, to.hour, to.minute).add(const Duration(minutes: 1));
    final found = [
      for (var i = 0; i < lines.length; i++)
        if (times[i] case final t? when !t.isBefore(from) && t.isBefore(end)) i
    ];
    final kept = found.length > kReportMostLines ? found.sublist(found.length - kReportMostLines) : found;
    return ReportBlock(this, kept, found.length);
  }
}

/// The router log lines a report holds, and how many there were before it was cut.
class ReportBlock {
  ReportBlock(this.log, this.indexes, this.total);

  final ReportRouterLog log;
  final List<int> indexes;
  final int total;

  DateTime? get from => indexes.isEmpty ? null : log.times[indexes.first];
  DateTime? get to => indexes.isEmpty ? null : log.times[indexes.last];
  List<String> get lines => [for (final i in indexes) log.lines[i]];
}

/// The redacted parts of a report.
class ReportParts {
  const ReportParts({required this.details, required this.appLog, required this.routerLog});
  final String details, appLog, routerLog;
}

/// Redacts the three together, so an address has one label through all of them.
ReportParts redactReport(
    {required String details, required String appLog, required String routerLog, required NetworkNames names, Iterable<String> secrets = const []}) {
  final whole = scrubRouterLog([details, appLog, routerLog].join('\n$_cut\n'), names: names, secrets: secrets).text;
  final parts = whole.split('\n$_cut\n');
  return ReportParts(details: parts[0], appLog: parts[1], routerLog: parts[2]);
}

/// The newest whole lines of [text] that fit in [most] characters.
String newestLines(String text, int most) {
  if (text.length <= most) return text;
  final from = text.indexOf('\n', text.length - most);
  return from < 0 ? text.substring(text.length - most) : text.substring(from + 1);
}

/// The report as it is shown and copied, and how many of the block's lines are in it. [routerLines] is null when the
/// logs are left out, and then so is the app's. Router lines go from the oldest end until the whole fits.
(String, int) composeReport({required String details, String appLog = '', List<String>? routerLines}) {
  final head = StringBuffer(details.trimRight());
  if (routerLines == null) return (head.toString(), 0);
  head.write('\n\nAPP LOG\n${newestLines(appLog.trimRight(), kReportAppLogChars)}');
  var room = kReportMostChars - head.length - 64;
  var first = routerLines.length;
  while (first > 0 && room - routerLines[first - 1].length - 1 >= 0) {
    room -= routerLines[--first].length + 1;
  }
  final kept = routerLines.sublist(first);
  if (kept.isNotEmpty) head.write('\n\nROUTER LOG (${kept.length} lines)\n${kept.join('\n')}');
  return (head.toString(), kept.length);
}
