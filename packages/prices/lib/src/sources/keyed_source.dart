import 'price_source.dart';
import 'twelve_data.dart';
import 'web.dart';

/// A source that only answers with a key, which a person has to get there for themselves.
class KeyedSource {
  const KeyedSource({
    required this.id,
    required this.name,
    required this.site,
    required this.about,
    required this.make,
  });

  /// As in [PriceSource.id].
  final String id;
  final String name;

  /// Where to get a key, as people write it.
  final String site;

  /// What it has, in one sentence.
  final String about;
  final PriceSource Function(Web web, String key) make;
}

/// All that a person can choose from. A new one only has to be added here.
final keyedSources = [
  KeyedSource(
    id: TwelveData.sourceId,
    name: 'Twelve Data',
    site: 'twelvedata.com',
    about: 'Shares and funds. The free plan is for personal use and has mostly US exchanges.',
    make: (web, key) => TwelveData(web, key: key),
  ),
];
