/// What the app works out from bank files, compared with what this version is known to work out.
///
/// The files are invented and always the same, so a difference means that this version would rewrite
/// the entries of an older one. See [currentDerivation].
library;

import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:ledger/src/bank/derivation.dart';
import 'package:ledger/src/bank/made_entries.dart' show isInterest, isMade;
import 'package:ledger/src/bank/workings.dart' show moneyId;
import 'package:ledger/src/investments/events/said.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const _write = 'WRITE_DERIVED';
const _command = '$_write=1 dart test test/derived_test.dart';
final _fixtures = Directory('test/fixtures').existsSync()
    ? 'test/fixtures'
    : 'packages/ledger/test/fixtures';
final _known = File('$_fixtures/derived-$currentDerivation.txt');

const _bank = 'Assets:Kestrel:1234', _broker = 'Assets:Heron:9999';

Statement _kestrel(
  List<StatementRow> rows, {
  List<StatedBalance> stated = const [],
  Proof? proof,
}) => statement(rows, number: '55001234', stated: stated, proof: proof);
Statement _osprey(List<StatementRow> rows, String undated) => statement(
  rows,
  bank: 'Osprey',
  number: '55009876',
  ledgerAccount: 'Assets:Osprey:Savings',
  undated: undated,
);
Statement _dollars(List<StatementRow> rows) => statement(
  rows,
  bank: 'Osprey',
  number: '55005555',
  ledgerAccount: 'Assets:Osprey:Dollars',
  currency: 'USD',
);
Statement _heron(
  List<StatementRow> rows, {
  StatedHoldings? holdings,
  List<StatedSplit> splits = const [],
}) => statement(
  rows,
  bank: 'Heron',
  number: '55009999',
  ledgerAccount: 'Assets:Heron',
  holdings: holdings,
  splits: splits,
);
Statement _pension(StatedHoldings holdings, [List<StatementRow> rows = const []]) => statement(
  rows,
  bank: 'Wren',
  number: '55005678',
  ledgerAccount: 'Assets:Wren:Pension',
  holdings: holdings,
);
Statement _loan(String day, String amount, {String number = '55000000'}) => statement(
  const [],
  bank: 'Wren',
  number: number,
  ledgerAccount: 'Liabilities:Wren:Loan',
  stated: [held(day, amount)],
  isLoan: true,
);

/// With what was paid for all of each, so that units that no trade brought are known.
StatedHoldings _listed(
  String day,
  List<(String code, String units, String cost, String worth)> all,
) => StatedHoldings(Day.parse(day), [
  for (final (code, units, cost, worth) in all)
    StatedHolding(
      commodity: 'WREN-$code',
      ownCode: code,
      units: d(units),
      cost: d(cost),
      worth: d(worth),
      name: '$code Fund',
    ),
]);

Trade _kites(String quantity, String price, {bool isPaidHere = false, GivenBy? givenBy}) => Trade(
  commodity: 'KITE',
  quantity: d(quantity),
  price: d(price),
  isPaidHere: isPaidHere,
  givenBy: givenBy,
  name: 'Kite Works',
);

