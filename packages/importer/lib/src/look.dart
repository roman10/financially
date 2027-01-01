import 'dart:typed_data';

import 'package:ledger/statement.dart';

import 'format.dart';
import 'open.dart';
import 'pdf.dart';
import 'read.dart';
import 'recognise.dart';
import 'rows.dart';

/// What a file looks like, to show a person where its rows are.
class FileLook {
  const FileLook(this.lines, {this.header, this.read});

  /// Everything in it from top to bottom, but for blank lines. In a PDF, each cell is a piece of the
  /// line with room around it.
  final List<Row> lines;

  /// The line with the names of the columns. Null in a PDF, where each page can have them, and in a
  /// file without any.
  final int? header;

  /// What is read from it. Null if [lookAt] had no format that fits.
  final StatementFile? read;
}

/// Opens a file that was read with [format] before, and with [password] if it needs one. Without a format, or if it doesn't fit any more,
/// the lines are still there. Null if this kind of file can't be opened.
FileLook? lookAt(String name, Uint8List bytes, Format? format, {String? password}) {
  final RowSource source;
  try {
    source = openFile(bytes, passwords: [?password]);
  } on CantOpen {
    return null;
  }
  List<Row> filled(Iterable<Row> rows) => [...rows.where((row) => !row.isBlank)];
  try {
    final file = recognise(name, source, [?format]);
    final read = readRecognised(name, bytes, source, file);
    if (source is PdfSource) return FileLook(source.withoutFormat.$1, read: read);
    final Part(:above, :header, :table) = file.parts.single;
    // A column that is split has its pieces after the last one.
    final own = file.format.match.shape.length;
    return FileLook(
      filled([
        ...above,
        ?header,
        for (final row in table)
          own > 0 && row.cells.length > own
              ? Row(row.cells.sublist(0, own), row.line, row.endLine)
              : row,
      ]),
      header: header?.line,
      read: read,
    );
  } on NotRecognised {
    return FileLook(filled(source.withoutFormat.$1));
  }
}
