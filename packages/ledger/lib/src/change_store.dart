import 'dart:collection';
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'changes/json.dart';
import 'changes/stamp.dart';
import 'ids.dart';

/// Who made a change. An [agent] is an AI app that the person let into the ledger, and
/// [Batch.agent] says which.
enum Actor { person, app, agent }

/// The longest [Batch.agent].
const longestAgentName = 64;

/// Whether a person can call an agent that. It is shown on every device, so it is one line.
bool isAgentName(String name) =>
    name.isNotEmpty &&
    name.length <= longestAgentName &&
    name.trim() == name &&
    !name.contains(_controls);
final _controls = RegExp(r'[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]', unicode: true);

/// New values for some fields of one item. A null value clears the field. The field `deleted`
/// set to true removes the item, and null brings it back.
class Change {
  const Change(this.kind, this.id, this.patch);
  final String kind;
  final String id;
  final Map<String, Object?> patch;
}

/// Changes that were made together and are undone together. This is also the unit of sync.
///
/// Older versions of the app can't be fixed any more, so they must be able to refuse what they don't
/// understand. They do that for any key that isn't in [_keys], and a ledger also refuses kinds of
/// items, entries and events that it doesn't know. So a version that saves something else that is
/// new, such as another field or another meaning of one, has to add a key `format` to such a batch.
/// Another `user_version` keeps older versions from opening its ledger files.
///
/// A version that only works out other entries from the same bank files needs no `format`. It raises
/// `currentDerivation`, and older versions then leave that work to it but still sync.
class Batch {
  const Batch({
    required this.id,
    required this.stamp,
    required this.device,
    required this.seq,
    required this.actor,
    required this.label,
    required this.changes,
    this.undoes,
    this.agent,
  });
  final String id;

  /// Hybrid logical clock. Sorting batches by stamp puts them in one order on every device.
  final String stamp;
  final String device;

  /// 1, 2, 3 and so on for each device, so a missing batch can be noticed.
  final int seq;
  final Actor actor;

  /// What the person calls the agent that made it. Null if none did.
  final String? agent;
  final String label;

  /// The batch this one reverses.
  final String? undoes;
  final List<Change> changes;

  Map<String, Object?> toJson() => {
    'id': id,
    'stamp': stamp,
    'device': device,
    'seq': seq,
    'actor': actor.name,
    'agent': ?agent,
    'label': label,
    'undoes': ?undoes,
    'changes': [
      for (final c in changes) {'kind': c.kind, 'id': c.id, 'patch': c.patch},
    ],
  };

  static const _keys = {
    'id',
    'stamp',
    'device',
    'seq',
    'actor',
    'agent',
    'label',
    'undoes',
    'changes',
  };

  /// Throws a [NewerVersionException] if anything is unknown, and another [FormatException] if
  /// anything is missing or of the wrong type. Dropping an unknown part would leave devices holding
  /// different versions of one batch.
  static Batch fromJson(Map<String, Object?> json) {
    if (!json.keys.every(_keys.contains)) throw const NewerVersionException();
    final undoes = json['undoes'], agent = json['agent'];
    if (json
        case {
          'id': final String id,
          'stamp': final String stamp,
          'device': final String device,
          'seq': final int seq,
          'actor': final String actorName,
          'label': final String label,
          'changes': final List<Object?> changes,
        }
        when undoes is String? && agent is String?) {
      final actor = Actor.values.asNameMap()[actorName];
      if (actor == null) throw const NewerVersionException();
      return Batch(
        id: id,
        stamp: stamp,
        device: device,
        seq: seq,
        actor: actor,
        label: label,
        undoes: undoes,
        agent: agent,
        changes: [for (final change in changes) _changeFromJson(change)],
      );
    }
    throw _damaged('a part of it is missing');
  }

  static Change _changeFromJson(Object? json) {
    if (json is Map && !json.keys.every(const {'kind', 'id', 'patch'}.contains)) {
      throw const NewerVersionException();
    }
    if (json case {
      'kind': final String kind,
      'id': final String id,
      'patch': final Map<String, Object?> patch,
    }) {
      return Change(kind, id, patch);
    }
    throw _damaged('a part of it is missing');
  }
}

/// Nothing was added because a newer version of the app made a change. It isn't damaged, so it can be
/// received once this device has that version too.
class NewerVersionException extends FormatException {
  const NewerVersionException()
    : super('A change was made by a newer version of Pursefolk, so update the app before syncing.');
}

