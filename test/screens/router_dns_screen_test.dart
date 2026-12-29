// test/screens/router_dns_screen_test.dart - the two DNS windows on the router's name lookups (ID-194), opened from DNS (ID-594).
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/device_assignment.dart' show kDeviceSourcesCommand, kSourceSeparator;
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/widgets/common_fields.dart' show SlotBadge;
import 'package:cfg_pia_wg/screens/router_dns_screen.dart';
import 'package:cfg_pia_wg/screens/dns_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_scaffold.dart' show ScreenHeading;
import 'package:cfg_pia_wg/widgets/slot_text.dart' show kSlotLabelPattern, slotOf;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../router_dns_fixtures.dart';
import '../watchdog_test_utils.dart';

/// A router answering each command the two windows send with the captured output.
String _router(String cmd) {
  // The files command asks pidof too, so its marker is looked for first.
  if (cmd.contains('@@FILE')) return kFilesFixture;
  if (cmd.contains('pidof')) return kFactsFixture;
  if (cmd.contains('nslookup')) return '@@CHECK a\n$kNslookupOkFixture\n@@CHECK b\n$kNslookupOkFixture';
  if (cmd.contains('@@RESOLV')) return kRoutingFixture;
  if (cmd == kDeviceSourcesCommand) return '';
  return '';
}

SessionController _connected({List<String>? copied}) => SessionController(
      tickInterval: const Duration(hours: 1),
      clipboardWriter: (t) async => copied?.add(t),
    )
      ..routerIp = '192.168.1.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'pw'
      ..routerConnected = true;

