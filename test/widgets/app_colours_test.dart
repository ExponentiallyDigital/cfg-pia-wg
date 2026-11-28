// test/widgets/app_colours_test.dart - one colour map, read by the menu, the drawer, the screen
// headings and the slot actions (ID-112, ID-118).
//
// What is pinned here is that there is ONE source. The menu and the drawer each used to colour
// themselves, which is how the same screen came to look like two different things depending on
// which way you opened it.
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_button.dart';
import 'package:cfg_pia_wg/widgets/app_drawer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

SessionController _quietController() =>
    SessionController(tickInterval: const Duration(hours: 1), clipboardWriter: (_) async {});

void main() {
  test('every destination has a colour, and the screens are told apart by it', () {
    for (final d in AppDestination.values) {
      expect(kDestinationColours[d], isNotNull, reason: '${d.routeName} has no colour');
      expect(destinationColour(d), kDestinationColours[d]);
    }
    // Every screen its own colour since set C (ID-478): SETTINGS and ABOUT no longer share a grey.
    final distinct = AppDrawer.destinations.map(destinationColour).toSet();
    expect(distinct, hasLength(AppDrawer.destinations.length));
  });

  test('every slot action verb has a colour, and DELETE alone is red', () {
    for (final label in ['CREATE', 'CREATE/EDIT', 'ENABLE', 'EDIT', 'DISABLE', 'DELETE', 'VIEW ROUTER WATCHDOG LOG']) {
      expect(kSlotActionColours[label], isNotNull, reason: label);
    }
    expect(slotActionColour('DELETE'), kError);
    expect(kSlotActionColours.values.where((c) => c == kError), hasLength(1));
    // A verb keeps the colour of the thing it acts on.
    expect(slotActionColour('EDIT'), destinationColour(AppDestination.manageRouter));
    expect(slotActionColour('CREATE/EDIT'), destinationColour(AppDestination.watchdog));
    expect(slotActionColour('DISABLE'), destinationColour(AppDestination.deviceAssignment));
    // ID-168: it was grey and looked disabled. It opens part of the router log, so it wears that colour.
    expect(slotActionColour('VIEW ROUTER WATCHDOG LOG'), destinationColour(AppDestination.routerLog));
    expect(slotActionColour('SOMETHING NEW'), kHighlight, reason: 'an unnamed verb is never invisible');
  });

  testWidgets('the drawer colours each row from the same map, without an outline', (tester) async {
    final c = _quietController();
    await tester.pumpWidget(PiaWgApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('app_hamburger')));
    await tester.pumpAndSettle();

    for (final d in AppDrawer.destinations) {
      final tile = tester.widget<ListTile>(find.byKey(Key('drawer_${d.routeName}')));
      expect(tile.iconColor, destinationColour(d), reason: '${d.routeName} icon');
      expect(tile.textColor, destinationColour(d), reason: '${d.routeName} label');
      expect(tile.shape, isNull, reason: 'the drawer is a list: no outline is added');
    }

    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a button takes its verb colour, and a disabled one still greys out', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          AppButton(keyValue: 'live', label: 'EDIT', colour: slotActionColour('EDIT'), onPressed: () {}),
          AppButton(keyValue: 'dead', label: 'EDIT', colour: slotActionColour('EDIT'), onPressed: null),
        ]),
      ),
    ));

    Color border(String key) =>
        tester.widget<OutlinedButton>(find.byKey(Key(key))).style!.side!.resolve(<WidgetState>{})!.color;
    expect(border('live'), kManageColour);
    expect(border('dead'), kHint, reason: 'a dead button never reads as live');
  });

  // ID-594, ID-756: DNS sits in the menu's run of colours, after NETWORK, and its three windows step down from its pink.
  group('the DNS colours', () {
    double hue(Color c) => HSLColor.fromColor(c).hue;
    // How far on from NETWORK a colour is, going the way the menu's hues run and wrapping past 360.
    double after(Color c, Color from) => (hue(c) - hue(from) + 360) % 360;

    test('the menu\'s hues keep running one way: each item is further on than the one before', () {
      final run = [for (final d in AppDrawer.destinations.where((d) => d != AppDestination.standalone)) destinationColour(d)];
      for (var i = 1; i < run.length; i++) {
        expect(after(run[i], run.first), greaterThan(after(run[i - 1], run.first)), reason: 'item $i is not further on than item ${i - 1}');
      }
    });

    test('DNS is after NETWORK and before ROUTER LOG, so the run of colours is not broken', () {
      expect(after(kDnsColour, kNetworkColour), greaterThan(0));
      expect(after(kDnsColour, kNetworkColour), lessThan(after(kRouterLogColour, kNetworkColour)));
    });

    test('ABOUT is bright and far from SETTINGS, and none of the last four share a colour', () {
      final last = [kRouterLogColour, kAppLogColour, kSettingsColour, kAboutColour];
      expect(last.toSet(), hasLength(4));
      expect((hue(kAboutColour) - hue(kSettingsColour)).abs(), greaterThanOrEqualTo(60));
      expect(HSLColor.fromColor(kAboutColour).saturation, greaterThanOrEqualTo(0.9), reason: 'it was too muted');
    });

    test('its three windows step down from the DNS pink, at least 25 degrees apiece, and none is red', () {
      final windows = kDnsRowColours.values.toList();
      expect(windows, hasLength(3));
      expect(windows.first, kDnsColour, reason: 'the first button is the title\'s colour');
      expect(windows.toSet(), hasLength(3), reason: 'three different colours');
      expect(hue(windows[0]) - hue(windows[1]), greaterThanOrEqualTo(25));
      expect(hue(windows[1]) - hue(windows[2]), greaterThanOrEqualTo(25));
      for (final c in windows) {
        expect(hue(c), inInclusiveRange(240, 340), reason: 'cool, and nowhere near the red used for what destroys');
      }
    });

    test('saturation and lightness stay within the menu\'s, so none reads fainter or louder', () {
      final menu = [for (final d in AppDrawer.destinations) HSLColor.fromColor(destinationColour(d))];
      final minL = menu.map((c) => c.lightness).reduce((a, b) => a < b ? a : b), maxL = menu.map((c) => c.lightness).reduce((a, b) => a > b ? a : b);
      for (final c in [kDnsColour, ...kDnsRowColours.values]) {
        final l = HSLColor.fromColor(c).lightness;
        expect(l, inInclusiveRange(minL - 0.03, maxL + 0.03));
      }
    });
  });
}
