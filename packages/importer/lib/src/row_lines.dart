/// A line of a table in a PDF, below the names of its columns. Lengths are in points, from the top of the
/// page. [room] is how far it is below the line above it, and null for the first of a table.
typedef TableLine = ({
  int number,
  double top,
  double bottom,
  double? room,
  bool hasDay,
  // Whether it can't be part of a row, because it says something else, such as the opening balance.
  bool isApart,
});

/// The lines that are in one row with the line above them, by their numbers, where the day of every row is
/// beside the middle of its text. Empty if [lines] aren't clearly like that.
///
/// All that tells one row from the next is then that there is more room between them. How much differs
/// between banks, so it follows from the lines themselves: the most room that leaves no row with two days.
Set<int> linesOfRows(List<TableLine> lines) {
  final rooms = {
    for (final (i, line) in lines.indexed)
      if (line.room case final room? when !line.isApart && !lines[i - 1].isApart) room,
  }.toList()..sort();
  for (var i = rooms.length - 1; i >= 0; i--) {
    final rows = _rows(lines, most: rooms[i]);
    if (rows.any((row) => row.where((line) => line.hasDay).length > 1)) continue;
    final next = i + 1 < rooms.length ? rooms[i + 1] : double.infinity;
    final dated = [
      for (final row in rows)
        if (row.length > 1 && row.any((line) => line.hasDay)) row,
    ];
    if (dated.isEmpty || !dated.every((row) => _isCentred(row, room: next - rooms[i]))) return {};
    // A row whose day can't be read stays in pieces, so that each is reported.
    return {
      for (final row in dated)
        for (final line in row.skip(1)) line.number,
    };
  }
  return {};
}

/// The [lines] in pieces, each with at most [most] room between two lines.
List<List<TableLine>> _rows(List<TableLine> lines, {required double most}) {
  final rows = <List<TableLine>>[];
  for (final line in lines) {
    final room = line.room;
    if (room == null || room > most || line.isApart || rows.last.last.isApart) {
      rows.add([line]);
    } else {
      rows.last.add(line);
    }
  }
  return rows;
}

/// Whether the day is beside the middle of [row], and the next row is clearly further away than its own
/// lines are from each other, by [room].
bool _isCentred(List<TableLine> row, {required double room}) {
  final day = row.firstWhere((line) => line.hasDay), height = day.bottom - day.top;
  final bottom = row.map((line) => line.bottom).reduce((a, b) => a > b ? a : b);
  final apart = (row.first.top + bottom) / 2 - (day.top + day.bottom) / 2;
  return room > height * 0.3 && apart.abs() < height / 2;
}
