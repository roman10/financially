import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:paired_store/paired_store.dart' show SecretStore;
import 'package:views/views.dart';

import '../parts/this_device.dart';
import '../devices/desktop_host.dart';
import '../devices/secrets.dart';
import 'key_store.dart';
import 'ledger_opener.dart';

enum LedgerKind {
  household('Household'),
  company('Company');

  const LedgerKind(this.title);
  final String title;
}

/// One of the person's ledgers, which share nothing with one another.
class NamedLedger {
  const NamedLedger({required this.id, required this.name, required this.kind, this.removed});

  /// Of the ledger that was there before there could be others. Its file, its key and what belongs to
  /// sharing are where they always were.
  static const first = 'first';

  /// Only for this device. It never changes, and names the ledger's folder and its Keychain items.
  final String id;

  /// Empty if the person hasn't given it one, or if the Keychain has lost it.
  final String name;
  final LedgerKind kind;

  /// The day it was removed, if it was.
  final Day? removed;

  /// What to call it on screen.
  String get title => name.isEmpty ? 'Ledger without a name' : name;

  /// The day on which a removed one goes for good.
  Day? get goes => removed?.addDays(Ledgers.keptFor);

  NamedLedger _with({String? name, LedgerKind? kind}) =>
      NamedLedger(id: id, name: name ?? this.name, kind: kind ?? this.kind, removed: removed);
  NamedLedger _removed(Day? day) => NamedLedger(id: id, name: name, kind: kind, removed: day);
}

/// All that [Ledgers] knows at one time.
class LedgerList {
  const LedgerList._(this._all, this._current);

  /// With the removed ones, in the order in which they were made.
  final List<NamedLedger> _all;
  final String _current;

  List<NamedLedger> get ledgers => [..._all.where((ledger) => ledger.removed == null)];

  /// Those that can still be put back.
  List<NamedLedger> get removed => [..._all.where((ledger) => ledger.removed != null)];

  /// The one that was open last.
  NamedLedger get current {
    final ledgers = this.ledgers;
    return ledgers.firstWhere((ledger) => ledger.id == _current, orElse: () => ledgers.first);
  }
}

/// All ledgers on this device, each with a file, a key and a sharing folder of its own. Only the
/// formats that a person made for a bank's files, and the keys for prices, are for all of them.
///
/// Their names are in the Keychain, because on the disk anyone could read them. Until there is a
/// second ledger, or a name, nothing is written there.
class Ledgers {
  Ledgers({
    required this.firstPath,
    required this.othersFolder,
    required this.list,
    required this.keysOf,
    this.sourceKeys,
    this.formats,
    this.secretsOf,
    this.forgetSecrets,
    this.hostSecrets,
    this.alsoOf,
  });

  /// Those on this device, in [folder].
  Ledgers.inKeychain(String folder, String service)
    : this(
        firstPath: p.join(folder, _file),
        othersFolder: p.join(folder, 'ledgers'),
        list: Keychain.list(service),
        keysOf: (id) => keychainOf(service, id),
        sourceKeys: Keychain(service).sourceKeys,
        formats: p.join(folder, 'formats'),
        secretsOf: (id) => KeychainSecrets(keychainOf(service, id).sharingService),
        forgetSecrets: (id) => KeychainSecrets(keychainOf(service, id).sharingService).deleteAll(),
        hostSecrets: KeychainSecrets('$service.this-mac'),
      );

  /// To try things with, beside the one at [path]. Nothing is encrypted, and the names aren't either.
  Ledgers.trial(String path)
    : this(
        firstPath: path,
        othersFolder: '$path-others',
        list: _OpenFile(File('$path-ledgers.json')),
        keysOf: null,
        hostSecrets: TrialSecrets('$path-this-mac.json'),
        secretsOf: (id) {
          final own = id == NamedLedger.first ? path : p.join('$path-others', id, _file);
          return TrialSecrets(p.join(sharingFolder(LedgerOpener.trial(own)), 'secrets.json'));
        },
      );

  /// Where the ledger with this [id] has its key.
  static Keychain keychainOf(String service, String id) =>
      Keychain(service, ledger: id == NamedLedger.first ? null : id);

  final String firstPath, othersFolder;

  /// Where the list itself is kept.
  final KeyStore list;

  /// Null if they aren't encrypted.
  final KeyStore Function(String id)? keysOf;
  final SourceKeys? sourceKeys;

  /// The folder for all of them. Null if each has its own.
  final String? formats;

  /// What one of them keeps for sharing. Null if none is shared.
  final SecretStore Function(String id)? secretsOf;

  /// What this device keeps for sharing any of them. Null if none is shared.
  final SecretStore? hostSecrets;

  /// Other files and folders of one of them, which go when it does.
  final List<String> Function(String id)? alsoOf;

  /// Takes away what one of them needed for sharing, once it has gone for good.
  final Future<void> Function(String id)? forgetSecrets;

