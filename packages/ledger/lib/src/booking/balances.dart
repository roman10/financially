import '../day.dart';
import '../decimal.dart';
import '../model.dart';
import 'booked.dart';
import 'inventory.dart';
import 'problem_codes.dart';
import 'rules.dart';

bool _isWithin(String account, String parent) =>
    account == parent || account.startsWith('$parent:');

/// Twice what a transaction with the same digits would allow: 10.25 allows 0.01.
Decimal _tolerance(Balance balance, Rules rules) {
  if (balance.tolerance case final written?) return written;
  final scale = balance.number.scale;
  if (scale == 0) return Decimal.zero;
  return Decimal(BigInt.two, scale) * rules.toleranceMultiplier;
}

class _OpenPad {
  _OpenPad(this.pad);
  final Pad pad;
  final added = <BookedTransaction>[];

  /// Currencies that have met a balance since the pad. Only the first balance is padded for.
  final met = <String>{};
}

/// Works out what each pad moves. [booked] holds the transactions that could be worked out.
Map<Pad, List<BookedTransaction>> fillPads(
  List<Entry> entries,
  Map<Transaction, BookedTransaction> booked,
  Rules rules,
  List<Problem> problems,
) {
  final pads = [for (final pad in entries.whereType<Pad>()) _OpenPad(pad)];
  if (pads.isEmpty) return const {};
  final inventories = {for (final open in pads) open.pad.account: Inventory()};
  // Which padded accounts an account counts towards.
  final counted = <String, List<String>>{};
  List<String> paddedAbove(String account) => counted[account] ??= [
    for (final padded in inventories.keys)
      if (_isWithin(account, padded)) padded,
  ];
  final latest = <String, _OpenPad>{};
  var next = 0;

  for (final entry in entries) {
    switch (entry) {
      case Pad(:final account):
        latest[account] = pads[next++];
      case Transaction():
        for (final posting in booked[entry]?.postings ?? const <BookedPosting>[]) {
          for (final account in paddedAbove(posting.account)) {
            inventories[account]!.add(posting.currency, posting.lot, posting.number);
          }
        }
      case Balance(:final number, :final currency):
        // As in Beancount, a balance on a sub-account also triggers a pad on its parent.
        for (final account in paddedAbove(entry.account)) {
          final open = latest[account];
          if (open == null || !open.met.add(currency)) continue;
          final inventory = inventories[account]!;
          final gap = number - inventory.total(currency);
          if (gap.abs() <= _tolerance(entry, rules)) continue;
          if (inventory.lots(currency).isNotEmpty) {
            problems.add(
              Problem(
                BookProblem.padAtCost,
                '$account holds $currency at cost, so the $gap $currency padded into it has no '
                'cost.',
                entry: entry,
              ),
            );
          }
          inventory.add(currency, null, gap);
          open.added.add(
            BookedTransaction(open.pad, [
              BookedPosting(account, gap, currency),
              BookedPosting(open.pad.from, -gap, currency),
            ]),
          );
        }
      default:
        break;
    }
  }
  for (final _OpenPad(:pad, :added) in pads) {
    if (added.isNotEmpty) continue;
    problems.add(
      Problem(
        BookProblem.padUnused,
        'This pad on ${pad.account} does nothing, because no later balance needs it.',
        entry: pad,
      ),
    );
  }
  return {for (final open in pads) open.pad: open.added};
}

/// Compares every stated balance with what the account and its sub-accounts hold at the start of
/// that day. Returns where they stop fitting or fit again.
List<BalanceGap> checkBalances(
  List<Entry> entries,
  List<BookedTransaction> transactions,
  Rules rules,
  List<Problem> problems,
) {
  final totals = <String, Map<String, Decimal>>{}, gaps = <BalanceGap>[];
  // The balance before, by account and currency, and how far off it was.
  final last = <(String, String), (Day, Decimal)>{};
  var next = 0;
  for (final balance in entries.whereType<Balance>()) {
    final Balance(:day, :account, :number, :currency) = balance;
    for (; next < transactions.length && transactions[next].day.compareTo(day) < 0; next++) {
      for (final posting in transactions[next].postings) {
        final held = totals[posting.account] ??= {};
        final sum = held[posting.currency];
        held[posting.currency] = sum == null ? posting.number : sum + posting.number;
      }
    }
    var held = Decimal.zero;
    for (final MapEntry(key: other, value: sums) in totals.entries) {
      if (_isWithin(other, account)) held += sums[currency] ?? Decimal.zero;
    }
    final gap = held - number, tolerance = _tolerance(balance, rules);
    final isRight = gap.abs() <= tolerance;
    final (from, before) = last[(account, currency)] ?? (null, Decimal.zero);
    final missing = before - (isRight ? Decimal.zero : gap);
    if (missing.abs() > tolerance) {
      gaps.add(BalanceGap(account, currency, from: from, to: day, missing: missing));
    }
    last[(account, currency)] = (day, before - missing);
    if (isRight) continue;
    problems.add(
      Problem(
        BookProblem.balanceWrong,
        '$account should hold $number $currency at the start of the day, but it holds $held '
        '$currency, which is ${gap.abs()} too ${gap.isNegative ? 'little' : 'much'}.',
        entry: balance,
      ),
    );
  }
  return gaps;
}