/// Nothing was added because a change is from too far in the future. It would win over everything
/// that other devices change until then, and no stamp can be corrected later.
class ClockException extends FormatException {
  const ClockException(this.device)
    : super(
        'Nothing was added because a change from another device is from the future, so check the '
        'date and time on all your devices and sync again.',
      );

  /// The device with the first such change. Its clock is ahead, or the one here is behind.
  final String device;
}

/// A device, and the id of the latest batch that it made. Null if it hasn't made any.
typedef DeviceMark = ({String device, String? latest});

class Item {
  const Item(this.kind, this.id, this.fields);
  final String kind;
  final String id;
  final Map<String, Object?> fields;
}

class UndoResult {
  const UndoResult(this.batch, this.skipped);

  /// Null when there was nothing left to undo.
  final Batch? batch;

  /// Fields left alone because something changed them later: (kind, id, field).
  final List<(String, String, String)> skipped;
}

/// An append-only log of changes, and the current state that follows from it. Knows nothing
/// about money.
///
/// Two devices that hold the same batches hold the same state, whatever order the batches
/// arrived in: for each field of each item, the change with the latest stamp wins.
class ChangeStore {
  ChangeStore._(this._db, this._now) : _ids = IdMaker(now: _now);

  /// Opens the store in [db], creating tables if needed. [device] is remembered on first use.
  factory ChangeStore.open(Database db, {String? device, int Function()? now}) {
    final clock = now ?? () => DateTime.now().millisecondsSinceEpoch;
    db.execute('PRAGMA busy_timeout = 5000');
    // Everything that could write to the file comes after this check.
    _refuseOtherFiles(db);
    _useWal(db);
    // FULL, because a power cut must not take back a batch that other devices already have.
    db.execute('''
      PRAGMA synchronous = FULL;
      PRAGMA foreign_keys = ON;
    ''');
    if (db.userVersion == 0) {
      final name = device ?? IdMaker(now: clock).next();
      if (!isDevice(name)) {
        throw ArgumentError(
          'A device name must be 1 to 64 plain English letters, digits, spaces or symbols.',
        );
      }
      _transaction(db, (sql) {
        // Another process may have created the tables in the meantime.
        if (db.userVersion != 0) return;
        db.execute(_schema);
        sql.run('INSERT INTO self (device) VALUES (?)', [name]);
      });
    }
    if (db.userVersion == 1) {
      _transaction(db, (_) {
        if (db.userVersion != 1) return;
        db.execute('ALTER TABLE batches ADD COLUMN agent TEXT; PRAGMA user_version = 2');
      });
    }
    return ChangeStore._(db, clock);
  }

  final Database _db;

  /// What [all] has read, by kind and id, so that after a change only the items it is about are read
  /// again. Everybody gets the same ones, so nothing in them can be changed.
  final _items = <String, SplayTreeMap<String, Item>>{};

  /// SQLite counts here what other connections to the file have saved. [_items] is as of this one.
  late int _seen = _countOthers();
  int _countOthers() => _db.select('PRAGMA data_version').single.values.single! as int;

  final int Function() _now;
  final IdMaker _ids;

  /// A clock can be wrong by a time zone. One that is further ahead than this is really wrong.
  static const furthestAhead = Duration(days: 1);

  static const _applicationId = 0x46696e4c; // "FinL"
  /// 2 since batches can have an agent.
  static const _version = 2;

  // `undoes` is not a foreign key, because an undo can arrive before the batch it reverses.
  static const _schema =
      '''
    CREATE TABLE self (device TEXT NOT NULL) STRICT;
    CREATE TABLE batches (
      n INTEGER PRIMARY KEY,
      id TEXT NOT NULL UNIQUE,
      stamp TEXT NOT NULL UNIQUE,
      device TEXT NOT NULL,
      seq INTEGER NOT NULL,
      actor TEXT NOT NULL,
      label TEXT NOT NULL,
      undoes TEXT,
      agent TEXT,
      UNIQUE (device, seq)
    ) STRICT;
    -- One row for each field, numbered in the order given. A null value clears the field.
    CREATE TABLE changes (
      batch INTEGER NOT NULL REFERENCES batches (n),
      position INTEGER NOT NULL,
      kind TEXT NOT NULL,
      item TEXT NOT NULL,
      field TEXT NOT NULL,
      value TEXT,
      PRIMARY KEY (batch, position)
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX changes_by_item ON changes (kind, item);
    -- Follows from the two tables above. Cleared fields stay, so that an older change arriving
    -- late can't bring them back.
    CREATE TABLE state (
      kind TEXT NOT NULL,
      item TEXT NOT NULL,
      field TEXT NOT NULL,
      value TEXT,
      batch INTEGER NOT NULL REFERENCES batches (n),
      PRIMARY KEY (kind, item, field)
    ) STRICT, WITHOUT ROWID;
    PRAGMA application_id = $_applicationId;
    PRAGMA user_version = $_version;
  ''';