/// The first two months, with a file that shows some rows again and one that contradicts a balance.
final _first = [
  file('kestrel-1.txt', [
    _kestrel(
      [
        row('2026-01-05', '-12.50', 'LUNCH PLACE', purchased: '2026-01-04'),
        row('2026-01-06', '-1005.00', 'TRANSFER TO HERON'),
        row('2026-01-09', '-3.20', 'BUS', reference: 'B-1'),
        row('2026-01-09', '-3.20', 'BUS'),
        row('2026-01-12', '-250.00', 'TRANSFER OSPREY 55009876'),
        row('2026-01-20', '-50.00', 'CARD SHOP', foreign: AmountValue(d('-37.00'), 'USD')),
        row('2026-01-25', '4000.00', 'SALARY'),
        row('2026-01-28', '0.00', 'NOTICE'),
      ],
      stated: [held('2026-01-01', '5000.00'), held('2026-02-01', '7676.10')],
      proof: Proof.addsUp,
    ),
  ]),
  file('kestrel-1-again.txt', [
    _kestrel(
      [
        row('2026-01-20', '-50.00', 'Card shop', foreign: AmountValue(d('-37.00'), 'USD')),
        row('2026-01-25', '4000.00', 'Salary'),
        row('2026-02-02', '-3000.00', 'LOAN PAYMENT 55000000'),
      ],
      stated: [held('2026-02-01', '7676.05')],
    ),
  ]),
  file('osprey-1.txt', [
    _osprey([row('2026-01-13', '250.00', 'FROM KESTREL')], '1250.00'),
  ]),
  file('osprey-2.txt', [
    _osprey([row('2026-02-10', '-20.00', 'CINEMA')], '1230.00'),
  ]),
  file('osprey-3.txt', [
    _osprey([row('2026-03-01', '0.45', 'INTEREST')], '1230.45'),
  ]),
  file('heron-1.txt', [
    _heron(
      [
        row('2026-01-05', '-1005.00', 'Buy', trade: _kites('10', '100.00')),
        row('2026-01-08', '-55.00', 'Buy', trade: _kites('0.5', '100.00', isPaidHere: true)),
        row('2026-01-15', null, 'Vested', trade: _kites('2', '110.00', givenBy: GivenBy.employer)),
        row('2026-01-16', null, 'Dividend', trade: _kites('1', '110', givenBy: GivenBy.dividend)),
        row('2026-01-22', '590.00', 'Sell', trade: _kites('-5', '120.00')),
        row('2026-01-23', '-9.99', 'Buy', trade: trade('3', 'PLUME', '3.33')),
        row('2026-01-24', '30.00', 'Sell', trade: trade('-4', 'PLUME', '7.50')),
      ],
      holdings: holding('2026-01-31', [
        ('8.5', 'KITE', '1003.00', 'Kite Works Ltd'),
      ], isComplete: false),
    ),
  ]),
  file('heron-1-exact.txt', [
    _heron([row('2026-01-23', '-9.99', 'Buy', trade: trade('3', 'PLUME', '3.331'))]),
  ]),
  file('pension-1.txt', [
    _pension(_listed('2026-01-31', [('GROWTH', '100', '120.00', '123.45')])),
  ]),
  file('loan-1.txt', [_loan('2026-02-01', '-400000.00')]),
];

/// What came after a person did something.
final _second = [
  file('kestrel-2.txt', [
    _kestrel(
      [
        row('2026-02-14', '-96.00', 'FLOWERS'),
        row('2026-02-20', '-100.00', 'FX TO DOLLARS', foreign: AmountValue(d('74.00'), 'USD')),
        row('2026-02-24', '590.00', 'HERON PAYOUT'),
      ],
      stated: [held('2026-03-01', '5070.10')],
    ),
  ]),
  file('dollars.txt', [
    _dollars([row('2026-02-21', '74.00', 'RECEIVED')]),
  ]),
  file('heron-2.txt', [
    _heron(
      [row('2026-02-24', '590.00', 'Sell', trade: _kites('-6', '100.00'))],
      splits: [StatedSplit(Split('KITE', Day.parse('2026-02-16'), now: d('2'), before: d('1')))],
    ),
  ]),
  file('pension-2.txt', [
    _pension(
      _listed('2026-02-28', [
        ('GROWTH', '150', '181.00', '190.00'),
        ('BONUS', '7', '0.00', '70.00'),
        ('BONDS', '20', '40.00', '41.00'),
        // So few that a price with two decimals gives the worth, and so does one with more.
        ('CRUMB', '0.3', '1.00', '1.00'),
      ]),
      [row('2026-02-12', '-61.00', 'CONTRIBUTION')],
    ),
  ]),
  file('loan-2.txt', [_loan('2026-03-01', '-398000.10')]),
];

