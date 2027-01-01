import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../overview/held.dart';
import '../overview/spending.dart' show allSpending;
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../shared/words.dart';
import 'lines.dart';
import 'sides.dart';

/// What a filter shows, above the list.
class AboutFilter {
  const AboutFilter({required this.title, required this.text, this.missing});

  /// “Groceries in November”
  final String title;

  /// How much it is, whether it adds up and what is usual.
  final String text;

  /// What is missing in the account. Null if nothing is, as far as the bank tells.
  final String? missing;
}

/// What a category or one of the tops above them is called.
String categoryName(Names names, String account) =>
    account == 'Expenses' ? 'Spending' : names.of(account);

AboutFilter aboutFilter(
  LedgerNow now,
  TransactionFilter filter,
  List<Line> found, {
  required Day today,
}) {
  final TransactionFilter(:account, :category, :period, :whose) = filter;
  final isOnlyAccount = filter == TransactionFilter(account: account, whose: whose);
  final isOnlyAccountAndPeriod =
      filter == TransactionFilter(account: account, period: period, whose: whose);
  final count = found.isEmpty ? 'No transactions' : counted(found.length, 'transaction');
  return AboutFilter(
    title: _title(now, filter, today),
    text: [
      if (account != null && isOnlyAccount)
        ..._balance(now, account, count, today, now.of(whose))
      else if (category != null)
        found.isEmpty
            ? '$count.'
            : '$count, ${_spent(found, isIncome: !isWithin(category, allSpending), now: now)}.'
      else
        _inAndOut(found, count, now, isInAccount: account != null),
      if (category != null &&
          period != null &&
          filter == TransactionFilter(category: category, period: period, whose: whose))
        if (period.month case final month?)
          ?_usual(now, category, month, whose)
        else
          ?_eachMonth(now, category, period, whose)
      else if (category != null && isWithin(category, allSpending))
        if (period?.month case final month?
            when filter ==
                TransactionFilter(
                  category: category,
                  period: period,
                  whose: whose,
                  isAsInReport: true,
                ))
          ?_before(now, category, month, whose),
    ].join(' '),
    missing: account != null && isOnlyAccountAndPeriod
        ? _missing(now, account, period, today)
        : null,
  );
}

/// What the payee of a transaction is called.
String payeeName(LedgerNow now, String entryId) => switch (now.ledger.entry(entryId)) {
  final Transaction entry when now.titleOf(entry).isNotEmpty => hideAmountsIn(now.titleOf(entry)),
  _ => 'Somebody who isn’t in the ledger any more',
};

String _title(LedgerNow now, TransactionFilter filter, Day today) {
  final all = _titleOfAll(now, filter, today);
  return switch (filter.whose) {
    Everyone() => all,
    OnePerson(:final name) when all.isEmpty => '$name’s part of everything',
    OnePerson(:final name) => '$all, $name’s part',
  };
}

String _titleOfAll(LedgerNow now, TransactionFilter filter, Day today) {
  final names = now.names;
  final TransactionFilter(:account, :category, :period, :payeeOf, :isUnsorted, :search) = filter;
  final about = [
    if (isUnsorted) 'Not sorted yet',
    if (payeeOf != null) payeeName(now, payeeOf),
    if (category != null)
      '${categoryName(names, category)}${switch (filter) {
        TransactionFilter(isAsInReport: false) => '',
        // What is proposed counts elsewhere then.
        _ when isToReview(category) => ', without what is proposed',
        _ => ', with what is proposed',
      }}',
    if (account != null) names.of(account),
  ].join(', ');
  final named = switch (period?.near(today)) {
    null => about,
    final span when about.isEmpty => span,
    // “from September to November”
    final span when span.contains(' to ') => '$about from $span',
    final span => '$about in $span',
  };
  if (search.trim().isEmpty) return named;
  return named.isEmpty ? '“${search.trim()}”' : '“${search.trim()}” in $named';
}

/// What it comes to in the main currency, like the spending on the first screen. What has no rate
/// stays apart.
String _spent(List<Line> found, {required bool isIncome, required LedgerNow now}) {
  final main = now.mainCurrency, others = <Put>[], apart = <Put>[];
  var sum = Decimal.zero;
  for (final (:row, :counted, inFile: _, category: _) in found) {
    for (final put in counted) {
      final rate = now.prices.of(put.currency, currency: main, on: row.day);
      if (rate == null) {
        apart.add(put);
        continue;
      }
      sum += put.number * rate.number;
      if (put.currency != main) others.add(put);
    }
  }
  Decimal signed(Decimal number) => isIncome ? number : -number;
  String write(Iterable<Put> puts) => listed([
    for (final MapEntry(key: currency, value: total) in totalsOf(puts).entries)
      Money(signed(total), currency).text,
  ]);
  final all = [
    if (!sum.isZero || apart.isEmpty) inCents(signed(sum), main).text,
    if (apart.isNotEmpty) write(apart),
  ];
  final converted = write(others);
  return '${listed(all)}${converted.isEmpty ? '' : ', with $converted at the last rate known then'}';
}

String _inAndOut(List<Line> found, String count, LedgerNow now, {required bool isInAccount}) {
  final all = found.expand((line) => line.counted);
  final came = totalsOf(all.where((put) => put.number.sign > 0));
  final went = totalsOf(all.where((put) => put.number.isNegative).map((put) => put.turned));
  // In one account they count like anything else.
  final transfers = isInAccount ? 0 : found.where((line) => line.row.isTransfer).length;
  final sums = [
    if (went.isNotEmpty) '${_sum(went, now)} went out',
    if (came.isNotEmpty) '${_sum(came, now)} came in',
  ].join(' and ');
  if (sums.isEmpty) return '$count.';
  return '$count. $sums${transfers == 0 ? '' : ', without ${counted(transfers, 'transfer')}'}.';
}

