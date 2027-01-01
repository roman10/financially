import '../wanted.dart';
import 'price_source.dart';
import 'web.dart';

/// Asks several sources, each for what the ones before it couldn't give.
class PriceFetcher {
  const PriceFetcher(this.sources, {this.onBug});

  /// The best one first.
  final List<PriceSource> sources;

  /// Gets what a source threw that isn't a [SourceException], for whoever repairs the app.
  final void Function(Object error, StackTrace stack)? onBug;

  Set<String> get ids => {for (final source in sources) source.id};

  /// Never throws: what went wrong is in the [Fetched.troubles].
  Future<Fetched> fetch(List<Wanted> wanted) async {
    final prices = <FoundPrice>[], done = <Wanted>[], later = <Wanted>[];
    final troubles = <String, String>{};
    var left = wanted;
    for (final source in sources) {
      var asked = left;
      try {
        asked = left.where(source.has).toList();
        if (asked.isEmpty) continue;
        final fetched = await source.fetch(asked);
        // Only some days are better than none, so nobody has to hear why the first source failed.
        final found = {
          for (final price in fetched.prices) price.of,
          for (final wanted in fetched.done) wanted.of,
        };
        for (final one in asked) {
          if (!found.contains(one.of)) continue;
          troubles.remove(one.key);
          later.remove(one);
        }
        prices.addAll(fetched.prices);
        done.addAll(fetched.done);
        later.addAll(fetched.later);
        troubles.addAll(fetched.troubles);
        left = [
          for (final one in left)
            if (!asked.contains(one) || !found.contains(one.of)) one,
        ];
      } catch (error, stack) {
        // Nothing that a source does may lose what the others gave, not even a mistake in the app.
        if (error is! SourceException) onBug?.call(error, stack);
        final e = error is SourceException ? error : Web.unreadable;
        for (final one in asked) {
          troubles[one.key] = '${source.name} ${e.message}';
          if (e.isWait && !later.contains(one)) later.add(one);
        }
      }
    }
    return Fetched(prices: prices, done: done, later: later, troubles: troubles);
  }
}
