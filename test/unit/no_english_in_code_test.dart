// No text a user reads is written in lib/: it comes from lib/l10n/app_en.arb (ID-442).
//
// Every file is checked unless it is in [_exempt], whose text is never translated. A literal counts as text unless it is
// shaped like an identifier, a path or a key; in a file of router commands, only what reaches a person is checked.

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Files full of router commands, patterns and addresses. In these only what reaches a person is checked: what is
/// passed to a log or to an exception.
const _commandFiles = <String>{
  'lib/app_colors.dart',
  'lib/background_refresh_log.dart',
  'lib/binary_installer.dart',
  'lib/build_info_service.dart',
  'lib/clipboard_service.dart',
  'lib/default_connection.dart',
  'lib/device_assignment.dart',
  'lib/device_assignment_service.dart',
  'lib/device_delete.dart',
  'lib/device_liveness.dart',
  'lib/dns_options.dart',
  'lib/dns_wording.dart',
  'lib/fail_closed_guard.dart',
  'lib/firmware.dart',
  'lib/input_checks.dart',
  'lib/main.dart',
  'lib/merlin_guard.dart',
  'lib/merlin_vpn_director.dart',
  'lib/network_lookup.dart',
  'lib/pia_service.dart',
  'lib/router_command.dart',
  'lib/router_dns.dart',
  'lib/router_facts.dart',
  'lib/router_host_keys.dart',
  'lib/router_log_paging.dart',
  'lib/router_log_scrub.dart',
  'lib/router_ops.dart',
  'lib/router_prefs.dart',
  'lib/router_script_integrity.dart',
  'lib/router_service_queue.dart',
  'lib/router_session.dart',
  'lib/router_slot_service.dart',
  'lib/router_watchdog.dart',
  'lib/screens/about_screen.dart',
  'lib/script_fingerprint.dart',
  'lib/server_list_signature.dart',
  'lib/server_list_verify.dart',
  'lib/share_cache.dart',
  'lib/tunnel_status.dart',
  'lib/widget_bridge.dart',
  'lib/widget_key.dart',
  'lib/widget_key_service.dart',
  'lib/widget_refresh.dart',
  'lib/widget_status_service.dart',
};

/// The calls whose text a person reads.
const _sinks = <String>{'logEntry', '_log', 'onProgress', 'onLog', 'Exception'};

class _SinkTexts extends RecursiveAstVisitor<void> {
  final found = <String>[];

