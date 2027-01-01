import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'lines.dart';

/// A picture of [width] times [height] pixels of four bytes each: blue, green, red, and one that isn't
/// used.
class Pixels {
  const Pixels(this.width, this.height, this.bytes);
  final int width, height;
  final Uint8List bytes;

  /// The whole picture as [across] times [down] numbers for each color, as the models want them.
  /// Each is the average of the pixels it stands for, so that thin strokes stay.
  void shrinkInto(Pointer<Float> to, int across, int down) {
    final plane = across * down, out = to.asTypedList(plane * 3);
    for (var y = 0; y < down; y++) {
      final top = y * height ~/ down, bottom = max(top + 1, (y + 1) * height ~/ down);
      for (var x = 0; x < across; x++) {
        final left = x * width ~/ across, right = max(left + 1, (x + 1) * width ~/ across);
        var blue = 0, green = 0, red = 0;
        for (var row = top; row < bottom; row++) {
          for (
            var at = (row * width + left) * 4, end = (row * width + right) * 4;
            at < end;
            at += 4
          ) {
            blue += bytes[at];
            green += bytes[at + 1];
            red += bytes[at + 2];
          }
        }
        final half = (bottom - top) * (right - left) * 127.5, i = y * across + x;
        out[i] = blue / half - 1;
        out[plane + i] = green / half - 1;
        out[plane * 2 + i] = red / half - 1;
      }
    }
  }

  /// [line] turned upright, as [across] times [down] numbers for each color. [room] is how many
  /// there are in a row. The rest of it is left as it is.
  void cutInto(Pointer<Float> to, TextLine line, int across, int down, int room) {
    final plane = room * down, out = to.asTypedList(plane * 3);
    final step = line.width / across, drop = line.height / down;
    // Several samples for each number, if it stands for several pixels.
    final columns = max(1, step.round()), rows = max(1, drop.round());
    final half = columns * rows * 127.5;
    for (var y = 0; y < down; y++) {
      for (var x = 0; x < across; x++) {
        var blue = 0.0, green = 0.0, red = 0.0;
        for (var r = 0; r < rows; r++) {
          for (var c = 0; c < columns; c++) {
            final (px, py) = line.at(
              (x + (c + 0.5) / columns) * step - line.width / 2,
              (y + (r + 0.5) / rows) * drop - line.height / 2,
            );
            // Between the middles of four pixels.
            final fx = (px - 0.5).clamp(0.0, width - 1.0), fy = (py - 0.5).clamp(0.0, height - 1.0);
            final left = fx.floor(), top = fy.floor();
            final right = min(left + 1, width - 1), bottom = min(top + 1, height - 1);
            final dx = fx - left, dy = fy - top;
            final a = (top * width + left) * 4, b = (top * width + right) * 4;
            final e = (bottom * width + left) * 4, f = (bottom * width + right) * 4;
            final wa = (1 - dx) * (1 - dy), wb = dx * (1 - dy), we = (1 - dx) * dy, wf = dx * dy;
            blue += bytes[a] * wa + bytes[b] * wb + bytes[e] * we + bytes[f] * wf;
            green += bytes[a + 1] * wa + bytes[b + 1] * wb + bytes[e + 1] * we + bytes[f + 1] * wf;
            red += bytes[a + 2] * wa + bytes[b + 2] * wb + bytes[e + 2] * we + bytes[f + 2] * wf;
          }
        }
        final i = y * room + x;
        out[i] = blue / half - 1;
        out[plane + i] = green / half - 1;
        out[plane * 2 + i] = red / half - 1;
      }
    }
  }
}
