import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:pdf_text/pdf_text.dart';
import 'package:picture_text/picture_text.dart';

/// A page with fewer words than this has no statement on it. A scan can have a page number typed on it.
const fewestWords = 10;

/// The pages of a PDF, those that are scans with the words that were read in them.
typedef ScannedPages = ({
  List<PdfPage> pages,

  /// Which of them are scans that were read, counted from 1.
  List<int> scans,

  /// False if there are scans and this device has nothing to read them with.
  bool canRead,
});

/// Reading a page takes a second or more, so a file with more scans than this is left alone.
const _mostScans = 100;

/// How many pixels the longer side of a page is drawn with. That is more than the usual scan has.
const _longest = 2800;

/// How sure the reader has to be of each letter in an amount or a day. In tests with bad scans, most of
/// the wrong ones were below it, and hardly any right ones in good scans.
const _sure = 0.8;

/// The same where few letters are possible, such as in a month, so that most mistakes are noticed.
const _sureEnough = 0.5;

/// Digits with what stands between and beside them in amounts and days.
final _number = RegExp(r'^[(+\-]?(?:[A-Z]{3}|\$)?\d[\d.,/\-]*\)?(?:CR|DR)?$');

/// The same file is often opened several times in a row, to find out which format fits it and then to
/// show it.
(String, ScannedPages)? _last;

/// Reads those of [pages] that are only pictures. They are the pages of the PDF in [bytes].
ScannedPages withScans(Uint8List bytes, List<PdfPage> pages, {String? password}) {
  final scans = [
    for (final (i, page) in pages.indexed)
      if (page.words.isEmpty ? !page.isBlank : page.isPicture && page.words.length < fewestWords) i,
  ];
  if (scans.isEmpty) return (pages: pages, scans: const [], canRead: true);
  if (scans.length > _mostScans) return (pages: pages, scans: const [], canRead: false);
  final id = '${sha256.convert(bytes)}';
  if (_last case (final last, final read) when last == id) return read;
  final reader = PictureReader.open();
  if (reader == null) return (pages: pages, scans: const [], canRead: false);
  try {
    final all = [...pages], read = <int>[];
    for (final i in scans) {
      final page = _read(reader, bytes, i, pages[i], password);
      // A drawing or a photo can look as if it had a letter or two.
      if (page.words.length < pages[i].words.length + 3) continue;
      all[i] = page;
      read.add(i + 1);
    }
    final result = (pages: all, scans: read, canRead: true);
    _last = (id, result);
    return result;
  } finally {
    reader.close();
  }
}

PdfPage _read(PictureReader reader, Uint8List bytes, int index, PdfPage page, String? password) {
  final PdfPage(:width, :height) = page;
  final across = width >= height ? _longest : (_longest * width / height).round();
  final picture = drawPage(bytes, index, width: across, password: password);
  final read = reader.read(picture.width, picture.height, picture.pixels);
  final toPoints = width / picture.width;
  return PdfPage(
    width,
    height,
    [for (final word in read.words) PdfWord(_letters(word, toPoints))],
    isBlank: false,
    isPicture: true,
    tilt: read.tilt,
  );
}

/// A day with a short month, such as 31DEC30 or 31DEC, in which digits and letters can be mistaken for
/// each other.
final _day = RegExp(
  r'^([\dOQDIlSBZ|]{1,2})([-/]?)([A-Za-z0158]{3})(?:([-/]?)([\dOQDIlSBZ|]{4}|[\dOQDIlSBZ|]{2}))?$',
);
const _digits = {
  'O': '0', 'Q': '0', 'D': '0', 'I': '1', 'l': '1', '|': '1', 'Z': '2', 'S': '5', 'B': '8', //
};
const _months = {
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC', //
};

/// The letters of [word], if it's a day or a month. A digit where only a letter can be is that letter,
/// and the other way round. That isn't a guess, because nothing else would make a day.
/// Also those that can't be any others, because the rest of the month fits no other one.
({List<String> letters, Set<int> only})? _asDay(PictureWord word) {
  final said = [for (final letter in word.letters) letter.text], text = said.join();
  if (_months.contains(text.toUpperCase())) return (letters: said, only: _onlyIn(text, 0));
  final match = _day.firstMatch(text);
  if (match == null || said.length != text.length || !text.contains(RegExp(r'\d'))) return null;
  final start = match[1]!.length + match[2]!.length;
  final result = [
    for (final (i, letter) in said.indexed)
      if (i >= start && i < start + 3)
        switch (letter) {
          '0' => 'O',
          '1' => 'L',
          '5' => 'S',
          '8' => 'B',
          _ => letter,
        }
      else
        _digits[letter] ?? letter,
  ];
  final month = result.sublist(start, start + 3).join().toUpperCase();
  final day = int.parse(result.take(match[1]!.length).join());
  return _months.contains(month) && day >= 1 && day <= 31
      ? (letters: result, only: _onlyIn(month, start))
      : null;
}

/// The places of the letters of [month], which starts at [start], without which it's still no other month.
Set<int> _onlyIn(String month, int start) {
  String without(String month, int at) => month.toUpperCase().replaceRange(at, at + 1, '');
  return {
    for (var i = 0; i < 3; i++)
      if (_months.where((other) => without(other, i) == without(month, i)).length == 1) start + i,
  };
}

bool _isDigit(String letter) => letter.compareTo('0') >= 0 && letter.compareTo('9') <= 0;

List<PdfLetter> _letters(PictureWord word, double toPoints) {
  final day = _asDay(word), isNumber = day != null || _number.hasMatch(word.text);
  return [
    for (final (i, PictureLetter(:text, :sure, :left, :right)) in word.letters.indexed)
      PdfLetter(
        isNumber &&
                !(day?.only.contains(i) ?? false) &&
                sure < (_isDigit(text) || day == null ? _sure : _sureEnough)
            ? unknownLetter
            : day?.letters[i] ?? text,
        Box(left * toPoints, word.top * toPoints, right * toPoints, word.bottom * toPoints),
        0,
        day?.letters[i] ?? text,
      ),
  ];
}
