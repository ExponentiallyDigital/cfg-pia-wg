// session_controller.dart - App-wide volatile session state shared across screens.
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
// Holds the credentials, generated config, application log, and the 60-second clipboard
// auto-clear timer that must persist while the user moves between the workflow screens.
//
// Everything here is volatile and is wiped on "Exit app" and when the app is backed out via
// the main menu. ONE value is written to device storage and survives that wipe: the router LAN
// address, held by RouterPrefs in router_prefs.dart, which explains why. No credential ever
// goes there - not the PIA login, not the SSH password, not the SMTP password.

import 'dart:async';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart';

import 'clipboard_service.dart';
import 'entitlement.dart';
import 'firmware.dart' show appVersionLabel;
import 'merlin_vpn_director.dart' show RuleAction;
import 'router_script_integrity.dart' show checkRouterScripts, kStickBack, kStickBackCommand;
import 'router_watchdog.dart' show RouterWatchdog, shellSingleQuote;
import 'router_host_keys.dart';
import 'router_prefs.dart';
import 'share_cache.dart';
import 'router_session.dart';
import 'watchdog_email.dart';
import 'widget_key.dart' show WidgetKeyStore, widgetKeyPairFromSeed;
import 'widget_key_service.dart';
import 'l10n.dart';
import 'app_language.dart';
import 'log_search.dart';
import 'log_size.dart';
import 'plain_error.dart';

// Default DNS servers (Quad9), matching the value the standalone form pre-fills.
const String kDefaultDns = '9.9.9.9, 149.112.112.112';

// Starting points for the router SSH form, used wherever it appears - the router screens, and the
// inline prompt ABOUT, SETTINGS and the router log share - so they never disagree. This is the ASUS factory
// address and is only a first-run fallback: once a connect succeeds, the address the user
// actually typed is remembered (RouterPrefs) and prefills ahead of it.
//
// It carries the default port explicitly. The field's hint shows the `host:port` form, but a hint
// only appears while the field is EMPTY and this one is always prefilled - so the hint was never
// seen and the syntax was undiscoverable. Showing `:22` in the value itself is the only place a
// user actually looks. splitHostPort parses it back, so nothing downstream sees the port.
//
// Do not replace this with a real router address - router_prefs_test.dart fails the build if the
// host half changes.
const String kDefaultRouterIp = '192.168.50.1:22';
const String kDefaultSshUsername = 'admin';

/// The app log's cap, in characters (ID-004). The log is never written to storage, so it holds the most a
/// user can both see and copy: half the lower of two limits, measured 2026-09-15 with `tool/log_cap_probe.dart`
/// on an Android 17 emulator. The LOG screen, drawing the log in blocks of 100 lines, added a line within a
/// 16 ms frame up to about 200,000 characters; the clipboard took 1,000,000 characters and failed at 2,000,000
/// (TransactionTooLargeException). The screen is the lower, so half of it - about 1,300 lines, some ten
/// times a heavy session - with room left for a phone slower than the emulator.
const int kLogCapChars = 100000;

/// The first line of a log that has been cut: shown on the LOG screen and included in COPY, so a log
/// that is not whole never passes for one.
String logTruncatedMessage(int lines) => currentL10n.logTruncated(lines);

/// The navigable destinations. [routeName] doubles as the [RouteSettings] name used by the
/// destination observer to track which screen is on top (for the drawer's no-op-on-current).
enum AppDestination {
  menu('main_menu'),
  standalone('standalone'),
  manageRouter('manage_router'),
  watchdog('watchdog'),
  // DEVICES since ID-261: a device can be renamed and disabled there too, not only assigned. The route
  // name stays, so nothing keyed on it moves.
  deviceAssignment('device_assignment'),
  // ID-458: the public address of this phone and of each tunnel.
  network('network'),
  // ID-594: where the router's lookups go and every DNS option; the two DNS reports moved here from SETTINGS.
  dns('dns'),
  routerLog('router_log'),
  log('log'),
  settings('settings'),
  about('about');

