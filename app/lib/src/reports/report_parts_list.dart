import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../transactions/transaction_detail.dart';

/// What an amount in the report is made of, down to the line of the bank.
class ReportPartsView extends StatelessWidget {
  const ReportPartsView(
    this.parts, {
    required this.report,
    required this.entryId,
    required this.onChosen,
    required this.onClose,
    super.key,
  });
  final ReportParts parts;
  final Report report;

  /// Of the chosen transaction. Null is the first.
  final String? entryId;
  final ValueChanged<String> onChosen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final ReportParts(:cell, parts: all) = parts;
    final row = report.row(cell.line), places = App.of(context).places;
    if (row == null) return const SizedBox.shrink();
    final chosen = all.where((part) => part.entryId == entryId).firstOrNull ?? all.firstOrNull;
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 11),
            child: Text('Nothing in these months.'),
          ),
        for (final part in all.take(_most))
          ReportPartRow(
            part,
            isSelected: part == chosen && part.entryId != null,
            isOwed: row.isOwed,
            onPressed: () =>
                part.entryId == null ? places.open(part.opens) : onChosen(part.entryId!),
          ),
        if (all.length > _most)
          Padding(
            padding: const EdgeInsets.fromLTRB(11, 6, 11, 0),
            child: switch (parts.opens) {
              null => Text('And ${all.length - _most} more', style: Type.small),
              final opens => TextLink(
                'And ${all.length - _most} more',
                sign: Glyph.forward,
                onPressed: () => places.open(opens),
              ),
            },
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(5, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 11),
              child: Row(
                spacing: 16,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(_title(row, cell.month), style: Type.strong),
                    ),
                  ),
                  if (parts.opens case final opens?)
                    TextLink(
                      'Show in Transactions',
                      sign: Glyph.forward,
                      onPressed: () => places.open(opens),
                    ),
                  TextLink('Close', onPressed: onClose),
                ],
              ),
            ),
            if (chosen?.entryId case final id?)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 20,
                children: [
                  Expanded(child: list),
                  Expanded(child: _BankLine(id)),
                ],
              )
            else
              list,
          ],
        ),
      ),
    );
  }

  static const _most = 8;

  String _title(ReportRow row, Month? month) {
    if (month == null) {
      final all = Money(row.total.withScale(2), report.currency).text, average = row.average;
      return '${row.name}, ${report.spanned}: $all'
          '${average == null ? '' : ', about ${report.cash(average)} a month'}';
    }
    final amount = row.shown(row.amounts[report.months.indexOf(month)]);
    final text = Money(amount.withScale(2), report.currency).text, usual = row.usual;
    return row.line.kind == ReportLineKind.holds
        ? '${row.name} on ${month.last.full}: $text'
        : '${row.name} in ${month.full}: $text'
              '${usual == null ? '' : ', usually ${report.cash(usual)}'}';
  }
}

/// A transaction or an account, with its share of the amount.
class ReportPartRow extends StatelessWidget {
  const ReportPartRow(
    this.part, {
    required this.onPressed,
    this.isSelected = false,
    this.isOwed = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
    super.key,
  });
  final ReportPart part;
  final VoidCallback onPressed;
  final bool isSelected, isOwed;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ReportPart(:title, :day, :note) = part;
    final amount = isOwed ? part.amount.negated : part.amount;
    final about = [?day?.short, if (note.isNotEmpty) note].join(' · ');
    return ListRow(
      onPressed: onPressed,
      isSelected: isSelected,
      padding: padding,
      label: [title, if (about.isNotEmpty) about, amount.text].join(', '),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              children: [
                Text(title.isEmpty ? 'No name' : title, style: Type.name),
                if (about.isNotEmpty) Text(about, style: TextStyle(color: context.tones.ink3)),
              ],
            ),
          ),
          Text(amount.number),
        ],
      ),
    );
  }
}

/// Where a transaction came from.
class _BankLine extends StatelessWidget {
  const _BankLine(this.entryId);
  final String entryId;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    return LedgerBuilder(
      query: TransactionDetailQuery(entryId, today: today),
      builder: (context, detail) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final source in detail?.sources ?? const <TransactionSource>[]) SourceCard(source),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: TextLink(
                'Open this transaction',
                sign: Glyph.forward,
                onPressed: () => places.open(TransactionsPlace(entryId: detail.entryId)),
              ),
            ),
        ],
      ),
    );
  }
}