/// Pairs that are just within a limit, and pairs that are just beyond it, so that another limit
/// changes something.
final _limits = [
  file('kestrel-3.txt', [
    _kestrel([
      row('2026-03-05', '-33.00', 'THREE DAYS TO 55009876'),
      row('2026-03-05', '-44.00', 'FOUR DAYS TO 55009876'),
      row('2026-03-15', '-15.00', 'FIVE DAYS'),
      row('2026-03-16', '-16.00', 'SIX DAYS'),
      row('2026-03-20', '-62.00', 'DINNER PLACE'),
    ]),
  ]),
  file('osprey-4.txt', [
    _osprey([
      row('2026-03-08', '33.00', 'AFTER THREE'),
      row('2026-03-09', '44.00', 'AFTER FOUR'),
    ], '1307.45'),
  ]),
  // Of 100000.00, 12% in a year is 920.55 in 28 days. More than that isn't taken for interest.
  for (final (number, owed) in [('55001111', '-100920.00'), ('55002222', '-100921.00')])
    for (final (day, amount) in [('2026-02-01', '-100000.00'), ('2026-03-01', owed)])
      file('loan-$number-$day.txt', [_loan(day, amount, number: number)]),
  // Of 50000.00 that was lent for the last 14 of those days, it is 230.14 more.
  for (final (number, owed) in [('55003333', '-151150.00'), ('55004444', '-151151.00')])
    for (final (day, amount) in [('2026-02-01', '-100000.00'), ('2026-03-01', owed)])
      file('loan-$number-$day.txt', [_loan(day, amount, number: number)]),
];

/// Money that a service says went to the person's own bank: one that arrives just within the limit, one
/// just beyond it, one that nobody shows, and one that came back.
final _paidOut = [
  file('tern.txt', [
    statement(
      [
        row('2026-04-01', '-71.00', 'PAYOUT', isOwnMoney: true),
        row('2026-04-01', '-81.00', 'PAYOUT', isOwnMoney: true),
        row('2026-04-20', '-91.00', 'PAYOUT', isOwnMoney: true),
        row('2026-04-21', '-95.00', 'PAYOUT', isOwnMoney: true),
        row('2026-04-22', '95.00', 'PAYOUT FAILED', isOwnMoney: true),
      ],
      bank: 'Tern',
      number: '',
      ledgerAccount: 'Assets:Tern',
    ),
  ]),
  file('kestrel-4.txt', [
    _kestrel([
      row('2026-04-08', '71.00', 'TERN SEVEN DAYS'),
      row('2026-04-09', '81.00', 'TERN EIGHT DAYS'),
      row('2026-04-28', '-27.00', 'TO WREN'),
    ]),
  ]),
];

/// The same where one fails and is sent again, and where it arrives in another currency. A dollar is
/// 1.351 there, so 5% less of 100.00 is 128.38.
final _paidOutAgain = [
  file('tern-2.txt', [
    statement(
      [
        row('2026-05-01', '-73.00', 'PAYOUT', isOwnMoney: true),
        row('2026-05-04', '73.00', 'PAYOUT FAILED', isOwnMoney: true),
        row('2026-05-05', '-73.00', 'PAYOUT', isOwnMoney: true),
      ],
      bank: 'Tern',
      number: '',
      ledgerAccount: 'Assets:Tern',
    ),
  ]),
  file('tern-dollars.txt', [
    statement(
      [
        row('2026-05-10', '-100.00', 'PAYOUT', isOwnMoney: true),
        row('2026-05-30', '-100.00', 'PAYOUT', isOwnMoney: true),
      ],
      bank: 'Tern',
      number: '',
      ledgerAccount: 'Assets:Tern',
      currency: 'USD',
    ),
  ]),
  file('kestrel-5.txt', [
    _kestrel([
      row('2026-05-06', '73.00', 'TERN SENT AGAIN'),
      row('2026-05-17', '128.39', 'TERN WITHIN FIVE PERCENT'),
      row('2026-06-02', '128.37', 'TERN BEYOND FIVE PERCENT'),
    ]),
  ]),
];

