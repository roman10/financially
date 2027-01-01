import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import 'days.dart';
import 'message.dart';
import 'names.dart';

/// A change that can be taken back.
typedef Past = ({String batchId, String label});

/// The newest change by a person that is still in effect. Null if there is none.
///
/// Reading the log back from the newest, an undo that was itself undone is passed over, so what it
/// took back counts again. What the app worked out by itself doesn't count, and neither does what an agent
/// changed: nobody who presses Undo expects that. It is taken back in the record, or at the transaction.
Past? lastChange(Ledger ledger) {
  // Nearly always one of the first, and the whole log can be long.
  for (var limit = 16; ; limit *= 16) {
    final undone = <String>{}, batches = ledger.changes.log(limit: limit, withChanges: false);
    for (final Batch(:id, :label, :actor, :undoes) in batches) {
      if (undone.contains(id) || actor != Actor.person) continue;
      if (undoes == null) return (batchId: id, label: label);
      undone.add(undoes);
    }
    if (batches.length < limit) return null;
  }
}

/// The [label] of a change as people read it. The ledger, which doesn't know what accounts are
/// called on screen, writes `Assets:DBS:2225` and `2030-11-03`. Few labels have an account, so only
/// those ask for [names], which take a while in a long ledger.
String labelInWords(String label, Names Function() names) => label
    .replaceAllMapped(_account, (match) => names().of(match[0]!))
    .replaceFirstMapped(_lastDay, (match) => ' on ${Day.parse(match[1]!).full}');

final _account = RegExp(
  r'\b(?:Assets|Liabilities|Equity|Income|Expenses)(?::[\p{L}\p{Nd}-]+)+',
  unicode: true,
);
final _lastDay = RegExp(r' on (\d{4}-\d{2}-\d{2})$');

/// What came of a [TakeBack].
class TookBack extends Message {
  const TookBack(super.text, {required this.isWhole, super.undo});

  /// Whether nothing was left as it is because it was changed again since.
  final bool isWhole;

  /// This one after an [other].
  TookBack and(TookBack other) => TookBack(text, isWhole: isWhole && other.isWhole, undo: undo);
}

/// Takes back a change. Taking that back again brings it back.
class TakeBack extends LedgerChange<TookBack> {
  const TakeBack(this.batchId);
  final String batchId;

  @override
  TookBack make(LedgerNow now, void Function(Object) tell) {
    final ledger = now.ledger;
    final of = ledger.changes
        .log(withChanges: false)
        .where((batch) => batch.id == batchId)
        .firstOrNull;
    if (of == null) throw ArgumentError('This change isn’t in the ledger any more.');
    final UndoResult(:batch, :skipped) = ledger.undo(batchId);
    ledger.settle();
    if (batch == null) {
      return TookBack(
        isWhole: skipped.isEmpty,
        skipped.isEmpty
            ? 'There was nothing left to take back'
            : 'It was changed again since, so it stays as it is now',
      );
    }
    final left = {for (final (kind, id, _) in skipped) (kind, id)}.length;
    final took = of.undoes == null
        ? 'Took back “${labelInWords(of.label, () => now.names)}”'
        : 'Brought it back';
    return TookBack(
      isWhole: left == 0,
      left == 0 ? took : '$took, except for what was changed again since',
      undo: batch.id,
    );
  }
}
