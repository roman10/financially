import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../reports/report.dart' show firstMonth;
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/owners.dart';
import '../shared/period.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import 'account.dart';
import 'accounts.dart';
import '../shared/cover.dart';
import 'held.dart';
import 'needs.dart';
import 'spending.dart';

export 'account.dart' show AccountGap, AccountQuery, AccountShown, Holding, Later;
export 'accounts.dart' hide Accounts, isCard, isOwed;
export '../shared/cover.dart' show Known;
export 'needs.dart' show Need, NeedsQuery, WantedBalance;
export 'set_balance.dart';
export 'spending.dart' show Spending, SpendingQuery, SpendingRow;

typedef MonthWorth = ({Month month, Money worth});

/// How much of the net worth is one person's.
typedef PersonWorth = ({String name, Money worth});

/// Accounts that nobody has said the owner of, and what is in them.
typedef Nobodys = ({int accounts, Money worth});

/// Months whose net worth is only an estimate, because of accounts without files from then and things
/// without a price from then.
class Estimate {
  const Estimate({required this.months, required this.accounts, required this.units});
  final Set<Month> months;

  /// The names of what is estimated.
  final List<String> accounts, units;

  /// The first month after them.
  Month get until => months.reduce((a, b) => a.compareTo(b) > 0 ? a : b) + 1;
}

/// A rate that amounts were converted with.
class RateUsed {
  const RateUsed(this.text, this.day, this.opens);

  /// `US$1 = S$1.3012`
  final String text;

  /// `3 Nov`
  final String day;

  /// The transaction that shows it, or else the prices.
  final Place opens;
}

/// What people have, how far that is proven, and what it costs them to live, in one month.
class Overview {
  const Overview({
    required this.isCompany,
    required this.whose,
    required this.people,
    required this.nobodys,
    required this.months,
    required this.index,
    required this.day,
    required this.later,
    required this.oldest,
    required this.newest,
    required this.period,
    required this.line,
    required this.before,
    required this.estimate,
    required this.change,
    required this.leftOut,
    required this.groups,
    required this.idle,
    required this.cells,
    required this.rates,
    required this.isUntilFiles,
    required this.opensReport,
    this.uncounted = const [],
  });

  /// Whether the ledger is that of a business.
  final bool isCompany;

  /// Whose money it all is. That of everyone if the person asked for owns nothing any more.
  final Whose whose;

  /// What belongs to each at the end of the [month], whoever the rest is about. Empty if nobody has
  /// said whose any account is.
  final List<PersonWorth> people;

  /// What is in the total of everyone and in nobody's. Null if there is none, or no [people].
  final Nobodys? nobodys;

  /// The year of months that [cells] are for: the last one, or the one that ends with a [month] from
  /// before it.
  final List<Month> months;

  /// Of the month shown.
  final int index;
  Month get month => months[index];

  /// The day that [worth] is about, which is the last one of the month if that is over.
  final Day day;

  /// What is newer than [day]. Null if nothing is, or if the [month] isn't the [newest].
  final Later? later;

  /// The first month that the ledger has something for, and the newest one that most accounts have
  /// files for.
  final Month oldest, newest;

  /// The one that [line] is about, which isn't the one asked for if the ledger has nothing from that.
  final Period period;

  /// The net worth at the end of each month of the [period] that the ledger has something for, the
  /// oldest first.
  final List<MonthWorth> line;

  /// At the end of the month before the [line], which is what the period started with. Null if the
  /// ledger has nothing from then.
  final MonthWorth? before;

  /// Null if the whole [line] is known.
  final Estimate? estimate;

  /// How much it changed from the start of the period to the [month]. Null if that is nothing more
  /// than [change] says.
  ({Month since, Money change, bool isEstimate})? get changeInPeriod {
    final start = before ?? line.first;
    if (month - start.month < 2) return null;
    return (
      since: start.month,
      change: Money(worth.amount - start.worth.amount, worth.currency),
      isEstimate: estimate?.months.any((each) => each == start.month || each == month) ?? false,
    );
  }

  /// `Net worth`, or `Mei’s net worth`. That of a business is called its net assets.
  String get worthName => worthNameOf(whose, isCompany: isCompany);

  Money get worth => line.firstWhere((at) => at.month == month).worth;

  /// What the [worth] is made of, and how it came to that. Null if no report has the [month], because
  /// all that there is from then is what accounts started with.
  final Place? opensReport;

  /// What has to be known before anything can be counted. Empty if something is counted, because then
  /// the [worth] says something.
  final List<WantedBalance> uncounted;

  /// Since the month before. Null in the first one of the ledger.
  final Money? change;
  final List<LeftOut> leftOut;
  final List<AccountGroup> groups;

