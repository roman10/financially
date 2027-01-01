import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

/// Money that a file says went to another account of the same person, or came from one.
void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Statement service(List<StatementRow> rows) =>
      statement(rows, bank: 'Osprey', number: '', ledgerAccount: 'Assets:Osprey');
  void import(String name, Statement of) => ledger.importStatements([
    file(name, [of]),
  ]);
  StatementRow payout(String day, String amount) =>
      row(day, amount, 'Payout to your bank', isOwnMoney: true);
  Decimal inside(String account) => ledger.entries
      .whereType<Transaction>()
      .expand((entry) => entry.postings)
      .where((posting) => posting.account == account)
      .fold(Decimal.zero, (sum, posting) => sum + posting.number!);

  test('is neither spent nor earned, and nothing is asked about it', () {
    import(
      'osprey.csv',
      service([
        row('2030-03-01', '100.00', 'Card payment'),
        payout('2030-03-04', '-80.00'),
        row('2030-03-05', '30.00', 'Top-up', isOwnMoney: true),
      ]),
    );
    expect(ledger.questions.single.about.amount, d('100.00'));
    expect(inside(elsewhere), d('50.00'));
    expect(ledger.book.problems, isEmpty);
  });

  test('leaves nothing there if it came back', () {
    import(
      'osprey.csv',
      service([
        payout('2030-03-04', '-80.00'),
        row('2030-03-06', '80.00', 'Payout that failed', isOwnMoney: true),
      ]),
    );
    expect(inside(elsewhere), Decimal.zero);
    expect(ledger.questions, isEmpty);
  });

  for (final isFirst in [true, false]) {
    test('is a transfer once the bank shows it, ${isFirst ? 'after' : 'before'} the payout', () {
      final files = [
        // Over a weekend with a holiday.
        () => import('osprey.csv', service([payout('2030-03-01', '-80.00')])),
        () => import('kestrel.csv', statement([row('2030-03-07', '80.00', 'OSPREY PAYMENTS LTD')])),
      ];
      for (final act in isFirst ? files : files.reversed) {
        act();
      }
      expect(ledger.transfers.single.reason, MatchReason.place);
      expect(ledger.questions, isEmpty);
      expect((inside(elsewhere), inside(inTransit)), (Decimal.zero, Decimal.zero));
      expect(ledger.settle(), isNull);
    });
  }

  test('is asked about if only the amount fits, and stays if it is another', () {
    import('osprey.csv', service([payout('2030-03-01', '-80.00')]));
    import('kestrel.csv', statement([row('2030-03-02', '80.00', 'INVOICE 7')]));
    final question = ledger.questions.single as WhichEntry;
    expect(question.kind, MatchKind.transfer);
    ledger.sayNotTheSame(question.about.entry.id!, [question.candidates.single.entry.id!]);
    expect(ledger.questions.single.about.bankText, 'INVOICE 7');
    expect(inside(elsewhere), d('80.00'));
  });

  test('before the payout or long after it isn’t the same money', () {
    import('osprey.csv', service([payout('2030-03-08', '-80.00')]));
    import(
      'kestrel.csv',
      statement([
        row('2030-03-02', '80.00', 'OSPREY PAYMENTS LTD'),
        row('2030-03-20', '80.00', 'OSPREY PAYMENTS LTD'),
      ]),
    );
    expect(ledger.transfers, isEmpty);
  });

  group('that failed and was sent again', () {
    void importAll({required String again, String arrived = '2030-03-06'}) {
      import(
        'osprey.csv',
        service([
          payout('2030-03-01', '-80.00'),
          row('2030-03-04', '80.00', 'Payout that failed', isOwnMoney: true),
          payout(again, '-80.00'),
        ]),
      );
      import('kestrel.csv', statement([row(arrived, '80.00', 'OSPREY PAYMENTS LTD')]));
    }

    for (final again in ['2030-03-04', '2030-03-05']) {
      test('on $again is matched with what arrived', () {
        importAll(again: again);
        final from = ledger.entry(ledger.transfers.single.from)! as Transaction;
        expect(from.day.iso, again);
        expect(ledger.questions, isEmpty);
        expect((inside(elsewhere), inside(inTransit)), (Decimal.zero, Decimal.zero));
        expect(ledger.settle(), isNull);
      });
    }

    test('is asked about if it arrived before that', () {
      importAll(again: '2030-03-05', arrived: '2030-03-03');
      expect(ledger.transfers, isEmpty);
      expect(ledger.questions.single, isA<WhichEntry>());
    });

    test('is asked about if two payouts are left that fit', () {
      import(
        'osprey.csv',
        service([payout('2030-03-01', '-80.00'), payout('2030-03-02', '-80.00')]),
      );
      import('kestrel.csv', statement([row('2030-03-04', '80.00', 'OSPREY PAYMENTS LTD')]));
      expect(ledger.transfers, isEmpty);
      expect(ledger.questions.single, isA<WhichEntry>());
    });
  });

  group('in another currency than it arrives in', () {
    Statement dollars(List<StatementRow> rows) => statement(
      rows,
      bank: 'Osprey',
      number: '',
      ledgerAccount: 'Assets:Osprey',
      currency: 'USD',
    );

    /// A card that paid in dollars, which tells of a rate of 1.35.
    final rate = row('2030-02-20', '-13.50', 'LUNCH', foreign: AmountValue(d('10.00'), 'USD'));
    void importAll(List<StatementRow> paidOut, List<StatementRow> arrived) {
      import('osprey.csv', dollars(paidOut));
      import('kestrel.csv', statement(arrived));
    }

    Iterable<WhichEntry> asked() => ledger.questions.whereType<WhichEntry>();

    for (final (day, amount) in [
      ('2030-03-01', '135.00'),
      ('2030-03-04', '132.10'),
      ('2030-03-08', '131.00'),
    ]) {
      test('is a transfer if only $amount on $day fits', () {
        importAll(
          [payout('2030-03-01', '-100.00')],
          [rate, row(day, amount, 'OSPREY PAYMENTS LTD')],
        );
        expect(ledger.transfers.single.reason, MatchReason.place);
        expect(asked(), isEmpty);
        expect(inside(incomeToReview), Decimal.zero);
        expect((inside(elsewhere), inside(inTransit)), (Decimal.zero, Decimal.zero));
        expect(ledger.book.problems, isEmpty);
        expect(ledger.settle(), isNull);
      });
    }

    test('is asked about if no bank tells of a rate, or it is not that close', () {
      importAll([payout('2030-03-01', '-100.00')], [row('2030-03-04', '132.00', 'OSPREY LTD')]);
      expect(ledger.transfers, isEmpty);
      expect(asked(), hasLength(1));
      import('later.csv', statement([rate]));
      expect(ledger.transfers, hasLength(1));
    });

    test('is asked about if the amount is off by more than usual', () {
      importAll(
        [payout('2030-03-01', '-100.00')],
        [rate, row('2030-03-04', '124.00', 'OSPREY PAYMENTS LTD')],
      );
      expect(ledger.transfers, isEmpty);
      expect(asked(), hasLength(1));
    });

    test('is asked about if two arrivals or two payouts fit', () {
      importAll(
        [payout('2030-03-01', '-100.00')],
        [
          rate,
          row('2030-03-04', '132.00', 'OSPREY PAYMENTS LTD'),
          row('2030-03-05', '129.00', 'OSPREY PAYMENTS LTD'),
        ],
      );
      expect(ledger.transfers, isEmpty);
      expect(asked(), hasLength(1));
      final other = ledger = Ledger.inMemory();
      addTearDown(other.close);
      importAll(
        [payout('2030-03-01', '-100.00'), payout('2030-03-02', '-101.00')],
        [rate, row('2030-03-04', '132.00', 'OSPREY PAYMENTS LTD')],
      );
      expect(ledger.transfers, isEmpty);
      expect(asked(), hasLength(1));
    });

    test('is left alone if nothing names the service, or it is no payout, or too long ago', () {
      importAll(
        [
          payout('2030-03-01', '-100.00'),
          row('2030-04-01', '-100.00', 'Refund'),
          payout('2030-05-01', '-100.00'),
          payout('2030-06-04', '-100.00'),
        ],
        [
          rate,
          row('2030-03-04', '132.00', 'INVOICE 7'),
          row('2030-04-06', '132.00', 'OSPREY PAYMENTS LTD'),
          row('2030-05-20', '132.00', 'OSPREY PAYMENTS LTD'),
          row('2030-06-02', '132.00', 'OSPREY PAYMENTS LTD'),
        ],
      );
      expect(ledger.transfers, isEmpty);
      expect(asked(), isEmpty);
    });

    test('is left to a person who gave what arrived a category', () {
      import('kestrel.csv', statement([rate, row('2030-03-04', '132.00', 'OSPREY PAYMENTS LTD')]));
      final id = ledger.entries.whereType<Transaction>().last.id!;
      ledger.categorise({id: 'Income:Sales'});
      import('osprey.csv', dollars([payout('2030-03-01', '-100.00')]));
      expect(ledger.transfers, isEmpty);
      expect(inside('Income:Sales'), d('-132.00'));
    });

    test('goes to the payout of the same amount first', () {
      import('osprey-sgd.csv', service([payout('2030-03-02', '-132.00')]));
      importAll(
        [payout('2030-03-01', '-100.00')],
        [rate, row('2030-03-04', '132.00', 'OSPREY PAYMENTS LTD')],
      );
      final from = ledger.entry(ledger.transfers.single.from)! as Transaction;
      expect(from.day.iso, '2030-03-02');
      expect(asked(), isEmpty);
    });

    test('comes back the same from an export', () {
      importAll(
        [payout('2030-03-01', '-100.00')],
        [rate, row('2030-03-04', '132.00', 'OSPREY PAYMENTS LTD')],
      );
      final folder = Directory.systemTemp.createTempSync('payout');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/own.beancount';
      File(path).writeAsStringSync(ledger.exportBeancount());
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importBeancount(path);
      expect(other.book.problems, isEmpty);
      expect(other.book.balances()[inTransit], isNull);
    });
  });

  test('that a person says is at a bank without files is settled until these come', () {
    import('kestrel.csv', statement([row('2030-03-04', '-25.00', 'TRANSFER 881')]));
    final id = ledger.questions.single.about.entry.id!, there = elsewhereAt('Osprey')!;
    expect(there, 'Assets:Elsewhere:Osprey');
    ledger.categorise({id: there});
    expect(ledger.questions, isEmpty);
    expect(ledger.book.problems, isEmpty);
    expect(inside(there), d('25.00'));

    import('osprey.csv', service([row('2030-03-05', '25.00', 'Received')]));
    expect(ledger.transfers.single.reason, MatchReason.written);
    expect(ledger.questions, isEmpty);
    expect((inside(there), inside(inTransit)), (Decimal.zero, Decimal.zero));

    expect(ledger.settle(), isNull);

    ledger.sayNotTheSame(id, [ledger.transfers.single.to]);
    expect(inside(there), d('25.00'), reason: 'what they said stays');
  });

  test('can be given the name of a bank, and is proposed for the next', () {
    import('osprey.csv', service([payout('2030-03-04', '-80.00')]));
    final id = ledger.entries.whereType<Transaction>().single.id!;
    ledger.categorise({id: elsewhereAt('Heron')!});
    expect((inside(elsewhere), inside('Assets:Elsewhere:Heron')), (Decimal.zero, d('80.00')));
    expect(ledger.questions, isEmpty);
  });

  test('comes back the same from an export', () {
    import('osprey.csv', service([payout('2030-03-04', '-80.00')]));
    final other = Ledger.inMemory();
    addTearDown(other.close);
    final folder = Directory.systemTemp.createTempSync('own-money');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/own.beancount';
    File(path).writeAsStringSync(ledger.exportBeancount());
    other
      ..importBeancount(path)
      ..importStatements([
        file('osprey.csv', [
          service([payout('2030-03-04', '-80.00')]),
        ]),
      ]);
    expect(other.questions, isEmpty);
    expect(other.book.problems, isEmpty);
    expect(other.entries.whereType<Transaction>(), hasLength(1));
  });

  test('a name needs a letter or a digit', () {
    expect(elsewhereAt('?'), isNull);
    expect(elsewhereAt('my bank’s 2nd'), 'Assets:Elsewhere:My-Banks-2nd');
  });
}
