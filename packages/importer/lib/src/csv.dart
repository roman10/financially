import 'dart:convert';
import 'dart:typed_data';

import 'format.dart';
import 'rows.dart';

/// A CSV file, whose cells depend on the character between them.
class CsvSource implements RowSource {
  CsvSource(this.text);
  final String text;
  final _bySeparator = <String, List<Row>>{};

  @override
  List<Row> rows(Read read, {bool Function(String line)? isRow}) => isRow == null
      ? _bySeparator[read.separator] ??= readCsv(text, separator: read.separator)
      : readCsv(text, separator: read.separator, isRow: isRow);

  @override
  (List<Row>, String) get withoutFormat {
    // The one that is in the most lines.
    final lines = text.split('\n');
    int uses(String s) => lines.where((l) => l.contains(s)).length;
    final separator = [',', ';', '\t', '|'].reduce((a, b) => uses(b) > uses(a) ? b : a);
    return (readCsv(text, separator: separator), separator);
  }

  @override
  bool get isCut => !text.endsWith('\n') && !text.endsWith('\r');
}

/// What Windows puts where Latin-1 has nothing to show, from 0x80 on.
const _windows = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ';

/// UTF-8 if the bytes allow it, Windows-1252 otherwise. Null if they aren't text at all.
String? decodeText(Uint8List bytes) {
  if (bytes.contains(0)) return null;
  try {
    // Also drops a byte order mark.
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes([
      for (final b in bytes) b >= 0x80 && b < 0xa0 ? _windows.codeUnitAt(b - 0x80) : b,
    ]);
  }
}

/// Every row of [text], blank ones included. A line ends at `\n`, `\r\n` or a `\r` alone.
///
/// Quotes only mean something around a whole cell. Any other is an ordinary character, so a stray
/// one can't swallow the lines below it. Neither can two, if [isRow] knows a line that starts a row.
List<Row> readCsv(String text, {String separator = ',', bool Function(String line)? isRow}) {
  final rows = <Row>[];
  var at = 0, line = 1;

  int lineBreak(int i) => switch (i < text.length ? text[i] : '') {
    '\r' => i + 1 < text.length && text[i + 1] == '\n' ? 2 : 1,
    '\n' => 1,
    _ => 0,
  };

  /// The cell starting at a quote, or null if no quote ends it.
  String? quoted() {
    final cell = StringBuffer();
    var i = at + 1, breaks = 0;
    while (true) {
      final next = text.indexOf('"', i);
      if (next < 0) return null;
      for (var j = i; j < next;) {
        final width = lineBreak(j);
        if (width > 0) breaks++;
        j += width > 0 ? width : 1;
      }
      cell.write(text.substring(i, next));
      i = next + 1;
      if (i >= text.length || text[i] != '"') break;
      cell.write('"');
      i++;
    }
    while (i < text.length && text[i] == ' ') {
      i++;
    }
    if (i < text.length && text[i] != separator && lineBreak(i) == 0) return null;
    if (breaks > 0 && isRow != null) {
      if (text.substring(at, i).split(RegExp(r'[\r\n]+')).skip(1).any(isRow)) return null;
    }
    at = i;
    line += breaks;
    return cell.toString();
  }

  /// Characters up to the next separator or line break.
  String plain() {
    final start = at;
    while (at < text.length && text[at] != separator && lineBreak(at) == 0) {
      at++;
    }
    return text.substring(start, at);
  }

  while (at < text.length) {
    final cells = <String>[], first = line;
    while (true) {
      final inQuotes = at < text.length && text[at] == '"' ? quoted() : null;
      cells.add((inQuotes ?? plain()).trim());
      if (at >= text.length || text[at] != separator) break;
      at++;
    }
    rows.add(Row(cells, first, line));
    at += lineBreak(at);
    line++;
  }
  return rows;
}
