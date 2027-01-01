import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/ledger/kind.dart';
import 'package:views/src/reports/flows.dart';
import 'package:views/src/review/guess.dart';
import 'package:views/src/transactions/about.dart' show aboutFilter;
import 'package:views/src/transactions/choices.dart' show categoriesFor;
import 'package:views/views.dart';

import 'files.dart';

/// What is different in the ledger of a business.
void main() {
  late Ledger ledger;
  setUp(() {
    ledger = Ledger.inMemory();
    keepKind(ledger, isCompany: true);
  });
  tearDown(() => ledger.close());

  LedgerNow now() => LedgerNow(ledger);
  Review review() => const ReviewQuery(null).answer(now());
  T make<T>(LedgerChange<T> change) => change.make(now(), (_) {}) as T;
  AskedFor asked(String name) =>
      review().asked.whereType<AskedFor>().singleWhere((asked) => asked.name == name);
  List<String> names(Iterable<Purpose> purposes) => [for (final purpose in purposes) purpose.name];
  void file(String text, String purpose) {
    final about = asked(text);
    final purposes = review().purposes;
    final to = {
      ...purposes.categories(isOut: about.isOut),
      ...purposes.ownersFor(isOut: about.isOut),
    }.singleWhere((one) => one.name == purpose);
    make(FileAnswers([FiledAs.of(about, to)]));
  }

  Set<String> filedUnder() => {
    for (final entry in ledger.entries.whereType<Transaction>()) entry.postings.last.account,
  };

  test('begins with the categories of a business', () {
    final Purposes(:spending, :income, :refunded, :owners) = review().purposes;
    expect(names(spending), [
      'Cost of sales',
      'Software and hosting',
      'Contractors',
      'Salaries and CPF',
      'Professional fees',
      'Marketing',
      'Travel',
      'Meals and entertainment',
      'Office and equipment',
      'Rent',
      'Insurance',
      'Tax and government fees',
      'Bank and payment fees',
    ]);
    expect(names(income), ['Sales', 'Interest', 'Other income']);
    expect(names(refunded), ['Sales']);
    expect(names(owners), ['Put in by owner', 'Paid to owner']);
  });

  test('a household keeps its own, and what was used stays when the kind changes', () {
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [('03-01', '-4.00', 'FINCH')]),
    ]);
    file('FINCH', 'Marketing');
    make(const KeepKind(isCompany: false));
    final Purposes(:spending, :income, :refunded, :owners) = review().purposes;
    expect(names(spending), containsAll(['Groceries', 'Fees', 'Marketing']));
    expect(names(spending), isNot(contains('Rent')));
    expect(names(income), contains('Salary'));
    expect([...refunded, ...owners], isEmpty);
  });

  test('the kind stays in the file, and opening it without one leaves it', () async {
    final folder = Directory.systemTemp.createTempSync('company');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/ledger.fin';
    Future<bool> sells({bool? isCompany}) async {
      final link = await LedgerWorker.open(path, isCompany: isCompany);
      final review = await link.ask(const ReviewQuery(null));
      await link.close();
      return names(review.purposes.income).contains('Sales');
    }

    expect(await sells(), isFalse);
    expect(await sells(isCompany: true), isTrue);
    expect(await sells(), isTrue);
    expect(await sells(isCompany: false), isFalse);
  });

  test('a refund to a customer takes from sales', () {
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [('03-01', '50.00', 'FINCH'), ('03-02', '-20.00', 'HERON')]),
    ]);
    file('FINCH', 'Sales');
    file('HERON', 'Sales');
    expect(filedUnder(), {'Income:Sales'});
    final sums = Flows.of(now(), const Everyone()).sumsIn(Month(2030, 3));
    expect((sums.cameIn, sums.wentOut), (Decimal.parse('30.00'), Decimal.zero));
  });

  test('the owner’s money is neither earned nor spent, also in the first row', () {
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [
        ('02-01', '1.00', 'START'),
        ('03-01', '500.00', 'FINCH'),
        ('03-02', '-20.00', 'HERON'),
      ]),
    ]);
    file('FINCH', 'Put in by owner');
    file('HERON', 'Paid to owner');
    final flows = Flows.of(now(), const Everyone()), march = Month(2030, 3);
    final sums = flows.sumsIn(march);
    expect((sums.cameIn, sums.wentOut), (Decimal.zero, Decimal.zero));
    expect(flows.other(OtherChange.owner, march), Decimal.parse('480.00'));
    expect(flows.other(OtherChange.setBalance, march), Decimal.zero);
    final about = aboutFilter(
      now(),
      const TransactionFilter(category: putInByOwner),
      [],
      today: Day(2030, 3, 5),
    );
    expect(about.title, 'Put in by owner');
  });

  /// Files of an account that had nothing before.
  void importAll(List<(String, String, String)> rows) {
    ledger
      ..importStatements([bankFile('Kestrel', '700001234', rows)])
      ..setBalance(
        ledger.bankAccounts.single.name,
        StatedBalance(Day(2030, 2, 1), Decimal.zero),
        'SGD',
      );
  }

  /// An account with a dollar, that gets 890 in March and pays 250.
  void importMarch() => importAll([
    ('02-01', '1.00', 'START'),
    ('03-01', '500.00', 'FINCH'),
    ('03-02', '300.00', 'WREN'),
    ('03-03', '-200.00', 'HERON'),
    ('03-04', '-50.00', 'EGRET'),
    ('03-05', '90.00', 'ROBIN'),
  ]);
  Report report() => ReportQuery(today: Day(2030, 3, 31)).answer(now())!;
  Decimal amount(String text) => Decimal.parse(text);

  test('what the owner lent is owed to them, and is neither earned nor put in', () {
    importMarch();
    file('FINCH', 'Loan from owner');
    file('EGRET', 'Loan from owner');
    final shown = report(), march = shown.months.length - 1;
    expect(shown.owed.last, amount('450.00'));
    expect(shown.owned.last - shown.owed.last, shown.all.to);
    final loans = shown.accounts.singleWhere((row) => row.isOwed);
    expect((loans.name, loans.amounts[march]), ('Loans', amount('-450.00')));
    final change = shown.changes[march];
    expect(change.others[OtherChange.owner], isNull);
    expect(change.isClosed, isTrue);
    // Only what isn't sorted yet.
    expect((change.cameIn, change.wentOut), (amount('390.00'), amount('200.00')));
  });

  test('the owner’s loan is offered beside their money, and only to a business', () {
    importMarch();
    List<String> offered({required bool isOut}) => names(review().purposes.ownersFor(isOut: isOut));
    expect(offered(isOut: false), ['Put in by owner', 'Loan from owner']);
    expect(offered(isOut: true), ['Paid to owner', 'Loan from owner']);
    make(const KeepKind(isCompany: false));
    expect(offered(isOut: false), isEmpty);
    expect(names(review().purposes.accounts), isNot(contains('Loan from owner')));
  });

  test('a transaction can be changed to the owner’s loan, which isn’t called a transfer', () {
    importMarch();
    file('FINCH', 'Put in by owner');
    final id = ledger.entries
        .whereType<Transaction>()
        .singleWhere((entry) => entry.postings.any((p) => p.account == putInByOwner))
        .id!;
    Filed filed() => TransactionDetailQuery(id, today: Day(2030, 3, 31)).answer(now())!.filed!;
    expect(filed().categories.take(8).map((one) => one.name), contains('Loan from owner'));
    expect(filed().accounts.map((one) => one.name), isNot(contains('Loan from owner')));
    final said = make(FileUnder([id], loanFromOwner));
    expect(said.text, 'Filed under Loan from owner');
    expect(filed().name, 'Loan from owner');
    expect(report().owed.last, amount('500.00'));
  });

  test('a balance sheet has the words of a business, and a household keeps its own', () {
    importMarch();
    file('FINCH', 'Put in by owner');
    file('WREN', 'Sales');
    file('ROBIN', 'Sales');
    file('HERON', 'Rent');
    file('EGRET', 'Paid to owner');
    final business = report();
    expect(business.titleOf(ReportKind.assets), 'Balance sheet');
    expect(business.worthName, 'Net assets');
    expect(business.pricesName, 'Exchange rates', reason: 'It only has money.');
    expect([for (final part in business.parts) part.name], ['Profit', 'Owner’s money']);
    final sheet = business.say(ReportKind.assets);
    expect(sheet.title, startsWith('Net assets are S\$641, '));
    expect(sheet.text, contains('S\$450 put in by the owner'));
    expect(sheet.text, contains('not unpaid invoices or bills'));
    expect(business.say(ReportKind.income).title, startsWith('S\$191 profit, '));

    make(const KeepKind(isCompany: false));
    final home = report();
    expect(home.titleOf(ReportKind.assets), 'Net worth');
    expect(home.say(ReportKind.assets).title, startsWith('You have S\$641, '));
    expect(home.say(ReportKind.cash).title, startsWith('You kept S\$191'));
    expect(home.all.to, business.all.to);
  });

  test('a month that lost money says so', () {
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [
        ('02-01', '10.00', 'START'),
        ('03-03', '-200.00', 'HERON'),
      ]),
    ]);
    file('HERON', 'Rent');
    expect(report().say(ReportKind.income).title, 'S\$190 loss');
    expect(report().say(ReportKind.income, index: 1).title, 'S\$200 loss in March');
  });

  test('the profit and loss has income and costs, and the cash flow the owner’s money', () {
    importMarch();
    file('FINCH', 'Put in by owner');
    file('WREN', 'Sales');
    file('HERON', 'Rent');
    file('EGRET', 'Paid to owner');
    file('ROBIN', 'Loan from owner');
    final all = report(), march = all.months.length - 1;
    expect(all.titleOf(ReportKind.income), 'Profit and loss');
    expect(
      [for (final row in all.rowsOf(ReportKind.income)) row.name],
      ['Sales', 'Not sorted yet', 'Rent'],
    );
    expect(all.headline(ReportKind.income), amount('101'));
    expect(all.headline(ReportKind.cash), amount('641.00'));
    List<(String, Decimal)> group(String name) => [
      for (final part in all.cashParts.singleWhere((group) => group.name == name).parts)
        (part.name, part.amounts[march]),
    ];
    expect(group('The business'), [('Income', amount('300.00')), ('Costs', amount('-200.00'))]);
    expect(group('The owner'), [
      ('Put in by owner', amount('500.00')),
      ('Paid to owner', amount('-50.00')),
      ('Loan from owner', amount('90.00')),
    ]);
    expect(all.cashParts.map((group) => group.name), isNot(contains('Everything else')));
    final said = all.say(ReportKind.cash, index: march);
    expect(said.title, 'Cash went up by S\$640 in March, to S\$641');
    expect(said.text, 'S\$100 from the business and S\$540 from the owner.');
  });

  test('a profit says what of it isn’t sorted yet, and only then has no part of the income', () {
    importMarch();
    file('FINCH', 'Put in by owner');
    var all = report();
    expect(all.say(ReportKind.income).title, isNot(contains('% of income')));
    expect(all.say(ReportKind.income).text, contains('This can still change, because '));
    expect(all.say(ReportKind.income).text, contains(' of income and '));
    final found = [for (final finding in all.findings(ReportKind.income)) finding.text];
    expect(found, contains(endsWith(' of costs isn’t sorted yet')));
    expect(found, contains(endsWith(' of income isn’t sorted yet')));

    file('WREN', 'Sales');
    file('ROBIN', 'Sales');
    file('HERON', 'Rent');
    file('EGRET', 'Rent');
    all = report();
    expect(all.say(ReportKind.income).title, endsWith('% of income'));
    expect(all.say(ReportKind.income).text, contains('because S\$1 of income isn’t sorted yet.'));
    file('START', 'Other income');
    expect(report().say(ReportKind.income).text, isNot(contains('sorted yet')));
  });

  test('money that went to a bank without a file isn’t called lost', () {
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [
        ('02-01', '900.00', 'START'),
        ('03-03', '-200.00', 'HERON'),
      ]),
    ]);
    final about = asked('HERON');
    final to = review().purposes.matching('Wise', isOut: true, wantsAccount: true).first;
    make(FileAnswers([FiledAs.of(about, to)]));
    final all = report();
    final text = all.say(ReportKind.assets).text;
    // Nobody knows what is in this one either.
    expect(text, contains('S\$900 moved to accounts that aren’t counted'));
    expect(text, isNot(contains('lost')));
    for (final kind in [ReportKind.assets, ReportKind.cash]) {
      expect(all.briefly(kind), contains('2 things aren’t fully counted'));
      expect(all.notesOf(kind).map((note) => note.of), contains('Wise'));
    }
    expect(all.briefly(ReportKind.income), isNot(contains('Wise')));
    expect(
      all.notesOf(ReportKind.assets, index: 0).map((note) => note.of),
      isNot(contains('Wise')),
    );
  });

  test('what is only proposed can be both income and costs', () {
    importMarch();
    file('WREN', 'Sales');
    final all = report();
    for (final kind in ReportKind.values) {
      expect(() => all.briefly(kind), returnsNormally);
    }
  });

  test('what waits in Review says whether it is income or costs', () {
    importAll([
      ('02-01', '1.00', 'START'),
      ('03-01', '-20.00', 'GITHUB, INC.'),
      ('03-02', '-5.00', 'Stripe fee'),
      ('03-03', '80.00', 'Card payment'),
    ]);
    final all = report();
    expect(
      [
        for (final note in all.notesOf(ReportKind.income))
          if (note.about == NoteAbout.waiting) note.text.split(',').first,
      ],
      [
        'S\$25 of costs isn’t sorted yet but has a proposal in Review',
        'S\$80 of income isn’t sorted yet but has a proposal in Review',
      ],
    );
    expect(
      all.briefly(ReportKind.income),
      startsWith('S\$25 of costs and S\$80 of income wait in Review'),
    );
  });

  test('every part of the cash adds up to how it changed, with cards, loans, shares and rates', () {
    final demo = Demo(months: 28), full = Ledger.inMemory();
    addTearDown(full.close);
    demo.fill(full);
    keepKind(full, isCompany: true);
    var others = <String>{};
    for (final span in ReportSpan.values) {
      for (var back = 0; back < 3; back++) {
        final all = ReportQuery(span: span, back: back, today: demo.today).answer(LedgerNow(full))!;
        final cash = all.accounts.singleWhere((row) => row.name == 'Cash');
        for (final (i, change) in all.cashChanges!.indexed) {
          expect(change.isClosed, isTrue, reason: '${all.months[i]}: ${change.rest}');
          expect(change.to, cash.amounts[i]);
        }
        expect(all.cashChangesBefore?.every((change) => change.isClosed) ?? true, isTrue);
        others = {
          ...others,
          for (final group in all.cashParts) ...group.parts.map((part) => part.name),
        };
      }
    }
    expect(others, containsAll(['Cards and other loans', 'Investments and things']));
    final all = ReportQuery(today: demo.today).answer(LedgerNow(full))!;
    expect(all.pricesName, 'Rates and prices', reason: 'It has shares.');
    expect(others, isNot(contains('Not explained')));
  });

  test('money that went out can’t be filed under interest, and a split has no owner’s money', () {
    List<String> out({bool withRefunds = false, bool withOwners = false}) => [
      for (final category in categoriesFor(
        now(),
        isIncome: false,
        withRefunds: withRefunds,
        withOwners: withOwners,
      ))
        category.name,
    ];
    expect(out(), isNot(contains('Sales')));
    expect(out(withRefunds: true), allOf(contains('Sales'), isNot(contains('Interest'))));
    expect(out(withRefunds: true), isNot(contains('Paid to owner')));
    expect(out(withOwners: true), contains('Paid to owner'));
  });

  test('guesses are for a business', () {
    String? guess(String text) => guessFor(
      BankText.read(text.replaceFirst('+', '')),
      isOut: !text.startsWith('+'),
      mainCurrency: 'SGD',
      isCompany: true,
    )?.split(':').last;
    const expected = {
      '+Card payment': 'Sales',
      'Refund': 'Sales',
      'Payment that failed': 'Sales',
      'Stripe fee': 'Fees',
      'Tax on Stripe fee': 'Fees',
      'Fee for: Card payment': 'Fees',
      'Payout Pay SGD 45.00 to DigitalOcean': 'Software-And-Hosting',
      'GITHUB, INC.': 'Software-And-Hosting',
      'ANTHROPIC': 'Software-And-Hosting',
      'CPF BOARD': 'Salaries-And-CPF',
      'ACRA': 'Tax-And-Government-Fees',
      'YA KUN KAYA': 'Meals-And-Entertainment',
      'SMRT 0123': 'Travel',
      '+Adjustment Reason: Reward from Airwallex': 'Other-Income',
      'Payout to your bank': null,
      '+HERON': null,
      'Card transaction of 90 JPY issued by Finch TOKYO Finch TOKYO': null,
    };
    expect({for (final text in expected.keys) text: guess(text)}, expected);
  });

  group('its settings', () {
    final today = Day(2030, 12, 5);
    void book(Day day, Map<String, (int, String)> amounts) => ledger.enter(
      'Booked',
      Transaction(
        Head(day),
        flag: '*',
        narration: 'Booked',
        postings: [
          for (final MapEntry(key: account, value: (number, currency)) in amounts.entries)
            Posting(account, number: Decimal.parse('$number'), currency: currency),
        ],
      ),
    );
    void bookTwoYears() {
      for (var month = Month(2029, 1); month != Month(2030, 12); month += 1) {
        book(month.first, {'Assets:Dbs': (10, 'SGD'), 'Income:Sales': (-10, 'SGD')});
      }
      book(Day(2030, 11, 2), {'Assets:Wise': (5, 'USD'), 'Income:Sales': (-5, 'USD')});
    }

    CompanySettings? settings() => const CompanySettingsQuery().answer(now());
    Message save({String? currency, int yearEnd = 12}) =>
        make(SaveCompanySettings(currency: currency, yearEnd: yearEnd, today: today));
    Report report([int back = 0]) =>
        ReportQuery(span: ReportSpan.year, back: back, today: today).answer(now())!;

    test('are the most used currency and the calendar year until somebody says otherwise', () {
      expect(settings(), isNull, reason: 'it is empty');
      bookTwoYears();
      final CompanySettings(:currency, :usual, :currencies, :year) = settings()!;
      expect((currency, usual, year), (null, 'SGD', FinancialYear.calendar));
      expect(currencies.take(2), ['SGD', 'USD']);
      expect(currencies.toSet(), hasLength(currencies.length));
      expect(report().spanned, '2030 so far');
    });

    test('are for all reports, stay in the file, and one undo takes them back', () {
      bookTwoYears();
      final Message(:text, :undo) = save(currency: 'USD', yearEnd: 3);
      expect(text, 'Totals are in USD, and the financial year ends in March');
      expect((report().currency, now().mainCurrency), ('USD', 'USD'));
      expect(report().spanned, 'FY2031 so far');
      expect(report().period, MonthRange(Month(2030, 4), Month(2030, 11)));
      expect((report(1).spanned, report(1).isSoFar), ('FY2030', false));
      expect(report(1).period, MonthRange(Month(2029, 4), Month(2030, 3)));
      expect(report(2).period.last, Month(2029, 3));
      expect(report(2).canGoEarlier, isFalse);

      final text2030 = ledger.exportBeancount();
      expect(text2030, contains('option "operating_currency" "USD"'));
      expect(text2030, contains('custom "fava-option" "fiscal-year-end" "03-31"'));

      ledger.undo(undo!);
      expect((now().mainCurrency, report().spanned), ('SGD', '2030 so far'));
    });

    test('don’t say what currency a bank’s file is in', () {
      bookTwoYears();
      save(currency: 'USD');
      final file = TableFile.of(
        'heron.csv',
        utf8.encode('Date,Text,Amount\n2030-11-03,OWL,-4.00\n2030-11-04,WREN,-5.00\n'),
      )!;
      expect(FileToLabelQuery(file).answer(now()).currency, 'SGD');
    });

    test('change one at a time, and go back to what they were', () {
      bookTwoYears();
      expect(save(yearEnd: 6).text, 'The financial year ends in June');
      expect(save(currency: 'USD', yearEnd: 6).text, 'Totals are in USD');
      expect(save(currency: 'USD', yearEnd: 6).undo, isNull);
      expect(save().text, 'Totals are in SGD, and the financial year ends in December');
      expect((settings()!.currency, settings()!.year), (null, FinancialYear.calendar));
      expect(ledger.entries.whereType<Custom>(), hasLength(1));
      expect(ledger.exportBeancount(), isNot(contains('operating_currency')));
    });

    test('are the years to choose from among the transactions', () {
      bookTwoYears();
      save(yearEnd: 3);
      final periods = FilterChoicesQuery(const TransactionFilter(), today).answer(now()).periods;
      expect(
        [for (final period in periods) period.name],
        ['Last 3 months', 'Last 12 months', 'FY2031', 'FY2030', 'FY2029'],
      );
    });

    test('count for nothing in a household', () {
      bookTwoYears();
      save(currency: 'USD', yearEnd: 3);
      keepKind(ledger, isCompany: false);
      expect(settings(), isNull);
      expect((now().mainCurrency, report().spanned), ('SGD', '2030 so far'));
      expect(save, throwsArgumentError);
    });
  });

  test('nobody is asked whose an account is, until somebody was named', () {
    ledger.importStatements([
      bankFile('Dbs', '1', [('01-03', '5', 'Heron')]),
    ]);
    final account = ledger.bankAccounts.single.name;
    expect(OwnersQuery(account).answer(now()), isNull);
    make(SetOwners(account, const ['Mei']));
    expect(OwnersQuery(account).answer(now())?.owners, ['Mei']);
  });

  test('has investments once there is a trade', () {
    bool hasAny() => HasInvestmentsQuery(today: Day(2030, 12, 5)).answer(now());
    ledger.importStatements([
      bankFile('Dbs', '1', [('01-03', '5', 'Heron')]),
    ]);
    expect(hasAny(), isFalse);
    ledger.importStatements([
      tradesFile('Kestrel', [('02-03', 'AAPL', '2', '100')]),
    ]);
    expect(hasAny(), isTrue);
  });
}
