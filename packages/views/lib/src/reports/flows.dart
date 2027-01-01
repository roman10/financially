import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isOwned;

import '../ledger/now.dart';
import '../overview/held.dart';
import '../shared/days.dart';
import '../shared/names.dart';
import '../shared/whose.dart';
import '../transactions/sides.dart' show isToReview;

/// What one transaction brought from a category, or paid for it.
class Flow {
  const Flow(this.booked, this.category, this.amount, {required this.isCpf});
  final BookedTransaction booked;
  final String category;

  /// In the main currency at the rate of the day. Above zero if there was more afterwards.
  final Decimal amount;

  /// Whether it came into the CPF or was paid from there, which nobody can spend like other money.
  final bool isCpf;

  Month get month => booked.day.month;
  bool get isIncome => isWithin(category, 'Income');
}

/// Why else the net worth of somebody can change, besides [Flow]s and prices.
enum OtherChange {
  /// It went to an account that isn't counted, or came from there, because nobody knows what that
  /// holds, or what the units in it are worth.
  notCounted,

  /// What was bought or sold where the ledger can't tell yet what it cost.
  openTrades,

  /// A balance was set, without anything that led to it.
  setBalance,

  /// The owner of a business put it in or took it out.
  owner,

  /// It moved between two people.
  betweenPeople,
}

/// Every flow in the ledger, and all else that changed what [Belongings.whose] has.
///
/// The sum has to close: what somebody had, and all of this, and what prices did, is what they have.
/// So each part is worked out from what it is about, and never as what the others leave. Whatever is
/// left then is a mistake, which [WorthChange.rest] shows.
class Flows {
  Flows._(this._now, this._belongings) {
    Moved.allOf(_now).forEach(_read);
  }

  static final _known = Expando<Map<Whose, Flows>>();
  factory Flows.of(LedgerNow now, Whose whose) =>
      (_known[now] ??= {})[whose] ??= Flows._(now, now.of(whose));

  /// Those of [belongings] that no [Whose] stands for. They aren't kept.
  Flows.within(LedgerNow now, Belongings belongings) : this._(now, belongings);

  final LedgerNow _now;
  final Belongings _belongings;
  late final _splits = Splits.of(_now.ledger.book);

  final all = <Flow>[];
  late final Map<Month, List<Flow>> _byMonth = _grouped();
  List<Flow> inMonth(Month month) => _byMonth[month] ?? const [];

  final _others = <Month, Map<OtherChange, Decimal>>{};
  Decimal other(OtherChange why, Month month) => _others[month]?[why] ?? Decimal.zero;

  /// What each account of [isOwnersMoney] brought. Below zero for what the owner was paid.
  final _owners = <(String, Month), Decimal>{};
  Decimal ofOwner(String account, Month month) => _owners[(account, month)] ?? Decimal.zero;

  /// Those with anything in [ofOwner].
  Set<Month> get ownersMonths => {for (final (_, month) in _owners.keys) month};

  /// What came in and went out of each pile that isn't in the main currency, at the rate of its day.
  final _moved = <PileKey, Map<Month, Decimal>>{};
  Decimal movedIn(PileKey key, Month month) => _moved[key]?[month] ?? Decimal.zero;

  /// What was won or lost where something was exchanged for less or more than it was worth that day.
  final _exchanged = <Month, Decimal>{};
  Decimal exchangedIn(Month month) => _exchanged[month] ?? Decimal.zero;

  /// How often an amount was divided between people, which can leave a cent over each time.
  final _divided = <Month, int>{};
  int dividedIn(Month month) => _divided[month] ?? 0;

  /// What has no rate, so that it is in no amount here.
  final _withoutRate = <Month, Map<String, Decimal>>{};
  Map<String, Decimal> withoutRate(Month month) => _withoutRate[month] ?? const {};

  /// The same one by one, for a month of which only some days count.
  final unrated = <({Day day, String currency, Decimal number})>[];

  /// What came in and what went out in a month. That of the CPF is apart.
  ({Decimal cameIn, Decimal wentOut, Decimal cpfIn, Decimal cpfOut}) sumsIn(Month month) {
    var cameIn = Decimal.zero, wentOut = Decimal.zero;
    var cpfIn = Decimal.zero, cpfOut = Decimal.zero;
    for (final Flow(:amount, :isIncome, :isCpf) in inMonth(month)) {
      switch ((isIncome, isCpf)) {
        case (true, false):
          cameIn += amount;
        case (true, true):
          cpfIn += amount;
        case (false, false):
          wentOut -= amount;
        case (false, true):
          cpfOut -= amount;
      }
    }
    return (cameIn: cameIn, wentOut: wentOut, cpfIn: cpfIn, cpfOut: cpfOut);
  }

  /// Accounts whose first file starts in a month after the ledger does, with the day.
  final openings = <String, Day>{};

