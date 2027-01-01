import 'dart:typed_data';

/// One file as a listing shows it.
class Stored {
  const Stored(this.id, this.name, this.size);

  /// Given by the store. Two files can have one name, but never one id.
  final String id;
  final String name;
  final int size;
}

/// A shared folder that knows nothing about ledgers.
///
/// It promises only what Google Drive documents. Names needn't be unique, so putting a file twice
/// makes two. A listing can be out of date, which Drive neither confirms nor rules out. A file that
/// was put never changes.
abstract interface class FileStore {
  Future<List<Stored>> list();

  /// Throws a [StoreException] if there is no such file any more, or if it can't be reached.
  Future<Uint8List> get(String id);

  /// After a [StoreException] nobody knows whether the file is there, there twice, or cut short.
  Future<void> put(String name, Uint8List bytes);
  Future<void> delete(String id);
}

/// Something that a person can be told: its text is a sentence for them.
abstract interface class SyncException implements Exception {}

class StoreException implements SyncException {
  const StoreException(this.message);
  final String message;
  @override
  String toString() => message;
}
