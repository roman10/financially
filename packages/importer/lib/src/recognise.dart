import 'package:ledger/statement.dart';

import 'format.dart';
import 'pdf.dart';
import 'rows.dart';
import 'unknown_file.dart';
import 'values.dart';
import 'xls/workbook.dart';

/// No format, or more than one, can read a file.
class NotRecognised implements Exception {
  const NotRecognised(
    this.name,
    this.reasons, {
    this.isUnknown = false,
    this.isLikeStatement = true,
    this.needsPassword = false,
    this.lines = const [],
  });

  /// The name of the file.
  final String name;

  /// Plain sentences.
  final List<String> reasons;

  /// Whether no format fits it, and nothing else is wrong with it.
  final bool isUnknown;

  /// Whether it could be a statement of a bank. Only told of one that [isUnknown].
  final bool isLikeStatement;

  /// Whether none of the passwords that were tried opens it.
  final bool needsPassword;

  /// Those of a PDF that [isUnknown], with one space between cells.
  final List<String> lines;

  /// The first [lines], because they mostly say which bank it is from.
  List<String> get top => [...lines.take(_topLines)];

  @override
  String toString() => '$name: ${reasons.join(' ')}';
}

/// A file with the one format that fits it.
class Recognised {
  const Recognised(
    this.format,
    this.parts, {
    this.holdings = const [],
    this.below = const [],
    this.pictures = const [],
  });
  final Format format;

  /// One for each table. Only a PDF can have several, or none if it has [holdings].
  final List<Part> parts;

  /// The tables of a PDF with what each account holds.
  final List<Part> holdings;

  /// The lines below the last table.
  final List<Row> below;

  /// The pages of a PDF that have something on them, but no text.
  final List<int> pictures;

  /// Every line that isn't in a table.
  Iterable<Row> get outside => holdings.isEmpty
      ? parts.expand((part) => part.above).followedBy(below)
      : ([
          for (final part in [...parts, ...holdings]) ...part.above,
          ...below,
        ]..sort((a, b) => a.line.compareTo(b.line)));

  Iterable<Row> get table => parts.expand((part) => part.table);
}

/// A table with the lines above it, down from the end of the table before.
class Part {
  const Part(this.above, this.header, this.table, {this.hasEnd = true, this.elsewhere = const []});
  final List<Row> above;

  /// The rows of the other sheets of an Excel file.
  final List<Row> elsewhere;

  /// Null if the file has none.
  final Row? header;
  final List<Row> table;

  /// False if the table should have been followed by a line that isn't there.
  final bool hasEnd;
}

/// For telling whether something is a day, whatever its year. It's near one of every kind.
final anyDay = Day(2000, 2, 29);

/// How far down the header of a table is looked for.
const _headerWithin = 60;

/// How many lines are at the top of a statement, before those with what was paid to whom.
const _topLines = 12;

