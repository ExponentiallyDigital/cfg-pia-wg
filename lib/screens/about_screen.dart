// screens/about_screen.dart - Build provenance, project links, and the GPL v3 licence.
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
// Exists so a bug report can identify exactly which binary the reporter is running: the commit,
// branch/tag, CI run, build type and install source are otherwise invisible once the APK ships.

import '../l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/app_button.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../build_info_service.dart';
import '../entitlement.dart';
import '../firmware.dart';
import '../license_text.dart';
import '../router_slot_service.dart';
import '../router_script_integrity.dart' show kScriptHealthCommand, parseScriptHealth;
import '../router_watchdog.dart';
import '../router_session.dart' show routerConnectMessage;
import '../session_controller.dart';
import 'report_screen.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/common_fields.dart' show RouterText;
import '../widgets/paywall.dart';
import '../widgets/ssh_creds_dialog.dart';
import '../widgets/error_presenter.dart';
import '../plain_error.dart';
import '../help_anchors.dart';
import '../widgets/help_button.dart';

const String _kRepoUrl = 'https://github.com/ExponentiallyDigital/cfg-pia-wg';
const String _kRepoBlobUrl = '$_kRepoUrl/blob/main';
const String _kPrivacyUrl = 'https://www.exponentiallydigital.com/cfg-pia-wg/privacy.html';

/// Label/URL pairs, rendered in this order.
List<(String, String)> get _kLinks => [
  (currentL10n.aboutReadme, kReadmeUrl),
  (currentL10n.aboutChangelog, '$_kRepoBlobUrl/CHANGELOG.md'),
  (currentL10n.aboutSecurity, '$_kRepoBlobUrl/SECURITY.md'),
  (currentL10n.aboutPrivacy, _kPrivacyUrl),
];

// Shown in place of every metadata value until the platform channel answers, so the layout does
// not jump once it does.
const String _kPending = '...';

void _showOpenSourceLicences(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (_) => const _LicensesDialog(),
  );
}

class AboutScreen extends StatefulWidget {
  /// Injected by tests so DEL CACHED PIA CERT can run without a router.
  final Future<SSHClient> Function(String ip, String user, String pass)? testClientFactory;
  const AboutScreen({super.key, this.testClientFactory});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  // Held in state rather than created inline in the FutureBuilder, which would re-invoke the
  // channel on every rebuild.
  late final Future<BuildInfo> _buildInfo;

  /// What the router has deployed, once we have looked. Three states, and they are different
  /// questions: not looked yet (offer to log in), looked and found a version, looked and found no
  /// script at all. The app updates from the store while the script only changes on a deploy, so
  /// "which script is actually out there" is a question this screen exists to answer.
  String? _scriptVersion;

  /// The router's own model and firmware, read on the same round trip and used only to fill in
  /// a bug report. Empty until a successful look.
  String _routerModel = '', _routerFirmware = '', _routerType = '';

  /// "Since yyyy-mm-dd: X successful & Y unsuccessful reconfigures", or null when the router has
  /// never recorded any - in which case the screen shows nothing rather than an empty row.
  String? _historyLine;
  bool _scriptChecked = false, _scriptLoading = false, _redeploying = false;

  /// Scripts on the router that are damaged or missing, by file name (ID-486). Each is drawn in red
  /// and offered UPDATE, whatever its version says: on 2026-10-29 a script cut short still carried
  /// the current version in its header, and this screen called it up to date.
  List<String> _damaged = const [];
  late final TapGestureRecognizer _scriptLoginRecogniser;
  late final TapGestureRecognizer _historyLoginRecogniser;

  // One recogniser per link, owned by this State so they can be disposed. A tappable TextSpan
  // (rather than an InkWell around the whole row) is what lets a long GitHub URL wrap mid-line
  // on a narrow phone while keeping the tap target on the URL itself.
  final List<TapGestureRecognizer> _recognisers = [];

  /// "Report a translation problem", when the app isn't in English (ID-444).
  late final TapGestureRecognizer _translationRecognizer = TapGestureRecognizer()
    ..onTap = () async => _launch(translationIssueUrl(await loadBuildInfo(), currentL10n.localeName));

  // Separate recogniser for the "Open source: licenses" link, so it shows the license page
  // instead of launching a GitHub URL.
  late final TapGestureRecognizer _licencesRecognizer;

