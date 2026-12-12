// widget_bridge.dart - turns WidgetStatus into what the Android and iOS widgets read (ID-376, ID-438).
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
// [buildWidgetData] is the pure half - a Map whose keys mirror WidgetKeys.kt (and WidgetKeys in
// ios/CfgPiaWgWidget/CfgPiaWgWidget.swift) in
// android/.../widget/WidgetKeys.kt line for line, so a drifted key fails a test rather than
// drawing a blank widget. [pushWidgetStatus] is the one line of this file with no test: it hands
// that map to the home_widget plugin, which has nothing to read without a real widget on a real
// home screen.
//
// Text here is deliberately plain about what is not yet read: a tunnel's row says it is "down",
// not how long or whether the watchdog is rebuilding it, because that is not part of
// WidgetTunnelInfo yet (ID-376's later slices). Saying more than the data supports would be the
// same mistake --doh-url's test made, see check-claims.sh's own header.

import 'package:home_widget/home_widget.dart';

import 'widget_status.dart';

/// Must match `TunnelsWidgetProvider` and `CompactWidgetProvider`'s actual Kotlin package in
/// android/.../widget/ - `home_widget`'s plain `androidName` resolves against the application id
/// alone (`<applicationId>.<androidName>`), which misses a provider in a subpackage; passing the
/// full name here, as `qualifiedAndroidName`, is what makes it find these two at all.
const String kTunnelsWidgetQualifiedName = 'com.exponentiallydigital.pia_wireguard_cfga.widget.TunnelsWidgetProvider';
const String kCompactWidgetQualifiedName = 'com.exponentiallydigital.pia_wireguard_cfga.widget.CompactWidgetProvider';

/// iOS (ID-438): the app group the app and its widget share, which `home_widget` writes into, and
/// each widget's `kind` in ios/CfgPiaWgWidget/CfgPiaWgWidget.swift. A test holds all three to the
/// Swift and to both targets' entitlements. Android ignores the group.
const String kWidgetAppGroup = 'group.com.exponentiallydigital.cfgpiawg';
const String kTunnelsWidgetIosKind = 'CfgPiaWgTunnelsWidget';
const String kCompactWidgetIosKind = 'CfgPiaWgCompactWidget';

/// Asks both widgets to redraw from what was just written, on whichever platform this is.
Future<void> _redrawWidgets() async {
  await HomeWidget.updateWidget(qualifiedAndroidName: kTunnelsWidgetQualifiedName, iOSName: kTunnelsWidgetIosKind);
  await HomeWidget.updateWidget(qualifiedAndroidName: kCompactWidgetQualifiedName, iOSName: kCompactWidgetIosKind);
}

String _pluralTunnels(int n) => n == 1 ? '1 tunnel' : '$n tunnels';
String _pluralPinned(int n) => n == 1 ? '1 pinned' : '$n pinned';

/// `wgcN · up/down · N pinned`, the row's second line, and `· watchdog broken` when its watchdog
/// can't run (ID-488). An answering tunnel names what is pinned to it instead of counting it
/// (ID-587): `wgc1 · up · TABLET, PHONE`, cut short by the widget if too long. A tunnel that isn't
/// answering keeps the count, as the guard line under it names them. Both widgets read this line,
/// so Android and iOS change together. No duration: [WidgetStatus] does not carry one yet.
String _tunnelDetail(WidgetTunnelInfo t) {
  final pinned = t.pinnedDeviceNames.length;
  final what = t.answering && pinned > 0 ? t.pinnedDeviceNames.join(', ') : _pluralPinned(pinned);
  final state = switch ((t.answering, t.up)) {
    (true, _) => 'up',
    (_, true) => 'not answering',
    _ => 'down',
  };
  // The default connection says so (ID-844): every device not pinned elsewhere uses it, which "0 pinned" hid.
  return 'wgc${t.slot} · $state${t.isDefault ? ' · default connection' : ''} · $what${t.watchdogBroken ? ' · watchdog broken' : ''}';
}

