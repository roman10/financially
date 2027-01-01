import 'dart:async';

import 'link.dart';

/// The way to stop a change that isn't wanted any more. Give it to `LedgerLink.change`.
class Cancellation {
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  /// Never done if nobody cancels.
  Future<void> get whenCancelled => _cancelled.future;

  /// Does nothing the second time, or once the change is made.
  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }

  /// Throws a [Cancelled] if it is.
  void check() {
    if (isCancelled) throw const Cancelled();
  }

  /// The same, once whatever was sent to this isolate until now has been heard. Waiting for something
  /// that is there already doesn't do that.
  Future<void> listen() async {
    await Future<void>.delayed(Duration.zero);
    check();
  }
}

/// The change was cancelled, and did nothing. Nobody has to be told why.
class Cancelled extends LedgerTrouble {
  const Cancelled() : super('This was cancelled.');
}
