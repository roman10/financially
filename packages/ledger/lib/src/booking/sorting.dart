/// Sorts without disturbing the order of items that compare equal, which [List.sort] may do.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final numbered = items.indexed.toList()
    ..sort((a, b) {
      final order = compare(a.$2, b.$2);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
  return [for (final (_, item) in numbered) item];
}
