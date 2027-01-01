import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

import 'drawn_letters.dart';
import 'library.dart';
import 'page.dart';

/// What stands in a word for a picture that isn't known. It is never guessed.
const unknownLetter = '\uFFFD';

/// The words of a page that has no text, but a small picture for every letter. Empty if it isn't
/// such a page, for example because it's a scan.
///
/// [toDisplay] turns a place in the PDF's own space into one on the page as displayed, which is
/// turned by [turn] degrees.
List<PdfWord> drawnWords(
  FPDF_PAGE page, {
  required Box Function(double left, double bottom, double right, double top) toDisplay,
  required double turn,
}) => using((arena) {
  final visible = Box(0, 0, pdfium.FPDF_GetPageWidthF(page), pdfium.FPDF_GetPageHeightF(page));
  final pictures = [
    for (final picture in _smallPictures(page, arena))
      if (visible.containsMiddleOf(picture.box(toDisplay))) picture,
  ];
  final known = pictures.where((picture) => drawnLetters.containsKey(picture.shape)).length;
  // A photo can be in many small pieces, and another program's letters are other pictures.
  if (pictures.length < _fewest || pictures.length > _most) return const [];
  if (known * 2 < pictures.length) return const [];

  final words = <PdfWord>[], unknown = <_Picture>[];
  var letters = <PdfLetter>[];
  _Placed? last;
  void endWord() {
    if (letters.isNotEmpty) words.add(PdfWord(letters));
    letters = [];
  }

  for (final picture in pictures) {
    final all = [
      for (final letter in drawnLetters[picture.shape] ?? const <DrawnLetter>[])
        _Placed(letter, picture),
    ];
    final before = last;
    // A comma and an apostrophe can be the same picture at different heights.
    final fits = all.length > 1 && before != null
        ? all.where((letter) => letter.isOnLineOf(before)).toList()
        : all;
    // A capital I and a small l can be the same picture at the same height.
    if (fits.length != 1) {
      unknown.add(picture);
      continue;
    }
    final letter = fits.single;
    if (before != null && !letter.follows(before)) endWord();
    letters.add(PdfLetter(letter.of.text, letter.box(toDisplay), turn));
    last = letter;
  }
  endWord();
  final placed = [for (final word in words) ...word.letters];
  for (final picture in unknown) {
    words.add(PdfWord([PdfLetter(unknownLetter, _onLine(picture.box(toDisplay), placed), turn)]));
  }
  return words;
});

/// A page with fewer small pictures than this has a logo or two, and no text made of them.
const _fewest = 50;

/// Text fills a page with a few thousand letters. Many more would take too long.
const _most = 20000;

/// In points, and in pixels. No letter is higher, and none in the table is half as large. A picture can
/// be of a whole word or line.
const _highest = 40.0, _mostPixels = 200;

/// [box] of a picture, but as high as the letter beside it, so that it's on the same line.
Box _onLine(Box box, List<PdfLetter> letters) {
  Box? nearest;
  double away(Box other) => max(other.left - box.right, box.left - other.right);
  for (final PdfLetter(box: other) in letters) {
    if (box.middleY < other.top || box.middleY > other.bottom) continue;
    if (nearest == null || away(other) < away(nearest)) nearest = other;
  }
  return nearest == null ? box : Box(box.left, nearest.top, box.right, nearest.bottom);
}

class _Picture {
  const _Picture(this.shape, this.left, this.bottom, this.width, this.height, this.scale);
  final int shape;

  /// In the PDF's own space.
  final double left, bottom, width, height;

  /// How many points a pixel is.
  final double scale;

  Box box(Box Function(double, double, double, double) toDisplay) =>
      toDisplay(left, bottom, left + width, bottom + height);
}

/// A letter where a picture has it.
class _Placed {
  _Placed(this.of, _Picture picture)
    : left = picture.left,
      right = picture.left + of.advance * picture.scale,
      line = picture.bottom - of.drop * picture.scale,
      size = of.size * picture.scale;
  final DrawnLetter of;

  /// Where it starts, where the next one would, and the line it stands on.
  final double left, right, line;
  final double size;