  @override
  void initState() {
    super.initState();
    _buildInfo = loadBuildInfo();
    for (final (_, url) in _kLinks) {
      _recognisers.add(TapGestureRecognizer()..onTap = () => _launch(url));
    }
    // A dedicated recogniser for the licences link, which is not one of the _kLinks entries.
    _licencesRecognizer = TapGestureRecognizer()..onTap = () => _showOpenSourceLicences(context);
    _scriptLoginRecogniser = TapGestureRecognizer()..onTap = () => _loadScriptVersion(prompt: true);
    // Either link fetches both rows, because one round trip answers both questions.
    _historyLoginRecogniser = TapGestureRecognizer()..onTap = () => _loadScriptVersion(prompt: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Free when the session already has a connection: no prompt, no extra handshake, and the row
    // is filled in by the time the user looks at it. Never prompts on its own - ABOUT is reachable
    // without any intention of touching the router.
    if (_scriptChecked || _scriptLoading) return;
    if (SessionScope.of(context).canReuseRouterSession) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadScriptVersion();
      });
    }
  }

  /// Reads the deployed script's version. With [prompt], asks for credentials when the session has
  /// none - which is what the "login to router to retrieve" link does.
  Future<void> _loadScriptVersion({bool prompt = false}) async {
    final controller = SessionScope.of(context);
    final creds = await routerCredentials(context, controller,
        helpAnchor: kHelpAbout, prompt: prompt, testClientFactory: widget.testClientFactory);
    if (creds == null || !mounted) return;
    final (ip, user, pass) = creds;

    setState(() => _scriptLoading = true);
    String? version;
    String? history;
    String? error, errorDetail;
    var model = '', firmware = '', type = '';
    var damaged = const <String>[];
    try {
      final client =
          controller.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
      // Both ABOUT rows in one round trip - neither is worth a handshake of its own, and it means
      // tapping either row's login link fills in the other.
      final watchdog = RouterWatchdog(client, onLog: controller.onLog);
      final facts = await watchdog.aboutRouterFacts();
      version = facts.version;
      history = facts.history;
      model = facts.model;
      firmware = facts.firmware;
      type = facts.type;
      damaged = await _readDamaged(watchdog);
      await controller.rememberRouterIp(ip);
    } catch (e) {
      // Plain English on screen, the raw exception in the log (ID-108).
      final plain = routerConnectMessage(e, ip);
      errorDetail = plain == null ? null : e.toString();
      error = plain ?? plainError(e);
    }
    if (!mounted) return;
    setState(() {
      _scriptLoading = false;
      // Only a SUCCESSFUL look counts as having looked. A refused login must leave the link there
      // to try again, not replace it with "not deployed" - which would be a different answer to a
      // question we never got to ask.
      _scriptChecked = error == null;
      _scriptVersion = version;
      _historyLine = history;
      _routerModel = model;
      _routerFirmware = firmware;
      _routerType = type;
      _damaged = damaged;
    });
    if (error != null && mounted) {
      await AppErrors.system(context, controller, errorDetail == null ? currentL10n.aboutReadScriptFailed(error) : error,
          logDetail: errorDetail);
    }
  }

  /// The damaged or missing scripts, by name, each logged red in both logs (ID-486).
  static Future<List<String>> _readDamaged(RouterWatchdog watchdog) async {
    final health = parseScriptHealth(await watchdog.read(kScriptHealthCommand));
    for (final s in health.damaged) {
      watchdog.onLog?.call(s.problem!, isError: true);
      await watchdog.logRouterQuietly(s.problemIn(englishL10n)!);
    }
    return [for (final s in health.damaged) s.fileName];
  }

  /// The plain-text value of the `Watchdog script` row, which is also what COPY BUILD INFO writes.
  String get _scriptStatus {
    if (_scriptLoading) return 'reading...';
    if (!_scriptChecked) return kScriptLoginPrompt;
    final version = _scriptVersion ?? currentL10n.aboutNotDeployed;
    return _damaged.isEmpty ? version : currentL10n.aboutDamaged(version, _damaged.join(', '));
  }

  /// True when the router's script was stamped by a different app version than this one. The app
  /// updates from the store and the script only on a deploy, so the two drift apart silently.
  bool get _scriptStale =>
      _scriptChecked && _scriptVersion != null && appVersionLabel.isNotEmpty && _scriptVersion != appVersionLabel;

  /// True when the router's script is NEWER than this app - an older build installed from Play over a
  /// newer sideloaded one does this. Then it is the app that is behind, so its own version is the one
  /// drawn in red (ID-157).
  bool get _appOlderThanScript {
    if (!_scriptStale) return false;
    // The newest slot's build: slots can be on different builds, and any one newer than the app
    // means the app is behind.
    final app = buildNumberOf(appVersionLabel);
    final scripts = [for (final m in RegExp(r'build (\d+)').allMatches(_scriptVersion!)) int.parse(m.group(1)!)];
    return app != null && scripts.isNotEmpty && scripts.reduce((a, b) => a > b ? a : b) > app;
  }

  /// The Router firmware row's value, or empty until something has told us.
  String get _firmwareStatus =>
      _routerType.isEmpty && _routerFirmware.isEmpty ? '' : routerFirmwareStatus(type: _routerType, version: _routerFirmware);

  String _licence(BuildContext context) =>
      licenceStatus(purchasingAvailable: Entitlement.purchasingAvailable, unlocked: SessionScope.of(context).isUnlocked);

  // A change to the router, so it is paid: created or changed is paid, removed is free. It replaces only
  // the script files - the script reads its settings from NVRAM on every run, so no tunnel, schedule or
  // setting is touched - and reads the version straight back, so the row shows what is really there.
  Future<void> _redeployScripts() async {
    final controller = SessionScope.of(context);
    if (!controller.isUnlocked) {
      if (!await Paywall.show(context, controller, pitch: Pitch.redeploy) || !mounted) return;
    }
    setState(() => _redeploying = true);
    final ip = controller.routerIp.trim(), user = controller.sshUsername.trim(), pass = controller.sshPassword;
    String? error, errorDetail, version;
    var slots = <int>[];
    var damaged = _damaged;
    try {
      final client =
          controller.routerSession(() => widget.testClientFactory?.call(ip, user, pass) ?? openSshClient(ip, user, pass));
      final watchdog = RouterWatchdog(client, onLog: controller.onLog);
      // Its result goes to both logs, failure included (ID-483).
      slots = await watchdog.redeployScripts();
      version = (await watchdog.aboutRouterFacts()).version;
      damaged = await _readDamaged(watchdog);
    } catch (e) {
      // Plain English on screen, the raw exception in the log (ID-108).
      final plain = routerConnectMessage(e, ip);
      errorDetail = plain == null ? null : e.toString();
      error = plain ?? plainError(e);
    }
    await _reportRedeploy(controller, slots: slots, damaged: damaged, version: version, error: error, errorDetail: errorDetail);
  }

  /// [_redeployScripts]'s result: on screen and in the app log, or the app log alone if the screen has gone.
  Future<void> _reportRedeploy(SessionController controller,
      {required List<int> slots,
      required List<String> damaged,
      String? version,
      String? error,
      String? errorDetail}) async {
    final message = slots.isEmpty
        ? currentL10n.aboutNothingToUpdate
        : currentL10n.aboutUpdated(slots.map((s) => 'wgc$s').join(', '));
    if (error == null && damaged.isEmpty) controller.clearRouterScriptProblems();
    if (!mounted) {
      // The screen is held while this runs, so this is the app closing under it. The result still
      // reaches the app log, red if it failed: on 2026-10-29 a failure here went nowhere (ID-483).
      if (error == null) {
        controller.logEntry(message, isSuccess: slots.isNotEmpty);
      } else {
        controller.logEntry(currentL10n.aboutUpdateFailed(errorDetail ?? error), isError: true);
      }
      return;
    }
    setState(() {
      _redeploying = false;
      if (error == null) {
        _scriptVersion = version;
        _damaged = damaged;
      }
    });
    if (error != null) {
      await AppErrors.system(context, controller, errorDetail == null ? currentL10n.aboutUpdateFailed(error) : error,
          logDetail: errorDetail);
      return;
    }
    controller.logEntry(message, isSuccess: slots.isNotEmpty);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    for (final recogniser in _recognisers) {
      recogniser.dispose();
    }
    _scriptLoginRecogniser.dispose();
    _historyLoginRecogniser.dispose();
    _translationRecognizer.dispose();
    super.dispose();
  }

  // armAutoClear: false - build info is not a secret, so the 60s auto-clear meant for credentials
  // must not be armed for it. Going through the controller rather than Clipboard directly also
  // stands down a countdown left by an earlier config copy, which would otherwise wipe the build
  // info the user has just copied.
  Future<void> _copyBuildInfo(BuildContext context, BuildInfo? info) async {
    await SessionScope.of(context).copyToClipboard(
        _BuildInfoBlock.asPlainText(info, scriptStatus: _scriptStatus, firmware: _firmwareStatus, licence: _licence(context)),
        armAutoClear: false);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(currentL10n.aboutCopied)));
    }
  }

  /// ID-1159: asks for the router login, then shows what would go into a GitHub issue. A login that is dismissed still
  /// opens the screen, with the build details alone.
  Future<void> _reportProblem(BuildInfo? info) async {
    final licence = _licence(context);
    final controller = SessionScope.of(context);
    final creds = await routerCredentials(context, controller, helpAnchor: kHelpAbout, testClientFactory: widget.testClientFactory);
    if (!mounted) return;
    final url = bugReportUrl(info,
        scriptStatus: _scriptStatus, model: _routerModel, firmware: _routerFirmware, firmwareType: _routerType, licence: licence, paste: true);
    // The maintainer reads the report, so its build rows are in English whatever the app shows.
    final shown = currentL10n;
    currentL10n = englishL10n;
    final details = '${_BuildInfoBlock.asPlainText(info, scriptStatus: _scriptStatus, firmware: _firmwareStatus, licence: licence)}\n'
        'Router model: ${_routerModel.isEmpty ? 'unknown' : _routerModel}';
    currentL10n = shown;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      settings: RouteSettings(name: AppDestination.about.routeName),
      builder: (_) => ReportScreen(controller: controller, details: details, issueUrl: url, credentials: creds, testClientFactory: widget.testClientFactory),
    ));
  }

  // The cached PIA CA lives on the router, so this needs the SSH details the router screens
  // collect. They are session state, not stored, so the button says so rather than failing.
  /// Same pattern as the header bar's author/repo links: guard, launch, silently no-op.
  Future<void> _launch(String urlStr) async {
    final url = Uri.parse(urlStr);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.platformDefault);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Held while the scripts are written (ID-483): leaving part-way used to drop the result, and a
    // failure with it.
    return PopScope(
      canPop: !_redeploying,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(currentL10n.aboutWait)));
      },
      child: _body(context),
    );
  }

  Widget _history() => Text.rich(
        key: const Key('about_watchdog_history'),
        _historyLine != null
            ? TextSpan(text: _historyLine, style: _valueStyle)
            : TextSpan(
                children: [
                  TextSpan(text: currentL10n.aboutHistory, style: _labelStyle),
                  TextSpan(text: kScriptLoginPrompt, style: _linkStyle, recognizer: _historyLoginRecogniser),
                ],
              ),
      );

  Widget _updateButton() => AppButton(
        keyValue: 'about_redeploy_scripts',
        label: currentL10n.aboutUpdateScript,
        icon: Icons.system_update_alt,
        fontSize: 12,
        colour: kWarn,
        busy: _redeploying,
        onPressed: _redeploying ? null : _redeployScripts,
      );

  Widget _body(BuildContext context) {
    return AppScaffold(
      // One selection region for the whole screen, so a drag - or the long-press "Select all" -
      // spans the build info, the links and the licence text, and copies to the system clipboard.
      // Children below are plain Text on purpose: a SelectableText nested in a SelectionArea keeps
      // its own private selection and the region skips over it.
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Named after the menu item that opened it, in that item's colour (ID-112).
            destinationHeading(AppDestination.about, key: const Key('about_heading')),
            const SizedBox(height: 16),
            FutureBuilder<BuildInfo>(
              future: _buildInfo,
              builder: (context, snap) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _BuildInfoBlock(
                    info: snap.data,
                    scriptStatus: _scriptStatus,
                    scriptStale: _scriptStale,
                    scriptDamaged: _damaged.isNotEmpty,
                    appOlder: _appOlderThanScript,
                    firmware: _firmwareStatus,
                    licence: _licence(context),
                    scriptLoginRecogniser: _scriptChecked || _scriptLoading ? null : _scriptLoginRecogniser,
                  ),
                  // The watchdog's own history, set apart from the build info because it describes
                  // the ROUTER rather than this app. Absent entirely when the router has no
                  // counters, so an untouched router shows no empty gap where it would have been.
                  if (_historyLine != null || !_scriptChecked) ...[
                    const SizedBox(height: 16),
                    _history(),
                  ],
                  // ID-085: the way to fix the amber `Watchdog script` row above, in the amber that
                  // row uses, sitting with the other two actions rather than wedged into the build
                  // information. Centred on its own line above them, per Andrew's mock-up. Only
                  // once the router has been read and its script turns out to be another version.
                  if (_scriptStale || _damaged.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Center(child: _updateButton()),
                  ],
                  // ID-051: clear of the watchdog history line above, and centred under it.
                  const SizedBox(height: 20),
                  // Wrap, not Row: the two labels together overflow a narrow phone, so they sit
                  // side by side when there is room and fall to a second line when there is not.
                  // Full width, or a Wrap shrinks to its buttons and has nothing to centre them in.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // A copy path that does not depend on the Android selection toolbar, which is
                        // awkward to reach for a selection this close to the top of the screen.
                        AppButton(
                          keyValue: 'about_copy_build_info',
                          label: currentL10n.aboutCopyBuild,
                          icon: Icons.copy,
                          fontSize: 12,
                          onPressed: () => _copyBuildInfo(context, snap.data),
                        ),
                        AppButton(
                          keyValue: 'about_create_issue',
                          label: currentL10n.aboutCreateIssue,
                          icon: Icons.bug_report_outlined,
                          fontSize: 12,
                          onPressed: () => _reportProblem(snap.data),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // url links display
            const SizedBox(height: 40),
            const _SectionRule(),
            const SizedBox(height: 40),
            // The label IS the link, and the URL is not shown. A raw GitHub blob URL is 70-odd
            // characters of noise that wraps across two lines on a phone and tells the reader
            // nothing they wanted to know; the destination is already named by the label.
            // One line, pipe-separated, wrapping when it has to. Wrap rather than Text.rich with
            // inline separators: a wrapped RichText puts its second line straight under the first,
            // and two rows of tap targets 12px apart is a mis-tap waiting to happen. runSpacing is
            // what buys the gap.
            Wrap(
              // Centred (ID-089): the row is a set of destinations, not a paragraph, and left-
              // aligned it read as the start of a sentence that never arrived.
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 14,
              children: [
                for (var i = 0; i < _kLinks.length; i++) ...[
                  Text.rich(
                    key: Key('about_link_$i'),
                    TextSpan(text: _kLinks[i].$1, style: _navLinkStyle, recognizer: _recognisers[i]),
                  ),
                  const Text('|', style: TextStyle(color: kMuted, fontSize: 12)),
                ],
                // Last in the same line rather than alone underneath it. It goes to the same kind
                // of place as the four before it, so it reads as one set of destinations.
                Text.rich(
                  key: const Key('about_licenses_link'),
                  TextSpan(text: currentL10n.aboutLicences, style: _navLinkStyle, recognizer: _licencesRecognizer),
                ),
                if (currentL10n.localeName != 'en') ...[
                  const Text('|', style: TextStyle(color: kMuted, fontSize: 12)),
                  Text.rich(
                    key: const Key('about_translation_link'),
                    TextSpan(text: currentL10n.aboutTranslation, style: _navLinkStyle, recognizer: _translationRecognizer),
                  ),
                ],
              ],
            ),
            // "GNU GPL license" display:
            const SizedBox(height: 40),
            const _SectionRule(),
            const SizedBox(height: 40),
            const RouterText(Text(
              kLicenseText,
              style: TextStyle(color: Colors.white70, fontSize: 10, height: 1.4),
            )),
          ],
        ),
      ),
    );
  }
}

