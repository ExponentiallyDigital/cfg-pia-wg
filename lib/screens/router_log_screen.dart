// screens/router_log_screen.dart - the router's own syslog, read over the shared SSH session.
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
// Every alert email and half the failure messages in this app end with "check your router log",
// which until now meant leaving the app for an SSH client or the web interface. The watchdog's own
// lines are in here alongside the firmware's, so a reconfigure can be read in the context of
// whatever the router was doing at the time.
//
// Opens on the newest lines and pages BACKWARDS on demand - see router_log_paging.dart for why,
// and for which bytes each page covers.

import 'dart:async';

import '../l10n.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../router_command.dart';
import '../log_search.dart';
import '../router_log_paging.dart';
import '../widgets/log_copy.dart';
import '../router_session.dart' show routerConnectMessage;
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import '../widgets/anchored_scroll.dart';
import '../widgets/app_drawer.dart' show navigateToDestination;
import '../help_anchors.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/error_presenter.dart';
import '../widgets/log_buttons.dart';
import '../widgets/log_chunk.dart';
import '../widgets/log_frame.dart';
import '../widgets/common_fields.dart' show LineJoiningSelectionDelegate;
import '../widgets/ssh_creds_dialog.dart';
import '../plain_error.dart';

/// The colour of one router log line, or null for the plain text colour.
///
/// Red wins: an error from the app or the watchdog is the line anyone opened this screen for. The app's own lines
/// are teal and the watchdog's lavender (ID-034). The watchdog's used to be amber, which everywhere else in this app
/// means a warning - a staged change, a paused watchdog - so a healthy "Handshake 25s ago" looked like a problem.
Color? routerLogLineColour(String line) => _colourOf(_kindOf(line));

LogKind _kindOf(String line) {
  final source = classifyLogLine(line);
  if (source == RouterLogSource.other) return LogKind.router;
  if (readsAsError(line)) return LogKind.error;
  return source == RouterLogSource.app ? LogKind.app : LogKind.watchdog;
}

Color? _colourOf(LogKind kind) => switch (kind) {
      LogKind.error => kError,
      LogKind.app => kHighlight,
      LogKind.watchdog => kWatchdogText,
      _ => null,
    };

class RouterLogScreen extends StatefulWidget {
  /// Injected by tests so the screen can be driven without a router.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;
  const RouterLogScreen({super.key, this.testClientFactory});

  @override
  State<RouterLogScreen> createState() => _RouterLogScreenState();
}

class _RouterLogScreenState extends State<RouterLogScreen> {
  late SessionController _c;
  final _scroll = AnchoredScrollController();

  /// Loaded pages, OLDEST first, so the column renders in reading order top to bottom.
  final List<String> _pages = [];

  /// Their lines in the blocks that are drawn and searched, oldest first.
  final List<LogChunk> _chunks = [];

  final _selection = LineJoiningSelectionDelegate();

  /// How far back the log has been read. A new one with every REFRESH, so that a page asked for before is not put in after.
  LogReading _log = LogReading([0, 0]);

  /// The page being fetched for a scroll, so that no page is fetched twice.
  Future<bool>? _inFlight;
  Future<void>? _refreshing;

  /// Kilobytes read and in all, while the whole log is being read.
  final ValueNotifier<(int, int)?> _progress = ValueNotifier(null);

  /// Completed by STOP, and by leaving the screen. Null when the whole log isn't being read.
  Completer<void>? _stop;

  bool _loading = false, _started = false;