/// "DESKTOP kept offline by the guard", or "DESKTOP, TABLET kept offline by the guard" - empty
/// when the tunnel is answering, since nobody is being held back. A tunnel up and not answering is
/// what keeps them offline, not the guard, which matters once its route goes (ID-844): "offline until
/// wgc1 answers".
String _guardLine(WidgetTunnelInfo t) {
  if (t.answering || t.pinnedDeviceNames.isEmpty) return '';
  final who = t.pinnedDeviceNames.join(', ');
  return t.up ? '$who offline until wgc${t.slot} answers' : '$who kept offline by the guard';
}

/// The compact widget's line for a tunnel that isn't answering (ID-844). On 2026-12-12 wgc5, the default connection,
/// was up and not answering, and this would have read "wgc5 down · guard holding 0 devices offline" while every
/// unpinned device had no internet. Switched off, its rule goes with it and they use the internet connection instead.
String _downCompact(WidgetTunnelInfo down, int held) {
  final at = 'wgc${down.slot} down';
  if (down.isDefault && down.up) return '$at · the default connection: devices not pinned elsewhere are offline';
  if (down.isDefault) {
    final heldText = held == 0 ? '' : ' · ${_devices(held)} held offline';
    return '$at · the default connection: devices not pinned elsewhere use the internet without the VPN$heldText';
  }
  // A count only when there is someone to count.
  if (held == 0) return at;
  return '$at · guard holding ${_devices(held)} offline';
}

String _devices(int n) => n == 1 ? '1 device' : '$n devices';

/// Two digits, for a clock time.
String _two(int v) => v < 10 ? '0$v' : '$v';

/// When the router was last read, as a **clock time, not an age**.
///
/// The mock-up said "Router checked 1 min ago", and that was wrong for a widget: this text is
/// baked in when the data is pushed and nothing redraws it until the next push, so a widget that
/// stops refreshing goes on saying "just now" for ever - which is precisely when the user most
/// needs to be told otherwise (seen on a real phone, 2026-10-12, reading "just now" beside a
/// reading that was by then 10 minutes stale and a tunnel out of date). A clock time cannot rot:
/// "Checked 19:29" is as true an hour later as it was when written, and the reader can judge it.
///
/// [now] is still taken, because when the reading was ALREADY old at push time that is worth
/// saying outright, and that sentence is true when it is written.
String _lastCheckedText(DateTime checkedAt, DateTime now) {
  final at = '${_two(checkedAt.hour)}:${_two(checkedAt.minute)}';
  final age = now.difference(checkedAt);
  if (age.inHours >= 24) return 'Not reached for ${age.inDays} d · tap to check';
  if (age.inHours >= 1) return 'Not reached since $at · tap to check';
  return 'Router checked $at';
}

String _compactBadgeText(WidgetStatus status) {
  switch (status.badge) {
    case WidgetBadge.protected:
      return 'Protected';
    case WidgetBadge.tunnelDown:
      final down = status.tunnels.where((t) => !t.answering).length;
      return down == 1 ? '1 tunnel down' : '$down tunnels down';
    case WidgetBadge.notChecked:
      return 'Not checked';
  }
}

/// "its VPN was deleted", or "their" for more than one.
String _vpnWasDeleted(int n) => '${n == 1 ? 'its' : 'their'} VPN was deleted';

/// The line under the tunnel rows for devices pinned to a VPN that no longer exists (ID-606):
/// "TABLET offline: its VPN was deleted". Empty when there are none.
String _deletedVpnLine(List<String> names) =>
    names.isEmpty ? '' : '${names.join(', ')} offline: ${_vpnWasDeleted(names.length)}';

/// The same for the compact widget's one line, which has room for one name or a count.
String _deletedVpnCompact(List<String> names) {
  if (names.isEmpty) return '';
  final who = names.length == 1 ? names.first : '${names.length} devices';
  return '$who offline · ${_vpnWasDeleted(names.length)}';
}

