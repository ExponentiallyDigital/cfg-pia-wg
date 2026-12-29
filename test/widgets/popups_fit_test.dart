// Every pop-up whose text was measured in the audit of 2026-12-29 can be read to its last line on a small phone, in every
// language, at the phone's normal text size and at 1.3 times it (ID-1304). 16 of these 38 were cut off at normal size.
//
// The error boxes and the notices are the app's own. The rest are private to their screens, so they are drawn here with the
// same shared AppAlert, text and buttons; test/unit/app_alert_used_test.dart is what keeps the screens on AppAlert.
// DISABLE's and DELETE's, opened from the real screen, are in confirm_popups_fit_test.dart.
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_language.dart' show languageLocale;
import 'package:cfg_pia_wg/app_shell.dart' show buildAppTheme;
import 'package:cfg_pia_wg/device_assignment.dart' show joinNames;
import 'package:cfg_pia_wg/help_anchors.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/screens/network_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/tunnel_status.dart' show kSpeedService;
import 'package:cfg_pia_wg/widgets/app_alert.dart';
import 'package:cfg_pia_wg/widgets/app_button.dart';
import 'package:cfg_pia_wg/widgets/applying_panel.dart';
import 'package:cfg_pia_wg/widgets/error_presenter.dart';
import 'package:cfg_pia_wg/widgets/firmware_notice.dart';
import 'package:cfg_pia_wg/widgets/help_button.dart';
import 'package:cfg_pia_wg/widgets/slot_modal.dart' show kStaleConfigHint;
import 'package:cfg_pia_wg/widgets/slot_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../screen_checks.dart';
import '../stand_in_font.dart';

typedef _Popup = void Function(BuildContext context, SessionController c);

const _slot = 'wgc5:pia-aus_melbourne';
const _names = ['Living Room TV', 'LAPTOP', 'TABLET', 'Games Console', 'Study PC'];

void _show(BuildContext context, Widget popup) => showDialog<void>(context: context, builder: (_) => popup);

_Popup _plain(String title, String body, List<String> buttons, {double size = 13, double titleSize = 15}) => (context, _) => _show(
      context,
      AppAlert(
        title: title.isEmpty ? null : SlotText(title, style: TextStyle(color: kText, fontSize: titleSize)),
        content: Text(body, style: TextStyle(color: kText, fontSize: size)),
        actions: dialogActions(kHelpNotes, [for (final b in buttons) AppButton(label: b, onPressed: () {})]),
      ),
    );

_Popup _error(String message, {String? detail}) => (context, c) => AppErrors.system(context, c, message, detail: detail);

Map<String, _Popup> _dnsNetworkSettings(AppLocalizations l) => {
      'DNS: use your ISP':
          _plain(l.dnsUseIspTitle, '${l.dnsUseIspBody}\n\n${l.dnsTunnelReleased}\n\n${l.dnsStockIspTunnel}', [l.buttonCancel, l.dnsUseIspButton]),
      'DNS: restore': _plain(l.dnsRestoreTitle, l.dnsRestoreBody('2026-12-29 10:15'), [l.buttonCancel, l.dnsRestoreButton]),
      'DNS: discard': _plain(l.dnsDiscardTitle, l.dnsDiscardBody, [l.buttonCancel, l.dnsDiscardButton]),
      'DNS: undone': _plain(l.dnsRevertedTitle, l.dnsRevertedBody, [l.buttonOk]),
      'DNS: not all kept': _plain(l.dnsNotAllTitle, l.dnsNotAllBody(l.dnsNotKept(1, 2, _slot)), [l.buttonOk]),
      'NETWORK: speed, tunnel':
          _plain(l.netConfirmTitle(_slot), speedConfirmation(kSpeedService), [l.buttonCancel, l.buttonTest], size: 12, titleSize: 14),
      'NETWORK: speed, internet':
          _plain(l.netConfirmTitleWan, speedConfirmationWan(kSpeedService), [l.buttonCancel, l.buttonTest], size: 12, titleSize: 14),
      'SETTINGS: reboot': _plain(l.setRebootTitle, l.setRebootBody, [l.buttonCancel, l.setReboot], size: 12, titleSize: 14),
      'SETTINGS: uninstall report': _plain(
          l.setRemovedTitle, [for (var i = 0; i < 8; i++) l.setDeleteCertBody, l.setRestartRouter].join('\n'), [l.buttonOk], size: 12),
      'SETTINGS: really uninstall': _plain(
          '', '${l.setAreYouSureGap}${l.setPleaseConsider}${l.setLeaveReview}${l.setReviewWhy(l.setPlayStoreName)}', [l.buttonCancel, l.devRemove]),
      'SETTINGS: delete certificate':
          _plain(l.setDeleteCertTitle, l.setDeleteCertBody, [l.buttonCancel, l.buttonDelete], size: 12),
      'SETTINGS: forget address':
          _plain(l.setForgetTitle, l.setForgetBody('my-router.asuscomm.com:2222'), [l.buttonCancel, l.setForget], size: 12),
      'SETTINGS: remove widget keys': _plain(l.setRemoveKeysTitle, l.setRemoveKeysBody, [l.buttonCancel, l.devRemove], size: 12),
      'SETTINGS: rebooting': _plain(l.setRebooting, '50%\n\n${l.setRebootingNote}', const [], size: 12),
    };

