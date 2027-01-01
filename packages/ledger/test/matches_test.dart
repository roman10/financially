/// What the ledger finds to be about the same money, and what people say about that.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const kestrel = 'Assets:Kestrel:1234', osprey = 'Assets:Osprey:Savings:9876';
const card = 'Liabilities:Wren:Card:3333';

StatementFile kestrelFile(List<StatementRow> rows, {String name = 'kestrel.csv', String? bytes}) =>
    file(name, [statement(rows)], bytes: bytes);

StatementFile ospreyFile(
  List<StatementRow> rows, {
  String name = 'osprey.csv',
  List<StatedBalance> stated = const [],
}) => file(name, [
  statement(
    rows,
    bank: 'Osprey',
    number: '55009876',
    ledgerAccount: 'Assets:Osprey:Savings',
    stated: stated,
  ),
]);

StatementFile cardFile(List<StatementRow> rows) => file('card.csv', [
  statement(rows, bank: 'Wren', number: '4000111122223333', ledgerAccount: 'Liabilities:Wren:Card'),
]);

/// What a person enters: [account] pays or gets [amount] for [category].
Transaction typed(
  String day,
  String account,
  String amount,
  String category, {
  String text = 'Lunch',
  String? payee,
  List<Posting>? others,
}) => Transaction(
  Head(Day.parse(day), tags: const ['trip'], links: const ['receipt-1']),
  payee: payee,
  narration: text,
  postings: [
    Posting(account, number: d(amount), currency: 'SGD'),
    ...others ?? [Posting(category, number: -d(amount), currency: 'SGD')],
  ],
);

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Ledger another() {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    return other;
  }

  /// Every transaction on one line, without what doesn't matter here.
  List<String> lines([Ledger? from]) => [
    for (final Transaction(:day, :flag, :payee, :narration, :postings, :head)
        in (from ?? ledger).entries.whereType<Transaction>())
      [
        '${day.iso.substring(5)} $flag ${[?payee, narration].join(': ')}',
        for (final Posting(:account, :number) in postings) '$account $number',
        for (final tag in head.tags) '#$tag',
      ].join(' | '),
  ];
  String idOf(String text, [Ledger? from]) =>
      (from ?? ledger).entries.whereType<Transaction>().singleWhere((t) => t.narration == text).id!;
  Transaction find(String text, [Ledger? from]) =>
      (from ?? ledger).entry(idOf(text, from))! as Transaction;
  String enter(Transaction t, [Ledger? to]) {
    final into = to ?? ledger;
    final batch = into.save('Enter', [
      for (final Posting(:account) in t.postings)
        if (account.startsWith(RegExp('Expenses|Income|Equity')) && !account.endsWith('To-Review'))
          Open(Head(Day(2020, 1, 1), id: IdMaker.of(account)), account),
      t,
    ])!;
    into.settle();
    return batch.changes.lastWhere((c) => c.patch['type'] == 'transaction').id;
  }

  /// Nothing is left to settle, and the book is in order.
  void isInOrder([Ledger? of]) {
    expect((of ?? ledger).settle(), isNull);
    expect((of ?? ledger).book.problems.map((p) => '$p'), isEmpty);
  }

  Decimal? inTransitOn(String day) => ledger.book.balances(on: Day.parse(day))[inTransit]?['SGD'];

  /// A new ledger with an export of this one, and maybe files.
  Ledger restored({List<StatementFile> files = const [], Ledger? into, String? text}) {
    final copy = into ?? another();
    final folder = Directory.systemTemp.createTempSync('matches');
    try {
      final path = '${folder.path}/export.beancount';
      File(path).writeAsStringSync(text ?? ledger.exportBeancount());
      expect(copy.importBeancount(path).problems, isEmpty);
    } finally {
      folder.deleteSync(recursive: true);
    }
    if (files.isNotEmpty) copy.importStatements(files);
    return copy;
  }

  final out = kestrelFile([row('2026-03-02', '-100.00', 'TRANSFER TO 55009876')]);
  final into = ospreyFile(
    [row('2026-03-04', '100.00', 'INWARD FUNDS')],
    stated: [held('2026-03-04', '5.00'), held('2026-03-05', '105.00')],
  );
  const paired = [
    '03-02 * TRANSFER TO 55009876 | $kestrel -100.00 | $inTransit 100.00',
    '03-04 * INWARD FUNDS | $osprey 100.00 | $inTransit -100.00',
  ];
  const apart = [
    '03-02 ! TRANSFER TO 55009876 | $kestrel -100.00 | $expensesToReview 100.00',
    '03-04 ! INWARD FUNDS | $osprey 100.00 | $incomeToReview -100.00',
  ];

  group('A transfer', () {
    test('stays two transactions with one link, and the money counts on the days between', () {
      ledger.importStatements([out, into]);
      expect(lines(), paired);
      final [a, b] = ledger.entries.whereType<Transaction>().toList();
      expect(a.head.links, hasLength(1));
      expect(a.head.links, b.head.links);
      final Transfer(:from, :to, :reason) = ledger.transfers.single;
      expect((from, to, reason), (a.id, b.id, MatchReason.number));
      expect([inTransitOn('2026-03-01'), inTransitOn('2026-03-03')], [null, d('100')]);
      expect(inTransitOn('2026-03-04'), isNull);
      expect(ledger.matchQuestions, isEmpty);
      isInOrder();
    });

    test('is the same whichever file comes first, and gone with either', () {
      final other = another()..importStatements([into]);
      ledger.importStatements([out]);
      final before = saved(ledger);
      final batch = ledger.importStatements([into]).batch!;
      other.importStatements([out]);
      expect(saved(other), saved(ledger));
      ledger
        ..undo(batch.id)
        ..settle();
      expect(saved(ledger), before);
      expect(ledger.transfers, isEmpty);
    });

    test('tells which word of which text has the number', () {
      for (final (text, word) in [
        ('TRF XXXX9876', '9876'),
        ('To 550-09876', '55009876'),
        ('REF7755009876 IN', 'REF7755009876'),
      ]) {
        final other = another()
          ..importStatements([
            kestrelFile([row('2026-03-02', '-100.00', text)]),
            ospreyFile([row('2026-03-02', '100.00', 'INWARD')]),
          ]);
        final Transfer(:from, :named) = other.transfers.single;
        expect(named, (entryId: from, word: word, number: '55009876'), reason: text);
      }
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.00', 'Osprey Bank savings')]),
        ospreyFile([row('2026-03-02', '100.00', 'INWARD')]),
      ]);
      expect(ledger.transfers.single.named, isNull);
    });

    test('is known by the end of a number, or by where the other account is', () {
      for (final (text, reason) in [
        ('TRF XXXX9876', MatchReason.number),
        ('To 550-09876', MatchReason.number),
        ('Osprey Bank savings', MatchReason.place),
        ('Osprey Bank', null),
        ('Transfer 876', null),
        ('Ref 98765', null),
      ]) {
        final other = another()
          ..importStatements([
            kestrelFile([row('2026-03-02', '-100.00', text)]),
            into,
          ]);
        expect(other.transfers.map((t) => t.reason), [?reason], reason: text);
        expect(other.matchQuestions, hasLength(reason == null ? 1 : 0));
      }
    });

    test('is only asked about if more than one row fits', () {
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-100.00', 'TRANSFER'),
          row('2026-03-03', '-100.00', 'SHOES'),
        ]),
        into,
      ]);
      expect(ledger.transfers, isEmpty);
      final MatchQuestion(:kind, :about, :candidates) = ledger.matchQuestions.single;
      expect(kind, MatchKind.transfer);
      expect(about, idOf('INWARD FUNDS'));
      expect(candidates, [idOf('TRANSFER'), idOf('SHOES')]);

      ledger.sayTheSame(about, candidates.first);
      expect(ledger.transfers.single.reason, MatchReason.said);
      expect(ledger.matchQuestions, isEmpty);
      isInOrder();
    });

    /// The texts of each pair, and of each question with its candidates.
    List<String> found(Ledger of) {
      String text(String id) => (of.entry(id)! as Transaction).narration!;
      return [
        for (final Transfer(:from, :to) in of.transfers) '${text(from)} > ${text(to)}',
        for (final MatchQuestion(:about, :candidates) in of.matchQuestions)
          '${text(about)}? ${candidates.map(text).join(', ')}',
      ];
    }

    test('is with the account whose number the text has, whatever else fits', () {
      final files = [
        kestrelFile([
          row('2026-03-02', '-100.00', 'Card payment 4000111122223333'),
          row('2026-03-05', '-100.00', 'OSPREY SAVINGS'),
        ]),
        cardFile([row('2026-03-03', '100.00', 'PAYMENT')]),
        ospreyFile([row('2026-03-05', '100.00', 'CASH DEPOSIT')]),
      ];
      // The other two are free then, and nothing else fits either.
      const pairs = ['Card payment 4000111122223333 > PAYMENT', 'OSPREY SAVINGS > CASH DEPOSIT'];
      for (final order in [
        [0, 1, 2],
        [0, 2, 1],
        [2, 1, 0],
      ]) {
        final other = another();
        for (final n in order) {
          other.importStatements([files[n]]);
        }
        expect(found(other), pairs, reason: '$order');
        expect(other.transfers.map((t) => t.reason), [MatchReason.number, MatchReason.place]);
        isInOrder(other);
      }

      ledger.importStatements(files);
      ledger.sayNotTheSame(idOf('PAYMENT'), [idOf('Card payment 4000111122223333')]);
      expect(ledger.transfers.map((t) => t.reason), isNot(contains(MatchReason.number)));
      isInOrder();
    });

    test('is asked about if two texts have the number, or none has all of it', () {
      const twice = 'Card payment 4000111122223333', again = 'To card XXXX3333';
      for (final (texts, questions) in [
        // Each has a row on its own day, but those can be from payments of the day before.
        ((twice, again), ['$twice? PAYMENT, THANK YOU', '$again? PAYMENT, THANK YOU']),
        (('WREN CARD', 'SHOES'), ['WREN CARD? PAYMENT, THANK YOU', 'SHOES? PAYMENT, THANK YOU']),
      ]) {
        final other = another()
          ..importStatements([
            kestrelFile([
              row('2026-03-02', '-100.00', texts.$1),
              row('2026-03-03', '-100.00', texts.$2),
            ]),
            cardFile([
              row('2026-03-02', '100.00', 'PAYMENT'),
              row('2026-03-03', '100.00', 'THANK YOU'),
            ]),
          ]);
        expect(found(other), questions);
      }
    });

    test('is what a person entered, whatever number a text has', () {
      ledger.importStatements([out, into]);
      expect(ledger.transfers.single.reason, MatchReason.number);
      enter(typed('2026-03-04', osprey, '100.00', 'Income:Gift', text: 'From my aunt'));
      expect(ledger.transfers, isEmpty);
      expect(
        lines(),
        contains('03-04 * From my aunt | $osprey 100.00 | Income:Gift -100.00 | #trip'),
      );
      isInOrder();
    });

    test('is none if days, accounts or a purchase speak against it', () {
      final others = {
        'too late': [
          ospreyFile([row('2026-03-06', '100.00', 'FROM 700001234')]),
        ],
        'not all of it': [
          ospreyFile([row('2026-03-02', '99.00', 'FROM 700001234')]),
        ],
        'one account': [
          kestrelFile([row('2026-03-02', '100.00', 'FROM 700001234')], name: 'b'),
        ],
      };
      others.forEach((reason, files) {
        final other = another()..importStatements([out, ...files]);
        expect(other.transfers, isEmpty, reason: reason);
        expect(other.matchQuestions, isEmpty, reason: reason);
      });
      // Somebody paid for shoes with the card on the day a refund came.
      ledger.importStatements([
        cardFile([row('2026-03-02', '-100.00', 'SHOES')]),
        kestrelFile([row('2026-03-02', '100.00', 'REFUND WREN CARD')]),
      ]);
      expect([ledger.transfers, ledger.matchQuestions], [isEmpty, isEmpty]);
    });

    test('pays a card', () {
      ledger.importStatements([
        cardFile([row('2026-03-03', '100.00', 'THANK YOU')]),
        kestrelFile([row('2026-03-02', '-100.00', 'WREN CARD PAYMENT')]),
      ]);
      expect(ledger.transfers.single.reason, MatchReason.place);
      expect(ledger.book.balances()[card], {'SGD': d('100')});
    });
  });

  group('A payment on a card that comes late', () {
    void pay(String text, String day, {String amount = '-100.00'}) => ledger.importStatements([
      kestrelFile([row('2026-03-02', amount, text)]),
      cardFile([row(day, '100.00', 'THANK YOU')]),
    ]);
    const named = 'BILL PAYMENT 4000111122223333';

    test('is asked about, and is one transfer once a person says so', () {
      pay(named, '2026-03-12');
      expect(ledger.transfers, isEmpty);
      final question = ledger.questions.single as WhichEntry;
      expect(question.kind, MatchKind.transfer);
      expect(
        {question.about.entry.id, question.candidates.single.entry.id},
        {idOf(named), idOf('THANK YOU')},
      );
      ledger.sayTheSame(idOf(named), idOf('THANK YOU'));
      expect(ledger.transfers.single.reason, MatchReason.said);
      expect(ledger.questions, isEmpty);
      isInOrder();
    });

    test('is not asked about again once a person said that it isn’t one', () {
      pay(named, '2026-03-12');
      ledger.sayNotTheSame(idOf(named), [idOf('THANK YOU')]);
      expect(ledger.transfers, isEmpty);
      expect(ledger.questions, everyElement(isA<WhatFor>()));
      expect(ledger.questions, hasLength(2));
    });

    test(
      'is not taken for one that is too late, without the whole number, or of another amount',
      () {
        for (final (text, day, amount) in [
          (named, '2026-03-17', '-100.00'),
          ('BILL PAYMENT XXXX3333', '2026-03-12', '-100.00'),
          ('WREN CARD PAYMENT', '2026-03-12', '-100.00'),
          (named, '2026-03-12', '-101.00'),
        ]) {
          ledger = another();
          pay(text, day, amount: amount);
          expect(ledger.questions.whereType<WhichEntry>(), isEmpty, reason: '$text $day $amount');
          expect(ledger.transfers, isEmpty);
        }
      },
    );

    test('is found without asking if the card shows it at once', () {
      pay(named, '2026-03-04');
      expect(ledger.transfers.single.reason, MatchReason.number);
      expect(ledger.questions, isEmpty);
    });

    test('is asked about once with all that it can be', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.00', named)]),
        cardFile([row('2026-03-08', '100.00', 'THANK YOU'), row('2026-03-12', '100.00', 'PAID')]),
      ]);
      final question = ledger.questions.single as WhichEntry;
      expect(question.about.entry.id, idOf(named));
      expect(question.candidates, hasLength(2));
    });
  });

  group('What people say about a transfer', () {
    test('lasts through later imports if it is that there is none', () {
      ledger.importStatements([out, into]);
      final batch = ledger.sayNotTheSame(ledger.transfers.single.from, [
        ledger.transfers.single.to,
      ])!;
      expect(lines(), apart);
      expect([ledger.transfers, ledger.matchQuestions], [isEmpty, isEmpty]);
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.00', 'TRANSFER TO 55009876')], name: 'again.csv'),
      ]);
      expect(lines(), apart);
      isInOrder();
      ledger
        ..undo(batch.id)
        ..settle();
      expect(lines(), paired);
    });

    test('gives way to the last word, on every device', () {
      final other = another();
      final two = ospreyFile([
        row('2026-03-02', '100.00', 'INWARD ONE'),
        row('2026-03-03', '100.00', 'INWARD TWO'),
      ]);
      ledger.importStatements([out, two]);
      exchange(ledger, other);
      final from = idOf('TRANSFER TO 55009876');
      ledger.sayTheSame(from, idOf('INWARD ONE'));
      other.sayTheSame(from, idOf('INWARD TWO'));
      exchange(ledger, other);
      ledger.settle();
      other.settle();
      exchange(ledger, other);
      for (final device in [ledger, other]) {
        expect(device.transfers.single.to, idOf('INWARD TWO'));
        isInOrder(device);
      }
      expect(saved(other), saved(ledger));
    });

    test('gives way to the last word when the clock of another device is ahead', () {
      ledger.importStatements([
        out,
        ospreyFile([
          row('2026-03-02', '100.00', 'INWARD ONE'),
          row('2026-03-03', '100.00', 'INWARD TWO'),
        ]),
      ]);
      final from = idOf('TRANSFER TO 55009876');
      final entries = [from, idOf('INWARD ONE')]..sort();
      final hourAhead = DateTime.now().millisecondsSinceEpoch + Duration.millisecondsPerHour;
      ledger.changes.commit('From there', [
        Change('match', IdMaker.of(['match', ...entries]), {
          'entries': entries,
          'same': true,
          'said': IdMaker(now: () => hourAhead).next(),
        }),
      ]);
      ledger.settle();
      expect(ledger.transfers.single.to, idOf('INWARD ONE'));
      ledger.sayTheSame(from, idOf('INWARD TWO'));
      expect(ledger.transfers.single.to, idOf('INWARD TWO'));
      ledger.sayNotTheSame(from, [idOf('INWARD TWO')]);
      expect(ledger.transfers.single.to, idOf('INWARD ONE'));
      isInOrder();
    });

    test('counts when it comes before the file, from another device', () {
      final other = another()..importStatements([out, into]);
      ledger.importStatements([out]);
      other.sayNotTheSame(other.transfers.single.from, [other.transfers.single.to]);
      final said = other.changes.log().first;
      ledger
        ..receive([said])
        ..settle()
        ..importStatements([into]);
      expect(lines(), apart);
      isInOrder();
    });

    test('moves along when a file is read again with other days', () {
      StatementFile reading(String day) =>
          kestrelFile([row(day, '-100.00', 'TO MY SAVINGS')], bytes: 'one file');
      ledger.importStatements([reading('2026-02-03'), into]);
      ledger.sayTheSame(idOf('TO MY SAVINGS'), idOf('INWARD FUNDS'));
      ledger.importStatements([reading('2026-03-02')]);
      final Transfer(:from, :to, :reason) = ledger.transfers.single;
      expect((from, to), (idOf('TO MY SAVINGS'), idOf('INWARD FUNDS')));
      expect(reason, MatchReason.said);
      expect(ledger.changes.all('match'), hasLength(1));
      isInOrder();
    });

    test('counts for everything that an entry is matched with', () {
      ledger.importStatements([out, into]);
      final Transfer(:from, :to) = ledger.transfers.single;
      final mine = enter(typed('2026-03-03', kestrel, '-100', osprey, text: 'Savings'));
      expect(ledger.typedMatches, hasLength(1));
      ledger
        ..sayTheSame(from, to)
        ..sayNotTheSame(mine, [from]);
      // Then it isn’t the other side either, so the entry counts on its own.
      expect(ledger.typedMatches, isEmpty);
      expect(ledger.transfers.single.reason, MatchReason.said);
      expect(lines(), [paired.first, contains('Savings'), paired.last]);
      expect(ledger.settle(), isNull);
      final copy = restored(files: [out, into]);
      expect(lines(copy), lines());
      expect(copy.settle(), isNull);
      // The entry is for the other row now, and that one isn’t what this one is.
      ledger
        ..sayTheSame(mine, from)
        ..sayTheSame(from, to)
        ..sayNotTheSame(mine, [to]);
      expect(ledger.typedMatches.single.row, from);
      expect(ledger.transfers, isEmpty);
    });

    test('leaves what they entered alone if it says something else', () {
      ledger.importStatements([out, into]);
      final Transfer(:from, :to) = ledger.transfers.single;
      final mine = enter(typed('2026-03-02', kestrel, '-100', 'Expenses:Rent', text: 'Rent'));
      ledger.sayTheSame(mine, from);
      expect([ledger.typedMatches.single.row, ledger.transfers], [from, isEmpty]);
      ledger.sayTheSame(from, to);
      expect(ledger.typedMatches, isEmpty);
      expect(lines(), unorderedEquals([...paired, contains('Expenses:Rent 100')]));
      expect(ledger.settle(), isNull);
    });

    test('leaves nothing on its way when what two devices saved is mixed', () {
      final other = another();
      final files = ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.00', 'TO MY SAVINGS')]),
        into,
      ]).batch!;
      final [from, to] = [idOf('TO MY SAVINGS'), idOf('INWARD FUNDS')];
      // So that both stay when the files go.
      for (final text in ['TO MY SAVINGS', 'INWARD FUNDS']) {
        ledger.save('Edit', [
          edited(find(text), tags: ['trip']),
        ]);
      }
      exchange(ledger, other);
      other.sayTheSame(from, to);
      // This one saves the row again before it hears of that.
      final again = ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.000', 'TO MY SAVINGS')], name: 'again.csv'),
      ]).batch!;
      ledger
        ..undo(again.id)
        ..settle();
      exchange(ledger, other);
      ledger.sayNotTheSame(from, [to]);
      other.settle();
      exchange(ledger, other);
      ledger
        ..undo(files.id)
        ..settle();
      expect(ledger.transfers, isEmpty);
      expect(lines(), [
        '03-02 ! TO MY SAVINGS | $kestrel -100.00 | $expensesToReview 100.00 | #trip',
        '${apart.last} | #trip',
      ]);
      isInOrder();
    });

    test('is over when it is undone, also if a row got a link in between', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.00', 'TO MY SAVINGS')]),
        into,
      ]);
      final batch = ledger.sayTheSame(idOf('TO MY SAVINGS'), idOf('INWARD FUNDS'))!;
      ledger
        ..save('Link', [
          for (final t in [find('TO MY SAVINGS'), find('INWARD FUNDS')])
            edited(t, links: [...t.head.links, 'trip-1']),
        ])
        ..undo(batch.id)
        ..settle();
      expect([ledger.transfers, ledger.book.balances()[inTransit]], [isEmpty, isNull]);
      expect(find('TO MY SAVINGS').head.links, ['trip-1']);
      isInOrder();
    });

    group('is asked for if a bank took a fee that', () {
      final paid = kestrelFile([row('2026-03-02', '-100.50', 'TO MY SAVINGS')]);
      final savings = typed('2026-03-02', kestrel, '-100', osprey, text: 'Savings');

      /// Counts the money once after a yes, asks what the fee was for, and ends up with [settled].
      void countsOnce(List<String> settled) {
        final MatchQuestion(:kind, :about, :candidates) = ledger.matchQuestions.single;
        expect([kind, candidates], [MatchKind.transfer, hasLength(1)]);
        final before = saved(ledger), batch = ledger.sayTheSame(about, candidates.single)!;
        void isRight() {
          final balances = ledger.book.balances();
          expect(balances[kestrel], {'SGD': d('-100.50')});
          expect(balances[osprey], {'SGD': d('105.00')});
          expect(balances[inTransit], isNull);
          expect(ledger.matchQuestions, isEmpty);
          isInOrder();
          final copy = restored();
          expect(copy.exportBeancount(), ledger.exportBeancount());
          expect(lines(restored(files: [paid, into])), lines());
        }

        isRight();
        final WhatFor(about: fee, :suggestion) = ledger.questions.single as WhatFor;
        expect([fee.amount, fee.currency, suggestion], [d('-0.50'), 'SGD', isNull]);
        final sorted = ledger.categorise({fee.entry.id!: 'Expenses:Fees'})!;
        expect(lines(), settled);
        expect(ledger.questions, isEmpty);
        isRight();
        ledger
          ..undo(sorted.id)
          ..undo(batch.id)
          ..settle();
        expect(saved(ledger), before);
      }

      test('the entry of a person says nothing of', () {
        enter(savings);
        ledger.importStatements([paid, into]);
        countsOnce([
          '03-02 * TO MY SAVINGS | $kestrel -100.50 | $inTransit 100 | Expenses:Fees 0.50',
          '03-04 * Savings | $inTransit -100.00 | $osprey 100.00 | #trip',
        ]);
      });

      test('went to the other account when the first row came', () {
        final id = enter(savings);
        ledger.importStatements([paid]);
        ledger.sayTheSame(id, idOf('TO MY SAVINGS'));
        ledger.importStatements([into]);
        countsOnce([
          '03-02 * Savings | $kestrel -100.50 | $inTransit 100.50 | #trip',
          '03-04 * INWARD FUNDS | $osprey 100.00 | $inTransit -100.50 | Expenses:Fees 0.50',
        ]);
      });

      test('a row had in the other account', () {
        ledger.importStatements([paid]);
        ledger.categorise({idOf('TO MY SAVINGS'): osprey});
        ledger.importStatements([into]);
        countsOnce([
          '03-02 * TO MY SAVINGS | $kestrel -100.50 | $inTransit 100.50',
          '03-04 * INWARD FUNDS | $osprey 100.00 | $inTransit -100.50 | Expenses:Fees 0.50',
        ]);
      });

      test('is open, also if a person had marked the row as done', () {
        ledger.importStatements([paid]);
        ledger.categorise({idOf('TO MY SAVINGS'): osprey});
        ledger.importStatements([into]);
        ledger.save('Mark as done', [edited(find('INWARD FUNDS'), flag: '*')]);
        final MatchQuestion(:about, :candidates) = ledger.matchQuestions.single;
        ledger.sayTheSame(about, candidates.single);
        expect(find('INWARD FUNDS').flag, '!');
        expect(restored().exportBeancount(), ledger.exportBeancount());
      });
    });

    test('can’t be what makes no sense', () {
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-100.00', 'ONE'),
          row('2026-03-03', '100.00', 'TWO'),
          row('2026-03-03', null, 'UNITS', trade: trade('1', 'ACME', '5')),
        ]),
        ospreyFile([row('2026-03-02', '80.00', 'THREE')]),
      ]);
      final mine = enter(typed('2026-04-01', kestrel, '-7.00', 'Expenses:Food'));
      final cash = enter(typed('2026-04-01', 'Equity:Cash', '-7.00', 'Expenses:Food', text: 'Tea'));
      final one = idOf('ONE');
      for (final (a, b, why) in [
        (one, one, 'one entry'),
        (one, idOf('TWO'), 'Both are in $kestrel'),
        (one, idOf('THREE'), 'isn’t what arrived'),
        (one, idOf('UNITS'), 'Both are in $kestrel'),
        (mine, cash, 'delete one of them'),
        (cash, one, 'no amount in SGD for $kestrel'),
        (mine, idOf('TWO'), 'money in'),
        ('nothing', 'no one', 'Neither of these'),
      ]) {
        expect(
          () => ledger.sayTheSame(a, b),
          throwsA(isArgumentError.having((e) => e.message, 'message', contains(why))),
        );
      }
      expect(ledger.changes.all('match'), isEmpty);
    });
  });

  group('What people did to a row', () {
    test('is there before, during and after a transfer', () {
      ledger
        ..importStatements([out])
        ..save('Edit', [edited(find('TRANSFER TO 55009876'), narration: 'To savings')]);
      final batch = ledger.importStatements([into]).batch!;
      ledger.save('Edit', [
        edited(find('INWARD FUNDS'), narration: 'From Kestrel', tags: ['goal']),
      ]);
      expect(lines(), [
        '03-02 * To savings | $kestrel -100.00 | $inTransit 100.00',
        '03-04 * From Kestrel | $osprey 100.00 | $inTransit -100.00 | #goal',
      ]);
      ledger.settle();
      isInOrder();
      // Both stay when the import is undone, because a person changed them.
      ledger
        ..undo(batch.id)
        ..settle();
      expect(ledger.transfers, hasLength(1));
      ledger
        ..delete('Delete', [idOf('From Kestrel')])
        ..settle();
      expect(lines(), ['03-02 ! To savings | $kestrel -100.00 | $expensesToReview 100.00']);
      isInOrder();
    });

    test('keeps its category when the other side comes, until they say it is a transfer', () {
      ledger.importStatements([out]);
      Posting rent(String amount) => Posting('Expenses:Rent', number: d(amount), currency: 'SGD');
      final t = find('TRANSFER TO 55009876');
      ledger.save('Edit', [
        Open(Head(Day(2020, 1, 1)), 'Expenses:Rent'),
        edited(t, postings: [t.postings.first, rent('100.00')]),
      ]);
      ledger.importStatements([into]);
      expect(ledger.transfers, isEmpty);
      expect(lines().first, contains('Expenses:Rent 100.00'));
      final MatchQuestion(:about, :candidates) = ledger.matchQuestions.single;
      expect(
        [about, candidates],
        [
          idOf('INWARD FUNDS'),
          [t.id],
        ],
      );

      final said = ledger.sayTheSame(about, t.id!)!;
      expect(lines(), paired);
      isInOrder();
      ledger
        ..undo(said.id)
        ..settle();
      expect(lines().first, contains('Expenses:Rent 100.00'));
      isInOrder();
    });

    test('takes a transfer apart if it is another category', () {
      ledger.importStatements([out, into]);
      final t = find('TRANSFER TO 55009876');
      ledger
        ..save('Edit', [
          Open(Head(Day(2020, 1, 1)), 'Expenses:Rent'),
          edited(
            t,
            postings: [
              t.postings.first,
              Posting('Expenses:Rent', number: d('100'), currency: 'SGD'),
            ],
          ),
        ])
        ..settle();
      expect([ledger.transfers, ledger.matchQuestions], [isEmpty, isEmpty]);
      expect(lines().first, contains('Expenses:Rent 100'));
      expect(lines().last, apart.last);
      isInOrder();
    });

    test('goes when it is undone, also if a match came after it', () {
      ledger.importStatements([out]);
      final kept = ledger.save('Edit', [
        edited(find('TRANSFER TO 55009876'), tags: ['trip']),
      ])!;
      final t = find('TRANSFER TO 55009876');
      final rent = ledger.save('Edit', [
        Open(Head(Day(2020, 1, 1)), 'Expenses:Rent'),
        edited(
          t,
          postings: [
            t.postings.first,
            Posting('Expenses:Rent', number: d('100'), currency: 'SGD'),
          ],
        ),
      ])!;
      final text = ledger.save('Edit', [edited(find(t.narration!), narration: 'To savings')])!;
      ledger
        ..importStatements([into])
        ..sayTheSame(t.id!, idOf('INWARD FUNDS'));
      expect(ledger.undo(rent.id).skipped, isEmpty);
      ledger.sayNotTheSame(t.id!, [idOf('INWARD FUNDS')]);
      expect(lines(), [
        '03-02 ! To savings | $kestrel -100.00 | $expensesToReview 100.00 | #trip',
        apart.last,
      ]);
      ledger.sayTheSame(t.id!, idOf('INWARD FUNDS'));
      expect(ledger.undo(text.id).skipped, isEmpty);
      ledger.sayNotTheSame(t.id!, [idOf('INWARD FUNDS')]);
      expect(lines(), ['${apart.first} | #trip', apart.last]);
      expect(ledger.undo(kept.id).skipped, isEmpty);
      ledger.settle();
      expect(lines(), apart);
      isInOrder();
    });

    test('can add to a side of a transfer, but not change how much is on its way', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.00', 'TRANSFER TO 55009876')]),
        into,
      ]);
      ledger
        ..save('Edit', [
          edited(find('TRANSFER TO 55009876'), links: ['mine', ...find('INWARD FUNDS').head.links]),
        ])
        ..settle();
      expect(ledger.transfers, hasLength(1));
      final t = find('TRANSFER TO 55009876');
      expect(t.head.links, ['mine', ...find('INWARD FUNDS').head.links]);
      isInOrder();
      ledger
        ..save('Edit', [
          Open(Head(Day(2020, 1, 1)), 'Expenses:Fees'),
          edited(
            t,
            postings: [
              t.postings.first,
              Posting(inTransit, number: d('99'), currency: 'SGD'),
              Posting('Expenses:Fees', number: d('1'), currency: 'SGD'),
            ],
          ),
        ])
        ..settle();
      expect(ledger.transfers, isEmpty);
      expect(lines(), [
        '03-02 * TRANSFER TO 55009876 | $kestrel -100.00 | $inTransit 99 | Expenses:Fees 1',
        apart.last,
      ]);
      expect(find('TRANSFER TO 55009876').head.links, ['mine']);
      isInOrder();
    });

    test('leaves nothing in transit once the transfer is gone', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-100.50', 'FAST')]),
        into,
      ]);
      final before = lines();
      final said = ledger.sayTheSame(idOf('FAST'), idOf('INWARD FUNDS'))!;
      ledger.categorise({idOf('INWARD FUNDS'): 'Expenses:Fees'});
      expect(lines(), [
        '03-02 * FAST | $kestrel -100.50 | $inTransit 100.50',
        '03-04 * INWARD FUNDS | $osprey 100.00 | $inTransit -100.50 | Expenses:Fees 0.50',
      ]);
      isInOrder();
      ledger
        ..undo(said.id)
        ..settle();
      expect(lines(), [
        before.first,
        '03-04 ! INWARD FUNDS | $osprey 100.00 | $incomeToReview -100.50 | Expenses:Fees 0.50',
      ]);
      isInOrder();

      // The fee is still there when they belong together again.
      ledger.sayTheSame(idOf('FAST'), idOf('INWARD FUNDS'));
      expect(lines().last, startsWith('03-04 * '));
      expect(ledger.book.balances()['Expenses:Fees'], {'SGD': d('0.5')});
      isInOrder();
    });

    test('leaves the other side to be sorted out if it is deleted', () {
      ledger.importStatements([out, into]);
      ledger
        ..delete('Delete', [idOf('TRANSFER TO 55009876')])
        ..settle();
      expect(lines(), [apart.last]);
      isInOrder();
    });

    test('is a transfer once the row of the other account they chose is there', () {
      ledger
        ..importStatements([
          out,
          ospreyFile([row('2026-01-05', '5.00', 'INTEREST')], name: 'old'),
        ])
        ..save('Edit', [
          edited(
            find('TRANSFER TO 55009876'),
            postings: [
              Posting(kestrel, number: d('-100.00'), currency: 'SGD'),
              Posting(osprey, number: d('100.00'), currency: 'SGD'),
            ],
          ),
        ])
        ..settle();
      expect(ledger.book.balances()[osprey], {'SGD': d('105')});
      final batch = ledger.importStatements([
        ospreyFile([row('2026-03-05', '100.00', 'INWARD FUNDS')]),
      ]).batch!;
      expect(ledger.transfers.single.reason, MatchReason.written);
      expect(lines().skip(1), [
        paired.first,
        '03-05 * INWARD FUNDS | $osprey 100.00 | $inTransit -100.00',
      ]);
      expect(ledger.book.balances()[osprey], {'SGD': d('105')});
      isInOrder();
      ledger
        ..undo(batch.id)
        ..settle();
      expect(lines().last, contains('$osprey 100.00'));
      expect(ledger.book.balances()[osprey], {'SGD': d('105')});
      isInOrder();
    });
  });

  group('What a person entered', () {
    final books = kestrelFile([row('2026-03-04', '-12.00', 'ACORN BOOKS 123')]);
    const both = '03-04 * Acorn: Lunch | $kestrel -12.00 | Expenses:Food 12 | #trip';
    final lunch = typed('2026-03-02', kestrel, '-12', 'Expenses:Food', payee: 'Acorn');

    test('counts once when the bank’s row comes, and comes back with everything if it goes', () {
      ledger.importStatements([
        kestrelFile([row('2026-01-02', '1.00', 'INTEREST')], name: 'a'),
      ]);
      final id = enter(lunch), before = saved(ledger);
      expect(lines(), hasLength(2));
      final batch = ledger.importStatements([books]).batch!;
      expect(lines().last, both);
      expect(lines(), hasLength(2));
      final t = find('Lunch');
      expect(t.head.links, ['receipt-1']);
      expect((t.head.meta['purchased']! as DayValue).day.iso, '2026-03-02');
      expect(ledger.evidenceFor(t.id!), hasLength(1));
      final TypedMatch(typed: mine, row: theirs, :reason) = ledger.typedMatches.single;
      expect((mine, theirs, reason), (id, t.id, MatchReason.written));
      expect((ledger.entry(id)! as Transaction).narration, 'Lunch');
      isInOrder();
      ledger
        ..undo(batch.id)
        ..settle();
      expect(saved(ledger), before);
    });

    test('counts once if the row was there before', () {
      ledger.importStatements([books]);
      enter(typed('2026-02-26', kestrel, '-12', 'Expenses:Food', text: 'Too early'));
      expect(ledger.typedMatches, isEmpty);
      enter(lunch);
      expect(lines(), [contains('Too early'), both]);
      isInOrder();
    });

    test('is asked about if the amount is only close, and then the bank’s amount counts', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-04', '-96.55', 'HOTEL')]),
      ]);
      final id = enter(
        typed(
          '2026-03-02',
          kestrel,
          '-96.00',
          '',
          others: [
            Posting('Expenses:Food', number: d('16.00'), currency: 'SGD'),
            Posting('Expenses:Travel', number: d('80.00'), currency: 'SGD'),
          ],
        ),
      );
      expect(lines(), hasLength(2));
      final MatchQuestion(:kind, :about, :candidates) = ledger.matchQuestions.single;
      expect(
        [kind, about, candidates],
        [
          MatchKind.typed,
          id,
          [idOf('HOTEL')],
        ],
      );
      ledger.sayTheSame(about, candidates.single);
      expect(lines(), [
        '03-04 * Lunch | $kestrel -96.55 | Expenses:Food 16.00 | Expenses:Travel 80.55 | #trip',
      ]);
      expect(ledger.typedMatches.single.reason, MatchReason.said);
      isInOrder();
    });

    test('is asked about if the row has a category already, which stays', () {
      ledger.importStatements([books]);
      final t = find('ACORN BOOKS 123');
      ledger.save('Edit', [
        Open(Head(Day(2020, 1, 1)), 'Expenses:Books'),
        edited(
          t,
          postings: [
            t.postings.first,
            Posting('Expenses:Books', number: d('12.00'), currency: 'SGD'),
          ],
        ),
      ]);
      enter(lunch);
      expect([lines(), ledger.typedMatches], [hasLength(2), isEmpty]);
      final MatchQuestion(:about, :candidates) = ledger.matchQuestions.single;
      ledger.sayTheSame(about, candidates.single);
      expect(lines(), ['03-04 * Acorn: Lunch | $kestrel -12.00 | Expenses:Books 12.00 | #trip']);
      isInOrder();
    });

    test('is asked about if two entries fit one row, or two rows one entry', () {
      ledger.importStatements([books]);
      final ids = [
        for (final text in ['One', 'Two'])
          enter(typed('2026-03-02', kestrel, '-12', 'Expenses:Food', text: text)),
      ];
      expect(lines(), hasLength(3));
      final question = ledger.matchQuestions.single;
      expect([question.about, question.candidates], [idOf('ACORN BOOKS 123'), ids]);
      ledger.sayTheSame(question.about, ids.first);
      expect(lines().map((line) => line.substring(8, 11)), ['Two', 'One']);
      // The one who said it was wrong.
      final first = ledger.typedMatches.single.row;
      ledger.sayTheSame(first, ids.last);
      expect(lines().map((line) => line.substring(8, 11)), ['One', 'Two']);
      isInOrder();

      ledger
        ..delete('Delete', [ids.first])
        ..importStatements([
          kestrelFile([row('2026-03-03', '-12.00', 'ACORN BOOKS 9')], name: 'b'),
        ]);
      expect(lines(), hasLength(2));
      expect(ledger.matchQuestions, isEmpty);
      ledger.sayNotTheSame(first, [ids.last]);
      expect(ledger.typedMatches.single.row, isNot(first));
      isInOrder();
    });

    test('goes with its row, comes back with an undo, and goes again with a redo', () {
      ledger.importStatements([books]);
      enter(lunch);
      final matched = saved(ledger);
      final deleted = ledger.delete('Delete', [ledger.typedMatches.single.row])!;
      ledger.settle();
      final after = saved(ledger), back = ledger.undo(deleted.id).batch!;
      expect(lines(), [both]);
      ledger.settle();
      expect(saved(ledger), matched);
      expect(ledger.undo(back.id).skipped, isEmpty);
      ledger.settle();
      expect(lines(), isEmpty);
      expect(saved(ledger), after);
    });

    test('can still be edited and deleted, on either side', () {
      ledger.importStatements([books]);
      final id = enter(lunch);
      Transaction mine() => ledger.entry(id)! as Transaction;
      Transaction shown() => ledger.entries.whereType<Transaction>().single;
      ledger
        ..save('Edit', [edited(mine(), narration: 'Dinner')])
        ..settle();
      expect(shown().narration, 'Dinner');
      ledger
        ..save('Edit', [
          Open(Head(Day(2020, 1, 1)), 'Expenses:Fun'),
          edited(
            shown(),
            postings: [
              shown().postings.first,
              Posting('Expenses:Fun', number: d('12'), currency: 'SGD'),
            ],
          ),
        ])
        ..settle();
      expect(lines(), ['03-04 * Acorn: Dinner | $kestrel -12.00 | Expenses:Fun 12 | #trip']);
      isInOrder();

      // Then the import is taken back. The row stays, because a person changed it.
      final batch = ledger.changes.log().lastWhere((b) => b.label.startsWith('Imported'));
      ledger
        ..undo(batch.id)
        ..settle();
      expect(lines(), hasLength(1));
      ledger
        ..importStatements([books])
        ..delete('Delete', [shown().id!])
        ..settle();
      expect(lines(), isEmpty);
      isInOrder();
    });

    test('leaves the row as it was when it is changed to another amount, or deleted', () {
      ledger.importStatements([books]);
      final before = lines(), id = enter(lunch);
      final batch = ledger.save('Edit', [
        edited(
          ledger.entry(id)! as Transaction,
          postings: [
            Posting(kestrel, number: d('-50'), currency: 'SGD'),
            const Posting('Expenses:Food'),
          ],
        ),
      ])!;
      ledger.settle();
      expect(lines(), containsAll(before));
      expect(lines(), hasLength(2));
      ledger
        ..undo(batch.id)
        ..settle();
      expect(lines(), [both]);
      ledger
        ..delete('Delete', [id])
        ..settle();
      expect(lines(), before);
      isInOrder();
    });

    test('is one transfer with no, one or both files there', () {
      final transfer = typed(
        '2026-03-02',
        kestrel,
        '-100.50',
        '',
        text: 'Savings',
        others: [
          Posting(osprey, number: d('100.00'), currency: 'SGD'),
          Posting('Expenses:Fees', number: d('0.50'), currency: 'SGD'),
        ],
      );
      final a = kestrelFile([row('2026-03-03', '-100.50', 'FAST')]);
      final b = ospreyFile([row('2026-03-04', '100.00', 'INWARD FUNDS')]);
      // So that the accounts have their names.
      final early = [
        kestrelFile([row('2026-01-02', '0.00', 'NOTHING')], name: 'x'),
        ospreyFile([row('2026-01-02', '0.00', 'NOTHING')], name: 'y'),
      ];
      for (final files in [
        <StatementFile>[],
        [a],
        [b],
        [a, b],
        [b, a],
      ]) {
        for (final isFirst in [true, false]) {
          final other = another()..importStatements(early);
          if (isFirst) enter(transfer, other);
          for (final file in files) {
            other.importStatements([file]);
          }
          if (!isFirst) enter(transfer, other);
          final held = other.book.balances();
          expect(
            [held[kestrel], held[osprey], held['Expenses:Fees'], held[inTransit]],
            [
              {'SGD': d('-100.50')},
              {'SGD': d('100')},
              {'SGD': d('0.5')},
              null,
            ],
          );
          expect(lines(other), hasLength(files.length == 2 ? 2 : 1));
          expect(other.transfers, hasLength(files.length == 2 ? 1 : 0));
          expect(other.typedMatches, hasLength(files.isEmpty ? 0 : 1));
          expect(other.matchQuestions, isEmpty);
          isInOrder(other);
        }
      }
      // Two people can enter it, one for each row, and the fee still counts once.
      ledger.importStatements([a, b]);
      final [from, to] = [idOf('FAST'), idOf('INWARD FUNDS')];
      final ids = [enter(transfer), enter(transfer)];
      ledger
        ..sayTheSame(ids.first, from)
        ..sayTheSame(ids.last, to)
        ..sayTheSame(from, to);
      expect(ledger.typedMatches, hasLength(2));
      expect(ledger.transfers, hasLength(1));
      expect(ledger.book.balances()['Expenses:Fees'], {'SGD': d('0.5')});
      isInOrder();
    });

    test('says who is right when two people enter it on two devices', () {
      final other = another();
      ledger.importStatements([books]);
      exchange(ledger, other);
      enter(typed('2026-03-02', kestrel, '-12', 'Expenses:Food', text: 'Mine'));
      enter(typed('2026-03-03', kestrel, '-12', 'Expenses:Food', text: 'Yours'), other);
      exchange(ledger, other);
      ledger.settle();
      other.settle();
      exchange(ledger, other);
      expect(saved(other), saved(ledger));
      expect(lines(), hasLength(3));
      expect(ledger.matchQuestions.single.candidates, hasLength(2));
      isInOrder();
      isInOrder(other);
    });

    test('is found when it comes from a ledger that another program wrote', () {
      ledger.importStatements([books]);
      ledger.renameAccount(kestrel, 'Assets:Bank');
      final path = '${Directory.systemTemp.createTempSync('matches').path}/own.beancount';
      File(path).writeAsStringSync('''
2020-01-01 open Expenses:Books
2026-03-03 * "Acorn" "Atlas" #gift
  Expenses:Books  12.00 SGD
  Assets:Bank
''');
      ledger.importBeancount(path);
      File(path).parent.deleteSync(recursive: true);
      expect(lines(), ['03-04 * Acorn: Atlas | Expenses:Books 12.00 | Assets:Bank -12.00 | #gift']);
      isInOrder();
    });
  });

  group('A Beancount export', () {
    final two = ospreyFile([
      row('2026-03-02', '100.00', 'INWARD ONE'),
      row('2026-03-03', '100.00', 'INWARD TWO'),
      row('2026-03-10', '-30.00', 'TO 700001234'),
      row('2026-03-20', '-8.00', 'KOPI'),
    ]);
    final files = [
      kestrelFile([
        row('2026-03-02', '-100.00', 'TRANSFER TO 55009876'),
        row('2026-03-11', '30.00', 'BACK'),
        row('2026-03-12', '-12.00', 'ACORN'),
      ]),
      two,
    ];

    StatementFile books({required String day}) =>
        kestrelFile([row(day, '-12.00', 'ACORN BOOKS')], name: day);

    /// With a transfer found, one said, and two entries that are kept apart from the row.
    void fill() {
      ledger.importStatements(files);
      ledger.sayTheSame(idOf('TRANSFER TO 55009876'), idOf('INWARD TWO'));
      enter(typed('2026-03-11', kestrel, '-12', 'Expenses:Food'));
      final other = enter(typed('2026-03-19', osprey, '-8', 'Expenses:Food', text: 'Tea'));
      ledger.sayNotTheSame(ledger.typedMatches.last.row, [other]);
      expect(ledger.transfers, hasLength(2));
      expect(lines(), hasLength(8));
      isInOrder();
    }

    List<(String, String)> pairs(Ledger of) => [for (final t in of.transfers) (t.from, t.to)];

    test('has all of it for a new ledger, with and without the files', () {
      fill();
      final text = ledger.exportBeancount();
      for (final with_ in [
        <StatementFile>[],
        [files.first],
        [two],
        files,
        [...files.reversed],
      ]) {
        final copy = restored(files: with_);
        expect(lines(copy), lines());
        expect(pairs(copy), pairs(ledger));
        expect(copy.exportBeancount(), text);
        isInOrder(copy);
      }
      // The files can also be there first.
      final later = another()..importStatements(files);
      restored(into: later);
      expect(lines(later), lines());
      expect(pairs(later), pairs(ledger));
      isInOrder(later);
    });

    test('changes nothing when it is brought back, however old it is', () {
      ledger.importStatements([files.first]);
      final early = ledger.exportBeancount();
      enter(typed('2026-03-11', kestrel, '-12', 'Expenses:Food'));
      ledger.importStatements([two]);
      final before = saved(ledger);
      restored(into: ledger, text: early);
      expect(saved(ledger), before);
      restored(into: ledger);
      expect(saved(ledger), before);
      isInOrder();
    });

    test('says nothing new about what stands for an entry that is kept apart from another', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-12.00', 'ONE'), row('2026-03-03', '-12.00', 'TWO')]),
      ]);
      final id = enter(typed('2026-03-02', kestrel, '-12', 'Expenses:Food'));
      ledger.sayNotTheSame(id, [idOf('ONE')]);
      expect(ledger.typedMatches, hasLength(1));
      final before = ledger.changes.log().length;
      restored(into: ledger);
      expect(ledger.changes.log(), hasLength(before));
    });

    test('has rows that no other row stands for', () {
      final other = another()..importStatements([books(day: '2026-03-02')]);
      restored(into: ledger, text: other.exportBeancount());
      ledger.importStatements([books(day: '2026-03-04')]);
      expect(lines(), hasLength(2));
      ledger.importStatements([books(day: '2026-03-02')]);
      expect(lines(), hasLength(2));
      isInOrder();
    });

    test('from before the match counts nothing twice', () {
      final other = another()
        ..importStatements([
          kestrelFile([row('2026-01-02', '1', 'I')]),
        ]);
      enter(typed('2026-03-11', kestrel, '-12', 'Expenses:Food'), other);
      restored(into: ledger, text: other.exportBeancount());
      ledger.importStatements(files);
      expect(ledger.typedMatches, hasLength(1));
      expect(ledger.book.balances()['Expenses:Food'], {'SGD': d('12')});
      isInOrder();
    });

    test('keeps the names that people gave', () {
      fill();
      ledger
        ..renameAccount(inTransit, 'Assets:Moving')
        ..renameAccount(expensesToReview, 'Expenses:Unsorted')
        ..renameAccount(osprey, 'Assets:Rainy-Day')
        ..settle();
      expect(ledger.transfers, hasLength(2));
      isInOrder();
      final copy = restored(files: files);
      expect(lines(copy), lines());
      expect(pairs(copy), pairs(ledger));
      isInOrder(copy);
    });
  });
}
