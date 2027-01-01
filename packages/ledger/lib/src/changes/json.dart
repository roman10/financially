/// Whether [value] can be written as JSON and read back unchanged.
bool isJson(Object? value) => switch (value) {
  null || bool() || int() || String() => true,
  double() => value.isFinite,
  List<Object?>() => value.every(isJson),
  Map<Object?, Object?>() => value.entries.every((e) => e.key is String && isJson(e.value)),
  _ => false,
};

/// Compares by content. The order of keys in an object doesn't matter.
bool sameJson(Object? a, Object? b) {
  if (a is Map<Object?, Object?> && b is Map<Object?, Object?>) {
    return a.length == b.length &&
        a.entries.every((e) => b.containsKey(e.key) && sameJson(e.value, b[e.key]));
  }
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  // For a large int and a double, == rounds first and can find different numbers equal.
  if (a is num && b is num) return a.compareTo(b) == 0;
  return a == b;
}
