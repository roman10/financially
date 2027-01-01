import 'package:material_ui/material_ui.dart';

import '../reports/changed_report.dart';
import '../reports/report_bars.dart';
import '../reports/report_parts_list.dart';
import '../reports/report_head.dart';
import '../screen.dart';
import 'phone_page.dart';
import 'reports_page.dart';

/// One line of a report: how much it was in each month, and what one of them is made of. Each part
/// leads on to the line of the bank.
class ReportLinePage extends StatelessWidget {
  const ReportLinePage(this.place, {super.key});

  /// With a cell.
  final ReportsPlace place;

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return LedgerBuilder(
      query: ReportQuery(span: place.span, back: place.back, whose: place.whose, today: today),
      waiting: const PhonePage(title: '', child: SizedBox.shrink()),
      builder: (context, report) {
        final cell = place.cell!, row = report?.row(cell.line);
        final at = cell.month == null ? null : report?.months.indexOf(cell.month!) ?? -1;
        return PhonePage(
          title: row?.name ?? 'Reports',
          child: report == null || row == null || (at != null && at < 0)
              ? const EmptyState(title: 'There is nothing here any more')
              : _Line(report, row, at, place: place),
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.report, this.row, this.at, {required this.place});
  final Report report;
  final ReportRow row;

  /// The index of the month. Null is all of them.
  final int? at;
  final ReportsPlace place;

  /// Of the transactions of all months, the largest first. The rest is in the list that the page
  /// leads to, if there is one.
  static const _most = 40;

  @override
  Widget build(BuildContext context) {
    final App(:places, :today) = App.of(context);
    final isCompared = place.isCompared && report.canCompare;
    final month = at == null ? null : report.months[at!];
    final isHeld = row.line.kind == ReportLineKind.holds;
    final usual = row.usual, average = row.average;
    final before = !isCompared
        ? null
        : at == null
        ? row.totalBefore
        : row.before?[at!];
    final about = [
      month == null
          ? report.spanned
          : isHeld
          ? 'On ${month.last.full}'
          : 'In ${month.full}',
      if (month == null && average != null) 'about ${report.cash(average)} a month',
      if (month != null && usual != null) 'usually ${report.cash(usual)}',
      ?report.proposedIn(row, at),
      if (before != null) 'a year before ${report.cash(row.shown(before))}',
    ].join(', ');
    void look(Month? month) =>
        places.replace(place.changed(cell: () => (line: row.line, month: month)));
    final list = transactionsOf(row.line, report);
    return ListView(
      key: PageStorageKey('report ${row.line}'),
      padding: EdgeInsets.fromLTRB(phoneEdge, 8, phoneEdge, pageEnd(context)),
      children: [
        ReportAnswer((
          title: report.cash(row.shown(at == null ? row.total : row.amounts[at!])),
          text: '$about.',
        )),
        const SizedBox(height: 12),
        PhoneChart(
          ReportBars(report, place.kind, isCompared: isCompared, row: row, isAlone: true, steps: 3),
          chosen: at,
          // What accounts hold is always that of one month.
          onChosen: (to) {
            if (to != null || !isHeld) look(to == null ? null : report.months[to]);
          },
        ),
        const SizedBox(height: 14),
        if (month != null && !isHeld)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FindingButton('All months', isBack: true, onPressed: () => look(null)),
            ),
          ),
        LedgerBuilder(
          query: ReportPartsQuery(
            place.cell!,
            period: report.period,
            whose: report.whose,
            today: today,
          ),
          builder: (context, parts) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (parts.parts.isEmpty)
                Text('Nothing in ${month == null ? 'these months' : 'this month'}.'),
              for (final part
                  in month == null && list != null ? parts.parts.take(_most) : parts.parts) ...[
                const Rule(),
                ReportPartRow(
                  part,
                  isOwed: row.isOwed,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  onPressed: () => places.open(part.opens),
                ),
              ],
              if (list != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextLink(
                      month != null
                          ? 'All of ${report.spanned}'
                          : parts.parts.length > _most
                          ? 'Show all ${parts.parts.length} in Transactions'
                          : 'Show in Transactions',
                      label: '${row.name}, all transactions of ${report.spanned}',
                      sign: Glyph.forward,
                      onPressed: () => places.open(list),
                      isAlone: true,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
