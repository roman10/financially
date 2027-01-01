import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';

/// Something set apart from the text around it, such as what a file says.
class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    super.key,
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.tones.sunk,
      borderRadius: BorderRadius.circular(Sizes.buttonRadius),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// What a bank wrote, on white paper in the dark too. Texts in it are dark unless they say so.
class BankPaper extends StatelessWidget {
  const BankPaper({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    super.key,
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Tones.page,
    child: Padding(
      padding: padding,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Tones.onPage, height: 1.35),
        child: child,
      ),
    ),
  );
}

/// The yellow marker, over the line or the number that something comes from.
class Highlight extends StatelessWidget {
  const Highlight({required this.child, this.isOn = true, super.key});
  final Widget child;

  /// So that a text doesn't move when it is marked.
  final bool isOn;

  @override
  Widget build(BuildContext context) => !isOn
      ? child
      : DecoratedBox(
          decoration: const BoxDecoration(
            color: Tones.mark,
            borderRadius: BorderRadius.all(Radius.circular(1)),
            boxShadow: [BoxShadow(color: Tones.mark, spreadRadius: 2)],
          ),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Tones.onMark),
            child: child,
          ),
        );
}

/// The line between two parts of a screen.
class Rule extends StatelessWidget {
  const Rule({super.key}) : _isUpright = false;
  const Rule.upright({super.key}) : _isUpright = true;
  final bool _isUpright;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.tones.line,
    child: _isUpright
        ? const SizedBox(width: 1, height: double.infinity)
        : const SizedBox(height: 1, width: double.infinity),
  );
}

/// The name of a group in a list.
class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Text(text, style: Type.group.copyWith(color: context.tones.ink3)),
    ),
  );
}
