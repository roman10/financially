import 'dart:math';
import 'dart:typed_data';

/// Where a line of text is: a rectangle around ([x], [y]) that can be tilted.
class TextLine {
  const TextLine(this.x, this.y, this.width, this.height, this.angle);
  final double x, y, width, height;

  /// How far it's turned clockwise, in radians. At most an eighth of a turn either way.
  final double angle;

  /// [along] the line from its middle, and [down] from there.
  (double, double) at(double along, double down) =>
      (x + along * cos(angle) - down * sin(angle), y + along * sin(angle) + down * cos(angle));
}

/// How likely a pixel has to be part of a line, and a whole line to be one.
const _pixel = 0.3, _line = 0.5;

/// The model marks the core of each line. This is how much is around that, as it was trained.
const _around = 1.6;

/// A page of small print has a few hundred.
const _mostLines = 3000;

/// The lines in what the first model says of a picture of [width] times [height] pixels.
List<TextLine> linesIn(Float32List likely, int width, int height) {
  final seen = Uint8List(width * height), waiting = <int>[], lines = <TextLine>[];
  for (var start = 0; start < likely.length; start++) {
    if (seen[start] != 0 || likely[start] <= _pixel) continue;
    // The first and the last pixel in each row are enough to find the rectangle.
    final first = <int, int>{}, last = <int, int>{};
    seen[start] = 1;
    waiting.add(start);
    while (waiting.isNotEmpty) {
      final at = waiting.removeLast(), x = at % width, y = at ~/ width;
      if (x < (first[y] ?? width)) first[y] = x;
      if (x > (last[y] ?? -1)) last[y] = x;
      for (var down = max(0, y - 1); down <= min(height - 1, y + 1); down++) {
        for (var across = max(0, x - 1); across <= min(width - 1, x + 1); across++) {
          final next = down * width + across;
          if (seen[next] != 0 || likely[next] <= _pixel) continue;
          seen[next] = 1;
          waiting.add(next);
        }
      }
    }
    final core = _smallest([
      for (final MapEntry(key: y, value: x) in first.entries) ...[
        Point(x.toDouble(), y.toDouble()),
        Point(last[y]!.toDouble(), y.toDouble()),
      ],
    ]);
    if (min(core.width, core.height) < 2) continue;
    if (_average(likely, width, height, core) < _line) continue;
    final more = core.width * core.height * _around / (2 * (core.width + core.height));
    lines.add(TextLine(core.x, core.y, core.width + 2 * more, core.height + 2 * more, core.angle));
    if (lines.length >= _mostLines) break;
  }
  return lines;
}

/// How likely the pixels in [line] are on average.
double _average(Float32List likely, int width, int height, TextLine line) {
  var sum = 0.0, count = 0;
  for (var down = -line.height / 2; down <= line.height / 2; down++) {
    for (var along = -line.width / 2; along <= line.width / 2; along++) {
      final (x, y) = line.at(along, down);
      final column = x.round(), row = y.round();
      if (column < 0 || column >= width || row < 0 || row >= height) continue;
      sum += likely[row * width + column];
      count++;
    }
  }
  return count == 0 ? 0 : sum / count;
}

/// The smallest rectangle around [points]. One of its sides lies on a side of the shape around them.
TextLine _smallest(List<Point<double>> points) {
  final shape = _hull(points);
  TextLine? best;
  for (var i = 0; i < shape.length; i++) {
    final from = shape[i], to = shape[(i + 1) % shape.length];
    // The side can be any of the four.
    var angle = atan2(to.y - from.y, to.x - from.x) % (pi / 2);
    if (angle > pi / 4) angle -= pi / 2;
    final c = cos(angle), s = sin(angle);
    var left = double.infinity, right = -left, top = left, bottom = -left;
    for (final Point(:x, :y) in shape) {
      final along = x * c + y * s, down = y * c - x * s;
      left = min(left, along);
      right = max(right, along);
      top = min(top, down);
      bottom = max(bottom, down);
    }
    final along = (left + right) / 2, down = (top + bottom) / 2;
    final one = TextLine(
      along * c - down * s,
      along * s + down * c,
      right - left,
      bottom - top,
      angle,
    );
    if (best == null || one.width * one.height < best.width * best.height) best = one;
  }
  return best!;
}

/// The corners of the shape that a string around [points] would have.
List<Point<double>> _hull(List<Point<double>> points) {
  final sorted = [...points]..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  if (sorted.length < 3) return sorted;
  List<Point<double>> half(Iterable<Point<double>> points) {
    final corners = <Point<double>>[];
    for (final point in points) {
      while (corners.length > 1) {
        final a = corners[corners.length - 2], b = corners.last;
        if ((b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) > 0) break;
        corners.removeLast();
      }
      corners.add(point);
    }
    return corners..removeLast();
  }

  final all = [...half(sorted), ...half(sorted.reversed)];
  return all.isEmpty ? [sorted.first] : all;
}
