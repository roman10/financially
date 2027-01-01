import 'dart:math';
import 'dart:typed_data';

import 'package:ledger/statement.dart';
import 'package:pdf_text/pdf_text.dart';

import 'format.dart';
import 'recognise.dart';
import 'row_lines.dart';
import 'rows.dart';
import 'scan.dart';
import 'values.dart';

/// A PDF, whose rows and cells follow from where its words are.
///
/// Outside a table, the pieces of a line with a clear gap between them are its cells. In a table,
/// each piece is in the column whose name it's below.
class PdfSource implements RowSource {
  PdfSource._(List<PdfPage> pages, this.password, this.scans)
    : _lines = [
        for (final (i, page) in pages.indexed)
          [for (final line in page.lines) _Line(i + 1, page, line)],
      ],
      _pictures = [
        for (final (i, page) in pages.indexed)
          if (page.words.isEmpty && !page.isBlank) i + 1,
      ];

  /// Tries each of [passwords] if it needs one. Throws [CantOpen].
  factory PdfSource.open(Uint8List bytes, {Iterable<String> passwords = const []}) {
    final (found, password) = _opened(bytes, passwords);
    final (:pages, :scans, :canRead) = withScans(bytes, found, password: password);
    if (pages.any((page) => page.words.length > _mostWords)) {
      throw const CantOpen(
        'This PDF has far more on one page than a bank’s statement would, so it wasn’t read.',
      );
    }
    if (pages.every((page) => page.words.length < fewestWords)) {
      throw CantOpen(
        canRead
            ? 'No text could be made out in this PDF. If it is a scan, scan it again, upright and '
                  'sharper. If your bank also has this as CSV or Excel, import that.'
            : 'This PDF is a scan, and scans can’t be read on this device. Import it on another one, or '
                  'as CSV or Excel if your bank has that.',
      );
    }
    return PdfSource._(pages, password, scans);
  }

  static (List<PdfPage>, String?) _opened(Uint8List bytes, Iterable<String> passwords) {
    for (final password in [null, ...passwords]) {
      try {
        return (readPdf(bytes, password: password), password);
      } on PdfUnreadable catch (e) {
        switch (e.problem) {
          case PdfProblem.needsPassword:
            continue;
          case PdfProblem.unknownLock:
            throw const CantOpen(
              'This PDF is protected in a way that can’t be read here. Open it, save a copy '
              'without that, and import the copy.',
            );
          case PdfProblem.damaged:
            throw const CantOpen('This PDF is damaged. Download it again.');
        }
      }
    }
    throw const CantOpen(
      'This PDF needs a password. Open it, save a copy without one, and import that.',
      needsPassword: true,
    );
  }

  /// The one that opened it. Null if it needs none.
  final String? password;

  /// The pages whose words were read from a picture of them, counted from 1.
  final List<int> scans;

  /// On one page. Finding the lines among many more, such as on a map, would take minutes.
  static const _mostWords = 5000;

  /// Of each page.
  final List<List<_Line>> _lines;
  final List<int> _pictures;

  late final List<Row> _pieces = [
    for (final (i, line) in _lines.expand((page) => page).indexed) line.inPieces(i + 1),
  ];

  /// Null if the names of the columns that [format] looks for aren't on any page.
  Recognised? fit(Format format) {
    final lines = <TableLine>[], fit = _fit(format, seen: lines);
    if (fit == null || format.pdfCentred) return fit;
    final joined = linesOfRows(lines);
    return joined.isEmpty ? fit : _fit(format, joined: joined);
  }

