import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../parts/cell_grid.dart';
import '../screen.dart';
import 'changed_report.dart';
import 'report_bars.dart';
import 'report_chart.dart';
import 'report_head.dart';
import 'report_parts_list.dart';

/// The chart and the amounts below it, month under month. Each amount opens what it is made of.
class ReportTable extends StatelessWidget {
  const ReportTable(this.report, {required this.place, super.key});
  final Report report;
  final ReportsPlace place;

  static const _chartHeight = 206.0;

  bool get _isCompared => place.isCompared && report.canCompare;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final columns = _Columns(space.maxWidth, report.months.length, isCompared: _isCompared);
      final places = App.of(context).places, step = columns.step;
      final cell = place.cell, row = cell == null ? null : report.row(cell.line);
      final chosen = place.month == null ? -1 : report.months.indexOf(place.month!);
      final bars = ReportBars(report, place.kind, isCompared: _isCompared, row: row, steps: 4);
      final table = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (report.captionOf(place.kind) case final caption?)
            Padding(
              padding: EdgeInsets.only(left: columns.name, bottom: 4),
              child: Text(caption, style: Type.small.copyWith(color: context.tones.ink2)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: columns.name + step * report.months.length,
              height: _chartHeight,
              child: ReportChart(
                bars,
                columns: (
                  left: columns.name,
                  width: step,
                  offset: columns.side + columns.bar / 2,
                  bar: columns.bar,
                ),
                chosen: chosen < 0 ? null : chosen,
                onChosen: (at) => places.replace(
                  place.changed(month: () => at == null ? null : report.months[at]),
                ),
              ),
            ),
          ),
          _Rows(report, place: place, columns: columns, isCompared: _isCompared),
        ],
      );
      // Always a stack, so that nothing in the table begins again when a month is chosen.
      return Stack(
        children: [
          Positioned(
            left: columns.name + step * max(chosen, 0) + 1,
            width: step - 2,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: chosen < 0 ? null : context.tones.chosen,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
          table,
        ],
      );
    },
  );
}

/// How wide each column is.
class _Columns {
  _Columns(double all, this.months, {required this.isCompared}) {
    final isNarrow = all < 860;
    before = !isCompared
        ? 0
        : isNarrow
        ? 72
        : 84;
    total = isNarrow ? 72 : 88;
    final ends = total + before, least = isNarrow ? 112 : 168;
    step = ((all - ends - least) / months).clamp(30.0, 240.0).floorToDouble();
    name = all - ends - step * months;
    side = step < 46 ? 3 : 8;
    bar = step < 46 ? step - 12 : min(step - 14, max(32, step / 4));
  }
  final int months;
  final bool isCompared;
  late final double name, step, before, total;

  /// Between the end of a number and the end of its column.
  late final double side;

  /// The width of a bar in the chart, which ends where the numbers do.
  late final double bar;
}

class _Rows extends StatelessWidget {
  const _Rows(this.report, {required this.place, required this.columns, required this.isCompared});
  final Report report;
  final ReportsPlace place;
  final _Columns columns;
  final bool isCompared;

  /// The rows that can be opened, in the order they are in.
  List<ReportRow> get _rows => [
    ...report.rowsOf(place.kind),
    if (place.kind == ReportKind.income && !report.isCompany) ?report.cpf,
  ];

  List<Decimal> _each(Decimal Function(WorthChange) of) => report.changes.map(of).toList();

