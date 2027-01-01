import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:ledger/ledger.dart' show Decimal;

/// Why a source gave no answer, as the end of a sentence that starts with its name.
class SourceException implements Exception {
  const SourceException(this.message, {this.isWait = false});
  final String message;

  /// Whether to ask again soon, such as when the device was offline or it was asked too often.
  final bool isWait;

  @override
  String toString() => message;
}

/// Fetches JSON.
class Web {
  const Web(
    this._client, {
    this.timeout = const Duration(seconds: 30),
    this.limit = 4 * 1024 * 1024,
  });
  final http.Client _client;

  /// How long the whole answer may take.
  final Duration timeout;

  /// How many bytes an answer may have once it is unzipped. The largest that a source really gives is
  /// under 1 MiB, and what is read from JSON can take sixty times as much memory as the JSON.
  final int limit;

  /// Throws a [SourceException] if there is no answer, or one that can't be used.
  Future<Object?> json(Uri from, {Map<String, String> headers = const {}}) async {
    final bytes = await _bytes(from, headers);
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw unreadable;
    }
  }

  /// Whatever stops it before the end also ends the request, so that nothing more is downloaded.
  Future<Uint8List> _bytes(Uri from, Map<String, String> headers) async {
    final answered = Completer<Uint8List>(), isStopped = Completer<void>();
    StreamSubscription<List<int>>? reading;
    void stop(Object why, [StackTrace? stack]) {
      if (answered.isCompleted) return;
      answered.completeError(why, stack);
      // The first ends it while there is no answer yet, and the second once there is one.
      isStopped.complete();
      reading?.cancel().ignore();
    }

    void fail(Object error, StackTrace stack) => error is Exception
        // It has the whole address in it, and the details help nobody.
        ? stop(const SourceException('can’t be reached. Check that you are online.', isWait: true))
        : stop(error, stack);

    Future<void> ask() async {
      final request = http.AbortableRequest('GET', from, abortTrigger: isStopped.future)
        // A key must not go anywhere but to the source it is for.
        ..followRedirects = false
        ..headers.addAll(headers);
      final answer = await _client.send(request);
      final read = BytesBuilder(copy: false);
      // One that nobody waits for any more is listened to as well, because only that can end it.
      reading = answer.stream.listen(
        (part) {
          if (answered.isCompleted) return;
          read.length + part.length > limit ? stop(unreadable) : read.add(part);
        },
        onError: fail,
        onDone: () {
          if (!answered.isCompleted) answered.complete(read.takeBytes());
        },
        cancelOnError: true,
      );
      if (_refusal(answer.statusCode) case final refusal?) stop(refusal);
      if (isStopped.isCompleted) reading?.cancel().ignore();
    }

    final timer = Timer(
      timeout,
      () => stop(const SourceException('took too long to answer.', isWait: true)),
    );
    ask().catchError(fail).ignore();
    try {
      return await answered.future;
    } finally {
      timer.cancel();
    }
  }

  /// Null if there is an answer to read.
  static SourceException? _refusal(int status) => switch (status) {
    200 => null,
    401 || 403 => const SourceException('didn’t accept the key.'),
    429 => const SourceException('was asked too often, so the rest comes later.', isWait: true),
    _ => SourceException('had no answer (error $status).'),
  };

  static const unreadable = SourceException('gave an answer that the app can’t read.');
}

/// A number from JSON, or from a text in it, that is above zero. Null if it isn't one.
Decimal? priceFrom(Object? json) {
  if (json is! num && json is! String) return null;
  final text = '$json';
  // Working with a number costs the square of its length, and no real one is nearly as long.
  if (text.length > _longest) return null;
  final number = num.tryParse(text);
  if (number == null || !number.isFinite || number <= 0) return null;
  // Some write small ones like 1e-7, which has to be written out.
  final price = Decimal.tryParse(text) ?? Decimal.tryParse(number.toStringAsFixed(16));
  // Written out, the smallest are nothing.
  return price == null || price.isZero ? null : price.trimmed;
}

/// A number in JSON has at most 24 characters, and a [Decimal] is worked out to 28 digits.
const _longest = 40;

/// [number] with as many digits as rates have. The rest would only look exact. One that is almost
/// nothing becomes zero.
Decimal rounded(Decimal number) {
  var scale = 6;
  for (var least = Decimal.one; number < least && scale < 16; least = least / _ten) {
    scale++;
  }
  return number.withScale(scale).trimmed;
}

final _ten = Decimal.parse('10');
