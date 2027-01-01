import '../bank/app_accounts.dart';
import '../booking/booked.dart';
import '../day.dart';
import '../decimal.dart';
import 'dealing.dart';
import 'units.dart';
import 'unsaid_money.dart';

/// What [transaction] did to investments. Empty if it wasn't about any.
List<Dealing> dealingsIn(BookedTransaction transaction) =>
    transaction.isTrade ? _Reading(transaction).dealings : const [];

/// The units of one investment that came into one account, or that left it.
class _Part {
  _Part(this.account, this.commodity, this.currency, {required this.isOut});
  final String account, commodity, currency;
  final bool isOut;
  final lots = <(Lot, Decimal)>[];

  /// What they were sold for by the price in the transaction. Null if a posting has none in
  /// [currency].
  Decimal? priced = Decimal.zero;

  /// How many, and what they had cost. Never negative.
  Decimal units = Decimal.zero, cost = Decimal.zero;

  void add(Lot lot, BookedPosting posting) {
    final BookedPosting(:number, :price, :priceCurrency) = posting;
    final count = number.abs();
    lots.add((lot, number));
    units += count;
    cost += count * lot.cost;
    priced = switch (priced) {
      final sum? when price != null && priceCurrency == currency => sum + count * price,
      _ => null,
    };
  }
}

class _Reading {
  _Reading(this._transaction) {
    final parts = <(String, String, String, bool), _Part>{};
    for (final posting in _transaction.postings) {
      final BookedPosting(:account, :number, currency: commodity, :lot) = posting;
      if (number.isZero) continue;
      if (lot == null || !isOwnAccount(account)) {
        _others.add(posting);
      } else {
        final Lot(:currency) = lot;
        final isOut = number.isNegative;
        (parts[(account, commodity, currency, isOut)] ??= _Part(
          account,
          commodity,
          currency,
          isOut: isOut,
        )).add(lot, posting);
      }
    }
    _parts = parts.values.toList();
  }
  final BookedTransaction _transaction;
  late final List<_Part> _parts;

  /// Everything that isn't units in an account of the person's own.
  final _others = <BookedPosting>[];

  List<Dealing> get dealings {
    final traded = _parts.where((part) => !_isMove(part)).toList();
    final out = traded.where((part) => part.isOut).toList();
    // The gain is in an income account too, so this only says something about units that came.
    final wasGiven = out.isEmpty && _others.any((p) => _isGiving(p.account));
    final isPaid = _hasMoney && !wasGiven;
    final proceeds = _proceedsOf(out, [...traded.where((part) => !part.isOut)]);
    final fees = isPaid ? _feesOf(traded.isEmpty ? _parts : traded) : const <_Part, _Fees>{};
    return [
      for (final part in _parts)
        Dealing(
          _transaction.entry,
          switch (part) {
            _ when !traded.contains(part) => DealingKind.moved,
            _Part(isOut: true) => isPaid ? DealingKind.sold : DealingKind.given,
            _ => isPaid || out.isNotEmpty ? DealingKind.bought : DealingKind.received,
          },
          account: part.account,
          commodity: part.commodity,
          currency: part.currency,
          lots: part.lots,
          gain: switch (proceeds[part]) {
            final got? => got - part.cost,
            null => null,
          },
          fees: fees[part] ?? const {},
          paidBefore: !traded.contains(part)
              ? _paidForMoved(part)
              : isPaid || out.isNotEmpty
              ? _paidForOthers(part, traded)
              : _paidBefore([part]),
        ),
    ];
  }

  // ---- When the cost was paid

  /// What [parts] had cost, by the days of their lots, if those are before this one.
  Map<Day, Decimal> _paidBefore(Iterable<_Part> parts) {
    final paid = <Day, Decimal>{};
    for (final (Lot(:day, :cost), number) in parts.expand((part) => part.lots)) {
      if (day.compareTo(_transaction.day) >= 0) continue;
      paid[day] = (paid[day] ?? Decimal.zero) + number.abs() * cost;
    }
    return paid;
  }

  /// Lots that a person wrote after a split can have lost their days. Those of what left count then.
  Map<Day, Decimal> _paidForMoved(_Part part) {
    final own = _paidBefore([part]);
    if (part.isOut) return own;
    final left = _parts.where((one) => one.isOut && _isMove(one) && one.currency == part.currency);
    final same = left.where((one) => one.commodity == part.commodity);
    final days = {
      for (final (lot, _) in (same.isEmpty ? left : same).expand((p) => p.lots)) lot.day,
    };
    if (part.lots.every((one) => days.contains(one.$1.day))) return own;
    return _shared(part.cost, _paidBefore(same.isEmpty ? left : same));
  }