  /// Whether the first line of the log is on the screen.
  bool _exhausted = false;
  bool get _hasContent => _pages.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c = SessionScope.of(context);
    if (_started) return;
    _started = true;
    // Fetch on entry rather than making the user press REFRESH to see anything at all. Prompts for
    // credentials when the session has none, because this screen has no other purpose - unlike
    // ABOUT, where arriving is not a statement of intent to touch the router.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final hadLogin = _c.canReuseRouterSession;
      await _refresh(prompt: true);
      // CANCEL at the first login means "not now", not "show me an empty log": go back to where the
      // user came from, or HOME (ID-155).
      if (!hadLogin && mounted && !_c.canReuseRouterSession) {
        if (!await Navigator.of(context).maybePop() && mounted) {
          navigateToDestination(context, _c, AppDestination.menu);
        }
      }
    });
  }

  @override
  void dispose() {
    _askStop();
    _selection.dispose();
    _progress.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Fetches the next older page when the reader gets near the top of what is loaded.
  ///
  /// 200 pixels of warning rather than waiting for offset zero, so the page usually arrives before
  /// the reader reaches the end of the text.
  void _onScroll() {
    if (_loading || _exhausted || _stop != null || !_scroll.hasClients) return;
    if (_scroll.offset <= 200) unawaited(_loadOlder());
  }

  /// The credentials to use, asking for them when the session has none.
  Future<(String, String, String)?> _credentials({required bool prompt}) => routerCredentials(context, _c,
      helpAnchor: kHelpRouterLog, prompt: prompt, testClientFactory: widget.testClientFactory);

  SSHClient _client(String ip, String user, String pass) =>
      _c.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));

  /// Starts again from the newest page. Also what REFRESH does.
  Future<void> _refresh({bool prompt = false}) => _refreshing ??= _readAgain(prompt).whenComplete(() => _refreshing = null);

  Future<void> _readAgain(bool prompt) async {
    final creds = await _credentials(prompt: prompt);
    if (creds == null || !mounted) return;
    final (ip, user, pass) = creds;

    setState(() => _loading = true);
    String? error, errorDetail;
    ({List<int> sizes, LogPage? page, String? first})? newest;
    try {
      newest = await _readNewest(_client(ip, user, pass));
      _c.routerConnected = true;
      await _c.rememberRouterIp(ip);
    } catch (e) {
      // Plain English on screen, the raw exception in the log (ID-108).
      final plain = routerConnectMessage(e, ip);
      errorDetail = plain == null ? null : e.toString();
      error = plain ?? plainError(e);
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (error != null || newest == null) return;
      _startFrom(LogReading(newest.sizes), newest.page, newest.first);
    });
    _jumpToNewest();
    if (error != null && mounted) {
      await AppErrors.system(context, _c, errorDetail == null ? currentL10n.rlogReadFailed(error) : error,
          logDetail: errorDetail);
    }
  }

  /// The newest lines are at the BOTTOM of a syslog, and they are what anyone opening this screen came
  /// for. Jumping after the frame that laid the text out, so the extent is known.
  void _jumpToNewest() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  /// One page's text, or why it could not be read.
  Future<(String?, String?)> _readPage(SSHClient client, LogPage page) async {
    try {
      return (await _pageText(client, page), null);
    } catch (e) {
      return (null, plainError(e));
    }
  }

  /// [page]'s text. Throws when the router has started a new log, or didn't send all of it.
  static Future<String> _pageText(SSHClient client, LogPage page) async {
    final answer = (await runRouterCommand(client, page.command)).stdout;
    if (answer == kLogRotated) throw MsgException(Msg((l) => l.rlogRotated));
    return page.textOf(answer) ?? (throw MsgException(Msg((l) => l.dnsNoAnswer)));
  }

  /// The log files' sizes and the newest page.
  Future<({List<int> sizes, LogPage? page, String? first})> _readNewest(SSHClient client) async {
    final sizes = parseLogSizes((await runRouterCommand(client, buildLogSizesCommand(), allowFailure: true)).stdout);
    final page = nextLogPage(sizes: sizes, consumed: [0, 0]);
    final first = page == null ? null : await _pageText(client, page);
    return (sizes: sizes, page: page, first: first);
  }

  /// Drops everything loaded and starts again from [first], the newest page. Called inside setState.
  void _startFrom(LogReading log, LogPage? page, String? first) {
    _log = log;
    _pages.clear();
    _chunks.clear();
    _exhausted = page == null;
    if (page != null && first != null) _putAbove([log.add(page, first)]);
  }

  /// Puts [pages], newest first, above everything loaded. Called inside setState.
  void _putAbove(List<String> pages) {
    if (pages.isEmpty) return;
    _pages.insertAll(0, pages.reversed);
    _chunks.insertAll(0, [for (final page in pages.reversed) ..._blocks(page)]);
    _exhausted = _log.complete;
  }

  /// Rebuilds after [change], which is to lines above the reader, whose place is held.
  void _changeAbove(VoidCallback change) {
    if (!mounted) return;
    _scroll.keepPlace();
    setState(change);
  }

  /// Fetches one page older than everything loaded, and puts it above without moving the view. A call while one is being
  /// fetched gets that fetch: `_onScroll` does not await, and two loads of the SAME page each corrected the scroll offset
  /// for their own insertion, the several-screen jump of ID-099. False when nothing was added.
  Future<bool> _loadOlder() => _inFlight ??= _fetchOlder().whenComplete(() => _inFlight = null);

  Future<bool> _fetchOlder() async {
    final log = _log;
    final page = log.next();
    if (page == null || _refreshing != null) return false;
    _changeAbove(() => _loading = true);
    final (text, error) = await _fetch(page);
    if (!mounted || !identical(log, _log)) return false;
    _changeAbove(() {
      _loading = false;
      if (text != null) _putAbove([log.add(page, text)]);
    });
    if (error != null) await _sayUnread(error);
    return text != null;
  }

  /// [page]'s text, or why it could not be read. Neither without a login, which reading on never asks for.
  Future<(String?, String?)> _fetch(LogPage page) async {
    final creds = await _credentials(prompt: false);
    if (creds == null) return (null, null);
    final (ip, user, pass) = creds;
    return _readPage(_client(ip, user, pass), page);
  }

  Future<void> _sayUnread(String error) => AppErrors.system(context, _c, currentL10n.rlogMoreFailed(error));

  void _askStop() {
    if (_stop case final stop? when !stop.isCompleted) stop.complete();
  }

  /// Reads everything still on the router, for a search, the start of the log or a download, and puts it on the screen
  /// once: a page at a time, each was a round trip and a drawing of its own. It ends at the newest line there was when the
  /// screen read it. False when STOP was pressed or a piece could not be read; what was read by then is kept.
  Future<bool> _readAll() async {
    final stop = _stop = Completer<void>();
    await _refreshing;
    await _inFlight;
    if (!mounted) return false;
    final log = _log;
    final read = <String>[];
    String? error;
    // REFRESH waits: it would start another log under this one.
    setState(() {});
    for (var page = log.next(bytes: kLogPieceBytes); page != null && !stop.isCompleted; page = log.next(bytes: kLogPieceBytes)) {
      _progress.value = (log.readKb, log.totalKb);
      // STOP doesn't wait for the piece that is on its way; that one is dropped.
      final got = await Future.any([_fetch(page), stop.future.then((_) => null)]);
      if (!mounted) return false;
      final text = got?.$1;
      error = got?.$2;
      if (text == null) break;
      read.add(log.add(page, text));
    }
    _stop = null;
    _progress.value = null;
    _changeAbove(() => _putAbove(read));
    if (error != null) await _sayUnread(error);
    return _exhausted;
  }

  /// Copies everything loaded so far, with the credentials and the network's own identifiers taken out
  /// (ID-937): a log is copied to ask for help with it, usually in public. The screen still shows it whole.
  ///
  /// Android puts its own Copy/Share toolbar wherever the selection is, which on a full-height
  /// selection lands on top of these buttons - reported 2026-09-10, when a tap meant for Copy
  /// cleared the watchdog log instead. An in-app copy removes the need for the system toolbar in
  /// the one case where it gets in the way.
  Future<void> _copy() =>
      copyScrubbedLog(context, _c, _pages.join(), helpAnchor: kHelpRouterLog, testClientFactory: widget.testClientFactory);

  /// Lines a block: few enough that marking one thing found lays out little, many enough that a selection spans few.
  static const int _blockLines = 200;

  /// [page] as blocks of lines, with the app's own picked out by colour.
  ///
  /// A syslog page is a wall of identical grey, and the lines anyone opens this screen for are a
  /// handful among hundreds. One text a block rather than a widget a line, so a block stays a
  /// single selectable run and COPY still yields the text as it reads.
  static List<LogChunk> _blocks(String page) {
    final lines = page.split('\n');
    if (lines.length > 1 && lines.last.isEmpty) lines.removeLast();
    return logBlocks(lines, _blockLines, _line);
  }

  static LogLine _line(String line) {
    final kind = _kindOf(line);
    return LogLine(line, kind, colour: _colourOf(kind), icon: kind == LogKind.error ? Icons.error_outline : null);
  }

  /// What scrolls: the spinner or the start of the log, then the pages.
  Widget _content(LogMarks marks) {
    // Each line is marked only for a screen reader. Any app that uses Android's accessibility service turns the marks'
    // tree on, and with a mark a line it cost ten times the rest of the work.
    final look = LogLook(size: marks.size, direction: TextDirection.ltr, semantics: MediaQuery.accessibleNavigationOf(context));
    // One selection region over every loaded page, so "select all" spans the lot. A lazily-built list would page
    // more cheaply and would not do that.
    return SelectionArea(
      child: SelectionContainer(
        delegate: _selection,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kHighlight)),
              ),
            )
          else if (_exhausted)
            SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(currentL10n.rlogStart, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 11)),
              ),
            ),
          for (final (i, chunk) in _chunks.indexed) chunk.text(look, hits: marks.of(i), present: marks.presentIn(i)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kBg,
      child: Column(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: LogFrame(
              // Named like the watchdog log's heading, in the same place and style (ID-033),
              // and coloured from the one destination map (ID-112).
              title: destinationHeading(AppDestination.routerLog, key: const Key('router_log_heading')),
              kinds: kRouterLogKinds,
              chunks: _hasContent ? _chunks : const [],
              reload: identityHashCode(_log),
              scroll: _scroll,
              helpAnchor: kHelpRouterLog,
              saving: LogSaving(prefix: 'router-log', text: _pages.join, logged: currentL10n.logDownloadedRouter),
              rest: LogRest(complete: _exhausted, readAll: _readAll, stop: _askStop, progress: _progress),
              empty: _hasContent
                  ? null
                  : Center(
                      child: _loading
                          ? const CircularProgressIndicator(color: kHighlight)
                          : Text(currentL10n.rlogNone, style: const TextStyle(color: kMuted, fontSize: 13)),
                    ),
              content: _content,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: LogButtonRow(children: [
            logHelpButton(kHelpRouterLog, keyValue: 'router_log_help'),
            LogButton(keyValue: 'router_log_copy', label: currentL10n.buttonCopy, onPressed: _hasContent ? _copy : null),
            LogButton(
              keyValue: 'router_log_refresh',
              label: currentL10n.buttonRefresh,
              busy: _loading,
              onPressed: _loading || _stop != null ? null : () => _refresh(prompt: true),
            ),
            LogButton(
              keyValue: 'router_log_home',
              label: currentL10n.buttonHome,
              onPressed: () => navigateToDestination(context, _c, AppDestination.menu),
            ),
          ]),
        ),
      ]),
    );
  }
}
