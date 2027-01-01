import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'buttons.dart';

/// Shows a [Sheet] over the whole window. Escape and a click beside it close it, with null.
///
/// Without [closesBeside] only a button closes it.
Future<T?> showSheet<T>(
  NavigatorState navigator,
  WidgetBuilder builder, {
  bool closesBeside = true,
}) => showGeneralDialog<T>(
  context: navigator.context,
  barrierDismissible: closesBeside,
  barrierLabel: closesBeside ? 'Close' : null,
  barrierColor: const Color(0x66211B1E),
  transitionDuration: motion(navigator.context, 120),
  transitionBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => builder(context),
);

/// A question or a few fields that have to be dealt with before the window can be used again.
class Sheet extends StatelessWidget {
  const Sheet({
    required this.title,
    required this.actions,
    this.text,
    this.trouble,
    this.children = const [],
    this.width = 460,
    super.key,
  });
  final String title;
  final String? text;

  /// Why it couldn't be done.
  final String? trouble;
  final List<Widget> children;

  /// The one that does it is the last.
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Center(
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: title,
        child: Container(
          width: width,
          margin: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: tones.paper,
            border: Border.all(color: tones.line),
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(color: Tones.shadow, blurRadius: 40, offset: Offset(0, 14)),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(header: true, child: Text(title, style: Type.question)),
                if (text case final text?)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(text, style: type(14, color: tones.ink2)),
                  ),
                if (children.isNotEmpty) const SizedBox(height: 18),
                ...children,
                if (trouble case final trouble?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(trouble, style: TextStyle(color: tones.gap)),
                    ),
                  ),
                const SizedBox(height: 22),
                Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 10, children: actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Closes the sheet without doing anything.
class CancelButton extends StatelessWidget {
  const CancelButton({this.label = 'Cancel', this.autofocus = false, super.key});
  final String label;

  /// For a question where return should do no harm.
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Button(
    label,
    isQuiet: true,
    autofocus: autofocus,
    onPressed: () => Navigator.of(context).pop(),
  );
}
