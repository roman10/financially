import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../accounts/whose_switch.dart';
import '../screen.dart';
import 'changed_report.dart';
import 'report_bars.dart';
import 'report_chart.dart';
import 'report_export.dart';
import 'report_head.dart';
import 'report_table.dart';

/// What came in, what went out and what there is, over several months.
class ReportsScreen extends StatelessWidget {
  const ReportsScreen(this.place, {super.key});
  final ReportsPlace place;

  /// With less than this for the bar at the top, the year before is below it.
  static const _wide = 880.0 + TopBar.eyeRoom;

  /// What is in that bar beside the names of people.
  static const _others = 640.0 + TopBar.eyeRoom, _yearBefore = 124.0;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    return LedgerBuilder(
      query: ReportQuery(span: place.span, back: place.back, whose: place.whose, today: today),
      waiting: const TopBar('Reports'),
      builder: (context, report) => LayoutBuilder(
        builder: (context, space) {
          // The window's buttons can take some of the bar.
          final width = space.maxWidth - (TopBar.startOf(context) - Sizes.edge);
          final isWide = width >= _wide;
          return Column(
            children: [
              _bar(places, report, width, isWide: isWide),
              Expanded(
                child: report == null
                    ? const EmptyState(
                        title: 'Nothing to report yet',
                        text: 'Import a statement, or add an entry.',
                      )
                    : CallbackShortcuts(
                        bindings: {
                          if (place.cell != null || place.month != null)
                            const SingleActivator(LogicalKeyboardKey.escape): () => places.replace(
                              place.cell != null
                                  ? place.changed(cell: () => null, entryId: () => null)
                                  : place.changed(month: () => null),
                            ),
                        },
                        child: _Report(
                          report,
                          place: place,
                          yearBefore: isWide ? null : _before(places, report),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _before(Places places, Report report) => YearBefore(
    isOn: place.isCompared,
    onChanged: report.canCompare ? (isOn) => places.replace(place.changed(isCompared: isOn)) : null,
  );

  Widget _bar(Places places, Report? report, double width, {required bool isWide}) => TopBar(
    'Reports',
    children: [
      if (report != null) ...[
        WhoseSwitch(
          place.whose,
          most: max(0, width - _others - (isWide ? _yearBefore : 0)),
          onChanged: (whose) =>
              places.replace(place.changed(whose: whose, cell: () => null, entryId: () => null)),
        ),
        if (isWide) _before(places, report),
        Segmented(
          options: {for (final span in ReportSpan.values) span: span.title},
          selected: place.span,
          onChanged: (span) => places.replace(place.over(span, 0)),
        ),
        SizedBox(
          width: 206,
          child: SpanSteps(
            report,
            place: place,
            child: Text(
              SpanSteps.nameOf(report, place),
              maxLines: 1,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: Type.name,
            ),
          ),
        ),
      ],
    ],
  );
}

class _Report extends StatelessWidget {
  const _Report(this.report, {required this.place, required this.yearBefore});
  final Report report;
  final ReportsPlace place;

  /// Null if it is somewhere else.
  final Widget? yearBefore;

  @override
  Widget build(BuildContext context) {
    final places = App.of(context).places, kind = place.kind;
    final isCompared = place.isCompared && report.canCompare;
    final at = place.month == null ? -1 : report.months.indexOf(place.month!);
    final index = at < 0 ? null : at;
    final bars = ReportBars(report, kind, isCompared: isCompared, steps: 4);
    return PageScroll(
      key: const PageStorageKey('reports'),
      padding: const EdgeInsets.fromLTRB(28, 14, 28, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 14,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: ReportTabs(
                    report,
                    kind: kind,
                    index: index,
                    onChanged: (kind) => places.replace(place.about(kind)),
                  ),
                ),
              ),
              ?yearBefore,
              ReportExport(report, kind: kind, isCompared: isCompared),
            ],
          ),
          const Rule(),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 24,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ReportAnswer(report.say(kind, index: index, isCompared: isCompared)),
                    if (report.isOfKept(kind))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: ReportSum(report, index: index),
                      ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 370),
                child: ExcludeSemantics(child: ReportLegend(bars)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: ConstrainedBox(
              // So that the chart stays where it is when a month is chosen.
              constraints: const BoxConstraints(minHeight: 28),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: index != null
                    ? [
                        FindingButton(
                          'All months',
                          isBack: true,
                          onPressed: () => places.replace(
                            place.changed(month: () => null, cell: () => null, entryId: () => null),
                          ),
                        ),
                      ]
                    : [
                        for (final Finding(:text, :month, :line) in report.findings(kind))
                          FindingButton(
                            text,
                            onPressed: () => places.replace(
                              place.changed(
                                month: () => month,
                                cell: () => line == null ? null : (line: line, month: month),
                                entryId: () => null,
                              ),
                            ),
                          ),
                      ],
              ),
            ),
          ),
          // As high as its line also if there is nothing to know about a month.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 23),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: ReportTrust(report, kind: kind, index: index),
            ),
          ),
          const SizedBox(height: 8),
          ReportTable(report, place: place),
        ],
      ),
    );
  }
}