  void _scan(ArgumentList args) {
    for (final a in args.arguments) {
      if (a is StringLiteral) {
        final text = _fixedText(a);
        if (_word.hasMatch(text) && !_identifier.hasMatch(text)) found.add(text);
      }
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name == 'call' ? node.target?.toSource().replaceAll('?', '') : node.methodName.name;
    if (_sinks.contains(name)) _scan(node.argumentList);
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (_sinks.contains(node.constructorName.toSource())) _scan(node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_sinks.contains(node.function.toSource().replaceAll('?', ''))) _scan(node.argumentList);
    super.visitFunctionExpressionInvocation(node);
  }
}

List<String> sinkTextsIn(String code) {
  final v = _SinkTexts();
  parseString(content: code, throwIfDiagnostics: false).unit.accept(v);
  return v.found;
}

/// Files with nothing to translate, each with why.
const _exempt = <String, String>{
  'lib/license_text.dart': 'the licence, which stays in English',
  'lib/pia_ca.dart': 'a certificate',
  'lib/s50_template.dart': 'a script for the router',
  'lib/watchdog_email.dart': "the router's emails, translated by ID-1051",
  'lib/watchdog_email_html.dart': "the router's emails, translated by ID-1051",
  'lib/watchdog_email_layout.dart': "the router's emails, translated by ID-1051",
};

/// Literals that are the same in every language, by file.
const _allowed = <String, Set<String>>{
  // Each language is named in its own words, and the store is inert under tests.
  // The names of the two documents HELP opens.
  'lib/help_anchors.dart': {'/README.md', '/QUICKSTART.md'},
  'lib/app_language.dart': {'English', 'Español', 'FLUTTER_TEST', 'LanguagePrefs: no directory under flutter test'},
  // Names of a key, a service, a font or a company, and examples that are addresses.
  'lib/session_controller.dart': {'(?<![A-Za-z0-9])(?![A-Za-z0-9])', '<redacted>', 'No SessionScope found in the widget tree.'},
  'lib/entitlement.dart': {'REVENUECAT_ANDROID_KEY', 'REVENUECAT_IOS_KEY', 'Google Play'},
  'lib/review_service.dart': {'App Store', 'Play Store'},
  'lib/battery_optimisation.dart': {'isBatteryOptimised', 'openAppSettings'},
  'lib/screens/main_menu_screen.dart': {'Roboto'},
  'lib/widgets/app_button.dart': {'Roboto'},
  'lib/widgets/app_scaffold.dart': {'Exponentially Digital'},
  'lib/widgets/common_fields.dart': {'Quad9: 9.9.9.9, 149.112.112.112 | Cloudflare: 1.1.1.1, 1.0.0.1'},
  'lib/widgets/firmware_notice.dart': {'README.md'},
  // Matched on the error's English text, and the verbs that pick a button's colour.
  'lib/widgets/slot_modal.dart': {
    'did not come up', 'never answered it', 'Connectivity check failed',
    'CREATE', 'ENABLE', 'EDIT', 'DISABLE', 'DELETE', 'CREATE/EDIT', 'VIEW ROUTER WATCHDOG LOG',
  },
  'lib/pia_service.dart': {'HTTP ', 'HTTP  - ', 'HTTP \n'},
  'lib/widgets/device_assignment_screen.dart': {'WireGuard', 'OVPN', 'DHCP'},
  'lib/screens/network_screen.dart': {'PIA', 'nvram get 3rd-party', 'cat  2>/dev/null'},
  'lib/screens/router_dns_screen.dart': {' ms', 'example.com'},
  'lib/screens/settings_screen.dart': {'App Store'},
  'lib/plain_error.dart': {'Exception: '},
  // The default subject is saved on the router with the watchdog (ID-1051), and an error matched on its English text.
  // The DNS-over-HTTPS presets' stored names are matched here to show each in the app's language.
  'lib/watchdog_dialog.dart': {
    'cfg-pia-wg alert',
    'Roboto',
    'Cloudflare (blocks malware)',
    'Quad9 (blocks malware)',
    'Control D (blocks malware)',
    'AdGuard (blocks ads and trackers)',
    'Mullvad (blocks ads, trackers and malware)',
  },
  'lib/widgets/install_binaries_dialog.dart': {'sha256 '},
};

/// The text of a literal: what is left once interpolations are taken out.
String _fixedText(StringLiteral node) {
  if (node is SimpleStringLiteral) return node.value;
  if (node is AdjacentStrings) return node.strings.map(_fixedText).join();
  return (node as StringInterpolation).elements.whereType<InterpolationString>().map((e) => e.value).join();
}

/// Identifiers, keys, paths and font and MIME names: no capital, no space.
final _identifier = RegExp(r'^[a-z0-9_.\-/]*$');
final _word = RegExp(r'[A-Za-z]{2,}');

class _Texts extends RecursiveAstVisitor<void> {
  final found = <String>[];

  void _add(StringLiteral node) {
    final text = _fixedText(node);
    if (node.toSource().startsWith('r') || text.startsWith('https://')) return;
    if (_word.hasMatch(text) && !_identifier.hasMatch(text)) found.add(text);
  }

  @override
  void visitImportDirective(ImportDirective node) {}

  @override
  void visitExportDirective(ExportDirective node) {}

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _add(node);

  @override
  void visitAdjacentStrings(AdjacentStrings node) => _add(node);

  @override
  void visitStringInterpolation(StringInterpolation node) {
    _add(node);
    super.visitStringInterpolation(node);
  }
}

List<String> textsIn(String code) {
  final v = _Texts();
  parseString(content: code, throwIfDiagnostics: false).unit.accept(v);
  return v.found;
}

Iterable<String> _libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .map((f) => f.path.replaceAll('\\', '/'))
    .where((p) => p.endsWith('.dart') && !p.startsWith('lib/l10n'));

void main() {
  test('finds a sentence, a label and an interpolated message, and leaves identifiers alone', () {
    const code = '''
      import 'package:x/y.dart';
      final a = 'Region is required.';
      final b = 'COPY';
      final c = 'Loaded \$n regions';
      final d = ['generate_config', 'text/plain', 'pia-\$region.conf', ''];
    ''';
    expect(textsIn(code), ['Region is required.', 'COPY', 'Loaded  regions']);
  });

  test('in a file of commands, finds text passed to a log or an exception and leaves the commands', () {
    const code = '''
      void f() {
        run('nvram get wgc1_desc');
        onLog?.call('Config written.');
        onProgress?.call('Probing \$n...', isError: true);
        throw Exception('No servers.');
      }
    ''';
    expect(sinkTextsIn(code), ['Config written.', 'Probing ...', 'No servers.']);
  });

  test('converted files hold no text of their own', () {
    final found = <String>[
      for (final path in _libFiles())
        if (!_exempt.containsKey(path))
          for (final text in (_commandFiles.contains(path) ? sinkTextsIn : textsIn)(File(path).readAsStringSync()))
            if (!(_allowed[path]?.contains(text) ?? false)) '$path: $text',
    ];
    expect(found, isEmpty, reason: 'Put the text in lib/l10n/app_en.arb and read it through context.l10n or currentL10n.');
  });

}
