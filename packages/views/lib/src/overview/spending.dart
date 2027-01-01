import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isOwned;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../reports/flows.dart';
import '../review/proposed.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../transactions/sides.dart';
import 'held.dart';
import 'overview.dart' show newestMonth, reportsBackTo;

/// What one category cost in a month.
class SpendingRow {
  const SpendingRow({
    required this.name,
    required this.amount,
    required this.proposed,
    required this.usual,
    required this.opens,
    this.count = 1,
  });
  final String name;

  /// How many categories it is together.
  final int count;
  final Money amount;

  /// How much of [amount] is here only because the app proposes it.
  final Money proposed;
  bool get isProposed => !proposed.amount.isZero;

  /// In a usual month. Null if there aren't enough months that are sorted to tell.
  final Money? usual;
  final Place opens;
}

/// What came in and what was spent in one month, as a report has it. Money in other currencies is in
/// [currency] too, at the rate of its day.
class Spending {
  const Spending({
    required this.isCompany,
    required this.whose,
    required this.month,
    required this.currency,
    required this.isSoFar,
    required this.cameIn,
    required this.sorted,
    required this.unsorted,
    required this.proposed,
    required this.paidFromCpf,
    required this.rows,
    required this.cameInWithoutRate,
    required this.withoutRate,
    required this.tradesApart,
    required this.reportsBack,
  });

  /// Whether the ledger is that of a business.
  final bool isCompany;
  final Whose whose;
  final Month month;
  final String currency;

  /// Whether the month isn't over yet in the files.
  final bool isSoFar;

  /// Without what went to the CPF.
  final Money cameIn;

  /// What went to a category, and what nobody has said the purpose of.
  final Money sorted, unsorted;

  /// How much of [sorted] is only there because the app proposes it.
  final Money proposed;
  Money get wentOut => sumOf([sorted, unsorted], currency);

  /// Below zero if more went out than came in. In whole dollars, and what the two whole amounts beside
  /// it leave, as in a report.
  Money get kept => Money(cameIn.amount.withScale(0) - wentOut.amount.withScale(0), currency);

  /// What the CPF paid, which isn't in anything else here.
  final Money paidFromCpf;

  /// The largest first. A few small ones can be together in the last one.
  final List<SpendingRow> rows;

  /// What came in and what went out that no rate leads to [currency] for, so that it isn't in
  /// anything else here.
  final List<Money> cameInWithoutRate, withoutRate;

  /// How many trades had a cost that nobody has sorted and that the app can't ask about, so that it
  /// isn't in anything else here.
  final int tradesApart;

  /// How many years before the newest one the report with this month is.
  final int reportsBack;

  /// Everything in the month, as those trades have no category to look for.
  Place get opensTrades => TransactionsPlace(
    filter: TransactionFilter(period: month.only, whose: whose),
  );

  Place get opens => _placeOf(allSpending, month, whose);

  /// Only what no category has yet.
  Place get opensUnsorted => proposed.amount.isZero
      ? TransactionsPlace(
          filter: TransactionFilter(
            category: allSpending,
            period: month.only,
            isUnsorted: true,
            whose: whose,
          ),
        )
      : _placeOf(expensesToReview, month, whose, isAsInReport: true);

  Place get opensCameIn => _reportOf(ReportKind.income);
  Place get opensKept => _reportOf(isCompany ? ReportKind.income : ReportKind.cash);
  Place _reportOf(ReportKind kind) =>
      ReportsPlace(kind: kind, back: reportsBack, whose: whose, month: month);

  /// The category that is furthest above a usual month, and by how much. Null if that is little
  /// for the category, or little beside everything else.
  (String name, Money by)? get above {
    final all = sumOf([for (final row in rows) ?row.usual], currency).amount;
    final candidates = [
      for (final SpendingRow(:name, :amount, :usual) in rows)
        if (usual != null)
          if (amount.amount - usual.amount case final by
              when by * _five > usual.amount && by * _twenty > all)
            (name, Money(by, currency)),
    ]..sort((a, b) => b.$2.amount.compareTo(a.$2.amount));
    return candidates.firstOrNull;
  }
}

final _five = Decimal.parse('5'), _twenty = Decimal.parse('20');

/// The filter for everything that was spent.
const allSpending = 'Expenses';

/// With more categories in a month, the smallest share a row.
const _mostRows = 12;

/// A year of months to compare with. It takes three to call something usual.
const _comparedMonths = 12, _fewestMonths = 3;

Place _placeOf(String category, Month month, Whose whose, {bool isAsInReport = false}) =>
    TransactionsPlace(
      filter: TransactionFilter(
        category: category,
        period: month.only,
        whose: whose,
        isAsInReport: isAsInReport,
      ),
    );

/// The end of a month, or the last day that something happened if the month isn't over.
Day lastDayOf(Month month, List<BookedTransaction> transactions, {required Day today}) {
  if (month != today.month) return month.last;
  return transactions.where((t) => t.day.month == month).lastOrNull?.day ?? today;
}

