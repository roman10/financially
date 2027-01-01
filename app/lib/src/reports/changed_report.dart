import '../screen.dart';

/// The same report with something about it changed.
extension ChangedReport on ReportsPlace {
  /// What can be null is given by a function, so that null can be said too.
  ReportsPlace changed({
    ReportKind? kind,
    ReportSpan? span,
    int? back,
    Whose? whose,
    bool? isCompared,
    Month? Function()? month,
    ReportCell? Function()? cell,
    String? Function()? entryId,
  }) => ReportsPlace(
    kind: kind ?? this.kind,
    span: span ?? this.span,
    back: back ?? this.back,
    whose: whose ?? this.whose,
    isCompared: isCompared ?? this.isCompared,
    month: month == null ? this.month : month(),
    cell: cell == null ? this.cell : cell(),
    entryId: entryId == null ? this.entryId : entryId(),
  );

  /// Another report about the same months, with nothing open in it.
  ReportsPlace about(ReportKind kind) => changed(kind: kind, cell: () => null, entryId: () => null);

  /// Other months. What was chosen may not be in them.
  ReportsPlace over(ReportSpan span, int back) =>
      changed(span: span, back: back, month: () => null, cell: () => null, entryId: () => null);

  /// The month before or after the one at [index] of [report], also if that is in other months than
  /// these. Null if there is none.
  ReportsPlace? beside(int index, Report report, {required bool isLater}) {
    final to = index + (isLater ? 1 : -1), months = report.months;
    final isHere = to >= 0 && to < months.length;
    if (!isHere && !(isLater ? report.canGoLater : report.canGoEarlier)) return null;
    return changed(
      back: isHere ? null : report.back + (isLater ? -1 : 1),
      month: () => months[index] + (isLater ? 1 : -1),
      cell: () => null,
      entryId: () => null,
    );
  }

  /// Chooses a month, or nothing if it is chosen already.
  ReportsPlace at(Month month) => changed(month: () => month == this.month ? null : month);

  /// Opens an amount, or closes it if it is open already.
  ReportsPlace into(ReportCell cell) =>
      changed(cell: () => cell == this.cell ? null : cell, entryId: () => null);
}

/// Everything that came from or went to a line of a report. Null if there is no list of that.
TransactionsPlace? transactionsOf(ReportLine line, Report report) => switch (line.kind) {
  ReportLineKind.cameIn || ReportLineKind.wentOut => TransactionsPlace(
    filter: TransactionFilter(
      category: line.key,
      period: report.period,
      whose: report.whose,
      isAsInReport: report.hasProposed,
    ),
  ),
  ReportLineKind.cpf || ReportLineKind.holds => null,
};
