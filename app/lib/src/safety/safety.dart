import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:views/views.dart' show LedgerTrouble;

import '../ledger/device_secrets.dart';
import 'device_check.dart';

/// Where [Safety] keeps what the person chose, on this device only.
abstract interface class SafetyStore {
  /// Null if there is nothing yet. Throws if it isn't known.
  Future<String?> read();
  Future<void> write(String kept);
}

/// Beside the keys of the ledgers. If the system doesn't give this, it doesn't give those either, so
/// nobody gets past the lock that way.
class KeychainSafetyStore implements SafetyStore {
  const KeychainSafetyStore(this.service);

  /// The one that the ledgers have too, which a computer has to look up first.
  final Future<String> Function() service;

  static const _name = 'safety', _what = 'whether to lock the app';

  @override
  Future<String?> read() async =>
      DeviceSecrets(await service()).read(_name, orElse: 'didn’t give the app $_what.');
  @override
  Future<void> write(String kept) async =>
      DeviceSecrets(await service()).write(_name, kept, orElse: 'didn’t take $_what.');
}

/// Who may see what on this device: whether amounts are hidden, and whether the app locks itself.
///
/// None of it is in the ledger, because that goes to other devices.
///
/// **The lock keeps people out, and no programs.** The key of the ledger is in the Keychain either way,
/// and the ledger stays open behind the lock.
class Safety extends ChangeNotifier {
  Safety({required this.check, this._store, this.now = DateTime.now});

  /// For tests, and for a ledger to try things with. It forgets everything when the app closes.
  Safety.passing({DeviceCheck? check}) : this(check: check ?? PretendedCheck());

  final DeviceCheck check;
  final SafetyStore? _store;

  /// The clock, which tests set.
  final DateTime Function() now;

  /// Whether the lock can be turned on, because the device could ask who it is. See [findOut].
  bool get canLock => _canLock;
  bool _canLock = false;

  /// The person can have set a passcode since the last time.
  Future<void> findOut() async {
    final could = _canLock;
    _canLock = await check.isPossible;
    if (_canLock != could) notifyListeners();
  }

  static Safety of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SafetyScope>()?.notifier ?? _none;

  /// The same, and the widget is built again when something changes.
  static Safety watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SafetyScope>()?.notifier ?? _none;

  /// For a part of the app that a test shows by itself.
  static final _none = Safety.passing();

  /// Whether it is known what the person chose. Until then nothing may be seen.
  bool get isKnown => _isKnown || _store == null;
  bool _isKnown = false;

  /// Reads what was kept. It never throws: whatever isn't known is as if the person wanted it safe.
  Future<void> load() => _loading ??= _load();
  Future<void>? _loading;

  Future<void> _load() async {
    _canLock = await check.isPossible;
    if (_store == null) return notifyListeners();
    try {
      final kept = await _store.read();
      final all = kept == null ? const <String, Object?>{} : jsonDecode(kept) as Map;
      _hidesAmounts = all[_hidesAmountsKey] == true;
      _locks = all[_locksKey] == true;
      _wasOffered = all[_wasOfferedKey] == true;
    } catch (_) {
      _hidesAmounts = true;
      _locks = _canLock;
      // Otherwise it would be written over what couldn't be read.
      _wasOffered = true;
    }
    _isKnown = true;
    _isLocked = _locks;
    notifyListeners();
  }

  static const _hidesAmountsKey = 'hidesAmounts',
      _locksKey = 'locks',
      _wasOfferedKey = 'wasOffered';

  /// It counts as yes until that is known, so that none is in sight for a moment when the app opens.
  bool get hidesAmounts => _hidesAmounts || !isKnown;
  bool _hidesAmounts = false;
  set hidesAmounts(bool hides) {
    if (hides == _hidesAmounts) return;
    _hidesAmounts = hides;
    _onChange();
  }

  /// Whether the app locks itself while nobody uses it.
  bool get locks => _locks;
  bool _locks = false;

  /// Whether the app may ask by itself if the person wants that. It does so only once.
  bool get mayOffer => _store != null && _isKnown && _canLock && !_locks && !_wasOffered;
  bool _wasOffered = false;
  void onOffered() {
    if (_wasOffered) return;
    _wasOffered = true;
    _onChange();
  }

  /// Turns the lock on or off if the device says that it is the person. So nobody can turn it on who
  /// couldn't open it afterwards. Throws a [LedgerTrouble] if it can't be kept.
  Future<Checked> setLocks(bool locks) async {
    if (locks == _locks) return Checked.yes;
    final checked = await ask(
      locks ? 'lock Pursefolk while you’re away' : 'stop locking Pursefolk',
    );
    // Without a passcode the lock would keep nobody out.
    if (checked == Checked.no || locks && checked != Checked.yes) return checked;
    final (locksBefore, offeredBefore) = (_locks, _wasOffered);
    _locks = locks;
    _wasOffered = true;
    notifyListeners();
    try {
      await _keep();
    } catch (_) {
      // Otherwise the person would count on a lock that is gone the next time.
      _locks = locksBefore;
      _wasOffered = offeredBefore;
      notifyListeners();
      rethrow;
    }
    return Checked.yes;
  }

  /// Whether nothing may be seen until [unlock].
  bool get isLocked => _isLocked || !isKnown;
  bool _isLocked = false;

  void lock() {
    if (!_locks || _isLocked) return;
    _isLocked = true;
    notifyListeners();
  }

  /// Opens the lock, also if the device can't tell any more who it is: then it has no passcode itself.
  Future<Checked> unlock() async {
    final checked = await ask('open Pursefolk');
    if (checked != Checked.no && _isLocked) {
      _isLocked = false;
      notifyListeners();
    }
    return checked;
  }

  /// Whether the system asks the person now. Its question can put the app into the background.
  bool get isAsking => _asking != null;
  Future<Checked>? _asking;

  /// When somebody last showed that it is them.
  DateTime? get shownAt => _shownAt;
  DateTime? _shownAt;

  Future<Checked> ask(String reason) async {
    // Two questions at once would only confuse, and some systems refuse the second.
    if (_asking != null) return Checked.no;
    try {
      final checked = await (_asking = check.ask(reason));
      if (checked == Checked.yes) _shownAt = now();
      return checked;
    } finally {
      _asking = null;
    }
  }

  void _onChange() {
    notifyListeners();
    // What is on screen is right until the app closes, also if it can't be kept.
    _keep().ignore();
  }

  Future<void> _last = Future.value();

  /// One after the other, so that the newest is the one that stays.
  Future<void> _keep() {
    final store = _store;
    if (store == null) return Future.value();
    final kept = jsonEncode({
      _hidesAmountsKey: _hidesAmounts,
      _locksKey: _locks,
      _wasOfferedKey: _wasOffered,
    });
    return _last = _last.catchError((_) {}).then((_) => store.write(kept));
  }
}

/// Where [Safety.of] finds it.
class SafetyScope extends InheritedNotifier<Safety> {
  const SafetyScope(Safety safety, {required super.child, super.key}) : super(notifier: safety);
}
