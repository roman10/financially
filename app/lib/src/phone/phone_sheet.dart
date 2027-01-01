import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'phone_scale.dart';

/// Shows something over the lower part of the phone, the dock included. Null if the person closed it.
Future<T?> showPhoneSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      // Over the tabs too.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tones.paper,
      barrierLabel: 'Close',
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      // It is above the frame, so it needs the size of the phone's text itself.
      builder: (context) => PhoneScale(child: Builder(builder: builder)),
    );

/// Things to choose from in a sheet, below its [title].
class SheetList extends StatelessWidget {
  const SheetList({required this.title, required this.children, super.key});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 22, 12, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Semantics(header: true, child: Text(title, style: Type.question)),
          ),
          ...children,
        ],
      ),
    ),
  );
}

/// Over more things to choose from, further down in a [SheetList].
class SheetHeading extends StatelessWidget {
  const SheetHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 22, 10, 8),
    child: Semantics(header: true, child: Text(text, style: Type.title)),
  );
}

/// One of the things in a [SheetList], with a tick if it is chosen.
class SheetChoice extends StatelessWidget {
  const SheetChoice({
    required this.label,
    required this.isSelected,
    required this.onPressed,
    required this.child,
    super.key,
  });

  /// For VoiceOver.
  final String label;
  final bool isSelected;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Pressable(
      onPressed: onPressed,
      isSelected: isSelected,
      label: label,
      radius: 12,
      builder: (context, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? tones.sunk : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          child: Row(
            spacing: 14,
            children: [
              Expanded(child: child),
              if (isSelected) GlyphIcon(Glyph.tick, size: 20, stroke: 2, color: tones.lead),
            ],
          ),
        ),
      ),
    );
  }
}
