// test/release/readme_screenshots_test.dart - every README screenshot of the app, and the store's
// tablet shots, drawn by Flutter with invented details (ID-458, ID-517): every name, address, MAC and
// login made up, and the header's version this build's. A colour change or a new version is a rerun,
// not a session with a phone.
//
// Skipped unless asked for, since it writes into images/ and needs real fonts (a Mac's, or Windows').
// Then the crops, then both stores' sets, which are built from these:
//
//   python scripts/redraw-pictures.py 05.01 06.01
//
// Only the pictures of screens that changed: the others keep the build they were drawn at in their header (ID-1350). That
// script finds a picture's test by its name, so a test is named for the file it draws, or `tablet 07` for the tablet's.
//
// Phone shots are drawn at the Pixel 7 Pro's 1440 x 3120 the README's first screenshots were taken at,
// tablet ones at play-store/screenshots/tablet-source/'s 1600 x 2560. Flutter draws only the app, so the
// device's status bar and gesture handle are copied from a real screenshot over the top and bottom
// edges. Roboto is Flutter's own copy, Android's font; Menlo on a Mac, Droid Sans Mono on Windows,
// stands in for Android's monospace. The README's crops of a single dialog that no colour reaches (the
// region list, the PIA login, the email settings, the reboot countdown) are left as they were taken.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cfg_pia_wg/app_language.dart';
import 'package:cfg_pia_wg/widgets/install_binaries_dialog.dart';
import 'package:cfg_pia_wg/firmware.dart' show kStockJqPath, kStockMailsendPath;
import 'package:cfg_pia_wg/app_colors.dart';
import 'package:cfg_pia_wg/app_shell.dart';
import 'package:cfg_pia_wg/build_info_service.dart' show buildInfoChannel;
import 'package:cfg_pia_wg/device_assignment.dart' show kDeviceSourcesCommand;
import 'package:cfg_pia_wg/entitlement.dart';
import 'package:cfg_pia_wg/firmware.dart' show appVersionLabel, kStockBootDir, kStockJqPath;
import 'package:cfg_pia_wg/network_lookup.dart';
import 'package:cfg_pia_wg/router_facts.dart' show kRouterFactsCommand;
import 'package:cfg_pia_wg/tunnel_status.dart' show kSpeedMarker, kSpeedWanMarker, kTunnelStatusMarker;
import 'package:cfg_pia_wg/pia_service.dart';
import 'package:cfg_pia_wg/widgets/region_picker_sheet.dart';
import 'package:cfg_pia_wg/router_slot_service.dart' show RouterSlots, SlotInfo, kUpInterfacesCommand;
import 'package:cfg_pia_wg/screens/about_screen.dart';
import 'package:cfg_pia_wg/screens/dns_options_screen.dart';
import 'package:cfg_pia_wg/screens/dns_screen.dart';
import 'package:cfg_pia_wg/screens/log_screen.dart';
import 'package:cfg_pia_wg/screens/network_screen.dart';
import 'package:cfg_pia_wg/screens/router_log_screen.dart';
import 'package:cfg_pia_wg/screens/settings_screen.dart';
import 'package:cfg_pia_wg/screens/standalone_config_screen.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/session_controller.dart';
import 'package:cfg_pia_wg/widgets/app_button.dart';
import 'package:cfg_pia_wg/widgets/device_assignment_screen.dart';
import 'package:cfg_pia_wg/widgets/slot_text.dart';
import 'package:cfg_pia_wg/widgets/slot_modal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../router_dns_fixtures.dart';
import '../screen_checks.dart';
import '../watchdog_test_utils.dart';
import 'picture_build.dart';

const _wanted = bool.fromEnvironment('README_SHOT');

/// Builds the same screens in another language and draws nothing, so that text too long for its place fails (ID-444):
/// `flutter test --dart-define=README_SHOT=true --dart-define=FIT_LANGUAGE=es test/release/readme_screenshots_test.dart`
const _fitLanguage = String.fromEnvironment('FIT_LANGUAGE');

/// Draws every screen in another language: the README's under images/es/, which its Spanish copy shows and the store
/// screenshots are made from (ID-1080, ID-1119), and the tablet's under play-store/es/screenshots/.
/// `flutter test --dart-define=README_SHOT=true --dart-define=STORE_LANGUAGE=es --update-goldens test/release/readme_screenshots_test.dart`
const _storeLanguage = String.fromEnvironment('STORE_LANGUAGE');

/// The language the screens are built in; English when neither is asked for.
const _language = _fitLanguage != '' ? _fitLanguage : _storeLanguage;

/// Where [path]'s copy in [_storeLanguage] goes.
String _translated(String path) => path.startsWith('play-store/')
    ? path.replaceFirst('play-store/', 'play-store/$_storeLanguage/')
    : path.replaceFirst('images/', 'images/$_storeLanguage/');
final _flutterFonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
// Menlo on a Mac; Droid Sans Mono on Windows, which ARCHITECTURE 13.7 names as the close match for Android's Roboto Mono (ID-517, ID-775).
// A font installed for one user lives under %LOCALAPPDATA%, not in C:/Windows/Fonts.
final _cjk = Platform.isWindows ? 'C:/Windows/Fonts/msyh.ttc' : '/System/Library/Fonts/PingFang.ttc';
final _japanese = Platform.isWindows
    ? ['C:/Windows/Fonts/YuGothM.ttc', 'C:/Windows/Fonts/YuGothB.ttc']
    : ['/System/Library/Fonts/Hiragino Sans GB.ttc'];
final _arabic = Platform.isWindows
    ? ['C:/Windows/Fonts/NotoSansArabic-Regular.ttf', 'C:/Windows/Fonts/NotoSansArabic-Bold.ttf']
    : ['/System/Library/Fonts/SFArabic.ttf'];
const _fallback = ['SymbolsFallback', 'CjkFallback'];

/// A phone of another width, in points, for a mock-up or a fit check: `--dart-define=MOCK_WIDTH=320`.
const _mockWidth = int.fromEnvironment('MOCK_WIDTH');
final _symbols = Platform.isWindows ? 'C:/Windows/Fonts/seguisym.ttf' : '/System/Library/Fonts/Apple Symbols.ttf';
final _mono = Platform.isWindows ? '${Platform.environment['LOCALAPPDATA']}/Microsoft/Windows/Fonts/DroidSansMono.ttf' : '/System/Library/Fonts/Menlo.ttc';
var _realShot = 'images/02.0-router-slot-management.png';

/// Draws what is on screen to [path], and records the build it was drawn at: test/unit/picture_builds_test.dart fails when they differ.
Future<void> _draw(String path) async {
  if (_language != '') expect(currentL10n.localeName, _language, reason: '$path was not built in it');
  expect(textFaults('CjkFallback'), isEmpty, reason: path); // ID-1158
  expect(find.textContaining(RegExp(r'\$\d')), findsNothing, reason: '$path: a stand-in was never filled in');
  for (final p in find.byType(RichText).evaluate().map((e) => e.renderObject).whereType<RenderParagraph>().where((p) => p.textDirection == TextDirection.rtl)) {
    final rest = p.text.toPlainText().replaceAll(RegExp('\u2066[^\u2069]*\u2069'), '');
    expect(leftToRight(rest), rest, reason: '$path: an address drawn from the right (ID-1050)');
  }
  if (_fitLanguage != '') return;
  if (_storeLanguage != '') path = _translated(path);
  await expectLater(find.byType(Stack).first, matchesGoldenFile('../../$path'));
  if (!autoUpdateGoldenFiles) return;
  recordPicture(path);
}

/// The phone's own bars in [_realShot], in pixels: the status bar above the header, the gesture handle below.
double _statusBar = 145, _gestureBar = 80;
Size _screen = const Size(1440, 3120);
// Not the Pixel 7 Pro's default 3.5: the README's screenshots were taken at a smaller display size,
// with text 0.85 of the default's width ("by Exponentially Digital" 284 px against 336).
double _dpr = 3.0;

/// The 10-inch tablet the store's tablet shots were taken on (play-store/screenshots/tablet-source/),
/// for the rest of the test that calls it: 1600 x 2560 at 2.0, its own status bar and gesture handle.
void _usePhone() {
  _realShot = 'images/02.0-router-slot-management.png';
  _statusBar = 145;
  _gestureBar = 80;
  _screen = const Size(1440, 3120);
  _dpr = 3.0;
}

void _useTablet() {
  _realShot = 'play-store/screenshots/tablet-source/05.png';
  _statusBar = 60;
  _gestureBar = 80;
  _screen = const Size(1600, 2560);
  _dpr = 2.0;
}

