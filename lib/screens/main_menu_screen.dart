// screens/main_menu_screen.dart - The opening menu screen (spec 2.1).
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

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../l10n.dart';
import '../help_anchors.dart';
import '../widgets/app_button.dart';
import '../widgets/help_button.dart';
import '../review_service.dart';
import '../session_controller.dart';
import '../widgets/app_drawer.dart';
import '../widgets/app_scaffold.dart';

/// The space between two menu rows: 10% less than the 12 it was, then 4% less again (ID-739, Andrew, 2026-11-29).
const double _kRowGap = 10.368;

/// The space from EXIT to the text of the review line, which the second cut did not touch: it stays what 75% less than it
/// was came to (ID-739).
const double _kReviewGap = 10.8;

/// The review link's own space above and below its text, which is its tap target (ID-739).
const double _kReviewPadding = 8;

/// The README at its table of contents, where HELP on the main menu opens it (ID-739, Andrew, 2026-11-29).
String get kHelpUrl => helpUrl(kHelpContents);

/// How wide the menu grows before it stops and centres (ID-031). A phone is narrower than this, so there the rows
/// use the full width; on a tablet they would otherwise stretch into bars with a long gap between label and chevron.
const double kMenuMaxWidth = 520;

/// Indents the two footer links so their 16px icons sit in the same column as the 20px icons in the
/// menu rows above (ID-109): the rows pad by 18, and the extra 2 accounts for the smaller glyph.

class MainMenuScreen extends StatelessWidget {
  const MainMenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = SessionScope.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await confirmAndExit(context, controller); // confirm before the back key exits (round-2)
      },
      child: AppScaffold(
        showClose: false,
        fillViewport: true,
        maxContentWidth: kMenuMaxWidth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Spare height is SHARED above and below the block, so on a tall screen the menu sits
            // optically centred rather than pinned to the top (ID-107). The split is weighted, not
            // even: a block centred by measurement reads slightly low, so the smaller share goes
            // above. `AppScaffold(fillViewport: true)` is what makes this safe - the spacers take
            // only height that is genuinely spare, and on a phone they collapse to nothing and the
            // screen scrolls exactly as it did.
            const Spacer(flex: 10),
            // Only what the app could not put right itself (ID-487): nothing at all, nearly always.
            _ScriptProblemBanner(controller: controller),
            // Every destination the drawer offers, in the drawer's order, built from the drawer's own list so
            // the two cannot drift. The keys are unchanged: each is `menu_` plus the route name.
            for (final d in AppDrawer.destinations) ...[
              _MenuRow(
                keyValue: 'menu_${d.routeName}',
                icon: destinationIcon(d),
                label: d.title,
                // Icon and label take the screen's own colour from the one map; the outline stays
                // teal so the nine rows still read as one control set (ID-112).
                colour: destinationColour(d),
                onTap: () => navigateToDestination(context, controller, d),
              ),
              const SizedBox(height: _kRowGap),
            ],
            // HELP opens the README, not a screen, and takes the 12 the other rows have; EXIT is spaced as they are (ID-739).
            _MenuRow(
              keyValue: 'menu_help',
              icon: Icons.help_outline,
              label: context.l10n.buttonHelp,
              colour: kHelpColour,
              opensScreen: false,
              onTap: () => openHelp(kHelpContents),
            ),
            const SizedBox(height: _kRowGap),
            _MenuRow(
              keyValue: 'menu_close_app',
              icon: kExitIcon,
              label: exitLabel(), // CLEAR on iOS (ID-394)
              colour: kError,
              outline: kError,
              opensScreen: false,
              onTap: () => confirmAndExit(context, controller),
            ),
            // 75% less than it was (28 and the link's own 8, now 10.8 to the text), and no less than a gap between rows (ID-739).
            const SizedBox(height: _kReviewGap - _kReviewPadding),
            // The review link sits directly under the rows, centred (ID-739; it was in the menu icon column, ID-109).
            const _ReviewLink(),
            const Spacer(flex: 12),
          ],
        ),
      ),
    );
  }
}

