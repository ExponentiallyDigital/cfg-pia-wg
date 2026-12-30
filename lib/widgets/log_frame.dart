// widgets/log_frame.dart - what APP LOG, ROUTER LOG and the watchdog log have above their buttons: the title with its
// three icons, the search box, and the log itself, which a pinch makes larger or smaller (ID-1342).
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
// One widget for the three, so they can't drift apart. A screen says what its blocks of lines are, and, for ROUTER LOG,
// how to read the rest of the log.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../l10n.dart';
import '../log_download.dart';
import '../log_search.dart';
import '../log_size.dart';
import '../plain_error.dart';
import '../session_controller.dart';
import 'app_alert.dart';
import 'app_button.dart';
import 'app_scaffold.dart';
import 'error_presenter.dart';
import 'help_button.dart';
import 'log_chunk.dart';
import 'slot_text.dart';

/// What a screen's content is drawn with: the letter size, and what to mark in each block.
class LogMarks {
  const LogMarks(this.size, this.byChunk, this.present);
  final int size;
  final Map<int, List<LogHit>> byChunk;
  final LogHit? present;

  List<LogHit> of(int chunk) => byChunk[chunk] ?? const [];

  /// [present] for the block it is in, and null for the others, which then have nothing to draw again.
  LogHit? presentIn(int chunk) => present?.chunk == chunk ? present : null;
}

/// A log whose older part is still on the router.
class LogRest {
  const LogRest({required this.complete, required this.readAll, required this.stop, required this.progress});

  /// Whether all of the log is here already.
  final bool complete;

  /// Reads the rest. False when it was stopped or could not be read.
  final Future<bool> Function() readAll;
  final VoidCallback stop;

  /// Kilobytes read and in all, while [readAll] runs; null otherwise.
  final ValueListenable<(int, int)?> progress;
}

/// What a download of the log is called and says.
class LogSaving {
  const LogSaving({required this.prefix, required this.text, required this.logged});

  /// The start of the file's name, such as `router-log`.
  final String prefix;

  /// The log as it reads, with nothing taken out.
  final String Function() text;

  /// The app log's line, given the folder the file went to.
  final String Function(String where) logged;
}

class LogFrame extends StatefulWidget {
  const LogFrame({
    super.key,
    required this.title,
    required this.kinds,
    required this.chunks,
    required this.content,
    required this.scroll,
    required this.saving,
    required this.helpAnchor,
    this.subtitle,
    this.empty,
    this.rest,
    this.bottomPadding = 0,
    this.reload = 0,
  });

  final ScreenHeading title;

  /// A second line under the title: the watchdog log's VPN.
  final String? subtitle;

  /// The types of line this log has, for the search box.
  final List<LogKind> kinds;

  /// The blocks of lines, oldest first. None is an empty log, and then the icons do nothing.
  final List<LogChunk> chunks;

  /// What scrolls: the blocks, and whatever a screen puts above them.
  final Widget Function(LogMarks marks) content;

  /// Shown instead of the log when there is nothing to scroll.
  final Widget? empty;
  final ScrollController scroll;
  final LogSaving saving;
  final String helpAnchor;
  final LogRest? rest;

  /// Room below the last line.
  final double bottomPadding;

  /// Goes up when the log was read again from the top, by REFRESH.
  final int reload;

  @override
  State<LogFrame> createState() => _LogFrameState();
}

/// A place in the log that survives a change of letter size: a character, and how far down the view it was.
typedef _Place = ({int chunk, int offset, double dy});

class _LogFrameState extends State<LogFrame> {
  late SessionController _c;
  final _words = TextEditingController();
  final _viewport = GlobalKey();

  bool _open = false, _stopped = false, _atStart = false;

  /// The reading of the whole log while it runs, which everyone who needs it waits for.
  Future<bool>? _reading;

  /// The thing found that the reader is at, and what names it once its block is gone: the line's words, where in them,
  /// and how far from the newest.
  LogHit? _present;
  ({String line, int? start, int fromNewest})? _at;

  String _foundFor = '';
  List<LogHit> _found = const [];
  Map<int, List<LogHit>> _byChunk = const {};

  /// The fingers on the log, and the pinch they are making.
  final Map<int, Offset> _fingers = {};

