import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// What an accountant wants to see: the postings, and the entry as Beancount text.
class LedgerPart extends StatelessWidget {
  const LedgerPart(this.detail, {super.key});
  final TransactionDetail detail;

  /// As wide as the numbers, but the account keeps some room, even beside billions of rupiah.
  static const _number = MinColumnWidth(IntrinsicColumnWidth(), FractionColumnWidth(0.36));

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    TableRow row(PostingLine line, {TextStyle? style, bool isHeading = false}) {
      Widget cell(String text, {bool isNumber = true}) => Padding(
        padding: EdgeInsets.only(top: 5, bottom: 5, left: isNumber ? 14 : 0),
        child: isNumber
            ? FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(text, style: style),
              )
            : Text(text, style: style),
      );
      return TableRow(
        decoration: isHeading
            ? null
            : BoxDecoration(
                border: Border(top: BorderSide(color: tones.line)),
              ),
        children: [
          cell(line.account, isNumber: false),
          cell(line.debit ?? ''),
          cell(line.credit ?? ''),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DetailHeading('Postings'),
        Table(
          columnWidths: const {1: _number, 2: _number},
          children: [
            row(
              (account: 'Account', debit: 'Debit', credit: 'Credit'),
              style: TextStyle(color: tones.ink2),
              isHeading: true,
            ),
            for (final line in detail.postings) row(line),
          ],
        ),
        const DetailHeading('Beancount'),
        SizedBox(
          width: double.infinity,
          child: Panel(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Money.isHidden
                  ? Text(hiddenText, style: TextStyle(color: tones.ink2))
                  : SelectableText(detail.beancount, style: Type.code),
            ),
          ),
        ),
      ],
    );
  }
}

/// Above a part of the detail.
class DetailHeading extends StatelessWidget {
  const DetailHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 7),
      child: Text(text, style: type(13, weight: 620)),
    ),
  );
}
