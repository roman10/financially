import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'accounts.dart';
import 'agent_record.dart';
import 'bank/app_accounts.dart';
import 'bank/decisions.dart';
import 'bank/derivation.dart';
import 'bank/held.dart';
import 'bank/loan_interest.dart';
import 'bank/loan_lent.dart';
import 'bank/made_entries.dart';
import 'bank/names.dart';
import 'bank/readings.dart';
import 'bank/results.dart';
import 'bank/transfers.dart';
import 'bank/unnumbered.dart' as unnumbered;
import 'bank/unnumbered.dart' show PlacedFiles;
import 'bank/workings.dart';
import 'beancount/loader.dart';
import 'beancount/parser.dart';
import 'beancount/printer.dart';
import 'book.dart';
import 'change_store.dart';
import 'changes/json.dart';
import 'day.dart';
import 'decimal.dart';
import 'ids.dart';
import 'local_store.dart';
import 'model.dart';
import 'investments/events/company_event.dart';
import 'investments/events/event.dart';
import 'investments/events/said.dart';
import 'review/questions.dart';
import 'statement.dart';

/// Where an entry came from: a place in a file that was imported.
class Evidence {
  const Evidence(this.id, {required this.fileId, required this.fileName, required this.place});
  final String id;
  final String fileId;
  final String fileName;

  /// `{line, endLine}` in a text file, or `{page, box}` in a document or picture.
  final Map<String, Object?> place;
}

class ImportResult {
  const ImportResult({
    required this.batch,
    required this.added,
    required this.changed,
    required this.alreadyThere,
    required this.problems,
  });

  /// Null when the file held nothing new.
  final Batch? batch;
  final int added, changed, alreadyThere;
  final List<Problem> problems;
}

/// The file is locked with another key, or not at all, or it isn't a ledger. It looks the same.
class WrongKeyException extends FormatException {
  const WrongKeyException() : super('This key doesn’t open the ledger, so check it.');
}

/// What is wrong with the disk or the ledger's file and what to do about it, if that is what
/// [error] is about. Null if it isn't.
String? diskTrouble(Object error) => switch (error) {
  SqliteException() when _because(error) != null => 'The ledger can’t be read ${_because(error)}.',
  _ => null,
};

String _whyNot(SqliteException e) => _because(e) ?? 'because of its file: ${e.message}';

/// SQLite itself only says it for programmers.
String? _because(SqliteException e) => switch (e.resultCode) {
  SqlError.SQLITE_FULL => 'because the disk is full, so make some room and try again',
  // A full disk looks like this too, before anything is opened.
  SqlError.SQLITE_CANTOPEN || SqlError.SQLITE_READONLY || SqlError.SQLITE_PERM =>
    'because nothing can be written where it is, so check that the disk isn’t full and that you '
        'may change that folder',
  SqlError.SQLITE_BUSY ||
  SqlError.SQLITE_LOCKED => 'because something else is using it, so try again in a moment',
  SqlError.SQLITE_CORRUPT => 'because its file is damaged, so put back a copy from a backup',
  SqlError.SQLITE_IOERR => 'because the disk doesn’t answer, so check it and try again',
  _ => null,
};

/// A ledger in one SQLite file: entries, settings, the files they came from, and every change.
class Ledger {
  Ledger._(this._db, this.changes, this._path, this._derivation) {
    _others = _countOthers();
  }

  /// Opens the ledger at [path], or starts one there. With a [key], everything on disk is encrypted
  /// with it, and nothing but that key opens it again.
  ///
  /// Throws a [WrongKeyException] if the file can't be read with the key.
  ///
  /// [derivation] is for tests only, to act as another version of the app.
  factory Ledger.open(String path, {String? key, Derivation derivation = thisDerivation}) {
    // SQLite would take an empty key for none.
    if (key == '') throw const WrongKeyException();
    try {
      // SQLite would take an empty name or `:memory:` for a ledger that isn't kept.
      // It is no address either, but [copyTo] needs one.
      final db = sqlite3.open(p.absolute(path), uri: true);
      if (key != null) _unlock(db, key);
      return Ledger._on(db, path, derivation);
    } on SqliteException catch (e) {
      throw FileSystemException('The ledger can’t be opened ${_whyNot(e)}', path);
    }
  }

  /// [derivation] is as in [Ledger.open].
  factory Ledger.inMemory({Derivation derivation = thisDerivation}) =>
      Ledger._on(sqlite3.openInMemory(), null, derivation);

  /// Has to come before anything that reads the file.
  static void _unlock(Database db, String key) {
    try {
      // The cipher is named so that another default in a later version doesn't lock anybody out.
      // SQLite never encrypts the files that it puts aside while it sorts.
      db.execute('''
        PRAGMA cipher = 'chacha20';
        PRAGMA key = '${key.replaceAll("'", "''")}';
        PRAGMA temp_store = MEMORY;
      ''');
      // An SQLite that can't encrypt passes over all this, and would save everything readable.
      if (db.select('PRAGMA cipher').isEmpty) {
        db.close();
        throw UnsupportedError('Nothing was opened because this app was built without encryption.');
      }
      db.select('SELECT count(*) FROM sqlite_schema');
    } on SqliteException catch (e) {
      db.close();
      if (e.resultCode == SqlError.SQLITE_NOTADB) throw const WrongKeyException();
      rethrow;
    }
  }

