import 'package:ledger/statement.dart';

/// A row with the balance the bank prints beside it, if it prints one.
class CheckedRow {
  const CheckedRow(this.row, this.balance, [this.parts, this.isApart = false]);
  final StatementRow row;
  final Decimal? balance;

  /// What [row] is read as, if it is several things, in the order in which they happened. The bank
  /// gives one balance after all of them.
  final List<StatementRow>? parts;

  /// Whether the bank leaves it out of [balance].
  final bool isApart;
}

/// [rows], oldest first, where the bank left an amount that was paid too much out of the balance at once,
/// and says further down in two rows that are apart that it was set aside and paid back. The one that takes
/// it out of the account stays, with the balances before it as they really were. The other one is given
/// too, and isn't in the rows.
///
/// Null if that isn't exactly what the balances say.
(List<CheckedRow>, StatementRow left)? withPaidBack(List<CheckedRow> rows) {
  final apart = rows.where((row) => row.isApart).toList();
  if (apart.length != 2) return null;
  final [out, back] = apart[0].row.amount?.isNegative ?? false ? apart : apart.reversed.toList();
  final amount = back.row.amount;
  if (amount == null || amount.isNegative || amount.isZero) return null;
  if (out.row.amount != -amount) return null;
  final read = <CheckedRow>[];
  // What the account really held, and how much of that the bank had left out.
  Decimal? held;
  var leftOut = Decimal.zero;
  var isPaidBack = false;
  for (final row in rows) {
    final balance = row.balance, change = row.row.amount;
    if (balance == null || change == null) return null;
    if (identical(row, back)) {
      if (held != null && balance + leftOut != held) return null;
      continue;
    }
    if (identical(row, out)) {
      // It can't be paid back before it came.
      if (held == null || leftOut.isZero || balance + leftOut != held) return null;
      leftOut = Decimal.zero;
      isPaidBack = true;
    } else if (held != null && held + change != balance + leftOut) {
      if (isPaidBack || !leftOut.isZero || held + change != balance + amount) return null;
      leftOut = amount;
    }
    held = balance + leftOut;
    read.add(CheckedRow(row.row, held, row.parts));
  }
  return isPaidBack ? (read, back.row) : null;
}

/// The balance written above a table, or below its rows.
class ClosingBalance {
  const ClosingBalance(this.amount, this.day, {this.missedDay = false});
  final Decimal amount;

  /// It is from some moment during this day. Null if the bank doesn't say.
  final Day? day;

  /// Whether the file should say the day but doesn't. Then nothing is certain about it.
  final bool missedDay;
}