  const AppDestination(this.routeName);
  final String routeName;

  /// The screen's name in [l], the one string the menu, the drawer and the heading share.
  String titleIn(AppLocalizations l) => switch (this) {
        menu => l.screenMainMenu,
        standalone => l.screenStandalone,
        manageRouter => l.screenManage,
        watchdog => l.screenWatchdog,
        deviceAssignment => l.screenDevices,
        network => l.screenNetwork,
        dns => l.screenDns,
        routerLog => l.screenRouterLog,
        log => l.screenAppLog,
        settings => l.screenSettings,
        about => l.screenAbout,
      };

  /// [titleIn] the language the app is showing.
  String get title => titleIn(currentL10n);
}

/// A single timestamped line in the in-memory application log.
class LogEntry {
  final String message;

  /// [isWarning] is the third state, and it exists because red was being spent on things that
  /// needed no action - a dropped SSH connection the app is already reconnecting, a stuck router
  /// command it has already cleared. A log where most of the red is routine is a log nobody reads.
  final bool isError, isSuccess, isWarning;
  LogEntry(this.message, {this.isError = false, this.isSuccess = false, this.isWarning = false});
}

/// How often the router is asked for a missing stick while its notice shows (ID-1195).
const Duration kStickRecheck = Duration(seconds: 10);

/// The shared, volatile session state. Exposed to the widget tree via [SessionScope].
///
/// A single periodic tick drives the 60-second clipboard auto-clear countdown.
class SessionController extends ChangeNotifier {
  SessionController({
    this._clipboardTimeout = kClipboardTimeout,
    this._tickInterval = const Duration(seconds: 1),
    Future<void> Function(String text)? clipboardWriter,
    RouterPrefs? routerPrefs,
    LanguagePrefs? languagePrefs,
    LogSizePrefs? logSizePrefs,
    RouterHostKeys? hostKeys,
    this._logCapChars = kLogCapChars,
    this._checkRouterScripts = false,
    Future<Uint8List?> Function()? ownWidgetKey,
  })  : _ownWidgetKey = ownWidgetKey ?? _storedWidgetKey,
        _clipboardWriter = clipboardWriter ?? _defaultClipboardWriter,
        // A test that injects a writer clears through it, as before; the app reads the clear back.
        _clipboardClearer = clipboardWriter == null
            ? clearSystemClipboard
            : (() async {
                await clipboardWriter('');
                return null;
              }),
        _routerPrefs = routerPrefs ?? RouterPrefs(),
        _languagePrefs = languagePrefs ?? LanguagePrefs(),
        _logSizePrefs = logSizePrefs ?? LogSizePrefs(),
        _hostKeys = hostKeys ?? routerHostKeys {
    routerHostKeyWarning = (m) => onLog(m, isWarning: true);
    routerHostKeyNote = (m) => onLog(m);
  }

  // An empty write means "clear", and clearing goes through the host so Android does not show
  // its clipboard popup for it - see clipboard_service.dart. A copy is marked sensitive, so
  // Android 13+ hides it in the clipboard preview (ID-313).
  static Future<void> _defaultClipboardWriter(String text) => text.isEmpty ? clearSystemClipboard() : copySensitive(text);

  // ── Credentials & config (volatile) ─────────────────────────────────────────
  String piaUsername = '';
  String piaPassword = '';
  String dns = kDefaultDns;
  String routerIp = '';
  String sshUsername = '';
  String sshPassword = '';
  String? generatedConfig;
  String generatedRegionId = '';

  /// The watchdog email settings last entered or read this session, so the next watchdog's form starts from
  /// them (ID-050). A credential like the others here: wiped when the app exits, never stored on the phone.
  EmailSettings? watchdogEmail;

  // ── The language (ID-1047) ────────────────────────────────────────────────────
  final LanguagePrefs _languagePrefs;

  /// The language picked in SETTINGS, or '' for the phone's. A notifier of its own: the app rebuilds wholly when it
  /// changes, which [notifyListeners] is far too frequent for. [wipeAll] leaves it alone.
  final ValueNotifier<String> language = ValueNotifier<String>('');

