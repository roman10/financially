import '../booking/booked.dart';
import '../day.dart';
import '../decimal.dart';
import 'dealing.dart';

/// Remembers when lots were paid for that lost their days, as if a person wrote a split without them.
class PaidDays {
  /// What was paid for such lots, by the days of that.
  final _paid = <(String commodity, Lot), Map<Day, Decimal>>{};

  /// [dealings], all from one transaction on [day], with [Dealing.paidBefore] by the first days. Each
  /// transaction has to come after those before it.
  List<Dealing> read(List<Dealing> dealings, Day day) {
    final first = _paid.isEmpty ? const <Day, Map<Day, Decimal>>{} : _firstDays(dealings);
    final all = first.isEmpty
        ? dealings
        : [for (final dealing in dealings) dealing.paidOn(_byFirst(dealing.paidBefore, first))];
    for (final Dealing(:kind, :commodity, :units, :lots, :paidBefore) in all) {
      if (units.isNegative || paidBefore.isEmpty) continue;
      for (final (lot, _) in lots) {
        final paid = kind == DealingKind.moved && lot.day == day ? paidBefore : first[lot.day];
        if (paid != null) _paid[(commodity, lot)] = paid;
      }
    }
    return all;
  }

  /// What was paid for the lots that left, by their days and then by the first ones. Empty if they
  /// have all of those.
  Map<Day, Map<Day, Decimal>> _firstDays(List<Dealing> dealings) {
    final first = <Day, Map<Day, Decimal>>{};
    var isLost = false;
    for (final Dealing(:commodity, :units, :lots) in dealings) {
      if (!units.isNegative) continue;
      for (final (lot, number) in lots) {
        final paid = _paid[(commodity, lot)];
        if (paid != null) isLost = true;
        final sums = first[lot.day] ??= {};
        _add(sums, paid ?? {lot.day: Decimal.one}, number.abs() * lot.cost);
      }
    }
    return isLost ? first : const {};
  }

  static Map<Day, Decimal> _byFirst(Map<Day, Decimal> paid, Map<Day, Map<Day, Decimal>> first) {
    final sums = <Day, Decimal>{};
    paid.forEach((day, amount) => _add(sums, first[day] ?? {day: Decimal.one}, amount));
    return sums;
  }

  /// Adds [amount] to [sums], in parts as large as [weights] say.
  static void _add(Map<Day, Decimal> sums, Map<Day, Decimal> weights, Decimal amount) {
    final all = weights.values.fold(Decimal.zero, (sum, weight) => sum + weight);
    if (all.isZero) return;
    weights.forEach((day, weight) {
      sums[day] = (sums[day] ?? Decimal.zero) + amount * weight / all;
    });
  }
}
