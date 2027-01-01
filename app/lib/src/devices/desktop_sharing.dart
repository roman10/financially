import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

import '../parts/this_device.dart';
import '../shell/toasts.dart';
import 'desktop_host.dart';
import 'sharing.dart';

/// Shares the ledger that is open with phones over the local network, from this Mac.
///
/// The ledger's own isolate does the syncing, with sealed files in a folder, and [DesktopHost] lets phones
/// reach that folder. Until the person asks for the first code nothing is shared.
class DesktopSharing extends ChangeNotifier implements Sharing {
  DesktopSharing(
    this._link, {
    required this.host,
    required this.place,
    this.shareOther,
    this.syncOther,
    this.wait = const Duration(seconds: 1),
    this.showsCodes = const Duration(minutes: 5),
    this.looksForNetwork = const Duration(seconds: 2),
  });

  final LedgerLink _link;
  final DesktopHost host;
  final SharedPlace place;

  /// Begins to share the ledger with this id, which isn't open, if it isn't shared yet. Null if there
  /// are no others.
  final Future<void> Function(String id)? shareOther;

  /// Syncs the ledger with this id, which isn't open. See [DesktopHost.sync].
  final Future<void> Function(String id)? syncOther;

  /// Between a change and the sync after it, so that a few quick ones go together.
  final Duration wait;

  /// How long codes are shown after the person asked for one, until they ask again. A code is as good
  /// as the ledger, so it may not stay on a screen that nobody looks at.
  final Duration showsCodes;

  /// Between two looks whether this Mac is on a network again, while the person waits for a code.
  final Duration looksForNetwork;

  /// A code can be used for two minutes, so the next one comes a little earlier.
  static const _codeLasts = Duration(seconds: 105);

  SharedLedger? _shared;
  StreamSubscription<void>? _changes;
  Timer? _syncTimer, _codeTimer, _lastCodeTimer;
  Future<void>? _syncing;
  bool _isClosed = false, _wantsCode = false, _isAwaiting = false, _isStopping = false;
  bool _keepsOldKey = false, _hasCodeRunOut = false;
  int _filesToCome = 0;

  List<PairedDevice>? _devices;
  Set<String> _offered = const {};

  /// See [DesktopHost.promised].
  Map<String, Set<String>> _promised = const {};
  String? _code, _syncTrouble, _hostTrouble;
  PairedDevice? _joined;
  String? _notJoined;
  bool _isOnNetwork = true;

  @override
  List<PairedDevice>? get devices => _isAwaiting
      // Others are here for other ledgers.
      ? [...?_devices?.where((device) => device.ledgers.contains(place.id))]
      : _devices;
  @override
  String? get code => _code;
  @override
  int? get port => _port;
  int? _port;
  @override
  bool get hasCodeRunOut => _hasCodeRunOut;
  @override
  PairedDevice? get joined => _joined;
  @override
  String? get notJoined => _notJoined;
  @override
  bool get isOnNetwork => _isOnNetwork;
  @override
  bool get isPairing => _wantsCode;
  @override
  bool get isAwaiting => _isAwaiting;
  @override
  int get filesToCome => _filesToCome;
  @override
  bool get keepsOldKey => _keepsOldKey;
  @override
  String? get trouble => _hostTrouble ?? _syncTrouble;

  /// Goes on sharing if the ledger was shared before. Call it once, before anything else changes the
  /// ledger, and wait for it: it only waits for the Keychain, and for the lock on an empty ledger.
  Future<void> start() => _guard(() async {
    host
      ..onPeers = (() => unawaited(_guard(_isAwaiting ? _await : _readDevices)))
      ..onWrite = (id) {
        if (id == place.id) _syncSoon();
      };
    final shared = await place.read();
    if (shared == null) {
      // There can be phones with other ledgers, and this one can be promised to them.
      unawaited(_guard(_serve).then((_) => _keepPromise()));
      return;
    }
    await host.prepare(place);
    if (shared.ledgerId == null) {
      if (!await _link.change(GoOnAwaiting(place.files, shared))) {
        await place.delete();
        await host.forget(place.id);
        unawaited(_guard(_serve));
        return;
      }
      _shared = shared;
      _isAwaiting = _wantsCode = true;
      unawaited(_guard(_await));
      return;
    }
    _shared = shared;
    // The first change after opening. If it can't be done, the sync says why.
    _link.change(OpenShared(place.files)).ignore();
    // Working through the ledger would hold up the first screen.
    _syncSoon();
    unawaited(_guard(_serve));
  });

