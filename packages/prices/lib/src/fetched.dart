import 'package:ledger/ledger.dart';

import 'asset.dart';
import 'currencies.dart';
import 'price_point.dart';
import 'price_ref.dart';
import 'wanted.dart';

/// The prices that this device has fetched, and how far they go.
///
/// They stay out of the ledger's log of changes: every device can fetch them itself, so they would
/// only make the log long, and what a person can undo is what they did.
///
/// The price of a share is for one as they were on that day. Those that an older version fetched were
/// for one as they are since every split, so they don't count any more and are fetched again.
class FetchedPrices {
  FetchedPrices(this._store);
  final LocalStore _store;

  static const _prices = 'fetched-price', _asked = 'fetched-until', _setting = 'setting';
  static const _rates = 'exchange-rates';

  /// Marks what is about a share in the units of its day.
  static const _ofItsDay = 'ofItsDay';

  /// What was asked for already.
  Map<String, Object?>? _askedFor(Wanted wanted) => switch (_store.get(_asked, wanted.key)) {
    final asked? when wanted.ref == null || asked[_ofItsDay] == true => asked,
    _ => null,
  };

  /// Whether exchange rates are fetched. They are unless a person turned it off on this device.
  bool get isOn => _store.get(_setting, _rates)?['on'] != false;
  set isOn(bool isOn) => _store.put(_setting, {
    _rates: {'on': isOn},
  });

  /// Everything that was fetched, by day. The price of a share only counts while [assets] say that
  /// it is fetched there: after a wrong ticker is put right, on this device or another, or taken
  /// back, what was fetched for it is about something else.
  Iterable<PricePoint> pointsFor(Assets assets) sync* {
    for (final fields in _store.all(_prices).values) {
      if (fields case {'of': final String of, 'ref': final String ref}
          when fields[_ofItsDay] != true || !assets[of].refs.any((one) => '$one' == ref)) {
        continue;
      }
      final {'of': of as String, 'currency': currency as String, 'source': source as String} =
          fields;
      for (final MapEntry(key: day, value: number) in (fields['days'] as Map).entries) {
        yield PricePoint(
          of,
          Decimal.parse(number as String),
          currency,
          Day.parse(day as String),
          origin: PriceOrigin.fetched,
          source: source,
        );
      }
    }
  }

  /// Why the last try failed, by [Wanted.key].
  Map<String, String> get troubles => {
    for (final MapEntry(:key, :value) in _store.all(_asked).entries)
      if (value['trouble'] case final String trouble) key: trouble,
  };

  /// The last day that prices are known until, of all that was asked for. Null before the first.
  Day? get newest => [
    for (final fields in _store.all(_asked).values)
      if (fields['to'] case final String to) Day.parse(to),
  ].fold(null, (a, b) => a == null || b.compareTo(a) > 0 ? b : a);

  /// Those of [all] that still have to be fetched, with only the days that are missing. What was
  /// tried [today] waits until tomorrow, unless [isAgain] or older days are missing now.
  List<Wanted> missingOf(Iterable<Wanted> all, {required Day today, bool isAgain = false}) => [
    for (final wanted in all)
      if (_askedFor(wanted) case final asked)
        if (isAgain || !_isTried(wanted, asked, today))
          // A source can have put old prices right, so asking again gets all of them.
          isAgain && wanted.ref != null ? wanted : _missing(wanted, asked),
  ];

  static bool _isTried(Wanted wanted, Map<String, Object?>? asked, Day today) => switch (asked) {
    {'tried': final String day, 'triedFrom': final String from} =>
      day == today.iso && Day.parse(from).compareTo(wanted.from) <= 0,
    _ => false,
  };

  static Wanted _missing(Wanted wanted, Map<String, Object?>? asked) {
    final Wanted(:of, :currency, :ref, :from, :to) = wanted;
    if (asked case {'from': final String known, 'to': final String until}
        when Day.parse(known).compareTo(from) <= 0) {
      // The last few days again, because sources still correct those.
      final again = Day.parse(until).addDays(-_corrected);
      final start = again.compareTo(from) > 0 ? again : from;
      return ref == null
          ? Wanted.rate(of, currency!, from: start, to: to)
          : Wanted.asset(of, ref, from: start, to: to);
    }
    return wanted;
  }

  /// More than a long weekend.
  static const _corrected = 7;

