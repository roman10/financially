import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../phone/text_room.dart';
import '../screen.dart';
import 'report_bars.dart';

/// Where the months are, so that the table below can have the same columns.
typedef ChartColumns = ({double left, double width, double offset, double bar});

/// A bar for each month. The pointer or a finger says what is in one, and a click, return or a tap
/// chooses it.
class ReportChart extends StatefulWidget {
  const ReportChart(
    this.bars, {
    required this.columns,
    required this.chosen,
    required this.onChosen,
    this.hasMonths = false,
    super.key,
  });
  final ReportBars bars;
  final ChartColumns columns;

  /// The index of the chosen month. Null is all of them.
  final int? chosen;
  final ValueChanged<int?> onChosen;

  /// Whether the months are written under the bars, and not in a table below.
  final bool hasMonths;

  @override
  State<ReportChart> createState() => _ReportChartState();
}

class _ReportChartState extends State<ReportChart> {
  final _focus = FocusNode(debugLabel: 'Report by month');
  int? _at;

  int get _count => widget.bars.report.months.length;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (!_focus.hasFocus) _look(null);
  }

  @override
  void didUpdateWidget(ReportChart old) {
    super.didUpdateWidget(old);
    if (_at case final at? when at >= _count) _at = null;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _look(int? at) {
    if (at != _at) setState(() => _at = at);
  }

  int? _monthAt(double x) {
    final (:left, :width, offset: _, bar: _) = widget.columns;
    final at = ((x - left) / width).floor();
    return at >= 0 && at < _count ? at : null;
  }

  /// From no month at all, the last one is the nearest.
  void _move(int by) {
    final from = _at ?? widget.chosen;
    _look(from == null ? _count - 1 : (from + by).clamp(0, _count - 1));
  }

  void _choose(int? at) {
    if (at != null) widget.onChosen(at == widget.chosen ? null : at);
  }

  /// A finger that slides over the months chooses each, and never lets go of one.
  void _slide(double x) {
    final (:left, :width, offset: _, bar: _) = widget.columns;
    final at = ((x - left) / width).floor().clamp(0, _count - 1);
    if (at == widget.chosen) return;
    HapticFeedback.selectionClick();
    widget.onChosen(at);
  }

  String _said(int? at) => at == null
      ? 'All of it, ${widget.bars.report.spanned}'
      : [
          widget.bars.report.months[at].full,
          for (final (name, amount) in widget.bars.about(at)) '$name $amount',
        ].join(', ');

  @override
  Widget build(BuildContext context) {
    final now = _at ?? widget.chosen, tones = context.tones;
    // On a phone the choice is the thing itself. On a Mac, looking comes first.
    void step(int by) {
      if (!isPhone(context)) return _move(by);
      final to = (widget.chosen ?? _count) + by;
      widget.onChosen(to >= _count ? null : max(to, 0));
    }

    int? after(int by) {
      final to = (now ?? (isPhone(context) ? _count : _count - 1 - by)) + by;
      return to >= _count ? null : max(to, 0);
    }

    final hasNext = now == null ? false : now < _count - 1 || isPhone(context);
    final hasLast = now == null || now > 0;
    final chart = CustomPaint(
      painter: ReportBarPainter(
        widget.bars,
        columns: widget.columns,
        chosen: widget.chosen,
        at: _at,
        hasMonths: widget.hasMonths,
        tones: tones,
        text: DefaultTextStyle.of(context).style.merge(Type.small).copyWith(color: tones.ink3),
        scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
      ),
      size: Size.infinite,
    );
    return Semantics(
      container: true,
      slider: true,
      label: '${widget.bars.report.titleOf(widget.bars.kind)} by month',
      value: _said(now),
      increasedValue: hasNext ? _said(after(1)) : null,
      decreasedValue: hasLast ? _said(after(-1)) : null,
      onIncrease: hasNext ? () => step(1) : null,
      onDecrease: hasLast ? () => step(-1) : null,
      onTap: () => _choose(now ?? _count - 1),
      excludeSemantics: true,
      child: isPhone(context)
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _choose(_monthAt(details.localPosition.dx)),
              onHorizontalDragUpdate: (details) => _slide(details.localPosition.dx),
              child: chart,
            )
          : Actions(
              actions: {
                DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                  onInvoke: (intent) => switch (intent.direction) {
                    TraversalDirection.left => _move(-1),
                    TraversalDirection.right => _move(1),
                    final other => _focus.focusInDirection(other),
                  },
                ),
              },
              child: MouseRegion(
                onHover: (event) => _look(_monthAt(event.localPosition.dx)),
                onExit: (_) => _look(null),
                child: Listener(
                  // Where a click is, the pointer may never have hovered.
                  onPointerDown: (event) {
                    if (event.buttons == kPrimaryButton) _look(_monthAt(event.localPosition.dx));
                  },
                  child: Pressable(
                    onPressed: () => _choose(_at),
                    focusNode: _focus,
                    autofocus: true,
                    builder: (context, state) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(child: chart),
                        if (_at case final at?) _tip(at),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  /// Beside the month, on the side with more room. The chart ends with its last month.
  Widget _tip(int at) {
    final (:left, :width, offset: _, bar: _) = widget.columns;
    final isLeft = at >= _count / 2;
    return Positioned(
      top: 4,
      left: isLeft ? null : left + width * (at + 1) + 6,
      right: isLeft ? width * (_count - at) + 6 : null,
      child: IgnorePointer(child: _Tip(widget.bars, at)),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip(this.bars, this.at);
  final ReportBars bars;
  final int at;

  @override
  Widget build(BuildContext context) {
    final style = Type.small.copyWith(color: context.tones.onInk);
    final lines = bars.about(at);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.tones.ink,
        borderRadius: BorderRadius.circular(Sizes.buttonRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 3,
          children: [
            Text(
              bars.report.months[at].full,
              style: type(12, weight: 620, color: context.tones.onInk),
            ),
            Row(
              spacing: 16,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 1,
                  children: [for (final (name, _) in lines) Text(name, style: style)],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 1,
                  children: [
                    for (final (_, amount) in lines)
                      Text(amount, style: type(12, weight: 620, color: context.tones.onInk)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The color of a fill. The stripes of [Fill.over] and [Fill.other] are in this color too.
Color colorOf(Fill fill, Tones tones) => switch (fill) {
  Fill.kept || Fill.over => tones.lead,
  Fill.wentOut => tones.wentOut,
  Fill.cameIn => tones.cameIn,
  Fill.cpf || Fill.other => tones.ink3,
  Fill.prices => tones.prices,
  Fill.focus => tones.ink,
};

bool isStriped(Fill fill) => fill == Fill.over || fill == Fill.other;

/// Fills a shape, with stripes for what is on top of what came in, or for anything else.
void paintFill(Canvas canvas, RRect shape, Fill fill, Tones tones, double opacity) {
  final paint = Paint()..color = colorOf(fill, tones).withValues(alpha: opacity);
  if (!isStriped(fill)) {
    canvas.drawRRect(shape, paint);
    return;
  }
  canvas
    ..save()
    ..clipRRect(shape);
  final Rect(:left, :right, :top, :bottom, :height) = shape.outerRect;
  paint
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2;
  // From the same place whatever the height, so that they don't jump.
  for (var x = left - height - 6; x < right + height; x += 6) {
    canvas.drawLine(Offset(x, bottom), Offset(x + (bottom - top), top), paint);
  }
  canvas.restore();
  if (shape.width > 2 && shape.height > 2) {
    canvas.drawRRect(shape.deflate(0.5), paint..strokeWidth = 1);
  }
}

/// The year before is pale with an edge, so that it is behind this one and still plain to see.
void paintBefore(Canvas canvas, RRect shape, Tones tones) {
  canvas.drawRRect(shape, Paint()..color = tones.band);
  if (shape.height < 1) return;
  canvas.drawRRect(
    shape.deflate(0.5),
    Paint()
      ..style = PaintingStyle.stroke
      ..color = tones.ink3,
  );
}

/// The bars, for the screen and for a page to print.
class ReportBarPainter extends CustomPainter {
  const ReportBarPainter(
    this.bars, {
    required this.columns,
    required this.chosen,
    required this.at,
    required this.hasMonths,
    required this.tones,
    required this.text,
    required this.scaler,
  });
  final ReportBars bars;
  final ChartColumns columns;
  final int? chosen, at;
  final bool hasMonths;
  final Tones tones;
  final TextStyle text;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final (:left, :width, :offset, :bar) = columns;
    final ReportBars(:from, :to, :step, :before, :report) = bars;
    final months = report.months, high = scaler.scale(12) * 1.4;
    const top = 9.0;
    final bottom = size.height - (hasMonths ? high + 5 : 6);
    double heightOf(double value) => bottom - (value - from) / (to - from) * (bottom - top);
    // In a table, the chosen month is marked down to its last row, and not only here.
    for (final i in {if (hasMonths) ?chosen, ?at}) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          left + width * i + 1,
          0,
          left + width * (i + 1) - 1,
          bottom + (hasMonths ? 2 : 6),
          const Radius.circular(6),
        ),
        Paint()..color = tones.sunk,
      );
    }
    for (var value = (from / step - 0.001).ceil() * step; value <= to + step / 2; value += step) {
      final y = heightOf(value).roundToDouble() + 0.5, isZero = value.abs() < step / 2;
      canvas.drawLine(
        Offset(left, y),
        Offset(left + width * months.length, y),
        Paint()..color = isZero ? tones.line2 : tones.line,
      );
      _write(canvas, shortNumber(isZero ? 0 : value), Offset(left - 8, y), Alignment.centerRight);
    }
    final thin = max(4.0, bar * 0.24), row = bars.row;
    for (var i = 0; i < months.length; i++) {
      final x = left + width * (i + 1) - offset - bar / 2;
      final opacity = row != null && !bars.isAlone
          ? 0.2
          : chosen != null && chosen != i
          ? 0.35
          : 1.0;
      if (before.isNotEmpty) {
        final y = heightOf(before[i]), zero = heightOf(0);
        paintBefore(
          canvas,
          RRect.fromLTRBAndCorners(
            x - thin - 2,
            min(y, zero),
            x - 2,
            max(y, zero),
            topLeft: const Radius.circular(2),
            topRight: const Radius.circular(2),
          ),
          tones,
        );
        if (bars.wentOutBefore.isNotEmpty) {
          final kept = heightOf(bars.wentOutBefore[i]);
          canvas.drawLine(
            Offset(x - thin - 2, kept),
            Offset(x - 2, kept),
            Paint()..color = tones.ink3,
          );
        }
      }
      _stack(canvas, bars.bars[i], x, bar, heightOf, opacity);
      if (row != null && !bars.isAlone) _stack(canvas, bars.rowBars[i], x, bar, heightOf, 1);
      if (hasMonths) _month(canvas, i, months, x + bar / 2, size.height - high / 2);
    }
  }

  void _month(Canvas canvas, int i, List<Month> months, double x, double y) {
    // Every other one if there are many, but always the chosen one, without its neighbours.
    final isChosen = i == chosen, isMany = months.length > 6;
    final isBeside = chosen != null && (i - chosen!).abs() == 1;
    if (!isChosen && isMany && ((months.length - 1 - i).isOdd || isBeside)) return;
    _write(
      canvas,
      months[i].short,
      Offset(x, y),
      Alignment.center,
      style: isChosen ? text.merge(type(12, weight: 680, color: tones.ink)) : null,
    );
  }

  void _stack(
    Canvas canvas,
    Bar bar,
    double x,
    double width,
    double Function(double) heightOf,
    double opacity,
  ) {
    for (final isUp in [true, false]) {
      final parts = [
        for (final part in bar)
          if (part.$1 != 0 && part.$1 > 0 == isUp)
            if ((heightOf(part.$1) - heightOf(0)).abs() >= 0.5) part,
      ];
      var from = 0.0;
      for (final (i, (value, fill)) in parts.indexed) {
        final isLast = i == parts.length - 1;
        final a = heightOf(from), b = heightOf(from += value), tall = (a - b).abs();
        // A little of the paper between two parts.
        final gap = !isLast && tall > 3 ? 1.5 : 0.0;
        final round = Radius.circular(isLast ? min(4, min(tall, width / 2)) : 0);
        final shape = isUp
            ? RRect.fromLTRBAndCorners(x, b + gap, x + width, a, topLeft: round, topRight: round)
            : RRect.fromLTRBAndCorners(
                x,
                a,
                x + width,
                b - gap,
                bottomLeft: round,
                bottomRight: round,
              );
        paintFill(canvas, shape, fill, tones, opacity);
      }
    }
  }

  void _write(Canvas canvas, String words, Offset at, Alignment beside, {TextStyle? style}) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: style ?? text),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    painter.paint(
      canvas,
      at - Offset(painter.width * (beside.x + 1) / 2, painter.height * (beside.y + 1) / 2),
    );
    painter.dispose();
  }

  // The chart is only built again when something in it is different.
  @override
  bool shouldRepaint(ReportBarPainter old) => true;
}

/// What came in, less what went out, is what was kept, with the colors that the chart has for them.
/// On a phone the numbers are a little smaller if they wouldn't fit on one line otherwise.
class ReportSum extends StatelessWidget {
  const ReportSum(this.report, {required this.index, super.key});
  final Report report;

  /// Of the month. Null is all of them.
  final int? index;

  static TextStyle _numberOf(double size) => type(size, weight: 640, height: 1.25);
  static const _swatch = 9.0, _beforeName = 5.0;

  @override
  Widget build(BuildContext context) => isPhone(context)
      ? LayoutBuilder(
          builder: (context, space) => _fits(context, space.maxWidth, size: 17, gap: 10)
              ? _sum(context, size: 17, gap: 10)
              : _sum(context, size: 15, gap: 7),
        )
      : _sum(context, size: 14, gap: 9);

  /// Whether the sum is on one line, also that of every other month. Otherwise the chart below it would
  /// move when a month is chosen.
  bool _fits(BuildContext context, double width, {required double size, required double gap}) {
    final number = _numberOf(size);
    double widthOf(String text, TextStyle style) => sizeOfText(context, text, style).width;
    final signs = widthOf('−', number) + widthOf('=', number) + 4 * gap;
    final names = [
      widthOf(report.cameInName, Type.small),
      for (final name in [report.wentOutName, report.keptName])
        _swatch + _beforeName + widthOf(name, Type.small),
    ];
    return [report.all, ...report.changes].every((change) {
      final amounts = [change.cameIn, change.wentOut, report.keptOf(change)];
      var all = signs;
      for (final (i, amount) in amounts.indexed) {
        all += max(names[i], widthOf(Money(amount, report.currency).wholeNumber, number));
      }
      return all <= width;
    });
  }

  Widget _sum(BuildContext context, {required double size, required double gap}) {
    final change = index == null ? report.all : report.changes[index!];
    final kept = report.keptOf(change), tones = context.tones, isLarge = isPhone(context);
    final muted = Type.small.copyWith(color: tones.ink2);
    final number = _numberOf(size);
    Widget one(String sign, String name, Fill? fill, Decimal amount) {
      final head = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: _beforeName,
        children: [
          if (fill != null)
            CustomPaint(size: const Size.square(_swatch), painter: _Swatch(fill, tones)),
          Flexible(child: Text(name, style: muted)),
        ],
      );
      final text = Text(Money(amount, report.currency).wholeNumber, style: number);
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isLarge ? CrossAxisAlignment.end : CrossAxisAlignment.center,
        spacing: gap,
        children: [
          if (sign.isNotEmpty) Text(sign, style: number.copyWith(color: tones.ink3)),
          Flexible(
            child: isLarge
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [head, text])
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Flexible(child: head),
                      text,
                    ],
                  ),
          ),
        ],
      );
    }

    return Semantics(
      container: true,
      label:
          '${report.cameInName} ${report.cash(change.cameIn)}, ${report.wentOutName.toLowerCase()} ${report.cash(change.wentOut)}, '
          '${report.keptName.toLowerCase()} ${report.cash(kept)}',
      excludeSemantics: true,
      child: Wrap(
        spacing: gap,
        runSpacing: 6,
        children: [
          one('', report.cameInName, null, change.cameIn),
          one('−', report.wentOutName, Fill.wentOut, change.wentOut),
          one('=', report.keptName, Fill.kept, kept),
        ],
      ),
    );
  }
}

/// What each color stands for, but for those that a [ReportSum] says.
class ReportLegend extends StatelessWidget {
  const ReportLegend(this.bars, {super.key});
  final ReportBars bars;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, style = Type.small.copyWith(color: tones.ink2);
    Widget one(CustomPainter painter, String word) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        CustomPaint(size: const Size.square(11), painter: painter),
        Flexible(child: Text(word, style: style)),
      ],
    );
    return Wrap(
      spacing: 15,
      runSpacing: 3,
      children: [
        for (final (fill, word) in bars.rest) one(_Swatch(fill, tones), word),
        if (bars.before.isNotEmpty) one(_Swatch(null, tones), 'Year before'),
      ],
    );
  }
}

class _Swatch extends CustomPainter {
  const _Swatch(this.fill, this.tones);

  /// Null is the year before.
  final Fill? fill;
  final Tones tones;

  @override
  void paint(Canvas canvas, Size size) {
    const round = Radius.circular(3);
    if (fill case final fill?) {
      paintFill(canvas, RRect.fromRectAndRadius(Offset.zero & size, round), fill, tones, 1);
    } else {
      paintBefore(
        canvas,
        RRect.fromLTRBR(3, 0, size.width - 3, size.height, const Radius.circular(2)),
        tones,
      );
    }
  }

  @override
  bool shouldRepaint(_Swatch old) => old.fill != fill || old.tones != tones;
}
