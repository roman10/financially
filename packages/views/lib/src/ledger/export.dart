import 'package:prices/prices.dart';

import 'now.dart';
import 'requests.dart';

/// The whole ledger as Beancount text, with the prices that were fetched. The bank's files aren't in
/// it.
class ExportQuery extends LedgerQuery<String> {
  const ExportQuery();

  @override
  bool get isExact => true;

  @override
  String answer(LedgerNow now) => now.ledger.exportBeancount(
    also: FetchedPrices(now.ledger.local).entriesFor(Assets.of(now.ledger.entries)),
  );
}
