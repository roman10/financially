import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/opens.dart';
import '../shared/owners.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../transactions/lines.dart';
import '../transactions/transactions.dart';
import 'accounts.dart';
import 'held.dart';
import 'overview.dart';
import 'spending.dart' show lastDayOf;

/// Transactions from after the day that the balances are from, which aren't in them yet.
typedef Later = ({int count, Place opens});

/// What there is from after [shown]. Null if there is nothing.
Later? laterThan(
  LedgerNow now,
  Month shown, {
  required Day today,
  required Whose whose,
  String? account,
}) {
  final last = now.ledger.book.transactions.lastOrNull?.day.month;
  if (last == null || last.compareTo(shown) <= 0) return null;
  final filter = TransactionFilter(
    account: account,
    period: MonthRange(shown + 1, last),
    whose: whose,
  );
  final count = Lines.of(now).where(filter, today: today).length;
  return count == 0 ? null : (count: count, opens: TransactionsPlace(filter: filter));
}

/// One of the things in an account: money in a currency, or units of an investment.
typedef Holding = ({
  Money amount,

  /// In the main currency. Null if no price is known.
  Money? worth,

  /// The day of that price. Null for money.
  Day? asOf,
});

/// Where the rows of an account don't lead to the bank's balance, in a sentence, and what shows it.
typedef AccountGap = ({String text, Place opens});

/// All about one account.
class AccountShown {
  const AccountShown({
    required this.row,
    required this.group,
    required this.whose,
    required this.owners,
    required this.whole,
    required this.month,
    required this.newest,
    required this.day,
    required this.later,
    required this.months,
    required this.line,
    required this.estimated,
    required this.holdings,
    required this.gaps,
    required this.canEdit,
    required this.list,
  });

  /// The same as in the list of accounts.
  final AccountRow row;

  /// What kind of account it is, such as “Cash”.
  final String group;

  /// Whose part of it this is about. That is everyone's if the person asked for has none.
  final Whose whose;

  /// Everybody who has a part of it. Empty if nobody has said.
  final List<String> owners;

  /// What all of it is worth, if this is only about somebody's part.
  final Money? whole;

  /// The month shown, and the last one that most accounts have files for.
  final Month month, newest;

  /// The day that the balance is from.
  final Day day;

  /// What is newer than that. Null if nothing is, or if the [month] isn't the [newest].
  final Later? later;

  /// Those that the cells of the [row] are for.
  final List<Month> months;

  /// What it was worth at the end of those months, from the first that the ledger knows something about
  /// it in. Empty if its balance isn't known.
  final List<MonthWorth> line;

  /// The months of the [line] with a price from later.
  final Set<Month> estimated;

  /// What is in it, unless that is only money in the main currency.
  final List<Holding> holdings;

  /// The newest first.
  final List<AccountGap> gaps;

  /// Whether a person can say things about it, such as its name.
  final bool canEdit;

  /// Its transactions, newest first.
  final TransactionList list;
}

/// What an account holds, how that came about and how far it is proven.
class AccountQuery extends LedgerQuery<AccountShown?> {
  const AccountQuery(
    this.account, {
    this.whose = const Everyone(),
    this.month,
    required this.today,
  });
  final String account;
  final Whose whose;

  /// Null is the last month that most accounts have files for.
  final Month? month;
  final Day today;
  @override
  Object? get given => (account, whose, month, today);

  /// Null if there is no such account.
  @override
  AccountShown? answer(LedgerNow now) {
    final newest = newestMonth(now, today);
    if (newest == null) return null;
    final oldest = now.ledger.book.transactions.firstOrNull?.day.month ?? newest;
    final shown = switch (month) {
      final month? when month.compareTo(oldest) >= 0 && month.compareTo(newest) <= 0 => month,
      _ => newest,
    };
    final months = monthsUntil(newest - shown < 12 ? newest : shown);
    // The month before is needed for what changed in the first one.
    final all = Wealth(now, monthsFrom(months.first + -1, newest));
    final share = whose.shareOf(now.owners.of(account));
    final isTheirs = share != null || account == inTransit && all.of(whose).has(account);
    final wealth = isTheirs ? all.of(whose) : all;
    Accounts accountsIn(Wealth wealth) => Accounts(
      now,
      wealth,
      shown - wealth.months.first,
      first: 1,
      count: months.length,
      today: today,
      keep: account,
    );
    (String, AccountRow)? find(Accounts accounts) {
      for (final AccountGroup(:name, :rows) in accounts.groups) {
        for (final row in rows) {
          if (row.account == account) return (name, row);
        }
      }
      return null;
    }

    final accounts = accountsIn(wealth), found = find(accounts);
    if (found == null) return null;
    final (group, row) = found;
    final whoseShown = wealth.belongings.whose;
    final line = [
      for (final at in accounts.lineOf(account))
        if (row.worth != null && months.contains(at.month)) at,
    ];
    return AccountShown(
      row: row,
      group: group,
      whose: whoseShown,
      owners: now.owners.of(account),
      whole: isTheirs && !(share ?? Share.whole).isWhole ? find(accountsIn(all))?.$2.worth : null,
      month: shown,
      newest: newest,
      day: lastDayOf(shown, now.ledger.book.transactions, today: today),
      later: shown == newest
          ? laterThan(now, shown, today: today, whose: whoseShown, account: account)
          : null,
      months: months,
      line: [for (final at in line) (month: at.month, worth: at.worth)],
      estimated: {
        for (final at in line)
          if (at.isEstimate) at.month,
      },
      holdings: _holdings(now, wealth.at(shown - wealth.months.first)),
      gaps: _gaps(now, shown),
      canEdit: canBeOwned(account) && openOf(now.ledger, account) != null,
      list: TransactionsQuery(
        TransactionFilter(
          account: account,
          whose: account == inTransit ? const Everyone() : whoseShown,
        ),
        today: today,
      ).answer(now),
    );
  }

  List<Holding> _holdings(LedgerNow now, List<Pile> piles) {
    final all = <Holding>[
      for (final Pile(:account, :amount, :isUnits, :worth, :quote) in piles)
        if (account == this.account)
          (amount: amount, worth: worth, asOf: isUnits ? quote?.steps.firstOrNull?.day : null),
    ];
    return all.every((one) => one.amount.currency == now.mainCurrency) ? const [] : all;
  }

  List<AccountGap> _gaps(LedgerNow now, Month shown) {
    final all = [
      for (final AccountCover(:state, :mismatches) in now.cover.accounts)
        if (state.name == account)
          for (final mismatch in mismatches)
            if ((mismatch.gap.from?.compareTo(shown.last) ?? -1) <= 0) mismatch,
    ]..sort((a, b) => b.gap.to.compareTo(a.gap.to));
    return [
      for (final mismatch in all) (text: '${mismatch.describe(today)}.', opens: mismatch.opens),
    ];
  }
}
