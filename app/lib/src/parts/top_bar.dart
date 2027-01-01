import 'package:material_ui/material_ui.dart';

import '../safety/hidden_amounts.dart';
import '../shell/window.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'panel.dart';

/// The bar at the top of every screen: its name, and what belongs to the whole screen.
class TopBar extends StatelessWidget {
  const TopBar(
    this.title, {
    this.beside,
    this.children = const [],
    this.hint,
    this.hasEye = true,
    super.key,
  });
  final String title;

  /// Beside the title, such as the month that the screen is about.
  final Widget? beside;

  /// From the left of what is at the right, such as the search field.
  final List<Widget> children;

  /// How to use the screen, in a few words at the right.
  final String? hint;

  /// Whether the eye that hides amounts is at the end, where it is on every screen that has some.
  final bool hasEye;

  /// How much of the bar the eye takes, with the space before it.
  static const eyeRoom = AmountsEye.size + _between;
  static const _between = 14.0;

  /// Where the title begins, which is further to the right if the window's buttons are before it.
  static double startOf(BuildContext context) =>
      WindowButtons.areOverScreen(context) ? WindowButtons.beside : Sizes.edge;

  @override
  Widget build(BuildContext context) => WindowHandle(
    child: SizedBox(
      height: Sizes.topBar,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: startOf(context), right: Sizes.edge),
              child: Row(
                spacing: _between,
                children: [
                  Expanded(
                    child: Row(
                      spacing: _between,
                      children: [
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: IgnorePointer(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Type.title,
                              ),
                            ),
                          ),
                        ),
                        ?beside,
                      ],
                    ),
                  ),
                  if (hint case final hint?)
                    IgnorePointer(
                      child: Text(hint, style: TextStyle(color: context.tones.ink3)),
                    ),
                  ...children,
                  if (hasEye) const AmountsEye(),
                ],
              ),
            ),
          ),
          const Rule(),
        ],
      ),
    ),
  );
}
