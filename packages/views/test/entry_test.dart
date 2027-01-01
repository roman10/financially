import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/views.dart';

import 'files.dart';

void main() {
  late Ledger ledger;
  setUp(() {
    ledger = Ledger.inMemory();
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [
        ('03-01', '-12.00', 'ALPACA RIDES 11'),
        ('03-08', '-32.00', 'ALPACA RIDES 12'),
      ]),
      bankFile('Osprey', '4444333322221111', [('03-02', '-7.00', 'FINCH')], isCard: true),
      bankFile('Wren', '5555666677778888', [('03-02', '-7.00', 'FINCH')], isCard: true),
      bankFile('Wren', '91', [('03-02', '7.00', 'IN')], currency: 'USD'),
    ]);
  });
  tearDown(() => ledger.close());

  final today = Day(2030, 3, 9); // A Saturday.
  Understood understand(String line) =>
      UnderstandQuery(line, today: today).answer(LedgerNow(ledger));

  test('a line is understood in whole sentences', () {
    for (final (line, text) in [
      ('4.50 kopi cash', r'Kopi, S$4.50. Filed under Eating out, paid in cash, today.'),
      ('kopi 4.50', r'Kopi, S$4.50. Filed under Eating out, paid in cash, today.'),
      (
        '32 owl taxi kestrel yesterday',
        r'Owl taxi, S$32.00. Filed under Transport, paid with Kestrel •••• 1234, yesterday.',
      ),
      (
        '1,234.50 yoga paid with my osprey visa on 3 mar',
        r'Yoga, S$1,234.50. Filed under Health, paid with Osprey card •••• 1111, on 3 Mar.',
      ),
      ('2 kopi 4.50 fri', r'2 kopi, S$4.50. Filed under Eating out, paid in cash, yesterday.'),
      (
        '12 finch for transport 31/12',
        r'Finch, S$12.00. Filed under Transport, paid in cash, on 31 Dec 2029.',
      ),
      (
        '10 gift for ann',
        r'Gift for ann, S$10.00. Paid in cash, today. Review will ask what it was for.',
      ),
      (
        'salary 5000 1234',
        r'Salary, S$5,000.00 received. Filed under Salary, into Kestrel •••• 1234, today.',
      ),
      ('200 atm kestrel', r'Atm, S$200.00 from Kestrel •••• 1234 to cash, today.'),
      (
        '500 to osprey from kestrel',
        r'Transfer, S$500.00 from Kestrel •••• 1234 to Osprey card •••• 1111, today.',
      ),
      ('20 books 91', r'Books, US$20.00. Filed under Books, paid with Wren •••• 91, today.'),
      ('¥900 ramen', 'Ramen, ¥900. Filed under Eating out, paid in cash, today.'),
    ]) {
      expect(understand(line).text, text, reason: line);
      expect(understand(line).entry, isNotNull);
    }
  });

  test('names with numbers, days and accounts in them stay names', () {
    for (final (line, title) in [
      ('7-eleven 5.20', '7-eleven'),
      ('12 may cafe', 'May cafe'),
      ('9 sun cafe', 'Sun cafe'),
      ('9 osprey park tickets', 'Osprey park tickets'),
      ('5 finch,', 'Finch'),
    ]) {
      expect(understand(line).entry?.title, title, reason: line);
    }
  });

  test('a line says what it still needs', () {
    for (final (line, text) in [
      ('', 'Add “kestrel” or “osprey” if it wasn’t cash.'),
      ('kopi', 'Type an amount and what it was for.'),
      ('4.50', 'What was it for?'),
      ('0 kopi', 'above zero'),
      ('5 kopi 2030-03-10', '10 Mar 2030 hasn’t come yet.'),
      ('5 kopi visa', '“visa” can be Osprey card •••• 1111 or Wren card •••• 8888.'),
      ('200 atm', 'Which account did it leave?'),
      ('5 eur kopi kestrel', r'Kestrel •••• 1234 is in S$.'),
      ('5 to kestrel from kestrel', 'It can’t go from Kestrel •••• 1234 to itself.'),
    ]) {
      final Understood(text: said, :entry) = understand(line);
      expect(said, contains(text), reason: line);
      expect(entry, isNull);
    }
  });

  test('it goes where the person filed the same the last time', () {
    expect(understand('8 alpaca').entry!.purpose, isNull);
    final id = ledger.entries.whereType<Transaction>().firstWhere(
      (entry) => entry.narration == 'ALPACA RIDES 11',
    );
    ledger.categorise({id.id!: 'Expenses:Kids'});
    expect(understand('8 alpaca').entry!.purpose!.name, 'Kids');
    expect(understand('8 Alpaca rides').entry!.purpose!.name, 'Kids');
    expect(understand('8 alpaca saddle').entry!.purpose, isNull);
  });

  test('what is added counts once if the bank shows it already', () async {
    Future<Message> add(String line) async =>
        AddEntry(understand(line).entry!).make(LedgerNow(ledger), (_) {});
    expect((await add('4.50 kopi')).text, r'Kopi, S$4.50 added');

    final message = await add('32 zoo trip for kids kestrel on 8 mar');
    expect(message.text, startsWith(r'Zoo trip, S$32.00 added. The bank shows it already'));
    expect(ledger.typedMatches, hasLength(1));
    TakeBack(message.undo!).make(LedgerNow(ledger), (_) {});
    expect(ledger.typedMatches, isEmpty);

    final income = await add('+50 prize from ann');
    final prize = ledger.entries.whereType<Transaction>().singleWhere(
      (entry) => entry.payee == 'Prize from ann',
    );
    expect(income.text, r'Prize from ann, S$50.00 added');
    expect(
      [for (final posting in prize.postings) (posting.account, '${posting.number}')],
      [('Income:To-Review', '-50'), ('Assets:Cash', '50')],
    );
  });

  test('it says so only if that is saved, which a newer version of the app may have to do', () {
    // Whatever that version works out counts as its own.
    final newer = Ledger.inMemory(derivation: (number: 3, rework: null));
    addTearDown(newer.close);
    newer
      ..receive(ledger.changes.since(const {}))
      ..setBalance(
        'Assets:Kestrel:1234',
        StatedBalance(Day(2030, 3, 1), Decimal.parse('99')),
        'SGD',
      );
    ledger.receive(newer.changes.since(ledger.changes.known));

    final entry = understand('32 zoo trip for kids kestrel on 8 mar').entry!;
    expect(AddEntry(entry).make(LedgerNow(ledger), (_) {}).text, r'Zoo trip, S$32.00 added');
    expect(ledger.typedMatches, isEmpty);

    newer
      ..receive(ledger.changes.since(newer.changes.known))
      ..settle();
    ledger.receive(newer.changes.since(ledger.changes.known));
    expect(ledger.typedMatches, hasLength(1));
  });

  group('shares', () {
    setUp(
      () => ledger.importStatements([
        tradesFile('Grey Heron', [
          ('02-01', 'ACME-CLASS-C', '100', '250'),
          ('02-02', 'ACME-CLASS-A', '1', '260'),
        ]),
        tradesFile('Stork', [('02-01', 'KITE', '1000', '1.05')], currency: 'SGD'),
      ]),
    );

    test('are understood by the start of their code', () {
      const dividend =
          '42.565 ACME-CLASS-C at US\$285.31, US\$12,144.22 in all. Filed under Dividends, '
          'into Grey Heron, today.';
      for (final (line, text) in [
        ('42.565 acme class c at 285.31 dividend', dividend),
        ('dividend 42.565 shares of acme-class-c @285.31 usd grey heron', dividend),
        (r'42.565 ACME-CLASS-C $285.31 each dividend from grey heron', dividend),
        ('42.565 acme class c shares at us\$285.31 dividends reinvested into heron', dividend),
        (
          '100 kite at 1.1 from kestrel 1234 yesterday',
          'S\$1.10, S\$110.00 in all. Paid with Kestrel •••• 1234, into Stork, yesterday.',
        ),
        ('bought 1,000 kite at 1.1 on 3 mar cash', 'Paid in cash, into Stork, on 3 Mar.'),
        ('5 kite at 1 salary', 'Filed under Salary, into Stork, today.'),
      ]) {
        final Understood(text: said, :entry) = understand(line);
        expect(said.replaceAll('\u00a0', ' '), contains(text), reason: line);
        expect(entry, isNotNull);
      }
    });

    test('that aren’t clear yet are asked about', () {
      for (final (line, text) in [
        ('', 'Shares go in as “10 acme class a at 20.50 dividend”.'),
        ('10 acme at 20 dividend', 'Which shares? Add “acme class c” or “acme class a”.'),
        ('10 shares at 20 dividend', 'Which shares?'),
        ('42 kite', 'Type what one of them cost, as in “10 kite at 20.50”.'),
        ('kite at 1.10 dividend', 'Type how many there were'),
        ('us\$200 kite at 1.10 dividend', 'Type how many there were'),
        ('10 kite at 0 dividend', 'above zero'),
        ('10 kite at 1.10', 'Add “dividend” if that paid for them, or the account that did.'),
        ('10 kite at 1.10 raffle', 'Add “dividend”'),
        ('10 kite at 1.10 usd dividend', 'KITE has its price in S\$.'),
        (
          '1 acme class c at 250 from kestrel',
          'Kestrel •••• 1234 is in S\$, and ACME-CLASS-C has its price in US\$.',
        ),
        ('10 kite at 1.10 from grey heron', 'Grey Heron can’t pay for shares.'),
        ('10 kite at 1.10 dividend grey heron', 'Grey Heron has none of these shares.'),
        ('10 kite at 1.10 from visa', '“visa” can be Osprey card'),
        ('10 kite at 1.10 dividend 2030-03-10', 'hasn’t come yet'),
        ('sold 10 kite', 'Type what one of them was sold for'),
        ('sold 10 kite at 1.10', 'Which account got the money?'),
        ('-10 kite at 1.10', 'Which account got the money?'),
        ('sold 1001 kite at 1.10 cash', 'Stork had only 1,000\u00a0KITE to sell today.'),
        ('sold 10 kite at 1.10 cash on 1 jan', 'Stork had no KITE to sell on 1 Jan.'),
        ('sold 10 kite at 1.10 into grey heron', 'Grey Heron can’t get the money for them.'),
        ('sold 1 acme class c at 250 into kestrel', 'Kestrel •••• 1234 is in S\$'),
      ]) {
        final Understood(text: said, :entry) = understand(line);
        expect(said, contains(text), reason: line);
        expect(entry, isNull);
      }
    });

    test('aren’t seen in lines about money', () {
      for (final (line, title) in [
        ('5 kite string', 'Kite string'),
        ('s\$5 kite', 'Kite'),
        ('kite 5.20 for shopping cash', 'Kite'),
        ('4 units aircon service 120.00', '4 units aircon service'),
        ('lunch at 7 eleven 5.20', 'Lunch at 7 eleven'),
        ('12.50 noodles at osprey park', 'Noodles at osprey park'),
      ]) {
        final entry = understand(line).entry;
        expect((entry?.title, entry?.shares), (title, null), reason: line);
      }
    });

    test('come in with what they cost, and can be taken back', () async {
      final now = LedgerNow(ledger);
      Decimal held() => ledger.book.balances()['Assets:GreyHeron']!['ACME-CLASS-C'] ?? Decimal.zero;
      final entry = understand('42.565 acme class c at 285.31 dividend').entry!;
      final message = AddEntry(entry).make(now, (_) {});
      expect(message.text.replaceAll('\u00a0', ' '), '42.565 ACME-CLASS-C added');
      expect(held(), Decimal.parse('142.565'));
      expect(ledger.book.problems, isEmpty);
      expect(
        ledger.exportBeancount(ids: false).replaceAll(RegExp(' {3,}'), '  '),
        contains('''
2030-03-09 * "Dividend" ""
  Income:Dividends  -12144.22 USD
  Assets:GreyHeron  42.565 ACME-CLASS-C {285.31 USD}
'''),
      );
      expect(
        understand('42.565 acme class c at 285.31 dividend').text.replaceAll('\u00a0', ' '),
        endsWith('The ledger has 42.565 ACME-CLASS-C from 9 Mar already.'),
      );
      final row = TransactionsQuery(
        const TransactionFilter(),
        today: today,
      ).answer(LedgerNow(ledger)).rows.first;
      expect(
        (row.title, row.purpose, row.account, row.amount),
        ('Dividend', 'Received', 'Grey Heron', r'US$12,144.22'),
      );
      TakeBack(message.undo!).make(LedgerNow(ledger), (_) {});
      expect(held(), Decimal.parse('100'));
    });

    test('that were sold leave with a gain, and the bank’s row counts once', () {
      final entry = understand('sold 100 kite at 1.2 into kestrel 1234 yesterday');
      expect(
        entry.text.replaceAll('\u00a0', ' '),
        r'100 KITE sold at S$1.20, S$120.00 in all. From Stork into Kestrel •••• 1234, yesterday.',
      );
      final message = AddEntry(entry.entry!).make(LedgerNow(ledger), (_) {});
      expect(message.text.replaceAll('\u00a0', ' '), '100 KITE sold');
      expect(ledger.book.balances()['Assets:Stork']!['KITE'], Decimal.parse('900'));
      expect(ledger.book.balances()['Income:Capital-Gains']!['SGD'], Decimal.parse('-15'));
      expect(ledger.book.problems, isEmpty);
      expect(
        understand('sold 100 kite at 1.2 from stork to kestrel 1234').text
            .replaceAll('\u00a0', ' '),
        endsWith('The ledger has a sale of 100 KITE on 8 Mar already.'),
      );
      final row = TransactionsQuery(
        const TransactionFilter(),
        today: today,
      ).answer(LedgerNow(ledger)).rows.singleWhere((row) => row.title == 'KITE');
      expect(row.purpose, 'Sold');

      ledger.importStatements([
        bankFile('Kestrel', '700001234', [('03-08', '120.00', 'STORK 77')]),
      ]);
      expect(ledger.typedMatches, hasLength(1));
      expect(ledger.book.balances()['Assets:Stork']!['KITE'], Decimal.parse('900'));
      expect(ledger.book.problems, isEmpty);
    });

    test('can be sold on a day before a split or a merger', () {
      Decimal n(String number) => Decimal.parse(number);
      const line = 'sold 600 kite at 1.2 from stork into cash on 20 feb';
      ledger.record(
        'Merger',
        Merger('KITE', Day(2030, 3, 4), into: 'OWL', now: n('1'), before: n('2')),
      );
      expect(understand(line).entry, isNotNull);
      ledger.record('Split', Split('KITE', Day(2030, 3, 1), now: n('1'), before: n('10')));
      AddEntry(understand(line).entry!).make(LedgerNow(ledger), (_) {});
      expect(ledger.book.balances()['Assets:Stork']!['OWL'], n('20'));
      expect(ledger.book.problems, isEmpty);
    });

    test('that were sold before others were leave enough for those', () {
      final later = understand('sold 950 kite at 1.2 cash').entry!;
      AddEntry(later).make(LedgerNow(ledger), (_) {});
      expect(
        understand('sold 60 kite at 1.2 cash on 20 feb').text.replaceAll('\u00a0', ' '),
        'Stork had only 50 KITE to sell on 20 Feb.',
      );
      expect(understand('sold 50 kite at 1.2 cash on 20 feb').entry, isNotNull);
    });

    test('that were sold before others moved leave enough for those', () {
      ledger.record(
        'Move',
        UnitsMoved(
          'KITE',
          Day(2030, 3, 4),
          Decimal.parse('950'),
          from: 'Assets:Stork',
          to: 'Assets:GreyHeron',
        ),
      );
      expect(
        understand('sold 60 kite at 1.2 from stork into cash on 20 feb').text
            .replaceAll('\u00a0', ' '),
        'Stork had only 50 KITE to sell on 20 Feb.',
      );
    });

    test('aren’t said to be sold if nobody can tell which', () {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      Transaction buy(int day, String price) => Transaction(
        Head(Day(2030, 1, day)),
        narration: 'Buy',
        postings: [
          Posting(
            'Assets:Strict',
            number: Decimal.parse('10'),
            currency: 'KITE',
            cost: CostSpec(perUnit: Decimal.parse(price), currency: 'SGD'),
          ),
          const Posting('Assets:Cash'),
        ],
      );
      other.save('Bought', [
        Open(Head(Day(2030, 1, 1)), 'Assets:Strict'),
        Open(Head(Day(2030, 1, 1)), 'Assets:Cash'),
        buy(2, '90'),
        buy(3, '91'),
      ]);
      expect(other.book.problems, isEmpty);
      final entry = UnderstandQuery(
        'sold 5 kite at 100 cash',
        today: today,
      ).answer(LedgerNow(other)).entry!;
      expect(() => AddEntry(entry).make(LedgerNow(other), (_) {}), throwsArgumentError);
      expect(other.book.problems, isEmpty);
      expect(other.entries.whereType<Transaction>(), hasLength(2));
    });

    test('that were sold from two purchases are known as one sale', () {
      AddEntry(understand('100 kite at 1.1 cash into stork').entry!)
          .make(LedgerNow(ledger), (_) {});
      const line = 'sold 1050 kite at 1.2 from stork into cash';
      AddEntry(understand(line).entry!).make(LedgerNow(ledger), (_) {});
      AddEntry(understand('1100 kite at 1.1 cash into stork').entry!)
          .make(LedgerNow(ledger), (_) {});
      expect(understand(line).text, contains('The ledger has a sale of'));
    });

    test('that an account paid for count once if the bank shows that', () {
      ledger.importStatements([
        bankFile('Kestrel', '700001234', [('03-08', '-110.00', 'STORK 77')]),
      ]);
      final entry = understand('100 kite at 1.1 from kestrel 1234').entry!;
      final message = AddEntry(entry).make(LedgerNow(ledger), (_) {});
      expect(message.text, endsWith('The bank shows it already, so it counts once.'));
      expect(ledger.book.balances()['Assets:Stork']!['KITE'], Decimal.parse('1100'));
      expect(ledger.typedMatches, hasLength(1));
      expect(ledger.book.problems, isEmpty);
    });
  });
}