  static void _refuseOtherFiles(Database db) {
    const notOurs = FormatException('This file is not a Pursefolk ledger, so choose another.');
    final int application, version, tables;
    try {
      // One statement, because another process may be creating the tables right now.
      final [found] = db.select('''
        SELECT application_id, user_version, (SELECT count(*) FROM sqlite_schema)
        FROM pragma_application_id, pragma_user_version''').rows;
      [application as int, version as int, tables as int] = found;
    } on SqliteException catch (e) {
      if (e.resultCode == SqlError.SQLITE_NOTADB) {
        throw const FormatException(
          'This file is not a Pursefolk ledger, or the app has locked it, so choose another.',
        );
      }
      rethrow;
    }
    final isEmpty = application == 0 && version == 0 && tables == 0;
    if (application != _applicationId && !isEmpty) throw notOurs;
    if (version > _version) {
      throw const FormatException(
        'This file was made by a newer version of Pursefolk, so update the app to open it.',
      );
    }
  }

  /// SQLite waits its turn for everything except this switch, which fails at once while another
  /// process is using the file. So wait by taking the whole file for a moment, then try again.
  static void _useWal(Database db) {
    for (var tries = 1; ; tries++) {
      try {
        return db.execute('PRAGMA journal_mode = WAL');
      } on SqliteException catch (e) {
        if (e.resultCode != SqlError.SQLITE_BUSY || tries == 100) rethrow;
      }
      db.execute('BEGIN EXCLUSIVE; COMMIT');
    }
  }

  /// The name in the batches made here. It is read each time, because another process that uses the
  /// same file can give it a new one.
  String get device => _db.select('SELECT device FROM self').single['device'] as String;

  /// How far this device got. Before any new batch leaves it, keep this where no backup reaches. See
  /// [goesOnFrom].
  DeviceMark get mark {
    final name = device;
    final latest = _db.select('SELECT id FROM batches WHERE device = ? ORDER BY seq DESC LIMIT 1', [
      name,
    ]).firstOrNull;
    return (device: name, latest: latest?['id'] as String?);
  }

  bool has(String batchId) =>
      _db.select('SELECT 1 FROM batches WHERE id = ?', [batchId]).isNotEmpty;

  /// The time of the latest batch of all, going by the clock of the device that made it. Null if
  /// there is none.
  DateTime? get latestTime {
    final [stamp as String?] = _db.select('SELECT max(stamp) FROM batches').single.values;
    return stamp == null ? null : DateTime.fromMillisecondsSinceEpoch(timeOf(stamp));
  }

  /// Whether this is the device that [mark] was kept for, with everything that it had made by then.
  /// If it isn't, the file was put back from a backup or copied: call [startAsNewDevice].
  bool goesOnFrom(DeviceMark mark) =>
      mark.device == device && (mark.latest == null || has(mark.latest!));

  /// Makes the next batches under a new name. The batches that are here keep theirs.
  ///
  /// Without this, a file that was put back from a backup would number new batches like some that
  /// were sent already, and other devices would refuse them. Call it before anything is saved.
  void startAsNewDevice([String? name]) {
    if (name != null && !isDevice(name)) throw ArgumentError.value(name, 'name');
    _db.execute('UPDATE self SET device = ?', [name ?? _ids.next()]);
  }

  /// The id of the first batch of all. Null if there is none.
  String? get firstId =>
      _db.select('SELECT id FROM batches ORDER BY stamp LIMIT 1').firstOrNull?['id'] as String?;

  /// Saves everything that [body] does, or nothing if it throws. No other process can change the
  /// store in the meantime.
  T together<T>(T Function() body) => _saving((_) => body());

