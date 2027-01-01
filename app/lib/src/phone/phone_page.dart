import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'page_button.dart';
import 'phone_dock.dart';
import 'sync_line.dart';
import 'whose_choice.dart';

/// Between the edge of the phone and what is on it.
const phoneEdge = 20.0;

/// Below the last thing on a page, so that it can be scrolled up from behind the dock.
double pageEnd(BuildContext context) => MediaQuery.paddingOf(context).bottom + 28;

/// So that short lists can be pulled down too.
const pullable = AlwaysScrollableScrollPhysics();

/// The top of every page on a phone, over what it shows. A page that another one led to has a way
/// back. The main pages have the eye that hides amounts and a [PageButton], both in the same place on
/// each of them, and say nothing of syncing while all is well.
class PhonePage extends StatelessWidget {
  const PhonePage({
    required this.title,
    required this.child,
    this.trailing,
    this.hasFade = true,
    this.whose,
    this.onWhose,
    super.key,
  });
  final String title;

  /// At the end of the top, on a page that another one led to.
  final Widget? trailing;

  /// Whether [child] fades out behind the dock. Otherwise it has a [DockFade] of its own.
  final bool hasFade;

  /// Whose money it is about, if a person can choose that with [onWhose]. On a main page the button in
  /// the top is for that. Otherwise [child] has [WhoseNames] where the names go. Whoever is chosen has
  /// to be in the first words of [child], because the button only has an initial.
  final Whose? whose;
  final ValueChanged<Whose>? onWhose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final canGoBack = ModalRoute.of(context)?.canPop ?? false;
    final body = hasFade ? Stack(fit: StackFit.expand, children: [child, const DockFade()]) : child;
    return ColoredBox(
      color: context.tones.paper,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canGoBack) _pushedTop(context) else ...[_mainTop(context), const SyncTrouble()],
            Expanded(
              child: switch (whose) {
                final whose? when canGoBack => PageWhose(whose, onChanged: onWhose!, child: body),
                _ => body,
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _pushedTop(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 6, phoneEdge, 4),
    child: Row(
      spacing: 4,
      children: [
        Pressable(
          onPressed: () => Navigator.of(context).maybePop(),
          label: 'Back',
          builder: (context, _) =>
              const Padding(padding: EdgeInsets.all(12), child: GlyphIcon(Glyph.back, size: 20)),
        ),
        Expanded(
          child: _apart([
            Semantics(
              header: true,
              child: Text(
                title,
                // A name that a person gave can be long.
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Type.title,
              ),
            ),
            ?trailing,
          ]),
        ),
      ],
    ),
  );

  /// At both ends of a line, or below each other if they don't fit there.
  static Widget _apart(List<Widget> children) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: children,
  );

  /// The title, with what can be pressed at the other end, or below it if the text is large.
  Widget _mainTop(BuildContext context) {
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AmountsEye(),
        if (whose case final whose?) PageButton(whose, onChanged: onWhose!),
      ],
    );
    final title = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: PageButton.size),
      child: Align(
        heightFactor: 1,
        alignment: Alignment.centerLeft,
        child: Semantics(
          header: true,
          // One word that has to stay whole, however large the text is.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(this.title, maxLines: 1, style: Type.question),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Padding(
          // What is seen of the button ends where everything else does.
          padding: const EdgeInsets.fromLTRB(phoneEdge, 4, phoneEdge - PageButton.edge, 4),
          child: hasLargeText(context)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    Align(alignment: Alignment.centerRight, child: buttons),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: title),
                    buttons,
                  ],
                ),
        ),
        const Positioned(left: 0, right: 0, bottom: 0, child: SyncProgress()),
      ],
    );
  }
}
