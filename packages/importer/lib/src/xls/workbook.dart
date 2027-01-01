import 'dart:math';
import 'dart:typed_data';

import 'package:ledger/statement.dart';

import '../format.dart';
import '../rows.dart';
import 'compound_file.dart';
import 'data.dart';
import 'number_format.dart';

/// What to do with a file that can’t be read here.
const asCsv = 'Open it in a spreadsheet app, save it as CSV, and import that.';
const olderExcel = CantOpen('This Excel file is of an older kind that can’t be read. $asCsv');
const _locked = CantOpen('This Excel file is protected with a password. $asCsv');

/// A sheet with its name. Its rows are by number, counted from 0, in order. Each cell is text, a
/// [Numeral], or a [DateTime] for a day.
typedef NamedSheet = (String name, Map<int, List<Object>> cells);

/// The rows of an Excel file.
class Sheet implements RowSource {
  /// With every sheet that has something in it, in order.
  Sheet(List<NamedSheet> sheets) : this._(sheets, const []);
  Sheet._(this._sheets, this._others);

  /// Those that are read as if they were one below the other.
  final List<NamedSheet> _sheets;

  /// Those without the table, if a format says which one has it.
  final List<NamedSheet> _others;
  late final _hasDays = _sheets
      .followedBy(_others)
      .any((sheet) => sheet.$2.values.any((cells) => cells.any((cell) => cell is DateTime)));
  final _written = <(String, bool), List<Row>>{};

  /// Why a file isn't read if it has rows in more than one sheet and no format knows them. Null if
  /// it has only one.
  CantOpen? get refusal {
    final names = [for (final (name, _) in _sheets) '“$name”'];
    if (names.length < 2) return null;
    return CantOpen(
      'This Excel file has rows in more than one sheet: ${names.take(5).join(', ')}'
      '${names.length > 5 ? ' and more' : ''}. Save each one as CSV, and import those.',
    );
  }

  /// This file as a format with [match] reads it. Null if that isn't for a file with these sheets,
  /// because one of them would be left out or read as another.
  Sheet? forTable(Match match) {
    if (match.sheet case final wanted?) {
      final table = [..._sheets.where((sheet) => sheet.$1 == wanted)];
      return table.isEmpty || _sheets.length == 1
          ? null
          : Sheet._(table, [..._sheets.where((sheet) => sheet.$1 != wanted)]);
    }
    if (match.sheetAbove case final above?) {
      return _sheets.length == 2 && _sheets.first.$1 == above ? this : null;
    }
    return _sheets.length < 2 ? this : null;
  }

  /// The file itself says what is a day and what is a number, so both are written in the way that
  /// each format expects.
  @override
  List<Row> rows(Read read, {bool Function(String line)? isRow}) =>
      _written[(_hasDays ? read.day.pattern : '', read.numbers.decimalComma)] ??= _write(
        _sheets,
        read.day.write,
        decimalComma: read.numbers.decimalComma,
      );

  /// The rows of the sheets without the table.
  List<Row> others(Read read) =>
      _write(_others, read.day.write, decimalComma: read.numbers.decimalComma);

  @override
  (List<Row>, String?) get withoutFormat =>
      (_write(_sheets, (day) => day.iso, decimalComma: false), null);

  /// An Excel file that was cut off isn't opened in the first place.
  @override
  bool get isCut => false;

  static List<Row> _write(
    List<NamedSheet> sheets,
    String Function(Day) write, {
    required bool decimalComma,
  }) => [
    for (final (_, rows) in sheets)
      for (final MapEntry(key: row, value: cells) in rows.entries)
        Row([
          for (final cell in cells)
            switch (cell) {
              DateTime(:final year, :final month, :final day) => write(Day(year, month, day)),
              (:final String numeral) => decimalComma ? numeral.replaceFirst('.', ',') : numeral,
              _ => '$cell',
            },
        ], row + 1),
  ];
}

/// Reads an Excel file as it was from Excel 97 on ([MS-XLS], BIFF8). Newer ones are ZIP files.
///
/// Throws [CantOpen] if all of it can't be read.
Sheet readXls(Uint8List bytes) {
  final file = CompoundFile(bytes);
  final book = file.stream('Workbook');
  if (book != null) return _Workbook(Data(book)).read();
  if (file.stream('Book') != null) throw olderExcel;
  if (file.stream('EncryptedPackage') != null) throw _locked;
  throw const CantOpen('This isn’t an Excel file, but one from another Office app.');
}

