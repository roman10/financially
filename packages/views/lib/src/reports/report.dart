import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/accounts.dart' show Accounts;
import '../overview/accounts.dart' as owed show isOwed;
import '../overview/held.dart';
import '../overview/overview.dart' show newestMonth;
import '../review/proposed.dart';
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../shared/words.dart';
import '../transactions/sides.dart' show isToReview;
import 'cash_change.dart';
import 'flows.dart';

export 'cash_change.dart';
export 'flows.dart' show OtherChange, WorthChange;

/// A category or a kind of account, with an amount for each month.
class ReportRow {
  const ReportRow({
    required this.line,
    required this.name,
    required this.amounts,
    required this.before,
    this.start,
    this.startBefore,
    this.high = const {},
    this.usual,
    this.proposed = const [],
  });
  final ReportLine line;
  final String name;

  /// For categories what came in or went out, both above zero. For accounts what they held at the
  /// end of the month, and what is owed is below zero.
  final List<Decimal> amounts;

  /// The same a year before. Null if the ledger doesn't go back that far.
  final List<Decimal>? before;

  /// What accounts held before the first month. Null for categories.
  final Decimal? start, startBefore;

  /// The indexes of months that were far above a usual one.
  final Set<int> high;

  /// A usual month. Null if there aren't enough to tell, or if it isn't there every month.
  final Decimal? usual;

  /// How much of each of [amounts] is here only because the app proposes it. Empty if nothing is.
  final List<Decimal> proposed;
  bool get isProposed => proposed.isNotEmpty;

  /// Whether it is what somebody owes. That is below zero in [amounts], but shown without a sign.
  bool get isOwed => line.kind == ReportLineKind.holds && owed.isOwed(line.key);

  /// An amount as people read it.
  Decimal shown(Decimal amount) => isOwed ? -amount : amount;

  bool get isUnsorted => isToReview(line.key);

  /// What all months come to, or how much more there is after them.
  Decimal get total => _totalOf(amounts, start);
  Decimal? get totalBefore => before == null ? null : _totalOf(before!, startBefore);

  /// What it comes to in a month, over all of them. Null for accounts, and if there is only one.
  Decimal? get average =>
      start != null || amounts.length < 2 ? null : total / Decimal.parse('${amounts.length}');

  Decimal _totalOf(List<Decimal> amounts, Decimal? start) =>
      start == null ? _sum(amounts) : amounts.last - start;
}

Decimal _sum(Iterable<Decimal> amounts) =>
    amounts.fold(Decimal.zero, (sum, amount) => sum + amount);

/// What a [ReportNote] is about, in the order that a report says them.
enum NoteAbout {
  /// What counts under what is proposed for it.
  proposed,

  /// What has a proposal that waits for a person.
  waiting,

  /// Months of an account without a file.
  noFile,

  /// A balance that the bank gave, and that what is here doesn't lead to.
  gap,

  /// What is in no number, because nobody knows what it is worth.
  notCounted,

  /// What an account held before its first file.
  assumed,

  /// That everything adds up.
  proven,
}

/// Something to know about how whole a report is.
class ReportNote {
  const ReportNote(
    this.text, {
    required this.about,
    this.of = '',
    this.opens,
    this.kinds = ReportKind.values,
  });
  final String text;
  final NoteAbout about;

  /// The amount or the account that it is about, for a few words about all notes. Empty if that says
  /// nothing.
  final String of;
  final Place? opens;

  /// The reports it matters for.
  final List<ReportKind> kinds;

  /// Whether there is something to import or to look for.
  bool get isMissing => about == NoteAbout.noFile || about == NoteAbout.gap;
}

/// Three reports about the same months, which add up to one another: what came in and wasn't spent,
/// what went to the CPF and what prices did is how much more there is.
class Report {
  Report({
    required this.isCompany,
    required this.whose,
    required this.currency,
    required this.span,
    required this.year,
    required this.back,
    required this.period,
    required this.isSoFar,
    required this.canGoEarlier,
    required this.changes,
    required this.changesBefore,
    required this.wentOut,
    required this.cameIn,
    required this.cpf,
    required this.accounts,
    required this.missing,
    required this.notes,
    required this.monthNotes,
    this.hasProposed = false,
    this.hasUnits = false,
    this.cashChanges,
    this.cashChangesBefore,
  });

