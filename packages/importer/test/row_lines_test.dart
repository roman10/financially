import 'package:importer/src/row_lines.dart';
import 'package:test/test.dart';

/// Lines that are 10 high. Each says how far it is below the one before, and `*` that it has a day.
List<TableLine> _lines(String said) {
  final lines = <TableLine>[];
  for (final (i, word) in said.split(' ').indexed) {
    final room = double.parse(word.replaceAll(RegExp('[*!]'), ''));
    final top = (lines.lastOrNull?.bottom ?? 0) + room;
    lines.add((
      number: i,
      top: top,
      bottom: top + 10,
      room: i == 0 ? null : room,
      hasDay: word.endsWith('*'),
      isApart: word.endsWith('!'),
    ));
  }
  return lines;
}

void main() {
  test('lines are one row if the day is beside the middle of each', () {
    expect(linesOfRows(_lines('0 4* 4 15 4* 4')), {1, 2, 4, 5});
    // Rows can be further apart than others.
    expect(linesOfRows(_lines('0 4* 4 40 4* 4 15 4* 4')), {1, 2, 4, 5, 7, 8});
    expect(linesOfRows(const []), isEmpty);
  });

  test('nothing is done if it isn’t clear', () {
    for (final said in [
      // No row says more than one line, or the rest is below the day.
      '0* 4* 4*', '0* 4 15* 4 15* 4', '0* 4 4 15* 4 4',
      // The day is beside the middle of only one.
      '0 4* 4 15* 4 4',
      // Rows are as close together as their lines, or nearly.
      '0 4* 4 4 4* 4', '0 4* 4 6 4* 4',
      // The names of a group are above its rows.
      '0 4* 4* 4* 15 4* 4* 4*',
    ]) {
      expect(linesOfRows(_lines(said)), isEmpty, reason: said);
    }
  });

  test('a line that says something else is never part of a row', () {
    expect(linesOfRows(_lines('0! 4 4* 4 15 4* 4 4!')), {2, 3, 5, 6});
  });

  test('a row without a day that can be read stays in pieces', () {
    expect(linesOfRows(_lines('0 4* 4 15 4 4 15 4* 4')), {1, 2, 7, 8});
  });
}
