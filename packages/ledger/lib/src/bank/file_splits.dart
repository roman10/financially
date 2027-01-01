import '../day.dart';
import '../investments/events/split.dart';
import '../statement.dart';
import 'held.dart';

/// The share splits that files tell of, and what follows for the units in their rows.
///
/// Some files have old trades in the units of their day, as the ledger does, and others as they are
/// since the split. So the trades of both are put in those of their day before they are compared.
class FileSplits {
  /// [said] are those that people told of. A file with a note has units from before some split, and
  /// doesn't say how many there are since then. [_notesIn] counts them.
  FileSplits(this._statements, this.said, this._notesIn) {
    for (final from in _statements) {
      if (_notesIn(from.fileId) > 0) _withNote.add(from.accountId);
      for (final StatedSplit(:split) in from.statement.splits) {
        _stated.add((split, from.accountId));
      }
    }
    // Not by the order of the files, so that all devices agree.
    _stated.sort((a, b) => a.$1.day.compareTo(b.$1.day));
    final known = [...said];
    for (final (split, _) in _stated) {
      if (known.any((other) => split.isSameAs(other))) continue;
      known.add(split);
      untold.add(split);
    }
  }

  final List<HeldStatement> _statements;
  final List<Split> said;
  final int Function(String fileId) _notesIn;
  final _stated = <(Split, String accountId)>[];

  /// The accounts of files with such a note.
  final _withNote = <String>{};

  /// Each split that files tell of and nobody else does, once.
  final untold = <Split>[];

  /// Whether a file has units from before a split that nobody has told of. It doesn't say of which
  /// investment, but there has to be a split for each of its notes.
  bool hasOldUnits(String fileId) {
    final notes = _notesIn(fileId);
    if (notes == 0) return false;
    final first = <String, Day>{};
    for (final HeldStatement(fileId: id, :statement) in _statements) {
      if (id != fileId) continue;
      for (final StatementRow(:day, :trade) in statement.rows) {
        if (trade == null) continue;
        final known = first[trade.commodity];
        if (known == null || day.compareTo(known) < 0) first[trade.commodity] = day;
      }
    }
    final told = said.where(
      (split) => first[split.commodity]?.compareTo(split.day).isNegative ?? false,
    );
    return told.length < notes;
  }

  /// The trade of a [row] in the units of its own day. Null if it isn't one.
  ///
  /// Where one file of an account has old units, the others have all as they are since the split.
  /// Files that were read before the ledger knew of splits do too.
  Trade? tradeOf(StatementRow row, HeldStatement from) {
    final all = row.trade;
    if (all == null) return null;
    var Trade(:commodity, :quantity, :price, :isPaidHere, :givenBy, :name, :heldIn) = all;
    var isSame = true;
    for (final split in _splitsIn(from)) {
      if (split.commodity != commodity || row.day.compareTo(split.day) >= 0) continue;
      quantity = split.unitsUntil(quantity);
      price = price == null ? null : split.unitsSince(price);
      isSame = false;
    }
    if (isSame) return all;
    return Trade(
      commodity: commodity,
      quantity: quantity,
      price: price,
      isPaidHere: isPaidHere,
      givenBy: givenBy,
      name: name,
      heldIn: heldIn,
    );
  }

  /// The splits that the rows of a statement are already in the units of.
  List<Split> _splitsIn(HeldStatement from) => _inRows[from] ??= () {
    final splits = <Split>[];
    if (_notesIn(from.fileId) > 0) return splits;
    final own = [
      for (final StatedSplit(:split, :isInRows) in from.statement.splits)
        if (!isInRows) split,
    ];
    for (final split in [
      for (final (split, account) in _stated)
        if (account == from.accountId && !own.any((other) => split.isSameAs(other)))
          said.where((other) => split.isSameAs(other)).firstOrNull ?? split,
      if (_withNote.contains(from.accountId)) ...said,
    ]) {
      if (!splits.any((other) => split.isSameAs(other))) splits.add(split);
    }
    return splits;
  }();
  final _inRows = Map<HeldStatement, List<Split>>.identity();
}