  /// What is in the accounts, and what is owed, which is above zero. Together they are the [worth].
  Money get owned => _sumOf((group) => !group.isOwed);
  Money get owed => _sumOf((group) => group.isOwed).negated;
  Money _sumOf(bool Function(AccountGroup) counts) =>
      sumOf([for (final group in groups.where(counts)) group.worth], worth.currency);

  /// How many accounts have a problem.
  int get withProblem => [
    for (final AccountGroup(:rows) in groups)
      for (final row in rows)
        if (row.problem.isNotEmpty) row,
  ].length;

  /// How many accounts aren't in [groups], because they were empty in all of [months].
  final int idle;

  /// How many cells there are of each kind.
  final Map<Known, int> cells;
  final List<RateUsed> rates;

  /// Whether [newest] is before this month because that is how far most files go.
  final bool isUntilFiles;

  /// The period to look back on with [month] in it: the same one if it has that, or else the
  /// shortest one that has.
  Period periodWith(Month month) {
    bool isIn((Month, Month) months) =>
        month.compareTo(months.$1) >= 0 && month.compareTo(months.$2) <= 0;
    return [
      period,
      for (final years in const [1, 3, 5]) LastYears(years),
    ].firstWhere((of) => isIn(of.within(oldest, newest)), orElse: () => const AllTime());
  }
}

/// The last month that most accounts have files for, or else that anything happened in. Null in an
/// empty ledger. With [among], only accounts that it is true for count.
Month? newestMonth(LedgerNow now, Day today, {bool Function(String account)? among}) {
  final all = now.ledger.book.transactions;
  final transactions = among == null ? all : transactionsIn(all, among);
  return now.cover.newestAt(today, among: among) ??
      transactions.where((t) => t.day.compareTo(today) <= 0).lastOrNull?.day.month ??
      transactions.lastOrNull?.day.month;
}

/// Those that did something to an account that [isIn] is true for.
List<BookedTransaction> transactionsIn(
  List<BookedTransaction> all,
  bool Function(String account) isIn,
) => [
  for (final transaction in all)
    if (transaction.postings.any((posting) => isIn(posting.account))) transaction,
];

/// How many years before the newest one the report of 12 months with [month] is.
int reportsBackTo(Month month, {required Month newest}) =>
    newest.compareTo(month) > 0 ? (newest - month) ~/ 12 : 0;

class OverviewQuery extends LedgerQuery<Overview?> {
  const OverviewQuery({
    this.month,
    this.period = const LastYears(1),
    this.whose = const Everyone(),
    required this.today,
  });

  /// The same for the accounts, whose month can be from any year.
  const OverviewQuery.ofAccounts({this.month, this.whose = const Everyone(), required this.today})
    : period = month == null ? const LastYears(1) : const AllTime();

  /// Null is the last month that most accounts have files for. One that isn't in the [period] is the
  /// last one of that.
  final Month? month;
  final Period period;
  final Whose whose;
  final Day today;
  @override
  Object? get given => (month, period, whose, today);

