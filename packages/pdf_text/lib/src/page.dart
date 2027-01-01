import 'dart:math';

/// A rectangle on a page as a person sees it: after rotation and cropping, measured in points from
/// the top left corner.
class Box {
  const Box(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;

  double get width => right - left;
  double get height => bottom - top;
  double get middleX => (left + right) / 2;
  double get middleY => (top + bottom) / 2;

  Box join(Box o) =>
      Box(min(left, o.left), min(top, o.top), max(right, o.right), max(bottom, o.bottom));

  bool containsMiddleOf(Box o) =>
      o.middleX >= left && o.middleX <= right && o.middleY >= top && o.middleY <= bottom;
}

/// One character. Its [box] is as wide as the room it takes and as tall as its font, which is what
/// a highlight should cover.
class PdfLetter {
  const PdfLetter(this.text, this.box, [this.angle = 0, this.likely]);
  final String text;
  final Box box;

  /// Which way the text runs on the page as displayed, in degrees clockwise. Upright text is 0.
  final double angle;

  /// What it most likely is, if [text] says that it isn't known.
  final String? likely;
}

class PdfWord {
  PdfWord(this.letters)
    : text = letters.map((l) => l.text).join(),
      box = letters.map((l) => l.box).reduce((a, b) => a.join(b));
  final List<PdfLetter> letters;
  final String text;
  final Box box;

  /// [text] with what the letters that aren't known most likely are.
  String get likely => letters.map((l) => l.likely ?? l.text).join();

  double get _angle => letters.first.angle;

  /// 0 for upright text, 1 for text that reads downwards, 2 for upside down, 3 for upwards.
  int get _quarterTurns => (_angle / 90).round() % 4;

  bool get isUpright => _quarterTurns == 0;

  /// How far along its line the word starts.
  double get _start => switch (_quarterTurns) {
    0 => box.left,
    1 => box.top,
    2 => -box.right,
    _ => -box.bottom,
  };

  /// Text that runs another way, such as a form number up the margin or a slanted COPY mark, is
  /// never on the same line, even where the two overlap.
  bool _sharesLineWith(PdfWord o) {
    final turn = (_angle - o._angle).abs() % 360;
    if (min(turn, 360 - turn) > 10) return false;
    final (apart, size) = _quarterTurns.isEven
        ? ((box.middleY - o.box.middleY).abs(), min(box.height, o.box.height))
        : ((box.middleX - o.box.middleX).abs(), min(box.width, o.box.width));
    return apart < size / 2;
  }
}

/// Words beside each other, in reading order. It runs across the whole page, so it can hold words of
/// several columns.
class PdfLine {
  PdfLine(this.words) : box = words.map((w) => w.box).reduce((a, b) => a.join(b));
  final List<PdfWord> words;
  final Box box;
  String get text => words.map((w) => w.text).join(' ');
  String get likely => words.map((w) => w.likely).join(' ');
}

class PdfPage {
  PdfPage(
    this.width,
    this.height,
    this.words, {
    required this.isBlank,
    this.isPicture = false,
    this.tilt = 0,
  });

  /// Size as displayed, in points.
  final double width, height;
  final List<PdfWord> words;

  /// Whether nothing at all is drawn on the page. One without words that isn't blank has pictures.
  final bool isBlank;

  /// Whether pictures cover most of the page, as in a scan. It can still have some text, such as a page
  /// number that was typed on it.
  final bool isPicture;

  /// How far the lines of a scan run down to the right, in radians. The boxes of [words] are where they
  /// would be if the page were turned back by that around its middle, so that its lines are level.
  final double tilt;

  /// Where [box] is on the page as displayed.
  Box shown(Box box) {
    if (tilt == 0) return box;
    final c = cos(tilt), s = sin(tilt), x = width / 2, y = height / 2;
    return [
      for (final (left, top) in [
        (box.left, box.top),
        (box.right, box.top),
        (box.left, box.bottom),
        (box.right, box.bottom),
      ])
        ((left - x) * c - (top - y) * s + x, (left - x) * s + (top - y) * c + y),
    ].map((at) => Box(at.$1, at.$2, at.$1, at.$2)).reduce((a, b) => a.join(b));
  }

  /// From top to bottom.
  late final List<PdfLine> lines = _linesOf(words);

  /// The text inside [box]. A letter belongs if its middle is inside.
  String read(Box box) {
    final inside = <PdfWord>[];
    for (final word in words) {
      final letters = [
        for (final letter in word.letters)
          if (box.containsMiddleOf(letter.box)) letter,
      ];
      if (letters.isNotEmpty) inside.add(PdfWord(letters));
    }
    return _linesOf(inside).map((line) => line.text).join('\n');
  }
}

List<PdfLine> _linesOf(List<PdfWord> words) {
  final lines = <List<PdfWord>>[];
  for (final word in [...words]..sort((a, b) => a.box.middleY.compareTo(b.box.middleY))) {
    final line = lines.where((line) => word._sharesLineWith(line.first)).firstOrNull;
    line == null ? lines.add([word]) : line.add(word);
  }
  return [for (final line in lines) PdfLine(line..sort((a, b) => a._start.compareTo(b._start)))];
}
