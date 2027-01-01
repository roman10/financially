/// Units that another account has than the broker's that bought them.
library;

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const _broker = 'Assets:Heron:9999', _pension = 'Assets:Kestrel:Pension';
const _mine = '$_pension:1234';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Trade tradeIn(String? place, String units, String commodity, String price) =>
      Trade(commodity: commodity, quantity: d(units), price: d(price), heldIn: place);
  StatementRow bought(
    String day,
    String money, {
    String? place = _pension,
    String units = '10',
    String commodity = 'KITE',
  }) => row(day, money, 'Buy', trade: tradeIn(place, units, commodity, '100.00'));
  StatementFile broker(List<StatementRow> rows, {String name = 'trades.csv'}) => file(name, [
    statement(rows, bank: 'Heron', number: '800009999', ledgerAccount: 'Assets:Heron'),
  ]);
  StatementFile pension(
    String name,
    String number,
    List<StatementRow> rows, {
    List<StatedBalance> stated = const [],
  }) => file(name, [statement(rows, number: number, ledgerAccount: _pension, stated: stated)]);

  Map<String, String> units([String commodity = 'KITE']) {
    final all = <String, Decimal>{};
    for (final Holding(:account, :number, :currency) in ledger.book.holdings()) {
      if (currency == commodity) all[account] = (all[account] ?? Decimal.zero) + number;
    }
    return {for (final MapEntry(:key, :value) in all.entries) key: '$value'};
  }

  void expectSound() {
    expect(ledger.book.problems.map((problem) => problem.message), isEmpty);
    expect(ledger.fileProblems, isEmpty);
    expect(ledger.settle(), isNull);
  }

  /// Opens an account that no file is about.
  void open(String account, {String day = '2020-01-01', String? owners}) => ledger
    ..save('Opened', [
      Open(
        Head(Day.parse(day), meta: {if (owners != null) ownersKey: TextValue(owners)}),
        account,
        booking: 'FIFO',
      ),
    ])
    ..settle();

  /// Says whose an account is that is open already.
  void give(String account, String owners) {
    final Open(:head, :booking) = ledger.entries.whereType<Open>().singleWhere(
      (open) => open.account == account,
    );
    ledger
      ..save('Changed the owners', [
        Open(
          Head(head.day, id: head.id, meta: {...head.meta, ownersKey: TextValue(owners)}),
          account,
          booking: booking,
        ),
      ])
      ..settle();
  }

  group('the units are in the account that paid', () {
    test('and the trade still matches its row there', () {
      ledger.importStatements([
        broker([bought('2026-01-05', '-1005.00')]),
        pension('mine.csv', '700001234', [row('2026-01-06', '-1005.00', 'TRANSFER TO HERON')]),
      ]);
      expect(units(), {_mine: '10'});
      final Transfer(:from, :to) = ledger.transfers.single;
      expect((ledger.entry(from)! as Transaction).postings.map((p) => p.account), [
        _mine,
        inTransit,
      ]);
      expect((ledger.entry(to)! as Transaction).postings.map((p) => p.account), [
        _mine,
        inTransit,
        tradeFees,
      ]);
      expect(ledger.book.balances()[inTransit]?['SGD'] ?? Decimal.zero, d('0'));
      expect(ledger.questions, isEmpty);
      expectSound();
    });

    test('for the most of them, if two did', () {
      ledger.importStatements([
        broker([
          bought('2026-01-05', '-1005.00'),
          bought('2026-02-05', '-1010.00', commodity: 'LARK'),
        ]),
        pension('mine.csv', '700001234', [
          row('2026-01-06', '-1005.00', 'HERON'),
          row('2026-02-06', '-1010.00', 'HERON'),
        ]),
        pension('theirs.csv', '700005678', [row('2026-01-06', '-1005.00', 'HERON')]),
      ]);
      expect(units(), {_mine: '10'});
      expect(units('LARK'), {_mine: '10'});
      expectSound();
    });

    test('and wait at the broker for as long as two are as likely, or none paid', () {
      ledger.importStatements([
        broker([bought('2026-01-05', '-1005.00')]),
        pension('mine.csv', '700001234', [row('2026-01-20', '-1005.00', 'HERON')]),
        pension('theirs.csv', '700005678', [row('2026-01-20', '-3.00', 'FEE')]),
      ]);
      expect(units(), {_broker: '10'});
      ledger.importStatements([
        pension('mine-2.csv', '700001234', [row('2026-01-06', '-1005.00', 'HERON')]),
        pension('theirs-2.csv', '700005678', [row('2026-01-07', '-1005.00', 'HERON')]),
      ]);
      expect(units(), {_broker: '10'});
      final more = ledger.importStatements([
        broker([bought('2026-02-05', '-1010.00')], name: 'more.csv'),
        pension('mine-3.csv', '700001234', [row('2026-02-05', '-1010.00', 'HERON')]),
      ]);
      expect(units(), {_mine: '20'}, reason: 'also those from before');
      ledger
        ..undo(more.batch!.id)
        ..settle();
      expect(units(), {_broker: '10'});
      expectSound();
    });

    test('and are sold from there', () {
      ledger.importStatements([
        broker([
          bought('2026-01-05', '-1005.00'),
          row('2026-03-05', '590.00', 'Sell', trade: tradeIn(_pension, '-5', 'KITE', '120.00')),
        ]),
        pension('mine.csv', '700001234', [
          row('2026-01-06', '-1005.00', 'HERON'),
          row('2026-03-06', '590.00', 'HERON'),
        ]),
      ]);
      expect(units(), {_mine: '5'});
      expect(ledger.transfers, hasLength(2));
      expectSound();
    });

    test('whichever file or device comes first', () {
      final trades = broker([bought('2026-01-05', '-1005.00')]);
      final money = pension('mine.csv', '700001234', [row('2026-01-06', '-1005.00', 'HERON')]);
      final other = Ledger.inMemory();
      addTearDown(other.close);
      ledger.importStatements([trades]);
      other.importStatements([money]);
      exchange(ledger, other);
      ledger.settle();
      exchange(ledger, other);
      other.settle();
      expect(units(), {_mine: '10'});
      expect(saved(other), saved(ledger));
      expectSound();
    });
  });

  test('money from before the first row isn’t there on the day of older units', () {
    ledger.importStatements([
      broker([bought('2020-01-05', '-1005.00'), bought('2026-01-05', '-1005.00')]),
      pension(
        'mine.csv',
        '700001234',
        [row('2026-01-06', '-1005.00', 'HERON')],
        stated: [held('2026-01-07', '2000.00')],
      ),
    ]);
    expect(units(), {_mine: '20'});
    final pad = ledger.entries.whereType<Pad>().single;
    expect((pad.account, pad.day.iso), (_mine, '2026-01-05'));
    final opened = ledger.entries.whereType<Open>().singleWhere((open) => open.account == _mine);
    expect(opened.day.iso, '2020-01-04');
    expect(ledger.book.balances()[_mine]!['SGD'], d('2000.00'));
    expectSound();
  });

  group('without rows that paid', () {
    const depository = 'Assets:Depository', mei = '$depository:1111', ravi = '$depository:2222';
    StatementRow kept(String day, {String commodity = 'KITE'}) =>
        bought(day, '-1005.00', place: depository, commodity: commodity);

    test('the units are in the account with the same owners', () {
      ledger.importStatements([
        broker([kept('2026-01-05')]),
      ]);
      open(mei, owners: 'Mei');
      open(ravi, owners: 'Ravi');
      expect(units(), {_broker: '10'}, reason: 'nobody said whose the broker’s account is');
      give(_broker, ' mei');
      expect(units(), {mei: '10'});
      give(_broker, 'Ravi');
      expect(units(), {ravi: '10'});
      give(_broker, 'Mei, Ravi');
      expect(units(), {_broker: '10'});
      expectSound();
    });

    test('and wait at the broker if several have those, or if it wasn’t open yet', () {
      ledger.importStatements([
        broker([kept('2026-01-05'), kept('2026-03-05')]),
      ]);
      give(_broker, 'Mei');
      open(mei, owners: 'Mei', day: '2026-02-01');
      expect(units(), {_broker: '10', mei: '10'});
      open(ravi, owners: 'mei');
      expect(units(), {_broker: '20'});
      expectSound();
    });

    test(
      'and where a person moved them from the broker themselves, they still come from there',
      () {
        ledger.importStatements([
          broker([
            kept('2026-01-05'),
            kept('2026-01-05', commodity: 'LARK'),
            bought('2026-01-05', '-1005.00', place: null, commodity: 'WREN'),
          ]),
        ]);
        open(mei, owners: 'Mei');
        final move = ledger.enter(
          'Moved',
          Transaction(
            Head(Day.parse('2026-01-07')),
            narration: 'Moved to the depository',
            postings: [
              Posting(
                _broker,
                number: d('-10'),
                currency: 'KITE',
                cost: CostSpec(perUnit: d('100.00'), currency: 'SGD'),
              ),
              Posting(
                mei,
                number: d('10'),
                currency: 'KITE',
                cost: CostSpec(perUnit: d('100.00'), currency: 'SGD', day: Day.parse('2026-01-05')),
              ),
            ],
          ),
        );
        give(_broker, 'Mei');
        expect(units(), {mei: '10'});
        expect(units('LARK'), {mei: '10'});
        expect(units('WREN'), {_broker: '10'});
        expect(ledger.book.transactions.where((t) => t.day.iso == '2026-01-07'), hasLength(1));
        expectSound();
        ledger
          ..undo(move.id)
          ..settle();
        expect(units(), {mei: '10'}, reason: 'the trade puts them there now');
        expect(ledger.entries.whereType<Transaction>(), hasLength(3));
        expectSound();
      },
    );
  });

  test('a trade that a person changed keeps the units where they were then', () {
    ledger.importStatements([
      broker([bought('2026-01-05', '-1005.00'), bought('2026-02-05', '-1005.00')]),
    ]);
    final first = ledger.entries.whereType<Transaction>().first;
    ledger
      ..save('Changed', [
        edited(
          first,
          postings: [
            for (final posting in first.postings)
              posting.cost != null
                  ? posting
                  : Posting('Equity:Gifts', number: posting.number, currency: posting.currency),
          ],
        ),
      ])
      ..settle()
      ..importStatements([
        pension('mine.csv', '700001234', [row('2026-02-06', '-1005.00', 'HERON')]),
      ]);
    expect(units(), {_broker: '20'}, reason: 'so that a sale finds all of them');
    expectSound();
  });
}