  /// Each of the lines [joined], by their numbers, is in one row with the one above it. Those of the
  /// tables with rows are added to [seen].
  Recognised? _fit(Format format, {Set<int> joined = const {}, List<TableLine>? seen}) {
    final parts = <Part>[], holdings = <Part>[];
    final Format(:match, pdfHeaderLines: headerLines, holdings: holding) = format;
    var above = <Row>[], number = 0;
    // A letter of a name can be read wrong in a scan. That is only made up for if the names are right
    // on another page, so that the file fits the same formats as without it.
    late final isKnown = _lines
        .expand((page) => page)
        .any((line) => line.namesOf(match.header) != null);
    for (final page in _lines) {
      List<Box>? columns;
      Row? header;
      _Line? before;
      var table = <Row>[], beside = <Row>[], isHoldings = false;
      void end({required bool isThere}) {
        (isHoldings ? holdings : parts).add(Part(above, header, table, hasEnd: isThere));
        (above, table, beside, columns) = (beside, [], [], null);
      }

      for (var i = 0; i < page.length; i++) {
        var line = page[i], row = _pieces[number++];
        final exact = headerLines > 1 || format.pdfCloseColumns
            ? _Line.namesAcross(
                page.skip(i),
                match.header,
                most: headerLines,
                areClose: format.pdfCloseColumns,
              )
            : line.namesOf(match.header, orMore: format.pdfBeside);
        final own =
            exact ??
            (scans.contains(line.page) && headerLines == 1 && isKnown
                ? line.nearlyNamesOf(match.header)
                : null);
        final found =
            own ??
            switch (holding) {
              null => null,
              Holdings(headerLines: 1, :final header) => line.namesOf(header),
              Holdings(:final headerLines, :final header) => _Line.namesAcross(
                page.skip(i),
                header,
                most: headerLines,
              ),
            };
        final names = found?.boxes;
        if (names != null && columns != null) end(isThere: true);
        final right = (names ?? columns)?.last.right;
        if (format.pdfBeside && right != null && line.isUpright) {
          final (inside, outside) = line.cutAt(right);
          if (outside != null) beside.add(outside.inPieces(number));
          if (inside == null) continue;
          (line, row) = (inside, inside.inPieces(number));
        }
        if (names != null) {
          columns = names;
          before = null;
          isHoldings = own == null;
          header = Row(found!.names, number, number, row.places);
          final more = found.lines - 1;
          i += more;
          number += more;
          // The names go on for as many lines as each investment has. They can say of which day it is.
          for (var left = isHoldings ? holding!.lines - 1 : 0; left > 0; left--) {
            if (++i < page.length) beside.add(_pieces[number++]);
          }
        } else if (columns == null || !line.isUpright) {
          above.add(row);
        } else if (format.pdfEnd!.hasMatch(row.joined(format.read.separator))) {
          end(isThere: true);
          above.add(row);
        } else {
          final cells =
              (format.pdfCloseColumns && !isHoldings
                  ? line.rowBelow(columns!, number, format)
                  : null) ??
              line.below(columns!, number);
          if (seen != null && !isHoldings) {
            seen.add(line.inTable(number, cells, format, below: before));
            before = line;
          }
          if (joined.contains(number) && table.isNotEmpty) {
            table.last = _joined(table.last, cells);
            continue;
          }
          if (format.pdfCentred &&
              table.isNotEmpty &&
              (isHoldings ? line.isNear(page[i - 1]) : line.isBeside(page[i - 1]))) {
            table.last = _joined(table.last, cells);
            continue;
          }
          table.add(cells);
          // What comes after it can be the start of another account.
          final last = isHoldings || format.rows.balancesLookAlike
              ? null
              : format.rows.closingBalance;
          if (last?.hasMatch(singleSpaced(cells.joined(format.read.separator))) ?? false) {
            end(isThere: true);
          }
        }
      }
      if (columns != null) end(isThere: format.pdfEndsWithPage);
    }
    if (parts.isEmpty && holdings.isEmpty) return null;
    final fit = Recognised(format, parts, holdings: holdings, below: above, pictures: _pictures);
    final needed = match.contains;
    return needed == null ||
            fit.outside.any((row) => needed.hasMatch(row.joined(format.read.separator)))
        ? fit
        : null;
  }

  /// Two lines of one row.
  static Row _joined(Row a, Row b) => Row(
    [for (final (i, cell) in a.cells.indexed) '$cell ${b[i]}'.trim()],
    a.line,
    b.endLine,
    [...a.places, ...b.places],
  );

