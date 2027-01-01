import 'dart:typed_data';

import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/whose.dart';
import '../year_end/workbook.dart';
import '../year_end/year_end.dart' show profitName, unsortedNote, unsortedPart;
import '../year_end/year_end_files.dart' show shortName;
import 'report.dart';
import 'report_words.dart';

/// A report with every digit, also while amounts are hidden, because a file is made of it.
class ReportToSaveQuery extends LedgerQuery<Report?> {
  const ReportToSaveQuery(this.asked);
  final ReportQuery asked;
  @override
  Object? get given => asked;
  @override
  bool get isExact => true;
  @override
  Report? answer(LedgerNow now) => asked.answer(now);
}

/// An amount as a file has it: to the cent in a workbook, and in whole dollars on a page.
///
/// Cents are always the sum of the cents above them, so that everybody can add them up. Whole dollars
/// are those of the screen.
class PaperAmount {
  const PaperAmount(this.cents, this.whole);
  PaperAmount.of(Decimal amount) : cents = amount.withScale(2), whole = amount.withScale(0);
  static final zero = PaperAmount.of(Decimal.zero);
  final Decimal cents, whole;

  /// This one in whole dollars, with the cents of [parts].
  PaperAmount madeOf(Iterable<PaperAmount> parts) =>
      PaperAmount(parts.fold(zero.cents, (sum, part) => sum + part.cents), whole);

  PaperAmount operator -(PaperAmount other) =>
      PaperAmount(cents - other.cents, whole - other.whole);
  PaperAmount operator -() => PaperAmount(-cents, -whole);
}

/// A line of a report on paper.
sealed class PaperRow {
  const PaperRow(this.name);
  final String name;
}

/// The name of the lines below it.
class PaperHeading extends PaperRow {
  const PaperHeading(super.name);
}

/// An amount for each month, and one for all of them.
class PaperLine extends PaperRow {
  const PaperLine(
    super.name,
    this.amounts, {
    required this.total,
    this.before,
    this.start,
    this.isSum = false,
    this.isChange = false,
    this.isRounding = false,
  });
  final List<PaperAmount> amounts;

  /// Of all months, or how much more there is after them if it [isChange].
  final PaperAmount total;

  /// The same as [total], a year before. Null if that isn't asked for, or not known.
  final PaperAmount? before;

  /// What there was before the first month. Null for what isn’t held.
  final PaperAmount? start;
  final bool isSum, isChange;

  /// Whether it only has the cents that rounding leaves, which a page in whole dollars has no use for.
  final bool isRounding;
}

/// A report as it is in a file, with nothing in it that only the app can do.
class ReportPaper {
  ReportPaper(
    this.report,
    this.kind, {
    required this.ledger,
    required this.today,
    bool isCompared = false,
  }) : isCompared = isCompared && report.canCompare;
  final Report report;
  final ReportKind kind;

  /// What the ledger is called. Empty if it has no name.
  final String ledger;
  final Day today;

  /// Whether the year before has a column.
  final bool isCompared;

  bool get _isAssets => kind == ReportKind.assets;
  bool get _isProfit => report.isCompany && report.isOfKept(kind);
  int get _count => report.months.length;
  late final int? _unsorted = report.isCompany ? unsortedPart(report) : null;

  String get title => report.titleOf(kind);

  /// `Heron`, `Only what is Mei’s`
  List<String> get about => [
    if (ledger.isNotEmpty) ledger,
    if (report.whose case OnePerson(:final name)) 'Only what is $name’s',
  ];

  /// `1 April 2030 to 30 November 2030, in SGD`
  String get days {
    final last = report.period.last.last;
    final end = last.compareTo(today) > 0 ? today : last;
    return '${report.period.first.first.full} to ${end.full}, in ${report.currency}';
  }

  /// The name of the column with [PaperLine.total].
  String get totalName => _isAssets ? 'Change' : 'Total';

  /// The name of a file with this, without its ending.
  String get fileName => shortName(
    [
      if (ledger.isNotEmpty) ledger,
      if (report.whose case OnePerson(:final name)) name,
      title,
      report.spanned,
    ].join(' '),
  );

  /// The answer of the report. Whoever reads a file isn't always the “you” of the screen.
  Said get said {
    final isShort = !report.isCompany && kind != ReportKind.income;
    final said = report.say(kind, isCompared: isCompared, isShort: isShort);
    return !report.isCompany && _isAssets
        ? (title: '${report.worthName} ${said.title}', text: said.text)
        : said;
  }

