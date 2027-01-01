import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// What the agents here asked for and got, in the ledger's file and so encrypted with it.
///
/// Like the `LocalStore`, it is only about this device: it is never synced, exported or undone. It has a
/// table of its own because it grows with each question, and nothing on screen is worked out from it.
class AgentRecord {
  AgentRecord(this._db, this._path) {
    _saving(
      () => _db
        ..execute(
          'CREATE TABLE IF NOT EXISTS agent_record (n INTEGER PRIMARY KEY AUTOINCREMENT, '
          'time INTEGER NOT NULL, connection TEXT NOT NULL, kind TEXT NOT NULL, '
          'fields TEXT NOT NULL) STRICT',
        )
        ..execute(
          'CREATE INDEX IF NOT EXISTS agent_record_of ON agent_record (connection, kind, n)',
        )
        ..execute(
          'CREATE INDEX IF NOT EXISTS agent_record_at ON agent_record (connection, kind, time)',
        ),
    );
  }
  final Database _db;
  final String? _path;

  /// Writes something down and returns its number. If this throws, the agent mustn't get anything.
  int add({
    required DateTime time,
    required String connection,
    required String kind,
    required Map<String, Object?> fields,
  }) => _saving(() {
    _db.execute('INSERT INTO agent_record (time, connection, kind, fields) VALUES (?, ?, ?, ?)', [
      time.millisecondsSinceEpoch,
      connection,
      kind,
      jsonEncode(fields),
    ]);
    return _db.lastInsertRowId;
  });

  /// Says more about what [add] wrote down.
  void complete(int n, Map<String, Object?> fields) => _saving(
    () => _db.execute('UPDATE agent_record SET fields = ? WHERE n = ?', [jsonEncode(fields), n]),
  );

  /// The newest first. Only of one [connection] or [kind] if they are given, and only those older than
  /// [before].
  List<AgentRecorded> latest({int limit = 100, int? before, String? connection, String? kind}) {
    // Only what is asked for, or SQLite would read the whole table to find a few.
    final (where, values) = _where(before: before, connection: connection, kind: kind);
    return [
      for (final [n as int, time as int, connection as String, kind as String, fields as String]
          in _db.select(
            'SELECT n, time, connection, kind, fields FROM agent_record $where '
            'ORDER BY n DESC LIMIT ?',
            [...values, limit],
          ).rows)
        (
          n: n,
          time: DateTime.fromMillisecondsSinceEpoch(time),
          connection: connection,
          kind: kind,
          fields: jsonDecode(fields) as Map<String, Object?>,
        ),
    ];
  }

  static (String, List<Object?>) _where({int? before, String? connection, String? kind}) {
    final all = [
      if (connection != null) ('connection = ?', connection),
      if (kind != null) ('kind = ?', kind),
      if (before != null) ('n < ?', before),
    ];
    return (
      all.isEmpty ? '' : 'WHERE ${all.map((one) => one.$1).join(' AND ')}',
      [for (final one in all) one.$2],
    );
  }

  /// Whether there are [count] of one [connection] and [kind] between two times. Others can be from later,
  /// if somebody has put the clock back.
  bool hasBetween(
    DateTime from,
    DateTime to,
    int count, {
    required String connection,
    required String kind,
  }) => _db.select(
    'SELECT 1 FROM agent_record WHERE connection = ? AND kind = ? AND time BETWEEN ? AND ? '
    'LIMIT 1 OFFSET ?',
    [connection, kind, from.millisecondsSinceEpoch, to.millisecondsSinceEpoch, count - 1],
  ).isNotEmpty;

  /// Takes away the oldest of one [connection] and [kind] once they have more than [most] characters
  /// together, and then a tenth more than it has to. Returns how many went and when the last of them was. Null
  /// if none had to.
  ({int count, DateTime last})? trim({
    required String connection,
    required String kind,
    required int most,
  }) => _saving(() {
    final of = [connection, kind];
    final size =
        _db
                .select(
                  'SELECT total(length(fields)) FROM agent_record WHERE connection = ? AND kind = ?',
                  of,
                )
                .rows
                .single
                .single!
            as double;
    if (size <= most) return null;
    var tooMuch = size - most * 0.9, count = 0, last = 0, lastTime = 0;
    final sizes = _db.select(
      'SELECT n, time, length(fields) FROM agent_record WHERE connection = ? AND kind = ? ORDER BY n',
      of,
    );
    for (final [n as int, time as int, length as int] in sizes.rows) {
      if (tooMuch <= 0) break;
      tooMuch -= length;
      (count, last, lastTime) = (count + 1, n, time);
    }
    _db.execute('DELETE FROM agent_record WHERE connection = ? AND kind = ? AND n <= ?', [
      ...of,
      last,
    ]);
    return (count: count, last: DateTime.fromMillisecondsSinceEpoch(lastTime));
  });

  /// Takes everything away, and gives the space back if it was much.
  void clear() => _saving(() {
    _db.execute('DELETE FROM agent_record');
    int pragma(String name) => _db.select('PRAGMA $name').rows.single.single! as int;
    if (_db.autocommit && pragma('freelist_count') * pragma('page_size') > 8 << 20) {
      _db.execute('VACUUM');
    }
  });

  T _saving<T>(T Function() save) {
    try {
      return save();
    } on SqliteException catch (e) {
      throw FileSystemException(
        'Nothing was saved because of the ledger’s file: ${e.message}',
        _path,
      );
    }
  }
}

typedef AgentRecorded = ({
  int n,
  DateTime time,
  String connection,
  String kind,
  Map<String, Object?> fields,
});
