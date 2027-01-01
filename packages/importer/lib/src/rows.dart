import 'package:ledger/statement.dart';

import 'format.dart';

/// One row of a bank's file.
class Row {
  const Row(this.cells, this.line, [int? endLine, this.places = const [], this.likely])
    : endLine = endLine ?? line;

  /// Trimmed.
  final List<String> cells;

  /// Counted from 1. In a CSV file, a row covers several lines when a quoted cell has line breaks
  /// in it. In a sheet, both are the number of the row. In a PDF, they count on through the pages.
  final int line, endLine;

  /// Where it is in a PDF.
  final List<PagePlace> places;

  /// The [cells] of a line in a scan with what the letters that aren't known most likely are. Null if all
  /// are known.
  final List<String>? likely;

  /// How to tell a person where it is.
  String get where => places.isEmpty ? 'Line $line' : 'A line on page ${places.first.page}';

  /// Empty for a cell past the end of the row.
  String operator [](int i) => i < cells.length ? cells[i] : '';

  bool get isBlank => cells.every((c) => c.isEmpty);

  /// The row as one text without quotes. Patterns in a format are searched for in this.
  String joined(String separator) => cells.join(separator);
}

/// A bank's file as rows of cells, whatever kind of file it is.
abstract interface class RowSource {
  /// The rows as a format expects them that reads values with [read].
  ///
  /// [isRow] knows a line that starts a row, for a file whose quotes can be wrong.
  List<Row> rows(Read read, {bool Function(String line)? isRow});

  /// The rows for when no format fits, and what seems to separate their cells. That is null if the
  /// file itself says where each cell ends.
  (List<Row>, String?) get withoutFormat;

  /// Whether the last line can be half of one.
  bool get isCut;
}

/// Why a file can't be opened at all, in plain sentences that also say what to do.
class CantOpen implements Exception {
  const CantOpen(this.reason, {this.needsPassword = false});
  final String reason;

  /// Whether only the password of the file is missing.
  final bool needsPassword;
}
