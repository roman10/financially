import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:paired_store/paired_store.dart' show LanPairing, LanStores, SecretStore;
import 'package:path/path.dart' as p;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart' show VaultKey, Welcome, Welcomes;
import 'package:views/views.dart';
import 'package:wifi/wifi.dart';

import '../devices/names.dart';
import '../files/import_flow.dart';
import '../ledger/ledger_model.dart';
import '../ledger/ledgers.dart';
import '../review/answers.dart';
import '../shell/toasts.dart';
import 'phone_device.dart';
import 'phone_sync.dart';
import 'trouble.dart';

/// A ledger of this phone while it is open.
class OpenLedger {
  const OpenLedger(this.id, this.model, this.sync, {required this.isAnew, this.wasOwn = false});
  final String id;
  final LedgerModel model;
  final PhoneSync sync;

  /// Whether what was here couldn't be opened any more, so that it begins with nothing.
  final bool isAnew;

  /// Whether that was only on this phone, so that no Mac can give it back.
  final bool wasOwn;

  Future<void> _close() async {
    // What the person just answered may still be on its way.
    await Answers.of(model).sent;
    await sync.close();
    await model.close();
  }
}

/// How syncing goes with a ledger that may not be open.
///
/// [isOwn] is whether it is only on this phone, see [PhoneSync.isOwn].
typedef SyncState = ({DateTime? lastSync, bool hasTrouble, bool isOwn});

/// The ledgers of this phone: those that a Mac gives it, and one that the person can begin here. Each has
/// a file, a key and a [PhoneSync] of its own. Nothing goes from one to another.
///
/// One is on screen. The others are opened beside it for a moment, one at a time: to sync them after
/// the open one has, and to add something to them. Which come from the Mac, and what they are called, is
/// decided there.
class PhoneLedgers extends ChangeNotifier implements OtherLedgers, LedgersBeside {
  PhoneLedgers(
    this._ledgers, {
    required this.folder,
    required this.unsaved,
    required this.names,
    required this.deviceName,
    required this.toasts,
    required this.today,
    this.wait = const Duration(seconds: 1),
    this.every = const Duration(minutes: 10),
  });

  /// As `main` has them: the first one in `ledger` and the others in `ledgers`, both in [folder].
  final Ledgers _ledgers;
  final String folder;

  /// For what must not be in a backup, see [JoinedFiles.unsaved].
  final String unsaved;

  final WifiNames names;
  final Future<String?> Function() deviceName;
  final Toasts toasts;
  final Day Function() today;
  final Duration wait;

  /// Between two visits to those that aren't on screen.
  final Duration every;

  late final LanStores _stores = names.stores(_ledgers.hostSecrets!);
  LedgerList? _list;
  OpenLedger? _open;

  /// Called once another one has taken the place of the one on screen, which is closed after it.
  Future<void> Function()? onSwitched;

  /// Called before that, while the one that is left can still do everything.
  Future<void> Function()? onLeaving;

  final _states = <String, SyncState>{};
  final _closing = <String, Future<void>>{};
  Timer? _regular;
  bool _isVisiting = false, _visitsAgain = false, _isPaused = false, _isClosed = false;

  /// Whether a visit was left out because the Mac couldn't be reached.
  bool _isMissed = false;

  @override
  List<NamedLedger> get ledgers => _list?.ledgers ?? const [];

  /// Whether there is anything to switch between. If not, only the Sync page speaks of others.
  @override
  bool get isMany => ledgers.length > 1;

  /// The one on screen. Null before [start].
  OpenLedger? get open => _open;
  @override
  NamedLedger? get current => _named(_open?.id) ?? _list?.current;

  /// Opening one that was removed meanwhile would make it again.
  void _checkIsHere(String id) {
    if (_named(id) == null) throw const LedgerTrouble('This ledger isn’t on this phone any more.');
  }

  NamedLedger? _named(String? id) => ledgers.where((ledger) => ledger.id == id).firstOrNull;

  // ---- One after the other

  Future<void> _last = Future.value();
  Completer<void>? _hurry;

  /// How many wait for [_last], so that a visit that has just begun ends at once.
  int _waiting = 0;

