// test/unit/plain_error_test.dart - an exception's message as a user reads it (ID-041 step 1).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cfg_pia_wg/plain_error.dart';

void main() {
  test("takes Dart's 'Exception: ' off the front of the message", () {
    expect(plainError(Exception('router refused the login')), 'router refused the login');
  });

  test('takes it off wherever it appears, as every copy it replaced did', () {
    expect(plainError(Exception('Exception: nested')), 'nested');
    expect(plainError('wrapped: Exception: inner'), 'wrapped: inner');
  });

  // ID-844: the texts Dart gives, put in words. The first is what NETWORK showed on 2026-12-12.
  group('network failures in words (ID-844)', () {
    test('a timeout says how long it waited, and nothing of Dart', () async {
      Object? caught;
      try {
        await Completer<void>().future.timeout(const Duration(seconds: 10));
      } catch (e) {
        caught = e;
      }
      expect(caught.toString(), 'TimeoutException after 0:00:10.000000: Future not completed');
      expect(plainError(caught!), 'no answer within 10 seconds');
      expect(isTimeout(caught), isTrue);
      expect(plainError('Server list error: TimeoutException after 0:01:30.000000: Future not completed'),
          'Server list error: no answer within 90 seconds');
      // A message of its own is kept: it says what was waited for.
      expect(plainError(TimeoutException('no reply from the router', const Duration(seconds: 1))),
          'no answer within 1 second: no reply from the router');
    });

    test("HttpClient's own connection timeout names the host", () {
      const e = 'SocketException: HTTP connection timed out after 0:00:10.000000, host: www.privateinternetaccess.com, port: 443';
      expect(plainError(e), 'no answer within 10 seconds from www.privateinternetaccess.com');
      expect(isTimeout(e), isTrue);
    });

    test("a failed name lookup says DNS didn't answer, wrapped or not", () {
      const io = "SocketException: Failed host lookup: 'www.privateinternetaccess.com' "
          '(OS Error: No address associated with hostname, errno = 7)';
      expect(plainError(const SocketException("Failed host lookup: 'www.privateinternetaccess.com'",
              osError: OSError('No address associated with hostname', 7))),
          "couldn't look up www.privateinternetaccess.com: DNS didn't answer");
      expect(plainError(io), "couldn't look up www.privateinternetaccess.com: DNS didn't answer");
      expect(plainError('ClientException with $io, uri=https://www.privateinternetaccess.com/site-api/get-location-info'),
          "couldn't look up www.privateinternetaccess.com: DNS didn't answer");
      expect(isLookupFailure(io), isTrue);
      expect(isLookupFailure('no answer within 10 seconds'), isFalse);
    });

    test('another connection failure says what failed, and where', () {
      expect(
          plainError('SocketException: Connection refused (OS Error: Connection refused, errno = 111), address = 10.0.0.1, port = 443'),
          "couldn't connect to 10.0.0.1: connection refused");
      expect(plainError('SocketException: Network is unreachable (OS Error: Network is unreachable, errno = 101)'),
          "couldn't connect: network is unreachable");
    });
  });

  test('leaves any other error as it reads', () {
    expect(plainError(StateError('bad state')), 'Bad state: bad state');
    expect(plainError('plain text'), 'plain text');
  });
}