  /// How far the picture is stretched, or null with no pinch. A notifier, so that a finger's movement draws the picture and
  /// builds nothing.
  final ValueNotifier<double?> _pinch = ValueNotifier(null);
  double _spread = 0;
  _Place? _held;
  Offset _between = Offset.zero;

  bool get _empty => widget.chunks.isEmpty;
  bool get _complete => widget.rest?.complete ?? true;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_noteStart);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c = SessionScope.of(context);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_noteStart);
    _words.dispose();
    _pinch.dispose();
    super.dispose();
  }

  void _noteStart() {
    if (!widget.scroll.hasClients) return;
    final at = widget.scroll.position;
    final start = at.pixels <= 1 && at.maxScrollExtent > 0 && (_complete || _stopped);
    if (start != _atStart) setState(() => _atStart = start);
  }

  void _after(VoidCallback run) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) run();
      });

  // ── Search ────────────────────────────────────────────────────────────────

  @override
  void didUpdateWidget(LogFrame old) {
    super.didUpdateWidget(old);
    if (old.reload == widget.reload) return;
    // Read again: what stopped the last reading is forgotten, and the reader is taken back to where they were.
    _stopped = false;
    _foundFor = '';
    _show = true;
  }

  /// Set when the view is to go to the thing the reader is at, as soon as it is found.
  bool _show = false;

  void _toggleSearch() => setState(() {
        _open = !_open;
        _stopped = false;
        _present = null;
        _at = null;
        _foundFor = '';
        if (_open) _words.text = _c.logQuery.words;
      });

  /// A changed word or tick: look again, and go to the newest thing found.
  void _ask(VoidCallback change) => setState(() {
        change();
        _present = null;
        _at = null;
        _stopped = false;
      });

  /// Everything found, looked for again only when the words, the ticks or the blocks change.
  List<LogHit> _hits() {
    final query = _c.logQuery;
    final asked = '${query.words}|${query.ticked(widget.kinds)}|${widget.chunks.map(identityHashCode).join(',')}';
    if (asked != _foundFor) {
      _foundFor = asked;
      _found = findInLog([for (final chunk in widget.chunks) chunk.searched], query, widget.kinds);
      _byChunk = {};
      for (final hit in _found) {
        (_byChunk[hit.chunk] ??= []).add(hit);
      }
      _keepPresent();
    }
    return _found;
  }

  String _lineOf(LogHit hit) => widget.chunks[hit.chunk].lines[hit.line].text;

  /// The same thing as the one the reader was at, nearest to where it was, or null.
  LogHit? _again() {
    final at = _at;
    if (at == null) return null;
    LogHit? best;
    var off = 0;
    for (var i = 0; i < _found.length; i++) {
      final away = (_found.length - i - at.fromNewest).abs();
      if (_found[i].start != at.start || _lineOf(_found[i]) != at.line) continue;
      if (best == null || away < off) {
        best = _found[i];
        off = away;
      }
    }
    return best;
  }

  /// After the log changed, stays on the thing the reader was at, without moving. Where that line isn't read yet, it is
  /// waited for; where it is gone, or nothing was chosen, the newest is taken.
  void _keepPresent() {
    final same = _again();
    if (same != null) {
      _present = same;
      if (_show) _after(() => _reveal(same));
      _show = false;
    } else if (_at != null && !_complete && !_stopped) {
      _present = null;
    } else {
      _go(_found.lastOrNull);
      _show = false;
    }
  }

  void _go(LogHit? hit) {
    _present = hit;
    _at = hit == null ? null : (line: _lineOf(hit), start: hit.start, fromNewest: _found.length - _found.indexOf(hit));
    if (hit != null) _after(() => _reveal(hit));
  }

  void _step(int by) {
    final at = _present == null ? -1 : _found.indexOf(_present!);
    if (at >= 0 && at + by >= 0 && at + by < _found.length) setState(() => _go(_found[at + by]));
  }

  /// Reads the rest of the log for a search that needs it.
  void _readForSearch() {
    if (!_open || _complete || _stopped || _reading != null || _c.logQuery.isEmpty(widget.kinds)) return;
    _after(_readAll);
  }

  /// True when all of the log is here. A search, the top and a download all wait for the one reading.
  Future<bool> _readAll() {
    final rest = widget.rest;
    if (rest == null || rest.complete) return Future.value(true);
    return _reading ??= _readRest(rest);
  }

  Future<bool> _readRest(LogRest rest) async {
    final all = await rest.readAll();
    _reading = null;
    if (mounted) {
      setState(() {
        _stopped = !all;
        _foundFor = '';
      });
    }
    return all;
  }

  // ── Positions ─────────────────────────────────────────────────────────────

  RenderBox? get _view => _viewport.currentContext?.findRenderObject() as RenderBox?;

  /// Where on the screen the top of the character at [offset] in block [chunk] is.
  double? _screenY(int chunk, int offset) {
    final paragraph = widget.chunks[chunk].paragraph;
    if (paragraph == null) return null;
    final box = paragraph.getBoxesForSelection(TextSelection(baseOffset: offset, extentOffset: offset + 1)).firstOrNull;
    return box == null ? null : paragraph.localToGlobal(Offset(0, box.top)).dy;
  }

  /// Scrolls so that [offset] in block [chunk] is [dy] below the top of the view.
  void _putAt(int chunk, int offset, double dy) {
    final view = _view;
    if (view == null || chunk >= widget.chunks.length || !widget.scroll.hasClients) return;
    final y = _screenY(chunk, offset);
    if (y == null) return;
    final target = widget.scroll.offset + y - view.localToGlobal(Offset.zero).dy - dy;
    widget.scroll.jumpTo(target.clamp(0.0, widget.scroll.position.maxScrollExtent));
  }

  void _reveal(LogHit hit) {
    final view = _view;
    if (view == null || hit.chunk >= widget.chunks.length) return;
    _putAt(hit.chunk, widget.chunks[hit.chunk].starts[hit.line] + (hit.start ?? 0), view.size.height * 0.3);
  }

  /// The character at the screen's [at], or the first below it.
  _Place? _placeAt(Offset at) {
    final view = _view;
    if (view == null) return null;
    for (var i = 0; i < widget.chunks.length; i++) {
      final paragraph = widget.chunks[i].paragraph;
      if (paragraph == null) continue;
      final local = paragraph.globalToLocal(at);
      if (local.dy > paragraph.size.height) continue;
      final offset = paragraph.getPositionForOffset(local).offset;
      final y = _screenY(i, offset);
      return y == null ? null : (chunk: i, offset: offset, dy: y - view.localToGlobal(Offset.zero).dy);
    }
    return null;
  }

  // ── Pinch ─────────────────────────────────────────────────────────────────

  double get _distance {
    final two = _fingers.values.take(2).toList();
    return (two[0] - two[1]).distance;
  }

  void _down(PointerDownEvent event) {
    _fingers[event.pointer] = event.position;
    if (_fingers.length != 2 || _empty) return;
    final two = _fingers.values.toList();
    _spread = math.max(_distance, 1);
    final middle = (two[0] + two[1]) / 2;
    _held = _placeAt(middle);
    _between = _view?.globalToLocal(middle) ?? Offset.zero;
    // Ends a scroll the first finger had begun.
    if (widget.scroll.hasClients) widget.scroll.jumpTo(widget.scroll.offset);
    _pinch.value = 1;
  }

  void _move(PointerMoveEvent event) {
    if (!_fingers.containsKey(event.pointer)) return;
    _fingers[event.pointer] = event.position;
    if (_pinch.value == null || _fingers.length < 2) return;
    final size = _c.logSize.value;
    _pinch.value = (_distance / _spread).clamp(kLogSizeMin / size, kLogSizeMax / size);
  }

  void _up(PointerEvent event) {
    _fingers.remove(event.pointer);
    final pinch = _pinch.value;
    if (pinch == null || _fingers.length > 1) return;
    final held = _held;
    _held = null;
    _pinch.value = null;
    unawaited(_c.setLogSize(clampLogSize(_c.logSize.value * pinch)));
    if (held != null) _after(() => _putAt(held.chunk, held.offset, held.dy));
  }

  // ── The icons ─────────────────────────────────────────────────────────────

  Future<void> _toStartOrNewest() async {
    final scroll = widget.scroll;
    if (_atStart) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      return;
    }
    await _readAll();
    _after(() {
      if (scroll.hasClients) scroll.jumpTo(0);
      _noteStart();
    });
  }

  Future<bool> _warned() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppAlert(
        content: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.error_outline, color: kError, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                for (final (i, part) in ctx.l10n.logWarning.split('*').indexed)
                  TextSpan(text: part, style: i.isOdd ? const TextStyle(color: kWarn) : null),
              ]),
              key: const Key('log_download_warning'),
              style: const TextStyle(color: kText, fontSize: 13),
            ),
          ),
        ]),
        actions: dialogActions(widget.helpAnchor, [
          AppButton(keyValue: 'log_download_cancel', label: ctx.l10n.buttonCancel, role: ButtonRole.dismiss, onPressed: () => Navigator.pop(ctx, false)),
          AppButton(keyValue: 'log_download_ok', label: ctx.l10n.buttonOk, onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    return ok ?? false;
  }

  Future<void> _download() async {
    if (!await _warned() || !mounted) return;
    if (!await _readAll() || !mounted) return;
    try {
      final where = await saveLog(logFileName(widget.saving.prefix, DateTime.now()), widget.saving.text());
      if (where == null || !mounted) return;
      // The folder alone: the name can be changed in the save window, and the phone doesn't always say to what.
      final folder = where.folder;
      _c.logEntry(folder == null ? currentL10n.logSaved : widget.saving.logged(folder));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(currentL10n.logSaved)));
    } catch (e) {
      if (mounted) await AppErrors.system(context, _c, currentL10n.logSaveFailed(plainError(e)));
    }
  }

  // ── Building ──────────────────────────────────────────────────────────────

  Widget _icon(String key, IconData icon, String name, VoidCallback? onPressed, {bool on = false}) => Container(
        width: 44,
        height: 40,
        decoration: BoxDecoration(
          border: Border.all(color: on ? kHighlight : Colors.transparent),
          borderRadius: BorderRadius.circular(8),
        ),
        child: IconButton(
          key: Key(key),
          padding: EdgeInsets.zero,
          tooltip: name,
          color: kHighlight,
          disabledColor: kHint,
          onPressed: onPressed,
          icon: Icon(icon, size: 22),
        ),
      );

  /// The title at the left, its three icons at the right. A title too long for the room shrinks, and a VPN under it with it.
  Widget _titleRow() {
    final l = context.l10n;
    final subtitle = widget.subtitle;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                widget.title,
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: SlotText(subtitle, style: ScreenHeading.style.copyWith(color: widget.title.colour)),
                  ),
              ]),
            ),
          ),
        ),
      ),
      _icon('log_search', Icons.search, l.logSearch, _empty ? null : _toggleSearch, on: _open),
      _icon(
        'log_top',
        _atStart ? Icons.keyboard_double_arrow_down : Icons.keyboard_double_arrow_up,
        _atStart ? l.logToNewest : l.logToStart,
        _empty ? null : _toStartOrNewest,
      ),
      _icon('log_download', Icons.download, l.logDownload, _empty ? null : _download),
    ]);
  }

  /// A type's name in its lines' colour. APP LOG's successes are white, the watchdog log's teal.
  (String, Color) _kind(LogKind kind) {
    final l = context.l10n;
    return switch (kind) {
      LogKind.error => (l.logKindError, kError),
      LogKind.warning => (l.logKindWarning, kWarn),
      LogKind.success => (l.logKindSuccess, widget.kinds.contains(LogKind.info) ? Colors.white : kHighlight),
      LogKind.info => (l.logKindInfo, kHighlight),
      LogKind.app => (l.logKindApp, kHighlight),
      LogKind.watchdog => (l.logKindWatchdog, kWatchdogText),
      LogKind.router => (l.logKindRouter, kText),
      LogKind.routine => (l.logKindRoutine, kWatchdogText),
    };
  }

  Widget _tick(LogKind kind) {
    final (name, colour) = _kind(kind);
    final kinds = _c.logQuery.kinds;
    void flip() => _ask(() => kinds.contains(kind) ? kinds.remove(kind) : kinds.add(kind));
    return InkWell(
      key: Key('log_tick_${kind.name}'),
      onTap: flip,
      child: MergeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(
            value: kinds.contains(kind),
            onChanged: (_) => flip(),
            activeColor: kHighlight,
            checkColor: kOnPrimary,
            side: const BorderSide(color: kMuted, width: 1.5),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          Text(name, style: TextStyle(color: colour, fontSize: 12)),
          const SizedBox(width: 6),
        ]),
      ),
    );
  }

  Widget _small(String key, IconData icon, String name, VoidCallback? onPressed, {Color colour = kHighlight}) => IconButton(
        key: Key(key),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        tooltip: name,
        color: colour,
        disabledColor: kMuted,
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
      );

  Widget _findRow(List<LogHit> hits) {
    final l = context.l10n;
    final at = _present == null ? -1 : hits.indexOf(_present!);
    return Row(children: [
      Expanded(
        child: TextField(
          key: const Key('log_find'),
          controller: _words,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: kText, fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            hintText: l.logFind,
            // A long one takes a second line on a narrow phone rather than being cut.
            hintMaxLines: 2,
          ),
          onChanged: (words) => _ask(() => _c.logQuery.words = words),
        ),
      ),
      if (at >= 0)
        Text(l.logFoundOf(hits.length - at, hits.length), key: const Key('log_found'), style: const TextStyle(color: kMuted, fontSize: 11)),
      // Older is up: number 1 is the newest.
      _small('log_older', Icons.keyboard_arrow_up, l.logOlder, at > 0 ? () => _step(-1) : null),
      _small('log_newer', Icons.keyboard_arrow_down, l.logNewer, at >= 0 && at < hits.length - 1 ? () => _step(1) : null),
      _small('log_close_search', Icons.close, l.logCloseSearch, _toggleSearch, colour: kMuted),
    ]);
  }

  Widget _searchBox(List<LogHit> hits) => Container(
        margin: const EdgeInsets.only(top: 8),
        decoration: BoxDecoration(color: kField, border: Border.all(color: kHighlight), borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 4, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _findRow(hits),
          const Divider(height: 1, color: kBorder),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(runSpacing: 4, children: [for (final kind in widget.kinds) _tick(kind)]),
          ),
          ..._searchNote(hits),
        ]),
      );

  /// What the box says of a search that found nothing, or couldn't be made of the whole log.
  List<Widget> _searchNote(List<LogHit> hits) {
    final nothing = !_c.logQuery.isEmpty(widget.kinds) && _complete && hits.isEmpty;
    final part = _stopped && !_complete;
    if (!part && !nothing) return const [];
    final note = part ? context.l10n.logPartSearched : context.l10n.logNotFound;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(note, key: const Key('log_search_note'), style: const TextStyle(color: kWarn, fontSize: 12)),
      ),
    ];
  }

  Widget _progress(LogRest rest) => ValueListenableBuilder<(int, int)?>(
        valueListenable: rest.progress,
        builder: (context, progress, _) {
          if (progress == null) return const SizedBox.shrink();
          final (done, total) = progress;
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(context.l10n.logReading(done, total), style: const TextStyle(color: kMuted, fontSize: 12)),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: total == 0 ? null : done / total, color: kHighlight, backgroundColor: kBorder),
                ]),
              ),
              const SizedBox(width: 12),
              AppButton(keyValue: 'log_stop', label: context.l10n.buttonStop, role: ButtonRole.destructive, compact: true, onPressed: rest.stop),
            ]),
          );
        },
      );

  Widget _log(LogMarks marks) {
    final empty = widget.empty;
    if (empty != null) return empty;
    return Listener(
      key: _viewport,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: ClipRect(
        child: ValueListenableBuilder<double?>(
          valueListenable: _pinch,
          child: widget.content(marks),
          // While the fingers move the picture is stretched; the letters are laid out once, when they lift.
          builder: (context, pinch, content) => Transform.scale(
            scale: pinch ?? 1,
            origin: _between,
            alignment: Alignment.topLeft,
            child: SingleChildScrollView(
              controller: widget.scroll,
              physics: pinch == null ? null : const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: widget.bottomPadding),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: _c.logSize,
        builder: (context, size, _) {
          final hits = _open ? _hits() : const <LogHit>[];
          _readForSearch();
          final rest = widget.rest;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _titleRow(),
            if (_open) _searchBox(hits),
            if (rest != null) _progress(rest),
            const SizedBox(height: 8),
            Expanded(child: _log(LogMarks(size, _open ? _byChunk : const {}, _open ? _present : null))),
          ]);
        },
      );
}
