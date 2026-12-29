// widgets/paywall.dart - the one place the app asks to be paid.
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
// CONTEXTUAL, never interstitial. This opens when someone taps a control that would CREATE or
// CHANGE something, and at no other time - not on launch, not on entering a screen. An on-entry
// prompt fires at exactly the people the read-only view exists to welcome, and that is the
// placement that earns one-star reviews from people who were only looking.
//
// A page rather than a dialog. The content grows - it always does - and a long form in an unbounded
// card is the bug this project shipped four times, with SAVE below a fold that would not scroll.
// A page has a bounded viewport by construction. See `.claude/plans/plan_revenuecat-implementation.md`.

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../l10n.dart';
import '../entitlement.dart';
import '../session_controller.dart';
import 'app_scaffold.dart';
import '../help_anchors.dart';
import 'help_button.dart';

/// What the store is offering, and how to buy it.
///
/// The seam RevenueCat fills. Null until the SDK lands, and null is a legitimate runtime state -
/// the store can be unreachable - so the page has to read correctly without it.
class PaywallOffer {
  const PaywallOffer({required this.price, required this.purchase, required this.restore});

  /// The store's OWN localised string, `package.storeProduct.priceString`. Never a hardcoded
  /// number: the wrong currency destroys trust instantly and silently.
  final String price;

  /// Both return true when the entitlement is held afterwards.
  final Future<bool> Function() purchase, restore;
}

/// The current offer, or null when purchasing is not available.
///
/// Replace the source when RevenueCat lands; do not reach for the SDK from the widget.
abstract class Paywall {
  static PaywallOffer? offer;

  /// Opens the paywall for [pitch] - one sentence about the action the user just tried to take.
  /// Returns true when they came back entitled.
  static Future<bool> show(BuildContext context, SessionController c, {required String pitch}) async {
    c.logEntry(currentL10n.paywallShownLog(Pitch.nameOf(pitch)));
    final unlocked = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => _PaywallScreen(pitch: pitch, controller: c)),
        ) ??
        false;
    if (!unlocked) c.logEntry(currentL10n.paywallClosedLog);
    return unlocked;
  }
}

/// What a restore says, wherever it was started. The paywall and the settings screen ask the same
/// question, so they give the same answers - and share them, so the two cannot drift apart.
abstract class RestoreMessages {
  static String get restored => currentL10n.restoreRestored;

  /// The answer when the app was ALREADY unlocked. It used to say "Purchase restored" here too,
  /// which reported a change that never happened and left the user wondering what had just been
  /// done to their account (ID-091).
  static String get alreadyUnlocked => currentL10n.restoreAlready(Entitlement.accountName);
  static String get noneFound => currentL10n.restoreNone(Entitlement.accountName);

  /// On screen. The store's own words are rarely English and never actionable, so they go to the
  /// app log instead - [failed] is that line.
  static String get failedPlain => currentL10n.restoreFailedPlain(Entitlement.storeName);
  static String failed(Object e) =>
      e is StoreUnreachableException ? e.toString() : currentL10n.storeUnreachableLog(Entitlement.describeStoreError(e));
}

/// The sentence at the top of the paywall, one per gated action.
///
/// Says what THIS action would have done, because a feature grid converts worse than a sentence
/// about the button just pressed. The watchdog one carries the most weight: a locked user opening
/// WATCHDOG sees a screen with nothing on it, so unlike the other two it cannot demonstrate itself.
abstract class Pitch {
  static String get create => currentL10n.pitchCreate;
  static String get enable => currentL10n.pitchEnable;
  static String get edit => currentL10n.pitchEdit;
  static String get watchdog => currentL10n.pitchWatchdog;
  static String get watchdogEnable => currentL10n.pitchWatchdogEnable;
  static String get assign => currentL10n.pitchAssign;
  static String get redeploy => currentL10n.pitchRedeploy;
  static String get maxVpns => currentL10n.pitchMaxVpns;
  static String get dnsOptions => currentL10n.pitchDnsOptions;
  static String get widgetKey => currentL10n.pitchWidgetKey;
  static String get secureStartup => currentL10n.pitchSecureStartup;

