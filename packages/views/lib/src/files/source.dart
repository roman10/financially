import 'dart:convert';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart' show PagePlace;
import 'package:pdf_text/pdf_text.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';

/// What a file looks like, from the bytes that the ledger keeps.
sealed class FileSource {
  const FileSource();
}

/// The bytes aren't here, because another device imported the file.
final class NoSource extends FileSource {
  const NoSource();
}

/// The lines of a text file. The first is line 1.
final class TextSource extends FileSource {
  const TextSource(this.lines);
  final List<String> lines;
}

/// The table of a CSV or Excel file, without columns that are empty all the way down.
final class TableSource extends FileSource {
  const TableSource({required this.lines, required this.header, required this.numbers});
  final List<TableLine> lines;

  /// The line with the names of the columns. What is above it isn't part of the table.
  final int? header;

  /// The columns that hold amounts.
  final Set<int> numbers;
}

/// Numbered as in the file, from 1. A cell with line breaks in it makes it several lines long.
typedef TableLine = ({int line, int endLine, List<String> cells});

/// The pages of a PDF. Each is drawn when it is needed, see [PageQuery].
final class PagesSource extends FileSource {
  const PagesSource(this.sizes, this.lines);

  /// Of each page, in points.
  final List<(double width, double height)> sizes;

  /// Where the lines are that something is said about. The places of a row are with the row.
  final Map<int, List<PagePlace>> lines;
}

/// [bytes] as [look] sees them, opened with [password] if they need one. [isText] is for a Beancount file, which has no table. Something is
/// said about the lines [toShow].
FileSource sourceFrom(
  Uint8List? bytes,
  FileLook? look, {
  required bool isText,
  required Set<int> toShow,
  String? password,
}) {
  if (bytes == null) return const NoSource();
  if (isText) {
    return TextSource(const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true)));
  }
  if (look == null) return const NoSource();
  final FileLook(:lines, :header) = look;
  if (lines.any((line) => line.places.isNotEmpty)) {
    return PagesSource(pageSizes(bytes, password: password), {
      for (final line in lines)
        if (toShow.contains(line.line)) line.line: line.places,
    });
  }

  final table = lines.where((line) => line.line > (header ?? 0)).toList();
  final width = table.fold(0, (most, line) => line.cells.length > most ? line.cells.length : most);
  final filled = [
    for (var i = 0; i < width; i++)
      if (table.any((line) => line[i].isNotEmpty)) i,
  ];
  return TableSource(
    lines: [
      for (final Row(:line, :endLine, :cells) in lines)
        (
          line: line,
          endLine: endLine,
          cells: line < (header ?? 0)
              ? [...cells.where((cell) => cell.isNotEmpty)]
              : [for (final i in filled) i < cells.length ? cells[i] : ''],
        ),
    ],
    header: header,
    numbers: {
      for (final (at, i) in filled.indexed)
        if (_areAmounts([for (final line in table) line[i]])) at,
    },
  );
}

final _amount = RegExp(r'^[^\d\s]{0,4} ?[\d,.]*\d ?(\)|-|CR|DR)?$'),
    _hasPoint = RegExp(r'\d[.,]\d');

/// A few cells can be something else, such as the words in the last line of a file.
bool _areAmounts(List<String> cells) {
  final filled = cells.where((cell) => cell.isNotEmpty).toList();
  final amounts = filled.where(_amount.hasMatch);
  return amounts.any(_hasPoint.hasMatch) && amounts.length * 10 >= filled.length * 9;
}

/// A page of a PDF as a picture: [width] times [height] pixels of four bytes, blue first.
class PageShown {
  const PageShown(this.width, this.height, this.pixels);
  final int width, height;
  final Uint8List pixels;
}

/// Draws a page, counted from 1, that is [width] pixels wide. Null if it can't be drawn.
///
/// Ask for it with `LedgerModel.ask` and not with a `LedgerBuilder`, which would keep the picture.
class PageQuery extends LedgerQuery<PageShown?> {
  const PageQuery(this.fileId, this.page, {required this.width});
  final String fileId;
  final int page, width;
  @override
  Object? get given => (fileId, page, width);

  @override
  PageShown? answer(LedgerNow now) {
    final bytes = now.ledger.fileBytes(fileId);
    if (bytes == null) return null;
    try {
      final PdfPicture(width: across, :height, :pixels) = drawPage(
        bytes,
        page - 1,
        width: width,
        password: now.ledger.filePassword(fileId),
      );
      return PageShown(across, height, pixels);
    } on PdfUnreadable {
      return null;
    }
  }
}
