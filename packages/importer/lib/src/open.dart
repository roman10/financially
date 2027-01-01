import 'dart:convert';
import 'dart:typed_data';

import 'csv.dart';
import 'pdf.dart';
import 'rows.dart';
import 'xls/compound_file.dart';
import 'xls/workbook.dart';
import 'xlsx/workbook.dart';

/// Opens a bank's file as what it is, whatever its name says. Throws [CantOpen] if it is of a kind
/// that can't be read, or damaged. A PDF that needs a password is tried with each of [passwords].
RowSource openFile(Uint8List bytes, {Iterable<String> passwords = const []}) {
  if (CompoundFile.isOne(bytes)) return readXls(bytes);
  final start = latin1.decode(Uint8List.sublistView(bytes, 0, bytes.length.clamp(0, 1024)));
  // Some programs put a line break or more before it, and readers of PDFs allow that.
  if (start.contains('%PDF-')) return PdfSource.open(bytes, passwords: passwords);
  if (start.startsWith('PK\x03\x04')) {
    // An XLSX file is a ZIP file with a folder called xl.
    final sheet = latin1.decode(bytes).contains('xl/workbook') ? readXlsx(bytes) : null;
    return sheet ??
        (throw const CantOpen('This is a ZIP file. Unpack it, and import what is in it.'));
  }
  // How Excel files began before they had a container.
  if (start.startsWith(RegExp('\x09[\x00\x02\x04\x08][\x04\x06\x08\x10]\x00'))) throw olderExcel;
  if (start.startsWith(_webPage)) {
    throw const CantOpen(
      'This is a web page and not a CSV or Excel file, whatever its name says. If your bank’s rows '
      'are in it, open it in a spreadsheet app, save it as CSV, and import that.',
    );
  }
  final text = decodeText(bytes);
  if (text == null) throw const CantOpen('This isn’t a CSV, Excel or PDF file.');
  return CsvSource(text);
}

/// Also XML and pages saved as one file, because Excel opens those as well.
final _webPage = RegExp('^(\xef\xbb\xbf)?\\s*(<[!?a-z]|mime-version:)', caseSensitive: false);
