import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import 'glyph.dart';
import 'pressable.dart';

/// Where a person types one line.
class Input extends StatelessWidget {
  const Input({
    required this.label,
    this.hint,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.style,
    this.corrects = true,
    this.isSecret = false,
    this.canClear = false,
    super.key,
  });

  /// What VoiceOver calls it.
  final String label;

  /// What it shows while it is empty. Null is [label].
  final String? hint;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onChanged, onSubmitted;

  /// On top of the usual text.
  final TextStyle? style;

  /// Whether the phone may change what is typed. It takes names of shops for mistakes.
  final bool corrects;

  /// Whether to show dots instead of what is typed.
  final bool isSecret;

  /// Whether it has a cross that empties it, once there is something in it. It needs a [controller]
  /// then, and [onChanged] hears of it.
  final bool canClear;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    OutlineInputBorder edge(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Sizes.buttonRadius),
      borderSide: BorderSide(color: color, width: width),
    );
    final text = DefaultTextStyle.of(context).style.merge(style);
    return Semantics(
      // Or what is around it becomes part of it, and macOS shows VoiceOver nothing that is in a field.
      container: true,
      label: label,
      hint: hint,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: isSecret,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: text,
        autocorrect: corrects,
        enableSuggestions: corrects,
        cursorWidth: 1.5,
        cursorOpacityAnimates: !MediaQuery.disableAnimationsOf(context),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: tones.sunk,
          hoverColor: Colors.transparent,
          contentPadding: isPhone(context)
              ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
              : const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          // VoiceOver would say it twice.
          hint: ExcludeSemantics(
            child: Text(
              hint ?? label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.copyWith(color: tones.ink3),
            ),
          ),
          suffixIcon: canClear ? _Clear(controller!, onChanged) : null,
          suffixIconConstraints: const BoxConstraints(),
          enabledBorder: edge(tones.line, 1),
          focusedBorder: edge(tones.lead, 2),
        ),
      ),
    );
  }
}

class _Clear extends StatelessWidget {
  const _Clear(this.controller, this.onChanged);
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => value.text.isEmpty
        ? const SizedBox.shrink()
        // Escape does the same, so Tab goes past it.
        : ExcludeFocus(
            child: Pressable(
              onPressed: () {
                controller.clear();
                onChanged?.call('');
              },
              label: 'Clear search',
              builder: (context, state) => Padding(
                padding: isPhone(context)
                    ? const EdgeInsets.fromLTRB(14, 13, 14, 13)
                    : const EdgeInsets.fromLTRB(6, 7, 9, 7),
                child: GlyphIcon(
                  Glyph.cross,
                  size: isPhone(context) ? 16 : 13,
                  color: state.isHovered ? context.tones.ink : context.tones.ink3,
                ),
              ),
            ),
          ),
  );
}

/// The search field at the top of a screen. Escape empties it.
class SearchField extends StatelessWidget {
  const SearchField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.width = 230,
    super.key,
  });
  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  /// Give it one, so that Find in the menu can go there. See `Finder`.
  final FocusNode? focusNode;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Actions(
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (intent) {
            // With nothing to empty, the key is for what is around it.
            if (controller.text.isEmpty) return Actions.maybeInvoke(context, intent);
            controller.clear();
            onChanged('');
            return null;
          },
        ),
      },
      child: Input(
        label: label,
        controller: controller,
        focusNode: focusNode,
        canClear: true,
        onChanged: onChanged,
      ),
    ),
  );
}
