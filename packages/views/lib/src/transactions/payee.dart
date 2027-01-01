import 'package:ledger/ledger.dart' show Transaction;

import '../ledger/now.dart';
import '../shared/words.dart';
import 'sides.dart';

/// What [entry] has in common with others for the same payee. Empty if nothing is written about it.
String payeeIn(LedgerNow now, Transaction entry) =>
    now.payees.likeness(readOf(entry), textOf(entry));

/// The transactions by their payee. Moving money between own accounts has none, and neither has an
/// investment.
final _byPayee = Expando<Map<String, List<Side>>>();

/// Those with the same payee as the transaction with this id, and that one too, newest first. None if
/// it isn't there any more or has no payee.
List<Side> alikeTo(LedgerNow now, String entryId) {
  final all = Sides.of(now), side = all[entryId];
  if (side == null || !_hasPayee(side)) return const [];
  final byPayee = _byPayee[now] ??= () {
    final found = <String, List<Side>>{};
    for (final side in all.all) {
      if (_hasPayee(side)) (found[payeeIn(now, side.entry)] ??= []).add(side);
    }
    return found;
  }();
  return byPayee[payeeIn(now, side.entry)] ?? const [];
}

bool _hasPayee(Side side) => !side.isMove && !side.isTrade && textOf(side.entry).isNotEmpty;
