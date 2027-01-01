import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const account = 'Assets:Kestrel:1234';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Ledger another() {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    return other;
  }

  StatementImport import(List<StatementFile> files) => ledger.importStatements(files);

  List<T> all<T extends Entry>([Ledger? from]) => (from ?? ledger).entries.whereType<T>().toList();

  /// Each transaction as its day, the change to the account and its text.
  List<String> rows([Ledger? from]) => [
    for (final t in all<Transaction>(from))
      '${t.day.iso} ${t.postings.first.number} ${t.narration}',
  ];

  List<String> postings(Transaction t) => [
    for (final line in printEntry(t).split('\n').skip(1))
      if (RegExp('^ +[A-Z]').hasMatch(line)) line.trim().replaceAll(RegExp(' +'), ' '),
  ];

  List<String> problems([Ledger? from]) => [
    for (final p in (from ?? ledger).book.problems) p.message,
  ];

  final january = file('january.csv', [
    statement(
      [
        row('2026-01-05', '-12.50', 'TIFFIN CORNER'),
        row('2026-01-05', '-3.00', 'KOPI'),
        row('2026-01-05', '-3.00', 'KOPI'),
        row('2026-01-20', '900.00', 'SALARY'),
      ],
      stated: [held('2026-01-01', '100.00'), held('2026-02-01', '981.50')],
    ),
  ]);
  final february = file('february.csv', [
    statement(
      [row('2026-01-20', '900.00', 'SALARY'), row('2026-02-03', '-20.00', 'BOOKS')],
      stated: [held('2026-02-01', '981.50'), held('2026-03-01', '961.50')],
    ),
  ]);

  group('A row', () {
    test('becomes a transaction to review', () {
      final result = import([
        file('card.csv', [
          statement(ledgerAccount: 'Liabilities:Kestrel:Card', [
            row(
              '2026-01-05',
              '-13.10',
              'BOOKSHOP LONDON',
              purchased: '2026-01-03',
              reference: 'R-17',
              foreign: AmountValue(d('-8.00'), 'GBP'),
            ),
            row('2026-01-06', '50.00', 'PAYMENT'),
          ]),
        ]),
      ]);
      expect((result.files.single.added, result.files.single.alreadyThere), (2, 0));
      final [bought, paid] = all<Transaction>();
      expect((bought.flag, bought.payee, bought.narration), ('!', null, 'BOOKSHOP LONDON'));
      expect(bought.head.meta.keys, ['purchased', 'reference', 'foreign']);
      expect(postings(bought), [
        'Liabilities:Kestrel:Card:1234 -13.10 SGD',
        'Expenses:To-Review 13.10 SGD',
      ]);
      expect(postings(paid), [
        'Liabilities:Kestrel:Card:1234 50.00 SGD',
        'Income:To-Review -50.00 SGD',
      ]);
      expect(paid.head.meta, isEmpty);
    });

    test('of nothing is kept but makes no transaction', () {
      final result = import([
        file('a.csv', [
          statement([row('2026-01-05', '0.00', 'FEE WAIVED')]),
        ]),
      ]);
      expect(result.files.single.added, 1);
      expect(all<Transaction>(), isEmpty);
      expect(ledger.changes.all('record').single.fields['text'], 'FEE WAIVED');
      expect(ledger.bankAccounts.single.rows, 1);
    });

    test('without an amount is reported with its line', () {
      final result = import([
        file(
          'a.csv',
          [
            statement([row('2026-01-05', null, 'PENDING', line: 9)]),
          ],
          problems: [const Problem('unread', 'This row has no day.', source: 'a.csv', line: 4)],
        ),
      ]);
      expect(
        [for (final p in result.files.single.problems) (p.code, p.line)],
        [('unread', 4), ('row-unclear', 9)],
      );
      expect(all<Transaction>(), isEmpty);
      expect(ledger.fileProblems.single.line, 9);
    });

    test('is the same row when the bank changes its text or writes its amount another way', () {
      import([january]);
      final result = import([
        file('again.csv', [
          statement([
            row('2026-01-05', '-12.5', 'CORNER TIFFIN SINGAPORE'),
            row('2026-01-05', '-3', 'KOPI'),
          ]),
        ]),
      ]);
      expect((result.files.single.added, result.files.single.alreadyThere), (0, 2));
      expect(all<Transaction>(), hasLength(4));
      // The file that says more is used.
      expect(rows().where((r) => r.contains('CORNER')), [
        '2026-01-05 -12.5 CORNER TIFFIN SINGAPORE',
      ]);
    });

    test('is another row with another day, amount, currency, account or bank', () {
      final base = row('2026-01-05', '-3.00', 'KOPI');
      import([
        file('a.csv', [
          statement([base, row('2026-01-06', '-3.00', 'KOPI'), row('2026-01-05', '-3.01', 'KOPI')]),
          statement([base], currency: 'USD'),
          statement([base], number: '700009999'),
          statement([base], bank: 'Osprey', ledgerAccount: 'Assets:Osprey'),
        ]),
      ]);
      expect(all<Transaction>(), hasLength(6));
    });

    test('counts as often as the file that shows it most', () {
      StatementFile kopi(String name, int times) => file(name, [
        statement([for (var i = 0; i < times; i++) row('2026-01-05', '-3.00', 'KOPI $i')]),
      ]);
      final added = [
        for (final (name, times) in [('a', 2), ('b', 1), ('c', 3), ('d', 2)])
          import([kopi(name, times)]).files.single.added,
      ];
      expect(added, [2, 0, 1, 0]);
      expect(rows(), hasLength(3));
      // All from one file, so that no text appears twice because of the order in another.
      expect({for (final t in all<Transaction>()) t.narration}, {'KOPI 0', 'KOPI 1', 'KOPI 2'});
    });

    test('lists every file that shows it, with its lines', () {
      import([january, february]);
      final salary = all<Transaction>().singleWhere((t) => t.narration == 'SALARY');
      expect(
        {for (final e in ledger.evidenceFor(salary.id!)) e.fileName: e.place},
        {
          'january.csv': {'line': 5, 'endLine': 5},
          'february.csv': {'line': 2, 'endLine': 2},
        },
      );
      final evidence = ledger.evidenceFor(salary.id!).first;
      expect(utf8.decode(ledger.fileBytes(evidence.fileId)!), startsWith('The contents of'));
    });

    test('has its places on the pages of a PDF', () {
      PagePlace place(int page, String text) =>
          PagePlace(page: page, left: 0.1, top: 0.25, right: 0.9, bottom: 0.262, text: text);
      final cut = StatementRow(
        line: 40,
        endLine: 47,
        places: [place(1, '05 JAN KOPI 5.00'), place(2, 'Ref 7')],
        day: Day.parse('2026-01-05'),
        amount: d('-5.00'),
        text: 'KOPI Ref 7',
      );
      final statements = [
        Statement(
          account: january.statements.first.account,
          currency: 'SGD',
          rows: [cut],
          proof: Proof.noBalance,
        ),
      ];
      import([file('january.pdf', statements)]);
      expect(ledger.evidenceFor(all<Transaction>().single.id!).single.place, {
        'line': 40,
        'endLine': 47,
        'inPdf': [
          {
            'page': 1,
            'box': [0.1, 0.25, 0.9, 0.262],
            'text': '05 JAN KOPI 5.00',
          },
          {
            'page': 2,
            'box': [0.1, 0.25, 0.9, 0.262],
            'text': 'Ref 7',
          },
        ],
      });
    });
  });

  group('Importing', () {
    test('again saves nothing', () {
      import([january, february]);
      final before = saved(ledger);
      final result = import([february, january]);
      expect(result.batch, isNull);
      expect([for (final f in result.files) (f.added, f.alreadyThere)], [(0, 2), (0, 4)]);
      expect(ledger.settle(), isNull);
      expect(saved(ledger), before);
    });

    test('in any order, at once or one by one, gives the same', () {
      final march = file('march.csv', [
        statement([
          row('2026-03-04', '5.00', 'INTEREST'),
          row('2026-02-03', '-20.00', 'THE BOOKS'),
        ]),
        statement([row('2025-12-30', '7.00', 'GIFT')], currency: 'USD'),
      ]);
      import([january, february, march]);
      for (final order in [
        [march, february, january],
        [february, january, march],
        [january, march, february],
      ]) {
        final other = another();
        for (final file in order) {
          other.importStatements([file]);
        }
        expect(saved(other), saved(ledger));
        expect(other.exportBeancount(), ledger.exportBeancount());
      }
    });

    test('is one batch, named after the files', () {
      expect(import([january]).batch!.label, 'Imported january.csv');
      expect(import([january, february]).batch!.label, 'Imported february.csv');
      final other = another();
      expect(other.importStatements([january, february]).batch!.label, 'Imported 2 files');
      expect(other.importStatements([], label: 'Nothing').batch, isNull);
      expect(other.changes.log(), hasLength(1));
    });

    test('replaces what a file said when it is now read in another way', () {
      import([january]);
      final fixed = file('january.csv', [
        statement([row('2026-01-06', '-12.50', 'TIFFIN CORNER')]),
      ]);
      expect(import([fixed]).files.single.added, 1);
      expect(rows(), ['2026-01-06 -12.50 TIFFIN CORNER']);
      expect(import([fixed]).batch, isNull);
      final other = another()..importStatements([fixed]);
      expect(ledger.exportBeancount(), other.exportBeancount());
    });

    test('refuses names that could not be exported, and saves nothing', () {
      for (final bad in [
        statement([], ledgerAccount: 'Assets:my bank'),
        statement([], number: '12**34'),
        statement([], currency: 'sgd'),
        statement([row('2026-01-05', null, 'BUY', trade: trade('1', 'two words'))]),
      ]) {
        expect(
          () => import([
            january,
            file('bad.csv', [bad]),
          ]),
          throwsArgumentError,
        );
      }
      expect(ledger.changes.log(), isEmpty);
    });
  });

  group('Undoing an import', () {
    test('takes back what it added, and importing again restores it', () {
      import([january]);
      final before = saved(ledger), text = ledger.exportBeancount();
      final batch = import([february]).batch!;
      final after = saved(ledger);
      expect(ledger.undo(batch.id).skipped, isEmpty);
      ledger.settle();
      expect(saved(ledger), before);
      expect(ledger.exportBeancount(), text);
      expect(import([february]).files.single.added, 1);
      expect(saved(ledger), after);
    });

    test('of the only file leaves nothing', () {
      final batch = import([january]).batch!;
      ledger.undo(batch.id);
      expect(ledger.settle(), isNull);
      expect(ledger.entries, isEmpty);
      expect(ledger.bankAccounts, isEmpty);
    });

    test('keeps rows that another file still shows', () {
      final first = import([january]).batch!;
      import([february]);
      ledger.undo(first.id);
      final settled = ledger.settle();
      expect(settled?.actor, Actor.app);
      expect(rows(), ['2026-01-20 900.00 SALARY', '2026-02-03 -20.00 BOOKS']);
      expect(ledger.settle(), isNull);
      final other = another()..importStatements([february]);
      expect(ledger.exportBeancount(), other.exportBeancount());
      // Without settling first, importing the file puts everything right too.
      import([january]);
      other.importStatements([january]);
      expect(saved(ledger), saved(other));
    });

    test('can itself be undone', () {
      final batch = import([january]).batch!;
      final text = ledger.exportBeancount();
      ledger.undo(ledger.undo(batch.id).batch!.id);
      expect(ledger.settle(), isNull);
      expect(ledger.exportBeancount(), text);
    });
  });

  test('Undoing an import reports only what a person has changed since', () {
    final batch = import([january]).batch!;
    import([february]);
    ledger.settle();
    final [lunch, ...] = all<Transaction>();
    ledger.save('Edit', [edited(lunch, narration: 'Lunch')]);
    final skipped = ledger.undo(batch.id).skipped;
    expect({for (final (kind, id, _) in skipped) (kind, id)}, {('entry', lunch.id)});
  });

  group('What a person changes', () {
    Transaction salary() => all<Transaction>().firstWhere((t) => t.narration == 'SALARY');

    test('stays when another file shows the row', () {
      import([january]);
      final t = salary();
      ledger.save('Edit', [
        edited(
          t,
          flag: '*',
          postings: [
            t.postings.first,
            Posting('Income:Salary', number: d('-900.00'), currency: 'SGD'),
          ],
        ),
      ]);
      expect(import([february]).files.single.alreadyThere, 1);
      final now = ledger.entry(t.id!)! as Transaction;
      expect((now.flag, now.postings.last.account), ('*', 'Income:Salary'));
      expect(ledger.settle(), isNull);
    });

    test('and deletes stay deleted, also when all files are imported again', () {
      import([january]);
      final id = salary().id!;
      ledger.delete('Delete', [id]);
      expect(import([january]).batch, isNull);
      expect(import([february]).files.single.added, 1);
      expect(ledger.entry(id), isNull);
      expect(problems(), hasLength(2), reason: 'the bank’s balances count the row');
    });

    test('wins over a later import of the same file on another device', () {
      import([january]);
      final pay = salary(), lunch = all<Transaction>().first;
      ledger
        ..save('Edit', [edited(pay, narration: 'Pay')])
        ..delete('Delete', [lunch.id!]);
      final other = another()..importStatements([january, february]);
      exchange(ledger, other);
      ledger.settle();
      exchange(ledger, other);
      expect(other.settle(), isNull);
      for (final l in [ledger, other]) {
        expect((l.entry(pay.id!)! as Transaction).narration, 'Pay');
        expect(l.entry(lunch.id!), isNull);
      }
      expect(saved(other), saved(ledger));
    });

    test('is kept when an undo has left only part of the row', () {
      final other = another();
      StatementFile books(String text) => file('$text.csv', [
        statement([row('2026-02-03', '-20.00', text)]),
      ]);
      other.importStatements([books('BOOKS')]);
      final second = other.importStatements([books('THE BOOKS')]).batch!;
      // It hears of the other text before it hears of the row.
      ledger.receive([second]);
      final batch = import([books('BOOKS')]).batch!;
      ledger.undo(batch.id);
      final t = ledger.entries.whereType<Transaction>().single;
      ledger.save('Edit', [
        edited(t, tags: ['gift']),
      ]);
      import([books('BOOKS')]);
      expect(ledger.entries.whereType<Transaction>().single.head.tags, ['gift']);
    });

    test('is kept when the import is undone, unless that is undone first', () {
      final batch = import([january]).batch!, t = salary();
      final edit = ledger.save('Edit', [edited(t, narration: 'Pay')])!;
      expect(ledger.undo(batch.id).skipped, isNotEmpty);
      ledger.settle();
      expect(rows(), ['2026-01-20 900.00 Pay']);
      ledger
        ..undo(edit.id)
        ..settle();
      expect(rows(), isEmpty);
    });

    test('of an account’s name is followed by later imports', () {
      import([january]);
      ledger.renameAccount(account, 'Assets:Everyday');
      import([february]);
      expect(ledger.bankAccounts.single.name, 'Assets:Everyday');
      expect(ledger.exportBeancount(), isNot(contains('Assets:Kestrel')));
      expect(problems(), isEmpty);
    });

    test('of an account’s name doesn’t change which one was meant', () {
      StatementFile of(String number) => file('$number.csv', [
        statement([row('2026-01-05', '-1.00', 'KOPI')], number: number),
      ]);
      const short = 'Assets:Kestrel:3333', long = 'Assets:Kestrel:111122223333';
      final first = import([of('111122223333')]).batch!;
      final meant = ledger.idsOfAccounts({short, 'Assets:Cash'});
      expect(ledger.accountsWithIds(meant), {short, 'Assets:Cash'});
      final second = import([of('999922223333')]).batch!;
      expect(ledger.accountsWithIds(meant), {long, 'Assets:Cash'}, reason: 'both have more digits');
      ledger
        ..undo(second.id)
        ..settle();
      expect(ledger.accountsWithIds(meant), contains(short));
      ledger
        ..undo(first.id)
        ..settle();
      import([of('999922223333')]);
      expect(ledger.bankAccounts.single.name, short);
      expect(ledger.accountsWithIds(meant), isNot(contains(short)));
    });

    test('of an open stays when older files move it', () {
      import([february]);
      final open = all<Open>().singleWhere((o) => o.account == account);
      expect(open.day.iso, '2026-01-19');
      ledger.save('Edit', [
        Open(
          Head(open.day, id: open.id, meta: {'note': const TextValue('Joint')}),
          open.account,
          currencies: const ['SGD'],
        ),
      ]);
      import([january]);
      final moved = ledger.entry(open.id!)! as Open;
      expect(moved.day.iso, '2025-12-31');
      expect(moved.currencies, ['SGD']);
      expect(printEntry(moved), contains('note: "Joint"'));
    });
  });

  group('Balances', () {
    test('follow from the files, with what was there before', () {
      import([january, february]);
      expect(problems(), isEmpty);
      expect(ledger.fileProblems, isEmpty);
      expect(all<Pad>().single.day.iso, '2025-12-31');
      expect(all<Balance>().map((b) => '${b.day.iso} ${b.number}'), [
        '2026-01-01 100.00',
        '2026-02-01 981.50',
        '2026-03-01 961.50',
      ]);
      expect(
        {for (final o in all<Open>()) o.account},
        {account, openingBalances, expensesToReview, incomeToReview},
      );
      expect({for (final o in all<Open>()) o.day.iso}, {'2025-12-31'});
    });

    test('start earlier when older files arrive', () {
      import([february]);
      expect({for (final o in all<Open>()) o.day.iso}, {'2026-01-19'});
      import([january]);
      expect({for (final o in all<Open>()) o.day.iso}, {'2025-12-31'});
      expect(all<Pad>().single.day.iso, '2025-12-31');
      expect(problems(), isEmpty);
    });

    test('need no opening amount when the rows explain all of it', () {
      import([
        file('new.csv', [
          statement(
            [row('2026-01-05', '40.00', 'FIRST DEPOSIT')],
            stated: [held('2026-01-06', '40.00')],
          ),
        ]),
      ]);
      expect(all<Pad>(), isEmpty);
      expect(problems(), isEmpty);
      expect(ledger.bankAccounts.single.openingKnown, isTrue);
    });

    test('that don’t match show up, to the cent', () {
      import([
        january,
        file('march.csv', [
          statement([row('2026-02-10', '1.00', 'X')], stated: [held('2026-03-01', '982.51')]),
        ]),
      ]);
      expect(problems(), hasLength(1));
    });

    group('without a day', () {
      // From an account that held 100.00 before the first row.
      StatementFile month(
        int n,
        String undated, {
        String amount = '-10.00',
        List<StatedBalance> stated = const [],
      }) => file('month$n.csv', [
        statement(
          [
            row('2026-0$n-05', '4.00', 'A'),
            row('2026-0$n-20', amount, 'B'),
            row('2026-0$n-20', '1.00', 'C'),
          ],
          undated: undated,
          stated: stated,
        ),
      ]);
      // Each month takes 5.00 off.
      final months = [month(1, '95.00'), month(2, '90.00'), month(3, '85.00')];
      List<String> problems([Ledger? from]) => [
        for (final p in [...(from ?? ledger).book.problems, ...(from ?? ledger).fileProblems])
          p.message,
      ];
      List<String> balances([Ledger? from]) => [
        for (final b in all<Balance>(from)) '${b.day.iso} ${b.number}',
      ];

      test('give the opening balance once three files agree', () {
        import(months.take(2).toList());
        expect(ledger.bankAccounts.single.openingKnown, isFalse);
        expect(balances(), isEmpty);
        import([months.last]);
        expect(ledger.bankAccounts.single.openingKnown, isTrue);
        expect(balances(), ['2026-01-20 104.00', '2026-02-20 99.00', '2026-03-20 94.00']);
        expect(ledger.book.balances(on: Day(2026, 1, 4))[account]?['SGD'], d('100.00'));
        expect(problems(), isEmpty);
        expect(ledger.settle(), isNull);
      });

      test('are passed over when more rows came before the download', () {
        // February's was downloaded after the first row of March.
        import([month(1, '95.00'), month(2, '94.00'), month(3, '85.00'), month(4, '80.00')]);
        expect(balances(), ['2026-01-20 104.00', '2026-03-20 94.00', '2026-04-20 89.00']);
        expect(problems(), isEmpty);
      });

      test('that agree with fewer than two others are only checked', () {
        import([...months, month(4, '1.00'), month(5, '2.00'), month(6, '3.00')]);
        expect(balances(), ['2026-01-20 104.00', '2026-02-20 99.00', '2026-03-20 94.00']);
        expect(problems(), hasLength(3));
      });

      test('show a gap between two groups that each agree', () {
        // 7.00 went out in April, which no file here has.
        import([...months, month(5, '73.00'), month(6, '68.00'), month(7, '63.00')]);
        final [gap] = ledger.book.gaps;
        expect((gap.from, gap.to), (Day(2026, 3, 20), Day(2026, 5, 20)));
        expect('${gap.missing}', '-7.00');
        expect(ledger.fileProblems, isEmpty);
        expect(ledger.book.balances(on: Day(2026, 1, 4))[account]?['SGD'], d('100.00'));
      });

      test('count once for each day, however many files show it', () {
        import([
          month(1, '95.00'),
          for (final n in [1, 2, 3])
            file('again$n.csv', [
              statement([row('2026-02-20', '-5.00', 'B')], undated: '90.00'),
            ]),
        ]);
        expect(ledger.bankAccounts.single.openingKnown, isFalse);
      });

      test('give way to one with a day, from a file or a person', () {
        import([
          ...months,
          file('new.csv', [
            statement([row('2026-04-05', '1.00', 'D')], stated: [held('2026-04-05', '60.00')]),
          ]),
        ]);
        expect(balances(), ['2026-04-05 60.00']);
        final other = another()..importStatements(months);
        other.setBalance(account, held('2026-04-01', '85.00'), 'SGD');
        expect(balances(other), ['2026-04-01 85.00']);
        expect(problems(other), isEmpty);
      });

      test('show that rows are missing before a new file', () {
        // 7.00 went out in April and May, which no file here has.
        import([...months, month(6, '73.00'), month(7, '68.00')]);
        expect(ledger.bankAccounts.single.openingKnown, isTrue);
        final [problem] = ledger.fileProblems;
        expect(problem.code, BookProblem.balancesDisagree);
        expect(
          problem.message,
          'month6.csv says $account held 73.00 SGD when it was downloaded, but the rows here lead '
          'to 80.00 SGD. Rows from 2026-03-20 or later are missing: 7.00 SGD going out.',
        );
        import([
          file('gap.csv', [
            statement([row('2026-04-20', '-7.00', 'D')]),
          ]),
        ]);
        expect(problems(), isEmpty);
      });

      test('are checked against a balance that a person gives too', () {
        import([month(1, '95.00')]);
        ledger.setBalance(account, held('2026-01-01', '101.00'), 'SGD');
        expect(problems().single, contains('lead to 96.00 SGD. Rows from 2026-01-01 or later'));
        ledger.setBalance(account, held('2026-01-01', '100.00'), 'SGD');
        expect(problems(), isEmpty);
      });

      test('can be from part way through a later day', () {
        // March's was downloaded between the two rows of 20 April.
        import([...months, month(5, '75.00'), month(4, '78.50'), month(6, '70.00')]);
        final before = problems();
        final other = another()
          ..importStatements([
            month(1, '95.00'), month(2, '90.00'), month(3, '79.00'), month(4, '80.00'), //
            month(5, '75.00'),
          ]);
        expect(before.single, contains('month4.csv says'));
        expect(problems(other), isEmpty);
      });

      test('are the same in any order and on two devices, and go with an undo', () {
        import(months);
        final other = another(), third = another();
        for (final m in months.reversed) {
          other.importStatements([m]);
        }
        expect(saved(other), saved(ledger));
        third.importStatements([months.last]);
        final two = another()..importStatements(months.take(2).toList());
        exchange(third, two);
        third.settle();
        two.settle();
        exchange(third, two);
        expect(saved(third), saved(two));
        expect(saved(third), saved(ledger));
        other.undo(other.changes.log().first.id);
        other.settle();
        expect(balances(other), isEmpty);
        expect(other.bankAccounts.single.openingKnown, isFalse);
      });
    });

    test('can come from a person when no file has one', () {
      import([
        file('a.csv', [
          statement([row('2026-01-05', '-5.00', 'A'), row('2026-01-09', '-6.00', 'B')]),
        ]),
      ]);
      expect(ledger.bankAccounts.single.openingKnown, isFalse);
      expect(all<Pad>(), isEmpty);
      final batch = ledger.setBalance(account, held('2026-01-10', '89.00'), 'SGD')!;
      expect(ledger.bankAccounts.single.openingKnown, isTrue);
      expect(problems(), isEmpty);
      expect(ledger.book.balances(on: Day(2026, 1, 4))[account]?['SGD'], d('100.00'));
      expect(ledger.setBalance(account, held('2026-01-10', '89.00'), 'SGD'), isNull);
      expect(ledger.settle(), isNull);
      ledger.undo(batch.id);
      expect(ledger.settle(), isNull);
      expect(ledger.bankAccounts.single.openingKnown, isFalse);
      expect(all<Pad>(), isEmpty);
    });

    test('from a person are refused for an account no file is about', () {
      import([january]);
      expect(
        () => ledger.setBalance('Assets:Other', held('2026-01-10', '1.00'), 'SGD'),
        throwsArgumentError,
      );
      expect(
        () => ledger.setBalance(account, held('2026-01-10', '1.00'), 'dollars'),
        throwsArgumentError,
      );
    });

    test('that files disagree on are reported, with one winner everywhere', () {
      StatementFile saying(String name, String amount, [Proof proof = Proof.unproven]) =>
          file(name, [
            statement(
              [row('2026-01-05', '-5.00', 'A')],
              stated: [held('2026-02-01', amount)],
              proof: proof,
            ),
          ]);
      String winner(List<StatementFile> files) {
        final found = <String>{};
        for (final order in [files, files.reversed.toList()]) {
          final l = another(),
              results = [
                for (final f in order) l.importStatements([f]),
              ];
          expect(results.last.problems.single.code, 'balances-disagree');
          expect(l.fileProblems.single.message, results.last.problems.single.message);
          found.add('${all<Balance>(l).single.number}');
        }
        return found.single;
      }

      expect(winner([saying('a', '10.00'), saying('b', '12.00')]), '10.00');
      expect(winner([saying('a', '10.00'), saying('b', '12.00', Proof.addsUp)]), '12.00');
      expect(winner([saying('a', '10.00'), saying('b', '12.00'), saying('c', '12.0')]), '12.00');
      import([saying('a', '10.00'), saying('b', '12.00')]);
      ledger.setBalance(account, held('2026-02-01', '12.00'), 'SGD');
      expect(all<Balance>().single.number, d('12.00'));
      expect(ledger.fileProblems, isEmpty);
    });

    test('that a file’s own rows don’t reach are reported for as long as the file is held', () {
      final batch = import([
        file('a.csv', [statement([], proof: Proof.doesNotAddUp, missing: d('5.00'))]),
      ]).batch!;
      expect(ledger.fileProblems.single.message, contains('by 5.00 SGD'));
      ledger.undo(batch.id);
      expect(ledger.fileProblems, isEmpty);
    });

    test('that a file has wrong no longer matter once the ones around it fit', () {
      import([
        file('odd.csv', [
          statement(
            [row('2026-01-05', '10.00', 'A'), row('2026-01-20', '5.00', 'B')],
            proof: Proof.doesNotAddUp,
            missing: d('-5.00'),
          ),
        ]),
      ]);
      ledger.setBalance(account, held('2026-01-01', '100.00'), 'SGD');
      expect(ledger.fileProblems.single.code, 'file-does-not-add-up');
      expect(ledger.statementsThatFit, isEmpty);
      ledger.setBalance(account, held('2026-02-01', '115.00'), 'SGD');
      expect(ledger.fileProblems, isEmpty);
      expect(ledger.statementsThatFit, {ledger.changes.all('statement').single.id});
      ledger.setBalance(account, held('2026-02-01', '116.00'), 'SGD');
      expect(ledger.fileProblems.single.code, 'file-does-not-add-up');
      expect(ledger.statementsThatFit, isEmpty);
    });

    test('show between which days something is missing, once for all that follow', () {
      import([
        file('a.csv', [
          statement(
            [row('2026-01-05', '10.00', 'A'), row('2026-04-05', '1.00', 'B')],
            stated: [
              held('2026-01-01', '100.00'),
              held('2026-02-01', '110.00'),
              held('2026-03-01', '105.00'),
              held('2026-04-01', '105.00'),
              held('2026-05-01', '106.00'),
            ],
          ),
        ]),
      ]);
      expect(ledger.book.problems, hasLength(3));
      final gap = ledger.book.gaps.single;
      expect((gap.account, gap.currency), (account, 'SGD'));
      expect((gap.from?.iso, gap.to.iso, gap.missing), ('2026-02-01', '2026-03-01', d('-5.00')));
      // A person adds the row that no file had.
      ledger.save('Add', [
        Transaction(
          Head(Day(2026, 2, 10)),
          postings: [
            Posting(account, number: d('-5.00'), currency: 'SGD'),
            const Posting('Expenses:To-Review'),
          ],
        ),
      ]);
      expect(ledger.book.gaps, isEmpty);
      expect(ledger.book.problems, isEmpty);
    });
  });

  group('Rows that couldn’t be read', () {
    final broken = file(
      'broken.csv',
      [
        statement([row('2026-01-05', '-5.00', 'A')]),
      ],
      problems: [
        const Problem(
          StatementFile.unreadRow,
          '“x” isn’t a number.',
          source: 'broken.csv',
          line: 3,
        ),
        const Problem('repeated-row', 'Line 5 repeats line 4.', source: 'broken.csv', line: 5),
      ],
    );

    test('are reported for as long as the file is held, on every device', () {
      final batch = import([broken]).batch!, other = another();
      exchange(ledger, other);
      for (final l in [ledger, other]) {
        final Problem(:code, :message, :source, :line) = l.fileProblems.single;
        expect(
          (code, message, source, line),
          (StatementFile.unreadRow, '“x” isn’t a number.', 'broken.csv', 3),
        );
      }
      expect(import([broken]).batch, isNull);
      ledger.undo(batch.id);
      expect(ledger.fileProblems, isEmpty);
    });

    test('have no line if they are in a PDF', () {
      const unread = Problem(StatementFile.unreadRow, 'On page 2, “x”: What is it?');
      import([
        file(
          'a.pdf',
          [
            statement([row('2026-01-05', '-5.00', 'A')]),
          ],
          problems: [unread],
        ),
      ]);
      expect('${ledger.fileProblems.single}', 'a.pdf: On page 2, “x”: What is it?');
    });

    test('or are in units from before a share split, make the units of the account wrong', () {
      final sold = file(
        'sold.csv',
        [
          statement([
            row(
              '2026-01-05',
              '40.00',
              'Sale',
              trade: Trade(commodity: 'EXA', quantity: d('-2')),
            ),
          ]),
          statement([row('2026-01-05', '-5.00', 'A')], number: '900005678'),
        ],
        problems: [
          const Problem(StatementFile.oldUnits, 'Some units are old.', source: 'sold.csv', line: 4),
        ],
      );
      final batch = import([sold, january]).batch!;
      expect(ledger.fileProblems.map((p) => p.code), contains(StatementFile.oldUnits));
      expect(
        {for (final a in ledger.bankAccounts) a.account.number: a.hasOldUnits},
        {'700001234': true, '900005678': false},
      );
      ledger.undo(batch.id);
      import([january]);
      expect(ledger.bankAccounts.single.hasOldUnits, isFalse);
    });

    test('are forgotten once the same file can be read whole', () {
      import([broken]);
      import([
        file('broken.csv', [
          statement([row('2026-01-05', '-5.00', 'A')]),
        ]),
      ]);
      expect(ledger.fileProblems, isEmpty);
      expect(all<Transaction>(), hasLength(1));
    });
  });

  group('Accounts', () {
    BankAccountState only() => ledger.bankAccounts.single;

    test('say what the files cover', () {
      import([january, february]);
      expect((only().name, only().currency, only().rows), (account, 'SGD', 5));
      expect((only().first?.iso, only().last?.iso), ('2026-01-05', '2026-02-03'));
      expect(only().account.number, '700001234');
    });

    test('can hold several currencies', () {
      import([
        file('a.csv', [
          statement([row('2026-01-05', '5.00', 'A')], stated: [held('2026-01-05', '1.00')]),
          statement([row('2026-01-03', '6.00', 'B')], currency: 'USD'),
        ]),
      ]);
      expect(
        [for (final a in ledger.bankAccounts) (a.name, a.currency, a.openingKnown)],
        [(account, 'SGD', true), (account, 'USD', false)],
      );
      expect(all<Open>().where((o) => o.account == account).single.day.iso, '2026-01-02');
      expect(problems(), isEmpty);
    });

    test('are named after the last four characters, all of them, or none', () {
      String nameOf(String number) {
        final l = another()
          ..importStatements([
            file('a.csv', [
              statement([row('2026-01-05', '5.00', 'A')], number: number),
            ]),
          ]);
        return l.bankAccounts.single.name;
      }

      expect(nameOf('88ab12x'), 'Assets:Kestrel:B12X');
      expect(nameOf('88'), 'Assets:Kestrel:88');
      expect(nameOf(''), 'Assets:Kestrel');
    });

    test('that end alike are told apart, whichever comes first', () {
      final one = file('one.csv', [
        statement([row('2026-01-05', '5.00', 'A')], number: '111234'),
      ]);
      final two = file('two.csv', [
        statement([row('2026-01-05', '5.00', 'A')], number: '221234'),
      ]);
      import([one]);
      import([two]);
      expect(
        [for (final a in ledger.bankAccounts) a.name],
        ['Assets:Kestrel:111234', 'Assets:Kestrel:221234'],
      );
      final other = another()
        ..importStatements([two])
        ..importStatements([one]);
      expect(saved(other), saved(ledger));
      expect(problems(), isEmpty);
    });

    test('keep a name that somebody wrote entries for when another one ends alike', () {
      StatementFile ending(String number, String stated) => file('$number.csv', [
        statement(const [], number: number, stated: [held('2026-01-31', stated)]),
      ]);
      ledger.save('Typed', [
        Open(Head(Day(2026, 1, 1)), account),
        Open(Head(Day(2026, 1, 1)), 'Income:Gifts'),
        Transaction(
          Head(Day(2026, 1, 5)),
          postings: [
            Posting(account, number: d('5.00'), currency: 'SGD'),
            const Posting('Income:Gifts'),
          ],
        ),
      ]);
      import([ending('111234', '5.00')]);
      List<String> names() => [for (final a in ledger.bankAccounts) a.name];
      expect(names(), ['Assets:Kestrel:1234']);

      final batch = import([ending('221234', '80.00')]).batch!;
      expect(names(), ['Assets:Kestrel:1234', 'Assets:Kestrel:221234']);
      expect(problems(), isEmpty);
      expect(all<Pad>().single.account, 'Assets:Kestrel:221234');
      final other = another()..receive(ledger.changes.since(const {}));
      expect([for (final a in other.bankAccounts) a.name], names());

      ledger.undo(batch.id);
      ledger.settle();
      expect(names(), ['Assets:Kestrel:1234']);
      expect(all<Pad>(), isEmpty);
    });
  });

  group('A trade', () {
    StatementFile trades(List<StatementRow> rows, [String name = 'trades.csv']) =>
        file(name, [statement(rows, ledgerAccount: 'Assets:Kestrel:Shares', number: '')]);
    const shares = 'Assets:Kestrel:Shares';

    test('alone makes an account without a balance to give', () {
      final bought = row('2026-01-05', '-50.00', 'BUY', trade: trade('10', 'ACME', '5.00'));
      final paid = row('2026-01-06', '1.00', 'DIVIDEND');
      for (final (rows, onlyTrades) in [
        ([bought], true),
        ([bought, paid], false),
        ([paid], false),
        (<StatementRow>[], false),
      ]) {
        final l = another()
          ..importStatements([
            file('a.csv', [statement(rows)]),
          ]);
        expect(l.bankAccounts.single.onlyTrades, onlyTrades);
      }
    });

    test('brings units in at cost, with the difference on its own line', () {
      import([
        trades([row('2026-01-05', '-201.50', 'BUY', trade: trade('10', 'ACME', '20'))]),
      ]);
      expect(postings(all<Transaction>().single), [
        '$shares 10 ACME {20 SGD}',
        'Income:To-Review -201.50 SGD',
        'Expenses:Fees 1.50 SGD',
      ]);
      expect(all<Open>().singleWhere((o) => o.account == shares).booking, 'FIFO');
      expect(problems(), isEmpty);
    });

    test('uses what the file gives when the price or the money is missing', () {
      import([
        trades([
          row('2026-01-05', '-200.00', 'BUY', trade: trade('3', 'ACME')),
          row('2026-01-06', null, 'BUY', trade: trade('2', 'ACME', '70')),
        ]),
      ]);
      final [noPrice, noMoney] = all<Transaction>();
      expect(postings(noPrice), ['$shares 3 ACME {{200.00 SGD}}', 'Income:To-Review -200.00 SGD']);
      expect(postings(noMoney), ['$shares 2 ACME {70 SGD}', 'Income:To-Review -140 SGD']);
      expect(problems(), isEmpty);
    });

    test('is paid from its own account if the file says so', () {
      final result = import([
        file('a.csv', [
          statement([
            row('2026-01-05', '-200.00', 'BUY', trade: trade('10', 'ACME', '20', true)),
            row('2026-01-07', '250.00', 'SELL', trade: trade('-10', 'ACME', '25', true)),
            // More than there is, but the money came all the same.
            row('2026-01-08', '30.00', 'SELL', trade: trade('-1', 'ACME', '30', true)),
          ]),
        ]),
      ]);
      expect(
        [for (final entry in all<Transaction>()) postings(entry)],
        [
          ['Assets:Kestrel:1234 10 ACME {20 SGD}', 'Assets:Kestrel:1234 -200.00 SGD'],
          [
            'Assets:Kestrel:1234 -10 ACME {SGD} @ 25 SGD',
            'Assets:Kestrel:1234 250.00 SGD',
            capitalGains,
          ],
          ['Assets:Kestrel:1234 30.00 SGD', 'Income:To-Review -30.00 SGD'],
        ],
      );
      // Nothing is left to say about the first two.
      expect(all<Transaction>().map((entry) => entry.flag), ['*', '*', '!']);
      expect([for (final p in result.files.single.problems) p.code], ['sale-without-purchase']);
      expect(ledger.bankAccounts.single.onlyTrades, isFalse);
      // Nobody is asked what the money of a trade was for.
      expect(ledger.questions, hasLength(1));
      expect(ledger.book.balances()['Assets:Kestrel:1234']?['SGD'], d('80.00'));
    });

    test('sells the oldest units first, with the gain as income', () {
      import([
        trades([
          row('2026-01-05', '-200.00', 'BUY', trade: trade('10', 'ACME', '20')),
          row('2026-01-06', '-300.00', 'BUY', trade: trade('10', 'ACME', '30')),
          row('2026-01-07', '600.00', 'SELL', trade: trade('-15', 'ACME', '40')),
        ]),
      ]);
      expect(problems(), isEmpty);
      final balances = ledger.book.balances();
      expect(balances[shares]?['ACME'], d('5'));
      // Sold for 600, bought for 200 and 150.
      expect(balances[expensesToReview]?['SGD'], d('600.00'));
      expect(balances[incomeToReview]?['SGD'], d('-500.00'));
      expect(balances[capitalGains]?['SGD'], d('-250.00'));
    });

    test('that comes to a little more than the money has the difference with the fees', () {
      import([
        file('a.csv', [
          statement([
            row('2026-01-05', '-10.00', 'BUY', trade: trade('3', 'ACME', '3.333', true)),
            row('2026-01-06', '-10.00', 'BUY', trade: trade('3', 'ACME', '3.34', true)),
            // Too much for that, such as a price in cents.
            row('2026-01-07', '-10.00', 'BUY', trade: trade('3', 'ACME', '333.40', true)),
          ]),
        ]),
      ]);
      expect(
        [for (final entry in all<Transaction>()) postings(entry).skip(2).toList()],
        [
          // Less than a cent.
          isEmpty,
          ['Expenses:Fees -0.02 SGD'],
          ['Income:To-Review -990.20 SGD'],
        ],
      );
      expect([
        for (final dealing in Investments.of(ledger.book).positions.single.dealings) dealing.kind,
      ], everyElement(DealingKind.bought));
      expect(problems(), isEmpty);
    });

    Trade given(String quantity, String price, GivenBy? by) =>
        Trade(commodity: 'ACME', quantity: d(quantity), price: d(price), givenBy: by);

    /// One file, as a version reads it that knows who gave units, or one that doesn't.
    StatementFile releases(GivenBy? by) =>
        trades([row('2026-01-05', null, 'RELEASE', trade: given('10', '20', by))]);

    test('of units that nobody paid for says what income they were', () {
      final files = [
        trades([
          row('2026-01-05', null, 'RELEASE', trade: given('10', '20', GivenBy.employer)),
          row('2026-01-06', null, 'DIVIDEND', trade: given('1', '21', GivenBy.dividend)),
        ]),
      ];
      import(files);
      expect(
        [for (final entry in all<Transaction>()) postings(entry)],
        [
          ['$shares 10 ACME {20 SGD}', 'Income:Vested-Shares -200 SGD'],
          ['$shares 1 ACME {21 SGD}', 'Income:Dividends -21 SGD'],
        ],
      );
      final position = Investments.of(ledger.book).positions.single;
      expect(position.dealings.map((dealing) => dealing.kind), [
        DealingKind.received,
        DealingKind.received,
      ]);
      expect(position.dividends.single.amount, d('21'));
      expect(problems(), isEmpty);
      // Another device has the same from the same files.
      final other = another()..receive(ledger.changes.since(const {}));
      expect(other.settle(), isNull);
    });

    test('can be said to be income by a person, and stays so when its file is read anew', () {
      import([releases(null)]);
      final entry = all<Transaction>().single;
      expect(postings(entry).last, 'Income:To-Review -200 SGD');
      expect(ledger.questions, isEmpty);
      expect(
        () => ledger.categorise({entry.id!: 'Expenses:Food'}),
        throwsA(
          isA<ArgumentError>().having((e) => e.message, 'message', contains('some kind of income')),
        ),
      );

      ledger.categorise({entry.id!: 'Income:Salary'});
      final said = all<Transaction>().single;
      expect(postings(said), ['$shares 10 ACME {20 SGD}', 'Income:Salary -200 SGD']);
      expect(said.flag, '*');
      expect(problems(), isEmpty);

      import([releases(GivenBy.employer)]);
      expect(postings(all<Transaction>().single).last, 'Income:Salary -200 SGD');
    });

    test('is sorted as soon as its file is read anew, if nobody said anything', () {
      import([releases(null)]);
      import([releases(GivenBy.employer)]);
      expect(postings(all<Transaction>().single).last, 'Income:Vested-Shares -200 SGD');
      expect(problems(), isEmpty);
    });

    test('can sell what came in on the same day, in any order in the file', () {
      import([
        trades([
          row('2026-01-07', '600.00', 'SELL', trade: trade('-15', 'ACME', '40')),
          row('2026-01-07', '-450.00', 'BUY', trade: trade('15', 'ACME', '30')),
        ]),
      ]);
      expect(all<Transaction>(), hasLength(2));
      expect(ledger.fileProblems, isEmpty);
      expect(problems(), isEmpty);
    });

    test('that can’t be worked out is kept and reported', () {
      final result = import([
        trades([
          row('2026-01-05', null, 'BUY', trade: trade('10', 'ACME')),
          row('2026-01-06', '50.00', 'BUY', trade: trade('10', 'ACME', '5')),
          row('2026-01-07', '50.00', 'SELL', trade: trade('-10', 'ACME', '5')),
          row('2026-01-08', '0.00', 'NOTE', trade: trade('0', 'ACME')),
        ]),
      ]);
      expect(
        [for (final p in result.files.single.problems) (p.code, p.line)],
        [('trade-unclear', 2), ('trade-unclear', 3), ('sale-without-purchase', 4)],
      );
      expect(all<Transaction>(), isEmpty);
      expect(ledger.changes.all('record'), hasLength(4));
      expect(problems(), isEmpty);
    });

    test('sold on the day it was bought finds a purchase that a person adds later', () {
      import([
        trades([row('2026-01-07', '50.00', 'SELL', trade: trade('-10', 'ACME', '5'))]),
      ]);
      expect(ledger.fileProblems.single.code, 'sale-without-purchase');
      ledger.save('Bought', [
        Transaction(
          Head(Day(2026, 1, 7)),
          postings: [
            Posting(
              shares,
              number: d('10'),
              currency: 'ACME',
              cost: CostSpec(perUnit: d('3'), currency: 'SGD'),
            ),
            Posting(incomeToReview, number: d('-30'), currency: 'SGD'),
          ],
        ),
      ]);
      ledger.settle();
      expect(ledger.fileProblems, isEmpty);
      expect(all<Transaction>(), hasLength(2));
      expect(ledger.book.balances()[shares]?['ACME'] ?? Decimal.zero, Decimal.zero);
      expect(problems(), isEmpty);
    });

    test('that cost more to sell than it brought in is left to a person', () {
      final result = import([
        trades([
          row('2026-01-05', '-30.00', 'BUY', trade: trade('10', 'ACME', '3')),
          row('2026-01-07', '-1.50', 'SELL', trade: trade('-10', 'ACME', '0.05')),
        ]),
      ]);
      expect(
        [for (final p in result.files.single.problems) (p.code, p.line)],
        [('trade-unclear', 3)],
      );
      expect(all<Transaction>(), hasLength(1));
    });

    test('sold before its purchase was imported is added when older files arrive', () {
      import([
        trades([row('2026-01-07', '50.00', 'SELL', trade: trade('-10', 'ACME', '5'))]),
      ]);
      expect(ledger.fileProblems.single.code, 'sale-without-purchase');
      import([
        trades([row('2025-01-07', '-30.00', 'BUY', trade: trade('10', 'ACME', '3'))], 'older.csv'),
      ]);
      expect(ledger.fileProblems, isEmpty);
      expect(all<Transaction>(), hasLength(2));
      expect(ledger.book.balances()[shares]?['ACME'] ?? Decimal.zero, Decimal.zero);
      expect(problems(), isEmpty);
    });

    test('is another row with other units', () {
      import([
        trades([
          row('2026-01-05', '-30.00', 'BUY', trade: trade('10', 'ACME', '3')),
          row('2026-01-05', '-30.00', 'BUY', trade: trade('15', 'ACME', '2')),
          row('2026-01-05', '-30.00', 'BUY', trade: trade('10', 'BRIO', '3')),
        ]),
      ]);
      expect(all<Transaction>(), hasLength(3));
    });
  });

  group('Files that give trades different prices', () {
    /// Units that came in on the first days of the year, each day more of them, at [prices].
    StatementFile report(String name, List<String?> prices, {List<String?>? money}) => file(name, [
      statement(ledgerAccount: 'Assets:Kestrel:Shares', number: '', currency: 'USD', [
        for (final (i, price) in prices.indexed)
          row('2026-01-0${i + 1}', money?[i], 'RELEASE', trade: trade('${i + 1}', 'ACME', price)),
      ]),
    ]);
    List<String> costs(Ledger of) => [
      for (final t in all<Transaction>(of)) '${t.postings.first.cost!.perUnit}',
    ];

    /// What a ledger makes of [files], whichever comes first.
    Ledger holding(List<StatementFile> files) {
      final ledgers = [
        another()..importStatements(files),
        for (final order in [files, files.reversed])
          order.fold(another(), (l, f) => l..importStatements([f])),
      ];
      expect({for (final l in ledgers) (costs(l)..sort()).join(' ')}, hasLength(1));
      expect({for (final l in ledgers) l.fileProblems.map((p) => p.message).join()}, hasLength(1));
      return ledgers.first;
    }

    test('are reported once, and undoing the wrong one brings the costs back', () {
      final right = report('right.csv', ['10.00', '20.50', '30.10']);
      final wrong = report('wrong.csv', ['13.000', '26.650', '39.130']);
      final again = report('again.csv', ['10.00', '20.50', '30.10']);
      import([right]);
      final before = saved(ledger);
      final result = import([wrong]);
      expect(result.problems.single.code, 'trades-disagree');
      expect(result.problems.single.message, ledger.fileProblems.single.message);
      expect(
        ledger.fileProblems.single.message,
        allOf(
          matches(
            '^(right.csv and wrong|wrong.csv and right).csv give different prices for 3 trades',
          ),
          contains(' USD for 1 ACME on 2026-01-01, for example. What the first file says is used.'),
          contains('undo its import'),
        ),
      );

      // Another file settles which price is used, and adds no problem of its own.
      import([again]);
      expect(costs(ledger), ['10.00', '20.50', '30.10']);
      expect(
        ledger.fileProblems.single.message,
        matches('^(right|again).csv and wrong.csv give different prices for 3 trades: 10.00 and '),
      );

      for (final id in [
        result.batch!.id,
        ledger.changes.log().firstWhere((b) => b.label.contains('again')).id,
      ]) {
        ledger.undo(id);
      }
      ledger.settle();
      expect(ledger.fileProblems, isEmpty);
      expect(saved(ledger), before);
    });

    test('count by how many files say the same, and in a tie one file counts for all', () {
      final low = report('low.csv', ['10', '20.5', '30.123']);
      final high = report('high.csv', ['13.00', '26.7', '39.2']);
      final mixed = holding([low, high]);
      final used = costs(mixed).first == '10' ? low : high;
      expect(costs(mixed), [
        for (final StatementRow(:trade) in used.statements.single.rows) '${trade!.price}',
      ]);
      expect(
        mixed.fileProblems.single.message,
        startsWith('${used.name} and ${(used == low ? high : low).name} give different prices'),
      );

      for (final (most, one) in [(low, high), (high, low)]) {
        final second = file('second.csv', most.statements);
        final l = holding([most, one, second]);
        expect(costs(l), [
          for (final StatementRow(:trade) in most.statements.single.rows) '${trade!.price}',
        ]);
        expect(l.fileProblems.single.message, contains(' and ${one.name} give '));
      }

      // One that others say is wrong about a trade isn't believed about the next either.
      for (final [wrong, right, short] in [
        ['a.csv', 'b.csv', 'c.csv'],
        ['b.csv', 'a.csv', 'c.csv'],
        ['c.csv', 'b.csv', 'a.csv'],
        ['b.csv', 'c.csv', 'a.csv'],
      ]) {
        final l = holding([
          report(wrong, ['13', '26.7']),
          report(right, ['10', '20.5']),
          report(short, ['10']),
        ]);
        expect(costs(l), ['10', '20.5']);
      }

      // Two files that only cover some of the days each, and one more vote for the first price.
      final parts = holding([
        high,
        report('first.csv', ['10']),
        report('more.csv', ['10']),
        file('last.csv', [
          statement(
            low.statements.single.rows.skip(1).toList(),
            ledgerAccount: 'Assets:Kestrel:Shares',
            number: '',
            currency: 'USD',
          ),
        ]),
      ]);
      expect(costs(parts), ['10', '20.5', '30.123']);
      expect(
        [for (final p in parts.fileProblems) p.message],
        [
          matches('^(first|more).csv and high.csv give different prices for a trade: 10 and 13.00'),
          startsWith('last.csv and high.csv give different prices for 2 trades'),
        ],
      );
    });

    test('agree if one rounds, or gives no price or no money', () {
      final l = holding([
        report('a.csv', ['10.1', null, '7.00', '5'], money: [null, '-40.00', null, '-20.00']),
        report('b.csv', ['10.125', '20.00', '7', '5'], money: ['-10.13', null, null, '-20']),
        report('c.csv', ['10.12', '20', '7.0', null]),
        report('d.csv', ['10.1', '20', '7.0', null]),
      ]);
      expect(l.fileProblems, isEmpty);
      expect(postings(all<Transaction>(l).first), [
        'Assets:Kestrel:Shares 1 ACME {10.125 USD}',
        'Income:To-Review -10.13 USD',
      ]);
      expect(
        holding([
          report('a.csv', ['10.1']),
          report('b.csv', ['10.16']),
        ]).fileProblems.single.message,
        contains(': 10.'),
      );
    });

    test('can differ in the money too', () {
      final l = holding([
        report('a.csv', ['10.00'], money: ['-10.00']),
        report('b.csv', ['10.00'], money: ['-11.50']),
      ]);
      expect(l.fileProblems.single.message, contains('give different amounts for a trade: -1'));
    });

    test('aren’t those with two trades of the same units on one day', () {
      StatementFile two(String name, List<String> prices, {String text = 'BUY'}) => file(name, [
        statement([
          for (final price in prices)
            row('2026-01-05', null, text, trade: trade('10', 'ACME', price)),
        ]),
      ]);
      final l = holding([
        two('a.csv', ['20.00', '21.00']),
        two('b.csv', ['21.00', '20.00']),
        two('c.csv', ['21.0', '20.00'], text: 'BOUGHT'),
        two('d.csv', ['21.00'], text: 'BOUGHT'),
      ]);
      expect(l.fileProblems, isEmpty);
      expect((costs(l)..sort()).map(d), [d('20'), d('21')]);

      // Nor are they taken for those of a wrong file, which says more than the others.
      for (final names in [
        ['a.csv', 'b.csv', 'wrong.csv'],
        ['b.csv', 'wrong.csv', 'a.csv'],
        ['wrong.csv', 'a.csv', 'b.csv'],
      ]) {
        final l = holding([
          two(names[0], ['20.00', '21.00']),
          two(names[1], ['21.00', '20.00']),
          two(names[2], ['26.000', '27.300']),
        ]);
        expect((costs(l)..sort()).map(d), [d('20'), d('21')]);
        expect(l.fileProblems.single.message, contains(' and ${names[2]} give different prices'));
      }
    });
  });

  group('A Beancount export', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('bank_files'));
    tearDown(() => folder.deleteSync(recursive: true));

    String write(String text) =>
        (File('${folder.path}/export.beancount')..writeAsStringSync(text)).path;

    test('of an older version, which left more of a trade to a person, has it sorted here', () {
      final files = [
        file('a.csv', [
          statement([
            row('2026-01-05', '-201.50', 'BUY', trade: trade('10', 'ACME', '20', true)),
            row('2026-01-07', '248.00', 'SELL', trade: trade('-10', 'ACME', '25', true)),
          ]),
        ]),
      ];
      import(files);
      final now = [for (final entry in all<Transaction>()) postings(entry)];
      expect(now.last, contains('Expenses:Fees 2.00 SGD'));
      // It left the fees and the gain to a person.
      final old = ledger
          .exportBeancount()
          .replaceAll(
            RegExp(r'^\S+ open (Expenses:Fees|Income:Capital-Gains)\n(  .*\n)*', multiLine: true),
            '',
          )
          .replaceAll(tradeFees, expensesToReview)
          .replaceAll(capitalGains, incomeToReview)
          .replaceAll(' * "', ' ! "');
      expect(old, contains(' ! '));
      for (final isFirst in [true, false]) {
        final other = another();
        if (isFirst) other.importStatements(files);
        other.importBeancount(write(old));
        if (!isFirst) other.importStatements(files);
        expect(
          [for (final entry in other.entries.whereType<Transaction>()) postings(entry)],
          now,
          reason: '$isFirst',
        );
        expect(other.book.problems, isEmpty);
      }
    });

    test('read back changes nothing', () {
      import([january, february]);
      final result = ledger.importBeancount(write(ledger.exportBeancount()));
      expect((result.added, result.changed), (0, 0));
      expect(ledger.settle(), isNull);
    });

    test('leaves nothing when its import is undone in a ledger without bank files', () {
      import([january]);
      final path = write(ledger.exportBeancount());
      final other = another();
      final Batch(:id) = other.importBeancount(path).batch!;
      other.undo(id);
      other.settle();
      expect(other.entries, isEmpty);
    });

    test('that a person edited keeps their edits through later imports', () {
      import([january]);
      ledger.importBeancount(write(ledger.exportBeancount().replaceAll('"SALARY"', '"Pay"')));
      expect(ledger.settle(), isNull);
      import([february]);
      expect(rows(), contains('2026-01-20 900.00 Pay'));
      expect(rows(), hasLength(5));
    });

    test('takes in the files it came from without adding their rows again', () {
      import([january]);
      final other = another()
        ..importBeancount(write(ledger.exportBeancount().replaceAll('"SALARY"', '"Pay"')));
      final result = other.importStatements([january, february]);
      expect(result.files.first.added, 4, reason: 'no bank file had shown them there');
      import([february]);
      expect(rows(other), [for (final r in rows()) r.replaceAll('SALARY', 'Pay')]);
      expect(problems(other), isEmpty);
      expect(other.settle(), isNull);
      final salary = all<Transaction>(other).singleWhere((t) => t.narration == 'Pay');
      expect(
        {for (final e in other.evidenceFor(salary.id!)) e.fileName},
        {'export.beancount', 'january.csv', 'february.csv'},
      );
    });
  });

  test('four times as many files take about four times as long, and are quickly checked again', () {
    List<StatementFile> files(int count) => [
      for (var n = 0; n < count; n++)
        file('$n.csv', [
          statement(
            [
              for (var i = 0; i < 35; i++)
                row(
                  Day(2023, 1, 1).addDays(n ~/ 20 * 60 + i * 2).iso,
                  '${(i * 37 + n) % 90 - 60}.${10 + i}',
                  'SHOP $i BRANCH ${n * i}',
                ),
            ],
            number: '9000${1000 + n % 20}',
            stated: [held(Day(2023, 1, 1).addDays(n ~/ 20 * 60).iso, '100.00')],
          ),
        ]),
    ];
    (Duration, Duration) timed(int count) {
      final into = another(), all = files(count), watch = Stopwatch()..start();
      final first = into.importStatements(all);
      final importing = watch.elapsed;
      watch.reset();
      final second = into.importStatements(all);
      expect(first.files.fold(0, (sum, file) => sum + file.added), count * 35);
      expect(second.batch, isNull);
      expect(second.files.fold(0, (sum, file) => sum + file.alreadyThere), count * 35);
      return (importing, watch.elapsed);
    }

    // The first run is slower, and so might any other be on a busy computer.
    final runs = [for (var i = 0; i < 3; i++) (timed(65), timed(260))];
    Duration best(Iterable<Duration> times) => times.reduce((a, b) => a < b ? a : b);
    final importing = best(runs.map((run) => run.$2.$1));
    expect(importing, lessThan(best(runs.map((run) => run.$1.$1)) * 10));
    expect(best(runs.map((run) => run.$2.$2)), lessThan(importing));
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('Two devices', () {
    test('that import the same files agree, and either undo leaves the other import', () {
      final other = another()..importStatements([january]);
      final batch = import([january]).batch!;
      exchange(ledger, other);
      expect(ledger.settle(), isNull);
      expect(ledger.exportBeancount(), other.exportBeancount());
      expect(all<Transaction>(), hasLength(4));
      ledger
        ..undo(batch.id)
        ..settle();
      expect(all<Transaction>(), hasLength(4));
      expect(ledger.evidenceFor(all<Transaction>().first.id!), hasLength(1));
      exchange(ledger, other);
      expect(other.settle(), isNull);
      expect(saved(other), saved(ledger));
    });

    test('with different files agree once both settle', () {
      final other = another()..importStatements([january]);
      import([february]);
      exchange(ledger, other);
      ledger.settle();
      other.settle();
      expect(other.exportBeancount(), ledger.exportBeancount());
      final both = another()..importStatements([january, february]);
      expect(ledger.exportBeancount(), both.exportBeancount());
      expect(problems(), isEmpty);
    });

    test('get each other’s rows but not each other’s bytes', () {
      import([january]);
      final other = another();
      exchange(ledger, other);
      final id = ledger.changes.all('file').single.id;
      expect(other.fileBytes(id), isNull);
      expect(other.importStatements([january]).batch, isNull);
      expect(other.fileBytes(id), january.bytes);

      // Without the file itself, if another device sends its bytes.
      final third = another();
      expect(third.keepFile(id, january.bytes), isFalse);
      exchange(ledger, third);
      expect(third.keepFile(id, february.bytes), isFalse);
      expect(third.fileBytes(id), isNull);
      expect(third.keepFile(id, january.bytes), isTrue);
      expect(third.keepFile(id, january.bytes), isTrue);
      expect(third.fileBytes(id), january.bytes);
    });
  });
}
