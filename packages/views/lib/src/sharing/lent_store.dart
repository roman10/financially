import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sync/sync.dart';

/// Lets the ledger's isolate use [store], which only works in this one, because a phone's Keychain and
/// network can only be reached from there. [use] gets what a `LedgerChange` can carry to a
/// [BorrowedStore].
///
/// What ends the whole sync, such as a Mac that is gone, comes out of here as it was thrown, and not
/// in the words of the other isolate.
Future<T> lend<T>(FileStore store, Future<T> Function(SendPort store) use) async {
  final inbox = ReceivePort('lent store');
  (Object, StackTrace)? gone;
  inbox.listen((message) async {
    final (answerTo, name, id, bytes) = message as _Request;
    // Once it is gone, nothing else is tried.
    if (gone != null) return answerTo.send(const _Gone());
    try {
      answerTo.send(
        _Answer(switch (name) {
          _Verb.list => await store.list(),
          _Verb.get => await store.get(id!),
          _Verb.put => await store.put(id!, bytes!).then((_) => null),
          _Verb.delete => await store.delete(id!).then((_) => null),
        }),
      );
    } on StoreException catch (e) {
      answerTo.send(e);
    } catch (e, stack) {
      gone ??= (e, stack);
      answerTo.send(const _Gone());
    }
  });
  try {
    return await use(inbox.sendPort);
  } catch (_) {
    if (gone case (final error, final stack)) Error.throwWithStackTrace(error, stack);
    rethrow;
  } finally {
    inbox.close();
  }
}

enum _Verb { list, get, put, delete }

typedef _Request = (SendPort answerTo, _Verb verb, String? id, Uint8List? bytes);

class _Answer {
  const _Answer(this.value);
  final Object? value;
}

class _Gone implements Exception {
  const _Gone();
}

/// The other end of [lend].
class BorrowedStore implements FileStore {
  const BorrowedStore(this._lender);
  final SendPort _lender;

  @override
  Future<List<Stored>> list() => _ask(_Verb.list);
  @override
  Future<Uint8List> get(String id) => _ask(_Verb.get, id);
  @override
  Future<void> put(String name, Uint8List bytes) => _ask(_Verb.put, name, bytes);
  @override
  Future<void> delete(String id) => _ask(_Verb.delete, id);

  Future<T> _ask<T>(_Verb verb, [String? id, Uint8List? bytes]) async {
    final inbox = ReceivePort('store answer');
    _lender.send((inbox.sendPort, verb, id, bytes));
    // It closes with the first message.
    return switch (await inbox.first) {
      _Answer(:final value) => value as T,
      final Exception e => throw e,
      final other => throw StateError('$other'),
    };
  }
}