/// Finds the only format in [formats] that fits [source], or throws [NotRecognised].
Recognised recognise(String name, RowSource source, List<Format> all) {
  final sheets = <Format, Sheet>{
    if (source is Sheet)
      for (final format in all) format: ?source.forTable(format.match),
  };
  final formats = [
    for (final format in all)
      if ((format.pdfEnd != null) == (source is PdfSource) &&
          (source is Sheet ? sheets.containsKey(format) : format.match.isOneSheet))
        format,
  ];
  if (source is Sheet && formats.isEmpty) {
    if (source.refusal case CantOpen(:final reason)) throw NotRecognised(name, [reason]);
  }
  final fits = <Recognised>[];
  for (final format in formats) {
    final sheet = sheets[format];
    final fit = source is PdfSource
        ? source.fit(format)
        : _fit(
            format,
            (sheet ?? source).rows(format.read),
            elsewhere: sheet?.others(format.read) ?? const [],
          );
    if (fit != null) fits.add(fit);
  }
  if (fits.length == 1) {
    return source is PdfSource ? fits.single : _withStrayQuotes(fits.single, source);
  }
  if (fits.length > 1) {
    final ids = [for (final f in fits) f.format.id];
    throw NotRecognised(name, [
      'More than one format fits this file: ${ids.join(', ')}.',
      'To use a format of your own in place of a built-in one, give it the same id.',
    ]);
  }
  final (lines, separator) = source.withoutFormat;
  final rows = lines.where((r) => !r.isBlank).toList();
  if (rows.isEmpty) throw NotRecognised(name, const ['The file is empty.']);
  final closest = _closest(formats, (format) => (sheets[format] ?? source).rows(format.read));
  if (source is PdfSource) {
    // Folders are full of PDFs that aren't statements, so this is short.
    throw NotRecognised(
      name,
      ['No format fits this PDF.', ...?closest],
      isUnknown: true,
      // A bill or a letter has a day and an amount too.
      isLikeStatement: closest != null || isLikeStatement(rows, least: 3),
      lines: [for (final row in rows) row.cells.join(' ')],
    );
  }
  throw NotRecognised(
    name,
    ['No format fits this file.', ...closest ?? _lookedAt(rows, separator)],
    isUnknown: true,
    isLikeStatement: closest != null || isLikeStatement(rows),
  );
}

/// [fit], but where a quote that opens in one row and closes in a later one had made them one cell,
/// quotes are ordinary characters.
Recognised _withStrayQuotes(Recognised fit, RowSource source) {
  if (!fit.outside.followedBy(fit.table).any((row) => row.endLine > row.line)) return fit;
  final Format(columns: Columns(:day), read: Read(day: days, :separator)) = fit.format;
  bool isRow(String line) {
    final cells = line.split(separator);
    return cells.length > day + 1 &&
        days.parse(cells[day].replaceAll('"', ''), near: anyDay) != null;
  }

  return _fit(fit.format, source.rows(fit.format.read, isRow: isRow)) ?? fit;
}

Recognised? _fit(Format format, List<Row> rows, {List<Row> elsewhere = const []}) {
  final match = format.match, separator = format.read.separator;
  if (match.shape.isNotEmpty) {
    final filled = rows.where((r) => !r.isBlank).toList();
    if (filled.isEmpty || !hasShape(filled.first, match.shape)) return null;
    // A few odd rows don't change what the file is. They are reported when it's read.
    final odd = filled.where((r) => !hasShape(r, match.shape)).length;
    if (odd * 10 > filled.length) return null;
    final table = switch (format.split) {
      final split? => [for (final row in rows) hasShape(row, match.shape) ? _cut(row, split) : row],
      null => rows,
    };
    return Recognised(format, [Part(const [], null, table)]);
  }
  final at = rows.take(_headerWithin).toList().indexWhere((r) => isHeader(r, match));
  if (at < 0) return null;
  final above = rows.sublist(0, at);
  if (match.contains case final needed?) {
    final outside = above.followedBy(elsewhere);
    if (!outside.any((row) => needed.hasMatch(row.joined(separator)))) return null;
  }
  return Recognised(format, [Part(above, rows[at], rows.sublist(at + 1), elsewhere: elsewhere)]);
}

/// Whether [row] is laid out as [shape] says, with [pieces] of a cell after it.
bool hasShape(Row row, List<RegExp> shape, {int pieces = 0}) =>
    row.cells.length == shape.length + pieces &&
    shape.indexed.every((p) => p.$2.hasMatch(singleSpaced(row[p.$1])));

/// [row] with the pieces of one of its cells as more cells. They are empty if the pattern doesn't fit.
Row _cut(Row row, ColumnSplit split) {
  final found = split.pattern.firstMatch(singleSpaced(row[split.column]));
  return Row(
    [...row.cells, for (var i = 1; i <= split.pieces; i++) found?[i]?.trim() ?? ''],
    row.line,
    row.endLine,
  );
}