/// Amounts in several currencies stay apart, so that a person can add up the list and get them.
String _sum(Map<String, Decimal> totals, LedgerNow now) {
  final main = now.mainCurrency, others = totals.keys.where((c) => c != main).toList()..sort();
  return listed([
    if (totals.containsKey(main) || others.isEmpty) Money(totals[main] ?? Decimal.zero, main).text,
    for (final currency in others) Money(totals[currency]!, currency).text,
  ]);
}

String? _usual(LedgerNow now, String category, Month month, Whose whose) {
  final totals = isWithin(category, 'Income') ? now.incomeOf(whose) : now.spendingOf(whose);
  final usual = totals.usual([category], month);
  return usual == null || usual.amount.isZero ? null : 'A usual month is ${usual.whole}.';
}

/// The same for what counts as in a report. It isn't called usual, because a report has another
/// number for that: the middle one of its year.
String? _before(LedgerNow now, String category, Month month, Whose whose) {
  final before = now.spendingAsInReport(whose).usual([category], month);
  return before == null || before.amount.isZero
      ? null
      : 'The months before came to ${before.whole} on average.';
}

/// What several months come to for each of them. Null if that is nothing, or if the ledger doesn't
/// have all of them.
String? _eachMonth(LedgerNow now, String category, MonthRange period, Whose whose) {
  final totals = isWithin(category, 'Income') ? now.incomeOf(whose) : now.spendingOf(whose);
  final each = totals.eachMonth([category], period);
  return each == null || each.amount.isZero ? null : 'That is ${each.whole} a month.';
}

/// What an account holds, and whether the bank says the same. If it is about one person, how much of it
/// is theirs.
List<String> _balance(
  LedgerNow now,
  String account,
  String count,
  Day today,
  Belongings belongings,
) {
  final states = [
    for (final state in now.ledger.bankAccounts)
      if (isWithin(state.name, account) && belongings.of(state.name) != null) state,
  ];
  if (states.isEmpty) return ['$count.'];
  final withBalance = states.where((state) => state.openingKnown && !state.onlyTrades).toList();
  if (withBalance.isEmpty) {
    return [
      '$count.',
      states.every((state) => state.onlyTrades)
          ? 'The files show what was bought and sold here, but no balance.'
          : 'The bank gives no balance to check against.',
    ];
  }
  final balances = now.ledger.book.balances(),
      held = <String, Decimal>{},
      all = <String, Decimal>{};
  final shares = <Share>[];
  for (final BankAccountState(:name, :currency) in withBalance) {
    final share = belongings.of(name)!, balance = balances[name]?[currency] ?? Decimal.zero;
    shares.add(share);
    all[currency] = (all[currency] ?? Decimal.zero) + balance;
    held[currency] = (held[currency] ?? Decimal.zero) + share.of(balance, currency);
  }
  // Of several accounts, somebody can have different parts.
  final part = {for (final share in shares) share.text}.singleOrNull ?? 'part';
  final isPart = shares.any((share) => !share.isWhole);
  final last = withBalance
      .map((state) => state.last)
      .nonNulls
      .fold<Day?>(null, (a, b) => a == null || a.compareTo(b) < 0 ? b : a);
  return [
    '${_sum(held, now)}${last == null ? '' : ' on ${last.longNear(today)}'}${isPart ? ', $part of ${_sum(all, now)}' : ''}.',
    if (_mismatches(now, account, null).isEmpty) ?_proof(now, withBalance, today),
    if (withBalance.length < states.length)
      'The bank gives no balance in ${listed([for (final state in states)
        if (!withBalance.contains(state)) state.currency])}.',
  ];
}

/// How far the bank's own balances agree.
String? _proof(LedgerNow now, List<BankAccountState> states, Day today) {
  final checked = <(String, String), Day>{};
  for (final balance in now.ledger.entries.whereType<Balance>()) {
    checked[(balance.account, balance.currency)] = balance.day;
  }
  Day? until;
  for (final BankAccountState(:name, :currency, :last) in states) {
    final day = checked[(name, currency)];
    if (day == null) return null;
    if (last != null && day.compareTo(last) < 0 && (until == null || day.compareTo(until) < 0)) {
      until = day;
    }
  }
  // It is the balance at the start of that day.
  return until == null
      ? 'Adds up to the bank’s own balance.'
      : 'Added up to the bank’s own balance until ${until.addDays(-1).longNear(today)}.';
}

List<Mismatch> _mismatches(LedgerNow now, String account, MonthRange? period) => [
  for (final AccountCover(:state, :mismatches) in now.cover.accounts)
    if (isWithin(state.name, account))
      for (final mismatch in mismatches)
        if (mismatch.gap case BalanceGap(:final from, :final to)
            when period == null ||
                to.compareTo(period.first.first) > 0 &&
                    (from == null || from.compareTo(period.last.last) <= 0))
          mismatch,
]..sort((a, b) => a.gap.to.compareTo(b.gap.to));

String? _missing(LedgerNow now, String account, MonthRange? period, Day today) {
  final all = _mismatches(now, account, period);
  if (all.isEmpty) return null;
  return '${all.last.describe(today)}${all.length == 1 ? '' : ', and there is more before that'}.';
}
