import 'package:flutter/widgets.dart';

/// Figtree in a [size], with its weight (300 to 900). [spacing] is a part of the size. Leave out the
/// colour to take the one around it.
TextStyle type(
  double size, {
  double weight = 400,
  double spacing = 0,
  double? height,
  Color? color,
}) => TextStyle(
  fontSize: size,
  fontVariations: [FontVariation.weight(weight)],
  letterSpacing: spacing * size,
  height: height,
  color: color,
);

/// Fraunces Bold, for the few large headings and the one large number of a screen. It has no digits of
/// one width, so not for amounts that stand below each other.
TextStyle _serif(double size, {required double height}) => TextStyle(
  fontFamily: 'Fraunces',
  fontSize: size,
  fontVariations: [
    const FontVariation.weight(700),
    FontVariation.opticalSize(size),
    const FontVariation('SOFT', 0),
    const FontVariation('WONK', 0),
  ],
  letterSpacing: -0.01 * size,
  height: height,
);

/// The sizes of text that several screens use.
abstract final class Type {
  /// What everything starts from. Digits are all as wide as each other, so that columns line up.
  static final base = type(13, height: 1.4).copyWith(
    fontFamily: 'Figtree',
    leadingDistribution: TextLeadingDistribution.even,
    fontFeatures: const [FontFeature.tabularFigures(), FontFeature.liningFigures()],
    decoration: TextDecoration.none,
  );

  static final body = type(13);

  /// The name of something in a list.
  static final name = type(13, weight: 530);
  static final strong = type(13, weight: 600);
  static final label = type(13, weight: 580);
  static final small = type(12);

  /// Above a group in a list.
  static final group = type(12, weight: 560);

  /// Above a part of a screen.
  static final heading = type(14, weight: 620);

  /// At the top of a screen.
  static final title = type(16, weight: 620);

  /// The question or the name that a screen is about.
  static final question = _serif(25, height: 1.2);
  static final large = _serif(31, height: 1.15);

  /// The one number that a screen is about.
  static final figure = _serif(46, height: 1.05);

  /// One of several numbers that a screen is about.
  static final smallFigure = type(30, weight: 640, spacing: -0.02, height: 1.15);

  /// Beancount text.
  static const code = TextStyle(
    fontFamily: 'Menlo',
    // Android has no Menlo.
    fontFamilyFallback: ['monospace'],
    fontSize: 11.5,
    height: 1.6,
    letterSpacing: 0,
    fontVariations: [],
    fontFeatures: [],
  );
}