  /// Lets phones connect again if that failed, or if this Mac has moved to another network.
  Future<void> refresh() => _guard(() async {
    if (_isAwaiting) return _await();
    await _serve();
  });

  Future<void> _serve() async {
    if (_isClosed) return;
    if (_shared case final shared?) {
      _listen();
      await host.put(place, shared, isOpen: true);
    }
    await host.serve();
    await _readDevices();
  }

  void _listen() {
    if (!_isClosed) _changes ??= _link.changed.listen((_) => _syncSoon());
  }

  Future<void> _readDevices() async {
    final before = _devices, now = await host.devices();
    _promised = await host.promised();
    _devices = now;
    // One can have used the last code just before it ran out.
    if ((_code != null || _hasCodeRunOut) && before != null && !_isAwaiting) {
      final known = {for (final device in before) device.id};
      final joined = now.where((device) => !known.contains(device.id)).firstOrNull;
      if (joined != null) {
        hideCode();
        _joined = joined;
      }
    }
    if (_joined case final joined?) {
      // It is told of the pairing first, and can still find that it can't have the ledger.
      _joined = now.where((device) => device.id == joined.id).firstOrNull;
      if (_joined == null && joined.lastSync == null) _notJoined = joined.name;
    }
    _tell();
  }

  // ---- Getting the ledger from a phone

  @override
  Future<void> getLedger() async {
    if (!_wantsCode) _isOnNetwork = true;
    _isAwaiting = _wantsCode = true;
    _countAnew();
    _tell();
    await _guard(() async {
      // If it waits already, a phone may be there, so the ledger has to stay locked.
      if (_shared == null || _shared!.ledgerId != null) {
        try {
          await _share();
        } catch (_) {
          _isAwaiting = false;
          await _link.change(StopAwaiting(place.files));
          rethrow;
        }
      }
      await _await();
    });
  }

  /// Shows a code until a phone is there, and again if that one goes away without having said yes, but
  /// none after they have run out.
  Future<void> _await() async {
    if (!_isAwaiting || _isStopping) return;
    await _serve();
    if (devices!.isEmpty) {
      _wantsCode = true;
      _offered = {place.id};
      if (_code == null && !_hasCodeRunOut) await _renewCode();
      return;
    }
    _codeTimer?.cancel();
    _code = null;
    _tell();
    // It may have been the end of the phone's sync.
    unawaited(_sync());
  }

  Future<void> _receive(SharedLedger shared) async {
    if (_isStopping) return;
    // Until the phone has said that all of it is there, everything stays sealed.
    if (!(devices?.any((device) => device.lastSync != null) ?? false)) return;
    final (:ledgerId, :trouble) = await _link.change(ReceiveLedger(place.files, shared));
    _syncTrouble = trouble;
    if (ledgerId == null) return;
    final whole = _shared = SharedLedger(key: shared.key, ledgerId: ledgerId);
    _isAwaiting = _wantsCode = false;
    _countAnew();
    await place.write(whole);
    await host.put(place, whole, isOpen: true);
    // The bank files come next.
    _syncSoon();
  }

  @override
  Future<void> stopAwaiting() async {
    if (!_isAwaiting || _isStopping) return;
    _isStopping = true;
    _wantsCode = false;
    _codeTimer?.cancel();
    _countAnew();
    _code = null;
    _tell();
    await _syncing;
    // It may just have arrived.
    if (_shared case final shared? when _isAwaiting) await _guard(() => _stopAwaiting(shared));
    _isStopping = false;
  }

  Future<void> _stopAwaiting(SharedLedger shared) async {
    await _changes?.cancel();
    _changes = null;
    await host.forget(place.id);
    await place.delete();
    await _link.change(StopAwaiting(place.files, started: shared));
    _shared = null;
    _syncTrouble = null;
    _isAwaiting = false;
    await _serve();
  }