/// A red notice above the menu while a script on the router is damaged or missing and the app could
/// not replace it: a version without the unlock, or an update that failed (ID-487). Tapping it opens
/// ABOUT, where UPDATE puts it right. Absent otherwise, taking no space.
class _ScriptProblemBanner extends StatelessWidget {
  const _ScriptProblemBanner({required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l = context.l10n;
        final problems = controller.routerScriptProblems;
        final locked = controller.isUnlocked ? const <String>[] : controller.routerLockedScripts;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Not a button: nothing in the app puts a stick back. HELP opens the README's steps for installing it.
            if (controller.routerStickMissing)
              _banner(
                'menu_stick_missing',
                TextSpan(children: [
                  TextSpan(text: '${l.dmStickWhat} '),
                  TextSpan(text: l.dmStickEffect, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' '),
                  _withLink(l.dmStickDoHelp(l.buttonHelp), 'menu_stick_help', l.buttonHelp, kHelpColour,
                      () => openHelp(kHelpDownloadMaster)),
                ]),
              ),
            if (locked.isNotEmpty)
              _banner(
                'menu_locked_scripts',
                _withLink(
                  l.scriptsOutOfDate(locked.length, locked.join(', ')),
                  'menu_locked_settings',
                  AppDestination.settings.titleIn(l),
                  kSettingsColour,
                  () => navigateToDestination(context, controller, AppDestination.settings),
                ),
              ),
            if (problems.isNotEmpty)
              _banner(
                'menu_script_problem',
                TextSpan(text: l.menuScriptProblemTap(problems.join(' '), AppDestination.about.titleIn(l))),
                onTap: () => navigateToDestination(context, controller, AppDestination.about),
              ),
          ],
        );
      },
    );
  }

  /// A word of a notice that can be tapped, underlined.
  InlineSpan _link(String keyValue, String word, Color colour, VoidCallback onTap) => WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Semantics(
          link: true,
          child: GestureDetector(
            key: Key(keyValue),
            onTap: onTap,
            child: Text(word, style: TextStyle(fontSize: 13, color: colour, decoration: TextDecoration.underline, decorationColor: colour)),
          ),
        ),
      );

  /// [text] with the last [word] in it made a link; plain when a translation doesn't use the word.
  TextSpan _withLink(String text, String keyValue, String word, Color colour, VoidCallback onTap) {
    final at = text.lastIndexOf(word);
    if (at < 0) return TextSpan(text: text);
    return TextSpan(children: [
      TextSpan(text: text.substring(0, at)),
      _link(keyValue, word, colour, onTap),
      TextSpan(text: text.substring(at + word.length)),
    ]);
  }

  /// One red notice. With no [onTap] it only says what is wrong.
  Widget _banner(String keyValue, InlineSpan text, {VoidCallback? onTap}) {
    final body = Row(children: [
      const Icon(Icons.error_outline, size: 20, color: kError),
      const SizedBox(width: 16),
      Expanded(child: Text.rich(text, style: const TextStyle(fontSize: 13, color: kError))),
    ]);
    const padding = EdgeInsets.symmetric(vertical: 12, horizontal: 18);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: onTap == null
          ? Container(
              key: Key(keyValue),
              padding: padding,
              decoration: BoxDecoration(border: Border.all(color: kError), borderRadius: BorderRadius.circular(8)),
              child: body,
            )
          : OutlinedButton(
              key: Key(keyValue),
              style: OutlinedButton.styleFrom(
                backgroundColor: kBg,
                foregroundColor: kError,
                side: const BorderSide(color: kError),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                padding: padding,
                alignment: AlignmentDirectional.centerStart,
              ),
              onPressed: onTap,
              child: body,
            ),
    );
  }
}

/// One menu entry, laid out like a drawer row (ID-031): its icon, its label, and a chevron when it opens a screen.
///
/// Icon and label used to be centred together, so each row's icon started wherever its label's length put it and
/// the screen read as nine separate bundles. Left-aligned, the icons form one column and the labels a second, as
/// they do in the drawer.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.keyValue,
    required this.icon,
    required this.label,
    required this.onTap,
    this.colour = kHighlight,
    this.outline = kHighlight,
    this.opensScreen = true,
  });

  final String keyValue;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The icon and the label: the destination's own colour (ID-112).
  final Color colour;

  /// The border. Teal for every row that opens a screen, so nine different colours do not make
  /// nine different-looking buttons; EXIT passes red, as it always has.
  final Color outline;

  final bool opensScreen;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      key: Key(keyValue),
      style: OutlinedButton.styleFrom(
        // The screen's own colour, so the row reads as bordered rather than filled, like every other button.
        backgroundColor: kBg,
        foregroundColor: colour,
        side: BorderSide(color: outline),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        alignment: AlignmentDirectional.centerStart,
        // Roboto by name, which is what Android draws with no name, and iOS falls back to its own system
        // font for, so nothing changes on a phone: named so the README screenshot test, whose unnamed
        // font draws blocks, can show the labels (readme_screenshots_test.dart).
        // A line height set, the same in every language: a Chinese line is 1.448 times its size on a phone against a Latin
        // one's 1.17, and at one step up in font size that made the label taller than the icon, so the menu had to be
        // scrolled (ID-1144). Chinese characters fill one em of it.
        textStyle: TextStyle(fontFamily: 'Roboto', fontFamilyFallback: fontFallbackOf(context), fontSize: 14, fontWeight: FontWeight.w700, height: 1.2),
      ),
      onPressed: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 16),
          Expanded(child: Text(label)),
          // EXIT keeps the chevron's width, so every label starts at the same place. The chevron
          // stays teal whatever colour the row's icon and label take: it means "this opens a
          // screen", which is the same statement on every row (ID-128).
          opensScreen ? const Icon(Icons.chevron_right, size: 18, color: kHighlight) : const SizedBox(width: 18),
        ],
      ),
    );
  }
}

/// Tappable "(*) add a Play Store app review" line directly under the rows; on iOS it names the
/// App Store (ID-417).
///
/// The whole line is the target, not just the glyphs: this is a 12px row, and a `TextSpan`
/// recogniser only fires on the text itself, which is a small thing to hit accurately. A plain
/// GestureDetector rather than an InkWell so it still looks identical to the help link above.
class _ReviewLink extends StatelessWidget {
  const _ReviewLink();

  Future<void> _open(BuildContext context) async {
    final controller = SessionScope.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await openStoreReview();
    if (result == ReviewOpen.opened) return;
    final message = reviewNotOpenedMessage(result);
    // Not an error when there's simply no listing yet; said on screen too, since a tap that only
    // writes to a log the user isn't looking at reads as a link that does nothing.
    controller.logEntry(message, isError: result == ReviewOpen.failed);
    if (result == ReviewOpen.noListingYet) messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('menu_review'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _kReviewPadding),
        child: Text.rich(
          textAlign: TextAlign.center,
          TextSpan(
            style: const TextStyle(color: kHighlight, fontSize: 12),
            children: [
              const WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(Icons.star_outline, size: 16, color: kLinkIconColour),
              ),
              TextSpan(text: context.l10n.reviewLink(reviewsGoToAppStore() ? 'apple' : 'google')),
            ],
          ),
        ),
      ),
    );
  }
}
