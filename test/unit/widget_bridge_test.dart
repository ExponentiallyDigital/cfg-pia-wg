// test/unit/widget_bridge_test.dart - buildWidgetData as pure data, no plugin, no device (ID-376).
//
// The keys asserted here must match android/.../widget/WidgetKeys.kt exactly - that file has no
// Dart equivalent to import, so each one is checked by its literal string, with a comment back to
// the Kotlin constant it stands in for.
import 'package:cfg_pia_wg/widget_bridge.dart';
import 'package:cfg_pia_wg/widget_status.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime kNow = DateTime.utc(2026, 10, 12, 12, 0, 0);

WidgetTunnelInfo tunnel({
  required int slot,
  required String region,
  bool up = true,
  int? handshakeAgeSeconds = 0,
  List<String> pinned = const [],
}) =>
    WidgetTunnelInfo(slot: slot, region: region, up: up, handshakeAgeSeconds: handshakeAgeSeconds, pinnedDeviceNames: pinned);

void main() {
  // ID-606: both widgets draw these two lines as plain text, so naming a held device needs no
  // change to the Kotlin or the Swift.
  group('a device pinned to a deleted VPN', () {
    WidgetStatus status(List<String> names, {int tunnels = 2}) => WidgetStatus(
          tunnels: [
            for (var i = 0; i < tunnels; i++) tunnel(slot: 5 - i, region: 'Region $i'),
          ],
          deletedVpnDeviceNames: names,
          checkedAt: kNow,
        );

    test('is named under the tunnel rows and in the compact widget', () {
      final data = buildWidgetData(status(['TABLET']), now: kNow);
      expect(data['overflow_text'], 'TABLET offline: its VPN was deleted'); // WidgetKeys.OVERFLOW_TEXT
      expect(data['compact_detail_text'], 'TABLET offline · its VPN was deleted'); // WidgetKeys.COMPACT_DETAIL_TEXT
      expect(data['badge'], 'protected', reason: 'no tunnel is down; the device is held, not leaking');
    });

    test('two share a line, and follow the count of tunnels not shown', () {
      final data = buildWidgetData(status(['TABLET', 'PHONE'], tunnels: 3), now: kNow);
      expect(data['overflow_text'], '+1 more tunnel · TABLET, PHONE offline: their VPN was deleted');
      expect(data['compact_detail_text'], '2 devices offline · their VPN was deleted');
    });

    test('nothing is added when there is none', () {
      final data = buildWidgetData(status(const []), now: kNow);
      expect(data['overflow_text'], '');
      expect(data['compact_detail_text'], '2 tunnels up · 0 assigned');
    });
  });

  // ID-488: on 2026-10-29 wgc5's watchdog was cut short and nothing anywhere said so for a day.
  group('a broken watchdog', () {
    test('is named on its tunnel row and in the compact widget, though the tunnel is up', () {
      final status = WidgetStatus(
        tunnels: [
          tunnel(slot: 1, region: 'Auckland, New Zealand'),
          WidgetTunnelInfo(slot: 5, region: 'Melbourne, Australia', up: true, handshakeAgeSeconds: 0, watchdogBroken: true),
        ],
        checkedAt: kNow,
      );
      final data = buildWidgetData(status, now: kNow);
      expect(data['badge'], 'protected', reason: 'the tunnel is up; the watchdog is what is broken');
      expect(data['tunnel2_detail'], 'wgc5 · up · 0 assigned · watchdog broken');
      expect(data['tunnel1_detail'], 'wgc1 · up · 0 assigned');
      expect(data['compact_detail_text'], 'wgc5 watchdog broken · open the app');
    });
  });

  group('buildWidgetData', () {
    test('every tunnel answering: protected, both rows filled, nobody held offline', () {
      final status = WidgetStatus(
        tunnels: [
          tunnel(slot: 5, region: 'Melbourne, Australia', pinned: ['TABLET']),
          tunnel(slot: 1, region: 'Auckland, New Zealand', pinned: ['LAPTOP', 'PHONE']),
        ],
        checkedAt: kNow,
      );
      final data = buildWidgetData(status, now: kNow);

      expect(data['badge'], 'protected'); // WidgetKeys.BADGE
      expect(data['down_count'], 0); // WidgetKeys.DOWN_COUNT
      expect(data['tunnel_count'], 2); // WidgetKeys.TUNNEL_COUNT
      expect(data['overflow_text'], ''); // WidgetKeys.OVERFLOW_TEXT

      expect(data['tunnel1_region'], 'Melbourne, Australia'); // WidgetKeys.T1_REGION
      // ID-587: an answering tunnel's row names what is pinned to it, as DEVICES names them.
      expect(data['tunnel1_detail'], 'wgc5 · up · TABLET'); // WidgetKeys.T1_DETAIL
      expect(data['tunnel1_guard'], ''); // WidgetKeys.T1_GUARD - answering, nobody held back
      expect(data['tunnel1_state'], 'answering'); // WidgetKeys.T1_STATE

      expect(data['tunnel2_region'], 'Auckland, New Zealand');
      expect(data['tunnel2_detail'], 'wgc1 · up · LAPTOP, PHONE');
      expect(data['tunnel2_state'], 'answering');
      // Each row's slot, for its colour (ID-516): wgc5 then wgc1.
      expect(data['tunnel1_slot'], 5); // WidgetKeys.T1_SLOT
      expect(data['tunnel2_slot'], 1); // WidgetKeys.T2_SLOT

      expect(data['compact_badge_text'], 'Protected'); // WidgetKeys.COMPACT_BADGE_TEXT
      expect(data['compact_detail_text'], '2 tunnels up · 3 assigned'); // WidgetKeys.COMPACT_DETAIL_TEXT
    });

    test('one tunnel down: names who it is holding offline, in both rows and the compact line', () {
      final status = WidgetStatus(
        tunnels: [
          tunnel(slot: 5, region: 'Melbourne, Australia', pinned: ['TABLET']),
          tunnel(slot: 1, region: 'Auckland, New Zealand', up: false, handshakeAgeSeconds: null, pinned: ['DESKTOP']),
        ],
        guardedOfflineDeviceNames: const ['DESKTOP'],
        checkedAt: kNow,
      );
      final data = buildWidgetData(status, now: kNow);

      expect(data['badge'], 'down');
      expect(data['down_count'], 1);
      expect(data['tunnel2_detail'], 'wgc1 · down · 1 assigned', reason: 'the guard line below names them; not twice');
      expect(data['tunnel2_guard'], 'DESKTOP kept offline by the guard');
      expect(data['tunnel2_state'], 'down');
      expect(data['tunnel1_guard'], ''); // tunnel 1 is answering - nobody named against it

      expect(data['compact_badge_text'], '1 tunnel down');
      expect(data['compact_detail_text'], 'wgc1 down · guard holding 1 device offline');
    });

    // ID-844: on 2026-12-12 wgc5, the default connection, was up and not answering after PIA rotated its credentials. Nothing
    // was pinned to it, so the compact widget would have said "guard holding 0 devices offline" while every unpinned
    // device had no internet, and the row "0 pinned".
    group('the default connection', () {
      WidgetStatus withDefault({required bool up, List<String> pinned = const [], List<String> held = const []}) => WidgetStatus(
            tunnels: [
              tunnel(slot: 1, region: 'pia-nz', pinned: ['TABLET']),
              WidgetTunnelInfo(
                  slot: 5, region: 'pia-aus_melbourne', up: up, handshakeAgeSeconds: up ? 1000 : null, pinnedDeviceNames: pinned, isDefault: true),
            ],
            guardedOfflineDeviceNames: held,
            checkedAt: kNow,
          );

      test('up and not answering: every device not pinned elsewhere is offline, and its row says what it is', () {
        final data = buildWidgetData(withDefault(up: true), now: kNow);
        expect(data['compact_detail_text'], 'wgc5 down · the default connection: devices not assigned elsewhere are offline');
        expect(data['tunnel2_detail'], 'wgc5 · not answering · default connection · 0 assigned');
        expect(data['tunnel1_detail'], 'wgc1 · up · TABLET', reason: 'only the default says so');
      });

      test('switched off: its rule goes with it, so they use the internet without the VPN', () {
        final data = buildWidgetData(withDefault(up: false), now: kNow);
        expect(data['compact_detail_text'],
            'wgc5 down · the default connection: devices not assigned elsewhere use the Internet without the VPN');
        expect(data['tunnel2_detail'], 'wgc5 · down · default connection · 0 assigned');
      });

      test('another tunnel down with nothing held gives no count of nobody', () {
        final status = WidgetStatus(
          tunnels: [tunnel(slot: 1, region: 'pia-nz', up: false, handshakeAgeSeconds: null), tunnel(slot: 5, region: 'pia-aus_melbourne')],
          checkedAt: kNow,
        );
        expect(buildWidgetData(status, now: kNow)['compact_detail_text'], 'wgc1 down');
      });

      test('the guard line: a tunnel up and not answering is what keeps them offline, not the guard', () {
        final notAnswering = WidgetStatus(
          tunnels: [tunnel(slot: 1, region: 'pia-nz', handshakeAgeSeconds: 1000, pinned: ['TABLET'])],
          guardedOfflineDeviceNames: const ['TABLET'],
          checkedAt: kNow,
        );
        expect(buildWidgetData(notAnswering, now: kNow)['tunnel1_guard'], 'TABLET offline until wgc1 answers');
      });
    });

    test('two devices held offline by the same tunnel are both named, joined', () {
      final status = WidgetStatus(
        tunnels: [
          tunnel(slot: 1, region: 'Auckland, New Zealand', up: false, handshakeAgeSeconds: null, pinned: ['DESKTOP', 'LAPTOP'])
        ],
        guardedOfflineDeviceNames: const ['DESKTOP', 'LAPTOP'],
        checkedAt: kNow,
      );
      final data = buildWidgetData(status, now: kNow);

      expect(data['tunnel1_guard'], 'DESKTOP, LAPTOP kept offline by the guard');
      expect(data['compact_detail_text'], 'wgc1 down · guard holding 2 devices offline');
    });

    test('nothing configured: not checked, both rows empty, no credit given to a non-existent tunnel', () {
      final status = WidgetStatus(tunnels: const [], checkedAt: kNow);
      final data = buildWidgetData(status, now: kNow);

      expect(data['badge'], 'unchecked');
      expect(data['tunnel_count'], 0);
      expect(data['tunnel1_region'], '');
      expect(data['tunnel1_state'], 'unchecked');
      expect(data['tunnel2_state'], 'unchecked');
      expect(data['compact_badge_text'], 'Not checked');
      expect(data['compact_detail_text'], 'No tunnel configured yet');
    });

    test('a third configured tunnel is folded into the overflow line, not a third row', () {
      final status = WidgetStatus(
        tunnels: [
          tunnel(slot: 1, region: 'A'),
          tunnel(slot: 2, region: 'B'),
          tunnel(slot: 3, region: 'C'),
        ],
        checkedAt: kNow,
      );
      final data = buildWidgetData(status, now: kNow);

      expect(data['tunnel_count'], 3);
      expect(data['overflow_text'], '+1 more tunnel');
    });

    test('four configured tunnels pluralise the overflow line', () {
      final status = WidgetStatus(
        tunnels: [for (var s = 1; s <= 4; s++) tunnel(slot: s, region: 'Region $s')],
        checkedAt: kNow,
      );
      final data = buildWidgetData(status, now: kNow);

      expect(data['overflow_text'], '+2 more tunnels');
    });

    // The footer is a CLOCK TIME, not an age. It is baked in when the data is pushed and nothing
    // redraws it until the next push, so an age would go on saying "just now" for ever once the
    // refresh stopped - seen on a real phone, 2026-10-12, beside a reading ten minutes stale.
    // ID-1270: REMOVE left the region and device names in the widget's storage.
    test('what REMOVE leaves names every key there is, deletes what the router said, and says Not checked', () {
      final cleared = clearedWidgetData();
      final full = buildWidgetData(
          WidgetStatus(tunnels: [tunnel(slot: 1, region: 'Oslo', pinned: ['TABLET'])], checkedAt: kNow), now: kNow);
      expect(cleared.keys.toSet(), full.keys.toSet());
      expect({for (final e in cleared.entries) if (e.value != null) e.key: e.value},
          {'badge': 'unchecked', 'compact_badge_text': 'Not checked', 'refresh_label': full['refresh_label']});
    });

    group('last_checked_text', () {
      test('a fresh reading gives the time it was taken, which cannot go stale', () {
        final data = buildWidgetData(WidgetStatus(tunnels: const [], checkedAt: kNow), now: kNow);
        expect(data['last_checked_text'], 'Router checked 12:00');
      });

      test('minutes old is still just the time - no "N min ago" to rot', () {
        final data = buildWidgetData(
          WidgetStatus(tunnels: const [], checkedAt: kNow.subtract(const Duration(minutes: 5))),
          now: kNow,
        );
        expect(data['last_checked_text'], 'Router checked 11:55');
      });

      test('single-digit hours and minutes are padded', () {
        final data = buildWidgetData(
          WidgetStatus(tunnels: const [], checkedAt: DateTime.utc(2026, 10, 12, 9, 5)),
          now: DateTime.utc(2026, 10, 12, 9, 5),
        );
        expect(data['last_checked_text'], 'Router checked 09:05');
      });

      test('already an hour old when pushed says so, and that sentence stays true', () {
        final data = buildWidgetData(
          WidgetStatus(tunnels: const [], checkedAt: kNow.subtract(const Duration(hours: 3))),
          now: kNow,
        );
        expect(data['last_checked_text'], 'Not reached since 09:00 · tap to check');
      });

      test('days ago', () {
        final data = buildWidgetData(
          WidgetStatus(tunnels: const [], checkedAt: kNow.subtract(const Duration(days: 2))),
          now: kNow,
        );
        expect(data['last_checked_text'], 'Not reached for 2 d · tap to check');
      });
    });

    group('lastAttemptText', () {
      test('names the time the attempt failed, so "tried and failed" is not "never tried"', () {
        expect(lastAttemptText(DateTime.utc(2026, 10, 12, 19, 45)), 'Could not reach the router at 19:45');
      });

      test('padded the same way as the checked line', () {
        expect(lastAttemptText(DateTime.utc(2026, 10, 12, 7, 4)), 'Could not reach the router at 07:04');
      });

      test('a refresh that needs the app says so - it will not fix itself by waiting', () {
        expect(
            lastAttemptText(DateTime.utc(2026, 10, 12, 20, 1), WidgetAttemptFailure.needsApp), 'Could not refresh at 20:01: open the app');
      });

      test('a fault is not dressed up as being away from home', () {
        expect(lastAttemptText(DateTime.utc(2026, 10, 12, 20, 1), WidgetAttemptFailure.error), 'Refresh failed at 20:01');
      });
    });

    group('attemptFailedFooter', () {
      final at = DateTime.utc(2026, 10, 12, 20, 1);

      test('keeps what the footer said about the last good reading, then the attempt', () {
        expect(attemptFailedFooter('Router checked 19:54', at), 'Router checked 19:54 · could not reach the router at 20:01');
      });

      test('a second failure replaces the first rather than piling up', () {
        final once = attemptFailedFooter('Router checked 19:54', at);
        expect(
          attemptFailedFooter(once, DateTime.utc(2026, 10, 12, 20, 16), WidgetAttemptFailure.needsApp),
          'Router checked 19:54 · could not refresh at 20:16: open the app',
        );
      });

      test('drops the old "tap to check" hint, which the attempt has just answered', () {
        expect(
          attemptFailedFooter('Not reached since 18:00 · tap to check', at),
          'Not reached since 18:00 · could not reach the router at 20:01',
        );
      });

      test('with nothing to keep, the attempt stands alone and keeps its capital', () {
        expect(attemptFailedFooter('', at, WidgetAttemptFailure.error), 'Refresh failed at 20:01');
      });
    });

    test('can_refresh defaults to false - no key exists until a later slice', () {
      final data = buildWidgetData(WidgetStatus(tunnels: const [], checkedAt: kNow), now: kNow);
      expect(data['can_refresh'], false); // WidgetKeys.CAN_REFRESH
    });

    test('can_refresh true is passed straight through', () {
      final data = buildWidgetData(WidgetStatus(tunnels: const [], checkedAt: kNow), now: kNow, canRefresh: true);
      expect(data['can_refresh'], true);
    });
  });
}
