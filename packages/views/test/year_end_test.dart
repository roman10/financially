import 'dart:convert';
import 'dart:typed_data';

import 'package:importer/src/xlsx/zip.dart';
import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/ledger/kind.dart';
import 'package:views/src/reports/report.dart' show reportOfYear;
import 'package:views/src/review/owners.dart';
import 'package:views/src/year_end/workbook.dart';
import 'package:views/src/year_end/year_end_files.dart' show safeName;
import 'package:views/src/year_end/zip.dart';
import 'package:views/views.dart';

import 'files.dart';

/// What a year of a business still needs, and the files for its accountant.
void main() {
  late Ledger ledger;
  setUp(() {
    ledger = Ledger.inMemory();
    keepKind(ledger, isCompany: true);
  });
  tearDown(() => ledger.close());

  final newYear = Day(2031, 1, 10);
  LedgerNow now() => LedgerNow(ledger);
  T make<T>(LedgerChange<T> change) => change.make(now(), (_) {}) as T;
  YearEnd? asked({int? year, Day? today}) =>
      YearEndQuery(year: year, today: today ?? newYear).answer(now());
  YearEnd end({int? year, Day? today}) => asked(year: year, today: today)!;
  List<String> issues(String check, {int? year, Day? today}) => [
    for (final issue in end(
      year: year,
      today: today,
    ).checks.singleWhere((one) => one.title == check).issues)
      issue.title,
  ];

  void book(
    Day day,
    Map<String, String> amounts, {
    String currency = 'SGD',
    String text = 'Heron',
  }) => ledger.enter(
    text,
    Transaction(
      Head(day),
      flag: '*',
      narration: text,
      postings: [
        for (final MapEntry(key: account, value: number) in amounts.entries)
          Posting(account, number: Decimal.parse(number), currency: currency),
      ],
    ),
  );

  YearEndFiles saved({
    int year = 2030,
    String company = 'Heron',
    bool withBankFiles = true,
    Day? today,
  }) => YearEndFilesQuery(
    year: year,
    company: company,
    withBankFiles: withBankFiles,
    today: today ?? newYear,
  ).answer(now())!;

  /// The texts and numbers of each row in a sheet of the workbook, by its name.
  Map<String, List<List<String>>> sheetsOf(YearEndFiles files) {
    final zip = ZipFile(files.bytes);
    final book = ZipFile(zip.file(zip.names.singleWhere((name) => name.endsWith('.xlsx')))!);
    String read(String name) => utf8.decode(book.file(name)!);
    final names = [
      for (final match in RegExp('<sheet name="([^"]+)"').allMatches(read('xl/workbook.xml')))
        match[1]!,
    ];
    return {
      for (final (i, name) in names.indexed)
        name: [
          for (final row in RegExp(
            '<row [^>]*>(.*?)</row>',
            dotAll: true,
          ).allMatches(read('xl/worksheets/sheet${i + 1}.xml')))
            [
              for (final cell in RegExp(
                '<(?:v|t xml:space="preserve")>(.*?)</(?:v|t)>',
                dotAll: true,
              ).allMatches(row[1]!))
                cell[1]!,
            ],
        ],
    };
  }

  group('the year it is about', () {
    setUp(() {
      book(Day(2028, 5, 3), {'Assets:Wren': '10', 'Income:Sales': '-10'});
      book(Day(2031, 1, 3), {'Assets:Wren': '10', 'Income:Sales': '-10'});
    });

    test('is the last one that is over, or in its last month', () {
      expect(end().year, 2030);
      expect(end(today: Day(2031, 11, 30)).year, 2030);
      expect(end(today: Day(2031, 12, 1)).year, 2031);
    });

    test('goes from the first one with something in it to the one of today', () {
      expect((end(year: 2028).canGoEarlier, end(year: 2028).canGoLater), (false, true));
      expect((end(year: 2031).canGoEarlier, end(year: 2031).canGoLater), (true, false));
      expect((end(year: 1999).year, end(year: 2099).year), (2028, 2031));
      expect(end(year: 2028).covered, MonthRange(Month(2028, 5), Month(2028, 12)));
    });

    test('follows the financial year', () {
      make(SaveCompanySettings(currency: 'SGD', yearEnd: 3, today: newYear));
      final shown = end();
      expect((shown.year, shown.name), (2030, 'FY2030'));
      expect(shown.days, '1 April 2029 to 31 March 2030');
      expect(shown.isCurrencyChosen, isTrue);
      expect(end(today: Day(2031, 3, 31)).name, 'FY2031');
    });

    test('isn’t ready before it is over', () {
      final shown = end(year: 2031);
      expect((shown.isOver, shown.isReady, shown.issues), (false, false, 0));
      expect(shown.answer.title, 'All of 2031 so far is in order');
      expect(end(year: 2030).answer.title, '2030 is ready for your accountant');
      expect(end(year: 2030, today: Day(2030, 12, 31)).isOver, isFalse);
    });
  });

  test('a household and an empty ledger have none', () {
    expect(asked(), isNull);
    book(Day(2030, 5, 3), {'Assets:Wren': '10', 'Income:Sales': '-10'});
    expect(asked(), isNotNull);
    make(const KeepKind(isCompany: false));
    expect(asked(), isNull);
    final files = YearEndFilesQuery(year: 2030, company: '', withBankFiles: true, today: newYear);
    expect(files.answer(now()), isNull);
  });

  test('an account whose files end long before the year does is missing some', () {
    ledger
      ..importStatements([
        bankFile('Kestrel', '700001234', [('02-01', '100.00', 'FINCH'), ('03-03', '5.00', 'WREN')]),
      ])
      ..setBalance(
        ledger.bankAccounts.single.name,
        StatedBalance(Day(2030, 2, 1), Decimal.zero),
        'SGD',
      );
    expect(issues('Bank files'), ['Kestrel •••• 1234 has no file for April to December 2030']);
    // A month that isn't over can't have one yet.
    expect(issues('Bank files', year: 2030, today: Day(2030, 5, 20)), [
      'Kestrel •••• 1234 has no file for April',
    ]);
  });

  test('an account without a balance, and what isn’t sorted, are to put right', () {
    ledger.importStatements([
      bankFile('Kestrel', '700001234', [('11-01', '100.00', 'FINCH'), ('12-03', '-5.00', 'WREN')]),
    ]);
    expect(issues('Balances'), ['What Kestrel •••• 1234 holds isn’t known']);
    expect(issues('Sorting'), [
      '2 transactions aren’t sorted yet',
      '1 large payment may be the owner’s money',
    ]);
    final shown = end();
    expect(shown.answer.title, '3 things to put right in 2030');
    expect(shown.files, 1);
    final sorting = shown.checks.singleWhere((one) => one.title == 'Sorting').issues.first;
    expect(sorting.detail, startsWith(r'S$100 of income and S$5 of costs are in no category'));
    expect(sorting.opens, isA<ReviewPlace>());
  });

  group('the profit', () {
    void bank(List<(String, String, String)> rows) =>
        ledger.importStatements([bankFile('Kestrel', '700001234', rows)]);
    YearFigure profit() => end().figures.first;

    test('is provisional while much of it is unsorted, also in the workbook', () {
      book(Day(2030, 5, 3), {'Assets:Wren': '800', 'Income:Sales': '-800'});
      bank([('11-01', '150.00', 'FINCH'), ('12-03', '-50.00', 'WREN')]);
      expect(
        (profit().name, profit().note),
        ('Provisional profit', '20% of income and costs isn’t sorted yet'),
      );
      final sheets = sheetsOf(saved());
      List<String> inSheet(String name) => [for (final row in sheets[name]!) ...row];
      expect(inSheet('Read me first'), contains('Provisional'));
      expect(inSheet('Profit and loss'), contains('Provisional profit'));
      expect(inSheet('Profit and loss'), isNot(contains('Profit')));
      expect(inSheet('Balance sheet'), contains('Provisional profit'));
    });

    test('is just that once little is left, unless the rest is more than all of it', () {
      book(Day(2030, 5, 3), {'Assets:Wren': '1000', 'Income:Sales': '-1000'});
      bank([('12-03', '-50.00', 'WREN')]);
      expect((profit().name, profit().note), ('Profit', null));
      expect(
        sheetsOf(saved())['Read me first']!.expand((row) => row),
        isNot(contains('Provisional')),
      );
      book(Day(2030, 6, 3), {'Assets:Wren': '-980', 'Expenses:Rent': '980'});
      expect(profit().name, 'Provisional loss');
      expect(profit().note, '2% of income and costs isn’t sorted yet');
    });

    test('says so if nothing is sorted', () {
      bank([('12-03', '-50.00', 'WREN')]);
      expect(profit().note, 'No income or cost is sorted yet');
    });
  });

  group('large payments in', () {
    const text = '1 large payment may be the owner’s money';
    setUp(() {
      ledger.importStatements([
        bankFile('Kestrel', '700001234', [
          ('11-01', '9000.00', 'ROBIN FINCH'),
          ('11-02', '10.00', 'WREN'),
          ('11-04', '-9000.00', 'HERON'),
        ]),
      ]);
    });

    test('are asked about, and never filed', () {
      expect(issues('Sorting'), ['3 transactions aren’t sorted yet', text]);
      final issue = end().checks
          .expand((check) => check.issues)
          .singleWhere((i) => i.title == text);
      final place = issue.opens as ReviewPlace;
      final asked = ReviewQuery(
        place.month,
        entryId: place.entryId,
      ).answer(now()).asked.whereType<AskedFor>().singleWhere((asked) => asked.id == place.entryId);
      expect((asked.mayBeOwners, asked.proposal), (true, null));
      expect(asked.explanation, contains('If an owner put it in'));

      ledger.categorise({place.entryId!: putInByOwner});
      expect(issues('Sorting'), isNot(contains(text)));
      expect(end().figures.first.name, 'Provisional loss');
    });

    test('are no question for a household', () {
      expect(mayBeOwners(now()), hasLength(1));
      make(const KeepKind(isCompany: false));
      expect(mayBeOwners(now()), isEmpty);
    });
  });

  test('a rate of another day, and none at all, are said', () {
    book(Day(2030, 11, 3), {'Assets:Wren': '10', 'Income:Sales': '-10'}, currency: 'USD');
    book(Day(2030, 11, 3), {'Assets:Wren': '10', 'Income:Sales': '-10'}, currency: 'EUR');
    make(SaveCompanySettings(currency: 'SGD', yearEnd: 12, today: newYear));
    ledger.save('Rate', [Price(Head(Day(2030, 11, 5)), 'USD', Decimal.parse('1.3'), 'SGD')]);
    expect(issues('Rates and prices'), [
      'USD is counted at the rate of 5 Nov 2030',
      'EUR has no exchange rate',
    ]);
    ledger.save('Rate', [Price(Head(Day(2030, 12, 30)), 'USD', Decimal.parse('1.3'), 'SGD')]);
    expect(issues('Rates and prices'), ['EUR has no exchange rate']);
  });

  Decimal sumOf(Iterable<String> all) =>
      all.fold(Decimal.zero, (sum, one) => sum + Decimal.parse(one));

  test('the sheets of every year add up, and say the same', () {
    final demo = Demo(months: 28);
    demo.fill(ledger);
    for (final year in [2028, 2029, 2030]) {
      final sheets = sheetsOf(saved(year: year, today: demo.today));
      expect(sheets.keys, [
        'Read me first',
        'Profit and loss',
        'Balance sheet',
        'Cash flow',
        'Journal',
        'Bank files',
      ]);
      List<String> row(String sheet, String name) =>
          sheets[sheet]!.firstWhere((row) => row.isNotEmpty && row.first == name);
      Decimal first(String sheet, String name) => Decimal.parse(row(sheet, name)[1]);

      final profit = first('Profit and loss', 'Profit');
      expect(
        profit,
        first('Profit and loss', 'Total income') - first('Profit and loss', 'Total costs'),
      );
      expect(first('Balance sheet', 'Profit'), profit);
      expect(first('Cash flow', 'From the business'), profit);

      final [end, _] = [...row('Balance sheet', 'Net assets').skip(1)];
      expect(
        Decimal.parse(end),
        first('Balance sheet', 'Total assets') - first('Balance sheet', 'Total liabilities'),
      );
      final sheet = sheets['Balance sheet']!;
      final from = sheet.indexWhere((row) => row.firstOrNull == 'Why the net assets changed');
      final to = sheet.indexWhere(
        (row) => row.firstOrNull?.startsWith('Net assets on') ?? false,
        from + 2,
      );
      expect(sumOf(sheet.sublist(from + 1, to).map((row) => row[1])), Decimal.parse(end));
      expect(sheet[to][1], end);
      expect(sheet.map((row) => row.firstOrNull), isNot(contains('Not explained')));

      expect(
        first('Cash flow', 'Cash at the end') - first('Cash flow', 'Cash at the start'),
        first('Cash flow', 'Change in cash'),
      );
    }
  });

  test('every transaction of the year is in the journal, with as much debit as credit', () {
    book(Day(2029, 12, 31), {'Assets:Wren': '7', 'Income:Sales': '-7'});
    book(Day(2030, 1, 1), {'Assets:Wren': '10.50', 'Income:Sales': '-10.50'}, text: 'Finch');
    book(Day(2030, 12, 31), {'Expenses:Rent': '4', 'Assets:Wren': '-4'}, text: '=1+1');
    book(Day(2031, 1, 1), {'Assets:Wren': '9', 'Income:Sales': '-9'});
    final rows = sheetsOf(saved())['Journal']!.skip(3).toList();
    expect(
      [for (final row in rows) row.take(7).toList()],
      [
        ['1', '47484', 'Finch', 'Wren', 'Asset', 'SGD', '10.50'],
        ['1', '47484', 'Finch', 'Sales', 'Income', 'SGD', '10.50'],
        ['2', '47848', '=1+1', 'Rent', 'Cost', 'SGD', '4'],
        ['2', '47848', '=1+1', 'Wren', 'Asset', 'SGD', '4'],
      ],
    );
  });

  group('a transfer', () {
    /// What each number of the journal has: the days, accounts and amounts of its lines.
    Map<String, List<String>> journal({int year = 2030, Day? today}) {
      final numbers = <String, List<String>>{};
      for (final row in sheetsOf(saved(year: year, today: today))['Journal']!.skip(3)) {
        final day = Day(1899, 12, 30).addDays(int.parse(row[1]));
        (numbers[row[0]] ??= []).add('${day.short} ${row[3]} ${row[5]} ${row[6]}');
      }
      expect(end(year: year, today: today).transactions, numbers.length);
      return numbers;
    }

    void send(String left, String arrived) => ledger.importStatements([
      bankFile('Kestrel', '700001234', [(left, '-50.00', 'Transfer to 800005678')]),
      bankFile('Heron', '800005678', [(arrived, '50.00', 'Transfer from 700001234')]),
    ]);

    test('has one number, and counts once', () {
      send('03-01', '03-03');
      book(Day(2030, 3, 2), {'Assets:Wren': '7', 'Income:Sales': '-7'});
      expect(ledger.transfers, hasLength(1));
      expect(journal(), {
        '1': [
          '1 Mar Kestrel •••• 1234 SGD 50.00',
          '1 Mar On its way SGD 50.00',
          '3 Mar Heron •••• 5678 SGD 50.00',
          '3 Mar On its way SGD 50.00',
        ],
        '2': ['2 Mar Wren SGD 7', '2 Mar Sales SGD 7'],
      });
    });

    test('begins with what left, also if both sides are of one day', () {
      send('03-01', '03-01');
      expect(journal()['1']!.first, startsWith('1 Mar Kestrel'));
    });

    test('has one side in each year if it crosses their end', () {
      send('06-30', '07-01');
      make(SaveCompanySettings(currency: 'SGD', yearEnd: 6, today: newYear));
      expect(ledger.transfers, hasLength(1));
      expect(journal()['1'], hasLength(2));
      expect(journal()['1']!.first, startsWith('30 Jun Kestrel'));
      expect(journal(year: 2031)['1']!.first, startsWith('1 Jul Heron'));
    });

    test('into another currency has one number too', () {
      StatementFile side(String currency, String amount, String other, String others) {
        final file = bankFile('Wren', '900001111', [
          ('03-04', amount, 'Changed'),
        ], currency: currency);
        final Statement(:account, :proof, rows: [row]) = file.statements.single;
        return StatementFile(
          name: file.name,
          bytes: file.bytes,
          format: file.format,
          statements: [
            Statement(
              account: account,
              currency: currency,
              proof: proof,
              rows: [
                StatementRow(
                  line: row.line,
                  day: row.day,
                  amount: row.amount,
                  text: row.text,
                  foreign: AmountValue(Decimal.parse(other), others),
                ),
              ],
            ),
          ],
        );
      }

      ledger.importStatements([
        side('SGD', '-50.00', '-37.00', 'USD'),
        side('USD', '37.00', '50.00', 'SGD'),
      ]);
      expect(ledger.transfers, hasLength(1));
      expect(journal().values.single, hasLength(4));
    });

    test('and a balance set by hand are counted alike on the page and in the journal', () {
      send('03-01', '03-03');
      for (final account in [...ledger.bankAccounts]) {
        ledger.setBalance(account.name, StatedBalance(Day(2030, 5, 1), Decimal.parse('90')), 'SGD');
      }
      expect(journal().length, greaterThan(1));
    });

    test('is together in every year of a ledger with trades and several currencies', () {
      final demo = Demo(months: 28);
      demo.fill(ledger);
      var paired = 0;
      for (final year in [2028, 2029, 2030]) {
        journal(year: year, today: demo.today);
        final period = reportOfYear(now(), year, today: demo.today)!.report.period;
        final all = journalOf(now(), period);
        expect(
          all.expand((together) => together),
          unorderedEquals(ledger.book.transactions.where((one) => period.has(one.day))),
        );
        final numbers = {
          for (final (i, together) in all.indexed)
            for (final one in together) ?one.entry.id: i,
        };
        for (final Transfer(:from, :to) in ledger.transfers) {
          if ((numbers[from], numbers[to]) case (final left?, final arrived?)) {
            expect(left, arrived);
            paired++;
          }
        }
      }
      expect(paired, greaterThan(0));
    });
  });

  test('the banks’ files are beside the workbook, unless they are left out', () {
    StatementFile file(String name, String number, String day) {
      final made = bankFile('Kestrel', number, [(day, '5.00', 'FINCH')]);
      return StatementFile(
        name: name,
        bytes: utf8.encode('$name $number'),
        format: made.format,
        statements: made.statements,
      );
    }

    ledger.importStatements([
      file('a/export.csv', '700001234', '03-01'),
      file('b/Export.csv', '700005678', '03-01'),
      file('../..', '700009999', '03-01'),
    ]);
    final all = saved(company: 'Heron/Co: "A"');
    expect(all.name, 'Heron-Co- -A- year end 2030.zip');
    final zip = ZipFile(all.bytes);
    expect(zip.names.first, 'Heron-Co- -A- year end 2030.xlsx');
    expect(
      zip.names.skip(1),
      unorderedEquals(['Bank files/export.csv', 'Bank files/Export (2).csv', 'Bank files/File']),
    );
    final texts = {for (final name in zip.names.skip(1)) utf8.decode(zip.file(name)!)};
    expect(texts, {'a/export.csv 700001234', 'b/Export.csv 700005678', '../.. 700009999'});
    expect(ZipFile(saved(withBankFiles: false).bytes).names, hasLength(1));
    // None is from this year.
    book(Day(2029, 5, 1), {'Assets:Wren': '7', 'Income:Sales': '-7'});
    expect(ZipFile(saved(year: 2029).bytes).names, hasLength(1));
  });

  test('amounts in the workbook aren’t hidden, and those on screen are', () {
    book(Day(2030, 5, 3), {'Assets:Wren': '1234', 'Income:Sales': '-1234'});
    addTearDown(() => Money.isHidden = false);
    Money.isHidden = true;
    expect(end().figures.first.amount, isNot(contains('1,234')));
    final files = Money.exactly(saved);
    expect(sheetsOf(files)['Profit and loss']!.last[1], '1234.00');
    expect(
      YearEndFilesQuery(year: 1, company: '', withBankFiles: true, today: newYear).isExact,
      isTrue,
    );
  });

  test('a workbook keeps every letter, and what XML can’t have is left out', () {
    final bytes = workbookOf([
      const Sheet(
        'A & B',
        widths: [10],
        rows: [
          [Cell.text('<b> & "x" \u0001é 鸟')],
        ],
      ),
    ], on: newYear);
    final sheet = utf8.decode(ZipFile(bytes).file('xl/worksheets/sheet1.xml')!);
    expect(sheet, contains('&lt;b&gt; &amp; &quot;x&quot; é 鸟'));
    expect(sheet, isNot(contains('<f>')));
  });

  test('a ZIP file can be empty or have an empty file', () {
    expect(ZipFile(zipOf(const {}, on: newYear)).names, isEmpty);
    expect(ZipFile(zipOf({'é.txt': Uint8List(0)}, on: newYear)).file('é.txt'), isEmpty);
    expect(safeName('..'), 'File');
  });
}
