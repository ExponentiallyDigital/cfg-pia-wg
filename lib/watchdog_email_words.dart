// watchdog_email_words.dart - puts the language files' words into the watchdog script (ID-1092).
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
// The script holds no words of its own for an email. Where one goes it has the string's name in double braces, always inside
// double quotes: `{{mailOpenFailed}}` is the string in the watchdog's email language, and `{{en:mailFailNoJq}}` the same string in
// English, for the router's log. [fillEmailWords] fills them all in when the script is built, English like any other language.
//
// A value only the router knows goes in as a piece of shell, [shellValue], so each language puts it where its grammar wants it.
// Everything else in a string is text to the shell, whatever punctuation it holds: [shellText].
//
// The script stays ASCII. An accented letter is written `~233~`, its code point between tildes, and the script turns it into an
// entity in the HTML email (`hx`) or its UTF-8 bytes in the subject and the plain fault email (`u8`).

import 'l10n.dart';

/// Where [shellValue] moves shell code to while it is inside a string: Unicode's private use area, which no language uses.
const int _kPrivate = 0xE000;

/// A piece of shell, such as `$NEXTAT`, to give a string in place of a value. [shellText] leaves it as code. Each variable is put
/// in braces, because a string may have a letter straight after it: `$AGE` in "{seconds}s ago" would name a variable AGEs.
String shellValue(String code) => String.fromCharCodes(
    code.replaceAllMapped(RegExp(r'\$(\w+)'), (m) => '\${${m.group(1)}}').codeUnits.map((c) => c + _kPrivate));