/// The ledger, and what stands in the text for the ids that are made by chance.
(Ledger, Map<String, String>) _fill() {
  final ledger = Ledger.inMemory(), ids = <String, String>{};
  String enter(String called, String day, String amount, String category, String account) {
    final batch = ledger.enter(
      'Entered $called',
      Transaction(
        Head(Day.parse(day), tags: const ['trip']),
        flag: '*',
        payee: called,
        postings: [
          Posting(category, number: d(amount), currency: 'SGD'),
          Posting(account, number: -d(amount), currency: 'SGD'),
        ],
      ),
    );
    final entry = batch.changes.singleWhere((change) => change.patch['type'] == 'transaction');
    ids[entry.id] = '<$called>';
    return entry.id;
  }

  String idOf(String text) =>
      ledger.entries.whereType<Transaction>().singleWhere((entry) => entry.narration == text).id!;

  // One that the bank's row stands for, one that comes before its row, and one that has none.
  ledger.importStatements(_first);
  enter('Lunch with Noor', '2026-01-04', '12.50', 'Expenses:Eating-Out', _bank);
  enter('Flowers', '2026-02-13', '96.00', 'Expenses:Gifts', _bank);
  enter('Kopi', '2026-01-10', '4.50', 'Expenses:Eating-Out', 'Assets:Cash');
  ledger
    ..categorise({
      idOf('SALARY'): 'Income:Salary',
      idOf('CARD SHOP'): 'Expenses:Clothes',
      idOf('LOAN PAYMENT 55000000'): 'Liabilities:Wren:Loan:0000',
    })
    ..delete('Deleted', [idOf('CINEMA')])
    ..importStatements(_second)
    ..record(
      'Spin-off',
      SpinOff(
        'KITE',
        Day.parse('2026-03-02'),
        into: 'TAIL',
        now: d('1'),
        before: d('10'),
        costPart: d('0.05'),
      ),
    )
    ..setBalance(_broker, held('2026-02-01', '-55.00'), 'SGD')
    ..importStatements(_limits)
    // The money from this is an entry of its own.
    ..record(
      'Merger',
      Merger(
        'TAIL',
        Day.parse('2026-03-10'),
        into: 'CREST',
        now: d('1'),
        before: d('2'),
        cash: MergerCash(AmountValue(d('0.50'), 'SGD'), to: _bank, newPrice: d('4')),
      ),
    );
  enter('Five days before', '2026-03-10', '15.00', 'Expenses:Fun', _bank);
  enter('Six days before', '2026-03-10', '16.00', 'Expenses:Fun', _bank);
  enter('Lent, within', '2026-02-15', '50000.00', 'Assets:Cash', 'Liabilities:Wren:Loan:3333');
  enter('Lent, beyond', '2026-02-15', '50000.00', 'Assets:Cash', 'Liabilities:Wren:Loan:4444');
  // The bank's amount has a tip in it.
  final dinner = enter('Dinner', '2026-03-20', '60.00', 'Expenses:Eating-Out', _bank);
  ledger
    ..sayTheSame(idOf('DINNER PLACE'), dinner)
    ..importStatements(_paidOut)
    ..importStatements(_paidOutAgain)
    ..categorise({idOf('TO WREN'): elsewhereAt('Wren')!});
  return (ledger, ids);
}