/// A quarter-width grey hairline, centred. The screen is three unrelated things stacked - build
/// information, links, and several hundred lines of licence - and without a break between them they
/// read as one long wall. A full-width rule would carry more weight than the division deserves.
class _SectionRule extends StatelessWidget {
  const _SectionRule();

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
        widthFactor: 0.25,
        child: Container(height: 1, color: kBorder),
      );
}

const TextStyle _labelStyle = TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600);

/// Every tappable line on this screen. One style, so they read as a set.
/// The link row at the foot of the screen (ID-110). No underline: the row is five labels on their
/// own, teal against grey, and nothing else there is tappable - the underline only added noise.
/// The prompts INSIDE a sentence keep theirs, below, because there the underline is what separates
/// the link from the words around it.
const TextStyle _navLinkStyle = TextStyle(color: kHighlight, fontSize: 12);

const TextStyle _linkStyle = TextStyle(
  color: kHighlight,
  fontSize: 12,
  decoration: TextDecoration.underline,
  decorationColor: kHighlight,
);
const TextStyle _valueStyle = TextStyle(color: kText, fontSize: 12);

/// The metadata block. [info] is null while the channel call is in flight.
///
/// Rendered as ONE Text.rich rather than a widget per row. SelectionArea joins the text of separate
/// widgets with no separator, so a row-per-widget layout copied as one run-on line; keeping the
/// newlines inside a single Text is what carries them to the clipboard.
/// What the `Watchdog script` row offers when the app has no router session to answer with.
String get kScriptLoginPrompt => currentL10n.aboutScriptPrompt;

