import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import 'glyph.dart';
import 'pressable.dart';

/// Goes back and forth in time, around the name of what is shown.
class Steps extends StatelessWidget {
  const Steps({
    required this.onEarlier,
    required this.onLater,
    required this.child,
    this.of = '',
    super.key,
  });

  /// Null if there is nothing more that way.
  final VoidCallback? onEarlier, onLater;

  /// What one step is, for VoiceOver, such as `month`.
  final String of;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _arrow(Glyph.back, 'Earlier', onEarlier),
      Expanded(child: child),
      _arrow(Glyph.forward, 'Later', onLater),
    ],
  );

  Widget _arrow(Glyph glyph, String label, VoidCallback? onPressed) => Pressable(
    onPressed: onPressed,
    label: of.isEmpty ? label : '$label $of',
    radius: Sizes.rowRadius,
    builder: (context, state) => Padding(
      padding: EdgeInsets.all(isPhone(context) ? 16 : 8),
      child: Opacity(
        opacity: state.isEnabled ? 1 : 0.35,
        child: GlyphIcon(
          glyph,
          size: isPhone(context) ? 16 : 13,
          color: state.isHovered ? context.tones.ink : context.tones.ink2,
        ),
      ),
    ),
  );
}
