// app_shell.dart - Application root: owns the SessionController, the global chrome, navigation,
// and lifecycle resync.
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

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_language.dart' show languageLocale, resolveLanguage;
import 'app_links.dart';
import 'l10n.dart';
import 'router_session.dart';
import 'screens/main_menu_screen.dart';
import 'entitlement.dart';
import 'session_controller.dart';
import 'widgets/paywall.dart';
import 'widgets/app_scaffold.dart';
import 'background_refresh_log.dart';
import 'screens/dns_screen.dart';
import 'widgets/app_drawer.dart' show navigateToDestination;
import 'widget_refresh.dart' show backgroundRefreshSupported, refreshWidgetOnOpen;
import 'quickstart_prefs.dart';
import 'widgets/quickstart_offer.dart';

/// Keeps [SessionController.currentDestination] in sync with the route on top so the drawer can
/// no-op when the current screen is re-selected.
class DestinationObserver extends NavigatorObserver {
  final SessionController controller;
  DestinationObserver(this.controller);

  // The page routes only, in stack order. Dialogs (the slot modal, EDIT, error, region picker)
  // are deliberately absent: they must not change the destination, so the active drawer item
  // stays highlighted while a modal is open.
  //
  // Tracked rather than read off `previousRoute` on a pop. With a modal open under a pushed page,
  // popping that page reports the DIALOG as the previous route, which used to be ignored - so
  // `currentDestination` kept naming the page just left, and the drawer no-opped the next time
  // that entry was tapped. Reported after mixing the back button with the hamburger menu.
  final _pages = <Route<dynamic>>[];

  void _sync() {
    final name = _pages.isEmpty ? null : _pages.last.settings.name;
    controller.currentDestination = AppDestination.values.firstWhere(
      (d) => d.routeName == name,
      orElse: () => AppDestination.menu,
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    _pages.add(route);
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _forget(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _forget(route);

  void _forget(Route<dynamic> route) {
    if (route is! PageRoute) return;
    _pages.remove(route);
    _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    if (at >= 0) _pages.removeAt(at);
    if (newRoute is PageRoute) {
      at >= 0 ? _pages.insert(at, newRoute) : _pages.add(newRoute);
    }
    _sync();
  }
}

/// The app's theme. [fontFamilyFallback] is for the README pictures, drawn on a machine whose monospace stand-in has no arrow or badge
/// symbols: it names the font that has them. The app itself leaves it empty, since a phone has its own fallbacks.
ThemeData buildAppTheme({List<String>? fontFamilyFallback}) => ThemeData(
      colorScheme: const ColorScheme.dark(
        primary: kHighlight,
        secondary: kSecondary,
        surface: kSurface,
        error: kError,
        onPrimary: kOnPrimary,
        onSurface: kText,
      ),
      useMaterial3: true,
      fontFamily: 'monospace',
      fontFamilyFallback: fontFamilyFallback,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: kField,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: kBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: kBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: kHighlight, width: 1.5),
        ),
        labelStyle: const TextStyle(color: kMuted),
        hintStyle: const TextStyle(color: kHint),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: kHighlight,
          foregroundColor: kOnPrimary,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: spacedLetters(0.5), fontFamilyFallback: fontFamilyFallback),
        ),
      ),
    );

class PiaWgApp extends StatefulWidget {
  // Injectable for tests so timers can run on short intervals.
  final SessionController? controller;

  /// How long backgrounding is tolerated before the router connection is dropped. Injectable so a
  /// test does not have to wait five minutes to prove the timer fires.
  final Duration sessionGrace;

  /// Fonts to try for a symbol the monospace font lacks (see [buildAppTheme]); null on a phone.
  final List<String>? fontFamilyFallback;

  /// Where "Don't ask again" is kept. Null, as every test leaves it, offers no quick start; main() passes one (ID-866).
  final QuickStartPrefs? quickStart;

