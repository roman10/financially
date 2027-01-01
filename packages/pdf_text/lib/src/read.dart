import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

import 'document.dart';
import 'drawn.dart';
import 'library.dart';
import 'page.dart';

/// Every page of the PDF in [bytes], opened with [password] if it needs one. Throws [PdfUnreadable].
List<PdfPage> readPdf(Uint8List bytes, {String? password}) => withDocument(
  bytes,
  (document) => [
    for (var i = 0; i < pdfium.FPDF_GetPageCount(document); i++) withPage(document, i, _page),
  ],
  password: password,
);

/// Whether [password] opens the PDF in [bytes].
bool opensWith(Uint8List bytes, String password) {
  try {
    return withDocument(bytes, (_) => true, password: password);
  } on PdfUnreadable {
    return false;
  }
}

PdfPage _page(FPDF_PAGE page) {
  final text = pdfium.FPDFText_LoadPage(page);
  try {
    return PdfPage(
      pdfium.FPDF_GetPageWidthF(page),
      pdfium.FPDF_GetPageHeightF(page),
      _together(text == nullptr ? const [] : _words(page, text), _drawn(page)),
      isBlank: pdfium.FPDFPage_CountObjects(page) == 0,
      isPicture: _isPicture(page),
    );
  } finally {
    if (text != nullptr) pdfium.FPDFText_ClosePage(text);
  }
}

/// Whether pictures cover most of [page]. A scan can be in several strips.
bool _isPicture(FPDF_PAGE page) => using((arena) {
  final edges = [for (var i = 0; i < 4; i++) arena<Float>()];
  final all = pdfium.FPDF_GetPageWidthF(page) * pdfium.FPDF_GetPageHeightF(page);
  var covered = 0.0;
  for (var i = 0; i < pdfium.FPDFPage_CountObjects(page) && covered < all / 2; i++) {
    final object = pdfium.FPDFPage_GetObject(page, i);
    if (pdfium.FPDFPageObj_GetType(object) != FPDF_PAGEOBJ_IMAGE) continue;
    if (pdfium.FPDFPageObj_GetBounds(object, edges[0], edges[1], edges[2], edges[3]) == 0) continue;
    final [left, bottom, right, top] = [for (final edge in edges) edge.value];
    covered += (right - left) * (top - bottom);
  }
  return covered >= all / 2;
});

/// A page whose letters are pictures can also have text, such as a page number that was added later.
/// Text on top of the pictures says the same as they do, and only counts once.
List<PdfWord> _together(List<PdfWord> written, List<PdfWord> drawn) => [
  ...drawn,
  for (final word in written)
    if (!drawn.any((other) => other.box.containsMiddleOf(word.box))) word,
];

List<PdfWord> _drawn(FPDF_PAGE page) => using(
  (arena) => drawnWords(
    page,
    toDisplay: _displayTransform(page, arena),
    turn: pdfium.FPDFPage_GetRotation(page) * 90,
  ),
);

List<PdfWord> _words(FPDF_PAGE page, FPDF_TEXTPAGE text) => using((arena) {
  final toDisplay = _displayTransform(page, arena);
  final visible = Box(0, 0, pdfium.FPDF_GetPageWidthF(page), pdfium.FPDF_GetPageHeightF(page));
  final pageTurn = pdfium.FPDFPage_GetRotation(page) * 90;
  final edges = arena<FS_RECTF>();
  final words = <PdfWord>[];
  var letters = <PdfLetter>[];

  void endWord() {
    if (letters.isNotEmpty) words.add(PdfWord(letters));
    letters = [];
  }

  final count = pdfium.FPDFText_CountChars(text);
  for (var i = 0; i < count; i++) {
    // PDFium reports a hyphen at the end of a line as a control character, and marks no other break
    // between the lines.
    final endsLine = pdfium.FPDFText_IsHyphen(text, i) == 1;
    final char = endsLine ? '-' : String.fromCharCode(pdfium.FPDFText_GetUnicode(text, i));
    if (char.trim().isEmpty) {
      endWord();
      continue;
    }
    pdfium.FPDFText_GetLooseCharBox(text, i, edges);
    final FS_RECTF(:left, :bottom, :right, :top) = edges.ref;
    final letter = PdfLetter(
      char,
      toDisplay(left, bottom, right, top),
      pdfium.FPDFText_GetCharAngle(text, i) * 180 / pi + pageTurn,
    );
    // PDFium reports some characters that have no letter and take no room.
    if (char == '\x00' && letter.box.width == 0) continue;
    // Text can sit outside the part of the page that is shown.
    if (!visible.containsMiddleOf(letter.box)) continue;
    if (letters.isNotEmpty && !_sameWord(letters.last.box, letter.box)) endWord();
    letters.add(letter);
    if (endsLine) endWord();
  }
  endWord();
  return words;
});

/// PDFium already puts spaces between words. This also splits when the next character is somewhere
/// else entirely, such as the next column.
bool _sameWord(Box a, Box b) {
  final across = max(b.left - a.right, a.left - b.right);
  final down = max(b.top - a.bottom, a.top - b.bottom);
  return max(across, down) < max(a.height, a.width);
}

/// PDFium gives positions in the PDF's own space: from the bottom left, before rotation and
/// cropping. This turns them into the page as displayed.
Box Function(double left, double bottom, double right, double top) _displayTransform(
  FPDF_PAGE page,
  Arena arena,
) {
  final crop = arena<FS_RECTF>();
  pdfium.FPDF_GetPageBoundingBox(page, crop);
  final FS_RECTF(left: x0, bottom: y0, right: x1, top: y1) = crop.ref;
  return switch (pdfium.FPDFPage_GetRotation(page)) {
    1 => (l, b, r, t) => Box(b - y0, l - x0, t - y0, r - x0),
    2 => (l, b, r, t) => Box(x1 - r, b - y0, x1 - l, t - y0),
    3 => (l, b, r, t) => Box(y1 - t, x1 - r, y1 - b, x1 - l),
    _ => (l, b, r, t) => Box(l - x0, y1 - t, r - x0, y1 - b),
  };
}