/// [text] for a double-quoted shell string: what the shell would act on is escaped, an accented letter is written `~233~`, and
/// each [shellValue] in it is code again.
String shellText(String text) {
  final out = StringBuffer();
  for (final r in text.runes) {
    final ch = String.fromCharCode(r);
    if (r >= _kPrivate && r < _kPrivate + 128) {
      out.writeCharCode(r - _kPrivate);
    } else if (r > 126) {
      out.write('~$r~');
    } else {
      if (r'\"$`'.contains(ch)) out.write(r'\');
      out.write(ch);
    }
  }
  return out.toString();
}

/// Works out each letter's two or three bytes, so the function is one size however many letters a language has. Naming them
/// one by one put a Chinese script's fault email past the 7,940th byte (ID-1124). `LC_ALL=C` makes `%c` write a byte in
/// every awk; the router's was seen to on 2026-12-26.
const String _kUtf8Awk = 'u8() { LC_ALL=C awk \'{o = ""; s = \$0; while (match(s, /~[0-9]+~/)) {c = substr(s, RSTART + 1, RLENGTH - 2) + 0; '
    'if (c < 2048) b = sprintf("%c%c", 192 + int(c / 64), 128 + c % 64); '
    'else b = sprintf("%c%c%c", 224 + int(c / 4096), 128 + int(c / 64) % 64, 128 + c % 64); '
    'o = o substr(s, 1, RSTART - 1) b; s = substr(s, RSTART + RLENGTH)} print o s}\'; }';

/// The same for an alphabet that [compactLetters] shortens, whose runs it reads too. Written without the spaces awk doesn't need, as
/// it is in the part of the script with a limit.
const String _kUtf8RunsAwk = 'u8() { LC_ALL=C awk \'function b(c){return c<2048?sprintf("%c%c",192+int(c/64),128+c%64):'
    'sprintf("%c%c%c",224+int(c/4096),128+int(c/64)%64,128+c%64)}'
    '{h="0123456789abcdef";o="";s=\$0;while(match(s,/~[0-9]+(:[0-9a-f .,()-]+)?~/)){'
    'r=substr(s,RSTART+1,RLENGTH-2);o=o substr(s,1,RSTART-1);s=substr(s,RSTART+RLENGTH);'
    'if(!(i=index(r,":")))o=o b(r+0);else while(x=substr(r,++i,1))'
    'o=o ((k=index(h,x))?b(256*r+16*k+index(h,substr(r,++i,1))-17):x)}print o s}\'; }';

/// The blocks of 256 letters that hold a whole alphabet: Cyrillic, Arabic, and the Japanese kana where [letters] have any. Chinese
/// has its full stop and quotes in the kana's block, and is left as it was (ID-1049).
Set<int> _runBlocks(Iterable<int> letters) => {0x04, 0x06, if (letters.any((r) => r > 0x3040 && r < 0x3100)) 0x30};

/// [script] with each run of letters from one such alphabet, and the spaces and plain punctuation in it, written once: `~6:27 44~` for `~1575~ ~1604~`.
/// Arabic at six characters a letter put the fault email past the 7,940th byte (ID-1050). A script in another alphabet is left as
/// it is, to the byte. Only for text the script reads through `u8`.
String compactLetters(String script) {
  final blocks = _runBlocks(RegExp(r'~(\d+)~').allMatches(script).map((m) => int.parse(m[1]!)));
  return script.replaceAllMapped(RegExp(r'~\d+~(?:[ .,()-]*~\d+~)*'), (m) => _compactRun(m[0]!, blocks));
}

String _compactRun(String run, Set<int> blocks) {
  final out = StringBuffer();
  var block = -1;
  void end() {
    if (block >= 0) out.write('~');
    block = -1;
  }

  for (final part in RegExp(r'([ .,()-]*)~(\d+)~').allMatches(run)) {
    final code = int.parse(part[2]!), its = code >> 8;
    if (its != block) end();
    out.write(part[1]);
    if (!blocks.contains(its)) {
      out.write('~$code~');
      continue;
    }
    if (block < 0) out.write('~$its:');
    block = its;
    out.write((code & 0xFF).toRadixString(16).padLeft(2, '0'));
  }
  end();
  return out.toString();
}

/// The shell function that turns each `~233~` in what it reads into that letter's UTF-8 bytes, so the script stays ASCII.
/// With no such letter in [texts], it passes what it reads straight on.
String utf8ShellFunction(Iterable<String> texts) {
  final letters = texts.expand((t) => t.runes).where((r) => r > 126 && (r < _kPrivate || r >= _kPrivate + 128));
  if (letters.isEmpty) return 'u8() { cat; }';
  final blocks = _runBlocks(letters);
  return letters.any((r) => blocks.contains(r >> 8)) ? _kUtf8RunsAwk : _kUtf8Awk;
}

final RegExp _marker = RegExp(r'\{\{(en:)?(\w+)\}\}');

/// Where the script's [utf8ShellFunction] goes.
const String kUtf8FunctionPlaceholder = '__U8__';

/// [script] with its words in [l]'s language, and the router log's in English.
String fillEmailWords(String script, AppLocalizations l) {
  final email = emailWords(l);
  final log = emailWords(englishL10n, log: true);
  return script.replaceAll(kUtf8FunctionPlaceholder, utf8ShellFunction(_plainWords(l))).replaceAllMapped(_marker, (m) {
    final text = (m.group(1) == null ? email : log)[m.group(2)];
    if (text == null) throw StateError('the script names a word it is not given: ${m.group(0)}');
    return shellText(text);
  });
}

// The script's variables, as the strings are given them.
final String _slot = shellValue(r'$IFACE');
final String _attempt = shellValue(r'${CNT:-1}');
final String _minutes = shellValue(r'$NEXTIN');
final String _nextAt = shellValue(r'$NEXTAT');
final String _duration = shellValue(r'$DOWNDUR');
final String _server = shellValue(r'${SRVNAME:-$SRVADDR}');
final String _dns = shellValue(r'$DNS1');
final String _devices = shellValue(r'$NAMES');
final String _guarded = shellValue(r'$GUARDED');
final String _pinned = shellValue(r'$PINNED');
final String _noun = shellValue(r'$DEVS');
final String _http = shellValue(r'$HTTP');
final String _region = shellValue(r'$REGION');
final String _first = shellValue(r'$1');
final String _detail = shellValue(r'$3');

/// The words that are read as plain text rather than HTML: the subject's, and the fault email's.
List<String> _plainWords(AppLocalizations l) => [
      ..._subjectWords(l).values,
      ..._faultWords(l, log: false).values,
      l.mailWhatHappened,
      l.mailWhatToDo,
      l.mailRowEvent,
      l.mailRowTime,
      l.mailRowWatchdog,
    ];

/// Every word the script names, by name, with the script's own variables in place of its values. [log] is the reading for the
/// router's log, where a sentence that holds another one takes that one's log reading too.
Map<String, String> emailWords(AppLocalizations l, {bool log = false}) => {
      ..._subjectWords(l),
      ..._faultWords(l, log: log),
      ..._pageWords(l),
      ..._tileWords(l),
      ..._timelineWords(l),
      ..._protectionWords(l),
      ..._eventWords(l),
      ..._failureWords(l, log: log),
    };

Map<String, String> _subjectWords(AppLocalizations l) => {
      'mailSubjectDefault': l.mailSubjectDefault,
      'mailStatusSuccess': l.mailStatusSuccess,
      'mailStatusFailed': l.mailStatusFailed,
      'mailStatusRecovered': l.mailStatusRecovered,
      'mailStatusError': l.mailStatusError,
    };

/// A damaged script, and errors a run left behind. These sit in the first 7,940 bytes of the script (ID-484).
Map<String, String> _faultWords(AppLocalizations l, {required bool log}) {
  final errors = log ? shellValue(r'$ERRS') : _detail;
  final about = l.screenAbout;
  return {
    'mailFaultOpening': l.mailFaultOpening,
    'mailFaultWhatToDo': l.mailFaultWhatToDo(l.aboutUpdateScript, about, l.screenRouterLog),
    'mailFaultLater': l.mailFaultLater,
    'mailLoginReminder': l.mailLoginReminder,
    'mailRowRouter': l.mailRowRouter,
    'mailFaultWatchdog': l.mailFaultWatchdog(shellValue(r'watchdog_$IFACE.sh'), shellValue(r'$DAMBYTES'), about),
    'mailFaultGuard': l.mailFaultGuard('guard.sh', _detail, shellValue(r'$4'), about),
    'mailFaultMerlinGuard': l.mailFaultMerlinGuard('merlin-guard.sh', _detail, about),
    'mailFaultGuardErrors': l.mailFaultErrors(l.mailFaultWhoGuard, errors),
    'mailFaultBootErrors': l.mailFaultErrors(l.mailFaultWhoBoot, errors),
    'mailFaultRunErrors': l.mailFaultErrors(l.mailFaultWhoRun, errors),
  };
}

/// Headings, row names, and the banner's sentences.
Map<String, String> _pageWords(AppLocalizations l) => {
      'mailWhatHappened': l.mailWhatHappened,
      'mailWhatToDo': l.mailWhatToDo,
      'mailChecks': l.mailChecks,
      'mailTimeline': l.mailTimeline,
      'mailRouter': l.mailRouter,
      'mailRowEvent': l.mailRowEvent,
      'mailRowFailedCheck': l.mailRowFailedCheck,
      'mailRowKillSwitch': l.mailRowKillSwitch,
      'mailRowAttempt': l.mailRowAttempt,
      'mailRowNextAttempt': l.mailRowNextAttempt,
      'mailRowInterval': l.mailRowInterval,
      'mailRowName': l.mailRowName,
      'mailRowModel': l.mailRowModel,
      'mailRowTime': l.mailRowTime,
      'mailRowUptime': l.mailRowUptime,
      'mailRowWatchdog': l.mailRowWatchdog,
      'mailMinutes': l.mailMinutes(shellValue(r'$INTERVAL')),
      'mailModelValue': l.mailModelValue(
          shellValue(r'$(nvram get productid)'), shellValue(r'$(nvram get firmver).$(nvram get buildno)_$(nvram get extendno)')),
      'mailDeployedBy': l.mailDeployedBy(shellValue(r'$IFACE:$DESC'), shellValue(r'$APPVER')),
      'mailMissed': l.mailMissed(shellValue(r'$MISSED'), shellValue(r'$MISSEDAT')),
      'mailUnknownMoment': l.mailUnknownMoment,
      'mailOpenDeployed': l.mailOpenDeployed,
      'mailOpenDeployFailed': l.mailOpenDeployFailed,
      'mailOpenRecovered': l.mailOpenRecovered,
      'mailOpenRebuilt': l.mailOpenRebuilt,
      'mailOpenFailed': l.mailOpenFailed,
      'mailPreDeployed': l.mailPreDeployed(_server),
      'mailPreDeployFailed': l.mailPreDeployFailed,
      'mailPreRebuilt': l.mailPreRebuilt(shellValue(r'$PREDUR'), _server),
      'mailForUnknownTime': l.mailForUnknownTime,
      'mailPreRecovered': l.mailPreRecovered(shellValue(r'$PREDUR')),
      'mailAfterUnknownTime': l.mailAfterUnknownTime,
      'mailPreFailed': l.mailPreFailed,
      'mailPreFailedNext': l.mailPreFailedNext(_nextAt),
      'mailCauseDown': l.mailCauseDown,
      'mailCauseLogin': l.mailCauseLogin(l.mailWhatToDo),
    };

/// The tiles, and the checks after a rebuild.
Map<String, String> _tileWords(AppLocalizations l) => {
      'mailTileWasDown': l.mailTileWasDown,
      'mailTileIsDown': l.mailTileIsDown,
      'mailTileUnknown': l.mailTileUnknown,
      'mailTileLastGood': l.mailTileLastGood(shellValue(r'$LASTGOODT')),
      'mailTileUpFor': l.mailTileUpFor(shellValue(r'$UPFOR')),
      'mailTileNoCheck': l.mailTileNoCheck,
      'mailTileConnected': l.mailTileConnected,
      'mailTileReconnected': l.mailTileReconnected,
      'mailTilePing': l.mailTilePing(shellValue(r'$SRVRTT')),
      'mailTileHandshake': l.mailTileHandshake(shellValue(r'$AGE')),
      'mailTileWasServer': l.mailTileWasServer(shellValue(r'$PREVSERVER')),
      'mailTileExit': l.mailTileExit(shellValue(r'$EXITIP${EXITPLACE:+, $EXITPLACE}')),
      'mailTileFailedRebuilds': l.mailTileFailedRebuilds,
      'mailTileRecoveredBefore': l.mailTileRecoveredBefore,
      'mailTileSinceSuccess': l.mailTileSinceSuccess,
      'mailCheckHandshake': l.mailCheckHandshake(shellValue(r'$SRVNAME')),
      'mailCheckHandshakeUnnamed': l.mailCheckHandshake(l.mailTheServer),
      'mailCheckDnsOk': l.mailCheckDnsOk,
      'mailCheckDnsBad': l.mailCheckDnsBad(_dns),
      'mailCheckExitOk': l.mailCheckExitOk(shellValue(r'$EXITIP')),
      'mailCheckExitBad': l.mailCheckExitBad,
    };

Map<String, String> _timelineWords(AppLocalizations l) => {
      'mailTimeLastGood': l.mailTimeLastGood,
      'mailTimeFirstFail': l.mailTimeFirstFail(shellValue(r'$FIRSTWHY')),
      'mailTimeWan': l.mailTimeWan(shellValue(r'$WANC'), shellValue(r'$(clk "$WANL")')),
      'mailTimeNamesLost': l.mailTimeNamesLost(_attempt),
      'mailTimeLost': l.mailTimeLost(_attempt),
      'mailTimeRebuilt': l.mailTimeRebuilt(_server),
      'mailTimeRecovered': l.mailTimeRecovered,
      'mailTimeDownFor': l.mailTimeDownFor(_duration),
      'mailTimeFailed': l.mailTimeFailed(_attempt, shellValue(r'$DETAIL')),
      'mailTimeNext': l.mailTimeNext(_nextAt, _minutes),
      'mailAttemptValue': l.mailAttemptValue(_attempt),
      'mailAttemptsRecovered': l.mailAttemptsRecovered(shellValue(r'$PRIORFAILS')),
      'mailNextValue': l.mailNextValue(_nextAt, _minutes),
    };

/// What holds the devices while the tunnel is down, and the notes under it: SAFETY strings, on both firmwares.
Map<String, String> _protectionWords(AppLocalizations l) => {
      'mailNoteDefault': l.mailNoteDefault,
      'mailNoteList': l.mailNoteList,
      'mailListFallback': l.mailListFallback(shellValue(r'$SLDATE')),
      'mailUnknownDate': l.mailUnknownDate,
      'mailKillNone': l.mailKillNone,
      'mailKillUp': l.mailKillUp(_devices),
      'mailKillFixed': l.mailKillFixed(_devices),
      'mailKillDown': l.mailKillDown(_devices),
      'mailKillPartial': l.mailKillPartial(_guarded, _pinned, _noun, _devices, l.screenDevices),
      'mailDeviceOne': l.mailDeviceOne,
      'mailDeviceMany': l.mailDeviceMany,
      'mailDefaultUse': l.mailDefaultUse,
      'mailDefaultUp': l.mailDefaultUp,
      'mailDefaultFixed': l.mailDefaultFixed,
      'mailDefaultDown': l.mailDefaultDown,
      'mailKillMerlinUp': l.mailKillMerlinUp,
      'mailKillMerlinFixed': l.mailKillMerlinFixed,
      'mailKillMerlinDown': l.mailKillMerlinDown,
      'mailKillMerlinOff': l.mailKillMerlinOff,
      'mailKillGuardUp': l.mailKillGuardUp(_devices),
      'mailKillGuardFixed': l.mailKillGuardFixed(_devices),
      'mailKillGuardDown': l.mailKillGuardDown(_devices),
      'mailKillGuardPartial': l.mailKillGuardPartial(_guarded, _pinned, _noun, _devices, l.screenDevices),
    };

/// What a run did, and why the first check of an outage failed.
Map<String, String> _eventWords(AppLocalizations l) {
  final attempt = shellValue(r'$CNT');
  final handshake = shellValue(r'$HSDESC');
  final count = shellValue(r'$PRIORFAILS');
  return {
    'mailEventDeployed': l.mailEventDeployed,
    'mailEventRebuilt': l.mailEventRebuilt(attempt),
    'mailEventDnsFixed': l.mailEventDnsFixed(attempt),
    'mailEventDnsDead': l.mailEventDnsDead(attempt, _dns),
    'mailEventDnsDeadDefault': l.mailEventDnsDeadDefault(attempt, _dns),
    'mailEventDnsUnknown': l.mailEventDnsUnknown(attempt),
    'mailEventRecoveredOne': l.mailEventRecoveredOne(_slot, handshake, count),
    'mailEventRecoveredMany': l.mailEventRecoveredMany(_slot, handshake, count),
    'mailHandshakeNote': l.mailHandshakeNote(shellValue(r'$AGE')),
    'mailWhyDown': l.mailWhyDown(_slot),
    'mailWhySilent': l.mailWhySilent(shellValue(r'$PRIMARY_IP'), shellValue(r'$SECONDARY_IP')),
    'mailWhyDns': l.mailWhyDns(shellValue(r'${1#dns }')),
    'mailWhyOther': l.mailWhyOther,
  };
}

/// Why a rebuild stopped: each is said twice, in the router's log and in the email.
Map<String, String> _failureWords(AppLocalizations l, {required bool log}) {
  final reason = shellValue(log ? r'$CURLL' : r'$CURLE');
  final end = shellValue(log ? r'$ENDL' : r'$ENDE');
  final server = shellValue(r'$BEST_CN');
  return {
    'mailFailNoDesc': l.mailFailNoDesc(shellValue(r'${K}desc')),
    'mailFailNoJq': l.mailFailNoJq,
    'mailFailNoUser': l.mailFailNoUser,
    'mailFailCert': leftToRight(l.mailFailCert(leftToRightPart(shellValue(r'$CACERT'), l)), l),
    'mailFailNothing': l.mailFailNothing,
    'mailFailLogin': l.mailFailLogin(_http, l.screenWatchdog, l.buttonCreateEdit, l.buttonSaveDeploy),
    'mailFailLoginDown': l.mailFailLoginDown(_http),
    'mailFailLoginSlow': l.mailFailLoginSlow(end),
    'mailFailLoginUnreached': l.mailFailLoginUnreached(reason, end),
    'mailFailLoginOdd': l.mailFailLoginOdd(_http),
    'mailFailLoginEmpty': l.mailFailLoginEmpty,
    'mailFailLoginOther': l.mailFailLoginOther(reason),
    'mailFailList': l.mailFailList(reason, end),
    'mailFailListForged': l.mailFailListForged(l.buttonSaveDeploy),
    'mailFailListUnread': l.mailFailListUnread(shellValue(r'$(head -n 1 "$TMPERR" | cut -c1-120)'), shellValue(r'$JQ')),
    'mailFailRegion': l.mailFailRegion(_region, shellValue(r'$ALLIDS')),
    'mailFailNoPing': l.mailFailNoPing(shellValue(r'$SRVCOUNT'), _region),
    'mailFailRegister': l.mailFailRegister(server, reason),
    'mailFailAddKey': l.mailFailAddKey(shellValue(r'$RSTATUS')),
    'mailFailAddKeyShort': l.mailFailAddKeyShort,
    'mailFailSkipped': l.mailFailSkipped(_slot),
    'mailFailNotUp': l.mailFailNotUp(_slot, shellValue(r'$WGFOUND')),
    'mailFailNoHandshake': l.mailFailNoHandshake(_slot),
    'mailCurlLookup': l.mailCurlLookup,
    'mailCurlConnect': l.mailCurlConnect,
    'mailCurlRefused': l.mailCurlRefused,
    'mailCurlSlow': l.mailCurlSlow,
    'mailCurlSecure': l.mailCurlSecure,
    'mailCurlTrust': l.mailCurlTrust,
    'mailCurlOther': l.mailCurlOther(_first),
    'mailEndPia': l.mailEndPia,
    'mailEndRouter': l.mailEndRouter(_first),
    'mailEndRouterTunnel': l.mailEndRouterTunnel(_first, _slot),
  };
}