  /// Waits until nothing else is open beside the one on screen. Call what it gives when that is over.
  Future<VoidCallback> _alone() async {
    final before = _last, done = Completer<void>();
    _last = done.future;
    // A visit can go on another time.
    if (_hurry case final hurry? when !hurry.isCompleted) hurry.complete();
    _waiting++;
    await before;
    _waiting--;
    return done.complete;
  }

  JoinedFiles _filesOf(String id) => id == NamedLedger.first
      ? JoinedFiles(folder: p.join(folder, 'ledger'), unsaved: unsaved)
      : JoinedFiles(folder: p.join(folder, 'ledgers', id), unsaved: p.join(unsaved, id));

  /// Opens a ledger, or begins with an empty one. The phone never asks for a key: a ledger that it
  /// can't open is put aside, and the Mac has everything that was ever synced. One that was only here
  /// can't be read any more, and the first screen says so.
  Future<OpenLedger> _openLedger(String id) async {
    await _closing[id];
    final files = _filesOf(id), own = Directory(files.folder);
    await own.create(recursive: true);
    await Directory(files.unsaved).create(recursive: true);
    final opener = await _ledgers.openerOf(id);
    var link = await opener.open();
    final isAnew = link == null, wasOwn = isAnew && PhoneSync.stateIn(files).isOwn;
    if (link == null) {
      await own.rename('${own.path}-until-${DateTime.now().millisecondsSinceEpoch}');
      await own.create();
      link = (await opener.open())!;
    }
    final sync = PhoneSync(
      link,
      names: names,
      files: files,
      secrets: _secretsOf(id),
      deviceName: deviceName,
      stores: _stores,
      others: this,
      wait: wait,
    );
    try {
      // Before anything else can change the ledger.
      await sync.start();
    } catch (_) {
      await link.close();
      rethrow;
    }
    return OpenLedger(id, LedgerModel(link, toasts), sync, isAnew: isAnew, wasOwn: wasOwn);
  }

  final _secrets = <String, SecretStore>{};
  SecretStore _secretsOf(String id) => _secrets[id] ??= _ledgers.secretsOf!(id);

  Future<void> _closeLedger(OpenLedger ledger) {
    final OpenLedger(:id, :sync) = ledger;
    _states[id] = (lastSync: sync.lastSync, hasTrouble: sync.trouble != null, isOwn: sync.isOwn);
    // Not what it gives back, because that would wait for itself.
    return _closing[id] = ledger._close().whenComplete(() {
      _closing.remove(id);
    });
  }

  /// Opens the ledger with this [id] beside the one on screen, to do something with it. The one on
  /// screen is used as it is. Call [giveBack] soon, because the others wait for it.
  Future<OpenLedger> borrow(String id) async {
    final done = await _alone();
    try {
      if (_isClosed) throw const LedgerTrouble('Pursefolk is being closed.');
      _checkIsHere(id);
      final open = _open;
      final ledger = open != null && open.id == id ? open : await _openLedger(id);
      _borrowed[ledger] = done;
      return ledger;
    } catch (e, stack) {
      done();
      throw LedgerTrouble.from(e, stack);
    }
  }

  final _borrowed = <OpenLedger, VoidCallback>{};

  /// What was changed goes to the Mac with the next visit, which [sync] asks for.
  Future<void> giveBack(OpenLedger ledger, {bool sync = false}) async {
    final done = _borrowed.remove(ledger);
    if (done == null) return;
    try {
      if (ledger != _open) await _closeLedger(ledger);
    } finally {
      done();
    }
    if (sync) unawaited(visitOthers());
  }

  Future<T> _beside<T>(String id, Future<T> Function(OpenLedger ledger) use) async {
    final ledger = await borrow(id);
    try {
      return await use(ledger);
    } finally {
      await giveBack(ledger);
    }
  }

  /// The same to put something into it. One that never synced would begin as a ledger of its own.
  Future<T> _besideThere<T>(NamedLedger named, Future<T> Function(OpenLedger ledger) use) =>
      _beside(named.id, (ledger) {
        if (!ledger.sync.hasLedger) throw notHereYet(named);
        return use(ledger);
      });

  static LedgerTrouble notHereYet(NamedLedger ledger) => LedgerTrouble(
    '${ledger.title} isn’t on this phone yet. It comes with the next sync with your computer.',
  );

  // ---- Files for those that aren't on screen

  @override
  Future<T?> askBeside<T>(NamedLedger ledger, LedgerQuery<T> query) => _beside(
    ledger.id,
    (ledger) async => ledger.sync.hasLedger ? await ledger.model.ask(query) : null,
  );

