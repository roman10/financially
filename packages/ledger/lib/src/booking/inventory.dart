import '../decimal.dart';
import 'booked.dart';

/// What one account holds. Lots stay in the order they were first added, which settles ties
/// when a sale picks between them.
class Inventory {
  Inventory();
  Inventory.of(Inventory other) {
    other._held.forEach((currency, lots) => _held[currency] = {...lots});
  }

  /// By currency, then lot. The null lot is money held without a cost.
  final _held = <String, Map<Lot?, Decimal>>{};

  void add(String currency, Lot? lot, Decimal number) {
    final lots = _held[currency] ??= {};
    final held = lots[lot];
    final total = held == null ? number : held + number;
    if (total.isZero) {
      lots.remove(lot);
    } else {
      lots[lot] = total;
    }
  }

  /// Lots with a cost.
  Iterable<(Lot, Decimal)> lots(String currency) sync* {
    for (final MapEntry(key: lot, value: number) in (_held[currency] ?? const {}).entries) {
      if (lot != null) yield (lot, number);
    }
  }

  /// Whether adding [number] would take away from something already held.
  bool isReducedBy(String currency, Decimal number) =>
      (_held[currency] ?? const {}).values.any((held) => held.sign == -number.sign);

  Decimal total(String currency) =>
      (_held[currency] ?? const {}).values.fold(Decimal.zero, (sum, number) => sum + number);

  /// The currency held, if there is exactly one.
  String? get onlyCurrency =>
      _only(_held.entries.where((e) => e.value.isNotEmpty).map((e) => e.key));

  /// The currency that costs are in, if there is exactly one.
  String? get onlyCostCurrency => _only(
    _held.values.expand((lots) => lots.keys).map((lot) => lot?.currency).whereType<String>(),
  );

  static String? _only(Iterable<String> names) {
    final distinct = names.toSet();
    return distinct.length == 1 ? distinct.single : null;
  }

  Iterable<Holding> holdings(String account) sync* {
    for (final MapEntry(key: currency, value: lots) in _held.entries) {
      for (final MapEntry(key: lot, value: number) in lots.entries) {
        yield Holding(account, number, currency, lot);
      }
    }
  }
}