  /// The control a pitch belongs to, for the app log.
  static String nameOf(String pitch) =>
      {
        create: currentL10n.buttonCreate,
        enable: currentL10n.buttonEnable,
        edit: currentL10n.buttonEdit,
        watchdog: currentL10n.pitchNameWatchdogEdit,
        watchdogEnable: currentL10n.pitchNameWatchdogEnable,
        assign: currentL10n.pitchNameDevicesApply,
        redeploy: currentL10n.pitchNameRedeploy,
        maxVpns: currentL10n.pitchNameMaxVpns,
        dnsOptions: currentL10n.pitchNameDns,
        widgetKey: currentL10n.pitchNameWidgetKey,
        secureStartup: currentL10n.pitchNameSecureStartup,
      }[pitch] ??
      currentL10n.pitchNameOther;

  /// The title of the card a pitch is in, in the colour of the screen it was opened from (ID-1324).
  static ({String title, Color colour}) cardOf(String pitch) {
    final watchdogCard = (title: currentL10n.screenWatchdog, colour: kWatchdogColour);
    return {
          create: (title: currentL10n.paywallTitleCreate, colour: kManageColour),
          enable: (title: currentL10n.paywallTitleEnable, colour: kManageColour),
          edit: (title: currentL10n.paywallTitleEdit, colour: kManageColour),
          watchdog: watchdogCard,
          watchdogEnable: watchdogCard,
          redeploy: watchdogCard,
          assign: (title: currentL10n.screenDevices, colour: kAssignColour),
          maxVpns: (title: currentL10n.setMaxVpns, colour: kSettingsColour),
          dnsOptions: (title: currentL10n.dnsSettingsName, colour: kDnsColour),
          widgetKey: (title: currentL10n.setWidgetKey, colour: kSettingsColour),
          secureStartup: (title: currentL10n.setSecureStartup, colour: kSettingsColour),
        }[pitch] ??
        (title: currentL10n.pitchNameOther, colour: kHighlight);
  }
}

/// [text] with the words between asterisks in the house teal, so that someone skimming reads the offer from those alone. The
/// asterisks are in the translations, as each language marks its own words.
class _Highlighted extends StatelessWidget {
  const _Highlighted(this.text, {this.height});
  final String text;
  final double? height;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          for (final (i, part) in text.split('*').indexed)
            TextSpan(text: part, style: i.isOdd ? const TextStyle(color: kHighlight) : null),
        ]),
        style: TextStyle(color: kText, fontSize: 13, height: height),
      );
}

/// The page itself: [AppScaffold]'s background, scrolling and width, with 12 round the edge where it has 20, so that the buy button
/// is on the first screen of more phones (ID-1324). NOT NOW is the way out, so it has no HOME.
class _Page extends StatelessWidget {
  const _Page({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: kBg,
        child: SizedBox.expand(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: kFormMaxWidth), child: child)),
          ),
        ),
      );
}

/// What the button just tapped would have done, set apart from the offer under it.
class _PitchCard extends StatelessWidget {
  const _PitchCard(this.pitch);
  final String pitch;

  @override
  Widget build(BuildContext context) {
    final (:title, :colour) = Pitch.cardOf(pitch);
    return Container(
      key: const Key('paywall_pitch_card'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: kField, borderRadius: BorderRadius.circular(8), border: Border.all(color: colour)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.circle, size: 9, color: colour),
          const SizedBox(width: 8),
          Expanded(child: ScreenHeading(title, colour: colour)),
        ]),
        const SizedBox(height: 4),
        Text(pitch, style: const TextStyle(color: kText, fontSize: 15, height: 1.45)),
      ]),
    );
  }
}

class _PaywallScreen extends StatefulWidget {
  const _PaywallScreen({required this.pitch, required this.controller});
  final String pitch;
  final SessionController controller;

