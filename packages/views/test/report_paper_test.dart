import 'dart:convert';

import 'package:importer/src/xlsx/zip.dart';
import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/ledger/kind.dart';
import 'package:views/views.dart';

/// A report as it is in a file.
void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  final today = Demo.defaultToday;
  ReportPaper paper(
    ReportKind kind, {
    Ledger? of,
    ReportSpan span = ReportSpan.twelve,
    bool isCompared = false,
    Whose whose = const Everyone(),
  }) => ReportPaper(
    ReportToSaveQuery(ReportQuery(span: span, whose: whose, today: today))
        .answer(LedgerNow(of ?? ledger))!,
    kind,
    ledger: 'Heron',
    today: today,
    isCompared: isCompared,
  );
  void book(Day day, Map<String, String> amounts, {String currency = 'SGD'}) => ledger.enter(
    'Booked',
    Transaction(
      Head(day),
      flag: '*',
      narration: 'Heron',
      postings: [
        for (final MapEntry(key: account, value: number) in amounts.entries)
          Posting(account, number: Decimal.parse(number), currency: currency),
      ],
    ),
  );
  PaperLine line(ReportPaper paper, String name) =>
      paper.rows.whereType<PaperLine>().firstWhere((line) => line.name == name);
  List<String> cents(PaperLine line) => [
    for (final amount in line.amounts) '${amount.cents}',
    '${line.total.cents}',
  ];
  Decimal sum(Iterable<PaperAmount> amounts) => PaperAmount.zero.madeOf(amounts).cents;

  /// Every sum of [paper] is that of the lines it is about, to the cent, and so is every total.
  void addsUp(ReportPaper paper) {
    for (final row in paper.rows.whereType<PaperLine>()) {
      if (row.start case final start?) {
        expect(row.total.cents, row.amounts.last.cents - start.cents, reason: row.name);
      } else if (!const ['At the start', 'At the end'].contains(row.name)) {
        expect(row.total.cents, sum(row.amounts), reason: row.name);
      }
    }
    List<Decimal> all(Iterable<PaperLine> lines) => [
      for (var i = 0; i < paper.report.months.length; i++)
        sum(lines.map((line) => line.amounts[i])),
      sum(lines.map((line) => line.total)),
      if (paper.isCompared) sum([for (final line in lines) ?line.before]),
    ];
    List<Decimal> of(PaperLine line) => [
      for (final amount in line.amounts) amount.cents,
      line.total.cents,
      if (paper.isCompared) ?line.before?.cents,
    ];
    if (paper.kind == ReportKind.assets) {
      final from = paper.rows.indexWhere(
        (row) => row is PaperHeading && row.name.contains('changed'),
      );
      final parts = paper.rows.skip(from + 1).cast<PaperLine>().toList();
      expect(of(parts.last), all(parts.take(parts.length - 1)));
    }
    if (paper.report.isOfCash(paper.kind)) {
      final parts = [
        for (final row in paper.rows.whereType<PaperLine>())
          if (!row.isSum && !const ['At the start', 'Change in cash'].contains(row.name)) row,
      ];
      expect(of(line(paper, 'Change in cash')), all(parts));
    }
  }

  test('adds up to the cent, for a household and a company, and with a year before', () {
    for (final isCompany in [false, true]) {
      final demo = _demo(Demo(months: 28));
      keepKind(demo, isCompany: isCompany);
      for (final kind in ReportKind.values) {
        for (final isCompared in [false, true]) {
          final made = paper(kind, of: demo, isCompared: isCompared);
          expect(made.isCompared, isCompared);
          addsUp(made);
        }
      }
      demo.close();
    }
  });

  test('has the whole dollars of the screen', () {
    final demo = _demo();
    addTearDown(demo.close);
    final cash = paper(ReportKind.cash, of: demo), report = cash.report;
    for (final (i, change) in report.changes.indexed) {
      expect(line(cash, 'Kept').amounts[i].whole, report.keptOf(change));
      expect(line(cash, 'Came in').amounts[i].whole, change.cameIn.withScale(0));
    }
    final worth = line(paper(ReportKind.assets, of: demo), 'Net worth');
    expect(worth.amounts.last.whole, report.all.to.withScale(0));
    expect(worth.total.whole, report.all.change.withScale(0));
  });

  group('of a company', () {
    setUp(() {
      keepKind(ledger, isCompany: true);
      book(Day(2030, 10, 2), {'Assets:Wren': '1000.10', 'Income:Sales': '-1000.10'});
      book(Day(2030, 11, 3), {'Expenses:Rent': '300.45', 'Assets:Wren': '-300.45'});
    });

    test('is a profit and loss', () {
      final made = paper(ReportKind.income);
      expect((made.title, made.days), ('Profit and loss', '1 Oct 2030 to 30 Nov 2030, in SGD'));
      expect(made.fileName, 'Heron Profit and loss Oct – Nov 2030');
      expect(
        [for (final row in made.rows) row.name],
        ['Income', 'Sales', 'Total income', 'Costs', 'Rent', 'Total costs', 'Profit'],
      );
      expect(cents(line(made, 'Profit')), ['1000.10', '-300.45', '699.65']);
      expect(made.notes.first, contains('not financial statements that are ready to file'));
    });

    test('says that it is provisional, and what isn’t sorted', () {
      book(Day(2030, 11, 4), {'Assets:Wren': '5000', incomeToReview: '-5000'});
      final made = paper(ReportKind.income);
      expect(line(made, 'Provisional profit').total.cents, Decimal.parse('5699.65'));
      expect(made.notes.first, startsWith('Provisional: 79% of income and costs isn’t sorted yet'));
      expect(made.notes, contains(r'S$5,000 of income isn’t sorted yet.'));
      expect(line(paper(ReportKind.assets), 'Provisional profit').isSum, isFalse);
    });

    test('has the balances before the first month in its workbook', () {
      final made = paper(ReportKind.assets);
      expect(line(made, 'Net assets').start!.cents.isZero, isTrue);
      final sheet = _sheetOf(made);
      expect(sheet[2], ['', 'Change', 'Sep 2030', 'Oct 2030', 'Nov 2030']);
      expect(sheet, contains(equals(['Net assets', '699.65', '0.00', '1000.10', '699.65'])));
    });
  });

  test('is about one person, and says so', () {
    book(Day(2030, 11, 3), {'Assets:Wren': '100', 'Income:Salary': '-100'});
    const SetOwners('Assets:Wren', ['Mei', 'Theo']).make(LedgerNow(ledger), (_) {});
    final made = paper(ReportKind.cash, whose: const OnePerson('Mei'));
    expect(made.about, ['Heron', 'Only what is Mei’s']);
    expect(line(made, 'Came in').total.cents, Decimal.parse('50.00'));
  });

  test('has every digit while amounts are hidden', () {
    book(Day(2030, 11, 3), {'Assets:Wren': '4321', incomeToReview: '-4321'});
    Money.isHidden = true;
    addTearDown(() => Money.isHidden = false);
    final made = Money.exactly(() => paper(ReportKind.income));
    expect(made.notes.join(), isNot(contains(Money.dots)));
    expect(onPaper(line(made, 'Came in').total), '4,321');
  });

  test('has names in its workbook that can’t become a formula', () {
    keepKind(ledger, isCompany: true);
    book(Day(2030, 11, 3), {'Expenses:Rent': '5', 'Assets:Wren': '-5'});
    final made = ReportPaper(
      paper(ReportKind.income).report,
      ReportKind.income,
      ledger: '=1+1 <&>',
      today: today,
    );
    expect(_sheetOf(made).first, ['Profit and loss, =1+1 &lt;&amp;&gt;']);
    expect(_xmlOf(made), isNot(contains('<f>')));
  });
}

String _xmlOf(ReportPaper paper) =>
    utf8.decode(ZipFile(paper.workbook).file('xl/worksheets/sheet1.xml')!);

/// The texts and numbers of each row.
List<List<String>> _sheetOf(ReportPaper paper) => [
  for (final row in RegExp('<row [^>]*>(.*?)</row>', dotAll: true).allMatches(_xmlOf(paper)))
    [
      for (final cell in RegExp(
        '<(?:v|t xml:space="preserve")>(.*?)</(?:v|t)>',
        dotAll: true,
      ).allMatches(row[1]!))
        cell[1]!,
    ],
];

Ledger _demo([Demo? demo]) {
  final ledger = Ledger.inMemory();
  (demo ?? Demo()).fill(ledger);
  return ledger;
}
