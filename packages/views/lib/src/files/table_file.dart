import 'dart:typed_data';

import 'package:importer/importer.dart';

/// A CSV or Excel file that no format fits, so that a person can label its columns. It has what was
/// in the file and not where that is, because a copy from Mail is deleted as soon as it was read.
class TableFile {
  const TableFile._(this.name, this.bytes);
  final String name;
  final Uint8List bytes;

  /// Null if [bytes] have no columns to label: a PDF, or something that can't be opened.
  static TableFile? of(String name, Uint8List bytes) =>
      tableToLabel(bytes) == null ? null : TableFile._(name, bytes);
}