  // ---- Syncing

  void _syncSoon() {
    if (!_isClosed) _syncTimer ??= Timer(wait, () => unawaited(_sync()));
  }

  Future<void> _sync() async {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (_syncing != null) return _syncSoon();
    if (_isClosed) return;
    if (_shared case final shared?) {
      final syncing = _syncing = _syncOnce(shared);
      await syncing;
      _syncing = null;
    }
    await _keepPromise();
  }

  Future<void>? _keeping;

  /// Gives this ledger to the phones that it was promised to when it was made, if there is something
  /// in it by now. If that fails, the next change tries again.
  Future<void> _keepPromise() async {
    if (_isAwaiting || _keeping != null || !_promised.containsKey(place.id)) return;
    final keeping = _keeping = _guard(() async {
      if ((await _link.ask(const ShellQuery())).isEmpty) return _listen();
      _listen();
      await _share();
      await host.serve();
      // A phone that connects gets everything at once.
      await (_isClosed ? _syncOnce(_shared!) : _sync());
      await host.keepPromise(place.id);
      await _readDevices();
    });
    await keeping;
    _keeping = null;
  }

  Future<void> _syncOnce(SharedLedger shared, {bool evenIfMissing = false}) async {
    try {
      if (_isAwaiting) {
        await _receive(shared);
      } else {
        final (now, news) = await host.sync(_link, place, shared, evenIfMissing: evenIfMissing);
        _shared = now;
        _syncTrouble = news.trouble;
        _filesToCome = await _link.ask(const FilesToComeQuery());
        // One that was noted during a whole sync is replaced by the next.
        _keepsOldKey = !news.isWhole && await place.hasOldKey();
      }
    } catch (e, stack) {
      // The Keychain can fail too.
      final trouble = LedgerTrouble.from(e, stack);
      logDetails(trouble);
      _syncTrouble = trouble.message;
      _keepsOldKey = !_isAwaiting && await place.hasOldKey().catchError((_) => _keepsOldKey);
    }
    _tell();
  }

  /// Replaces the keys of [ledgers], which a phone has just lost.
  void _renewKeys(Set<String> ledgers) {
    if (ledgers.contains(place.id)) unawaited(_sync());
    for (final id in ledgers) {
      if (id == place.id) continue;
      unawaited(
        Future.sync(() => syncOther?.call(id)).catchError((Object e, StackTrace stack) {
          // It is done when that one is opened.
          logDetails(LedgerTrouble.from(e, stack));
        }),
      );
    }
  }

  @override
  Future<void> replaceKey() => _guard(() async {
    while (_syncing != null) {
      await _syncing;
    }
    final shared = _shared;
    if (shared == null || _isClosed || _isAwaiting) return;
    final syncing = _syncing = _syncOnce(shared, evenIfMissing: true);
    await syncing;
    _syncing = null;
  });

  // ---- Pairing

  @override
  Future<void> showCode([Set<String>? ledgers]) async {
    if (!_wantsCode) _isOnNetwork = true;
    _wantsCode = true;
    _joined = null;
    _notJoined = null;
    _countAnew();
    _tell();
    final offered = ledgers ?? {place.id};
    await _guard(() async {
      // A phone that connects gets everything at once.
      await _shareAll(offered);
      _offered = offered;
      await _renewCode();
    });
  }

  @override
  Future<void> showNewCode() => _isAwaiting ? getLedger() : showCode(_offered);

  Future<void> _shareAll(Set<String> ledgers) async {
    if (ledgers.contains(place.id)) await _share();
    for (final id in ledgers) {
      if (id != place.id) await shareOther?.call(id);
    }
    await _serve();
    if (ledgers.contains(place.id)) await _sync();
  }

  /// Begins to share if that wasn't done yet, or if another ledger has taken the shared one's place.
  Future<void> _share() async =>
      _shared = await host.begin(_link, place, awaitsLedger: _isAwaiting, isOpen: true);