  /// Money in accounts where nobody knows what they held before the first row.
  late final Set<PileKey> _unknown = Wealth.unknownIn(_now);
  late final Map<String, BankAccount> _banks = {
    for (final state in _now.ledger.bankAccounts) state.name: state.account,
  };
  final _cpf = <String, bool>{};
  bool isCpf(String account) => _cpf[account] ??= {
    ...account.split(':'),
    ...?_banks[account]?.ledgerAccount.split(':'),
  }.contains('CPF');

  Map<Month, List<Flow>> _grouped() {
    final months = <Month, List<Flow>>{};
    for (final flow in all) {
      (months[flow.month] ??= []).add(flow);
    }
    return months;
  }

  void _read(Moved moved) {
    final Moved(:booked, :day, :moves) = moved;
    final postings = booked.postings;
    final month = day.month, whole = _now.of(const Everyone());
    if (moves.every((move) => _belongings.of(move.owner) == null) &&
        _belongings.whose is! Everyone) {
      return;
    }
    final isFromEquity = Moved.isFromEquity(booked);
    for (final move in moves) {
      if (move.isOpening) openings.putIfAbsent(move.account, () => day);
    }

    final (:gained, :uncounted, :explained, :open, :byOwner, :hasUnpriced) = _sumsOf(
      moved,
      _belongings,
    );
    // What isn't for a category, nor in an account that isn't counted.
    final left = gained + uncounted - explained - open - byOwner;
    _add(OtherChange.notCounted, month, -uncounted);
    _add(OtherChange.openTrades, month, open);
    _add(OtherChange.owner, month, byOwner);
    if (left.isZero) return;
    // Shares that a company gave can be all that there is in the transaction for that.
    final isExchange =
        eventIn(booked.entry) != null ||
        {for (final posting in postings) posting.currency}.length > 1;
    if (isFromEquity) {
      _add(OtherChange.setBalance, month, left);
    } else if (hasUnpriced) {
      _add(OtherChange.notCounted, month, left);
    } else {
      var exchanged = isExchange ? left : Decimal.zero;
      final shares = {for (final move in moves) _belongings.of(move.owner)?.count};
      if (shares.length > 1) {
        if (isExchange) {
          final all = _sumsOf(moved, whole, isTold: false);
          exchanged = _belongings.partOf(
            all.gained + all.uncounted - all.explained - all.open - all.byOwner,
            _now.mainCurrency,
            _ownIn(moves),
          );
        }
        _add(OtherChange.betweenPeople, month, left - exchanged);
      }
      _exchanged[month] = exchangedIn(month) + exchanged;
    }
  }

  void _add(OtherChange why, Month month, Decimal amount) {
    if (amount.isZero) return;
    (_others[month] ??= {})[why] = other(why, month) + amount;
  }

  static List<({String account, String currency, Decimal number})> _ownIn(List<Move> moves) => [
    for (final Move(:account, :unit, :number) in moves)
      if (account != inTransit) (account: account, currency: unit, number: number),
  ];

  /// What one transaction did to what [belongings] has, at the rates of its day: how much more is
  /// in accounts that are counted ([gained]) and in the others ([uncounted]), how much of that the
  /// categories explain, how much is a trade that is still open, and how much came from the owner.
  ({
    Decimal gained,
    Decimal uncounted,
    Decimal explained,
    Decimal open,
    Decimal byOwner,
    bool hasUnpriced,
  })
  _sumsOf(
    Moved moved,
    Belongings belongings, {
    // Whether what is found is kept too.
    bool isTold = true,
  }) {
    final Moved(:booked, :day, :moves) = moved;
    final postings = booked.postings;
    final main = _now.mainCurrency, month = day.month;
    var gained = Decimal.zero, uncounted = Decimal.zero;
    var explained = Decimal.zero, open = Decimal.zero, byOwner = Decimal.zero;
    var hasUnpriced = false;
    // A split puts nothing in: the new units are worth what the old ones were.
    final split = {
      if (_splits.isOne(booked.entry))
        for (final BookedPosting(:currency, :lot) in postings)
          if (lot != null) currency,
    };
    for (final Move(:account, :unit, :number, :owner, :isOpening) in moves) {
      final share = belongings.of(owner);
      if (share == null || isOpening || split.contains(unit)) continue;
      if (!share.isWhole && isTold) _divided[month] = dividedIn(month) + 1;
      final rate = _now.prices.of(unit, currency: main, on: day), key = (account, unit);
      if (rate == null) {
        hasUnpriced = true;
        continue;
      }
      final worth = share.of(number, unit) * rate.number;
      if (_unknown.contains(key)) {
        uncounted += worth;
      } else {
        gained += worth;
        if (unit != main && isTold) {
          final months = _moved[key] ??= {};
          months[month] = (months[month] ?? Decimal.zero) + worth;
        }
      }
    }
    final isTrade = postings.any((posting) => posting.lot != null), own = _ownIn(moves);
    for (final BookedPosting(:account, :number, :currency) in postings) {
      final isOwners = isOwnersMoney(account);
      if (isOwned(account) || account.startsWith('Equity:') && !isOwners) continue;
      final rate = _now.prices.of(currency, currency: main, on: day);
      final isOpen = isTrade && isToReview(account);
      for (final part in belongings.divided(number, currency, own)) {
        if (isTold) _divided[month] = dividedIn(month) + 1;
        if (rate == null) {
          hasUnpriced = true;
          if (!isTold || isOpen || isOwners) continue;
          final sums = _withoutRate[month] ??= {};
          sums[currency] = (sums[currency] ?? Decimal.zero) - part.number;
          unrated.add((day: booked.day, currency: currency, number: -part.number));
          continue;
        }
        // Money that comes from a category is below zero in a transaction.
        final amount = -part.number * rate.number;
        if (isOpen) {
          open += amount;
          continue;
        }
        if (isOwners) {
          byOwner += amount;
          if (isTold) _owners[(account, month)] = ofOwner(account, month) + amount;
          continue;
        }
        explained += amount;
        if (!isTold) continue;
        final from = part.account;
        all.add(Flow(booked, account, amount, isCpf: from != null && isCpf(from)));
      }
    }
    return (
      gained: gained,
      uncounted: uncounted,
      explained: explained,
      open: open,
      byOwner: byOwner,
      hasUnpriced: hasUnpriced,
    );
  }
}

