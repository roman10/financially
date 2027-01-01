import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:paired_store/paired_store.dart';
import 'package:path/path.dart' as p;
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart' show VaultKey, Welcome, Welcomes;
import 'package:views/views.dart';
import 'package:wifi/wifi.dart';

import '../devices/names.dart';
import '../shell/toasts.dart';
import 'trouble.dart';

/// What the ledgers on this phone have in common.
abstract interface class OtherLedgers {
  /// Which of [ledgers] this phone has already.
  Future<Set<Welcome>> known(List<Welcome> ledgers);

  /// Takes the ledgers that came with a code that was just scanned, except for the one that
  /// scanned it, which is with [pairing] already.
  Future<void> take(Welcomes ledgers, LanPairing pairing, {required bool isScannerIn});

  /// What the Mac said, at a sync, that this phone gets.
  void heard(Welcomes ledgers, LanPairing pairing);

  /// Whether any ledger still syncs over [pairing].
  Future<bool> needs(LanPairing pairing);
}

/// Keeps the phone's ledger the same as the Mac's, by itself.
///
/// The ledger's own isolate does the syncing. Here is only the connection to the Mac, which needs
/// the Keychain and the network, and when to sync: when the app opens or comes back, after each
/// change, and now and then while it is open, because the Mac can't call.
///
/// Each ledger on the phone has one of its own, while it is open. What they have in common, such as
/// the ledgers that the Mac gives this phone, is for the [OtherLedgers].
///
/// After a sync it also gets the bank files that aren't here, so that they are safe if the Mac is
/// lost.
class PhoneSync extends ChangeNotifier {
  PhoneSync(
    this._link, {
    required this.names,
    required this.files,
    required this.secrets,
    required this.deviceName,
    LanStores? stores,
    this.others,
    this.wait = const Duration(seconds: 1),
    this.every = const Duration(minutes: 1),
  }) : _stores = stores ?? names.stores(secrets);

  final LedgerLink _link;

  final WifiNames names;
  final JoinedFiles files;
  final SecretStore secrets;

  /// Null if this phone can only have one.
  final OtherLedgers? others;

  /// What the Mac calls this phone.
  final Future<String?> Function() deviceName;

  /// Between a change and the sync after it, so that a few quick ones go together.
  final Duration wait;

  /// Between two syncs while the app is open.
  final Duration every;

  static const _sharedName = 'shared-ledger', _pairingName = 'pairing';

  /// The ways to the Macs, which all ledgers have in common.
  final LanStores _stores;
  SharedLedger? _shared;
  LanPairing? _pairing;
  StreamSubscription<void>? _changes;
  Timer? _soon, _regular;
  Future<void>? _syncing;

  /// What the ledger is doing with an open connection.
  Future<void>? _using;
  bool _again = false, _isPairing = false, _isClosed = false;

  /// How often in a row something was missing. Once is normal, while the Mac is still writing.
  int _unfinished = 0;

  String? _ledgerId;
  bool _hasLedger = false, _isRemoved = false, _isAway = false;

  /// Whether the ledger began on this phone, and was never paired with a Mac since.
  bool _beganHere = false;
  DateTime? _lastSync, _lastBackup;

  Future<void>? _fetching;
  FilesHere? _bankFiles;

  /// How often each bank file didn't come. The Mac may not have sealed it yet, or not have it at all.
  final _tries = <String, int>{};
  static const _mostTries = 3;

  /// So few at a time that it soon stops when the app is closed.
  static const _filesAtOnce = 4;

  /// Whether the Mac lacks bank files that are here: some were imported on this phone, or the Mac got
  /// its ledger from it.
  bool _owesFiles = false;

  /// How often that began, so that what was sent before counts for nothing.
  int _owedTimes = 0;

  /// How many times files are being saved now, of which nothing has been sent.
  int _adding = 0;

