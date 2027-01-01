import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:prices/sources.dart';
import 'package:views/views.dart';

import '../ledger/key_store.dart';
import '../ledger/ledger_model.dart';
import '../shell/toasts.dart';

/// Fetches the prices that the ledger could use, without anybody having to ask. Get it with
/// `App.of(context).prices`.
///
/// It looks again after each change, because a new currency can have come in, and once a day. What a
/// source is told is only what things are called. Nothing else in the app goes online: phones are reached over the local network.
class PriceUpdates extends ChangeNotifier {
  /// Without a [web] it never fetches anything, as in tests.
  PriceUpdates(this._ledger, this._toasts, {required this._today, required this._keys, this._web}) {
    _changes = _ledger.changed.listen((_) => unawaited(update()));
  }
  final LedgerModel _ledger;
  final Toasts _toasts;
  final Day Function() _today;
  final SourceKeys _keys;
  final Web? _web;
  late final StreamSubscription<void> _changes;

  final _known = <String, String>{};

  /// The [Wanted.key] of what is asked for again only after a pause. Everything else goes on.
  final _waiting = <String>{};
  Timer? _timer, _daily;
  bool _isRunning = false, _isClosed = false;

  /// Whether to look once more, and then also for what was tried today. Null if not.
  bool? _next;

  /// A source that was asked too much at once answers again after this. It gets longer while nothing
  /// is answered, such as when the Mac is offline.
  static const _shortest = Duration(seconds: 65), _longest = Duration(hours: 1);
  Duration _pause = _shortest;

  bool get isRunning => _isRunning;

  /// Whether there is a key for the source with this id.
  bool hasKey(String sourceId) => _known.containsKey(sourceId);

  /// Null if the app isn't online.
  ValueGuide<HdbFlat>? get flats => switch (_web) {
    final web? => HdbSales(web),
    null => null,
  };

  /// Finds the keys, and fetches what is missing.
  Future<void> start() async {
    for (final source in keyedSources) {
      try {
        if (await _keys.read(source.id) case final key?) _known[source.id] = key;
      } on LedgerTrouble catch (trouble) {
        // Everything but these prices still works, so nobody has to do something about it now.
        logDetails(trouble);
      }
    }
    if (_isClosed) return;
    notifyListeners();
    // For an app that stays open overnight. It asks for nothing twice on one day.
    if (_web != null) _daily = Timer.periodic(_longest, (_) => unawaited(update()));
    await update();
  }

  /// Keeps a key for [source], or takes it away if [key] is empty. Says whether that worked.
  Future<bool> setKey(KeyedSource source, String key) async {
    final given = key.trim();
    if (given.contains(RegExp(r'\s'))) {
      _toasts.trouble(const LedgerTrouble('A key has no spaces in it. Copy it again.'));
      return false;
    }
    try {
      await _keys.write(source.id, given.isEmpty ? null : given);
    } on LedgerTrouble catch (trouble) {
      _toasts.trouble(trouble);
      return false;
    }
    given.isEmpty ? _known.remove(source.id) : _known[source.id] = given;
    _toasts.show(
      given.isEmpty ? '${source.name} isn’t asked any more' : 'The key for ${source.name} is saved',
    );
    if (!_isClosed) notifyListeners();
    // What it refused with another key is worth another try.
    unawaited(update(isAgain: true));
    return true;
  }

  /// Fetches what is missing. With [isAgain], also what was tried today already.
  Future<void> update({bool isAgain = false}) async {
    final web = _web;
    if (web == null || _isClosed) return;
    if (_isRunning) {
      _next = isAgain || (_next ?? false);
      return;
    }
    _isRunning = true;
    notifyListeners();
    try {
      for (bool? now = isAgain; now != null && !_isClosed; now = _next) {
        _next = null;
        await _fetch(web, isAgain: now);
      }
    } on LedgerTrouble catch (trouble) {
      // The next change or the next day tries again.
      logDetails(trouble);
    } finally {
      _isRunning = false;
      if (!_isClosed) notifyListeners();
    }
  }

  Future<void> _fetch(Web web, {required bool isAgain}) async {
    final today = _today();
    final wanted = await _ledger.ask(
      WantedPricesQuery(today: today, sources: _known.keys.toSet(), isAgain: isAgain),
    );
    if (isAgain) _waiting.clear();
    wanted.removeWhere((one) => _waiting.contains(one.key));
    if (wanted.isEmpty || _isClosed) return;
    final rates = _RatesWeb(web, isOn: () => _ledger.ask(const FetchesRatesQuery()));
    final fetched = await PriceFetcher([
      Frankfurter(rates),
      CurrencyApi(rates),
      for (final source in keyedSources)
        if (_known[source.id] case final key?) source.make(web, key),
    ], onBug: (error, stack) => logDetails(LedgerTrouble.bug(error, stack))).fetch(wanted);
    if (_isClosed) return;
    // Those that were stopped halfway count as never asked for, so that turning them on again gets them.
    if (rates.wasStopped) wanted.removeWhere((one) => one.ref == null);
    final later = [...fetched.later.where(wanted.contains)];
    _waiting.addAll(later.map((one) => one.key));
    if (fetched.prices.isNotEmpty) _pause = _shortest;
    if (later.isNotEmpty) {
      _timer?.cancel();
      _timer = Timer(_pause, () {
        _waiting.clear();
        unawaited(update());
      });
      if (fetched.prices.isEmpty) _pause = _pause * 2 < _longest ? _pause * 2 : _longest;
    }
    await _ledger.change(KeepPrices(wanted, fetched, today: today));
  }

  @override
  void dispose() {
    _isClosed = true;
    _timer?.cancel();
    _daily?.cancel();
    unawaited(_changes.cancel());
    super.dispose();
  }
}

/// Asks for exchange rates only while they are on. Fetching them can take many requests, and none is
/// made any more once a person has turned them off.
class _RatesWeb implements Web {
  _RatesWeb(this._web, {required this._isOn});
  final Web _web;
  final Future<bool> Function() _isOn;

  bool wasStopped = false;

  @override
  Duration get timeout => _web.timeout;
  @override
  int get limit => _web.limit;

  @override
  Future<Object?> json(Uri from, {Map<String, String> headers = const {}}) async {
    if (wasStopped || !await _isOn()) {
      wasStopped = true;
      throw const SourceException('isn’t asked any more.');
    }
    return _web.json(from, headers: headers);
  }
}
