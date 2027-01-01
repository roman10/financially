/// What the ledger asks people, and what it does with the answers.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const kestrel = 'Assets:Kestrel:1234', osprey = 'Assets:Osprey:9876', card = 'Assets:Wren:3333';
const food = 'Expenses:Food', health = 'Expenses:Health', salary = 'Income:Salary';

StatementFile bankFile(String name, String bank, String number, List<StatementRow> rows) =>
    file(name, [statement(rows, bank: bank, number: number, ledgerAccount: 'Assets:$bank')]);

StatementFile kestrelFile(List<StatementRow> rows, [String name = 'kestrel.csv']) =>
    bankFile(name, 'Kestrel', '700001234', rows);
StatementFile ospreyFile(List<StatementRow> rows) =>
    bankFile('osprey.csv', 'Osprey', '55009876', rows);

Transaction entered(String day, String account, String amount, String other, String text) =>
    Transaction(
      Head(Day.parse(day)),
      narration: text,
      postings: [
        Posting(account, number: d(amount), currency: 'SGD'),
        Posting(other, number: -d(amount), currency: 'SGD'),
      ],
    );

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  Transaction find(String text, {int nth = 0}) =>
      ledger.entries.whereType<Transaction>().where((t) => t.narration == text).elementAt(nth);
  String idOf(String text, {int nth = 0}) => find(text, nth: nth).id!;
  String forWhat(String text, {int nth = 0}) => find(text, nth: nth).postings.last.account;
  Batch? sort(Map<String, String> byText) =>
      ledger.categorise({for (final MapEntry(:key, :value) in byText.entries) idOf(key): value});

  /// Each question on one line.
  List<String> asked() => [
    for (final question in ledger.questions)
      switch (question) {
        WhichEntry(:final kind, :final about, :final candidates) =>
          '${kind.name}: ${about.entry.narration} or '
              '${candidates.map((c) => c.entry.narration).join(', ')}',
        WhatFor(:final about, suggestion: null) => '${about.entry.narration}: ?',
        WhatFor(:final about, :final suggestion?) =>
          '${about.entry.narration}: ${suggestion.account}${suggestion.isSure ? '' : '?'}'
              '${suggestion.basedOn == null ? '' : ' as on ${suggestion.basedOn!.day.iso}'}',
      },
  ];

  /// Nothing is left to settle, and the book is in order.
  void isInOrder() {
    expect(ledger.settle(), isNull);
    expect(ledger.book.problems.map((p) => '$p'), isEmpty);
  }

  void importText(String text, [Ledger? into]) {
    final folder = Directory.systemTemp.createTempSync('questions');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/old.beancount';
    File(path).writeAsStringSync(text);
    (into ?? ledger).importBeancount(path);
  }

  Day opened(String account) =>
      ledger.entries.whereType<Open>().singleWhere((open) => open.account == account).day;

  group('The questions', () {
    test('name an entry once, and ask what it was for only when no match can tell', () {
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-100.00', 'MOVED'),
          row('2026-03-03', '-4.50', 'KOPI TIAM'),
          row('2026-03-09', '-20.00', 'BOOK SHOP'),
        ]),
        ospreyFile([row('2026-03-02', '100.00', 'INWARD')]),
      ]);
      ledger.enter(
        'Enter',
        entered('2026-03-08', 'Assets:Cash', '20.90', kestrel, 'For my wallet'),
      );
      expect(asked(), [
        'transfer: MOVED or INWARD',
        'typed: For my wallet or BOOK SHOP',
        'KOPI TIAM: ?',
      ]);
      final about = ledger.questions.map((question) => question.about).toList();
      expect(
        [for (final m in about) '${m.account} ${m.amount} ${m.currency} ${m.isAtBank}'],
        ['$kestrel -100.00 SGD true', '$kestrel -20.90 SGD false', '$kestrel -4.50 SGD true'],
      );

      final [moved, typed] = ledger.questions.whereType<WhichEntry>().toList();
      ledger
        ..sayNotTheSame(moved.about.entry.id!, [moved.candidates.single.entry.id!])
        ..sayTheSame(typed.about.entry.id!, typed.candidates.single.entry.id!);
      expect(asked(), ['MOVED: ?', 'INWARD: ?', 'KOPI TIAM: ?']);
      isInOrder();
    });

    test('leave out investments, and what a person or a transfer has settled', () {
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-100.00', 'TO 55009876'),
          row('2026-03-03', '-50.00', 'BUY ACME', trade: trade('5', 'ACME', '10')),
          row('2026-03-04', '-4.50', 'KOPI TIAM'),
        ]),
        ospreyFile([row('2026-03-02', '100.00', 'INWARD')]),
      ]);
      expect(asked(), ['KOPI TIAM: ?']);
      sort({'KOPI TIAM': food});
      expect(asked(), isEmpty);

      final copy = Ledger.inMemory();
      addTearDown(copy.close);
      importText(ledger.exportBeancount(), copy);
      expect(copy.questions, isEmpty);
    });
  });

  group('Suggestions', () {
    final rows = kestrelFile([
      row('2026-03-02', '-4.50', 'KOPI TIAM 81234567'),
      row('2026-03-05', '-5.50', 'KOPI TIAM 91234567'),
      row('2026-03-08', '-6.50', 'KOPI TIAM 71234567'),
    ]);

    test('say which choice they are based on, and change nothing', () {
      ledger.importStatements([rows]);
      expect(asked(), everyElement(endsWith(': ?')));
      sort({'KOPI TIAM 81234567': food});
      final before = ledger.exportBeancount();
      expect(asked(), [
        'KOPI TIAM 91234567: $food? as on 2026-03-02',
        'KOPI TIAM 71234567: $food? as on 2026-03-02',
      ]);
      expect((ledger.settle(), ledger.exportBeancount()), (null, before));
      sort({'KOPI TIAM 91234567': food});
      expect(asked(), ['KOPI TIAM 71234567: $food as on 2026-03-05']);
    });

    test('learn from the bank’s text for what a person typed, once', () {
      ledger.importStatements([rows]);
      ledger.enter('Enter', entered('2026-03-02', kestrel, '-4.50', food, 'Breakfast'));
      expect(ledger.typedMatches, hasLength(1));
      expect(asked(), [
        'KOPI TIAM 91234567: $food? as on 2026-03-02',
        'KOPI TIAM 71234567: $food? as on 2026-03-02',
      ]);
    });

    test('learn from Beancount files, but not from what is split or an investment', () {
      importText('''
2025-01-01 open $kestrel
2025-01-01 open Assets:Broker
2025-01-01 open $food
2025-01-01 open $health
2025-02-01 * "Kopi Tiam" "Breakfast"
  $food      4.00 SGD
  $kestrel
2025-02-02 * "Book Shop"
  $food      4.00 SGD
  $health    4.00 SGD
  $kestrel
2025-02-03 * "Acme shares"
  Assets:Broker  1 ACME {4.00 SGD}
  $kestrel      -4.00 SGD
''');
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-4.50', 'KOPI TIAM'),
          row('2026-03-03', '-4.50', 'BOOK SHOP'),
          row('2026-03-04', '-4.50', 'ACME SHARES'),
        ]),
      ]);
      expect(asked(), ['KOPI TIAM: $food? as on 2025-02-01', 'BOOK SHOP: ?', 'ACME SHARES: ?']);
    });

    test('don’t learn from what the app found itself', () {
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-100.00', 'TO 55009876'),
          row('2026-04-02', '-70.00', 'TO 55009876'),
        ]),
        ospreyFile([row('2026-03-02', '100.00', 'INWARD')]),
      ]);
      expect(ledger.transfers, hasLength(1));
      expect(asked(), ['TO 55009876: ?']);
    });

    test('don’t learn from what an AI app filed until a person says the same', () {
      ledger.importStatements([rows]);
      String said() => asked().last;
      final before = asked();
      final first = (ledger.questions.first as WhatFor).about.entry.id!;
      final batch = ledger.changes.byAgent('Helper', () => ledger.categorise({first: food}))!;
      expect(asked(), before.skip(1));
      final other = ledger.changes.byAgent('Helper', () => ledger.categorise({first: health}));
      expect(asked(), before.skip(1));
      ledger.undo(other!.id);
      expect(asked(), before.skip(1), reason: 'What it did first counts again.');
      ledger.categorise({first: health});
      expect(said(), contains(health));
      ledger.undo(batch.id);
      expect(said(), contains(health));
    });

    test('of another bank account are never sure, because its row may still come', () {
      ledger.importStatements([
        kestrelFile([
          for (var month = 1; month < 5; month++) row('2026-0$month-02', '-100.00', 'SAVINGS PLAN'),
        ]),
        ospreyFile([row('2026-06-02', '100.00', 'SAVINGS PLAN')]),
      ]);
      ledger.categorise({for (var n = 0; n < 3; n++) idOf('SAVINGS PLAN', nth: n): osprey});
      // The last one is in that account itself.
      expect(asked(), ['SAVINGS PLAN: $osprey? as on 2026-03-02', 'SAVINGS PLAN: ?']);
    });
  });

  group('A payment with the number of a card', () {
    const wren = 'Liabilities:Wren:Card:3333', text = 'BILL PAYMENT 4000111122223333';
    StatementFile cardFile(List<StatementRow> rows) => file('card.csv', [
      statement(
        rows,
        bank: 'Wren',
        number: '4000111122223333',
        ledgerAccount: 'Liabilities:Wren:Card',
      ),
    ]);
    final paid = kestrelFile([row('2026-03-02', '-500.00', text)]);
    final bought = row('2026-02-10', '-20.00', 'BOOK SHOP');

    test('is suggested for the card, and never sure', () {
      ledger.importStatements([
        paid,
        cardFile([bought]),
      ]);
      expect(asked(), ['BOOK SHOP: ?', '$text: $wren?']);
      sort({text: wren});
      expect(asked(), ['BOOK SHOP: ?']);
      expect(ledger.book.balances()[wren], {'SGD': d('480')});
      isInOrder();
      // Its own row is the other side once it is there, so the money counts once.
      ledger.importStatements([
        cardFile([bought, row('2026-03-04', '500.00', 'PAYMENT THANK YOU')]),
      ]);
      expect(ledger.transfers, hasLength(1));
      expect(ledger.book.balances()[wren], {'SGD': d('480')});
      isInOrder();
    });

    test('is asked about with the card’s row that could be the other side', () {
      ledger.importStatements([
        paid,
        cardFile([row('2026-03-10', '500.00', 'PAYMENT THANK YOU')]),
      ]);
      expect(asked(), ['transfer: $text or PAYMENT THANK YOU']);
    });

    test('isn’t for another number, for money that came in, or if it was filed twice before', () {
      ledger.importStatements([
        cardFile([bought]),
        kestrelFile([
          row('2026-03-02', '-500.00', 'BILL PAYMENT 4000111122224444'),
          row('2026-03-03', '500.00', 'REFUND 4000111122223333'),
        ]),
      ]);
      expect(asked(), everyElement(endsWith(': ?')));

      ledger.importStatements([
        kestrelFile([
          for (var month = 4; month < 7; month++) row('2026-0$month-02', '-500.00', text),
        ], 'later.csv'),
      ]);
      ledger.categorise({for (var n = 0; n < 2; n++) idOf(text, nth: n): food});
      expect(asked().last, '$text: $food as on 2026-05-02');
    });
  });

  group('What the money was for', () {
    setUp(
      () => ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-4.50', 'KOPI TIAM'),
          row('2026-03-05', '-60.00', 'CLINIC'),
          row('2026-03-08', '900.00', 'ACME PAYROLL'),
        ]),
      ]),
    );

    test('is saved for many entries at once, and one undo takes it back', () {
      final before = ledger.exportBeancount();
      final batch = sort({'KOPI TIAM': food, 'CLINIC': health, 'ACME PAYROLL': salary})!;
      expect([for (final t in ledger.entries.whereType<Transaction>()) t.flag], ['*', '*', '*']);
      expect(ledger.book.balances(), {
        kestrel: {'SGD': d('835.5')},
        food: {'SGD': d('4.5')},
        health: {'SGD': d('60')},
        salary: {'SGD': d('-900')},
      });
      isInOrder();
      expect(sort({'CLINIC': health}), isNull);
      ledger
        ..undo(batch.id)
        ..settle();
      expect(ledger.exportBeancount(), before);
    });

    test('opens accounts for as long as something uses them', () {
      final first = sort({'CLINIC': health})!;
      expect(opened(health), Day(2026, 3, 1));
      sort({'KOPI TIAM': health});
      ledger
        ..undo(first.id)
        ..settle();
      expect((forWhat('CLINIC'), forWhat('KOPI TIAM')), (expensesToReview, health));
      isInOrder();
      sort({'KOPI TIAM': food});
      expect(ledger.entries.whereType<Open>().map((open) => open.account), isNot(contains(health)));
      isInOrder();
    });

    test('opens an account earlier than a person did if it has to', () {
      ledger.save('Open', [Open(Head(Day(2026, 3, 5)), health)]);
      sort({'CLINIC': health});
      expect(opened(health), Day(2026, 3, 5));
      final batch = sort({'KOPI TIAM': health})!;
      expect(opened(health), Day(2026, 3, 2));
      isInOrder();
      ledger
        ..undo(batch.id)
        ..settle();
      expect(opened(health), Day(2026, 3, 5));
    });

    test('can be another account of theirs, and then the bank’s other row is found', () {
      sort({'CLINIC': osprey});
      ledger.importStatements([
        ospreyFile([row('2026-03-05', '60.00', 'INWARD')]),
      ]);
      expect(ledger.transfers.single.reason, MatchReason.written);
      expect(asked(), ['KOPI TIAM: ?', 'ACME PAYROLL: ?']);
      isInOrder();
    });

    test('takes a row out of a transfer, and goes to what stands for a typed entry', () {
      ledger.importStatements([
        ospreyFile([row('2026-03-05', '60.00', 'KESTREL 700001234')]),
      ]);
      expect(ledger.transfers, hasLength(1));
      sort({'CLINIC': health});
      expect(ledger.transfers, isEmpty);
      expect(asked(), ['KOPI TIAM: ?', 'KESTREL 700001234: ?', 'ACME PAYROLL: ?']);

      final typed = entered('2026-03-02', kestrel, '-4.50', food, 'Breakfast');
      final saved = ledger.enter('Enter', typed).changes;
      final id = saved.singleWhere((change) => change.patch['type'] == 'transaction').id;
      ledger.categorise({id: health});
      expect(ledger.typedMatches.single.typed, id);
      expect(forWhat('Breakfast'), health);
      sort({'Breakfast': food});
      ledger.categorise({id: health});
      expect(forWhat('Breakfast'), health);
      isInOrder();
    });

    test('is refused in one sentence when it can’t be', () {
      importText('''
2026-01-01 open Assets:Broker
2026-01-01 open Assets:Cash
2026-02-03 * "Acme shares"
  Assets:Broker  1 ACME {4.00 SGD}
  Assets:Cash   -4.00 SGD
2026-02-04 * "Groceries and pills"
  $food      4.00 SGD
  $health    4.00 SGD
  Assets:Cash
''');
      final before = ledger.exportBeancount();
      void refuses(String text, String account, String reason) => expect(
        () => sort({'KOPI TIAM': food, text: account}),
        throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains(reason))),
      );
      refuses('CLINIC', expensesToReview, 'what nobody has sorted out');
      refuses('CLINIC', kestrel, 'already in or out of $kestrel');
      refuses('CLINIC', 'Expenses:health', 'such as Assets:Cash');
      refuses('Groceries and pills', health, 'split over $food and $health');
      refuses('Acme shares', health, 'an investment');
      expect(ledger.exportBeancount(), before);
    });
  });

  test('An entry typed without a bank file opens what it uses', () {
    final open = ledger.save('Open', [Open(Head(Day(2026, 3, 5)), kestrel)])!;
    final batch = ledger.enter('Enter', entered('2026-03-02', kestrel, '-4.50', food, 'Lunch'));
    expect((opened(kestrel), opened(food)), (Day(2026, 3, 2), Day(2026, 3, 1)));
    isInOrder();
    ledger
      ..undo(batch.id)
      ..undo(open.id)
      ..settle();
    expect(ledger.entries, isEmpty);
  });

  test('An account that a Beancount file never opened stays a problem', () {
    importText('''
2026-01-01 open Assets:Cash
2026-02-04 * "Lunch"
  $food      4.00 SGD
  Assets:Cash
''');
    ledger.settle();
    expect(ledger.book.problems, hasLength(1));
  });

  test('what was paid through a service is never sure, unless the text names the shop', () {
    for (final (text, isSure) in [
      ('PAYNOW - SUPPORTED BY 2C2P PTE', false),
      ('OWL SHOP SUPPORTED BY 2C2P PTE', true),
    ]) {
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importStatements([
        kestrelFile([for (var i = 1; i < 6; i++) row('2026-03-0$i', '-9.90', text)]),
      ]);
      final ids = [for (final question in other.questions) question.about.entry.id!];
      other.categorise({for (final id in ids.take(4)) id: food});
      final WhatFor(:suggestion) = other.questions.single as WhatFor;
      expect((suggestion!.account, suggestion.isSure), (food, isSure), reason: text);
    }
  });

  group('A split', () {
    List<String> postingsOf(String text) => [
      for (final Posting(:account, :number) in find(text).postings) '$account $number',
    ];

    test('gives each category its part, and can be changed', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-40.00', 'MARKET'), row('2026-03-03', '9.00', 'BACK')]),
      ]);
      expect(ledger.partsOf(idOf('MARKET')), {'Expenses:To-Review': d('40.00')});
      ledger.split(idOf('MARKET'), {food: d('30.50'), health: d('9.50')});
      expect(postingsOf('MARKET'), ['$kestrel -40.00', '$food 30.50', '$health 9.50']);
      expect(find('MARKET').flag, '*');
      expect(ledger.partsOf(idOf('MARKET')), {food: d('30.50'), health: d('9.50')});
      expect(asked(), ['BACK: ?']);
      isInOrder();

      ledger.split(idOf('MARKET'), {food: d('10'), health: d('30')});
      expect(ledger.partsOf(idOf('MARKET')), {food: d('10'), health: d('30')});
      // All of it for one again, which can then be filed as usual.
      ledger.split(idOf('MARKET'), {food: d('40.00')});
      sort({'MARKET': health});
      expect(postingsOf('MARKET'), ['$kestrel -40.00', '$health 40.00']);

      ledger.split(idOf('BACK'), {food: d('4'), salary: d('5')});
      expect(postingsOf('BACK'), ['$kestrel 9.00', '$food -4', '$salary -5']);
      isInOrder();
    });

    test('lasts when its file comes again, and is no answer for the next one', () {
      final market = row('2026-03-02', '-40.00', 'MARKET');
      ledger.importStatements([
        kestrelFile([market]),
      ]);
      ledger.split(idOf('MARKET'), {food: d('30'), health: d('10')});
      ledger.importStatements([
        kestrelFile([market, row('2026-03-09', '-40.00', 'MARKET')], 'later.csv'),
      ]);
      expect(postingsOf('MARKET'), ['$kestrel -40.00', '$food 30', '$health 10']);
      expect(asked(), ['MARKET: ?']);
      isInOrder();
    });

    test('of what a person entered goes to the bank’s row for it', () {
      ledger.enter('Added', entered('2026-03-02', kestrel, '-40.00', food, 'Market'));
      ledger.importStatements([
        kestrelFile([row('2026-03-03', '-40.00', 'MARKET 123')]),
      ]);
      final typed = ledger.typedMatches.single.typed;
      ledger.split(typed, {food: d('30'), health: d('10')});
      expect(ledger.partsOf(typed), {food: d('30'), health: d('10')});
      expect(ledger.typedMatches, hasLength(1));
      isInOrder();
    });

    test('has to come to all of the money, in categories', () {
      ledger.importStatements([
        kestrelFile([row('2026-03-02', '-40.00', 'MARKET')]),
      ]);
      final id = idOf('MARKET');
      for (final parts in [
        {food: d('30'), health: d('9')},
        {food: d('50'), health: d('-10')},
        {food: d('40'), health: d('0')},
        {food: d('30'), 'Assets:Cash': d('10')},
        {food: d('30'), expensesToReview: d('10')},
        <String, Decimal>{},
      ]) {
        expect(() => ledger.split(id, parts), throwsArgumentError, reason: '$parts');
      }
      expect(ledger.partsOf(id), {expensesToReview: d('40.00')});
    });

    test('is not for a transfer, nor for money that went to another own account', () {
      ledger.importStatements([
        kestrelFile([
          row('2026-03-02', '-100.00', 'TRANSFER TO 55009876'),
          row('2026-03-05', '-20.00', 'ATM'),
        ]),
        ospreyFile([row('2026-03-02', '100.00', 'IN')]),
      ]);
      sort({'ATM': 'Assets:Cash'});
      for (final text in ['TRANSFER TO 55009876', 'IN', 'ATM']) {
        expect(ledger.partsOf(idOf(text)), isNull, reason: text);
        expect(() => ledger.split(idOf(text), {food: d('20')}), throwsArgumentError);
      }
      expect(ledger.partsOf('nothing'), isNull);
    });
  });
}