  @override
  Future<SavedBeside> save(NamedLedger ledger, LedgerChange<ImportReport> change) async {
    final saved = await _besideThere(ledger, (open) async {
      final report = await open.sync.addingFiles(() => open.model.make(change));
      final accounts = await open.model.ask(AccountsInFilesQuery(report.fileIds, today: today()));
      return SavedBeside(ledger, report, accounts: accounts ?? const []);
    });
    unawaited(visitOthers());
    return saved;
  }

  // ---- The one on screen

  /// Opens the ledger that was on screen last.
  Future<void> start() async {
    final done = await _alone();
    // Of an app that was killed.
    _clearBackup();
    try {
      final (:putAside, :wasOwn) = await _tidy();
      final ledger = await _openLedger(_list!.current.id);
      _open = putAside && !ledger.sync.hasLedger
          ? OpenLedger(ledger.id, ledger.model, ledger.sync, isAnew: true, wasOwn: wasOwn)
          : ledger;
    } finally {
      done();
    }
    _tell();
    _goOn();
  }

  /// Leaves out those that have nothing here, and says whether something was put aside, and if that was
  /// only on a phone. An iPhone keeps their names and keys when the app is deleted, and a backup has only
  /// their files.
  Future<({bool putAside, bool wasOwn})> _tidy() async {
    var list = await _ledgers.read(), putAside = false, wasOwn = false;
    for (final NamedLedger(:id) in list.ledgers) {
      final opener = await _ledgers.openerOf(id), files = _filesOf(id);
      if (File(files.mark).existsSync()) continue;
      if (File(opener.path).existsSync()) {
        if (opener.keys == null || await opener.keys!.read() != null) continue;
        // From the backup of another phone.
        wasOwn = wasOwn || PhoneSync.stateIn(files).isOwn;
        Directory(files.folder)
            .renameSync('${files.folder}-until-${DateTime.now().millisecondsSinceEpoch}');
        putAside = true;
      }
      // The first one is where a phone begins, and forgets by itself what it knew.
      if (id != NamedLedger.first) list = await _ledgers.delete(id);
    }
    // Unless there are others, of course.
    final first = _filesOf(NamedLedger.first);
    if (list.ledgers.length > 1 &&
        !File(first.mark).existsSync() &&
        !File((await _ledgers.openerOf(NamedLedger.first)).path).existsSync()) {
      list = await _ledgers.delete(NamedLedger.first);
    }
    // The first one if there are none left.
    _list = await _ledgers.read();
    return (putAside: putAside, wasOwn: wasOwn);
  }

  /// Shows another ledger. Throws a [LedgerTrouble] if it can't be opened, and then nothing changes.
  Future<void> switchTo(String id) async {
    if (id == _open?.id) return;
    await onLeaving?.call();
    final done = await _alone();
    final OpenLedger? old;
    try {
      if (id == _open?.id || _isClosed) return;
      _checkIsHere(id);
      old = _open;
      final next = await _openLedger(id);
      _open = next;
      try {
        _list = await _ledgers.setCurrent(id);
      } catch (e, stack) {
        // It is on screen all the same. Only the next start shows the one before.
        _log(e, stack);
      }
      _tell();
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    } finally {
      done();
    }
    if (old != null) {
      // Nobody else may open it before.
      final closed = Completer<void>();
      _closing[old.id] = closed.future;
      try {
        await onSwitched?.call();
      } finally {
        final closing = _closeLedger(old);
        await closing.whenComplete(closed.complete);
      }
      // One that never had anything was only there to begin with.
      if (!old.sync.hasLedger && !old.sync.isPaired) await _delete(old.id);
    }
    // What was just added there goes to the Mac.
    _goOn();
  }

  /// Takes a ledger off this phone. It has to be one that its Mac doesn't give it any more, because
  /// otherwise it would come back, or one that is only here, which is gone then. The next one takes its
  /// place if it is on screen.
  Future<void> remove(String id) async {
    if (!isMany) return;
    if (id == _open?.id) await switchTo(ledgers.firstWhere((ledger) => ledger.id != id).id);
    await _delete(id);
  }

