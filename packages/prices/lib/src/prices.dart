import 'dart:math';

import 'package:ledger/ledger.dart';

import 'asset.dart';
import 'fetched.dart';
import 'price_point.dart';
import 'split_doubt.dart';

/// What one unit of something is worth, with the [steps] that lead there: none if it is the same
/// currency, and two if shares have a price in dollars, for example, and the dollars another.
class Quote {
  const Quote(this.number, this.steps, {required this.isOld});
  final Decimal number;
  final List<PricePoint> steps;

  /// Whether one of the steps is too old, or too new, to say much about that day.
  final bool isOld;

  /// The day of the oldest step. Null if there are none.
  Day? get day => steps.isEmpty
      ? null
      : steps.map((step) => step.day).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
}

/// Everything that is known about what things are worth, and the only place that decides which price
/// counts on a day. The app and `fin` both ask here.
class Prices {
  /// [_points] in the order of the ledger. [_fallback] only counts where [_points] lead nowhere.
  Prices(this._points, {this._fallback = const [], required this.assets, required this._splits});

  /// All that the ledger says, and what this device has fetched. With [among], of what was paid only
  /// that in the transactions that it is true for.
  factory Prices.of(Ledger ledger, {bool Function(String entryId)? among}) {
    final Ledger(:book, :entries, :local) = ledger;
    final assets = Assets.of(entries);
    bool counts(PricePoint point) => among == null || among(point.entryId!);
    return Prices(
      [
        for (final price in entries.whereType<Price>())
          PricePoint(
            price.currency,
            price.number,
            price.quote,
            price.day,
            origin: ledger.fileOfPrice(price.id!) == null
                ? PriceOrigin.entered
                : PriceOrigin.statement,
          ),
        ...tradePrices(book).where(counts),
        ...FetchedPrices(local).pointsFor(assets),
      ],
      fallback: rowPrices(book).where(counts).toList(),
      assets: assets,
      splits: Splits.of(book),
    );
  }

  final Assets assets;
  final List<PricePoint> _points, _fallback;
  final Splits _splits;
  late final _table = _Table(_points, _splits);
  late final _withFallback = _Table([..._points, ..._fallback], _splits);
  final _known = <(String, String, Day), Quote?>{};

  /// What one [unit] was worth in [currency] on a day. Null if nothing leads from one to the other.
  ///
  /// A price from up to that day counts before any from after it. Of several ways to get there, the
  /// one whose oldest price is the newest counts, and then the shortest: what somebody paid in
  /// Singapore dollars years ago says less than today's price in US dollars and today's rate.
  ///
  /// But the newest price that something itself has counts first, in whatever currency, so that one
  /// that a person typed isn't passed over for another from the same day.
  Quote? of(String unit, {required String currency, required Day on}) => unit == currency
      ? Quote(Decimal.one, const [], isOld: false)
      : _known.putIfAbsent(
          (unit, currency, on),
          () =>
              _fromNewest(unit, currency, on) ??
              _find(_table, unit, currency, on) ??
              _find(_withFallback, unit, currency, on),
        );

  /// What an [amount] of [unit] is worth in [currency] on that day. Null if nothing says that.
  Decimal? worthIn(String currency, Decimal amount, String unit, {required Day on}) =>
      switch (of(unit, currency: currency, on: on)?.number) {
        final rate? => amount * rate,
        null => null,
      };

  /// Null for money, whose rates all say the same, and if that way is too old to say much.
  Quote? _fromNewest(String unit, String currency, Day on) {
    if (assets.isMoney(unit)) return null;
    final first = newestOf(unit, on: on);
    if (first == null || first.currency != currency && !assets.isMoney(first.currency)) return null;
    final rest = of(first.currency, currency: currency, on: on);
    if (rest == null || rest.isOld) return null;
    final quote = _quote([first, ...rest.steps], on);
    return quote.isOld ? null : quote;
  }

  /// The newest price of [unit] up to a day in whatever it has one in, or else the first after it.
  PricePoint? newestOf(String unit, {required Day on}) {
    final all = _table.from(unit).map((to) => _table.newest(unit, to, on)).toList();
    if (all.isEmpty) return null;
    return all.reduce((a, b) {
      final younger = _age(a, on) - _age(b, on);
      return younger > 0 || younger == 0 && b.origin.index > a.origin.index ? b : a;
    });
  }

