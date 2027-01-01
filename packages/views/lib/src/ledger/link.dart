import 'dart:io';

import 'package:ledger/ledger.dart';

import 'cancellation.dart';
import 'requests.dart';

/// The way to a ledger, wherever it runs.
abstract interface class LedgerLink {
  /// Throws a [LedgerTrouble] if there is no answer.
  Future<T> ask<T>(LedgerQuery<T> query);

  /// Changes run one after the other, in the order given, except those that wait for others. Throws
  /// a [LedgerTrouble] if it couldn't be done.
  ///
  /// With a [cancellation] it isn't begun once that is cancelled, and a [CancellableChange] also stops
  /// halfway. That throws a [Cancelled]. If it comes too late, the change is made.
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object progress)? onTold,
    Cancellation? cancellation,
  });

  /// Whenever the ledger is different, so that earlier answers may be out of date.
  Stream<void> get changed;

  /// Finishes the changes it was given, and closes the ledger.
  Future<void> close();
}

/// Why something couldn't be done, in words for the person.
class LedgerTrouble implements Exception {
  const LedgerTrouble(this.message, {this.details, this.isWrongKey = false});

  factory LedgerTrouble.from(Object error, StackTrace stack) => switch (error) {
    LedgerTrouble() => error,
    WrongKeyException() => LedgerTrouble(error.message, isWrongKey: true),
    FormatException(:final message) => LedgerTrouble(message),
    FileSystemException(:final message) => LedgerTrouble('$message.'),
    ArgumentError(message: final String message) when error is! RangeError => LedgerTrouble(
      message,
    ),
    _ => switch (diskTrouble(error)) {
      final message? => LedgerTrouble(message),
      null => LedgerTrouble.bug(error, stack),
    },
  };

  /// Something that only a mistake in the app can lead to.
  LedgerTrouble.bug(Object error, StackTrace stack)
    : this('Something went wrong in the app, so this wasn’t done.', details: '$error\n$stack');

  final String message;

  /// Whether the ledger can't be read with the key given.
  final bool isWrongKey;

  /// For whoever repairs the app. Null if [message] says it all.
  final String? details;

  @override
  String toString() => details == null ? message : '$message\n$details';
}
