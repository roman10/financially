import '../decimal.dart';
import '../model.dart';
import 'booked.dart';
import 'inventory.dart';
import 'leg.dart';
import 'lots.dart';
import 'problem_codes.dart';
import 'rules.dart';
import 'sorting.dart';
import 'tolerance.dart';

/// Fills in missing amounts and matches sales to lots, one transaction at a time, in order.
class Booker {
  Booker(this._rules, this._methods, this._problems);

  final Rules _rules;

  /// Accounts with a booking method of their own.
  final Map<String, BookingMethod> _methods;
  final List<Problem> _problems;
  final _inventories = <String, Inventory>{};

  static final _empty = Inventory();

  Inventory _inventory(String account) => _inventories[account] ?? _empty;

  /// Null if nothing in [entry] could be worked out.
  ///
  /// Postings are worked out separately for each currency they balance in, as Beancount does. A
  /// currency that fails is left out and the others stay.
  BookedTransaction? book(Transaction entry) {
    final legs = [
      for (final (index, posting) in entry.postings.indexed) _start(entry, index, posting),
    ];
    final groups = _byWeightCurrency(entry, legs);
    if (groups == null) return null;

    final tolerances = Tolerances.written(entry.postings, _rules);
    final done = <Leg>[];
    var failed = false;
    for (final MapEntry(key: currency, value: group) in groups) {
      final booked = _bookGroup(entry, currency, group, tolerances);
      if (booked == null) {
        failed = true;
      } else {
        done.addAll(booked);
      }
    }
    if (failed && done.isEmpty) return null;

    final postings = [for (final leg in done) leg.booked()];
    for (final posting in postings) {
      (_inventories[posting.account] ??= Inventory()).add(
        posting.currency,
        posting.lot,
        posting.number,
      );
    }
    _checkBalanced(entry, postings, [
      for (final (index, leg) in done.indexed)
        if (!leg.filled) postings[index],
    ]);
    return BookedTransaction(entry, postings);
  }

  Leg _start(Transaction entry, int index, Posting posting) {
    final Posting(:account, :number, :cost) = posting;
    var price = posting.price;
    if (cost != null && cost.merge) {
      _report(
        BookProblem.mergeNotSupported,
        'Merging lots with {*} isn\'t supported, so it was read as {} in $account.',
        entry,
      );
    }
    var each = price?.number;
    if (each != null && each.isNegative) {
      _report(
        BookProblem.negativePrice,
        'The price in $account is negative, so its minus sign was ignored.',
        entry,
      );
      each = each.abs();
    }
    if (price != null && price.total) {
      if (number == null) {
        _report(
          BookProblem.totalPriceWithoutAmount,
          'The total price in $account was ignored, because the amount it is for is missing.',
          entry,
        );
        // Its currency is ignored too, and so can't become the currency of the cost.
        price = null;
        each = null;
      } else if (each != null) {
        each = number.isZero ? Decimal.zero : each / number.abs();
      }
    }

    final costCurrency = cost?.currency, priceCurrency = price?.currency;
    if (costCurrency != null && priceCurrency != null && costCurrency != priceCurrency) {
      _report(
        BookProblem.costPriceCurrenciesDiffer,
        'The cost in $account is in $costCurrency but its price is in $priceCurrency; they must '
        'be the same.',
        entry,
      );
    }
    return Leg(
      index,
      posting,
      day: cost?.day ?? entry.day,
      costCurrency: costCurrency ?? (cost == null ? null : priceCurrency),
      hasPrice: price != null,
      price: each,
      priceCurrency: priceCurrency ?? (price == null ? null : costCurrency),
    );
  }

  void _checkBalanced(
    Transaction entry,
    List<BookedPosting> postings,
    List<BookedPosting> asWritten,
  ) {
    final left = <String, Decimal>{};
    for (final BookedPosting(:number, :currency, :lot, :price, :priceCurrency) in postings) {
      final (weight, weighedIn) = lot != null
          ? (number * lot.cost, lot.currency)
          : price != null
          ? (number * price, priceCurrency!)
          : (number, currency);
      final sum = left[weighedIn];
      left[weighedIn] = sum == null ? weight : sum + weight;
    }
    left.removeWhere((_, number) => number.isZero);
    if (left.isEmpty) return;
    final tolerances = Tolerances.booked(asWritten, _rules);
    left.removeWhere((currency, number) => number.abs() <= tolerances[currency]);
    if (left.isEmpty) return;
    final amounts = left.entries.map((e) => '${e.value} ${e.key}').join(', ');
    _report(
      BookProblem.notBalanced,
      'This transaction doesn\'t add up to zero: $amounts is left over.',
      entry,
    );
  }

  // -------------------------------------------------------------------------
  // Currencies