Future<void> _load(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

/// The tunnels in images/02.0, each with an invented exit: every address is from the ranges kept for
/// documentation, and every provider is made up.
const _tunnels = <int, (String, String)>{
  5: ('pia-aus_melbourne', '{"ip":"203.0.113.45","cty":"Melbourne","cn":"Australia","isp":"Example Hosting AU"}'),
  4: ('pia-in', '{"ip":"203.0.113.78","cty":"Mumbai","cn":"India","isp":"Example Hosting IN"}'),
  3: ('pia-sg', '{"ip":"198.51.100.23","cty":"Singapore","cn":"Singapore","isp":"Example Hosting SG"}'),
  2: ('pia-italy', '{"ip":"198.51.100.61","cty":"Milan","cn":"Italy","isp":"Example Hosting IT"}'),
  1: ('pia-uk', '{"ip":"192.0.2.114","cty":"London","cn":"United Kingdom","isp":"Example Hosting UK"}'),
};

RecordingSSHClient _router() => RecordingSSHClient(responder: (cmd) {
      if (cmd == 'nvram get 3rd-party') return ''; // stock, as every README screenshot is
      if (cmd == kUpInterfacesCommand) return _tunnels.keys.map((s) => 'wgc$s').join(' ');
      final desc = RegExp(r'^nvram get wgc(\d)_desc$').firstMatch(cmd);
      if (desc != null) return _tunnels[int.parse(desc.group(1)!)]?.$1 ?? '';
      if (cmd.contains(kTunnelLookupMarker)) {
        return [for (final e in _tunnels.entries) '\n$kTunnelLookupMarker${e.key}\n${e.value.$2}'].join();
      }
      // ID-600, ID-604, ID-706: invented, as every figure here is.
      if (cmd == kRouterFactsCommand) {
        // The reconfigure counts (ID-740) are invented too.
        return 'WAN=203.0.113.200\nDDNSON=1\nDDNS=myhome.example.net\nHOST=router\nDOMAIN=home.example.net\nLAN=192.168.50.1\n'
            'RECOK=47\nRECFAIL=3\nRECSINCE=2026-11-02\n';
      }
      if (cmd.contains(kTunnelStatusMarker)) {
        return [
          for (final e in _tunnels.entries)
            '\n$kTunnelStatusMarker${e.key}\nnow 1000000\nhs ${999990 - e.key * 7}\nxfer ${1100000000 + e.key * 90000000} ${210000000 + e.key * 11000000}\n'
                'ep ${e.value.$2.split('"ip":"')[1].split('"')[0].replaceFirst(RegExp(r'\d+$'), '9')}:1337\nrb ${e.key == 4 ? 1 : 0}\n'
        ].join();
      }
      if (cmd.contains(kSpeedWanMarker)) {
        // The Router card's own test (ID-736), invented: 360 Mbps down and 48 up over the 20 seconds, latency 12 ms.
        return '@@SPEED wan\nH 200\nL 0.19\nL 0.012\nL 0.013\nL 0.012\nL 0.014\nL 0.013\n'
            '${'D 225000000 5.0\n' * 4}${'U 30000000 5.0\n' * 4}';
      }
      if (cmd.contains(kSpeedMarker)) {
        // 87 Mbps down and 41 up from the bytes moved over the 20 seconds, latency 33 ms and jitter 2.
        return '@@SPEED wgc5\nH 200\nT 30.1\nT 31.4\nT 30.8\nT 32.0\nT 31.1\nT 30.5\nT 31.7\nT 30.9\nL 0.19\nL 0.032\nL 0.034\nL 0.031\nL 0.033\nL 0.035\n'
            '${'D 54375000 5.0\n' * 4}${'U 25625000 5.0\n' * 4}';
      }
      return '';
    });

/// [app], with the real screenshot's status bar and gesture handle laid over its edges.
Widget _phone(Widget app, MemoryImage real) {
  final width = _screen.width / _dpr;
  Widget strip({required bool top}) => Positioned(
        left: 0,
        right: 0,
        top: top ? 0 : null,
        bottom: top ? null : 0,
        height: (top ? _statusBar : _gestureBar) / _dpr,
        child: ClipRect(
          child: OverflowBox(
            alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
            maxHeight: double.infinity,
            child: Image(image: real, width: width, fit: BoxFit.fitWidth),
          ),
        ),
      );
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(children: [Positioned.fill(child: app), strip(top: true), strip(top: false)]),
  );
}

/// PIA's region list as 02.01 shows it: invented counts, real region names.
class _ShotPia extends PiaService {
  @override
  Future<List<Region>> fetchRegions({void Function(String)? onProgress}) async => [
        for (final (id, n) in const [
          ('ad', 2), ('ae', 3), ('al', 3), ('ar', 3), ('au_adelaide-pf', 2), ('au_australia-so', 3), ('au_brisbane-pf', 3),
          ('aus', 3), ('aus_melbourne', 3), ('aus_perth', 2), ('austria', 3), ('ba', 2), ('bahamas', 3), ('be', 3),
        ])
          Region(id: id, wgServers: [for (var i = 0; i < n; i++) WgServer(ip: '203.0.113.${10 + i}', cn: id)]),
      ];
}

/// Every screenshot is of stock firmware unless its test says otherwise, as 04.8 does (ID-762). Set before each test, not
/// left to the tests before it: the firmware is global and its default is Merlin, so a shot run alone came out as Merlin.
/// Outside main, where `setUp` is flutter_test's and not main's own helper of that name.
/// The box a popup draws, not the whole screen its Dialog is laid out in.
Finder _dialogBox() => find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first;

void _stockBeforeEachShot() => setUp(() {
      useStock();
      if (_language != '') TestWidgetsFlutterBinding.instance.platformDispatcher.localesTestValue = [languageLocale(_language)];
    });

/// The lines APP LOG's picture shows, in each language it is drawn in.
const _appLog = <String, List<String>>{
  '': [
    'Connected to the router at 192.168.1.1, stock firmware.',
    'wgc5:pia-aus_melbourne enabled. Traffic confirmed through the tunnel.',
    'Watchdog for wgc5:pia-aus_melbourne deployed, checking every 5 minutes.',
    'wgc1:pia-uk: the PIA server took 4 seconds to answer.',
    'Devices: TABLET default -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Fail-closed guard on for 2 devices on wgc1.',
    'wgc3:pia-sg did not come up within 10 seconds, so it was turned off again.',
  ],
  'de': [
    'Mit dem Router unter 192.168.1.1 verbunden, Werksfirmware.',
    'wgc5:pia-aus_melbourne aktiviert. Datenverkehr durch den Tunnel bestätigt.',
    'Watchdog für wgc5:pia-aus_melbourne bereitgestellt, prüft alle 5 Minuten.',
    'wgc1:pia-uk: Der PIA-Server hat nach 4 Sekunden geantwortet.',
    'Geräte: TABLET Standard -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Ausfallsperre für 2 Geräte an wgc1 aktiv.',
    'wgc3:pia-sg wurde nicht innerhalb von 10 Sekunden aktiv und daher wieder ausgeschaltet.',
  ],
  'es': [
    'Conectado al router en 192.168.1.1, firmware de fábrica.',
    'wgc5:pia-aus_melbourne activado. Tráfico confirmado por el túnel.',
    'Vigilante de wgc5:pia-aus_melbourne instalado, revisa cada 5 minutos.',
    'wgc1:pia-uk: el servidor de PIA tardó 4 segundos en responder.',
    'Dispositivos: TABLET predeterminada -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Protección de fallo cerrado activa para 2 dispositivos en wgc1.',
    'wgc3:pia-sg no arrancó en 10 segundos, así que se volvió a apagar.',
  ],
  'fr': [
    'Connecté au routeur à 192.168.1.1, firmware d\'usine.',
    'wgc5:pia-aus_melbourne activé. Trafic confirmé par le tunnel.',
    'Chien de garde de wgc5:pia-aus_melbourne déployé, vérification toutes les 5 minutes.',
    'wgc1:pia-uk : le serveur PIA a mis 4 secondes à répondre.',
    'Appareils : TABLET par défaut -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Protection bloquante en place pour 2 appareils sur wgc1.',
    'wgc3:pia-sg ne s\'est pas monté en 10 secondes, il a donc été désactivé.',
  ],
  'nl': [
    'Verbonden met de router op 192.168.1.1, fabrieksfirmware.',
    'wgc5:pia-aus_melbourne ingeschakeld. Verkeer door de tunnel bevestigd.',
    'Watchdog geïnstalleerd voor wgc5:pia-aus_melbourne, controleert elke 5 minuten.',
    'wgc1:pia-uk: de PIA-server antwoordde na 4 seconden.',
    'Apparaten: TABLET Standaard -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Blokkering bij uitval actief voor 2 apparaten op wgc1.',
    'wgc3:pia-sg werd niet binnen 10 seconden actief en is daarom weer uitgeschakeld.',
  ],
  'ar': [
    'تم الاتصال بالراوتر على 192.168.1.1، برنامج المصنع الثابت.',
    'شُغّل wgc5:pia-aus_melbourne. تم التأكد من مرور البيانات عبر النفق.',
    'ثُبّت المراقب لـ wgc5:pia-aus_melbourne، ويفحص كل 5 دقائق.',
    'wgc1:pia-uk: استجاب خادم PIA بعد 4 ثوانٍ.',
    'الأجهزة: TABLET من الافتراضي إلى wgc1:pia-uk، وLAPTOP من الإنترنت إلى wgc1:pia-uk.',
    'حماية الحظر عند التعطل مفعّلة لجهازين على wgc1.',
    'لم يبدأ wgc3:pia-sg خلال 10 ثوانٍ، لذا أُوقف من جديد.',
  ],
  'zh': [
    '已连接到位于 192.168.1.1 的路由器，原厂固件。',
    'wgc5:pia-aus_melbourne 已启用。已确认流量经过隧道。',
    'wgc5:pia-aus_melbourne 的看门狗已部署，每 5 分钟检查一次。',
    'wgc1:pia-uk：PIA 服务器用了 4 秒才响应。',
    '设备：TABLET 默认 -> wgc1:pia-uk，LAPTOP 互联网 -> wgc1:pia-uk。',
    '故障阻断防护已对 wgc1 上的 2 台设备生效。',
    'wgc3:pia-sg 10 秒内没有建立起来，因此又关闭了。',
  ],
  'zh_Hant': [
    '已連線至位於 192.168.1.1 的路由器，原廠韌體。',
    'wgc5:pia-aus_melbourne 已啟用。已確認流量經過通道。',
    'wgc5:pia-aus_melbourne 的看門狗已部署，每 5 分鐘檢查一次。',
    'wgc1:pia-uk：PIA 伺服器花了 4 秒才回應。',
    '裝置：TABLET 預設 -> wgc1:pia-uk，LAPTOP 網際網路 -> wgc1:pia-uk。',
    '故障阻斷防護已對 wgc1 上的 2 台裝置生效。',
    'wgc3:pia-sg 10 秒內沒有建立起來，因此又關閉了。',
  ],
  'it': [
    'Connesso al router su 192.168.1.1, firmware di fabbrica.',
    'wgc5:pia-aus_melbourne attivato. Traffico attraverso il tunnel confermato.',
    'Watchdog installato per wgc5:pia-aus_melbourne, controlla ogni 5 minuti.',
    'wgc1:pia-uk: il server di PIA ha risposto dopo 4 secondi.',
    'Dispositivi: TABLET predefinita -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Blocco in caso di guasto attivo per 2 dispositivi su wgc1.',
    'wgc3:pia-sg non è diventato attivo entro 10 secondi, quindi è stato disattivato di nuovo.',
  ],
  'ja': [
    '192.168.1.1 のルーターに接続しました。純正ファームウェアです。',
    'wgc5:pia-aus_melbourne を有効化しました。トンネル経由の通信を確認しました。',
    'wgc5:pia-aus_melbourne にウォッチドッグを導入しました。5分ごとにチェックします。',
    'wgc1:pia-uk: PIA サーバーは4秒後に応答しました。',
    'デバイス: TABLET 既定 -> wgc1:pia-uk、LAPTOP インターネット -> wgc1:pia-uk。',
    'wgc1 の2台のデバイスで障害時遮断が有効です。',
    'wgc3:pia-sg は10秒以内に稼働しなかったため、再びオフにしました。',
  ],
  'pt': [
    'Conectado ao roteador em 192.168.1.1, firmware de fábrica.',
    'wgc5:pia-aus_melbourne ativado. Tráfego pelo túnel confirmado.',
    'Watchdog instalado para wgc5:pia-aus_melbourne, verifica a cada 5 minutos.',
    'wgc1:pia-uk: o servidor da PIA respondeu depois de 4 segundos.',
    'Dispositivos: TABLET padrão -> wgc1:pia-uk, LAPTOP Internet -> wgc1:pia-uk.',
    'Bloqueio em caso de falha ativo para 2 dispositivos no wgc1.',
    'wgc3:pia-sg não ficou ativo em 10 segundos, então foi desativado de novo.',
  ],
  'ru': [
    'Подключено к роутеру 192.168.1.1, заводская прошивка.',
    'wgc5:pia-aus_melbourne включён. Трафик через туннель подтверждён.',
    'Сторож для wgc5:pia-aus_melbourne установлен, проверка каждые 5 минут.',
    'wgc1:pia-uk: сервер PIA ответил через 4 секунды.',
    'Устройства: TABLET по умолчанию -> wgc1:pia-uk, LAPTOP Интернет -> wgc1:pia-uk.',
    'Блокировка при сбое включена для 2 устройств на wgc1.',
    'wgc3:pia-sg не заработал за 10 секунд, поэтому снова отключён.',
  ],
};

