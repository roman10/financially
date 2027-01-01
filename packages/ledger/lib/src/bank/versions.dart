import '../decimal.dart';
import 'held.dart';

/// Trades for which [other] gives another price or other money than [used].
class Disagreement {
  Disagreement(this.used, this.other, this.trades);

  /// The rows of the first of them.
  final HeldRow used, other;

  /// How many there are.
  final int trades;

  /// Whether they differ in the price. Then the money mostly does too.
  bool get isPrice => !_isSame(used.trade!.price, other.trade!.price);
}

/// Takes one row for each trade from [places], which have the rows that are the same trade in
/// different files, and tells which files disagree.
///
/// The price that most files give counts. If that is a tie, it is from a file that others contradict
/// less often, and then from the one with the lower id, so that one file is used for all of its
/// trades. Money has nothing to disagree on, so its row is the first.
(List<HeldRow> rows, List<Disagreement>) takeVersions(List<List<HeldRow>> places) {
  final outvoted = <String, int>{}, votes = <HeldRow, int>{};
  for (final rows in places) {
    if (rows.length == 1 || rows.first.trade == null) continue;
    for (final row in rows) {
      votes[row] = rows.where((other) => agree(row, other)).length;
    }
    final most = rows.map((row) => votes[row]!).reduce((a, b) => a > b ? a : b);
    for (final row in rows) {
      if (votes[row]! < most) outvoted[row.from.fileId] = (outvoted[row.from.fileId] ?? 0) + 1;
    }
  }
  int byTrust(HeldRow a, HeldRow b) {
    final x = a.from.fileId, y = b.from.fileId;
    return switch (votes[b]!.compareTo(votes[a]!)) {
      0 => switch ((outvoted[x] ?? 0).compareTo(outvoted[y] ?? 0)) {
        0 => x.compareTo(y),
        final byOthers => byOthers,
      },
      final byVotes => byVotes,
    };
  }

  final taken = <HeldRow>[], against = <String, List<(HeldRow, List<HeldRow>)>>{};
  for (final rows in places) {
    if (!votes.containsKey(rows.first)) {
      taken.add(rows.first);
      continue;
    }
    final ranked = [...rows]..sort(byTrust);
    final used = _fullest(rows.where((row) => agree(row, ranked.first)));
    taken.add(used);
    final right = [used, ...ranked.where((row) => row != used && agree(row, used))];
    for (final (i, row) in [...right, ...ranked.where((row) => !agree(row, used))].indexed) {
      final others = [...right.take(i).where((other) => !agree(row, other))];
      if (others.isNotEmpty) (against[row.from.fileId] ??= []).add((row, others));
    }
  }
  final found = [for (final trades in against.values) ..._perFile(trades)]
    ..sort((a, b) => _place(a.other, a.used).compareTo(_place(b.other, b.used)));
  return (taken, found);
}

/// Whether two files can both be right about a trade: what both give is the same when rounded to the
/// digits of the shorter number, up or down if it is halfway.
bool agree(HeldRow a, HeldRow b) =>
    _isSame(a.trade?.price, b.trade?.price) && _isSame(a.row.amount, b.row.amount);

bool _isSame(Decimal? a, Decimal? b) {
  if (a == null || b == null) return true;
  final scale = a.scale < b.scale ? a.scale : b.scale;
  return (a - b).abs() * Decimal.parse('2') <= Decimal(BigInt.one, scale);
}

/// The row that says the most: one with money, because not every file says what a trade cost, and
/// then with the most digits in its price.
HeldRow _fullest(Iterable<HeldRow> rows) {
  bool saysMore(HeldRow a, HeldRow b) => (a.row.amount == null) != (b.row.amount == null)
      ? b.row.amount == null
      : (a.trade!.price?.scale ?? -1) > (b.trade!.price?.scale ?? -1);
  return rows.reduce((best, row) => saysMore(row, best) ? row : best);
}

/// The [trades] that one file gives in another way than others, each against one of these. As few
/// as possible are named, because one wrong file can disagree with many.
List<Disagreement> _perFile(List<(HeldRow, List<HeldRow>)> trades) {
  final found = <Disagreement>[];
  for (var left = trades; left.isNotEmpty;) {
    final counts = <String, int>{};
    for (final other in left.expand((trade) => trade.$2)) {
      counts[other.from.fileId] = (counts[other.from.fileId] ?? 0) + 1;
    }
    final file = counts.keys.reduce(
      (a, b) => switch (counts[a]!.compareTo(counts[b]!)) {
        0 => a.compareTo(b) < 0 ? a : b,
        final byCount => byCount > 0 ? a : b,
      },
    );
    bool isIn(HeldRow row) => row.from.fileId == file;
    final its = [
      for (final (row, others) in left)
        if (others.any(isIn)) (row, others.firstWhere(isIn)),
    ]..sort((a, b) => _place(a.$1, a.$2).compareTo(_place(b.$1, b.$2)));
    final (row, other) = its.first;
    found.add(Disagreement(other, row, its.length));
    left = [...left.where((trade) => !trade.$2.any(isIn))];
  }
  return found;
}

/// Puts trades in an order. The ids of two that only differ in the price don't do that alone,
/// because they depend on which file came first.
String _place(HeldRow row, HeldRow other) => [
  for (final HeldRow(:row, :trade, :from) in [row, other])
    '${row.day.iso} ${trade!.price} ${row.amount} ${from.fileId}',
  row.entryId,
].join(' ');
