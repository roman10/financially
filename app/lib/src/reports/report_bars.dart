import 'dart:math';

import '../screen.dart';

/// How a part of a bar is painted.
enum Fill { kept, wentOut, over, cameIn, cpf, prices, other, focus }

/// The parts of one month, from the line at zero outwards.
typedef Bar = List<(double value, Fill fill)>;

double _number(Decimal amount) => double.parse('$amount');

/// What the chart of a report shows.
class ReportBars {
  ReportBars(
    this.report,
    this.kind, {
    this.isCompared = false,
    this.row,
    this.isAlone = false,
    required int steps,
  }) {
    var most = 0.0, least = 0.0;
    for (final bar in [...bars, if (row != null && !isAlone) ...rowBars]) {
      most = max(most, _end(bar, isUp: true));
      least = min(least, _end(bar, isUp: false));
    }
    for (final value in before) {
      most = max(most, value);
      least = min(least, value);
    }
    step = _round(max((most - least) / steps, 1));
    to = max((most / step).ceil(), 1) * step;
    // A small part below zero needs no line of its own.
    from = -least < step / 2 ? least : (least / step).floor() * step;
  }
  final Report report;
  final ReportKind kind;
  final bool isCompared;

  /// The only line to show in color, over the others or by itself.
  final ReportRow? row;
  final bool isAlone;

  /// The lowest and highest value, and how far the lines are apart.
  late final double from, to, step;

  late final List<Bar> bars = isAlone ? rowBars : _barsOf(report.changes);

  /// Where each bar ended a year before. Empty if that isn't asked for.
  late final List<double> before = switch (report.changesBefore) {
    _ when isAlone => [
      if (isCompared)
        for (final amount in row!.before ?? const <Decimal>[]) _number(row!.shown(amount)),
    ],
    _ when isCompared && report.isOfCash(kind) => [
      for (final change in report.cashChangesBefore ?? const <CashChange>[]) _number(change.change),
    ],
    final changes? when isCompared && kind == ReportKind.assets => [
      for (final change in changes) _number(change.to - changes.first.from),
    ],
    final changes? when isCompared => [
      for (final change in changes)
        report.isOfKept(kind)
            ? max(_number(change.cameIn), _number(change.wentOut))
            : _number(change.cameIn),
    ],
    _ => const [],
  };

  /// Up to where the money that went out a year before is in [before], so that the rest is what was
  /// kept. Empty if the bars aren't about that.
  late final List<double> wentOutBefore = [
    if (isCompared && !isAlone && report.isOfKept(kind))
      for (final change in report.changesBefore ?? const <WorthChange>[])
        min(_number(change.cameIn), _number(change.wentOut)),
  ];

  late final List<Bar> rowBars = [
    for (final amount in row!.amounts)
      [
        (
          // The whole of what is there, or how much more there is since the start.
          isAlone ? _number(row!.shown(amount)) : _number(amount - (row!.start ?? Decimal.zero)),
          switch (row!.line.kind) {
            ReportLineKind.cameIn => Fill.cameIn,
            ReportLineKind.cpf => Fill.cpf,
            _ => Fill.focus,
          },
        ),
      ],
  ];

  List<Bar> _barsOf(List<WorthChange> changes) {
    switch (kind) {
      case _ when report.isOfCash(kind):
        return [
          for (final change in report.cashChanges!)
            [
              (_number(change.byBusiness), Fill.kept),
              (_number(change.byOwner), Fill.prices),
              (_number(change.byOthers), Fill.other),
            ],
        ];
      case _ when report.isOfKept(kind):
        return [
          for (final change in changes)
            if ((_number(change.cameIn), _number(change.wentOut)) case (
              final cameIn,
              final wentOut,
            ))
              wentOut <= cameIn
                  ? [(wentOut, Fill.wentOut), (cameIn - max(wentOut, 0), Fill.kept)]
                  : [(cameIn, Fill.wentOut), (wentOut - max(cameIn, 0), Fill.over)],
        ];
      case ReportKind.income || ReportKind.cash:
        return [
          for (final change in changes)
            [(_number(change.cameIn), Fill.cameIn), (_number(change.cpfIn), Fill.cpf)],
        ];
      case ReportKind.assets:
        // From nothing at the start, up to how much more there is.
        final bars = <Bar>[];
        var kept = 0.0, cpf = 0.0, prices = 0.0, other = 0.0;
        for (final change in changes) {
          kept += _number(change.kept);
          cpf += _number(change.cpf);
          prices += _number(change.prices);
          other += _number(report.otherIn(change));
          bars.add([
            (kept, Fill.kept),
            (cpf, Fill.cpf),
            (prices, Fill.prices),
            (other, Fill.other),
          ]);
        }
        return bars;
    }
  }

  static double _end(Bar bar, {required bool isUp}) =>
      bar.fold(0, (sum, part) => part.$1 > 0 == isUp ? sum + part.$1 : sum);

