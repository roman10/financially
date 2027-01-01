import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../screen.dart';

/// The net worth, or what one account was worth, month by month. Under the pointer, or with the arrow
/// keys, it says how much it was, and a click or return shows that month. With shift, the arrow keys
/// go a year on, and Home and End to the ends. A finger that goes along the line shows the month where it is lifted.
class WorthChart extends StatefulWidget {
  const WorthChart(
    this.line, {
    required this.shown,
    required this.onChosen,
    this.estimated = const {},
    required this.label,
    this.autofocus = true,
    super.key,
  });

  /// At least two, the oldest first.
  final List<MonthWorth> line;
  final Month shown;
  final ValueChanged<Month> onChosen;

  /// The months that nobody knows for sure.
  final Set<Month> estimated;

  /// What it is the worth of, for VoiceOver.
  final String label;
  final bool autofocus;

  @override
  State<WorthChart> createState() => _WorthChartState();
}

class _WorthChartState extends State<WorthChart> {
  /// Around the line, for what is written there.
  static EdgeInsets _edges(TextScaler scaler) =>
      EdgeInsets.fromLTRB(10 + scaler.scale(36), 10, scaler.scale(14), 5 + scaler.scale(17));
  final _focus = FocusNode(debugLabel: 'Worth by month');

  /// The month that is looked at.
  int? _at;

  /// Where a finger went down, which never hovered there before.
  int? _touched;

  int get _shown => widget.line.indexWhere((at) => at.month == widget.shown);
  int get _now => _at ?? _shown;
  bool _isEstimate(int at) => widget.estimated.contains(widget.line[at].month);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(WorthChart old) {
    super.didUpdateWidget(old);
    if (_at case final at? when at >= widget.line.length) _at = null;
    // Another month is there now.
    if (old.line.first.month != widget.line.first.month) _at = null;
    // It shows another month now, which nobody chose here.
    if (old.shown != widget.shown && _at != _shown) _at = null;
  }

  void _onFocus() {
    if (!_focus.hasFocus) _look(null);
  }

  void _look(int? at) {
    if (at != _at) setState(() => _at = at);
  }

  void _move(int by) => _look((_now + by).clamp(0, widget.line.length - 1));

  /// Goes along the line with a finger.
  void _follow(int at) {
    _touched = null;
    if (at == _at) return;
    HapticFeedback.selectionClick();
    _look(at);
  }

