import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

/// A file of a bank that doesn't say whose account it is about.
StatementFile unnumbered(
  String name,
  List<StatementRow> rows, {
  List<StatedBalance> stated = const [],
  String bank = 'Kestrel',
  String ledgerAccount = 'Assets:Kestrel',
  String currency = 'SGD',
}) => file(name, [
  statement(
    rows,
    number: '',
    bank: bank,
    ledgerAccount: ledgerAccount,
    currency: currency,
    stated: stated,
  ),
]);

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  // Of one person: each starts with what the one before ended with.
  final jan = unnumbered(
    'jan.csv',
    [row('2030-01-05', '100.00', 'Pay'), row('2030-01-20', '-30.00', 'Kite Cafe')],
    stated: [held('2030-01-05', '50.00'), held('2030-01-20', '150.00')],
  );
  final feb = unnumbered(
    'feb.csv',
    [row('2030-02-03', '-20.00', 'Marlow Market'), row('2030-02-20', '5.00', 'Refund')],
    stated: [held('2030-02-03', '120.00'), held('2030-02-20', '100.00')],
  );
  final mar = unnumbered(
    'mar.csv',
    [row('2030-03-03', '-7.00', 'Kite Cafe')],
    stated: [held('2030-03-03', '105.00')],
  );
  // Of another.
  final other = unnumbered(
    'other.csv',
    [row('2030-01-07', '900.00', 'Pay'), row('2030-01-25', '-10.00', 'Island Rail')],
    stated: [held('2030-01-07', '2000.00'), held('2030-01-25', '2900.00')],
  );
  final otherNext = unnumbered(
    'other-next.csv',
    [row('2030-02-07', '900.00', 'Pay')],
    stated: [held('2030-02-07', '2890.00')],
  );

  List<String> names(PlacedFiles placed) => [for (final file in placed.sure) file.name];
  void add(List<StatementFile> files, [Map<StatementFile, String> said = const {}]) {
    final PlacedFiles(:sure, :asked) = ledger.placeFiles(files, said: said);
    expect(asked, isEmpty);
    ledger.importStatements(sure);
  }

  Map<String, String> balances() => {
    for (final MapEntry(key: account, :value) in ledger.book.balances().entries)
      if (account.startsWith('Assets:') || account.startsWith('Liabilities:'))
        account: value.entries.map((held) => '${held.value} ${held.key}').join(', '),
  };

  test('files that go on from one another need no answer, in any order', () {
    add([mar, jan, feb]);
    expect(balances(), {'Assets:Kestrel': '98.00 SGD'});
    expect(ledger.book.gaps, isEmpty);
  });

  test('an account from before there were labels keeps its id', () {
    const account = BankAccount(bank: 'Kestrel', number: '', ledgerAccount: 'Assets:Kestrel');
    expect(bankAccountId(account), IdMaker.of(['bank-account', 'KESTREL', '', 'Assets:Kestrel']));
    ledger.importStatements([jan]);
    final before = savedFiles(ledger);
    expect(ledger.importStatements(ledger.placeFiles([jan]).sure).batch, isNull);
    expect(savedFiles(ledger), before);
  });

  test('a file that doesn’t go on from the only account is asked about', () {
    add([jan]);
    final PlacedFiles(:sure, :asked) = ledger.placeFiles([feb, otherNext, other]);
    expect([for (final file in sure) file.name], ['feb.csv']);
    // They go on from one another, so there is one question.
    expect([for (final file in asked.single.files) file.name], ['other.csv', 'other-next.csv']);
    expect([for (final account in asked.single.known) account.label], ['']);
  });

  test('two people’s files stay apart, and each new one finds its account', () {
    add([jan]);
    add([other], {other: 'Mei'});
    expect(balances(), {
      'Assets:Kestrel:No-Number': '120.00 SGD',
      'Assets:Kestrel:Mei': '2890.00 SGD',
    });
    add([feb, otherNext]);
    expect(balances(), {
      'Assets:Kestrel:No-Number': '105.00 SGD',
      'Assets:Kestrel:Mei': '3790.00 SGD',
    });
    expect(ledger.book.gaps, isEmpty);
  });

  test('with several accounts, one that fits none is asked about', () {
    add([jan]);
    add([other], {other: 'Mei'});
    final asked = ledger.placeFiles([mar]).asked.single;
    expect([for (final account in asked.known) account.label], ['', 'Mei']);
    add([mar], {mar: ' mei '});
    expect(balances(), hasLength(2), reason: 'it is the label that is there already');
  });

  test('a file that is there stays in its account, and can be moved to another', () {
    add([jan]);
    add([other], {other: 'Mei'});
    add([other]);
    expect(balances()['Assets:Kestrel:Mei'], '2890.00 SGD');
    // As in a ledger from before files were asked about.
    final mixed = Ledger.inMemory();
    addTearDown(mixed.close);
    mixed.importStatements([jan, other]);
    expect(mixed.book.gaps, isNotEmpty);
    mixed.importStatements(mixed.placeFiles([other], said: {other: 'Mei'}).sure);
    expect(mixed.book.gaps, isEmpty);
    expect(mixed.bankAccounts, hasLength(2));
  });

  test('one undo takes the other account back', () {
    add([jan]);
    final before = balances();
    final batch = ledger.importStatements(ledger.placeFiles([other], said: {other: 'Mei'}).sure);
    ledger
      ..undo(batch.batch!.id)
      ..settle();
    expect(balances(), before);
  });

  test('without balances, only other rows on the same days speak against an account', () {
    StatementFile card(String name, List<StatementRow> rows) =>
        unnumbered(name, rows, ledgerAccount: 'Liabilities:Kestrel:Card');
    final first = card('1.csv', [
      row('2030-01-02', '-5.00', 'A'),
      row('2030-01-10', '-6.00', 'B'),
      row('2030-01-30', '-7.00', 'C'),
    ]);
    final next = card('2.csv', [row('2030-01-30', '-8.00', 'D'), row('2030-02-28', '-9.00', 'E')]);
    final same = card('3.csv', [
      row('2030-01-10', '-6.00', 'B'),
      row('2030-01-30', '-7.00', 'C'),
      row('2030-02-02', '-1.00', 'F'),
    ]);
    final others = card('4.csv', [
      row('2030-01-03', '-50.00', 'G'),
      row('2030-01-12', '-60.00', 'H'),
      row('2030-01-29', '-70.00', 'I'),
    ]);
    add([first]);
    expect(names(ledger.placeFiles([next, same])), ['2.csv', '3.csv']);
    final PlacedFiles(:asked, :sure) = ledger.placeFiles([next, same, others]);
    expect([for (final file in sure) file.name], ['3.csv']);
    // The next one can be of the other account now.
    expect(asked, hasLength(2));
  });

  test('another currency or kind of account says nothing, so it goes to the only one', () {
    add([jan]);
    final yen = unnumbered(
      'yen.csv',
      [row('2030-01-09', '-900', 'Ryokan')],
      currency: 'JPY',
      stated: [held('2030-01-09', '5000')],
    );
    final card = unnumbered('card.csv', [
      row('2030-01-09', '-9.00', 'Ryokan'),
    ], ledgerAccount: 'Liabilities:Kestrel:Card');
    expect(names(ledger.placeFiles([yen, card])), ['yen.csv', 'card.csv']);
    add([other], {other: 'Mei'});
    expect(names(ledger.placeFiles([yen, card])), ['card.csv']);
  });

  test('an account that ended empty isn’t a sign that a file goes on from it', () {
    final emptied = unnumbered(
      'emptied.csv',
      [row('2030-01-09', '-40.00', 'Out')],
      stated: [held('2030-01-09', '40.00')],
    );
    final started = unnumbered(
      'started.csv',
      [row('2030-03-09', '40.00', 'In')],
      stated: [held('2030-03-09', '0.00')],
    );
    add([emptied]);
    add([other], {other: 'Mei'});
    expect(ledger.placeFiles([started]).asked, hasLength(1));
  });

  test('files that say the number aren’t touched', () {
    final numbered = file('n.csv', [
      statement([row('2030-01-01', '1.00', 'A')]),
    ]);
    expect(ledger.placeFiles([numbered]).sure.single, same(numbered));
  });

  test('a label needs letters or digits, and a Beancount file has it', () {
    add([jan]);
    expect(() => ledger.placeFiles([other], said: {other: '?!'}), throwsArgumentError);
    add([other], {other: 'Mei’s savings'});
    expect(balances(), contains('Assets:Kestrel:Meis-Savings'));
    expect(ledger.exportBeancount(), contains('open Assets:Kestrel:Meis-Savings'));
  });

  test('two devices that give one label mean one account', () {
    final phone = Ledger.inMemory();
    addTearDown(phone.close);
    add([jan]);
    exchange(ledger, phone);
    add([other], {other: 'Mei'});
    phone.importStatements(phone.placeFiles([otherNext], said: {otherNext: 'mei'}).sure);
    exchange(ledger, phone);
    ledger.settle();
    phone.settle();
    exchange(ledger, phone);
    expect(ledger.bankAccounts, hasLength(2));
    expect(ledger.exportBeancount(), phone.exportBeancount());
  });

  group('for several ledgers', () {
    StatementFile numbered(String name, List<String> numbers) => file(name, [
      for (final number in numbers) statement([row('2030-01-05', '1.00', name)], number: number),
    ]);
    List<List<String>> grouped(List<StatementFile> files) => [
      for (final group in groupByAccount(files)) [for (final file in group) file.name],
    ];

    test('files are together if they are about the same accounts', () {
      final files = [
        numbered('a1', ['111-222']),
        mar,
        other,
        numbered('b', ['333']),
        numbered('a2', ['111222']),
        numbered('both', ['333', '111222']),
        jan,
        otherNext,
        feb,
      ];
      expect(grouped(files), [
        ['a1', 'a2'],
        ['b'],
        ['both'],
        ['jan.csv', 'feb.csv', 'mar.csv'],
        ['other.csv', 'other-next.csv'],
      ]);
      expect(grouped([]), isEmpty);
    });

    test('a ledger knows its accounts by their number, or by what they go on from', () {
      expect(
        ledger.hasAccountsOf([
          [jan],
        ]),
        [false],
      );
      final batch = ledger.importStatements([
        jan,
        numbered('a', ['111']),
      ]).batch!;
      expect(
        ledger.hasAccountsOf([
          [
            numbered('later', ['1-11']),
          ],
          [
            numbered('new', ['222']),
          ],
          [
            numbered('part', ['222', '111']),
          ],
          [feb, mar],
          [mar],
          [other],
          [jan],
        ]),
        // March alone doesn't go on from January, but nothing says that it is another account.
        [true, false, true, true, null, null, true],
      );
      final card = unnumbered(
        'card.csv',
        feb.statements.single.rows,
        ledgerAccount: 'Liabilities:K',
      );
      expect(
        ledger.hasAccountsOf([
          [card],
        ]),
        [false],
      );
      ledger.undo(batch.id);
      expect(
        ledger.hasAccountsOf([
          [jan],
          [
            numbered('later', ['111']),
          ],
        ]),
        [false, false],
      );
    });
  });
}
