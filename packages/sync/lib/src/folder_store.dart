import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'file_store.dart';

/// A store in a folder on this computer.
///
/// Each file is called `<size>-<name>`. Other devices reach the folder through a listing that has
/// only names, and need the size to see whether a file is whole.
class FolderStore implements FileStore {
  FolderStore(this.folder);
  final String folder;

  static final _id = RegExp(r'^(\d{1,10})-([A-Za-z0-9][A-Za-z0-9._-]*)$');
  static final _random = Random.secure();

  static String idOf(String name, int size) => '$size-$name';

  /// Null if [id] can't be a file of a store.
  static Stored? parse(String id) {
    final match = _id.firstMatch(id);
    return match == null ? null : Stored(id, match[2]!, int.parse(match[1]!));
  }

  @override
  Future<List<Stored>> list() => _try(() async {
    final directory = Directory(folder);
    if (!await directory.exists()) return [];
    return [
      await for (final entry in directory.list())
        if (entry is File) ?parse(p.basename(entry.path)),
    ];
  });

  @override
  Future<Uint8List> get(String id) async =>
      await read(id) ?? (throw const StoreException('There is no such file.'));

  /// Null if there is no such file.
  Future<Uint8List?> read(String id) => _try(() async {
    try {
      return await File(_path(id)).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  });

  /// Asks [check] last, when nothing but the new name is left to do, and if that throws, nothing is
  /// there.
  @override
  Future<void> put(String name, Uint8List bytes, {Future<void> Function()? check}) =>
      _try(() async {
        final path = _path(idOf(name, bytes.length));
        await Directory(folder).create(recursive: true);
        // Another isolate can be writing too. A name that starts with a dot is never listed.
        final partial = File(p.join(folder, '.${_random.nextInt(1 << 32)}.part'));
        try {
          await partial.writeAsBytes(bytes, flush: true);
          await check?.call();
          await partial.rename(path);
        } catch (_) {
          if (await partial.exists()) await partial.delete();
          rethrow;
        }
      });

  @override
  Future<void> delete(String id) => _try(() async {
    final file = File(_path(id));
    if (await file.exists()) await file.delete();
  });

  /// Never outside [folder].
  String _path(String id) =>
      parse(id) == null ? throw StoreException('No file can be called $id.') : p.join(folder, id);

  static Future<T> _try<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on FileSystemException catch (e) {
      throw StoreException(e.message);
    }
  }
}