  /// Reads the saved pick, at startup. A pick made while it was being read stands.
  Future<void> loadLanguage() async {
    final before = language.value;
    final saved = await _languagePrefs.load();
    if (language.value == before && saved.isNotEmpty) language.value = saved;
  }

  String _shownLanguage = '';

  /// Keeps [code] as the language on screen, for the background refresh.
  void noteShownLanguage(String code) {
    if (code == _shownLanguage) return;
    _shownLanguage = code;
    unawaited(_languagePrefs.saveShown(code));
  }

  /// Keeps and applies [code]. False when it could not be saved, and nothing changes.
  Future<bool> setLanguage(String code) async {
    if (!await _languagePrefs.save(code)) return false;
    language.value = code;
    return true;
  }

  // ── The logs (ID-1342) ────────────────────────────────────────────────────────
  final LogSizePrefs _logSizePrefs;

  /// The size of the letters in the three logs.
  final ValueNotifier<int> logSize = ValueNotifier<int>(kLogSizeDefault);

  /// What the search box holds, for all three logs, until the app closes.
  final LogQuery logQuery = LogQuery();

  /// Reads the saved size, at startup. A size set while it was being read stands.
  Future<void> loadLogSize() async {
    final before = logSize.value;
    final saved = await _logSizePrefs.load();
    if (logSize.value == before) logSize.value = saved;
  }

  /// Applies and keeps [size].
  Future<void> setLogSize(int size) async {
    logSize.value = clampLogSize(size);
    await _logSizePrefs.save(logSize.value);
  }

  // ── Remembered router address (the only persisted value) ─────────────────────
  final RouterPrefs _routerPrefs;

  /// The router's recorded SSH host key (ID-308). FORGET ROUTER IP clears it with the address.
  final RouterHostKeys _hostKeys;

  /// The address remembered from a previous session, or empty if there is none. Prefills the SSH
  /// form ahead of [kDefaultRouterIp], and is deliberately NOT cleared by [wipeAll] - it is not a
  /// credential, and wiping it on every exit would defeat the point of storing it.
  String rememberedRouterIp = '';

  /// Reads the remembered address into [rememberedRouterIp]. Called once at startup.
  Future<void> loadRememberedRouterIp() async {
    rememberedRouterIp = await _routerPrefs.load();
    if (rememberedRouterIp.isNotEmpty) notifyListeners();
  }

  /// Remembers [ip]. Call ONLY after a connect to it has succeeded, so an address that does not
  /// work is never stored. A rejected or failed write leaves the previous value alone.
  Future<void> rememberRouterIp(String ip) async {
    final stored = await _routerPrefs.remember(ip);
    if (stored.isEmpty || stored == rememberedRouterIp) return;
    rememberedRouterIp = stored;
    logEntry(currentL10n.routerRemembered);
    notifyListeners();
  }

  /// Deletes the stored address and the router's SSH key. Wired to FORGET ROUTER IP on the SETTINGS screen.
  /// Returns what it found afterwards, in the words the app log gets.
  Future<String> forgetRouterIp() async {
    await _routerPrefs.forget();
    // A reset or reflashed router has a new SSH key, and FORGET is what the refusal tells the user
    // to use, so the recorded key goes with the address (ID-308).
    final keyGone = await _hostKeys.forgetAll();
    rememberedRouterIp = '';
    // The session value shadows the remembered one in [routerIpPrefill], and simply opening a
    // router screen copies the prefill into it - so clearing only the stored copy left the address
    // still on screen and the button looking broken. Forgetting has to mean forgetting.
    routerIp = '';
    // ...and the auto-reconnect on re-entering a router screen must not fire against an address
    // the user has just asked the app to drop.
    routerConnected = false;
    // What was staged was for that router (ID-1181).
    clearStagedAssignments();
    // Read back before it is reported (ID-338): forget() never throws, so it cannot say it failed.
    final addressGone = (await _routerPrefs.load()).isEmpty;
    final result = switch ((addressGone, keyGone)) {
      (true, true) => currentL10n.routerForgot,
      // ID-939: a key left behind refuses a router that has a new one, so this has to say what to do.
      (true, false) => currentL10n.routerForgotAddressOnly,
      (false, true) => currentL10n.routerForgotKeyOnly,
      (false, false) => currentL10n.routerForgotNeither,
    };
    logEntry(result, isError: !addressGone || !keyGone);
    notifyListeners();
    return result;
  }