String _compactDetailText(WidgetStatus status) {
  // A device with no internet outranks a count: said whenever no tunnel is down, which has a line
  // of its own.
  final deleted = _deletedVpnCompact(status.deletedVpnDeviceNames);
  if (deleted.isNotEmpty && status.badge != WidgetBadge.tunnelDown) return deleted;
  switch (status.badge) {
    case WidgetBadge.protected:
      // Up now, but nothing will rebuild it when it fails (ID-488): worth the compact line.
      final broken = status.tunnels.where((t) => t.watchdogBroken).toList();
      if (broken.isNotEmpty) return 'wgc${broken.first.slot} watchdog broken · open the app';
      final pinned = status.tunnels.fold<int>(0, (sum, t) => sum + t.pinnedDeviceNames.length);
      return '${_pluralTunnels(status.tunnels.length)} up · ${_pluralPinned(pinned)}';
    case WidgetBadge.tunnelDown:
      // The default connection first when it is one of those down: it takes every unpinned device with it (ID-844).
      final notAnswering = status.tunnels.where((t) => !t.answering);
      final down = notAnswering.where((t) => t.isDefault).firstOrNull ?? notAnswering.first;
      return _downCompact(down, status.guardedOfflineDeviceNames.length);
    case WidgetBadge.notChecked:
      return 'No tunnel configured yet';
  }
}

/// Why a refresh left the tunnel rows as they were. Each has its own footer text, because each
/// asks something different of the person reading it: [unreachable] usually just means "not at
/// home", [needsApp] will not fix itself until the app is opened, and [error] is a fault.
enum WidgetAttemptFailure {
  /// Tried, and could not reach the router or get an answer from it.
  unreachable,

  /// Did not try: the app has to be opened first - no router address or login to use the key
  /// with, or no recorded host key to check the router against.
  needsApp,

  /// Something failed that is neither of those, such as the phone's key store.
  error,
}

/// The footer for one refresh that left the tunnel rows as they were. Silent to the user in the
/// sense that matters - no notification, nothing to dismiss - but not invisible, which is
/// different and was the mistake: a refresh that failed left no trace anywhere, so "it tried and
/// could not reach the router" and "it never tried at all" looked identical on the phone and
/// neither could be told from the other (2026-10-12). The last good reading is kept and still
/// shown above this.
String lastAttemptText(DateTime attemptedAt, [WidgetAttemptFailure why = WidgetAttemptFailure.unreachable]) {
  final at = '${_two(attemptedAt.hour)}:${_two(attemptedAt.minute)}';
  switch (why) {
    case WidgetAttemptFailure.unreachable:
      return 'Could not reach the router at $at';
    case WidgetAttemptFailure.needsApp:
      return 'Could not refresh at $at: open the app';
    case WidgetAttemptFailure.error:
      return 'Refresh failed at $at';
  }
}

/// The whole footer after a failed attempt: whatever [previous] said about the last good reading,
/// then the attempt. Only the part before the first ' · ' is kept, so a run of failures replaces
/// the attempt rather than piling them up.
String attemptFailedFooter(String previous, DateTime attemptedAt, [WidgetAttemptFailure why = WidgetAttemptFailure.unreachable]) {
  final kept = previous.split(' · ').first.trim();
  final attempt = lastAttemptText(attemptedAt, why);
  return kept.isEmpty ? attempt : '$kept · ${attempt[0].toLowerCase()}${attempt.substring(1)}';
}

