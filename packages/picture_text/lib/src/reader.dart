import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'lines.dart';
import 'native.dart';
import 'pixels.dart';

/// A letter and how sure the reader is of it, from 0 to 1.
class PictureLetter {
  const PictureLetter(this.text, this.sure, this.left, this.right);
  final String text;
  final double sure;

  /// Where it starts and ends, in pixels of the levelled picture.
  final double left, right;
}

/// Letters without a space between them.
class PictureWord {
  const PictureWord(this.letters, this.top, this.bottom);
  final List<PictureLetter> letters;

  /// In pixels of the levelled picture.
  final double top, bottom;

  String get text => letters.map((letter) => letter.text).join();
}

/// What is in a picture. The words are where they would be if it were turned by [tilt] around its middle,
/// so that the lines are level.
class PictureWords {
  const PictureWords(this.words, {required this.tilt});
  final List<PictureWord> words;

  /// How far the lines run down to the right in the picture itself, in radians.
  final double tilt;
}

/// Reads the words in pictures. It takes a moment to open and a lot of memory, so open one for all the
/// pages of a file, and close it after them.
class PictureReader {
  PictureReader._(this._native, this._letters);
  final Pointer<NativeReader> _native;
  final List<String> _letters;

  /// Null if there is none for this device.
  static PictureReader? open() {
    // More than a few don't make it faster, and the rest of the app needs some.
    final native = openReader(min(4, max(1, Platform.numberOfProcessors ~/ 2)));
    if (native == null) return null;
    return PictureReader._(native, [
      // What stands between two letters, and a space at the end, aren't in the model's own list.
      '',
      ...const LineSplitter().convert(lettersOf(native).toDartString()),
      ' ',
    ]);
  }

  void close() => closeReader(_native);

  /// The first model gets no more than this on the longer side, which is enough to find small print.
  static const _longest = 1984;

  /// The second model gets lines of this height.
  static const _lineHeight = 48;

  /// The shortest it was trained with, and the longest line that is read at once.
  static const _shortestLine = 320, _longestLine = 4800;

  /// The words in a picture of [width] times [height] pixels of four bytes, blue first.
  PictureWords read(int width, int height, Uint8List bytes) {
    final picture = Pixels(width, height, bytes);
    final found = _find(picture).where((line) => line.height <= line.width * 1.5 + 4).toList();
    final tilt = _tiltOf(found);
    final heights = [for (final line in found) line.height]..sort();
    final usual = heights.isEmpty ? 0.0 : heights[heights.length ~/ 2];
    final words = <PictureWord>[];
    for (final line in found) {
      // Text that runs another way, such as a slanted stamp, is on no line of the page.
      if (line.width > line.height * 3 && (line.angle - tilt).abs() > 0.1) continue;
      // Tall letters or none make a line look a bit higher or lower than the others are.
      final isUsual = line.height > usual * 0.75 && line.height < usual * 1.35;
      final high = isUsual ? usual : line.height;
      words.addAll(_wordsIn(line, high, _read(picture, line), tilt, width, height));
    }
    return PictureWords(words, tilt: tilt);
  }

  List<TextLine> _find(Pixels picture) => using((arena) {
    final Pixels(:width, :height) = picture;
    final scale = min(1.0, _longest / max(width, height));
    int side(int pixels) => max(1, (pixels * scale / 32).round()) * 32;
    final across = side(width), down = side(height);
    final pixels = arena<Float>(across * down * 3), likely = arena<Float>(across * down);
    picture.shrinkInto(pixels, across, down);
    if (findLines(_native, pixels, down, across, likely) == 0) return const [];
    final dx = width / across, dy = height / down;
    return [
      for (final line in linesIn(likely.asTypedList(across * down), across, down))
        TextLine(
          (line.x + 0.5) * dx,
          (line.y + 0.5) * dy,
          line.width * dx,
          line.height * dy,
          atan2(sin(line.angle) * dy, cos(line.angle) * dx),
        ),
    ];
  });

  /// The tilt of the page. A line of a few words says little about it, but words far apart are on one
  /// line only if it's right. So this takes the one that leaves the most room between the lines.
  static double _tiltOf(List<TextLine> lines) {
    final long = lines.where((line) => line.width > line.height * 3).toList()
      ..sort((a, b) => a.angle.compareTo(b.angle));
    if (long.isEmpty) return 0;
    final all = long.fold(0.0, (sum, line) => sum + line.width);
    var before = 0.0;
    final about = long.firstWhere((line) => (before += line.width) >= all / 2).angle;
    final heights = [for (final line in long) line.height]..sort();
    final enough = heights[heights.length ~/ 2] / 2;

    double spread(double tilt) {
      final downs = [for (final line in long) line.y * cos(tilt) - line.x * sin(tilt)]..sort();
      var sum = 0.0;
      for (var i = 1; i < downs.length; i++) {
        sum += min(downs[i] - downs[i - 1], enough);
      }
      return sum;
    }

    var best = about, least = spread(about);
    // Outwards, so that the nearest of several that are as good counts.
    for (var i = 1; i <= _tilts; i++) {
      for (final tilt in [about - i * _tiltStep, about + i * _tiltStep]) {
        final here = spread(tilt);
        if (here < least - 0.01) (best, least) = (tilt, here);
      }
    }
    return best;
  }

  /// In radians. All of them are 2 degrees to either side.
  static const _tiltStep = 0.0005, _tilts = 70;

