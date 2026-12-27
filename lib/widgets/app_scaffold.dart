// widgets/app_scaffold.dart - Global app chrome (static header + hamburger + countdown) and the
// per-screen body wrapper used by every workflow screen.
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
// The chrome is rendered ABOVE the navigator (via MaterialApp.builder) so the header is static and
// the hamburger stays visible and tappable even while a dialog (slot modal, EDIT, error) is shown
// below it (spec 3.1).

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../l10n.dart';
import '../help_anchors.dart';
import '../session_controller.dart';
import 'app_drawer.dart';
import 'help_button.dart';
import 'slot_text.dart';

/// Wraps the whole navigator with the static header bar and the hamburger drawer.
class AppChrome extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child; // the app's Navigator
  const AppChrome({super.key, required this.navigatorKey, required this.child});

  @override
  State<AppChrome> createState() => _AppChromeState();
}

/// System bar appearance for the whole app.
///
/// From Android 15 (SDK 35) the system draws the app edge-to-edge and ignores `statusBarColor` /
/// `navigationBarColor`; at SDK 36 - what `flutter.targetSdkVersion` resolves to - there is no
/// opt-out, and Flutter enables edge-to-edge on every Android version anyway.
///
/// The ICON colour is already right without this: `MaterialApp` calls
/// `SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light)` whenever the theme is dark
/// (material/app.dart `_themeBuilder`), and this app is unconditionally dark. What that default
/// does NOT give is transparent bars - it sets an opaque black `systemNavigationBarColor` and
/// leaves `statusBarColor` at whatever the Activity theme says. On Android 14 and below, where
/// those colours are still honoured, that paints a black navigation bar against kBg (#12141A).
/// This region makes both bars transparent so the app's own background shows through, and it is
/// re-applied every frame, unlike MaterialApp's one-shot call, so a dialog carrying an AppBar
/// cannot leave a different style behind.
///
/// `systemNavigationBarContrastEnforced` is deliberately left at its default: the system's own
/// scrim behind a 3-button navigation bar is cheap insurance and we cannot verify its absence in
/// a widget test.
const SystemUiOverlayStyle kSystemOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light, // Android: icon colour (same as MaterialApp's default here)
  statusBarBrightness: Brightness.dark, // iOS: brightness of what is BEHIND the bar
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
);

