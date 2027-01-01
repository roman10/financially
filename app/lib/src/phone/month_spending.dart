import 'package:material_ui/material_ui.dart';

import '../overview/spending_list.dart';
import '../reports/report_head.dart' show MissingMark;
import '../screen.dart';
import 'amount_row.dart';

/// How many categories are there at first, the largest ones.
const _most = 5;

/// What came in and went out in the month, and what isn't in that.
class MonthSums extends StatelessWidget {
  const MonthSums(this.spending, {required this.month, required this.whose, super.key});

  /// Null while it isn't known. What it is about is.
  final Spending? spending;
  final Month month;
  final Whose whose;

  @override
  Widget build(BuildContext context) {
    final spending = this.spending;
    final isSoFar = spending?.isSoFar ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            '${month.near(App.of(context).today)}${isSoFar ? ' so far' : ''}${switch (whose) {
              Everyone() => '',
              OnePerson(:final name) => ', $name’s part',
            }}',
            style: Type.heading,
          ),
        ),
        Padding(padding: const EdgeInsets.only(top: 2), child: SpendingSums(spending)),
        if (spending != null)
          SpendingAbout(
            spending,
            // A row says it, if it can be seen.
            saysAbove: spending.folded.any((row) => row.name == spending.above?.$1),
          ),
      ],
    );
  }
}

/// What the month cost by category, the largest first, and what is usual. The small ones are folded.
class WhereItWent extends StatefulWidget {
  const WhereItWent(this.spending, {super.key});
  final Spending spending;

  @override
  State<WhereItWent> createState() => _WhereItWentState();
}

class _WhereItWentState extends State<WhereItWent> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final spending = widget.spending, places = App.of(context).places;
    final Spending(:whose, :month, :rows, :unsorted, :folded) = spending;
    final hasUnsorted = !unsorted.amount.isZero;
    // The page has said already that nothing was spent.
    if (rows.isEmpty && !hasUnsorted) return const SizedBox.shrink();
    final shown = _isOpen ? rows : rows.sublist(0, rows.length - folded.length);
    final all = [unsorted.amount, for (final row in rows) row.amount.amount];
    // Where its size puts it, because it can be more than most that is sorted.
    final before = shown.where((row) => row.amount.amount >= unsorted.amount).length;
    final lines = [for (final row in shown) _row(row, all)];
    if (hasUnsorted) lines.insert(before, _unsortedRow(all));
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              '${switch (whose) {
                Everyone() => 'Where it went',
                OnePerson(:final name) => 'Where $name’s part went',
              }} in ${month.near(App.of(context).today)}',
              style: Type.heading,
            ),
          ),
          if (spending.proposedSaid case final said?)
            Row(
              spacing: 9,
              children: [
                const MissingMark(),
                Expanded(
                  child: TextLink(
                    SpendingWords.accept,
                    said: said,
                    sign: Glyph.forward,
                    style: Type.small,
                    onPressed: () => places.open(const ReviewPlace.everywhere()),
                    isAlone: true,
                  ),
                ),
              ],
            )
          else
            const SizedBox(height: 8),
          const Rule(),
          ...lines,
          if (folded.isNotEmpty) _fold(folded, spending.currency),
        ],
      ),
    );
  }

  Widget _row(SpendingRow row, List<Decimal> all) {
    final SpendingRow(:name, :amount, :proposed, :usual, :opens) = row;
    final isUsuallyNothing = usual?.amount.withScale(0).isZero ?? false;
    return AmountRow(
      name: name,
      amount: amount.wholeNumber,
      about: usual == null
          ? ''
          : isUsuallyNothing
          ? 'Usually nothing'
          : 'Usually ${usual.wholeNumber}',
      part: AmountRow.partOf(amount.amount, all),
      color: context.tones.wentOut,
      label: [
        '$name: ${amount.text}',
        if (row.isProposed) '${proposed.whole} proposed',
        if (usual != null) 'usually ${isUsuallyNothing ? 'nothing' : usual.whole}',
      ].join(', '),
      onPressed: () => App.of(context).places.open(opens),
    );
  }

  Widget _unsortedRow(List<Decimal> all) {
    final Spending(:unsorted, :opensUnsorted) = widget.spending;
    const about = 'Nobody has said what it was for';
    return AmountRow(
      name: 'Not sorted yet',
      amount: unsorted.wholeNumber,
      about: about,
      part: AmountRow.partOf(unsorted.amount, all),
      color: context.tones.wentOut,
      isUnsorted: true,
      label: 'Not sorted yet: ${unsorted.text}. $about',
      onPressed: () => App.of(context).places.open(opensUnsorted),
    );
  }

  Widget _fold(List<SpendingRow> folded, String currency) {
    final tones = context.tones;
    final count = folded.fold(0, (sum, row) => sum + row.count);
    final sum = folded.fold(Decimal.zero, (sum, row) => sum + row.amount.amount);
    final text = _isOpen ? 'Show fewer' : '$count more, ${Money(sum, currency).whole}';
    return Pressable(
      onPressed: () => setState(() => _isOpen = !_isOpen),
      label: _isOpen ? text : '$text. Show them',
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Text(text, style: Type.label.copyWith(color: tones.lead)),
            ),
            PressSign(Glyph.down, isTurned: _isOpen),
          ],
        ),
      ),
    );
  }
}

extension on Spending {
  /// The categories that are only there on demand. One alone would take as much room as saying so.
  List<SpendingRow> get folded => rows.length > _most + 1 ? rows.sublist(_most) : const [];
}