  @override
  List<Row> rows(Read read, {bool Function(String line)? isRow}) => _pieces;

  @override
  (List<Row>, String?) get withoutFormat => (_pieces, null);

  @override
  bool get isCut => false;
}

/// Where the names of the columns are, which of its names each has here, and how many lines they take.
typedef _Header = ({List<Box> boxes, List<String> names, int lines});

class _Line {
  _Line(this.page, this._on, this._line);

  /// Counted from 1.
  final int page;
  final PdfPage _on;
  final PdfLine _line;

  /// Text up the margin is never part of a table.
  bool get isUpright => _line.words.first.isUpright;

  late final List<PdfLine> _apart = _split();

  List<PdfLine> get _words => [
    for (final word in _line.words) PdfLine([word]),
  ];

  /// The words, split where there is more room between two than a space takes. A space is about a
  /// third as wide as letters are high, or twice that in a line that is stretched.
  List<PdfLine> _split() {
    final pieces = [
      [_line.words.first],
    ];
    for (final word in _line.words.skip(1)) {
      final last = pieces.last.last.box;
      final isApart = word.box.left - last.right > min(word.box.height, last.height) * 0.75;
      isApart ? pieces.add([word]) : pieces.last.add(word);
    }
    return [for (final words in pieces) PdfLine(words)];
  }

  Row inPieces(int number) =>
      Row([for (final piece in _apart) piece.text], number, number, [_place]);

  /// The pieces that start before [x], and those that start after it.
  (_Line?, _Line?) cutAt(double x) {
    _Line? of(Iterable<PdfLine> pieces) => pieces.isEmpty
        ? null
        : _Line(page, _on, PdfLine([for (final piece in pieces) ...piece.words]));
    return (
      of(_apart.where((piece) => piece.box.left < x)),
      of(_apart.where((piece) => piece.box.left >= x)),
    );
  }

  /// Whether this line starts before the one [above] it ends. Then both are in one row of a table.
  bool isBeside(_Line above) =>
      above.isUpright && _line.box.top < above._line.box.bottom - _line.box.height * 0.2;

  /// Whether there is less than a line between this one and the one [above] it.
  bool isNear(_Line above) =>
      above.isUpright && _line.box.top < above._line.box.bottom + _line.box.height;

  /// This line of a table with rows. [below] is the one above it, or null if it is the first.
  TableLine inTable(int number, Row cells, Format format, {_Line? below}) => (
    number: number,
    top: _line.box.top,
    bottom: _line.box.bottom,
    room: below == null ? null : _line.box.top - below._line.box.bottom,
    hasDay: format.read.day.parse(cells[format.columns.day], near: anyDay) != null,
    isApart: _isApart(cells, format),
  );

  /// Whether [format] looks for something in a line like [cells] that isn't about a row, such as the
  /// number of an account or a balance.
  static bool _isApart(Row cells, Format format) {
    final Format(:find, :rows, :accounts, :read) = format;
    final line = cells.joined(read.separator);
    // Outside a table each fact is looked for in the same way, but without the empty cells.
    final pieces = Row([...cells.cells.where((cell) => cell.isNotEmpty)], 0, 0);
    final all = {singleSpaced(line), singleSpaced(pieces.joined(read.separator))};
    return [
      find.account,
      find.currency,
      rows.openingBalance,
      rows.closingBalance,
      ...rows.skip,
      ...rows.pending,
      ...rows.oldUnits,
      for (final kind in accounts) kind.above,
    ].nonNulls.any((pattern) => all.any(pattern.hasMatch));
  }

