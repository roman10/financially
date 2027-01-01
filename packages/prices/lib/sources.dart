/// Where prices can be fetched from. This is the only code in the app that uses the internet.
///
/// A new source is one class that is a [PriceSource], and its place in the list that a
/// [PriceFetcher] gets. A new way to suggest what something is worth is a [ValueGuide].
library;

export 'src/sources/currency_api.dart';
export 'src/sources/fetcher.dart';
export 'src/sources/frankfurter.dart';
export 'src/sources/hdb.dart';
export 'src/sources/keyed_source.dart';
export 'src/sources/price_source.dart';
export 'src/sources/twelve_data.dart';
export 'src/sources/value_guide.dart';
export 'src/sources/web.dart' show SourceException, Web;