  /// Keeps what came of asking for [asked].
  void keep(List<Wanted> asked, Fetched fetched, {required Day today}) {
    final refs = {for (final Wanted(:of, :ref) in asked) of: ref};
    final byYear = <String, Map<String, Object?>>{};
    for (final FoundPrice(:of, :number, :currency, :day, :source) in fetched.prices) {
      final ref = refs[of], id = _idOf(of, ref, currency, source, day);
      final saved = byYear[id] ?? _store.get(_prices, id);
      final before = ref == null || saved?[_ofItsDay] == true ? saved : null;
      byYear[id] = {
        'of': of,
        'ref': ?ref?.toString(),
        if (ref != null) _ofItsDay: true,
        'currency': currency,
        'source': source,
        'days': {...?before?['days'] as Map<String, Object?>?, day.iso: '$number'},
      };
    }
    final done = {for (final wanted in fetched.done) wanted.key};
    final later = {for (final wanted in fetched.later) wanted.key};
    _store
      ..put(_prices, byYear)
      ..put(_asked, {
        for (final wanted in asked)
          wanted.key: {
            if (wanted.ref != null) _ofItsDay: true,
            ...?_until(wanted, isDone: done.contains(wanted.key)),
            // What can be asked for again soon doesn't wait until tomorrow.
            if (!later.contains(wanted.key)) ...{
              'tried': today.iso,
              'triedFrom': _triedFrom(wanted, today),
            },
            'trouble': ?fetched.troubles[wanted.key],
          },
      });
  }

  static String _idOf(String of, PriceRef? ref, String currency, String source, Day day) =>
      [of, ?ref, currency, source, day.iso.substring(0, 4)].join(' ');

  /// The first day of all that was tried [today].
  String _triedFrom(Wanted wanted, Day today) => [
    wanted.from.iso,
    if (_askedFor(wanted) case {'from': final String from}) from,
    if (_askedFor(wanted) case {'tried': final String day, 'triedFrom': final String from}
        when day == today.iso)
      from,
  ].reduce((a, b) => a.compareTo(b) < 0 ? a : b);

  Map<String, Object?>? _until(Wanted wanted, {required bool isDone}) {
    final before = _askedFor(wanted);
    final known = switch (before) {
      {'from': final String from, 'to': final String to} => {'from': from, 'to': to},
      _ => null,
    };
    if (!isDone) return known;
    final from = known?['from'];
    return {
      'from': from == null || wanted.from.iso.compareTo(from) < 0 ? wanted.from.iso : from,
      'to': wanted.to.iso,
    };
  }

  /// For an export: the last one of each month, as entries that anybody else can use too.
  List<Price> entriesFor(Assets assets) {
    final kept = <(String, String, String), PricePoint>{};
    for (final point in pointsFor(assets)) {
      final PricePoint(:of, :currency, :day) = point;
      final month = day.iso.substring(0, 7);
      if (kept[(of, currency, month)] case final other? when other.day.compareTo(day) > 0) continue;
      kept[(of, currency, month)] = point;
    }
    return [
      for (final PricePoint(:of, :currency, :number, :day, :source) in kept.values)
        Price(Head(day, meta: {'source': TextValue(source!)}), of, number, currency),
    ]..sort((a, b) => a.day.compareTo(b.day));
  }
}

/// All the prices that would say more about what [ledger] holds: the rate of each currency in it, and
/// the price of what a person chose a source for. [sources] are the ids of those that can be asked.
List<Wanted> wantedFor(
  Ledger ledger, {
  required String mainCurrency,
  required Day today,
  required Set<String> sources,
}) {
  final assets = Assets.of(ledger.entries), firstUse = <String, Day>{};
  for (final BookedTransaction(:day, :postings) in ledger.book.transactions) {
    for (final BookedPosting(:currency, :priceCurrency, :lot) in postings) {
      for (final code in {currency, ?priceCurrency, ?lot?.currency}) {
        firstUse.putIfAbsent(code, () => day);
      }
    }
  }
  // So that what is asked for tells nobody when the ledger starts.
  Day start(Day day) => Day.parse('${day.iso.substring(0, 4)}-01-01');
  final wanted = <Wanted>[
    for (final Asset(:code, :refs) in assets.said)
      if (refs.where((ref) => sources.contains(ref.source)).firstOrNull case final ref?)
        if (firstUse[code] case final day? when day.compareTo(today) <= 0)
          Wanted.asset(code, ref, from: start(day), to: today),
  ];
  for (final price in ledger.entries.whereType<Price>()) {
    if (firstUse[price.currency] case final day?) firstUse.putIfAbsent(price.quote, () => day);
  }
  for (final Wanted(:from, :ref) in wanted) {
    firstUse.putIfAbsent(ref!.currency, () => from);
  }
  return [
    // First, because the others need them.
    if (FetchedPrices(ledger.local).isOn)
      for (final MapEntry(key: code, value: day) in firstUse.entries)
        if (code != mainCurrency && assets.isMoney(code) && isCurrency(code))
          if (day.compareTo(today) <= 0)
            Wanted.rate(code, mainCurrency, from: start(day), to: today),
    ...wanted,
  ];
}
