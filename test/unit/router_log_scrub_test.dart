// What ROUTER LOG's COPY takes out of a log, and what it leaves (ID-937). Every value here is invented.
import 'package:cfg_pia_wg/device_assignment.dart' show kSourceSeparator;
import 'package:cfg_pia_wg/router_log_scrub.dart';
import 'package:flutter_test/flutter_test.dart';

const NetworkNames none = (devices: {}, hosts: {});

String scrub(String log, {NetworkNames names = none, List<String> secrets = const []}) =>
    scrubRouterLog(log, names: names, secrets: secrets).text;

void main() {
  test('an authorisation header goes whole, whatever its scheme', () {
    expect(scrub('ddns: Authorization: Basic QUJDOnNlY3JldA== HTTP/1.1\nnext'), 'ddns: Authorization: <redacted>\nnext');
    expect(scrub('Authorization: Digest username="u", response="abc"'), 'Authorization: <redacted>');
  });

  test('the value of a key, token or password pair goes, quoted or not', () {
    expect(scrub('GET /nic?token=abc123&zone=4 x'), 'GET /nic?token=<redacted>&zone=4 x');
    expect(scrub("api_key='a b' wgc1_wd_smtp_pass=\"c \\\" d\" passwd=ef, on"),
        'api_key=<redacted> wgc1_wd_smtp_pass=<redacted> passwd=<redacted>, on');
    expect(scrub('addKey?pt=ABCdef&pubkey=xyz'), 'addKey?pt=<redacted>&pubkey=<redacted>');
    expect(scrub('wgc1_enable=1 MARK=0x1'), 'wgc1_enable=1 MARK=0x1');
  });

  test("the session's own secrets go wherever they are, whole words only", () {
    expect(scrub("auth for 'norbert9' ok; norbert90 stays", secrets: ['norbert9']), "auth for '<redacted>' ok; norbert90 stays");
  });

  // ID-994: neither can be used to log in, but each is the same in every log that key appears in.
  test('SSH key fingerprints and public key lines go, one label a key', () {
    const print = 'SHA256:AbCdEfGhIjKlMnOpQrStUvWxYz0123456789+/AbCdE';
    expect(
        scrub("Pubkey auth succeeded for 'x' with ssh-ed25519 key $print from 192.168.1.20\nagain $print"),
        "Pubkey auth succeeded for 'x' with ssh-ed25519 key <key-1> from <lan-1>\nagain <key-1>");
    expect(scrub('key md5 aa:bb:cc:dd:ee:ff:00:11:22:33:44:55:66:77:88:99 x'), 'key md5 <key-1> x');
    for (final type in ['ssh-rsa', 'ssh-ed25519', 'ecdsa-sha2-nistp256']) {
      expect(scrub('line $type AAAAB3NzaC1yc2EAAAADAQAB+/= me'), 'line $type <key-1> me', reason: type);
    }
    // After a `name=` that says credential, the type goes too.
    expect(scrub('sshd_authkeys=ssh-rsa AAAAB3NzaC1yc2EAAAADAQAB+/= me'), 'sshd_authkeys=<redacted> <key-1> me');
  });

  test('a MAC address keeps one label through the log, in any form', () {
    expect(
        scrub('AA:BB:CC:DD:EE:FF joined; 11:22:33:44:55:66 left; aa-bb-cc-dd-ee-ff, AABBCCDDEEFF'), '<mac-1> joined; <mac-2> left; <mac-1>, <mac-1>');
    // The kernel logs both ends and the type in one run.
    expect(scrub('MAC=aa:bb:cc:dd:ee:ff:11:22:33:44:55:66:08:00'), 'MAC=<mac-1>:<mac-2>:08:00');
  });

  // ID-1160: Andrew's decision of 2026-12-26, that a copied log holds no home network address either.
  test('home network addresses are labelled, one label an address', () {
    expect(scrub('192.168.1.20 -> 10.8.0.2, 172.16.0.1, 172.31.255.1, 169.254.1.1, then 192.168.1.20'),
        '<lan-1> -> <lan-2>, <lan-3>, <lan-4>, <lan-5>, then <lan-1>');
    expect(scrub('br0 192.168.1.1/24 and fd12:3456:789a::5 ok'), 'br0 <lan-1>/24 and <ip-1> ok');
  });

  test('public addresses are labelled, and nobody\'s own and version numbers stay', () {
    expect(scrub('203.0.113.7 -> 198.51.100.9, then 203.0.113.7.'), '<ip-1> -> <ip-2>, then <ip-1>.');
    expect(scrub('100.72.0.5'), '<ip-1>', reason: "a carrier's address can be this router's own");
    for (final left in [
      '127.0.1.1', '224.0.0.1', //
      '255.255.255.0', '0.0.0.0', '3.0.0.6.102_59041', '388.13.0.4', 'sydney415', '19:18:47', '2026-12-19',
    ]) {
      expect(scrub('x $left y'), 'x $left y');
    }
    expect(scrub('172.32.0.1'), '<ip-1>');
  });

  test('IPv6 addresses that name the network go, the link-local ones made from a MAC among them', () {
    expect(scrub('from 2001:db8:1:2:3:4:5:6 to fe80::a8bb:ccff:fedd:eeff on ::1'), 'from <ip-1> to <ip-2> on ::1');
  });

  test('the dynamic DNS name goes, set or not, and so does an email address', () {
    const names = (devices: <String>{}, hosts: {'home.example.net'});
    expect(scrub('update home.example.net and Old-Name.asuscomm.com; mail to a.b@example.com', names: names),
        'update <host-1> and <host-2>; mail to <email-1>');
  });

  test("device names go, the longer first, and a lease line's name with them", () {
    const names = (devices: {'Laptop', "Sam's Laptop", 'TV'}, hosts: <String>{});
    expect(scrub("Sam's Laptop (192.168.1.20) -> wgc5; Laptop and TV; TVs stay", names: names),
        '<device-1> (<lan-1>) -> wgc5; <device-2> and <device-3>; TVs stay');
    expect(scrub('dnsmasq-dhcp: DHCPACK(br0) 192.168.1.21 AA:BB:CC:DD:EE:FF kitchen-radio\nkitchen-radio asleep'),
        'dnsmasq-dhcp: DHCPACK(br0) <lan-1> <mac-1> <device-1>\n<device-1> asleep');
    expect(scrub('DHCPACK(br0) 192.168.1.21 AA:BB:CC:DD:EE:FF *'), 'DHCPACK(br0) <lan-1> <mac-1> *');
  });

  test('a device called after a label does not break the labels', () {
    const names = (devices: {'mac', 'device'}, hosts: <String>{});
    expect(scrub('AA:BB:CC:DD:EE:FF is mac', names: names), '<mac-1> is <device-1>');
  });

  test('the count is of replacements, and the lines stay', () {
    final r = scrubRouterLog('a 203.0.113.7\n\nb 203.0.113.7 AA:BB:CC:DD:EE:FF\n', names: none);
    expect(r.count, 3);
    expect(r.text.split('\n').length, 4);
    expect(scrubRouterLog('kernel: quiet\n', names: none), (text: 'kernel: quiet\n', count: 0));
  });

  test('names are read from the dynamic DNS setting and the sources DEVICES uses', () {
    const out = 'my-router.asuscomm.com\n$kSourceSeparator\n<AA:BB:CC:DD:EE:FF>192.168.1.20>>\n'
        '$kSourceSeparator\n<Laptop>AA:BB:CC:DD:EE:FF>0>1>>>>>\n$kSourceSeparator\n\n$kSourceSeparator\n\n$kSourceSeparator\n\n'
        '$kSourceSeparator\n\n$kSourceSeparator\n\n$kSourceSeparator\n\n$kSourceSeparator';
    final names = parseNetworkNames(out);
    expect(names.hosts, {'my-router.asuscomm.com'});
    expect(names.devices, {'Laptop'});
    expect(parseNetworkNames('').hosts, isEmpty);
  });

  test('the message says what was taken out, that there was nothing, or that the names were not read', () {
    expect(copiedLogMessage(14, namesRead: true), contains('were taken out (14).'));
    expect(copiedLogMessage(0, namesRead: true), contains('no passwords'));
    expect(copiedLogMessage(3, namesRead: false), contains("couldn't be asked for its device names"));
  });
}
