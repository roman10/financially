import 'package:ledger/ledger.dart' show Decimal;

/// What things like it were sold for lately. It is only for a person to look at: they say what
/// theirs is worth.
class ValueRange {
  const ValueRange({
    required this.low,
    required this.middle,
    required this.high,
    required this.currency,
    required this.sales,
    required this.since,
  });

  /// A quarter of the sales were below [low], half below [middle], and a quarter above [high].
  final Decimal low, middle, high;
  final String currency;

  /// How many there were, since the month [since], such as `2030-06`.
  final int sales;
  final String since;
}

/// Knows roughly what some kind of thing is worth, such as flats of the HDB. [T] is what it has to
/// know about one.
abstract interface class ValueGuide<T> {
  /// What people know it as.
  String get name;

  /// Null if too few like it were sold to say. Throws a `SourceException` if there is no answer.
  Future<ValueRange?> rangeFor(T thing);
}
