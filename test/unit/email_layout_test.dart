// test/unit/email_layout_test.dart - the alert and test emails share one layout.
//
// The rebuild in 404 replaced a three-line email ("Watchdog wgc1 reconfiguration: FAILED (...)")
// with a sectioned one that answers the questions a user actually has when the alert arrives: how
// long was I down, was my traffic exposed, what do I do now. Two things make that fragile, and
// these tests hold both. First, the body is written twice - in Dart for the test email, in shell
// for the deployed script - so the wording comes from the same language files and is asserted to
// match. Second, a value that is missing at runtime (no addKey on a deploy run, no status file
// after a reboot) must drop its row rather than print an empty one.
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/firmware.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/router_watchdog.dart';

import '../watchdog_test_utils.dart';

WatchdogConfig _cfg({int slot = 1, String subject = 'cfg-pia-wg alert'}) => WatchdogConfig(
      slotIndex: slot,
      primaryIp: '9.9.9.9',
      secondaryIp: '1.1.1.1',
      emailAlertsEnabled: true,
      emailFrom: 'from@example.com',
      emailTo: 'to@example.com',
      emailSubject: subject,
      smtpServer: 'smtp.example.com:465',
      smtpUsername: 'su',
      smtpPassword: 'sp',
    );

/// The marker-prefixed reply [kEmailFactsCommand] produces, in field order.
String _factsReply({
  String ddns = '',
  String lanHost = 'RT-ABCD-1A2B',
  String lanIp = '192.168.1.1',
  String model = 'RT-ABCD',
  String firmware = '3.0.0.4.388_24762',
  String time = '2026-09-05 14:32:53 AEST',
  String uptime = '15:11:29 up 19:21, load average: 2.55, 2.39, 2.36',
  String sdate = '2026-09-01',
  String ok = '4',
  String fail = '1',
  String desc = 'pia-aus_melbourne',
  String interval = '5',
}) =>
    [ddns, lanHost, lanIp, model, firmware, time, uptime, sdate, ok, fail, desc, interval].map((f) => '|$f').join('\n');

