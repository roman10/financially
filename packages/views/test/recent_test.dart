import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

import 'files.dart';

void main() {
  late Ledger ledger;
  setUp(() {
    ledger = Ledger.inMemory();
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [('03-08', '-32.00', 'ALPACA RIDES 12')]),
      bankFile('Osprey', '4444333322221111', [('03-02', '-7.00', 'FINCH')], isCard: true),
      bankFile('Wren', '5555666677778888', [('03-02', '-7.00', 'FINCH')], isCard: true),
      bankFile('Wren', '91', [('03-02', '7.00', 'IN')], currency: 'USD'),
    ]);
  });
  tearDown(() => ledger.close());

  final today = Day(2030, 3, 9);
  NewEntry? understand(String line, {Day? on}) =>
      UnderstandQuery(line, today: on ?? today).answer(LedgerNow(ledger)).entry;
  Message add(String line, {Day? on}) =>
      AddEntry(understand(line, on: on)!).make(LedgerNow(ledger), (_) {});
  List<Recent> recent({Day? on}) => RecentQuery(today: on ?? today).answer(LedgerNow(ledger));
  List<String> lines() => [for (final one in recent()) one.line];

  void enter(List<(String account, String number, String currency)> postings, {String? payee}) =>
      ledger.enter(
        'Added',
        Transaction(
          Head(Day(2030, 3, 5)),
          flag: '*',
          payee: payee,
          narration: payee == null ? 'Something' : null,
          postings: [
            for (final (account, number, currency) in postings)
              Posting(account, number: Decimal.parse(number), currency: currency),
          ],
        ),
      );

  test('each comes back as the same, on the day that it is asked', () {
    for (final (typed, line, about, amount) in [
      ('kopi 4.50', '4.50 Kopi', 'Eating out · Cash', r'S$4.50'),
      (
        '1234.5 owl taxi kestrel',
        '1,234.50 Owl taxi with kestrel',
        'Transport · Kestrel •••• 1234',
        r'S$1,234.50',
      ),
      (
        '12 finch for transport osprey visa',
        '12.00 Finch with osprey',
        'Transport · Osprey card •••• 1111',
        r'S$12.00',
      ),
      ('10 gift for ann', '10.00 Gift for ann', 'Not sorted yet · Cash', r'S$10.00'),
      ('20 books 91', '20.00 Books with wren 91', 'Books · Wren •••• 91', r'US$20.00'),
      ('¥900 ramen', '¥900 Ramen', 'Eating out · Cash', '¥900'),
      ('12 chf fondue for eating out', 'CHF 12.00 Fondue', 'Eating out · Cash', null),
      (
        'salary 5000 1234',
        '5,000.00 Salary into kestrel',
        'Salary · Kestrel •••• 1234',
        r'+S$5,000.00',
      ),
      ('+50 prize from ann', '+50.00 Prize from ann', 'Not sorted yet · Cash', r'+S$50.00'),
      (
        '500 to osprey from kestrel',
        '500.00 Transfer from kestrel to osprey',
        'Kestrel •••• 1234 to Osprey card •••• 1111',
        r'S$500.00',
      ),
      ('200 atm kestrel', '200.00 Atm from kestrel to cash', 'Kestrel •••• 1234 to Cash', null),
    ]) {
      final message = add(typed, on: Day(2030, 3, 8));
      final one = recent().first;
      expect((one.line, one.about), (line, about), reason: typed);
      if (amount != null) expect(one.amount, amount);
      expect(one.cameIn, one.amount.startsWith('+'));

      final before = understand(typed)!, again = understand(one.line)!;
      expect(
        (again.title, again.day, again.money, again.account, again.purpose, again.isOut),
        (before.title, today, before.money, before.account, before.purpose, before.isOut),
      );
      TakeBack(message.undo!).make(LedgerNow(ledger), (_) {});
    }
  });

  test('the newest is first, each is there once, and not more than a few', () {
    expect(lines(), isEmpty);
    add('4.50 kopi on 1 mar');
    add('3 bus on 2 mar');
    add('6 lunch');
    add('5 cake');
    expect(lines(), ['5.00 Cake', '6.00 Lunch', '3.00 Bus', '4.50 Kopi']);
    add('4.50 kopi');
    add('4.80 kopi');
    expect(lines(), ['4.80 Kopi', '4.50 Kopi', '5.00 Cake', '6.00 Lunch', '3.00 Bus']);
    add('7 soup');
    expect(lines(), hasLength(5));
    expect(recent(on: Day(2032, 3, 9)), isEmpty, reason: 'That was long ago.');
  });

  test('it is filed where the person has it now', () {
    add('8 alpaca');
    expect(recent().single.about, 'Not sorted yet · Cash');
    final id = ledger.entries.whereType<Transaction>().singleWhere((e) => e.payee == 'Alpaca').id!;
    ledger.categorise({id: 'Expenses:Kids'});
    expect((recent().single.line, recent().single.about), ('8.00 Alpaca', 'Kids · Cash'));
    expect(understand('8.00 Alpaca')!.purpose!.name, 'Kids');

    // The same name was for something else since, so this one has to say it.
    add('9 alpaca for books');
    expect(
      [for (final one in recent()) (one.line, one.about)],
      [('9.00 Alpaca', 'Books · Cash'), ('8.00 Alpaca for Kids', 'Kids · Cash')],
    );
  });

  test('what a bank shows by now still counts, and what only a bank shows doesn’t', () {
    expect(recent(), isEmpty);
    add('32 zoo trip for kids kestrel on 7 mar');
    expect(ledger.typedMatches, hasLength(1));
    expect(lines(), ['32.00 Zoo trip with kestrel']);
  });

  test('what no line can say is left out', () {
    enter([('Expenses:Kids', '3', 'SGD'), ('Assets:Cash', '-3', 'SGD')]);
    enter([
      ('Expenses:Kids', '3', 'SGD'),
      ('Expenses:Books', '2', 'SGD'),
      ('Assets:Cash', '-5', 'SGD'),
    ], payee: 'Shop');
    enter([('Expenses:Kids', '3', 'SGD'), ('Assets:Cash', '-3', 'SGD')], payee: 'Tea yesterday');
    enter([('Expenses:Kids', '3', 'SGD'), ('Expenses:Books', '-3', 'SGD')], payee: 'Moved');
    enter([('Assets:Cash', '3', 'SGD'), ('Equity:Opening-Balances', '-3', 'SGD')], payee: 'Start');
    expect(recent(), isEmpty);
    ledger.importStatements([
      tradesFile('Stork', [('02-01', 'KITE', '1000', '1.05')], currency: 'SGD'),
    ]);
    add('100 kite at 1.1 from kestrel');
    add('sold 10 kite at 1.2 cash');
    expect(recent(), isEmpty);
    // “5 kite” alone would be about shares.
    add(r's$5 kite');
    expect(lines(), [r'S$5.00 Kite']);
  });

  test('a Beancount file isn’t typed by hand', () {
    final folder = Directory.systemTemp.createTempSync('recent_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/some.beancount')
      ..writeAsStringSync('''
2030-01-01 open Assets:Cash
2030-01-01 open Expenses:Kids
2030-03-08 * "Kite" ""
  Expenses:Kids  5 SGD
  Assets:Cash
2030-03-08 * "Owl" ""
  Expenses:Kids  5 SGD
  Assets:Cash  -5 SGD
''');
    ledger.importBeancount(file.path);
    expect(recent(), isEmpty);
  });

  test('those of the demo', () {
    final demo = Ledger.inMemory();
    addTearDown(demo.close);
    Demo().fill(demo);
    expect(
      [
        for (final one in RecentQuery(today: Demo.defaultToday).answer(LedgerNow(demo)))
          (one.line, one.about),
      ],
      [
        ('1.80 Kopi', 'Eating out · Cash'),
        ('28.00 Haircut', 'Health · Cash'),
        ('4.50 Kopi', 'Eating out · Cash'),
        ('32.75 Lunch with Noor with uob card 4417', 'Eating out · UOB card •••• 4417'),
        ('96.55 Dinner with citi', 'Eating out · Citi card •••• 7731'),
      ],
    );
  });
}