  // ---- Declined helper-binary installs ----------------------------------------
  /// Sets of missing-binary paths the user has said "not now" to. Session-scoped deliberately:
  /// re-entering the screen must not re-ask, but a restart should, because by then they may have
  /// installed them by hand. Not persisted - a refusal is not a setting.
  final Set<String> declinedBinaryInstalls = {};

  /// What the SSH form should start with: what the user typed this session, else the address
  /// remembered from a previous one, else the ASUS factory default.
  String get routerIpPrefill =>
      [routerIp, rememberedRouterIp].firstWhere((ip) => ip.isNotEmpty, orElse: () => kDefaultRouterIp);

  // ── Application log ──────────────────────────────────────────────────────────
  final List<LogEntry> log = [];

  /// Notifies when [log] changes, and only then (ID-004). The LOG screen listens to this rather than
  /// to the controller, which also notifies once a second during a clipboard countdown and on every
  /// modal, router and purchase change - each of which used to lay the whole log out again.
  Listenable get logChanges => _logRevision;
  final ValueNotifier<int> _logRevision = ValueNotifier<int>(0);

  final int _logCapChars;
  int _logChars = 0;
  int _droppedLines = 0;

  // ── Clipboard timer ──────────────────────────────────────────────────────────
  final Duration _clipboardTimeout, _tickInterval;
  final Future<void> Function(String text) _clipboardWriter;

  /// Clears the clipboard and says whether it read it back empty: true yes, false it could not
  /// check (Android hides the clipboard from a backgrounded app), null it wrote an empty string.
  final Future<bool?> Function() _clipboardClearer;

  Timer? _tickTimer;
  DateTime? _clipboardDeadline;
  int clipboardSeconds = 0;

  // ── Modal depth (tracked for the error presenter) ─────────────────────────────
  int modalDepth = 0;
  bool get modalsOpen => modalDepth > 0;

  // The screen currently on top, maintained by the DestinationObserver. Used by the drawer to
  // no-op when the current destination is re-selected. Plain field (no notify needed).
  AppDestination currentDestination = AppDestination.menu;

  // True once a router SSH connect has succeeded this session (drives auto-reconnect on entry).
  bool routerConnected = false;

  /// Whether a screen away from the router screens can act on the router WITHOUT asking first.
  ///
  /// `routerConnected` is the load-bearing part. Three non-empty strings is not the same question:
  /// merely opening MANAGE writes the FACTORY DEFAULT address into `routerIp` before the user has
  /// typed anything, so a test of "are these fields filled in" says yes for a session that has
  /// never reached a router. Reported on a tablet in 423 - DEL PIA CERT, the ABOUT script-version
  /// link and the router log all tried to connect to 192.168.50.1 instead of asking.
  bool get canReuseRouterSession =>
      routerConnected && routerIp.trim().isNotEmpty && sshUsername.trim().isNotEmpty && sshPassword.isNotEmpty;

  // ── Entitlement ────────────────────────────────────────────────────────────────

  /// Whether the paid router features are available to this user.
  ///
  /// Mirrored onto the controller rather than read from [Entitlement] at each call site, because
  /// it CHANGES while the app is running - a purchase, a restore, or a refund arriving through
  /// Play's server notifications - and every gated control has to rebuild when it does. Screens
  /// already listen to this controller, so they get that for free.
  ///
  /// Deliberately NOT cleared by [wipeAll]: what someone has bought is not session state.
  bool get isUnlocked => _unlocked;
  bool _unlocked = Entitlement.isUnlocked;