  /// What a reader has to know about the numbers.
  late final List<String> notes = Money.exactly(_notes);
  List<String> _notes() => [
    if (report.isCompany) ...[
      if (_unsorted case final percent?)
        'Provisional: ${unsortedNote(percent)}, so the profit can still change.',
      'These are working papers from the files of the banks, and not financial statements that are ready '
          'to file. Unpaid invoices and bills, depreciation, stock and tax that is still owed aren’t in '
          'them.',
    ],
    if (!_isAssets && !report.isOfCash(kind))
      for (final (rows, name) in [
        if (report.isOfKept(kind))
          (report.wentOut, report.isCompany ? ' of costs' : ' that went out'),
        if (kind == ReportKind.income)
          (report.cameIn, report.isCompany ? ' of income' : ' that came in'),
      ])
        for (final row in rows)
          if (row.isUnsorted && !row.total.withScale(0).isZero)
            '${report.cash(row.total)}$name isn’t sorted yet.',
    for (final note in report.notesOf(kind))
      // What waits is part of what isn’t sorted, and only the app can do something about it.
      if (note.about == NoteAbout.proposed)
        '${note.of} is only proposed by the app, and nobody has confirmed it.'
      else if (note.about != NoteAbout.waiting)
        note.text,
  ];

  // ---- Its lines

  static List<PaperAmount> _paper(Iterable<Decimal> amounts) =>
      amounts.map(PaperAmount.of).toList();

  /// What a category came to. The cents of its months are what its total has.
  PaperLine _category(ReportRow row, {bool isBelow = false}) {
    PaperAmount signed(PaperAmount amount) => isBelow ? -amount : amount;
    final amounts = _paper(row.amounts), before = row.before;
    return PaperLine(
      row.name,
      amounts.map(signed).toList(),
      total: signed(PaperAmount.of(row.total).madeOf(amounts)),
      before: isCompared && before != null
          ? signed(PaperAmount.of(row.totalBefore!).madeOf(_paper(before)))
          : null,
    );
  }

  /// What accounts held. Its total is from before the first month to the end of the last.
  PaperLine _held(ReportRow row) {
    PaperAmount of(Decimal amount) => PaperAmount.of(row.shown(amount));
    PaperAmount change(Decimal from, Decimal to) =>
        PaperAmount(of(to).cents - of(from).cents, of(to - from).whole);
    return PaperLine(
      row.name,
      row.amounts.map(of).toList(),
      total: change(row.start!, row.amounts.last),
      before: isCompared && row.before != null ? change(row.startBefore!, row.before!.last) : null,
      start: of(row.start!),
      isChange: true,
    );
  }

  /// A sum of [lines], whose whole dollars are those that the screen has: [amounts], [total] and
  /// [before].
  PaperLine _sum(
    String name,
    Iterable<PaperLine> lines, {
    required List<Decimal> amounts,
    required Decimal total,
    required Decimal? before,
    Decimal? start,
    bool isChange = false,
    bool isSum = true,
  }) => PaperLine(
    name,
    [
      for (var i = 0; i < _count; i++)
        PaperAmount.of(amounts[i]).madeOf(lines.map((line) => line.amounts[i])),
    ],
    total: PaperAmount.of(total).madeOf(lines.map((line) => line.total)),
    before: !isCompared || before == null
        ? null
        : PaperAmount.of(before).madeOf([for (final line in lines) ?line.before]),
    start: start == null
        ? null
        : PaperAmount.of(start).madeOf([for (final line in lines) ?line.start]),
    isSum: isSum,
    isChange: isChange,
  );

  PaperLine _sumOfChanges(
    String name,
    Iterable<PaperLine> lines,
    Decimal Function(WorthChange) of, {
    bool isSum = true,
  }) => _sum(
    name,
    lines,
    amounts: report.changes.map(of).toList(),
    total: of(report.all),
    before: report.allBefore == null ? null : of(report.allBefore!),
    isSum: isSum,
  );

  /// [a] without [b].
  static PaperLine _less(
    String name,
    PaperLine a,
    PaperLine b, {
    bool isSum = true,
    bool isChange = false,
  }) => PaperLine(
    name,
    [for (final (i, amount) in a.amounts.indexed) amount - b.amounts[i]],
    total: a.total - b.total,
    before: a.before == null || b.before == null ? null : a.before! - b.before!,
    isSum: isSum,
    isChange: isChange,
  );

  /// The cents that [sum] has and [lines] don't. Null if there are none.
  PaperLine? _rounding(PaperLine sum, Iterable<PaperLine> lines) {
    PaperAmount rest(PaperAmount all, Iterable<PaperAmount> parts) =>
        PaperAmount(all.cents - PaperAmount.zero.madeOf(parts).cents, PaperAmount.zero.whole);
    final line = PaperLine(
      'Rounding',
      [for (var i = 0; i < _count; i++) rest(sum.amounts[i], lines.map((line) => line.amounts[i]))],
      total: rest(sum.total, lines.map((line) => line.total)),
      before: sum.before == null
          ? null
          : rest(sum.before!, [for (final line in lines) ?line.before]),
      isChange: sum.isChange,
      isRounding: true,
    );
    return [...line.amounts, line.total, ?line.before].every((amount) => amount.cents.isZero)
        ? null
        : line;
  }