  /// In a merger with money, a part of the cost goes with the new units, which keep the days.
  Map<Day, Decimal> _paidForOthers(_Part part, List<_Part> traded) {
    final here = traded.where((p) => p.account == part.account && p.currency == part.currency);
    return here.where((one) => one.isOut).length == 1
        ? _paidBefore(part.isOut ? here.where((one) => !one.isOut) : [part])
        : const {};
  }

  /// Whether as much came as left, by what it had cost: from one account to another, or after a
  /// split. Or whether all that left became something else, as in a merger.
  bool _isMove(_Part part) =>
      _isEven(_parts.where((one) => one.commodity == part.commodity), part.currency) ||
      !_hasMoney &&
          _others.every((posting) => posting.account == rounding) &&
          _isEven(_parts, part.currency);

  static bool _isEven(Iterable<_Part> parts, String inCurrency) {
    var came = Decimal.zero, left = Decimal.zero;
    var hasCome = false, hasLeft = false;
    for (final _Part(:currency, :isOut, :cost) in parts) {
      if (currency != inCurrency) continue;
      isOut ? left += cost : came += cost;
      isOut ? hasLeft = true : hasCome = true;
    }
    // One third of a cost isn't exact. Units that were a gift can have cost nothing.
    return hasLeft && hasCome && (left - came).abs() < _cent;
  }

  // ---- Money

  /// What is still to review says nothing yet.
  static bool _isGiving(String account) =>
      account.startsWith('Income:') && account != incomeToReview || account.startsWith('Equity:');

  late final BookedPosting? _unsaidMoney = _transaction.unsaidMoney;

  late final bool _hasMoney = _unsaidMoney != null || _others.any((p) => isOwnAccount(p.account));

  /// An amount as it counts towards the others in its transaction.
  static (Decimal, String) _worthOf(BookedPosting posting) => switch (posting) {
    BookedPosting(:final number, :final lot?) => (number * lot.cost, lot.currency),
    BookedPosting(:final number, :final price?, :final priceCurrency?) => (
      number * price,
      priceCurrency,
    ),
    BookedPosting(:final number, :final currency) => (number, currency),
  };

  /// What each part of [out] was sold for, before fees. Those that nobody can tell are left out.
  ///
  /// The money counts before the price, because a fee can be missing in the transaction. Only if
  /// several investments were sold at once is the price needed to tell what each of them brought.
  Map<_Part, Decimal> _proceedsOf(List<_Part> out, List<_Part> came) {
    if (out.isEmpty) return const {};
    final commodity = out.first.commodity, currency = out.first.currency;
    final all = _allProceeds(currency, came);
    if (all != null && out.every((p) => p.commodity == commodity && p.currency == currency)) {
      return _shared(all, {for (final part in out) part: part.units});
    }
    return {for (final part in out) part: ?part.priced};
  }

  /// Everything that the units that left were exchanged for. Null if not all of it was in
  /// [currency].
  Decimal? _allProceeds(String currency, List<_Part> came) {
    final sums = <String, Decimal>{};
    void add(Decimal number, String currency) =>
        sums[currency] = (sums[currency] ?? Decimal.zero) + number;
    for (final posting in _others) {
      // That is the gain itself.
      if (posting.account.startsWith('Income:')) continue;
      final (number, currency) = _worthOf(posting);
      add(number, currency);
    }
    for (final _Part(:cost, :currency) in came) {
      add(cost, currency);
    }
    final all = sums.remove(currency);
    return sums.values.every((sum) => sum.isZero) ? all : null;
  }

  // ---- Fees

  Map<_Part, _Fees> _feesOf(List<_Part> parts) {
    final sums = <String, Decimal>{};
    for (final posting in _others) {
      if (posting == _unsaidMoney || !posting.account.startsWith('Expenses:')) continue;
      final (number, currency) = _worthOf(posting);
      sums[currency] = (sums[currency] ?? Decimal.zero) + number;
    }
    final fees = <_Part, _Fees>{};
    sums.forEach((currency, sum) {
      _shared(sum, {for (final part in parts) part: part.cost}).forEach((part, fee) {
        if (!fee.isZero) (fees[part] ??= {})[currency] = fee;
      });
    });
    return fees;
  }

  /// [amount] in parts as large as [weights] say. Together they are exactly as much.
  static Map<K, Decimal> _shared<K>(Decimal amount, Map<K, Decimal> weights) {
    final all = weights.values.fold(Decimal.zero, (sum, weight) => sum + weight);
    var left = amount;
    final shares = <K, Decimal>{};
    for (final MapEntry(key: part, value: weight) in weights.entries) {
      final isLast = shares.length == weights.length - 1;
      final share = isLast || all.isZero ? left : amount * weight / all;
      shares[part] = share;
      left -= share;
    }
    return shares;
  }

  static final _cent = Decimal.parse('0.01');
}

/// By currency.
typedef _Fees = Map<String, Decimal>;