/// The types of record that matter here.
abstract final class _Type {
  static const start = 0x809, end = 0x0a, goesOn = 0x3c;
  static const password = 0x2f, from1904 = 0x22, format = 0x41e, style = 0xe0;
  static const sheet = 0x85, sharedTexts = 0xfc;
  static const sharedText = 0xfd, text = 0x204, richText = 0xd6;
  static const number = 0x203, short = 0x27e, shorts = 0xbd, flag = 0x205;
  static const formula = 0x06, formulaText = 0x207;
}

/// Everything is in records, each with its type and length. First comes a part about the whole
/// file, and then one for each sheet.
class _Workbook {
  _Workbook(this.data);
  final Data data;

  /// The codes of number formats, by the number that styles know them by.
  final _codes = <int, String>{};

  /// For each style, the number of its format.
  final _styles = <int>[];
  final _formats = <int, NumberFormat>{};
  bool _from1904 = false;
  List<String> _shared = const [];
  final _sheets = <({int start, String name})>[];

  Sheet read() {
    var end = _readPart(0, _takeGlobal);
    final found = <NamedSheet>[];
    for (final (:start, :name) in _sheets..sort((a, b) => a.start.compareTo(b.start))) {
      // Two can't overlap. If many did, reading them all could take for ever.
      if (start < end) throw damaged;
      final cells = Cells();
      end = _readSheet(start, cells);
      if (!cells.isEmpty) found.add((name, cells.inOrder()));
    }
    return Sheet(found);
  }

  /// Gives [take] each record of the part at [start], with the records that carry it on. Leaves out
  /// parts inside it, such as charts. Returns where it ends.
  int _readPart(int start, void Function(int type, List<Data> record) take) {
    if (data.u16(start) != _Type.start) throw damaged;
    if (data.u16(start + 4) != 0x600) throw olderExcel;
    var at = start, depth = 0;
    do {
      final type = data.u16(at), record = <Data>[];
      do {
        final length = data.u16(at + 2);
        record.add(Data(data.slice(at + 4, length)));
        at += 4 + length;
      } while (at < data.length && data.u16(at) == _Type.goesOn);
      switch (type) {
        // Where a part of the file was lost, there are often zeros.
        case 0:
          throw damaged;
        case _Type.start:
          depth++;
        case _Type.end:
          depth--;
        default:
          if (depth == 1) take(type, record);
      }
    } while (depth > 0);
    return at;
  }

  void _takeGlobal(int type, List<Data> record) {
    final first = record.first;
    switch (type) {
      case _Type.password:
        throw _locked;
      case _Type.from1904:
        _from1904 = first.u16(0) != 0;
      case _Type.format:
        _codes[first.u16(0)] = _Texts(record, 2).next();
      case _Type.style:
        _styles.add(first.u16(2));
      case _Type.sheet:
        // The others are charts and programs.
        if (first.u8(5) == 0) {
          _sheets.add((start: first.u32(0), name: _Texts(record, 6).next(isShort: true)));
        }
      case _Type.sharedTexts:
        final texts = _Texts(record, 8), count = first.u32(4);
        _shared = [for (var i = 0; i < count && !texts.isDone; i++) texts.next()];
    }
  }

  int _readSheet(int start, Cells cells) {
    // A formula whose text is still to come, in a record of its own.
    (int, int)? waiting;
    final end = _readPart(start, (type, record) {
      final first = record.first;
      void put(Object cell) => cells.put(first.u16(0), first.u16(2), cell);
      switch (type) {
        case _Type.sharedText:
          final number = first.u32(6);
          put(number < _shared.length ? _shared[number] : throw damaged);
        case _Type.text || _Type.richText:
          put(_Texts(record, 6).next());
        case _Type.number:
          put(_shown(first.f64(6), first.u16(4)));
        case _Type.short:
          put(_shown(_fromShort(first.u32(6)), first.u16(4)));
        case _Type.shorts:
          final from = first.u16(2), to = first.u16(first.length - 2);
          if (first.length != 6 + 6 * (to - from + 1)) throw damaged;
          for (var column = from, at = 4; column <= to; column++, at += 6) {
            final value = _fromShort(first.u32(at + 2));
            cells.put(first.u16(0), column, _shown(value, first.u16(at)));
          }
        case _Type.flag:
          put(first.u8(7) == 0 ? _flag(first.u8(6)) : _error(first.u8(6)));
        case _Type.formula:
          if (waiting != null) throw damaged;
          // What it came to when the file was saved. The upper bytes say if that isn't a number.
          if (first.u16(12) != 0xffff) return put(_shown(first.f64(6), first.u16(4)));
          switch (first.u8(6)) {
            case 0:
              waiting = (first.u16(0), first.u16(2));
            case 1:
              put(_flag(first.u8(8)));
            case 2:
              put(_error(first.u8(8)));
          }
        case _Type.formulaText:
          if (waiting case (final row, final column)) {
            cells.put(row, column, _Texts(record, 0).next());
          }
          waiting = null;
      }
    });
    if (waiting != null) throw damaged;
    return end;
  }