  /// How the cash changed in each month, and in those a year before. Null for a household.
  final List<CashChange>? cashChanges, cashChangesBefore;

  /// Whether anything that nobody has sorted counts under what is proposed for it.
  final bool hasProposed;

  /// Whether there is anything but money, such as shares.
  final bool hasUnits;

  /// Whether the ledger is that of a business.
  final bool isCompany;

  /// That of everyone if the person asked for owns nothing any more.
  final Whose whose;
  final String currency;
  final ReportSpan span;

  /// The year that a [ReportSpan.year] is one of.
  final FinancialYear year;
  final int back;
  final MonthRange period;
  List<Month> get months => period.months;

  /// Whether a [year] isn't over yet in the files.
  final bool isSoFar;
  final bool canGoEarlier;
  bool get canGoLater => back > 0;

  /// One for each month.
  final List<WorthChange> changes;

  /// A year before. Null if the ledger doesn't go back that far.
  final List<WorthChange>? changesBefore;
  bool get canCompare => changesBefore != null;

  WorthChange get all => WorthChange.over(changes);
  WorthChange? get allBefore => changesBefore == null ? null : WorthChange.over(changesBefore!);

  /// The largest first, and what isn't sorted last.
  final List<ReportRow> wentOut, cameIn;

  /// What came into the CPF. Null if nothing did.
  final ReportRow? cpf;

  /// By kind of account, what is owed last.
  final List<ReportRow> accounts;

  /// What all accounts with money in them hold at the end of each month, and what is owed, which is above
  /// zero here. The first of each is from before the first month.
  late final List<Decimal> owned = _heldIn((row) => !row.isOwed);
  late final List<Decimal> owed = [for (final sum in _heldIn((row) => row.isOwed)) -sum];
  List<Decimal> _heldIn(bool Function(ReportRow) counts) => [
    for (var i = -1; i < months.length; i++)
      _sum([for (final row in accounts.where(counts)) i < 0 ? row.start! : row.amounts[i]]),
  ];

  /// The same a year before each month. Null if the ledger doesn't go back that far.
  List<Decimal>? get ownedBefore => _heldBefore((row) => !row.isOwed);
  List<Decimal>? get owedBefore => switch (_heldBefore((row) => row.isOwed)) {
    final sums? => [for (final sum in sums) -sum],
    null => null,
  };
  List<Decimal>? _heldBefore(bool Function(ReportRow) counts) => !canCompare
      ? null
      : [
          for (var i = -1; i < months.length; i++)
            _sum([
              for (final row in accounts.where(counts)) i < 0 ? row.startBefore! : row.before![i],
            ]),
        ];

  /// Accounts without a file, for each month.
  final List<List<String>> missing;
  final List<ReportNote> notes;

  /// The same about each month by itself.
  final List<List<ReportNote>> monthNotes;

  /// Whether a report is about what came in, what went out and what that leaves. For a business it is the
  /// profit and loss, and its cash flow is about [cashChanges].
  bool isOfKept(ReportKind kind) => kind == (isCompany ? ReportKind.income : ReportKind.cash);
  bool isOfCash(ReportKind kind) => isCompany && kind == ReportKind.cash;

  /// How much of [change] was kept, in whole dollars. It is what the two whole amounts beside it
  /// leave, so that everybody can add them up.
  Decimal keptOf(WorthChange change) => change.cameIn.withScale(0) - change.wentOut.withScale(0);

  List<ReportRow> rowsOf(ReportKind kind) => switch (kind) {
    ReportKind.cash => isCompany ? const [] : wentOut,
    ReportKind.income => [...cameIn, if (isCompany) ...wentOut],
    ReportKind.assets => accounts,
  };

