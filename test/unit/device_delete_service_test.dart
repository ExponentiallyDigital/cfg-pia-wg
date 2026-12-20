// test/unit/device_delete_service_test.dart - APPLY's delete of stale device records, over a fake SSH client (ID-971).
//
// The command itself is run on fixture files in device_delete_test.dart; here the fake router answers it, and what is checked is what
// the service does with each answer: the order of the steps, the names, the wait for the scanner, and both logs on every exit.
//
// MACs are invented - see test/unit/no_lan_identifiers_test.dart.
import 'package:cfg_pia_wg/device_assignment_service.dart';
import 'package:cfg_pia_wg/device_delete.dart';
import 'package:flutter_test/flutter_test.dart';

import '../watchdog_test_utils.dart';

const _mac = '11:22:33:44:55:01';
const _other = '11:22:33:44:55:02';
const _names = '<Retired tablet>$_mac>0>9>>>><Kitchen plug>$_other>0>4>>>>';

AssignmentState _base({String names = _names}) => AssignmentState(
      devices: const [],
      policies: const [],
      profiles: const [],
      defaultIndex: null,
      rawPolicyList: '',
      rawClientlist: '',
      rawCustomClientlist: names,
    );

/// A router that answers the delete command with [result], and `pidof networkmap` from [pids] in turn (the last one repeating).
class _Router {
  _Router({this.result = 'RESULT done inv=1 cache=1 stopped=term', this.pids = const ['', '', '4321'], this.names = _names, this.reserved = false});
  final String result, names;
  final bool reserved;
  final List<String> pids;
  int pidReads = 0;

  RecordingSSHClient client() => RecordingSSHClient(responder: (cmd) {
        if (cmd.startsWith('INV=')) return result;
        if (cmd == 'nvram get custom_clientlist') return names;
        // A reservation for the device, until the apply removes it.
        if (cmd == 'nvram get dhcp_staticlist') return reserved ? '<$_mac>192.168.1.50>>' : '';
        if (cmd == 'pidof networkmap || true') return pids[pidReads < pids.length - 1 ? pidReads++ : pidReads];
        return '';
      });
}

DeviceAssignmentService _svc(RecordingSSHClient c, List<String> log) => DeviceAssignmentService(
      c,
      pollInterval: Duration.zero,
      scanPollInterval: Duration.zero,
      onLog: (m, {isError = false, isSuccess = false, isWarning = false}) => log.add(isError ? 'ERROR $m' : m),
    );

ApplyRequest _delete([Map<String, String> deletions = const {_mac: 'Retired tablet'}]) =>
    ApplyRequest(changes: const {}, reservationsToCreate: const {}, deletions: deletions);

bool _routerLogged(RecordingSSHClient c, String text) => c.commands.any((cmd) => cmd.contains('logger') && cmd.contains(text));

