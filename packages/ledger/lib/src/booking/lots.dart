import '../decimal.dart';
import 'booked.dart';
import 'problem_codes.dart';
import 'rules.dart';
import 'sorting.dart';

/// Picks what a posting of [number] takes from each of the lots it [matches], or the code of the
/// problem that prevents it.
(String? problem, List<(Lot, Decimal)> taken) takeLots(
  BookingMethod method,
  Decimal number,
  List<(Lot, Decimal)> matches,
) {
  int byDay((Lot, Decimal) a, (Lot, Decimal) b) => a.$1.day.compareTo(b.$1.day);
  switch (method) {
    case BookingMethod.strict || BookingMethod.strictWithSize:
      if (matches case [(final lot, final held)]) {
        if (number.abs() > held.abs()) return (BookProblem.notEnoughHeld, const []);
        // Beancount doesn't mind here if the lot has the same sign, and so grows.
        if (number == held) return (null, [(lot, held)]);
        return (null, [(lot, number == -held ? -held : number)]);
      }
      final total = matches.fold(Decimal.zero, (sum, match) => sum + match.$2);
      if (total == -number) return (null, [for (final (lot, held) in matches) (lot, -held)]);
      if (method == BookingMethod.strictWithSize) {
        final sameSize = stableSorted(matches.where((match) => match.$2 == -number), byDay);
        if (sameSize case [(final lot, final held), ...]) return (null, [(lot, -held)]);
      }
      return (BookProblem.ambiguousLots, const []);
    case BookingMethod.fifo:
      return _inOrder(number, stableSorted(matches, byDay));
    case BookingMethod.lifo:
      return _inOrder(number, stableSorted(matches, (a, b) => byDay(b, a)));
    case BookingMethod.hifo:
      return _inOrder(number, stableSorted(matches, (a, b) => b.$1.cost.compareTo(a.$1.cost)));
    case BookingMethod.average:
      return (BookProblem.averageNotSupported, const []);
    case BookingMethod.none:
      throw StateError('Nothing is matched under NONE');
  }
}

(String?, List<(Lot, Decimal)>) _inOrder(Decimal number, List<(Lot, Decimal)> lots) {
  final taken = <(Lot, Decimal)>[];
  var wanted = number;
  for (final (lot, held) in lots) {
    if (wanted.isZero) break;
    if (held.sign == wanted.sign) continue;
    final take = held.abs() <= wanted.abs() ? -held : wanted;
    taken.add((lot, take));
    wanted -= take;
  }
  return wanted.isZero ? (null, taken) : (BookProblem.notEnoughHeld, const []);
}
