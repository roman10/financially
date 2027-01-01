import 'dart:async';

import 'package:flutter/foundation.dart';

import '../screen.dart';

/// A person's answers on their way to the ledger.
///
/// The ledger takes up to a second or two to settle after each, so the screen goes on to the next
/// question at once and leaves out what is in here. It lasts as long as the ledger is open, so that
/// nothing is lost or asked again when the person looks at another screen meanwhile.
class Answers extends ChangeNotifier {
  Answers._(this._ledger);
  static final _all = Expando<Answers>();
  static Answers of(LedgerModel ledger) => _all[ledger] ??= Answers._(ledger);

  final LedgerModel _ledger;

  /// Those that aren't in what the screen shows yet, oldest first.
  final _given = <_Given>[];
  int _seen = 0;
  Future<void>? _sending;

  /// When none of them waits any more. The app may only quit after that.
  Future<void> get sent => _sending ?? Future.value();

  /// What has an answer.
  Set<String> get entryIds => {for (final given in _given) ...given.entryIds};

  void file(List<FiledAs> filed) =>
      _add(_Given({for (final answer in filed) ...answer.entryIds}, filed: filed));

  void give(String entryId, LedgerChange<Answered> change) =>
      _add(_Given({entryId}, change: change));

  /// The screen shows the ledger as it was at [revision].
  void seen(int revision) {
    _seen = revision;
    _given.removeWhere(_isSeen);
  }

  bool _isSeen(_Given given) => switch (given.sent?.revision) {
    final revision? => revision <= _seen,
    null => false,
  };

  /// Takes back the last answer, if it is still in here. Otherwise it is a change like any other,
  /// and this is false.
  bool takeBack() {
    final last = _given.where((given) => given.sent?.isTakenBack != true).lastOrNull;
    switch (last) {
      case null:
        return false;
      case _Given(sent: null):
        _given.remove(last);
        notifyListeners();
      case _Given(:final sent?):
        sent.isTakenBack = true;
        unawaited(
          sent.done.future.then((answered) async {
            if (answered?.undo case final batchId?) await _ledger.change(TakeBack(batchId));
          }),
        );
    }
    return true;
  }

  void _add(_Given given) {
    _given.add(given);
    notifyListeners();
    _sending ??= _send().whenComplete(() => _sending = null);
  }

  /// One change at a time. What a person files meanwhile goes together in the next, so the ledger
  /// never gets far behind them.
  Future<void> _send() async {
    while (true) {
      final waiting = _given.where((given) => given.sent == null);
      if (waiting.isEmpty) break;
      final next = switch (waiting.first) {
        _Given(filed: null) && final one => [one],
        _ => waiting.takeWhile((given) => given.filed != null).toList(),
      };
      final sent = _Sent();
      for (final given in next) {
        given.sent = sent;
      }
      final answered = await _ledger.change(
        next.first.change ?? FileAnswers([for (final given in next) ...given.filed!]),
      );
      sent.revision = answered?.revision;
      sent.done.complete(answered);
      // If it couldn't be done, the person knows why by now, and is asked again.
      if (answered == null) _given.removeWhere(next.contains);
      _given.removeWhere(_isSeen);
      notifyListeners();
    }
  }
}

/// One answer: either [filed] or [change].
class _Given {
  _Given(this.entryIds, {this.filed, this.change});
  final Set<String> entryIds;
  final List<FiledAs>? filed;
  final LedgerChange<Answered>? change;
  _Sent? sent;
}

/// One change, with one answer or more.
class _Sent {
  final done = Completer<Answered?>();
  bool isTakenBack = false;

  /// Of the ledger with it. Null until it is there.
  int? revision;
}