  /// Where each of [names] is, if they are the whole line, or with [orMore] the start of it. Each can
  /// be written in several ways. The first can be empty, for a column without a name. A later one can
  /// be, for a column that isn't there.
  _Header? namesOf(List<List<String>> names, {bool orMore = false}) {
    if (names.isEmpty) return null;
    final boxes = <Box>[], here = <String>[], starts = <int>[], line = StringBuffer();
    final keys = [for (final word in _line.words) columnKey(word.text)];
    for (final key in keys) {
      starts.add(line.length);
      line.write(key);
    }
    final all = '$line';
    // Where the letter at [at] starts or ends. Two names can be so close that they are one word.
    double edge(int at, {required bool isEnd}) {
      final word = starts.lastIndexWhere((start) => isEnd ? start < at : start <= at);
      final box = _line.words[word].box, part = at - starts[word], length = keys[word].length;
      if (part == 0) return box.left;
      return part == length ? box.right : box.left + box.width * part / length;
    }

    var next = 0;
    for (final written in names) {
      // One can be the start of another, such as “Balance” and “Balance (SGD)”.
      final fits = written.where((name) => all.startsWith(columnKey(name), next));
      if (fits.isEmpty) return null;
      final name = fits.reduce((a, b) => columnKey(b).length > columnKey(a).length ? b : a);
      final Box(:left, :top, :bottom) = _line.box;
      final end = next + columnKey(name).length;
      if (end > next) {
        boxes.add(Box(edge(next, isEnd: false), top, edge(end, isEnd: true), bottom));
      } else if (boxes.isEmpty) {
        boxes.add(Box(0, top, left, bottom));
      } else {
        // It takes no room, so nothing is below it.
        final at = edge(next, isEnd: false);
        boxes.add(Box(at, top, at, bottom));
      }
      here.add(name);
      next = end;
    }
    final isAll = next == all.length;
    return isAll ||
            orMore && _apart.any((piece) => starts[_line.words.indexOf(piece.words.first)] == next)
        ? (boxes: boxes, names: here, lines: 1)
        : null;
  }

  /// The same for names of which a few letters were read wrong. They have to be the whole line, and
  /// have as many words as they should.
  _Header? nearlyNamesOf(List<List<String>> names) {
    final words = _line.words, boxes = <Box>[], here = <String>[];
    var next = 0, wrong = 0, all = 0;
    for (final written in names) {
      (String, int, int)? best;
      for (final name in written) {
        final count = name.split(' ').length, key = columnKey(name);
        if (name.isEmpty || next + count > words.length) continue;
        final said = words.skip(next).take(count).map((word) => columnKey(word.text)).join();
        final far = _lettersApart(said, key);
        if (far * 3 <= key.length && far < (best?.$3 ?? key.length)) best = (name, count, far);
      }
      if (best == null) return null;
      final (name, count, far) = best;
      boxes.add(words.skip(next).take(count).map((word) => word.box).reduce((a, b) => a.join(b)));
      here.add(name);
      next += count;
      wrong += far;
      all += columnKey(name).length;
    }
    return next == words.length && wrong * 6 <= all ? (boxes: boxes, names: here, lines: 1) : null;
  }

  /// How many letters have to be changed, added or taken away to get from [a] to [b].
  static int _lettersApart(String a, String b) {
    var row = [for (var i = 0; i <= b.length; i++) i];
    for (var i = 1; i <= a.length; i++) {
      final below = [i];
      for (var j = 1; j <= b.length; j++) {
        final isSame = a[i - 1] == b[j - 1];
        below.add(min(row[j - 1] + (isSame ? 0 : 1), min(row[j], below[j - 1]) + 1));
      }
      row = below;
    }
    return row.last;
  }

  /// The same for names that are spread over up to [most] of the first of [lines], each below its
  /// start. If they [areClose], two of them can have as little room between them as two words.
  static _Header? namesAcross(
    Iterable<_Line> lines,
    List<List<String>> names, {
    required int most,
    bool areClose = false,
  }) {
    if (names.isEmpty) return null;
    for (var count = most; count > 0; count--) {
      final here = lines.take(count).toList();
      if (here.length < count) continue;
      if (_across(here, names, areClose: areClose) case final found?) return found;
    }
    return null;
  }

