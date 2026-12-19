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

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../router_command.dart';
import '../router_log_paging.dart';
import '../router_log_scrub.dart';
import '../router_session.dart' show routerConnectMessage;
import '../router_slot_service.dart' show openSshClient;
import '../session_controller.dart';
import '../widgets/app_drawer.dart' show navigateToDestination;
import '../help_anchors.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/error_presenter.dart';
import '../widgets/log_buttons.dart';
import '../widgets/slot_text.dart';
import '../widgets/ssh_creds_dialog.dart';
import '../plain_error.dart';

/// The colour of one router log line, or null for the plain text colour.
///
/// Red wins: an error from the app or the watchdog is the line anyone opened this screen for. The app's own lines
/// are teal and the watchdog's lavender (ID-034). The watchdog's used to be amber, which everywhere else in this app
/// means a warning - a staged change, a paused watchdog - so a healthy "Handshake 25s ago" looked like a problem.
Color? routerLogLineColour(String line) {
  if (isRouterLogError(line)) return kError;
  return switch (classifyLogLine(line)) {
    RouterLogSource.app => kHighlight,
    RouterLogSource.watchdog => kWatchdogText,
    RouterLogSource.other => null,
  };
}

class RouterLogScreen extends StatefulWidget {
  /// Injected by tests so the screen can be driven without a router.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;
  const RouterLogScreen({super.key, this.testClientFactory});

  @override
  State<RouterLogScreen> createState() => _RouterLogScreenState();
}

class _RouterLogScreenState extends State<RouterLogScreen> {
  late SessionController _c;
  final _scroll = ScrollController();

  /// Loaded pages, OLDEST first, so the column renders in reading order top to bottom.
  final List<String> _pages = [];

  /// The start of the oldest loaded page, up to its first line break: the end of a line whose
  /// beginning is in the page above it, not loaded yet. Joined onto that page when it arrives.
  String _heldFragment = '';

  /// Bytes already read from each file in [kRouterLogFiles], and how big each of those is.
  List<int> _consumed = [0, 0];
  List<int> _sizes = [0, 0];