  Future<void> _delete(String id) async {
    final done = await _alone();
    try {
      await _closing[id];
      if (id == _open?.id) return;
      final pairing = await PhoneSync.pairingIn(_secretsOf(id));
      _list = await _ledgers.delete(id);
      _states.remove(id);
      if (pairing != null && !await needs(pairing)) {
        unawaited(Future(() => _stores.leave(pairing)).catchError(_log));
      }
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    } finally {
      done();
    }
    _tell();
  }

  // ---- Backups that the person keeps

  late final _backup = BackupWork(p.join(unsaved, 'backup'));

  void _clearBackup() {
    try {
      _backup.clear();
    } on FileSystemException catch (e, stack) {
      // Nobody can read what is left, and the next start tries it again.
      _log(e, stack);
    }
  }

  /// Seals the ledger on screen with [password] and lets the person choose where the file goes. False if
  /// they cancelled that.
  Future<bool> saveBackup(String password) async {
    final OpenLedger(:model, :sync) = _open!;
    // What is added while it is made may not be in it.
    final at = DateTime.now();
    try {
      final file = await _backup.seal(model.make, password, name: 'Pursefolk ${today()}.pursefolk');
      if (!await PhoneDevice.saveFile(file)) return false;
      sync.backedUp(at);
      return true;
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    } finally {
      _clearBackup();
    }
  }

  /// Opens the ledger in [backup] as a new one, beside the empty one that a phone begins with, which
  /// goes then. Throws a [LedgerTrouble] if that can't be done, and nothing has changed.
  Future<void> restoreBackup(String backup, String password) async {
    _checkIsEmpty();
    try {
      final (:path, key: ledgerKey) = await _backup.open(backup, password);
      _checkIsEmpty();
      final NamedLedger(:id) = await _ledgers.add('My ledger', LedgerKind.household);
      try {
        final opener = await _ledgers.openerOf(id);
        await opener.keepKey(ledgerKey);
        _list = await _ledgers.setCurrent(id);
        // Last, because if the app is killed before it, the next start finds no file and forgets the rest.
        await File(path).rename(opener.path);
        await switchTo(id);
      } catch (e, stack) {
        if (_open?.id != id) {
          await _delete(id);
          rethrow;
        }
        // It is on screen, so only something about the empty one went wrong.
        _log(e, stack);
      }
    } catch (e, stack) {
      throw LedgerTrouble.from(e, stack);
    } finally {
      _clearBackup();
    }
  }

  void _checkIsEmpty() {
    if (!isMany && (_open?.sync.canBegin ?? false)) return;
    throw const LedgerTrouble(
      'There is a ledger on this phone already. A backup can only be restored where there is none.',
    );
  }

  // ---- Those that aren't on screen

  /// How syncing went the last time.
  SyncState stateOf(NamedLedger ledger) {
    if (_open case OpenLedger(:final id, :final sync) when id == ledger.id) {
      return (lastSync: sync.lastSync, hasTrouble: sync.trouble != null, isOwn: sync.isOwn);
    }
    return _states[ledger.id] ??= PhoneSync.stateIn(_filesOf(ledger.id));
  }

  /// Syncs the ledgers that aren't on screen, one after the other. Whoever wants to open one doesn't
  /// have to wait for that.
  Future<void> visitOthers() async {
    if (_isVisiting) {
      _visitsAgain = true;
      return;
    }
    _isVisiting = true;
    try {
      do {
        _visitsAgain = false;
        await _visitOthers();
      } while (_visitsAgain && !_isPaused && !_isClosed);
    } finally {
      _isVisiting = false;
    }
  }

  Future<void> _visitOthers() async {
    // It shows which Macs can't be reached, so that nobody waits for those again.
    final away = <String>{};
    _isMissed = false;
    if (_open case final open?) {
      await open.sync.synced;
      if (open.sync.isAway) {
        if (open.sync.hostId case final host?) away.add(host);
      }
    }
    for (final NamedLedger(:id) in ledgers) {
      if (_isPaused || _isClosed) return;
      if (id == _open?.id || _named(id) == null) continue;
      final pairing = await PhoneSync.pairingIn(_secretsOf(id));
      if (pairing == null) continue;
      if (away.contains(pairing.hostId)) {
        _isMissed = true;
        continue;
      }
      final hurry = Completer<void>();
      var isGone = false;
      try {
        await _beside(id, (ledger) async {
          if (ledger == _open) return;
          _hurry = hurry;
          if (_waiting > 0) hurry.complete();
          await Future.any([ledger.sync.settled, hurry.future]);
          if (ledger.sync.isAway) {
            away.add(pairing.hostId);
            _isMissed = true;
          }
          isGone = !ledger.sync.hasLedger && ledger.sync.trouble == notGivenTrouble;
        });
        // It was taken away again before anything of it came.
        if (isGone) await _delete(id);
      } catch (e, stack) {
        final ledger = _named(id);
        // It was removed meanwhile.
        if (ledger == null) continue;
        _states[id] = (lastSync: stateOf(ledger).lastSync, hasTrouble: true, isOwn: false);
        _log(e, stack);
      } finally {
        if (_hurry == hurry) _hurry = null;
      }
      if (hurry.isCompleted) _visitsAgain = true;
      _tell();
    }
  }