  ReportRow? row(ReportLine line) =>
      [...wentOut, ...cameIn, ?cpf, ...accounts].where((row) => row.line == line).firstOrNull;
}

/// The months of a span, [back] times before the newest one. Null if the ledger has none of them.
MonthRange? _periodOf(
  ReportSpan span,
  int back, {
  required FinancialYear year,
  required Month first,
  required Month newest,
}) {
  final wanted = switch (span) {
    ReportSpan.three => MonthRange(newest + (-3 * back - 2), newest + -3 * back),
    ReportSpan.twelve => MonthRange(newest + (-12 * back - 11), newest + -12 * back),
    ReportSpan.year => year.months(year.of(newest) - back),
  };
  if (wanted.last.compareTo(first) < 0) return null;
  return MonthRange(
    wanted.first.compareTo(first) < 0 ? first : wanted.first,
    wanted.last.compareTo(newest) > 0 ? newest : wanted.last,
  );
}

/// The first month in which anything happened. What accounts held at the start isn't something that
/// happened.
Month? firstMonth(LedgerNow now) =>
    Moved.allOf(now).where((moved) => !Moved.isFromEquity(moved.booked)).firstOrNull?.day.month;

/// What was held at the end of each month of a period, of the month before it, and of the same
/// months a year before if the ledger has them.
///
/// The months go on until the [newest], after those of the period. An account whose first file is
/// from later counts from the start, so a month has the same net worth in every report.
({Wealth wealth, int at, int? before}) wealthIn(
  LedgerNow now,
  MonthRange period,
  Whose whose, {
  required Month newest,
}) {
  final first = firstMonth(now) ?? period.first;
  final canCompare = (period.first + -12).compareTo(first) >= 0;
  final from = period.first + (canCompare ? -13 : -1);
  return (
    wealth: Wealth(now, MonthRange(from, newest).months).of(whose),
    at: canCompare ? 13 : 1,
    before: canCompare ? 1 : null,
  );
}

class ReportQuery extends LedgerQuery<Report?> {
  const ReportQuery({
    this.span = ReportSpan.twelve,
    this.back = 0,
    this.whose = const Everyone(),
    required this.today,
  });
  final ReportSpan span;
  final int back;
  final Whose whose;
  final Day today;
  @override
  Object? get given => (span, back, whose, today);

  /// Null if there is nothing to show yet.
  @override
  Report? answer(LedgerNow now) {
    final newest = newestMonth(now, today), known = firstMonth(now);
    if (newest == null) return null;
    final year = now.financialYear;
    final first = known == null || known.compareTo(newest) > 0 ? newest : known;
    // A ledger can have become shorter since somebody went back.
    var back = this.back;
    while (back > 0 && _periodOf(span, back, year: year, first: first, newest: newest) == null) {
      back--;
    }
    final period = _periodOf(span, back, year: year, first: first, newest: newest)!;
    final whose = switch (this.whose) {
      OnePerson(:final name) when !now.owners.everyone.contains(name) => const Everyone(),
      final whose => whose,
    };
    return _Writer(now, period, whose, today: today, newest: newest, first: first).report(
      span,
      back,
      isSoFar: span == ReportSpan.year && !year.isLast(period.last),
      canGoEarlier: _periodOf(span, back + 1, year: year, first: first, newest: newest) != null,
    );
  }
}

/// The report of a whole financial year of a business, up to today. Unlike that of a [ReportQuery] it also
/// has months at its end that most accounts have no file for yet, because a year isn't ready before they
/// are in. Null if the ledger has nothing of the year.
({Report report, Accounts accounts, Wealth wealth, int at})? reportOfYear(
  LedgerNow now,
  int year, {
  required Day today,
}) {
  final first = firstMonth(now), known = newestMonth(now, today);
  if (first == null || known == null) return null;
  final financial = now.financialYear, whole = financial.months(year);
  final from = whole.first.compareTo(first) < 0 ? first : whole.first;
  final to = whole.last.compareTo(today.month) > 0 ? today.month : whole.last;
  if (to.compareTo(from) < 0) return null;
  final writer = _Writer(
    now,
    MonthRange(from, to),
    const Everyone(),
    today: today,
    newest: known.compareTo(to) < 0 ? to : known,
    first: first,
  );
  return (
    report: writer.report(
      ReportSpan.year,
      0,
      isSoFar: !financial.isLast(to),
      canGoEarlier: financial.of(first) < year,
    ),
    accounts: writer._groups,
    wealth: writer._wealth,
    at: writer._last,
  );
}