  @override
  Widget build(BuildContext context) {
    final Report(:all, :allBefore) = report;
    final rows = _rows;
    final tones = context.tones, isAssets = place.kind == ReportKind.assets;
    final writing = _writer(context, rows), ends = _endWriter(context, rows);
    Widget sum(
      String name,
      Decimal Function(WorthChange) of, {
      Decimal Function(WorthChange)? total,
      bool isStrong = true,
    }) => _SumRow(
      name,
      amounts: _each(of),
      total: (total ?? of)(all),
      before: allBefore == null ? null : (total ?? of)(allBefore),
      writing: writing,
      ends: ends,
      columns: columns,
      currency: report.currency,
      isChange: isAssets,
      isStrong: isStrong,
    );
    // Only a business has these sums, because its balance sheet is made of them.
    Widget held({required bool isOwed}) {
      final sums = isOwed ? report.owed : report.owned;
      final before = isOwed ? report.owedBefore : report.ownedBefore;
      return _SumRow(
        isOwed ? 'Total liabilities' : 'Total assets',
        amounts: sums.sublist(1),
        total: sums.last - sums.first,
        before: before == null ? null : before.last - before.first,
        writing: writing,
        ends: ends,
        columns: columns,
        currency: report.currency,
        isChange: true,
        isStrong: true,
      );
    }

    final isSheet = isAssets && report.isCompany;
    final firstOwed = rows.indexWhere((row) => row.isOwed);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 0, 4),
      child: Semantics(
        header: true,
        child: Text(text, style: Type.group.copyWith(color: tones.ink3)),
      ),
    );
    if (report.isOfCash(place.kind)) {
      Widget line(ChangePart part, {bool isChange = true, bool isStrong = false}) => _SumRow(
        part.name,
        amounts: part.amounts,
        total: part.total,
        before: part.totalBefore,
        writing: writing,
        ends: ends,
        columns: columns,
        currency: report.currency,
        isChange: isChange,
        isStrong: isStrong,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, 'Total'),
          for (final group in report.cashParts) ...[
            heading(group.name),
            for (final part in group.parts) line(part),
            if (group.parts.length > 1) line(report.cashSumOf(group), isStrong: true),
          ],
          heading('Cash'),
          line(report.cashPart('At the start', (change) => change.from), isChange: false),
          line(report.cashPart('Change in cash', (change) => change.change)),
          line(
            report.cashPart('At the end', (change) => change.to),
            isChange: false,
            isStrong: true,
          ),
          const Rule(),
        ],
      );
    }
    final isProfit = report.isCompany && report.isOfKept(place.kind);
    final firstCost = rows.indexWhere((row) => row.line.kind == ReportLineKind.wentOut);
    final beforeCosts = [sum('Total income', (change) => change.cameIn), heading('Costs')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, isAssets ? 'Change' : 'Total'),
        if (isProfit) heading('Income'),
        if (place.kind == ReportKind.cash) ...[
          sum('Came in', (change) => change.cameIn),
          sum('Went out', (change) => change.wentOut),
          sum(report.keptName, report.keptOf),
          if (rows.isNotEmpty) heading('What went out'),
        ],
        CellGrid(
          rows: [
            for (final row in rows) [true, for (final amount in row.amounts) !amount.isZero, true],
          ],
          builder: (context, focusOf) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (isProfit && i == firstCost) ...beforeCosts,
                if (isSheet && i == 0) heading('Assets'),
                if (isSheet && i == firstOwed) ...[held(isOwed: false), heading('Liabilities')],
                if (isAssets && !isSheet && (i == 0 || row.isOwed != rows[i - 1].isOwed))
                  heading(row.isOwed ? 'What you owe' : 'What you own'),
                if (row.line.kind == ReportLineKind.cpf) sum('Came in', (change) => change.cameIn),
                _LineRow(
                  row,
                  report: report,
                  open: place.cell,
                  isCompared: isCompared,
                  writing: writing,
                  ends: ends,
                  columns: columns,
                  focusOf: (column) => focusOf(i, column),
                  onCell: (month) =>
                      App.of(context).places.replace(place.into((line: row.line, month: month))),
                  onRow: () => _openRow(context, row),
                ),
                if (place.cell case final cell?
                    when cell.line == row.line &&
                        (cell.month == null || report.months.contains(cell.month)))
                  _Opened(cell, report: report, place: place),
              ],
            ],
          ),
        ),
        if (isProfit) ...[
          if (firstCost < 0) ...beforeCosts,
          sum('Total costs', (change) => change.wentOut),
          sum(report.keptName, report.keptOf),
        ] else if (place.kind == ReportKind.income && report.cpf == null)
          sum('Came in', (change) => change.cameIn),
        if (isAssets) ...[
          if (isSheet) held(isOwed: firstOwed >= 0),
          if (isSheet && firstOwed < 0) ...[heading('Liabilities'), held(isOwed: true)],
          sum(report.worthName, (change) => change.to, total: (change) => change.change),
          heading(report.isCompany ? 'What changed net assets' : 'What changed it'),
          for (final (:name, :amounts, :total, before: _, :totalBefore) in report.parts)
            _SumRow(
              name,
              amounts: amounts,
              total: total,
              before: totalBefore,
              writing: writing,
              ends: ends,
              columns: columns,
              currency: report.currency,
              isChange: true,
              isStrong: false,
            ),
          sum('Together', (change) => change.change),
        ],
        const Rule(),
      ],
    );
  }

  /// All that is in a line, or for what is held the last month that has any.
  void _openRow(BuildContext context, ReportRow row) {
    final places = App.of(context).places;
    if (row.line.kind != ReportLineKind.holds) {
      return places.replace(place.into((line: row.line, month: null)));
    }
    final last = row.amounts.lastIndexWhere((amount) => !amount.isZero);
    if (last >= 0) places.replace(place.into((line: row.line, month: report.months[last])));
  }

  Widget _header(BuildContext context, String total) {
    final tones = context.tones, muted = Type.small.copyWith(color: tones.ink3);
    Widget end(String text) => ExcludeSemantics(
      child: Text(text, textAlign: TextAlign.right, style: muted),
    );
    return Padding(
      padding: EdgeInsets.only(top: columns.step < 50 ? 11 : 3, bottom: 6),
      child: _Line(
        columns: columns,
        name: const SizedBox.shrink(),
        cells: [
          for (final (i, month) in report.months.indexed)
            _month(
              month,
              report.missing[i],
              month == place.month ? type(12, weight: 680, color: tones.ink) : muted,
              tones,
            ),
        ],
        before: end('Year before'),
        total: end(total),
      ),
    );
  }

  Widget _month(Month month, List<String> missing, TextStyle style, Tones tones) {
    final text = Text(month.short, softWrap: false, style: style);
    if (missing.isEmpty) {
      return ExcludeSemantics(
        child: Align(alignment: Alignment.centerRight, child: text),
      );
    }
    return Tooltip(
      message: 'No file for ${listedUpTo(3, missing)}',
      excludeFromSemantics: true,
      child: ExcludeSemantics(
        child: columns.step < 50
            // Above the name if there is no room beside it.
            ? Stack(
                alignment: Alignment.bottomRight,
                clipBehavior: Clip.none,
                children: [
                  text,
                  const Positioned(top: -9, right: 0, child: MissingMark()),
                ],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 4,
                children: [
                  const MissingMark(),
                  Flexible(child: text),
                ],
              ),
      ),
    );
  }

  /// Whole amounts, in smaller digits if the columns are narrow, or short ones if even those don't
  /// fit. All are the same, so that they can be compared.
  _Writing _writer(BuildContext context, List<ReportRow> rows) => _fitting(
    context,
    [
      for (final row in rows) ...row.amounts.map(row.shown),
      if (place.kind == ReportKind.assets && report.isCompany) ...[...report.owned, ...report.owed],
      ..._each((change) => change.cameIn),
      ..._each((change) => change.wentOut),
      ..._each(report.keptOf),
      if (place.kind == ReportKind.assets) ..._each((change) => change.to),
      if (report.isOfCash(place.kind)) ...[
        for (final group in report.cashParts) ...[
          for (final part in group.parts) ...part.amounts,
          ...report.cashSumOf(group).amounts,
        ],
        for (final change in report.cashChanges!) ...[change.from, change.to],
      ],
    ].map(_whole),
    room: columns.step - min(columns.side, 4) - 1,
    shortSize: columns.step < 42 ? 11 : 12.5,
  );

  /// The same for the columns at the end, whose sums can be longer than any month.
  _Writing _endWriter(BuildContext context, List<ReportRow> rows) {
    final isAssets = place.kind == ReportKind.assets;
    final sums = [
      for (final row in rows)
        for (final total in [row.total, if (isCompared) ?row.totalBefore]) row.shown(total),
      for (final change in [report.all, if (isCompared) ?report.allBefore])
        if (isAssets) change.change else ...[change.cameIn, change.wentOut, report.keptOf(change)],
      if (isAssets)
        for (final part in report.parts) ...[part.total, if (isCompared) ?part.totalBefore],
    ];
    return _fitting(
      context,
      sums.map(isAssets ? _signed : _whole),
      room: (isCompared ? min(columns.total, columns.before) : columns.total) - columns.side,
      shortSize: 12.5,
    );
  }

  static String _whole(Decimal amount) => Money(amount, 'SGD').wholeNumber;

  _Writing _fitting(
    BuildContext context,
    Iterable<String> texts, {
    required double room,
    required double shortSize,
  }) {
    final longest = texts.fold('', (most, text) => text.length > most.length ? text : most);
    final around = DefaultTextStyle.of(context).style, scaler = MediaQuery.textScalerOf(context);
    bool fits(double size) {
      final painter = TextPainter(
        text: TextSpan(text: longest, style: around.merge(type(size, weight: 640))),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width <= room;
    }

    for (final size in const [12.5, 11.5, 11.0]) {
      if (fits(size)) return (write: _whole, size: size);
    }
    return (write: shortAmount, size: shortSize);
  }
}