  /// Null if there is nothing to show yet.
  @override
  Overview? answer(LedgerNow now) {
    final transactions = now.ledger.book.transactions;
    final newest = newestMonth(now, today);
    if (newest == null) return null;
    final oldest = transactions.firstOrNull?.day.month ?? newest;
    final period = this.period.among(oldest, newest);
    final (first, last) = period.within(oldest, newest);
    final shown = switch (month) {
      final month? when month.compareTo(first) >= 0 && month.compareTo(last) <= 0 => month,
      _ => last,
    };
    final cells = monthsUntil(newest - shown < 12 ? newest : shown);
    // All that is needed is worked out at once and until the newest month, so that a month is worth
    // the same in every period.
    final start = first + -1, from = start.compareTo(cells.first) < 0 ? start : cells.first;
    final all = Wealth(now, monthsFrom(from, newest));
    final everyone = now.owners.everyone;
    final whose = switch (this.whose) {
      OnePerson(:final name) when !everyone.contains(name) => const Everyone(),
      final whose => whose,
    };
    final wealth = all.of(whose);
    MonthWorth at(Month month) => (month: month, worth: wealth.totalAt(month - from));
    final hasStart = first.compareTo(oldest) > 0;
    final index = shown - from, worth = wealth.totalAt(index);
    final accounts = Accounts(
      now,
      wealth,
      index,
      first: cells.first - from,
      count: cells.length,
      today: today,
    );
    final groups = accounts.groups;
    final shownCells = [
      for (final AccountGroup(:rows) in groups)
        for (final AccountRow(:cells) in rows) ...cells,
    ];
    final known = firstMonth(now),
        hasReport = shown == newest || shown.compareTo(known ?? newest) >= 0;
    final day = lastDayOf(shown, transactions, today: today);
    final people = [
      for (final name in everyone) (name: name, worth: all.of(OnePerson(name)).totalAt(index)),
    ];
    final line = [for (final month in monthsFrom(first, last)) at(month)];
    return Overview(
      isCompany: now.names.isCompany,
      whose: whose,
      people: people,
      nobodys: people.isEmpty ? null : _nobodys(now, all, people, index, cells),
      months: cells,
      index: shown - cells.first,
      day: day,
      later: shown == newest ? laterThan(now, shown, today: today, whose: whose) : null,
      oldest: oldest.compareTo(newest) > 0 ? newest : oldest,
      newest: newest,
      period: period,
      line: line,
      before: hasStart ? at(start) : null,
      estimate: _estimate(now, wealth, monthsFrom(hasStart ? start : first, last)),
      change: shown.compareTo(oldest) <= 0
          ? null
          : Money(worth.amount - wealth.totalAt(index - 1).amount, now.mainCurrency),
      leftOut: accounts.leftOut,
      groups: groups,
      idle: accounts.idle,
      cells: {
        for (final known in Known.values)
          known: shownCells.where((cell) => cell.known == known).length,
      },
      rates: _ratesIn(wealth.at(index), wealth),
      isUntilFiles: newest.compareTo(today.month) < 0 && now.cover.newestAt(today) == newest,
      opensReport: !hasReport
          ? null
          : ReportsPlace(
              kind: ReportKind.assets,
              back: reportsBackTo(shown, newest: newest),
              whose: whose,
              month: shown,
            ),
      uncounted:
          worth.amount.isZero &&
              groups.every((group) => group.worth.amount.isZero) &&
              line.every((at) => at.worth.amount.isZero) &&
              now.cover.accounts.every((cover) => cover.needsBalance)
          ? NeedsQuery.wantedBalances(now)
          : const [],
    );
  }

  static Estimate? _estimate(LedgerNow now, Wealth wealth, List<Month> of) {
    final months = <Month>{}, accounts = <String>{}, units = <String>{};
    for (final month in of) {
      final guessed = wealth.guessedAt(month - wealth.months.first);
      if (guessed == null) continue;
      months.add(month);
      accounts.addAll(guessed.accounts);
      units.addAll(guessed.units);
    }
    if (months.isEmpty) return null;
    return Estimate(
      months: months,
      accounts: [for (final account in accounts) now.names.of(account)]..sort(),
      units: [for (final unit in units) now.names.amount(Decimal.one, unit).called ?? unit]..sort(),
    );
  }

  static Nobodys? _nobodys(
    LedgerNow now,
    Wealth all,
    List<PersonWorth> people,
    int index,
    List<Month> months,
  ) {
    final from = months.first - all.months.first, to = from + months.length;
    final accounts = {
      for (final key in all.keys)
        if (all.isEver(key, from: from, to: to)) key.$1,
      for (final key in all.unknown) key.$1,
    }.where((account) => canBeOwned(account) && now.owners.of(account).isEmpty);
    if (accounts.isEmpty) return null;
    final theirs = sumOf([for (final person in people) person.worth], now.mainCurrency);
    return (
      accounts: accounts.length,
      worth: Money(all.totalAt(index).amount - theirs.amount, now.mainCurrency),
    );
  }

  List<RateUsed> _ratesIn(List<Pile> piles, Wealth wealth) {
    final used = <(String, String), PricePoint>{
      for (final Pile(:quote) in piles)
        for (final step in quote?.steps ?? const <PricePoint>[])
          // The price of units is with their account.
          if (!wealth.isUnits(step.of)) (step.of, step.currency): step,
    };
    return [
      for (final PricePoint(:of, :number, :currency, :day, :entryId)
          in used.values.toList()..sort((a, b) => a.of.compareTo(b.of)))
        RateUsed(
          _written(of, number, currency),
          day.near(today),
          entryId == null ? const PricesPlace() : TransactionsPlace(entryId: entryId),
        ),
    ];
  }

  /// For as many units as it takes to see a difference, such as `¥100 = S$0.8741`.
  static String _written(String of, Decimal number, String currency) {
    var units = Decimal.one;
    while ((number * units) < _tenth) {
      units = units * _ten;
    }
    final worth = (number * units).withScale(4).trimmed;
    final (symbol, digits, _) = Money(units, of).parts;
    return '$symbol$digits = ${Money(worth, currency).text}';
  }
}

final _ten = Decimal.parse('10'), _tenth = Decimal.parse('0.1');