  void _oweFiles() {
    _owesFiles = true;
    _owedTimes++;
    _saveState();
  }

  /// Does [save], which puts bank files into this ledger. The next syncs give them to the Mac, also if
  /// the app is closed before that.
  Future<T> addingFiles<T>(Future<T> Function() save) async {
    _oweFiles();
    _adding++;
    try {
      return await save();
    } finally {
      _adding--;
      // Those that went over meanwhile were others.
      if (!_isClosed) _oweFiles();
    }
  }

  /// Of the way to the Mac, and of what came over it.
  Trouble? _wayTrouble, _syncTrouble;

  /// Whether there is something to show. A new phone has nothing before its first sync, or before the
  /// person begins a ledger on it with [beginHere].
  bool get hasLedger => _hasLedger;

  /// Whether the ledger is only on this phone, because it began here. There is nothing to sync then, and
  /// nothing is wrong.
  bool get isOwn => _beganHere && !isPaired;

  /// Whether the person can still choose where the ledger begins. A phone that was removed is only asked
  /// for a code, because it may hold what belongs to the ledger that it had.
  bool get canBegin => !_hasLedger && !isPaired && !_isRemoved;

  /// Whether there is anything in the ledger. One that began here may have nothing yet.
  bool get _hasContent => _hasLedger && _ledgerId != null;

  /// The `Ledger.id` as it was opened, or as the Mac said. Null if it is empty.
  String? get ledgerId => _ledgerId;

  /// Whether the Mac shut this phone out. It keeps its ledger.
  bool get isRemoved => _isRemoved;
  bool get isPaired => _shared != null && _pairing != null;
  bool get isSyncing => _syncing != null;

  /// Which Mac it syncs with.
  String? get hostId => _pairing?.hostId;

  /// When the sync that runs now is over.
  Future<void> get synced => _syncing ?? Future.value();

  /// When everything last went over.
  DateTime? get lastSync => _lastSync;

  /// When the ledger was as it is in the last backup that was saved. Null if there is none.
  DateTime? get lastBackup => _lastBackup;

  /// Call it once a backup of the ledger as it was [at] that time is saved, and not before.
  void backedUp(DateTime at) {
    _lastBackup = at;
    _saveState();
    _tell();
  }

  /// Whether the Mac couldn't be reached the last time. That is normal, and nothing to warn of.
  bool get isAway => _isAway;

  /// How many bank files are here, and how many there are. Null before that is known.
  FilesHere? get bankFiles => _bankFiles;

  /// Whether bank files are still to come by themselves.
  bool get awaitsFiles => _nextFiles.isNotEmpty;

  /// Whether bank files still go from here to the Mac.
  bool get sendsFiles => _owesFiles && isPaired;

  /// What the person can do about something that doesn't get better by itself. Null if all is well.
  Trouble? get trouble => _wayTrouble ?? _syncTrouble;

  /// Has to be called first, before anything else changes the ledger. See [OpenJoined].
  Future<void> start() async {
    final (:vault, :ledgerId) = await _link.change(OpenJoined(files));
    final isEmpty = ledgerId == null;
    _readState();
    if (_isRemoved) _wayTrouble = removedTrouble;
    _shared = await sharedIn(secrets);
    // Whatever came from a Mac has a vault, so this can only be from here.
    if (!_beganHere && !isEmpty && vault == null && _shared == null) {
      _beganHere = true;
      _saveState();
    }
    _hasLedger = !isEmpty || _beganHere;
    _pairing = await pairingIn(secrets);
    _ledgerId = ledgerId ?? _shared?.ledgerId;
    // An iPhone keeps these when the app is deleted, but whoever installs it again wants to start
    // from the beginning.
    if (isEmpty && vault == null) await _forget();
    if (_hasLedger && !isPaired && !_beganHere) _wayTrouble ??= lostTrouble;
    await _countFiles();
    _changes = _link.changed.listen((_) => _syncSoon());
    _regular = Timer.periodic(every, (_) => unawaited(sync()));
    unawaited(sync());
  }