/// How the amounts of months are written.
typedef _Writing = ({String Function(Decimal) write, double size});

final _strong = type(12.5, weight: 640), _plain = type(12.5);

String _signed(Decimal amount) => _plus(amount) + Money(amount, 'SGD').wholeNumber;
String _plus(Decimal amount) => amount.withScale(0).sign > 0 ? '+' : '';

/// The columns, which every row has in the same places as the chart.
class _Line extends StatelessWidget {
  const _Line({
    required this.columns,
    required this.name,
    required this.cells,
    required this.before,
    required this.total,
  });
  final _Columns columns;
  final Widget name, before, total;
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: columns.name, child: name),
      for (final cell in cells)
        SizedBox(
          width: columns.step,
          child: Padding(
            padding: EdgeInsets.only(right: columns.side),
            child: cell,
          ),
        ),
      if (columns.isCompared)
        SizedBox(
          width: columns.before,
          child: Padding(
            padding: EdgeInsets.only(right: columns.side),
            child: before,
          ),
        ),
      SizedBox(
        width: columns.total,
        child: Padding(
          padding: EdgeInsets.only(right: columns.side),
          child: total,
        ),
      ),
    ],
  );
}

/// At the end of its column.
class _Number extends StatelessWidget {
  const _Number(this.text, {required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.right,
    softWrap: false,
    overflow: TextOverflow.visible,
    style: style,
  );
}

/// The line above a row.
class _Ruled extends StatelessWidget {
  const _Ruled({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.tones.line)),
    ),
    child: SizedBox(height: 28, child: child),
  );
}