  static _Header? _across(List<_Line> lines, List<List<String>> names, {required bool areClose}) {
    final columns = <(Box, String)>[];
    for (final piece in lines.expand((line) => areClose ? line._words : line._apart)) {
      var (box, name) = (piece.box, columnKey(piece.text));
      // It can close the gap between two that were apart so far.
      for (final other
          in columns.where((c) => c.$1.left < box.right && c.$1.right > box.left).toList()) {
        columns.remove(other);
        (box, name) = (box.join(other.$1), '${other.$2}$name');
      }
      columns.add((box, name));
    }
    columns.sort((a, b) => a.$1.left.compareTo(b.$1.left));
    final boxes = <Box>[], here = <String>[];
    var next = 0;
    for (final written in names) {
      final column = columns.elementAtOrNull(next);
      // Words that are apart from each other can be one name.
      var end = next, key = '';
      String? name;
      while (name == null && end < columns.length && (areClose || end == next)) {
        key += columns[end++].$2;
        name = written.where((name) => columnKey(name) == key).firstOrNull;
      }
      if (name != null) {
        boxes.add(column!.$1.join(columns[end - 1].$1));
        next = end;
      } else if (written.contains('')) {
        final Box(:left, :top, :right, :bottom) = column?.$1 ?? columns.last.$1;
        final at = column == null ? right : left;
        boxes.add(Box(boxes.isEmpty ? 0 : at, top, at, bottom));
      } else {
        return null;
      }
      here.add(name ?? '');
    }
    return next == columns.length ? (boxes: boxes, names: here, lines: lines.length) : null;
  }

  /// The first line of a row, where each word is in the column whose name it's below. Null if there
  /// is no day where [format] expects one, because the words of a heading aren't cells.
  Row? rowBelow(List<Box> columns, int number, Format format) {
    // A sign beside the day, such as one that leads to a note, or a mark on the paper of a scan.
    final isMark = RegExp(r'^[^\p{L}\p{N}]+$', unicode: true);
    final row = below(
      columns,
      number,
      pieces: [
        for (final piece in _words)
          if (!isMark.hasMatch(piece.text) || _columnOf(piece.box, columns) != format.columns.day)
            piece,
      ],
    );
    return format.read.day.parse(row[format.columns.day], near: anyDay) == null ? null : row;
  }

  Row below(List<Box> columns, int number, {List<PdfLine>? pieces}) {
    final cells = List.filled(columns.length, ''), likely = List.filled(columns.length, '');
    for (final piece in pieces ?? _apart) {
      final at = _columnOf(piece.box, columns);
      cells[at] = '${cells[at]} ${piece.text}'.trim();
      likely[at] = '${likely[at]} ${piece.likely}'.trim();
    }
    final isKnown = cells.indexed.every((cell) => cell.$2 == likely[cell.$1]);
    return Row(cells, number, number, [_place], isKnown ? null : likely);
  }

  /// The column whose name [piece] is below the most. A name can be shorter than what is below it,
  /// so if it's below none, it belongs to the last one that starts before it.
  static int _columnOf(Box piece, List<Box> columns) {
    var best = 0, most = 0.0;
    for (final (i, name) in columns.indexed) {
      final shared = min(piece.right, name.right) - max(piece.left, name.left);
      if (shared > most) (best, most) = (i, shared);
    }
    return most > 0 ? best : max(0, columns.lastIndexWhere((name) => name.left <= piece.left));
  }

  late final PagePlace _place = _placeOf(_line.box);

  PagePlace _placeOf(Box box) {
    // Six decimals are a thousandth of a point.
    double part(double value, double size) =>
        double.parse((value / size).clamp(0.0, 1.0).toStringAsFixed(6));
    final shown = _on.shown(box);
    return PagePlace(
      page: page,
      left: part(shown.left, _on.width),
      top: part(shown.top, _on.height),
      right: part(shown.right, _on.width),
      bottom: part(shown.bottom, _on.height),
      text: _on.read(box),
    );
  }
}
