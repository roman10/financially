import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

import '../shell/toasts.dart';

/// The open ledger, for every screen. Get it with `App.of(context).ledger`.
class LedgerModel {
  LedgerModel(this._link, this._toasts) {
    _changes = _link.changed.listen((_) => askAgain());
  }
  final LedgerLink _link;
  final Toasts _toasts;
  late final StreamSubscription<void> _changes;
  final _answers = <LedgerQuery<Object?>, Answer<Object?>>{};

  /// Whenever the ledger is different.
  Stream<void> get changed => _link.changed;

  /// Asks once. A screen shows what it asks for with a `LedgerBuilder` instead, which also notices
  /// changes.
  Future<T> ask<T>(LedgerQuery<T> query) => _link.ask(query);

  /// Asks all that is on screen again, because the ledger is different or amounts are written otherwise.
  void askAgain() {
    // The ledger answers one question after the other, in the order asked. Whose something is would
    // otherwise wait for all that has to be worked out again, such as the number beside Review.
    final answers = [..._answers.values];
    for (final isQuick in [true, false]) {
      for (final answer in answers.where((answer) => answer.query.isQuick == isQuick)) {
        answer._outdate();
      }
    }
  }

  /// Makes a change without a word. It throws a [LedgerTrouble] if that can't be done.
  Future<T> make<T>(LedgerChange<T> change) => _link.change(change);

  /// Makes a change, and tells the person: its [Message], or why it couldn't be made. Null in that
  /// case, and also if it was stopped with [cancellation], which needs no word. [onTold] gets what it
  /// says in the meantime.
  Future<T?> change<T>(
    LedgerChange<T> change, {
    void Function(Object)? onTold,
    Cancellation? cancellation,
  }) async {
    try {
      final answer = await _link.change(change, onTold: onTold, cancellation: cancellation);
      if (answer is Message) _say(answer);
      return answer;
    } on Cancelled {
      return null;
    } on LedgerTrouble catch (trouble) {
      _toasts.trouble(trouble);
      return null;
    }
  }

  /// Takes back several changes without a word, the last one first. What it gives is about all of them.
  Future<TookBack> takeBackEach(List<String> batchIds) async {
    TookBack? said;
    for (final batchId in batchIds.reversed) {
      final next = await make(TakeBack(batchId));
      said = said == null ? next : next.and(said);
    }
    return said!;
  }

  /// Takes back all that an import did: [batchIds] here, and what [others] take back in other ledgers.
  /// It tells the person what came of it. False if it couldn't be done.
  Future<bool> takeBackAll(
    List<String> batchIds, {
    List<Future<TookBack> Function()> others = const [],
  }) async {
    // It can be brought back from the message.
    if ((batchIds, others) case ([final only], [])) return await change(TakeBack(only)) != null;
    try {
      var isWhole = batchIds.isEmpty || (await takeBackEach(batchIds)).isWhole;
      for (final takeBack in others) {
        isWhole = (await takeBack()).isWhole && isWhole;
      }
      _toasts.show(
        isWhole
            ? 'Everything was taken back'
            : 'It was taken back, except for what was changed again since',
      );
      return true;
    } on LedgerTrouble catch (trouble) {
      _toasts.trouble(trouble);
      return false;
    }
  }

  void _say(Message message) => _toasts.show(message.text, [
    if (message.also case (final label, final next)) (label, () => unawaited(change(next))),
    if (message.undo case final batchId?) ('Undo', () => unawaited(change(TakeBack(batchId)))),
  ]);

  /// The answer to [query] as it is now and later. The same object for the same query.
  Answer<T> answerTo<T>(LedgerQuery<T> query) {
    // Taken out and put in again, so that the longest unused are first.
    final answer = _answers.remove(query) as Answer<T>? ?? Answer<T>._(this, query);
    _answers[query] = answer;
    if (_answers.length > 24) {
      final unused = [
        for (final MapEntry(:key, value: old) in _answers.entries)
          if (!old.hasListeners && old != answer) key,
      ];
      unused.take(8).forEach(_answers.remove);
    }
    return answer;
  }

  Future<void> close() async {
    await _changes.cancel();
    await _link.close();
  }
}

/// What the ledger answered last. While something listens, it asks again after each change, and
/// keeps the last answer until the next is there.
class Answer<T> extends ChangeNotifier {
  Answer._(this._model, this.query);
  final LedgerModel _model;
  final LedgerQuery<T> query;

  T? _value;
  bool _isThere = false, _isOld = true, _isAsking = false;
  Completer<void>? _upToDate;
  LedgerTrouble? _trouble;

  /// Null until the first answer. See [isThere], because null can be the answer too.
  T? get value => _value;
  bool get isThere => _isThere;

  /// Why the last question had no answer.
  LedgerTrouble? get trouble => _trouble;

  bool get isAsking => _isAsking;

  /// When [value] has every change that was made before now, or at once if nothing shows it. Those who
  /// listen have heard of it by then.
  Future<void> get upToDate =>
      _isAsking ? (_upToDate ??= Completer<void>()).future : Future.value();

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_isOld) unawaited(_ask());
  }

  @override
  bool get hasListeners => super.hasListeners;

  void _outdate() {
    _isOld = true;
    if (hasListeners) unawaited(_ask());
  }

  Future<void> _ask() async {
    if (_isAsking) return;
    _isAsking = true;
    // Again for as long as something changed in the meantime.
    while (_isOld) {
      _isOld = false;
      try {
        _value = await _model.ask(query);
        _isThere = true;
        _trouble = null;
      } on LedgerTrouble catch (e) {
        _trouble = e;
      }
    }
    _isAsking = false;
    notifyListeners();
    // One who listened can have asked again already.
    if (_isAsking) return;
    _upToDate?.complete();
    _upToDate = null;
  }
}