  /// What is on [line].
  _Read _read(Pixels picture, TextLine line) => using((arena) {
    final across = (_lineHeight * line.width / line.height).ceil().clamp(1, _longestLine);
    final room = max(_shortestLine, across), count = room * _lineHeight * 3;
    // Zero, which is grey, is what the model expects beside a short line.
    final pixels = arena<Float>(count), numbers = pixels.asTypedList(count)..fillRange(0, count, 0);
    picture.cutInto(pixels, line, across, _lineHeight, room);
    final empty = _emptyIn(numbers, across, room);
    final letters = arena<Int32>(room), likely = arena<Float>(room);
    final steps = readLine(_native, pixels, _lineHeight, room, room, letters, likely);
    final read = <_Letter>[];
    for (var i = 0; i < steps;) {
      final letter = letters[i], start = i;
      var sure = 0.0;
      // The same one several times in a row is one letter.
      for (; i < steps && letters[i] == letter; i++) {
        sure = max(sure, likely[i]);
      }
      if (letter == 0 || letter >= _letters.length) continue;
      final middle = (start + i) / 2 * room / steps / across;
      if (middle < 1.02) {
        read.add((text: _plain(_letters[letter]), sure: sure, middle: min(1, middle)));
      }
    }
    return (letters: read, empty: empty);
  });

  /// Which of the columns of a line that was cut out have nothing written in them.
  static List<bool> _emptyIn(Float32List numbers, int across, int room) {
    // The paper is most of it. Text is usually darker than that, but can be white on a dark bar.
    final sorted = [
      for (var y = 0; y < _lineHeight; y += 2)
        for (var x = 0; x < across; x += 3) numbers[y * room + x],
    ]..sort();
    final paper = sorted[sorted.length ~/ 2];
    final dark = paper - sorted[sorted.length ~/ 100],
        light = sorted[sorted.length * 99 ~/ 100] - paper;
    final enough = max(dark, light) * 0.4;
    return [
      for (var x = 0; x < across; x++)
        () {
          var written = 0;
          // Without the edges, which can have some of the lines above and below.
          for (var y = _lineHeight ~/ 8; y < _lineHeight * 7 ~/ 8; y++) {
            if ((numbers[y * room + x] - paper).abs() > enough) written++;
          }
          return written < 2;
        }(),
    ];
  }

  /// The model also knows the wide forms of signs that stand between Chinese letters.
  static String _plain(String letter) {
    final code = letter.runes.first;
    if (code >= 0xff01 && code <= 0xff5e) return String.fromCharCode(code - 0xfee0);
    return switch (letter) {
      '。' => '.',
      '、' => ',',
      '一' || '－' || '—' || '–' || '−' => '-',
      _ => letter,
    };
  }

  /// The words of [line], where they are once the picture is level.
  static List<PictureWord> _wordsIn(
    TextLine line,
    double lineHeight,
    _Read read,
    double tilt,
    int width,
    int height,
  ) {
    final (:letters, :empty) = read;
    // As high as the font, which has room above and below the letters. So does the rectangle that was
    // found, by nearly as much.
    final high = lineHeight * 1.05;
    final words = <PictureWord>[];
    // Turned back around the middle of the picture.
    final dx = line.x - width / 2, dy = line.y - height / 2;
    final x = width / 2 + dx * cos(tilt) + dy * sin(tilt);
    final y = height / 2 + dy * cos(tilt) - dx * sin(tilt);
    double place(double part) => x + (part - 0.5) * line.width;

    // Half as wide as most letters of the line are, with the room between them.
    final steps = [
      for (var i = 1; i < letters.length; i++)
        if (!letters[i].isSpace && !letters[i - 1].isSpace)
          (letters[i].middle - letters[i - 1].middle) * line.width,
    ]..sort();
    final widest = steps.length < 3
        ? high * 0.26
        : (steps[steps.length ~/ 2] / 2).clamp(high * 0.15, high * 0.35);

    /// Where the letter at [i] ends and the next one that isn't a space starts. The model only knows
    /// about where a letter is, so this looks for the widest room between the two.
    (double, double) between(int i, int next) {
      final from = letters[i].middle, to = letters[next].middle;
      final half = min(widest, (to - from) * line.width / 2);
      var start = 0, best = 0;
      for (var at = (from * empty.length).floor(), first = at; at < to * empty.length; at++) {
        if (at >= empty.length || !empty[at]) {
          first = at + 1;
        } else if (at + 1 - first > best) {
          (start, best) = (first, at + 1 - first);
        }
      }
      final room = best / empty.length * line.width;
      // A letter has a little room of its own at each side.
      final own = high * 0.04;
      if (room <= own * 2) return (place(from) + half, place(to) - half);
      // A dot or a bracket takes less than its room in some fonts.
      return (
        max(place(start / empty.length) + own, place(from) + half),
        min(place((start + best) / empty.length) - own, place(to) - half),
      );
    }

    var word = <PictureLetter>[];
    void end() {
      if (word.isNotEmpty) words.add(PictureWord(word, y - high / 2, y + high / 2));
      word = [];
    }

    double? left;
    for (final (i, (:text, :sure, :middle)) in letters.indexed) {
      if (text.trim().isEmpty) continue;
      var next = i + 1;
      while (next < letters.length && letters[next].isSpace) {
        next++;
      }
      final from = left ?? place(middle) - widest;
      if (next == letters.length) {
        word.add(PictureLetter(text, sure, from, place(middle) + widest));
        break;
      }
      final (right, start) = between(i, next);
      word.add(PictureLetter(text, sure, min(from, right), right));
      left = start;
      // Two columns can be found as one line, and the model doesn't always say that there is room.
      if (next > i + 1 || start - right > high * 0.45) end();
    }
    end();
    return words;
  }
}

/// A letter with how sure the model is of it, and where its middle is as a part of the line.
typedef _Letter = ({String text, double sure, double middle});

/// The letters of a line, and which of its columns of pixels have nothing written in them.
typedef _Read = ({List<_Letter> letters, List<bool> empty});

extension on _Letter {
  bool get isSpace => text.trim().isEmpty;
}