void main() {
  group('the email layout', () {
    // The steps are numbered in the text, so inserting one means renumbering the rest. A duplicate
    // or a gap is the failure mode, and it reads as sloppy in the one email a user reads carefully.
    test('the steps are numbered 1..n with no gaps or repeats', () {
      for (final code in kAppLanguages.keys) {
        final steps = emailWhatToDo(languageWords(code));
        expect([for (final step in steps) int.parse(step.split('.').first)], List.generate(steps.length, (i) => i + 1), reason: code);
      }
    });

    // An alert arrives hours later, at an address that may not be the phone the app is on. One that
    // does not say how to stop it gets silenced at the mail client instead, which loses the next
    // one too.
    test('an alert says how to turn alerts off, naming its slot', () {
      final l = englishL10n;
      final footer = l.mailFooter('wgc5:pia-aus_melbourne', l.screenWatchdog, l.buttonCreateEdit, l.wdEmailSwitch);
      expect(footer, startsWith('You are receiving this email because alerts are enabled for wgc5:pia-aus_melbourne on this router.'));
      // Named exactly as the app labels them, or the instruction sends the reader hunting.
      expect(footer, contains('WATCHDOG'));
      expect(footer, contains('CREATE/EDIT'));
      expect(footer, contains('Enable email alerts'));
    });

    test('the donation links are the ones README section 12 gives', () {
      final readme = File('README.md').readAsStringSync();
      final section = readme.substring(readme.indexOf('## 12. Donations'));
      expect(section, contains(kPayPalUrl));
      expect(section, contains(kPatreonUrl));
    });

    test('the history counters say reconfigures, as the app does', () {
      expect(englishL10n.mailReconfiguresOk, 'successful reconfigures');
      expect(englishL10n.mailReconfiguresFailed, 'failed reconfigures');
      expect(File('lib/router_watchdog.dart').readAsStringSync(), isNot(contains('failed reconfigurations')));
    });

    test('an empty row is dropped rather than printed as a dangling label', () {
      final s = buildEmailHtml(const AlertEmail(
        status: EmailStatus.success,
        slotLabel: 'wgc1',
        opening: 'o',
        whatHappened: ['Event: x', '', 'Kill switch: ON'],
        router: ['Name: r', ''],
      ), englishL10n);
      expect(RegExp('<tr><td[^>]*></td><td').hasMatch(s), isFalse, reason: 'no row with an empty label');
      expect(s, contains('>Event</td>'));
      expect(s, contains('>Kill switch</td>'));
      expect(RegExp('<tr><td width="110"[^>]*></td>').hasMatch(s), isFalse);
    });
  });

  group('RouterEmailFacts', () {
    test('parses the marker-prefixed reply and prefers a DDNS name over the LAN hostname', () {
      final f = RouterEmailFacts.parse(_factsReply(ddns: 'my-router.asuscomm.com'));
      expect(f.name, 'my-router.asuscomm.com');
      expect(f.uptime, contains('load average'));
      expect(f.routerRows(1, englishL10n), contains('Name: my-router.asuscomm.com (192.168.1.1)'));
    });

    test('falls back hostname then LAN IP, and never prints "ip (ip)"', () {
      expect(RouterEmailFacts.parse(_factsReply()).name, 'RT-ABCD-1A2B');
      final bare = RouterEmailFacts.parse(_factsReply(lanHost: ''));
      expect(bare.name, '192.168.1.1');
      expect(bare.routerRows(1, englishL10n).first, 'Name: 192.168.1.1');
    });

    test('a slot with no region says so instead of showing an empty colon', () {
      final f = RouterEmailFacts.parse(_factsReply(desc: ''));
      expect(f.routerRows(2, englishL10n).last, 'Watchdog: region not yet set, configuration pending deployment');
      expect(RouterEmailFacts.parse(_factsReply()).routerRows(2, englishL10n).last, 'Watchdog: wgc2:pia-aus_melbourne');
    });

    // Read from NVRAM, never from the dialog being typed into, so an email cannot claim a schedule
    // that is not actually running.
    test('the interval row names the schedule, or says there is not one yet', () {
      expect(RouterEmailFacts.parse(_factsReply()).intervalRow(englishL10n), 'Interval: 5 minutes');
      expect(RouterEmailFacts.parse(_factsReply(interval: '')).intervalRow(englishL10n), 'Interval: not set, watchdog has yet to be saved and deployed');
    });

    test('missing counters read as zero, not as blanks in a sentence', () {
      final f = RouterEmailFacts.parse(_factsReply(ok: '', fail: '', sdate: ''));
      expect(f.historyCounts(englishL10n), (ok: '0', failed: '0', since: 'today'));
    });

    test('a short reply leaves the rest empty rather than throwing', () {
      final f = RouterEmailFacts.parse('|a\n|b');
      expect(f.name, 'a');
      expect(f.uptime, isEmpty);
      expect(f.routerRows(1, englishL10n), isNotEmpty);
    });
  });

  // The status file gained an epoch so the router can work out how long the tunnel was down; the
  // app reads the same file for the modal's "last successful ping".
  group('parseLastPing', () {
    test('reads the stamp that follows the epoch', () {
      expect(parseLastPing('1757046401 2026-09-05 14:26:41'), DateTime(2026, 9, 5, 14, 26, 41));
    });

    test('still reads a file written by an older build', () {
      expect(parseLastPing('2026-09-05 14:26:41'), DateTime(2026, 9, 5, 14, 26, 41));
    });

    test('empty or unparseable is null, not a crash', () {
      expect(parseLastPing(''), isNull);
      expect(parseLastPing('never'), isNull);
    });
  });

  group('the deployed script writes the same email', () {
    String script(RouterFirmware fw) => buildWatchdogScript(_cfg(), firmware: fw);

    // The anti-drift check. The script's functions are made from the same builders buildEmailHtml uses, so a change to one cannot
    // silently leave the other behind; email_script_test.dart runs them in a shell and compares the two documents whole. Here: the
    // pieces are in the script, each firmware's.
    test('headings, both endings and the sign-off come from the shared builders', () {
      final l = englishL10n;
      for (final fw in RouterFirmware.values) {
        final s = script(fw);
        for (final heading in [l.mailWhatHappened, l.mailWhatToDo, l.mailRouter, l.mailHistory, l.mailRouterLog]) {
          expect(s, contains(heading), reason: '$fw is missing $heading');
        }
        for (final fn in ['h_open', 'h_banner_success', 'h_tile', 'h_lrow', 'h_whattodo', 'h_tl_row', 'h_history', 'h_log_open', 'h_signoff', 'h_footer', 'h_close']) {
          expect(s, contains('$fn() {'), reason: '$fw is missing $fn');
        }
        expect(s, contains(escapeHtml(kPlayStoreUrl)));
        expect(s, contains(escapeHtml(kPayPalUrl)));
        // The apostrophe of "it's" is escaped for HTML, and the text splits at the bold words.
        expect(s, contains(escapeHtml(l.mailReviewAsk.substring(0, l.mailReviewAsk.indexOf(l.mailReviewAskBold)))));
        expect(s, contains(escapeHtml(l.mailDonateAsk)));
        expect(s, contains(escapeHtml(l.mailThanks)));
      }
    });

    // HTML only, as Gmail showed on 2026-12-18 (ID-885): the type is stated on each firmware's path.
    test('the message is sent as text/html on both firmwares', () {
      expect(script(RouterFirmware.stock), contains('body -mime-type text/html -file'));
      expect(script(RouterFirmware.merlin), contains('echo "Content-Type: text/html; charset=utf-8"'));
      expect(script(RouterFirmware.merlin), contains('echo "Content-Transfer-Encoding: 8bit"'));
      // The one plain-text message is the rare fault email, which has no layout to show.
      expect('text/plain'.allMatches(script(RouterFirmware.merlin)), hasLength(1));
      expect(buildMailHeaders(_cfg(), subject: 's'), contains('Content-Type: text/html; charset=utf-8'));
    });

    test('the run mode is read before send_alert can shadow it', () {
      final s = script(RouterFirmware.merlin);
      expect(s, contains(r'RUNMODE="${1:-cron}"'));
      expect(s.indexOf(r'RUNMODE="${1:-cron}"'), lessThan(s.indexOf('send_alert() {')),
          reason: 'send_alert takes its own \$1, so the script argument has to be captured first');
    });

    test('a deploy run emails even when it finds the tunnel already up', () {
      final s = script(RouterFirmware.merlin);
      expect(s, contains('send_alert SUCCESS "watchdog deployed"'));
      // ...from NVRAM, because no addKey ran on that path.
      expect(s, contains(r'SRVADDR="$(nvram get ${K}ep_addr):$(nvram get ${K}ep_port)"'));
      expect(s, contains('Watchdog deployed and the tunnel is up.'));
      expect(s, contains('Watchdog deployed but the tunnel could NOT be brought up.'));
    });

    test('a cron run says re-built, not deployed', () {
      final s = script(RouterFirmware.merlin);
      expect(s, contains('Connectivity was lost and the tunnel has been rebuilt.'));
      expect(s, contains('Connectivity was lost and the tunnel could NOT be rebuilt.'));
      expect(s, contains(r'DETAILV="reconfigured successfully on attempt ${CNT}"'));
      // A deploy that had to rebuild the tunnel still reports itself as a deployment.
      expect(s, contains(r'DETAILV="watchdog deployed"'));
    });

    test('both counters are bumped on an outcome, and only on an outcome', () {
      final s = script(RouterFirmware.merlin);
      expect(s, contains('bump cfg_pia_wg_reconfig_ok'));
      expect(s, contains('bump cfg_pia_wg_reconfig_fail'));
      expect('bump cfg_pia_wg'.allMatches(s).length, 2, reason: 'a deploy that fixed nothing is neither');
      expect(s, contains('nvram commit'));
    });

    test('the kill switch has three states, and stock never claims to have one', () {
      final merlin = script(RouterFirmware.merlin);
      // ID-326: the setting, not a traffic claim.
      expect(merlin, contains("ON in the router's settings, so Merlin blocks the devices it routes through this tunnel"));
      expect(merlin, contains("ON in the router's settings; what Merlin blocked while the tunnel was down was not checked"));
      expect(merlin, isNot(contains('no traffic left the router')));
      expect(merlin, contains('OFF - the kill switch is available but is not enabled'));

      final stock = script(RouterFirmware.stock);
      expect(stock, contains('none on this firmware'));
      expect(stock, isNot(contains('OFF - the kill switch is available')));
    });

    // ID-198. The line used to say a pinned device "fell through to the default connection, so it
    // stayed on a VPN". Measured 2026-09-20 and 2026-09-24, that was wrong for the failure the
    // watchdog exists for, and where it was true it was a leak. Stock now has the app's fail-closed
    // guard (ID-213), and the line reports that - counted from the router's rules, never assumed.
    group('stock reports the fail-closed guard, as the router actually holds it', () {
      final stock = script(RouterFirmware.stock);

      test('it counts the pinned devices and the guard rules actually in place', () {
        expect(stock, contains(r'''$1=="1" && $4==i {n++} END {print n+0}'''));
        // Per device, both rules (ID-320); watchdog_behaviour_test runs this against a fake router.
        expect(stock, contains(r'grep -qE "^90:.*from $GIP lookup $((200 + SLOT))( |\$)"'));
        expect(stock, contains(r'grep -q "^91:.*from $GIP blackhole"'));
      });

      test('a guarded tunnel says its pinned devices had no internet while it was down', () {
        expect(stock, contains(r'elif [ "$GUARDED" -ge "$PINNED" ]; then'));
        // ID-242: by name, as DEVICE ASSIGNMENT shows them, not by count.
        expect(stock, contains(r"the app's guard kept ${NAMES} assigned to this tunnel, and off the Internet while this tunnel was down"));
        expect(stock, contains(r"the app's guard is keeping ${NAMES} assigned to this tunnel, and off the Internet until it is back"));
      });

      test('a guard with rules missing says so, and how to put it back', () {
        expect(stock, contains(r"not fully in place - the app's guard covers ${GUARDED} of the ${PINNED} ${DEVS}"));
        expect(stock, contains('Opening DEVICES in the app and applying any change puts it back'));
        // ID-844: up and not answering, all of them are offline; only a tunnel switched off lets the unguarded ones out.
        expect(stock, contains('While this tunnel is up and not answering, all of them have no internet; if it is switched off, '
            'the others use the Internet without the VPN.'));
        expect(stock, isNot(contains('can reach the Internet with no VPN while it is down')));
      });

      test('a tunnel nothing is pinned to says so', () {
        expect(stock, contains('none on this firmware, and no devices are assigned to this tunnel'));
      });

      test('the old fall-through claims are gone', () {
        expect(stock, isNot(contains('fell through to the default connection')));
        expect(stock, isNot(contains('so they stayed on a VPN')));
        expect(stock, isNot(contains('have no internet rather than an unprotected one')));
      });

      // Andrew, 2026-11-01: added to the kill switch line, straight after the pinned devices' names, the
      // note read as doubt about them. It is its own paragraph now, and names who it is about.
      test('being the default connection is its own paragraph, about devices pinned to nothing', () {
        expect(stock, contains(r'if [ -n "$MYIDX" ] && [ "$DEFIDX" = "$MYIDX" ]; then'));
        // By tense since ID-844: the one sentence said unpinned devices "can reach the internet without a VPN while this
        // tunnel is down", true only of a tunnel switched off.
        expect(stock, contains("This tunnel is the router's default connection, used by every device not assigned to another tunnel."));
        for (final v in ['DEFNOTE="\$DEFNOTE_DOWN"', 'DEFNOTE="\$DEFNOTE_UP"', 'DEFNOTE="\$DEFNOTE_FIXED"']) {
          expect(stock, contains(v));
        }
        expect(stock, isNot(contains('devices that only follow the default')));
        expect(stock, isNot(contains('without a VPN while this tunnel is down')));
      });

      test('each of the three cases still carries all three tenses, and the default note adds to none', () {
        for (final v in ['KILLSW_UP=', 'KILLSW_FIXED=', 'KILLSW_DOWN=']) {
          expect(RegExp(RegExp.escape(v)).allMatches(stock).length, 3, reason: '$v: three cases');
        }
      });
    });

    // The same fact reads wrong in the wrong tense: a failure alert saying "no traffic left the
    // router while it was down" describes an outage that has not finished.
    test('each state has a tense for up, recovered and still-down', () {
      for (final fw in RouterFirmware.values) {
        final s = script(fw);
        for (final v in ['KILLSW_UP=', 'KILLSW_FIXED=', 'KILLSW_DOWN=']) {
          expect(s, contains(v), reason: '\$fw is missing \$v');
        }
      }
      expect(script(RouterFirmware.merlin), contains("ON in the router's settings, so Merlin should be blocking"));
      expect(script(RouterFirmware.stock), contains(r"the app's guard is keeping ${NAMES}"));
      // A failure picks the still-down wording whether or not this run was a deploy. SUCCESS and
      // RECOVERED are the two statuses for a tunnel that is up (ID-628).
      expect(script(RouterFirmware.merlin), contains('''if [ "\$UPSTATUS" != "1" ]; then
    KILLSW="\$KILLSW_DOWN"'''));
      expect(script(RouterFirmware.merlin), contains('case "\$STATUS" in SUCCESS|RECOVERED) UPSTATUS=1 ;; esac'));
    });

    test('the status file leads with an epoch so an outage can be measured', () {
      final s = script(RouterFirmware.merlin);
      expect(s, contains(r'''date '+%s %Y-%m-%d %H:%M:%S' > "$STATUSFILE"'''));
      expect(s, isNot(contains(r'''date '+%Y-%m-%d %H:%M:%S' > "$STATUSFILE"''')));
      // Measured before the file is re-stamped, or the outage always reads zero.
      expect(s.indexOf('then down_calc; prev_server; fi'), lessThan(s.indexOf(r'''date '+%s %Y-%m-%d %H:%M:%S' > "$STATUSFILE"''')));
      expect(s.indexOf('  down_calc\nfi\ndate'), isNot(-1));
    });

    test('a missing status file says so rather than inventing a duration', () {
      expect(script(RouterFirmware.merlin), contains('no successful check since the router last rebooted'));
      expect(script(RouterFirmware.merlin), contains('[ -f "\$STATUSFILE" ] || return 1'));
    });

    // The wait is whichever of the backoff and the next cron tick comes later - promising the bare
    // check interval became a lie once the backoff ladder landed in 405. See backoff_test.dart.
    test('a failure names the attempt and the real wait, not a made-up retry time', () {
      expect(script(RouterFirmware.merlin), contains(r'ATTEMPTV="${CNT:-1} since the last success"'));
      // The clock time is the cron tick after the backoff, counted from the start of this attempt.
      expect(script(RouterFirmware.merlin), contains(r'next_tick $((ATTSTART + NEXTWAIT))'));
    });

    test('the app version is stamped in when known and left out when not', () {
      expect(script(RouterFirmware.merlin), contains('APPVER=""'));
      appVersionLabel = 'v0.8.34 build 404';
      addTearDown(() => appVersionLabel = '');
      expect(buildWatchdogScript(_cfg(), firmware: RouterFirmware.merlin), contains('APPVER="v0.8.34 build 404"'));
    });
  });

  // Everything below came out of the 2026-09-06 end-to-end test on hardware.
  group('409 fixes', () {
    String script([RouterFirmware fw = RouterFirmware.merlin]) => buildWatchdogScript(_cfg(), firmware: fw);

    // A correct local time was labelled UTC. Cron inherits TZ from init, which holds /etc/TZ =
    // 'UTC-10DST,...' - a POSIX string that NAMES the zone "UTC" while offsetting by +10. A login
    // shell sets no TZ and falls back to /etc/localtime, which is why manual runs said AEST. The
    // numeric offset is right whatever the zone is called, and reads the same either way.
    test('times carry a numeric offset, never a zone name', () {
      final s = script();
      expect(s, contains("date '+%Y-%m-%d %H:%M:%S %z'"));
      expect(s, isNot(contains('%H:%M:%S %Z')), reason: 'the zone NAME is what was wrong');
      expect(s, contains("date '+%z'"), reason: 'the outage line too');
      expect(kEmailFactsCommand(1), contains('%z'), reason: 'and the test email the app sends');
    });

    // Deploying a watchdog is not a reconfiguration, even when it had to build the tunnel to get
    // going - which it always does, because the slot has only just been switched on.
    test('a deploy run counts as neither a successful nor a failed reconfigure', () {
      expect(script(), contains(r'[ "$RUNMODE" = "deploy" ] && return 0'));
    });

    test('a deploy reports no outage and no attempt count - there was neither', () {
      final s = script();
      expect(s, contains(r'if [ "$RUNMODE" != "deploy" ]; then'), reason: 'the abort path');
      // The server and its latency are real on that path and stay.
      expect(s, contains('tile_server "Connected to"'));
      expect(s, contains('tile_server "Reconnected to"'));
    });

    // curl that could not resolve the host never creates the file, and `< "$TMPTOK"` fails in the
    // SHELL - before the command runs - so the command's own 2>/dev/null cannot suppress it. Two
    // raw shell errors reached the console.
    test('a token file that was never created is not read', () {
      final s = script();
      expect(s, contains(r'[ -f "$TMPTOK" ] && TOKEN='));
      expect(s, contains(r'if [ -f "$TMPTOK" ]; then'), reason: 'the diagnostics too');
    });

    // An alert about lost connectivity can be undeliverable for the reason it fired. Rather than
    // resend it late, the next email that gets through says how many were missed.
    test('an undeliverable alert is counted and reported by the next one that lands', () {
      final s = script();
      expect(s, contains(r'UNSENTFILE="/tmp/watchdog_unsent_${IFACE}"'));
      expect(s, contains(r'> "$UNSENTFILE"'), reason: 'recorded when the mailer fails');
      expect(s, contains(r'rm -f "$UNSENTFILE"'), reason: 'and cleared once one gets through');
      expect(s, contains('earlier alert(s) could not be sent'));
    });

    // Observability, 2026-09-14: the undelivered alert of 2026-09-06 left nothing to say why DNS had
    // failed. A failed send now records the resolvers, the way to them, and what the host resolved to.
    test('a failed send records how name resolution looked at that moment', () {
      final s = script();
      final failed = s.indexOf('log "Email FAILED (mailer exit=');
      final diag = s.indexOf('log "Email diag: resolv.conf [');
      final sent = s.indexOf('log "Alert email sent');
      expect(failed, isNot(-1));
      expect(diag, greaterThan(failed), reason: 'in the failure branch, after the mailer error');
      expect(diag, lessThan(sent), reason: 'and never on a send that worked');
      expect(s, contains(r'''awk '/^nameserver/ {printf "%s ", $2}' /etc/resolv.conf'''));
      expect(s, contains(r'''nslookup "$SMTP_HOST"'''));
      // Only the interface name leaves `ip route get`: the full route carries the WAN address, and
      // this log is quoted in failure emails.
      expect(s, contains(r'''if ($i == "dev") {print $(i + 1); f = 1; break}'''));
      // Read before the body is built, so the line describes alerts missed BEFORE this one.
      expect(s.indexOf('{ read -r MISSED; read -r MISSEDAT; }'), lessThan(s.indexOf(r'alert_body >> "$TMPMAIL"')));
    });
  });
  group('subject and headers', () {
    test('the slot and region are in the subject, so a mail client can thread by VPN', () {
      expect(buildTestMailSubject(_cfg(), desc: 'pia-aus_melbourne'), 'cfg-pia-wg alert: TEST email - wgc1:pia-aus_melbourne');
    });

    test('the user keeps their own prefix', () {
      expect(buildTestMailSubject(_cfg(subject: 'HOME VPN'), desc: 'pia-x'), 'HOME VPN: TEST email - wgc1:pia-x');
    });

    test('the Merlin script builds the same subject the app does', () {
      useMerlin();
      expect(buildWatchdogScript(_cfg(), firmware: RouterFirmware.merlin),
          contains(r'echo "Subject: $HSUBJ - $IFACE:$DESC"'));
    });
  });
}
