import 'package:prices/sources.dart' show keyedSources;

import '../../test/support.dart';
import 'scene.dart';

Future<void> _own(WidgetTester tester, App app) async {
  final today = app.today;
  for (final (name, kind, units, worth, day) in [
    ('Bedok flat', AssetKind.property, '1', '850000', '3 Mar 2030'),
    ('Flat of the grandparents in Toa Payoh', AssetKind.property, '1', '610000', '3 Mar 2029'),
    ('1967 gold coin', AssetKind.collectible, '3', '1200', '1 Dec 2030'),
    ('ACME', AssetKind.share, '40', '21.35', '1 Dec 2030'),
  ]) {
    await app.ledger.change(
      AddAsset(
        name: name,
        kind: kind,
        units: units,
        worth: worth,
        day: day,
        currency: 'SGD',
        today: today,
      ),
    );
  }
  app.toasts.dismiss();
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, App app) async {
  await _own(tester, app);
  await app.prices.setKey(keyedSources.first, 'invented');
  app.toasts.dismiss();
  await tester.pumpAndSettle();
}

Future<void> _adding(WidgetTester tester, App app) async {
  await tester.tap(find.text('Add something you own'));
  await tester.pumpAndSettle();
}

const prices = [
  Scene('prices', PricesPlace()),
  Scene('prices-own', PricesPlace(), act: _own, ledger: 'empty'),
  Scene(
    'prices-share',
    PricesPlace(code: 'ACME'),
    act: _key,
    ledger: 'empty',
  ),
  Scene(
    'prices-home',
    PricesPlace(code: 'BEDOK-FLAT'),
    act: _own,
    ledger: 'empty',
  ),
  Scene('prices-adding', PricesPlace(), act: _adding),
];
