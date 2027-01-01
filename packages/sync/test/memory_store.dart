import 'dart:typed_data';

import 'package:sync/sync.dart';

/// A store that always works.
class MemoryStore implements FileStore {
  final files = <String, (String name, Uint8List bytes)>{};
  var _made = 0, gets = 0, puts = 0;

  @override
  Future<List<Stored>> list() async => [
    for (final MapEntry(:key, value: (name, bytes)) in files.entries)
      Stored(key, name, bytes.length),
  ];

  @override
  Future<Uint8List> get(String id) async {
    gets++;
    return files[id]?.$2 ?? (throw const StoreException('There is no such file.'));
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    puts++;
    files['${_made++}'] = (name, Uint8List.fromList(bytes));
  }

  @override
  Future<void> delete(String id) async => files.remove(id);
}