  Object _shown(double value, int style) {
    if (style >= _styles.length) throw damaged;
    final number = _styles[style];
    final format = _formats[number] ??= NumberFormat(_codes[number] ?? NumberFormat.known(number));
    return format.show(value, from1904: _from1904);
  }

  /// A number in four bytes: a whole one, or the upper half of a [double]. Either can be in
  /// hundredths.
  static double _fromShort(int bits) {
    final value = bits & 2 != 0
        ? (bits.toSigned(32) >> 2).toDouble()
        : (ByteData(8)..setUint32(0, bits & 0xfffffffc)).getFloat64(0);
    return bits & 1 != 0 ? value / 100 : value;
  }

  static String _flag(int value) => value == 0 ? 'FALSE' : 'TRUE';
  static String _error(int code) => switch (code) {
    0x00 => '#NULL!',
    0x07 => '#DIV/0!',
    0x0f => '#VALUE!',
    0x17 => '#REF!',
    0x1d => '#NAME?',
    0x24 => '#NUM!',
    _ => '#N/A',
  };
}

/// Reads one text after another from a record and those that carry it on.
class _Texts {
  _Texts(this._record, this._at);
  final List<Data> _record;
  int _part = 0, _at;

  int get _left => _record[_part].length - _at;
  bool get isDone => _left <= 0 && _part + 1 == _record.length;

  /// Moves on by [count] and returns where that was.
  int _skip(int count) => (_at += count) - count;

  void _nextPart() {
    if (++_part == _record.length) throw damaged;
    _at = 0;
  }

  /// Trimmed. With [isShort], its length is in one byte.
  String next({bool isShort = false}) {
    if (_left == 0) _nextPart();
    final start = _record[_part];
    var count = isShort ? start.u8(_skip(1)) : start.u16(_skip(2));
    final flags = start.u8(_skip(1));
    // Fonts, and how to pronounce it. Both come after the text.
    var extra = flags & 8 != 0 ? start.u16(_skip(2)) * 4 : 0;
    if (flags & 4 != 0) extra += start.u32(_skip(4));
    var isWide = flags & 1 != 0;
    final text = StringBuffer();
    while (count > 0) {
      if (_left == 0) {
        // The rest says again how wide its characters are.
        _nextPart();
        isWide = _record[_part].u8(_skip(1)) & 1 != 0;
      }
      final width = isWide ? 2 : 1, fits = min(count, _left ~/ width);
      if (fits == 0) throw damaged;
      final part = Data(_record[_part].slice(_skip(fits * width), fits * width));
      text.write(
        String.fromCharCodes(
          isWide ? [for (var i = 0; i < part.length; i += 2) part.u16(i)] : part.bytes,
        ),
      );
      count -= fits;
    }
    while (extra > 0) {
      if (_left == 0) _nextPart();
      final part = min(extra, _left);
      _skip(part);
      extra -= part;
    }
    // Some programs fill up a text with zeros. No other kind of file could have one here.
    return '$text'.replaceAll('\x00', ' ').trim();
  }
}

/// The cells of one sheet that have something in them.
class Cells {
  /// An old Excel file has no more. No bank's table is wider.
  static const mostColumns = 256;

  final _rows = <int, List<Object>>{};
  int _width = 0, _characters = 0;

  bool get isEmpty => _rows.isEmpty;

  void put(int row, int column, Object cell) {
    if (cell == '') return;
    if (column >= mostColumns) throw damaged;
    final cells = _rows[row] ??= [];
    while (cells.length <= column) {
      cells.add('');
    }
    if (cell is String) _characters += cell.length;
    _width = max(_width, cells.length);
    // A small file can repeat a long text in every cell. The fullest old sheet has 65,536 rows.
    if (_characters + _rows.length * _width * 16 > 32000000) {
      throw const CantOpen(
        'This Excel file has far more in it than a bank’s file would. Save the part you need as '
        'CSV, and import that.',
      );
    }
    if (cells[column] != '' && cells[column] != cell) throw damaged;
    cells[column] = cell;
  }

  /// All rows equally long, as in a CSV file.
  Map<int, List<Object>> inOrder() => {
    for (final row in _rows.keys.toList()..sort())
      row: [..._rows[row]!, ...List.filled(_width - _rows[row]!.length, '')],
  };
}