/// The build number in a version label such as "v0.8.88 build 458", or null when there is none.
int? buildNumberOf(String label) => int.tryParse(RegExp(r'build (\d+)').firstMatch(label)?.group(1) ?? '');

class _BuildInfoBlock extends StatelessWidget {
  final BuildInfo? info;

  /// The deployed watchdog script's version, or [kScriptLoginPrompt], or 'not deployed'.
  final String scriptStatus;

  /// Non-null only when [scriptStatus] is the login prompt, which is the one value here that is a
  /// link rather than a fact.
  final TapGestureRecognizer? scriptLoginRecogniser;

  /// True when the deployed script is from another app version, which draws its value in amber.
  final bool scriptStale;

  /// True when a script on the router is damaged or missing, which draws the value in red (ID-486).
  final bool scriptDamaged;

  /// True when that script is newer than this app, which draws the app's own version in red.
  final bool appOlder;

  /// The Router firmware row: type and version, or empty until the router has been read.
  final String firmware;

  /// The License status row: licensed, unlicenced or homegrown.
  final String licence;

  const _BuildInfoBlock({
    required this.info,
    this.appOlder = false,
    this.scriptStatus = '',
    this.scriptLoginRecogniser,
    this.scriptStale = false,
    this.scriptDamaged = false,
    this.firmware = '',
    this.licence = '',
  });