  factory Ledger._on(Database db, String? path, Derivation derivation) {
    try {
      final changes = ChangeStore.open(db);
      db.execute(
        'CREATE TABLE IF NOT EXISTS blob (sha256 TEXT PRIMARY KEY, bytes BLOB NOT NULL) STRICT',
      );
      return Ledger._(db, changes, path, derivation);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  final Database _db;
  final String? _path;
  final Derivation _derivation;

  /// The log of changes. Use it to read history. Write through [Ledger] so what it has worked
  /// out stays current.
  final ChangeStore changes;

  /// What only this device needs. It isn't in the log, so it is never synced, exported or undone.
  late final local = LocalStore(_db, _path);

  /// What the agents of this device asked for and got. Like [local], it stays on this device.
  late final agentRecord = AgentRecord(_db, _path);
  final _ids = IdMaker(), _sayings = IdMaker();

  /// Which ledger this is, the same on all devices that share it. Null while it is empty.
  ///
  /// Compare it before two devices share a ledger for the first time. If both have one and they
  /// differ, joining them would mix two ledgers, and nothing takes them apart again. Until a device
  /// has received everything, it can have another one.
  String? get id => changes.firstId;

  void close() => _db.close();

  /// Writes all of the ledger as it is now to a new file at [path], with its bank files, which only [key]
  /// opens. Nothing readable gets to the disk, and the ledger can be in use meanwhile.
  ///
  /// The copy has the name of this device. Before anything is saved in it, it has to go on as a new
  /// one, see [ChangeStore.startAsNewDevice].
  void copyTo(String path, {required String key}) {
    final to = Uri.file(
      p.absolute(path),
      windows: false,
    ).replace(queryParameters: {'cipher': 'chacha20', 'key': key});
    try {
      _db.execute('VACUUM INTO ?', ['$to']);
      // SQLite doesn't wait until this file is really on the disk.
      File(path).openSync(mode: FileMode.append)
        ..flushSync()
        ..closeSync();
    } on SqliteException catch (e) {
      throw FileSystemException('The ledger can’t be copied ${_whyNot(e)}', path);
    }
  }

  // What has been worked out from the current state, until the next change.
  Accounts? _names;
  List<Entry>? _entries;

  /// The row that is saved as standing for each entry of a person that isn't shown.
  Map<String, String>? _standIns;
  Book? _book;
  Workings? _workings;
  Review? _review;
  Map<String, List<Evidence>>? _evidence;
  String? _lastSaid;

  /// What [_settle] found to be in line with everything saved, so that it isn't worked out twice.
  Workings? _settled;

  /// SQLite counts here what other connections to the file have saved.
  late int _others;
  int _countOthers() => _db.select('PRAGMA data_version').single.values.single! as int;

  /// Whether something else that uses the same file has changed it, such as a second window or
  /// `fin`. What was worked out before is dropped then. A change looks for itself.
  bool refresh() {
    final others = _countOthers();
    if (others == _others) return false;
    _others = others;
    _drop();
    return true;
  }

  /// Another process can use the same ledger, so it waits until what [change] read has led to what
  /// it saves.
  /// The permanent ids of the accounts with these [names], to keep for [accountsWithIds].
  Set<String> idsOfAccounts(Set<String> names) {
    final accounts = Accounts(changes);
    return {for (final name in names) accounts.knownIdFor(name) ?? name};
  }

  /// What these accounts are called now. One that isn't there any more is left out, and never another one
  /// that got its name.
  Set<String> accountsWithIds(Set<String> ids) {
    final accounts = Accounts(changes);
    return {for (final id in ids) ?accounts.currentNameOf(id)};
  }

  /// Saves all that [change] does here, also if that is several things, or nothing if it throws.
  T together<T>(T Function() change) => _changing(change);

  T _changing<T>(T Function() change) {
    Workings? settled;
    try {
      final result = changes.together(() {
        refresh();
        return change();
      });
      settled = _settled;
      return result;
    } on SqliteException catch (e) {
      throw FileSystemException('Nothing was saved ${_whyNot(e)}', _path);
    } finally {
      _drop();
      _workings = settled;
    }
  }

  void _drop() {
    _names = null;
    _entries = null;
    _standIns = null;
    _book = null;
    _workings = null;
    _settled = null;
    _review = null;
    _evidence = null;
    _lastSaid = null;
  }

  // ---- Reading

  Accounts get _accounts => _names ??= Accounts(changes);

  /// Every entry that counts, in the order applied. What a person entered is left out while a
  /// bank's row stands for it: see [typedMatches].
  List<Entry> get entries => _entries ??= _readCounting();

  List<Entry> _readCounting() {
    final items = changes.all('entry'), hidden = _standIns = _standInsIn(items);
    return _readEntries([
      for (final item in items)
        if (!hidden.containsKey(item.id)) item,
    ], _accounts);
  }

  Map<String, String> get _savedMatches => _standIns ??= _standInsIn(changes.all('entry'));
  static Map<String, String> _standInsIn(List<Item> items) => {
    for (final item in items) ?typedIn(item.fields): item.id,
  };

  List<Entry> _readEntries(List<Item> items, Accounts accounts) =>
      [for (final item in items) ?_entry(item, accounts)]..sort(Entry.compare);

  /// Null while an edit has arrived from another device before the entry itself.
  Entry? _entry(Item item, AccountCodec accounts) =>
      _whole(item.id, item.fields, accounts) ??
      switch (_lastWhole(item.id)) {
        final fields? => _whole(item.id, fields, accounts),
        null => null,
      };

  /// Two devices that turn one entry into different kinds, or an undo of one such change among
  /// several, can leave a mix that is no kind. The last version that was whole stands in for it.
  /// Before the entry itself arrives there is none.
  Fields? _lastWhole(String id) {
    final fields = <String, Object?>{};
    Fields? last;
    for (final batch in changes.history('entry', id)) {
      for (final change in batch.changes) {
        if (change.kind == 'entry' && change.id == id) fields.addAll(change.patch);
      }
      if (_whole(id, fields, const PlainAccounts()) != null) last = {...fields};
    }
    return last;
  }

  /// Null if a field that this type of entry can't do without is missing.
  static Entry? _whole(String id, Map<String, Object?> fields, AccountCodec accounts) {
    try {
      final entry = Entry.fromFields(fields['type'] as String, id, fields, accounts);
      if (entry is! Raw) return entry;
      // The same kind of mix can give it another day than the one its text starts with.
      final day = _readBack(entry).entries.firstOrNull?.value.day ?? entry.day;
      return Entry.fromFields(entry.kind, id, {...fields, 'day': day.iso}, accounts);
    } on TypeError {
      return null;
    }
  }

  Entry? entry(String id) {
    final item = changes.get('entry', id);
    return item == null ? null : _entry(item, _accounts);
  }

  List<Setting> get settings => [
    for (final s in _header('settings')) Setting.fromFields(s as Map<String, Object?>),
  ];

  /// Comment lines after the last entry.
  List<String> get trailing => _header('trailing').cast<String>();

  List<Object?> _header(String field) =>
      (changes.get('ledger', 'main')?.fields[field] ?? const <Object?>[]) as List<Object?>;

  Book get book => _book ??= Book.of(entries, settings: settings);

  /// The places in files that show an entry, one for each file it's in.
  List<Evidence> evidenceFor(String entryId) =>
      (_evidence ??= _readEvidence())[entryId] ?? const [];

  Map<String, List<Evidence>> _readEvidence() {
    // Known even if another device took back its own import of the same file.
    final names = {
      for (final item in changes.all('file', evenDeleted: true))
        item.id: item.fields['name'] as String?,
    };
    final byEntry = <String, List<Evidence>>{};
    for (final Item(:id, :fields) in changes.all('evidence')) {
      if (fields case {
        'entry': String(),
        'file': final String file,
        'place': final Map<String, Object?> place,
      }) {
        (byEntry[entryIn(fields)!] ??= []).add(
          Evidence(id, fileId: file, fileName: names[file] ?? 'a file', place: place),
        );
      }
    }
    return byEntry;
  }

  /// The file that a [Price] is from. Null if a person entered it.
  String? fileOfPrice(String entryId) => _current.priceFiles[entryId];

  /// Whether [fileBytes] has it.
  bool hasFile(String fileId) =>
      _db.select('SELECT 1 FROM blob WHERE sha256 = ?', [fileId]).isNotEmpty;

  /// How many [fileBytes] has. Null if it hasn't any.
  int? fileSize(String fileId) {
    final rows = _db.select('SELECT length(bytes) FROM blob WHERE sha256 = ?', [fileId]).rows;
    return rows.isEmpty ? null : rows.single[0]! as int;
  }

  /// The bytes of an imported file, exactly as they were.
  Uint8List? fileBytes(String fileId) {
    final rows = _db.select('SELECT bytes FROM blob WHERE sha256 = ?', [fileId]);
    return rows.isEmpty ? null : rows.first['bytes'] as Uint8List;
  }

  /// What opens an imported file. Null if it isn't locked.
  String? filePassword(String fileId) => changes.get('file', fileId)?.fields['password'] as String?;

  /// All that opened files so far. A bank mostly has the same one for all of its files.
  Set<String> get filePasswords => {
    for (final Item(:fields) in changes.all('file'))
      if (fields['password'] case final String password) password,
  };

  /// The formats that files here were read with and that don't come with the app, by id. Each is in the
  /// language of `packages/importer/formats`. Every device that shares this ledger needs them to show
  /// the files, and to read the next ones.
  Map<String, String> get formats => {
    for (final Item(:id, :fields) in changes.all(_format))
      if (fields['text'] case final String text) id: text,
  };

  /// Adds [texts] to [formats], or puts them in place of older ones.
  Batch? keepFormats(Map<String, String> texts) => _changing(() {
    final kept = formats;
    return changes.commit('Kept how the files of a bank are read', [
      for (final MapEntry(key: id, value: text) in texts.entries)
        if (kept[id] != text) Change(_format, id, {'text': text, 'deleted': null}),
    ], actor: Actor.app);
  });
  static const _format = 'format';

  /// Keeps the bytes of a file that another device imported, so that [fileBytes] has them here too.
  /// False if they aren't those of [fileId], or if the ledger has no such file.
  bool keepFile(String fileId, Uint8List bytes) {
    if ('${crypto.sha256.convert(bytes)}' != fileId || changes.get('file', fileId) == null) {
      return false;
    }
    try {
      _keepBytes(fileId, bytes);
      return true;
    } on SqliteException catch (e) {
      throw FileSystemException('Nothing was saved ${_whyNot(e)}', _path);
    }
  }

  // ---- Changing

  /// Saves new and edited entries together. An entry without an id is new and gets one.
  ///
  /// Throws an [ArgumentError] if one of them couldn't be exported and read back, such as one with
  /// a space in an account name.
  ///
  /// [options] are settings by name. A new value takes the place of the first one there, and null
  /// takes away all with that name.
  Batch? save(
    String label,
    Iterable<Entry> entries, {
    Actor actor = Actor.person,
    Map<String, String?> options = const {},
  }) => _changing(() {
    final accounts = Accounts(changes), edits = <Change>[];
    for (final entry in entries) {
      if (_problemWith(entry) case final problem?) throw ArgumentError(problem);
      edits.addAll(_changesFor(entry.withId(entry.id ?? _ids.next()), accounts));
    }
    return changes.commit(label, [
      ...accounts.added,
      ...edits,
      if (options.isNotEmpty) _withOptions(options),
    ], actor: actor);
  });

  Change _withOptions(Map<String, String?> options) {
    final all = settings;
    for (final MapEntry(key: name, :value) in options.entries) {
      bool isIt(Setting setting) => setting is Option && setting.name == name;
      final at = all.indexWhere(isIt);
      if (value == null) {
        all.removeWhere(isIt);
      } else if (at < 0) {
        all.add(Option(name, value));
      } else {
        final Setting(:before, :comment) = all[at];
        all[at] = Option(name, value, before: before, comment: comment);
      }
    }
    return Change('ledger', 'main', {
      'deleted': null,
      'settings': all.isEmpty ? null : [for (final setting in all) setting.toFields()],
    });
  }

  /// Deletes entries. With a row goes what a person entered for it, which would count again
  /// otherwise. With the transaction for something that happened to an investment goes what they
  /// said about it, on any device, and its money.
  Batch? delete(String label, Iterable<String> entryIds) => _changing(() {
    final ids = {
      for (final id in entryIds) ...[
        id,
        ?typedIn(_fieldsOf(id)),
        if (isRecorded(id) && _fieldsOf(moneyId(id)).isNotEmpty) moneyId(id),
      ],
    };
    final said = SaidEvents(changes, Accounts(changes));
    return changes.commit(label, [
      for (final id in ids) Change('entry', id, deleteFields(_fieldsOf(id))),
      for (final id in {
        for (final id in ids)
          if (isRecorded(id)) ...[id, ...said.sameAs(id).map((other) => other.id)],
      })
        SaidEvents.deleting(id),
    ]);
  });

  /// What is saved of an entry, deleted or not, with what stands in for it if that isn't whole.
  Fields _fieldsOf(String entryId) {
    final fields = changes.get('entry', entryId, evenDeleted: true)?.fields ?? const {};
    if (fields.isEmpty || _whole(entryId, fields, const PlainAccounts()) != null) return fields;
    return {...fields, ...?_lastWhole(entryId)}..removeWhere((_, value) => value == null);
  }

  /// Takes back a batch, except for items changed since, which are reported.
  ///
  /// A batch that arrived ahead of earlier ones from its device is left alone and reported whole.
  /// What it changed may not be here yet, and an edit would be taken for what created the entry.
  /// What [settle] puts right isn't reported, and neither is which version did that.
  UndoResult undo(String batchId) => _changing(() {
    final early = changes.since(changes.known).where((b) => b.id == batchId);
    if (early.isEmpty) {
      final UndoResult(:batch, :skipped) = changes.undo(batchId);
      // Where a person's choice was taken back, a match only covers what was there before.
      final undone = {
        for (final Change(:kind, :id, :patch) in batch?.changes ?? const <Change>[])
          if (kind == 'entry') id: editsIn(patch).keys,
      };
      bool isPutRight(String id, String field) {
        final fields = _fieldsOf(id);
        return isAsWorkedOut(fields) ||
            isInterest(fields) ||
            (undone[id]?.contains(editOf(field)) ?? false);
      }

      return UndoResult(batch, [
        for (final (kind, id, field) in skipped)
          if (!BankFiles.kinds.contains(kind) && kind != Derivations.kind)
            if (kind != 'entry' || !isPutRight(id, field)) (kind, id, field),
      ]);
    }
    return UndoResult(null, [
      for (final Change(:kind, :id, :patch) in early.single.changes)
        if (kind != Derivations.kind)
          for (final field in patch.keys) (kind, id, field),
    ]);
  });

  /// Adds changes from other devices and returns how many batches were new. If it throws, nothing was
  /// added. Call [settle] after it.
  ///
  /// Throws a [NewerVersionException] if one changes something that this version doesn't know. Once it
  /// was saved, nothing could take it out again, and [entries] couldn't be read any more.
  int receive(Iterable<Batch> batches) {
    final incoming = batches.toList();
    for (final Change(:kind, :patch) in incoming.expand((batch) => batch.changes)) {
      final isKnown = switch ((kind, patch['type'])) {
        (_, null) => true,
        ('entry', final type) => Entry.kinds.contains(type),
        (SaidEvents.kind, final type) => isKnownEvent(type),
        _ => true,
      };
      if (!_kinds.contains(kind) || !isKnown) {
        throw const NewerVersionException();
      }
    }
    return _changing(() => changes.receive(incoming));
  }

  /// Every kind of item that a ledger saves.
  static const _kinds = {
    'entry', 'account', 'ledger', 'bank-balance', Decisions.kind, SaidEvents.kind, //
    Derivations.kind, _format,
    ...BankFiles.kinds,
  };

  /// Renames an account and everything under it. Null if there is no such account.
  Batch? renameAccount(String from, String to) => _changing(() {
    if (from == to) return null;
    final accounts = Accounts(changes);
    _readEntries(changes.all('entry'), accounts);
    // By id, because accounts that two devices gave the same name still have an id each.
    final renames = {
      for (final MapEntry(key: id, value: name) in accounts.used.entries)
        if (name == from || name.startsWith('$from:')) id: '$to${name.substring(from.length)}',
    };
    for (final MapEntry(key: id, value: name) in accounts.used.entries) {
      if (!renames.containsKey(id) && renames.containsValue(name)) {
        throw ArgumentError('There is already an account called $name.');
      }
    }
    final banks = accounts.bankAccounts.keys.where(accounts.used.containsKey);
    for (final MapEntry(key: id, value: name) in renames.entries) {
      if (_problemWith(Open(Head(Day(2000, 1, 1)), name)) case final problem?) {
        throw ArgumentError(problem);
      }
      if (!banks.contains(id)) continue;
      for (final other in banks) {
        if (renames.containsKey(other) || !overlap(name, accounts.nameFor(other))) continue;
        throw ArgumentError(
          '$name and ${accounts.nameFor(other)} are both accounts at a bank, so neither can be '
          'under the other, or its balance would count the money of both. Choose another name.',
        );
      }
    }
    return changes.commit('Renamed $from to $to', [
      for (final MapEntry(key: id, value: name) in renames.entries)
        Change('account', id, {'name': name, 'deleted': null}),
    ]);
  });

  /// Sets every field the entry has, and clears any it used to have.
  ///
  /// Whoever gives a matched row another category has decided about the match too. The row still
  /// stands for what they entered, but it is no longer a side of the transfer, unless as much as
  /// before is in transit.
  ///
  /// [linksInFile] has the links of the transfers in the Beancount file that [entry] comes from. A
  /// file without the one that the app found here doesn't know of it, so nobody decided about it.
  List<Change> _changesFor(Entry entry, Accounts accounts, {Set<String>? linksInFile}) {
    final isFromFile = linksInFile != null;
    final id = entry.id!, before = _fieldsOf(id);
    final fields = {'type': entry.kind, ...entry.toFields(accounts)};
    var patch = replaceFields(before, fields, isFromFile: isFromFile);
    if (!isFromFile && !isMade(before) && !sameJson(before['postings'], fields['postings'])) {
      patch.addAll(hereMark);
    }
    if (isFromFile) {
      // A file can be from before the match.
      final other = replaceFields(withoutMatch(before), fields, isFromFile: true);
      if (editsIn(other).length < editsIn(patch).length) patch = other;
    }
    if (!editsIn(patch).containsKey(editOf('postings'))) return [Change('entry', id, patch)];

    final typed = typedIn(before), partner = partnerIn(before);
    final leaves = partner != null && !_hasInTransit(entry, _whole(id, before, accounts), accounts);
    final isSaid = leaves && (linksInFile?.contains(transferLink(id, partner)) ?? true);
    return [
      Change('entry', id, {
        ...partner == null || leaves || isFromFile ? patch : withoutTransit(patch),
        // It had the flag from the transfer, and they kept it.
        if (leaves && typed == null) editOf('flag'): [fields['flag']],
      }),
      if (typed != null) Decisions.saying(id, typed, same: true, said: _sayNow()),
      if (isSaid) Decisions.saying(id, partner, same: false, said: _sayNow()),
    ];
  }

  /// Whether [entry] has as much in transit as [before].
  bool _hasInTransit(Entry entry, Entry? before, Accounts accounts) {
    final account = accounts.nameFor(inTransit);
    Set<(Decimal?, String?)> amounts(Entry? of) => {
      if (of is Transaction)
        for (final p in of.postings)
          if (p.account == account) (p.number, p.currency),
    };
    return amounts(entry).containsAll(amounts(before));
  }

  // ---- Bank files

  /// Finds the account of those [files] that give no number for it, for [importStatements]. [said] has
  /// the label of the account for those that a person has told it for, which is empty for the one
  /// without a label.
  ///
  /// Throws an [ArgumentError] if a label has nothing that a name can be made of.
  PlacedFiles placeFiles(List<StatementFile> files, {Map<StatementFile, String> said = const {}}) =>
      unnumbered.placeFiles(
        BankFiles(changes),
        files,
        said: said,
        fileIdOf: _fileId,
        formatOf: (fileId) => changes.get('file', fileId)?.fields['format'] as String?,
      );

  /// Whether each of [groups], see [groupByAccount], is about an account that is here already. Null if
  /// that can't be told, because the files give no number and are only of the same kind.
  List<bool?> hasAccountsOf(List<List<StatementFile>> groups) =>
      unnumbered.whetherHeld(BankFiles(changes), groups, fileIdOf: _fileId);

  /// Whether the Beancount file at [path] is here already. Null if only one of the same name is, which
  /// can be an older version of it.
  bool? hasBeancount(String path) {
    final id = '${crypto.sha256.convert(File(path).readAsBytesSync())}';
    if (changes.get('file', id) != null) return true;
    final name = p.basename(path);
    final hasName = changes.all('file').any((file) => file.fields['name'] == name);
    return hasName ? null : false;
  }

  /// How the bank files here were read. It is as of now, and doesn't change with the ledger.
  HeldReadings get readings => HeldReadings(BankFiles(changes));

  static String _fileId(StatementFile file) => fileIdOf(file.bytes);

  /// The id that a file with [bytes] in it has once it is imported.
  static String fileIdOf(Uint8List bytes) => '${crypto.sha256.convert(bytes)}';

  /// Adds what bank files say, as one batch that one undo takes back.
  ///
  /// A row that an earlier file showed isn't added again, whatever a person has done with its
  /// transaction since. A file that is there already is skipped, unless it now reads differently:
  /// then the new reading replaces the old.
  ///
  /// Throws an [ArgumentError] if a file uses a name for an account, currency or investment that
  /// couldn't be exported and read back, and an [OutdatedException].
  StatementImport importStatements(List<StatementFile> files, {String? label}) => _changing(() {
    _refuseIfOutdated();
    _checkNames(files);
    final ids = [for (final file in files) _fileId(file)];
    final bank = BankFiles(changes);
    final counts = [
      for (final (i, file) in files.indexed) bank.add(file, fileId: ids[i], importId: _ids.next()),
    ];
    // Also for files another device imported, because only changes travel, not bytes.
    for (final (i, file) in files.indexed) {
      _keepBytes(ids[i], file.bytes);
    }
    final (workings, all) = _workOut(bank, Accounts(changes, files: files));
    final batch = switch (bank.added) {
      [] => _settle((workings, all)),
      final added => _commitWorked(
        label ?? 'Imported ${added.length == 1 ? added.single : '${added.length} files'}',
        all,
      ),
    };
    List<Problem> about(bool Function(Set<String> fileIds) test) => [
      for (final (problem, fileIds) in workings.problems)
        if (test(fileIds)) problem,
    ];
    return StatementImport(
      batch: batch,
      files: [
        for (final (i, file) in files.indexed)
          FileImport(
            id: ids[i],
            name: file.name,
            added: counts[i].$1,
            alreadyThere: counts[i].$2,
            problems: [...file.problems, ...about((on) => on.length == 1 && on.contains(ids[i]))],
          ),
      ],
      problems: about((on) => on.length > 1 && on.any(ids.contains)),
    );
  });

  /// Brings opens, opening balances, balance checks and matches in line with the rows, balances and
  /// entries held, and puts back what undoing an import took away if another file still shows it.
  /// Null if there is nothing to do, or if a newer version of the app has done this here, on any
  /// device. Then only a device with that version does it, or the two would undo each other's work at
  /// every sync.
  ///
  /// [importStatements] and [importBeancount] do this themselves. Call it after [receive] or
  /// [undo], and after a change to an entry in a bank account. Its batch is made by [Actor.app], so
  /// pass over those when looking for the latest change to undo: undoing one only makes the next
  /// call do it again.
  Batch? settle() => _changing(_settleNow);

  Batch? _settleNow() =>
      isOutdated ? null : _settle(_workOut(BankFiles(changes), Accounts(changes)));

  Batch? _settle((Workings, List<Change>) worked) {
    final (workings, all) = worked;
    final batch = _commitWorked('Updated from bank files', all, actor: Actor.app);
    if (batch == null) _settled = workings;
    return batch;
  }

  /// Whether a newer version of the app has worked out what this ledger has. It is read each time,
  /// because that version can also be in another process that uses the same file.
  bool get isOutdated => _derivation.number < Derivations.highest(changes);

  /// For what can't be saved without working out the rest.
  void _refuseIfOutdated() {
    if (isOutdated) throw const OutdatedException();
  }

  /// Saves what [_workOut] gave. If this version is newer than any that did so here, that is saved
  /// with it, so that older ones stop. It is never saved alone, because then nothing differs yet.
  Batch? _commitWorked(String label, List<Change> all, {Actor actor = Actor.person}) =>
      changes.commit(
        label,
        all,
        actor: actor,
        along: [
          if (_derivation.number > Derivations.highest(changes))
            Derivations.saying(_derivation.number),
        ],
      );

  /// What follows from bank files, and everything that has to be saved for the ledger to match.
  (Workings, List<Change>) _workOut(
    BankFiles bank,
    Accounts accounts, {
    Decisions? decisions,
    SaidEvents? said,
    String? reset,
  }) {
    final items = changes.all('entry', evenDeleted: true);
    // An account that came with a Beancount file has the name that its open gives there.
    final opens = {
      for (final id in [...appAccounts, ...accounts.bankAccounts.keys]) openId(id): id,
    };
    for (final Item(:id, :fields) in items) {
      if (opens[id] case final known? when !isDeleted(fields)) {
        if (fields['account'] case final String other when !IdMaker.isId(other)) {
          accounts.giveName(known, accounts.nameFor(other));
        }
      }
    }
    final workings = _workingsOf(
      bank,
      accounts,
      items,
      decisions: decisions,
      said: said,
      reset: reset,
    );
    return (
      workings,
      [...bank.changes, ...?said?.changes, ...workings.changesTo(settings), ...accounts.added],
    );
  }

  Workings _workingsOf(
    BankFiles bank,
    Accounts accounts,
    List<Item> items, {
    Decisions? decisions,
    SaidEvents? said,
    String? reset,
  }) {
    final workings = Workings(
      bank,
      accounts,
      // Every entry but those that the app would make from bank files anyway.
      _readEntries([
        for (final item in items)
          if (!isDeleted(item.fields) && !isAsWorkedOut(item.fields)) item,
      ], accounts),
      {for (final item in items) item.id: item.fields},
      decisions ?? Decisions(changes, moved: bank.moved),
      said ?? SaidEvents(changes, accounts),
      reset: reset,
    );
    _derivation.rework?.call(workings.entries);
    return workings;
  }

  Workings get _current => _workings ??= _workingsOf(
    BankFiles(changes),
    _accounts,
    changes.all('entry', evenDeleted: true),
  );

  /// The bank accounts that files mention, one for each currency, by name.
  List<BankAccountState> get bankAccounts => _current.states;

  /// Whether the app worked out the entry with this id: the interest on a loan of which files only say
  /// what is owed. A person can file it under something else, and its amount still follows.
  bool isLoanInterest(String id) => isInterest(_fieldsOf(id));

  /// How much a bank most likely lent in addition, and when, if that is why the balances around [gap]
  /// don't fit. Null for an account whose files show rows, if something else explains it, and as long
  /// as a payment may be there twice.
  ///
  /// Once an entry has what was lent, the app works out the interest from the rest.
  LikelyLent? likelyLentIn(BalanceGap gap) {
    final BalanceGap(:account, :currency) = gap;
    if (!bankAccounts.any((s) => s.isLoan && s.name == account && s.currency == currency)) {
      return null;
    }
    if (gap.from == null || isAskedAbout(gap, entries: entries, questions: matchQuestions)) {
      return null;
    }
    return likelyLent(gap, book: book, entries: entries, isInterest: isLoanInterest);
  }

  /// What is wrong with the bank files held: rows that couldn't be read, rows that no transaction
  /// could be made from, balances that disagree, and files whose rows don't add up to the bank's
  /// balance. Those that turn out to be complete, because the balances around them fit, are left
  /// out.
  List<Problem> get fileProblems => [
    ..._current.allProblems(book),
    for (final Item(:id, :fields) in changes.all('entry'))
      if (fields['type'] == 'transaction' && isMade(fields))
        if (!_current.entries.containsKey(id) && !isInterest(fields))
          if (!isRecorded(id) && !_current.isStatedSplit(id))
            Problem(
              'row-not-in-files',
              'You changed this row, and no bank file shows it any more, so delete it if it no longer '
                  'belongs here.',
              entry: entry(id),
            ),
  ];

  /// Whether it can depend on the owners of [account] where the units of some trades are, because their
  /// file only says what kind of account has them. Then call [settle] after changing those.
  bool placesUnitsByOwnersOf(String account) => _current.placesUnitsByOwnersOf(account);

  /// The ids of the files whose rows don't add up, even with the balances around them.
  Set<String> get filesNotAddingUp => _current.filesNotAddingUp(book.gaps);

  /// The ids of the statements whose rows lead from a balance before them to one after them, also if
  /// other files or a person gave those.
  Set<String> get statementsThatFit => _current.statementsThatFit(book.gaps);

  /// Records a balance that a person reads off the bank's site or a paper statement: what the
  /// account held at the start of [balance]'s day. It counts before what a file says for that day.
  /// Null if that balance was already given.
  ///
  /// Throws an [ArgumentError] if [ledgerAccount] isn't in [bankAccounts], and an
  /// [OutdatedException].
  Batch? setBalance(String ledgerAccount, StatedBalance balance, String currency) => _changing(() {
    _refuseIfOutdated();
    final id = _current.accountNamed(ledgerAccount);
    if (id == null) throw ArgumentError('No bank file is about an account called $ledgerAccount.');
    if (_problemWith(Commodity(Head(balance.day), currency)) != null) {
      throw ArgumentError('“$currency” isn’t a currency. Write it like SGD.');
    }
    final bank = BankFiles(changes)..addTyped(_ids.next(), id, currency, balance);
    final (_, all) = _workOut(bank, Accounts(changes), reset: balanceId(id, currency, balance.day));
    return _commitWorked('Set the balance of $ledgerAccount on ${balance.day.iso}', all);
  });

  // ---- Investments

  /// Records something that happened to an investment, and makes the transaction for it. That follows
  /// if other purchases before it come later. Null if this was said already.
  ///
  /// Throws an [ArgumentError] that says why if it doesn't fit what the ledger holds, and an
  /// [OutdatedException].
  Batch? record(String label, InvestmentEvent event) => _changing(() {
    _refuseIfOutdated();
    final accounts = Accounts(changes), said = SaidEvents(changes, accounts);
    final id = event is CompanyEvent ? event.id : _ids.next();
    said.add(id, event);
    // The first is the one that counts.
    final same = said.sameAs(id).toList()..sort((a, b) => a.day.compareTo(b.day));
    if (same.firstOrNull case CompanyEvent(:final commodity, :final day, :final called)) {
      throw ArgumentError(
        'The ledger has this $called of $commodity on ${day.iso} already. If that day is wrong, '
        'delete that one first.',
      );
    }
    final (workings, all) = _workOut(
      BankFiles(changes, said: said),
      accounts,
      said: said,
      reset: id,
    );
    if (workings.whyNot(id) case final why?) throw ArgumentError(why.message);
    return _commitWorked(label, all);
  });

  /// What people recorded that doesn't fit what the ledger holds any more. [delete] takes them away.
  List<LeftOutEvent> get eventsLeftOut => [
    for (final one in _current.leftOut)
      if (isRecorded(one.id)) one,
  ];

  /// Whether a person recorded what the transaction with this id was made from.
  bool isRecorded(String id) => changes.get(SaidEvents.kind, id) != null;

  /// Whether the transaction with this id was made from a split that a file tells of, or from units that
  /// a file lists and that no trade brought.
  bool isStated(String id) =>
      _current.isEvent(id) && !isRecorded(id) || _current.statedUnits.containsKey(id);

  /// The transaction with the units that a bank's row with this id paid for, or gave money back for, if
  /// no file has a trade for it. Null if there is none.
  Transaction? unitsPaidBy(String id) => switch (_current.unitsPaidBy[id]) {
    final units? => entry(units) as Transaction?,
    null => null,
  };

  // ---- Matches

  /// The transfers between two bank accounts, by day. Each is two of the [entries].
  List<Transfer> get transfers => List.unmodifiable(_current.matches.transfers);

  /// What people entered and a bank's row stands for, by day. While that isn't saved, both count, so
  /// it isn't in here. It stays like that until a device with a newer version of the app saves it, if
  /// one has worked on this ledger: see [settle].
  List<TypedMatch> get typedMatches => List.unmodifiable([
    for (final match in _current.matches.typed)
      if (_savedMatches[match.typed] == match.row) match,
  ]);

  /// Entries that may be about the same money, where only a person can tell.
  List<MatchQuestion> get matchQuestions => List.unmodifiable(_current.matches.questions);

  /// Records that two entries are about the same money: two rows that are the sides of a transfer,
  /// or a row and what a person entered for it. It counts before anything said earlier about
  /// either. Null if they are matched because somebody said so already.
  ///
  /// Throws an [ArgumentError] that says why if they can't be, and an [OutdatedException].
  Batch? sayTheSame(String entryId, String otherId) => _changing(() {
    _refuseIfOutdated();
    final matches = _current.matches;
    if (matches.whyNotTheSame(entryId, otherId) case final problem?) throw ArgumentError(problem);
    final said = {
      for (final Transfer(:from, :to, :reason) in matches.transfers)
        if (reason == MatchReason.said) ...{(from, to), (to, from)},
      for (final TypedMatch(:typed, :row, :reason) in matches.typed)
        if (reason == MatchReason.said) ...{(typed, row), (row, typed)},
    };
    if (said.contains((entryId, otherId))) return null;
    return _decide('Matched two entries', entryId, [otherId], same: true);
  });

  /// Records that an entry isn't about the same money as any of [otherIds]. This is also how to
  /// take back a match, whoever made it, and it lasts when more files come. Null if that was said
  /// already.
  ///
  /// Throws an [OutdatedException].
  Batch? sayNotTheSame(String entryId, Iterable<String> otherIds) => _changing(() {
    _refuseIfOutdated();
    return _decide('Kept entries apart', entryId, [
      for (final id in otherIds)
        if (Decisions(changes).apartSince(entryId, id) == null ||
            _current.matches.areMatched(entryId, id))
          id,
    ], same: false);
  });

  /// An id for what a person says now. It counts as later than all that is known here, also if the
  /// clock of the device that said it was ahead.
  String _sayNow() => _sayings.next(after: _lastSaid ??= Decisions(changes).last);

  Batch? _decide(String label, String entryId, List<String> otherIds, {required bool same}) {
    if (otherIds.isEmpty) return null;
    final bank = BankFiles(changes), decisions = Decisions(changes);
    for (final id in otherIds) {
      decisions.add(entryId, id, same: same, said: _sayNow());
    }
    return _commitWorked(label, _workOut(bank, Accounts(changes), decisions: decisions).$2);
  }

  // ---- Review

  /// What needs a person: which entries belong together, and what money was for. The order is one to
  /// answer them in.
  List<Question> get questions => List.unmodifiable(_reviewed.questions);

  /// What an entry did to an account that holds money. Null if it isn't a transaction, or if it is
  /// about an investment whose money the ledger knows already.
  Movement? movementOf(String entryId) => switch (entry(entryId)) {
    final Transaction entry => _reviewed.movementOf(entry),
    _ => null,
  };

  Review get _reviewed => _review ??= Review(
    entries.whereType(),
    _current.matches,
    _current.toSettle,
    elsewhere: _accounts.nameFor(elsewhere),
    moneyOfEvents: {for (final Item(:id) in changes.all(SaidEvents.kind)) moneyId(id)},
    inTransit: _accounts.nameFor(inTransit),
    bankAccounts: bankAccounts,
    filedByAgents: changes.leftByAgents('entry'),
  );

  /// Records what the money in entries was for, as an account for each of their ids. It can be
  /// another account of their own too. Accounts that aren't open on the day are opened. Null if
  /// nothing changes.
  ///
  /// Throws an [ArgumentError] that says why if one of them can't have that account.
  Batch? categorise(Map<String, String> accountsById, {String label = 'Sorted entries'}) =>
      _changing(() {
        final review = _reviewed;
        // What stands for an entry has what they wrote, and counts in its place. Only what is saved
        // counts, because an older version of the app could match others than a newer one did.
        final rows = _savedMatches;
        return _saveOpening(label, [
          for (final MapEntry(key: id, value: account) in accountsById.entries)
            switch (entry(rows[id] ?? id)) {
              final Transaction entry => review.categorised(entry, account),
              _ => throw ArgumentError('Only money can be for something.'),
            },
        ]);
      });

  /// How much of the money in the entry with this [id] was for each category, as amounts above zero.
  /// Null if it can't be split between categories.
  Map<String, Decimal>? partsOf(String id) => switch (entry(_savedMatches[id] ?? id)) {
    final Transaction entry => _reviewed.partsOf(entry),
    _ => null,
  };

  /// Records that the money in the entry with this [id] was for several categories, with how much of it
  /// each got. The amounts are above zero and come to all of it. Null if nothing changes.
  ///
  /// Throws an [ArgumentError] that says why if that can't be.
  Batch? split(String id, Map<String, Decimal> parts, {String label = 'Split an entry'}) =>
      _changing(
        () => _saveOpening(label, [
          switch (entry(_savedMatches[id] ?? id)) {
            final Transaction entry => _reviewed.divided(entry, parts),
            _ => throw ArgumentError('Only money can be split.'),
          },
        ]),
      );

  /// Adds what a person enters, opens the accounts in it that aren't open on its day, and looks for
  /// a bank's row about the same money.
  ///
  /// [also] is saved in the same batch, such as what the thing that was bought is worth now, and the
  /// entries with the ids [without] are deleted in it. What has an id already takes the place of the
  /// entry with that.
  ///
  /// Throws an [ArgumentError] if any of it couldn't be exported and read back.
  Batch enter(
    String label,
    Transaction entry, {
    List<Entry> also = const [],
    Iterable<String> without = const [],
  }) => _changing(
    () => _saveOpening(
      label,
      [entry.withId(entry.id ?? _ids.next()) as Transaction],
      also: [for (final one in also) one.withId(one.id ?? _ids.next())],
      without: without,
    ),
  )!;

  /// Saves transactions, and settles. If a person opened one of the accounts too late, it is opened
  /// earlier. [settle] opens those that nobody has opened.
  Batch? _saveOpening(
    String label,
    List<Transaction> transactions, {
    List<Entry> also = const [],
    Iterable<String> without = const [],
  }) {
    final accounts = Accounts(changes), edits = <Change>[], firstUse = <String, Day>{};
    for (final entry in [...transactions, ...also]) {
      if (_problemWith(entry) case final problem?) throw ArgumentError(problem);
      edits.addAll(_changesFor(entry, accounts));
    }
    edits.addAll([for (final id in without) Change('entry', id, deleteFields(_fieldsOf(id)))]);
    for (final entry in transactions) {
      for (final Posting(:account) in entry.postings) {
        final first = firstUse[account];
        if (first == null || entry.day.compareTo(first) < 0) firstUse[account] = entry.day;
      }
    }
    for (final open in entries.whereType<Open>()) {
      final day = firstUse[open.account];
      if (day == null || day.compareTo(open.day) >= 0 || isMade(_fieldsOf(open.id!))) continue;
      edits.add(Change('entry', open.id!, {'day': day.iso}));
    }
    final batch = changes.commit(label, [...accounts.added, ...edits]);
    _settleNow();
    return batch;
  }

  void _checkNames(List<StatementFile> files) {
    final head = Head(Day(2000, 1, 1));
    final statements = [for (final file in files) ...file.statements];
    final trades = statements.expand((s) => s.rows).map((row) => row.trade).nonNulls;
    for (final entry in [
      for (final name in {for (final s in statements) longName(s.account)}) Open(head, name),
      for (final name in {
        for (final s in statements) s.currency,
        for (final trade in trades) trade.commodity,
        for (final s in statements)
          for (final holding in s.holdings?.all ?? const <StatedHolding>[]) holding.commodity,
      })
        Commodity(head, name),
    ]) {
      if (_problemWith(entry) case final problem?) throw ArgumentError(problem);
    }
  }

  void _keepBytes(String sha256, Uint8List bytes) =>
      _db.execute('INSERT OR IGNORE INTO blob VALUES (?, ?)', [sha256, bytes]);

  // ---- Beancount

  /// Adds what a Beancount file and its includes hold.
  ///
  /// An entry that carries a `fin-id` updates the entry with that id. One without is added,
  /// unless the ledger already holds one exactly like it. Entries missing from the file are left
  /// alone. Files that were imported before, and haven't changed, are skipped.
  ///
  /// Throws an [OutdatedException].
  ImportResult importBeancount(String path) => _changing(() {
    _refuseIfOutdated();
    final parsed = loadBeancount(path);
    final problems = [...parsed.problems];
    final read = <Located<Entry>>[], apart = <(String source, String, String)>[];
    for (final Located(:value, :source, :line, :endLine) in parsed.entries) {
      final (entry, others) = takeApart(value);
      read.add(Located(entry, source: source, line: line, endLine: endLine));
      if (entry.id case final id?) apart.addAll([for (final other in others) (source, id, other)]);
    }
    final files = <String, _SourceFile>{};
    for (final item in [...read, ...parsed.settings, ...parsed.includes]) {
      files[item.source] ??= _SourceFile.read(item.source);
    }
    // Two devices can import one file, so it stays known until both imports are undone.
    final imported = {for (final item in changes.all('evidence')) item.fields['file']};
    final known = {
      for (final f in files.values)
        if (imported.contains(f.sha256)) f.path,
    };

    final accounts = Accounts(changes);
    final edits = <Change>[], evidence = <Change>[];
    final here = {
      for (final e in _readEntries(changes.all('entry'), accounts)) e.id: _canonical(e),
    };
    final inFile = [for (final e in read) _canonical(e.value)];
    // What a row was like before it was matched, which an older export still says.
    String? unmatched(String id) {
      final fields = _fieldsOf(id), alone = withoutMatch(fields);
      if (identical(alone, fields)) return null;
      return switch (_whole(id, alone, accounts)) {
        final entry? => _canonical(entry),
        null => null,
      };
    }

    // Of entries with the same id, the one that hasn't been edited keeps it, or else the first.
    final keepers = <String, Entry>{};
    for (final (i, Located(value: entry)) in read.indexed) {
      if (entry.id case final id? when !keepers.containsKey(id) || inFile[i] == here[id]) {
        keepers[id] = entry;
      }
    }
    final alike = <String, int>{};
    for (final text in here.values) {
      alike[text] = (alike[text] ?? 0) + 1;
    }
    // An entry that is named by id, or is in a file imported before, is taken. So a copy of it
    // counts as new.
    for (final id in keepers.keys) {
      if (here[id] case final text?) alike[text] = alike[text]! - 1;
    }
    for (final (i, Located(value: entry, :source)) in read.indexed) {
      final left = alike[inFile[i]] ?? 0;
      if (entry.id == null && known.contains(source) && left > 0) alike[inFile[i]] = left - 1;
    }
    var added = 0, changed = 0, alreadyThere = 0;
    // The file can have another name for an account that the app opened.
    final opened = {
      for (final id in [...appAccounts, ...accounts.bankAccounts.keys]) openId(id): id,
    };
    for (final Located(value: entry, :source) in read) {
      if (entry case Open(:final account) when !known.contains(source)) {
        if (opened[entry.id] case final id?) accounts.giveName(id, account);
      }
    }

    final links = {
      for (final Located(value: entry) in read)
        if (entry is Transaction) ...entry.head.links.where(isTransferLink),
    };
    for (final (i, Located(value: entry, :source, :line, :endLine)) in read.indexed) {
      if (known.contains(source)) {
        alreadyThere++;
        continue;
      }
      var id = entry.id;
      if (id != null && (!IdMaker.isId(id) || !identical(keepers[id], entry))) {
        problems.add(
          Problem(
            'id-replaced',
            'This entry’s fin-id is ${IdMaker.isId(id) ? 'used twice in the file' : 'not one this app made'}, so it got a new one.',
            entry: entry,
            source: source,
            line: line,
          ),
        );
        id = null;
      }
      final text = inFile[i], old = here[id], left = alike[text] ?? 0;
      if (id == null ? left > 0 : old == text || unmatched(id) == text) {
        if (id == null) alike[text] = left - 1;
        alreadyThere++;
        continue;
      }
      old == null ? added++ : changed++;
      final saved = entry.withId(id ?? _ids.next());
      edits.addAll(_changesFor(saved, accounts, linksInFile: links));
      if (id != null && old == null) edits.add(Change('entry', id, importedMark));
      evidence.add(
        Change('evidence', _ids.next(), {
          'entry': saved.id,
          'file': files[source]!.sha256,
          'place': {'line': line, 'endLine': endLine},
        }),
      );
    }

    final decisions = Decisions(changes), apartHere = _apart;
    for (final (source, a, b) in apart) {
      if (known.contains(source) || (apartHere[a]?.contains(b) ?? false)) continue;
      decisions.add(a, b, same: false, said: _sayNow());
    }
    edits.addAll(decisions.changes);

    final header = _mergeHeader(parsed, known);
    if (edits.isEmpty && header == null) {
      return ImportResult(
        batch: null,
        added: 0,
        changed: 0,
        alreadyThere: alreadyThere,
        problems: problems,
      );
    }
    for (final f in files.values) {
      _keepBytes(f.sha256, f.bytes);
      // For the file as a whole, which can hold settings and no entries.
      evidence.add(Change('evidence', _ids.next(), {'file': f.sha256}));
    }
    final batch = changes.commit('Imported ${p.basename(path)}', [
      for (final f in files.values)
        Change('file', f.sha256, {
          'name': p.basename(f.path),
          'format': 'beancount',
          'size': f.bytes.length,
          'deleted': null,
        }),
      ...accounts.added,
      ?header,
      ...edits,
      ...evidence,
    ]);
    _settleNow();
    return ImportResult(
      batch: batch,
      added: added,
      changed: changed,
      alreadyThere: alreadyThere,
      problems: problems,
    );
  });

  /// The file's settings, then any the ledger has that the file doesn't mention. An option named
  /// in the file replaces the ledger's. Null when that changes nothing.
  ///
  /// Settings in files that are [known] might have been replaced since, so they only count where
  /// a file that isn't known gives the same option again.
  Change? _mergeHeader(ParsedFile parsed, Set<String> known) {
    String? name(Setting s) => s is Option ? s.name : null;
    final named = {
      for (final s in parsed.settings)
        if (!known.contains(s.source)) ?name(s.value),
    };
    final from = [
      for (final s in parsed.settings)
        if (!known.contains(s.source) || named.contains(name(s.value))) s.value.toFields(),
    ];
    final now = [for (final s in settings) s.toFields()];
    final inFile = from.map(jsonEncode).toSet();
    final merged = [
      ...from,
      ...now.where((s) => !named.contains(s['name']) && !inFile.contains(jsonEncode(s))),
    ];
    final comments = trailing, left = [...comments];
    final newComments = [
      ...comments,
      for (final line in parsed.trailing)
        if (!left.remove(line)) line,
    ];
    if (sameJson(merged, now) && newComments.length == comments.length) return null;
    return Change('ledger', 'main', {
      'deleted': null,
      'settings': merged.isEmpty ? null : merged,
      'trailing': newComments.isEmpty ? null : newComments,
    });
  }

  /// The whole ledger as Beancount text. It carries entries and settings, not the files they came
  /// from or the history of changes.
  String exportBeancount({bool ids = true, List<Entry> also = const []}) => printBeancount(
    settings: settings,
    entries: (ids ? _withApart() : entries).followedBy(also),
    trailing: trailing,
    ids: ids,
  );

  Iterable<Entry> _withApart() {
    final all = _apart;
    return entries.map(
      (entry) => switch (all[entry.id]) {
        final others? when entry is Transaction => withApart(entry, others.toList()..sort()),
        _ => entry,
      },
    );
  }

  /// The entries that an export says aren't the same, each pair once.
  Map<String, Set<String>> get _apart {
    // What a person entered isn't in it while a row stands for it.
    final shown = {
      for (final TypedMatch(:typed, :row) in typedMatches) typed: row,
      for (final entry in entries) entry.id!: entry.id!,
    };
    final apart = <String, Set<String>>{};
    for (final (a, b, _) in Decisions(changes).apart) {
      if ((shown[a], shown[b]) case (final a?, final b?) when a != b) {
        final [first, second] = [a, b]..sort();
        (apart[first] ??= {}).add(second);
      }
    }
    return apart;
  }
}

/// Every account named by an entry, sorted.
Set<String> accountNames(Iterable<Entry> entries) {
  final names = <String>{};
  void meta(Meta m) => names.addAll(m.values.whereType<AccountValue>().map((v) => v.account));
  for (final e in entries) {
    meta(e.head.meta);
    switch (e) {
      case Transaction(:final postings):
        for (final posting in postings) {
          names.add(posting.account);
          meta(posting.meta);
        }
      case Open(:final account) ||
          Close(:final account) ||
          Balance(:final account) ||
          Note(:final account) ||
          Document(:final account):
        names.add(account);
      case Pad(:final account, :final from):
        names.addAll([account, from]);
      case Custom(:final values):
        names.addAll(values.whereType<AccountValue>().map((v) => v.account));
      case Commodity() || Price() || Event() || Query() || Raw():
        break;
    }
  }
  return {...names.toList()..sort()};
}

class _SourceFile {
  _SourceFile._(this.path, this.bytes) : sha256 = '${crypto.sha256.convert(bytes)}';
  factory _SourceFile.read(String path) => _SourceFile._(path, File(path).readAsBytesSync());
  final String path;
  final Uint8List bytes;
  final String sha256;
}

/// What an entry reads as after being exported and imported, leaving out its id and the order of
/// its details. A ledger can hold what Beancount has no way to write, such as a link as a detail,
/// so this is the only fair way to tell whether an entry in a file has changed.
String _canonical(Entry entry) => jsonEncode([
  for (final e in _readBack(entry).entries)
    _sorted({'type': e.value.kind, ...e.value.toFields(const PlainAccounts())}),
]);

/// Given an id because the exporter then leaves out a `fin-id` that was written by hand and can't
/// be used. Any id will do.
ParsedFile _readBack(Entry entry) => parseBeancount(printBeancount(entries: [entry.withId('0')]));

/// Why an entry can't be saved, or null if it can.
String? _problemWith(Entry entry) {
  if (entry.id case final id? when !IdMaker.isId(id)) return '“$id” is not the id of an entry.';
  final read = _readBack(entry);
  if (read.entries.length == 1 && (entry is Raw || read.entries.single.value is! Raw)) return null;
  return ['Beancount has no way to write this.', ?read.problems.firstOrNull?.message].join(' ');
}

Object? _sorted(Object? json) => switch (json) {
  Map<String, Object?>() => {for (final key in json.keys.toList()..sort()) key: _sorted(json[key])},
  List<Object?>() => [for (final v in json) _sorted(v)],
  _ => json,
};