  /// How many days a removed one can be put back.
  static const keptFor = 30;

  /// The first one, and then the others. One whose file is here is never left out, even if the
  /// Keychain knows nothing of it: it needs its recovery key then.
  Future<LedgerList> read() async {
    final text = await list.read();
    final (named, current) = text == null
        ? (const <NamedLedger>[], NamedLedger.first)
        : _parsed(text);
    final known = {for (final ledger in named) ledger.id}, others = _onDisk();
    // It can be gone for good. But if there is no other, it is the one to begin with.
    final hasFirst = File(firstPath).existsSync() || (named.isEmpty && others.isEmpty);
    return LedgerList._([
      if (hasFirst && !known.contains(NamedLedger.first)) _nameless(NamedLedger.first),
      ...named,
      for (final id in others)
        if (!known.contains(id)) _nameless(id),
    ], current);
  }

  /// Makes a place for another one. Its key and its file are made when it is opened. [also] are
  /// names for others that have none yet.
  Future<NamedLedger> add(
    String name,
    LedgerKind kind, {
    Map<String, String> also = const {},
  }) async {
    final ledger = NamedLedger(id: _newId(), name: _plain(name), kind: kind);
    await _change(
      (now) => LedgerList._([
        for (final other in now._all)
          if (also[other.id] case final name?) other._with(name: _plain(name)) else other,
        ledger,
      ], now._current),
    );
    return ledger;
  }

  /// Names and kinds by id.
  Future<LedgerList> edit(Map<String, (String name, LedgerKind kind)> edited) => _change(
    (now) => LedgerList._([
      for (final ledger in now._all)
        if (edited[ledger.id] case (final name, final kind)?)
          ledger._with(name: _plain(name), kind: kind)
        else
          ledger,
    ], now._current),
  );

  /// Says which one to open the next time.
  Future<LedgerList> setCurrent(String id) => _change((now) => LedgerList._(now._all, id));

  /// Nothing of it is deleted before [NamedLedger.goes].
  Future<LedgerList> remove(String id, Day today) => _change((now) {
    if (now.ledgers.length < 2) {
      throw const LedgerTrouble('This is your only ledger, so it can’t be removed.');
    }
    return _marked(now, id, today);
  });

  Future<LedgerList> putBack(String id) => _change((now) => _marked(now, id, null));

  static LedgerList _marked(LedgerList now, String id, Day? removed) => LedgerList._([
    for (final ledger in now._all) ledger.id == id ? ledger._removed(removed) : ledger,
  ], now._current);

  /// Deletes those that were removed long enough ago, with their keys.
  Future<LedgerList> deleteOld(Day today) async {
    // In its turn, so that it isn't older than what was changed last.
    var now = await _change((now) => now);
    for (final ledger in now.removed) {
      if (ledger.goes!.compareTo(today) > 0) continue;
      now = await _change((now) {
        // It may have been put back meanwhile.
        if (!now.removed.any((other) => other.id == ledger.id)) return now;
        _deleteFiles(ledger.id);
        return now;
      });
      if (!now.removed.any((other) => other.id == ledger.id)) continue;
      now = await _forget(ledger.id);
    }
    return now;
  }

  /// Deletes one at once, with its key. It must not be open.
  Future<LedgerList> delete(String id) async {
    await _change((now) {
      _deleteFiles(id);
      return now;
    });
    return _forget(id);
  }

  /// Only after its files, because one that couldn't be deleted needs its key.
  Future<LedgerList> _forget(String id) async {
    await keysOf?.call(id).delete();
    await forgetSecrets?.call(id);
    return _change(
      (now) => LedgerList._([...now._all.where((other) => other.id != id)], now._current),
    );
  }

  void _deleteFiles(String id) {
    final path = _pathOf(id);
    final gone = <FileSystemEntity>[
      if (id != NamedLedger.first)
        Directory(p.dirname(path))
      else ...[
        for (final end in ['', '-wal', '-shm', '-journal']) File('$path$end'),
        Directory(sharingFolder(LedgerOpener(path: path, keys: keysOf?.call(id)))),
      ],
      for (final also in alsoOf?.call(id) ?? const <String>[])
        FileSystemEntity.isDirectorySync(also) ? Directory(also) : File(also),
    ];
    for (final one in gone) {
      if (one.existsSync()) one.deleteSync(recursive: true);
    }
  }

  /// Where the ledger that [opener] opens keeps what belongs to sharing.
  static String sharingFolder(LedgerOpener opener) =>
      opener.keys == null ? '${opener.path}-sharing' : p.join(p.dirname(opener.path), 'sharing');

  String _pathOf(String id) =>
      id == NamedLedger.first ? firstPath : p.join(othersFolder, id, _file);

