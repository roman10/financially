/// The interest on a loan of which the bank only says what is still owed.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';
import 'oracle.dart' as beancount;

const loan = 'Liabilities:Wren:Loan:0000', bank = 'Assets:Wren:4321', number = '580011110000';

/// What was owed at the start of some days, from a statement of the loan on the day before.
Statement owed(Map<String, String> byDay) => statement(
  const [],
  bank: 'Wren',
  number: number,
  ledgerAccount: 'Liabilities:Wren:Loan',
  stated: [for (final MapEntry(key: day, value: amount) in byDay.entries) held(day, '-$amount')],
  isLoan: true,
);

StatementFile month(String day, String amount) => file('$day.pdf', [
  owed({day: amount}),
]);

final payments = file('bank.csv', [
  statement(
    [
      row('2030-02-01', '-3000.00', 'LOAN PAYMENT $number'),
      row('2030-03-01', '-3000.00', 'LOAN PAYMENT $number'),
      row('2030-03-04', '-12.00', 'KITE TRAVEL'),
    ],
    bank: 'Wren',
    number: '700004321',
    ledgerAccount: 'Assets:Wren',
  ),
]);

/// 3,000 was paid in each month. Of that 1,000.10 and then 990.20 was interest.
final january = month('2030-02-01', '400000.00');
final february = month('2030-03-01', '398000.10');
final march = month('2030-04-01', '395990.30');
final statements = [january, february, march];

