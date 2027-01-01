import 'package:material_ui/material_ui.dart';

import '../overview/worth_chart.dart';
import '../parts/figure.dart';
import '../screen.dart';
import 'accounts_sum.dart';
import 'cost_lines.dart';
import 'debts_line.dart';
import 'month_cell.dart';

/// What an account holds, whose part that is, how it came about, and how far it is proven. The Mac has
/// it beside the list, and a phone on a page.
class AccountAbout extends StatelessWidget {
  const AccountAbout(this.shown, {super.key});
  final AccountShown shown;

  @override
  Widget build(BuildContext context) {
    final AccountShown(:row, :whose, :month, :newest, :day, :line, :holdings, :gaps) = shown;
    final App(:places, :today) = App.of(context);
    final tones = context.tones, muted = TextStyle(color: tones.ink2);
    void show({Whose? whose, Month? month}) => places.replace(
      AccountsPlace(
        account: row.account,
        whose: whose ?? shown.whose,
        month: month == newest ? null : month,
      ),
    );
    final hasLine = line.length > 1 && line.any((at) => at.month == month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.owners.isNotEmpty || whose is OnePerson)
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_whose(), style: muted),
              // A phone has a switch for it above this.
              if (shown.whole != null && !isPhone(context))
                TextLink(
                  'Show all of it',
                  onPressed: () => show(whose: const Everyone(), month: month),
                ),
            ],
          ),
        const SizedBox(height: 6),
        if (row.worth case final worth?)
          Align(alignment: Alignment.centerLeft, child: Figure(worth, isSmall: true))
        else
          Text('Not counted', style: type(20, weight: 620, color: tones.ink2)),
        const SizedBox(height: 2),
        DayLine(
          'On ${day.longNear(today)}${changeSince(row.change, month, today)}',
          later: shown.later,
          month: month,
          newest: newest,
          onNewest: () => show(month: newest),
        ),
        if (row.trouble.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${capital(row.trouble)}.', style: TextStyle(color: tones.gap)),
          ),
        for (final (:text, :opens) in gaps.take(_mostGaps)) _gap(context, text, opens),
        if (gaps.length > _mostGaps)
          Text(
            'And ${counted(gaps.length - _mostGaps, 'more gap')} before that.',
            style: TextStyle(color: tones.gap),
          ),
        if (holdings.isEmpty && row.note.isNotEmpty) Text('${capital(row.note)}.', style: muted),
        if (hasLine)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SizedBox(
              height: isPhone(context) ? 150 : 124,
              child: WorthChart(
                line,
                shown: month,
                estimated: shown.estimated,
                label: row.name,
                autofocus: false,
                onChosen: (month) => show(month: month),
              ),
            ),
          ),
        if (row.cells.any((cell) => cell.opens != null)) ...[
          const SizedBox(height: 12),
          MonthStrip(row, months: shown.months),
          MonthKey(countOf(row.cells)),
        ],
        if (holdings.isNotEmpty) ...[const SizedBox(height: 16), _Holdings(holdings)],
        DebtsLine(
          row.account,
          isOnlySaid: true,
          hasSum: shown.whole == null && month == newest,
          padding: const EdgeInsets.only(top: 14),
        ),
        // It is about today and all of it, like the sum above.
        if (shown.whole == null && month == newest)
          CostLines(row.account, padding: const EdgeInsets.only(top: 16)),
      ],
    );
  }

  /// More than this many places where something is missing are only counted.
  static const _mostGaps = 2;

  String _whose() => switch ((shown.whose, shown.whole)) {
    (OnePerson(:final name), final whole?) =>
      '$name’s part, ${shown.row.belongsTo} of ${whole.text}',
    _ when shown.owners.isEmpty => '',
    _ when shown.owners.length == 1 => 'Belongs to ${shown.owners.single}',
    _ => 'Belongs in equal parts to ${listed(shown.owners)}',
  };

  Widget _gap(BuildContext context, String text, Place opens) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(text, style: TextStyle(color: context.tones.gap)),
        TextLink(
          opens is FilesPlace ? 'Open the file' : 'Show that month',
          sign: Glyph.forward,
          onPressed: () => App.of(context).places.open(opens),
          isAlone: true,
        ),
      ],
    ),
  );
}

/// Each currency and each investment in an account.
class _Holdings extends StatelessWidget {
  const _Holdings(this.holdings);
  final List<Holding> holdings;

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today, tones = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('What is in it', style: Type.heading)),
        const SizedBox(height: 2),
        for (final (:amount, :worth, :asOf) in holdings)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: amount.text,
                        children: [
                          if (asOf != null)
                            TextSpan(
                              text: '  as of ${asOf.near(today)}',
                              style: Type.small.copyWith(color: tones.ink3),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    worth?.text ?? 'not counted',
                    style: worth == null ? Type.small.copyWith(color: tones.ink3) : null,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
