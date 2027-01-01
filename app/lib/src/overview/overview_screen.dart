import 'package:material_ui/material_ui.dart';

import '../accounts/whose_switch.dart';
import '../screen.dart';
import 'group_totals.dart';
import 'month_steps.dart';
import 'needs_list.dart';
import 'net_worth.dart';
import 'spending_list.dart';
import 'uncounted.dart';

/// What the person has, how far that is proven, what needs them and what a month cost.
class OverviewScreen extends StatelessWidget {
  const OverviewScreen(this.place, {super.key});
  final OverviewPlace place;

  /// With less than this for everything, the accounts need all of it for themselves.
  static const _wide = 960.0;
  static const _between = 18.0;

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    final query = OverviewQuery(
      month: place.month,
      period: place.period,
      whose: place.whose,
      today: today,
    );
    return Column(
      children: [
        TopBar(
          'Overview',
          beside: LedgerBuilder(
            query: query,
            builder: (context, overview) => overview == null
                ? const SizedBox.shrink()
                : MonthSteps(overview, today: today, isTable: place.isTable),
          ),
          children: [
            WhoseSwitch(
              place.whose,
              most: 420,
              hasSetup: true,
              onChanged: (whose) => App.of(context).places.replace(place.of(whose)),
            ),
          ],
        ),
        Expanded(
          child: LedgerBuilder(
            query: query,
            builder: (context, overview) => overview == null
                ? const EmptyState(
                    title: 'Nothing to show yet',
                    text: 'Import a statement, or add an entry.',
                  )
                : LayoutBuilder(
                    builder: (context, constraints) => PageScroll(
                      key: const PageStorageKey('overview'),
                      padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                      child: _parts(overview, today, isWide: constraints.maxWidth - 56 >= _wide),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _parts(Overview overview, Day today, {required bool isWide}) {
    // Tab goes through one part after the other, and not across.
    Widget part(Widget child) => FocusTraversalGroup(child: child);
    final worth = part(
      overview.uncounted.isEmpty
          ? NetWorth(overview, today: today, isTable: place.isTable)
          : Uncounted(
              overview.uncounted,
              worthName: overview.isCompany ? 'what the company has' : 'your net worth',
            ),
    );
    final needs = part(NeedsList(today, whose: overview.whose));
    final accounts = part(GroupTotals(overview)),
        spending = part(SpendingList(month: overview.month, whose: overview.whose));
    Widget column(List<Widget> parts) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: _between, children: parts);
    Widget beside(Widget left, Widget right, {required double width, double gap = 36}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        SizedBox(width: gap),
        SizedBox(width: width, child: right),
      ],
    );
    if (!isWide) return column([beside(worth, needs, width: 280), accounts, spending]);
    return beside(
      column([worth, accounts]),
      // The month starts beside the accounts, unless there is a lot to do.
      column([
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: overview.uncounted.isEmpty ? NetWorth.heightOf(overview) : 0,
          ),
          child: needs,
        ),
        spending,
      ]),
      width: 324,
      gap: 28,
    );
  }
}
