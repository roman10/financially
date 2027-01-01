/// Writes Excel files for tests as they are from Excel 2007 on, and damaged if a test wants that.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'xls_writer.dart' show ExcelError, Formula, Plain, Rich, Shown;

/// An Excel file with [rows] in its only sheet. A [DateTime] is a day.
Uint8List xlsx(List<List<Object?>> rows, {bool from1904 = false}) =>
    zip(parts({'Sheet1': rows}, from1904: from1904));

const _office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _package = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

/// The files in the ZIP file, by name.
Map<String, Object> parts(Map<String, List<List<Object?>>> sheets, {bool from1904 = false}) {
  final shared = <String>[], formats = <Object>[0];
  int style(Object format) {
    if (!formats.contains(format)) formats.add(format);
    return formats.indexOf(format);
  }

  String share(String xml) {
    shared.add('<si>$xml</si>');
    return '${shared.length - 1}';
  }

  String cell(Object it, String place) {
    String c(String value, {String? kind, Object format = 0}) =>
        '<c r="$place" s="${style(format)}"${kind == null ? '' : ' t="$kind"'}>$value</c>';
    return switch (it) {
      DateTime() => c(
        '<v>${it.difference(from1904 ? DateTime.utc(1904) : DateTime.utc(1899, 12, 30)).inDays}</v>',
        format: 14,
      ),
      bool() => c('<v>${it ? 1 : 0}</v>', kind: 'b'),
      num() => c('<v>$it</v>'),
      Shown(:final value, :final format) => c('<v>$value</v>', format: format),
      Plain(:final text) => c('<is>${_text(text)}</is>', kind: 'inlineStr'),
      Rich(:final text) => c(
        '<v>${share('<r><rPr><b/></rPr>${_text(text.substring(0, 4))}</r><r>'
        '${_text(text.substring(4))}</r><rPh sb="0" eb="4"><t>said so</t></rPh>')}</v>',
        kind: 's',
      ),
      ExcelError(:final code) => c('<v>${_errors[code]}</v>', kind: 'e'),
      Formula(:final result) => switch (result) {
        null => c('<f>A1</f><v></v>', kind: 'str'),
        String() => c('<f>A1</f><v>${_escaped(result)}</v>', kind: 'str'),
        bool() => c('<f>A1</f><v>${result ? 1 : 0}</v>', kind: 'b'),
        ExcelError(:final code) => c('<f>A1</f><v>${_errors[code]}</v>', kind: 'e'),
        _ => c('<f>A1</f><v>$result</v>'),
      },
      _ => c('<v>${share(_text('$it'))}</v>', kind: 's'),
    };
  }

  final pages = {
    for (final (i, rows) in sheets.values.indexed)
      'xl/worksheets/sheet${i + 1}.xml':
          '$_xml<worksheet xmlns="$_main"><sheetData>${[
            for (final (r, row) in rows.indexed) '<row r="${r + 1}">${[for (final (c, it) in row.indexed)
                if (it != null) cell(it, '${_letters(c)}${r + 1}')].join()}</row>',
          ].join()}</sheetData></worksheet>',
  };
  final own = [
    for (final format in formats)
      if (format is String) format,
  ];
  int code(Object format) => format is String ? 164 + own.indexOf(format) : format as int;
  return {
    '[Content_Types].xml': '$_xml<Types/>',
    '_rels/.rels': links({'rId1': ('officeDocument', 'xl/workbook.xml')}),
    'xl/workbook.xml':
        '$_xml<workbook xmlns="$_main" xmlns:r="$_office"><workbookPr date1904="${from1904 ? 1 : 0}"/>'
        '<sheets>${[for (final (i, name) in sheets.keys.indexed) '<sheet name="${_escaped(name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}</sheets></workbook>',
    'xl/_rels/workbook.xml.rels': links({
      for (var i = 1; i <= sheets.length; i++) 'rId$i': ('worksheet', 'worksheets/sheet$i.xml'),
      'rId98': ('styles', 'styles.xml'),
      'rId99': ('sharedStrings', '/xl/sharedStrings.xml'),
    }),
    'xl/styles.xml':
        '$_xml<styleSheet xmlns="$_main"><numFmts>${[for (final format in own) '<numFmt numFmtId="${code(format)}" formatCode="${_escaped(format)}"/>'].join()}</numFmts><cellStyleXfs><xf numFmtId="9"/></cellStyleXfs><cellXfs>${[for (final format in formats) '<xf numFmtId="${code(format)}"/>'].join()}</cellXfs></styleSheet>',
    'xl/sharedStrings.xml': '$_xml<sst xmlns="$_main">${shared.join()}</sst>',
    ...pages,
  };
}

const _xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _errors = {0x07: '#DIV/0!', 0x2a: '#N/A'};

/// Each id with what it is about and where that is.
String links(Map<String, (String, String)> links, {String mode = ''}) =>
    '$_xml<Relationships xmlns="$_package">${[for (final MapEntry(key: id, value: (kind, target)) in links.entries) '<Relationship Id="$id" Type="$_office/$kind" Target="$target"$mode/>'].join()}</Relationships>';

String _letters(int column) =>
    '${column < 26 ? '' : _letters(column ~/ 26 - 1)}${String.fromCharCode(65 + column % 26)}';

String _text(String text) => '<t xml:space="preserve">${_escaped(text)}</t>';

String _escaped(String text) =>
    const HtmlEscape(HtmlEscapeMode.attribute)
        .convert(text)
        .replaceAllMapped(RegExp('[\x00-\x08]'), (m) => '_x000${m[0]!.codeUnitAt(0)}_');

/// A ZIP file with [files], which are text or bytes. [sizes] is what it says about how large some
/// are, if that isn't true.
Uint8List zip(
  Map<String, Object> files, {
  bool isPacked = true,
  Map<String, int> sizes = const {},
}) {
  final all = BytesBuilder(), list = BytesBuilder();
  for (final MapEntry(key: name, value: file) in files.entries) {
    final bytes = file is String ? utf8.encode(file) : file as Uint8List;
    final packed = isPacked ? ZLibEncoder(raw: true).convert(bytes) : bytes;
    final path = utf8.encode(name), start = all.length;
    final about = [
      ..._u16(20), ..._u16(0x800), ..._u16(isPacked ? 8 : 0), ..._u32(0), ..._u32(_checksum(bytes)),
      ..._u32(packed.length), ..._u32(sizes[name] ?? bytes.length), ..._u16(path.length),
      ..._u16(0), //
    ];
    all.add([..._u32(0x04034b50), ...about, ...path, ...packed]);
    list.add([
      ..._u32(0x02014b50), ..._u16(20), ...about, ...List.filled(10, 0), ..._u32(start), ...path, //
    ]);
  }
  final at = all.length, count = _u16(files.length);
  return (all
        ..add(list.takeBytes())
        ..add([
          ..._u32(0x06054b50), ..._u32(0), ...count, ...count, ..._u32(all.length - at), //
          ..._u32(at), ..._u16(0),
        ]))
      .takeBytes();
}

int _checksum(List<int> bytes) {
  var sum = 0xffffffff;
  for (final byte in bytes) {
    sum ^= byte;
    for (var i = 0; i < 8; i++) {
      sum = sum & 1 != 0 ? 0xedb88320 ^ (sum >> 1) : sum >> 1;
    }
  }
  return sum ^ 0xffffffff;
}

List<int> _u16(int value) => [value & 0xff, value >> 8 & 0xff];
List<int> _u32(int value) => [..._u16(value & 0xffff), ..._u16(value >> 16)];