  /// Called once at startup and again whenever the source of truth reports a change.
  void setUnlocked(bool value) {
    if (value == _unlocked) return;
    _unlocked = value;
    // A purchase restored: the next action opens a new connection, which checks the scripts again and updates them
    // (ID-1177).
    if (value && routerLockedScripts.isNotEmpty) {
      _scriptsCheckedFor.clear();
      unawaited(closeRouterSession());
    }
    notifyListeners();
  }

  // ── Staged device assignments ──────────────────────────────────────────────────
  // Held here rather than on DeviceAssignmentScreen's State, which is rebuilt from scratch every
  // time the screen is entered - so a glance at the log discarded a dozen staged assignments and
  // the user had to make them all again. Volatile like everything else here: cleared on APPLY, on
  // Discard, and by wipeAll.
  //
  // IP -> profile index 6, or null for "follows the default connection". Nothing here has been
  // written to the router; apply() re-reads and refuses on a conflict before it writes anything.
  final Map<String, int?> stagedAssignments = {};
  int? stagedDefaultIndex;

  /// MAC -> the device's new name, empty to clear it and show the detected one (ID-261).
  final Map<String, String> stagedNames = {};

  /// MAC -> true to disable the device's internet, false to enable it again (ID-261).
  final Map<String, bool> stagedBlocks = {};

  /// A rule's index in VPN Director's file -> what to do to it, for the rules the app does not own (ID-596). Merlin only.
  final Map<int, RuleAction> stagedRules = {};

  /// MACs of the stale device records to delete once APPLY runs, stock only (ID-971). A device staged here has no other staged change.
  final Set<String> stagedDeletes = {};

  void clearStagedAssignments() {
    stagedAssignments.clear();
    stagedDefaultIndex = null;
    stagedNames.clear();
    stagedBlocks.clear();
    stagedRules.clear();
    stagedDeletes.clear();
  }

  // ── Router SSH session ─────────────────────────────────────────────────────────
  // One connection, reused by every action, rather than a handshake and a dropbear login line per
  // button press. Owned here because this is what already owns the credentials and the session
  // lifetime, so every existing exit path tears it down for free.
  RouterSession? _routerSession;
  String _routerSessionKey = '';

  /// The shared router connection, opened lazily by [RouterSession] itself.
  ///
  /// A change of router IP, username or password gets a NEW session: the old one is pointed at a
  /// different box, or authenticated as a different user, and reusing it would silently ignore
  /// what the user just typed.
  RouterSession routerSession(Future<SSHClient> Function() connect) {
    final key = [routerIp, sshUsername, sshPassword].join('\u0000');
    final existing = _routerSession;
    if (existing != null && _routerSessionKey == key) return existing;
    if (existing != null) unawaited(existing.close());
    _routerSessionKey = key;
    return _routerSession = RouterSession(connect: connect, onLog: onLog, onConnected: _onRouterConnected);
  }

  // ── The scripts on the router (ID-483, ID-486, ID-487) ─────────────────────────
  /// Whether the first connection to each router checks the app's scripts on it. On in the app
  /// (app_shell.dart); off by default, so a test's fake router sees only the commands it is about.
  final bool _checkRouterScripts;

  /// This phone's widget public key, or null without one (ID-467). Injected by tests.
  final Future<Uint8List?> Function() _ownWidgetKey;

  static Future<Uint8List?> _storedWidgetKey() async {
    final store = WidgetKeyStore();
    await store.keepOnThisDevice(); // ID-527: a key kept before this build moves to this device only
    final seed = await store.read();
    return seed == null ? null : widgetKeyPairFromSeed(seed).publicKeyBytes;
  }

  /// Routers checked in this run of the app, by address: once each, not at every reconnect.
  final Set<String> _scriptsCheckedFor = {};

  /// Faults the routers' watchdogs recorded that the app log already shows.
  final Set<String> _seenScriptFaults = {};

  /// What the check found wrong and could not put right, one sentence each, for the main menu's
  /// banner. Empty when there is nothing, which is nearly always.
  List<String> routerScriptProblems = const [];