Map<String, _Popup> _watchdogManageDevices(AppLocalizations l) {
  const pia = 'PIA login service: HTTP 503';
  return {
    'WATCHDOG: PIA down, empty slot':
        _plain(l.wdPiaDownTitle, l.wdPiaDownBody(pia, l.wdDownNextEmpty(5)), [l.buttonCancel, l.buttonDeployAnyway]),
    'WATCHDOG: PIA down': _plain(l.wdPiaDownTitle, l.wdPiaDownBody(pia, l.wdDownNextFull), [l.buttonCancel, l.buttonDeployAnyway]),
    'WATCHDOG: new region': _plain(l.overwriteTitle(_slot), l.overwriteRebuild('aus_melbourne'), [l.buttonCancel, l.buttonContinue]),
    'WATCHDOG: overwrite': _plain(l.overwriteTitle(_slot), l.overwriteReset, [l.buttonCancel, l.buttonContinue]),
    'WATCHDOG: DNS changed': _plain(l.saveRestartTitle(_slot), l.wdDnsChangedBody(5), [l.buttonCancel, l.buttonSave]),
    'WATCHDOG: clear log': _plain(l.clearWatchdogLogTitle(_slot), l.clearWatchdogLogBody(5), [l.buttonCancel, l.buttonClear]),
    'EXIT': _plain(l.exitTitle, l.exitBody, [l.buttonCancel, l.buttonClear]),
    'EXIT on iPhone': _plain(l.clearTitle, l.clearBody, [l.buttonCancel, l.buttonClear]),
    'applying': (context, _) => _show(context, const ApplyingPanel()),
    'DEVICES: back online': _plain(l.devNotDeleted, l.devBackOnline(5, joinNames(_names)), [l.buttonOk], size: 12, titleSize: 16),
    'MANAGE: VPN limit': _plain(l.vpnLimitTitle, l.vpnLimitBody(2, 2, 5), [l.buttonOk]),
    'MANAGE: created': _plain(l.slotCreatedTitle, l.slotCreatedStopped(5), [l.buttonOk]),
  };
}