/// A sum, which has nothing to open: the rows around it are what it is made of.
class _SumRow extends StatelessWidget {
  const _SumRow(
    this.name, {
    required this.amounts,
    required this.total,
    required this.before,
    required this.writing,
    required this.ends,
    required this.columns,
    required this.currency,
    required this.isChange,
    required this.isStrong,
  });
  final String name, currency;
  final List<Decimal> amounts;
  final Decimal total;
  final Decimal? before;
  final _Writing writing, ends;
  final _Columns columns;

  /// Whether the total says how much more there is.
  final bool isChange, isStrong;

  @override
  Widget build(BuildContext context) {
    final style = isStrong ? _strong : _plain;
    final muted = _plain.copyWith(color: context.tones.ink2, fontSize: ends.size);
    String last(Decimal amount) => '${isChange ? _plus(amount) : ''}${ends.write(amount)}';
    Widget number(String text, TextStyle style) => _Number(text, style: style);
    return Semantics(
      container: true,
      label: '$name, ${Money(total.withScale(0), currency).whole}',
      excludeSemantics: true,
      child: _Ruled(
        child: _Line(
          columns: columns,
          name: Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: isStrong ? Type.strong : Type.name,
            ),
          ),
          cells: [
            for (final amount in amounts)
              number(
                amount.withScale(0).isZero ? '–' : writing.write(amount),
                style.copyWith(fontSize: writing.size),
              ),
          ],
          before: number(before == null ? '' : last(before!), muted),
          total: number(last(total), _strong.copyWith(fontSize: ends.size)),
        ),
      ),
    );
  }
}

/// A category or a kind of account. Its amounts can be opened.
class _LineRow extends StatelessWidget {
  const _LineRow(
    this.row, {
    required this.report,
    required this.open,
    required this.isCompared,
    required this.writing,
    required this.ends,
    required this.columns,
    required this.focusOf,
    required this.onCell,
    required this.onRow,
  });
  final ReportRow row;
  final Report report;
  final ReportCell? open;
  final bool isCompared;
  final _Writing writing, ends;
  final _Columns columns;
  final FocusNode Function(int column) focusOf;
  final ValueChanged<Month> onCell;
  final VoidCallback onRow;