/// What each pile was worth at the end of a month, without those that nobody knows that of.
Map<PileKey, Decimal> worthsOf(Wealth wealth, int index) => {
  for (final Pile(:account, :amount, :worth) in wealth.at(index))
    if (worth != null) (account, amount.currency): worth.amount,
};

/// How the net worth went from the end of one month to the end of the next, part by part.
class WorthChange {
  const WorthChange({
    required this.from,
    required this.to,
    required this.cameIn,
    required this.wentOut,
    required this.cpfIn,
    required this.cpfOut,
    required this.prices,
    required this.others,
    required this.mostRest,
  });

  /// For the month at [index] of [Wealth.months], which can't be the first of them.
  factory WorthChange.at(LedgerNow now, Wealth wealth, int index) {
    final flows = Flows.of(now, wealth.belongings.whose), month = wealth.months[index];
    final (:cameIn, :wentOut, :cpfIn, :cpfOut) = flows.sumsIn(month);
    // What each pile is worth more, without what was put in it.
    var prices = flows.exchangedIn(month);
    final before = worthsOf(wealth, index - 1), after = worthsOf(wealth, index);
    for (final key in {...before.keys, ...after.keys}) {
      if (key.$2 == now.mainCurrency) continue;
      prices +=
          (after[key] ?? Decimal.zero) - (before[key] ?? Decimal.zero) - flows.movedIn(key, month);
    }
    return WorthChange(
      from: wealth.totalAt(index - 1).amount,
      to: wealth.totalAt(index).amount,
      cameIn: cameIn,
      wentOut: wentOut,
      cpfIn: cpfIn,
      cpfOut: cpfOut,
      prices: prices,
      others: {
        for (final why in OtherChange.values)
          if (flows.other(why, month) case final amount when !amount.isZero) why: amount,
      },
      mostRest: Decimal(BigInt.from(1 + flows.dividedIn(month) + after.length + before.length), 2),
    );
  }

  /// Several in a row as one.
  factory WorthChange.over(List<WorthChange> parts) {
    Decimal sum(Decimal Function(WorthChange) of) =>
        parts.fold(Decimal.zero, (sum, part) => sum + of(part));
    return WorthChange(
      from: parts.first.from,
      to: parts.last.to,
      cameIn: sum((part) => part.cameIn),
      wentOut: sum((part) => part.wentOut),
      cpfIn: sum((part) => part.cpfIn),
      cpfOut: sum((part) => part.cpfOut),
      prices: sum((part) => part.prices),
      others: {
        for (final why in OtherChange.values)
          if (sum((part) => part.others[why] ?? Decimal.zero) case final all when !all.isZero)
            why: all,
      },
      mostRest: sum((part) => part.mostRest),
    );
  }

  /// The net worth at the end of the month before, and of this one.
  final Decimal from, to;

  /// What came in and what went out, without the CPF.
  final Decimal cameIn, wentOut;

  /// What the CPF got, and what was paid from it for good: not what paid back a loan, for example,
  /// because that is still theirs.
  final Decimal cpfIn, cpfOut;

  /// What prices and rates did.
  final Decimal prices;
  final Map<OtherChange, Decimal> others;

  /// How much [rest] can be from rounding alone.
  final Decimal mostRest;

  Decimal get kept => cameIn - wentOut;
  Decimal get cpf => cpfIn - cpfOut;
  Decimal get change => to - from;
  Decimal get other => others.values.fold(Decimal.zero, (sum, amount) => sum + amount);

  /// What nothing here explains, which is a mistake of the app if it isn't [isClosed].
  Decimal get rest => change - kept - cpf - prices - other;
  bool get isClosed => rest.abs() <= mostRest;
}