  /// 1, 2, 2.5 or 5, with as many zeros as it takes.
  static double _round(double wanted) {
    final ten = pow(10, (log(wanted) / ln10).floor()).toDouble();
    return ten * [1, 2, 2.5, 5, 10].firstWhere((part) => part * ten >= wanted * 0.999);
  }

  /// The words for the colors that can be seen, but for those that a [ReportSum] has already.
  List<(Fill, String)> get rest => [
    for (final one in legend)
      if (!report.isOfKept(kind) || one.$1 == Fill.over) one,
  ];

  /// The words for the colors that can be seen.
  List<(Fill, String)> get legend {
    if (isAlone) return const [];
    bool has(Fill fill) =>
        bars.any((bar) => bar.any((part) => part.$2 == fill && part.$1.abs() >= to / 100));
    return [
      for (final (fill, word) in switch (kind) {
        _ when report.isOfCash(kind) => const [
          (Fill.kept, 'The business'),
          (Fill.prices, 'The owner'),
          (Fill.other, 'Everything else'),
        ],
        _ when report.isOfKept(kind) => [
          (Fill.kept, report.keptName),
          (Fill.wentOut, report.wentOutName),
          (Fill.over, report.isCompany ? 'Loss' : 'More than came in'),
        ],
        ReportKind.income || ReportKind.cash => const [(Fill.cameIn, 'Came in'), (Fill.cpf, 'CPF')],
        ReportKind.assets => [
          (Fill.kept, report.keptName),
          (Fill.cpf, 'CPF'),
          (Fill.prices, report.pricesName),
          (Fill.other, 'Other'),
        ],
      })
        if (has(fill)) (fill, word),
    ];
  }

  /// What is said about one month beside the chart.
  List<(String, String)> about(int index) {
    final change = report.changes[index];
    final old = isCompared ? report.changesBefore![index] : null;
    String cash(Decimal amount) => report.cash(amount);
    if (row case final row?) {
      final before = isCompared ? row.before : null;
      return [
        (row.name, cash(row.shown(row.amounts[index]))),
        if (before != null) ('A year before', cash(row.shown(before[index]))),
      ];
    }
    switch (kind) {
      case _ when report.isOfCash(kind):
        final now = report.cashIn(index);
        final names = {for (final (fill, _) in legend) fill};
        return [
          for (final (fill, name, amount) in [
            (Fill.kept, 'The business', now.byBusiness),
            (Fill.prices, 'The owner', now.byOwner),
            (Fill.other, 'Everything else', now.byOthers),
          ])
            if (names.contains(fill)) (name, cash(amount)),
          ('Change in cash', cash(now.change)),
          ('Cash at the end', cash(now.to)),
          if (isCompared) ('Change a year before', cash(report.cashBefore(index).change)),
        ];
      case _ when report.isOfKept(kind):
        return [
          (report.cameInName, cash(change.cameIn)),
          (report.wentOutName, cash(change.wentOut)),
          (report.keptName, cash(report.keptOf(change))),
          if (old != null) ('${report.keptName} a year before', cash(report.keptOf(old))),
        ];
      case ReportKind.income || ReportKind.cash:
        return [
          ('Came in', cash(change.cameIn)),
          if (report.cpf != null) ('CPF', cash(change.cpfIn)),
          if (old != null) ('Came in a year before', cash(old.cameIn)),
        ];
      case ReportKind.assets:
        final soFar = WorthChange.over(report.changes.sublist(0, index + 1));
        final names = {for (final (fill, _) in legend) fill};
        return [
          for (final (fill, name, amount) in [
            (Fill.kept, '${report.keptName} so far', report.keptOf(soFar)),
            (Fill.cpf, 'CPF so far', soFar.cpf),
            (Fill.prices, '${report.pricesName} so far', soFar.prices),
            (Fill.other, 'Other so far', report.otherIn(soFar)),
          ])
            if (names.contains(fill)) (name, cash(amount)),
          (report.worthName, cash(change.to)),
          if (old != null) ('${report.worthName} a year before', cash(old.to)),
        ];
    }
  }
}

/// `600K`, `1.25M`, `950`
String shortNumber(double value, {int digits = 2}) {
  if (Money.isHidden) return Money.dots;
  final (divided, letter) = switch (value.abs()) {
    >= 999500 => (value / 1e6, 'M'),
    >= 1e3 => (value / 1e3, 'K'),
    _ => (value, ''),
  };
  final text = divided
      .toStringAsFixed(letter.isEmpty ? 0 : digits)
      .replaceFirst(RegExp(r'(?<=\.\d*)0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '${text == '-0' ? '0' : text.replaceFirst('-', '−')}$letter';
}

/// The same for an amount.
String shortAmount(Decimal amount) {
  final value = _number(amount);
  return shortNumber(
    value,
    digits: switch (value.abs()) {
      >= 999500 => 2,
      >= 99950 => 0,
      _ => 1,
    },
  );
}