  @override
  Widget build(BuildContext context) {
    final ReportRow(:name, :amounts, :start) = row;
    final tones = context.tones;
    String last(Decimal amount) =>
        '${start == null ? '' : _plus(row.shown(amount))}${ends.write(row.shown(amount))}';
    final said = start == null
        ? Money(row.total, report.currency).wholeNumber
        : _signed(row.shown(row.total));
    TextStyle underlined(TextStyle style, PressState state) =>
        state.isHovered ? style.copyWith(decoration: TextDecoration.underline) : style;
    final before = row.totalBefore;
    final isAllOpen = open?.line == row.line && open?.month == null;
    return _Ruled(
      child: _Line(
        columns: columns,
        name: Pressable(
          onPressed: onRow,
          isSelected: isAllOpen,
          label: row.isProposed ? '$name, partly proposed' : name,
          focusNode: focusOf(0),
          builder: (context, state) => Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: underlined(
                row.isUnsorted ? Type.name.copyWith(color: tones.ink2) : Type.name,
                state,
              ),
            ),
          ),
        ),
        cells: [
          for (final (i, amount) in amounts.indexed)
            if (amount.isZero)
              Text(
                '–',
                textAlign: TextAlign.right,
                style: _plain.copyWith(color: tones.ink3),
              )
            else
              _cell(context, i, row.shown(amount), focusOf(i + 1)),
        ],
        before: Text(
          before == null ? '' : last(before),
          textAlign: TextAlign.right,
          softWrap: false,
          style: _plain.copyWith(color: tones.ink2, fontSize: ends.size),
        ),
        total: Pressable(
          onPressed: onRow,
          isSelected: isAllOpen,
          label: '$name, ${start == null ? 'total' : 'change'} $said',
          focusNode: focusOf(amounts.length + 1),
          builder: (context, state) => _marked(
            isAllOpen ? tones.lead : null,
            Text(
              last(row.total),
              softWrap: false,
              style: underlined(
                _strong.copyWith(fontSize: ends.size, color: isAllOpen ? tones.onLead : null),
                state,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A number on [color], a little wider than its column. Null is no color.
  Widget _marked(Color? color, Widget number) => Stack(
    clipBehavior: Clip.none,
    children: [
      if (color != null)
        Positioned(
          left: 0,
          right: columns.side > 5 ? -5 : -2,
          top: 2,
          bottom: 2,
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
          ),
        ),
      Container(alignment: Alignment.centerRight, child: number),
    ],
  );

  Widget _cell(BuildContext context, int at, Decimal amount, FocusNode node) {
    final tones = context.tones, month = report.months[at], usual = row.usual;
    final isHigh = row.high.contains(at);
    final isOpen = open?.line == row.line && open?.month == month;
    final about = [
      if (isHigh && usual != null) 'usually ${report.cash(usual)}',
      ?report.proposedIn(row, at),
    ].join(', ');
    final cell = Pressable(
      onPressed: () => onCell(month),
      isSelected: isOpen,
      label: [
        '${row.name} in ${month.full}',
        report.cash(amount),
        if (about.isNotEmpty) about,
      ].join(', '),
      focusNode: node,
      builder: (context, state) => _marked(
        isOpen
            ? tones.lead
            : isHigh
            ? tones.band
            : null,
        _Number(
          writing.write(amount),
          style: (isHigh || isOpen ? _strong : _plain).copyWith(
            fontSize: writing.size,
            color: isOpen ? tones.onLead : null,
            decoration: state.isHovered ? TextDecoration.underline : null,
          ),
        ),
      ),
    );
    return about.isEmpty
        ? cell
        : Tooltip(message: capital(about), excludeFromSemantics: true, child: cell);
  }
}

/// What is in the amount above. It comes into view by itself.
class _Opened extends StatelessWidget {
  const _Opened(this.cell, {required this.report, required this.place});
  final ReportCell cell;
  final Report report;
  final ReportsPlace place;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    return LedgerBuilder(
      query: ReportPartsQuery(cell, period: report.period, whose: report.whose, today: today),
      builder: (context, parts) => _IntoView(
        key: ValueKey(parts.cell),
        child: ReportPartsView(
          parts,
          report: report,
          entryId: place.entryId,
          onChosen: (id) => places.replace(place.changed(entryId: () => id)),
          onClose: () => places.replace(place.changed(cell: () => null, entryId: () => null)),
        ),
      ),
    );
  }
}

class _IntoView extends StatefulWidget {
  const _IntoView({required this.child, super.key});
  final Widget child;

  @override
  State<_IntoView> createState() => _IntoViewState();
}

class _IntoViewState extends State<_IntoView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          duration: motion(context, 160),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