  /// What a ledger with these [secrets] is shared as. Null if it isn't.
  static Future<SharedLedger?> sharedIn(SecretStore secrets) async =>
      switch (await _read(secrets, _sharedName)) {
        {'key': final String key, 'ledger': final String ledgerId} => SharedLedger(
          key: key,
          ledgerId: ledgerId,
        ),
        _ => null,
      };

  /// The way to its Mac. Null if there is none.
  static Future<LanPairing?> pairingIn(SecretStore secrets) async =>
      switch (await _read(secrets, _pairingName)) {
        {
          'host': final String host,
          'peer': final String peer,
          'fingerprint': final String fingerprint,
          'endpoint': final String? endpoint,
        } =>
          LanPairing(
            hostId: host,
            peerId: peer,
            fingerprint: fingerprint,
            endpoint: endpoint == null ? null : Uri.parse(endpoint),
          ),
        _ => null,
      };

  /// Null if there is nothing kept under [name], or if what is there can't be read. One that isn't
  /// JSON is taken for one that isn't there: the phone then asks to be paired again, which writes it
  /// afresh, instead of stopping at a screen that nothing in the app can clear. See [_readState],
  /// which does the same for the file beside it.
  static Future<Object?> _read(SecretStore secrets, String name) async {
    final text = await secrets.read(name);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  Future<void> _forget() async {
    final pairing = _pairing;
    _pairing = null;
    _shared = null;
    _wayTrouble = null;
    _isRemoved = false;
    _lastSync = null;
    await secrets.delete(_sharedName);
    await secrets.delete(_pairingName);
    if (pairing != null) await _leave(pairing);
  }

  /// So that the Mac doesn't list this phone twice. It hears of it now or with the next pairing.
  /// Nothing happens while another ledger still needs it. This one must have another by now.
  Future<void> _leave(LanPairing pairing) async {
    if (await others?.needs(pairing) ?? false) return;
    unawaited(
      Future(() => _stores.leave(pairing)).catchError((Object e, StackTrace stack) {
        logDetails(LedgerTrouble.bug(e, stack));
      }),
    );
  }

  /// Begins an empty ledger that is only on this phone, until the person pairs it with a Mac.
  Future<void> beginHere() async {
    if (!canBegin || _isPairing) return;
    // Of a pairing that came to nothing.
    await _forget();
    _beganHere = true;
    _hasLedger = true;
    _saveState();
    _tell();
  }

  // ---- Pairing

  /// Pairs with the Mac whose code says [text], and gets its ledger. Null if that worked.
  ///
  /// If that Mac is empty and waits for a ledger, [mayMove] asks the person whether it may get the
  /// one of this phone. It hears what the Mac is called. Without it, the answer is no.
  Future<Trouble?> pair(String text, {Future<bool> Function(String? macName)? mayMove}) async {
    if (_isPairing) return null;
    _isPairing = true;
    var isUsed = false;
    try {
      final old = _pairing;
      Welcomes? all;
      SharedLedger? shared;
      String? macName;
      final peer = await WifiPeer.join(
        names: names,
        stores: _stores,
        sodium: await SodiumInit.init(),
        text: text,
        name: cleanDeviceName(await deviceName() ?? '') ?? 'Phone',
        onUsed: () => isUsed = true,
        onHostName: (name) => macName = plainDeviceName(name),
        accept: (welcomes) async {
          all = welcomes;
          // It may have got its first entry since it was opened.
          if (_beganHere) {
            _ledgerId = await _link.ask(const LedgerIdQuery());
            await _countFiles();
          }
          final welcome = await _choose(welcomes);
          // All of them are for others.
          if (welcome == null) return;
          final movesHere = welcome.ledgerId == null && _hasContent;
          if (movesHere && !(await mayMove?.call(macName) ?? false)) throw const _Declined();
          // It starts the log again, which a sync may be writing.
          await _syncing;
          final joined = await _link.change(JoinShared(files, welcome.text, movesHere: movesHere));
          shared = joined;
          if (movesHere) _oweFiles();
          await _keepShared(joined);
        },
      );
      if (shared case final shared?) await _goOver(peer.pairing, shared);
      try {
        await others?.take(all!, peer.pairing, isScannerIn: shared != null);
      } catch (_) {
        await _leave(peer.pairing);
        rethrow;
      }
      if (old != null && shared != null) await _leave(old);
    } on _Declined {
      return declinedTrouble;
    } catch (e, stack) {
      final trouble = _wordsFor(e, stack, isPairing: true);
      // Nothing else helps then: the network that the phone may need to be allowed was there.
      return isUsed && trouble != oldCodeTrouble ? (text: trouble.text, fix: Fix.newCode) : trouble;
    } finally {
      _isPairing = false;
    }
    unawaited(sync());
    return null;
  }

  /// Which of them is this ledger: the one that is here already, or the first if there is none here
  /// yet. Null if they are all [others]. A Mac that waits for a ledger gets this one.
  Future<Welcome?> _choose(Welcomes welcomes) async {
    final ledgers = welcomes.ledgers, known = _ledgerId, others = this.others;
    if (ledgers.isEmpty) throw const NotGiven();
    final same = ledgers.where((welcome) => known != null && welcome.ledgerId == known);
    if (same.firstOrNull case final same?) return same;
    if (others == null) return ledgers.first;
    if (ledgers.first.ledgerId == null) return ledgers.first;
    if (_hasContent) return null;
    final elsewhere = await others.known(ledgers);
    return ledgers.where((welcome) => !elsewhere.contains(welcome)).firstOrNull;
  }

  Future<void> _keepShared(SharedLedger shared) =>
      secrets.write(_sharedName, jsonEncode({'key': shared.key, 'ledger': shared.ledgerId}));

  /// Syncs over [pairing] from now on.
  Future<void> _goOver(LanPairing pairing, SharedLedger shared) async {
    // One that began here and is still empty is now the one that comes from the Mac.
    if (_beganHere && !_hasContent) _hasLedger = false;
    _beganHere = false;
    final LanPairing(:hostId, :peerId, :fingerprint, :endpoint) = pairing;
    await secrets.write(
      _pairingName,
      jsonEncode({
        'host': hostId,
        'peer': peerId,
        'fingerprint': fingerprint,
        'endpoint': endpoint?.toString(),
      }),
    );
    _shared = shared;
    _ledgerId = shared.ledgerId;
    _pairing = pairing;
    _wayTrouble = null;
    _syncTrouble = null;
    _isAway = false;
    _isRemoved = false;
    _saveState();
    _tries.clear();
  }

  /// Makes this the ledger of [welcome], which another one scanned the code of.
  Future<void> join(Welcome welcome, LanPairing pairing) async {
    final old = _pairing;
    while (_syncing != null) {
      await _syncing;
    }
    final joined = await _link.change(JoinShared(files, welcome.text));
    await _keepShared(joined);
    await _goOver(pairing, joined);
    if (old != null) await _leave(old);
    unawaited(sync());
  }

  /// Gets the same ledger over another [pairing] from now on, because the Mac may list this phone
  /// twice, and the person removes one of them.
  Future<void> moveTo(LanPairing pairing) async {
    final old = _pairing, shared = _shared;
    if (shared == null || old?.peerId == pairing.peerId) return;
    while (_syncing != null) {
      await _syncing;
    }
    await _goOver(pairing, shared);
    if (old != null) await _leave(old);
    unawaited(sync());
  }

  /// Opens a connection to what the Mac shares of this ledger. Throws [NotGiven] if this phone may
  /// not have it any more. [use] gets the key that the Mac has now.
  Future<T> _connected<T>(
    LanPairing pairing,
    SharedLedger shared,
    Future<T> Function(SendPort store, SharedLedger shared, DateTime clock) use, {
    String? syncedAs,
  }) async {
    final sodium = await SodiumInit.init(), vault = VaultKey.parse(sodium, shared.key).vault;
    return WifiPeer(_stores, pairing).connected(sodium, (welcomes, storeOf) async {
      if (_isClosed) throw const _Closed();
      others?.heard(welcomes, pairing);
      final welcome = welcomes.of(vault);
      if (welcome == null) throw const NotGiven();
      final now = await _follow(welcome, shared);
      if (_isClosed) throw const _Closed();
      final done = lend(storeOf(vault), (port) => use(port, now, welcome.now));
      _using = done.then((_) {}, onError: (_) {});
      return done;
    }, syncedAs: syncedAs);
  }

  /// Goes on with the key that the Mac has now. It is another one after a device was shut out. The
  /// next sync with it sends everything again that the Mac lacks.
  Future<SharedLedger> _follow(Welcome welcome, SharedLedger shared) async {
    if (welcome.key.text == shared.key) return shared;
    final now = SharedLedger(key: welcome.key.text, ledgerId: shared.ledgerId);
    // A code that is being scanned says more.
    if (_isPairing || !identical(_shared, shared)) return now;
    await _keepShared(now);
    if (!identical(_shared, shared)) return now;
    _shared = now;
    // Bank files that only this phone had may have been on their way.
    _owesFiles = true;
    _saveState();
    _tries.clear();
    return now;
  }

  /// Asks the system for the local network again, or finds that only its settings can allow it.
  Future<Trouble?> allowNetwork() async {
    final access = await _stores.localNetworkAccess(request: true);
    if (access == LanAccess.granted) {
      unawaited(sync());
      return null;
    }
    return wordsFor(LanPermissionDenied(blocked: access == LanAccess.blocked), isPairing: false);
  }

  // ---- Syncing

  void _syncSoon() {
    if (!_isClosed) _soon ??= Timer(wait, () => unawaited(sync()));
  }

  /// While the app is out of sight there is nothing to sync for.
  void pause() {
    _regular?.cancel();
    _regular = null;
    // What was just added goes now, because later may not come.
    if (_soon != null) unawaited(sync());
  }

  void resume() {
    if (_isClosed || _changes == null) return;
    _tries.clear();
    _regular ??= Timer.periodic(every, (_) => unawaited(sync()));
    unawaited(sync());
  }

  /// Syncs now, or once more after the sync that is running. It never throws: see [isAway] and
  /// [trouble].
  Future<void> sync() {
    _soon?.cancel();
    _soon = null;
    if (_isClosed || !isPaired || _isRemoved) return Future.value();
    if (_syncing case final syncing?) {
      _again = true;
      return syncing;
    }
    if (_isPairing) return Future.value();
    final syncing = _syncing = _syncAll();
    _tell();
    return syncing;
  }

  Future<void> _syncAll() async {
    do {
      _again = false;
      await _syncOnce(_shared!, _pairing!);
      await _countFiles();
    } while (_again && !_isAway && !_isRemoved && !_isClosed && !_isPairing);
    _syncing = null;
    _tell();
    if (_canFetch) _fetching ??= _moveFiles().whenComplete(() => _fetching = null);
  }

  Future<void> _syncOnce(SharedLedger shared, LanPairing pairing) async {
    try {
      final name = cleanDeviceName(await deviceName() ?? '') ?? 'Phone';
      final news = await _connected(pairing, shared, (port, shared, clock) async {
        final news = await _link.change(SyncWithHost(files, shared, port, clock: clock));
        // The Mac shouldn't be told that it is done.
        if (!news.isWhole) throw _Unfinished(news);
        return news;
      }, syncedAs: name);
      _take(news);
    } on _Unfinished catch (e) {
      _take(e.news);
    } on _Closed {
      // The next time it is open.
    } catch (e, stack) {
      final isAway = isNormal(e);
      _isAway = isAway;
      if (e is LanAccessRevoked) _isRemoved = true;
      // What was wrong with the last sync may still be.
      _wayTrouble = isAway ? null : _wordsFor(e, stack, isPairing: false);
      _saveState();
    }
  }

  void _take(PhoneNews news) {
    _isAway = false;
    _unfinished = news.isWhole ? 0 : _unfinished + 1;
    if (news.isWhole || news.received > 0) _hasLedger = true;
    if (news.isWhole) _lastSync = DateTime.now();
    _wayTrouble = null;
    _syncTrouble = switch (news.trouble) {
      final text? => (text: text, fix: news.needsCode ? Fix.scan : null),
      null when _unfinished >= 3 => unfinishedTrouble,
      null => null,
    };
    _saveState();
  }

  Trouble _wordsFor(Object error, StackTrace stack, {required bool isPairing}) {
    if (error is LedgerTrouble) {
      logDetails(error);
    } else if (!isExpected(error)) {
      logDetails(LedgerTrouble.bug(error, stack));
    }
    return wordsFor(error, isPairing: isPairing);
  }

  // ---- Bank files

  /// Gets a bank file from the Mac, unless it is here. Null if it is here now.
  Future<Trouble?> fetchFile(String fileId) async {
    final shared = _shared, pairing = _pairing;
    if (shared == null || pairing == null || _isRemoved) return noFileTrouble;
    try {
      final isHere = await _connected(
        pairing,
        shared,
        (port, shared, _) => _link.change(FetchFile(fileId, shared, port)),
      );
      await _countFiles();
      _tell();
      return isHere ? null : noFileTrouble;
    } catch (e, stack) {
      return _wordsFor(e, stack, isPairing: false);
    }
  }

  /// Not while the app is out of sight, and only if the last sync found the Mac.
  bool get _canFetch =>
      !_isClosed && !_isPairing && !_isAway && _regular != null && isPaired && trouble == null;

  Iterable<String> get _nextFiles =>
      _bankFiles?.missing.where((id) => (_tries[id] ?? 0) < _mostTries) ?? const [];

  Future<void> _countFiles() async {
    if (_isClosed) return;
    try {
      _bankFiles = await _link.ask(const FilesHereQuery());
    } on LedgerTrouble catch (trouble) {
      logDetails(trouble);
    }
  }

  Future<void> _moveFiles() async {
    if (_owesFiles) await _sendFiles();
    await _fetchFiles();
  }

  /// Gives the Mac the bank files that it lacks. What doesn't go over now is left to the next sync.
  Future<void> _sendFiles() async {
    while (_canFetch && _owesFiles) {
      final shared = _shared!, times = _owedTimes;
      try {
        final isDone = await _connected(
          _pairing!,
          shared,
          (port, shared, _) => _link.change(SendFiles(shared, port, most: _filesAtOnce)),
        );
        // The sync after they are saved goes on with it.
        if (isDone && _adding > 0) return;
        // Not if there is a new key or a new file since, of which nothing has been sent.
        if (isDone && identical(shared, _shared) && times == _owedTimes) _owesFiles = false;
      } catch (e, stack) {
        if (!_isClosed && !isNormal(e)) _wordsFor(e, stack, isPairing: false);
        return;
      }
      _saveState();
      _tell();
    }
  }

  /// Gets the bank files that aren't here, each once. It doesn't hold up a sync, and whatever goes
  /// wrong is left to the next one.
  Future<void> _fetchFiles() async {
    final tried = <String>{};
    while (_canFetch) {
      final next = [..._nextFiles.where((id) => !tried.contains(id)).take(_filesAtOnce)];
      if (next.isEmpty) return;
      final shared = _shared!;
      try {
        await _connected(
          _pairing!,
          shared,
          (port, shared, _) => _link.change(FetchFiles(next, shared, port)),
        );
      } catch (e, stack) {
        // The Mac is gone, which says nothing about the files.
        if (_isClosed || isNormal(e)) return;
        _wordsFor(e, stack, isPairing: false);
        // Such as a full disk, which would only fail again. Whatever isn't from the ledger was on the
        // way to the Mac, so it says nothing about the files either, and the next sync goes on.
        if (e is LedgerTrouble) {
          for (final id in next) {
            _tries[id] = _mostTries;
          }
        }
        return;
      }
      tried.addAll(next);
      await _countFiles();
      final missing = {...?_bankFiles?.missing};
      for (final id in next.where(missing.contains)) {
        _tries[id] = (_tries[id] ?? 0) + 1;
      }
      _tell();
    }
  }

  // ---- What is remembered

  File get _state => _stateIn(files);
  static File _stateIn(JoinedFiles files) => File(p.join(files.folder, 'phone.json'));

  /// How it went the last time with a ledger that isn't open.
  static ({DateTime? lastSync, bool hasTrouble, bool isOwn}) stateIn(JoinedFiles files) {
    try {
      final saved = jsonDecode(_stateIn(files).readAsStringSync());
      if (saved case {'lastSync': final int? at, 'isRemoved': final bool isRemoved}) {
        return (
          lastSync: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
          hasTrouble: isRemoved,
          isOwn: saved['beganHere'] == true,
        );
      }
    } on FileSystemException {
      // Never synced.
    } on FormatException {
      // The next sync writes it again.
    }
    return (lastSync: null, hasTrouble: false, isOwn: false);
  }

  void _readState() {
    try {
      final saved = jsonDecode(_state.readAsStringSync());
      if (saved case {'lastSync': final int? at, 'isRemoved': final bool isRemoved}) {
        _lastSync = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
        _isRemoved = isRemoved;
        // These aren't there if an older version wrote it.
        _owesFiles = saved['owesFiles'] == true;
        _beganHere = saved['beganHere'] == true;
        _lastBackup = switch (saved['lastBackup']) {
          final int at => DateTime.fromMillisecondsSinceEpoch(at),
          _ => null,
        };
      }
    } on FileSystemException {
      // Never synced.
    } on FormatException {
      // The next sync writes it again.
    }
  }

  void _saveState() {
    try {
      _state.writeAsStringSync(
        jsonEncode({
          'lastSync': _lastSync?.millisecondsSinceEpoch,
          'isRemoved': _isRemoved,
          'owesFiles': _owesFiles,
          'beganHere': _beganHere,
          'lastBackup': _lastBackup?.millisecondsSinceEpoch,
        }),
      );
    } on FileSystemException {
      // The disk is full, so nothing new is saved in the ledger either.
    }
  }

  void _tell() {
    if (!_isClosed) notifyListeners();
  }

  /// When everything is here that the Mac has now, or that can't be reached.
  Future<void> get settled async {
    while (!_isClosed && (_syncing ?? _fetching) != null) {
      await (_syncing ?? _fetching);
    }
  }

  /// Call it before the ledger is closed. It doesn't wait for a Mac that doesn't answer.
  Future<void> close() => _closing ??= _close();
  Future<void>? _closing;

  Future<void> _close() async {
    _isClosed = true;
    _soon?.cancel();
    _regular?.cancel();
    await _changes?.cancel();
    await _using;
    await _link.change(const CloseJoined());
    dispose();
  }
}

/// The person doesn't want the ledger of this phone on that Mac.
class _Declined implements Exception {
  const _Declined();
}

/// The ledger was closed before the Mac answered.
class _Closed implements Exception {
  const _Closed();
}

class _Unfinished implements Exception {
  const _Unfinished(this.news);
  final PhoneNews news;
}