/// Whether [row] has the columns [match] asks for, in the same order.
bool isHeader(Row row, Match match) {
  final names = _names(row);
  if (match.header.isEmpty || names.length < match.header.length) return false;
  if (names.length > match.header.length && !match.moreColumns) return false;
  return match.header.indexed.every((h) => _isNamed(names[h.$1], h.$2));
}

/// Whether a column with this [name] is the one that a format gives these [names].
bool _isNamed(String name, List<String> names) =>
    names.any((other) => columnKey(other) == columnKey(name));

/// The cells of a header. Blank ones at the end aren't columns.
List<String> _names(Row row) {
  var count = row.cells.length;
  while (count > 0 && row.cells[count - 1].isEmpty) {
    count--;
  }
  return row.cells.sublist(0, count);
}

/// How the file differs from the format whose header is most like something in it, if any is.
List<String>? _closest(List<Format> formats, List<Row> Function(Format) rowsFor) {
  // The row and format whose column names have the most in common.
  (Format, Row, double)? closest;
  final keys = <Row, Set<String>>{};
  for (final format in formats) {
    final wanted = [for (final names in format.match.header) names.map(columnKey).toSet()];
    if (wanted.isEmpty) continue;
    final rows = rowsFor(format);
    // The table of a PDF can start on any page.
    for (final row in format.pdfEnd != null ? rows : rows.take(_headerWithin)) {
      final found = keys[row] ??= _names(row).map(columnKey).toSet();
      final shared = wanted.where((names) => names.any(found.contains)).length;
      final likeness = shared / (wanted.length + found.length - shared);
      if (shared > 1 && likeness >= 0.5 && likeness > (closest?.$3 ?? 0)) {
        closest = (format, row, likeness);
      }
    }
  }
  return switch (closest) {
    (final format, final row, _) => [
      '${row.where} has these columns: ${_quoted(_names(row))}.',
      _difference(format, row),
    ],
    null => null,
  };
}

/// What the file has, so that a person can write a format for it or tell us.
List<String> _lookedAt(List<Row> rows, String? separator) {
  final header = rows.take(_headerWithin).where(_looksLikeHeader).firstOrNull;
  return [
    if (header != null)
      'Line ${header.line} looks like its header, with these columns: ${_quoted(_names(header))}.'
    else
      'No line in it looks like a header. Its first line, line ${rows.first.line}, has '
          '${_count(rows.first.cells.length, 'column')}.',
    if (separator != null && separator != ',') 'The columns seem to be separated by “$separator”.',
    'No known format is close to it.',
  ];
}

String _difference(Format format, Row row) {
  final match = format.match, names = _names(row);
  if (isHeader(row, match)) {
    return 'Format ${format.id} has the same columns, but it also needs “${match.contains?.pattern}” '
        'above the table, and that isn’t there.';
  }
  final missing = [
    for (final wanted in match.header)
      if (!names.any((name) => _isNamed(name, wanted))) wanted.first,
  ];
  final extra = names.where((name) => !match.header.any((wanted) => _isNamed(name, wanted)));
  return 'That is close to format ${format.id}, but ${[
    if (missing.isNotEmpty) '${_quoted(missing)} ${missing.length == 1 ? 'is' : 'are'} missing', //
    if (extra.isNotEmpty) '${_quoted(extra)} ${extra.length == 1 ? 'is' : 'are'} new', //
    if (missing.isEmpty && extra.isEmpty) 'the columns are in another order or repeated',
  ].join(' and ')}.';
}

/// At least three cells, mostly words, without a digit at the start of any.
bool _looksLikeHeader(Row row) {
  final names = _names(row);
  final words = names.where((n) => RegExp(r'^[^\d\s+-]*[A-Za-z]').hasMatch(n)).length;
  return names.length >= 3 &&
      words >= 3 &&
      words * 10 >= names.length * 7 &&
      !names.any((n) => n.startsWith(RegExp(r'[-+]?\d')));
}

String _quoted(Iterable<String> names) => names.map((n) => '“${singleSpaced(n)}”').join(', ');
String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
