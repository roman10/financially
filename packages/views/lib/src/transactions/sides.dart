import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../shared/names.dart';

/// An amount that a transaction puts in an account.
typedef Put = ({String account, String currency, Decimal number});

extension TurnedPut on Put {
  /// What a category gets has left an account of the person's own, so for them it is the opposite.
  Put get turned => (account: account, currency: currency, number: -number);
}

/// What one transaction did to the person's own accounts, and what for.
class Side {
  Side._(this.entry, List<Put> puts, this.units)
    : isTrade = units.isNotEmpty,
      own = [
        for (final put in puts)
          if (_isOwn(put.account)) put,
      ],
      onItsWay = [
        for (final put in puts)
          if (put.account == inTransit) put,
      ],
      purposes = [
        for (final put in puts)
          if (!_isOwn(put.account) &&
              put.account != inTransit &&
              put.account != rounding &&
              !(units.isNotEmpty && isToReview(put.account)))
            put,
      ],
      _open = [
        for (final put in puts)
          if (units.isNotEmpty && isToReview(put.account)) put,
      ];

  final Transaction entry;

  /// In accounts that hold money. Units that were bought or sold are here as what they were worth.
  final List<Put> own;

  /// Categories, and where money comes from that was there at the start. Not what is still open
  /// about an investment, because that is mostly its money.
  final List<Put> purposes;
  final List<Put> _open;

  /// What has left one account and arrives at another in a transaction of its own.
  final List<Put> onItsWay;

  /// Those of [own] that stand for units of an investment that was bought or sold.
  final List<Put> units;
  final bool isTrade;

  /// Whether units only became others or moved, so that nobody paid anything.
  late final bool isExchange = isExchangeOf(entry);

  /// The other transaction, if this is one side of a transfer.
  Side? partner;

  /// The units that a bank's row paid for, if a file lists them and none has their trade.
  Posting? unitsPaidIn(Ledger ledger) => isTrade || partner != null || onItsWay.length != 1
      ? null
      : ledger.unitsPaidBy(entry.id!)?.postings.where((posting) => posting.isUnits).firstOrNull;

  /// Whether money leaves by this one and arrives by [partner].
  bool isFrom = false;

  /// Whether this stands for both sides where they are one row. What was bought or sold says more than
  /// the bank's row for its money.
  bool get isFirst => switch (partner) {
    null => true,
    final partner => isTrade == partner.isTrade ? isFrom : isTrade,
  };

  /// Whether it moved money from one own account to another, whatever that cost.
  late final bool isMove =
      !isTrade && (partner != null || (onItsWay.isEmpty && (purposes.isEmpty || _mostlyMoves)));

  bool get _mostlyMoves {
    final arrived = [
      for (final put in own)
        if (put.number.sign > 0) put,
    ];
    if (arrived.isEmpty || arrived.length == own.length) return false;
    final all = totalsOf(arrived), cost = totalsOf(purposes);
    return cost.entries.every((c) => c.value.abs() < (all[c.key] ?? Decimal.zero));
  }

  /// How much it was about. For a transfer that is what left, because what arrived can be less or in
  /// another currency. For an investment it is what was paid or received, with all costs.
  late final List<Put> money = _money();

  List<Put> _money() {
    if (isExchange) {
      return [
        for (final put in units)
          if (put.number.sign > 0) put,
      ];
    }
    if (isTrade) {
      final paid = [
        for (final put in own)
          if (!units.contains(put)) put,
      ];
      if (paid.isNotEmpty) return paid;
      if (onItsWay.isNotEmpty) return onItsWay;
      final account = moneyToReview(isSale: units.any((put) => put.number.isNegative));
      final open = _open.where((put) => put.account == account).toList()
        ..sort((a, b) => b.number.abs().compareTo(a.number.abs()));
      if (open.isNotEmpty) return [open.first];
      // They became others.
      final came = units.where((put) => put.number.sign > 0).toList();
      return came.isEmpty ? units : came;
    }
    if (isMove) {
      final left = own.where((put) => put.number.isNegative).toList();
      return left.isEmpty ? own : left;
    }
    // Something that touches no account of their own is only about what it was for.
    return own.isEmpty ? [for (final put in purposes.take(1)) put.turned] : own;
  }

  /// Whether nobody has said what some of it was for.
  late final bool isUnsorted = purposes.any((put) => isToReview(put.account));

  late final Set<String> ownAccounts = {for (final put in own) put.account};

  /// With that of the bank which paid for an investment, or got the money for it.
  late final Set<String> tradeAccounts = {...ownAccounts, ...?partner?.ownAccounts};

  bool isIn(String account) =>
      ownAccounts.any((own) => isWithin(own, account)) ||
      partner == null && onItsWay.isNotEmpty && isWithin(inTransit, account);

  static bool _isOwn(String account) =>
      (account.startsWith('Assets:') || account.startsWith('Liabilities:')) && account != inTransit;
}

/// Whether units left and others of the same investment came, as when they are split or move to another
/// account.
bool isExchangeOf(Transaction entry) {
  final left = <String?>{}, came = <String?>{};
  for (final posting in entry.postings.where((posting) => posting.isUnits)) {
    ((posting.number?.isNegative ?? false) ? left : came).add(posting.currency);
  }
  return left.isNotEmpty && left.length == came.length && left.containsAll(came);
}

/// How many units left and came with an exchange, by account.
({Map<String, Decimal> left, Map<String, Decimal> came}) exchangedIn(Transaction entry) {
  final left = <String, Decimal>{}, came = <String, Decimal>{};
  for (final Posting(:account, :number, :isUnits) in entry.postings) {
    if (!isUnits || number == null) continue;
    final sums = number.isNegative ? left : came;
    sums[account] = (sums[account] ?? Decimal.zero) + number.abs();
  }
  return (left: left, came: came);
}