/// What came in and went out in the month that the first screen shows.
///
/// Apart from the `OverviewQuery`, so that nobody waits for the net worth until everything is
/// matched, which it takes to know what counts under what is proposed for it.
class SpendingQuery extends LedgerQuery<Spending> {
  const SpendingQuery({required this.month, required this.whose, required this.today});
  final Month month;
  final Whose whose;
  final Day today;
  @override
  Object? get given => (month, whose, today);

  @override
  Spending answer(LedgerNow now) => now
      .spendingAsInReport(whose)
      .inMonth(
        month,
        isSoFar: lastDayOf(month, now.ledger.book.transactions, today: today) != month.last,
        names: now.names,
        cameIn: inCents(Flows.of(now, whose).sumsIn(month).cameIn, now.mainCurrency),
        cameInWithoutRate: now.incomeOf(whose).withoutRateIn(month),
        reportsBack: switch (newestMonth(now, today)) {
          final newest? => reportsBackTo(month, newest: newest),
          null => 0,
        },
      );
}

/// What the categories below one top add up to in each month, in the main currency.
class CategoryTotals {
  /// With [proposed], what isn't sorted counts under what is surely proposed for it. What was paid
  /// from an account that [isCpf] stays apart.
  factory CategoryTotals.of(
    LedgerNow now,
    String top,
    Whose whose, {
    Proposed? proposed,
    bool Function(String account)? isCpf,
  }) {
    final belongings = now.of(whose);
    final byMonth = <Month, Map<String, Decimal>>{}, withoutRate = <Month, Map<String, Decimal>>{};
    final unsaid = <Month, Map<String, Decimal>>{}, byCpf = <Month, Decimal>{};
    final trades = <Month, int>{};
    void add(Map<Month, Map<String, Decimal>> to, Day day, String key, Decimal amount) {
      final sums = to[day.month] ??= {};
      sums[key] = (sums[key] ?? Decimal.zero) + amount;
    }

    for (final transaction in now.ledger.book.transactions) {
      final BookedTransaction(:day, :postings, :isTrade, :unsaidMoney) = transaction;
      // What units cost isn't spent, but nobody has to sort it either.
      bool isApart(String account) => isTrade && isToReview(account);
      final own = [
        for (final BookedPosting(:account, :number, :currency) in postings)
          if (isOwned(account) && account != inTransit)
            (account: account, currency: currency, number: number),
      ];
      if (whose is! Everyone && !own.any((put) => belongings.of(put.account) != null)) continue;
      // Where the money of a sale went isn't a cost.
      if (postings.any((p) => p != unsaidMoney && isWithin(p.account, top) && isApart(p.account))) {
        trades[day.month] = (trades[day.month] ?? 0) + 1;
      }
      for (final BookedPosting(:account, :number, :currency) in postings) {
        if (!isWithin(account, top) || isApart(account)) continue;
        final rate = now.prices.of(currency, currency: now.mainCurrency, on: day);
        var part = belongings.partOf(number, currency, own);
        if (isCpf != null && own.any((put) => isCpf(put.account))) {
          final cpf = belongings
              .divided(number, currency, own)
              .where((part) => part.account != null && isCpf(part.account!))
              .fold(Decimal.zero, (sum, part) => sum + part.number);
          part -= cpf;
          if (rate != null) {
            byCpf[day.month] = (byCpf[day.month] ?? Decimal.zero) + cpf * rate.number;
          }
          if (part.isZero) continue;
        }
        // Money that comes from a category is below zero in a transaction.
        final amount = top == allSpending ? part : -part;
        if (rate == null) {
          add(withoutRate, day, currency, amount);
          continue;
        }
        final category = proposed?.categoryFor(transaction.entry, account);
        add(byMonth, day, category ?? account, amount * rate.number);
        if (category != null) add(unsaid, day, category, amount * rate.number);
      }
    }
    return CategoryTotals._(
      byMonth,
      unsaid,
      withoutRate,
      byCpf,
      trades,
      now.mainCurrency,
      belongings,
      isAnySure: proposed?.isAnySure ?? false,
      isCompany: now.names.isCompany,
    );
  }
  CategoryTotals._(
    this._byMonth,
    this._unsaid,
    this._withoutRate,
    this._byCpf,
    this._trades,
    this._currency,
    this._belongings, {
    required this._isAnySure,
    required this._isCompany,
  });

  /// [_unsaid] is how much of [_byMonth] is there only because it is proposed.
  final Map<Month, Map<String, Decimal>> _byMonth, _unsaid, _withoutRate;
  final Map<Month, Decimal> _byCpf;
  final Map<Month, int> _trades;
  final bool _isAnySure;
  final bool _isCompany;
  final String _currency;
  final Belongings _belongings;

  Map<String, Decimal> _in(Month month) => _byMonth[month] ?? const {};

  /// `Expenses:Food:Lunch` counts as food.
  Decimal _sum(Month month, Iterable<String> categories) => _of(_in(month), categories);

  static Decimal _of(Map<String, Decimal> sums, Iterable<String> categories) => sums.entries.fold(
    Decimal.zero,
    (sum, entry) =>
        categories.any((category) => isWithin(entry.key, category)) ? sum + entry.value : sum,
  );

