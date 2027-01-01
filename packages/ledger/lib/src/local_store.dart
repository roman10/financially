import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// What only this device needs, in the ledger's file and so encrypted with it.
///
/// It isn't part of the ledger: nothing here is in the log of changes, so other devices never get
/// it, and an export doesn't have it. So it is for what can be fetched again, and for what has to
/// stay on this device. Whoever saves something here decides what its fields mean.
class LocalStore {
  LocalStore(this._db, this._path) {
    _db.execute(
      'CREATE TABLE IF NOT EXISTS local '
      '(kind TEXT, id TEXT, fields TEXT NOT NULL, PRIMARY KEY (kind, id)) STRICT',
    );
  }
  final Database _db;
  final String? _path;

  /// Goes up with each change made here, so that whoever worked something out from it can tell.
  int get version => _version;
  int _version = 0;

  /// Everything of one [kind], by id.
  Map<String, Map<String, Object?>> all(String kind) => {
    for (final row in _db.select('SELECT id, fields FROM local WHERE kind = ? ORDER BY id', [kind]))
      row['id'] as String: jsonDecode(row['fields'] as String) as Map<String, Object?>,
  };

  Map<String, Object?>? get(String kind, String id) {
    final rows = _db.select('SELECT fields FROM local WHERE kind = ? AND id = ?', [kind, id]);
    return rows.isEmpty ? null : jsonDecode(rows.first['fields'] as String) as Map<String, Object?>;
  }

  /// Saves all of these or none, by id. Null takes one away. Without [isShown], nothing that a person
  /// sees follows from it, so [version] stays.
  void put(String kind, Map<String, Map<String, Object?>?> items, {bool isShown = true}) {
    if (items.isEmpty) return;
    try {
      _db.execute('SAVEPOINT local');
      try {
        items.forEach((id, fields) {
          fields == null
              ? _db.execute('DELETE FROM local WHERE kind = ? AND id = ?', [kind, id])
              : _db.execute('INSERT OR REPLACE INTO local VALUES (?, ?, ?)', [
                  kind,
                  id,
                  jsonEncode(fields),
                ]);
        });
        _db.execute('RELEASE local');
      } catch (_) {
        _db.execute('ROLLBACK TO local; RELEASE local');
        rethrow;
      }
    } on SqliteException catch (e) {
      throw FileSystemException(
        'Nothing was saved because of the ledger’s file: ${e.message}',
        _path,
      );
    }
    if (isShown) _version++;
  }
}