  bool isOnLineOf(_Placed o) => (line - o.line).abs() < min(size, o.size) * 0.1;

  /// A space is a bit more than a quarter as wide as letters are high.
  bool follows(_Placed o) =>
      isOnLineOf(o) && (left - o.right).abs() < min(size, o.size) * _halfSpace;
  static const _halfSpace = 0.18;

  /// As wide as the room it takes and as tall as its font.
  Box box(Box Function(double, double, double, double) toDisplay) =>
      toDisplay(left, line - size * 0.21, right, line + size * 0.91);
}

/// In the order in which they are drawn.
List<_Picture> _smallPictures(FPDF_PAGE page, Arena arena) {
  final matrix = arena<FS_MATRIX>(), columns = arena<UnsignedInt>(), rows = arena<UnsignedInt>();
  final edges = [for (var i = 0; i < 4; i++) arena<Float>()];
  final pictures = <_Picture>[];
  for (var i = 0; i < pdfium.FPDFPage_CountObjects(page); i++) {
    final object = pdfium.FPDFPage_GetObject(page, i);
    if (pdfium.FPDFPageObj_GetType(object) != FPDF_PAGEOBJ_IMAGE) continue;
    if (pdfium.FPDFPageObj_GetBounds(object, edges[0], edges[1], edges[2], edges[3]) == 0) continue;
    final [left, bottom, right, top] = [for (final edge in edges) edge.value];
    final width = right - left, height = top - bottom;
    if (width <= 0 || height <= 0 || height > _highest) continue;
    final hasSize = pdfium.FPDFImageObj_GetImagePixelSize(object, columns, rows) != 0;
    final (across, down) = hasSize ? (columns.value, rows.value) : (0, 0);
    final hasMatrix = pdfium.FPDFPageObj_GetMatrix(object, matrix) != 0;
    final FS_MATRIX(:a, :b, :c, :d) = matrix.ref;
    // A letter that is turned over looks like another one, and a small picture can have so many
    // pixels that they fill the memory. Both count as pictures that aren't known.
    final isUpright = hasMatrix && a > 0 && d > 0 && b == 0 && c == 0;
    final isLetter = isUpright && across > 0 && max(across, down) <= _mostPixels;
    final shape = isLetter ? shapeOf(across, down, inkOf(object)) : 0;
    pictures.add(_Picture(shape, left, bottom, width, height, isLetter ? a / across : 0));
  }
  return pictures;
}

/// For each pixel of [image], row by row, 255 if it's part of a letter and 0 if it isn't. Empty if
/// it isn't a mask, as letters are.
Uint8List inkOf(FPDF_PAGEOBJECT image) {
  // PDFium can also give the bytes in the file, but they don't say which of 0 and 1 is drawn.
  final bitmap = pdfium.FPDFImageObj_GetBitmap(image);
  if (bitmap == nullptr) return Uint8List(0);
  try {
    if (pdfium.FPDFBitmap_GetFormat(bitmap) != FPDFBitmap_Gray) return Uint8List(0);
    final columns = pdfium.FPDFBitmap_GetWidth(bitmap), rows = pdfium.FPDFBitmap_GetHeight(bitmap);
    final stride = pdfium.FPDFBitmap_GetStride(bitmap);
    final bytes = pdfium.FPDFBitmap_GetBuffer(bitmap).cast<Uint8>().asTypedList(stride * rows);
    final ink = Uint8List(columns * rows);
    for (var y = 0; y < rows; y++) {
      ink.setRange(y * columns, (y + 1) * columns, bytes, y * stride);
    }
    return ink;
  } finally {
    pdfium.FPDFBitmap_Destroy(bitmap);
  }
}

/// A number for a picture with these pixels. That two pictures share one is as good as impossible.
int shapeOf(int columns, int rows, Uint8List ink) {
  // FNV-1a, with 64 bits.
  const prime = 0x100000001b3;
  var hash = ((0xcbf29ce484222325 ^ columns) * prime ^ rows) * prime;
  for (var i = 0; i < ink.length; i++) {
    hash = (hash ^ ink[i]) * prime;
  }
  return hash;
}
