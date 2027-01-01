import 'package:material_ui/material_ui.dart';

/// The colours of the app, from the brand's own tokens, with a few between them. Get them with
/// `context.tones`. Each says one thing: plum is what to press and what is chosen, green is money that
/// came in, and red is only for what is missing or wrong.
@immutable
class Tones extends ThemeExtension<Tones> {
  const Tones._({
    required this.ground,
    required this.paper,
    required this.sunk,
    required this.chosen,
    required this.open,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.line,
    required this.line2,
    required this.lead,
    required this.onLead,
    required this.proof,
    required this.proofWash,
    required this.cameIn,
    required this.gap,
    required this.gapWash,
    required this.onInk,
    required this.quiet,
    required this.band,
    required this.wentOut,
    required this.prices,
  });

  /// Behind the sidebar.
  final Color ground;

  /// Behind the screens.
  final Color paper;

  /// Behind panels and search fields, and under the pointer in a list.
  final Color sunk;

  /// Behind what is chosen in a list or a menu. In the dark it is lighter than what is around it,
  /// because [ground] can hardly be told from [paper] there.
  final Color chosen;

  /// Behind the open screen in the sidebar. On [ground], [chosen] can't be seen in the light, and
  /// [paper] hardly in the dark.
  final Color open;

  /// Text, from the most to the least important.
  final Color ink, ink2, ink3;

  /// Lines between things, and edges of things to press.
  final Color line, line2;

  /// What to press, what is chosen, and what a chart is about. Then the text on it.
  final Color lead, onLead;

  /// What adds up.
  final Color proof, proofWash;

  /// Money that came in.
  final Color cameIn;

  /// What is missing or wrong.
  final Color gap, gapWash;

  /// Text on [ink].
  final Color onInk;

  /// A month that adds up, where there are many of them. It stands out from [paper] and [sunk] by at
  /// least 3 to 1, so that everybody can see it.
  final Color quiet;

  /// A usual month, behind this one.
  final Color band;

  /// In a chart, money that went out, and what prices did. Unlike [line2] and [quiet], they are dark
  /// enough to be seen by themselves: three to one, also on [chosen].
  final Color wentOut, prices;

  /// The line in a file that a number comes from. The same in the dark, like a real marker.
  static const mark = Color(0xFFFFC9A6), onMark = Color(0xFF211B1E);

  /// A page of a bank, which stays white in the dark.
  static const page = Color(0xFFFFFFFF);
  static const onPage = Color(0xFF211B1E), onPage2 = Color(0xFF5D5659);

  /// Below a page, so that its edge shows on any ground.
  static const shadow = Color(0x33211B1E);

  /// The line under the pointer in a file.
  static const hovered = Color(0xFFFFEBDF);

  static const light = Tones._(
    ground: Color(0xFFF0ECEE),
    paper: Color(0xFFFFFFFF),
    sunk: Color(0xFFF6F5F6),
    chosen: Color(0xFFF0ECEE),
    open: Color(0xFFFFFFFF),
    ink: Color(0xFF211B1E),
    ink2: Color(0xFF5D5659),
    ink3: Color(0xFF6D6569),
    line: Color(0xFFDAD6D8),
    line2: Color(0xFFBFB8BC),
    lead: Color(0xFF6F1D4D),
    onLead: Color(0xFFFFFFFF),
    proof: Color(0xFF4A5058),
    proofWash: Color(0xFFECEEF0),
    cameIn: Color(0xFF17704A),
    gap: Color(0xFFC5221A),
    gapWash: Color(0xFFFDEAE8),
    onInk: Color(0xFFFFFFFF),
    quiet: Color(0xFF868F98),
    band: Color(0xFFE1DCDF),
    wentOut: Color(0xFF8F868A),
    prices: Color(0xFF74879A),
  );

  static const dark = Tones._(
    ground: Color(0xFF110D0F),
    paper: Color(0xFF181315),
    sunk: Color(0xFF241C20),
    chosen: Color(0xFF362C31),
    open: Color(0xFF362C31),
    ink: Color(0xFFF4EFF2),
    ink2: Color(0xFFBAB0B5),
    ink3: Color(0xFF9F949A),
    line: Color(0xFF362C31),
    line2: Color(0xFF64555D),
    lead: Color(0xFFE6B0DC),
    onLead: Color(0xFF3B0C2B),
    proof: Color(0xFFB4BCC6),
    proofWash: Color(0xFF2A2D33),
    cameIn: Color(0xFF74D3A2),
    gap: Color(0xFFFF9076),
    gapWash: Color(0xFF451A18),
    onInk: Color(0xFF211B1E),
    quiet: Color(0xFF656E79),
    band: Color(0xFF42363C),
    wentOut: Color(0xFF887780),
    prices: Color(0xFF7A8797),
  );

  // The two never blend: the app switches at once, like the rest of the Mac.
  @override
  Tones copyWith() => this;
  @override
  Tones lerp(Tones? other, double t) => t < 0.5 ? this : other ?? this;
}

extension ToneContext on BuildContext {
  Tones get tones => Theme.of(this).extension<Tones>()!;
}
