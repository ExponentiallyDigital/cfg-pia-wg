// app_links.dart - the addresses that open the app on one of its screens (ID-882).
//
// `https://www.exponentiallydigital.com/app/<screen>`, and `/app/` alone for the main menu. Android and iOS hand the
// address to Flutter once the website's two association files name the app; nothing else is needed. A link only opens a
// screen: it carries nothing, and whatever isn't on this list is ignored, because a forwarded email can be tapped by
// anyone.
import 'session_controller.dart';

/// The host the association files are on.
const String kAppLinkHost = 'www.exponentiallydigital.com';

/// The path every link starts with.
const String kAppLinkPath = '/app/';

/// The three screens reached from DNS, which have no destination of their own.
enum DnsPage { settings, status, paths }

/// Where a link goes: a destination, and for DNS which of its screens.
class AppLink {
  final AppDestination destination;
  final DnsPage? page;
  const AppLink(this.destination, [this.page]);

  @override
  bool operator ==(Object other) => other is AppLink && other.destination == destination && other.page == page;

  @override
  int get hashCode => Object.hash(destination, page);
}

/// The last part of each screen's address.
const Map<String, AppLink> kAppLinks = {
  '': AppLink(AppDestination.menu),
  'standalone': AppLink(AppDestination.standalone),
  'manage': AppLink(AppDestination.manageRouter),
  'watchdog': AppLink(AppDestination.watchdog),
  'devices': AppLink(AppDestination.deviceAssignment),
  'network': AppLink(AppDestination.network),
  'dns': AppLink(AppDestination.dns),
  'dns-settings': AppLink(AppDestination.dns, DnsPage.settings),
  'dns-status': AppLink(AppDestination.dns, DnsPage.status),
  'dns-paths': AppLink(AppDestination.dns, DnsPage.paths),
  'router-log': AppLink(AppDestination.routerLog),
  'app-log': AppLink(AppDestination.log),
  'settings': AppLink(AppDestination.settings),
  'about': AppLink(AppDestination.about),
};

/// The screen [address] opens, or null when it is not one of the app's. [address] is what the platform hands over: the
/// whole address, or its path alone.
AppLink? parseAppLink(String address) {
  final uri = Uri.tryParse(address);
  if (uri == null) return null;
  if (uri.hasScheme && (uri.scheme != 'https' || uri.host != kAppLinkHost)) return null;
  final path = uri.path;
  if (!path.startsWith(kAppLinkPath) && '$path/' != kAppLinkPath) return null;
  var screen = path.length > kAppLinkPath.length ? path.substring(kAppLinkPath.length) : '';
  if (screen.endsWith('/')) screen = screen.substring(0, screen.length - 1);
  return kAppLinks[screen];
}