  /// The router's USB stick is missing (ID-1177): its banner stays until a check finds it back.
  bool routerStickMissing = false;

  Timer? _stickTimer;

  /// Asks again on the connection already open. With none, the next one runs the whole check.
  Future<void> _recheckStick() async {
    final s = _routerSession;
    if (s == null || !s.isConnected) return;
    try {
      final out = await RouterWatchdog(s, onLog: onLog).read(kStickBackCommand);
      if (!out.split('\n').contains(kStickBack)) return;
    } catch (_) {
      return;
    }
    _forgetStick();
    notifyListeners();
  }

  void _forgetStick() {
    routerStickMissing = false;
    _stickTimer?.cancel();
    _stickTimer = null;
  }

  /// The scripts a copy that isn't unlocked can't update (ID-1177): their banner stays until it is unlocked.
  List<String> routerLockedScripts = const [];

  /// A short message for the screen, shown as a snackbar by the app shell.
  void Function(String message)? onNotice;

  /// Run on every new connection, before an action uses it ([RouterSession.onConnected]).
  Future<void> _onRouterConnected(SSHClient client) async {
    // Lines a failure could not write to the router's log when it happened (ID-483).
    await RouterWatchdog(client, onLog: onLog).flushKeptRouterLog();
    if (!_checkRouterScripts || !_scriptsCheckedFor.add(routerIp.trim())) return;
    final r = await checkRouterScripts(client, canUpdate: isUnlocked, onLog: onLog, seenFaults: _seenScriptFaults);
    routerScriptProblems = r.unfixed;
    _forgetStick();
    routerStickMissing = r.stickMissing;
    if (r.stickMissing) _stickTimer = Timer.periodic(kStickRecheck, (_) => unawaited(_recheckStick()));
    routerLockedScripts = r.locked;
    // A banner stays until what it says is put right, so the next connection looks again (ID-1177).
    if (r.stickMissing || r.locked.isNotEmpty) _scriptsCheckedFor.remove(routerIp.trim());
    await _keepWidgetKeyCurrent(client);
    if (r.updated.isNotEmpty) {
      onNotice?.call(currentL10n.scriptsUpdated(appVersionLabel.isEmpty ? currentL10n.thisAppVersion : appVersionLabel, r.updated.join(', ')));
    }
    notifyListeners();
  }

  /// ID-467: the widget's read script and this phone's key line as this version has them, on every
  /// connection, paid or not: the script only reads, and an old line fills the web interface's
  /// Authorized Keys box. A failure is logged and nothing more; the action the connection is for goes on.
  Future<void> _keepWidgetKeyCurrent(SSHClient client) async {
    try {
      // What it changed is logged by the service, to the app log and the router's (ID-616).
      await WidgetKeyRouterService(client, onLog: onLog).keepCurrent(ownKey: await _ownWidgetKey());
    } catch (e) {
      logEntry(currentL10n.widgetKeyCheckFailed(plainError(e)), isWarning: true);
    }
  }

  /// After ABOUT has put the scripts right by hand.
  void clearRouterScriptProblems() {
    if (routerScriptProblems.isEmpty) return;
    routerScriptProblems = const [];
    notifyListeners();
  }

  /// Drops the shared connection. Idempotent; the next action opens a fresh one.
  Future<void> closeRouterSession() async {
    final s = _routerSession;
    _routerSession = null;
    _routerSessionKey = '';
    await s?.close();
  }

  // ── Logging ────────────────────────────────────────────────────────────────────
  void logEntry(String msg, {bool isError = false, bool isSuccess = false, bool isWarning = false}) {
    msg = scrubSecrets(msg);
    final now = DateTime.now();
    final ts = '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    log.add(LogEntry('[$ts] $msg', isError: isError, isSuccess: isSuccess, isWarning: isWarning));
    _logChars += log.last.message.length + 1;
    if (_logChars > _logCapChars) _trimLog();
    _logRevision.value++;
    notifyListeners();
  }

