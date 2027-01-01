import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:sqlite3/sqlite3.dart';

import 'log_file.dart';

/// How far a device has read and written with one key.
///
/// Losing it is safe: the next sync reads everything again, and writes as a new writer.
class SyncState {
  SyncState._(this._db);

  factory SyncState.open(String path) {
    final db = sqlite3.open(path);
    db.execute('''
      PRAGMA synchronous = FULL;
      -- `vault` is the shared ledger that this device belongs to.
      CREATE TABLE IF NOT EXISTS self (
        key_id TEXT NOT NULL, writer TEXT NOT NULL, vault TEXT) STRICT;
      -- How far each writer has been read, itself included. Others have read it up to `expected`.
      CREATE TABLE IF NOT EXISTS writers (
        writer TEXT PRIMARY KEY, last INTEGER NOT NULL, hash TEXT NOT NULL,
        expected INTEGER NOT NULL) STRICT;
      -- The batches that are in the store, or in `files` and on their way.
      CREATE TABLE IF NOT EXISTS stored (
        device TEXT NOT NULL, seq INTEGER NOT NULL, PRIMARY KEY (device, seq)) STRICT, WITHOUT ROWID;
      -- What this writer has in the store, or should have. Kept as sent, so that sending it again
      -- after a failure can't make a second version.
      CREATE TABLE IF NOT EXISTS files (
        first INTEGER PRIMARY KEY, last INTEGER NOT NULL, bytes BLOB NOT NULL) STRICT;
      CREATE TABLE IF NOT EXISTS not_ours (name TEXT PRIMARY KEY) STRICT;
      -- Bank files in the store that are right. Their names have the key in them.
      CREATE TABLE IF NOT EXISTS right_files (name TEXT PRIMARY KEY) STRICT;
    ''');
    if (db.select('SELECT 1 FROM self').isEmpty) {
      db.execute("INSERT INTO self VALUES ('', ?, NULL)", [IdMaker().next()]);
    }
    return SyncState._(db);
  }

  final Database _db;

  String get writer => _self('writer')!;
  String? get vault => _self('vault');
  set vault(String? id) => _db.execute('UPDATE self SET vault = ?', [id]);
  String? _self(String column) => _db.select('SELECT $column FROM self').single[column] as String?;

  /// Nothing read or written with another key counts for this one.
  void useKey(String keyId) {
    if (_self('key_id') != keyId) startAgain(keyId);
  }

  /// Gives the next writer its name, see `Identity.newWriter`.
  String Function() newWriter = IdMaker().next;

  /// Forgets everything but the vault, and goes on as a new writer.
  void startAgain([String keyId = '']) => together(() {
    _db.execute('DELETE FROM writers; DELETE FROM stored; DELETE FROM files;');
    _db.execute('UPDATE self SET key_id = ?, writer = ?', [keyId, newWriter()]);
  });

  void close() => _db.close();

  void together(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  // ---- Writers

  (int last, String hash) headOf(String writer) {
    final rows = _db.select('SELECT last, hash FROM writers WHERE writer = ?', [writer]).rows;
    return rows.isEmpty ? (0, '') : (rows.single[0] as int, rows.single[1] as String);
  }

  /// How far each writer has been read, and how far it is known to go.
  Map<String, (int last, int expected)> get writers => {
    for (final [writer as String, last as int, expected as int]
        in _db.select('SELECT writer, last, expected FROM writers').rows)
      writer: (last, expected),
  };

  /// Notes that [part] of [writer] has been read or made, and what it says of others.
  void add(String writer, Part part) {
    _db.execute(
      'INSERT INTO writers VALUES (?1, ?2, ?3, ?2) ON CONFLICT DO UPDATE '
      'SET last = ?2, hash = ?3, expected = max(expected, ?2)',
      [writer, part.number, part.hash],
    );
    for (final MapEntry(key: other, value: last) in part.heads.entries) {
      _db.execute(
        'INSERT INTO writers VALUES (?1, 0, \'\', ?2) ON CONFLICT DO UPDATE '
        'SET expected = max(expected, ?2)',
        [other, last],
      );
    }
    final insert = _db.prepare('INSERT OR IGNORE INTO stored VALUES (?, ?)');
    for (final batch in part.batches) {
      insert.execute([batch.device, batch.seq]);
    }
    insert.close();
  }

  // ---- Batches

  /// Those of [ledger] that aren't in the store: its own new ones, and any that came with a backup.
  List<Batch> missingFrom(Ledger ledger) {
    final complete = _db.select('''
      SELECT device, max(seq) FROM (
        SELECT device, seq, row_number() OVER (PARTITION BY device ORDER BY seq) AS place FROM stored
      ) WHERE seq = place GROUP BY device''').rows;
    final isStored = _db.prepare('SELECT 1 FROM stored WHERE device = ? AND seq = ?');
    try {
      return [
        for (final batch in ledger.changes.since({
          for (final [device as String, seq as int] in complete) device: seq,
        }))
          if (isStored.select([batch.device, batch.seq]).isEmpty) batch,
      ];
    } finally {
      isStored.close();
    }
  }

  /// Whether [ledger] has lost some that were read or written before, as after only its own file was
  /// put back from a backup.
  bool hasMoreThan(Ledger ledger) {
    final here = ledger.changes.lengths;
    return _db
        .select('SELECT device, count(*) FROM stored GROUP BY device')
        .rows
        .any((row) => (here[row[0]] ?? 0) < (row[1]! as int));
  }

  // ---- Files of this writer

  List<(int first, int last, int size)> get files => [
    for (final [first as int, last as int, size as int]
        in _db.select('SELECT first, last, length(bytes) FROM files ORDER BY first').rows)
      (first, last, size),
  ];

  Uint8List bytesOf(int first) =>
      _db.select('SELECT bytes FROM files WHERE first = ?', [first]).single['bytes'] as Uint8List;

  /// Puts a file in place of those with the same parts.
  void keep(int first, int last, Uint8List bytes) {
    _db.execute('DELETE FROM files WHERE first BETWEEN ? AND ?', [first, last]);
    _db.execute('INSERT INTO files VALUES (?, ?, ?)', [first, last, bytes]);
  }

  // ---- Bank files, see `SourceFiles.send`

  Set<String> get rightFiles => {
    for (final [name as String] in _db.select('SELECT name FROM right_files').rows) name,
  };

  void noteRight(String name) =>
      _db.execute('INSERT OR IGNORE INTO right_files VALUES (?)', [name]);

  // ---- Keys that the recovery key didn't open

  Set<String> get notOurs => {
    for (final [name as String] in _db.select('SELECT name FROM not_ours').rows) name,
  };

  void refuse(Iterable<String> names) {
    for (final name in names) {
      _db.execute('INSERT OR IGNORE INTO not_ours VALUES (?)', [name]);
    }
  }
}
