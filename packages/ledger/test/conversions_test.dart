/// Money that was changed from one currency to another, as two rows of a bank.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const wren = 'Assets:Wren', osprey = 'Assets:Osprey:Savings:9876';

/// What the bank has for one currency of an account that holds several.
StatementFile wrenFile(String currency, List<StatementRow> rows) => file('wren-$currency.csv', [
  statement(rows, bank: 'Wren', number: '', ledgerAccount: wren, currency: currency),
]);

StatementFile ospreyFile(List<StatementRow> rows, {String currency = 'SGD'}) => file('osprey.csv', [
  statement(
    rows,
    bank: 'Osprey',
    number: '55009876',
    ledgerAccount: 'Assets:Osprey:Savings',
    currency: currency,
  ),
]);

AmountValue amount(String number, String currency) => AmountValue(d(number), currency);

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Ledger another() {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    return other;
  }

  /// The postings of every transaction, by day and as they are exported.
  List<String> lines([Ledger? from]) => [
    for (final t in (from ?? ledger).entries.whereType<Transaction>())
      [
        '${t.day.iso.substring(8)} ${t.flag} ${t.narration}',
        for (final line in printEntry(t).split('\n').skip(1))
          if (RegExp('^ +[A-Z]').hasMatch(line)) line.trim().replaceAll(RegExp(' +'), ' '),
      ].join(' | '),
  ];
  String idOf(String text, [Ledger? from]) =>
      (from ?? ledger).entries.whereType<Transaction>().singleWhere((t) => t.narration == text).id!;

  /// The pairs and what is asked, as texts.
  List<String> found([Ledger? from]) {
    final l = from ?? ledger;
    String text(String id) => (l.entry(id)! as Transaction).narration!;
    return [
      for (final Transfer(from: a, :to, :reason) in l.transfers)
        '${text(a)} became ${text(to)}: ${reason.name}',
      for (final MatchQuestion(:about, :candidates) in l.matchQuestions)
        '${text(about)}? ${candidates.map(text).join(', ')}',
    ];
  }

  /// Nothing is left to settle, every transaction balances, and nothing is on its way.
  void isInOrder([Ledger? of]) {
    final l = of ?? ledger;
    expect(l.settle(), isNull);
    expect(l.book.problems.map((p) => '$p'), isEmpty);
    expect(l.book.balances()[inTransit], isNull);
  }

  /// [found] once all of [files] are here, whichever comes first.
  List<String> findsIn(List<StatementFile> files) {
    final orders = [
      [files],
      for (final order in [files, files.reversed])
        [
          for (final f in order) [f],
        ],
    ];
    final results = {
      for (final order in orders)
        found(
          order.fold<Ledger>(another(), (l, some) {
            l.importStatements(some);
            isInOrder(l);
            return l;
          }),
        ).join('; '),
    };
    return results.single.split('; ');
  }

  final dollars = wrenFile('SGD', [
    row('2026-03-02', '-50.00', 'Changed', reference: 'FX-1', foreign: amount('37', 'USD')),
    row('2026-03-02', '-0.20', 'Fee', reference: 'FX-1'),
  ]);
  final usDollars = wrenFile('USD', [
    row('2026-03-02', '37.00', 'Got', reference: 'FX-1'),
    row('2026-03-04', '-5.00', 'Lunch'),
  ]);
  const paired = [
    '02 * Changed | $wren -50.00 SGD | $inTransit 37.00 USD @@ 50.00 SGD',
    '02 ! Fee | $wren -0.20 SGD | $expensesToReview 0.20 SGD',
    '02 * Got | $wren 37.00 USD | $inTransit -37.00 USD',
    '04 ! Lunch | $wren -5.00 USD | $expensesToReview 5.00 USD',
  ];
  const apart = [
    '02 ! Changed | $wren -50.00 SGD | $expensesToReview 50.00 SGD',
    '02 ! Fee | $wren -0.20 SGD | $expensesToReview 0.20 SGD',
    '02 ! Got | $wren 37.00 USD | $incomeToReview -37.00 USD',
    '04 ! Lunch | $wren -5.00 USD | $expensesToReview 5.00 USD',
  ];
  Matcher has(List<String> expected) => unorderedEquals(expected);

  group('Money that was changed', () {
    test('is a transfer in one account, with the price on the side that paid', () {
      for (final order in [
        [dollars, usDollars],
        [usDollars, dollars],
      ]) {
        final l = another()..importStatements([order.first]);
        expect(l.transfers, isEmpty);
        final second = l.importStatements([order.last]).batch!;
        expect(lines(l), has(paired));
        final sides = [
          for (final t in ['Changed', 'Got']) l.entry(idOf(t, l))! as Transaction,
        ];
        expect({for (final t in sides) t.head.links.single}, hasLength(1));
        isInOrder(l);
        expect(l.book.balances()[wren], {'SGD': d('-50.20'), 'USD': d('32.00')});

        l
          ..undo(second.id)
          ..settle();
        expect(l.transfers, isEmpty);
        expect(lines(l).join(), isNot(contains(inTransit)));
        l
          ..undo(l.changes.log().firstWhere((b) => b.actor != Actor.app).id)
          ..settle();
        expect(lines(l), has(paired));
      }
    });

    test('is known by a reference of the bank, or by the exact amount', () {
      StatementRow out({String? reference, AmountValue? foreign}) =>
          row('2026-03-02', '-50.00', 'Out', reference: reference, foreign: foreign);
      StatementRow back(String day, {String? reference, AmountValue? foreign}) =>
          row(day, '37.00', 'Back', reference: reference, foreign: foreign);
      for (final (a, b, expected) in [
        (out(reference: 'FX-1'), back('2026-03-02', reference: 'FX-1'), 'reference'),
        (out(foreign: amount('-37', 'USD')), back('2026-03-05'), 'amount'),
        (out(), back('2026-03-01', foreign: amount('50.00', 'SGD')), 'amount'),
        (out(reference: 'X-1', foreign: amount('37', 'USD')), back('2026-03-02'), 'amount'),
        // Too far apart, or it became something else.
        (out(reference: 'FX-1'), back('2026-03-06', reference: 'FX-1'), null),
        (out(foreign: amount('37', 'EUR')), back('2026-03-02'), null),
        (out(foreign: amount('21', 'USD')), back('2026-03-02'), null),
        (
          out(reference: 'A1', foreign: amount('37', 'EUR')),
          back('2026-03-02', reference: 'A1'),
          null,
        ),
      ]) {
        expect(
          findsIn([
            wrenFile('SGD', [a]),
            wrenFile('USD', [b]),
          ]),
          [if (expected == null) '' else 'Out became Back: $expected'],
        );
      }
    });

    test('can go to another account', () {
      final sent = row('2026-03-02', '-50.00', 'Sent', foreign: amount('37.00', 'USD'));
      final got = row('2026-03-04', '37.00', 'Got', reference: 'IN-7');
      ledger.importStatements([
        ospreyFile([sent]),
        wrenFile('USD', [got]),
      ]);
      expect(found(), ['Sent became Got: amount']);
      expect(lines().first, contains('$osprey -50.00 SGD | $inTransit 37.00 USD @@ 50.00 SGD'));
      expect(ledger.book.balances(on: Day(2026, 3, 3))[inTransit], {'USD': d('37.00')});
      isInOrder();

      // What a card names is a purchase or a refund.
      StatementFile card(StatementRow row) => file('card.csv', [
        statement([row], bank: 'Osprey', number: '1', ledgerAccount: 'Liabilities:Osprey'),
      ]);
      final refund = row('2026-03-02', '50.00', 'Refund', foreign: amount('37.00', 'USD'));
      for (final (onCard, dollars) in [
        (sent, got),
        (refund, row('2026-03-02', '-37.00', 'Rent')),
      ]) {
        expect(
          findsIn([
            card(onCard),
            wrenFile('USD', [dollars]),
          ]),
          [''],
        );
      }
    });

    test(
      'keeps the reference of each of two that are alike, in whichever order files list them',
      () {
        List<StatementRow> changed(List<int> order) => [
          for (final n in order) row('2026-03-02', '-50.00', 'Changed', reference: 'FX-$n'),
        ];
        List<StatementRow> got(List<int> order) => [
          for (final n in order) row('2026-03-02', '37.00', 'Got', reference: 'FX-$n'),
        ];
        StatementFile both(String name, List<int> order) => file(name, [
          for (final (rows, currency) in [(changed(order), 'SGD'), (got(order), 'USD')])
            statement(rows, bank: 'Wren', number: '', ledgerAccount: wren, currency: currency),
        ]);
        expect(
          findsIn([
            both('oldest-first.csv', [1, 2, 3]),
            both('newest-first.csv', [3, 2, 1]),
            wrenFile('SGD', changed([2, 3])),
          ]),
          List.filled(3, 'Changed became Got: reference'),
        );
      },
    );

    test('is asked about if more fits, or if the bank’s rows only make it likely', () {
      List<String> between(List<StatementRow> sgd, List<StatementRow> usd) =>
          findsIn([wrenFile('SGD', sgd), wrenFile('USD', usd)]);
      final names = amount('37', 'USD');
      expect(
        between(
          [
            row('2026-03-02', '-50.00', 'A', foreign: names),
            row('2026-03-03', '-50.10', 'B', foreign: names),
          ],
          [row('2026-03-03', '37.00', 'Back')],
        ),
        ['Back? A, B'],
      );
      // Which is the fee isn’t said.
      expect(
        between(
          [
            row('2026-03-02', '-50.00', 'A', reference: 'FX-1'),
            row('2026-03-03', '-0.20', 'Fee', reference: 'FX-1'),
          ],
          [row('2026-03-03', '37.00', 'Back', reference: 'FX-1')],
        ),
        ['Back? A, Fee'],
      );
      // A reference of only words can be what a person wrote.
      expect(
        between(
          [row('2026-03-02', '-50.00', 'For the trip', reference: 'TRIP')],
          [row('2026-03-02', '37.00', 'Back', reference: 'TRIP')],
        ),
        [''],
      );
      // The bank gives these two references, but the amount is exact.
      expect(
        between(
          [row('2026-03-02', '-50.00', 'Shoes', reference: 'CARD-1', foreign: names)],
          [row('2026-03-02', '37.00', 'Back', reference: 'CARD-2')],
        ),
        ['Shoes? Back'],
      );
      // A bank on the way kept some.
      expect(
        findsIn([
          ospreyFile([row('2026-03-02', '-50.00', 'Sent', foreign: names)]),
          wrenFile('USD', [row('2026-03-03', '35.00', 'Got')]),
        ]),
        ['Sent? Got'],
      );
      // Rows on one day that say nothing else, at the rate of other days or with the same words.
      expect(
        between(
          [row('2026-03-02', '-50.00', 'FX 81'), row('2026-03-02', '-9.00', 'Lunch')],
          [row('2026-03-02', '37.00', 'FX 82'), row('2026-03-02', '1.00', 'Interest')],
        ),
        ['FX 81? FX 82'],
      );
      expect(
        between(
          [
            row('2026-03-02', '-50.00', 'FX'),
            row('2026-03-02', '-5000.00', 'Rent'),
            row('2026-03-09', '-13.51', 'Shoes', foreign: amount('10', 'USD')),
          ],
          [row('2026-03-02', '37.00', 'Deal'), row('2026-03-02', '2.00', 'Rent')],
        ),
        ['FX? Deal'],
      );
      // The same rate, the other way round.
      expect(
        between(
          [
            row('2026-03-02', '50.00', 'FX'),
            row('2026-03-02', '27.40', 'Refund'),
            row('2026-03-09', '-13.51', 'Shoes', foreign: amount('10', 'USD')),
          ],
          [row('2026-03-02', '-37.00', 'Deal')],
        ),
        ['Deal? FX'],
      );
    });

    test('balances where the bank writes whole amounts and the rate never ends', () {
      ledger.importStatements([
        wrenFile('SGD', [row('2026-03-02', '-100', 'Changed', foreign: amount('74.10', 'USD'))]),
        wrenFile('USD', [row('2026-03-02', '74.10', 'Got')]),
      ]);
      // Beancount only allows for the rounding of the rate if an amount in SGD has digits.
      expect(lines().first, contains('$wren -100.00 SGD | $inTransit 74.10 USD @@ 100 SGD'));
      isInOrder();
    });

    test('leaves a transfer of the same amount alone', () {
      ledger.importStatements([
        ospreyFile([row('2026-03-01', '-50.00', 'TO WREN')]),
        wrenFile('SGD', [
          row('2026-03-01', '50.00', 'Top-up', reference: 'IN-1'),
          ...dollars.statements.single.rows,
        ]),
        usDollars,
      ]);
      expect(found(), ['TO WREN became Top-up: place', 'Changed became Got: reference']);
      isInOrder();
    });

    test('keeps the fee apart when the row for the money is missing or deleted', () {
      final rate = row('2026-03-09', '-13.51', 'Shoes', foreign: amount('10', 'USD'));
      expect(
        findsIn([
          wrenFile('SGD', [dollars.statements.single.rows.last, rate]),
          usDollars,
        ]),
        [''],
      );
      ledger
        ..importStatements([dollars, usDollars])
        ..delete('Delete', [idOf('Changed')])
        ..settle();
      expect(ledger.transfers, isEmpty);
      isInOrder();
    });
  });
  group('What people say about money that was changed', () {
    final bare = [
      wrenFile('SGD', [
        row('2026-03-02', '-50.00', 'Changed'),
        row('2026-03-03', '-50.00', 'Shop'),
      ]),
      wrenFile('USD', [row('2026-03-05', '37.00', 'Got'), row('2026-03-05', '-1.00', 'Tea')]),
    ];

    test('makes a pair of any two rows that fit, until it is undone', () {
      ledger.importStatements(bare);
      final before = lines();
      expect(found(), isEmpty);
      final said = ledger.sayTheSame(idOf('Got'), idOf('Changed'))!;
      expect(found(), ['Changed became Got: said']);
      expect(lines().first, paired.first);
      isInOrder();

      // The last word counts.
      ledger.sayTheSame(idOf('Got'), idOf('Shop'));
      expect(found(), ['Shop became Got: said']);
      isInOrder();
      ledger
        ..undo(ledger.changes.log().first.id)
        ..settle();
      expect(found(), ['Changed became Got: said']);
      ledger
        ..undo(said.id)
        ..settle();
      expect(lines(), before);

      for (final (a, b, why) in [
        ('Changed', 'Shop', 'Both are in $wren'),
        ('Changed', 'Tea', 'Both are money out'),
      ]) {
        expect(
          () => ledger.sayTheSame(idOf(a), idOf(b)),
          throwsA(isArgumentError.having((e) => e.message, 'message', contains(why))),
        );
      }
    });

    test('lasts if it is that there is no pair, on every device', () {
      ledger.importStatements([dollars, usDollars]);
      ledger.sayNotTheSame(idOf('Changed'), [idOf('Got')]);
      expect(lines(), has(apart));
      final other = another()..importStatements([usDollars, dollars]);
      expect(other.transfers, hasLength(1));
      exchange(ledger, other);
      for (final l in [ledger, other]) {
        l.settle();
        expect(lines(l), has(apart));
      }
      expect(ledger.changes.all('match'), hasLength(1));
    });

    test('takes the pair apart if one side gets a category, in its own currency', () {
      ledger
        ..importStatements([dollars, usDollars])
        ..categorise({idOf('Changed'): 'Expenses:Travel'})
        ..settle();
      expect(ledger.transfers, isEmpty);
      expect(lines(), contains('02 * Changed | $wren -50.00 SGD | Expenses:Travel 50.00 SGD'));
      expect(lines(), contains(apart[2]));
      isInOrder();
    });

    test('can split off a fee, from what was paid or from what arrived', () {
      ledger.importStatements(bare);
      Posting fee(String amount, String currency) =>
          Posting('Expenses:Fees', number: d(amount), currency: currency);
      for (final (text, amount, currency) in [('Changed', '2.00', 'SGD'), ('Got', '3.00', 'USD')]) {
        final t = ledger.entry(idOf(text))! as Transaction;
        final [own, rest] = t.postings;
        ledger.save('Split', [
          edited(
            t,
            postings: [
              own,
              Posting(rest.account, number: rest.number! - d(amount), currency: currency),
              fee(amount, currency),
            ],
          ),
        ]);
      }
      ledger.sayTheSame(idOf('Changed'), idOf('Got'));
      expect(
        lines(),
        unorderedEquals([
          '02 * Changed | $wren -50.00 SGD | $inTransit 40.00 USD @@ 48.00 SGD | Expenses:Fees 2.00 SGD',
          '03 ! Shop | $wren -50.00 SGD | $expensesToReview 50.00 SGD',
          '05 * Got | $wren 37.00 USD | $inTransit -40.00 USD | Expenses:Fees 3.00 USD',
          '05 ! Tea | $wren -1.00 USD | $expensesToReview 1.00 USD',
        ]),
      );
      isInOrder();
      final fees = ledger.entry(idOf('Changed'))! as Transaction;
      ledger
        ..save('Rename', [edited(fees, narration: 'Holiday money')])
        ..settle();
      expect(ledger.transfers, hasLength(1));
      isInOrder();
    });
  });

  group('What a person entered about money that was changed', () {
    Transaction entered(String to, {bool isPriceFirst = false}) => Transaction(
      Head(Day(2026, 3, 2)),
      narration: 'Holiday money',
      postings: [
        Posting(
          wren,
          number: d('-50'),
          currency: 'SGD',
          price: isPriceFirst ? PriceSpec(number: d('37'), currency: 'USD', total: true) : null,
        ),
        Posting(
          to,
          number: d('37'),
          currency: 'USD',
          price: isPriceFirst ? null : PriceSpec(number: d('50'), currency: 'SGD', total: true),
        ),
      ],
    );

    test('counts once with no, one or both rows there', () {
      for (final isPriceFirst in [false, true]) {
        for (final (to, dollarsThere) in [
          (wren, usDollars),
          (osprey, ospreyFile([row('2026-03-02', '37.00', 'Got')], currency: 'USD')),
        ]) {
          for (final files in [
            [dollars, dollarsThere],
            [dollarsThere, dollars],
          ]) {
            // The names of the accounts are known once there are rows.
            final l = another()..importStatements(files);
            final only = l.book.balances();
            for (final batch in l.changes.log()) {
              l.undo(batch.id);
            }
            l.save('Enter', [
              for (final account in {wren, to}) Open(Head(Day(2020, 1, 1)), account),
              entered(to, isPriceFirst: isPriceFirst),
            ]);
            for (final f in files) {
              l.importStatements([f]);
              expect(l.typedMatches, hasLength(1));
            }
            expect(l.transfers.single.reason, MatchReason.written);
            isInOrder(l);
            final now = l.book.balances();
            expect([now[wren], now[to]], [only[wren], only[to]]);
          }
        }
      }
    });

    test('takes the bank’s amount, and what differs goes to the price', () {
      for (final isPriceFirst in [false, true]) {
        for (final (currency, amount, expected) in [
          ('SGD', '-51.30', {'SGD': d('-51.30'), 'USD': d('37')}),
          ('USD', '36.20', {'SGD': d('-50'), 'USD': d('36.20')}),
        ]) {
          final l = another()
            ..importStatements([
              wrenFile(currency, [row('2026-03-02', amount, 'FX')]),
            ])
            ..save('Enter', [entered(wren, isPriceFirst: isPriceFirst)])
            ..settle();
          expect(found(l), [anyOf('Holiday money? FX', 'FX? Holiday money')]);
          l.sayTheSame(idOf('FX', l), idOf('Holiday money', l));
          expect(l.typedMatches, hasLength(1));
          expect(l.book.balances()[wren], expected);
          isInOrder(l);
        }
      }
    });
  });

  test(
    'What a Beancount export says of a row counts, also if its files list it in another order',
    () {
      // Two rows that are alike, and only the later file gives them in the order of the bank.
      final early = file('early.csv', [
        statement(
          [row('2026-03-02', '37.00', 'Got', reference: 'FX-1')],
          bank: 'Wren',
          number: '',
          ledgerAccount: wren,
          currency: 'USD',
        ),
      ]);
      final late = wrenFile('USD', [
        row('2026-03-02', '37.00', 'Refund'),
        row('2026-03-02', '37.00', 'Got', reference: 'FX-1'),
      ]);
      ledger
        ..importStatements([early])
        ..importStatements([late, dollars]);
      expect(found(), ['Changed became Got: reference']);
      final folder = Directory.systemTemp.createTempSync('conversions');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/export.beancount', text = ledger.exportBeancount();
      File(path).writeAsStringSync(text);
      final other = another()
        ..importBeancount(path)
        ..importStatements([late, dollars]);
      expect(found(other), found());
      expect(lines(other), unorderedEquals(lines()));
      isInOrder(other);
    },
  );

  test('A Beancount export that doesn’t tell of a pair says nothing against it', () {
    final files = [
      dollars,
      usDollars,
      ospreyFile([row('2026-03-03', '36.50', 'Arrived')], currency: 'USD'),
    ];
    ledger
      ..importStatements(files)
      ..sayTheSame(idOf('Changed'), idOf('Arrived'));
    expect(found(), ['Changed became Arrived: said']);
    final folder = Directory.systemTemp.createTempSync('conversions');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/export.beancount', text = ledger.exportBeancount();
    File(path).writeAsStringSync(text);

    final other = another()..importStatements(files);
    expect(found(other), ['Changed became Got: reference']);
    other.importBeancount(path);
    expect(found(other), found());
    expect(other.exportBeancount(), text);
    isInOrder(other);
  });

  test('A Beancount export has all of it, with and without the files', () {
    final files = [dollars, usDollars];
    ledger.importStatements(files);
    final more = [
      ospreyFile([row('2026-03-03', '-80.00', 'Sent')]),
      file('more.csv', [
        statement(
          [row('2026-03-08', '59.10', 'Arrived')],
          bank: 'Wren',
          number: '',
          ledgerAccount: wren,
          currency: 'USD',
        ),
      ]),
    ];
    ledger
      ..importStatements(more)
      ..sayTheSame(idOf('Sent'), idOf('Arrived'));
    expect(found(), ['Changed became Got: reference', 'Sent became Arrived: said']);
    isInOrder();

    final folder = Directory.systemTemp.createTempSync('conversions');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/export.beancount', text = ledger.exportBeancount();
    File(path).writeAsStringSync(text);

    expect(ledger.importBeancount(path).batch, isNull);
    final alone = another()..importBeancount(path);
    expect(alone.exportBeancount(), text);
    expect(alone.transfers, hasLength(2));
    for (final order in [
      [...files, ...more],
      [...more, ...files],
    ]) {
      final first = another()..importBeancount(path);
      final last = another();
      for (final f in order) {
        first.importStatements([f]);
        isInOrder(first);
        last.importStatements([f]);
      }
      last.importBeancount(path);
      for (final l in [first, last]) {
        expect(l.exportBeancount(), text);
        expect(found(l), found());
        isInOrder(l);
        l.sayNotTheSame(idOf('Sent', l), [idOf('Arrived', l)]);
        expect(lines(l), contains('03 ! Sent | $osprey -80.00 SGD | $expensesToReview 80.00 SGD'));
      }
    }
  });
}
