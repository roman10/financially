import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'gains_panel.dart';
import 'investment_list.dart';

/// What was gained with shares, funds and the like, and how each number came about.
class InvestmentsScreen extends StatelessWidget {
  const InvestmentsScreen(this.place, {super.key});
  final InvestmentsPlace place;

  /// With less than this for everything, both parts are below each other.
  static const _wide = 860.0;

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return Column(
      children: [
        const TopBar('Investments'),
        Expanded(
          child: LedgerBuilder(
            query: InvestmentsQuery(today: today),
            builder: (context, investments) => investments.isEmpty
                ? const EmptyState(
                    title: 'No investments yet',
                    text: 'Import a file from your broker, and what you gained is here.',
                  )
                : LayoutBuilder(
                    builder: (context, constraints) => PageScroll(
                      key: const PageStorageKey('investments'),
                      padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                      child: _parts(investments, today, isWide: constraints.maxWidth - 56 >= _wide),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _parts(InvestmentsShown investments, Day today, {required bool isWide}) {
    final list = FocusTraversalGroup(
      child: InvestmentList(investments, opened: place.code, today: today),
    );
    final gains = GainsPanel(investments);
    return isWide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 36,
            children: [
              Expanded(child: list),
              SizedBox(width: 300, child: gains),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 26,
            children: [gains, list],
          );
  }
}
