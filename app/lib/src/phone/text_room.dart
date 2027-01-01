import 'package:flutter/widgets.dart';

/// How large a text will be, for whatever depends on what fits beside or below each other.
Size sizeOfText(
  BuildContext context,
  String text,
  TextStyle style, {
  double maxWidth = double.infinity,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout(maxWidth: maxWidth);
  final size = Size(painter.width.ceilToDouble(), painter.height);
  painter.dispose();
  return size;
}