  late final List<PaperLine> _cameIn = report.cameIn.map(_category).toList(),
      _wentOut = report.wentOut.map(_category).toList();
  late final PaperLine _allIn = _sumOfChanges(
    _isProfit ? 'Total income' : report.cameInName,
    _cameIn,
    (change) => change.cameIn,
  );
  late final PaperLine _allOut = _sumOfChanges(
    _isProfit ? 'Total costs' : report.wentOutName,
    _wentOut,
    (change) => change.wentOut,
  );
  PaperLine _kept(String name, {bool isSum = true, bool isChange = false}) =>
      _less(name, _allIn, _allOut, isSum: isSum, isChange: isChange);

  late final List<PaperRow> rows = switch (kind) {
    _ when report.isOfCash(kind) => _cash,
    _ when _isProfit => [
      const PaperHeading('Income'),
      ..._cameIn,
      _allIn,
      const PaperHeading('Costs'),
      ..._wentOut,
      _allOut,
      _kept(profitName(_unsorted)),
    ],
    ReportKind.cash => [
      _allIn,
      _allOut,
      _kept(report.keptName),
      if (_wentOut.isNotEmpty) const PaperHeading('What went out'),
      ..._wentOut,
    ],
    ReportKind.income => [..._cameIn, _allIn, if (report.cpf case final cpf?) _category(cpf)],
    ReportKind.assets => _assets,
  };

  List<PaperRow> get _assets {
    final owned = [
      for (final row in report.accounts)
        if (!row.isOwed) _held(row),
    ];
    final owed = [
      for (final row in report.accounts)
        if (row.isOwed) _held(row),
    ];
    PaperLine sum(String name, List<PaperLine> lines, List<Decimal> all, List<Decimal>? before) =>
        _sum(
          name,
          lines,
          amounts: all.sublist(1),
          total: all.last - all.first,
          before: before == null ? null : before.last - before.first,
          start: all.first,
          isChange: true,
        );
    final allOwned = sum('Total assets', owned, report.owned, report.ownedBefore);
    final allOwed = sum('Total liabilities', owed, report.owed, report.owedBefore);
    // Whole dollars are those of the screen, which knows the worth and not only its two sides.
    final sides = _less('', allOwned, allOwed);
    PaperAmount withWhole(PaperAmount amount, Decimal whole) =>
        PaperAmount(amount.cents, whole.withScale(0));
    final atStart = PaperAmount(
      allOwned.start!.cents - allOwed.start!.cents,
      report.all.from.withScale(0),
    );
    final worth = PaperLine(
      report.worthName,
      [for (final (i, change) in report.changes.indexed) withWhole(sides.amounts[i], change.to)],
      total: withWhole(sides.total, report.all.change),
      before: sides.before == null ? null : withWhole(sides.before!, report.allBefore!.change),
      start: atStart,
      isSum: true,
      isChange: true,
    );

    final starts = <Decimal>[atStart.cents, for (final amount in worth.amounts) amount.cents];
    final together = PaperLine(
      'Together',
      [
        for (final (i, change) in report.changes.indexed)
          PaperAmount(starts[i + 1] - starts[i], change.change.withScale(0)),
      ],
      total: worth.total,
      before: worth.before,
      isSum: true,
      isChange: true,
    );
    final parts = [
      for (final part in report.parts)
        if (part.name == report.keptName)
          _kept(_isProvisional ? profitName(_unsorted) : part.name, isSum: false, isChange: true)
        else
          _part(part),
    ];
    return [
      if (report.isCompany || owned.isNotEmpty)
        PaperHeading(report.isCompany ? 'Assets' : 'What is owned'),
      ...owned,
      if (report.isCompany) allOwned,
      if (report.isCompany || owed.isNotEmpty)
        PaperHeading(report.isCompany ? 'Liabilities' : 'What is owed'),
      ...owed,
      if (report.isCompany) allOwed,
      worth,
      PaperHeading(report.isCompany ? 'What changed net assets' : 'What changed it'),
      ...parts,
      ?_rounding(together, parts),
      together,
    ];
  }

  bool get _isProvisional => _unsorted != null;

  PaperLine _part(ChangePart part) {
    final amounts = _paper(part.amounts), before = part.before;
    return PaperLine(
      part.name,
      amounts,
      total: PaperAmount.of(part.total).madeOf(amounts),
      before: !isCompared || part.totalBefore == null
          ? null
          : PaperAmount.of(part.totalBefore!).madeOf(_paper(before!)),
      isChange: true,
    );
  }