/// What happened to the units in a trade: “Bought”, “Sold”, “Received” if they came as some income or for
/// free, “There before” if nobody knows when they came, or “Moved” or “Split” if they only became others.
String dealtIn(Transaction trade) => switch (trade.givenAs) {
  _ when _events[eventIn(trade)] != null => _events[eventIn(trade)]!,
  _ when isExchangeOf(trade) => switch (exchangedIn(trade)) {
    (:final left, :final came) when _sum(left) == _sum(came) => 'Moved',
    _ => 'Split',
  },
  _ when trade.postings.any((p) => p.isUnits && (p.number?.isNegative ?? false)) => 'Sold',
  Posting(:final account) when !isToReview(account) => 'Received',
  _ when trade.postings.any((p) => p.account == openingBalances) => 'There before',
  _ when trade.postings.every((p) => p.cost?.perUnit?.isZero ?? false) => 'Received',
  _ => 'Bought',
};

const _events = {
  Merger.kind: 'Merger',
  SpinOff.kind: 'Spin-off',
  RightsUsed.kind: 'Used rights',
  UnitsExpired.kind: 'Worthless',
};

Decimal _sum(Map<String, Decimal> units) =>
    units.values.fold(Decimal.zero, (sum, number) => sum + number);

bool isToReview(String account) => account == expensesToReview || account == incomeToReview;

/// What the amounts add up to in each currency, in the order they come. Those that end at zero are
/// left out.
Map<String, Decimal> totalsOf(Iterable<Put> puts) {
  final totals = <String, Decimal>{};
  for (final (account: _, :currency, :number) in puts) {
    final sum = totals[currency];
    totals[currency] = sum == null ? number : sum + number;
  }
  return totals..removeWhere((_, total) => total.isZero);
}

/// Every transaction that counts, with the sides of each transfer joined.
class Sides {
  Sides._(this.all, this._byId);

  factory Sides._from(Ledger ledger) {
    final sides = <Side>[], byId = <String, Side>{};
    for (final entry in ledger.entries.reversed) {
      if (entry is! Transaction) continue;
      final (puts, units) = _putsOf(entry, ledger);
      final side = Side._(entry, puts, units);
      sides.add(side);
      byId[entry.id!] = side;
    }
    for (final Transfer(:from, :to) in ledger.transfers) {
      if ((byId[from], byId[to]) case (final a?, final b?)) {
        a
          ..partner = b
          ..isFrom = true;
        b.partner = a;
      }
    }
    for (final TypedMatch(:typed, :row) in ledger.typedMatches) {
      if (byId[row] case final side?) byId[typed] = side;
    }
    return Sides._(sides, byId);
  }

  static final _known = Expando<Sides>();

  /// Worked out once after each change, because every key in the search field asks for it again.
  factory Sides.of(LedgerNow now) => _known[now] ??= Sides._from(now.ledger);

  /// Newest first.
  final List<Side> all;
  final Map<String, Side> _byId;

  /// Also for what a person entered and a bank's row now stands for: that row.
  Side? operator [](String entryId) => _byId[entryId];

  /// The amount of each posting, and those of them that are units. One that a person left out in a
  /// Beancount file is what the others leave, which the ledger's book has worked out.
  static (List<Put>, List<Put> units) _putsOf(Transaction entry, Ledger ledger) {
    final puts = <Put>[], units = <Put>[];
    if (entry.postings.any((p) => p.number == null || p.currency == null)) {
      if (_booked(ledger)[entry] case final booked?) {
        for (final BookedPosting(:account, :number, :currency, :lot, :price, :priceCurrency)
            in booked) {
          if (lot == null) {
            puts.add((account: account, currency: currency, number: number));
          } else {
            units.add((
              account: account,
              currency: priceCurrency ?? lot.currency,
              number: _cents(number * (price ?? lot.cost)),
            ));
          }
        }
        return ([...units, ...puts], units);
      }
    }
    for (final posting in entry.postings) {
      if (posting.number == null || posting.currency == null) continue;
      final put = _worthOf(posting);
      puts.add(put);
      if (posting.isUnits) units.add(put);
    }
    return (puts, units);
  }

  /// What units cost or were sold for, or the amount as it is.
  static Put _worthOf(Posting posting) {
    final Posting(:account, :cost, :price) = posting;
    final number = posting.number!;
    final (each, total, currency) = switch ((cost, price)) {
      (null, _) => (null, null, null),
      (_, PriceSpec(number: final each?, :final currency?, :final total)) =>
        total ? (null, each, currency) : (each, null, currency),
      (CostSpec(:final perUnit, :final total, :final currency?), _) => (perUnit, total, currency),
      _ => (null, null, null),
    };
    if (currency != null && each != null) {
      return (account: account, currency: currency, number: _cents(number * each));
    }
    if (currency != null && total != null) {
      return (account: account, currency: currency, number: number.isNegative ? -total : total);
    }
    return (account: account, currency: posting.currency!, number: number);
  }

  static Decimal _cents(Decimal worth) => worth.scale > 2 ? worth.withScale(2) : worth;

  static final _books = Expando<Map<Entry, List<BookedPosting>>>();
  static Map<Entry, List<BookedPosting>> _booked(Ledger ledger) =>
      _books[ledger.book] ??= Map.identity()
        ..addAll({for (final done in ledger.book.transactions) done.entry: done.postings});
}