  bool _loading = false, _started = false, _exhausted = false;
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
    _scroll.dispose();
    super.dispose();
  }

  /// Fetches the next older page when the reader gets near the top of what is loaded.
  ///
  /// 200 pixels of warning rather than waiting for offset zero, so the page usually arrives before
  /// the reader reaches the end of the text.
  void _onScroll() {
    if (_loading || _exhausted || !_scroll.hasClients) return;
    if (_scroll.offset <= 200) _loadOlder();
  }

  /// The credentials to use, asking for them when the session has none.
  Future<(String, String, String)?> _credentials({required bool prompt}) => routerCredentials(context, _c,
      helpAnchor: kHelpRouterLog, prompt: prompt, testClientFactory: widget.testClientFactory);

  SSHClient _client(String ip, String user, String pass) =>
      _c.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));

  /// Starts again from the newest page. Also what REFRESH does.
  Future<void> _refresh({bool prompt = false}) async {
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
      _startFrom(newest.sizes, newest.page, newest.first);
    });
    _jumpToNewest();
    if (error != null && mounted) {
      await AppErrors.system(context, _c, errorDetail == null ? 'Could not read the router log: $error' : error,
          logDetail: errorDetail);
    }
  }

  /// The newest lines are at the BOTTOM of a syslog, and they are what anyone opening this screen came
  /// for. Jumping after the frame that laid the text out, so the extent is known.
  void _jumpToNewest() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  /// After a page goes in above, puts the reader back the same distance from the bottom.
  void _keepDistanceFromBottom(double anchorFromBottom) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final max = _scroll.position.maxScrollExtent;
        final target = (max - anchorFromBottom).clamp(0.0, max);
        if ((target - _scroll.offset).abs() > 0.5) _scroll.jumpTo(target);
      });

  /// One page's text, or why it could not be read.
  Future<(String?, String?)> _readPage(SSHClient client, LogPage page) async {
    try {
      return (unwrapPage((await runRouterCommand(client, page.command, allowFailure: true)).stdout), null);
    } catch (e) {
      return (null, plainError(e));
    }
  }

  /// The log files' sizes and the newest page.
  Future<({List<int> sizes, LogPage? page, String? first})> _readNewest(SSHClient client) async {
    final sizes = parseLogSizes((await runRouterCommand(client, buildLogSizesCommand(), allowFailure: true)).stdout);
    final page = nextLogPage(sizes: sizes, consumed: [0, 0]);
    final first = page == null ? null : unwrapPage((await runRouterCommand(client, page.command, allowFailure: true)).stdout);
    return (sizes: sizes, page: page, first: first);
  }

  /// Drops everything loaded and starts again from [first], the newest page. Called inside setState.
  void _startFrom(List<int> sizes, LogPage? loaded, String? first) {
    _sizes = sizes;
    _consumed = [0, 0];
    _pages.clear();
    _heldFragment = '';
    _exhausted = loaded == null;
    if (loaded == null || first == null) return;
    final split = splitPage(first, reachesStart: loaded.reachesStart);
    _pages.add(split.lines);
    _heldFragment = split.fragment;
    _consumed[kRouterLogFiles.indexOf(loaded.file)] = loaded.length;
    _exhausted = nextLogPage(sizes: _sizes, consumed: _consumed) == null;
  }

  /// Puts [text], the page older than everything loaded, above it. Called inside setState.
  ///
  /// The older page ends exactly where the held fragment begins, byte for byte, so the two together
  /// are the line the cut went through. A page that starts a new file holds nothing.
  void _insertOlder(LogPage page, String text) {
    final split = splitPage(text + _heldFragment, reachesStart: page.reachesStart);
    _pages.insert(0, split.lines);
    _heldFragment = split.fragment;
    _consumed[kRouterLogFiles.indexOf(page.file)] += page.length;
    _exhausted = nextLogPage(sizes: _sizes, consumed: _consumed) == null;
  }

  /// Fetches one page older than everything loaded, and inserts it ABOVE without moving the view.
  Future<void> _loadOlder() async {
    // Synchronous, before any await. `_onScroll` checks `_loading` and does not await this, and
    // `_loading` used to be set only after the credentials future resolved - so a flick that fired
    // two scroll callbacks in the same gap started two loads, each asking for the SAME page and
    // each correcting the scroll offset for its own insertion. That is the several-screen jump
    // reported in ID-099.
    if (_loading) return;
    final page = nextLogPage(sizes: _sizes, consumed: _consumed);
    if (page == null) {
      setState(() => _exhausted = true);
      return;
    }
    setState(() => _loading = true);
    // Anchored to the BOTTOM of the content rather than to how much was added at the top: whatever
    // appears or disappears above the reader - the page itself, the spinner that was showing while
    // it loaded - the distance from the last line is what the reader is actually looking at.
    final anchorFromBottom = _scroll.hasClients ? _scroll.position.maxScrollExtent - _scroll.offset : 0.0;

    final creds = await _credentials(prompt: false);
    if (creds == null || !mounted) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final (ip, user, pass) = creds;

    final (text, error) = await _readPage(_client(ip, user, pass), page);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (error == null && text != null) _insertOlder(page, text);
    });
    _keepDistanceFromBottom(anchorFromBottom);
    if (error != null && mounted) await AppErrors.system(context, _c, 'Could not read more of the router log: $error');
  }

  /// Copies everything loaded so far, with the credentials and the network's own identifiers taken out
  /// (ID-937): a log is copied to ask for help with it, usually in public. The screen still shows it whole.
  ///
  /// Android puts its own Copy/Share toolbar wherever the selection is, which on a full-height
  /// selection lands on top of these buttons - reported 2026-09-10, when a tap meant for Copy
  /// cleared the watchdog log instead. An in-app copy removes the need for the system toolbar in
  /// the one case where it gets in the way. armAutoClear: false - a log is not a credential, and
  /// the 60-second wipe would take back what was just copied.
  Future<void> _copy() async {
    final names = await _networkNames();
    final log = scrubRouterLog(_pages.join(), names: names ?? (devices: {}, hosts: {}), secrets: _c.secretForms);
    await _c.copyToClipboard(log.text, armAutoClear: false);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(copiedLogMessage(log.count, namesRead: names != null))));
    }
  }

  /// The names COPY takes out, read from the router now; null when it can't be asked, which COPY then says.
  Future<NetworkNames?> _networkNames() async {
    final creds = await _credentials(prompt: false);
    if (creds == null) return null;
    final (ip, user, pass) = creds;
    try {
      return parseNetworkNames((await runRouterCommand(_client(ip, user, pass), kNetworkNamesCommand)).stdout);
    } catch (_) {
      return null;
    }
  }

  /// One page, with the app's own lines picked out by colour.
  ///
  /// A syslog page is a wall of identical grey, and the lines anyone opens this screen for are a
  /// handful among hundreds. Built as ONE `Text.rich` per page rather than a widget per line, so
  /// the whole page stays a single selectable run and COPY still yields the text as it reads.
  static Widget _colourise(String page) {
    const base = TextStyle(color: kText, fontSize: 11, fontFamily: 'monospace');
    final lines = page.split('\n');
    return Text.rich(
      TextSpan(children: [
        for (var i = 0; i < lines.length; i++) _line(lines[i], last: i == lines.length - 1),
      ]),
      style: base,
    );
  }

  // A slot named in the line takes its own colour; the rest keeps the line's (ID-515).
  static TextSpan _line(String line, {required bool last}) {
    final colour = routerLogLineColour(line);
    return TextSpan(
      style: colour == null ? null : TextStyle(color: colour),
      children: slotSpans(last ? line : '$line\n', const TextStyle()),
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Named like the watchdog log's heading, in the same place and style (ID-033),
              // and coloured from the one destination map (ID-112).
              destinationHeading(AppDestination.routerLog, key: const Key('router_log_heading')),
              const SizedBox(height: 8),
              Expanded(
                child: !_hasContent
                    ? Center(
                        child: _loading
                            ? const CircularProgressIndicator(color: kHighlight)
                            : const Text('No log read yet.', style: TextStyle(color: kMuted, fontSize: 13)),
                      )
                    // One selection region over every loaded page, so "select all" spans the lot. A
                    // lazily-built list would page more cheaply and would not do that.
                    : SelectionArea(
                        child: SingleChildScrollView(
                          controller: _scroll,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (_loading)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: kHighlight),
                                  ),
                                ),
                              )
                            else if (_exhausted)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Text('- start of the router log -',
                                    textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 11)),
                              ),
                            for (final page in _pages) _colourise(page),
                          ]),
                        ),
                      ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: LogButtonRow(children: [
            logHelpButton(kHelpRouterLog, keyValue: 'router_log_help'),
            LogButton(keyValue: 'router_log_copy', label: 'COPY', onPressed: _hasContent ? _copy : null),
            LogButton(
              keyValue: 'router_log_refresh',
              label: 'REFRESH',
              busy: _loading,
              onPressed: _loading ? null : () => _refresh(prompt: true),
            ),
            LogButton(
              keyValue: 'router_log_home',
              label: 'HOME',
              onPressed: () => navigateToDestination(context, _c, AppDestination.menu),
            ),
          ]),
        ),
      ]),
    );
  }
}
