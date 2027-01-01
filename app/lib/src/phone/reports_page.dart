import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../reports/changed_report.dart';
import '../reports/report_bars.dart';
import '../reports/report_chart.dart';
import '../reports/report_head.dart';
import '../screen.dart';
import 'phone_dock.dart';
import 'phone_page.dart';
import 'report_answer.dart';
import 'report_lines.dart';
import 'sync_line.dart';
import 'whose_choice.dart';

/// The same reports as on the Mac. A finger on the chart chooses a month, and the months are where
/// the thumb is.
class ReportsPage extends StatelessWidget {
  const ReportsPage(this.place, {super.key});
  final ReportsPlace place;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    return PhonePage(
      title: 'Reports',
      whose: place.whose,
      onWhose: (whose) => places.replace(place.changed(whose: whose)),
      hasFade: false,
      child: LedgerBuilder(
        query: ReportQuery(span: place.span, back: place.back, whose: place.whose, today: today),
        builder: (context, report) => Stack(
          fit: StackFit.expand,
          children: [
            PullToSync(
              child: ListView(
                key: const PageStorageKey('reports'),
                physics: pullable,
                padding: EdgeInsets.fromLTRB(
                  phoneEdge,
                  8,
                  phoneEdge,
                  pageEnd(context) + _SpanBar.heightIn(context),
                ),
                children: report == null
                    ? const [Text('Nothing to report yet.')]
                    : _parts(context, places, report),
              ),
            ),
            DockFade(bar: report == null ? 0 : _SpanBar.heightIn(context) + DockShape.gap),
            if (report != null) _SpanBar(report, place: place),
          ],
        ),
      ),
    );
  }

  List<Widget> _parts(BuildContext context, Places places, Report report) {
    final ReportsPlace(:kind, :month) = place;
    final isPushed = ModalRoute.of(context)?.canPop ?? false;
    final isCompared = place.isCompared && report.canCompare;
    final at = month == null ? -1 : report.months.indexOf(month), index = at < 0 ? null : at;
    final bars = ReportBars(report, kind, isCompared: isCompared, steps: 3);
    void open(ReportLine line, Month? month) =>
        places.open(place.changed(cell: () => (line: line, month: month)));
    Said say(int? index) => report.say(kind, index: index, isCompared: isCompared, isShort: true);
    // What changed the net worth in a month can take several lines, so it is below the chart. Above it,
    // there would have to be room for that while no month is chosen too.
    final hasWhy = kind == ReportKind.assets || report.isOfCash(kind);
    Said answer(int? index) =>
        hasWhy && index != null ? (title: say(index).title, text: '') : say(index);
    final why = hasWhy && index != null ? say(index).text : '';
    return [
      const WhoseNames(),
      // The names say it on a page that another one led to. What a report says has no name in it, as the
      // number comes first there.
      if (report.whose case OnePerson(:final name) when !isPushed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Semantics(
            header: true,
            child: Text('$name’s part', style: Type.name.copyWith(color: context.tones.ink2)),
          ),
        ),
      ReportTabs(
        report,
        kind: kind,
        index: index,
        onChanged: (kind) => places.replace(place.about(kind)),
      ),
      const Rule(),
      const SizedBox(height: 16),
      PhoneAnswer(
        answer(index),
        months: report.months,
        others: [
          for (final index in [null, for (var i = 0; i < report.months.length; i++) i])
            answer(index),
        ],
      ),
      if (report.isOfKept(kind))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: ReportSum(report, index: index),
        ),
      const SizedBox(height: 12),
      if (report.captionOf(kind) case final caption?)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(caption, style: Type.small.copyWith(color: context.tones.ink2)),
        ),
      PhoneChart(
        bars,
        chosen: index,
        onChosen: (at) =>
            places.replace(place.changed(month: () => at == null ? null : report.months[at])),
      ),
      if (bars.rest.isNotEmpty || isCompared)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: ExcludeSemantics(child: ReportLegend(bars)),
        ),
      if (why.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Semantics(
            liveRegion: true,
            child: Text(why, style: TextStyle(color: context.tones.ink2)),
          ),
        ),
      ReportTrust(report, kind: kind, index: index),
      const SizedBox(height: 4),
      if (index != null)
        Align(
          alignment: Alignment.centerLeft,
          child: FindingButton(
            'All months',
            isBack: true,
            onPressed: () => places.replace(place.changed(month: () => null)),
          ),
        )
      else
        for (final Finding(:text, :month, :line) in [
          // Only what no line says.
          for (final one in report.findings(kind))
            if (!ReportLines.says(one, report)) one,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FindingButton(
              text,
              onPressed: () => line == null ? places.replace(place.at(month!)) : open(line, month),
            ),
          ),
      ReportLines(report, kind: kind, index: index, onOpened: open),
    ];
  }
}