  void _choose() {
    if (_touched case final at?) _look(at);
    _touched = null;
    widget.onChosen(widget.line[_now].month);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final plot = _Plot([
        for (final (month: _, :worth) in widget.line) double.parse('${worth.amount}'),
      ], _edges(scaler).deflateRect(Offset.zero & constraints.biggest));
      String said(int at) {
        final (:month, :worth) = widget.line[at];
        return '${month.full}, ${_isEstimate(at) ? 'about ' : ''}${worth.text}';
      }

      final canGoOn = _now < widget.line.length - 1;
      return Semantics(
        container: true,
        slider: true,
        label: '${widget.label} over ${counted(widget.line.length, 'month')}',
        value: said(_now),
        increasedValue: canGoOn ? said(_now + 1) : null,
        decreasedValue: _now > 0 ? said(_now - 1) : null,
        onIncrease: canGoOn ? () => _move(1) : null,
        onDecrease: _now > 0 ? () => _move(-1) : null,
        onTap: _choose,
        excludeSemantics: true,
        child: Actions(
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
            onHover: (event) => _look(plot.nearest(event.localPosition.dx)),
            onExit: (_) => _look(null),
            child: _along(
              plot,
              Listener(
                onPointerDown: (event) => _touched = event.kind == PointerDeviceKind.touch
                    ? plot.nearest(event.localPosition.dx)
                    : null,
                child: Pressable(
                  onPressed: _choose,
                  focusNode: _focus,
                  autofocus: widget.autofocus,
                  builder: (context, state) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _LinePainter(
                            plot,
                            months: [for (final (:month, worth: _) in widget.line) month],
                            isEstimate: _isEstimate,
                            shown: _shown,
                            at: _at,
                            tones: context.tones,
                            text: DefaultTextStyle.of(context).style
                                .merge(Type.small)
                                .copyWith(color: context.tones.ink3),
                            scaler: scaler,
                          ),
                        ),
                      ),
                      if (_at case final at?)
                        _Tip(
                          said: widget.line[at],
                          isEstimate: _isEstimate(at),
                          at: plot.points[at],
                          width: constraints.maxWidth,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  /// Lets a finger go along the line, and a keyboard further than a month.
  Widget _along(_Plot plot, Widget child) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.home): () => _look(0),
      const SingleActivator(LogicalKeyboardKey.end): () => _look(widget.line.length - 1),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () => _move(-12),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () => _move(12),
    },
    child: GestureDetector(
      supportedDevices: const {PointerDeviceKind.touch},
      excludeFromSemantics: true,
      onHorizontalDragStart: (drag) => _follow(plot.nearest(drag.localPosition.dx)),
      onHorizontalDragUpdate: (drag) => _follow(plot.nearest(drag.localPosition.dx)),
      onHorizontalDragEnd: (_) => _choose(),
      child: child,
    ),
  );
}

/// What the month that is looked at was worth, beside its point.
class _Tip extends StatelessWidget {
  const _Tip({required this.said, required this.isEstimate, required this.at, required this.width});
  final MonthWorth said;
  final bool isEstimate;
  final Offset at;
  final double width;

  static const _half = 70.0;

  @override
  Widget build(BuildContext context) => Positioned(
    left: min(max(at.dx, _half), width - _half) - _half,
    width: _half * 2,
    // Above the point if there is room.
    top: at.dy > 60 ? at.dy - 58 : at.dy + 14,
    child: IgnorePointer(
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.tones.ink,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text.rich(
              TextSpan(
                text: '${isEstimate ? 'About ' : ''}${said.worth.whole}\n',
                style: Type.strong.copyWith(color: context.tones.onInk, height: 1.35),
                children: [TextSpan(text: said.month.full, style: Type.small)],
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Where everything is.
class _Plot {
  _Plot(this.values, this.area) {
    final least = values.reduce(min), most = values.reduce(max);
    // Three or four steps, a little more than the line itself needs.
    final wanted = max((most - least) * 1.15, max(most.abs(), least.abs()) * 0.02) / 3;
    step = _round(max(wanted, 1));
    from = (least / step).floor() * step;
    to = max((most / step).ceil() * step, from + step);
  }
  final List<double> values;
  final Rect area;

  /// The lowest and highest line, and how far the lines are apart.
  late final double from, to, step;

  late final points = [
    for (final (i, value) in values.indexed)
      Offset(area.left + area.width * i / (values.length - 1), heightOf(value)),
  ];

  double heightOf(double value) => area.bottom - (value - from) / (to - from) * area.height;

  int nearest(double x) =>
      ((x - area.left) / area.width * (values.length - 1)).round().clamp(0, values.length - 1);

  /// 1, 2, 2.5 or 5, with as many zeros as it takes.
  static double _round(double wanted) {
    final ten = pow(10, (log(wanted) / ln10).floor()).toDouble();
    return ten * [1, 2, 2.5, 5, 10].firstWhere((part) => part * ten >= wanted * 0.999);
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(
    this.plot, {
    required this.months,
    required this.isEstimate,
    required this.shown,
    required this.at,
    required this.tones,
    required this.text,
    required this.scaler,
  });
  final _Plot plot;
  final List<Month> months;
  final bool Function(int at) isEstimate;
  final int shown;
  final int? at;
  final Tones tones;
  final TextStyle text;

  /// How large the person wants texts to be.
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final _Plot(:area, :points, :from, :to, :step) = plot;
    final thin = Paint()
      ..color = tones.line
      ..strokeWidth = 1;
    for (var value = from; value <= to + step / 2; value += step) {
      final y = plot.heightOf(value).roundToDouble() + 0.5;
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), thin);
      _write(canvas, _short(value), Offset(area.left - 8, y), Alignment.centerRight);
    }
    for (final (i, words) in _labels(area.width / (points.length - 1))) {
      _write(
        canvas,
        words,
        Offset(points[i].dx, area.bottom + 5 + scaler.scale(9)),
        Alignment.center,
      );
    }
    if (at case final at?) {
      canvas.drawLine(
        Offset(points[at].dx, area.top),
        Offset(points[at].dx, area.bottom),
        Paint()..color = tones.ink3,
      );
    }
    // Dashed where it is only an estimate.
    final known = Path(), estimated = Path();
    for (var i = 1; i < points.length; i++) {
      final path = isEstimate(i - 1) || isEstimate(i) ? estimated : known;
      if (i == 1 || _changes(i)) {
        path.moveTo(points[i - 1].dx, points[i - 1].dy);
      }
      path.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(
      known..addPath(_dashed(estimated), Offset.zero),
      Paint()
        ..color = tones.lead
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    for (final i in {shown, ?at}) {
      canvas
        ..drawCircle(points[i], 6.5, Paint()..color = tones.paper)
        ..drawCircle(points[i], 4.5, Paint()..color = tones.lead);
    }
  }

  /// Whether the piece of the line that ends at [i] is another kind than the one before it.
  bool _changes(int i) =>
      (isEstimate(i - 1) || isEstimate(i)) != (isEstimate(i - 2) || isEstimate(i - 1));

  static Path _dashed(Path path) {
    final dashes = Path();
    for (final part in path.computeMetrics()) {
      for (var from = 0.0; from < part.length; from += 9) {
        dashes.addPath(part.extractPath(from, from + 4), Offset.zero);
      }
    }
    return dashes;
  }

  /// What is written below which months, if they are [apart] from each other.
  Iterable<(int, String)> _labels(double apart) sync* {
    if (months.length <= 12) {
      // Every other month if there are many, or fewer, so that they fit, and always the last one.
      final every = max(months.length > 6 ? 2 : 1, (scaler.scale(26) / apart).ceil());
      for (final (i, month) in months.indexed) {
        if ((months.length - 1 - i) % every != 0) continue;
        yield (i, month.short);
      }
      return;
    }
    // A January has its year. The others are as many as fit, and whole parts of a year.
    final room = scaler.scale(44);
    final every = const [
      1,
      2,
      3,
      6,
      12,
      24,
      60,
      120,
    ].firstWhere((every) => every * apart >= room, orElse: () => 240);
    for (final (i, month) in months.indexed) {
      if ((month - Month(2000, 1)) % every != 0) continue;
      yield (i, month - Month(month.year, 1) == 0 ? '${month.year}' : month.short);
    }
  }

  void _write(Canvas canvas, String words, Offset at, Alignment beside) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: text),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    painter.paint(
      canvas,
      at - Offset(painter.width * (beside.x + 1) / 2, painter.height * (beside.y + 1) / 2),
    );
    painter.dispose();
  }

  /// `600K`, `1.25M`
  static String _short(double value) {
    if (Money.isHidden) return Money.dots;
    final (divided, letter) = switch (value.abs()) {
      >= 1e6 => (value / 1e6, 'M'),
      >= 1e3 => (value / 1e3, 'K'),
      _ => (value, ''),
    };
    final digits = divided.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return '${digits.replaceFirst('-', '−')}$letter';
  }

  // The chart is only built again when something in it is different.
  @override
  bool shouldRepaint(_LinePainter old) => true;
}