class _Writer {
  _Writer(
    this._now,
    this._period,
    this._whose, {
    required this.today,
    required this.newest,
    required this.first,
  });
  final LedgerNow _now;
  final MonthRange _period;
  final Whose _whose;
  final Day today;
  final Month newest, first;

  late final Flows _flows = Flows.of(_now, _whose);
  late final _held = wealthIn(_now, _period, _whose, newest: newest);
  Wealth get _wealth => _held.wealth;
  late final List<Month> _months = _period.months;

  /// The index of the last month of the period in those of [_wealth].
  late final int _last = _held.at + _months.length - 1;

  /// What each line comes to in each month. Those of categories are above zero either way.
  late final Map<ReportLine, Map<Month, Decimal>> _sums = _summed();

  /// How much of [_sums] is only proposed, and how much of what isn't sorted has a proposal that
  /// waits for a person.
  final _unsaid = <ReportLine, Map<Month, Decimal>>{},
      _waiting = <ReportLine, Map<Month, Decimal>>{};
  late final _proposed = Proposed.of(_now);

  Map<ReportLine, Map<Month, Decimal>> _summed() {
    final sums = <ReportLine, Map<Month, Decimal>>{};
    for (final flow in _flows.all) {
      if (lineOf(flow, _proposed) case final line?) {
        final month = flow.month, amount = flow.isIncome ? flow.amount : -flow.amount;
        void add(Map<ReportLine, Map<Month, Decimal>> to) {
          final months = to[line] ??= {};
          months[month] = (months[month] ?? Decimal.zero) + amount;
        }

        add(sums);
        if (flow.isCpf) continue;
        if (_proposed.categoryFor(flow.booked.entry, flow.category) != null) {
          add(_unsaid);
        } else if (isToReview(flow.category) && _proposed.isFor(flow.booked.entry)) {
          add(_waiting);
        }
      }
    }
    return sums;
  }

  Decimal _in(ReportLine line, Month month) => _sums[line]?[month] ?? Decimal.zero;

  Report report(ReportSpan span, int back, {required bool isSoFar, required bool canGoEarlier}) {
    List<WorthChange> changes(int from) => [
      for (var i = 0; i < _months.length; i++) WorthChange.at(_now, _wealth, from + i),
    ];
    final isCompany = _now.names.isCompany;
    final now = changes(_held.at), before = _held.before == null ? null : changes(_held.before!);
    List<CashChange>? cashOf(List<WorthChange>? changes, int? from) => !isCompany || changes == null
        ? null
        : [
            for (final (i, change) in changes.indexed)
              CashChange.at(_now, _wealth, from! + i, change, isCash: _groups.isCash),
          ];
    return Report(
      isCompany: isCompany,
      whose: _whose,
      currency: _now.mainCurrency,
      span: span,
      year: _now.financialYear,
      back: back,
      period: _period,
      isSoFar: isSoFar,
      canGoEarlier: canGoEarlier,
      changes: now,
      changesBefore: before,
      cashChanges: cashOf(now, _held.at),
      cashChangesBefore: cashOf(before, _held.before),
      wentOut: _rows(ReportLineKind.wentOut),
      cameIn: _rows(ReportLineKind.cameIn),
      cpf: _rows(ReportLineKind.cpf).firstOrNull,
      accounts: _accounts(),
      missing: _missing,
      notes: _notes(0, _months.length),
      monthNotes: [for (var i = 0; i < _months.length; i++) _notes(i, i + 1)],
      hasProposed: _proposed.isAnySure,
      hasUnits: _wealth.keys.any((key) => _wealth.isUnits(key.$2)),
    );
  }