Map<String, _Popup> _errorsAndNotices(AppLocalizations l) => {
      'firmware not supported': (context, c) => showUnsupportedFirmwareNotice(context, c),
      'missing programs': (context, c) => showMissingBinariesNotice(context, c, ['/jffs/cfg-pia-wg/jq', '/jffs/cfg-pia-wg/mailsend-go']),
      'error: DEVICES order': _error(l.precedence(5, joinNames(_names))),
      'error: SSH key changed': _error(l.hostKeyChanged('my-router.asuscomm.com:2222', 'SHA256:${'a' * 43}', 'SHA256:${'b' * 43}')),
      'error: commands stuck': _error(l.wedged('restart_vpnrouting0', l.wedgedPowerCycle)),
      'error: LAN unknown': _error(l.noSubnet),
      'error: VPN still up': _error(l.stillUp(5), detail: l.stillUpDetail),
      'error: ENABLE failed': (context, c) =>
          AppErrors.systemWithAction(context, c, l.restartedNoAnswer(_slot), detail: kStaleConfigHint, actionLabel: l.buttonRecreate),
      'error: DISABLE stopped': _error(l.stoppedOffTailNames(l.stoppedOffThem('DISABLE', '0/5', _slot), joinNames(_names))),
      'error: no boot folder': _error(l.bootDirMissing),
      'warning: PIA server list': (context, c) => AppErrors.warning(context, c, l.serverListFallback('2026-10-01')),
      'error: blank watchdog form': (context, c) => AppErrors.inputs(context, c, [
            l.wdChooseRegion,
            l.standaloneUsernameRequired,
            l.standalonePasswordRequired,
            l.vEmailRequired(l.emailFrom),
            l.vEmailRequired(l.emailTo),
            l.vSmtpServerRequired,
            l.vSmtpUserRequired,
            l.vSmtpPassRequired,
          ]),
    };

/// What is wrong with the pop-up on the screen: text cut off, an end that can't be scrolled to, a button off the screen.
Future<List<String>> _faults(WidgetTester tester, Size size) async {
  final dialog = find.byType(AlertDialog);
  if (dialog.evaluate().length != 1) return ['not shown'];
  final faults = <String>[];
  final thrown = tester.takeException();
  if (thrown != null) faults.add('$thrown'.split('\n').first);
  faults.addAll(textFaults('').where((f) => !f.startsWith('missing')));
  final body = find.descendant(of: dialog, matching: find.byType(SingleChildScrollView));
  if (body.evaluate().length != 1) return [...faults, 'the text does not scroll'];
  await tester.drag(body, const Offset(0, -5000), warnIfMissed: false);
  await tester.pump(const Duration(seconds: 1));
  final position = tester.state<ScrollableState>(find.descendant(of: dialog, matching: find.byType(Scrollable))).position;
  // Two lines or more at a time, or scrolling it is no use.
  if (position.maxScrollExtent > 1 && position.viewportDimension < 40) faults.add('only ${position.viewportDimension.toInt()} of the text shows at a time');
  if (position.maxScrollExtent - position.pixels > 1) faults.add('the end is out of reach: ${position.pixels} of ${position.maxScrollExtent}');
  for (final b in find.descendant(of: dialog, matching: find.byType(OutlinedButton)).evaluate()) {
    final r = tester.getRect(find.byWidget(b.widget));
    if (r.left < 0 || r.right > size.width || r.bottom > size.height) faults.add('a button is off the screen');
  }
  return faults;
}

void main() {
  tearDown(() => currentL10n = englishL10n);

  for (final locale in AppLocalizations.supportedLocales) {
    final code = lookupAppLocalizations(locale).localeName;
    testWidgets('every measured pop-up can be read to its end in $code', (tester) async {
      for (final family in ['Roboto', 'monospace']) {
        await loadStandInFont(family);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      currentL10n = lookupAppLocalizations(languageLocale(code));
      expect(currentL10n.localeName, code);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final popups = {..._dnsNetworkSettings(currentL10n), ..._watchdogManageDevices(currentL10n), ..._errorsAndNotices(currentL10n)};
      expect(popups, hasLength(38));
      final wrong = <String>[];
      for (final scale in [1.0, 1.3]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        for (final size in const [Size(320, 568), Size(360, 640), Size(412, 732)]) {
          tester.view.physicalSize = size;
          for (final MapEntry(key: name, value: open) in popups.entries) {
            final c = SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});
            late BuildContext at;
            await tester.pumpWidget(MaterialApp(
              key: UniqueKey(),
              theme: buildAppTheme(),
              locale: languageLocale(code),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Builder(builder: (ctx) {
                at = ctx;
                return const SizedBox();
              }),
            ));
            open(at, c);
            // Not pumpAndSettle: the applying panel's spinner never settles.
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 500));
            wrong.addAll((await _faults(tester, size)).map((f) => '$name, ${size.width.toInt()} wide, text $scale: $f'));
            await tester.pumpWidget(const SizedBox());
            c.dispose();
          }
        }
      }
      expect(wrong, isEmpty, reason: wrong.join('\n'));
    });
  }
}