  /// Where the background refreshes are recorded. Null uses the app's own file, which a test has none of.
  final BackgroundRefreshLog? refreshLog;

  const PiaWgApp({
    super.key,
    this.controller,
    this.sessionGrace = kBackgroundSessionGrace,
    this.fontFamilyFallback,
    this.quickStart,
    this.refreshLog,
  });

  @override
  State<PiaWgApp> createState() => _PiaWgAppState();
}

class _PiaWgAppState extends State<PiaWgApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  // The app's own controller checks the scripts on each router it reaches (ID-486, ID-487); a test
  // that hands one in decides for itself.
  late final SessionController _controller = widget.controller ?? SessionController(checkRouterScripts: true);
  late final DestinationObserver _observer = DestinationObserver(_controller);

  /// Done once the router address remembered from a previous session has been read.
  late final Future<void> _addressLoaded;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // What the controller has to say on screen with no screen of its own to say it on: the scripts
    // on the router updated by themselves (ID-487).
    _controller.onNotice = (m) => _messengerKey.currentState?.showSnackBar(SnackBar(content: Text(m)));
    // The router address remembered from a previous session. Fire and forget: a router screen
    // reads it when it prefills, and the controller notifies if it arrives after that.
    _addressLoaded = _controller.loadRememberedRouterIp();
    final languageLoaded = _controller.loadLanguage();
    unawaited(_controller.loadLogSize());
    final quickStart = widget.quickStart;
    if (quickStart != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_offerQuickStart(quickStart)));
    }
    unawaited(_startPurchasing());
    // ID-438: on iOS the widget is brought up to date as the app opens, until it can refresh itself.
    unawaited(refreshWidgetOnOpen());
    unawaited(_logBackgroundRefreshes(languageLoaded));
    // ID-882: a link that started the app. One that arrives while it runs comes through didPushRouteInformation.
    final started = parseAppLink(WidgetsBinding.instance.platformDispatcher.defaultRouteName);
    if (started != null) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_openWhenReady(started)));
  }

  /// Opens [link] once the saved router address has been read. A router screen fills its address in once, as it opens, so
  /// one opened by a link before then kept the factory address (ID-1284).
  Future<void> _openWhenReady(AppLink link) async {
    await _addressLoaded;
    if (mounted) _open(link);
  }

  /// Opens the screen a link names, on top of what is showing, as the drawer does: nothing underneath is thrown away.
  void _open(AppLink link) {
    final context = _navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    final page = link.page;
    if (page == null) {
      navigateToDestination(context, _controller, link.destination);
      return;
    }
    _navigatorKey.currentState!.push(MaterialPageRoute<void>(
      settings: RouteSettings(name: link.destination.routeName),
      builder: (_) => DnsScreen(open: page),
    ));
  }

  static Route<void> _menuRoute() =>
      MaterialPageRoute<void>(settings: const RouteSettings(name: Navigator.defaultRouteName), builder: (_) => const MainMenuScreen());

  /// Every address the platform hands over is answered here, the app's or not: nothing else in the app uses named routes,
  /// so an unknown one is dropped rather than pushed (ID-882).
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final link = parseAppLink(routeInformation.uri.toString());
    if (link != null) unawaited(_openWhenReady(link));
    return true;
  }

  /// ID-866: after the remembered address has been read, or a returning user would be asked too.
  Future<void> _offerQuickStart(QuickStartPrefs prefs) async {
    await _addressLoaded;
    final context = _navigatorKey.currentState?.overlay?.context;
    if (context != null && context.mounted) await offerQuickStart(context, _controller, prefs);
  }

  /// ID-424: the last two days of background refreshes, into the LOG screen once per start, where
  /// they can be shared. Nothing on a phone that never ran one.
  Future<void> _logBackgroundRefreshes(Future<void> languageLoaded) async {
    if (!backgroundRefreshSupported()) return;
    final entries = await (widget.refreshLog ?? BackgroundRefreshLog()).since(DateTime.now().subtract(kBackgroundRefreshLogShown));
    // The lines are text once written, so they wait for the language: the saved pick, then the frame that applies it.
    // Written at once, they came out in English in a Spanish app (ID-1090).
    await languageLoaded;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    for (final line in backgroundRefreshLogLines(entries)) {
      _controller.logEntry(line);
    }
  }

  /// Brings up the store, off the first frame.
  ///
  /// Nothing here blocks startup and nothing here can fail loudly: a build with no key does not
  /// sell, a store that cannot be reached leaves the paywall saying so, and everything that is not
  /// a paid feature works throughout. The price is fetched once, here, rather than when the paywall
  /// opens - a spinner where the price should be is the worst possible moment to make someone wait.
  Future<void> _startPurchasing() async {
    if (!Entitlement.purchasingAvailable) return;
    await Entitlement.configure(
      onChanged: _controller.setUnlocked,
      onLog: (message) => _controller.logEntry(message, isWarning: true),
    );
    _controller.setUnlocked(Entitlement.isUnlocked);
    final price = await Entitlement.price();
    if (price == null) return; // no offering reachable; the paywall reads correctly without one
    Paywall.offer = PaywallOffer(price: price, purchase: Entitlement.purchase, restore: Entitlement.restore);
  }

  Timer? _sessionCloseTimer;

  @override
  void dispose() {
    _sessionCloseTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    // Only dispose a controller we created ourselves.
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Back before the grace expired: the connection was never closed, so nothing to reopen.
      _sessionCloseTimer?.cancel();
      _sessionCloseTimer = null;
      _controller.resyncOnResume();
      unawaited(refreshWidgetOnOpen());
    }
    // An authenticated router session held open behind a locked screen is a wider exposure than
    // credentials sitting in memory - but closing it the instant the app is paused charges a
    // reconnect for every glance at the router's WebUI. Hence the grace; see
    // kBackgroundSessionGrace. A wipe closes it immediately regardless of this timer.
    if (state == AppLifecycleState.paused) {
      _sessionCloseTimer?.cancel();
      _sessionCloseTimer = Timer(widget.sessionGrace, () {
        _sessionCloseTimer = null;
        unawaited(_controller.closeRouterSession());
      });
    }
  }

  void _rebuildAll() {
    if (!mounted) return;
    void mark(Element element) {
      element.markNeedsBuild();
      element.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    return SessionScope(
      controller: _controller,
      child: ValueListenableBuilder<String>(
        valueListenable: _controller.language,
        builder: (context, picked, _) => MaterialApp(
        locale: picked.isEmpty ? null : languageLocale(picked),
        // Flutter's own choice would give a phone in Taiwan or Hong Kong that names no script the simplified one.
        localeListResolutionCallback: (phone, _) => resolveLanguage('', phone ?? const []),
        title: 'cfg-pia-wg',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(fontFamilyFallback: widget.fontFamilyFallback),
        navigatorKey: _navigatorKey,
        scaffoldMessengerKey: _messengerKey,
        navigatorObservers: [_observer],
        // The main menu alone, whatever address started the app: a link's screen is opened on top of it (ID-882).
        onGenerateRoute: (settings) => settings.name == Navigator.defaultRouteName ? _menuRoute() : null,
        onGenerateInitialRoutes: (_) => [_menuRoute()],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) {
          // The services and the app log have no widgets, so they read the language resolved here (ID-442).
          final l10n = context.l10n;
          _controller.noteShownLanguage(l10n.localeName);
          if (l10n.localeName != currentL10n.localeName) {
            currentL10n = l10n;
            // Text is read in many places that don't depend on Localizations, so everything is built again, which keeps
            // the screen the user is on.
            WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
          }
          return AppChrome(navigatorKey: _navigatorKey, child: child!);
        },
      ),
      ),
    );
  }
}
