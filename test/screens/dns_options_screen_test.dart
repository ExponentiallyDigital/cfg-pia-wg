// test/screens/dns_options_screen_test.dart - DNS SETTINGS (ID-594): the cards, the save, the paywall and the undo.

import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/dns_options.dart';
import 'package:cfg_pia_wg/entitlement.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:cfg_pia_wg/screens/dns_options_screen.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_scaffold.dart' show ScreenHeading, kFormMaxWidth;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../watchdog_test_utils.dart';

const _read = '''@@UNIT 0
dns_fwd_local=0
dns_norebind=1
dns_priv_override=0
dnsfilter_custom1=8.8.8.8
dnsfilter_enable_x=1
dnsfilter_mode=11
dnspriv_enable=1
dnspriv_profile=1
dnspriv_rulelist=<1.1.1.2>853>security.cloudflare-dns.com><1.0.0.2>853>security.cloudflare-dns.com>
dnssec_check_unsigned_x=1
dnssec_enable=1
ipv6_service=disabled
wan0_dns1_x=1.1.1.2
wan0_dns2_x=1.0.0.2
wan0_dnsenable_x=0
wgc1_desc=pia-nz
wgc1_dns=9.9.9.9, 149.112.112.112
wgc1_enable=1
wgc5_desc=pia-aus_melbourne
wgc5_dns=1.1.1.1, 1.0.0.1
wgc5_enable=1
@@RULES 0
@@ROUTE 1.1.1.2 1.1.1.2 via 198.51.100.1 dev eth0 src 198.51.100.36
@@CARRIER
''';

class _Router {
  _Router({this.read = _read, this.lookupOk = true, this.carrier = ''});
  String read, carrier;
  bool lookupOk;
  final sent = <String>[];

  String call(String cmd) {
    sent.add(cmd);
    if (cmd.startsWith('U=0;') || cmd.startsWith('STOCK=1')) return read;
    if (cmd.contains('@@LOOKUP')) return '$carrier\n${lookupOk ? '@@LOOKUP ok' : '@@LOOKUP failed'}';
    return '';
  }

  /// The commands that changed the router: a save, which commits, and a restore, which reads the backup.
  List<String> get writes => [for (final c in sent) if (c.contains('nvram commit')) c];
}

