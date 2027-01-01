import 'dart:convert';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

/// The transactions of the list as a CSV file.
void main() {
  final today = Demo.defaultToday, month = Demo().lastMonth;
  late Ledger demo;
  setUpAll(() => Demo().fill(demo = Ledger.inMemory()));
  tearDownAll(() => demo.close());

  TransactionsFile fileOf(Ledger ledger, [TransactionFilter filter = const TransactionFilter()]) =>
      TransactionsFileQuery(filter, ledger: 'Heron', today: today).answer(LedgerNow(ledger));

  /// Its lines by the names of its columns.
  List<Map<String, String>> linesOf(TransactionsFile file) {
    final [head, ...lines] = _read(utf8.decode(file.bytes));
    return [for (final line in lines) Map.fromIterables(head, line)];
  }

  Ledger fresh() {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    return ledger;
  }

  void book(Ledger ledger, String title, Map<String, String> amounts, {Day? day}) => ledger.enter(
    title,
    Transaction(
      Head(day ?? month.first),
      flag: '*',
      narration: title,
      postings: [
        for (final MapEntry(key: account, value: amount) in amounts.entries)
          Posting(
            account,
            number: Decimal.parse(amount.split(' ').first),
            currency: amount.split(' ').elementAtOrNull(1) ?? 'SGD',
          ),
      ],
    ),
  );

  test('adds up to what each account of the demo holds more', () {
    final names = LedgerNow(demo).names, book = demo.book, sums = <(String, String), Decimal>{};
    for (final line in linesOf(fileOf(demo))) {
      final key = (line['Account']!, line['Currency']!);
      if (line['Amount']!.isEmpty) continue;
      sums[key] = (sums[key] ?? Decimal.zero) + Decimal.parse(line['Amount']!);
    }
    final opening = <(String, String), Decimal>{};
    for (final done in book.transactions.where((done) => done.entry is Pad)) {
      for (final BookedPosting(:account, :currency, :number) in done.postings) {
        opening[(account, currency)] = number;
      }
    }
    var checked = 0;
    for (final BankAccountState(:name, :currency, :onlyTrades) in demo.bankAccounts) {
      if (onlyTrades || name == 'Assets:Wise' || name == 'Assets:DBS:2225') continue;
      expect(
        (sums[(names.of(name), currency)] ?? Decimal.zero) +
            (opening[(name, currency)] ?? Decimal.zero),
        book.balances()[name]?[currency],
        reason: name,
      );
      checked++;
    }
    expect(checked, 5);
  });

  test('has the transactions that the list has', () {
    for (final filter in [
      const TransactionFilter(),
      const TransactionFilter(isUnsorted: true),
      TransactionFilter(period: month.only),
      const TransactionFilter(category: 'Expenses:Groceries'),
      const TransactionFilter(search: 'kite'),
    ]) {
      final rows = TransactionsQuery(filter, today: today).answer(LedgerNow(demo)).rows;
      final file = fileOf(demo, filter);
      expect(file.count, rows.length);
      expect({for (final line in linesOf(file)) line['Transaction']}, hasLength(rows.length));
    }
  });

  test('has a line for each side of a transfer, on the day of each', () {
    final Transfer(:from, :to) = demo.transfers.last;
    final now = LedgerNow(demo), lines = linesOf(fileOf(demo));
    final [left, came] = [
      for (final id in [from, to]) demo.movementOf(id)!,
    ];
    final number = TransactionsQuery(
      const TransactionFilter(),
      today: today,
    ).answer(now).rows.indexWhere((row) => row.isAbout(from));
    final both = lines.where((line) => line['Transaction'] == '${number + 1}').toList();
    expect(
      [for (final line in both) line['Account']],
      [now.names.of(left.account), now.names.of(came.account)],
    );
    expect(both.map((line) => line['Category']), everyElement('Transfer'));
    expect(
      [for (final line in both) Decimal.parse(line['Amount']!)].reduce((a, b) => a + b).isZero,
      isTrue,
    );
    expect(both.first['Amount'], startsWith('-'));
  });

  test('has only the part that is for a category, without a word about the rest', () {
    final ledger = fresh();
    book(ledger, 'Market', {
      'Expenses:Groceries': '30',
      'Expenses:Household': '12.5',
      'Assets:Wren': '-42.5',
    });
    expect(linesOf(fileOf(ledger)).single, {
      'Date': month.first.iso,
      'Description': 'Market',
      'Category': 'Groceries, Household',
      'Suggested category': '',
      'Account': 'Wren',
      'Amount': '-42.50',
      'Currency': 'SGD',
      'Original text': 'Market',
      'Transaction': '1',
    });
    final file = fileOf(ledger, const TransactionFilter(category: 'Expenses:Household'));
    final line = linesOf(file).single;
    expect((line['Category'], line['Amount'], line['Account']), ('Household', '-12.50', 'Wren'));
    expect(file.name, 'Heron Transactions Household.csv');
  });

  test('has the money of a trade and not its units, also where both are in one account', () {
    final ledger = fresh();
    const broker = 'Assets:Kestrel:1234';
    final units = Posting(
      broker,
      number: Decimal.parse('10'),
      currency: 'ACME',
      cost: CostSpec(perUnit: Decimal.parse('20'), currency: 'SGD'),
    );
    for (final (title, other) in [
      ('Paid', Posting(broker, number: Decimal.parse('-200'), currency: 'SGD')),
      ('Not known', Posting(incomeToReview, number: Decimal.parse('-200'), currency: 'SGD')),
    ]) {
      ledger.enter(
        title,
        Transaction(Head(month.first), flag: '*', narration: title, postings: [units, other]),
      );
    }
    for (final filter in const [TransactionFilter(), TransactionFilter(account: broker)]) {
      final lines = linesOf(fileOf(ledger, filter));
      expect(
        {for (final line in lines) line['Original text']: line['Amount']},
        {'Paid': '-200.00', 'Not known': ''},
      );
    }
  });

  test('has only one side of a transfer in one transaction if it is about an account', () {
    final ledger = fresh();
    book(ledger, 'Cash machine', {'Assets:Wren': '-500', 'Assets:Cash': '500'});
    expect([for (final line in linesOf(fileOf(ledger))) line['Amount']], ['-500.00', '500.00']);
    for (final (account, amount) in [('Assets:Wren', '-500.00'), ('Assets:Cash', '500.00')]) {
      final line = linesOf(fileOf(ledger, TransactionFilter(account: account))).single;
      expect(line['Amount'], amount);
    }
  });

  test('has a name that every system takes, however long the search is', () {
    final file = fileOf(demo, TransactionFilter(search: '陈😀' * 90));
    expect(utf8.encode(file.name).length, lessThan(255));
    expect(file.name, endsWith('.csv'));
  });

  test('keeps commas, quotes and other letters, and lets nothing become a formula', () {
    final ledger = fresh();
    book(ledger, '=HYPERLINK("http://x.example","Open")', {
      'Expenses:Fees': '5 JPY',
      'Assets:Wren': '-5 JPY',
    });
    book(ledger, '陈家, “Café”', {'Income:Sales': '-7 USD', 'Assets:Wren': '7 USD'});
    final file = fileOf(ledger), lines = linesOf(file);
    expect(file.bytes.take(3), [0xef, 0xbb, 0xbf]);
    expect(
      {for (final line in lines) line['Amount']: line['Description']},
      {'-5': startsWith("'=HYPERLINK"), '7.00': '陈家, “Café”'},
    );
  });

  test('has every digit while amounts are hidden', () {
    Money.isHidden = true;
    addTearDown(() => Money.isHidden = false);
    final file = Money.exactly(() => fileOf(demo, TransactionFilter(period: month.only)));
    expect(
      linesOf(file).map((line) => line['Amount']),
      everyElement(matches(RegExp(r'^(-?\d+(\.\d+)?)?$'))),
    );
  });
}

/// Reads a CSV file as RFC 4180 says.
List<List<String>> _read(String text) {
  final rows = <List<String>>[];
  var row = <String>[], field = StringBuffer(), isQuoted = false;
  for (var i = text.startsWith('\ufeff') ? 1 : 0; i < text.length; i++) {
    final letter = text[i];
    if (isQuoted) {
      if (letter != '"') {
        field.write(letter);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        isQuoted = false;
      }
    } else if (letter == '"') {
      isQuoted = true;
    } else if (letter == ',' || letter == '\r') {
      row.add('$field');
      field = StringBuffer();
    } else if (letter == '\n') {
      rows.add(row);
      row = [];
    } else {
      field.write(letter);
    }
  }
  return rows;
}
