// Shows the pictures in PDFs that could be letters but aren't in lib/src/drawn_letters.dart:
//   dart run tool/unknown_letters.dart FILES
//
// To add one, put a line with its shape and what it is into the table there. Its drop is how many
// rows it has below the line that letters stand on, below zero, or how far it is above that line.
// ignore_for_file: avoid_print
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:pdf_text/src/drawn.dart';
import 'package:pdf_text/src/drawn_letters.dart';
import 'package:pdf_text/src/library.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

void main(List<String> paths) => using((arena) {
  final columns = arena<UnsignedInt>(), rows = arena<UnsignedInt>(), shown = <int>{};
  for (final path in paths) {
    final document = pdfium.FPDF_LoadDocument(path.toNativeUtf8(allocator: arena).cast(), nullptr);
    if (document == nullptr) {
      print('$path can’t be opened.');
      exitCode = 1;
      continue;
    }
    for (var i = 0; i < pdfium.FPDF_GetPageCount(document); i++) {
      final page = pdfium.FPDF_LoadPage(document, i);
      for (var j = 0; j < pdfium.FPDFPage_CountObjects(page); j++) {
        final object = pdfium.FPDFPage_GetObject(page, j);
        if (pdfium.FPDFPageObj_GetType(object) != FPDF_PAGEOBJ_IMAGE) continue;
        pdfium.FPDFImageObj_GetImagePixelSize(object, columns, rows);
        final (across, down) = (columns.value, rows.value);
        if (across > 150 || down > 150) continue;
        final ink = inkOf(object), shape = shapeOf(across, down, ink);
        if (ink.isEmpty || drawnLetters.containsKey(shape) || !shown.add(shape)) continue;
        final name = BigInt.from(shape).toUnsigned(64).toRadixString(16).padLeft(16, '0');
        print('\n$name on page ${i + 1}, $across wide and $down high:');
        for (var y = 0; y < down; y++) {
          print([for (var x = 0; x < across; x++) ink[y * across + x] == 0 ? '.' : '#'].join());
        }
      }
      pdfium.FPDF_ClosePage(page);
    }
    pdfium.FPDF_CloseDocument(document);
  }
  if (shown.isEmpty && exitCode == 0) print('Every letter is known.');
});