  /// How the cash of a business changed, by who it was from.
  List<PaperRow> get _cash {
    PaperLine asChange(String name, PaperLine line, {bool isBelow = false}) => PaperLine(
      name,
      [for (final amount in line.amounts) isBelow ? -amount : amount],
      total: isBelow ? -line.total : line.total,
      before: line.before == null || !isBelow ? line.before : -line.before!,
      isChange: true,
    );
    final groups = [
      for (final (i, group) in report.cashParts.indexed)
        (
          group: group,
          // The first is the profit and loss, to the cent.
          lines: i == 0
              ? [
                  asChange(group.parts.first.name, _allIn),
                  asChange(group.parts.last.name, _allOut, isBelow: true),
                ]
              : group.parts.map(_part).toList(),
        ),
    ];
    // What there is at the start and at the end isn't a sum of its months.
    PaperLine held(String name, Decimal Function(CashChange) of, {bool isSum = false}) {
      final part = report.cashPart(name, of);
      return PaperLine(
        name,
        _paper(part.amounts),
        total: PaperAmount.of(part.total),
        before: isCompared && part.totalBefore != null ? PaperAmount.of(part.totalBefore!) : null,
        isSum: isSum,
      );
    }

    final start = held('At the start', (change) => change.from);
    final end = held('At the end', (change) => change.to, isSum: true);
    final raw = report.cashPart('Change in cash', (change) => change.change);
    final sides = _less(raw.name, end, start);
    final change = PaperLine(
      raw.name,
      [
        for (final (i, amount) in sides.amounts.indexed)
          PaperAmount(amount.cents, raw.amounts[i].withScale(0)),
      ],
      total: PaperAmount(sides.total.cents, raw.total.withScale(0)),
      before: sides.before == null
          ? null
          : PaperAmount(sides.before!.cents, raw.totalBefore!.withScale(0)),
      isChange: true,
    );
    return [
      for (final (:group, :lines) in groups) ...[
        PaperHeading(group.name),
        ...lines,
        if (lines.length > 1)
          if (report.cashSumOf(group) case final sum)
            _sum(
              sum.name,
              lines,
              amounts: sum.amounts,
              total: sum.total,
              before: sum.totalBefore,
              isChange: true,
            ),
      ],
      const PaperHeading('Cash'),
      start,
      ?_rounding(change, [for (final group in groups) ...group.lines]),
      change,
      end,
    ];
  }

  // ---- As an Excel file

  /// The report in an Excel file, to the cent.
  Uint8List get workbook => workbookOf([_sheet], on: today);

  Sheet get _sheet {
    final months = report.months;
    List<Cell?> line(PaperLine line) => [
      Cell.text(line.name, line.isSum ? Look.strong : Look.plain),
      Cell.amount(line.total.cents, isStrong: line.isSum),
      if (isCompared)
        if (line.before case final before?)
          Cell.amount(before.cents, isStrong: line.isSum)
        else
          null,
      if (_isAssets)
        if (line.start case final start?) Cell.amount(start.cents, isStrong: line.isSum) else null,
      for (final amount in line.amounts) Cell.amount(amount.cents, isStrong: line.isSum),
    ];
    final rows = <List<Cell?>>[
      [
        Cell.text([title, ...about].join(', '), Look.title),
      ],
      [Cell.text(days)],
      [
        for (final name in [
          '',
          totalName,
          if (isCompared) 'Year before',
          if (_isAssets) '${(report.period.first + -1).short} ${(report.period.first + -1).year}',
          for (final month in months) '${month.short} ${month.year}',
        ])
          Cell.text(name, Look.head),
      ],
      for (final row in this.rows)
        ...switch (row) {
          PaperHeading(:final name) => [
            const <Cell?>[],
            [Cell.text(name, Look.strong)],
          ],
          final PaperLine row => [line(row)],
        },
      const [],
      if (notes.isNotEmpty) [const Cell.text('To know', Look.strong)],
      for (final note in notes) [Cell.text(note)],
      [Cell.text('Made on ${today.full} with Pursefolk.')],
    ];
    return Sheet(
      title,
      widths: [34, 16, if (isCompared) 16, for (final _ in months) 13, if (_isAssets) 13],
      headRow: 3,
      rows: rows,
    );
  }
}

/// An amount on a page, in whole dollars. A dash if it is nothing.
String onPaper(PaperAmount amount, {bool isSigned = false}) => Money.exactly(
  () => amount.whole.isZero
      ? '–'
      : '${isSigned && amount.whole.sign > 0 ? '+' : ''}${Money(amount.whole, 'SGD').wholeNumber}',
);