  /// `label: value` pairs in display order. [i] is null while the channel call is in flight.
  ///
  /// The router's script version comes FIRST. It is the one line here that can disagree with the
  /// rest: everything else describes the app the user is holding, while this describes what is
  /// actually running on their router, which only changes when a watchdog is deployed.
  static List<(String, String)> rows(BuildInfo? i, {String scriptStatus = '', String firmware = '', String licence = ''}) {
    String v(String Function(BuildInfo) field) => i == null ? _kPending : _shownValue(field(i));
    return [
      if (scriptStatus.isNotEmpty) (currentL10n.aboutRowScript, scriptStatus),
      if (firmware.isNotEmpty) (currentL10n.aboutRowFirmware, firmware),
      if (licence.isNotEmpty) (currentL10n.aboutRowLicence, _shownLicence(licence)),
      (currentL10n.aboutRowBuiltBy, currentL10n.aboutBuiltAt(v((b) => b.installer), v((b) => b.buildTimestamp))),
      (currentL10n.aboutRowBuildType, v((b) => b.buildType)),
      (currentL10n.aboutRowCommit, v((b) => b.commitHash)),
      (currentL10n.aboutRowBranch, v((b) => b.gitBranch)),
      (currentL10n.aboutRowRunner, v((b) => b.runnerId)),
      // ID-395: the last four in each platform's own terms. osVersion is the phone's OS, which the
      // Android row called "Target Android version" until 2026-10-19; the target is a build setting.
      if (defaultTargetPlatform == TargetPlatform.iOS) ...[
        (currentL10n.aboutRowCpu, v((b) => b.cpuAbi)),
        (currentL10n.aboutRowIos, v((b) => b.osVersion)),
        (currentL10n.aboutRowIosSdk, v((b) => b.compileSdk)),
        (currentL10n.aboutRowXcode, v((b) => b.xcodeVersion)),
      ] else ...[
        (currentL10n.aboutRowAbi, v((b) => b.cpuAbi)),
        (currentL10n.aboutRowAndroid, v((b) => b.osVersion)),
        (currentL10n.aboutRowCompileSdk, v((b) => b.compileSdk)),
        (currentL10n.aboutRowKotlin, v((b) => b.kotlinVersion)),
      ],
    ];
  }

