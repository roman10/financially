import 'dart:async';
import 'dart:isolate';

import 'package:ledger/ledger.dart';

import '../files/formats_folder.dart';
import '../shared/money.dart';
import 'cancellation.dart';
import 'desk.dart';
import 'kind.dart';
import 'link.dart';
import 'requests.dart';

/// Keeps a ledger in an isolate of its own, so that nothing it does holds up the screen.
///
/// Whatever reads or draws a PDF has to run there too, as a query or a change. Only one isolate can do
/// that at a time, and the others stand still until it is done, which the one of the screen mustn't.
class LedgerWorker implements LedgerLink {
  LedgerWorker._(this._inbox) {
    _inbox.listen(_take);
  }

  /// Opens the ledger at [path], or starts one there. Throws a [LedgerTrouble] if it can't.
  ///
  /// [formatsFolder] is the folder with the formats the person made by labelling columns. [isCompany]
  /// is whether it is the ledger of a business. If that is null, it stays what it was.
  static Future<LedgerWorker> open(
    String path, {
    String? key,
    String? formatsFolder,
    bool? isCompany,
  }) async {
    final worker = LedgerWorker._(ReceivePort('ledger answers'));
    try {
      await Isolate.spawn(
        _work,
        (worker._inbox.sendPort, path, key, formatsFolder, isCompany),
        debugName: 'ledger',
        onExit: worker._inbox.sendPort,
      );
      await worker._opened.future;
      return worker;
    } catch (_) {
      worker._inbox.close();
      rethrow;
    }
  }

  final ReceivePort _inbox;
  final _opened = Completer<void>();
  final _changed = StreamController<void>.broadcast();
  final _waiting = <int, (Completer<Object?>, void Function(Object progress)?)>{};
  late final SendPort _outbox;
  var _count = 0;
  Future<void>? _closing;
  var _hasEnded = false;

  @override
  Stream<void> get changed => _changed.stream;

  @override
  Future<T> ask<T>(LedgerQuery<T> query) => _send(_Asked(query, areHidden: Money.isHidden), null);

  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object progress)? onTold,
    Cancellation? cancellation,
  }) => _send(change, onTold, cancellation);

  @override
  Future<void> close() => _closing ??= _send<Object?>(null, null);

  Future<T> _send<T>(
    Object? request,
    void Function(Object progress)? onTold, [
    Cancellation? cancellation,
  ]) async {
    if (_closing != null || _hasEnded) throw _stopped;
    cancellation?.check();
    final done = Completer<Object?>(), id = _count++;
    // Before anything waits for it, because it may not be possible to copy the request.
    _copyTo(_outbox, (id, request));
    _waiting[id] = (done, onTold);
    unawaited(
      cancellation?.whenCancelled.then((_) {
        if (_waiting.containsKey(id)) _outbox.send((id, const _Cancel()));
      }),
    );
    return await done.future as T;
  }

  void _take(Object? message) {
    switch (message) {
      case final SendPort outbox:
        _outbox = outbox;
        _opened.complete();
      case _Changed():
        _changed.add(null);
      case _Told(:final id, :final progress):
        _waiting[id]?.$2?.call(progress);
      case _Answered(:final id, :final answer):
        _waiting.remove(id)?.$1.complete(answer);
      case _Failed(id: null, :final trouble):
        _opened.completeError(trouble);
      case _Failed(:final id, :final trouble):
        _waiting.remove(id)?.$1.completeError(trouble);
      // The isolate has ended.
      case null:
        _hasEnded = true;
        _inbox.close();
        _changed.close();
        for (final (done, _) in _waiting.values) {
          done.completeError(_stopped);
        }
        _waiting.clear();
        if (!_opened.isCompleted) _opened.completeError(_stopped);
    }
  }
}

const _stopped = LedgerTrouble('The ledger is closed, so quit the app and open it again.');

void _copyTo(SendPort port, Object message) {
  try {
    port.send(message);
  } on ArgumentError catch (e, stack) {
    throw LedgerTrouble.bug(e, stack);
  }
}

/// A question, and whether the screen hides amounts now, which only its own isolate knows.
class _Asked {
  const _Asked(this.query, {required this.areHidden});
  final LedgerQuery<Object?> query;
  final bool areHidden;
}

/// Instead of a request: the one with this number isn't wanted any more.
class _Cancel {
  const _Cancel();
}

class _Changed {
  const _Changed();
}

class _Told {
  const _Told(this.id, this.progress);
  final int id;
  final Object progress;
}

class _Answered {
  const _Answered(this.id, this.answer);
  final int id;
  final Object? answer;
}

class _Failed {
  const _Failed(this.id, this.trouble);

  /// Null if the ledger couldn't be opened.
  final int? id;
  final LedgerTrouble trouble;
}

void _work((SendPort, String, String?, String?, bool?) start) {
  final (outbox, path, key, formatsFolder, isCompany) = start;
  final LedgerDesk desk;
  try {
    final ledger = Ledger.open(path, key: key);
    if (isCompany != null) keepKind(ledger, isCompany: isCompany);
    desk = LedgerDesk(ledger, folder: formatsFolder == null ? null : FormatsFolder(formatsFolder));
  } catch (e, stack) {
    return outbox.send(_Failed(null, LedgerTrouble.from(e, stack)));
  }
  final inbox = ReceivePort('ledger requests');
  final cancellations = <int, Cancellation>{};
  desk.changed.listen((_) => outbox.send(const _Changed()));
  inbox.listen((message) async {
    final (id, request) = message as (int, Object?);
    if (request is _Cancel) return cancellations[id]?.cancel();
    try {
      final Object? answer;
      switch (request) {
        case _Asked(:final query, :final areHidden):
          // The answer is worked out before this goes on, so it is the only one that this counts for.
          Money.isHidden = areHidden;
          answer = await desk.ask(query);
        case final LedgerChange<Object?> change:
          answer = await desk.change(
            change,
            onTold: (progress) => outbox.send(_Told(id, progress)),
            cancellation: cancellations[id] = Cancellation(),
          );
        default:
          await desk.close();
          inbox.close();
          answer = null;
      }
      _copyTo(outbox, _Answered(id, answer));
    } catch (e, stack) {
      outbox.send(_Failed(id, LedgerTrouble.from(e, stack)));
    } finally {
      cancellations.remove(id);
    }
  });
  outbox.send(inbox.sendPort);
}
