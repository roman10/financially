/// Which rows of overlapping bank files are the same, and what happens to them and to what a person
/// did when more files, other devices or a Beancount file come in.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Ledger another() {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    return other;
  }

  String write(String text) {
    final folder = Directory.systemTemp.createTempSync('statement_merge');
    addTearDown(() => folder.deleteSync(recursive: true));
    return (File('${folder.path}/export.beancount')..writeAsStringSync(text)).path;
  }

  List<Transaction> transactions([Ledger? from]) =>
      (from ?? ledger).entries.whereType<Transaction>().toList();
  List<String?> texts([Ledger? from]) => [for (final t in transactions(from)) t.narration];
  List<String> problems([Ledger? from]) => [
    for (final problem in (from ?? ledger).book.problems) '$problem',
  ];

  /// What the bank account with this number holds, in the ledger as it is now.
  String? heldBy(String number, String currency, [Ledger? from]) {
    final state = (from ?? ledger).bankAccounts.singleWhere((a) => a.account.number == number);
    return '${(from ?? ledger).book.balances()[state.name]?[currency]}';
  }

  final january = file('january.csv', [
    statement(
      [row('2026-01-05', '-12.50', 'TIFFIN CORNER'), row('2026-01-20', '50.00', 'SALARY')],
      stated: [held('2026-01-01', '100.00'), held('2026-02-01', '137.50')],
    ),
  ]);
  final february = file('february.csv', [
    statement(
      [row('2026-02-05', '-2.50', 'KOPI')],
      stated: [held('2026-02-01', '137.50'), held('2026-03-01', '135.00')],
    ),
  ]);

  /// Another account of the same bank.
  StatementFile accountWith(String number) => file('other.csv', [
    statement(
      [row('2026-01-07', '-1.00', 'BUS')],
      number: number,
      stated: [held('2026-01-01', '10.00'), held('2026-02-01', '9.00')],
    ),
  ]);

  StatementFile shares(String name, List<StatementRow> rows) => file(name, [
    statement(rows, ledgerAccount: 'Assets:Kestrel:Shares', number: '700005678', currency: 'USD'),
  ]);
  final bought = shares('bought.csv', [
    row('2026-01-05', '-100.00', 'BUY', trade: trade('10', 'ACME', '10')),
  ]);
  final sold = shares('sold.csv', [
    row('2026-02-05', '60.00', 'SELL', trade: trade('-5', 'ACME', '12')),
  ]);

  test('Batches that arrive one at a time and in any order lead to the same ledger', () {
    for (var seed = 0; seed < 10; seed++) {
      final random = Random(seed), a = another(), b = another();
      final first = a.importStatements([january]).batch!;
      a
        ..save('Edit', [edited(transactions(a).first, narration: 'Lunch')])
        ..importStatements([february])
        ..delete('Delete', [transactions(a).last.id!])
        ..undo(first.id)
        ..settle();
      for (final batch in a.changes.log()..shuffle(random)) {
        b.receive([batch]);
        if (random.nextBool()) b.settle();
        if (random.nextInt(3) == 0) exchange(a, b);
      }
      for (var round = 0; round < 2; round++) {
        exchange(a, b);
        a.settle();
        b.settle();
      }
      expect(saved(b), saved(a));
      expect(texts(b), ['Lunch']);
    }
  });

  test('Two devices that read one file in different ways agree on one of them', () {
    StatementFile read(List<StatementRow> rows) =>
        file('january.csv', [statement(rows)], bytes: 'the same');
    final other = another()
      ..importStatements([
        read([row('2026-01-05', '-3.00', 'KOPI PLUS'), row('2026-01-06', '-1.00', 'BUS')]),
      ]);
    ledger.importStatements([
      read([row('2026-01-05', '-3.00', 'KOPI')]),
    ]);
    for (var round = 0; round < 2; round++) {
      exchange(ledger, other);
      ledger.settle();
      other.settle();
    }
    expect(ledger.settle(), isNull);
    expect(saved(other), saved(ledger));
    expect(
      texts(),
      anyOf([
        equals(['KOPI']),
        equals(['KOPI PLUS', 'BUS']),
      ]),
    );
  });

  test('Whatever a bank writes in a row survives an export', () {
    final odd = [
      '',
      ' ',
      '"',
      r'\',
      r'\"',
      r'a\nb',
      'two\nlines',
      'two\r\nlines',
      'a\tb',
      'a\u0000b',
      'a\u001bb',
      'a\u2028b',
      '\ufeffa',
      '; not a comment',
      '#tag ^link',
      '2026-01-01 open Assets:Cash',
      'caf\u00e9 cafe\u0301 \u{1f600}',
    ];
    ledger.importStatements([
      file('odd.csv', [
        statement([
          for (final (i, text) in odd.indexed)
            row('2026-01-05', '-${i + 1}.00', text, reference: text),
        ]),
      ]),
    ]);
    final other = another();
    expect(other.importBeancount(write(ledger.exportBeancount())).problems, isEmpty);
    expect(texts(other), unorderedEquals(odd));
    expect(other.exportBeancount(), ledger.exportBeancount());
  });

  test('Several processes can import into one ledger at the same time', () async {
    final path = '${File(write('')).parent.path}/shared.fin';
    Ledger.open(path).close();
    await Future.wait([for (var month = 1; month <= 6; month++) _importElsewhere(path, month)]);
    final shared = Ledger.open(path);
    addTearDown(shared.close);
    expect(transactions(shared), hasLength(6 * 28));
    expect(problems(shared), isEmpty, reason: 'accounts have to be open from the first month on');
    expect(shared.settle(), isNull);
  });

  test('A balance that one device gave stays when another takes back the same one', () {
    ledger.importStatements([january]);
    final other = another(), balance = held('2026-01-10', '87.50');
    exchange(ledger, other);
    final theirs = other.setBalance('Assets:Kestrel:1234', balance, 'SGD')!;
    other
      ..undo(theirs.id)
      ..settle();
    ledger.setBalance('Assets:Kestrel:1234', balance, 'SGD');
    exchange(ledger, other);
    ledger.settle();
    final days = [for (final b in ledger.entries.whereType<Balance>()) b.day.iso];
    expect(days, ['2026-01-01', '2026-01-10', '2026-02-01']);
  });

  test('An import doesn’t leave out rows that came from another device without earlier ones', () {
    final other = another()..importStatements([january]);
    ledger
      ..receive([
        other.importStatements([february]).batch!,
      ])
      ..settle()
      ..importStatements([
        file('march.csv', [
          statement([row('2026-03-05', '-1.00', 'BUS')]),
        ]),
      ]);
    expect(texts(), ['KOPI', 'BUS']);
  });

  group('When another account ends in the same four characters', () {
    test('a row that a person edited stays with its account', () {
      ledger
        ..importStatements([january])
        ..save('Edit', [edited(transactions().first, narration: 'Lunch')])
        ..importStatements([accountWith('800001234')]);
      expect(heldBy('700001234', 'SGD'), '137.50');
      expect(problems(), isEmpty);
    });

    test('what a person entered for the first account doesn’t move to the second', () {
      ledger
        ..importStatements([january])
        ..save('Cash', [
          Transaction(
            Head(Day(2026, 2, 10)),
            narration: 'Cash machine',
            postings: [
              Posting('Assets:Kestrel:1234', number: d('-10.00'), currency: 'SGD'),
              const Posting(expensesToReview),
            ],
          ),
        ]);
      expect(heldBy('700001234', 'SGD'), '127.50');
      // As in a file that shows only the end of a number.
      ledger.importStatements([accountWith('1234')]);
      expect(heldBy('700001234', 'SGD'), '127.50');
      expect(heldBy('1234', 'SGD'), '9.00');
    });

    test('the name a person gave the first one stays', () {
      ledger
        ..importStatements([january])
        ..renameAccount('Assets:Kestrel:1234', 'Assets:Everyday')
        ..importStatements([accountWith('800001234')]);
      expect(ledger.bankAccounts.map((a) => a.name), contains('Assets:Everyday'));
    });
  });

  group('Two bank accounts are kept apart', () {
    test('when one was given the name that the other would get', () {
      ledger
        ..importStatements([january])
        ..renameAccount('Assets:Kestrel:1234', 'Assets:Kestrel')
        // A file that doesn't say the number goes to the plain name.
        ..importStatements([accountWith('')]);
      expect({for (final a in ledger.bankAccounts) a.name}, hasLength(2));
      expect(problems(), isEmpty);
    });

    test('when the name of one is above the name of the other', () {
      // The bank's balance is for one account, but Beancount counts everything under a name.
      ledger.importStatements([january, accountWith('')]);
      expect(heldBy('', 'SGD'), '9.00');
      expect(problems(), isEmpty);
    });

    test('when a person moves one under the other', () {
      ledger
        ..importStatements([january, accountWith('800005678')])
        ..renameAccount('Assets:Kestrel:1234', 'Assets:Savings');
      for (final name in ['Assets:Savings:Holiday', 'Assets:Savings', 'Assets']) {
        expect(
          () => ledger.renameAccount('Assets:Kestrel:5678', name),
          throwsA(isA<ArgumentError>()),
        );
      }
      // Both at once, so that they stay side by side.
      ledger.renameAccount('Assets:Savings', 'Assets:Daily:Savings');
      expect(
        {for (final a in ledger.bankAccounts) a.name},
        {'Assets:Daily:Savings', 'Assets:Kestrel:5678'},
      );
      expect(problems(), isEmpty);
    });

    test('when two devices give both the same name', () {
      final other = another();
      ledger.importStatements([january, accountWith('800005678')]);
      exchange(ledger, other);
      ledger.renameAccount('Assets:Kestrel:1234', 'Assets:Savings');
      other.renameAccount('Assets:Kestrel:5678', 'Assets:Savings');
      exchange(ledger, other);
      expect({for (final a in ledger.bankAccounts) a.name}, hasLength(2));
      expect(heldBy('700001234', 'SGD'), '137.50');
      expect(heldBy('800005678', 'SGD'), '9.00');
      expect(other.exportBeancount(), ledger.exportBeancount());
    });

    test('but not when only the letters of the number are written in another case', () {
      StatementFile numbered(String number) => file('$number.csv', [
        statement([row('2026-01-05', '-3.00', 'KOPI')], number: number),
      ]);
      ledger.importStatements([numbered('ab001234'), numbered('AB001234')]);
      expect(transactions(), hasLength(1));
      expect(problems(), isEmpty);
    });
  });

  group('A ledger that already holds entries', () {
    /// Starts again from an export of [ledger], as after losing it or moving to another app.
    Ledger restored() => another()..importBeancount(write(ledger.exportBeancount()));

    test('follows an account that was renamed before it was exported', () {
      ledger
        ..importStatements([january])
        ..renameAccount('Assets:Kestrel:1234', 'Assets:Everyday');
      final other = restored()..importStatements([february]);
      expect(other.bankAccounts.single.name, 'Assets:Everyday');
      expect(heldBy('700001234', 'SGD', other), '135.00');
      expect(problems(other), isEmpty);
    });

    test('needs no second opening amount for an account that began at nothing', () {
      ledger.importStatements([
        file('first.csv', [
          statement(
            [row('2026-01-05', '137.50', 'FIRST SALARY')],
            stated: [held('2026-01-01', '0.00'), held('2026-02-01', '137.50')],
          ),
        ]),
      ]);
      final other = restored()..importStatements([february]);
      expect(heldBy('700001234', 'SGD', other), '135.00');
      expect(problems(other), isEmpty, reason: 'Beancount rejects a pad that does nothing');
    });

    test('can sell the units it holds', () {
      ledger.importStatements([bought]);
      final other = restored()..importStatements([sold]);
      expect(heldBy('700005678', 'ACME', other), '5');
      expect(other.fileProblems, isEmpty);
    });

    test('doesn’t get the accounts it has opened again', () {
      ledger
        ..importBeancount(
          write('''
2020-01-01 open Equity:Opening-Balances
2020-01-01 open Assets:Cash
2020-01-01 * "In my pocket"
  Assets:Cash  5 SGD
  Equity:Opening-Balances
'''),
        )
        ..importStatements([january]);
      expect(problems(), isEmpty);
    });

    test('is in order as soon as an older export has been read back', () {
      ledger.importStatements([february]);
      final old = write(ledger.exportBeancount());
      ledger
        ..importStatements([january])
        ..importBeancount(old);
      expect(problems(), isEmpty);
    });

    test('keeps what was edited in the export when it meets the first device', () {
      ledger.importStatements([january]);
      final text = ledger.exportBeancount().replaceAll('"SALARY"', '"Pay for January"');
      final other = another()..importBeancount(write(text));
      exchange(ledger, other);
      expect(texts(), contains('Pay for January'));
      ledger.settle();
      expect(texts(), contains('Pay for January'));
    });
  });

  group('What a person did', () {
    test('stays with the purchase it was for when a later file lists another one first', () {
      ledger.importStatements([
        file('early.csv', [
          statement([row('2026-01-05', '-5.00', 'BOOKS')]),
        ]),
      ]);
      ledger
        ..delete('Delete', [transactions().single.id!])
        ..importStatements([
          file('late.csv', [
            statement([row('2026-01-05', '-5.00', 'LUNCH'), row('2026-01-05', '-5.00', 'BOOKS')]),
          ]),
        ]);
      expect(texts(), ['LUNCH'], reason: 'BOOKS was deleted, and nobody has touched LUNCH');
    });

    test('stays with its purchase, and so do the lines it came from, however files list it', () {
      StatementFile listing(String name, List<String> texts) => file(name, [
        statement([for (final text in texts) row('2026-01-05', '-50.00', text)]),
      ]);
      for (final later in [
        ['BIRCH TOYS', 'ACORN BOOKS'],
        ['ACORN BOOKS', 'BIRCH TOYS', 'CEDAR SHOES'],
        ['CEDAR SHOES', 'ACORN BOOKS', 'BIRCH TOYS'],
      ]) {
        final ledger = another()
          ..importStatements([
            listing('a.csv', ['ACORN BOOKS', 'BIRCH TOYS']),
          ]);
        final books = transactions(ledger).singleWhere((t) => t.narration == 'ACORN BOOKS');
        ledger
          ..save('Edit', [edited(books, narration: 'My books')])
          ..importStatements([listing('b.csv', later)]);
        expect(
          texts(ledger),
          unorderedEquals([...later.where((text) => text != 'ACORN BOOKS'), 'My books']),
        );
        expect([
          for (final e in ledger.evidenceFor(books.id!)) (e.fileName, e.place['line']),
        ], unorderedEquals([('a.csv', 2), ('b.csv', later.indexOf('ACORN BOOKS') + 2)]));
      }
    });

    test('to a row that no file shows any more is pointed out', () {
      final batch = ledger.importStatements([january]).batch!;
      ledger
        ..save('Edit', [edited(transactions().first, narration: 'Lunch')])
        ..undo(batch.id)
        ..settle();
      expect(ledger.fileProblems.single.code, 'row-not-in-files');
      ledger
        ..delete('Delete', [transactions().single.id!])
        ..settle();
      expect(ledger.fileProblems, isEmpty);
      expect(ledger.entries, isEmpty);
    });

    test('isn’t counted twice when a file is read again with the right day', () {
      StatementFile read(String day) => file('january.csv', [
        statement([row(day, '-12.50', 'TIFFIN CORNER')]),
      ], bytes: 'the same');
      ledger
        ..importStatements([read('2026-05-01')])
        ..save('Edit', [edited(transactions().single, narration: 'Lunch')])
        ..importStatements([read('2026-01-05')]);
      expect(heldBy('700001234', 'SGD'), '-12.50');
    });

    test('leaves no row without an open account when an import is undone', () {
      final batch = ledger.importStatements([january]).batch!;
      ledger
        ..save('Edit', [edited(transactions().first, narration: 'Lunch')])
        ..undo(batch.id)
        ..settle();
      expect(texts(), ['Lunch']);
      expect(problems(), isEmpty);
    });

    test('leaves no row without an open account when its day is changed', () {
      ledger.importStatements([
        file('card.csv', [
          statement([row('2026-01-05', '-5.00', 'BOOKS', purchased: '2026-01-02')]),
        ]),
      ]);
      final t = transactions().single;
      ledger
        ..save('Edit', [
          Transaction(
            Head(Day(2026, 1, 2), id: t.id),
            narration: t.narration,
            postings: t.postings,
          ),
        ])
        ..settle();
      expect(problems(), isEmpty);
    });

    test('to a balance gives way when the person then sets that balance', () {
      ledger.importStatements([january]);
      final balance = ledger.entries.whereType<Balance>().last;
      ledger
        ..delete('Delete', [balance.id!])
        ..setBalance('Assets:Kestrel:1234', held('2026-02-01', '137.50'), 'SGD');
      final days = [for (final b in ledger.entries.whereType<Balance>()) b.day.iso];
      expect(days, ['2026-01-01', '2026-02-01']);
    });
  });

  group('A trade is counted once', () {
    test('when only one of two files says what it cost', () {
      StatementFile release(String name, String? amount) =>
          shares(name, [row('2026-01-05', amount, 'RELEASE', trade: trade('10', 'ACME', '10'))]);
      ledger.importStatements([release('short.csv', null), release('long.csv', '-100.00')]);
      expect(heldBy('700005678', 'ACME'), '10');
    });

    test('when a person added a purchase as told, and the sale then fits', () {
      ledger.importStatements([sold]);
      expect(ledger.fileProblems.single.message, endsWith('or add the purchase yourself.'));
      ledger
        ..save('Added by hand', [
          Transaction(
            Head(Day(2026, 1, 5)),
            narration: 'Bought 10 ACME',
            postings: [
              Posting(
                'Assets:Kestrel:Shares:5678',
                number: d('10'),
                currency: 'ACME',
                cost: CostSpec(perUnit: d('10'), currency: 'USD'),
              ),
              const Posting(expensesToReview),
            ],
          ),
        ])
        ..settle();
      expect(heldBy('700005678', 'ACME'), '5');
      expect(ledger.fileProblems, isEmpty);
      expect(problems(), isEmpty);
    });
  });
}

/// In another isolate, which has its own connection like a process.
Future<void> _importElsewhere(String path, int month) => Isolate.run(() {
  final ledger = Ledger.open(path);
  try {
    ledger.importStatements([
      file('$month.csv', [
        statement([
          for (var day = 1; day <= 28; day++) row(Day(2026, month, day).iso, '-1.00', 'KOPI'),
        ]),
      ]),
    ]);
  } finally {
    ledger.close();
  }
});
