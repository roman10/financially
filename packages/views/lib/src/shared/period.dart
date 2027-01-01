import 'days.dart';

/// Which months to look back on.
sealed class Period {
  const Period();

  /// This, or [LastYears] if a ledger that starts in [oldest] and is known until [newest] has less
  /// than two months of it.
  Period among(Month oldest, Month newest) => switch (this) {
    Between(:final first, :final last)
        when (first.compareTo(oldest) < 0 ? oldest : first).compareTo(
              last.compareTo(newest) > 0 ? newest : last,
            ) >=
            0 =>
      const LastYears(1),
    final period => period,
  };

  /// The months from the first to the last, of a ledger that starts in [oldest] and is known until
  /// [newest]. What isn't there is left out, and a period without two months in it is [LastYears].
  (Month, Month) within(Month oldest, Month newest) {
    final start = oldest.compareTo(newest) > 0 ? newest : oldest;
    (Month, Month) from(Month first) => (first.compareTo(start) < 0 ? start : first, newest);
    switch (this) {
      case LastYears(:final count):
        return from(newest + (1 - 12 * count));
      case AllTime():
        return (start, newest);
      case Between(:final first, :final last):
        final from = first.compareTo(start) < 0 ? start : first;
        final to = last.compareTo(newest) > 0 ? newest : last;
        return from.compareTo(to) < 0 ? (from, to) : const LastYears(1).within(oldest, newest);
    }
  }
}

/// Years up to the newest month.
final class LastYears extends Period {
  const LastYears(this.count);
  final int count;

  @override
  bool operator ==(Object other) => other is LastYears && other.count == count;
  @override
  int get hashCode => count.hashCode;
}

/// Since the ledger starts.
final class AllTime extends Period {
  const AllTime();

  @override
  bool operator ==(Object other) => other is AllTime;
  @override
  int get hashCode => 0;
}

/// From one month to another, with both of them. In whichever order they were chosen.
final class Between extends Period {
  Between(Month one, Month other)
    : first = one.compareTo(other) < 0 ? one : other,
      last = one.compareTo(other) < 0 ? other : one;
  final Month first, last;

  /// `2028` for a whole year, `Mar – Nov 2028`, `Mar 2027 – Nov 2028`.
  String get text => switch ((first, last)) {
    _ when first.year != last.year => '${first.short} ${first.year} – ${last.short} ${last.year}',
    _ when last - first == 11 => '${first.year}',
    _ => '${first.short} – ${last.short} ${last.year}',
  };

  @override
  bool operator ==(Object other) => other is Between && other.first == first && other.last == last;
  @override
  int get hashCode => Object.hash(first, last);
}