Future<void> _pumpDns(WidgetTester tester, SessionController c, {String Function(String)? router}) async {
  addTearDown(c.dispose);
  // SessionScope above the navigator, as production has it, so the window DNS pushes can see it.
  await tester.pumpWidget(SessionScope(
    controller: c,
    child: MaterialApp(
      home: Scaffold(
        body: DnsScreen(
            testClientFactory: (_, _, _) async => RecordingSSHClient(responder: router ?? _router)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

/// Selects everything in the open window with Ctrl+A, copies it with Ctrl+C, and returns what reached
/// the clipboard. [inside] is a piece of text in the selectable area, to give it the keyboard.
Future<String?> _selectAllAndCopy(WidgetTester tester, String inside) async {
  String? clipboard;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  await tester.tap(find.textContaining(inside).first);
  await tester.pump();
  await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await tester.pumpAndSettle();
  return clipboard;
}

/// [_router] on Merlin, whose `/etc/resolv.conf` names [resolver].
String Function(String) _merlin(String resolver) => (cmd) {
      if (cmd.contains('@@FW')) return '@@FW\nmerlin\n@@RULES 1\n\n@@LAN\n192.168.1.1\n255.255.255.0\n';
      if (cmd.contains('@@FILE')) return '${kFilesFixture.split('@@FILE /etc/resolv.conf').first}@@FILE /etc/resolv.conf 02:04\nnameserver $resolver';
      return _router(cmd);
    };

void main() {
  // ID-1306: lines written for stock were shown on Merlin too, where they don't hold (measured in November 2026).
  group('DNS STATUS on each firmware', () {
    const start = "Live check: looks up example.com through the router's own resolvers, security.cloudflare-dns.com (1.1.1.2, 1.0.0.2)";
    const stockRole = "The router's own lookups: your DNS Server setting, then the router's encrypted forwarder (stubby) when DNS-over-TLS is on.";
    const cache = "Where the router's own lookups go: to the router's DNS (dnsmasq), set up by the files above.";
    const servers = "Where the router's own lookups go: to these servers.";
    for (final (what, router, ending, role) in [
      ('stock', _router, ', the way your devices do.', stockRole),
      ('Merlin, asking its own DNS', _merlin('127.0.0.1'), ". Devices that use a tunnel ask that tunnel's DNS server instead.", cache),
      ('Merlin, asking other servers', _merlin('1.1.1.2'), ". Devices that use a tunnel ask that tunnel's DNS server instead.", servers),
    ]) {
      testWidgets(what, (tester) async {
        await _pumpDns(tester, _connected(), router: router);
        await _open(tester, 'dns_resolver_status');
        String plain(String s) => s.replaceAll(RegExp('[\u2066-\u2069\u200e\u200f]'), '');
        final all = [for (final t in tester.widgetList<Text>(find.byType(Text))) plain(t.data ?? t.textSpan!.toPlainText())];
        expect(all, contains('$start$ending'));
        for (final r in [stockRole, cache, servers]) {
          expect(all.any((t) => t.contains(r)), r == role, reason: r);
        }
      });
    }

    // ID-1316: the name was in the sentence's own white, though the logs and DNS PATHS give each slot its colour.
    testWidgets("the first sentence has the slot's name in its slot's colour, and the rest as it was", (tester) async {
      const routes = '1.1.1.2 1.1.1.2 dev wgc1 src 10.0.0.2\n1.0.0.2 1.0.0.2 dev wgc1 src 10.0.0.2\n';
      await _pumpDns(tester, _connected(), router: (cmd) {
        final said = _router(cmd);
        return cmd.contains('@@RESOLV') ? said.replaceFirst('@@ROUTES\n', '@@ROUTES\n$routes') : said;
      });
      await _open(tester, 'dns_resolver_status');
      final lead = tester.widgetList<Text>(find.byType(Text)).singleWhere((t) => (t.textSpan?.toPlainText() ?? '').contains('Its own lookups go through'));
      final colours = <String, Color?>{};
      lead.textSpan!.visitChildren((s) {
        if (s is TextSpan && s.text != null) colours[s.text!] = s.style?.color;
        return true;
      });
      expect(lead.style?.color, kText);
      final slot = colours.keys.singleWhere((t) => t.startsWith('wgc1:'));
      expect(colours[slot], slotColour(1));
      expect(colours.entries.where((e) => e.key != slot).map((e) => e.value), everyElement(isNull), reason: 'the rest takes the line\'s own colour');
    });

    testWidgets('Merlin with no resolver read has a sentence of its own', (tester) async {
      await _pumpDns(tester, _connected(), router: (cmd) => cmd.contains('pidof') ? '@@dnsmasq 4754\n@@NVRAM\n' : _merlin('127.0.0.1')(cmd));
      await _open(tester, 'dns_resolver_status');
      expect(find.textContaining("through the router's own resolvers. Devices that use a tunnel", findRichText: true), findsOneWidget);
    });
  });

  group('DNS', () {
    testWidgets('three buttons, each with a line under it, in its own colour and with icons used nowhere else', (tester) async {
      await _pumpDns(tester, _connected());
      final options = tester.getTopLeft(find.byKey(const Key('dns_options'))).dy;
      final resolver = tester.getTopLeft(find.byKey(const Key('dns_resolver_status'))).dy;
      final routing = tester.getTopLeft(find.byKey(const Key('dns_routing'))).dy;
      expect(options < resolver && resolver < routing, isTrue);
      expect(find.byIcon(Icons.tune), findsOneWidget);
      expect(find.byIcon(Icons.troubleshoot_outlined), findsOneWidget);
      expect(find.byIcon(Icons.alt_route_outlined), findsOneWidget);
      final label = tester.widget<Text>(find.text('DNS STATUS'));
      expect(label.style?.color, kDnsRowColours['dns_resolver_status']);
      expect(find.textContaining('Changes nothing.'), findsNWidgets(2));
      expect(find.textContaining('Saving is paid; looking is free.'), findsOneWidget);
    });
  });

  group('DNS STATUS', () {
    // Andrew, 2026-12-23: the line under each resolver still read "running" in Spanish.
    testWidgets('in Spanish, the running line is in Spanish', (tester) async {
      currentL10n = lookupAppLocalizations(const Locale('es'));
      addTearDown(() => currentL10n = englishL10n);
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');
      expect(find.textContaining('en marcha · '), findsNWidgets(2));
      expect(find.textContaining('running · '), findsNothing);
    });

    testWidgets('a heading in its button\'s colour, the live check with every address, and the files', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');

      expect(tester.widget<ScreenHeading>(find.byKey(const Key('resolver_heading'))).colour, kDnsRowColours['dns_resolver_status'],
          reason: 'the title is the colour of the button that opened it');
      expect(find.text('OK'), findsNWidgets(2));
      expect(find.textContaining('2606:4700:10::6814:179a'), findsNWidgets(2));
      expect(find.textContaining('/etc/stubby/stubby.yml'), findsOneWidget);
      expect(find.textContaining("Lists every reserved device's MAC and address: review before sharing."), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget, reason: 'every word can be selected and copied');
    });

    // Found 2026-09-27: a selection across the window joined every piece of text with nothing between,
    // "dnsmasqOK172.66.147.243" and "179arunning". COPY was fine; selecting by hand was not.
    testWidgets('selecting all and copying gives separate lines, not one run', (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');

      // Inside the selectable area, to give it the keyboard.
      await tester.tap(find.textContaining("The router's DNS (dnsmasq)").first);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();

      expect(clipboard, isNotNull, reason: 'select all and copy reached the clipboard');
      // The label and its tag on one line, as the screen shows them (ID-803), then each address on its own.
      expect(clipboard, contains("The router's DNS (dnsmasq) OK\n172.66.147.243\n104.20.23.154"));
      expect(clipboard, isNot(contains('dnsmasq)OK')));
      expect(clipboard, contains('2606:4700:10::6814:179a\nrunning · 40 ms'));
      expect(clipboard, isNot(contains('179arunning')));
      expect(clipboard, contains('/etc/hosts written 12:10'));
    });

    testWidgets('COPY copies the whole window as text', (tester) async {
      final copied = <String>[];
      await _pumpDns(tester, _connected(copied: copied));
      await _open(tester, 'dns_resolver_status');
      await tester.tap(find.byKey(const Key('resolver_copy')));
      await tester.pumpAndSettle();

      expect(copied.single, startsWith('DNS STATUS'));
      expect(copied.single, contains('nameserver 127.0.1.1'));
      // ID-1181: cleaned as the other logs' copies are, so no address of the home network goes with it.
      expect(copied.single, isNot(matches(RegExp(r'192\.168\.\d+\.\d+'))));
    });

    testWidgets('a router that cannot be read says so, rather than showing an empty window', (tester) async {
      await _pumpDns(tester, _connected(), router: (_) => throw Exception('connection reset'));
      await _open(tester, 'dns_resolver_status');

      expect(find.textContaining('connection reset'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('resolver_copy'))).onPressed, isNull,
          reason: 'nothing read, nothing to copy');
    });
  });

  group('DNS PATHS', () {
    // Found 2026-11-29: the title was teal and its button was not, so the window did not look like the button that opened it.
    testWidgets('its title is the colour of its button', (tester) async {
      await _pumpDns(tester, _connected());
      final button = tester.widget<Text>(find.text('DNS PATHS')).style?.color;
      await _open(tester, 'dns_routing');
      expect(tester.widget<ScreenHeading>(find.byKey(const Key('dns_routing_heading'))).colour, button);
      expect(button, kDnsRowColours['dns_routing']);
    });

    testWidgets('a selection copies each line with its tags, separated', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      final copied = await _selectAllAndCopy(tester, 'Only assigned devices');

      // A line and its tags on one line, as the screen shows them, then the next line on its own (ID-800).
      expect(copied, contains('Internet, encrypted (DoT)'));
      expect(copied,
          contains("Devices assigned to wgc1:pia-aus_perth → dns.quad9.net (9.9.9.9) wgc1:pia-aus_perth, plain, inside the tunnel Devices: 192.168.1.55\n"),
          reason: 'the note fits beside the tag, now that the line is shorter');
      expect(copied, contains('plain, inside the tunnel PIA and the resolver.\n'), reason: 'a key tag and what it means');
      expect(copied, isNot(contains('Internetencrypted')));
      expect(copied, isNot(contains(' ,')));
    });

    testWidgets('the answer first, then each lookup with where it goes and whether it is encrypted', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');

      expect(find.textContaining("Only assigned devices' lookups go through a tunnel."), findsOneWidget);
      expect(find.text('plain, inside the tunnel'), findsNWidgets(2), reason: 'the key, and the assigned devices');
      expect(find.text('plain, over the Internet'), findsNWidgets(3), reason: "the key, and the router's own two DNS servers");
      expect(find.text('encrypted (DoH)'), findsNWidgets(4), reason: 'the four watchdogs');
      expect(find.text('not configured'), findsOneWidget, reason: 'wgc4');
    });

    testWidgets("a slot named in a line's note takes its slot colour, as in its head (ID-561)", (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');

      // THE TUNNELS' DNS SERVERS: "used by wgc1:... and wgc5:... Rules ... through wgc5:...".
      final notes = tester
          .widgetList<RichText>(find.byType(RichText))
          .where((t) => t.text.toPlainText().startsWith('used by wgc'))
          .toList();
      expect(notes, isNotEmpty);
      final labels = <String, Color?>{};
      for (final note in notes) {
        note.text.visitChildren((span) {
          if (span is TextSpan && span.text != null && kSlotLabelPattern.hasMatch(span.text!)) {
            labels[span.text!] = span.style?.color;
          }
          return true;
        });
      }
      expect(labels, isNotEmpty, reason: 'each slot label is its own span');
      for (final e in labels.entries) {
        expect(kSlotLabelPattern.matchAsPrefix(e.key)?.end, e.key.length, reason: e.key);
        expect(e.value, slotColour(slotOf(e.key)!), reason: e.key);
      }
    });
  });

  // ID-789: the three DNS screens read as one set. DNS SETTINGS is checked in dns_options_screen_test.dart.
  group('DNS PATHS and DNS STATUS read as one set (ID-789)', () {
    // A plain Text since ID-800 took the line break off the end of each, a Text.rich where a heading is named inside it.
    TextStyle? styleOf(WidgetTester tester, Pattern text) {
      final t = tester.widget<Text>(find.textContaining(text).first);
      return t.textSpan?.style ?? t.style;
    }

    testWidgets('both open with the answer, then when the router was read, then the detail', (tester) async {
      for (final (key, lead) in [('dns_resolver_status', 'The router is answering DNS lookups.'), ('dns_routing', "Only assigned devices' lookups go through a tunnel.")]) {
        await tester.pumpWidget(const SizedBox()); // a fresh navigator, so the next window is opened from DNS again
        await _pumpDns(tester, _connected());
        await _open(tester, key);
        final top = tester.getTopLeft(find.textContaining(lead)).dy;
        final read = tester.getTopLeft(find.textContaining('read ').first).dy;
        expect(top < read, isTrue, reason: '$key: the answer is first');
        expect(styleOf(tester, lead)?.color, kText, reason: '$key: the lead sentence is white');
        expect(styleOf(tester, lead)?.fontSize, 13, reason: key);
        expect(styleOf(tester, 'read ')?.color, kHighlight, reason: '$key: explanations are the house teal');
        expect(styleOf(tester, 'read ')?.fontSize, 12, reason: '$key: at 12, as the house style has notes');
      }
    });

    testWidgets("a note under a line and a file's note are teal at 12, and a section heading is teal, bold and 12", (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');
      for (final t in ["The router's DNS (dnsmasq): how it answers", "FILES BEHIND YOUR DEVICES' LOOKUPS"]) {
        expect(styleOf(tester, t)?.color, kHighlight, reason: t);
        expect(styleOf(tester, t)?.fontSize, 12, reason: t);
      }
      expect(styleOf(tester, "FILES BEHIND YOUR DEVICES' LOOKUPS")?.fontWeight, FontWeight.w700);
      await tester.pumpWidget(const SizedBox()); // a fresh navigator, so the next window is opened from DNS again
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      expect(styleOf(tester, 'DNS-over-TLS')?.color, kHighlight);
      expect(styleOf(tester, 'DNS-over-TLS')?.fontSize, 12);
    });

    testWidgets('both name the two programs in the same words, with the program in parentheses', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');
      expect(find.textContaining("The router's DNS (dnsmasq)"), findsWidgets);
      expect(find.textContaining("The router's encrypted forwarder (stubby)"), findsWidgets);
      await tester.pumpWidget(const SizedBox()); // a fresh navigator, so the next window is opened from DNS again
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      expect(find.textContaining("the router's DNS (dnsmasq)"), findsWidgets);
      expect(find.textContaining("The router's encrypted forwarder"), findsWidgets);
    });

    testWidgets("DNS STATUS's live check names the router's resolvers, the hostname first and the addresses in parentheses", (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');
      expect(find.textContaining('security.cloudflare-dns.com (1.1.1.2, 1.0.0.2)'), findsWidgets);
    });
  });

  // ID-786: who can see the names, said the same way on both screens, with the key and the devices assigned to the plain internet.
  group('DNS PATHS says who can see the names (ID-786)', () {
    const sep = kSourceSeparator;
    // One device, with the name the router's inventory gives it, assigned to the plain internet.
    final sources = ['', '<AA:BB:CC:00:00:01>192.168.1.9>>', '', '', '{"AA:BB:CC:00:00:01":{"name":"invented-dev","online":1}}', '', ''].join('\n$sep\n');
    String router(String cmd) {
      if (cmd == kDeviceSourcesCommand) return sources;
      if (cmd.contains('@@RESOLV')) return kRoutingFixture.replaceFirst('<1>192.168.1.55>>9>', '<1>192.168.1.55>>9><1>192.168.1.9>>0>');
      return _router(cmd);
    }

    testWidgets('a device assigned to the plain internet is named on its own line', (tester) async {
      await _pumpDns(tester, _connected(), router: router);
      await _open(tester, 'dns_routing');
      expect(find.textContaining('Devices assigned to your internet connection'), findsOneWidget);
      expect(find.textContaining('Devices: invented-dev'), findsOneWidget);
      expect(find.textContaining('Their other traffic leaves by your internet connection.'), findsOneWidget);
      expect(find.textContaining('All other devices'), findsOneWidget);
    });

    testWidgets('the key shows the three tags, and who can read the names under each', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      expect(find.text('WHO CAN SEE THE NAMES'), findsOneWidget, reason: 'a heading is its own text, with no line break after it (ID-800)');
      for (final t in ['Only the resolver.', 'PIA and the resolver.', 'Your internet provider and the resolver.', 'First tag: the path a lookup takes.', 'Second tag: who can read it.']) {
        expect(find.textContaining(t), findsOneWidget, reason: t);
      }
    });

    // Reported 2026-11-30 from the emulator: the key's tags sat at different heights from what they mean.
    testWidgets("the key's tags start at one left edge, and each is level with its explanation", (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      Offset tag(String label) => tester.getTopLeft(find.byWidgetPredicate((w) => w is SlotBadge && w.label == label).first);
      final rows = [
        ('encrypted', 'Only the resolver.'),
        ('plain, inside the tunnel', 'PIA and the resolver.'),
        ('plain, over the Internet', 'Your internet provider and the resolver.'),
      ];
      for (final (label, who) in rows) {
        expect(tag(label).dx, tag('encrypted').dx, reason: '$label starts where the first tag does');
        expect((tag(label).dy - tester.getTopLeft(find.textContaining(who)).dy).abs(), lessThan(4), reason: '$label is level with "$who"');
      }
    });

    // Reported 2026-11-30: too much space between a heading and the card under it, on DNS PATHS and DNS STATUS.
    testWidgets('a heading sits close to the card under it', (tester) async {
      for (final (key, heading, next) in [
        ('dns_routing', "YOUR DEVICES' LOOKUPS", 'Devices assigned to'),
        ('dns_resolver_status', "FILES BEHIND YOUR DEVICES' LOOKUPS", '/etc/dnsmasq.conf'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await _pumpDns(tester, _connected());
        await _open(tester, key);
        final gap = tester.getTopLeft(find.textContaining(next).first).dy - tester.getBottomLeft(find.textContaining(heading).first).dy;
        expect(gap, lessThan(16), reason: '$key: $heading to $next is $gap');
      }
    });

    testWidgets('plain inside the tunnel is the quiet grey tag, plain over the internet the amber one, encrypted the teal one', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      SlotBadge badge(String label) => tester.widgetList<SlotBadge>(find.byType(SlotBadge)).firstWhere((b) => b.label == label);
      expect((badge('plain, inside the tunnel').text, badge('plain, inside the tunnel').bg), (kMuted, kTagNeutralBg), reason: 'not a warning: it is how the firmware works');
      expect((badge('plain, over the Internet').text, badge('plain, over the Internet').bg), (kWarn, kTagPlainBg));
      expect((badge('encrypted').text, badge('encrypted').bg), (kHighlight, kTagTunnelBg));
    });
  });

  test('the two windows are named after their buttons', () {
    expect(DnsReportScreen.resolver(client: RecordingSSHClient(responder: (_) => '')).title, 'DNS STATUS');
    expect(DnsReportScreen.routing(client: RecordingSSHClient(responder: (_) => '')).title, 'DNS PATHS');
  });

  // ID-800, ID-801, ID-803, ID-804 (Andrew, 2026-12-01). Each text on these screens ended in a line break so a selection copied as
  // lines, and the break was a whole blank line at the paragraph's height, not one pixel: measured 2026-12-03, a 17-high line
  // was 34 with it. That blank line was the gap under every heading, the extra space at the foot of every card, and the
  // reason the OK tag sat low beside its label.
  group('the DNS reports\' spacing', () {
    double lineHeight(WidgetTester tester, String text) {
      final p = tester.renderObject<RenderParagraph>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith(text)).first);
      return p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: 1)).first.toRect().height;
    }

    Rect textRect(WidgetTester tester, String text) =>
        tester.getRect(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith(text)).first);

    Rect boxAround(WidgetTester tester, String text) => tester.getRect(find
        .ancestor(
            of: find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith(text)).first,
            // A card's border is 1 wide; a tag's own pill, 0.5, is not a card.
            matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).border is Border && ((w.decoration as BoxDecoration).border as Border).top.width >= 1))
        .first);

    testWidgets('a heading sits close over what it heads: at most a quarter of the old gap (ID-800)', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      const heading = 'WHO CAN SEE THE NAMES';
      final h = textRect(tester, heading);
      final gap = boxAround(tester, 'encrypted').top - (h.top + lineHeight(tester, heading));
      // ignore: avoid_print
      print('ID-800 gap: $gap; heading box ${h.height}, line ${lineHeight(tester, heading)}');
      expect(gap, lessThanOrEqualTo(29.0 / 4), reason: 'measured 29 before the fix, from the heading\'s text to the box, in this test font');
    });

    testWidgets('a card has as much space under its last line as over its first (ID-801)', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      const first = 'Devices assigned to';
      final box = boxAround(tester, first);
      final paragraphs = find.descendant(
          of: find.byWidgetPredicate((w) => w is Container && tester.getRect(find.byWidget(w)) == box), matching: find.byType(RichText));
      // From the visible characters, not the paragraphs' boxes, which held the blank line and the line's leading.
      (double, double) visible(RichText w) {
        final p = tester.renderObject<RenderParagraph>(find.byWidget(w));
        final text = w.text.toPlainText().trimRight();
        if (text.isEmpty) return (double.infinity, double.negativeInfinity);
        final boxes = p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: text.length));
        return (
          p.localToGlobal(Offset(0, boxes.map((b) => b.top).reduce((a, b) => a < b ? a : b))).dy,
          p.localToGlobal(Offset(0, boxes.map((b) => b.bottom).reduce((a, b) => a > b ? a : b))).dy,
        );
      }

      final spans = tester.widgetList<RichText>(paragraphs).map(visible).toList();
      final top = spans.map((s) => s.$1).reduce((a, b) => a < b ? a : b), bottom = spans.map((s) => s.$2).reduce((a, b) => a > b ? a : b);
      // ignore: avoid_print
      print('ID-801 top ${top - box.top} bottom ${box.bottom - bottom}');
      expect(((box.bottom - bottom) - (top - box.top)).abs(), lessThanOrEqualTo(1.5), reason: 'measured 8 over the first line and 27.7 under the last before the fix');
    });

    BoxDecoration? under(WidgetTester tester, String heading) => tester
        .widget<Container>(find.ancestor(of: find.text(heading), matching: find.byType(Container)).first)
        .decoration as BoxDecoration?;

    testWidgets('a heading over a box has no line under it, the box\'s border being there (ID-804)', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_routing');
      expect(under(tester, 'WHO CAN SEE THE NAMES'), isNull, reason: 'the key box is under it');
      expect(under(tester, "YOUR DEVICES' LOOKUPS"), isNull, reason: 'a lookup line is under it');
    });

    testWidgets('a heading over text keeps its line (ID-804)', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');
      expect(under(tester, "FILES BEHIND YOUR DEVICES' LOOKUPS")?.border, isNotNull, reason: 'a file name, text, is under it');
    });

    testWidgets('the OK tag sits level with its label, on the same line (ID-803)', (tester) async {
      await _pumpDns(tester, _connected());
      await _open(tester, 'dns_resolver_status');
      const label = "The router's DNS (dnsmasq)";
      final l = textRect(tester, label);
      final ok = tester.getRect(find.ancestor(of: find.text('OK').first, matching: find.byType(Container)).first);
      // The label is one line now, so its box is its line; before the fix the box held a blank line too, and the tag was
      // centred on both (measured 11 low).
      // ignore: avoid_print
      print('ID-803 centre offset ${ok.center.dy - l.center.dy}, ok.left ${ok.left} label.right ${l.right}');
      expect((ok.center.dy - l.center.dy).abs(), lessThanOrEqualTo(1));
      expect(ok.left, greaterThan(l.right), reason: 'beside the label, not wrapped under it');
    });
  });
}