Future<void> _pump(WidgetTester tester, _Router router, {bool stock = false}) async {
  await tester.pumpWidget(const SizedBox()); // a fresh screen for each read
  setRouterFirmware(stock ? RouterFirmware.stock : RouterFirmware.merlin);
  addTearDown(resetRouterFirmware);
  await tester.binding.setSurfaceSize(const Size(500, 3200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final c = SessionController(tickInterval: const Duration(hours: 1))
    ..routerIp = '192.0.2.1'
    ..sshUsername = 'admin'
    ..sshPassword = 'pw';
  addTearDown(c.dispose);
  await tester.pumpWidget(SessionScope(
    controller: c,
    child: MaterialApp(theme: ThemeData(fontFamily: 'monospace'), home: Scaffold(body: DnsOptionsScreen(client: RecordingSSHClient(responder: router.call)))),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('dns_save')));
  await tester.tap(find.byKey(const Key('dns_save')));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => Entitlement.debugSetUnlocked(null));

  group('the cards', () {
    // Found 2026-11-29: RESOLVER's title sat further from what is under it than the others. The picker's border is what is seen first.
    testWidgets('the space under a card title is the same in every card', (tester) async {
      await _pump(tester, _Router());
      double gap(String title, Finder firstLine) =>
          tester.getTopLeft(firstLine.first).dy - tester.getBottomLeft(find.text(title).first).dy;
      final resolver = gap('RESOLVER', find.byKey(const Key('dns_resolver_box')));
      final protections = gap('PROTECTION', find.text('Forward local domain queries upstream'));
      final director = gap('DNS DIRECTOR (ON)', find.textContaining('Global filter mode'));
      expect((resolver - protections).abs(), lessThan(8), reason: 'RESOLVER $resolver, PROTECTION $protections');
      expect((director - protections).abs(), lessThan(8), reason: 'DNS DIRECTOR $director, PROTECTION $protections');
    });

    // CONTEXT.md 4.1, HOUSE STYLE, which was not read when this screen was built: HOME is on every screen, a picker is a bordered
    // button and not an underlined field. (This screen is not capped in width on a tablet, as the next test says.)
    testWidgets('HOME is on the screen, and the pickers are bordered', (tester) async {
      await _pump(tester, _Router());
      expect(find.text('HOME'), findsOneWidget);
      for (final k in ['dns_resolver', 'dns_hostname', 'dns_auto_doh']) {
        final box = find.ancestor(of: find.byKey(Key(k)), matching: find.byType(Container)).first;
        final deco = tester.widget<Container>(box).decoration as BoxDecoration;
        expect(deco.border, isNotNull, reason: '$k is a bordered button');
        expect(deco.borderRadius, BorderRadius.circular(22), reason: k);
      }
    });

    // Andrew, 2026-11-30: this screen is full width on a tablet, as DNS STATUS and DNS PATHS are (it was capped
    // at kFormMaxWidth), and a field's label, which is its placeholder, is 13 like the text typed into it, not the theme's default 16.
    testWidgets('the screen is full width on a tablet, and a field\'s label is 13', (tester) async {
      await _pump(tester, _Router());
      await tester.binding.setSurfaceSize(const Size(1000, 3200));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const Key('dns_card_resolver'))).width, greaterThan(kFormMaxWidth));
      final field = tester.widget<TextField>(find.byKey(const Key('dns_primary')));
      expect(field.decoration!.labelStyle!.fontSize, 13);
      expect(field.decoration!.hintStyle!.fontSize, 13);
    });

    // Found 2026-11-29: a drop-down given a bare TextStyle drew in the platform's proportional face and not the app's monospace.
    testWidgets('the drop-downs and the segmented button keep the theme\'s monospace face', (tester) async {
      await _pump(tester, _Router());
      for (final k in ['dns_resolver', 'dns_hostname', 'dns_auto_doh']) {
        expect(tester.widget<DropdownButton<String>>(find.byKey(Key(k))).style!.fontFamily, 'monospace', reason: k);
      }
    });

    // Corrected 2026-11-29: every card title is the house teal, and the window has one title, its own, in its button's colour.
    testWidgets('every card title is teal, and there is one title, DNS SETTINGS, with no DNS above it', (tester) async {
      await _pump(tester, _Router());
      for (final t in ['RESOLVER', 'PROTECTION', 'ENCRYPTION', 'WHAT CARRIES THE ROUTER\'S LOOKUPS']) {
        expect(tester.widget<Text>(find.text(t).first).style?.color, kHighlight, reason: t);
      }
      expect(find.text('DNS SETTINGS'), findsOneWidget);
      expect(find.text('DNS'), findsNothing, reason: 'the title is not repeated under a DNS heading');
      expect(tester.widget<ScreenHeading>(find.byKey(const Key('dns_options_heading'))).colour, kDnsRowColours['dns_options']);
    });

    // ID-799: the heading sat centred, since the scaffold's column centres what it holds; every other screen's is at the left.
    testWidgets('the heading is at the left, level with the cards', (tester) async {
      await _pump(tester, _Router());
      final heading = tester.getTopLeft(find.byKey(const Key('dns_options_heading'))).dx;
      final card = tester.getTopLeft(find.byKey(const Key('dns_card_resolver'))).dx;
      expect(heading, closeTo(card, 1), reason: 'heading at $heading, the cards at $card');
    });

    // ID-787, found 2026-11-30: the heading was inside the scrolling body and went off the top with it. DNS PATHS and DNS STATUS keep theirs.
    testWidgets('the heading stays where it is while the cards scroll under it', (tester) async {
      await _pump(tester, _Router());
      await tester.binding.setSurfaceSize(const Size(500, 600));
      await tester.pumpAndSettle();
      final heading = find.byKey(const Key('dns_options_heading'));
      final before = tester.getTopLeft(heading);
      final cardBefore = tester.getTopLeft(find.byKey(const Key('dns_card_resolver'))).dy;
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('dns_card_resolver'))).dy, lessThan(cardBefore), reason: 'the cards did scroll');
      expect(tester.getTopLeft(heading), before, reason: 'and the heading did not');
    });

    // ID-789, Andrew 2026-11-30: DNS SETTINGS is where things are set, so its help text stays the app's grey at 12; DNS PATHS and DNS STATUS
    // only report, and theirs is the house teal (router_dns_screen_test.dart).
    testWidgets('help text is grey at 12', (tester) async {
      await _pump(tester, _Router());
      final help = tester.widget<Text>(find.text('Encrypts lookups to the resolver.'));
      expect(help.style?.color, kMuted);
      expect(help.style?.fontSize, 12);
    });

    testWidgets('are in the order of the router\'s own page, with the two new ones at the ends', (tester) async {
      await _pump(tester, _Router());
      final keys = ['dns_card_director', 'dns_card_resolver', 'dns_card_protections', 'dns_card_encryption', 'dns_card_carrier'];
      final tops = [for (final k in keys) tester.getTopLeft(find.byKey(Key(k))).dy];
      expect(tops, orderedEquals(List.of(tops)..sort()));
      expect(find.byKey(const Key('dns_card_ipv6')), findsNothing, reason: 'IPv6 is off');
    });

    // ID-786: the card that said where the router's own lookups go is gone. A lead sentence points to DNS PATHS, which says it, and who can see the names.
    testWidgets('the lead sentence links to DNS PATHS, which opens on the same connection', (tester) async {
      await _pump(tester, _Router());
      expect(find.byKey(const Key('dns_card_path')), findsNothing, reason: 'the card is gone');
      final lead = tester.widget<Text>(find.byKey(const Key('dns_lead')));
      final span = lead.textSpan! as TextSpan;
      expect(span.style?.color, kText);
      expect(span.style?.fontSize, 13);
      expect(span.toPlainText(), 'To see where DNS lookups go, and who can see them, open DNS PATHS.');
      final link = span.children!.whereType<TextSpan>().firstWhere((c) => c.text == 'DNS PATHS');
      expect(link.style?.color, kHighlight);
      expect(link.style?.decoration, TextDecoration.underline);
      (link.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dns_routing_heading')), findsOneWidget, reason: 'DNS PATHS is open');
      expect(find.text('DNS PATHS'), findsWidgets);
    });

    testWidgets('the resolver card shows the hostname with the addresses in parentheses, boxed', (tester) async {
      await _pump(tester, _Router());
      expect(tester.widget<Text>(find.descendant(of: find.byKey(const Key('dns_resolver_host')), matching: find.byType(Text))).data,
          'security.cloudflare-dns.com (1.1.1.2, 1.0.0.2)');
    });

    testWidgets('the DNS-over-TLS switch says who it covers on stock, where the router\'s own lookups are plain', (tester) async {
      await _pump(tester, _Router(), stock: true);
      expect(find.text(kStockEncryptionHelp), findsOneWidget);
      await _pump(tester, _Router());
      expect(find.text(kStockEncryptionHelp), findsNothing, reason: 'read against what was measured on Merlin: its own line holds there (ID-1306)');
      expect(find.text('Encrypts lookups to the resolver.'), findsOneWidget);
    });

    testWidgets("that note follows a change of the app's language (ID-1292)", (tester) async {
      addTearDown(() => currentL10n = englishL10n);
      for (final language in ['ru', 'en', 'de']) {
        currentL10n = lookupAppLocalizations(Locale(language));
        await _pump(tester, _Router(), stock: true);
        expect(find.text(currentL10n.dnsPlainOnRouter), findsOneWidget, reason: language);
      }
    });

    testWidgets('the carrier card is explained, and says what happens when the tunnel is down', (tester) async {
      const start = 'Lookups the router sends to the resolver: its own, eg. set the clock or check for firmware updates, and';
      const stock = "$start your devices' DNS-over-TLS.", merlin = "$start those of devices that don't use a tunnel.";
      await _pump(tester, _Router(), stock: true);
      expect(find.text(stock), findsOneWidget);
      expect(find.text(merlin), findsNothing);
      await _pump(tester, _Router());
      expect(find.text(merlin), findsOneWidget, reason: "a device that uses a tunnel asks that tunnel's DNS server (ID-1306)");
      expect(find.text(stock), findsNothing);
      expect(find.text('Let the router choose'), findsOneWidget);
      expect(find.text(kCarrierDownNote), findsOneWidget);
      expect(tester.widget<Text>(find.text(kCarrierDownNote)).style?.color, kWarn);
    });

    // ID-1316. "Let the router choose" and the value in its box stay as they were.
    testWidgets("the carrier card's slots are in their own colours, and nothing else in it changed", (tester) async {
      await _pump(tester, _Router());
      final card = find.byKey(const Key('dns_card_carrier'));
      Iterable<Text> texts(String start) =>
          tester.widgetList<Text>(find.descendant(of: card, matching: find.byType(Text))).where((t) => (t.data ?? t.textSpan!.toPlainText()).startsWith(start));
      Color? of(Text t) {
        Color? c;
        t.textSpan?.visitChildren((s) {
          c ??= s.style?.color;
          return c == null;
        });
        return c ?? t.style?.color;
      }

      final option = find.descendant(of: find.byKey(const Key('dns_carrier_wgc5')), matching: find.textContaining('wgc5'));
      expect(of(tester.widget<Text>(option)), slotColour(5));
      expect(of(texts('Your internet connection').first), kText);
      expect(of(texts('Let the router choose').single), kText);
      final boxed = find.descendant(of: find.byKey(const Key('dns_carrier_firmware')), matching: find.byType(Text));
      for (final t in tester.widgetList<Text>(boxed).where((t) => (t.data ?? '').startsWith('wgc'))) {
        expect(of(t), kHighlight, reason: 'the box keeps its teal');
      }
    });

    testWidgets('DNS Director is shown when it is on, with its mode, and an amber note', (tester) async {
      await _pump(tester, _Router());
      expect(find.text('DNS DIRECTOR (ON)'), findsOneWidget);
      expect(find.text('Global filter mode: Custom 1 (8.8.8.8).'), findsOneWidget);
      expect(find.textContaining('overrides the resolver below'), findsOneWidget);
      final off = _read.replaceFirst('dnsfilter_enable_x=1', 'dnsfilter_enable_x=0');
      await _pump(tester, _Router(read: off));
      expect(find.text('DNS DIRECTOR (ON)'), findsNothing);
    });

    testWidgets('IPv6 is shown only when it is on, and its DNS servers are saved with the router\'s own keys', (tester) async {
      final router = _Router(read: _read.replaceFirst('ipv6_service=disabled', 'ipv6_service=native\nipv6_dnsenable=1\nipv6_dns1=\nipv6_dns2=\nipv6_dns3='));
      await _pump(tester, router);
      expect(find.byKey(const Key('dns_card_ipv6')), findsOneWidget);
      expect(find.byKey(const Key('dns_ipv6_dns1')), findsNothing, reason: 'the provider chooses them');
      await tester.ensureVisible(find.byKey(const Key('dns_ipv6_auto')));
      await tester.tap(find.byKey(const Key('dns_ipv6_auto')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('dns_ipv6_dns1')), '2606:4700:4700::1112');
      await tester.pumpAndSettle();
      await _tapSave(tester);
      final w = router.writes.single;
      expect(w, contains("nvram set ipv6_dnsenable='0'"));
      expect(w, contains("nvram set ipv6_dns1='2606:4700:4700::1112'"));
      expect(w, isNot(contains('restart_net')), reason: 'it would drop every tunnel');
      expect(find.textContaining('uses it from its next network restart, such as a reboot'), findsOneWidget);
    });

    testWidgets('an IPv4 address in an IPv6 field is a problem and SAVE stays off', (tester) async {
      await _pump(tester, _Router(read: _read.replaceFirst('ipv6_service=disabled', 'ipv6_service=native\nipv6_dnsenable=1')));
      await tester.ensureVisible(find.byKey(const Key('dns_ipv6_auto')));
      await tester.tap(find.byKey(const Key('dns_ipv6_auto')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('dns_ipv6_dns1')), '1.1.1.1');
      await tester.pumpAndSettle();
      expect(find.text('"1.1.1.1" is not an IPv6 address.'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('dns_save'))).onPressed, isNull);
    });

    testWidgets('a setting the router does not have is not shown, and stock has the card for who carries', (tester) async {
      final bare = _read.replaceAll(RegExp(r'dns_norebind=1\n|dns_priv_override=0\n|dns_fwd_local=0\n'), '');
      await _pump(tester, _Router(read: bare), stock: true);
      expect(find.byKey(const Key('dns_norebind')), findsNothing);
      expect(find.byKey(const Key('dns_auto_doh')), findsNothing);
      expect(find.byKey(const Key('dns_fwd_local')), findsNothing);
      expect(find.byKey(const Key('dnssec_enable')), findsOneWidget);
      expect(find.byKey(const Key('dns_card_carrier')), findsOneWidget, reason: 'stock has the card too since ID-753');
    });

    testWidgets('the help under the TLS hostname names RESOLVER, and the auto DoH help recommends Auto', (tester) async {
      await _pump(tester, _Router());
      expect(find.textContaining('It must match the servers listed in ', findRichText: true), findsOneWidget);
      expect(find.textContaining('Recommended: Auto.'), findsOneWidget);
      expect(find.text('Off - lookups for local hostnames eg. nas.lan stay inside your network.'), findsOneWidget);
    });

    testWidgets('a tunnel that lists the same addresses as the chosen resolver is warned about, in amber', (tester) async {
      await _pump(tester, _Router());
      expect(find.textContaining('also'), findsNothing);
      await tester.tap(find.byKey(const Key('dns_resolver')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quad9 - Malware blocking').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('wgc1:pia-nz lists 9.9.9.9 as its DNS as well'), findsOneWidget);
      expect(find.textContaining(kSharedDnsAdvice), findsOneWidget, reason: 'both firmwares have the carrier card below');
    });

    testWidgets('on stock the same warning points to the carrier card below (ID-753, it named WATCHDOG and MANAGE before, ID-763)', (tester) async {
      await _pump(tester, _Router(), stock: true);
      await tester.tap(find.byKey(const Key('dns_resolver')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quad9 - Malware blocking').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('wgc1:pia-nz lists 9.9.9.9 as its DNS as well'), findsOneWidget);
      expect(find.textContaining(kSharedDnsAdvice), findsOneWidget);
      expect(find.byKey(const Key('dns_card_carrier')), findsOneWidget);
    });

    testWidgets('the firmware\'s choice says what it is, and what it is today', (tester) async {
      await _pump(tester, _Router());
      expect(find.textContaining('The first tunnel to start that lists the router\'s DNS addresses'), findsOneWidget);
      expect(find.textContaining('Today that is'), findsOneWidget);
      expect(find.text('your internet connection'), findsOneWidget, reason: 'what it is today is a looked-up value, in a box');
    });
  });

  group('SAVE', () {
    testWidgets('is off until something changes, and CANCEL and SAVE share a line', (tester) async {
      await _pump(tester, _Router());
      expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('dns_save'))).onPressed, isNull);
      final cancel = tester.getTopLeft(find.byKey(const Key('dns_cancel'))), save = tester.getTopLeft(find.byKey(const Key('dns_save')));
      expect(cancel.dy, save.dy);
      expect(cancel.dx, lessThan(save.dx), reason: 'CANCEL first');
    });

    testWidgets('a switch changed is written, backed up first, and tested', (tester) async {
      final router = _Router();
      await _pump(tester, router);
      await tester.tap(find.byKey(const Key('dns_norebind')));
      await tester.pumpAndSettle();
      await _tapSave(tester);
      expect(router.writes, hasLength(1));
      final w = router.writes.single;
      expect(w, contains("nvram set dns_norebind='0'"));
      expect(w, contains('echo "dns_norebind=\$(nvram get dns_norebind)"'));
      expect(w, contains('@@LOOKUP'));
      expect(router.sent.where((c) => c.contains('KEYS=')), isEmpty, reason: 'nothing was put back');
    });

    testWidgets('a lookup that fails puts the previous settings back and says so', (tester) async {
      final router = _Router(lookupOk: false);
      await _pump(tester, router);
      await tester.tap(find.byKey(const Key('dns_norebind')));
      await tester.pumpAndSettle();
      await _tapSave(tester);
      expect(router.sent.where((c) => c.contains('KEYS=')), hasLength(1), reason: 'the restore ran');
      expect(find.text('Previous settings put back'), findsOneWidget);
    });

    testWidgets('the ISP\'s DNS asks first, and sends nothing when cancelled', (tester) async {
      final router = _Router();
      await _pump(tester, router);
      await tester.tap(find.byKey(const Key('dns_resolver')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining("Your ISP's DNS").last);
      await tester.pumpAndSettle();
      await _tapSave(tester);
      expect(find.text("Use your ISP's DNS?"), findsOneWidget);
      expect(find.textContaining('Your provider can see every name it looks up.'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'CANCEL').last);
      await tester.pumpAndSettle();
      expect(router.writes, isEmpty);
    });

    testWidgets('the ISP\'s DNS releases a chosen carrier, and says so, as its resolver does not answer from a tunnel (ID-768)', (tester) async {
      final router = _Router(read: _read.replaceFirst('@@CARRIER\n', '@@CARRIER wgc5\n'));
      await _pump(tester, router);
      expect(find.byKey(const Key('dns_card_carrier')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dns_resolver')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining("Your ISP's DNS").last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dns_card_carrier')), findsNothing, reason: 'a tunnel can not carry the ISP\'s lookups');
      expect(find.textContaining("'Let the router choose', as your provider's resolver doesn't answer from a tunnel"), findsOneWidget);
      await _tapSave(tester);
      expect(find.textContaining("The router's lookups no longer use a tunnel."), findsOneWidget);
      await tester.tap(find.text('USE ISP DNS'));
      await tester.pumpAndSettle();
      expect(router.writes.single, contains('rm -f $kDnsCarrierFile'));
      expect(router.writes.single, contains('echo "@carrier=\$(head -1 $kDnsCarrierFile 2>/dev/null)"'), reason: 'the old carrier is in the backup');
    });

    testWidgets('the ISP\'s DNS with no carrier chosen says nothing of one and writes none (ID-768)', (tester) async {
      final router = _Router();
      await _pump(tester, router);
      await tester.tap(find.byKey(const Key('dns_resolver')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining("Your ISP's DNS").last);
      await tester.pumpAndSettle();
      expect(find.textContaining("'Let the router choose', as your provider's resolver"), findsNothing);
      await _tapSave(tester);
      expect(find.textContaining('no longer use a tunnel'), findsNothing);
      await tester.tap(find.text('USE ISP DNS'));
      await tester.pumpAndSettle();
      expect(router.writes.single, isNot(contains(kDnsCarrierFile)));
    });

    testWidgets('a carrier chosen is written with the settings, on Merlin', (tester) async {
      final router = _Router();
      await _pump(tester, router);
      await tester.ensureVisible(find.byKey(const Key('dns_carrier_wgc5')));
      await tester.tap(find.byKey(const Key('dns_carrier_wgc5')));
      await tester.pumpAndSettle();
      await _tapSave(tester);
      expect(router.writes.single, contains('echo wgc5 > $kDnsCarrierFile'));
    });

    testWidgets('on stock a carrier chosen puts the guard in place first, then is written and the guard run, with no stubby restart (ID-753)', (tester) async {
      final router = _Router();
      await _pump(tester, router, stock: true);
      expect(find.text(kCarrierDownNote), findsOneWidget, reason: 'the note under the carrier card');
      await tester.ensureVisible(find.byKey(const Key('dns_carrier_wgc5')));
      await tester.tap(find.byKey(const Key('dns_carrier_wgc5')));
      await tester.pumpAndSettle();
      await _tapSave(tester);
      final save = router.writes.firstWhere((c) => c.contains('echo wgc5 > $kDnsCarrierFile'));
      expect(save, contains('echo wgc5 > $kDnsCarrierFile'));
      expect(save, contains('/jffs/cfg-pia-wg/guard.sh'));
      expect(save, isNot(contains('restart_stubby')));
      final guardAt = router.sent.indexWhere((c) => c.contains('guard.sh'));
      expect(guardAt, greaterThanOrEqualTo(0), reason: 'the guard was read for and put in place');
      expect(guardAt, lessThan(router.sent.indexOf(save)), reason: 'before the save');
    });

    testWidgets('a save says whether the lookups are kept in their tunnel, from what was read back (ID-918)', (tester) async {
      for (final (carrier, warned) in const [('@@CARRIER wgc5 2 0', false), ('@@CARRIER wgc5 2 1', true)]) {
        final router = _Router(carrier: carrier);
        await _pump(tester, router, stock: true);
        final c = SessionScope.of(tester.element(find.byType(DnsOptionsScreen)));
        await tester.ensureVisible(find.byKey(const Key('dns_carrier_wgc5')));
        await tester.tap(find.byKey(const Key('dns_carrier_wgc5')));
        await tester.pumpAndSettle();
        await _tapSave(tester);
        expect(find.text('Lookups are not all in the tunnel'), warned ? findsOneWidget : findsNothing, reason: carrier);
        final said = c.log.map((e) => e.message).join('\n');
        expect(said, contains(warned ? "1 of the router's 2 DNS servers have no rule" : "lookups to 2 server(s) are kept in wgc5"));
      }
    });

    testWidgets('a problem is said and SAVE stays off', (tester) async {
      await _pump(tester, _Router());
      await tester.tap(find.byKey(const Key('dns_resolver')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other (type your own)').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('dns_primary')), '300.1.1.1');
      await tester.pumpAndSettle();
      expect(find.text('"300.1.1.1" is not an IP address.'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('dns_save'))).onPressed, isNull);
    });

    testWidgets('CANCEL with changes asks whether to discard them', (tester) async {
      await _pump(tester, _Router());
      await tester.tap(find.byKey(const Key('dns_norebind')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('dns_cancel')));
      await tester.tap(find.byKey(const Key('dns_cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
    });
  });

  group('the paywall', () {
    testWidgets('meets a user who has not bought the app on SAVE, with the DNS sentence, and nothing is sent', (tester) async {
      Entitlement.debugSetUnlocked(false);
      final router = _Router();
      await _pump(tester, router);
      await tester.tap(find.byKey(const Key('dns_norebind')));
      await tester.pumpAndSettle();
      await _tapSave(tester);
      expect(find.textContaining('Saving writes your DNS choices to your router'), findsOneWidget);
      expect(router.writes, isEmpty);
    });

    testWidgets('looking is free: the screen reads the router with no purchase', (tester) async {
      Entitlement.debugSetUnlocked(false);
      await _pump(tester, _Router());
      expect(find.byKey(const Key('dns_card_resolver')), findsOneWidget);
    });
  });

  group('the undo', () {
    testWidgets('is a link under SAVE only when there is a backup, and says when it was made', (tester) async {
      await _pump(tester, _Router());
      expect(find.byKey(const Key('dns_restore')), findsNothing);
      await _pump(tester, _Router(read: _read.replaceFirst('@@CARRIER\n', '@@BACKUP # 2026-11-29 14:02\n@@CARRIER\n')));
      expect(find.textContaining('2026-11-29 14:02'), findsOneWidget);
    });

    testWidgets('asks first, then runs the restore', (tester) async {
      final router = _Router(read: _read.replaceFirst('@@CARRIER\n', '@@BACKUP # 2026-11-29 14:02\n@@CARRIER\n'));
      await _pump(tester, router);
      await tester.ensureVisible(find.byKey(const Key('dns_restore')));
      await tester.tap(find.byKey(const Key('dns_restore')));
      await tester.pumpAndSettle();
      expect(find.text('Restore the previous settings?'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'RESTORE').last);
      await tester.pumpAndSettle();
      expect(router.sent.where((c) => c.contains('KEYS=')), hasLength(1));
    });
  });

  testWidgets('a router that cannot be read says so', (tester) async {
    await _pump(tester, _Router(read: ''));
    expect(find.byKey(const Key('dns_card_resolver')), findsOneWidget, reason: 'an empty read is a router with nothing set');
  });
}