  /// Does [body], and what a person would have changed in it was changed by the agent they call [name].
  /// What the app works out from that is still the app's.
  T byAgent<T>(String name, T Function() body) {
    if (!isAgentName(name)) throw ArgumentError.value(name, 'name');
    final before = _agent;
    _agent = name;
    try {
      return body();
    } finally {
      _agent = before;
    }
  }

  String? _agent;

  /// Applies [changes] as one batch, all or nothing. Fields that already have the given value are
  /// dropped, and if nothing is left no batch is saved and null is returned. What is in [along] is
  /// about other items, and is only saved if something else is.
  Batch? commit(
    String label,
    Iterable<Change> changes, {
    Actor actor = Actor.person,
    List<Change> along = const [],
  }) {
    if (actor == Actor.agent) throw ArgumentError('Use byAgent, which says which one it is.');
    final patches = <(String, String), Map<String, Object?>>{};
    for (final change in changes.followedBy(along)) {
      if (_problemWithChange(change) case final problem?) {
        throw ArgumentError('Nothing was saved because $problem.');
      }
      (patches[(change.kind, change.id)] ??= {}).addAll(change.patch);
    }
    return _saving((sql) {
      final kept = <Change>[];
      for (final MapEntry(key: (kind, id), value: patch) in patches.entries) {
        final current = _fields(sql, kind, id);
        patch.removeWhere((field, value) => sameJson(current[field], value));
        if (patch.isNotEmpty) kept.add(Change(kind, id, patch));
      }
      final extra = {for (final Change(:kind, :id) in along) (kind, id)};
      if (kept.every((change) => extra.contains((change.kind, change.id)))) return null;
      return _append(sql, label.replaceFirst(_leadingMarks, ''), kept, actor);
    });
  }

  /// Reverses [batchId] with a new batch. Undoing an undo redoes it.
  ///
  /// A change that was itself undone no longer counts as a later change, so undoing batches from
  /// the newest back works all the way.
  ///
  /// An item the batch created or brought back is removed whole, or left whole if anything has
  /// changed it since. It is never left with only some of its fields.
  UndoResult undo(String batchId) => _saving((sql) {
    final target = _batches(sql, 'WHERE id = ?', [batchId]).firstOrNull;
    if (target == null) throw ArgumentError('The change to undo was not found.');
    final changes = <Change>[];
    final skipped = <(String, String, String)>[];
    for (final Change(:kind, :id, patch: changed) in target.changes) {
      final past = sql.select(
        'SELECT field, value, batches.id, undoes FROM changes JOIN batches ON n = batch '
        'WHERE kind = ? AND item = ? ORDER BY stamp DESC',
        [kind, id],
      );
      final fields = <String, List<_Version>>{}, later = <String, List<_Version>>{};
      var isLater = true;
      for (final [field as String, value, batch, undoes] in past) {
        final version = (batch: batch, undoes: undoes, value: value);
        (fields[field] ??= []).add(version);
        if (batch == batchId) isLater = false;
        if (isLater) (later[field] ??= []).add(version);
      }
      final since = {for (final versions in later.values) _since(batchId, versions).$1};
      // The oldest change to an item created it, but for those that deleted it or brought it back,
      // which can arrive before its creation does.
      final creator = past.where((row) => row.first != 'deleted').lastOrNull?[2];
      final created = creator == batchId && changed['deleted'] != true;
      final broughtBack = changed.containsKey('deleted') && changed['deleted'] == null;
      // It was removed whole, along with any change that a device made before it heard of that.
      if (created && past.first[3] == batchId) continue;
      if ((created || broughtBack) && since.contains(_Since.changed)) {
        skipped.addAll([for (final field in changed.keys) (kind, id, field)]);
        continue;
      }
      if (created) {
        if (!since.contains(_Since.undone)) changes.add(Change(kind, id, const {'deleted': true}));
        continue;
      }
      final patch = <String, Object?>{};
      for (final field in changed.keys) {
        final versions = fields[field]!;
        final (since, i) = _since(batchId, versions);
        if (since == _Since.changed) {
          skipped.add((kind, id, field));
        } else if (since == _Since.nothing) {
          patch[field] = i + 1 < versions.length ? _decode(versions[i + 1].value) : null;
        }
      }
      if (patch.isNotEmpty) changes.add(Change(kind, id, patch));
    }
    if (changes.isEmpty) return UndoResult(null, skipped);
    final label = _undoLabel(target);
    return UndoResult(_append(sql, label, changes, Actor.person, undoes: batchId), skipped);
  });