class _AppChromeState extends State<AppChrome> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final controller = SessionScope.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kSystemOverlayStyle,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: kBg,
        drawer: AppDrawer(
          navigatorKey: widget.navigatorKey,
          controller: controller,
          onCloseDrawer: () => _scaffoldKey.currentState?.closeDrawer(),
        ),
        // Deliberately NOT one SafeArea around the whole body: under edge-to-edge the header's
        // kSurface has to reach the top of the window, so the header insets its own content and
        // the navigator below takes the remaining edges (bottom + landscape cutouts).
        body: Column(
          children: [
            AppHeaderBar(onMenu: () => _scaffoldKey.currentState?.openDrawer()),
            Expanded(
              // The Builder is load-bearing: it puts the context BELOW the Scaffold, so
              // removePadding copies the body's MediaQueryData - the one whose bottom viewInsets
              // the Scaffold has already removed because it resized for the keyboard. Using the
              // AppChrome context here re-injected the outer data, and every dialog then padded
              // itself by the keyboard height a second time inside an already-shrunken box,
              // collapsing to a sliver.
              //
              // removeTop because the header has ALREADY cleared the status bar; leaving it makes
              // anything below inset for it twice - showDialog wraps its child in a SafeArea
              // (useSafeArea defaults to true), which pushed the full-screen licences dialog down
              // by the status bar height and left the screen behind showing through the gap.
              child: Builder(
                builder: (bodyContext) => MediaQuery.removePadding(
                  context: bodyContext,
                  removeTop: true,
                  child: SafeArea(top: false, child: widget.child),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The static two-line header (migrated from main.dart `_buildAppBar`) plus the hamburger button.
class AppHeaderBar extends StatelessWidget {
  final VoidCallback onMenu;
  const AppHeaderBar({super.key, required this.onMenu});

  Future<void> _launch(String urlStr) async {
    final url = Uri.parse(urlStr);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.platformDefault);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: kSurface,
      // Edge-to-edge: the bar's colour runs behind the status bar while its content is padded
      // clear of it (and of a landscape cutout). bottom: false - the navigator owns that edge.
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              // NB: no Tooltip here — the chrome sits beside the Navigator's Overlay, so an
              // Overlay-dependent Tooltip would assert. The hamburger icon is self-explanatory.
              IconButton(
                key: const Key('app_hamburger'),
                icon: const Icon(Icons.menu, color: kText),
                onPressed: onMenu,
              ),
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(color: kHighlight, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'cfg-pia-wg',
                      style: TextStyle(color: kText, fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    // Shrinks rather than run into the version on a narrow phone (ID-1232).
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(context.l10n.headerBy, style: const TextStyle(color: kMuted, fontSize: 10)),
                          MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: InkWell(
                              onTap: () => _launch('https://www.exponentiallydigital.com'),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(vertical: 2),
                                child: Text(
                                  'Exponentially Digital',
                                  // Tappable, not underlined (ID-110).
                                  style: TextStyle(color: kMuted, fontSize: 10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: InkWell(
                  onTap: () => _launch('https://github.com/ExponentiallyDigital/cfg-pia-wg'),
                  child: FutureBuilder<PackageInfo>(
                    future: PackageInfo.fromPlatform(),
                    builder: (context, snap) => Text(
                      snap.hasData ? 'v${snap.data!.version} (${snap.data!.buildNumber})' : 'v...',
                      // Tappable, not underlined (ID-110).
                      style: const TextStyle(color: kMuted, fontSize: 11),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stands in for a router login form while the session's EXISTING connection is being reused.
///
/// All three router screens reconnect on their own when they already have a working session, but
/// they used to render the login form for the whole of that reconnect - so entering MANAGE,
/// WATCHDOG or DEVICE ASSIGNMENT flashed a form asking for credentials the app already had, on a
/// screen the user was about to be taken off. Worse than untidy: it invites typing into a field
/// that is about to be replaced.
///
/// The form is for the case where there is nothing to reuse. This is the case where there is.
class ReconnectingBody extends StatelessWidget {
  const ReconnectingBody({super.key});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(color: kHighlight),
          const SizedBox(height: 20),
          Text(context.l10n.reconnecting, style: const TextStyle(color: kMuted, fontSize: 13)),
        ],
      );
}

/// A screen's heading: the name of the menu item that opened it, in that destination's colour
/// (ID-112). One style for every screen - the two the app had, 12pt spaced caps on the modals and
/// plain 13pt on the logs, made two screens opened from the same menu look like different apps.
class ScreenHeading extends StatelessWidget {
  const ScreenHeading(this.text, {super.key, required this.colour});

  final String text;
  final Color colour;

  static TextStyle get style => TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: spacedLetters(1.5));

  @override
  // A slot named in the heading, such as WATCHDOG · wgc5:pia-aus_melbourne, takes its own colour (ID-515).
  Widget build(BuildContext context) => SlotText(text, style: style.copyWith(color: colour));
}

/// The heading for [dest], named and coloured from the same map the menu and the drawer read.
ScreenHeading destinationHeading(AppDestination dest, {Key? key}) =>
    ScreenHeading(dest.title, colour: destinationColour(dest), key: key);

/// The width a form or a list reads well at. It is what the pre-418 dialogs used as their
/// `maxWidth`, kept so those screens look the same on a tablet now that they are pages.
const double kFormMaxWidth = 480;

/// Per-screen body wrapper: a scrollable padded content area plus an optional HOME button that
/// returns to a fresh main menu (spec 2.1; stack-growth is intentional).
class AppScaffold extends StatelessWidget {
  final Widget child;
  final bool showClose;
  final bool fillViewport;

  /// Caps the content and centres it, for screens that were 480-wide cards before 418. Left null
  /// on the screens that were always full width. Without it a slot row on a tablet sits alone at
  /// the far left of a very wide line, which is what a dialog's `maxWidth` used to prevent.
  final double? maxContentWidth;

  const AppScaffold({
    super.key,
    required this.child,
    this.showClose = true,
    this.fillViewport = false,
    this.maxContentWidth,
    this.onRefresh,
    this.helpAnchor,
    this.header,
  });

  /// A heading that stays where it is while the body scrolls, as DNS PATHS and DNS STATUS have theirs (ID-787). Null puts nothing
  /// above the body, and the screen draws its heading inside it, scrolling with it.
  final Widget? header;

  /// The README section HELP opens, above HOME. Null takes the one for the screen that is open (ID-739).
  final String? helpAnchor;

  /// Pull-to-refresh, for a screen whose content can go stale while it is open. Null for none.
  final Future<void> Function()? onRefresh;

  /// Centres [inner] within [maxContentWidth], or returns it untouched when there is no cap.
  Widget _capped(Widget inner) => maxContentWidth == null
      ? inner
      : Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxContentWidth!), child: inner));

  @override
  Widget build(BuildContext context) {
    // With a header above it, the body starts under the header's own space, not 20 below it.
    // The main menu, the one screen that fills the space and has no HELP and HOME row, takes none above and below: its own
    // spacers share what is spare. With 20 each, a menu that was all on the screen still swiped by 10 to 16 pixels on a
    // phone (ID-995).
    final vertical = fillViewport && !showClose ? 0.0 : 20.0;
    final bodyPadding = EdgeInsets.fromLTRB(20, header == null ? vertical : 0, 20, vertical);

    // Material, not a ColoredBox. It paints the same background, and it gives the page a Material
    // ancestor of its own - which a ColoredBox actively prevents: anything inking below it (a
    // ListTile, a Switch row) finds the chrome's Material with an opaque box in between, and
    // Flutter asserts that the splash will be invisible. It also lets a screen be pushed anywhere
    // without depending on what is above it.
    return Material(
      color: kBg,
      child: Column(
        children: [
          // At the left, as every screen's heading is: the column centres what it holds, and a heading is only as wide as its
          // text, so DNS SETTINGS' sat in the middle (ID-799).
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: _capped(Align(alignment: AlignmentDirectional.centerStart, child: header!)),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final minHeight =
                    constraints.maxHeight > bodyPadding.vertical ? constraints.maxHeight - bodyPadding.vertical : 0.0;

                final scroll = SingleChildScrollView(
                  padding: bodyPadding,
                  // A pull has to scroll even when the content fits, or there is nothing to pull.
                  physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
                  child: _capped(fillViewport
                      ? ConstrainedBox(
                          constraints: BoxConstraints(minHeight: minHeight),
                          child: IntrinsicHeight(child: child),
                        )
                      : child),
                );
                return onRefresh == null
                    ? scroll
                    : RefreshIndicator(color: kHighlight, backgroundColor: kSurface, onRefresh: onRefresh!, child: scroll);
              },
            ),
          ),
          // HELP and HOME on one row, HELP at the left, each half the width, 12 apart as the log screens' buttons are (ID-808,
          // Andrew 2026-12-03): HELP was a line of its own above HOME (ID-739), and the row gives the screen that line back.
          if (showClose)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              // NOT capped, even when the body is. HOME is the same control on every screen and it
              // reads as one only if it is the same size on every screen - a 480-wide HOME under a
              // 480-wide column looked deliberate in isolation and inconsistent beside ABOUT and
              // DEVICE ASSIGNMENT, which have no cap. Reported from a tablet, 425.
              child: Row(children: [
                Expanded(
                  child: HelpButton(
                    keyValue: 'screen_help',
                    anchor: helpAnchor ?? kDestinationHelp[SessionScope.of(context).currentDestination] ?? kHelpPrerequisites,
                    fullWidth: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    key: const Key('screen_close'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kHighlight,
                      side: const BorderSide(color: kHighlight),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () => navigateToDestination(context, SessionScope.of(context), AppDestination.menu),
                    child: Text(context.l10n.buttonHome),
                  ),
                ),
              ]),
            ),
        ],
      ),
    );
  }
}