  /// Every secret this session holds, in each form the app sends it: as typed, and as [shellSingleQuote] and a
  /// double-quoted string write it, which differ when it holds a quote mark (ID-938). The escaped forms come first,
  /// since the typed one isn't in them. Short values are left out: they would redact ordinary words, and the app
  /// refuses passwords this short anyway.
  List<String> get secretForms => [
        for (final v in [piaPassword, sshPassword, watchdogEmail?.smtpPass ?? '', piaUsername, sshUsername])
          if (v.length >= 4) ...{
            shellSingleQuote(v).substring(1, shellSingleQuote(v).length - 1),
            v.replaceAllMapped(RegExp(r'["\\]'), (m) => '\\${m.group(0)}'),
            v,
          },
      ];

  /// [msg] with every secret this session holds taken out, whatever carried it in (ID-323).
  ///
  /// The app log is shown on screen and copied into bug reports. Redacting commands by key
  /// (`redactCommand`) missed stderr, secrets passed as arguments, and exceptions that quote a URL
  /// or a command, so every line is also checked here, at the one place the log is written, for the
  /// session's actual secret values - and for the two secrets the session never holds: the PIA token
  /// in a URL (`pt=`), and a WireGuard private key.
  String scrubSecrets(String msg) {
    var out = msg;
    for (final v in secretForms) {
      // Whole tokens only, so a router login of "admin" does not turn "administrator" into nonsense.
      out = out.replaceAll(RegExp('(?<![A-Za-z0-9])${RegExp.escape(v)}(?![A-Za-z0-9])'), '<redacted>');
    }
    return out
        .replaceAllMapped(RegExp(r'([?&]pt=)[^&\s]+'), (m) => '${m.group(1)}<redacted>')
        .replaceAllMapped(RegExp(r'(PrivateKey\s*=\s*)\S+'), (m) => '${m.group(1)}<redacted>');
  }

  // Adapter matching the `void Function(String, {bool isError, bool isSuccess, bool isWarning})` callback
  // shape used throughout router_push / router_watchdog / watchdog_dialog.
  void onLog(String msg, {bool isError = false, bool isSuccess = false, bool isWarning = false}) =>
      logEntry(msg, isError: isError, isSuccess: isSuccess, isWarning: isWarning);

  // Stores the generated standalone config (and its region) so it survives screen navigation
  // and is wiped with everything else when the app exits.
  void setGeneratedConfig(String? config, String regionId) {
    generatedConfig = config;
    generatedRegionId = regionId;
    notifyListeners();
  }

  // Drops the oldest lines in one chunk, down to 90% of the cap, so a busy log is not trimmed on every new
  // line. The marker at the top keeps one running count of everything dropped since the log was cleared,
  // and the newest line always stays.
  void _trimLog() {
    final start = _droppedLines > 0 ? 1 : 0;
    final target = _logCapChars - _logCapChars ~/ 10;
    var end = start;
    while (_logChars > target && end < log.length - 1) {
      _logChars -= log[end].message.length + 1;
      end++;
    }
    if (end == start) return;
    log.removeRange(start, end);
    _droppedLines += end - start;
    final marker = LogEntry(logTruncatedMessage(_droppedLines), isWarning: true);
    if (start == 1) {
      _logChars -= log.first.message.length + 1;
      log[0] = marker;
    } else {
      log.insert(0, marker);
    }
    _logChars += marker.message.length + 1;
  }

  void clearLog() {
    log.clear();
    _logChars = 0;
    _droppedLines = 0;
    _logRevision.value++;
    notifyListeners();
  }

  // ── Clipboard countdown timer ──────────────────────────────────────────────────
  void _ensureTicking() {
    _tickTimer ??= Timer.periodic(_tickInterval, (_) => _tick());
  }