  /// What has happened to one field since [batchId] set it, and the place of that batch in
  /// [versions], which are newest first.
  static (_Since, int) _since(String batchId, List<_Version> versions) {
    var i = 0;
    while (i < versions.length) {
      if (versions[i].batch == batchId) return (_Since.nothing, i);
      if (versions[i].undoes == batchId) return (_Since.undone, i);
      // An undo and the change it reversed cancel out, so look past both. Any other change
      // stands in the way.
      final undone = versions.indexWhere((v) => v.batch == versions[i].undoes, i + 1);
      final own = versions.indexWhere((v) => v.batch == batchId, i);
      // The second is when a device that hadn't heard of the batch took back an older change.
      if (undone < 0 || i < own && own < undone) return (_Since.changed, i);
      if (versions[undone].undoes == batchId) {
        // A device that hadn't heard of another undo can bring the batch back after it.
        final value = own < 0 ? null : _decode(versions[own].value);
        if (sameJson(_decode(versions[i].value), value)) return (_Since.nothing, own);
      }
      i = undone + 1;
    }
    return (_Since.nothing, i);
  }

  /// Null if there is no such item, or if it was deleted and [evenDeleted] is false.
  Item? get(String kind, String id, {bool evenDeleted = false}) {
    final fields = _using(_db, (sql) => _fields(sql, kind, id));
    if (fields.isEmpty || fields['deleted'] == true && !evenDeleted) return null;
    return Item(kind, id, fields);
  }

  /// Items of [kind] by id, leaving out deleted ones unless [evenDeleted]. Their fields can't be
  /// changed.
  List<Item> all(String kind, {bool evenDeleted = false}) {
    // Before anything is read. If more is saved meanwhile, the next time notices it.
    final others = _countOthers();
    if (others != _seen) _items.clear();
    _seen = others;
    final items = _items[kind] ??= SplayTreeMap.of({
      for (final item in _read(kind)) item.id: item,
    }, _asInSql);
    return [
      for (final item in items.values)
        if (evenDeleted || item.fields['deleted'] != true) item,
    ];
  }

  /// Whether [all] of [kind] would give nothing, without reading them.
  bool hasNone(String kind) {
    final found = _db.select(
      'SELECT 1 FROM state WHERE kind = ?1 AND value IS NOT NULL AND NOT EXISTS ('
      'SELECT 1 FROM state AS other WHERE other.kind = ?1 AND other.item = state.item '
      "AND other.field = 'deleted' AND other.value = 'true') LIMIT 1",
      [kind],
    );
    return found.isEmpty;
  }

  List<Item> _read(String kind) {
    final items = <(String, Map<String, Object?>)>[];
    final stored = _db.select(
      'SELECT item, field, value FROM state '
      'WHERE kind = ? AND value IS NOT NULL ORDER BY item, field',
      [kind],
    );
    for (final [id as String, field as String, value] in stored.rows) {
      if (items.isEmpty || items.last.$1 != id) items.add((id, {}));
      items.last.$2[field] = _decode(value);
    }
    return [for (final (id, fields) in items) _fixed(kind, id, fields)];
  }

  static Item _fixed(String kind, String id, Map<String, Object?> fields) =>
      Item(kind, id, _fix(fields)! as Map<String, Object?>);

  static Object? _fix(Object? value) => switch (value) {
    Map<String, Object?>() => UnmodifiableMapView(value..updateAll((_, value) => _fix(value))),
    List<Object?>() => List<Object?>.unmodifiable(value.map(_fix)),
    _ => value,
  };