  /// Shares whose trades and prices differ by a share split that the ledger doesn't know, by code.
  late final List<SplitDoubt> splitDoubts = _findSplitDoubts();

  /// How many units there can be after a split for one before it, or the other way round.
  static const _splitTimes = [2, 3, 4, 5, 6, 7, 8, 10, 12, 15, 20, 25, 30, 40, 50, 100];

  /// A price this many days from a trade says what it should have cost, give or take a part.
  static const _daysApart = 4, _mostApart = 0.1;

  List<SplitDoubt> _findSplitDoubts() {
    final trades = <String, List<PricePoint>>{}, others = <(String, String), List<PricePoint>>{};
    for (final point in _points) {
      if (assets[point.of].kind != AssetKind.share || point.number.sign <= 0) continue;
      point.origin == PriceOrigin.trade
          ? (trades[point.of] ??= []).add(point)
          : (others[(point.of, point.currency)] ??= []).add(point);
    }
    return [
      for (final code in trades.keys.toList()..sort())
        ?_splitDoubt(code, trades[code]!, (currency) => others[(code, currency)] ?? const []),
    ];
  }

  SplitDoubt? _splitDoubt(
    String code,
    List<PricePoint> trades,
    List<PricePoint> Function(String currency) pricesIn,
  ) {
    final compared = <(int, PricePoint, PricePoint)>[];
    for (final trade in trades) {
      int apart(PricePoint price) => price.day.start.difference(trade.day.start).inDays.abs();
      PricePoint? nearest;
      for (final price in pricesIn(trade.currency)) {
        if (apart(price) <= (nearest == null ? _daysApart : apart(nearest) - 1)) nearest = price;
      }
      if (nearest == null) continue;
      final price = nearest.inUnitsOf(trade.day, _splits);
      compared.add((_splitBetween(trade, price), trade, price));
    }
    compared.sort((a, b) => a.$2.day.compareTo(b.$2.day));
    // From the split on, everything fits. Before it, a single one that doesn't can be something else,
    // such as what shares had cost before they came from another broker.
    final last = compared.lastIndexWhere((one) => one.$1 != 1);
    if (last < 0) return null;
    final (times, trade, price) = compared[last];
    // Trades from before an earlier split are off by both. Other numbers have another reason, such as
    // shares that somebody could buy below their price.
    final before = compared.take(last + 1);
    final alike = before.where((one) => one.$1 != 1 && one.$1 % times == 0);
    if (alike.length * 2 <= before.length) return null;
    return SplitDoubt(code, times, trade, price);
  }

  /// 1 if there is none.
  static int _splitBetween(PricePoint trade, PricePoint price) {
    final a = double.parse('${trade.number}'), b = double.parse('${price.number}');
    final ratio = max(a, b) / min(a, b);
    double apart(int times) => (ratio / times - 1).abs();
    final nearest = _splitTimes.reduce((a, b) => apart(b) < apart(a) ? b : a);
    return apart(nearest) <= _mostApart ? nearest : 1;
  }

  /// More steps than this mean nothing any more.
  static const _mostSteps = 4;

  Quote? _find(_Table table, String from, String to, Day on) {
    _Way? best;
    // The best way to each thing with one step, then with two, and so on.
    var ways = <String, _Way>{from: const _Way([], 0)};
    for (var count = 1; count <= _mostSteps; count++) {
      final further = <String, _Way>{};
      for (final MapEntry(key: at, value: way) in ways.entries) {
        for (final next in table.from(at)) {
          // Two shares, or money by way of a share, say nothing about each other.
          if (next == from || next != to && !assets.isMoney(next)) continue;
          final point = table.newest(at, next, on);
          final longer = _Way([...way.steps, point], max(way.age, _age(point, on)));
          if (further[next] case final other? when other.age <= longer.age) continue;
          further[next] = longer;
        }
      }
      if (further.remove(to) case final found?) {
        // Each step more has to be worth a day.
        if (best == null || found.age + found.steps.length < best.age + best.steps.length) {
          best = found;
        }
      }
      ways = further;
    }
    return best == null ? null : _quote(best.steps, on);
  }

