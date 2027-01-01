import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prices/sources.dart' show Web;
import 'package:pursefolk/src/phone/page_button.dart';

import '../support.dart';
import 'phone_support.dart';

/// Whether the phone fetches exchange rates, which a person decides on its Prices page.
void main() {
  final asked = <Uri>[];
  late Future<http.Response> Function() answer;
  final web = Web(
    MockClient((request) {
      asked.add(request.url);
      return answer();
    }),
  );
  Future<http.Response> rates() async => http.Response(
    jsonEncode([
      for (final (quote, rate) in [('USD', 1.0), ('SGD', 1.4)])
        {'date': '2030-12-13', 'quote': quote, 'rate': rate},
    ]),
    200,
  );
  Future<http.Response> offline() async => throw http.ClientException('No network.');

  late Ledger ledger;
  setUp(() {
    asked.clear();
    answer = rates;
    ledger = Ledger.inMemory()
      ..enter('Added lunch', lunch)
      ..enter('Added dollars', dollars);
  });
  tearDown(() => ledger.close());

  Future<void> tap(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      // A list only has what is near.
      final list = find.byType(Scrollable).hitTestable().last;
      await tester.scrollUntilVisible(find.text(text), 200, scrollable: list);
    }
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).hitTestable().last);
    await tester.pumpAndSettle();
  }

  /// Opens the app, which then looks for rates by itself.
  Future<App> open(WidgetTester tester, {Size size = phoneSize, PretendedLedgers? phones}) async {
    final app = await pumpPhone(tester, ledger, web: web, size: size, phones: phones);
    unawaited(app.prices.update());
    await tester.pumpAndSettle();
    return app;
  }

  Future<void> openPrices(WidgetTester tester) async {
    await tester.tap(find.byType(PageButton).hitTestable());
    await tester.pumpAndSettle();
    // With several ledgers there is a sheet in between.
    if (find.text('Your computer and prices').evaluate().isNotEmpty) {
      await tap(tester, 'Your computer and prices');
    }
    await tap(tester, 'Prices and exchange rates');
  }

  testPhone('the page is two taps away, and says what this phone does', (tester) async {
    final app = await open(tester);
    expect(asked, isNotEmpty);
    await openPrices(tester);
    expect(app.places.current, isA<PricesPlace>());
    expect(find.text(r'S$1.40'), findsOne);
    expect(find.textContaining('This phone fetches them once a day'), findsOne);
    expect(find.textContaining('This counts only for this phone.'), findsOne);
    expect(find.textContaining('These are set on your computer.'), findsOne);

    asked.clear();
    await tap(tester, 'Turn off');
    expect(find.textContaining('This phone doesn’t fetch any.'), findsOne);
    expect(find.text('Fetch now'), findsNothing);
    expect(find.text(r'S$1.40'), findsOne, reason: 'What it has stays.');
    await app.prices.update(isAgain: true);
    await tester.pump(const Duration(hours: 3));
    expect(asked, isEmpty);

    await tap(tester, 'Turn on');
    await tap(tester, 'Fetch now');
    expect(asked, isNotEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('turning them off stops a try that waits for its turn', (tester) async {
    answer = offline;
    await open(tester);
    expect(asked, isNotEmpty);
    asked.clear();
    await tester.pump(const Duration(seconds: 70));
    await tester.pumpAndSettle();
    expect(asked, isNotEmpty, reason: 'It tries again by itself.');

    await openPrices(tester);
    asked.clear();
    await tap(tester, 'Turn off');
    await tester.pump(const Duration(hours: 3));
    await tester.pumpAndSettle();
    expect(asked, isEmpty);
  });

  testPhone('turning them off while they are fetched ends that, and on begins anew', (
    tester,
  ) async {
    final gate = Completer<void>();
    answer = () => gate.future.then((_) => offline());
    await open(tester);
    expect(asked, hasLength(1));
    await openPrices(tester);
    await tap(tester, 'Turn off');
    gate.complete();
    await tester.pumpAndSettle();
    expect(asked, hasLength(1), reason: 'Neither the other source nor another day is asked.');

    answer = rates;
    await tap(tester, 'Turn on');
    expect(asked, hasLength(2));
    expect(find.text(r'S$1.40'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('with several ledgers it says which one it is about', (tester) async {
    await open(tester, phones: PretendedLedgers());
    await openPrices(tester);
    expect(find.textContaining('This phone fetches them for Family once a day'), findsOne);
    await tap(tester, 'Turn off');
    expect(find.textContaining('This phone doesn’t fetch any for Family.'), findsOne);
    expect(find.text('Exchange rates for Family aren’t fetched on this device any more'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('it fits the smallest phone with text at double size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, size: smallPhone, phones: PretendedLedgers());
    await openPrices(tester);
    expect(tester.takeException(), isNull);
    await tap(tester, 'Turn off');
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });
}
