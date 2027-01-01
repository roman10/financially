import '../book.dart';
import '../decimal.dart';
import '../day.dart';
import '../model.dart';
import 'dealing.dart';
import 'events/event.dart';
import 'events/split.dart';
import 'reading.dart';

/// The share splits in a ledger, whoever wrote them.
class Splits {
  factory Splits.of(Book book) => _known[book] ??= Splits._(book);
  Splits._(Book book) {
    for (final transaction in book.transactions) {
      for (final split in _splitsIn(transaction)) {
        final known = _byCommodity[split.commodity] ??= [];
        // Some people write it once for each account.
        if (known.lastOrNull?.day != split.day) known.add(split);
        _entries.add(transaction.entry);
      }
    }
  }
  static final _known = Expando<Splits>();
  final _byCommodity = <String, List<Split>>{};
  final _entries = Set<Entry>.identity();

  List<Split> ofCommodity(String commodity) => _byCommodity[commodity] ?? const [];

  /// Whether an entry is one. The lots in it say nothing about what anything was worth on their day.
  bool isOne(Entry entry) => _entries.contains(entry);

  /// How many units there were at the end of the day [to] for one at the end of [from].
  Decimal unitsFor(String commodity, {required Day from, required Day to}) {
    var units = Decimal.one;
    for (final split in ofCommodity(commodity)) {
      final isBefore = from.compareTo(split.day) < 0, isBeforeThen = to.compareTo(split.day) < 0;
      if (isBefore && !isBeforeThen) units = split.unitsSince(units);
      if (!isBefore && isBeforeThen) units = split.unitsUntil(units);
    }
    return units;
  }

  /// As many units came into an account as left it by what they had cost, but not by their number.
  static List<Split> _splitsIn(BookedTransaction transaction) {
    final counts = <String, (Decimal came, Decimal left)>{}, accounts = <(String, String), int>{};
    for (final Dealing(:account, :commodity, :kind, :units) in dealingsIn(transaction)) {
      if (kind != DealingKind.moved) continue;
      final (came, left) = counts[commodity] ?? (Decimal.zero, Decimal.zero);
      counts[commodity] = units.isNegative ? (came, left - units) : (came + units, left);
      accounts[(account, commodity)] =
          (accounts[(account, commodity)] ?? 0) | (units.isNegative ? 1 : 2);
    }
    return [
      for (final MapEntry(key: commodity, value: (came, left)) in counts.entries)
        if (came != left && accounts.entries.any((e) => e.key.$2 == commodity && e.value == 3))
          switch (_said(transaction.entry)) {
            final said? => Split(commodity, transaction.day, now: said.$1, before: said.$2),
            null => Split(commodity, transaction.day, now: came, before: left),
          },
    ];
  }

  /// What the app wrote is exact, and units can be rounded.
  static (Decimal, Decimal)? _said(Entry entry) => switch (entry.head.meta) {
    {
      eventDetail: TextValue(text: Split.kind),
      Split.newUnits: NumberValue(number: final now),
      Split.oldUnits: NumberValue(number: final before),
    }
        when now.sign > 0 && before.sign > 0 =>
      (now, before),
    _ => null,
  };
}
