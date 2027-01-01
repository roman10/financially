import 'package:ledger/ledger.dart';

/// A line for each place where the balances of an account don't fit, or of only [accounts].
/// Balances after it that are wrong for the same reason are only counted.
List<String> describeGaps(Book book, {Set<String>? accounts}) {
  final byAccount = <(String, String), List<BalanceGap>>{};
  for (final gap in book.gaps) {
    if (!(accounts?.contains(gap.account) ?? true)) continue;
    (byAccount[(gap.account, gap.currency)] ??= []).add(gap);
  }
  final wrong = <(String, String), List<Day>>{};
  for (final problem in book.problems) {
    if ((problem.code, problem.entry) case (
      BookProblem.balanceWrong,
      Balance(:final account, :final currency, :final day),
    )) {
      (wrong[(account, currency)] ??= []).add(day);
    }
  }
  return [
    for (final MapEntry(:key, value: gaps) in byAccount.entries)
      ..._describe(key, gaps, wrong[key] ?? const []),
  ];
}

Iterable<String> _describe((String, String) of, List<BalanceGap> gaps, List<Day> wrong) sync* {
  final (account, currency) = of;
  for (var i = 0; i < gaps.length; i++) {
    final BalanceGap(:from, :to, :missing) = gaps[i];
    final next = i + 1 < gaps.length ? gaps[i + 1] : null;
    if (next != null && next.from == to && (missing + next.missing).isZero) {
      yield '$account: the balance at the start of ${to.iso} is ${missing.abs()} $currency too '
          '${missing.isNegative ? 'low' : 'high'}, but the ones before and after it fit each '
          'other. If the bank shows another, set it with fin set-balance.';
      i++;
      continue;
    }
    final amount = '${missing.abs()} $currency', way = missing.isNegative ? 'out' : 'in';
    final after = wrong
        .where((day) => day.compareTo(to) > 0 && (next == null || day.compareTo(next.to) < 0))
        .length;
    yield [
      if (from == null)
        '$account: $amount going $way is missing before ${to.iso}.'
      else
        '$account: $amount going $way is missing between ${from.iso} and ${to.addDays(-1).iso}, or '
            'one of the balances is wrong.',
      if (after > 0)
        'The ${after == 1 ? 'next balance is' : 'next $after balances are'} off for the same '
            'reason.',
    ].join(' ');
  }
}
