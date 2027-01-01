import 'package:material_ui/material_ui.dart';

import '../parts/toast_view.dart';
import '../screen.dart';
import 'phone_page.dart';

/// A page without the dock: what it is about, over the buttons that answer it, which are always in reach
/// of a thumb. Messages are between the two.
class AboveBar extends StatelessWidget {
  const AboveBar({
    required this.child,
    required this.bar,
    required this.showsToasts,
    this.isAboveKeyboard = false,
    super.key,
  });
  final Widget child;

  /// The first is as wide as there is room for. They are below each other if the text is large. Can be
  /// empty.
  final List<Widget> bar;

  /// Only the page on screen does.
  final bool showsToasts;

  /// For a page where something is typed. Below a sheet, nothing should move for its keyboard.
  final bool isAboveKeyboard;

  @override
  Widget build(BuildContext context) {
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        (isAboveKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            // A message in large text can be higher than what is above the bar.
            clipBehavior: Clip.none,
            children: [
              child,
              if (showsToasts)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 10,
                  child: Center(child: ToastView(App.of(context).toasts)),
                ),
            ],
          ),
        ),
        if (bar.isEmpty)
          SizedBox(height: bottom)
        else
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.tones.line)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(phoneEdge, 12, phoneEdge, 12 + bottom),
              child: hasLargeText(context)
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: bar,
                    )
                  : Row(
                      spacing: 10,
                      children: [
                        Expanded(child: bar.first),
                        ...bar.skip(1),
                      ],
                    ),
            ),
          ),
      ],
    );
  }
}
