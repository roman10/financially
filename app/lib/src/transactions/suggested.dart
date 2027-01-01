import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// A category that the app is sure of and nobody has said yet. Its edge is dashed, so that it doesn't
/// look like one that somebody chose.
class Suggested extends StatelessWidget {
  const Suggested(this.name, {this.isReady = false, super.key});
  final String name;

  /// Whether a press would take it, and the pointer or the keyboard is there.
  final bool isReady;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return CustomPaint(
      painter: DashedEdge(isReady ? tones.lead : tones.line2, stroke: 1, radius: 11),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (isReady) GlyphIcon(Glyph.tick, size: 12, color: tones.lead, stroke: 2),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Type.small.copyWith(color: isReady ? tones.lead : tones.ink2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Remembers which suggestions the person took, for a list whose next answer isn't there yet. The
/// ledger can need a second, and it would look as if nothing happened.
mixin Accepting<T extends StatefulWidget> on State<T> {
  final _accepted = <String>{};
  List<TransactionRow>? _rows;

  /// Runs for as long as another tap can belong to the one that took a suggestion. The tick is gone
  /// by then, and what is in its place isn't what the person means.
  Timer? _doubleTap;
  bool _hasMoved = false;

  bool get isDoubleTap => _doubleTap != null;

  /// Whether other rows have come under the finger or the pointer since then.
  bool get isDoubleTapElsewhere => isDoubleTap && _hasMoved;

  bool isAccepted(TransactionRow row) => row.suggestion != null && _accepted.contains(row.entryId);

  /// Files it with [file], which says whether it could. Does nothing if that is on its way already.
  Future<void> accept(
    TransactionRow row,
    Future<bool> Function() file, {
    required bool isTap,
  }) async {
    if (isTap && isDoubleTapElsewhere) return;
    if (!_accepted.add(row.entryId)) return;
    if (isTap) {
      _doubleTap?.cancel();
      _doubleTap = Timer(kDoubleTapTimeout, () => _doubleTap = null);
      _hasMoved = false;
    }
    setState(() {});
    final isFiled = await file();
    if (mounted && !isFiled) setState(() => _accepted.remove(row.entryId));
  }

  /// The same for what is suggested, in the ledger of the app.
  void take(TransactionRow row, {required bool isTap}) => unawaited(
    accept(row, () async {
      final change = FileUnder([row.entryId], row.suggestion!.account);
      return (await App.of(context).ledger.change(change))?.undo != null;
    }, isTap: isTap),
  );

  /// Shows all about it, unless the tap belongs to the one that took a suggestion.
  void open(TransactionRow row) {
    if (!isDoubleTap) App.of(context).places.open(TransactionsPlace(entryId: row.entryId));
  }

  /// The answer has [rows], and nothing happens if it is still the last one. Those it no longer
  /// suggests anything for are filed, and can be suggested again after an Undo.
  void forgetAccepted(List<TransactionRow> rows) {
    if (identical(rows, _rows)) return;
    _rows = rows;
    _hasMoved = true;
    if (_accepted.isEmpty) return;
    final open = {
      for (final row in rows)
        if (row.suggestion != null) row.entryId,
    };
    _accepted.removeWhere((id) => !open.contains(id));
  }

  @override
  void dispose() {
    _doubleTap?.cancel();
    super.dispose();
  }
}