  /// Out of sight there is nothing to sync for.
  void pause() {
    _isPaused = true;
    _regular?.cancel();
    _regular = null;
    _open?.sync.pause();
    if (_hurry case final hurry? when !hurry.isCompleted) hurry.complete();
  }

  void resume() {
    if (_isClosed || _open == null) return;
    _open?.sync.resume();
    _goOn();
  }

  void _goOn() {
    if (_isClosed) return;
    _isPaused = false;
    _regular ??= Timer.periodic(every, (_) => unawaited(visitOthers()));
    unawaited(visitOthers());
  }

  /// Takes back changes in a ledger that needn't be on screen, the last one first. It says what
  /// came of them.
  Future<TookBack> takeBack(String id, List<String> batchIds) async {
    final said = await _beside(id, (ledger) => ledger.model.takeBackEach(batchIds));
    unawaited(visitOthers());
    return said;
  }

  // ---- What the Mac gives this phone

  Future<String> _vaultOf(String key) async => VaultKey.parse(await SodiumInit.init(), key).vault;

  /// By what it is shared as. [byLedger] also finds one that another Mac shares.
  Future<String?> _find(Welcome welcome, {required bool byLedger}) async {
    String? same;
    for (final NamedLedger(:id) in ledgers) {
      final shared = await PhoneSync.sharedIn(_secretsOf(id));
      if (shared == null) {
        if (byLedger && await _ledgerIdOf(id) == welcome.ledgerId) same = id;
        continue;
      }
      if (await _vaultOf(shared.key) == welcome.key.vault) return id;
      if (byLedger && shared.ledgerId == welcome.ledgerId) same = id;
    }
    return same;
  }

  /// For one that lost how it is shared.
  Future<String?> _ledgerIdOf(String id) => id == _open?.id
      ? Future.value(_open!.sync.ledgerId)
      : _beside(id, (ledger) async => ledger.sync.ledgerId);

  @override
  Future<Set<Welcome>> known(List<Welcome> ledgers) async => {
    for (final welcome in ledgers)
      if (welcome.ledgerId != null)
        if (await _find(welcome, byLedger: true) case final id? when id != _open?.id) welcome,
  };

  Future<void> _taking = Future.value();
  Future<T> _inTurn<T>(Future<T> Function() body) {
    final done = _taking.then((_) => body());
    _taking = done.then((_) {}, onError: (_) {});
    return done;
  }

  @override
  Future<void> take(Welcomes ledgers, LanPairing pairing, {required bool isScannerIn}) =>
      _inTurn(() async {
        final taken = await _take(ledgers, pairing, isScanned: true);
        // What was scanned is what the person wants to see.
        if (!isScannerIn && taken.isNotEmpty) await switchTo(taken.first);
        unawaited(visitOthers());
      });

  @override
  void heard(Welcomes ledgers, LanPairing pairing) => unawaited(
    _inTurn(() async {
      // Another one may have led all of them to another pairing meanwhile, which ended this one.
      if (_isClosed || !await needs(pairing)) return;
      final before = this.ledgers.length;
      await _take(ledgers, pairing, isScanned: false);
      // The Mac is there again.
      if (this.ledgers.length > before || _isMissed && !_isVisiting) unawaited(visitOthers());
    }).catchError(_log),
  );

  /// Beside others, the one that began on this phone needs a name too. The person was never asked for one.
  Future<void> _nameOwn() async {
    if (!isMany) return;
    for (final ledger in ledgers) {
      if (ledger.name.isNotEmpty || !stateOf(ledger).isOwn) continue;
      _list = await _ledgers.edit({ledger.id: ('My ledger', ledger.kind)});
      _tell();
    }
  }

