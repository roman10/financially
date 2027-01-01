import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// How far back the net worth goes. It is there once the ledger has more than a year.
///
/// Everything is beside each other if it fits, so that one tap is enough. Otherwise it is in a menu.
class PeriodSwitch extends StatelessWidget {
  const PeriodSwitch(this.overview, {required this.onChanged, required this.onChoose, super.key});
  final Overview overview;
  final ValueChanged<Period> onChanged;

  /// To choose the months themselves.
  final VoidCallback onChoose;

  static bool isNeeded(Overview overview) => _monthsOf(overview) > 12;
  static int _monthsOf(Overview overview) => overview.newest - overview.oldest + 1;

  @override
  Widget build(BuildContext context) {
    final months = _monthsOf(overview);
    final years = [
      for (final count in const [1, 3, 5])
        if (count * 12 < months) LastYears(count),
    ];
    final chosen = switch (overview.period) {
      final LastYears period when !years.contains(period) => const AllTime(),
      final period => period,
    };
    String said(LastYears years) =>
        years.count == 1 ? 'Last 12 months' : 'Last ${years.count} years';
    // Null is to choose others.
    final own = chosen is Between ? chosen : null;
    final options = <Period?, String>{
      for (final years in years) years: '${years.count}Y',
      const AllTime(): 'All',
      // A phone has no room for more. The day of the number and what it changed since say it too.
      null: isPhone(context) ? 'Custom' : own?.text ?? 'Custom',
    };
    return LayoutBuilder(
      builder: (context, space) => Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: Segmented.widthOf(context, options.values) <= space.maxWidth
            ? Semantics(
                container: true,
                label: 'Months shown',
                explicitChildNodes: true,
                child: Segmented(
                  options: options,
                  said: {
                    for (final years in years) years: said(years),
                    const AllTime(): 'All time',
                    null: own == null ? 'Choose the months' : '${own.text}. Choose other months',
                  },
                  selected: own == null ? chosen : null,
                  onChanged: (period) => period == null ? onChoose() : onChanged(period),
                ),
              )
            : ChoiceMenu<Object>(
                label: 'Months shown',
                all: said(const LastYears(1)),
                chosen: chosen == const LastYears(1) ? null : chosen,
                choices: [
                  for (final years in years.skip(1)) (years, said(years)),
                  (const AllTime(), 'All time'),
                  if (own != null) (own, own.text),
                  (_choose, 'Choose the months…'),
                ],
                onChosen: (period) => period == _choose
                    ? onChoose()
                    : onChanged(period as Period? ?? const LastYears(1)),
              ),
      ),
    );
  }

  static const _choose = 'choose';
}
