/// The money of a trade whose file doesn't say who paid, and the bank's row for it.
library;

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const _bank = 'Assets:Kestrel:1234', _broker = 'Assets:Heron:9999';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  StatementFile broker(List<StatementRow> rows) => file('trades.csv', [
    statement(rows, bank: 'Heron', number: '800009999', ledgerAccount: 'Assets:Heron'),
  ]);
  StatementFile bank(List<StatementRow> rows) => file('bank.csv', [statement(rows)]);
  StatementRow bought(String day, String money, {String units = '10'}) =>
      row(day, money, 'Buy', trade: trade(units, 'KITE', '100.00'));

  Transaction only(bool Function(Transaction) test) =>
      ledger.entries.whereType<Transaction>().singleWhere(test);
  Transaction theTrade() => only((entry) => entry.isTrade);
  List<String> postings(Transaction entry) => [
    for (final Posting(:account, :number, :currency) in entry.postings)
      '$account ${number ?? '?'} ${currency ?? ''}'.trim(),
  ];
  void expectSound() {
    expect(ledger.book.problems.map((problem) => problem.message), isEmpty);
    expect(ledger.fileProblems, isEmpty);
    expect(ledger.settle(), isNull);
  }

  test('is matched if the bank’s text names the broker, and the units and the fee stay', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1005.00')]),
      bank([row('2026-01-06', '-1005.00', 'TRANSFER TO HERON')]),
    ]);
    expect(postings(theTrade()), [
      '$_broker 10 KITE',
      'Assets:In-Transit -1005.00 SGD',
      'Expenses:Fees 5.00 SGD',
    ]);
    expect(theTrade().flag, '*');
    expect(postings(only((entry) => !entry.isTrade)), [
      '$_bank -1005.00 SGD',
      'Assets:In-Transit 1005.00 SGD',
    ]);
    expect(ledger.transfers.single.to, theTrade().id);
    expect(ledger.questions, isEmpty);
    expect(Investments.of(ledger.book).positions.single.dealings.single.kind, DealingKind.bought);
    expectSound();
  });

  test('of a sale arrives at the bank', () {
    ledger.importStatements([
      broker([
        bought('2026-01-05', '-1000.00'),
        row('2026-02-05', '590.00', 'Sell', trade: trade('-5', 'KITE', '120.00')),
      ]),
      bank([row('2026-02-07', '590.00', 'HERON PAYOUT')]),
    ]);
    final sale = ledger.entry(ledger.transfers.single.from)! as Transaction;
    expect(postings(sale), [
      '$_broker -5 KITE',
      'Assets:In-Transit 590.00 SGD',
      'Expenses:Fees 10.00 SGD',
      'Income:Capital-Gains ?',
    ]);
    expectSound();
  });

  test('is asked about if nothing names the broker, and what a person says stays', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1000.00')]),
      bank([row('2026-01-05', '-1000.00', 'FAST PAYMENT')]),
    ]);
    final WhichEntry(:about, :candidates) = ledger.questions.single as WhichEntry;
    final ids = [about.entry.id!, candidates.single.entry.id!];
    expect(ids, contains(theTrade().id));
    ledger.sayTheSame(ids.first, ids.last);
    expect(ledger.transfers, hasLength(1));
    expect(postings(theTrade()).first, '$_broker 10 KITE');
    ledger.sayNotTheSame(ids.first, [ids.last]);
    expect(ledger.transfers, isEmpty);
    expect(postings(theTrade()), ['$_broker 10 KITE', 'Income:To-Review -1000.00 SGD']);
    expect(ledger.questions.single, isA<WhatFor>());
    expectSound();
  });

  test('isn’t a question of its own while no bank shows it', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1000.00')]),
    ]);
    expect(ledger.questions, isEmpty);
  });

  test('can be said to come from an account, and then its row fits when it comes', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1000.00')]),
      bank([row('2026-01-20', '-3.00', 'COFFEE')]),
    ]);
    expect(() => ledger.categorise({theTrade().id!: _broker}), throwsA(isA<ArgumentError>()));
    ledger.categorise({theTrade().id!: _bank});
    expect(postings(theTrade()), ['$_broker 10 KITE', '$_bank -1000.00 SGD']);
    ledger.importStatements([
      file('more.csv', [
        statement([row('2026-01-05', '-1000.00', 'FAST PAYMENT')]),
      ]),
    ]);
    expect(ledger.transfers.single.reason, MatchReason.written);
    expect(ledger.book.balances()[_bank], {'SGD': d('-1003.00')});
    expectSound();
  });

  test('is matched if a person says that the bank’s row went to the broker', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1000.00')]),
      bank([row('2026-01-05', '-1000.00', 'FAST PAYMENT'), row('2026-01-06', '-1000.00', 'RENT')]),
    ]);
    final paid = only((entry) => entry.narration == 'FAST PAYMENT');
    ledger
      ..categorise({paid.id!: _broker})
      ..settle();
    expect(ledger.transfers.single.from, paid.id);
    expect(postings(theTrade()).first, '$_broker 10 KITE');
    expectSound();
  });

  test('never gives way to something that a person entered', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1000.00')]),
      bank([row('2026-01-20', '-3.00', 'COFFEE')]),
    ]);
    ledger.enter(
      'Added',
      Transaction(
        Head(Day.parse('2026-01-05')),
        narration: 'To the broker',
        postings: [
          Posting(_bank, number: d('-1000.00'), currency: 'SGD'),
          Posting(_broker, number: d('1000.00'), currency: 'SGD'),
        ],
      ),
    );
    expect(postings(theTrade()).first, '$_broker 10 KITE');
    expect(ledger.typedMatches, isEmpty);
  });

  test('of two trades isn’t one transfer', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1000.00')]),
      file('other.csv', [
        statement(
          [
            bought('2026-01-02', '-900.00'),
            row('2026-01-05', '1000.00', 'Sell', trade: trade('-10', 'KITE', '100.00')),
          ],
          bank: 'Osprey',
          number: '900001111',
          ledgerAccount: 'Assets:Osprey',
        ),
      ]),
    ]);
    expect(ledger.transfers, isEmpty);
    expect(ledger.questions, isEmpty);
  });

  test('is still matched after an export and an import into another ledger', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1005.00')]),
      bank([row('2026-01-06', '-1005.00', 'TRANSFER TO HERON')]),
    ]);
    final book = Book.of(
      parseBeancount(ledger.exportBeancount()).entries.map((entry) => entry.value),
      settings: ledger.settings,
    );
    expect(book.problems, isEmpty);
    expect(book.balances()['Assets:In-Transit'], isNull);
  });
}