void main() {
  setUp(useStock);

  test('a request with only deletions is not empty', () {
    expect(_delete().isEmpty, isFalse);
    expect(ApplyRequest(changes: const {}, reservationsToCreate: const {}).isEmpty, isTrue);
  });

  group('a record the scanner holds', () {
    test('is deleted, its name taken from custom_clientlist, and the wait for the scanner ends when it is back', () async {
      final r = _Router();
      final c = r.client();
      final log = <String>[];
      await _svc(c, log).apply(base: _base(), request: _delete());
      // One command for both files; the name's record only, every other record byte for byte; committed.
      expect(c.commands.where((cmd) => cmd.startsWith('INV=')), hasLength(1));
      expect(c.commands, contains("nvram set custom_clientlist='<Kitchen plug>$_other>0>4>>>>'"));
      expect(c.commands.indexOf('nvram commit'), greaterThan(c.commands.indexWhere((cmd) => cmd.startsWith('INV='))));
      expect(r.pidReads, 2, reason: 'looked twice, found it the third time');
      expect(log, containsAll(['Deleted the stale device record: Retired tablet', 'The router started its network scanner again']));
      expect(log.any((l) => l.contains('Stopped the router\'s network scanner (SIGTERM) to drop 1 record from its table')), isTrue);
    });

    test('both logs say what was deleted, that the scanner was stopped, and that it came back', () async {
      final c = _Router().client();
      await _svc(c, <String>[]).apply(base: _base(), request: _delete());
      expect(_routerLogged(c, 'Deleted the stale device record: Retired tablet'), isTrue);
      expect(_routerLogged(c, 'Stopped the router'), isTrue);
      expect(_routerLogged(c, 'started its network scanner again'), isTrue);
    });

    test('says SIGKILL, and why, when SIGTERM did not stop it', () async {
      final c = _Router(result: 'RESULT done inv=2 cache=2 stopped=kill').client();
      final log = <String>[];
      await _svc(c, log).apply(base: _base(), request: _delete({_mac: 'A', _other: 'B'}));
      expect(log.any((l) => l.contains('SIGKILL, after it did not stop on SIGTERM') && l.contains('2 records')), isTrue);
      expect(_routerLogged(c, 'SIGKILL'), isTrue);
    });

    test('a scanner that never comes back is an error in the app log, the router log and the exception, and nothing is started', () async {
      final c = _Router(pids: const ['']).client();
      final log = <String>[];
      await expectLater(_svc(c, log).apply(base: _base(), request: _delete()),
          throwsA(isA<DeviceDeleteException>().having((e) => e.message, 'message', contains('has not started its network scanner again'))));
      expect(c.commands.where((cmd) => cmd == 'pidof networkmap || true'), hasLength(kScannerBackPolls));
      expect(log.where((l) => l.startsWith('ERROR') && l.contains('Restart the router')), hasLength(1));
      expect(_routerLogged(c, 'Restart the router'), isTrue);
      expect(c.commands.any((cmd) => cmd.contains('networkmap >') || cmd.contains('start_networkmap')), isFalse);
      expect(c.commands, contains("nvram set custom_clientlist='<Kitchen plug>$_other>0>4>>>>'"), reason: 'the name was removed first');
    });
  });

  group('a record held only as a name', () {
    test('restarts nothing, waits for nothing, and still removes the name and says so in both logs', () async {
      final c = _Router(result: 'RESULT done inv=0 cache=0 stopped=none').client();
      final log = <String>[];
      await _svc(c, log).apply(base: _base(), request: _delete());
      expect(c.commands.where((cmd) => cmd == 'pidof networkmap || true'), isEmpty);
      expect(c.commands, contains("nvram set custom_clientlist='<Kitchen plug>$_other>0>4>>>>'"));
      expect(log, contains('Deleted the stale device record: Retired tablet'));
      expect(log.any((l) => l.contains('Stopped')), isFalse);
      expect(_routerLogged(c, 'Deleted the stale device record: Retired tablet'), isTrue);
    });

    test('a name list the device is not in is not written again', () async {
      final c = _Router(result: 'RESULT done inv=0 cache=0 stopped=none', names: '<Kitchen plug>$_other>0>4>>>>').client();
      await _svc(c, <String>[]).apply(base: _base(names: '<Kitchen plug>$_other>0>4>>>>'), request: _delete());
      expect(c.commands.any((cmd) => cmd.startsWith('nvram set custom_clientlist')), isFalse);
    });

    // Seen on the router 2026-12-21: a list with no leading `<` was rewritten with one, for a device that was not in it.
    test('nor is one that only lacks the leading separator', () async {
      const bare = 'Kitchen plug>$_other>0>4>>>>';
      final c = _Router(result: 'RESULT done inv=0 cache=0 stopped=none', names: bare).client();
      await _svc(c, <String>[]).apply(base: _base(names: bare), request: _delete());
      expect(c.commands.any((cmd) => cmd.startsWith('nvram set custom_clientlist')), isFalse);
    });
  });

  group('when the router will not do it', () {
    test('a refusal changes nothing, names the router\'s own counts, and is logged in both', () async {
      final c = _Router(result: 'RESULT refused inventory before=4 after=4 present=1').client();
      final log = <String>[];
      await expectLater(_svc(c, log).apply(base: _base(), request: _delete()),
          throwsA(isA<DeviceDeleteException>().having((e) => e.message, 'message', contains('before=4 after=4 present=1'))));
      expect(c.commands.any((cmd) => cmd.startsWith('nvram set custom_clientlist')), isFalse, reason: 'the name stays');
      expect(log.where((l) => l.startsWith('ERROR')), hasLength(1));
      expect(_routerLogged(c, 'not as expected'), isTrue);
      expect(c.commands.where((cmd) => cmd == 'pidof networkmap || true'), isEmpty);
    });

    test('a scanner that would not stop is refused the same way', () async {
      final c = _Router(result: 'RESULT stuck').client();
      final log = <String>[];
      await expectLater(_svc(c, log).apply(base: _base(), request: _delete()),
          throwsA(isA<DeviceDeleteException>().having((e) => e.message, 'message', contains('would not stop'))));
      expect(_routerLogged(c, 'would not stop'), isTrue);
    });

    test('names changed on the router since they were read stop the apply before anything is sent', () async {
      final c = _Router(names: '<Someone else>$_other>0>4>>>>').client();
      await expectLater(_svc(c, <String>[]).apply(base: _base(), request: _delete()), throwsA(isA<AssignmentConflictException>()));
      expect(c.commands.any((cmd) => cmd.startsWith('INV=')), isFalse);
    });

    test('Merlin is refused before it writes anything: its method was not measured (ID-973)', () async {
      final c = _Router().client();
      final merlin = AssignmentState(
        devices: const [],
        policies: const [],
        profiles: const [],
        defaultIndex: null,
        rawPolicyList: '',
        rawClientlist: '',
        merlin: true,
      );
      await expectLater(DeviceAssignmentService(c, merlin: true, pollInterval: Duration.zero).apply(base: merlin, request: _delete()),
          throwsA(isA<UnsupportedError>()));
      expect(c.commands.any((cmd) => cmd.startsWith('INV=')), isFalse);
    });
  });

  test('the delete comes after the reservation removal of the same apply', () async {
    final c = _Router(result: 'RESULT done inv=0 cache=0 stopped=none', reserved: true).client();
    await _svc(c, <String>[]).apply(
      base: _base(),
      request: ApplyRequest(
        changes: const {},
        reservationsToCreate: const {},
        reservationsToRemove: const {_mac: 'Retired tablet (192.168.1.50)'},
        deletions: const {_mac: 'Retired tablet'},
      ),
    );
    final remove = c.commands.indexWhere((cmd) => cmd.startsWith('nvram set dhcp_staticlist'));
    final delete = c.commands.indexWhere((cmd) => cmd.startsWith('INV='));
    expect(remove, greaterThan(-1), reason: 'the reservation was removed');
    expect(delete, greaterThan(remove));
  });
}
