import 'dart:typed_data';

import '../rows.dart';
import '../xls/data.dart';
import '../xls/number_format.dart';
import '../xls/workbook.dart';
import 'xml.dart';
import 'zip.dart';

const _noResults = CantOpen(
  'This Excel file has formulas without what they come to. Open it in a spreadsheet app, save it as '
  'CSV, and import that.',
);
const _elsewhere = CantOpen(
  'Some of this Excel file is in another file, so not all of it can be read. $asCsv',
);

/// Reads an Excel file as it is from Excel 2007 on ([ECMA-376]): XML files in a ZIP file. It gives the
/// same as [readXls] does for a file with the same cells.
///
/// Null if [bytes] are a ZIP file with something else in it. Throws [CantOpen] if all of it can't be
/// read.
Sheet? readXlsx(Uint8List bytes) {
  final zip = ZipFile(bytes);
  if (zip.names.contains('xl/workbook.bin')) throw _binary;
  final book = _linksFrom(zip, '').values.where((link) => link.isA('officeDocument')).firstOrNull;
  if (book == null || !zip.names.contains('xl/workbook.xml') && !book.path.contains('workbook')) {
    return null;
  }
  return _Workbook(zip, book.path).read();
}

const _binary = CantOpen('This Excel file is of a kind that can’t be read. $asCsv');

/// Where a part of the file says that another part is.
class _Link {
  const _Link(this.kind, this.path, {required this.isElsewhere});

  /// A web address, of which only the last word matters.
  final String kind, path;

  /// Whether it's another file or a website. Nothing is ever fetched.
  final bool isElsewhere;

  bool isA(String word) => kind.endsWith('/$word');
}

/// What the part at [path] refers to, by id. An empty [path] is the whole file.
Map<String, _Link> _linksFrom(ZipFile zip, String path) {
  final cut = path.lastIndexOf('/') + 1, folder = path.substring(0, cut);
  final bytes = zip.file('${folder}_rels/${path.substring(cut)}.rels');
  final links = <String, _Link>{};
  if (bytes == null) return links;
  for (final xml = XmlReader(bytes); xml.next();) {
    if (!xml.isStart || xml.name != 'Relationship') continue;
    final target = xml['Target'] ?? '';
    links[xml['Id'] ?? ''] = _Link(
      xml['Type'] ?? '',
      Uri(path: '/$folder').resolveUri(Uri(path: target)).path.replaceFirst(RegExp('^/+'), ''),
      isElsewhere: xml['TargetMode'] == 'External',
    );
  }
  return links;
}

class _Workbook {
  _Workbook(this.zip, this.path);
  final ZipFile zip;
  final String path;
  bool _from1904 = false;
  List<String> _shared = const [];

  /// How each style shows a number.
  var _styles = [NumberFormat('General')];

  Sheet read() {
    final links = _linksFrom(zip, path);
    final sheets = <(String, _Link)>[];
    for (final xml = XmlReader(zip.file(path) ?? (throw damaged)); xml.next();) {
      if (!xml.isStart) continue;
      if (xml.name == 'workbookPr') _from1904 = _isTrue(xml['date1904']);
      if (xml.name == 'sheet') {
        sheets.add((xml['name'] ?? '', links[xml['id']] ?? (throw damaged)));
      }
    }
    if (_part(links, 'sharedStrings') case final part?) _shared = _texts(part);
    if (_part(links, 'styles') case final part?) _styles = _formats(part);
    final found = <NamedSheet>[];
    // The others are charts and programs.
    for (final (name, link) in sheets.where((sheet) => sheet.$2.isA('worksheet'))) {
      final cells = _cells(_have(link));
      if (!cells.isEmpty) found.add((name, cells.inOrder()));
    }
    return Sheet(found);
  }

  Uint8List? _part(Map<String, _Link> links, String kind) {
    final link = links.values.where((link) => link.isA(kind)).firstOrNull;
    return link == null ? null : _have(link);
  }

  Uint8List _have(_Link link) =>
      link.isElsewhere ? throw _elsewhere : zip.file(link.path) ?? (throw damaged);

  static bool _isTrue(String? value) => value == '1' || value == 'true';

  static List<String> _texts(Uint8List bytes) {
    final all = <String>[];
    final xml = XmlReader(bytes);
    while (xml.next()) {
      if (xml.isStart && xml.name == 'si') all.add(_textIn(xml));
    }
    return all;
  }

