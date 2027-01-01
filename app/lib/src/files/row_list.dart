import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'key_list.dart';

/// The rows that were read from a file.
class RowList extends StatelessWidget {
  const RowList(
    this.file, {
    required this.chosen,
    required this.autofocus,
    required this.onChoose,
    super.key,
  });
  final FileShown file;

  /// The id of a [FileRow].
  final String? chosen;
  final bool autofocus;
  final void Function(FileRow row) onChoose;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final app = App.of(context), today = app.today;
    final byId = {for (final row in file.rows) row.id: row};
    // Digits are all as wide as each other, so the longest amount is the widest.
    final amounts = file.rows.fold(7, (most, row) => max(most, row.amount.length)) * 7.4;
    return KeyList(
      key: const PageStorageKey('rows'),
      label: 'Rows',
      autofocus: autofocus,
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
      chosen: chosen,
      items: [
        for (final part in file.parts) ...[
          if (file.parts.length > 1)
            KeyHeading(34, Align(alignment: Alignment.bottomLeft, child: GroupLabel(part.title))),
          for (final row in part.rows) _row(row, today, min(amounts, 150)),
        ],
      ],
      onChoose: (id) => onChoose(byId[id]!),
      onOpen: (id) {
        if (byId[id]!.entryId case final entry?) app.places.open(TransactionsPlace(entryId: entry));
      },
    );
  }

  static KeyRow _row(FileRow row, Day today, double amountWidth) {
    // The builder below is called later, see [AmountsHere.write].
    final amount = row.amount;
    return KeyRow(
      30,
      id: row.id,
      label: [
        row.day.near(today),
        row.title,
        row.purpose,
        amount,
      ].where((text) => text.isNotEmpty).join(', '),
      builder: (context, isChosen) {
        final tones = context.tones;
        Text text(String text, TextStyle style, {TextAlign? align}) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: style,
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            spacing: 8,
            children: [
              SizedBox(width: 48, child: text(row.day.short, TextStyle(color: tones.ink3))),
              Expanded(flex: 2, child: text(row.title, Type.name)),
              Expanded(
                child: text(
                  row.purpose,
                  TextStyle(color: row.isUnsorted ? tones.ink3 : tones.ink2),
                ),
              ),
              SizedBox(
                width: amountWidth,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Highlight(
                    isOn: isChosen && amount.isNotEmpty,
                    child: text(amount, Type.name, align: TextAlign.right),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