  Future<void> _renewCode() async {
    final made = await host.invite(_offered);
    if (made == null) return;
    final (:code, :port, :isOnNetwork) = made;
    _port = port ?? _port;
    if (!_wantsCode || _hasCodeRunOut || _isClosed) return await host.dropCode();
    // The one before says where this Mac was.
    if (code == null && _code != null) await host.dropCode();
    if (!_wantsCode || _isClosed) return;
    _code = code;
    _isOnNetwork = isOnNetwork;
    _codeTimer?.cancel();
    _codeTimer = Timer(
      code == null ? looksForNetwork : _codeLasts,
      () => unawaited(_guard(_renewCode)),
    );
    if (code == null) return _tell();
    // From the first one, because getting a large ledger ready can take a while.
    _lastCodeTimer ??= Timer(showsCodes, _runOut);
    _tell();
  }

  /// Takes the code back. A phone that has used it stays paired, and while this Mac waits for a ledger
  /// it goes on waiting.
  void _runOut() {
    _codeTimer?.cancel();
    _hasCodeRunOut = true;
    if (_code != null) unawaited(_guard(host.dropCode));
    _code = null;
    _tell();
  }

  /// The next code is the first one again, see [showsCodes].
  void _countAnew() {
    _lastCodeTimer?.cancel();
    _lastCodeTimer = null;
    _hasCodeRunOut = false;
  }

  @override
  void hideCode() {
    if (_isAwaiting) return;
    _wantsCode = false;
    _codeTimer?.cancel();
    _countAnew();
    if (_code != null) unawaited(_guard(host.dropCode));
    _code = null;
    _joined = null;
    _notJoined = null;
    _tell();
  }

  @override
  Set<String> promisedTo(String id) => {
    for (final MapEntry(key: ledger, value: phones) in _promised.entries)
      if (phones.contains(id)) ledger,
  };

  @override
  Future<void> give(String id, Set<String> ledgers) => _guard(() async {
    // First, so that nothing goes to the phone any more that was just taken from it.
    await host.dropPromises(id, but: ledgers);
    // Another change may have kept one meanwhile.
    _promised = await host.promised();
    final now = ledgers.difference(promisedTo(id));
    await _shareAll(now);
    final lost = await host.give(id, now);
    await _readDevices();
    _renewKeys(lost);
  });

  @override
  Future<void> rename(String id, String name) => _guard(() async {
    await host.rename(id, name);
    await _readDevices();
  });

  @override
  Future<void> remove(String id) async {
    // Another phone could then bring a second ledger, and nothing takes two mixed ones apart.
    if (_isAwaiting) return;
    await _guard(() async {
      // First, so that it isn't taken for one that gave up.
      if (_joined?.id == id) _joined = null;
      final lost = await host.remove(id);
      await host.dropPromises(id);
      await _readDevices();
      _renewKeys(lost);
    });
  }

  // ----

  Future<void> _guard(Future<void> Function() body) async {
    try {
      await body();
      _hostTrouble = null;
    } on LedgerTrouble catch (trouble) {
      logDetails(trouble);
      _hostTrouble = trouble.message;
    } catch (e, stack) {
      logDetails(LedgerTrouble.bug(e, stack));
      _hostTrouble =
          'Phones can’t connect to this ${ThisDevice.name} now. Check that it is on your network, and '
          'that ${ThisDevice.letsPhonesIn}.';
    }
    if (_hostTrouble != null) {
      _codeTimer?.cancel();
      _code = null;
      _wantsCode = false;
      // While it waits, codes come back by themselves, and that mustn't give them more time.
      if (!_isAwaiting) _countAnew();
    }
    _tell();
  }

  void _tell() {
    if (!_isClosed) notifyListeners();
  }

  /// Call it before the ledger is closed. Changes that haven't been synced yet still are, because
  /// this ledger may not be opened again for a long time. Phones still reach it through [host].
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    var isBehind = _syncTimer != null;
    _syncTimer?.cancel();
    _codeTimer?.cancel();
    _lastCodeTimer?.cancel();
    await _changes?.cancel();
    host
      ..onPeers = null
      ..onWrite = null;
    await _syncing;
    await _keeping;
    if (isBehind && _promised.containsKey(place.id)) {
      // It was filled just now.
      await _keepPromise();
      isBehind = _shared != null;
    }
    if (_shared case final shared? when isBehind && !_isAwaiting) await _syncOnce(shared);
    dispose();
  }
}