/// The keys and values both widgets read, from [status] and [now] (the device clock, passed in
/// for the same reason [buildWidgetStatus] takes [WidgetStatus.checkedAt] rather than reading it
/// itself). [canRefresh] is false until ID-376's key exists (a later slice) - until then the
/// refresh button is shown, but plain, matching the mock-up's two footer styles.
///
/// Keys are written as plain strings here, deliberately not read from WidgetKeys.kt - that file
/// is Kotlin, out of reach from Dart, and is the thing this function's keys are tested against.
Map<String, Object> buildWidgetData(WidgetStatus status, {required DateTime now, bool canRefresh = false}) {
  String badgeName() {
    switch (status.badge) {
      case WidgetBadge.protected:
        return 'protected';
      case WidgetBadge.tunnelDown:
        return 'down';
      case WidgetBadge.notChecked:
        return 'unchecked';
    }
  }

  // Only "answering" and "down" ever come from here - "unchecked" (the dim dot) is Kotlin's own
  // default for a row with no data at all, below [WidgetStatus.tunnels]'s actual length.
  String stateOf(WidgetTunnelInfo t) => t.answering ? 'answering' : 'down';

  final more = status.tunnels.length - 2;
  final moreTunnels = more == 1 ? 'tunnel' : 'tunnels';
  final data = <String, Object>{
    'badge': badgeName(),
    'down_count': status.tunnels.where((t) => !t.answering).length,
    'tunnel_count': status.tunnels.length,
    // The one free line under the rows: the tunnels not shown, then any device whose VPN is gone.
    'overflow_text': [
      if (more > 0) '+$more more $moreTunnels',
      if (status.deletedVpnDeviceNames.isNotEmpty) _deletedVpnLine(status.deletedVpnDeviceNames),
    ].join(' · '),
    'last_checked_text': _lastCheckedText(status.checkedAt, now),
    'can_refresh': canRefresh,
    'compact_badge_text': _compactBadgeText(status),
    'compact_detail_text': _compactDetailText(status),
  };

  void writeRow(int n, WidgetTunnelInfo? t) {
    data['tunnel${n}_region'] = t?.region ?? '';
    // The slot, so each widget can draw the row in the slot's colour, as the app does (ID-516). 0 for no row.
    data['tunnel${n}_slot'] = t?.slot ?? 0;
    data['tunnel${n}_detail'] = t == null ? '' : _tunnelDetail(t);
    data['tunnel${n}_guard'] = t == null ? '' : _guardLine(t);
    data['tunnel${n}_state'] = t == null ? 'unchecked' : stateOf(t);
  }

  writeRow(1, status.tunnels.isNotEmpty ? status.tunnels[0] : null);
  writeRow(2, status.tunnels.length > 1 ? status.tunnels[1] : null);

  return data;
}

/// Writes [data] to both widgets' SharedPreferences and asks Android to redraw them. Nothing here
/// is tested - there is no widget to read it without a real home screen - see [buildWidgetData]
/// for the half that is.
Future<void> pushWidgetStatus(WidgetStatus status, {required DateTime now, bool canRefresh = false}) async {
  final data = buildWidgetData(status, now: now, canRefresh: canRefresh);
  await HomeWidget.setAppGroupId(kWidgetAppGroup);
  for (final entry in data.entries) {
    final value = entry.value;
    if (value is String) {
      await HomeWidget.saveWidgetData<String>(entry.key, value);
    } else if (value is int) {
      await HomeWidget.saveWidgetData<int>(entry.key, value);
    } else if (value is bool) {
      await HomeWidget.saveWidgetData<bool>(entry.key, value);
    }
  }
  await _redrawWidgets();
}

/// Records that a refresh ran at [attemptedAt] and could not reach the router, **without touching
/// the tunnel rows**: the last good reading is still the best thing to show, it is simply not new.
/// The footer keeps whatever it said about that reading and gains the failed attempt after it, so
/// the two can be told apart at a glance.
///
/// Untested for the same reason as [pushWidgetStatus] - there is no widget to read it without a
/// real home screen. The text it composes is [attemptFailedFooter], which is tested.
Future<void> pushWidgetAttemptFailed(DateTime attemptedAt, [WidgetAttemptFailure why = WidgetAttemptFailure.unreachable]) async {
  await HomeWidget.setAppGroupId(kWidgetAppGroup);
  final previous = (await HomeWidget.getWidgetData<String>('last_checked_text')) ?? '';
  await HomeWidget.saveWidgetData<String>('last_checked_text', attemptFailedFooter(previous, attemptedAt, why));
  await _redrawWidgets();
}
