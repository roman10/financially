import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'amount_row.dart';

/// What the chart is made of, the largest first. Each line says how much of all it is, and what
/// stands out about it.
class ReportLines extends StatelessWidget {
  const ReportLines(
    this.report, {
    required this.kind,
    required this.index,
    required this.onOpened,
    super.key,
  });
  final Report report;
  final ReportKind kind;

  /// Of the chosen month. Null is all of them.
  final int? index;

  /// Without a month, it is about all of them.
  final void Function(ReportLine line, Month? month) onOpened;

  /// Whether a line says what [finding] does, so that it needn't be said twice.
  static bool says(Finding finding, Report report) {
    final line = finding.line, row = line == null ? null : report.row(line);
    if (row == null) return false;
    if (line!.kind == ReportLineKind.holds) return _shareOf(row, report, null) != null;
    return row.isUnsorted || _onlyIn(row, report) == finding.month;
  }

  /// The only month of several with anything of a category. Null if there are more.
  static Month? _onlyIn(ReportRow row, Report report) {
    final there = [
      for (final (i, amount) in row.amounts.indexed)
        if (!amount.isZero) report.months[i],
    ];
    return there.length == 1 && report.months.length > 1 ? there.single : null;
  }

  static List<ReportRow> _owned(Report report) => [
    for (final row in report.accounts)
      if (!row.isOwed) row,
  ];

  static Decimal _sum(Iterable<Decimal> amounts) =>
      amounts.fold(Decimal.zero, (sum, amount) => sum + amount);

  /// `62%` of everything of its kind, in the month at [index] or in all of them. Null if that can't
  /// be said, or says nothing.
  static String? _shareOf(ReportRow row, Report report, int? index) {
    final change = index == null ? report.all : report.changes[index];
    final isHeld = row.line.kind == ReportLineKind.holds, owned = _owned(report);
    if (row.isOwed || isHeld && owned.length < 2) return null;
    final amount = _amountOf(row, index);
    final all = switch (row.line.kind) {
      ReportLineKind.wentOut => change.wentOut,
      ReportLineKind.cameIn => change.cameIn,
      ReportLineKind.holds => _sum([for (final row in owned) _amountOf(row, index)]),
      // It isn't in what came in.
      ReportLineKind.cpf => Decimal.zero,
    };
    // Some of it can have come back.
    if (amount.sign <= 0 || amount > all) return null;
    final share = (amount * Decimal.parse('100') / all).withScale(0);
    return share.isZero ? 'Less than 1%' : '$share%';
  }

  /// What accounts hold is that of the last month if none is chosen, and all else is a sum.
  static Decimal _amountOf(ReportRow row, int? index) => row.shown(switch (index) {
    final index? => row.amounts[index],
    null when row.line.kind == ReportLineKind.holds => row.amounts.last,
    null => row.total,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: report.isOfCash(kind)
        ? _cash()
        : report.isCompany && report.isOfKept(kind)
        ? _profit(context)
        : kind == ReportKind.assets
        ? [..._assets(context), ..._changed(context)]
        : _flows(context),
  );

  /// Without those that have nothing, the largest first.
  List<ReportRow> _sorted(Iterable<ReportRow> rows) => [
    for (final row in rows)
      if (!_amountOf(row, index).isZero) row,
  ]..sort((a, b) => _amountOf(b, index).compareTo(_amountOf(a, index)));

  List<Widget> _flows(BuildContext context) {
    // What isn't sorted is where its size puts it, because it can be more than most that is.
    final rows = [
      ..._sorted(report.rowsOf(kind)),
      if (kind == ReportKind.income) ..._sorted([?report.cpf]),
    ];
    final month = index == null ? null : report.nameOf(report.months[index!]);
    return [
      _heading(switch ((kind, month)) {
        (ReportKind.cash, null) => 'Went out',
        (ReportKind.cash, final month?) => 'Went out in $month',
        (_, null) => 'Came in',
        (_, final month?) => 'Came in during $month',
      }),
      if (rows.isEmpty) const Text('Nothing.') else const Rule(),
      for (final row in rows) _row(context, row, rows),
    ];
  }

  /// What a business earned and what that cost, with what is left.
  List<Widget> _profit(BuildContext context) {
    final change = index == null ? report.all : report.changes[index!];
    String said(Decimal amount) => Money(amount, report.currency).wholeNumber;
    return [
      for (final (name, sum, rows, all) in [
        (report.cameInName, 'Total income', report.cameIn, change.cameIn),
        (report.wentOutName, 'Total costs', report.wentOut, change.wentOut),
      ]) ...[
        _heading(name),
        if (rows.every((row) => _amountOf(row, index).isZero))
          const Text('Nothing.')
        else ...[
          const Rule(),
          for (final sorted in [_sorted(rows)])
            for (final row in sorted) _row(context, row, sorted),
          _together(sum, said(all)),
        ],
      ],
      _together(report.keptName, said(report.keptOf(change))),
    ];
  }

  /// Every part of how the cash of a business changed.
  List<Widget> _cash() {
    Decimal of(ChangePart part) => index == null ? part.total : part.amounts[index!];
    final now = report.cashIn(index);
    return [
      for (final group in report.cashParts) ...[
        _heading(group.name),
        const Rule(),
        for (final part in group.parts) _sumLine(part.name, _signed(of(part))),
        if (group.parts.length > 1) _together(group.sum, _signed(of(report.cashSumOf(group)))),
      ],
      _heading('Cash'),
      const Rule(),
      _sumLine('At the start', Money(now.from, report.currency).wholeNumber),
      _sumLine('Change in cash', _signed(now.change)),
      _together('At the end', Money(now.to, report.currency).wholeNumber),
    ];
  }

  List<Widget> _assets(BuildContext context) {
    final owned = [
      for (final row in _owned(report))
        if (!_amountOf(row, index).isZero) row,
    ];
    final owed = [
      for (final row in report.accounts)
        if (row.isOwed && !_amountOf(row, index).isZero) row,
    ];
    final all = [...owned, ...owed];
    final (own, owe) = _ownAndOwe;
    return [
      if (all.isEmpty) ...[_heading(own), const Text('Nothing.')],
      for (final (name, rows) in [(own, owned), (owe, owed)])
        if (rows.isNotEmpty) ...[
          _heading(name),
          const Rule(),
          for (final row in rows) _row(context, row, all),
          if (report.isCompany) _total(isOwed: name == owe),
        ],
      if (all.isNotEmpty)
        // Without a bar, so that nobody takes it for one more line of what is owed.
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: _together(report.worthName, Money(_worth, report.currency).wholeNumber),
        ),
    ];
  }

