import 'dart:async';

import 'package:ledger/ledger.dart';

import '../files/formats_folder.dart';
import '../shared/money.dart';
import '../sharing/device_of.dart';
import 'awaiting.dart';
import 'cancellation.dart';
import 'link.dart';
import 'now.dart';
import 'requests.dart';

/// Works on a ledger in this isolate. The app has one in a [LedgerWorker], and tests of screens use
/// one directly, because they can't wait for another isolate.
class LedgerDesk implements LedgerLink {
  LedgerDesk(this._ledger, {this.folder});
  final Ledger _ledger;

  /// See [LedgerNow.folder].
  final FormatsFolder? folder;

  late LedgerNow _now = LedgerNow(_ledger, folder: folder);

  /// The [_version] that [_now] was made of.
  late Object _seen = _version;
  Future<void> _last = Future.value();

  /// Those that wait for others, and so don't hold up what comes after them.
  final _beside = <Future<void>>{};
  final _changed = StreamController<void>.broadcast(sync: true);

  @override
  Stream<void> get changed => _changed.stream;

  @override
  Future<T> ask<T>(LedgerQuery<T> query) async {
    try {
      _refresh();
      final T answer = query.isExact ? Money.exactly(() => query.answer(_now)) : query.answer(_now);
      return answer;
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    }
  }

  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object progress)? onTold,
    Cancellation? cancellation,
  }) {
    final done = _last.then((_) => _make(change, onTold ?? (_) {}, cancellation ?? Cancellation()));
    final over = done.then((_) {}, onError: (_) {});
    if (change.waitsForOthers) {
      _beside.add(over);
      unawaited(over.whenComplete(() => _beside.remove(over)));
    } else {
      _last = over;
    }
    return done;
  }

  /// Notices what a second window or `fin` has done to the same file.
  void _refresh() {
    if (_ledger.refresh()) _renew();
  }

  void _renewIfChanged() {
    if (_version != _seen) _renew();
  }

  void _renew() {
    _now = LedgerNow(_ledger, folder: folder);
    _seen = _version;
    _changed.add(null);
  }

  Future<T> _make<T>(
    LedgerChange<T> change,
    void Function(Object progress) tell,
    Cancellation cancellation,
  ) async {
    try {
      cancellation.check();
      _refresh();
      // One that waits for others may be halfway.
      _renewIfChanged();
      if (isAwaiting(_ledger) && !change.worksWhileAwaiting) {
        throw const LedgerTrouble(
          'This computer is getting your ledger from your phone. Wait until it is here, or cancel '
          'that first.',
        );
      }
      // What it writes down stays, so there can't be dots in it. That also counts after each `await`.
      return await Money.exactly(
        () async => await switch (change) {
          CancellableChange<T>() => change.makeUnless(cancellation, _now, tell),
          _ => change.make(_now, tell),
        },
      );
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    } finally {
      // Part of it can have been done, also if the rest couldn't.
      _renewIfChanged();
    }
  }

  /// Another one after each change, also of what only this device keeps, such as fetched prices.
  /// What came from another device can be older than the newest here, so it counts them.
  Object get _version => (_ledger.changes.length, _ledger.local.version);

  @override
  Future<void> close() => _last = _last.whenComplete(() async {
    await Future.wait(_beside.toList());
    closeDeviceOf(_ledger);
    _ledger.close();
    _changed.close();
  });
}