  List<ReportRow> _rows(ReportLineKind kind) {
    final rows = <ReportRow>[];
    for (final line in _sums.keys) {
      if (line.kind != kind) continue;
      final amounts = [for (final month in _months) _in(line, month)];
      final before = _held.before == null
          ? null
          : [for (final month in _months) _in(line, month + -12)];
      if (![...amounts, ...?before].any((amount) => !amount.isZero)) continue;
      final (:usual, :high) = _usual(line);
      final proposed = [for (final month in _months) _unsaid[line]?[month] ?? Decimal.zero];
      rows.add(
        ReportRow(
          line: line,
          name: switch (kind) {
            ReportLineKind.cpf => 'CPF contributions',
            _ when isToReview(line.key) => 'Not sorted yet',
            _ => _now.names.of(line.key),
          },
          amounts: amounts,
          before: before,
          usual: usual,
          high: high,
          proposed: proposed.every((amount) => amount.isZero) ? const [] : proposed,
        ),
      );
    }
    return rows..sort((a, b) {
      if (a.isUnsorted != b.isUnsorted) return a.isUnsorted ? 1 : -1;
      final byTotal = b.total.compareTo(a.total);
      return byTotal != 0 ? byTotal : a.name.compareTo(b.name);
    });
  }

  /// The year up to the end of the period, which says what is usual.
  late final List<Month> _year = [
    for (var back = 11; back >= 0; back--)
      if (_period.last + -back case final month when month.compareTo(first) >= 0) month,
  ];

  /// What goes out in a usual month.
  late final Decimal _usuallyOut = _median([
    for (final month in _year)
      _sum([
        for (final MapEntry(:key, :value) in _sums.entries)
          if (key.kind == ReportLineKind.wentOut) value[month] ?? Decimal.zero,
      ]),
  ]);

  ({Decimal? usual, Set<int> high}) _usual(ReportLine line) {
    const none = (usual: null, high: <int>{});
    // What isn't sorted could be anything, and it takes a few months to call something usual.
    if (isToReview(line.key) || _year.length < 4) return none;
    final amounts = [for (final month in _year) _in(line, month)], all = _median(amounts);
    // Something that isn't there every month, such as a dividend, is compared with those that have
    // it, and a holiday with none.
    final some = amounts.where((amount) => !amount.isZero).toList();
    if (some.isEmpty) return none;
    final usual = !all.isZero
        ? all
        : some.length < 3
        ? Decimal.zero
        : _median(some);
    return (
      usual: all.isZero ? null : all,
      high: {
        for (final (i, month) in _months.indexed)
          if (_in(line, month) case final amount
              when amount > usual * _muchMore && amount - usual > _usuallyOut * _worthTelling)
            i,
      },
    );
  }

  static final _muchMore = Decimal.parse('1.35'), _worthTelling = Decimal.parse('0.05');

  static Decimal _median(List<Decimal> amounts) =>
      amounts.isEmpty ? Decimal.zero : (amounts.toList()..sort())[(amounts.length - 1) ~/ 2];

  late final Accounts _groups = Accounts(
    _now,
    _wealth,
    _last,
    first: _held.at,
    count: _months.length,
    today: today,
  );

  List<ReportRow> _accounts() {
    final (wealth: _, :at, :before) = _held;
    return [
      for (final MapEntry(key: name, value: worths) in _groups.worthByGroup.entries)
        if (worths.any((worth) => !worth.isZero))
          ReportRow(
            line: (kind: ReportLineKind.holds, key: name),
            name: name,
            amounts: worths.sublist(at, at + _months.length),
            before: before == null ? null : worths.sublist(before, before + _months.length),
            start: worths[at - 1],
            startBefore: before == null ? null : worths[before - 1],
          ),
    ];
  }

  // ---- How whole it is

  late final List<AccountCover> _covers = [
    for (final cover in _now.cover.accounts)
      if (_wealth.belongings.of(cover.state.name) != null) cover,
  ];