/// Everything saved about the entries that the app worked out, by day, and the accounts in them.
String _written(Ledger ledger, Map<String, String> ids) {
  final names = {
    for (final account in ledger.bankAccounts) bankAccountId(account.account): account.name,
  };
  String plain(String text) =>
      {...ids, ...names}.entries.fold(text, (text, made) => text.replaceAll(made.key, made.value));

  final accounts = [
    for (final MapEntry(key: id, value: name) in names.entries) 'account $name\n  id $id',
    for (final Item(:id, :fields) in ledger.changes.all('account'))
      'account ${plain(id)}\n  saved as ${_json(fields)}',
  ]..sort();
  final entries = [
    for (final Item(:id, :fields) in ledger.changes.all('entry', evenDeleted: true))
      if (isMade(fields) || isInterest(fields))
        [
          '${fields['day']} ${fields['type']} $id',
          for (final field in fields.keys.toList()..sort())
            if (field != 'day' && field != 'type')
              if (fields[field] case final List<Object?> all when field == 'postings') ...[
                '  postings',
                for (final posting in all) '    ${plain(_json(posting))}',
              ] else
                '  $field ${plain(_json(fields[field]))}',
        ].join('\n'),
  ]..sort();
  return '${[...accounts, ...entries].join('\n\n')}\n';
}

/// With the keys in order, because that is chance in a map.
String _json(Object? value) => jsonEncode(_sorted(value));
Object? _sorted(Object? value) => switch (value) {
  Map<String, Object?>() => {
    for (final key in value.keys.toList()..sort()) key: _sorted(value[key]),
  },
  List<Object?>() => [for (final one in value) _sorted(one)],
  _ => value,
};

/// What is only in one of two texts, by entry.
String _differences(String known, String now) {
  final before = known.trim().split('\n\n').toSet(), after = now.trim().split('\n\n').toSet();
  return [
    for (final one in before.difference(after)) 'NO LONGER $one',
    for (final one in after.difference(before)) 'NOW $one',
  ].join('\n\n');
}

void main() {
  late Ledger ledger;
  late Map<String, String> ids;
  setUp(() => (ledger, ids) = _fill());
  tearDown(() => ledger.close());

  test('what follows from the same files is what this version is known to make of them', () {
    final now = _written(ledger, ids);
    if (Platform.environment[_write] == '1') {
      _known.writeAsStringSync(now);
      return markTestSkipped('Wrote ${_known.path}, so read what changed in it.');
    }
    if (!_known.existsSync()) {
      fail(
        'There is no ${_known.path} for this version yet. In packages/ledger, write it with:\n'
        '  $_command',
      );
    }
    final known = _known.readAsStringSync();
    expect(
      _differences(known, now),
      isEmpty,
      reason:
          '\nThe app now works out other entries from the same bank files than '
          '${_known.path} says. Devices with the older version would put theirs back at every sync.\n'
          'If you didn’t mean to change that, fix it. If you did, raise currentDerivation in '
          'lib/src/bank/derivation.dart by one, and write a new file, in '
          'packages/ledger, with:\n'
          '  $_command\n'
          'Until the first release of the app, the file may simply be written again with the same '
          'command, without raising it.\n',
    );
  });

  test('the files lead to every kind of entry that the app makes', () {
    final all = ledger.changes.all('entry').where((item) => isMade(item.fields));
    expect(all.map((item) => item.fields['type']).toSet(), {
      'open',
      'pad',
      'balance',
      'price',
      'commodity',
      'transaction',
    });
    expect(ledger.typedMatches, hasLength(4));
    expect(ledger.transfers, hasLength(greaterThanOrEqualTo(5)));
    expect(all.where((item) => ledger.isLoanInterest(item.id)), hasLength(3));
    final ofEvents = {for (final Item(:id) in ledger.changes.all(SaidEvents.kind)) moneyId(id)};
    expect(all.where((item) => ofEvents.contains(item.id)), hasLength(1));
    expect(all.where((item) => ledger.isStated(item.id)), hasLength(greaterThanOrEqualTo(3)));
    expect(ledger.eventsLeftOut, isEmpty);
    expect(ledger.settle(), isNull);
  });

  test('and it doesn’t depend on when that is, or on the device', () {
    final (other, otherIds) = _fill();
    addTearDown(other.close);
    expect(_written(other, otherIds), _written(ledger, ids));
  });
}
