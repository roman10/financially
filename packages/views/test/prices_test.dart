import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';
import 'package:test/test.dart';
import 'package:views/views.dart' hide AssetKind, Fetched, Wanted, isCurrency;

import 'files.dart';

void main() {
  final today = Day(2030, 6, 10);
  late Ledger ledger;
  late LedgerDesk desk;
  setUp(() => desk = LedgerDesk(ledger = Ledger.inMemory()));
  tearDown(() => desk.close());

  Future<PricesShown> shown({Day? on}) => desk.ask(PricesQuery(today: on ?? today));
  AddAsset flat({
    String name = 'Bedok flat',
    AssetKind kind = AssetKind.property,
    String units = '1',
    String worth = r'S$850,000',
    String day = '3 Mar 2030',
  }) => AddAsset(
    name: name,
    kind: kind,
    units: units,
    worth: worth,
    day: day,
    currency: 'SGD',
    today: today,
  );
  SetPrice price(String amount, String day, {String code = 'BEDOK-FLAT'}) =>
      SetPrice(code, amount: amount, day: day, currency: 'SGD', today: today);
  Matcher refuses(String why) =>
      throwsA(isA<LedgerTrouble>().having((e) => e.message, 'message', contains(why)));

  test('a home counts in the net worth, with a place of its own', () async {
    final Message(:text, :undo) = await desk.change(flat());
    expect(text, r'Bedok flat added, worth S$850,000.00');
    final AssetShown(:code, :name, :isOne, :worth, :day, :origin, :isOld) =
        (await shown()).assets.single;
    expect((code, name, isOne), ('BEDOK-FLAT', 'Bedok flat', true));
    expect(
      (worth!.text, day, origin, isOld),
      (r'S$850,000.00', Day(2030, 3, 3), PriceOrigin.entered, false),
    );
    final overview = (await desk.ask(OverviewQuery(today: today)))!;
    expect(overview.worth.text, r'S$850,000.00');
    final AccountGroup(name: group, :rows) = overview.groups.single;
    expect((group, rows.single.name, rows.single.note), ('Property', 'Bedok flat', 'as of 3 Mar'));
    expect(overview.leftOut, isEmpty);
    expect(ledger.book.problems, isEmpty);

    // All of it goes at once.
    await desk.change(TakeBack(undo!));
    expect(ledger.entries, isEmpty);
  });

  test('something is in accounts that can be somebody’s, some with more in them', () async {
    await desk.change(flat());
    AssetAccount only(PricesShown shown) => shown.assets.single.accounts.single;
    final home = only(await shown());
    expect(
      (home.account, home.name, home.hasMore),
      ('Assets:Property:Bedok-Flat', 'Bedok flat', false),
    );
    ledger.enter(
      'Added',
      Transaction(
        Head(Day(2030, 4, 1)),
        flag: '*',
        narration: 'Rent',
        postings: [
          Posting(home.account, number: Decimal.parse('10'), currency: 'SGD'),
          Posting('Income:Rent', number: Decimal.parse('-10'), currency: 'SGD'),
        ],
      ),
    );
    expect(only(await shown()).hasMore, isTrue);
  });

  test('a new price counts from its day, and one for the same day takes its place', () async {
    await desk.change(flat());
    expect(
      (await desk.change(price('900,000', '1 Jun 2030'))).text,
      r'Bedok flat is worth S$900,000.00 on 1 Jun',
    );
    await desk.change(price('910000', '2030-06-01'));
    expect(ledger.entries.whereType<Price>(), hasLength(2));
    expect((await shown()).assets.single.price!.text, r'S$910,000.00');
    expect((await shown(on: Day(2030, 5, 1))).assets.single.price!.text, r'S$850,000.00');
    final line = (await desk.ask(OverviewQuery(today: today, month: Month(2030, 3))))!;
    expect(line.worth.text, r'S$850,000.00');

    expect(desk.change(price('-5', '1 Jun 2030')), throwsA(isA<LedgerTrouble>()));
    expect(desk.change(price('lots', '1 Jun 2030')), refuses('Write the amount'));
    expect(desk.change(price('5', '1 Jul 2030')), refuses('hasn’t come yet'));
  });

  test('somebody is asked what a home is worth once a year', () async {
    await desk.change(flat());
    Future<List<Need>> needs(Day on) => desk.ask(NeedsQuery(today: on));
    expect(await needs(Day(2031, 3, 1)), isEmpty);
    final Need(:title, :opens) = (await needs(Day(2031, 6, 1))).single;
    expect(title, 'Bedok flat was last valued on 3 Mar 2030');
    expect((opens as PricesPlace).code, 'BEDOK-FLAT');
  });

  test('somebody is told of shares whose trades and prices are a split apart', () async {
    await desk.change(flat(name: 'ACME', kind: AssetKind.share, units: '10', worth: '1'));
    ledger.importStatements([
      tradesFile('Broker', [('02-05', 'ACME', '20', '4.60')]),
    ]);
    List<Need> doubts() => [
      for (final need in NeedsQuery(today: today).answer(LedgerNow(ledger)))
        if (need.title.contains('times wrong')) need,
    ];
    expect(doubts(), isEmpty);
    ledger.save('Priced', [Price(Head(Day(2030, 2, 4)), 'ACME', Decimal.parse('92'), 'USD')]);
    final Need(:title, :detail, :opens) = doubts().single;
    expect(title, 'What ACME was worth may be 20 times wrong');
    expect(detail, contains(r'A trade on 5 Feb was at US$4.60, but the price then was US$92.00.'));
    expect((opens as InvestmentsPlace).code, 'ACME');
  });

  test('names that are the same, or no words of the ledger, still work', () async {
    for (final name in ['Bedok flat', 'Bedok flat', '金币', '1967 dollar', 'A']) {
      await desk.change(flat(name: name, kind: AssetKind.collectible, units: '2', worth: '10'));
    }
    final PricesShown(:assets) = await shown();
    expect(assets.map((asset) => asset.code).toSet(), hasLength(5));
    expect(assets.map((asset) => asset.name).toSet(), {'Bedok flat', '金币', '1967 dollar', 'A'});
    expect((await desk.ask(OverviewQuery(today: today)))!.worth.text, r'S$100.00');
    expect(ledger.book.problems, isEmpty);

    await desk.change(flat(name: 'ACME', kind: AssetKind.share));
    expect(desk.change(flat(name: 'acme', kind: AssetKind.share)), refuses('has ACME already'));
    expect(desk.change(flat(name: 'ALL', kind: AssetKind.share)), refuses('is a currency'));
    expect(desk.change(flat(name: ' ')), refuses('a name'));
  });

  test('prices that were fetched change what the screens show, and can’t be undone', () async {
    await desk.change(flat(name: 'ACME', kind: AssetKind.share, units: '10', worth: '20'));
    final follow = await desk.change(
      FollowPrice('ACME', source: 'keyed', symbol: ' acme:nyse', currency: 'USD', today: today),
    );
    expect(follow.text, 'The price of ACME is fetched');
    final query = WantedPricesQuery(today: today, sources: const {'keyed'});
    final asked = await desk.ask(query);
    expect(asked.map((one) => one.key), ['USD SGD', 'ACME USD:keyed/ACME:NYSE']);

    var changes = 0;
    desk.changed.listen((_) => changes++);
    await desk.change(
      KeepPrices(
        asked,
        Fetched(
          prices: [
            FoundPrice('USD', Decimal.parse('1.30'), 'SGD', today, source: 'bank'),
            FoundPrice('ACME', Decimal.parse('30'), 'USD', today, source: 'keyed'),
          ],
          done: asked,
        ),
        today: today,
      ),
    );
    expect(changes, 1);
    expect(await desk.ask(query), isEmpty);
    final AssetShown(:worth, :price, :source, :origin) = (await shown()).assets.single;
    expect((worth!.text, price!.text), (r'S$390.00', r'US$30.00'));
    expect((source, origin), ('keyed', PriceOrigin.fetched));
    expect(lastChange(ledger)!.label, 'Fetching the price of ACME');

    // Another symbol is another share, also when that is taken back.
    final other = await desk.change(
      FollowPrice('ACME', source: 'keyed', symbol: 'ACM', currency: 'USD', today: today),
    );
    expect((await shown()).assets.single.price!.text, r'S$20.00');
    await desk.change(TakeBack(other.undo!));
    expect((await shown()).assets.single.price!.text, r'US$30.00');
    await desk.change(
      FollowPrice('ACME', source: 'keyed', symbol: '', currency: 'USD', today: today),
    );
    expect((await shown()).assets.single.price!.text, r'S$20.00');
    expect(
      desk.change(FollowPrice('ACME', source: 'k', symbol: 'a,b', currency: 'USD', today: today)),
      refuses('Type its ticker'),
    );
  });

  test('exchange rates can be turned off on this device', () async {
    expect((await shown()).isFetching, isTrue);
    final Message(:text) = await desk.change(const FetchRates(isOn: false));
    expect(text, 'Exchange rates aren’t fetched on this device any more');
    expect((await shown()).isFetching, isFalse);
    expect(await desk.ask(const FetchesRatesQuery()), isFalse);
    expect(ledger.changes.log(), isEmpty);
    final again = await desk.change(const FetchRates(isOn: true, ledger: 'Family'));
    expect(again.text, 'Exchange rates for Family are fetched on this device');
    expect(await desk.ask(const FetchesRatesQuery()), isTrue);
  });
}