  /// SQLite compares text by its UTF-8, which is by character. Dart compares halves of characters,
  /// and puts an emoji before some letters that come after it here.
  static int _asInSql(String a, String b) {
    final length = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      final x = a.codeUnitAt(i), y = b.codeUnitAt(i);
      if (x == y) continue;
      final isHalf = x & 0xF800 == 0xD800;
      if (isHalf == (y & 0xF800 == 0xD800)) return x - y;
      return isHalf ? 1 : -1;
    }
    return a.length - b.length;
  }

  /// How many batches there are. None ever goes away.
  int get length => _db.select('SELECT count(*) FROM batches').single.values.single! as int;

  /// The same for each device that made some.
  Map<String, int> get lengths => {
    for (final [device as String, count as int]
        in _db.select('SELECT device, count(*) FROM batches GROUP BY device').rows)
      device: count,
  };

  /// Newest first. An import can have very many changes, so ask for them only if they are needed:
  /// without [withChanges], [Batch.changes] is empty.
  List<Batch> log({int? limit, bool withChanges = true}) => _using(
    _db,
    (sql) => _batches(sql, 'ORDER BY stamp DESC LIMIT ?', [limit ?? -1], withChanges: withChanges),
  );

  /// Batches that changed one item, oldest first. [withChanges] is as in [log].
  List<Batch> history(String kind, String id, {bool withChanges = true}) => _using(
    _db,
    (sql) => _batches(
      sql,
      'WHERE n IN (SELECT batch FROM changes WHERE kind = ? AND item = ?) ORDER BY stamp',
      [kind, id],
      withChanges: withChanges,
    ),
  );

  /// The items of a [kind] that an agent changed and no person has since. What was taken back doesn't
  /// count, and neither does what the app worked out.
  Set<String> leftByAgents(String kind) {
    final rows = _db
        .select(
          '''
      SELECT DISTINCT changes.item, batches.id, actor, undoes, stamp
      FROM changes JOIN batches ON n = batch
      WHERE kind = ? AND item IN (
        SELECT item FROM batches JOIN changes ON batch = n WHERE actor = ? AND kind = ?
      )
      ORDER BY stamp DESC''',
          [kind, Actor.agent.name, kind],
        )
        .rows;
    final undone = <String, Set<String>>{}, last = <String, String>{};
    for (final [item as String, id as String, actor as String, undoes as String?, _] in rows) {
      if (last.containsKey(item) || actor == Actor.app.name) continue;
      final taken = undone[item] ??= {};
      if (taken.contains(id)) continue;
      undoes == null ? last[item] = actor : taken.add(undoes);
    }
    return {
      for (final MapEntry(key: item, value: actor) in last.entries)
        if (actor == Actor.agent.name) item,
    };
  }

  /// Batches this store holds that the holder of [known] doesn't, in stamp order.
  List<Batch> since(Map<String, int> known) => _using(
    _db,
    (sql) => _batches(
      sql,
      'WHERE seq > coalesce((SELECT value FROM json_each(?) WHERE key = device), 0) ORDER BY stamp',
      [jsonEncode(known)],
    ),
  );

  /// For each device, the highest [Batch.seq] below which nothing is missing. Give this to
  /// another store's [since]. A batch received ahead of a gap is kept and applied, but isn't
  /// counted here until the gap is filled.
  Map<String, int> get known {
    // Counting from 1, a batch's place equals its number until the first gap.
    final rows = _db.select('''
      SELECT device, max(seq) FROM (
        SELECT device, seq, row_number() OVER (PARTITION BY device ORDER BY seq) AS place
        FROM batches
      ) WHERE seq = place GROUP BY device''').rows;
    return {for (final [device as String, seq as int] in rows) device: seq};
  }

  /// Adds batches made elsewhere and returns how many were new. If it throws, nothing was added.
  ///
  /// Throws a [ClockException] if one is too far in the future.
  int receive(Iterable<Batch> batches) {
    final incoming = batches.toList();
    for (final batch in incoming) {
      if (_problemWith(batch) case final problem?) throw _damaged(problem);
    }
    return _saving((sql) {
      final added = <Batch>[];
      for (final batch in incoming) {
        final stored = _batches(sql, 'WHERE id = ? OR stamp = ? OR (device = ? AND seq = ?)', [
          batch.id,
          batch.stamp,
          batch.device,
          batch.seq,
        ]);
        if (stored.isEmpty) {
          _insert(sql, batch);
          added.add(batch);
        } else if (stored.any((b) => !sameJson(b.toJson(), batch.toJson()))) {
          throw const FormatException(
            'Nothing was added because a received change clashes with a saved one, which can '
            'happen after restoring a backup or copying the ledger file to another device.',
          );
        }
      }
      final latest = _now() + furthestAhead.inMilliseconds;
      final early = [
        for (final batch in added)
          if (timeOf(batch.stamp) > latest) batch,
      ]..sort((a, b) => a.stamp.compareTo(b.stamp));
      if (early.isNotEmpty) throw ClockException(early.first.device);
      return added.length;
    });
  }

  /// Recomputes the current state from the log alone. State must be identical afterwards.
  void rebuild() => _saving((_) {
    _items.clear();
    _db.execute('''
      DELETE FROM state;
      INSERT INTO state (kind, item, field, value, batch)
      SELECT kind, item, field, value, batch FROM (
        SELECT changes.*, row_number() OVER (
          PARTITION BY kind, item, field ORDER BY stamp DESC
        ) AS age FROM changes JOIN batches ON n = batch
      ) WHERE age = 1;
    ''');
  });

  Batch _append(
    _Statements sql,
    String label,
    List<Change> changes,
    Actor actor, {
    String? undoes,
  }) {
    final device = this.device;
    final [latest as String?] = sql.select('SELECT max(stamp) FROM batches').single;
    final [last as int?] = sql.select('SELECT max(seq) FROM batches WHERE device = ?', [
      device,
    ]).single;
    final id = _ids.next(), agent = actor == Actor.person ? _agent : null;
    _insert(
      sql,
      Batch(
        id: id,
        stamp: nextStamp(device, latest: latest, now: _now()),
        device: device,
        seq: (last ?? 0) + 1,
        actor: agent == null ? actor : Actor.agent,
        agent: agent,
        label: label,
        undoes: undoes,
        changes: changes,
      ),
    );
    // Read back, so the result is exactly what was stored: it shares nothing with the values
    // passed in, and a character cut in half in the label has been replaced.
    return _batches(sql, 'WHERE id = ?', [id]).single;
  }

  void _insert(_Statements sql, Batch batch) {
    sql.run(
      'INSERT INTO batches (id, stamp, device, seq, actor, label, undoes, agent) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        batch.id,
        batch.stamp,
        batch.device,
        batch.seq,
        batch.actor.name,
        batch.label,
        batch.undoes,
        batch.agent,
      ],
    );
    final n = _db.lastInsertRowId;
    var position = 0;
    for (final Change(:kind, :id, :patch) in batch.changes) {
      for (final MapEntry(key: field, :value) in patch.entries) {
        final json = value == null ? null : jsonEncode(value);
        sql.run(
          'INSERT INTO changes (batch, position, kind, item, field, value) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [n, position++, kind, id, field, json],
        );
        sql.run(
          'INSERT INTO state (kind, item, field, value, batch) VALUES (?, ?, ?, ?, ?) '
          'ON CONFLICT DO UPDATE SET value = excluded.value, batch = excluded.batch '
          'WHERE (SELECT stamp FROM batches WHERE n = excluded.batch)'
          ' > (SELECT stamp FROM batches WHERE n = state.batch)',
          [kind, id, field, json, n],
        );
      }
      if (_items[kind] case final items?) {
        final fields = _fields(sql, kind, id);
        if (fields.isEmpty) {
          items.remove(id);
        } else {
          items[id] = _fixed(kind, id, fields);
        }
      }
    }
  }

  static Map<String, Object?> _fields(_Statements sql, String kind, String id) {
    final stored = sql.select(
      'SELECT field, value FROM state '
      'WHERE kind = ? AND item = ? AND value IS NOT NULL ORDER BY field',
      [kind, id],
    );
    return {for (final [field as String, value] in stored) field: _decode(value)};
  }

  static List<Batch> _batches(
    _Statements sql,
    String which,
    List<Object?> parameters, {
    bool withChanges = true,
  }) => [
    for (final [n, id, stamp, device, seq, actor, label, undoes, agent] in sql.select(
      'SELECT n, id, stamp, device, seq, actor, label, undoes, agent FROM batches $which',
      parameters,
    ))
      Batch(
        id: id as String,
        stamp: stamp as String,
        device: device as String,
        seq: seq as int,
        actor: Actor.values.byName(actor as String),
        label: label as String,
        undoes: undoes as String?,
        agent: agent as String?,
        changes: withChanges ? _changes(sql, n as int) : const [],
      ),
  ];

  static List<Change> _changes(_Statements sql, int batch) {
    final changes = <Change>[];
    final stored = sql.select(
      'SELECT kind, item, field, value FROM changes WHERE batch = ? ORDER BY position',
      [batch],
    );
    for (final [kind as String, id as String, field as String, value] in stored) {
      if (changes.isEmpty || changes.last.kind != kind || changes.last.id != id) {
        changes.add(Change(kind, id, {}));
      }
      changes.last.patch[field] = _decode(value);
    }
    return changes;
  }

  static Object? _decode(Object? json) => json == null ? null : jsonDecode(json as String);

  static String _undoLabel(Batch target) {
    const undo = 'Undo: ', redo = 'Redo: ';
    final label = target.label;
    if (target.undoes != null) {
      if (label.startsWith(undo)) return redo + label.substring(undo.length);
      if (label.startsWith(redo)) return undo + label.substring(redo.length);
    }
    return undo + label;
  }

  static T _using<T>(Database db, T Function(_Statements sql) body) {
    final sql = _Statements(db);
    try {
      return body(sql);
    } finally {
      sql.close();
    }
  }

  /// Every change goes through this one.
  T _saving<T>(T Function(_Statements sql) body) {
    try {
      return _transaction(_db, body);
    } catch (_) {
      // They can have been read or changed after something that was taken back now.
      _items.clear();
      rethrow;
    }
  }

  static T _transaction<T>(Database db, T Function(_Statements sql) body) => _using(db, (sql) {
    if (!db.autocommit) return body(sql);
    // Taking the write lock first keeps what is read here true until it is written.
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = body(sql);
      db.execute('COMMIT');
      return result;
    } catch (_) {
      // SQLite ends the transaction itself after some errors, such as a full disk.
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
  });
}

