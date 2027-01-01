import 'dart:convert';
import 'dart:typed_data';

import 'found.dart';
import 'recognise.dart';
import 'rows.dart';
import 'xlsx/zip.dart';

/// The bank files in the file [name]: only itself, or those in it if it is a ZIP file, which is how some
/// banks give one file for each currency or month. They are called as if it was a folder.
///
/// A ZIP file that can't be opened, such as one with a password, is given as it is, and reading it says
/// what to do. Throws [NotRecognised] if no bank file is in it.
List<(String name, Uint8List bytes)> unpacked(String name, Uint8List bytes) {
  if (bytes.length < 4 || latin1.decode(Uint8List.sublistView(bytes, 0, 4)) != 'PK\x03\x04') {
    return [(name, bytes)];
  }
  final inside = <(String, Uint8List)>[];
  try {
    final zip = ZipFile(bytes);
    // An XLSX file is one too, but not one to take apart.
    if (zip.names.any((path) => path.startsWith('xl/workbook'))) return [(name, bytes)];
    for (final path in zip.names.toList()..sort()) {
      final places = [
        for (final place in path.split(RegExp(r'[/\\]')))
          if (place.isNotEmpty && place != '..' && place != '.') place,
      ];
      // What a Mac adds is hidden, or in a folder of its own.
      if (!isBankFile(path) || places.any((of) => of.startsWith('.') || of == '__MACOSX')) continue;
      if (zip.file(path) case final file?) inside.add(([name, ...places].join('/'), file));
    }
  } on CantOpen {
    return [(name, bytes)];
  }
  if (inside.isEmpty) {
    throw NotRecognised(name, const ['There is no CSV, Excel or PDF file in this ZIP file.']);
  }
  return inside;
}
