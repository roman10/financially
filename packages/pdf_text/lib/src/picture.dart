import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

import 'document.dart';
import 'library.dart';

/// A page as a person sees it.
class PdfPicture {
  const PdfPicture(this.width, this.height, this.pixels);
  final int width, height;

  /// From the top left, four bytes for each: blue, green, red, and 255.
  final Uint8List pixels;
}

/// More than any screen has. A page can say that it is a thousand times as high as it's wide.
const _mostPixels = 32 << 20;

/// Draws the page at [index], counted from 0, so that it is [width] pixels wide, or less if it would
/// be far too high. Throws [PdfUnreadable].
PdfPicture drawPage(Uint8List bytes, int index, {required int width, String? password}) =>
    withDocument(
      bytes,
      (document) => withPage(document, index, (page) {
        final high = pdfium.FPDF_GetPageHeightF(page) / pdfium.FPDF_GetPageWidthF(page);
        if (!high.isFinite || high <= 0) throw const PdfUnreadable(PdfProblem.damaged);
        final across = max(1, min(width, sqrt(_mostPixels / high)).floor());
        final down = max(1, min(_mostPixels, across * high).round());
        final bitmap = pdfium.FPDFBitmap_Create(across, down, 1);
        if (bitmap == nullptr) throw const PdfUnreadable(PdfProblem.damaged);
        try {
          pdfium.FPDFBitmap_FillRect(bitmap, 0, 0, across, down, 0xFFFFFFFF);
          pdfium.FPDF_RenderPageBitmap(bitmap, page, 0, 0, across, down, 0, FPDF_ANNOT);
          final pixels = pdfium.FPDFBitmap_GetBuffer(bitmap).cast<Uint8>();
          return PdfPicture(
            across,
            down,
            Uint8List.fromList(pixels.asTypedList(across * down * 4)),
          );
        } finally {
          pdfium.FPDFBitmap_Destroy(bitmap);
        }
      }),
      password: password,
    );

/// How wide and high each page is as displayed, in points. Throws [PdfUnreadable].
List<(double width, double height)> pageSizes(Uint8List bytes, {String? password}) => withDocument(
  bytes,
  (document) => using((arena) {
    final size = arena<FS_SIZEF>();
    return [
      for (var i = 0; i < pdfium.FPDF_GetPageCount(document); i++)
        if (pdfium.FPDF_GetPageSizeByIndexF(document, i, size) != 0)
          (size.ref.width, size.ref.height)
        else
          throw const PdfUnreadable(PdfProblem.damaged),
    ];
  }),
  password: password,
);
