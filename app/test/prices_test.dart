import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ledger/ledger.dart' show Head, Posting;
import 'package:prices/sources.dart' show Web;

import 'support.dart';

void main() {
  /// Everything that was asked for online.
  final asked = <http.Request>[];
  setUp(asked.clear);

  /// Answers with invented rates, prices and sales.
  final web = Web(
    MockClient((request) async {
      asked.add(request);
      final Uri(:host) = request.url;
      return http.Response(
        jsonEncode(switch (host) {
          'api.frankfurter.dev' => [
            for (final (quote, rate) in [('USD', 1.0), ('SGD', 1.4), ('JPY', 160)])
              {'date': '2030-12-13', 'quote': quote, 'rate': rate},
          ],
          'api.twelvedata.com' => {
            'meta': {'currency': 'USD'},
            'values': [
              {'datetime': '2030-12-13', 'close': '12.5'},
            ],
          },
          _ => {
            'success': true,
            'result': {
              'records': [
                for (var i = 0; i < 9; i++)
                  {
                    'month': '2030-11',
                    'town': 'BEDOK',
                    'flat_type': '4 ROOM',
                    'floor_area_sqm': '92',
                    'resale_price': '${600000 + i * 10000}',
                  },
              ],
            },
          },
        }),
        200,
      );
    }),
  );

  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory()..enter('Added lunch', lunch));
  tearDown(() => ledger.close());

  Finder input(String label) =>
      find.byWidgetPredicate((widget) => widget is Input && widget.label == label);

  Future<void> add(
    WidgetTester tester,
    String name,
    String worth, {
    String? kind,
    String? day,
  }) async {
    await tester.tap(find.text('Add something you own'));
    await tester.pumpAndSettle();
    if (kind != null) await tester.tap(find.text(kind));
    await tester.pumpAndSettle();
    await tester.enterText(input(kind == 'Share or fund' ? 'Ticker' : 'Name'), name);
    await tester.enterText(input(kind == null ? 'Worth in SGD' : 'Worth of one in SGD'), worth);
    if (day != null) await tester.enterText(input('Day'), day);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
  }

  testApp('a home can be added, and valued again, without anything being online', (tester) async {
    final app = await pumpApp(tester, ledger, place: const PricesPlace());
    expect(find.textContaining('Only money so far'), findsOne);
    await add(tester, 'Bedok flat', '850,000');
    expect(find.text(r'S$850,000.00'), findsOne);
    expect(find.text('by you, on 16 Dec'), findsOne);

    await tester.tap(find.text('Bedok flat'));
    await tester.pumpAndSettle();
    expect((app.places.current as PricesPlace).code, 'BEDOK-FLAT');
    expect(find.textContaining('HDB'), findsNothing);
    // The keyboard is in the field already.
    tester.testTextInput.enterText('900000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(r'S$900,000.00'), findsOne);
    expect((app.places.current as PricesPlace).code, isNull);

    await pressCommand(tester, LogicalKeyboardKey.digit1);
    expect(find.bySemanticsLabel(RegExp('^Property, ')), findsOne);
    expect(asked, isEmpty);
  });

  testApp('whose a home is can be said where its price is', (tester) async {
    await pumpApp(tester, ledger, place: const PricesPlace());
    await add(tester, 'Bedok flat', '850,000');
    expect(find.text('Say whose account this is'), findsNothing);
    await tester.tap(find.text('Bedok flat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Say whose account this is'));
    await tester.pumpAndSettle();
    await tester.enterText(input('Names'), 'Adrian, Mei');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Bedok flat belongs to Adrian and Mei'), findsOne);
    expect(tester.widget<Choice>(find.widgetWithText(Choice, 'Mei')).isSelected, isTrue);
  });

  testApp('an account with more in it is named, and belongs to the same people', (tester) async {
    await pumpApp(
      tester,
      ledger,
      place: const PricesPlace(),
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
    );
    await add(tester, 'Bedok flat', '850,000');
    ledger.enter(
      'Added rent',
      Transaction(
        Head(Day(2030, 12, 1)),
        flag: '*',
        postings: [
          Posting('Assets:Property:Bedok-Flat', number: Decimal.parse('10'), currency: 'SGD'),
          Posting('Income:Rent', number: Decimal.parse('-10'), currency: 'SGD'),
        ],
      ),
    );
    await pumpApp(tester, ledger, place: const PricesPlace(code: 'BEDOK-FLAT'));
    expect(find.text('Bedok flat, with all that is in it'), findsOne);
    expect(find.text('Say whose account this is'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testApp('what others like it were sold for only helps a person to decide', (tester) async {
    await pumpApp(tester, ledger, place: const PricesPlace(), web: web);
    await add(tester, 'Bedok flat', '500000');
    await tester.tap(find.text('Bedok flat'));
    await tester.pumpAndSettle();
    await tester.enterText(input('Town'), 'bedok');
    await tester.enterText(input('Rooms'), '4');
    expect(asked, isEmpty);
    await tester.tap(find.text('Look it up'));
    await tester.pumpAndSettle();
    expect(asked.single.url.host, 'data.gov.sg');
    expect(
      find.textContaining(
        r'Half of the 9 flats sold since June 2030 went for S$620,000 to S$660,000',
      ),
      findsOne,
    );
    expect(find.text(r'S$500,000.00'), findsOne);
    await tester.tap(find.text(r'Use S$640,000'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text(r'S$640,000.00'), findsOne);

    // Next year it is known already.
    await tester.tap(find.text('Bedok flat'));
    await tester.pumpAndSettle();
    expect(tester.widget<Input>(input('Rooms')).controller!.text, '4 Room');
  });

  testApp('a flat can be looked up again after anything went wrong', (tester) async {
    var isBroken = true;
    final web = Web(
      MockClient((_) async {
        if (isBroken) throw UnsupportedError('Division by zero');
        return http.Response('{"success": true, "result": {"records": []}}', 200);
      }),
    );
    await pumpApp(tester, ledger, place: const PricesPlace(), web: web);
    await add(tester, 'Bedok flat', '500000');
    await tester.tap(find.text('Bedok flat'));
    await tester.pumpAndSettle();
    await tester.enterText(input('Town'), 'bedok');
    await tester.enterText(input('Rooms'), '4');
    await tester.tap(find.text('Look it up'));
    await tester.pumpAndSettle();
    expect(find.textContaining('gave an answer that the app can’t read'), findsOne);
    isBroken = false;
    await tester.tap(find.text('Look it up'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Too few flats like it'), findsOne);
  });

  testApp('shares are fetched with a person’s own key, once they said which', (tester) async {
    final app = await pumpApp(tester, ledger, place: const PricesPlace(), web: web);
    await add(tester, 'ACME', '10', kind: 'Share or fund', day: '1 Dec 2030');
    await tester.tap(find.text('ACME'));
    await tester.pumpAndSettle();
    expect(input('Ticker'), findsNothing);

    await tester.tap(find.text('Add a key'));
    await tester.pumpAndSettle();
    await tester.enterText(input('Key'), 'a secret');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(find.text('A key has no spaces in it. Copy it again.'), findsOne);
    await tester.enterText(input('Key'), 'secret');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsOne);
    expect(asked, isEmpty);

    await tester.enterText(input('Currency'), 'USD');
    await tester.tap(find.text('Fetch'));
    await tester.pumpAndSettle();
    expect(asked.map((request) => request.url.host).toSet(), {
      'api.frankfurter.dev',
      'api.twelvedata.com',
    });
    // 12.50 dollars at 1.40.
    expect(find.text(r'S$17.50'), findsOne);
    expect(find.textContaining('from Twelve Data, on 13 Dec'), findsOne);
    expect(ledger.exportBeancount(), isNot(contains('secret')));

    // Nothing is asked twice on one day by itself.
    asked.clear();
    await app.prices.update();
    expect(asked, isEmpty);
    unawaited(app.prices.update(isAgain: true));
    await tester.pumpAndSettle();
    expect(asked, isNotEmpty);

    asked.clear();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(input('Ticker'), findsNothing);
    expect(asked.where((request) => request.url.host == 'api.twelvedata.com'), isEmpty);
  });

  testApp('exchange rates come by themselves, until a person turns them off', (tester) async {
    final app = await pumpApp(tester, ledger, place: const PricesPlace(), web: web);
    expect(find.text('Everything is in SGD, so none are needed.'), findsOne);
    await app.ledger.change(const _Dollars());
    await tester.pumpAndSettle();
    expect(asked.map((request) => request.url.host).toSet(), {'api.frankfurter.dev'});
    expect(find.text(r'S$1.40'), findsOne);

    expect(find.textContaining('This counts only for this ${ThisDevice.name}.'), findsOne);

    asked.clear();
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    expect(find.text('Fetch now'), findsNothing);
    await app.prices.update(isAgain: true);
    expect(asked, isEmpty);
    expect(find.text(r'S$1.40'), findsOne);
  });
}

class _Dollars extends LedgerChange<void> {
  const _Dollars();
  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      now.ledger.enter('Added dollars', dollars);
}