/// Puts [rows] in order, oldest first, and works out what the bank's balances prove about them.
///
/// Each of [openings] is a balance from before the rows that follow it, up to the next one, with how
/// many of [rows] are above it in the file. Together with [closing] there can be only one.
///
/// [complete] is false if some lines of the file couldn't be read. With [daysOverlap], the last
/// rows of a statement can have later days than the first rows of the next one. [repeated] is told
/// about rows that are left out because the file has them twice.
Statement checkStatement({
  required BankAccount account,
  required String currency,
  required List<CheckedRow> rows,
  required List<(Decimal, int)> openings,
  required ClosingBalance? closing,
  required bool complete,
  required bool daysOverlap,
  required void Function(StatementRow) repeated,
  StatedHoldings? holdings,
  List<StatedSplit> splits = const [],
  bool isLoan = false,
}) {
  final days = [for (final r in rows) r.row.day];
  var forward = 0, back = 0;
  for (var i = 1; i < days.length; i++) {
    final step = days[i].compareTo(days[i - 1]);
    if (step > 0) forward++;
    if (step < 0) back++;
  }
  // The file runs mostly one way. Any step the other way starts a new part of it.
  final oldestFirst = forward > back || forward == back && _chains(rows);
  var ordered = oldestFirst ? rows : rows.reversed.toList();

  final asOf = closing?.day;
  final newerThanBalance = asOf != null && days.any((d) => d.compareTo(asOf) > 0);
  if (newerThanBalance && !daysOverlap) ordered = _withoutRepeats(ordered, repeated);

  final sorted = _byDay(ordered);
  final sum = sorted.fold(Decimal.zero, (a, r) => a + (r.row.amount ?? Decimal.zero));
  final first = sorted.firstOrNull?.row.day, last = sorted.lastOrNull?.row.day;
  Decimal on(Day day) => sorted
      .where((r) => r.row.day == day)
      .fold(Decimal.zero, (a, r) => a + (r.row.amount ?? Decimal.zero));

  // At the start and the end, rows of the statement before or the next one can be in between. A week
  // before the end is far enough from both.
  final between = daysOverlap ? asOf?.addDays(-7) : null;
  Map<Day, Decimal> certain(Decimal after) => {
    if (between != null && complete)
      between: sorted
          .where((r) => r.row.day.compareTo(between) >= 0)
          .fold(after, (a, r) => a - (r.row.amount ?? Decimal.zero)),
  };

  Statement statement(
    Proof proof, {
    Decimal? opening,
    Decimal? after,
    Decimal? missing,
    Map<Day, Decimal> stated = const {},
  }) => Statement(
    account: account,
    currency: currency,
    rows: [
      for (final r in sorted) ...r.parts ?? [r.row],
    ],
    proof: proof,
    missing: missing,
    opening: opening,
    closing: after,
    undated: closing != null && asOf == null && !closing.missedDay && complete
        ? closing.amount
        : null,
    stated: [for (final MapEntry(:key, :value) in stated.entries) StatedBalance(key, value)],
    holdings: holdings,
    splits: splits,
    isLoan: isLoan,
  );

  if (sorted.isNotEmpty && sorted.first.balance != null) {
    // The bank can work out its balances in another order than that of the days or the file.
    final chain = [sorted, ordered].where(_chains).firstOrNull ?? _inOrderOfBalances(sorted);
    final from = (chain ?? sorted).first,
        before = from.balance! - (from.row.amount ?? Decimal.zero);
    // With lines of their own for the balances, rows can be seen to be missing at either end.
    final opening = (oldestFirst ? openings.firstOrNull : openings.lastOrNull)?.$1 ?? before;
    final after = closing?.amount ?? (chain == null ? sorted.last.balance! : before + sum);
    final missing = after - opening - sum;
    if (!missing.isZero) {
      return statement(Proof.doesNotAddUp, opening: opening, after: after, missing: missing);
    }
    if (chain == null || opening != before) {
      return statement(Proof.unproven, opening: opening, after: after);
    }
    return statement(
      Proof.addsUp,
      opening: opening,
      after: after,
      stated: daysOverlap
          ? certain(after)
          : {
              // An unread line could come before the first row, on the same day.
              if (complete) first!: before,
              if (complete || first != last) last!: after - on(last),
              if (asOf != null && complete && !newerThanBalance) asOf: after - on(asOf),
            },
    );
  }

  if (closing == null) {
    if (openings.isEmpty) return statement(Proof.noBalance);
    // The days of a single row don't say which way the file runs, but the balances can.
    final read = [
      for (final way in [oldestFirst, if (forward == back) !oldestFirst])
        _betweenBalances(rows, openings, oldestFirst: way),
    ];
    final (missing, stated) = read.firstWhere((way) => way.$1.isZero, orElse: () => read.first);
    // Nothing checks the rows after the last balance.
    return missing.isZero
        ? statement(Proof.unproven, stated: complete ? stated : const {})
        : statement(Proof.doesNotAddUp, missing: missing, stated: complete ? stated : const {});
  }

  final opening = openings.firstOrNull?.$1;
  final missing = opening == null ? null : closing.amount - opening - sum;
  // During the day of the balance more rows can follow, but at the start of it nothing changes.
  // An unread line could belong to that day, or come before the first row, so then neither balance
  // is certain.
  final stated = daysOverlap
      // What is missing can be a row of the last week.
      ? (missing == Decimal.zero ? certain(closing.amount) : const <Day, Decimal>{})
      : {
          if (complete) ?first: ?opening,
          if (asOf != null && complete && !newerThanBalance) asOf: closing.amount - on(asOf),
        };
  final (proof, off) = switch (missing) {
    null => (Proof.unproven, null),
    final missing when missing.isZero => (Proof.addsUp, null),
    _ => (Proof.doesNotAddUp, missing),
  };
  return statement(proof, opening: opening, after: closing.amount, missing: off, stated: stated);
}