/// A chart as wide as the phone, with the names of the months below it.
class PhoneChart extends StatelessWidget {
  const PhoneChart(this.bars, {required this.chosen, required this.onChosen, super.key});
  final ReportBars bars;
  final int? chosen;
  final ValueChanged<int?> onChosen;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 178,
    child: LayoutBuilder(
      builder: (context, space) {
        const left = 40.0;
        final width = (space.maxWidth - left) / bars.report.months.length;
        return ReportChart(
          bars,
          columns: (left: left, width: width, offset: width / 2, bar: min(width * 0.64, 30)),
          chosen: chosen,
          onChosen: onChosen,
          hasMonths: true,
        );
      },
    ),
  );
}

/// Which months it is about, above the dock, and in it once that is folded. The name of them opens how
/// many there are.
class _SpanBar extends StatefulWidget {
  const _SpanBar(this.report, {required this.place});
  final Report report;
  final ReportsPlace place;

  static bool _hasLargeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 16;

  /// While it is closed, about.
  static double heightIn(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(13 * 1.4);
    return max(50, line * (_hasLargeText(context) ? 2 : 1) + 26);
  }

  @override
  State<_SpanBar> createState() => _SpanBarState();
}

class _SpanBarState extends State<_SpanBar> {
  bool _isOpen = false;
  Animation<double>? _folded;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final folded = DockScope.of(context).folded;
    if (folded == _folded) return;
    _folded?.removeStatusListener(_onFold);
    _folded = folded..addStatusListener(_onFold);
  }

  @override
  void dispose() {
    _folded?.removeStatusListener(_onFold);
    super.dispose();
  }

  /// There is no room for the choices in the dock.
  void _onFold(AnimationStatus status) {
    if (_isOpen && status == AnimationStatus.forward) setState(() => _isOpen = false);
  }

  void _toggle() {
    setState(() => _isOpen = !_isOpen);
    if (_isOpen) DockScope.of(context).unfold();
  }

  @override
  Widget build(BuildContext context) {
    final shape = DockShape.of(context), size = MediaQuery.sizeOf(context);
    // Otherwise it stays above the dock.
    final fits = size.width >= 360 && !_SpanBar._hasLargeText(context);
    return AnimatedBuilder(
      animation: _folded!,
      builder: (context, child) => Padding(
        padding: shape.aroundBar(fits ? _folded!.value : 0, size),
        child: Align(alignment: Alignment.bottomCenter, child: child),
      ),
      child: DecoratedBox(
        decoration: dockSurface(context, radius: 25),
        child: AnimatedSize(
          duration: motion(context, 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [if (_isOpen) _choices(context), _steps(context)],
          ),
        ),
      ),
    );
  }

  Widget _choices(BuildContext context) {
    final _SpanBar(:report, :place) = widget;
    final places = App.of(context).places;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (report.months.contains(place.month))
            Choice(
              'All months',
              isSelected: false,
              onPressed: () => places.replace(place.changed(month: () => null)),
            ),
          for (final span in ReportSpan.values)
            Choice(
              span.title,
              isSelected: span == place.span,
              onPressed: () => places.replace(place.over(span, 0)),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: YearBefore(
              isOn: place.isCompared,
              onChanged: report.canCompare
                  ? (isOn) => places.replace(place.changed(isCompared: isOn))
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _steps(BuildContext context) {
    final _SpanBar(:report, :place) = widget;
    final isLarge = _SpanBar._hasLargeText(context);
    final shown = SpanSteps.nameOf(report, place);
    final name = Text(
      shown,
      maxLines: isLarge ? 2 : 1,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: Type.name,
    );
    return SpanSteps(
      report,
      place: place,
      child: Pressable(
        onPressed: _toggle,
        label: '$shown, ${_isOpen ? 'hide other periods' : 'other periods'}',
        builder: (context, _) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 5,
            children: [
              // A little smaller in the dock.
              Flexible(
                child: isLarge ? name : FittedBox(fit: BoxFit.scaleDown, child: name),
              ),
              AnimatedRotation(
                turns: _isOpen ? 0 : 0.5,
                duration: motion(context, 240),
                child: GlyphIcon(Glyph.down, size: 14, color: context.tones.ink3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