  void _tick() {
    if (_clipboardDeadline == null) return;
    final remaining = _clipboardDeadline!.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) {
      clearClipboard();
      return;
    }
    if (remaining != clipboardSeconds) {
      clipboardSeconds = remaining;
      notifyListeners();
    }
  }

  // Re-evaluate the clipboard deadline after the app returns from the background.
  void resyncOnResume() {
    _tick();
  }

  // ── Clipboard ──────────────────────────────────────────────────────────────────
  // The 60-second auto-clear exists to get SECRETS off the clipboard - the generated config and
  // the credentials in it. Pass armAutoClear: false for anything that is not one (a watchdog log):
  // arming it there makes the conf screen count down over harmless text and then wipe whatever the
  // user meant to paste. Such a copy also stands down a countdown left over from an earlier
  // sensitive copy, because that secret is no longer on the clipboard - it has just been replaced.
  Future<void> copyToClipboard(String text, {bool armAutoClear = true}) async {
    await _clipboardWriter(text);
    if (armAutoClear) {
      _clipboardDeadline = DateTime.now().add(_clipboardTimeout);
      clipboardSeconds = _clipboardTimeout.inSeconds;
      _ensureTicking();
    } else {
      _clipboardDeadline = null;
      clipboardSeconds = 0;
    }
    notifyListeners();
  }

  // Clears the clipboard now and stops its countdown. Always logs, matching the old behaviour.
  Future<void> clearClipboard() async {
    final wasArmed = _clipboardDeadline != null;
    _clipboardDeadline = null;
    clipboardSeconds = 0;
    final confirmed = await _clipboardClearer();
    // Said as it was observed (ID-313): a clear the app could not read back is not called done.
    if (wasArmed) {
      logEntry(confirmed == false
          ? currentL10n.clipboardUnconfirmed
          : currentL10n.clipboardCleared);
    }
    notifyListeners();
  }

  /// How many wipes there have been. Something that keeps a credential for later compares it, and keeps nothing once a
  /// wipe has come between (ID-1181).
  int wipes = 0;

  // ── Wipe ─────────────────────────────────────────────────────────────────────────
  // Clears all volatile credentials + config + clipboard. Used by "Exit app" and
  // back-exit from the main menu.
  Future<void> wipeAll({String? reason}) async {
    wipes++;
    piaUsername = '';
    piaPassword = '';
    dns = kDefaultDns;
    routerIp = '';
    sshUsername = '';
    sshPassword = '';
    generatedConfig = null;
    generatedRegionId = '';
    watchdogEmail = null;
    routerConnected = false;
    clearStagedAssignments();
    declinedBinaryInstalls.clear();
    // The notices are about the router just forgotten.
    _forgetStick();
    routerLockedScripts = const [];
    // Ended, not only closed: an action still in flight must not log in again with the wiped password.
    unawaited(_routerSession?.end());
    await closeRouterSession();
    await clearClipboard();
    // A config handed to another app by SHARE: share_plus keeps its own copy (ID-312).
    await clearShareCache();
    // The log names devices, addresses and the mail server (ID-1181). Both callers are the user's own EXIT or CLEAR.
    clearLog();
    logEntry(reason == null
        ? currentL10n.wiped
        : currentL10n.wipedReason(reason));
    notifyListeners();
  }

  // ── Modal tracking ─────────────────────────────────────────────────────────────
  void enterModal() {
    modalDepth++;
    notifyListeners();
  }

  void exitModal() {
    if (modalDepth > 0) modalDepth--;
    notifyListeners();
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _stickTimer?.cancel();
    _logRevision.dispose();
    super.dispose();
  }
}

/// Inherited access point for the [SessionController]. `updateShouldNotify` compares the
/// controller identity only, so dependents are NOT rebuilt on every 1 Hz tick — repainting
/// subtrees (countdown, log, generated-config) should wrap a [ListenableBuilder] instead.
class SessionScope extends InheritedWidget {
  final SessionController controller;
  const SessionScope({super.key, required this.controller, required super.child});

  static SessionController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SessionScope>();
    assert(scope != null, 'No SessionScope found in the widget tree.');
    return scope!.controller;
  }

  @override
  bool updateShouldNotify(SessionScope oldWidget) => oldWidget.controller != controller;
}
