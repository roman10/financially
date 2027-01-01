import 'package:material_ui/material_ui.dart';

import 'tones.dart';
import 'type.dart';

ThemeData themeOf(Tones tones, Brightness brightness) {
  final text = Type.base.copyWith(color: tones.ink);
  return ThemeData(
    brightness: brightness,
    extensions: [tones],
    colorScheme: ColorScheme.fromSeed(seedColor: tones.lead, brightness: brightness).copyWith(
      primary: tones.lead,
      onPrimary: tones.onLead,
      surface: tones.paper,
      onSurface: tones.ink,
      error: tones.gap,
    ),
    scaffoldBackgroundColor: tones.paper,
    canvasColor: tones.paper,
    fontFamily: 'Figtree',
    // The app's own sizes are already those of a Mac, and a phone has its own scale.
    visualDensity: VisualDensity.standard,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: tones.lead,
      selectionColor: tones.quiet.withValues(alpha: 0.38),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: tones.ink, borderRadius: BorderRadius.circular(7)),
      textStyle: text.merge(type(12.5, height: 1.35, color: tones.onInk)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      constraints: const BoxConstraints(maxWidth: 240),
      waitDuration: const Duration(milliseconds: 400),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(7),
      radius: const Radius.circular(4),
      crossAxisMargin: 2,
      thumbColor: WidgetStatePropertyAll(tones.ink3.withValues(alpha: 0.5)),
    ),
  );
}

/// Whether the app runs on a phone, where fingers need more room than a pointer.
bool isPhone(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.iOS || TargetPlatform.android => true,
  _ => false,
};

/// Whether the text is so large that two things beside each other have too little room. Then they go
/// below each other.
bool hasLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) > 1.5;

/// How long something moves. No time at all if the person wants less motion.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: milliseconds);
