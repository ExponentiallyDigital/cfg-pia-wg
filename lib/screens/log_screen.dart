// screens/log_screen.dart - Scrollable application log viewer (spec 2.1.4).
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
// The third log screen, and built like the other two: a heading, the log filling the body, and COPY / CLEAR /
// HOME in one pinned row at the bottom. It opens at the newest entry, because the reason
// anyone comes here is to see what just happened.

import '../l10n.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../log_search.dart';
import '../widgets/log_copy.dart';
import '../widgets/log_frame.dart';
import '../session_controller.dart';
import '../widgets/app_drawer.dart';
import '../help_anchors.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/common_fields.dart';
import '../widgets/log_buttons.dart';

class LogScreen extends StatefulWidget {
  const LogScreen({super.key, this.testClientFactory});

  /// Injected by tests so COPY can read the router's device names without a router.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  final _scroll = ScrollController();
  final _blocks = AppLogBlocks();
  Listenable? _logChanges;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final changes = SessionScope.of(context).logChanges;
    if (!identical(changes, _logChanges)) {
      _logChanges?.removeListener(_onLogChanged);
      _logChanges = changes..addListener(_onLogChanged);
    }
  }

  // Lines that arrive while the screen is open follow on at the bottom, as long as the reader is
  // there already. It used to scroll to the end only on opening, so an APPLY running behind it
  // looked as if it had stopped (ID-285 retest, R5). Someone scrolled up to read is left alone.
  void _onLogChanged() {
    final atEnd = !_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent - 48;
    if (atEnd) WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  @override
  void initState() {
    super.initState();
    // After the first layout, so maxScrollExtent is real. Opening at the top means scrolling past
    // a session's worth of history to reach the line that brought the user here.
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  @override
  void dispose() {
    _logChanges?.removeListener(_onLogChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
  }

  // The panel's lines as they read, with what identifies this network taken out (ID-994). The screen still shows it all.
  Future<void> _copy(SessionController c) => copyScrubbedLog(context, c, c.log.map((e) => e.message).join('\n'),
      helpAnchor: kHelpAppLog, testClientFactory: widget.testClientFactory);

  @override
  Widget build(BuildContext context) {
    final c = SessionScope.of(context);
    return Material(
      color: kBg,
      child: ListenableBuilder(
        // The log's own changes, not every controller notification: the whole log is laid out again on
        // each rebuild, and a clipboard countdown alone would do that once a second (ID-004).
        listenable: c.logChanges,
        builder: (context, _) {
          final blocks = _blocks.of(c.log);
          return Column(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: LogFrame(
                // Named like the watchdog log's heading, in the same place and style (ID-033),
                // and coloured from the one destination map (ID-112).
                title: destinationHeading(AppDestination.log, key: const Key('app_log_heading')),
                kinds: kAppLogKinds,
                chunks: blocks,
                scroll: _scroll,
                helpAnchor: kHelpAppLog,
                saving: LogSaving(
                  prefix: 'app-log',
                  text: () => c.log.map((e) => e.message).join('\n'),
                  logged: currentL10n.logDownloadedApp,
                ),
                content: (marks) => SizedBox(
                  width: double.infinity,
                  child: LogPanel(entries: c.log, blocks: blocks, marks: marks),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: LogButtonRow(children: [
              logHelpButton(kHelpAppLog, keyValue: 'app_log_help'),
              LogButton(keyValue: 'app_log_copy', label: currentL10n.buttonCopy, onPressed: c.log.isEmpty ? null : () => _copy(c)),
              LogButton(
                keyValue: 'app_log_clear',
                label: currentL10n.buttonClear,
                destructive: true,
                onPressed: c.log.isEmpty ? null : c.clearLog,
              ),
              LogButton(
                keyValue: 'app_log_home',
                label: currentL10n.buttonHome,
                onPressed: () => navigateToDestination(context, c, AppDestination.menu),
              ),
            ]),
          ),
        ]);
        },
      ),
    );
  }
}