/// All of it as a person would write it without the app.
const typed = '''
2030-01-31 open Liabilities:Wren:Loan:0000 SGD
2030-01-31 open Assets:Wren:4321 SGD
2030-01-31 open Expenses:Loan-Interest
2030-01-31 open Equity:Opening-Balances

2030-01-31 * "What was owed"
  Liabilities:Wren:Loan:0000  -400000.00 SGD
  Equity:Opening-Balances

2030-02-01 * "Loan payment"
  Liabilities:Wren:Loan:0000  3000.00 SGD
  Assets:Wren:4321

2030-02-28 * "Interest"
  Expenses:Loan-Interest  1000.10 SGD
  Liabilities:Wren:Loan:0000

2030-03-01 * "Loan payment"
  Liabilities:Wren:Loan:0000  3000.00 SGD
  Assets:Wren:4321

2030-03-31 * "Interest"
  Expenses:Loan-Interest  990.20 SGD
  Liabilities:Wren:Loan:0000
''';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Batch importText(Ledger into, String text) {
    final folder = Directory.systemTemp.createTempSync('loan');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/typed.beancount';
    File(path).writeAsStringSync(text);
    return into.importBeancount(path).batch!;
  }

  Iterable<Transaction> interestIn(Ledger ledger) =>
      ledger.entries.whereType<Transaction>().where((t) => ledger.isLoanInterest(t.id!));

  /// The interest that the app worked out, with what it is filed under if that isn't the usual.
  List<String> interest([Ledger? from]) => [
    for (final Transaction(:day, :postings) in interestIn(from ?? ledger))
      [
        '${day.iso} ${postings.first.number}',
        if (postings.first.account != loanInterest) postings.first.account,
      ].join(' '),
  ];

  /// Takes back a batch, and works out what follows from that. A payment that was filed stays, and
  /// that is said. Interest goes, so nothing is said of it.
  Batch undo(Batch batch) {
    final undone = ledger.undo(batch.id);
    expect(undone.skipped.where((skipped) => ledger.isLoanInterest(skipped.$2)), isEmpty);
    ledger.settle();
    return undone.batch!;
  }

  /// What is still missing in the loan.
  List<String> gaps([Ledger? from]) => [
    for (final gap in (from ?? ledger).book.gaps)
      if (gap.account == loan) '${gap.to.iso} ${gap.missing}',
  ];

  /// Accepts what is sure.
  void pay([Ledger? into]) => (into ?? ledger).categorise({
    for (final question in (into ?? ledger).questions)
      if (question case WhatFor(:final about, suggestion: Suggestion(:final account, isSure: true)))
        about.entry.id!: account,
  });

  void isInOrder([Ledger? of]) {
    expect((of ?? ledger).settle(), isNull);
    expect((of ?? ledger).book.problems.map((p) => '$p'), isEmpty);
    expect((of ?? ledger).fileProblems.map((p) => '$p'), isEmpty);
  }

  const both = ['2030-02-28 1000.10', '2030-03-31 990.20'];

  test('is what is owed in addition to the last balance and the payments', () {
    ledger.importStatements([...statements, payments]);
    expect(ledger.bankAccounts.where((a) => a.isLoan).map((a) => a.name), [loan]);
    // Until the payments are filed, less is owed than expected. That isn't interest.
    expect(interest(), isEmpty);
    expect(gaps(), ['2030-03-01 1999.90', '2030-04-01 2009.80']);
    pay();
    expect(interest(), both);
    expect(ledger.book.balances()[loan], {'SGD': d('-395990.30')});
    expect(ledger.questions.map((q) => q.about.entry.narration), ['KITE TRAVEL']);
    isInOrder();
  });

  test('follows the payments and statements that come later, in any order', () {
    ledger.importStatements([january, march, payments]);
    pay();
    expect(interest(), ['2030-03-31 1990.30']);
    final middle = ledger.importStatements([february]);
    expect(interest(), both);
    isInOrder();
    undo(middle.batch!);
    expect(interest(), ['2030-03-31 1990.30']);
    isInOrder();

    final other = Ledger.inMemory();
    addTearDown(other.close);
    other.importStatements([payments]);
    for (final statement in statements.reversed) {
      other.importStatements([statement]);
    }
    pay(other);
    exchange(ledger, other);
    ledger.settle();
    other.settle();
    exchange(ledger, other);
    expect(interest(), both);
    expect(other.exportBeancount(), ledger.exportBeancount());
    isInOrder(other);
  });

  test('is there once a file is read again that was first read without the loan', () {
    ledger.importStatements([payments]);
    pay();
    expect(ledger.questions, hasLength(3));
    // The same bytes, from which a newer version of the format takes more.
    final again = file('bank.csv', [
      ...payments.statements,
      owed({'2030-02-01': '400000.00', '2030-04-01': '395990.30'}),
    ]);
    final read = ledger.importStatements([again]).files.single;
    expect((read.added, read.alreadyThere), (0, 3));
    pay();
    expect(interest(), ['2030-03-31 1990.30']);
    expect(ledger.importStatements([again]).batch, isNull);
    isInOrder();
  });

  test('is worked out up to a balance that a person gave, too', () {
    ledger.importStatements([january, march]);
    importText(ledger, '2030-03-01 balance $loan  -401000.10 SGD');
    // What was owed on that day by them, and then less than that. So a payment is missing.
    expect(interest(), ['2030-02-28 1000.10']);
    expect(gaps(), ['2030-04-01 5009.80']);
    ledger.setBalance(loan, held('2030-04-01', '-401990.30'), 'SGD');
    expect(interest(), both);
    isInOrder();
  });

  test('is only what a loan can cost in a year', () {
    // 31 days at 12% of 100,000 are 1,019.17.
    for (final (then, expected) in [
      ('101019.17', ['2030-01-31 1019.17']),
      ('101019.18', <String>[]),
      // Money that was borrowed in addition, and nothing new.
      ('180000.00', <String>[]),
      ('100000.00', <String>[]),
    ]) {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([month('2030-01-01', '100000.00'), month('2030-02-01', then)]);
      expect(interest(ledger), expected, reason: then);
      expect(gaps(ledger), hasLength(expected.isEmpty && then != '100000.00' ? 1 : 0));
      // The next month doesn't suffer from it.
      final later = d(then) + d('100.00');
      ledger.importStatements([month('2030-03-01', '$later')]);
      expect(interest(ledger), [...expected, '2030-02-28 100.00']);
    }
  });

  test('isn’t made for accounts with rows, or that nothing calls a loan', () {
    Statement of(List<StatementRow> rows, {required bool isLoan}) => statement(
      rows,
      ledgerAccount: 'Liabilities:Kestrel',
      stated: [held('2030-01-01', '-1000.00'), held('2030-02-01', '-1005.00')],
      isLoan: isLoan,
    );
    for (final statement in [
      of([row('2030-01-05', '-1.00', 'FEE')], isLoan: true),
      of(const [], isLoan: false),
    ]) {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        file('kestrel.pdf', [statement]),
      ]);
      expect(interest(ledger), isEmpty);
      expect(ledger.book.gaps, hasLength(1));
      expect(ledger.bankAccounts.single.isLoan, isFalse);
    }
  });

  group('A person', () {
    String idOn(String day) => interestIn(ledger).singleWhere((t) => t.day.iso == day).id!;

    test('can file it under something else, and the amount still follows', () {
      ledger.importStatements([january, march, payments]);
      pay();
      final filed = ledger.categorise({idOn('2030-03-31'): 'Expenses:Home'})!;
      expect(interest(), ['2030-03-31 1990.30 Expenses:Home']);
      isInOrder();
      ledger.importStatements([february]);
      expect(interest(), ['2030-02-28 1000.10', '2030-03-31 990.20 Expenses:Home']);
      isInOrder();
      // Taking that back works, although the amount has changed since.
      final undone = undo(filed);
      expect(interest(), both);
      isInOrder();
      undo(undone);
      expect(interest(), ['2030-02-28 1000.10', '2030-03-31 990.20 Expenses:Home']);
    });

    test('finds their choice again if the statement goes and comes back', () {
      ledger.importStatements([january, payments]);
      pay();
      final second = ledger.importStatements([february]);
      ledger.categorise({idOn('2030-02-28'): 'Expenses:Home'});
      final undone = undo(second.batch!);
      expect(interest(), isEmpty);
      expect(ledger.fileProblems, isEmpty);
      undo(undone);
      expect(interest(), ['2030-02-28 1000.10 Expenses:Home']);
      isInOrder();
    });

    test('can delete it, and split it', () {
      ledger.importStatements([...statements, payments]);
      pay();
      final deleted = ledger.delete('Delete', [idOn('2030-02-28')])!;
      expect(interest(), ['2030-03-31 990.20']);
      expect(gaps(), ['2030-03-01 -1000.10']);
      expect(ledger.settle(), isNull);
      undo(deleted);
      expect(interest(), both);

      final t = ledger.entry(idOn('2030-03-31'))! as Transaction;
      ledger.save('Split', [
        Open(Head(Day(2030, 1, 1)), 'Expenses:Fees'),
        edited(
          t,
          postings: [
            Posting(loanInterest, number: d('980.20'), currency: 'SGD'),
            Posting('Expenses:Fees', number: d('10.00'), currency: 'SGD'),
            t.postings.last,
          ],
        ),
      ]);
      expect((ledger.entry(t.id!)! as Transaction).postings, hasLength(3));
      isInOrder();
    });
  });

  group('With what a person typed before', () {
    void holds() {
      expect(interest(), isEmpty);
      expect(gaps(), isEmpty);
      expect(ledger.entries.whereType<Pad>().where((pad) => pad.account == loan), isEmpty);
      expect(ledger.entries.whereType<Open>().where((open) => open.account == loan), hasLength(1));
      expect(ledger.book.balances()[loan], {'SGD': d('-395990.30')});
      expect(ledger.settle(), isNull);
    }

    test('there is no second interest or opening, whichever came first', () {
      for (final isTypedFirst in [true, false]) {
        ledger = Ledger.inMemory();
        addTearDown(ledger.close);
        final Batch text, files;
        if (isTypedFirst) {
          text = importText(ledger, typed);
          files = ledger.importStatements([...statements, payments]).batch!;
        } else {
          files = ledger.importStatements([...statements, payments]).batch!;
          pay();
          expect(interest(), both);
          text = importText(ledger, typed);
        }
        holds();
        isInOrder();

        // Without the statements, what they typed is as it was.
        final undone = undo(files);
        expect(ledger.book.balances()[loan], {'SGD': d('-395990.30')});
        expect(ledger.entries.whereType<Balance>().where((b) => b.account == loan), isEmpty);
        undo(undone);
        holds();
        // Without that, the app works it out again.
        undo(text);
        pay();
        expect(interest(), both);
        expect(ledger.book.balances()[loan], {'SGD': d('-395990.30')});
        isInOrder();
      }
    });

    test('a payment from before they opened the loan opens it earlier', () {
      importText(ledger, typed.replaceFirst('2030-01-31 open Equity', '2030-01-01 open Equity'));
      ledger.importStatements([
        ...statements,
        payments,
        file('earlier.csv', [
          statement(
            [row('2030-01-02', '-3000.00', 'LOAN PAYMENT $number')],
            bank: 'Wren',
            number: '700004321',
            ledgerAccount: 'Assets:Wren',
          ),
        ]),
      ]);
      pay();
      expect(
        ledger.entries.whereType<Open>().singleWhere((o) => o.account == loan).day.iso,
        '2030-01-02',
      );
      // More was owed before it.
      final pad = ledger.entries.whereType<Pad>().singleWhere((pad) => pad.account == loan);
      expect(pad.day.iso, '2030-01-02');
      expect(ledger.book.balances()[loan], {'SGD': d('-395990.30')});
      expect(gaps(), isEmpty);
      isInOrder();
    });

    test('a month that they left out is still worked out', () {
      ledger.importStatements(statements);
      importText(ledger, typed.replaceFirst(RegExp(r'2030-02-28(.*\n){4}'), ''));
      expect(interest(), ['2030-02-28 1000.10']);
      expect(gaps(), isEmpty);
    });
  });

  test('waits until it is clear that a payment is there only once', () {
    ledger.importStatements([
      ...statements,
      payments,
      file('more.csv', [
        statement(
          [row('2030-03-03', '-3000.00', 'KITE TRAVEL')],
          bank: 'Wren',
          number: '700004321',
          ledgerAccount: 'Assets:Wren',
        ),
      ]),
    ]);
    pay();
    ledger.enter(
      'Enter',
      Transaction(
        Head(Day(2030, 3, 2)),
        narration: 'Loan',
        postings: [
          Posting(bank, number: d('-3000.00'), currency: 'SGD'),
          Posting(loan, number: d('3000.00'), currency: 'SGD'),
        ],
      ),
    );
    // Together with that, 3,990.20 would be missing, and that isn't too much for a month.
    final WhichEntry(:about, :candidates) = ledger.questions.whereType<WhichEntry>().single;
    expect(interest(), ['2030-02-28 1000.10']);
    expect(gaps(), ['2030-04-01 -3990.20']);
    final paid = [about, ...candidates].singleWhere((m) => m.bankText?.contains(number) ?? false);
    final entered = [about, ...candidates].singleWhere((m) => !m.isAtBank);
    ledger.sayTheSame(entered.entry.id!, paid.entry.id!);
    expect(interest(), both);
    isInOrder();
  });

  test('comes back from a Beancount file as the same entries', () {
    ledger.importStatements([...statements, payments]);
    pay();
    ledger.categorise({interestIn(ledger).first.id!: 'Expenses:Home'});
    final text = ledger.exportBeancount(), copy = Ledger.inMemory();
    addTearDown(copy.close);
    importText(copy, text);
    expect(copy.exportBeancount(), text);
    copy.importStatements([...statements, payments]);
    expect(copy.exportBeancount(), text);
    expect(interest(copy), ['2030-02-28 1000.10 Expenses:Home', '2030-03-31 990.20']);
    isInOrder(copy);
  });

  test('is right for Beancount too', () {
    ledger.importStatements([...statements, payments]);
    pay();
    final folder = Directory.systemTemp.createTempSync('loan');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/export.beancount';
    File(path).writeAsStringSync(ledger.exportBeancount());
    final run = Process.runSync(beancount.python, [beancount.oracle, 'state', path]);
    expect(run.stdout, contains('"errors": []'));
    expect(run.stdout, contains('-395990.30'));
  }, skip: beancount.without([beancount.python]));

  group('A payment', () {
    List<String> suggested(List<StatementRow> rows, {String currency = 'SGD'}) {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        january,
        file('bank.csv', [
          statement(
            rows,
            bank: 'Wren',
            number: '700004321',
            ledgerAccount: 'Assets:Wren',
            currency: currency,
          ),
        ]),
      ]);
      return [
        for (final WhatFor(:suggestion) in ledger.questions.whereType<WhatFor>())
          suggestion == null ? '?' : '${suggestion.account}${suggestion.isSure ? '' : '?'}',
      ];
    }

    test('is suggested if the bank’s text has the whole number of the loan', () {
      expect(suggested([row('2030-02-01', '-3000.00', 'LOAN PAYMENT $number')]), [loan]);
      expect(suggested([row('2030-02-01', '-3000.00', 'LOAN 580-011110-000')]), [loan]);
      for (final text in ['LOAN PAYMENT', 'LOAN 0000', 'LOAN 9$number', 'LOAN 580011110001']) {
        expect(suggested([row('2030-02-01', '-3000.00', text)]), ['?'], reason: text);
      }
      // Money that comes from there is something else, such as what was borrowed.
      expect(suggested([row('2030-02-01', '3000.00', 'LOAN $number')]), ['?']);
      expect(suggested([row('2030-02-01', '-3000.00', 'LOAN $number')], currency: 'USD'), ['?']);
    });

    test('isn’t confused with the interest, which nobody chose', () {
      ledger.importStatements([
        january,
        february,
        file('bank.csv', [
          statement(
            [
              row('2030-02-01', '-3000.00', 'LOAN $number'),
              row('2030-02-28', '-7.00', 'INTEREST ON THE LOAN'),
            ],
            bank: 'Wren',
            number: '700004321',
            ledgerAccount: 'Assets:Wren',
          ),
        ]),
      ]);
      pay();
      expect(interest(), ['2030-02-28 1000.10']);
      final WhatFor(:suggestion) = ledger.questions.whereType<WhatFor>().single;
      expect(suggestion, isNull);
    });

    test('is suggested whatever a person chose for the same text before', () {
      ledger.importStatements([payments]);
      final [first, ...] = ledger.questions;
      ledger.categorise({first.about.entry.id!: 'Expenses:Home'});
      ledger.importStatements(statements);
      final WhatFor(:suggestion, :about) = ledger.questions.whereType<WhatFor>().firstWhere(
        (question) => question.about.bankText!.contains(number),
      );
      expect(about.entry.id, isNot(first.about.entry.id));
      expect((suggestion?.account, suggestion?.isSure, suggestion?.basedOn), (loan, true, null));
    });
  });
}