  late final Month? _first = _byMonth.keys.fold(
    null,
    (first, month) => first == null || month.compareTo(first) < 0 ? month : first,
  );

  /// The months before [month] that say what is usual. One where most isn't sorted yet says nothing
  /// about any category, and the first one of a ledger is rarely whole.
  List<Month> _comparedWith(Month month) => [
    if (_first case final first?)
      for (var back = 1; back <= _comparedMonths; back++)
        if (month + -back case final before
            when before.compareTo(first) > 0 && _isMostlySorted(_in(before)))
          before,
  ];

  static bool _isMostlySorted(Map<String, Decimal> totals) {
    var sorted = Decimal.zero, unsorted = Decimal.zero;
    totals.forEach((category, amount) {
      if (isToReview(category)) {
        unsorted += amount.abs();
      } else {
        sorted += amount.abs();
      }
    });
    return sorted > unsorted;
  }

  /// What some categories add up to in a usual month, going by those before [month]. Null if there
  /// aren't enough of them to tell.
  Money? usual(Iterable<String> categories, Month month) {
    final compared = _comparedWith(month);
    if (compared.length < _fewestMonths) return null;
    final all = compared.fold(Decimal.zero, (sum, before) => sum + _sum(before, categories));
    return inCents(all / Decimal.parse('${compared.length}'), _currency);
  }

  /// What some categories add up to in a month.
  Money of(Iterable<String> categories, Month month) => inCents(_sum(month, categories), _currency);

  /// What some categories add up to in each month of a period, on average. Null if the ledger starts
  /// after it does, or ends before.
  Money? eachMonth(Iterable<String> categories, MonthRange period) {
    final months = period.months, last = _byMonth.keys.fold(months.first, _later);
    if (_first == null || _first.compareTo(period.first) > 0 || last.compareTo(period.last) < 0) {
      return null;
    }
    final all = months.fold(Decimal.zero, (sum, month) => sum + _sum(month, categories));
    return inCents(all / Decimal.parse('${months.length}'), _currency);
  }

  static Month _later(Month a, Month b) => a.compareTo(b) < 0 ? b : a;

  /// What no rate leads to the main currency for in a month.
  List<Money> withoutRateIn(Month month) => [
    for (final MapEntry(:key, :value) in (_withoutRate[month] ?? const {}).entries)
      if (!value.isZero) Money(value, key),
  ];

  Spending inMonth(
    Month month, {
    required bool isSoFar,
    required Names names,
    required Money cameIn,
    required List<Money> cameInWithoutRate,
    required int reportsBack,
  }) {
    Money costOf(Iterable<String> categories) => of(categories, month);
    Money proposedOf(Iterable<String> categories) =>
        inCents(_of(_unsaid[month] ?? const {}, categories), _currency);
    // One row for food, whatever kind of food.
    final categories = {
      for (final month in [month, ..._comparedWith(month)])
        for (final account in _in(month).keys)
          if (!isToReview(account)) account.split(':').take(2).join(':'),
    };
    SpendingRow rowOf(Iterable<String> categories, {String? name}) => SpendingRow(
      name: name ?? names.of(categories.single),
      amount: costOf(categories),
      proposed: proposedOf(categories),
      usual: usual(categories, month),
      opens: name == null
          ? _placeOf(categories.single, month, _belongings.whose, isAsInReport: _isAnySure)
          : _placeOf(allSpending, month, _belongings.whose),
      count: categories.length,
    );
    final unsorted = costOf([expensesToReview]);
    bool isWorthARow(SpendingRow row) =>
        !row.amount.amount.isZero ||
        // Only once everything is sorted is it certain that nothing was spent on it.
        unsorted.amount.isZero && !(row.usual?.amount.isZero ?? true);
    final rows = [
      for (final category in categories)
        if (rowOf([category]) case final row when isWorthARow(row)) (category, row),
    ]..sort(_byAmount);
    final small = rows.length > _mostRows
        ? rows.sublist(_mostRows - 1)
        : const <(String, SpendingRow)>[];
    return Spending(
      isCompany: _isCompany,
      whose: _belongings.whose,
      month: month,
      currency: _currency,
      isSoFar: isSoFar,
      cameIn: cameIn,
      sorted: costOf(categories),
      unsorted: unsorted,
      proposed: proposedOf(categories),
      paidFromCpf: inCents(_byCpf[month] ?? Decimal.zero, _currency),
      rows: [
        for (final (_, row) in rows.take(rows.length - small.length)) row,
        if (small.isNotEmpty)
          rowOf([for (final (category, _) in small) category], name: '${small.length} others'),
      ],
      cameInWithoutRate: cameInWithoutRate,
      withoutRate: withoutRateIn(month),
      tradesApart: _trades[month] ?? 0,
      reportsBack: reportsBack,
    );
  }

  static int _byAmount((String, SpendingRow) a, (String, SpendingRow) b) {
    final byAmount = b.$2.amount.amount.compareTo(a.$2.amount.amount);
    if (byAmount != 0) return byAmount;
    final (usual, other) = (a.$2.usual?.amount, b.$2.usual?.amount);
    return usual == null || other == null ? a.$1.compareTo(b.$1) : other.compareTo(usual);
  }
}