  String _nameOf(AccountCover cover) => _now.names.of(cover.state.name);

  late final List<List<String>> _missing = [
    for (final month in _months) withoutFile(_covers, _wealth, month).map(_nameOf).toSet().toList(),
  ];

  /// About the months from [start] up to [end], which are indexes of [_months].
  List<ReportNote> _notes(int start, int end) {
    final months = _months.sublist(start, end), missing = _missing.sublist(start, end);
    final period = MonthRange(months.first, months.last);
    const assets = [ReportKind.assets], flows = [ReportKind.cash, ReportKind.income];
    final inPeriod = [for (final month in months) _flows.withoutRate(month)];
    final withoutRate = <String, Decimal>{};
    for (final sums in inPeriod) {
      sums.forEach((unit, amount) {
        withoutRate[unit] = (withoutRate[unit] ?? Decimal.zero) + amount.abs();
      });
    }
    final byMonths = <String, List<Month>>{};
    for (final (i, names) in missing.indexed) {
      for (final name in names) {
        (byMonths[name] ??= []).add(months[i]);
      }
    }
    final openings = [
      for (final MapEntry(key: account, value: day) in _flows.openings.entries)
        if (day.month.compareTo(first) > 0 &&
            day.month.compareTo(period.first) >= 0 &&
            day.month.compareTo(newest) <= 0)
          (account, day),
    ];
    final unknown = {
      for (final cover in _covers)
        if (cover.needsBalance) (cover.state.name, _nameOf(cover)),
    };
    // Only from when money first went there.
    final elsewhere = {
      for (final key in _wealth.keys)
        if (isElsewhere(key.$1) && _wealth.isEver(key, to: _held.at + end)) key.$1,
    };
    final gaps = [
      for (final cover in _covers)
        for (final mismatch in cover.mismatches)
          if (!mismatch.isOneBalance && period.has(mismatch.gap.to.addDays(-1))) (cover, mismatch),
    ];
    return [
      ..._aboutProposed(months),
      for (final MapEntry(key: name, value: months) in byMonths.entries)
        ReportNote(
          '$name has no file for ${_listed(months)}, so anything that came in or went out there isn’t '
          'here.',
          about: NoteAbout.noFile,
          of: name,
          opens: const FilesPlace(),
        ),
      for (final (cover, mismatch) in gaps.take(3))
        ReportNote(
          '${_nameOf(cover)}: ${mismatch.describe(today)}.',
          about: NoteAbout.gap,
          opens: mismatch.opens,
        ),
      for (final (account, name) in unknown)
        ReportNote(
          'Nobody has said what $name holds or owes, so only what came in and went out is counted.',
          about: NoteAbout.notCounted,
          of: name,
          opens: AccountsPlace(account: account),
          kinds: assets,
        ),
      for (final account in elsewhere)
        ReportNote(
          '${_now.names.of(account)} isn’t counted, because no file from there is in yet.',
          about: NoteAbout.notCounted,
          of: _now.names.of(account),
          opens: AccountsPlace(account: account),
          kinds: assets,
        ),
      for (final pile in _wealth.at(_held.at + end - 1))
        if (pile.worth == null)
          ReportNote(
            '${pile.amount.text} isn’t counted, because it has no price.',
            about: NoteAbout.notCounted,
            of: pile.amount.text,
            opens: PricesPlace(code: pile.isUnits ? pile.amount.currency : null),
            kinds: assets,
          ),
      for (final MapEntry(key: unit, value: amount) in withoutRate.entries)
        if (!amount.isZero)
          ReportNote(
            '${Money(amount, unit).text} isn’t counted, because it has no rate.',
            about: NoteAbout.notCounted,
            of: Money(amount, unit).text,
            opens: const PricesPlace(),
            kinds: flows,
          ),
      if (openings.isNotEmpty)
        ReportNote(
          'What ${listedUpTo(3, [for (final (account, _) in openings) _now.names.of(account)])} '
          'held when the first file starts is taken to be the same in the months before.',
          about: NoteAbout.assumed,
          kinds: assets,
        ),
      if (missing.every((names) => names.isEmpty) && gaps.isEmpty && _allProven(start, end))
        const ReportNote('Every account adds up to the bank’s balance.', about: NoteAbout.proven),
    ];
  }