  Widget _total({required bool isOwed}) {
    final sums = isOwed ? report.owed : report.owned;
    final amount = index == null ? sums.last : sums[index! + 1];
    return _together(
      isOwed ? 'Total liabilities' : 'Total assets',
      Money(amount, report.currency).wholeNumber,
    );
  }

  Decimal get _worth => (index == null ? report.all : report.changes[index!]).to;

  /// `You own` and `You owe`, or `Mei owned` and `Mei owed` in a month that is over.
  (String, String) get _ownAndOwe {
    final isPast = index != null || report.back > 0;
    return switch (report.whose) {
      _ when report.isCompany => ('Assets', 'Liabilities'),
      _ when isPast => ('$_who owned', '$_who owed'),
      Everyone() => ('You own', 'You owe'),
      OnePerson() => ('$_who owns', '$_who owes'),
    };
  }

  String get _who => switch (report.whose) {
    Everyone() => 'You',
    OnePerson(:final name) => name,
  };

  /// How the net worth changed, in all parts.
  Iterable<Widget> _changed(BuildContext context) sync* {
    yield _heading(report.isCompany ? 'What changed net assets' : 'What changed it', top: 28);
    final change = index == null ? report.all : report.changes[index!];
    for (final part in report.parts) {
      yield _sumLine(part.name, _signed(index == null ? part.total : part.amounts[index!]));
    }
    yield _together('Together', _signed(change.change));
  }

  String _signed(Decimal amount) =>
      '${amount.withScale(0).sign > 0 ? '+' : ''}${Money(amount, report.currency).wholeNumber}';

  /// What the lines above it come to.
  Widget _together(String name, String amount) => _sumLine(name, amount, style: Type.strong);

  Widget _sumLine(String name, String amount, {TextStyle? style}) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(name, style: style)),
          Text(amount, style: style),
        ],
      ),
    ),
  );

  Widget _heading(String text, {double top = 18}) => Padding(
    padding: EdgeInsets.only(top: top, bottom: 8),
    child: Semantics(header: true, child: Text(text, style: Type.heading)),
  );

  Widget _row(BuildContext context, ReportRow row, List<ReportRow> all) {
    final tones = context.tones, amount = _amountOf(row, index);
    final about = _about(row);
    final month = index != null
        ? report.months[index!]
        : kind == ReportKind.assets
        ? report.months.last
        : null;
    return AmountRow(
      name: row.name,
      amount: Money(amount, report.currency).wholeNumber,
      about: capital(about.join(' · ')),
      part: AmountRow.partOf(amount, [for (final row in all) _amountOf(row, index)]),
      color: switch (row.line.kind) {
        ReportLineKind.cameIn => tones.cameIn,
        ReportLineKind.cpf => tones.ink3,
        ReportLineKind.wentOut => tones.wentOut,
        ReportLineKind.holds => row.isOwed ? tones.wentOut : tones.prices,
      },
      isUnsorted: row.isUnsorted,
      isStrong: _isHigh(row),
      label: [row.name, report.cash(amount), ...about].join(', '),
      onPressed: () => onOpened(row.line, month),
    );
  }

  /// Whether it was far above a usual month in the one that is chosen.
  bool _isHigh(ReportRow row) => index != null && row.high.contains(index);

  List<String> _about(ReportRow row) {
    final share = _shareOf(row, report, index);
    if (row.line.kind == ReportLineKind.holds) {
      if (share == null) return const [];
      if (report.isCompany) return ['$share of all assets'];
      final (own, _) = _ownAndOwe;
      return ['$share of what ${own.replaceFirst('You', 'you')}'];
    }
    final only = _onlyIn(row, report), average = row.average, usual = row.usual;
    // One that is there now and then has no amount for a month that would say anything.
    final isMostly = row.amounts.where((amount) => !amount.isZero).length * 2 > row.amounts.length;
    return [
      if (row.line.kind == ReportLineKind.cpf) 'not in what came in' else ?share,
      if (row.isUnsorted)
        row.line.kind == ReportLineKind.cameIn
            ? 'nobody has said where it is from'
            : 'nobody has said what it was for'
      else if (index != null) ...[
        if (_isHigh(row) && usual != null) 'usually ${report.cash(usual)}',
      ] else if (only != null)
        'all of it in ${report.nameOf(only)}'
      else if (isMostly && average != null)
        'about ${report.cash(average)} a month',
    ];
  }
}
