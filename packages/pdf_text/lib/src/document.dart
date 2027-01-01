import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

import 'library.dart';
import 'turn.dart';

/// Why a PDF can't be opened.
enum PdfProblem {
  damaged,

  /// It opens with another password than the one that was given, if any.
  needsPassword,

  /// It is locked in a way that no password helps with here.
  unknownLock,
}

class PdfUnreadable implements Exception {
  const PdfUnreadable(this.problem);
  final PdfProblem problem;
}

/// Opens the PDF in [bytes] for as long as [use] takes, with [password] if it needs one. Throws
/// [PdfUnreadable]. Other isolates wait until that is over.
T withDocument<T>(Uint8List bytes, T Function(FPDF_DOCUMENT document) use, {String? password}) =>
    inTurn(
      () => using((arena) {
        final copy = arena<Uint8>(max(1, bytes.length));
        copy.asTypedList(bytes.length).setAll(0, bytes);
        // PDFium finds out itself how an old file writes letters that aren't plain ones.
        final key = password?.toNativeUtf8(allocator: arena).cast<Char>() ?? nullptr;
        final document = pdfium.FPDF_LoadMemDocument64(copy.cast(), bytes.length, key);
        if (document == nullptr) {
          throw PdfUnreadable(switch (pdfium.FPDF_GetLastError()) {
            FPDF_ERR_PASSWORD => PdfProblem.needsPassword,
            FPDF_ERR_SECURITY => PdfProblem.unknownLock,
            _ => PdfProblem.damaged,
          });
        }
        try {
          return use(document);
        } finally {
          pdfium.FPDF_CloseDocument(document);
        }
      }),
    );

/// Opens the page at [index], counted from 0, for as long as [use] takes. Throws [PdfUnreadable].
T withPage<T>(FPDF_DOCUMENT document, int index, T Function(FPDF_PAGE page) use) {
  final page = pdfium.FPDF_LoadPage(document, index);
  if (page == nullptr) throw const PdfUnreadable(PdfProblem.damaged);
  try {
    return use(page);
  } finally {
    pdfium.FPDF_ClosePage(page);
  }
}
