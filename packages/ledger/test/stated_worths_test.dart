import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

/// A file with what an account held at the end of March.
StatementFile portfolio(String name, String units, String worth, {String number = '1'}) =>
    file(name, [
      statement(
        const [],
        number: number,
        holdings: holding('2030-03-31', [(units, 'KITE', worth, null)]),
      ),
    ]);

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  List<String> prices([Ledger? from]) => [
    for (final Price(:day, :currency, :number, :quote) in (from ?? ledger).entries.whereType())
      '${day.iso} $currency $number $quote',
  ];

  test('what a bank says investments were worth becomes a price, until its file is taken back', () {
    final batch = ledger.importStatements([portfolio('march.pdf', '350.0000', '742.00')]).batch!;
    expect(prices(), ['2030-03-31 KITE 2.12 SGD']);
    final entry = ledger.entries.whereType<Price>().single;
    expect(ledger.fileOfPrice(entry.id!), isNotNull);
    expect(ledger.book.problems, isEmpty);

    // Once more says nothing new.
    ledger.importStatements([portfolio('march.pdf', '350.0000', '742.00')]);
    expect(prices(), hasLength(1));
    ledger.undo(batch.id);
    ledger.settle();
    expect(prices(), isEmpty);
  });

  test('of two accounts that hold the same, the one with more units says it best', () {
    final files = [
      portfolio('a.pdf', '3', '6.37'),
      portfolio('b.pdf', '350', '742.00', number: '2'),
    ];
    for (final order in [files, files.reversed.toList()]) {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importStatements(order);
      expect(prices(other), ['2030-03-31 KITE 2.12 SGD']);
    }
  });

  test('a price has as many digits as it takes to get back to what all of it was worth', () {
    for (final (units, all) in [('3', '100.00'), ('1234.5678', '98765.43'), ('0.0003', '12.10')]) {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importStatements([portfolio('march.pdf', units, all)]);
      final price = other.entries.whereType<Price>().single.number;
      expect((price * d(units)).withScale(2), d(all), reason: units);
    }
  });

  test('two devices work out the same, and a price that a person enters stays theirs', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger.importStatements([portfolio('march.pdf', '350', '742.00')]);
    ledger.save('Priced', [Price(Head(Day(2030, 3, 31)), 'KITE', d('3'), 'SGD')]);
    exchange(ledger, other);
    expect(prices(other), prices());
    expect(prices(), hasLength(2));
    expect(saved(other), saved(ledger));
    final typed = ledger.entries.whereType<Price>().singleWhere((price) => price.number == d('3'));
    expect(ledger.fileOfPrice(typed.id!), isNull);
  });
}