  static String _shownValue(String value) => value == kUnknownBuildValue ? currentL10n.aboutUnknownValue : value;

  /// [licenceStatus]'s word in the app's language. The word itself stays, so the bug report can be written in English.
  static String _shownLicence(String status) => switch (status) {
        'licensed' => currentL10n.aboutLicensed,
        'unlicenced' => currentL10n.aboutUnlicenced,
        'homegrown' => currentL10n.aboutHomegrown,
        _ => status,
      };

  static String headline(BuildInfo? i) {
    String v(String Function(BuildInfo) field) => i == null ? _kPending : field(i);
    return 'cfg-pia-wg: v${v((b) => b.versionName)} build ${v((b) => b.buildNumber)}';
  }

  /// Exactly what selecting this block yields, and what the COPY button writes to the clipboard.
  static String asPlainText(BuildInfo? i, {String scriptStatus = '', String firmware = '', String licence = ''}) {
    final lines = rows(i, scriptStatus: scriptStatus, firmware: firmware, licence: licence).map((r) => '${r.$1}: ${r.$2}');
    return '${headline(i)}\n${lines.join('\n')}';
  }

  @override
  Widget build(BuildContext context) {
    final data = rows(info, scriptStatus: scriptStatus, firmware: firmware, licence: licence);
    return Text.rich(
      TextSpan(children: [
        // Same size and weight as the rows below it, and no blank line: it is the first line of
        // the table, not a heading over it. Set apart, it read as a title for a block it belongs to.
        if (appOlder) ...[
          const TextSpan(text: 'cfg-pia-wg: ', style: _labelStyle),
          TextSpan(
              text: headline(info).substring('cfg-pia-wg: '.length),
              style: _labelStyle.copyWith(color: kError)),
        ] else
          TextSpan(text: headline(info), style: _labelStyle),
        const TextSpan(text: '\n'),
        for (var n = 0; n < data.length; n++) ...[
          TextSpan(text: '${data[n].$1}: ', style: _labelStyle),
          // The login prompt is the only value here that is tappable. Same weight and size as
          // every other value, so the block still reads as one table rather than a call to action.
          if (n == 0 && scriptLoginRecogniser != null)
            TextSpan(text: data[n].$2, style: _linkStyle, recognizer: scriptLoginRecogniser)
          else if (n == 0 && scriptDamaged)
            // Red: a script that can't run is a protection that has stopped, not just an old one.
            TextSpan(text: data[n].$2, style: _valueStyle.copyWith(color: kError))
          else if (n == 0 && scriptStale)
            // Amber, the app's out-of-date colour, with the redeploy offer directly under the block.
            TextSpan(text: data[n].$2, style: _valueStyle.copyWith(color: kWarn))
          else
            TextSpan(text: data[n].$2, style: _valueStyle),
          if (n < data.length - 1) const TextSpan(text: '\n'),
        ],
      ]),
      // Stands in for the old per-row 4px padding, now that the rows share one paragraph.
      style: const TextStyle(height: 1.45),
    );
  }
}