  /// What counts under what is proposed for it, and what waits.
  Iterable<ReportNote> _aboutProposed(List<Month> among) sync* {
    const opens = ReviewPlace.everywhere();
    for (final (kind, line) in [
      (ReportKind.cash, ReportLineKind.wentOut),
      (ReportKind.income, ReportLineKind.cameIn),
    ]) {
      // Of these months. Null if that isn't a whole dollar.
      String? sumOf(Map<ReportLine, Map<Month, Decimal>> sums) {
        final all = _sum([
          for (final MapEntry(:key, value: months) in sums.entries)
            if (key.kind == line)
              for (final month in among) months[month] ?? Decimal.zero,
        ]);
        final rounded = all.withScale(0);
        return rounded.isZero ? null : Money(rounded, _now.mainCurrency).whole;
      }

      // A profit and loss has both.
      final what = !_now.names.isCompany
          ? ''
          : line == ReportLineKind.cameIn
          ? ' of income'
          : ' of costs';
      if (sumOf(_unsaid) case final sum?) {
        yield ReportNote(
          '$sum$what is only proposed, the same as you filed before. Accept it in Review.',
          about: NoteAbout.proposed,
          of: '$sum$what',
          opens: opens,
          kinds: [kind],
        );
      }
      if (sumOf(_waiting) case final sum?) {
        yield ReportNote(
          what.isEmpty
              ? '$sum of what isn’t sorted yet has a proposal in Review, and moves once you accept it.'
              : '$sum$what isn’t sorted yet but has a proposal in Review, and moves once you accept it.',
          about: NoteAbout.waiting,
          of: '$sum$what',
          opens: opens,
          kinds: [kind],
        );
      }
    }
  }

  String _listed(List<Month> months) => months.length > 3
      ? counted(months.length, 'month')
      : listed([for (final month in months) month.near(today)]);

  bool _allProven(int start, int end) =>
      _covers.isNotEmpty &&
      _covers.every(
        (cover) => _months.indexed.skip(start).take(end - start).every((month) {
          final known = cover.inMonth(
            month.$2,
            isEmpty: _wealth.isNothing((
              cover.state.name,
              cover.state.currency,
            ), _held.at + month.$1),
          );
          return known == Known.addsUp || known == Known.nothing;
        }),
      );
}

/// Those of [covers] that should have a file for a month. One that nobody has imported anything of for
/// longer than a few months is more likely closed.
List<AccountCover> withoutFile(Iterable<AccountCover> covers, Wealth wealth, Month month) => [
  for (final cover in covers)
    if (cover.last case final last? when (last + 3).compareTo(month) >= 0)
      if (cover.inMonth(
            month,
            isEmpty: wealth.isNothing((
              cover.state.name,
              cover.state.currency,
            ), wealth.months.indexOf(month)),
          ) ==
          Known.noFile)
        cover,
];

/// The line that a flow is in. Null for what the CPF paid, which isn't money that somebody could
/// have spent otherwise. All kinds of food are in one line. What isn't sorted is in the line that is
/// surely proposed for it.
ReportLine? lineOf(Flow flow, Proposed proposed) =>
    lineIn(flow, proposed.categoryFor(flow.booked.entry, flow.category));

/// The same with the category that is [proposed], if any is.
ReportLine? lineIn(Flow flow, String? proposed) {
  if (flow.isCpf) return flow.isIncome ? cpfLine : null;
  return (
    kind: flow.isIncome ? ReportLineKind.cameIn : ReportLineKind.wentOut,
    key: (proposed ?? flow.category).split(':').take(2).join(':'),
  );
}

const ReportLine cpfLine = (kind: ReportLineKind.cpf, key: 'CPF');