  /// Sorts [legs] by the currency they balance in, working out currencies that weren't written.
  /// A posting with no amount at all joins every currency. Null if a currency stays unclear.
  Iterable<MapEntry<String, List<Leg>>>? _byWeightCurrency(Transaction entry, List<Leg> legs) {
    final groups = <String, List<Leg>>{};
    final unclear = <Leg>[];
    Leg? empty;
    for (final leg in legs) {
      if (leg.isEmpty) {
        if (empty != null) {
          return _report(
            BookProblem.severalAmountsMissing,
            'Only one posting can be left without an amount.',
            entry,
          );
        }
        empty = leg;
      } else if (leg.weightCurrency case final currency?) {
        (groups[currency] ??= []).add(leg);
      } else {
        unclear.add(leg);
      }
    }

    final onlyGroup = unclear.length == 1 && groups.length == 1 ? groups.keys.single : null;
    for (final leg in unclear) {
      final held = _inventory(leg.account);
      final currency =
          onlyGroup ??
          (leg.cost != null || leg.hasPrice ? held.onlyCostCurrency : held.onlyCurrency);
      if (currency == null) return _currencyUnclear(entry, leg);
      leg.weightCurrency = currency;
      (groups[currency] ??= []).add(leg);
    }
    for (final leg in legs) {
      if (leg.isEmpty || leg.currency != null) continue;
      leg.currency = _inventory(leg.account).onlyCurrency;
      if (leg.currency == null) return _currencyUnclear(entry, leg);
    }

    final ordered = stableSorted(
      groups.entries,
      (a, b) => a.value.first.index.compareTo(b.value.first.index),
    );
    for (final MapEntry(key: currency, value: group) in ordered) {
      if (empty != null) group.add(empty.forCurrency(currency));
      group.sort((a, b) => a.index.compareTo(b.index));
    }
    return ordered;
  }

  Null _currencyUnclear(Transaction entry, Leg leg) => _report(
    BookProblem.currencyUnclear,
    'The currency for ${leg.account} can\'t be worked out, so please write it in.',
    entry,
  );

  // -------------------------------------------------------------------------
  // Lots

  /// Null if this currency can't be worked out. Problems are reported here.
  List<Leg>? _bookGroup(
    Transaction entry,
    String currency,
    List<Leg> group,
    Tolerances tolerances,
  ) {
    // Sales see what earlier sales in this currency took, but not what was bought.
    final reduced = <String, Inventory>{};
    final legs = <Leg>[];
    for (final leg in group) {
      final Decimal? number = leg.number;
      final held = reduced[leg.account] ?? _inventory(leg.account);
      if (leg.cost == null ||
          number == null ||
          _method(leg.account) == BookingMethod.none ||
          !held.isReducedBy(leg.currency!, number)) {
        legs.add(leg);
        continue;
      }
      final taken = _take(entry, leg, number, held);
      if (taken == null) return null;
      final after = reduced[leg.account] ??= Inventory.of(held);
      for (final (lot, amount) in taken) {
        after.add(leg.currency!, lot, amount);
        legs.add(leg.fromLot(lot, amount));
      }
    }
    return _fillIn(entry, currency, legs, tolerances) ? legs : null;
  }

  BookingMethod _method(String account) => _methods[account] ?? _rules.method;

  /// The lots [leg] takes from, with how much of each. Null if that isn't clear.
  List<(Lot, Decimal)>? _take(Transaction entry, Leg leg, Decimal number, Inventory held) {
    final account = leg.account;
    final currency = leg.currency!;
    final what = number.isNegative ? 'sale' : 'purchase';
    final matches = [
      for (final (lot, amount) in held.lots(currency))
        if (leg.matches(lot)) (lot, amount),
    ];
    if (matches.isEmpty) {
      return _report(
        BookProblem.noMatchingLot,
        'Nothing held in $account matches this $what of ${number.abs()} $currency.',
        entry,
      );
    }
    final (problem, taken) = takeLots(_method(account), number, matches);
    if (problem == null) return taken;
    return _report(problem, switch (problem) {
      BookProblem.ambiguousLots =>
        'This $what of ${number.abs()} $currency matches several lots in $account, so say which '
            'one by its cost, date or label.',
      BookProblem.averageNotSupported =>
        'Matching lots in $account at average cost isn\'t supported.',
      _ =>
        'This $what of ${number.abs()} $currency is more than its matching lots in $account hold.',
    }, entry);
  }

  // -------------------------------------------------------------------------
  // Missing amounts

  /// Works out the one number that may be missing from [legs]. False if it can't be.
  bool _fillIn(Transaction entry, String currency, List<Leg> legs, Tolerances tolerances) {
    if (legs.fold(0, (sum, leg) => sum + leg.missing) > 1) {
      _report(
        BookProblem.severalAmountsMissing,
        'More than one $currency amount is missing, so they can\'t be worked out.',
        entry,
      );
      return false;
    }
    final gap = legs.where((leg) => leg.missing == 1).firstOrNull;
    if (gap != null) {
      final weight = -legs
          .where((leg) => leg != gap)
          .fold(Decimal.zero, (sum, leg) => sum + leg.weight);
      switch (gap.fill(weight, tolerances)) {
        case Fill.done:
          break;
        case Fill.nothingNeeded:
          legs.remove(gap);
        case Fill.priceAtCost:
          _report(
            BookProblem.priceMissingAtCost,
            'The price of ${gap.currency} in ${gap.account} can\'t be worked out, because its '
            'cost is what balances the transaction.',
            entry,
          );
          return true;
        case Fill.impossible:
          _report(
            BookProblem.amountNotSolvable,
            'The missing amount for ${gap.account} can\'t be worked out from the others.',
            entry,
          );
          return false;
      }
    }
    for (final leg in legs) {
      final lot = leg.lot;
      if (lot == null) continue;
      if (leg.number!.isZero) {
        _report(
          BookProblem.zeroAmountAtCost,
          'The amount of ${leg.currency} in ${leg.account} is zero, so its cost has no meaning.',
          entry,
        );
      }
      if (lot.cost.isNegative) {
        _report(
          BookProblem.negativeCost,
          'The cost of ${leg.currency} in ${leg.account} comes to ${lot.cost} ${lot.currency}, '
          'and a cost can\'t be negative.',
          entry,
        );
      }
    }
    return true;
  }

  Null _report(String code, String message, Entry entry) {
    _problems.add(Problem(code, message, entry: entry));
  }
}