/// The Router firmware value, in the About block and in the issue: type and version once the router
/// has been read, the type alone when only this session knows it, and a plain "not detected" otherwise.
String routerFirmwareStatus({String type = '', String version = ''}) {
  final detected = firmwareDetected ? firmwareLabel(routerFirmware) : '';
  final t = type.isNotEmpty ? type : detected;
  if (t.isEmpty && version.isEmpty) return currentL10n.aboutNoFirmware;
  // The word for ASUS's own firmware is shown in the app's language; the bug report asks for it in English.
  final shown = t == firmwareLabel(RouterFirmware.stock) ? currentL10n.aboutStockFirmware : t;
  return [shown, version].where((part) => part.isNotEmpty).join(' ');
}

/// "homegrown" for a copy built without a store key - it cannot sell anything, so it unlocks
/// everything - and otherwise whether this installation holds the unlock.
String licenceStatus({required bool purchasingAvailable, required bool unlocked}) =>
    switch ((purchasingAvailable, unlocked)) {
      (false, _) => 'homegrown',
      (_, true) => 'licensed',
      _ => 'unlicenced',
    };

/// A prefilled "new bug report" URL for the running build.
///
/// Mirrors the section headings of `.github/ISSUE_TEMPLATE/bug_report.md`: GitHub applies a
/// template OR a `body` parameter, never both, so passing the build info means reproducing the
/// headings here. test/screens/about_screen_test.dart fails if the two drift apart.
///
/// The template's own Environment bullets are not reproduced - they still ask for an addon and a
/// game version - so that section carries the build info plus the router fields instead.
/// A new issue on GitHub for a bad translation, naming the [language] and the build. In English, as the bug report is.
String translationIssueUrl(BuildInfo? info, String language) {
  final build = info == null ? 'unknown' : 'v${info.versionName} build ${info.buildNumber}';
  return Uri.parse('$_kRepoUrl/issues/new').replace(queryParameters: {
    'title': '[TRANSLATION] ($language) ',
    'body': 'Language: $language\nApp: $build\n\nScreen:\nWhat it says:\nWhat it should say:\n',
  }).toString();
}

String bugReportUrl(
  BuildInfo? info, {
  String scriptStatus = '',
  String model = '',
  String firmware = '',
  String firmwareType = '',
  String licence = '',
  bool paste = false,
}) {
  // UNKNOWN, not the screen's "login to router to retrieve" - that is an instruction to the
  // user standing in front of the app, and it tells whoever reads the issue nothing at all.
  final script = scriptStatus.isEmpty || scriptStatus == kScriptLoginPrompt ? 'UNKNOWN' : scriptStatus;
  // The maintainer reads the report, so its rows are built in English whatever the app shows.
  final shown = currentL10n;
  currentL10n = englishL10n;
  // This was once a local called `firmware`, and it SHADOWED the parameter of the same name: the version
  // read from the router never reached the report, and both firmware lines said only "stock".
  final firmwareLine = routerFirmwareStatus(type: firmwareType, version: firmware);
  final details = _BuildInfoBlock.asPlainText(info, scriptStatus: script, licence: licence);
  currentL10n = shown;
  final body = '''
**Describe the bug**
A clear and concise description of what the bug is.

**To Reproduce**
Steps to reproduce the behavior:

1. Go to '...'
2. Click on '....'
3. Scroll down to '....'
4. See error

**Expected behavior**
A clear and concise description of what you expected to happen.

**Screenshots**
If applicable, add screenshots to help explain your problem.

**Environment (please complete the following information):**

```text
${paste ? 'Paste the report here.' : '$details\nRouter firmware: $firmwareLine'}
```

- Router model: ${model.isEmpty ? '[e.g. RT-AX86U]' : model}

**Additional context**
Add any other context about the problem here.
''';
  return Uri.parse('$_kRepoUrl/issues/new')
      .replace(queryParameters: {'title': '[BUG] ...insert a short title...', 'body': body}).toString();
}

