import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

import 'files.dart';

void main() {
  final today = Demo.defaultToday, month = Demo().lastMonth;
  late Ledger demo;
  setUpAll(() => Demo().fill(demo = Ledger.inMemory()));
  tearDownAll(() => demo.close());

  TransactionList list(Ledger ledger, TransactionFilter filter) =>
      TransactionsQuery(filter, today: today).answer(LedgerNow(ledger));
  TransactionDetail detail(Ledger ledger, String id) =>
      TransactionDetailQuery(id, today: today).answer(LedgerNow(ledger))!;
  TransactionRow only(Ledger ledger, TransactionFilter filter) => list(ledger, filter).rows.single;
  Ledger fresh() {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    return ledger;
  }

  Transaction spent(String payee, Map<String, String> amounts, [Day? day]) => Transaction(
    Head(day ?? month.first),
    payee: payee,
    postings: [
      for (final MapEntry(key: account, value: amount) in amounts.entries)
        Posting(
          account,
          number: Decimal.parse(amount.split(' ').first),
          currency: amount.split(' ').elementAtOrNull(1) ?? 'SGD',
        ),
    ],
  );
  Decimal amountOf(String text) =>
      Decimal.parse(text.replaceAll('−', '-').replaceAll(RegExp(r'[^\d.-]'), ''));

  test('the rows of an account lead from what it held at first to what it holds now', () {
    final book = demo.book, opening = <(String, String), Decimal>{};
    for (final done in book.transactions.where((done) => done.entry is Pad)) {
      for (final BookedPosting(:account, :currency, :number) in done.postings) {
        opening[(account, currency)] = number;
      }
    }
    var checked = 0;
    for (final BankAccountState(:name, :currency, :onlyTrades) in demo.bankAccounts) {
      if (onlyTrades || name == 'Assets:Wise' || name == 'Assets:DBS:2225') continue;
      final rows = list(demo, TransactionFilter(account: name)).rows;
      final sum = rows.fold(
        opening[(name, currency)] ?? Decimal.zero,
        (sum, row) => sum + amountOf(row.amount),
      );
      expect(sum, book.balances()[name]?[currency], reason: name);
      checked++;
    }
    expect(checked, 5);
  });

  test('a transfer is one row, and has a sign where only one of its accounts is shown', () {
    final Transfer(:from, :to) = demo.transfers.last;
    final row = list(demo, const TransactionFilter()).rows.singleWhere((row) => row.isAbout(from));
    expect(row.isAbout(to), isTrue);
    expect((row.purpose, row.isTransfer, row.cameIn), ('Transfer', true, false));
    expect(row.account, matches(' to '));
    expect(row.amount, isNot(anyOf(startsWith('+'), startsWith('−'))));

    for (final (id, sign, word) in [(from, '−', 'To '), (to, '+', 'From ')]) {
      final account = demo.movementOf(id)!.account;
      final here = list(demo, TransactionFilter(account: account)).rows;
      final side = here.singleWhere((row) => row.isAbout(from));
      expect(side.amount, '$sign${row.amount}');
      expect(side.account, startsWith(word));
    }

    final both = detail(demo, to);
    expect(both.entryId, from);
    expect(both.heading, 'Moved');
    expect([for (final (name, _) in both.parts) name.split(' ').first], ['From', 'To']);
    expect(both.sources, hasLength(2));
    expect(both.postings, hasLength(4));
    expect(both.filed, isNull);
    expect(both.match, (entryId: from, otherId: to, isTransfer: true));
  });

  test('a category shows its part of each transaction, and what is usual', () {
    final ledger = fresh();
    for (var back = 4; back >= 1; back--) {
      final day = (month + -back).first;
      ledger.enter('A', spent('Shop', {'Expenses:Food:Meat': '50', 'Assets:Cash': '-50'}, day));
    }
    ledger
      ..enter(
        'A',
        spent('Market', {'Expenses:Food': '30.5', 'Expenses:Home': '9.5', 'Assets:Cash': '-40'}),
      )
      ..enter('A', spent('Market', {'Expenses:Food': '-10', 'Assets:Cash': '10'}))
      ..enter('A', spent('Trip', {'Expenses:Food:Meat': '7 USD', 'Assets:Cash': '-7 USD'}))
      ..enter('A', spent('Cinema', {'Expenses:Fun': '12', 'Assets:Cash': '-12'}));
    final TransactionList(:rows, :about) = list(
      ledger,
      TransactionFilter(category: 'Expenses:Food', period: month.only),
    );
    expect(
      {for (final row in rows) (row.purpose, row.amount)},
      {('Part of 40.00', '−30.50'), ('Food', '+10.00'), ('Meat', r'−US$7.00')},
    );
    expect(about!.title, 'Food in ${month.name}');
    // The first month may not be whole, and what is in another currency isn't hidden.
    expect(about.text, r'3 transactions, S$20.50 and US$7.00. A usual month is S$50.');

    final all = list(ledger, TransactionFilter(category: 'Expenses', period: month.only)).about!;
    expect(
      (all.title, all.text),
      ('Spending in ${month.name}', r'4 transactions, S$42.00 and US$7.00. A usual month is S$50.'),
    );
  });

  test('several months at once, with what each of them comes to', () {
    final ledger = fresh();
    for (final (back, amount) in [(3, '50'), (2, '10'), (1, '20'), (0, '30.30')]) {
      ledger.enter(
        'A',
        spent('Market', {'Expenses:Food': amount, 'Assets:Cash': '-$amount'}, (month + -back).last),
      );
    }
    AboutFilter about(MonthRange period) =>
        list(ledger, TransactionFilter(category: 'Expenses:Food', period: period)).about!;
    final three = MonthRange(month + -2, month), one = about(three);
    expect(one.title, 'Food from September to November');
    expect(one.text, r'3 transactions, S$60.30. That is S$20 a month.');
    // The first and the last day are both in it.
    expect(
      [
        for (final day in [
          three.first.first.addDays(-1),
          three.first.first,
          month.last,
          month.last.addDays(1),
        ])
          three.has(day),
      ],
      [false, true, true, false],
    );
    // Months that aren't in the ledger have no average.
    expect(about(MonthRange.year(2030)).title, 'Food in 2030');
    expect(about(MonthRange.year(2030)).text, r'4 transactions, S$110.30.');
    expect(about(MonthRange(month + -12, month)).title, 'Food from November 2029 to November 2030');
    expect(list(ledger, TransactionFilter(period: three)).about!.title, 'September to November');
  });

  test('a period can be chosen, and one that isn’t offered is still there', () {
    List<(String, MonthRange)> offered(MonthRange? chosen) => [
      for (final (:period, :name) in FilterChoicesQuery(
        TransactionFilter(period: chosen),
        today,
      ).answer(LedgerNow(demo)).periods)
        (name, period),
    ];
    final usual = [
      ('Last 3 months', MonthRange(Month(2030, 9), month)),
      ('Last 12 months', MonthRange(Month(2029, 12), month)),
      ('2030', MonthRange.year(2030)),
      ('2029', MonthRange.year(2029)),
    ];
    expect(offered(null), usual);
    expect(offered(month.only), usual);
    final other = MonthRange(Month(2030, 2), Month(2030, 4));
    expect(offered(other), [('February to April', other), ...usual]);
  });

  test('the last months end with the newest one that isn’t still to come', () {
    final ledger = fresh();
    for (final day in [
      for (var back = 0; back < 5; back++) (month + -back).last,
      Day(2031, 6, 1),
    ]) {
      ledger.enter('A', spent('Market', {'Expenses:Food': '5', 'Assets:Cash': '-5'}, day));
    }
    final periods = FilterChoicesQuery(
      const TransactionFilter(),
      today,
    ).answer(LedgerNow(ledger)).periods;
    expect(
      [for (final (:period, :name) in periods) (name, period)],
      [
        ('Last 3 months', MonthRange(month + -2, month)),
        ('2031', MonthRange.year(2031)),
        ('2030', MonthRange.year(2030)),
      ],
    );
  });

  test('what an account holds, and whether the bank says the same', () {
    AboutFilter about(String account, [Month? month]) =>
        list(demo, TransactionFilter(account: account, period: month?.only)).about!;
    final one = about('Assets:UOB:3334');
    expect(one.title, 'UOB One');
    expect(
      one.text,
      matches(r'^S\$[\d,.]+ on \d+ November\. Adds up to the bank’s own balance\.$'),
    );
    expect(one.missing, isNull);

    final card = about('Liabilities:UOB:Card:4417');
    expect(card.text, isNot(contains('Adds up')));
    expect(card.missing, startsWith(r'S$1,173.00 that went out is missing between '));
    expect(about('Liabilities:UOB:Card:4417', month).missing, card.missing);
    expect(about('Liabilities:UOB:Card:4417', month + -2).missing, isNull);

    expect(about('Liabilities:Citi:Card:7731').text, endsWith('no balance to check against.'));
    expect(about('Assets:OCBC:Securities:4567').text, endsWith('but no balance.'));
    // Transfers are counted in one account, and not in all of them.
    expect(about('Assets:DBS:2225', month).text, isNot(contains('transfer')));
    expect(
      list(demo, TransactionFilter(period: month.only)).about!.text,
      contains(', without 4 transf'),
    );
  });

  test('what isn’t sorted is what Review asks about', () {
    final asked = {
      for (final question in demo.questions.whereType<WhatFor>()) question.about.entry.id,
    };
    final rows = list(demo, const TransactionFilter(isUnsorted: true)).rows;
    expect({for (final row in rows) row.entryId}.containsAll(asked), isTrue);
    final others = [
      for (final row in rows)
        if (!asked.contains(row.entryId)) detail(demo, row.entryId).question,
    ];
    expect(others, isNotEmpty);
    expect(others, everyElement(isNotNull));
    expect(rows.every((row) => row.isUnsorted), isTrue);
  });

  test('search needs every word, and finds exact amounts', () {
    final ledger = fresh()
      ..enter('A', spent('Kite Café', {'Expenses:Eating-Out': '132.75', 'Assets:Cash': '-132.75'}))
      ..enter('A', spent('Finch', {'Expenses:Kids': '1320', 'Assets:Cash': '-1320'}))
      ..enter('A', spent('132 Bakery', {'Expenses:Kids': '4', 'Assets:Cash': '-4'}));
    Set<String> found(String search) => {
      for (final row in list(ledger, TransactionFilter(search: search)).rows) row.title,
    };
    expect(found('  EATING kite '), {'Kite Café'});
    expect(found('kite kids'), isEmpty);
    expect(found('132'), {'Kite Café', '132 Bakery'});
    expect(found(r'S$132.7'), {'Kite Café'});
    expect(found('1,320'), {'Finch'});
    expect(found('32.75'), isEmpty);
    expect(list(ledger, const TransactionFilter(search: ' kite ')).about!.title, '“kite”');
  });

  test('search finds amounts above or below one', () {
    final ledger = fresh()
      ..enter('A', spent('Rent', {'Expenses:Rent': '2400', 'Assets:Cash': '-2400'}))
      ..enter('A', spent('Shoes', {'Expenses:Clothes': '100', 'Assets:Cash': '-100'}))
      ..enter('A', spent('Kopi', {'Expenses:Eating-Out': '4.50', 'Assets:Cash': '-4.50'}));
    Set<String> found(String search) => {
      for (final row in list(ledger, TransactionFilter(search: search)).rows) row.title,
    };
    expect(found('>100'), {'Rent'});
    expect(found('> 100'), {'Rent'});
    expect(found('>=100'), {'Rent', 'Shoes'});
    expect(found('≤100'), {'Shoes', 'Kopi'});
    expect(found(r'<S$100'), {'Kopi'});
    expect(found('>4.5 <2,400'), {'Shoes'});
    expect(found('>1 cash rent'), {'Rent'});
    // Nothing goes away before the number is there.
    expect(found('>'), hasLength(3));
    expect(found('kopi >'), {'Kopi'});
    expect(found('>kopi'), isEmpty);
  });

  test('search understands amounts and days in words', () {
    final ledger = fresh()
      ..enter('A', spent('Rent', {'Expenses:Rent': '2400', 'Assets:Cash': '-2400'}))
      ..enter(
        'A',
        spent('Over 100 Cakes', {
          'Expenses:Food': '15',
          'Assets:Cash': '-15',
        }, (month + -1).first.addDays(2)),
      )
      ..enter('A', spent('Marlow', {'Expenses:Food': '4.50', 'Assets:Cash': '-4.50'}, today))
      ..enter('A', spent('Old', {'Expenses:Food': '7', 'Assets:Cash': '-7'}, (month + -12).first));
    Set<String> found(String search) => {
      for (final row in list(ledger, TransactionFilter(search: search)).rows) row.title,
    };
    // The name of a shop has the same words.
    expect(found('over 100'), {'Rent', 'Over 100 Cakes'});
    expect(found(r'more than S$1,000'), {'Rent'});
    expect(found('under 5'), {'Marlow'});
    expect(found('at most 7'), {'Marlow', 'Old'});
    expect(found('between 5 and 20'), {'Over 100 Cakes', 'Old'});
    expect(found('over'), {'Over 100 Cakes'});

    // Today is in December, and the last month with rows is November.
    expect((today.month, month), (Month(2030, 12), Month(2030, 11)));
    expect(found('november'), {'Rent', 'Old'});
    expect(found('November 2029'), {'Old'});
    expect(found('in nov 2030'), {'Rent'});
    expect(found('last month'), {'Rent'});
    expect(found('rent from last month'), {'Rent'});
    expect(found('last year'), {'Old'});
    expect(found('today'), {'Marlow'});
    expect(found('3 oct'), {'Over 100 Cakes'});
    expect(found('3 October 2030'), {'Over 100 Cakes'});
    expect(found('october under 100'), {'Over 100 Cakes'});
    // The start of a name isn't a month yet.
    expect(found('mar'), {'Marlow'});
    expect(found('nov'), isEmpty);
    expect(found('99 november'), isEmpty);
  });

  test('all with one payee, however the bank writes them, and what they come to', () {
    final ledger = fresh();
    Transaction row(String text, String amount) => Transaction(
      Head(month.first),
      narration: text,
      postings: [
        Posting('Expenses:Eating-Out', number: Decimal.parse(amount), currency: 'SGD'),
        Posting('Assets:Cash', number: Decimal.parse('-$amount'), currency: 'SGD'),
      ],
    );
    ledger
      ..enter('A', row('KITE CAFE SINGAPORE SG', '4'))
      ..enter('A', row('NETS QR KITE CAFE NETS QR PURCHASE 0123456', '6'))
      ..enter('A', row('KITE CATERING', '50'));
    final cafe = list(ledger, const TransactionFilter(search: 'purchase')).rows.single;
    expect(cafe.title, 'Kite Cafe');
    final (:name, :filter) = detail(ledger, cafe.entryId).more.first;
    expect(name, 'Others like this');
    final both = list(ledger, filter);
    expect(both.rows.map((row) => row.title).toSet(), {'Kite Cafe'});
    expect(both.about!.title, 'Kite Cafe');
    expect(both.about!.text, '2 transactions. S\$10.00 went out.');
    final choices = FilterChoicesQuery(filter, today).answer(LedgerNow(ledger));
    expect(choices.payee, (entryId: cafe.entryId, name: 'Kite Cafe'));

    // One of a kind has nobody like it, and one that is gone finds nothing.
    final other = list(ledger, const TransactionFilter(search: 'catering')).rows.single;
    expect(detail(ledger, other.entryId).more.first.name, 'Eating out in November');
    expect(list(ledger, const TransactionFilter(payeeOf: 'gone')).rows, isEmpty);
  });

  test('whatever a transaction leads to has it too', () {
    final now = LedgerNow(demo);
    var links = 0;
    for (final row in list(demo, const TransactionFilter()).rows.take(200)) {
      for (final (:name, :filter) in TransactionDetailQuery(
        row.entryId,
        today: today,
      ).answer(now)!.more) {
        final rows = TransactionsQuery(filter, today: today).answer(now).rows;
        expect(rows.any((it) => it.isAbout(row.entryId)), isTrue, reason: '${row.title}: $name');
        if (filter.payeeOf != null) expect(rows.length, greaterThan(1));
        links++;
      }
    }
    expect(links, greaterThan(300));
  });

  test('the bank’s capitals are only in what it wrote', () {
    final cafe = list(demo, const TransactionFilter(search: 'kite cafe singapore')).rows.first;
    expect(cafe.title, 'Kite Cafe Singapore');
    expect(detail(demo, cafe.entryId).sources.single.text, contains('KITE CAFE SINGAPORE'));
    // What a person wrote is as they want it.
    final ledger = fresh()
      ..enter('A', spent('KITE CAFE', {'Expenses:Fun': '1', 'Assets:Cash': '-1'}));
    expect(list(ledger, const TransactionFilter()).rows.single.title, 'KITE CAFE');
  });

  test('a suggestion is only what is sure, and only for all of a transaction', () {
    final rows = list(demo, const TransactionFilter()).rows;
    final suggested = rows.where((row) => row.suggestion != null).toList();
    expect(suggested, isNotEmpty);
    expect(suggested.every((row) => row.isUnsorted && !row.isTransfer), isTrue);
    final cafe = suggested.firstWhere((row) => row.title == 'Kite Cafe Singapore');
    expect(cafe.suggestion, (account: 'Expenses:Eating-Out', name: 'Eating out'));
    // Those who guess leave it to the person.
    final sure = {
      for (final question in demo.questions.whereType<WhatFor>())
        if (question.suggestion?.isSure ?? false) question.about.entry.id,
    };
    expect({for (final row in suggested) row.entryId}.difference(sure), isEmpty);
    expect(rows.where((row) => row.isUnsorted && row.suggestion == null), isNotEmpty);
  });

  test('each month says what its rows come to, without transfers', () {
    final november = list(demo, TransactionFilter(period: month.only));
    var out = Decimal.zero;
    for (final row in november.rows) {
      if (!row.isTransfer && row.amount.startsWith('−')) out += amountOf(row.amount).abs();
    }
    // The shares that were bought are still there, but what the broker took is gone.
    final fee = Decimal.parse('10.70');
    final written = Money(out + fee, 'SGD').text;
    expect(november.months, {month: '$written out · about S\$8,800 in'});
    final all = list(demo, const TransactionFilter());
    expect(all.months[month], november.months[month]);
    expect(all.months.keys, {for (final row in all.rows) row.day.month});
  });

  test('a month keeps money without a rate apart, and is quiet about only transfers', () {
    final ledger = fresh()
      ..enter('A', spent('Rent', {'Expenses:Rent': '2400', 'Assets:Cash': '-2400'}))
      ..enter('A', spent('Alps', {'Expenses:Fun': '12.50 CHF', 'Assets:Cash': '-12.50 CHF'}))
      ..enter(
        'A',
        spent('Saved', {'Assets:Savings': '50', 'Assets:Cash': '-50'}, (month + -1).first),
      );
    expect(list(ledger, const TransactionFilter()).months, {
      month: 'S\$2,400.00 and CHF\u00a012.50 out',
      month + -1: '',
    });
  });

  test('a bank’s row leads to its line, and what a person entered for it stays', () {
    final TypedMatch(:typed, :row) = demo.typedMatches.single;
    final found = detail(demo, typed);
    expect(found.entryId, row);
    expect(found.title, 'Lunch with Noor');
    expect(found.where, matches(r'^\d+ Nov 2030, bought on \d+ Nov, UOB card •••• 4417$'));
    final TransactionSource(:title, :place, :text, :amount) = found.sources.single;
    expect(title, 'UOB card •••• 4417, November, page 1');
    expect(text, contains('KITE CAFE'));
    expect(amount, '32.75');
    final evidence = demo.evidenceFor(row).single;
    expect((place.fileId, place.line), (evidence.fileId, evidence.place['line']));
    expect(found.typed!.title, startsWith('Typed by hand, '));
    expect(found.typed!.amount, found.sources.single.amount);
    expect(found.match, (entryId: typed, otherId: row, isTransfer: false));
    expect(found.canDelete, isFalse);
  });

  test('the interest on a loan says where it comes from, and isn’t anybody’s to delete', () {
    final ledger = fresh()
      ..importStatements([loanFile('02-28', '400000.00'), loanFile('03-31', '401000.10')]);
    final interest = ledger.entries.whereType<Transaction>().single;
    final TransactionDetail(:typed, :note, :canDelete, :amount) = detail(ledger, interest.id!);
    expect(typed!.title, 'Worked out from what the bank says you owe');
    expect((typed.amount, amount), ('1,000.10', r'S$1,000.10'));
    expect((note, canDelete), (null, false));
  });

  test('it is called by who was paid, and what the bank wrote is still there', () {
    const text = 'FAST PAYMENT OTHR-lunch via PayNow-UEN to HERON FOOD COUR';
    const other = 'FAST PAYMENT OTHR HERON FOOD CO ABCD 0123456789';
    final ledger = fresh()
      ..importStatements([
        bankFile('Kestrel', '700001234', [('03-01', '-4.00', text), ('03-02', '-5.00', other)]),
      ]);
    // It is found by the words that aren’t in its name, too.
    final row = only(ledger, const TransactionFilter(search: 'paynow'));
    expect(row.title, 'Heron Food Cour, “lunch”');
    final TransactionDetail(:title, :sources) = detail(ledger, row.entryId);
    expect(title, row.title);
    expect(sources.single.text, endsWith(text));
    final file = FileQuery(sources.single.place.fileId!).answer(LedgerNow(ledger))!;
    expect([for (final row in file.rows) row.title], [text, other]);

    final filed = FileUnder([row.entryId], 'Expenses:Books').make(LedgerNow(ledger), (_) {});
    expect(filed.also!.$1, 'Same for 1 other');
  });

  test('an investment is shown with what it cost', () {
    final rows = list(demo, const TransactionFilter(account: 'Assets:OCBC:Securities:4567')).rows;
    final sold = rows.singleWhere((row) => row.purpose == 'Sold');
    expect(sold.amount, '534.30');
    final TransactionDetail(:heading, :parts, :amount, :filed) = detail(demo, sold.entryId);
    expect((heading, amount), ('Sold', r'S$534.30'));
    expect(parts, [('500\u00a0SGX-KTE', '545.00'), ('Fees', '10.70'), ('Capital gains', '35.00')]);
    expect(filed, isNull);
    final spending = list(demo, const TransactionFilter(category: 'Expenses')).rows;
    // Only its fee was spent.
    final fee = spending.singleWhere((row) => row.entryId == sold.entryId);
    expect((fee.amount, fee.purpose), ('−10.70', 'Part of 534.30'));
  });

  test('units that nobody paid for are filed as some income, and a loss is below zero', () {
    final ledger = fresh();
    StatementRow trade(int line, Day day, String units, String price, String? money) =>
        StatementRow(
          line: line,
          day: day,
          amount: money == null ? null : Decimal.parse(money),
          text: 'Kites Inc.',
          trade: Trade(
            commodity: 'KITE',
            quantity: Decimal.parse(units),
            price: Decimal.parse(price),
          ),
        );
    ledger.importStatements([
      StatementFile(
        name: 'kites.csv',
        bytes: Uint8List(1),
        format: 'stork.trades',
        statements: [
          Statement(
            account: const BankAccount(bank: 'Stork', number: '', ledgerAccount: 'Assets:Stork'),
            currency: 'SGD',
            rows: [
              trade(1, Day(2030, 1, 7), '10', '300.00', null),
              trade(2, Day(2030, 2, 7), '-10', '100.00', '990.00'),
            ],
            proof: Proof.noBalance,
          ),
        ],
      ),
    ]);
    final [sold, came] = list(ledger, const TransactionFilter()).rows;
    expect((sold.purpose, sold.amount), ('Sold', '990.00'));
    expect(detail(ledger, sold.entryId).parts.skip(1), [
      ('Fees', '10.00'),
      ('Capital gains', '−2,000.00'),
    ]);

    expect((came.purpose, came.amount, came.isUnsorted), ('Bought', '3,000.00', false));
    final TransactionDetail(:parts, :filed, :changeable) = detail(ledger, came.entryId);
    expect(parts[changeable], ('Not sorted yet', '3,000.00'));
    // Unless one of these did, which no file here shows.
    expect(filed!.accounts, [(account: 'Assets:Cash', name: 'Cash')]);
    expect(filed.categories, contains((account: vestedShares, name: 'Vested shares')));
    expect(filed.categories.every((one) => one.account.startsWith('Income:')), isTrue);
    FileUnder([came.entryId], vestedShares).make(LedgerNow(ledger), (_) {});
    final now = list(ledger, const TransactionFilter()).rows.last;
    expect((now.purpose, now.amount), ('Received', '3,000.00'));
    expect(detail(ledger, came.entryId).parts.last, ('Vested shares', '3,000.00'));
  });

  test('a sale at a big loss is shown with the money, and not with what was lost', () {
    final ledger = fresh();
    Posting kites(String number, CostSpec cost) =>
        Posting('Assets:Broker', number: Decimal.parse(number), currency: 'KITE', cost: cost);
    Posting money(String account, String number) =>
        Posting(account, number: Decimal.parse(number), currency: 'SGD');
    final cost = CostSpec(perUnit: Decimal.parse('300'), currency: 'SGD');
    for (final (title, postings) in [
      ('Bought', [kites('10', cost), money(incomeToReview, '-3000')]),
      (
        'Sold',
        [
          kites('-10', const CostSpec(currency: 'SGD')),
          money(expensesToReview, '990'),
          money(expensesToReview, '10'),
          const Posting(incomeToReview),
        ],
      ),
    ]) {
      ledger.enter(title, Transaction(Head(month.first), payee: title, postings: postings));
    }
    String amount(String search) => only(ledger, TransactionFilter(search: search)).amount;
    expect((amount('Bought'), amount('Sold')), ('3,000.00', '990.00'));
  });

  test('the Ledger view has the entry as it is exported', () {
    for (final row in list(demo, const TransactionFilter()).rows.take(200)) {
      final text = detail(demo, row.entryId).beancount;
      expect(parseBeancount(text).entries.map((parsed) => printEntry(parsed.value)), [
        for (final id in [row.entryId, ?row.otherId]) printEntry(demo.entry(id)!),
      ]);
      // It has to fit beside the list, where an exported line doesn't.
      for (final line in text.split('\n').where((line) => line.startsWith('  '))) {
        expect(line.length, lessThanOrEqualTo(60));
      }
    }
  });

  test('an entry from a Beancount file shows its lines there', () {
    final folder = Directory.systemTemp.createTempSync('transactions');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/old.beancount')
      ..writeAsStringSync('''
2030-01-01 open Assets:Cash
2030-01-01 open Expenses:Tea

2030-01-02 * "Tea"
  Expenses:Tea  3 SGD
  Assets:Cash
''');
    final ledger = fresh()..importBeancount(file.path);
    final row = only(ledger, const TransactionFilter());
    expect((row.amount, row.purpose, row.account), ('−3.00', 'Tea', 'Cash'));
    final source = detail(ledger, row.entryId).sources.single;
    expect(source.title, 'old.beancount, line 4');
    expect(source.text, '2030-01-02 * "Tea"\n  Expenses:Tea  3 SGD\n  Assets:Cash');
  });

  test('an entry from a Beancount file can be deleted, but not a bank’s row that it changed', () {
    final folder = Directory.systemTemp.createTempSync('transactions');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/own.beancount');
    final ledger = fresh()
      ..importStatements([
        bankFile('Kestrel', '700001234', [('03-01', '-4.00', 'KITE CAFE')]),
      ]);
    final row = only(ledger, const TransactionFilter()).entryId;
    final account = ledger.bankAccounts.single.name;
    file.writeAsStringSync('''
2030-03-01 * "Kite Cafe"
  fin-id: "$row"
  $account  -4.00 SGD
  Expenses:Tea

2030-03-02 * "Tea at the fair"
  $account  -3.00 SGD
  Expenses:Tea
''');
    ledger.importBeancount(file.path);
    final typed = only(ledger, const TransactionFilter(search: 'fair')).entryId;
    expect(detail(ledger, row).sources, hasLength(2));
    expect(detail(ledger, row).canDelete, isFalse);
    expect(detail(ledger, typed).sources, hasLength(1));
    expect(detail(ledger, typed).canDelete, isTrue);

    final batch = ledger.delete('Deleted', [typed])!;
    expect(only(ledger, const TransactionFilter()).entryId, row);
    ledger.importBeancount(file.path);
    expect(list(ledger, const TransactionFilter()).rows, hasLength(1));
    ledger.undo(batch.id);
    expect(list(ledger, const TransactionFilter()).rows, hasLength(2));
  });

  group('changes', () {
    late Ledger ledger;
    setUp(() => Demo().fill(ledger = fresh()));
    Future<Message> make(LedgerChange<Message> change) async =>
        await change.make(LedgerNow(ledger), (_) {});
    TransactionRow unsorted(String title) => list(
      ledger,
      const TransactionFilter(isUnsorted: true),
    ).rows.firstWhere((row) => row.title == title);

    test('a category is changed, and can be for all that are alike', () async {
      final row = unsorted('Kite Cafe Singapore');
      final Filed(:entryId, :isUnsorted, :categories, :isIncome) = detail(
        ledger,
        row.entryId,
      ).filed!;
      expect((isUnsorted, isIncome), (true, false));
      // What the person chose before for the same text comes first.
      expect(categories.first.name, 'Eating out');

      final said = await make(FileUnder([entryId], categories.first.account));
      expect(said.text, 'Filed under Eating out');
      expect(detail(ledger, entryId).filed!.isUnsorted, isFalse);
      final alike = [
        for (final other in list(ledger, const TransactionFilter(isUnsorted: true)).rows)
          if (other.title == row.title) other,
      ];
      final (label, change) = said.also!;
      expect(label, 'Same for ${alike.length} others');
      expect((await make(change)).text, '${alike.length} transactions filed under Eating out');
      expect(() => unsorted(row.title), throwsStateError);
      await make(TakeBack(lastChange(ledger)!.batchId));
      expect(unsorted(row.title).entryId, alike.first.entryId);
    });

    test('a category can be new, for money in too', () async {
      final row = unsorted('Interest Credit');
      final said = await make(FileUnder.named([row.entryId], ' Free money', isIncome: true));
      expect(said.text, 'Filed under Free money');
      expect(detail(ledger, row.entryId).filed!.account, 'Income:Free-Money');
      await expectLater(
        make(FileUnder.named([row.entryId], '?', isIncome: true)),
        throwsArgumentError,
      );
    });

    test('money can have moved to an own account', () async {
      final row = unsorted('Kite Cafe Singapore');
      final cash = detail(ledger, row.entryId).filed!.accounts.firstWhere((a) => a.name == 'Cash');
      expect((await make(FileUnder([row.entryId], cash.account))).text, 'Now a transfer to Cash');
      final moved = detail(ledger, row.entryId);
      expect(moved.heading, 'Moved');
      expect(moved.parts.last.$1, 'To Cash');
    });

    test('a match is taken apart, and what was entered counts again', () async {
      final before = list(ledger, const TransactionFilter()).rows.length;
      final TransactionMatch(:entryId, :otherId, isTransfer: _) = detail(
        ledger,
        ledger.typedMatches.single.row,
      ).match!;
      final said = await make(Separate(entryId, otherId));
      expect(list(ledger, const TransactionFilter()).rows, hasLength(before + 1));
      expect(detail(ledger, entryId).canDelete, isTrue);
      await make(DeleteTyped(entryId));
      expect(list(ledger, const TransactionFilter()).rows, hasLength(before));
      expect(TransactionDetailQuery(entryId, today: today).answer(LedgerNow(ledger)), isNull);
      expect(said.undo, isNotNull);

      final Transfer(:from, :to) = ledger.transfers.last;
      await make(Separate(from, to));
      expect(detail(ledger, from).heading, 'Spent on');
      expect(detail(ledger, to).heading, 'Received as');
    });

    test('what a person entered waits for the bank', () async {
      String? note(Day day, String account) {
        final batch = ledger.enter(
          'A',
          spent('X', {'Expenses:Fun': '1.23', account: '-1.23'}, day),
        );
        return detail(ledger, batch.changes.firstWhere((c) => c.kind == 'entry').id).note;
      }

      expect(
        note(today, 'Liabilities:Citi:Card:7731'),
        'It will be matched when a file from Citi card •••• 7731 shows it.',
      );
      expect(
        note((month + -1).first, 'Liabilities:Citi:Card:7731'),
        'No file from Citi card •••• 7731 shows it.',
      );
      expect(note(today, 'Assets:Cash'), isNull);
    });
  });

  test('the filters offer what there is to find', () {
    final FilterChoices(:accounts, :categories, :months, :hasUnsorted) = const FilterChoicesQuery()
        .answer(LedgerNow(demo));
    expect(months.first, month);
    expect(hasUnsorted, isTrue);
    expect([for (final c in categories.take(2)) c.name], ['Spending', 'Income']);
    for (final (:account, :name) in accounts) {
      expect(list(demo, TransactionFilter(account: account)).rows, isNotEmpty, reason: name);
    }
    for (final (:account, :name) in categories) {
      expect(list(demo, TransactionFilter(category: account)).rows, isNotEmpty, reason: name);
    }
  });

  group('a split', () {
    const food = (account: 'Expenses:Food', name: 'Food');
    const home = (account: 'Expenses:Home', name: 'Home');
    late Ledger ledger;
    late String id;
    setUp(() {
      ledger = fresh();
      ledger.enter('A', spent('Home shop', {'Expenses:Home': '5', 'Assets:Cash': '-5'}));
      ledger.enter('A', spent('Market', {'Expenses:Food': '40', 'Assets:Cash': '-40'}));
      id = ledger.entries.whereType<Transaction>().singleWhere((t) => t.payee == 'Market').id!;
    });
    MoneySplit split() => detail(ledger, id).split!;

    test('leaves the rest for the first part, and is one undo', () {
      final before = split();
      expect((before.total.text, before.isDone), (r'S$40.00', false));
      expect(before.parts, [(food, Decimal.parse('40'))]);
      expect(before.categories, containsAll([food, home]));
      final draft = SplitDraft(before, food, [(home, '9.50')]);
      expect((draft.rest, draft.problem), (Decimal.parse('30.50'), null));

      final said = SplitInto(id, draft.parts).make(LedgerNow(ledger), (_) {});
      expect(said.text, 'Split between Food and Home');
      final shown = detail(ledger, id);
      expect(shown.filed, isNull);
      expect(shown.split!.isDone, isTrue);
      expect(shown.split!.parts, [(food, Decimal.parse('30.50')), (home, Decimal.parse('9.50'))]);

      // Without the others it is one category again.
      final one = SplitDraft(split(), food, []);
      final undone = SplitInto(id, one.parts).make(LedgerNow(ledger), (_) {});
      expect(undone.text, 'Filed under Food');
      expect(detail(ledger, id).filed, isNotNull);
      TakeBack(undone.undo!).make(LedgerNow(ledger), (_) {});
      expect(split().isDone, isTrue);
    });

    test('says what is missing or wrong', () {
      final whole = split();
      for (final (first, others, problem) in <(Category?, List<(Category?, String)>, String)>[
        (food, [(null, '')], 'Say what else it was for, and how much.'),
        (food, [(home, '')], 'Type how much was for Home.'),
        (food, [(null, '5')], 'Choose a category for each part.'),
        (null, [(home, '5')], 'Choose a category for each part.'),
        (food, [(food, '5')], 'Food is there twice.'),
        (food, [(home, '40')], 'Nothing is left for the first part.'),
        (food, [(home, '41')], r'The parts are more than S$40.00.'),
        (food, [(home, '-5')], 'Each part has to be more than zero.'),
        (food, [(home, '5.001')], 'An amount has too many digits after the point.'),
        (food, [(home, 'five')], 'Write the amount like 1,234.50.'),
      ]) {
        final draft = SplitDraft(whole, first, others);
        expect(draft.problem, problem, reason: '$others');
        expect(draft.parts, isEmpty);
      }
    });

    test('is not offered for a transfer', () {
      expect(detail(demo, demo.transfers.last.from).split, isNull);
    });
  });
}