  Future<LedgerOpener> openerOf(String id) async {
    final path = _pathOf(id);
    await Directory(p.dirname(path)).create(recursive: true);
    return LedgerOpener(
      path: path,
      keys: keysOf?.call(id),
      sourceKeys: sourceKeys,
      formats: formats,
      isCompany: () => _isCompany(id),
    );
  }

  Future<bool?> _isCompany(String id) async {
    final all = (await read())._all;
    return switch (all.where((ledger) => ledger.id == id).firstOrNull) {
      final ledger? => ledger.kind == LedgerKind.company,
      null => null,
    };
  }

  /// Whether the ledger with this [id] is empty and waits for what a phone has.
  Future<bool> isAwaiting(String id) async => switch (await (await placeOf(id))?.read()) {
    null => false,
    final shared => shared.ledgerId == null,
  };

  /// Where the ledger with this [id] keeps what belongs to sharing. Null if none is shared.
  Future<SharedPlace?> placeOf(String id) async {
    final secrets = secretsOf?.call(id);
    if (secrets == null) return null;
    final opener = await openerOf(id);
    return SharedPlace(
      id: id,
      files: SharingFiles(sharingFolder(opener)),
      secrets: secrets,
      ledgerKey: () async {
        final keys = opener.keys;
        if (keys == null) return null;
        // Without it, what is shared would get the recovery key of a ledger to try things with, which
        // anybody can work out.
        return await keys.read() ??
            (throw LedgerTrouble(
              '${ThisDevice.theSecrets} doesn’t have the key of your ledger any more, so it can’t '
              'be shared. Close Pursefolk and open it again, and enter your recovery key.',
            ));
      },
    );
  }

  static const _file = 'ledger.fin', _version = 1;
  static final _id = RegExp(r'^[0-9a-f]{16}$'), _random = Random.secure();

  static String _newId() =>
      [for (var i = 0; i < 8; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

  static String _plain(String name) {
    final plain = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (plain.isEmpty) throw const LedgerTrouble('Give each ledger a name.');
    return plain;
  }

  static void _checkNames(LedgerList list) {
    final seen = <String>{};
    for (final NamedLedger(:name, :removed) in [...list.ledgers, ...list.removed]) {
      if (name.isEmpty || seen.add(name.toLowerCase())) continue;
      throw LedgerTrouble(
        removed == null
            ? 'Two ledgers can’t both be called $name. Choose another name.'
            : 'You removed a ledger called $name. Put it back, or choose another name.',
      );
    }
  }

  Future<void> _last = Future.value();

  /// One change after the other, so that none is lost.
  Future<LedgerList> _change(LedgerList Function(LedgerList now) make) {
    final done = _last.then((_) async {
      final now = await read(), next = make(now);
      if (identical(now, next)) return now;
      _checkNames(next);
      await list.write(_written(next));
      return next;
    });
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  static NamedLedger _nameless(String id) =>
      NamedLedger(id: id, name: '', kind: LedgerKind.household);

  List<String> _onDisk() {
    final others = Directory(othersFolder);
    if (!others.existsSync()) return const [];
    return [
      for (final own in others.listSync().whereType<Directory>())
        if (p.basename(own.path) case final id
            when _id.hasMatch(id) && File(p.join(own.path, _file)).existsSync())
          id,
    ]..sort();
  }

  static (List<NamedLedger>, String) _parsed(String text) {
    try {
      if (jsonDecode(text) case {
        'v': _version,
        'current': final String current,
        'ledgers': final List<Object?> ledgers,
      }) {
        return ([for (final ledger in ledgers) _ledger(ledger)], current);
      }
    } on FormatException {
      // Said below.
    }
    // To go on without it would write over the names.
    throw const LedgerTrouble(
      'The list of your ledgers can’t be read by this version of Pursefolk, so update it and try '
      'again.',
    );
  }

  static NamedLedger _ledger(Object? json) {
    if (json case {'id': final String id, 'name': final String name, 'kind': final String kind}
        when id == NamedLedger.first || _id.hasMatch(id)) {
      if (LedgerKind.values.asNameMap()[kind] case final kind?) {
        final removed = json['removed'];
        return NamedLedger(
          id: id,
          name: name,
          kind: kind,
          removed: removed == null ? null : Day.parse('$removed'),
        );
      }
    }
    throw const FormatException();
  }

  static String _written(LedgerList list) => jsonEncode({
    'v': _version,
    'current': list._current,
    'ledgers': [
      for (final NamedLedger(:id, :name, :kind, :removed) in list._all)
        {'id': id, 'name': name, 'kind': kind.name, 'removed': ?removed},
    ],
  });
}

/// For [Ledgers.trial].
class _OpenFile implements KeyStore {
  const _OpenFile(this._file);
  final File _file;

  @override
  Future<String?> read() async => _file.existsSync() ? _file.readAsStringSync() : null;
  @override
  Future<void> write(String text) async => _file.writeAsStringSync(text);
  @override
  Future<void> delete() async => _file.deleteSync();
}
