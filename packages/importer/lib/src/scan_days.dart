import 'package:pdf_text/pdf_text.dart' show unknownLetter;

import 'format.dart';
import 'recognise.dart';
import 'rows.dart';

/// [file], a scan, with the days that have a letter or two that the reader wasn't sure of, where only
/// one day is possible between the row before and the one after. If several are, it's what the reader
/// took it for, if that is one of them, and the row is in the second list. The others stay as they are.
///
/// That needs rows from the first day to the last, of one account, with a year in every day.
(Recognised, List<Row> toCheck) withDaysBetween(Recognised file) {
  final Recognised(:format, :parts) = file;
  final Format(:find, read: Read(:day), columns: Columns(day: at)) = format;
  if (!day.hasYear ||
      format.accounts.isNotEmpty ||
      find.currency != null ||
      file.holdings.isNotEmpty) {
    return (file, const []);
  }
  final accounts = {
    for (final row in file.outside)
      ?find.account?.firstMatch(row.joined(format.read.separator))?[1],
  };
  if (accounts.length > 1) return (file, const []);
  final rows = file.table.toList(), days = [for (final row in rows) day.parse(row[at])];
  final known = days.nonNulls.toList();
  for (var i = 1; i < known.length; i++) {
    if (known[i].compareTo(known[i - 1]) < 0) return (file, const []);
  }
  final better = <Row, Row>{}, toCheck = <Row>[];
  for (final (i, row) in rows.indexed) {
    if (!row[at].contains(unknownLetter)) continue;
    final before = days.take(i).nonNulls.lastOrNull, after = days.skip(i + 1).nonNulls.firstOrNull;
    if (before == null || after == null) continue;
    final possible = {
      for (final text in _filledIn(row[at]))
        if (day.parse(text) case final day?
            when day.compareTo(before) >= 0 && day.compareTo(after) <= 0)
          day: text,
    };
    final isOnlyOne = possible.length == 1;
    final text = isOnlyOne ? possible.values.single : possible[day.parse(row.likely?[at] ?? '')];
    if (text == null) continue;
    final found = Row([...row.cells]..[at] = text, row.line, row.endLine, row.places);
    better[row] = found;
    if (!isOnlyOne) toCheck.add(found);
  }
  if (better.isEmpty) return (file, const []);
  final read = Recognised(
    format,
    [
      for (final Part(:above, :header, :table, :hasEnd, :elsewhere) in parts)
        Part(
          above,
          header,
          [for (final row in table) better[row] ?? row],
          hasEnd: hasEnd,
          elsewhere: elsewhere,
        ),
    ],
    below: file.below,
    pictures: file.pictures,
  );
  return (read, toCheck);
}

const _letters = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

/// What [text] can be, with every letter and digit in each place that isn't known.
Iterable<String> _filledIn(String text) {
  if (unknownLetter.allMatches(text).length > 2) return const [];
  var all = [text];
  while (all.first.contains(unknownLetter)) {
    all = [
      for (final one in all)
        for (final letter in _letters.split('')) one.replaceFirst(unknownLetter, letter),
    ];
  }
  return all;
}
