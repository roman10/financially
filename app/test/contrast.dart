import 'dart:math';
import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// That texts stand out as much as WCAG asks for.
///
/// Flutter's `textContrastGuideline` takes the two colours that are there most, one light and one dark, from
/// a picture with a pixel for each point. A thin letter of 10 points has hardly a pixel of its own colour
/// there, and which one wins depends on how the system draws. So this takes a picture four times as large.
const textStandsOut = _TextStandsOut();

class _TextStandsOut extends AccessibilityGuideline {
  const _TextStandsOut();
  static const _scale = 4;

  @override
  String get description => 'Text has enough contrast';

  @override
  Future<Evaluation> evaluate(WidgetTester tester) async {
    var result = const Evaluation.pass();
    for (final view in tester.binding.renderViews) {
      final layer = view.debugLayer! as OffsetLayer;
      final (:bytes, :width, :height) = (await tester.binding.runAsync(() async {
        final ratio = _scale / view.flutterView.devicePixelRatio;
        final image = await layer.toImage(view.paintBounds, pixelRatio: ratio);
        final bytes = (await image.toByteData())!;
        image.dispose();
        return (bytes: bytes, width: image.width, height: image.height);
      }))!;
      final labels = <String>{};
      void add(SemanticsNode node) {
        final flags = node.flagsCollection;
        if (node.isInvisible || flags.isHidden || flags.isEnabled == Tristate.isFalse) return;
        final SemanticsData(:label, :value) = node.getSemanticsData();
        labels.add(label.isEmpty ? value : label);
        node.visitChildren((child) {
          add(child);
          return true;
        });
      }

      add(view.owner!.semanticsOwner!.rootSemanticsNode!);
      for (final label in labels.where((label) => label.trim().isNotEmpty)) {
        for (final element in find.text(label).hitTestable().evaluate()) {
          final box = element.renderObject! as RenderBox;
          final Rect(:left, :top, :right, :bottom) = MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
          final colors = <int, int>{};
          final endX = min(width, (right * _scale).ceil()),
              endY = min(height, (bottom * _scale).ceil());
          for (var y = max(0, (top * _scale).floor()); y < endY; y++) {
            for (var x = max(0, (left * _scale).floor()); x < endX; x++) {
              final color = bytes.getUint32((y * width + x) * 4);
              colors[color] = (colors[color] ?? 0) + 1;
            }
          }
          if (colors.isEmpty) continue;
          final ratio = _contrastOf(colors), size = _sizeOf(element);
          if (ratio >= (size >= 18 ? 3 : 4.5)) continue;
          result += Evaluation.fail('“$label” has a contrast of ${ratio.toStringAsFixed(2)}.');
        }
      }
    }
    return result;
  }

  static double _sizeOf(Element element) => switch (element.widget) {
    Text(:final style) => DefaultTextStyle.of(element).style.merge(style).fontSize ?? 14,
    EditableText(:final style) => style.fontSize ?? 14,
    _ => 14,
  };

  /// Between the colour that is there most, which is behind the text, and the one that is there most of
  /// those on the other side of the average.
  static double _contrastOf(Map<int, int> colors) {
    Color colorOf(int rgba) => Color(rgba >> 8 | 0xff000000);
    final light = {for (final color in colors.keys) color: colorOf(color).computeLuminance()};
    final all = colors.values.fold(0, (a, b) => a + b);
    final average = colors.entries.fold(0.0, (sum, it) => sum + light[it.key]! * it.value) / all;
    double most(Iterable<int> some) =>
        some.isEmpty ? average : light[some.reduce((a, b) => colors[a]! >= colors[b]! ? a : b)]!;
    final bright = most(colors.keys.where((color) => light[color]! > average));
    final dark = most(colors.keys.where((color) => light[color]! <= average));
    return (bright + 0.05) / (dark + 0.05);
  }
}
