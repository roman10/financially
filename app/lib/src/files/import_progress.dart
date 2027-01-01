import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../shell/window.dart';

/// How far the import is that runs now. Escape cancels it too.
class ImportRunning extends StatelessWidget {
  const ImportRunning(this.progress, {required this.onCancelled, super.key});
  final ImportProgress progress;

  /// Null once it can't be cancelled any more.
  final VoidCallback? onCancelled;

  @override
  Widget build(BuildContext context) {
    final ImportProgress(:done, :count, :file) = progress;
    final tones = context.tones;
    final isSaving = count > 0 && done == count;
    final (title, about) = switch (count) {
      0 => ('Looking for files', ''),
      _ when isSaving => ('${counted(count, 'file')} read', 'Putting them together'),
      _ => ('$done of ${counted(count, 'file')} read', file),
    };
    final page = BelowWindowButtons(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: CustomPaint(
          painter: DashedEdge(tones.line2),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    liveRegion: isSaving,
                    child: Text(title, style: Type.large, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 22),
                  Semantics(
                    label: 'Import',
                    value: count == 0 ? null : '${100 * done ~/ count}%',
                    child: PartBar(count == 0 ? 0 : done / count),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    about,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: tones.ink3),
                  ),
                  if (onCancelled case final onCancelled?)
                    Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: Button('Cancel', isQuiet: true, hint: 'esc', onPressed: onCancelled),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): ?onCancelled},
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        // Without it VoiceOver takes all of the page for one thing.
        child: Semantics(explicitChildNodes: true, child: page),
      ),
    );
  }
}

/// How much of something is done.
class PartBar extends StatelessWidget {
  const PartBar(this.part, {super.key});
  final double part;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 420),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: ColoredBox(
          color: context.tones.line,
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: motion(context, 120),
              widthFactor: part,
              heightFactor: 1,
              child: ColoredBox(color: context.tones.lead),
            ),
          ),
        ),
      ),
    ),
  );
}
