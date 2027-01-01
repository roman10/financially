import '../wanted.dart';

/// Somewhere that prices can be fetched from.
///
/// It only gets the codes and the days that are wanted, never how much a person has. What makes a
/// source different, such as how it is asked and what it needs a key for, stays inside its class.
abstract interface class PriceSource {
  /// What a `PriceRef` and the prices kept from it say. It can't change.
  String get id;

  /// What people know it as.
  String get name;

  /// Whether this is worth asking for.
  bool has(Wanted wanted);

  /// Fetches prices for all of [wanted], which it [has].
  ///
  /// Throws a `SourceException` if there was no answer at all. If only some of them can't be
  /// fetched, it says why in [Fetched.troubles].
  Future<Fetched> fetch(List<Wanted> wanted);
}