void main() {
  _stockBeforeEachShot();
  final fontsThere =[_mono, _symbols, '$_flutterFonts/Roboto-Regular.ttf', _realShot].every((p) => File(p).existsSync());

  Future<MemoryImage> setUp(WidgetTester tester) async {
    await _load('Roboto', [for (final w in ['Regular', 'Medium', 'Bold']) '$_flutterFonts/Roboto-$w.ttf']);
    // Text with a size but no family falls back to the test's own font, which draws blocks; on a
    // phone it is the system font, which Roboto is on Android (ID-517).
    for (final family in ['FlutterTest', 'Ahem']) {
      await _load(family, [for (final w in ['Regular', 'Medium', 'Bold']) '$_flutterFonts/Roboto-$w.ttf']);
    }
    await _load('monospace', [_mono]);
    // Droid Sans Mono has no arrow or badge symbols (the arrows of DNS PATHS, the dot, diamond, envelope and flag of the slot badges), which a
    // phone takes from its own fallback fonts: Segoe UI Symbol here, Apple Symbols on a Mac.
    await _load('SymbolsFallback', [_symbols]);
    // Chinese, which neither Roboto nor the monospace stand-in has and a phone takes from its own fonts (ID-1124).
    if (_language.startsWith('zh')) await _load('CjkFallback', [_cjk]);
    // Japanese has its own shapes for many of the same characters (ID-1049).
    if (_language == 'ja') await _load('CjkFallback', _japanese);
    // Arabic, the same way; Noto Sans Arabic is what an Android phone draws it with (ID-1050).
    if (_language == 'ar') await _load('CjkFallback', _arabic);
    await _load('MaterialIcons', ['$_flutterFonts/MaterialIcons-Regular.otf']);
    final version = RegExp(r'^version:\s*([\d.]+)\+(\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    PackageInfo.setMockInitialValues(
        appName: 'cfg-pia-wg', packageName: 'cfg_pia_wg', version: version.group(1)!, buildNumber: version.group(2)!, buildSignature: '');
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = _mockWidth == 0 || _screen.width != 1440 ? _dpr : _screen.width / _mockWidth;
    tester.view.padding = FakeViewPadding(top: _statusBar, bottom: _gestureBar);
    tester.view.viewPadding = FakeViewPadding(top: _statusBar, bottom: _gestureBar);
    addTearDown(tester.view.reset);
    return MemoryImage(File(_realShot).readAsBytesSync());
  }

  /// Decodes the real screenshot, which a widget test only does outside its fake clock.
  Future<void> settle(WidgetTester tester, MemoryImage real) async {
    await tester.runAsync(() => precacheImage(real, tester.element(find.byType(Stack).first)));
    await tester.pumpAndSettle();
  }

  testWidgets('00.0-main-menu.png, with NETWORK', (tester) async {
    final real = await setUp(tester);
    final c = SessionController(tickInterval: const Duration(hours: 1));
    addTearDown(c.dispose);
    await tester.pumpWidget(_phone(PiaWgApp(controller: c, fontFamilyFallback: _fallback), real));
    await settle(tester, real);
    await _draw('images/00.0-main-menu.png');
    await tester.pumpWidget(const SizedBox());
  }, skip: !_wanted || !fontsThere);

  testWidgets('04.5-network.png, with invented addresses', (tester) async {
    useStock();
    final real = await setUp(tester);
    final ssh = _router();
    final c = SessionController(tickInterval: const Duration(hours: 1))
      ..routerIp = '192.168.50.1'
      ..sshUsername = 'admin'
      ..sshPassword = 'x'
      ..routerConnected = true;
    addTearDown(c.dispose);
    await tester.pumpWidget(_phone(PiaWgApp(controller: c, fontFamilyFallback: _fallback), real));
    await settle(tester, real);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.push(MaterialPageRoute<void>(
      settings: RouteSettings(name: AppDestination.network.routeName),
      builder: (_) => NetworkScreen(
        testClientFactory: (_, _, _) async => ssh,
        phoneLookup: () async =>
            const NetworkFacts(ip: '198.51.100.7', city: 'Sydney', country: 'Australia', provider: 'Example Broadband'),
        addressLookup: (_) async => '104.18.40.93',
        speedAddressLookup: () async => '104.16.0.1',
        clock: () => DateTime(2026, 11, 25, 14, 2),
      ),
    ));
    await tester.pumpAndSettle();
    // One tunnel's speed test run, so the card shows its figures with the time (ID-604, ID-703).
    await tester.ensureVisible(find.byKey(const Key('network_speed_wgc5')));
    await tester.tap(find.byKey(const Key('network_speed_wgc5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('network_speed_confirm')));
    await tester.pumpAndSettle();
    // And the Router card's own, over the internet connection (ID-736).
    await tester.ensureVisible(find.byKey(const Key('network_speed_wan')));
    await tester.tap(find.byKey(const Key('network_speed_wan')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('network_speed_confirm')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('network_heading')));
    await tester.pumpAndSettle();
    await _draw('images/04.5-network.png');
    await tester.pumpWidget(const SizedBox());
  }, skip: !_wanted || !fontsThere);

  // ── ID-517: the rest of the README's screens, redrawn for the new colours and this build's version ──

  // The stand-in monospace font has none of the arrows or badge symbols, so a picture drawn without the fallback shows a box or nothing where
  // DNS PATHS has its arrows and the slot badges have their dot, diamond, envelope and flag (reported 2026-11-30, ID-782). A symbol the fallback
  // font also lacks would measure the same with and without it.
  testWidgets('the fallback font draws every arrow and badge symbol the screens use', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle(); // the fonts just loaded ask for a frame
    double width(String glyph, List<String> fallback) => (TextPainter(
            text: TextSpan(text: glyph, style: TextStyle(fontFamily: 'monospace', fontSize: 40, fontFamilyFallback: fallback)),
            textDirection: TextDirection.ltr)
          ..layout())
        .width;
    for (final glyph in ['\u2192', '\u25CF', '\u2691', '\u25C6', '\u2709', '\u23F8']) {
      expect(width(glyph, const ['SymbolsFallback']), isNot(width(glyph, const [])), reason: 'U+${glyph.codeUnitAt(0).toRadixString(16)} has no glyph in the fallback font');
    }
    // The engine tells the framework the fonts changed, a moment after they load, and that asks for a frame: let it, before the test ends.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
  }, skip: !_wanted || !fontsThere);

  /// [screen] pushed over the app, as the menu would push it, then drawn to images/[name].
  Future<void> shoot(WidgetTester tester, String name, Widget screen,
      {SessionController? controller, String? route, Future<void> Function()? then}) async {
    final real = await setUp(tester);
    final c = controller ?? SessionController(tickInterval: const Duration(hours: 1));
    addTearDown(c.dispose);
    await tester.pumpWidget(_phone(PiaWgApp(controller: c, fontFamilyFallback: _fallback), real));
    await settle(tester, real);
    tester.state<NavigatorState>(find.byType(Navigator).last).push(MaterialPageRoute<void>(
          settings: RouteSettings(name: route),
          builder: (_) => screen,
        ));
    await tester.pumpAndSettle();
    if (then != null) await then();
    await _draw(name.contains('/') ? name : 'images/$name');
    await tester.pumpWidget(const SizedBox());
  }

  /// The five tunnels of images/02.0, all up; wgc5 and wgc1 with a watchdog and email alerting.
  RouterSlots slots() => RouterSlots(
        slots: {
          for (final e in _tunnels.entries)
            e.key: SlotInfo(
              index: e.key,
              desc: e.value.$1,
              enabled: true,
              killSwitch: false,
              watchdogActive: e.key == 5 || e.key == 1,
              watchdogConfigured: e.key == 5 || e.key == 1,
              emailAlerting: e.key == 5 || e.key == 1,
            ),
        },
        activeSlots: _tunnels.keys.toSet(),
        answeringSlots: _tunnels.keys.toSet(),
        routerDotServers: const {},
        isMerlin: false, // stock, as every README screenshot is
      );

  SlotModal slotScreen(SlotModalMode mode, SessionController c) => SlotModal(
        mode: mode,
        controller: c,
        connect: () async => _router(),
        initialSlots: slots(),
        helpersChecked: true,
        piaService: PiaService(),
        quietRefreshInterval: null,
      );

  // DEVICES (images/04.x): the five tunnels up, wgc5 and wgc1 with watchdogs; every name, address and MAC invented. The picker lists the tunnels that are
  // running first and a stopped one last, so only the pictures about a stopped tunnel stop wgc3: with it up the picker reads 5 4 3 2 1 (ID-782).
  const devTunnels = {5: ('pia-aus_melbourne', true), 4: ('pia-in', true), 3: ('pia-sg', true), 2: ('pia-italy', true), 1: ('pia-uk', true)};
  // name, ip, mac, slot (0 Internet, null the default), online
  const devices = [
    ('GamesConsole', '192.168.1.30', '00:1B:44:9C:5E:71', 0, true),
    ('KitchenTablet', '192.168.1.64', '00:3D:A2:18:4F:C0', 1, true),
    ('Laptop-Study', '192.168.1.20', '00:5E:77:B3:21:8D', 5, true),
    ('RoboVacuum', '192.168.1.87', '00:2C:90:47:D6:33', null, true),
    ('TABLET', '192.168.1.66', '00:4C:8E:21:7A:09', 1, true),
    ('TV-Lounge', '192.168.1.112', '00:9F:6A:D4:0B:57', 5, true),
    ('GuestPhone-5G', '192.168.1.99', 'EE:4A:31:D8:6C:92', null, false),
  ];
  const sep = '@@CFGPIAWG@@';
  RecordingSSHClient devRouter({bool stopped = false}) {
    bool running(int slot) => !(stopped && slot == 3);
    final clientlist = [
      for (final e in devTunnels.entries)
        '${e.value.$1}>WireGuard>${e.key}>>password>${running(e.key) ? 1 : 0}>${10 - e.key}>>>0>0>cfg-pia-wg'
    ].join('<');
    final policy = [
      for (final d in devices)
        if (d.$4 != null) '1>${d.$2}>>${d.$4 == 0 ? 0 : 10 - d.$4!}>'
    ].join('<');
    final reserved = [for (final d in devices) '<${d.$3}>${d.$2}>>${d.$1}'].join();
    final inventory = '{${[for (final d in devices) '"${d.$3}":{"name":"${d.$1}","online":${d.$5 ? 1 : 0}}'].join(',')}}';
    final cache = '{"maclist":[${[for (final d in devices) if (d.$5) '"${d.$3}"'].join(',')}],"ClientAPILevel":"5",'
        '${[for (final d in devices) if (d.$5) '"${d.$3}":{"nickName":"${d.$1}","ip":"${d.$2}","isOnline":"1"}'].join(',')}}';
    final up = [for (final e in devTunnels.entries) if (running(e.key)) '3: wgc${e.key}: <POINTOPOINT,NOARP,UP,LOWER_UP>'].join('\n');
    return RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('cfg_device_list')) {
        return ['', clientlist, policy, '5', reserved, '', '<RT-ABCD>192.168.1.1>00:BB:CC:DD:EE:FF>1', inventory, cache, '']
            .join('\n$sep\n');
      }
      if (cmd.contains('latest-handshakes')) {
        return [
          '',
          up,
          '10000',
          for (final m in RegExp(r'wg show wgc(\d) latest-handshakes').allMatches(cmd))
            running(int.parse(m.group(1)!)) ? 'peerkey=\t9950' : '',
          '',
        ].join('\n$sep\n');
      }
      if (cmd == 'nvram get vpnc_clientlist') return clientlist;
      if (cmd.contains('ip -o link show up')) return up;
      // A watchdog on wgc5 and wgc1: scheduled, with its script there.
      final wd = RegExp(r'^cru l \| grep -qw watchdog_wgc(\d)').firstMatch(cmd);
      if (wd != null) return wd.group(1) == '5' || wd.group(1) == '1' ? '1' : '0';
      return '';
    });
  }

  // The picker of each device the shots open: TABLET, moved to the stopped wgc3, and KitchenTablet.
  const tabletRow = 'row_00:4C:8E:21:7A:09', kitchenRow = 'row_00:3D:A2:18:4F:C0';

  /// The picker lists the tunnels as image 4 does, wgc5 down to wgc1: pick_5 is wgc5's, down to pick_9 for wgc1 (ID-782, reported 2026-11-30).
  Future<void> openPickerAndCheckOrder(WidgetTester tester, String row) async {
    await tester.ensureVisible(find.byKey(Key(row)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(row)));
    await tester.pumpAndSettle();
    // The list builds only what is on the screen, and a narrow phone doesn't show all five at once (ID-1232).
    if (_mockWidth != 0 && find.byKey(const Key('pick_9')).evaluate().isEmpty) return;
    final tops = [for (final i in [5, 6, 7, 8, 9]) tester.getTopLeft(find.byKey(Key('pick_$i'))).dy];
    expect(tops, orderedEquals(List.of(tops)..sort()), reason: 'the tunnels in the picker run wgc5, wgc4, wgc3, wgc2, wgc1');
  }

  Future<void> devicesShot(WidgetTester tester, String name, Future<void> Function() steps, {bool stopped = false}) async {
    useStock(); // the firmware is global; every README screenshot is of stock
    final ssh = devRouter(stopped: stopped);
    await shoot(tester, name, DeviceAssignmentScreen(testClientFactory: (_, _, _) async => ssh),
        route: AppDestination.deviceAssignment.routeName, then: () async {
      // The connect form, unless an earlier shot's session is still there to reuse.
      if (find.byKey(const Key('device_connect')).evaluate().isNotEmpty) {
        await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
        await tester.enterText(find.byType(TextFormField).at(1), 'admin');
        await tester.enterText(find.byType(TextFormField).at(2), 'x');
        await tester.pump();
        await tester.tap(find.byKey(const Key('device_connect')));
        await tester.pumpAndSettle();
      }
      await steps();
    });
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('04.0-device-assignment.png', (tester) async {
    await devicesShot(tester, '04.0-device-assignment.png', () async {});
  }, skip: !_wanted || !fontsThere);

  // ID-596: the one README image of a Merlin router. Its rules are invented: Laptop pinned to wgc1, a range to the internet
  // around it (which acts first, so DEVICES flags it), an OpenVPN rule, a switched-off one, and the app's own default.
  testWidgets('04.8-other-vpn-director-rules.png', (tester) async {
    useMerlin();
    addTearDown(useStock);
    const sepMerlin = '@@CFGPIAWG@@';
    const rulelist = '<1>Laptop>192.168.1.50>>WGC1<1>wanpin>192.168.1.48/28>>WAN<1>work-vpn>192.168.1.200/29>>OVPN1'
        '<0>old>192.168.1.9/32>>WGC2<1>default (cfg-pia-wg)>192.168.1.0/24>>WGC5';
    const slotsOut = '1>pia-uk>1\n2>pia-italy>1\n3>pia-sg>1\n4>pia-in>1\n5>pia-aus_melbourne>1';
    const names = '{"44:55:66:77:88:99":{"name":"laptop","online":1},"11:22:33:44:55:66":{"name":"box","online":1}}';
    const cache = '{"maclist":["11:22:33:44:55:66"],"ClientAPILevel":"5",'
        '"11:22:33:44:55:66":{"nickName":"Box","ip":"192.168.1.20","isOnline":"1"},'
        '"44:55:66:77:88:99":{"nickName":"Laptop","ip":"192.168.1.50","isOnline":"1"}}';
    final ssh = RecordingSSHClient(responder: (cmd) {
      if (cmd.contains('cfg_device_list')) {
        return [
          '', slotsOut, rulelist, '192.168.1.1', '255.255.255.0', '<11:22:33:44:55:66>192.168.1.20>>Box', '',
          '<RT-ABCD>192.168.1.1>AA:BB:CC:DD:EE:FF>1', names, cache, '', '0: from all lookup local', 'disabled', '',
        ].join('\n$sepMerlin\n');
      }
      if (cmd.contains('latest-handshakes')) {
        return ['', '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>', '10000', for (final _ in RegExp(r'wg show wgc(\d) latest-handshakes').allMatches(cmd)) 'peerkey=\t9950', '']
            .join('\n$sepMerlin\n');
      }
      if (cmd.contains('cat /jffs/openvpn/vpndirector_rulelist') || cmd.contains("cat '/jffs/openvpn/vpndirector_rulelist'")) return rulelist;
      if (cmd.startsWith('echo "1>')) return slotsOut;
      if (cmd.contains('ip -o link show up')) return '3: wgc1: <POINTOPOINT,NOARP,UP,LOWER_UP>';
      return '';
    });
    await shoot(tester, '04.8-other-vpn-director-rules.png', DeviceAssignmentScreen(testClientFactory: (_, _, _) async => ssh),
        route: AppDestination.deviceAssignment.routeName, then: () async {
      await tester.enterText(find.byType(TextFormField).first, '192.168.1.1');
      await tester.enterText(find.byType(TextFormField).at(1), 'admin');
      await tester.enterText(find.byType(TextFormField).at(2), 'x');
      await tester.pump();
      await tester.tap(find.byKey(const Key('device_connect')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('other_rules')));
      await tester.pumpAndSettle();
    });
  }, skip: !_wanted || !fontsThere);

  testWidgets('04.01-default-connection.png', (tester) async {
    await devicesShot(tester, '04.01-default-connection.png', () => tapKey(tester, 'default_picker'));
  }, skip: !_wanted || !fontsThere);

  testWidgets('04.02-assign-device.png', (tester) async {
    await devicesShot(tester, '04.02-assign-device.png', () => openPickerAndCheckOrder(tester, kitchenRow));
  }, skip: !_wanted || !fontsThere);

  testWidgets('04.03-assign-stopped-tunnel.png', (tester) async {
    await devicesShot(tester, '04.03-assign-stopped-tunnel.png', () => tapKey(tester, tabletRow), stopped: true);
  }, skip: !_wanted || !fontsThere);

  // ID-971: DELETE on an offline device's row, and the popup it opens when the device holds a DHCP reservation (the fixture reserves
  // every device). The device, its address and its MAC are invented.
  testWidgets('04.9-delete-stale-device.png', (tester) async {
    await devicesShot(tester, '04.9-delete-stale-device.png', () => tapKey(tester, 'delete_EE:4A:31:D8:6C:92'));
  }, skip: !_wanted || !fontsThere);

  testWidgets('04.031-assign-stopped-tunnel.png', (tester) async {
    await devicesShot(tester, '04.031-assign-stopped-tunnel.png', () async {
      await tapKey(tester, tabletRow);
      await tester.scrollUntilVisible(find.byKey(const Key('pick_7')), 100,
          scrollable: find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).last);
      await tapKey(tester, 'pick_7');
      await tapKey(tester, 'device_apply');
    }, stopped: true);
  }, skip: !_wanted || !fontsThere);

  SessionController connected() => SessionController(tickInterval: const Duration(hours: 1))
    ..routerIp = '192.168.1.1'
    ..sshUsername = 'router-admin'
    ..sshPassword = 'x'
    ..routerConnected = true;

  // ROUTER LOG: images/05.02's own lines, already invented (documentation addresses, made-up names).
  final guardLog = '$pictureDayBefore 21:04:11 dropbear[3112]: Password auth succeeded for router-admin from 192.168.1.20\n'
      '$pictureDayBefore 21:04:15 cfg-pia-wg: TABLET: default - wgc5:pia-aus_melbourne -> wgc1:pia-uk reassigned\n'
      '$pictureDayBefore 21:04:15 cfg-pia-wg: LAPTOP: Internet -> wgc1:pia-uk reassigned\n'
      '$pictureDayBefore 21:04:16 rc_service: service 20417:notify_rc restart_dnsmasq\n'
      '$pictureDayBefore 21:04:17 cfg-pia-wg: Fail-closed guard on for TABLET 192.168.1.21 (wgc1)\n'
      '$pictureDayBefore 21:04:17 cfg-pia-wg: Fail-closed guard on for LAPTOP 192.168.1.22 (wgc1)\n'
      '$pictureDayBefore 21:05:00 cfg-pia-wg: wgc1: Watchdog started for wgc1 [script $pictureLabel]\n'
      '$pictureDayBefore 21:05:00 cfg-pia-wg: wgc1: Checking wgc1 pia-uk connectivity\n'
      '$pictureDayBefore 21:05:00 cfg-pia-wg: wgc1: Handshake 52s ago\n'
      '$pictureDayBefore 21:05:01 cfg-pia-wg: wgc1: Router resolver OK\n'
      '$pictureDay 03:40:00 cfg-pia-wg: wgc1: Watchdog started for wgc1 [script $pictureLabel]\n'
      '$pictureDay 03:40:00 cfg-pia-wg: wgc1: Checking wgc1 pia-uk connectivity\n'
      '$pictureDay 03:40:12 cfg-pia-wg: wgc1: No handshake and both pings failed (8.8.8.8, 1.1.1.1)\n'
      '$pictureDay 03:40:13 cfg-pia-wg: wgc1: WAN has internet connectivity\n'
      '$pictureDay 03:40:13 cfg-pia-wg: wgc1: Connectivity lost; reconfiguring (attempt #1) [script $pictureLabel]\n'
      '$pictureDay 03:40:13 cfg-pia-wg: wgc1: Name lookups encrypted via security.cloudflare-dns.com (1.1.1.2)\n'
      '$pictureDay 03:40:14 cfg-pia-wg: wgc1: Requesting PIA token for user p123456789\n'
      '$pictureDay 03:40:15 cfg-pia-wg: wgc1: PIA token obtained (len=128)\n'
      '$pictureDay 03:40:16 cfg-pia-wg: wgc1: Servers: 2 candidates\n'
      '$pictureDay 03:40:17 cfg-pia-wg: wgc1: Latency to 192.0.2.51 (london404): 31ms\n'
      '$pictureDay 03:40:17 cfg-pia-wg: wgc1: Latency to 192.0.2.52 (london411): 29ms\n'
      '$pictureDay 03:40:19 rc_service: service 20981:notify_rc restart_vpnc\n'
      '$pictureDay 03:40:25 cfg-pia-wg: wgc1: Interface wgc1 is up\n'
      '$pictureDay 03:40:29 cfg-pia-wg: wgc1: Handshake 2s ago after 4s\n'
      '$pictureDay 03:40:29 cfg-pia-wg: wgc1: Reconfig SUCCESS: region pia-uk via 192.0.2.52:1337\n'
      '$pictureDay 03:40:33 cfg-pia-wg: wgc1: Alert email sent (SUCCESS)\n'
      '$pictureDay 03:45:00 cfg-pia-wg: wgc1: Watchdog started for wgc1 [script $pictureLabel]\n'
      '$pictureDay 03:45:00 cfg-pia-wg: wgc1: Handshake 31s ago';
  final plainLog = '$pictureDay 07:58:02 kernel: wgc5: renamed from wg0\n'
      '$pictureDay 07:58:04 rc_service: service 1903:notify_rc restart_vpnrouting0\n'
      '$pictureDay 08:00:00 cfg-pia-wg: wgc5: Watchdog started for wgc5 [script $pictureLabel]\n'
      '$pictureDay 08:00:00 cfg-pia-wg: wgc5: Checking wgc5 pia-aus_melbourne connectivity\n'
      '$pictureDay 08:00:00 cfg-pia-wg: wgc5: Handshake 14s ago\n'
      '$pictureDay 08:00:01 cfg-pia-wg: wgc5: Router resolver OK\n'
      '$pictureDay 08:00:00 cfg-pia-wg: wgc1: Watchdog started for wgc1 [script $pictureLabel]\n'
      '$pictureDay 08:00:00 cfg-pia-wg: wgc1: Checking wgc1 pia-uk connectivity\n'
      '$pictureDay 08:00:00 cfg-pia-wg: wgc1: Handshake 47s ago\n'
      '$pictureDay 08:00:01 cfg-pia-wg: wgc1: Router resolver OK\n'
      '$pictureDay 08:02:37 dropbear[4120]: Password auth succeeded for router-admin from 192.168.1.20\n'
      '$pictureDay 08:02:41 cfg-pia-wg: Connected from cfg-pia-wg $pictureLabel\n'
      '$pictureDay 08:05:00 cfg-pia-wg: wgc5: Watchdog started for wgc5 [script $pictureLabel]\n'
      '$pictureDay 08:05:00 cfg-pia-wg: wgc5: Handshake 19s ago';
  RecordingSSHClient logRouter(String body) => RecordingSSHClient(responder: (cmd) {
        if (cmd.contains('tail -c')) return '[$body]';
        if (cmd.contains('wc -c')) return '${body.length}\n0';
        return '';
      });
  for (final (name, body) in [('05.01-router-log.png', plainLog), ('05.02-router-log-guard.png', guardLog)]) {
    testWidgets(name, (tester) async {
      final ssh = logRouter(body);
      await shoot(tester, name, RouterLogScreen(testClientFactory: (_, _, _) async => ssh),
          controller: connected(), route: AppDestination.routerLog.routeName);
    }, skip: !_wanted || !fontsThere);
  }

  // The names DNS PATHS shows for the devices assigned to a tunnel or to the internet: the same devices DEVICES shows, not bare addresses.
  final deviceSources = [
    '',
    [for (final d in devices) '<${d.$3}>${d.$2}>>${d.$1}'].join(),
    '',
    '',
    '{${[for (final d in devices) '"${d.$3}":{"name":"${d.$1}","online":${d.$5 ? 1 : 0}}'].join(',')}}',
    '',
    '',
  ].join('\n$sep\n');

  // DNS PATHS for the same router as the other pictures: the five tunnels, the devices of DEVICES (two to wgc1, two to wgc5, one assigned to
  // the plain internet), the router's own lookups carried by wgc5, and the wgc5 watchdog's DoH server reached by the internet connection.
  final readmeRouting = kRoutingFixture
      .replaceAll('pia-aus_perth', 'pia-uk')
      .replaceAll('pia-au_adelaide-pf', 'pia-italy')
      .replaceAll('pia-au_brisbane-pf', 'pia-sg')
      .replaceFirst('vpnc_clientlist=', 'vpnc_clientlist=pia-in>WireGuard>4>>password>1>6>>>0>0>cfg-pia-wg<')
      .replaceFirst('wgc3_wd_doh_ip=1.1.1.2\n',
          'wgc3_wd_doh_ip=1.1.1.2\nwgc4_desc=pia-in\nwgc4_dns=9.9.9.9, 149.112.112.112\nwgc4_wd_check_interval=5\n'
              'wgc4_wd_doh_url=https://security.cloudflare-dns.com/dns-query\nwgc4_wd_doh_ip=1.1.1.2\n')
      .replaceFirst('<1>192.168.1.55>>9>', '<1>192.168.1.66>>9><1>192.168.1.64>>9><1>192.168.1.20>>5><1>192.168.1.112>>5><1>192.168.1.30>>0>')
      .replaceFirst(
          '-A VPN_FUSION -s 192.168.1.55/32 -d 192.168.1.254/32 -p udp -m udp --dport 53 -j DNAT --to-destination 9.9.9.9',
          [for (final ip in ['192.168.1.66', '192.168.1.64', '192.168.1.20', '192.168.1.112'])
            '-A VPN_FUSION -s $ip/32 -d 192.168.1.254/32 -p udp -m udp --dport 53 -j DNAT --to-destination 9.9.9.9'].join('\n'))
      .replaceFirst('192.168.1.55 9.9.9.9 9.9.9.9 from 192.168.1.55 dev wgc1 table 9 uid 0',
          '192.168.1.66 9.9.9.9 9.9.9.9 from 192.168.1.66 dev wgc1 table 9 uid 0\n192.168.1.64 9.9.9.9 9.9.9.9 from 192.168.1.64 dev wgc1 table 9 uid 0\n'
              '192.168.1.20 9.9.9.9 9.9.9.9 from 192.168.1.20 dev wgc5 table 5 uid 0\n192.168.1.112 9.9.9.9 9.9.9.9 from 192.168.1.112 dev wgc5 table 5 uid 0')
      .replaceFirst('@@UP\nwgc1\nbr0\neth0', '@@UP\nwgc1\nwgc2\nwgc4\nwgc5\nbr0\neth0')
      .replaceFirst('@@ROUTES\n',
          '@@ROUTES\n1.1.1.2 1.1.1.2 dev wgc5 src 10.116.1.223\n1.0.0.2 1.0.0.2 dev wgc5 src 10.116.1.223\n76.76.2.1 76.76.2.1 via 192.0.2.1 dev eth0 src 192.0.2.9\n')
      .replaceFirst('@@RULES\n', '@@RULES\n1010:   from all to 1.1.1.2 iif lo lookup 5\n1010:   from all to 1.0.0.2 iif lo lookup 5\n');

  // SETTINGS, and DNS with its windows, answered from the DNS tests' fixtures.
  String dnsRouter(String cmd) {
    if (cmd.startsWith('U=0;') || cmd.startsWith('STOCK=1')) return kDnsOptionsFixture;
    if (cmd == kDeviceSourcesCommand) return deviceSources;
    // The files command asks pidof too, so its marker is looked for first.
    if (cmd.contains('@@FILE')) return kFilesFixture;
    if (cmd.contains('pidof')) return kFactsFixture;
    if (cmd.contains('nslookup')) return '@@CHECK a\n$kNslookupOkFixture\n@@CHECK b\n$kNslookupOkFixture';
    if (cmd.contains('@@RESOLV')) return readmeRouting;
    return '';
  }

  Future<void> settingsShot(WidgetTester tester, String name, Future<void> Function() steps) async {
    await shoot(tester, name,
        SettingsScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: dnsRouter), testRestore: () async => true),
        controller: connected(), route: AppDestination.settings.routeName, then: steps);
  }

  testWidgets('06.01-settings.png', (tester) async {
    await settingsShot(tester, '06.01-settings.png', () async {});
  }, skip: !_wanted || !fontsThere);
  // DNS (ID-594): the menu, the options screen with an invented router, and the two reports that moved here from SETTINGS.
  Future<void> dnsShot(WidgetTester tester, String name, Future<void> Function() steps) async {
    await shoot(tester, name, DnsScreen(testClientFactory: (_, _, _) async => RecordingSSHClient(responder: dnsRouter)),
        controller: connected(), route: AppDestination.dns.routeName, then: steps);
  }

  testWidgets('04.6-dns.png', (tester) async {
    await dnsShot(tester, '04.6-dns.png', () async {});
  }, skip: !_wanted || !fontsThere);
  testWidgets('04.7-dns-options.png', (tester) async {
    await shoot(tester, '04.7-dns-options.png', DnsOptionsScreen(client: RecordingSSHClient(responder: dnsRouter)),
        controller: connected(), route: AppDestination.dns.routeName);
  }, skip: !_wanted || !fontsThere);
  testWidgets('06.03-router-resolver-status.png', (tester) async {
    await dnsShot(tester, '06.03-router-resolver-status.png', () => tapKey(tester, 'dns_resolver_status'));
  }, skip: !_wanted || !fontsThere);
  testWidgets('06.04-router-resolver-files.png', (tester) async {
    await dnsShot(tester, '06.04-router-resolver-files.png', () async {
      await tapKey(tester, 'dns_resolver_status');
      await tester.scrollUntilVisible(find.textContaining('/etc/dnsmasq.conf').first, 300, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
    });
  }, skip: !_wanted || !fontsThere);
  testWidgets('06.05-router-dns-routing.png', (tester) async {
    await dnsShot(tester, '06.05-router-dns-routing.png', () => tapKey(tester, 'dns_routing'));
  }, skip: !_wanted || !fontsThere);

  testWidgets('06.0-app-log.png', (tester) async {
    final c = connected();
    final lines = _appLog[_language] ?? _appLog['']!;
    for (final (i, m) in lines.indexed) {
      // The fourth is a warning and the last an error; the second, third and sixth went well.
      c.logEntry(m, isSuccess: const [1, 2, 5].contains(i), isWarning: i == 3, isError: i == 6);
    }
    await shoot(tester, '06.0-app-log.png', const LogScreen(), controller: c, route: AppDestination.log.routeName);
  }, skip: !_wanted || !fontsThere);

  testWidgets('01.0-standalone-config.png', (tester) async {
    await shoot(tester, '01.0-standalone-config.png', StandaloneConfigScreen(service: PiaService()),
        route: AppDestination.standalone.routeName);
  }, skip: !_wanted || !fontsThere);

  /// What the phone tells ABOUT about this build, as a store build from the tag would.
  void buildInfo(WidgetTester tester) {
    final v = RegExp(r'^version:\s*([\d.]+)\+(\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(buildInfoChannel, (_) async => <String, String>{
          'versionName': v.group(1)!,
          'buildNumber': v.group(2)!,
          'installer': 'Google Play',
          'buildTimestamp': '$pictureIsoDay 09:12:40 UTC',
          'buildType': 'release',
          'commitHash': '0a1b2c3',
          'commitDate': '${pictureIsoDay}T19:58:02+11:00',
          'gitBranch': 'v${v.group(1)}',
          'runnerId': '41500000000',
          'cpuAbi': 'arm64-v8a',
          'osVersion': 'Android 17 (API 37)',
          'compileSdk': '36',
          'kotlinVersion': '2.3.20',
        });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(buildInfoChannel, null));
    // What main() sets at start, which ABOUT compares the router's script with.
    final saved = appVersionLabel;
    appVersionLabel = 'v${v.group(1)} build ${v.group(2)}';
    addTearDown(() => appVersionLabel = saved);
  }

  testWidgets('07.01-about.png', (tester) async {
    buildInfo(tester);
    await shoot(tester, '07.01-about.png', const AboutScreen(), route: AppDestination.about.routeName);
  }, skip: !_wanted || !fontsThere);

  testWidgets('99.02-hamburger-menu.png', (tester) async {
    final real = await setUp(tester);
    final c = SessionController(tickInterval: const Duration(hours: 1));
    addTearDown(c.dispose);
    await tester.pumpWidget(_phone(PiaWgApp(controller: c, fontFamilyFallback: _fallback), real));
    await settle(tester, real);
    await tester.tap(find.byIcon(Icons.menu).first);
    await tester.pumpAndSettle();
    await _draw('images/99.02-hamburger-menu.png');
    await tester.pumpWidget(const SizedBox());
  }, skip: !_wanted || !fontsThere);

  // The flows inside MANAGE and WATCHDOG, unlocked so ENABLE, EDIT and CREATE/EDIT open their screens.
  // A crop's rectangle goes to build/readme_crops.json, for scripts/readme-crops.py to cut it as the
  // original was cut.
  // Merged into what is there, so a shot drawn on its own keeps the others' rectangles.
  void cropAround(WidgetTester tester, String name, Finder anchor) {
    if (_fitLanguage != '') return;
    final r = tester.getRect(anchor.first);
    final file = File(_language == '' ? 'build/readme_crops.json' : 'build/readme_crops_$_language.json');
    final crops = file.existsSync() ? Map<String, dynamic>.from(jsonDecode(file.readAsStringSync()) as Map) : <String, dynamic>{};
    crops[name] = [r.left * _dpr, r.top * _dpr, r.right * _dpr, r.bottom * _dpr];
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(crops));
  }

  // The countdown after REBOOT ROUTER, part way, cut to its box by scripts/readme-crops.py (ID-1119).
  testWidgets('06.02-reboot-countdown.png', (tester) async {
    await settingsShot(tester, '06.02-reboot-countdown.png', () async {
      await tester.ensureVisible(find.byKey(const Key('settings_reboot_router')));
      await tester.tap(find.byKey(const Key('settings_reboot_router')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_reboot_confirm')));
      for (var second = 0; second < 23; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      cropAround(tester, '06.02-reboot-countdown.png', _dialogBox());
    });
  }, skip: !_wanted || !fontsThere);

  // The popup that offers the helper programs, over the main menu (ID-1119).
  testWidgets('install-helper-programs.png', (tester) async {
    final real = await setUp(tester);
    final c = connected();
    addTearDown(c.dispose);
    await tester.pumpWidget(_phone(PiaWgApp(controller: c, fontFamilyFallback: _fallback), real));
    await settle(tester, real);
    unawaited(showInstallBinariesDialog(tester.element(find.byType(Navigator).last), c, [kStockJqPath, kStockMailsendPath]));
    await tester.pumpAndSettle();
    cropAround(tester, 'install-helper-programs.png', _dialogBox());
    await _draw('images/install-helper-programs.png');
    await tester.pumpWidget(const SizedBox());
  }, skip: !_wanted || !fontsThere);

  const slotValues = {
    'addr': '10.13.128.2', 'alive': '25', 'dns': '10.0.0.243', 'enable': '1', 'ep_addr': '203.0.113.45',
    'ep_port': '1337', 'mtu': '1420', 'nat': '1', 'aips': '0.0.0.0/0',
    'ppub': 'yzE6GkU0Y1pVbXR0aW1lc3RhbXBpbnZlbnRlZGtleT0=', 'priv': 'aW52ZW50ZWRwcml2YXRla2V5Zm9yc2NyZWVuc2hvdD0=',
  };
  RecordingSSHClient flowRouter() => RecordingSSHClient(responder: (cmd) {
        final key = RegExp(r'^nvram get wgc(\d)_(\w+)$').firstMatch(cmd);
        if (key != null) {
          if (key.group(2) == 'desc') return _tunnels[int.parse(key.group(1)!)]?.$1 ?? '';
          return slotValues[key.group(2)] ?? '';
        }
        if (cmd == "[ -x '$kStockJqPath' ] && echo 1 || echo 0") return '1'; // installed by the app on stock
        // Download Master is installed (ID-522: unanswered, 03.01 showed its missing error over the form).
        if (cmd == "[ -d '$kStockBootDir' ] && echo 1 || echo 0") return '1';
        // ABOUT's facts: a watchdog script from an older build, so UPDATE WATCHDOG VERSION shows.
        if (cmd.contains('@@CFGPIAWGABOUT@@')) {
          return '/jffs/cfg-pia-wg/watchdog_wgc5.sh:# watchdog_wgc5.sh - auto-generated by cfg-pia-wg $pictureLabelBefore; '
              '*do* *not* edit.\n@@CFGPIAWGABOUT@@\n2026-09-19@@7@@2@@RT-ABCD@@3.0.0.4.388_24385-g3fd7311@@';
        }
        if (cmd.contains('/tmp/watchdog_wgc1.log')) {
          return guardLog.split('\n').where((l) => l.contains('wgc1:')).map((l) => l.replaceFirstMapped(RegExp(r'^(\S+ \S+ \S+) cfg-pia-wg: wgc1: '), (m) => '${m[1]} ')).join('\n');
        }
        if (cmd.contains('watchdog_wgc\$S.sh')) {
          return 'wgc5|1|1|7940|# watchdog_wgc5.sh - auto-generated by cfg-pia-wg $pictureLabelBefore; *do* *not* edit.|'
              '# end of watchdog_wgc5.sh';
        }
        return '';
      });

  SlotModal flowScreen(SlotModalMode mode, SessionController c, RouterSlots initial, {PiaService? pia}) => SlotModal(
        mode: mode,
        controller: c,
        connect: () async => flowRouter(),
        initialSlots: initial,
        helpersChecked: true,
        piaService: pia ?? PiaService(),
        quietRefreshInterval: null,
      );

  /// images/02.0's tunnels with wgc2 stopped, for ENABLE and a fresh CREATE.
  RouterSlots stopped2() {
    final s = slots();
    return RouterSlots(
      slots: {...s.slots, 2: SlotInfo(index: 2, desc: 'pia-italy', enabled: false, killSwitch: false, watchdogActive: false, watchdogConfigured: false, emailAlerting: false)},
      activeSlots: s.activeSlots.difference({2}),
      answeringSlots: s.answeringSlots.difference({2}),
      routerDotServers: const {},
      isMerlin: false, // stock, as every README screenshot is
    );
  }

  /// images/02.0's tunnels with wgc2 empty, for CREATE.
  RouterSlots empty2() {
    final s = slots();
    return RouterSlots(
      slots: {...s.slots, 2: SlotInfo(index: 2, desc: '', enabled: false, killSwitch: false, watchdogActive: false, watchdogConfigured: false, emailAlerting: false)},
      activeSlots: s.activeSlots,
      answeringSlots: s.answeringSlots,
      routerDotServers: const {},
      isMerlin: false, // stock, as every README screenshot is
    );
  }

  Future<void> flowShot(WidgetTester tester, String name, SlotModalMode mode, RouterSlots initial, Future<void> Function() steps,
      {PiaService? pia, void Function(SessionController)? prepare}) async {
    useStock();
    Entitlement.debugSetUnlocked(true);
    addTearDown(() => Entitlement.debugSetUnlocked(null));
    final c = SessionController(tickInterval: const Duration(hours: 1));
    prepare?.call(c);
    await shoot(tester, name, flowScreen(mode, c, initial, pia: pia), controller: c, then: steps);
  }

  const pingShot = '02.04-ping-targets.png', createdShot = '02.03-slot-created.png';
  const updateShot = '07.02-about-update-watchdog.png';

  testWidgets(pingShot, (tester) async {
    await flowShot(tester, pingShot, SlotModalMode.manage, stopped2(), () async {
      await tapKey(tester, 'slot_row_2');
      await tapKey(tester, 'slot_enable');
      cropAround(tester, pingShot, find.text(currentL10n.pingTargetsTitle));
    });
  }, skip: !_wanted || !fontsThere);

  testWidgets(createdShot, (tester) async {
    await flowShot(tester, createdShot, SlotModalMode.manage, stopped2(), () async {
      await tapKey(tester, 'slot_row_2');
      // The message CREATE ends with when the slot's old tunnel was stopped, drawn as the app draws it.
      showDialog<void>(
        context: tester.element(find.byType(SlotModal)),
        builder: (ctx) => AlertDialog(
          backgroundColor: kSurface,
          title: SlotText(currentL10n.slotCreatedTitle, style: const TextStyle(color: kHighlight, fontSize: 15)),
          content: SlotText(currentL10n.slotCreatedStopped(2), style: const TextStyle(color: kText, fontSize: 13)),
          actions: [AppButton(label: 'OK', onPressed: () => Navigator.pop(ctx))],
        ),
      );
      await tester.pumpAndSettle();
      cropAround(tester, createdShot, find.text(currentL10n.slotCreatedTitle));
    });
  }, skip: !_wanted || !fontsThere);

  // CREATE on an empty slot: PIA's region list, then the PIA login. The crops are cut by scripts/readme-crops.py.
  const regionShot = '02.01-region-selection.png', credsShot = '02.02-pia-creds.png', emailShot = '03.03-watchdog-editing.png';

  testWidgets(regionShot, (tester) async {
    await flowShot(tester, regionShot, SlotModalMode.manage, empty2(), () async {
      await tapKey(tester, 'slot_row_2');
      await tapKey(tester, 'slot_create');
      cropAround(tester, regionShot, find.byType(RegionPickerSheet));
    }, pia: _ShotPia());
  }, skip: !_wanted || !fontsThere);

  testWidgets(credsShot, (tester) async {
    await flowShot(tester, credsShot, SlotModalMode.manage, empty2(), () async {
      await tapKey(tester, 'slot_row_2');
      await tapKey(tester, 'slot_create');
      await tester.scrollUntilVisible(find.text('aus_melbourne'), 200,
          scrollable: find.descendant(of: find.byType(RegionPickerSheet), matching: find.byType(Scrollable)).last);
      await tester.ensureVisible(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('aus_melbourne').last);
      await tester.pumpAndSettle();
      expect(find.byType(RegionPickerSheet), findsNothing, reason: 'the region was not picked');
      await tester.pumpAndSettle();
      cropAround(tester, credsShot, find.descendant(of: find.byType(Dialog), matching: find.byType(Material)));
    }, pia: _ShotPia(), prepare: (c) => c
      ..piaUsername = 'p1234567'
      ..piaPassword = 'invented-password-0000');
  }, skip: !_wanted || !fontsThere);

  // The foot of WATCHDOG's form: the email fields, then SAVE & DEPLOY, HELP and CANCEL.
  testWidgets(emailShot, (tester) async {
    await flowShot(tester, emailShot, SlotModalMode.watchdog, slots(), () async {
      await tapKey(tester, 'slot_row_1');
      await tapKey(tester, 'slot_edit');
      // Email alerts on, with invented addresses, as the original showed them.
      await tapKey(tester, 'wd_email_switch');
      for (final (key, text) in const [
        ('wd_from', 'sender@example.com'), ('wd_to', 'recipient@example.com'), ('wd_smtp_server', 'smtp.gmail.com:465'),
        ('wd_smtp_user', 'sender@example.com'), ('wd_smtp_pass', 'invented-smtp-password-0000'),
      ]) {
        await tester.enterText(find.byKey(Key(key)), text);
      }
      await tester.ensureVisible(find.byKey(const Key('wd_cancel')));
      await tester.pumpAndSettle();
      cropAround(tester, emailShot, find.byKey(const Key('wd_email_switch')));
    });
  }, skip: !_wanted || !fontsThere);

  testWidgets('02.05-slot-edit.png', (tester) async {
    await flowShot(tester, '02.05-slot-edit.png', SlotModalMode.manage, slots(), () async {
      await tapKey(tester, 'slot_row_5');
      await tapKey(tester, 'slot_edit');
    });
  }, skip: !_wanted || !fontsThere);

  testWidgets('03.01-watchdog-editing.png', (tester) async {
    await flowShot(tester, '03.01-watchdog-editing.png', SlotModalMode.watchdog, slots(), () async {
      await tapKey(tester, 'slot_row_1');
      await tapKey(tester, 'slot_edit');
    });
  }, skip: !_wanted || !fontsThere);

  testWidgets('03.02-watchdog-log.png', (tester) async {
    await flowShot(tester, '03.02-watchdog-log.png', SlotModalMode.watchdog, slots(), () async {
      await tapKey(tester, 'slot_row_1');
      await tapKey(tester, 'slot_view_log');
    });
  }, skip: !_wanted || !fontsThere);

  testWidgets(updateShot, (tester) async {
    useStock();
    buildInfo(tester);
    final ssh = flowRouter();
    await shoot(tester, updateShot, AboutScreen(testClientFactory: (_, _, _) async => ssh),
        controller: connected(), route: AppDestination.about.routeName, then: () async {
      cropAround(tester, updateShot, find.byKey(const Key('about_heading')));
    });
  }, skip: !_wanted || !fontsThere);

  for (final (name, mode, selected) in [
    ('02.0-router-slot-management.png', SlotModalMode.manage, 5),
    ('03.0-watchdog-configuration.png', SlotModalMode.watchdog, 1),
  ]) {
    testWidgets(name, (tester) async {
      useStock();
      final c = SessionController(tickInterval: const Duration(hours: 1));
      await shoot(tester, name, slotScreen(mode, c), controller: c, then: () async {
        await tester.tap(find.byKey(Key('slot_row_$selected')));
        await tester.pumpAndSettle();
      });
    }, skip: !_wanted || !fontsThere);
  }

  // ── The store's tablet shots (play-store/screenshots/tablet-source/), the same screens at 10 inches ──
  const tablet = 'play-store/screenshots/tablet-source';
  void onTablet() {
    _useTablet();
    addTearDown(_usePhone);
  }

  testWidgets('tablet 01 to 03: DEVICES', (tester) async {
    onTablet();
    await devicesShot(tester, '$tablet/01.png', () async {});
  }, skip: !_wanted || !fontsThere);
  testWidgets('tablet 02: a device picked', (tester) async {
    onTablet();
    await devicesShot(tester, '$tablet/02.png', () => openPickerAndCheckOrder(tester, kitchenRow));
  }, skip: !_wanted || !fontsThere);
  testWidgets('tablet 03: APPLY to a stopped tunnel', (tester) async {
    onTablet();
    await devicesShot(tester, '$tablet/03.png', () async {
      await tapKey(tester, tabletRow);
      await tester.scrollUntilVisible(find.byKey(const Key('pick_7')), 100,
          scrollable: find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).last);
      await tapKey(tester, 'pick_7');
      await tapKey(tester, 'device_apply');
    }, stopped: true);
  }, skip: !_wanted || !fontsThere);
  testWidgets('tablet 04: the slot list', (tester) async {
    onTablet();
    final c = SessionController(tickInterval: const Duration(hours: 1));
    await shoot(tester, '$tablet/04.png', slotScreen(SlotModalMode.watchdog, c), controller: c, then: () async {
      await tester.tap(find.byKey(const Key('slot_row_1')));
      await tester.pumpAndSettle();
    });
  }, skip: !_wanted || !fontsThere);
  // DNS SETTINGS in store slot 05, where MANAGE's slot list was (ID-764).
  testWidgets('tablet 05: DNS SETTINGS', (tester) async {
    onTablet();
    await shoot(tester, '$tablet/05.png', DnsOptionsScreen(client: RecordingSSHClient(responder: dnsRouter)),
        controller: connected(), route: AppDestination.dns.routeName);
  }, skip: !_wanted || !fontsThere);
  testWidgets('tablet 06: DNS PATHS', (tester) async {
    onTablet();
    await dnsShot(tester, '$tablet/06.png', () async {
      await tapKey(tester, 'dns_routing');
      // The first sentence and the key take the top of the page, and the watchdogs' lines, one for each tunnel, would fall below the picture. Scrolled
      // to the devices, it shows them, the tunnels' DNS servers and every watchdog (ID-782).
      await tester.drag(find.byKey(const Key('dns_routing_body')), const Offset(0, -430));
      await tester.pumpAndSettle();
    });
  }, skip: !_wanted || !fontsThere);
  testWidgets('tablet 07: ROUTER LOG with the guard', (tester) async {
    onTablet();
    final ssh = logRouter(guardLog);
    await shoot(tester, '$tablet/07.png', RouterLogScreen(testClientFactory: (_, _, _) async => ssh),
        controller: connected(), route: AppDestination.routerLog.routeName);
  }, skip: !_wanted || !fontsThere);
  testWidgets('tablet 08: STANDALONE', (tester) async {
    onTablet();
    await shoot(tester, '$tablet/08.png', StandaloneConfigScreen(service: PiaService()), route: AppDestination.standalone.routeName);
  }, skip: !_wanted || !fontsThere);
}

/// DNS SETTINGS' read for the README's picture, from a stock router as every README screenshot is (ID-762): invented
/// tunnels, Cloudflare unfiltered over DNS-over-TLS, and the router's lookups routed through wgc5. Every tunnel lists the
/// app's default DNS, not the router's addresses, so the screen has no amber note about a tunnel sharing them. No carrier
/// choice, which only Merlin has, and no DNS Director, which stock is not yet measured to have (ID-751).
const String kDnsOptionsFixture = '''@@UNIT 0
dns_fwd_local=0
dns_norebind=1
dns_priv_override=0
dnspriv_enable=1
dnspriv_profile=1
dnspriv_rulelist=<1.1.1.1>853>one.one.one.one><1.0.0.1>853>one.one.one.one>
dnssec_check_unsigned_x=1
dnssec_enable=1
ipv6_service=disabled
wan0_dns1_x=1.1.1.1
wan0_dns2_x=1.0.0.1
wan0_dnsenable_x=0
wgc1_desc=pia-uk
wgc1_dns=9.9.9.9, 149.112.112.112
wgc1_enable=1
wgc2_desc=pia-italy
wgc2_dns=9.9.9.9, 149.112.112.112
wgc2_enable=1
wgc3_desc=pia-sg
wgc3_dns=9.9.9.9, 149.112.112.112
wgc3_enable=1
wgc4_desc=pia-in
wgc4_dns=9.9.9.9, 149.112.112.112
wgc4_enable=1
wgc5_desc=pia-aus_melbourne
wgc5_dns=9.9.9.9, 149.112.112.112
wgc5_enable=1
@@RULES 0
@@ROUTE 1.1.1.1 1.1.1.1 dev wgc5 src 10.116.1.223
@@CARRIER
''';
