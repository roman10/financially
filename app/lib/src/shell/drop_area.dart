import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../files/take_files.dart';
import '../ledger/ledger_switcher.dart';
import '../parts/empty_state.dart';
import '../safety/safety.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import '../theme/type.dart';

/// Lets files be dropped anywhere in the window, and says so while they are over it.
class DropArea extends StatefulWidget {
  const DropArea({required this.child, super.key});
  final Widget child;

  @override
  State<DropArea> createState() => _DropAreaState();
}

class _DropAreaState extends State<DropArea> {
  bool _isOver = false;

  Future<void> _take(List<DropItem> files) => takeFiles(
    App.of(context),
    TakenFiles(
      [for (final file in files) file.path],
      copies: [
        for (final file in files)
          if (file.fromPromise) file.path,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final App(:switcher) = App.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([switcher, Safety.of(context)]),
      builder: (context, _) => _build(context, switcher),
    );
  }

  Widget _build(BuildContext context, LedgerSwitcher? switcher) => DropTarget(
    // Files that are dropped come from the system, past whatever covers the window.
    enable: !(switcher?.isSheetOpen ?? false) && !Safety.of(context).isLocked,
    onDragEntered: (_) => setState(() => _isOver = true),
    onDragExited: (_) => setState(() => _isOver = false),
    onDragDone: (drop) {
      setState(() => _isOver = false);
      unawaited(_take(drop.files));
    },
    child: Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _isOver ? 1 : 0,
              duration: motion(context, 100),
              child: ExcludeSemantics(
                excluding: !_isOver,
                child: _DropHere(
                  switcher != null && switcher.isMany
                      ? 'Drop to add to ${switcher.current.title}'
                      : 'Drop to import',
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _DropHere extends StatelessWidget {
  const _DropHere(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return ColoredBox(
      color: tones.paper.withValues(alpha: 0.92),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: CustomPaint(
          painter: DashedEdge(tones.ink3),
          child: Center(
            child: Text(text, textAlign: TextAlign.center, style: Type.large),
          ),
        ),
      ),
    );
  }
}
