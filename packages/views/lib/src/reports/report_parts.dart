import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/accounts.dart' show AccountRow, Accounts;
import '../overview/held.dart' show inCents;
import '../overview/overview.dart' show newestMonth;
import '../review/proposed.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import 'flows.dart';
import 'report.dart';

/// A transaction or an account that is in an amount of a report.
class ReportPart {
  const ReportPart({
    required this.title,
    required this.amount,
    required this.opens,
    this.entryId,
    this.day,
    this.note = '',
  });
  final String title;

  /// In the main currency, with the sign that the report has.
  final Money amount;
  final Place opens;

  /// Null for an account.
  final String? entryId;
  final Day? day;
  final String note;
}

/// What one amount of a report is made of. The [parts] add up to it.
class ReportParts {
  const ReportParts({required this.cell, required this.parts, required this.opens});

  /// What this is the answer to.
  final ReportCell cell;

  /// The largest first.
  final List<ReportPart> parts;

  /// The same as a list of transactions. Null if there is none.
  final Place? opens;
}

class ReportPartsQuery extends LedgerQuery<ReportParts> {
  const ReportPartsQuery(
    this.cell, {
    required this.period,
    this.whose = const Everyone(),
    required this.today,
  });
  final ReportCell cell;

  /// That of the report, which decides what kind each account is. A cell without a month is about
  /// all of it.
  final MonthRange period;
  final Whose whose;
  final Day today;
  @override
  Object? get given => (cell, period, whose, today);

  @override
  ReportParts answer(LedgerNow now) => switch (cell.line.kind) {
    ReportLineKind.holds => _accounts(now),
    _ => _transactions(now),
  };

  ReportParts _transactions(LedgerNow now) {
    final (:line, :month) = cell;
    final months = month == null ? period : month.only, flows = Flows.of(now, whose);
    // A transaction can have several amounts for the same category.
    final byEntry = <Transaction, Decimal>{}, unsaid = <Transaction>{};
    final proposed = Proposed.of(now);
    for (final flow in months.months.expand(flows.inMonth)) {
      if (lineOf(flow, proposed) != line) continue;
      if (flow.booked.entry case final Transaction entry) {
        if (proposed.categoryFor(entry, flow.category) != null) unsaid.add(entry);
        final amount = flow.isIncome ? flow.amount : -flow.amount;
        byEntry[entry] = (byEntry[entry] ?? Decimal.zero) + amount;
      }
    }
    return ReportParts(
      cell: cell,
      parts: [
        for (final MapEntry(key: entry, value: amount) in byEntry.entries)
          ReportPart(
            title: hideAmountsIn(now.titleOf(entry)),
            amount: inCents(amount, now.mainCurrency),
            entryId: entry.id,
            day: entry.day,
            note: unsaid.contains(entry) ? 'Proposed' : '',
            opens: TransactionsPlace(entryId: entry.id),
          ),
      ]..sort(_byAmount),
      opens: line == cpfLine
          ? null
          : TransactionsPlace(
              filter: TransactionFilter(
                category: line.key,
                period: months,
                whose: whose,
                isAsInReport: proposed.isAnySure,
              ),
            ),
    );
  }

  ReportParts _accounts(LedgerNow now) {
    // What accounts hold is never about several months.
    final line = cell.line, month = cell.month ?? period.last;
    final (:wealth, :at, before: _) = wealthIn(
      now,
      period,
      whose,
      newest: newestMonth(now, today) ?? period.last,
    );
    final index = wealth.months.indexOf(month);
    if (index < 0) return ReportParts(cell: cell, parts: const [], opens: null);
    final group = Accounts(
      now,
      wealth,
      index,
      first: at,
      count: period.months.length,
      today: today,
    ).groups.where((group) => group.name == line.key).firstOrNull;
    return ReportParts(
      cell: cell,
      parts: [
        for (final AccountRow(:name, :worth, :problem, :note, :opens)
            in group?.rows ?? const <AccountRow>[])
          if (worth != null && !worth.amount.isZero)
            ReportPart(
              title: name,
              amount: worth,
              note: [problem, note].where((text) => text.isNotEmpty).join(', '),
              opens: opens,
            ),
      ]..sort(_byAmount),
      opens: null,
    );
  }

  static int _byAmount(ReportPart a, ReportPart b) {
    final byAmount = b.amount.amount.abs().compareTo(a.amount.amount.abs());
    return byAmount != 0 ? byAmount : a.title.compareTo(b.title);
  }
}
