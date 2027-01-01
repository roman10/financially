import 'dart:convert';
import 'dart:typed_data';

import 'package:ledger/ledger.dart' show Day, Decimal;

import 'zip.dart';

/// How a cell looks. The order is that of the formats in [_styles].
enum Look { plain, strong, amount, strongAmount, day, title, head, wrapped }

/// A text, an amount or a day, with how it looks. Null is an empty cell.
class Cell {
  const Cell.text(String this.value, [this.look = Look.plain]);
  const Cell.amount(Decimal this.value, {bool isStrong = false})
    : look = isStrong ? Look.strongAmount : Look.amount;
  const Cell.day(Day this.value) : look = Look.day;
  final Object value;
  final Look look;
}

/// One page of a workbook.
class Sheet {
  const Sheet(this.name, {required this.widths, required this.rows, this.headRow});

  /// At most 31 letters, without any of `[]:*?/\`.
  final String name;

  /// Of the columns, in digits.
  final List<double> widths;
  final List<List<Cell?>> rows;

  /// The row with the names of the columns, counted from 1. It stays on screen with all above it.
  final int? headRow;
}

/// An Excel file with [sheets]. Texts are always texts in it: none can become a formula, whatever a bank
/// wrote.
Uint8List workbookOf(List<Sheet> sheets, {required Day on}) {
  const office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package = 'http://schemas.openxmlformats.org/package/2006';
  const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  final all = sheets.indexed.map((sheet) => (sheet.$1 + 1, sheet.$2)).toList();
  final parts = {
    '[Content_Types].xml':
        '<Types xmlns="$package/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/>'
        '${[for (final (i, _) in all) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$type.worksheet+xml"/>'].join()}'
        '</Types>',
    '_rels/.rels':
        '<Relationships xmlns="$package/relationships">'
        '<Relationship Id="rId1" Type="$office/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml':
        '<workbook xmlns="$_main" xmlns:r="$office"><sheets>'
        '${[for (final (i, sheet) in all) '<sheet name="${_escaped(sheet.name)}" sheetId="$i" r:id="rId$i"/>'].join()}'
        '</sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '<Relationships xmlns="$package/relationships">'
        '${[for (final (i, _) in all) '<Relationship Id="rId$i" Type="$office/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${all.length + 1}" Type="$office/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': _styles,
    for (final (i, sheet) in all) 'xl/worksheets/sheet$i.xml': _written(sheet),
  };
  return zipOf({
    for (final MapEntry(:key, :value) in parts.entries) key: utf8.encode('$_declaration$value'),
  }, on: on);
}

const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _declaration = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

String _written(Sheet sheet) {
  final text = StringBuffer('<worksheet xmlns="$_main"><sheetViews><sheetView workbookViewId="0">');
  if (sheet.headRow case final row?) {
    text.write(
      '<pane ySplit="$row" topLeftCell="A${row + 1}" activePane="bottomLeft" state="frozen"/>',
    );
  }
  text.write('</sheetView></sheetViews><cols>');
  for (final (i, width) in sheet.widths.indexed) {
    text.write('<col min="${i + 1}" max="${i + 1}" width="$width" customWidth="1"/>');
  }
  text.write('</cols><sheetData>');
  for (final (i, row) in sheet.rows.indexed) {
    text.write('<row r="${i + 1}">');
    for (final (j, cell) in row.indexed) {
      if (cell == null) continue;
      final at = 'r="${_column(j)}${i + 1}" s="${cell.look.index}"';
      text.write(switch (cell.value) {
        // A day is a text underneath, so only its look tells them apart.
        final value when cell.look == Look.day =>
          '<c $at><v>${(value as Day).start.difference(_dayZero).inDays}</v></c>',
        final Decimal number => '<c $at><v>$number</v></c>',
        final value =>
          '<c $at t="inlineStr"><is><t xml:space="preserve">${_escaped('$value')}</t></is></c>',
      });
    }
    text.write('</row>');
  }
  text.write('</sheetData></worksheet>');
  return '$text';
}

/// Excel counts days from this one.
final _dayZero = DateTime.utc(1899, 12, 30);

/// `A` to `Z`, then `AA`.
String _column(int index) =>
    '${index < 26 ? '' : _column(index ~/ 26 - 1)}${String.fromCharCode(65 + index % 26)}';

/// Without what XML can't have in it at all, which a bank's text can.
final _impossible = RegExp('[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]');
String _escaped(String text) => text
    .replaceAll(_impossible, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

const _styles =
    '<styleSheet xmlns="$_main">'
    '<numFmts count="2"><numFmt numFmtId="164" formatCode="#,##0.00;\\-#,##0.00"/>'
    '<numFmt numFmtId="165" formatCode="yyyy\\-mm\\-dd"/></numFmts>'
    '<fonts count="3"><font><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="16"/><name val="Calibri"/></font></fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left/><right/><top/><bottom style="thin"><color auto="1"/></bottom><diagonal/></border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="8">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1"/>'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1">'
    '<alignment wrapText="1" vertical="top"/></xf>'
    '</cellXfs></styleSheet>';
