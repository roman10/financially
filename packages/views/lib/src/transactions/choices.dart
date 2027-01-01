import 'package:ledger/ledger.dart' show Day;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import 'about.dart';
import 'sides.dart';

/// What the list can be filtered by, as far as there is something to find.
class FilterChoices {
  const FilterChoices({
    required this.accounts,
    required this.categories,
    required this.months,
    required this.periods,
    required this.hasUnsorted,
    this.payee,
  });

  /// Where the person has money, by name.
  final List<Category> accounts;

  /// All spending and all income, then each category by name.
  final List<Category> categories;

  /// Newest first.
  final List<Month> months;

  /// Several months at once, with what each is called: what is chosen now if it isn't one of the
  /// others, then the last few months, then each year.
  final List<({MonthRange period, String name})> periods;
  final bool hasUnsorted;

  /// The payee that the list is about, with [TransactionFilter.payeeOf]. Null if it is about all.
  final ({String entryId, String name})? payee;
}

class FilterChoicesQuery extends LedgerQuery<FilterChoices> {
  const FilterChoicesQuery([this.filter = const TransactionFilter(), this.today]);

  /// What it is now, which another screen can have set to something that isn't usually offered.
  final TransactionFilter filter;

  /// Null is a day in the newest month.
  final Day? today;
  @override
  Object? get given => (filter.account, filter.category, filter.period, filter.payeeOf, today);

  @override
  FilterChoices answer(LedgerNow now) {
    final accounts = <String>{}, categories = <String>{}, months = <Month>{};
    var hasUnsorted = false;
    for (final side in Sides.of(now).all) {
      accounts.addAll(side.ownAccounts);
      categories.addAll(side.purposes.map((put) => put.account).where(isCategory));
      months.add(side.entry.day.month);
      hasUnsorted = hasUnsorted || side.isUnsorted;
    }
    List<Category> named(Iterable<String> accounts) =>
        [for (final account in accounts) (account: account, name: now.names.of(account))]
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final TransactionFilter(:account, :category, :period, :payeeOf) = filter;
    accounts.addAll([?account]);
    if (category != null && category != 'Expenses' && category != 'Income') {
      categories.add(category);
    }
    if (period?.month case final month?) months.add(month);
    final sorted = months.toList()..sort((a, b) => b.compareTo(a));
    return FilterChoices(
      accounts: named(accounts),
      categories: [
        for (final top in ['Expenses', 'Income'])
          if (category == top || categories.any((account) => isWithin(account, top)))
            (account: top, name: categoryName(now.names, top)),
        ...named(categories),
      ],
      months: sorted,
      periods: _periodsIn(sorted, period, now.financialYear),
      hasUnsorted: hasUnsorted,
      payee: payeeOf == null ? null : (entryId: payeeOf, name: payeeName(now, payeeOf)),
    );
  }

  /// [months] are the newest first.
  List<({MonthRange period, String name})> _periodsIn(
    List<Month> months,
    MonthRange? chosen,
    FinancialYear financial,
  ) {
    if (months.isEmpty) return const [];
    // An entry can have a day that is still to come, which isn't one of the last months.
    final now = today?.month;
    final newest = now == null
        ? months.first
        : months.where((month) => month.compareTo(now) <= 0).firstOrNull ?? months.first;
    final usual = [
      for (final count in [3, 12])
        // At the end of a year, the last twelve are that year.
        if (months.length > count && (count < 12 || !financial.isLast(newest)))
          (period: MonthRange(newest + (1 - count), newest), name: 'Last $count months'),
      for (final year in {for (final month in months) financial.of(month)})
        (period: financial.months(year), name: financial.nameOf(year)),
    ];
    return [
      if (chosen != null && chosen.month == null && !usual.any((one) => one.period == chosen))
        (period: chosen, name: capital(chosen.near(today ?? newest.last))),
      ...usual,
    ];
  }
}

/// Categories for money that came in or went out, those that are used most first. A person can also
/// get money back that they spent, so what came in can be for either. A business also gives money back,
/// which is there [withRefunds], and its owner's money is there [withOwners].
List<Category> categoriesFor(
  LedgerNow now, {
  required bool isIncome,
  bool withRefunds = false,
  bool withOwners = false,
}) {
  final uses = <String, int>{};
  for (final side in Sides.of(now).all) {
    // The app chose those.
    if (side.isTrade) continue;
    for (final (:account, currency: _, number: _) in side.purposes) {
      uses[account] = (uses[account] ?? 0) + 1;
    }
  }
  final fitting = [
    for (final (index, category) in now.names.categories.indexed)
      if (isOwnersMoney(category.account)
          ? withOwners
          : isIncome ||
                isWithin(category.account, 'Expenses') ||
                withRefunds && now.names.isRefunded(category.account))
        (index, category),
  ];
  int rank(Category category) => switch (category.account) {
    final account when isWithin(account, 'Income') => isIncome ? 0 : 2,
    final account when isOwnersMoney(account) => account == putInByOwner && isIncome ? 0 : 2,
    _ => 1,
  };
  fitting.sort((a, b) {
    final byKind = rank(a.$2).compareTo(rank(b.$2));
    if (byKind != 0) return byKind;
    final byUse = (uses[b.$2.account] ?? 0).compareTo(uses[a.$2.account] ?? 0);
    return byUse != 0 ? byUse : a.$1.compareTo(b.$1);
  });
  return [for (final (_, category) in fitting) category];
}