  Quote _quote(List<PricePoint> steps, Day on) => Quote(
    steps.fold(Decimal.one, (number, step) => number * step.number),
    steps,
    isOld: steps.any((step) {
      final kinds = [assets[step.of].kind, assets[step.currency].kind];
      return _age(step, on) > kinds.map((kind) => kind.goodFor).reduce(max);
    }),
  );

  /// In days. Anything from after the day is older than anything from before it.
  static int _age(PricePoint point, Day on) {
    final days = on.start.difference(point.day.start).inDays;
    return days >= 0 ? days : _after - days;
  }

  static const _after = 1000000;
}

/// Some steps, and the age of the oldest.
class _Way {
  const _Way(this.steps, this.age);
  final List<PricePoint> steps;
  final int age;
}

/// What was paid in the trades of a [book].
Iterable<PricePoint> tradePrices(Book book) sync* {
  final splits = Splits.of(book);
  for (final BookedTransaction(:entry, :day, :postings) in book.transactions) {
    // Nobody paid what the lots in these cost then.
    if (splits.isOne(entry) || eventIn(entry) != null) continue;
    for (final BookedPosting(:number, :currency, :lot, :price, :priceCurrency) in postings) {
      if (price != null && priceCurrency != null) {
        yield PricePoint(
          currency,
          price,
          priceCurrency,
          day,
          origin: PriceOrigin.trade,
          entryId: entry.id,
        );
      }
      // What is sold from a lot says nothing new about what it cost.
      if (lot != null && number.sign > 0) {
        yield PricePoint(
          currency,
          lot.cost,
          lot.currency,
          lot.day,
          origin: PriceOrigin.trade,
          entryId: entry.id,
        );
      }
    }
  }
}

/// What the banks' rows say that amounts in other currencies came to. That counts after everything
/// else, because a bank often takes its fee in the rate.
Iterable<PricePoint> rowPrices(Book book) sync* {
  for (final BookedTransaction(:entry, :day, :postings) in book.transactions) {
    if (entry.head.meta['foreign'] case AmountValue(number: final foreign, currency: final of)
        when !foreign.isZero) {
      final own = postings.where((p) => isOwned(p.account) && p.currency != of).firstOrNull;
      if (own == null) continue;
      final BookedPosting(:number, :currency) = own;
      yield PricePoint(
        of,
        number.abs() / foreign.abs(),
        currency,
        day,
        origin: PriceOrigin.trade,
        entryId: entry.id,
      );
    }
  }
}

/// Whether an account holds what a person owns or owes.
bool isOwned(String account) => account.startsWith('Assets:') || account.startsWith('Liabilities:');

/// Prices from one thing to another, both ways, each list by day.
class _Table {
  _Table(Iterable<PricePoint> points, this._splits) {
    for (final point in points) {
      final PricePoint(:of, :currency, :number, :origin) = point;
      // Units that were a gift cost nothing, but that isn't what they are worth. A share can be worth
      // nothing if somebody says so.
      if (of == currency || number.sign < 0) continue;
      if (number.isZero && origin == PriceOrigin.trade) continue;
      for (final one in [point, if (!number.isZero) point.reversed]) {
        ((_points[one.of] ??= {})[one.currency] ??= []).add(one);
      }
    }
    for (final to in _points.values) {
      to.updateAll((_, points) => _inOrder(points));
    }
  }
  final Splits _splits;
  final _points = <String, Map<String, List<PricePoint>>>{};

  /// Of those on one day, the last one counts: see [PriceOrigin], and then the last one added.
  static List<PricePoint> _inOrder(List<PricePoint> points) {
    final ordered = points.indexed.toList()
      ..sort((a, b) {
        final byDay = a.$2.day.compareTo(b.$2.day);
        if (byDay != 0) return byDay;
        final byOrigin = a.$2.origin.index - b.$2.origin.index;
        return byOrigin != 0 ? byOrigin : a.$1 - b.$1;
      });
    return [for (final (_, point) in ordered) point];
  }

  Iterable<String> from(String unit) => (_points[unit] ?? const {}).keys;

  /// The newest one up to a day, or else the first after it, in the units of that day.
  PricePoint newest(String of, String currency, Day on) {
    final points = _points[of]![currency]!;
    var low = 0, high = points.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      points[middle].day.compareTo(on) > 0 ? high = middle : low = middle + 1;
    }
    return points[max(0, low - 1)].inUnitsOf(on, _splits);
  }
}