  /// Gives each of [welcomes] its place here, and its name. The ids of those that came, in their order.
  Future<List<String>> _take(
    Welcomes welcomes,
    LanPairing pairing, {
    required bool isScanned,
  }) async {
    final shared = <Welcome>[], here = <Welcome, String>{};
    for (final welcome in welcomes.ledgers) {
      if (welcome.ledgerId == null) continue;
      final id = await _find(welcome, byLedger: true);
      if (id != null) {
        final kept = await PhoneSync.sharedIn(_secretsOf(id));
        // It syncs with another Mac now, which says what it is called.
        if (!isScanned && kept != null && await _vaultOf(kept.key) != welcome.key.vault) continue;
        here[welcome] = id;
      }
      shared.add(welcome);
    }
    // One that was never given a name, because it is the only one there, keeps the one it has here.
    final named = {
      for (final MapEntry(key: welcome, value: id) in here.entries)
        if (plainDeviceName(welcome.name) != null) id,
    };
    final used = {
      for (final ledger in ledgers)
        if (!named.contains(ledger.id)) ledger.name.toLowerCase(),
    };
    String free(Welcome welcome) {
      final name = plainDeviceName(welcome.name) ?? 'Ledger';
      for (var i = 1; ; i++) {
        final next = i == 1 ? name : '$name $i';
        if (used.add(next.toLowerCase())) return next;
      }
    }

    LedgerKind? kindOf(Welcome welcome) => LedgerKind.values.asNameMap()[welcome.kind];
    final edited = <String, (String, LedgerKind)>{};
    for (final MapEntry(key: welcome, value: id) in here.entries) {
      if (!named.contains(id)) continue;
      final ledger = _named(id)!;
      final name = free(welcome), kind = kindOf(welcome) ?? ledger.kind;
      if (name != ledger.name || kind != ledger.kind) edited[id] = (name, kind);
    }
    if (edited.isNotEmpty) {
      _list = await _ledgers.edit(edited);
      if (_open case final open?) {
        if (edited[open.id] case (_, final kind)?) {
          await open.model.change(KeepKind(isCompany: kind == LedgerKind.company));
        }
      }
      _tell();
    }

    final taken = <String>[];
    for (final welcome in shared) {
      final known = here[welcome];
      if (known != null) {
        final secrets = _secretsOf(known), old = await PhoneSync.pairingIn(secrets);
        final kept = await PhoneSync.sharedIn(secrets);
        final isSame = kept != null && await _vaultOf(kept.key) == welcome.key.vault;
        if (isSame && old != null) {
          if (old.peerId != pairing.peerId) {
            await _beside(known, (ledger) => ledger.sync.moveTo(pairing));
          }
        } else {
          await _beside(known, (ledger) => ledger.sync.join(welcome, pairing));
        }
        taken.add(known);
        continue;
      }
      final added = await _ledgers.add(free(welcome), kindOf(welcome) ?? LedgerKind.household);
      _list = await _ledgers.read();
      try {
        await _beside(added.id, (ledger) => ledger.sync.join(welcome, pairing));
      } catch (e, stack) {
        await _delete(added.id);
        // Nothing came of the code if it was only for this one.
        if (isScanned && taken.isEmpty) rethrow;
        _log(e, stack);
        continue;
      }
      taken.add(added.id);
      _tell();
    }
    if (taken.isNotEmpty) await _nameOwn();
    return taken;
  }

  @override
  Future<bool> needs(LanPairing pairing) async {
    for (final NamedLedger(:id) in ledgers) {
      if ((await PhoneSync.pairingIn(_secretsOf(id)))?.peerId == pairing.peerId) return true;
    }
    return false;
  }

  Null _log(Object e, StackTrace stack) {
    // For whoever repairs the app.
    logDetails(LedgerTrouble.from(e, stack));
    return null;
  }

  void _tell() {
    if (!_isClosed) notifyListeners();
  }

  /// Closes everything, for instance because the app is.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _regular?.cancel();
    final done = await _alone();
    try {
      if (_open case final open?) await _closeLedger(open);
      await Future.wait([..._closing.values]);
    } finally {
      done();
    }
    dispose();
  }
}