typedef _Version = ({Object? batch, Object? undoes, Object? value});

enum _Since { nothing, undone, changed }

/// Prepared statements that last for one operation. SQLite can't finish closing a file while
/// any are open, so none are kept for longer.
class _Statements {
  _Statements(this._db);
  final Database _db;
  final _prepared = <String, PreparedStatement>{};

  PreparedStatement _prepare(String sql) => _prepared[sql] ??= _db.prepare(sql);

  List<List<Object?>> select(String sql, [List<Object?> parameters = const []]) =>
      _prepare(sql).select(parameters).rows;

  void run(String sql, List<Object?> parameters) => _prepare(sql).execute(parameters);

  void close() {
    for (final statement in _prepared.values) {
      statement.close();
    }
  }
}

/// Text that wouldn't come back from SQLite as it went in. One case is half of a character that
/// takes two code units, as when a text was cut in the middle of an emoji. The other is a byte
/// order mark at the start, which is dropped on reading.
final _changesInStorage = RegExp(r'\p{Cs}|^\uFEFF', unicode: true);
final _leadingMarks = RegExp(r'^\uFEFF+');

bool _isName(String text) => text.isNotEmpty && !_changesInStorage.hasMatch(text);

String? _problemWithChange(Change change) {
  if (!_isName(change.kind) || !_isName(change.id)) return 'an item has no valid name';
  for (final MapEntry(key: field, :value) in change.patch.entries) {
    if (!_isName(field)) return 'a field has no valid name';
    if (!isJson(value)) return 'the value of "$field" is of a type that can\'t be saved';
    if (field == 'deleted' && value != true && value != null) {
      return '"deleted" can only be true or empty';
    }
  }
  return null;
}

String? _problemWith(Batch batch) {
  if (!_isName(batch.id)) return 'it has no valid id';
  if (!isDevice(batch.device)) return 'its device name is not valid';
  if (!isStampOf(batch.device, batch.stamp)) return 'its time stamp is not valid';
  if (batch.seq < 1) return 'its number is not valid';
  if (_changesInStorage.hasMatch(batch.label)) return 'its label is not valid';
  if (batch.undoes case final undoes? when !_isName(undoes)) return 'what it undoes is not valid';
  final isNamed = switch (batch.agent) {
    null => batch.actor != Actor.agent,
    final agent => batch.actor == Actor.agent && isAgentName(agent),
  };
  if (!isNamed) return 'who made it is not valid';
  if (batch.changes.isEmpty) return 'it changes nothing';
  final items = <(String, String)>{};
  for (final change in batch.changes) {
    if (!items.add((change.kind, change.id))) return 'it lists an item twice';
    if (change.patch.isEmpty) return 'it lists an item with no changes';
    if (_problemWithChange(change) case final problem?) return problem;
  }
  return null;
}

FormatException _damaged(String problem) => FormatException(
  'Nothing was added because a change from another device is damaged ($problem), so sync again.',
);
