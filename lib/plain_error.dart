// plain_error.dart - an exception's message as a user reads it.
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
// `Exception('x').toString()` is "Exception: x". The same tidy-up was written out 36 times across
// eleven files until build 508 (ID-041 step 1); one function keeps them all saying the same thing.

//
// Since ID-844 it also puts Dart's network failures in words. On 2026-12-12, with the router's default connection up
// and not answering, NETWORK said "TimeoutException after 0:00:10.000000: Future not completed". It reads the text,
// not the type, so a failure wrapped in another message ("Server list error: …", http's ClientException around a
// SocketException) is put in words as well.

import 'l10n.dart';

/// The text Dart prefixes to an [Exception]'s message.
const String kExceptionPrefix = 'Exception: ';

// Dart's texts, as dart:io and package:http write them:
//   TimeoutException after 0:00:10.000000: Future not completed
//   SocketException: HTTP connection timed out after 0:00:10.000000, host: www.example.com, port: 443
//   ClientException with SocketException: Failed host lookup: 'www.example.com' (OS Error: No address associated with
//     hostname, errno = 7), uri=https://www.example.com/x
//   SocketException: Connection refused (OS Error: Connection refused, errno = 111), address = 10.0.0.1, port = 443
final _timeout = RegExp(r'TimeoutException after (\d+):(\d\d):(\d\d)[.\d]*(?:: Future not completed)?');
final _connectTimeout = RegExp(
    r'(?:ClientException with )?SocketException: HTTP connection timed out after (\d+):(\d\d):(\d\d)[.\d]*, host: ([^,\s]+)(?:, port: \d+)?(?:, uri=\S+)?');
final _hostLookup =
    RegExp(r"(?:ClientException with )?(?:SocketException: )?Failed host lookup: '([^']*)'(?: \(OS Error: [^)]*\))?(?:, uri=\S+)?");
final _socket = RegExp(
    r'(?:ClientException with )?SocketException: ([^(,]+)(?:\(OS Error: [^)]*\))?(?:, address = ([^,\s]+))?(?:, port = \d+)?(?:, uri=\S+)?');

/// Whether [error] is a request that got no answer in time.
bool isTimeout(Object error) => _timeout.hasMatch(error.toString()) || _connectTimeout.hasMatch(error.toString());

/// Whether [error] is a failed name lookup: DNS didn't answer, or had no address for the name.
bool isLookupFailure(Object error) => _hostLookup.hasMatch(error.toString());

/// Whether [error] is the network failing: no answer in time, no name lookup, or no connection. Not an answer that
/// said no.
bool isNetworkFailure(Object error) => isTimeout(error) || isLookupFailure(error) || _socket.hasMatch(error.toString());

/// "no answer within 10 seconds", from a [Duration]'s `h:mm:ss` text.
String _noAnswerWithin(Match m) {
  final s = int.parse(m.group(1)!) * 3600 + int.parse(m.group(2)!) * 60 + int.parse(m.group(3)!);
  return currentL10n.noAnswerWithin(s);
}

String _cannotConnect(Match m) {
  final why = m.group(1)!.trim();
  if (why.isEmpty) return currentL10n.connectFailed;
  final reason = '${why[0].toLowerCase()}${why.substring(1)}';
  final address = m.group(2);
  return address == null ? currentL10n.connectFailedWhy(reason) : currentL10n.connectFailedTo(address, reason);
}

/// [error]'s message without the "Exception: " Dart puts in front of it, wherever it appears, and with a timeout, a
/// failed name lookup or a refused connection said in words.
/// The network texts go first: "Exception: " is also the end of "SocketException: ".
String plainError(Object error) => error is MsgException
    ? error.msg.shown
    : error
        .toString()
        .replaceAllMapped(_timeout, _noAnswerWithin)
        .replaceAllMapped(_connectTimeout, (m) => currentL10n.noAnswerFrom(_noAnswerWithin(m), m.group(4)!))
        .replaceAllMapped(_hostLookup, (m) => currentL10n.lookupFailed(m.group(1)!))
        .replaceAllMapped(_socket, _cannotConnect)
        .replaceAll(kExceptionPrefix, '');