  /// The text up to the end of the tag that [xml] is at. How to pronounce it isn't part of it.
  static String _textIn(XmlReader xml) {
    final depth = xml.path.length, text = StringBuffer();
    while (xml.next() && xml.path.length >= depth) {
      if (xml.name == null && xml.path.last == 't' && !xml.path.contains('rPh')) {
        text.write(xml.text);
      }
    }
    return _trimmed('$text');
  }

  /// A character that XML can't have is written as `_x000D_`.
  static final _escape = RegExp('_x([0-9A-Fa-f]{4})_');
  static String _trimmed(String text) => text
      .replaceAllMapped(_escape, (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
      .replaceAll('\x00', ' ')
      .trim();

  static List<NumberFormat> _formats(Uint8List bytes) {
    final codes = <int, String>{}, styles = <NumberFormat>[];
    for (final xml = XmlReader(bytes); xml.next();) {
      if (!xml.isStart) continue;
      final number = int.tryParse(xml['numFmtId'] ?? '0') ?? (throw damaged);
      if (xml.name == 'numFmt') codes[number] = xml['formatCode'] ?? '';
      if (xml.name == 'xf' && xml.path.contains('cellXfs')) {
        // Some programs name the usual format again, but leave it empty.
        final code = codes[number] ?? '';
        styles.add(NumberFormat(code.isEmpty ? NumberFormat.known(number) : code));
      }
    }
    return styles;
  }

  Cells _cells(Uint8List bytes) {
    final cells = Cells();
    var row = -1, column = -1;
    for (final xml = XmlReader(bytes); xml.next();) {
      if (!xml.isStart) continue;
      if (xml.name == 'row') {
        // Without a number, it comes after the one before it.
        row = switch (xml['r']) {
          final number? => (int.tryParse(number) ?? 0) - 1,
          _ => row + 1,
        };
        column = -1;
        // Excel has no more than these.
        if (row < 0 || row >= 1 << 20) throw damaged;
      } else if (xml.name == 'c' && xml.path.contains('sheetData')) {
        column = switch (xml['r']) {
          final place? => _columnOf(place, row),
          _ => column + 1,
        };
        final cell = _cell(xml);
        if (cell == null) continue;
        if (column >= Cells.mostColumns) throw tooMuch;
        cells.put(row, column, cell);
      }
    }
    return cells;
  }

  static final _place = RegExp(r'^([A-Z]{1,3})([0-9]+)$');

  static int _columnOf(String place, int row) {
    final match = _place.firstMatch(place);
    if (match == null || int.tryParse(match[2]!) != row + 1) throw damaged;
    return match[1]!.codeUnits.fold(0, (sum, letter) => sum * 26 + letter - 64) - 1;
  }

  /// What the cell that [xml] is at holds. Null for nothing.
  Object? _cell(XmlReader xml) {
    final kind = xml['t'] ?? 'n', style = int.tryParse(xml['s'] ?? '0') ?? -1;
    final depth = xml.path.length, value = StringBuffer();
    String? inside;
    var isFormula = false;
    while (xml.next() && xml.path.length >= depth) {
      if (xml.isStart && xml.name == 'is') inside = _textIn(xml);
      if (xml.isStart && xml.name == 'f') isFormula = true;
      if (xml.name == null && xml.path.last == 'v') value.write(xml.text);
    }
    if (kind == 'inlineStr') return inside;
    final text = '$value';
    // An empty text is a result too.
    if (text.isEmpty) return isFormula && kind != 'str' ? throw _noResults : null;
    switch (kind) {
      case 's':
        final number = int.tryParse(text) ?? -1;
        return number >= 0 && number < _shared.length ? _shared[number] : throw damaged;
      case 'str' || 'e':
        return _trimmed(text);
      case 'b':
        return _isTrue(text) ? 'TRUE' : 'FALSE';
      case 'd':
        final day = RegExp(r'^\d{4}-\d\d-\d\d(?=$|T00:00:00(?:\.0+)?Z?$)').stringMatch(text);
        return day == null ? text : DateTime.tryParse('${day}T00:00:00Z') ?? text;
      case 'n':
        final number = double.tryParse(text);
        if (number == null || style < 0 || style >= _styles.length) throw damaged;
        return _styles[style].show(number, from1904: _from1904);
      default:
        throw damaged;
    }
  }
}