  @override
  State<_PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<_PaywallScreen> {
  bool _busy = false;

  SessionController get _c => widget.controller;

  // Every outcome reaches the app log as well as the screen. A declined card or a slow approval used to
  // flash a message at the foot of the screen and vanish, leaving nothing to read back afterwards and
  // nothing to paste into a bug report.
  Future<void> _purchase(PaywallOffer offer) async {
    _c.logEntry(currentL10n.purchaseStarted);
    setState(() => _busy = true);
    try {
      final unlocked = await offer.purchase();
      if (!mounted) return;
      if (unlocked) {
        _finish(currentL10n.purchaseComplete);
        return;
      }
      _c.logEntry(currentL10n.purchaseCancelled);
    } catch (e) {
      if (!mounted) return;
      // A slow card is not a failure: the unlock arrives when the store confirms the payment.
      final pending = Entitlement.isPaymentPending(e);
      final detail = Entitlement.describeStoreError(e);
      final message = pending ? detail : currentL10n.purchaseFailed(detail);
      _c.logEntry(message, isError: !pending, isWarning: pending);
      _snack(message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restore(PaywallOffer offer) async {
    _c.logEntry(currentL10n.restoreStarted);
    setState(() => _busy = true);
    try {
      final unlocked = await offer.restore();
      if (!mounted) return;
      if (unlocked) {
        _finish(RestoreMessages.restored);
        return;
      }
      // It used to say nothing at all when the account held no purchase.
      _c.logEntry(RestoreMessages.noneFound);
      _snack(RestoreMessages.noneFound);
    } catch (e) {
      if (!mounted) return;
      final message = RestoreMessages.failed(e);
      _c.logEntry(message, isError: true);
      _snack(message);
    }
    if (mounted) setState(() => _busy = false);
  }

  void _finish(String message) {
    _c.logEntry(message, isSuccess: true);
    _c.setUnlocked(true);
    Navigator.of(context).pop(true);
  }

  void _snack(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final offer = Paywall.offer;
    return _Page(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _PitchCard(widget.pitch),
        const SizedBox(height: 8),

        // What buying gets, above the button, where it is read (ID-1324). It was the last thing on the page, in grey.
        _Highlighted(context.l10n.paywallGet, height: 1.45),
        const SizedBox(height: 8),
        Text(context.l10n.paywallTaps, style: const TextStyle(color: kText, fontSize: 13, height: 1.45)),
        const SizedBox(height: 10),

        // The claims a technical buyer scans for, and no more. The rest is below the fold on
        // purpose: whoever is still reading at that point wants detail, and whoever is not has
        // already decided.
        for (final line in [
          context.l10n.paywallLineOnce,
          context.l10n.paywallLineDevices(Entitlement.deviceBrand),
          context.l10n.paywallLineOffline,
          context.l10n.paywallLineNoTracking,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.check, size: 15, color: kHighlight),
              const SizedBox(width: 8),
              Expanded(child: _Highlighted(line)),
            ]),
          ),
        const SizedBox(height: 8),

        if (_busy)
          const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: kHighlight)))
        else ...[
          ElevatedButton(
            key: const Key('paywall_buy'),
            onPressed: offer == null ? null : () => _purchase(offer),
            // The store's own string, so the currency is always the buyer's.
            child: Text(offer == null ? context.l10n.paywallUnavailable : context.l10n.paywallUnlock(offer.price)),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('paywall_restore'),
            onPressed: offer == null ? null : () => _restore(offer),
            child: Text(context.l10n.paywallRestore, style: const TextStyle(color: kHighlight, fontSize: 13)),
          ),
          // HELP and NOT NOW on one row, each half the width, HELP at the left (ID-808). NOT NOW stays a link, the paywall's own
          // style (CONTEXT 4.1).
          const SizedBox(height: 8),
          Row(children: [
            const Expanded(child: HelpButton(keyValue: 'paywall_help', anchor: kHelpUnlock, fullWidth: true)),
            const SizedBox(width: 12),
            Expanded(
              child: TextButton(
                key: const Key('paywall_close'),
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(context.l10n.buttonNotNow, style: const TextStyle(color: kMuted)),
              ),
            ),
          ]),
        ],

        const SizedBox(height: 28),
        const Divider(color: kBorder),
        const SizedBox(height: 12),
        for (final (heading, body) in [
          (context.l10n.paywallFreeTitle, context.l10n.paywallFreeBody),
          (context.l10n.paywallBuildTitle, context.l10n.paywallBuildBody),
        ]) ...[
          Text(heading, style: TextStyle(color: kHighlight, fontSize: 12, letterSpacing: spacedLetters(1.5))),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(color: kMuted, fontSize: 12, height: 1.5)),
          const SizedBox(height: 16),
        ],
      ]),
    );
  }
}