/// Licence notices grouped by package, sorted by package name. Each notice is one entry's
/// paragraphs, kept intact so [LicenseParagraph.indent] survives to the renderer.
///
/// LicenseRegistry yields one entry per licence TEXT, each naming every package that text covers.
/// Rendering entries directly therefore repeats a package once per distinct notice -
/// `accessibility` appeared 16 times, once per Chromium copyright year. Grouping the other way
/// round lists each package once, which is what Flutter's own licence page does.
///
/// Identical notices within a package collapse to one; ones differing only by year do not, since
/// they are genuinely different notices.
List<(String, List<List<LicenseParagraph>>)> groupLicensesByPackage(List<LicenseEntry> entries) {
  final byPackage = <String, List<List<LicenseParagraph>>>{};
  final seen = <String, Set<String>>{};
  for (final entry in entries) {
    // paragraphs is documented as expensive, so resolve it once per entry, not once per package.
    final paragraphs = entry.paragraphs.toList();
    final key = paragraphs.map((p) => '${p.indent}:${p.text}').join('\n');
    for (final package in entry.packages) {
      final notices = byPackage.putIfAbsent(package, () => <List<LicenseParagraph>>[]);
      if (seen.putIfAbsent(package, () => <String>{}).add(key)) notices.add(paragraphs);
    }
  }
  final packages = byPackage.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [for (final p in packages) (p, byPackage[p]!)];
}

// ── Open-source license dialog ─────────────────────────────────────────────────
// Replaces Flutter's built-in showLicensePage so the page inherits the app's
// dark palette, has a teal back arrow, no app-name title, and no
// "Powered by Flutter" footer.

class _LicensesDialog extends StatefulWidget {
  const _LicensesDialog();

  @override
  State<_LicensesDialog> createState() => _LicensesDialogState();
}

class _LicensesDialogState extends State<_LicensesDialog> {
  late final Future<List<LicenseEntry>> _licenses;

  @override
  void initState() {
    super.initState();
    _licenses = LicenseRegistry.licenses.toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        title: const SizedBox.shrink(),
        iconTheme: const IconThemeData(color: kHighlight, size: 24),
      ),
      // HELP at the foot, full width as the screens' is (ID-739); the back arrow is the way out.
      bottomNavigationBar: const SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: HelpButton(keyValue: 'licences_help', anchor: kHelpAbout, fullWidth: true),
        ),
      ),
      body: FutureBuilder<List<LicenseEntry>>(
        future: _licenses,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2, color: kHighlight),
              ),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                currentL10n.aboutLicenceFailed,
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
            );
          }

          // Its own selection region: the About screen's does not extend into this dialog.
          // The licences are in English whatever the app is in, so they read from the left (ID-1050).
          return RouterText(SelectionArea(child: _licenceList(groupLicensesByPackage(snapshot.data!))));
        },
      ),
    );
  }

  static Widget _licenceList(List<(String, List<List<LicenseParagraph>>)> grouped) => ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          for (final (package, notices) in grouped) ...[
            Text(
              package,
              style: const TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600),
            ),
            for (var n = 0; n < notices.length; n++) ...[
              if (n > 0) const SizedBox(height: 12),
              // Paragraph by paragraph, honouring indent and the centred-header marker, the
              // way the framework's own licence page does. Text is never altered: hard line
              // breaks inside a paragraph are already lost upstream, where
              // LicenseEntryWithLineBreaks joins a paragraph's lines with spaces.
              for (final paragraph in notices[n]) _LicenceParagraph(paragraph),
            ],
            const Divider(color: kBorder, height: 24),
          ],
        ],
      );
}

/// One licence paragraph, indented or centred per [LicenseParagraph.indent].
class _LicenceParagraph extends StatelessWidget {
  final LicenseParagraph paragraph;
  const _LicenceParagraph(this.paragraph);

  @override
  Widget build(BuildContext context) {
    final centered = paragraph.indent == LicenseParagraph.centeredIndent;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 8, start: centered ? 0 : 16.0 * paragraph.indent),
      child: Text(
        paragraph.text,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          color: kMuted,
          fontSize: 10,
          height: 1.4,
          fontWeight: centered ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}