/// What is missing between the first two of [openings] that [rows] don't connect, and what each says
/// about the start of a day. Both are as in the file, which runs [oldestFirst] or newest first.
(Decimal, Map<Day, Decimal>) _betweenBalances(
  List<CheckedRow> rows,
  List<(Decimal, int)> openings, {
  required bool oldestFirst,
}) {
  final ordered = oldestFirst ? rows : rows.reversed.toList();
  final ends = [for (final (_, above) in openings.skip(1)) above, rows.length];
  // What the account held after so many of [ordered].
  final held = [
    for (final (i, (amount, above)) in openings.indexed)
      // Newest first, what came before the rows of a statement is below them.
      (oldestFirst ? above : rows.length - ends[i], amount),
  ];
  Decimal sum(Iterable<CheckedRow> rows) =>
      rows.fold(Decimal.zero, (a, r) => a + (r.row.amount ?? Decimal.zero));
  var missing = Decimal.zero;
  final stated = <Day, Decimal>{};
  (int, Decimal)? before;
  for (final (at, amount) in oldestFirst ? held : held.reversed) {
    if (before case (final from, final had) when missing.isZero) {
      missing = amount - had - sum(ordered.getRange(from, at));
    }
    before = (at, amount);
    if (at == ordered.length) continue;
    // Rows of one day can be on two statements.
    final day = ordered[at].row.day;
    stated[day] =
        amount -
        sum(ordered.take(at).where((r) => r.row.day.compareTo(day) >= 0)) +
        sum(ordered.skip(at).where((r) => r.row.day.compareTo(day) < 0));
  }
  return (missing, stated);
}

/// Whether each balance is the one before it plus the amount of the row.
bool _chains(List<CheckedRow> rows) {
  for (var i = 1; i < rows.length; i++) {
    final before = rows[i - 1].balance, after = rows[i].balance, amount = rows[i].row.amount;
    if (before == null || after == null || amount == null) return false;
    if (before + amount != after) return false;
  }
  return true;
}

/// [sorted], but the rows of each day in the order in which the bank worked out its balances. Null if
/// there is no such order, or if the account can have started from different balances.
List<CheckedRow>? _inOrderOfBalances(List<CheckedRow> sorted) {
  if (sorted.any((r) => r.balance == null || r.row.amount == null)) return null;
  final days = <Day, List<CheckedRow>>{};
  for (final r in sorted) {
    (days[r.row.day] ??= []).add(r);
  }
  List<CheckedRow>? from(Decimal start) {
    final all = <CheckedRow>[];
    var held = start;
    for (final rows in days.values) {
      final day = _dayFrom(held, rows);
      if (day == null) return null;
      all.addAll(day);
      held = day.last.balance!;
    }
    return all;
  }

  final starts = {for (final r in days.values.first) r.balance! - r.row.amount!};
  final found = starts.map(from).nonNulls.toList();
  return found.length == 1 ? found.single : null;
}

/// All [rows] of one day, each starting from the balance that the one before it left. The first
/// starts from [held].
List<CheckedRow>? _dayFrom(Decimal held, List<CheckedRow> rows) {
  // A row leads from one balance to another, so this is a walk that uses each row once. Where it
  // gets stuck too early, a round trip that was passed over is put in (Hierholzer's algorithm).
  final from = <Decimal, List<CheckedRow>>{};
  for (final r in rows.reversed) {
    (from[r.balance! - r.row.amount!] ??= []).add(r);
  }
  final walk = <CheckedRow>[], open = <CheckedRow>[];
  while (true) {
    final next = from[open.lastOrNull?.balance ?? held];
    if (next != null && next.isNotEmpty) {
      open.add(next.removeLast());
    } else if (open.isNotEmpty) {
      walk.add(open.removeLast());
    } else {
      break;
    }
  }
  final day = walk.reversed.toList();
  return day.length == rows.length && _chains(day) ? day : null;
}

/// Rows of the same day keep their order.
List<CheckedRow> _byDay(List<CheckedRow> rows) {
  final sorted = rows.indexed.toList()
    ..sort((a, b) {
      final byDay = a.$2.row.day.compareTo(b.$2.row.day);
      return byDay != 0 ? byDay : a.$1.compareTo(b.$1);
    });
  return [for (final (_, row) in sorted) row];
}

/// Someone can paste two downloads into one file, and the day where they meet is then in it twice.
///
/// [rows] run oldest first apart from where a new part starts. Rows of one part are never repeats
/// of each other, because two identical charges can both be real.
List<CheckedRow> _withoutRepeats(List<CheckedRow> rows, void Function(StatementRow) repeated) {
  final kept = <CheckedRow>[];
  // How many copies of a row the parts so far have, and how many this part has.
  final most = <(Day, Decimal?), int>{}, here = <(Day, Decimal?), int>{};
  for (final (i, r) in rows.indexed) {
    if (i > 0 && r.row.day.compareTo(rows[i - 1].row.day) < 0) here.clear();
    final key = (r.row.day, r.row.amount);
    final copies = here[key] = (here[key] ?? 0) + 1;
    if (copies > (most[key] ?? 0)) {
      most[key] = copies;
      kept.add(r);
    } else {
      repeated(r.row);
    }
  }
  return kept;
}
