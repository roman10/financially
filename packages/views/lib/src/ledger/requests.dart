import 'dart:async';

import 'cancellation.dart';
import 'now.dart';

/// Something that a screen wants to know.
///
/// It runs where the ledger is, which may be another isolate. So it and its answer are copied, and
/// can only hold plain values: no functions, widgets or controllers.
abstract class LedgerQuery<T> {
  const LedgerQuery();

  /// What the answer depends on besides the ledger, such as a record of a month and a filter. Two
  /// queries of one class are the same if this is equal.
  Object? get given => null;

  /// Whether it needs little that others don't need too. After a change it is then asked before those
  /// that take longer, so that a person sees soon what they did.
  bool get isQuick => false;

  /// Whether it has every digit while amounts are hidden, because it isn't for reading.
  bool get isExact => false;

  T answer(LedgerNow now);

  @override
  bool operator ==(Object other) =>
      other is LedgerQuery && other.runtimeType == runtimeType && other.given == given;
  @override
  int get hashCode => Object.hash(runtimeType, given);
}

/// Something that a person does to the ledger. It is copied like a [LedgerQuery].
///
/// Most give a `Message`, which the app then shows.
abstract class LedgerChange<T> {
  const LedgerChange();

  /// Does it. No other change runs until this one is done, except if it [waitsForOthers]. [tell] sends the screen something before
  /// that, such as how far it is.
  ///
  /// One that takes long should `await` now and then, so that queries can be answered meanwhile. It
  /// can't leave the ledger half changed at that moment.
  ///
  /// Throws what the ledger throws if it can't be done. The person reads its message.
  FutureOr<T> make(LedgerNow now, void Function(Object progress) tell);

  /// Whether it spends most of its time waiting for another device. It still starts after the
  /// changes before it, but those after it don't wait for it, so [LedgerNow] can be out of date
  /// each time it goes on.
  bool get waitsForOthers => false;

  /// Whether it can be made in an empty ledger that waits for what a phone has.
  bool get worksWhileAwaiting => false;
}

/// A change that can be cancelled while it is made, because it takes long and saves nothing before its
/// end.
abstract class CancellableChange<T> extends LedgerChange<T> {
  const CancellableChange();

  /// Does it like [make], and throws a [Cancelled] soon after it is cancelled. It only hears of that
  /// while it waits for something, see [Cancellation.listen].
  Future<T> makeUnless(
    Cancellation cancellation,
    LedgerNow now,
    void Function(Object progress) tell,
  );

  @override
  Future<T> make(LedgerNow now, void Function(Object progress) tell) =>
      makeUnless(Cancellation(), now, tell);
}
