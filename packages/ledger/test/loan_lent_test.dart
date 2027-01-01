/// What a bank lent in addition on a loan of which it only says what is still owed.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const loan = 'Liabilities:Wren:Loan:0000', home = 'Assets:Property:Kite-Lodge';
const later = 'Liabilities:Property:Kite-Lodge';

/// A home for 800,000 that is being built. The stages that aren't due yet are owed in an account of
/// their own.
const bought =
    '''
2029-12-01 open $home
2029-12-01 open $later SGD
  pays-for: $home
  not-due: TRUE
2029-12-01 commodity KITE-LODGE
  type: "property"

2029-12-01 * "Bought from the plan"
  $home  1 KITE-LODGE {800000.00 SGD}
  $later  -800000.00 SGD
''';

/// The bank's statement of what was owed at the start of [day].
StatementFile month(String day, String amount) => file('$day.pdf', [
  statement(
    const [],
    bank: 'Wren',
    number: '580011110000',
    ledgerAccount: 'Liabilities:Wren:Loan',
    stated: [held(day, '-$amount')],
    isLoan: true,
  ),
]);

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  void importText(String text) {
    final folder = Directory.systemTemp.createTempSync('lent');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/typed.beancount';
    File(path).writeAsStringSync(text);
    ledger.importBeancount(path);
  }

  /// Says what the loan pays for, as the app does.
  void paysForHome() {
    final open = ledger.entries.whereType<Open>().singleWhere((open) => open.account == loan);
    ledger.save('Said', [
      Open(Head(open.day, id: open.id, meta: {paysForKey: const AccountValue(home)}), loan),
    ]);
  }

  void lend(String day, String amount, {String to = later}) => ledger.enter(
    'Lent',
    Transaction(
      Head(Day.parse(day)),
      narration: 'Lent',
      postings: [
        Posting(to, number: d(amount), currency: 'SGD'),
        Posting(loan, number: -d(amount), currency: 'SGD'),
      ],
    ),
  );

  List<String> interest() => [
    for (final entry in ledger.entries.whereType<Transaction>())
      if (ledger.isLoanInterest(entry.id!)) '${entry.day.iso} ${entry.postings.first.number}',
  ];

  /// For each gap, how much is missing and how much of that was most likely lent.
  List<String> gaps() => [
    for (final gap in ledger.book.gaps)
      '${gap.to.iso} ${gap.missing} ${ledger.likelyLentIn(gap)?.amount ?? '-'}',
  ];

  test('is a whole percentage of what the thing cost that the loan pays for', () {
    importText(bought);
    // A rate of 2% a year. The tenth of January's stage is 40,000 and 47.12 of interest.
    ledger.importStatements([month('2030-01-01', '10000.00'), month('2030-02-01', '10016.99')]);
    paysForHome();
    expect(interest(), ['2030-01-31 16.99']);
    ledger.importStatements([month('2030-03-01', '50064.11')]);
    expect(gaps(), ['2030-03-01 -40047.12 40000']);
    lend('2030-02-10', '40000');
    expect(gaps(), isEmpty);
    expect(interest(), ['2030-01-31 16.99', '2030-02-28 47.12']);
    expect(ledger.book.balances()[later], {'SGD': d('-760000.00')});
    expect(ledger.book.balances()[loan], {'SGD': d('-50064.11')});
    expect(ledger.settle(), isNull);
  });

  test('is a round amount if only one is near, or else all but the usual interest', () {
    for (final (then, likely) in [
      // 5,000 and 16.99 of interest. Nobody has said what it cost.
      ('15033.98', '5000'),
      // No round one is near. At 2% a year, February cost 15.37.
      ('15003.98', '4971'),
      // Several hundreds are near, but only one thousand.
      ('190200.00', '180000'),
    ]) {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importStatements([
        month('2030-01-01', '10000.00'),
        month('2030-02-01', '10016.99'),
        month('2030-03-01', then),
      ]);
      expect('${other.likelyLentIn(other.book.gaps.single)!.amount}', likely, reason: then);
    }
  });

  test('is all of it if nothing says what the loan costs, unless a round amount is near', () {
    for (final (then, likely) in [
      ('5004.05', '5000'),
      ('5040.00', '5000'),
      ('5077.00', '5077.00'),
    ]) {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importStatements([month('2030-01-01', '0.00'), month('2030-02-01', then)]);
      expect('${other.likelyLentIn(other.book.gaps.single)!.amount}', likely, reason: then);
    }
  });

  test('is nothing if less is owed, if it can be interest, or if there are rows', () {
    ledger.importStatements([month('2030-01-01', '10000.00'), month('2030-02-01', '9000.00')]);
    expect(gaps(), ['2030-02-01 1000.00 -']);

    final deleted = Ledger.inMemory();
    addTearDown(deleted.close);
    deleted.importStatements([month('2030-01-01', '10000.00'), month('2030-02-01', '10016.99')]);
    final made = deleted.entries.whereType<Transaction>().singleWhere(
      (entry) => deleted.isLoanInterest(entry.id!),
    );
    // They don't want it, but it still is no more than interest.
    deleted.delete('Delete', [made.id!]);
    deleted.settle();
    expect(deleted.likelyLentIn(deleted.book.gaps.single), isNull);

    final rows = Ledger.inMemory();
    addTearDown(rows.close);
    rows.importStatements([
      file('rows.pdf', [
        statement(
          [row('2030-01-05', '-1.00', 'FEE')],
          ledgerAccount: 'Liabilities:Kestrel',
          stated: [held('2030-01-01', '-1000.00'), held('2030-02-01', '-9000.00')],
          isLoan: true,
        ),
      ]),
    ]);
    expect(rows.likelyLentIn(rows.book.gaps.single), isNull);
  });

  test('and what was lent since counts for how much interest there can be', () {
    // On 100 alone, 12% a year are 1.02 in January.
    ledger.importStatements([month('2030-01-01', '100.00'), month('2030-02-01', '50300.00')]);
    expect(interest(), isEmpty);
    lend('2030-01-02', '50000', to: 'Assets:Cash');
    expect(interest(), ['2030-01-31 200.00']);
    expect(ledger.book.gaps, isEmpty);
  });

  test('from the day on which it was lent, so that nothing else hides in it', () {
    ledger.importStatements([month('2030-01-01', '10000.00'), month('2030-02-01', '60550.00')]);
    lend('2030-01-31', '50000', to: 'Assets:Cash');
    // On 10,000 for a month and 50,000 for a day, 12% a year are 118.
    expect(interest(), isEmpty);
    expect(gaps(), ['2030-02-01 -550.00 500']);
  });

  test('is on the day since which the rest is the usual interest', () {
    importText(bought);
    ledger.importStatements([month('2030-01-01', '10000.00'), month('2030-02-01', '10016.99')]);
    for (final (then, day) in [
      ('50064.11', '2030-02-14'),
      // No more than what the old loan costs, and as much as all of it does in the whole month.
      ('50030.00', '2030-02-28'),
      ('50100.00', '2030-02-01'),
    ]) {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importStatements([
        month('2030-01-01', '10000.00'),
        month('2030-02-01', '10016.99'),
        month('2030-03-01', then),
      ]);
      expect(other.likelyLentIn(other.book.gaps.single)?.day.iso, day, reason: then);
    }
  });

  test('is in whole cents', () {
    importText(bought.replaceAll('800000.00', '812345.67'));
    ledger.importStatements([month('2030-01-01', '0.00'), month('2030-02-01', '40651.25')]);
    paysForHome();
    expect(gaps(), ['2030-02-01 -40651.25 40617.28']);
  });

  test('isn’t asked while a payment may be there twice', () {
    ledger.importStatements([
      month('2030-01-01', '10000.00'),
      month('2030-02-01', '8016.00'),
      file('bank.csv', [
        statement([
          row('2030-01-20', '-2000.00', 'LOAN 580011110000'),
          row('2030-01-21', '-2000.00', 'KITE TRAVEL'),
        ]),
      ]),
    ]);
    final paid = ledger.entries.whereType<Transaction>().singleWhere(
      (entry) => entry.narration == 'LOAN 580011110000',
    );
    ledger.categorise({paid.id!: loan});
    expect(interest(), ['2030-01-31 16.00']);
    ledger.enter(
      'Enter',
      Transaction(
        Head(Day(2030, 1, 20)),
        narration: 'Instalment',
        postings: [
          Posting('Assets:Kestrel:1234', number: d('-2000.00'), currency: 'SGD'),
          Posting(loan, number: d('2000.00'), currency: 'SGD'),
        ],
      ),
    );
    final WhichEntry(:about, :candidates) = ledger.questions.whereType<WhichEntry>().single;
    expect(gaps(), ['2030-02-01 -2016.00 -']);
    final all = [about, ...candidates], typed = all.singleWhere((match) => !match.isAtBank);
    final others = [
      for (final match in all)
        if (match.isAtBank) match.entry.id!,
    ];
    ledger.sayTheSame(typed.entry.id!, others.singleWhere((id) => id == paid.id));
    expect(interest(), ['2030-01-31 16.00']);
    expect(gaps(), isEmpty);
  });

  test('several stages between two balances are asked for one after the other', () {
    importText(bought);
    ledger.importStatements([month('2030-01-01', '0.00'), month('2030-02-01', '120060.00')]);
    paysForHome();
    expect(gaps(), ['2030-02-01 -120060.00 120000']);
    lend('2030-01-10', '80000');
    expect(gaps(), ['2030-02-01 -40060.00 40000']);
    lend('2030-01-20', '40000');
    expect(gaps(), isEmpty);
    expect(interest(), ['2030-01-31 60.00']);
  });

  test('what a debt pays for follows its account to a new name, and comes back from Beancount', () {
    importText(bought);
    final text = ledger.exportBeancount();
    expect(text, contains('  pays-for: $home\n  not-due: TRUE\n'));
    final copy = Ledger.inMemory();
    addTearDown(copy.close);
    final folder = Directory.systemTemp.createTempSync('lent');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/a.beancount';
    File(path).writeAsStringSync(text);
    copy.importBeancount(path);
    expect(copy.exportBeancount(), text);
    final open = copy.entries.whereType<Open>().singleWhere((open) => open.account == later);
    expect((paysForIn(open), isNotDueIn(open)), (home, true));
    final other = copy.entries.whereType<Open>().singleWhere((open) => open.account == home);
    expect((paysForIn(other), isNotDueIn(other)), (null, false));

    const renamed = 'Assets:Property:Kite-House';
    copy.renameAccount(home, renamed);
    final after = copy.entries.whereType<Open>().singleWhere((open) => open.account == later);
    expect(paysForIn(after), renamed);
  });
}
