import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/src/overview/held.dart' show inCents;
import 'package:views/views.dart';

/// Three reports that add up to one another, and to the other screens.
void main() {
  final long = Demo(months: 28), today = long.today;
  late Ledger demo;
  late LedgerNow now;
  setUpAll(() {
    long.fill(demo = Ledger.inMemory());
    for (final (i, account) in AllOwnersQuery().answer(LedgerNow(demo)).indexed) {
      final owners = [
        ['Adrian'],
        ['Adrian', 'Mei'],
        ['Mei'],
        <String>[],
      ][i % 4];
      SetOwners(account.account, owners).make(LedgerNow(demo), (_) {});
    }
    now = LedgerNow(demo);
  });
  tearDownAll(() => demo.close());

  Decimal sum(Iterable<Decimal> all) => all.fold(Decimal.zero, (sum, one) => sum + one);
  Matcher near(Decimal wanted) =>
      predicate<Decimal>((it) => (it - wanted).abs() < Decimal.parse('0.05'), 'is about $wanted');
  Report reportOf(ReportSpan span, {int back = 0, Whose whose = const Everyone(), LedgerNow? of}) =>
      ReportQuery(span: span, back: back, whose: whose, today: today).answer(of ?? now)!;
  const everybody = [Everyone(), OnePerson('Adrian'), OnePerson('Mei')];

  test('the rows add up to what the report says, in every month of every span', () {
    for (final whose in everybody) {
      for (final span in ReportSpan.values) {
        for (var back = 0; back < 3; back++) {
          final report = reportOf(span, back: back, whose: whose);
          final Report(:changes, :changesBefore, :wentOut, :cameIn, :cpf, :accounts) = report;
          for (final (at, isBefore) in [
            (changes, false),
            if (changesBefore != null) (changesBefore, true),
          ]) {
            List<Decimal> of(ReportRow row) => isBefore ? row.before! : row.amounts;
            for (final (i, change) in at.indexed) {
              expect(change.isClosed, isTrue);
              expect(sum(wentOut.map((row) => of(row)[i])), near(change.wentOut));
              expect(sum(cameIn.map((row) => of(row)[i])), near(change.cameIn));
              expect(cpf == null ? Decimal.zero : of(cpf)[i], near(change.cpfIn));
              expect(sum(accounts.map((row) => of(row)[i])), change.to);
            }
          }
          expect(sum(accounts.map((row) => row.start!)), report.all.from);
          for (final part in report.parts.skip(1)) {
            expect(part.total, near(sum(part.amounts)));
          }
          expect(report.parts.first.total, report.headline(ReportKind.cash));
          // Each part of the change, and together all of it.
          for (final (i, change) in changes.indexed) {
            final [kept, ...others] = report.parts;
            expect(kept.amounts[i], report.keptOf(change));
            expect(change.kept + sum(others.map((part) => part.amounts[i])), near(change.change));
          }
        }
      }
    }
  });

  test('it has the numbers of the overview', () {
    var compared = 0;
    for (final whose in everybody) {
      final report = reportOf(ReportSpan.twelve, whose: whose);
      for (final (i, month) in report.months.indexed) {
        final overview = OverviewQuery(month: month, whose: whose, today: today).answer(now)!;
        expect(report.changes[i].to, overview.worth.amount);
        // It leads to that number in the report.
        final opened = overview.opensReport! as ReportsPlace;
        expect((opened.kind, opened.back, opened.month), (ReportKind.assets, 0, month));
        expect(opened.whose, overview.whose);
        final spending = SpendingQuery(month: month, whose: whose, today: today).answer(now);
        expect(inCents(report.changes[i].wentOut, 'SGD'), spending.wentOut);
        expect(inCents(report.changes[i].cameIn, 'SGD'), spending.cameIn);
        expect(spending.kept.amount, report.keptOf(report.changes[i]));
        // Each category too, with as much of it only proposed.
        final rows = {
          for (final row in spending.rows)
            if (!row.name.endsWith(' others') && !row.amount.amount.isZero)
              row.name: (row.amount, row.proposed),
        };
        rows.forEach((name, amounts) {
          compared++;
          final row = report.wentOut.singleWhere((row) => name == row.name);
          expect(amounts, (
            inCents(row.amounts[i], 'SGD'),
            inCents(row.proposed.elementAtOrNull(i) ?? Decimal.zero, 'SGD'),
          ), reason: '$name in $month');
        });
        final unsorted = report.wentOut.where((row) => row.isUnsorted).firstOrNull;
        expect(inCents(unsorted?.amounts[i] ?? Decimal.zero, 'SGD'), spending.unsorted);
        expect(
          {
            for (final row in report.accounts)
              if (!row.amounts[i].isZero) row.name: row.amounts[i],
          },
          {
            for (final group in overview.groups)
              if (!group.worth.amount.isZero) group.name: group.worth.amount,
          },
        );
      }
    }
    expect(compared, greaterThan(100));
  });

  test('every amount is what its parts add up to, and each part is there', () {
    var count = 0;
    for (final whose in everybody) {
      final report = reportOf(ReportSpan.three, whose: whose);
      for (final row in [...report.wentOut, ...report.cameIn, ...report.accounts]) {
        for (final (i, month) in report.months.indexed) {
          final cell = (line: row.line, month: month);
          final ReportParts(:parts, :opens) = ReportPartsQuery(
            cell,
            period: report.period,
            whose: whose,
            today: today,
          ).answer(now);
          expect(sum(parts.map((part) => part.amount.amount)), near(row.amounts[i]));
          for (final part in parts) {
            if (part.entryId case final id?) expect(demo.entry(id), isNotNull);
          }
          if (opens case TransactionsPlace(:final filter) when parts.isNotEmpty) {
            // Nothing in the demo is paid from the CPF, so the list has the same transactions.
            final list = TransactionsQuery(filter, today: today).answer(now);
            expect(
              {for (final row in list.rows) row.entryId},
              {for (final part in parts) ?part.entryId},
            );
          }
          count += parts.length;
        }
      }
    }
    expect(count, greaterThan(100));
  });

  test('what is sure counts under its category, marked, and changes no total', () {
    final report = reportOf(ReportSpan.three), sorted = Ledger.inMemory();
    addTearDown(sorted.close);
    long.fill(sorted);
    final before = {for (final row in report.wentOut) row.name: row};
    final marked = report.wentOut.where((row) => row.isProposed).toList();
    expect(marked, isNotEmpty);
    expect(marked.any((row) => row.isUnsorted), isFalse);
    expect(report.notes.map((note) => note.text), contains(contains('is only proposed')));

    // Accepting all that is sure gives the same numbers, without the marks.
    final sure = const ReviewQuery.everywhere().answer(LedgerNow(sorted)).asked.first as AskedAll;
    expect(sure.isSure, isTrue);
    FileAnswers([for (final part in sure.parts) FiledAs.of(part, part.proposal!.purpose)])
        .make(LedgerNow(sorted), (_) {});
    final after = reportOf(ReportSpan.three, of: LedgerNow(sorted));
    expect(after.all.wentOut, report.all.wentOut);
    expect(after.all.cameIn, report.all.cameIn);
    for (final row in after.wentOut.where((row) => !row.isUnsorted)) {
      expect(row.amounts, [for (final amount in before[row.name]!.amounts) amount]);
    }
  });

  test('the spans go back as far as the ledger does, and not into its missing months', () {
    expect(reportOf(ReportSpan.twelve).spanned, 'Dec 2029 – Nov 2030');
    expect(reportOf(ReportSpan.three).spanned, 'Sep – Nov 2030');
    final year = reportOf(ReportSpan.year);
    expect((year.spanned, year.months.length, year.canGoLater), ('2030 so far', 11, false));
    final before = reportOf(ReportSpan.year, back: 1);
    expect((before.spanned, before.months.length, before.canGoLater), ('2029', 12, true));
    // The demo starts in August 2028.
    final first = reportOf(ReportSpan.year, back: 2);
    expect((first.months.length, first.canGoEarlier), (5, false));
    expect(first.months.first, Month(2028, 8));
    expect(reportOf(ReportSpan.year, back: 9).back, 2);

    expect(reportOf(ReportSpan.twelve).canCompare, isTrue);
    expect(before.canCompare, isFalse);
    expect(reportOf(ReportSpan.twelve).allBefore!.to, reportOf(ReportSpan.twelve).all.from);
  });

  test('it says the answer first, for one and for everyone', () {
    final report = reportOf(ReportSpan.twelve),
        hers = reportOf(ReportSpan.twelve, whose: const OnePerson('Mei'));
    String cash(Decimal amount) => report.cash(amount);
    final all = report.all, kept = cash(report.keptOf(all));
    expect(report.say(ReportKind.cash).title, startsWith('You kept $kept, '));
    expect(report.say(ReportKind.cash, isShort: true).title, '$kept kept');
    expect(report.say(ReportKind.income).title, '${cash(all.cameIn)} came in');
    expect(report.say(ReportKind.assets).title, startsWith('You have ${cash(all.to)}, '));
    expect(hers.say(ReportKind.assets).title, startsWith('Mei has '));
    expect(
      report.say(ReportKind.cash, isCompared: true).text,
      matches(RegExp(r'^(S\$[\d,]+ (more|less) than|A) ')),
    );
    for (final kind in ReportKind.values) {
      for (final isShort in [true, false]) {
        for (var i = -1; i < report.months.length; i++) {
          final (:title, :text) = report.say(kind, index: i < 0 ? null : i, isShort: isShort);
          expect(title, isNotEmpty);
          expect('$title $text', isNot(contains('  ')));
          expect('$title $text', isNot(contains(RegExp('null|−S\\\$0\\b|Expenses|Income:'))));
        }
      }
    }
  });

  test('what stands out is said, and leads to it', () {
    final report = reportOf(ReportSpan.twelve);
    final all = [for (final kind in ReportKind.values) ...report.findings(kind)];
    expect(all.map((one) => one.text), contains(matches(r'^Travel in May 2030: S\$[\d,]+$')));
    expect(all.map((one) => one.text), contains(endsWith('isn’t sorted yet')));
    for (final Finding(:text, :month, :line) in all) {
      if (month == null) {
        // The amount that it says is all of what it leads to.
        expect(text, startsWith(report.cash(report.row(line!)!.total)));
        continue;
      }
      expect(report.months, contains(month));
      if (line != null) {
        final row = report.row(line)!;
        expect(row.amounts[report.months.indexOf(month)].isZero, isFalse);
      }
    }
    expect(all.where((one) => one.month == null), isNotEmpty);
  });

  test('a line without a month is all that is in it', () {
    for (final whose in everybody) {
      final report = reportOf(ReportSpan.twelve, whose: whose);
      for (final row in [...report.wentOut, ...report.cameIn]) {
        final ReportParts(:parts, :opens) = ReportPartsQuery(
          (line: row.line, month: null),
          period: report.period,
          whose: whose,
          today: today,
        ).answer(now);
        expect(sum(parts.map((part) => part.amount.amount)), near(row.total));
        final filter = (opens! as TransactionsPlace).filter;
        expect(filter.period, report.period);
        final list = TransactionsQuery(filter, today: today).answer(now);
        expect(
          {for (final row in list.rows) row.entryId},
          {for (final part in parts) ?part.entryId},
        );
        expect(row.average! * Decimal.parse('12'), near(row.total));
      }
      for (final row in report.accounts) {
        expect(row.average, isNull);
      }
    }
  });

  test('what came in, less what went out, is what it says was kept, to the dollar', () {
    for (final whose in everybody) {
      final report = reportOf(ReportSpan.twelve, whose: whose);
      for (final index in [null, for (var i = 0; i < report.months.length; i++) i]) {
        final change = index == null ? report.all : report.changes[index];
        final kept = report.keptOf(change);
        expect(kept, change.cameIn.withScale(0) - change.wentOut.withScale(0));
        expect((kept - change.kept).abs() <= Decimal.one, isTrue);
        expect(report.headline(ReportKind.cash, index: index), kept);
        expect(report.say(ReportKind.cash, index: index).title, contains(report.cash(kept.abs())));
        expect(report.headline(ReportKind.income, index: index), change.cameIn);
        expect(report.headline(ReportKind.assets, index: index), change.to);
      }
    }
  });

  test('a month is always named, also where there is little room', () {
    final report = reportOf(ReportSpan.twelve);
    for (final kind in ReportKind.values) {
      for (final (i, month) in report.months.indexed) {
        for (final isShort in [true, false]) {
          expect(
            report.say(kind, index: i, isShort: isShort).title,
            contains(kind == ReportKind.assets ? month.last.full : month.full),
          );
        }
      }
    }
  });

  test('the notes are about the month that is chosen, and fit in a few words', () {
    final report = reportOf(ReportSpan.three);
    List<String> of(int? index) =>
        report.notesOf(ReportKind.cash, index: index).map((note) => note.text).toList();
    expect(of(0), contains(contains('has no file for September')));
    expect(of(2), isNot(contains(contains('September'))));
    expect(report.monthNotes, hasLength(3));

    final brief = report.briefly(ReportKind.cash);
    expect(brief, matches(RegExp(r'^S\$[\d,]+ is only proposed, and .+ miss(es)? a file$')));
    final amounts = RegExp(r'S\$[\d,]+ is only proposed');
    String? proposed(int? index) => amounts.stringMatch(of(index).join(' '));
    expect(brief, startsWith(proposed(null)!));
    expect(proposed(2), isNot(proposed(null)));
  });

  test('it says which file isn’t there', () {
    final report = reportOf(ReportSpan.three);
    expect(report.missing.first, contains(startsWith('Citi')));
    expect(
      report.notes.map((note) => note.text),
      contains(startsWith('Citi card •••• 7731 has no file for September')),
    );
  });

  group('small ledgers', () {
    Ledger ledgerOf(List<(Day, Map<String, String>)> entries) {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      for (final (day, amounts) in entries) {
        ledger.enter(
          'A',
          Transaction(
            Head(day),
            payee: 'A',
            postings: [
              for (final MapEntry(key: account, value: amount) in amounts.entries)
                Posting(account, number: Decimal.parse(amount), currency: 'SGD'),
            ],
          ),
        );
      }
      return ledger;
    }

    test('an empty one has none', () {
      expect(ReportQuery(today: today).answer(LedgerNow(ledgerOf(const []))), isNull);
    });

    test('one that lost money says so, without a share of what came in', () {
      final ledger = ledgerOf([
        (Day(2030, 11, 3), {'Income:Salary': '-100', 'Assets:Cash': '100'}),
        (Day(2030, 11, 5), {'Expenses:Travel': '400', 'Assets:Cash': '-400'}),
      ]);
      final report = reportOf(ReportSpan.three, of: LedgerNow(ledger));
      expect(report.months, [Month(2030, 11)]);
      expect(report.spanned, 'Nov 2030');
      expect(report.say(ReportKind.cash).title, r'S$300 more went out than came in');
      expect(report.findings(ReportKind.cash).single.text, 'November cost more than came in');
    });

    test('an account that comes later is in every report before that too', () {
      final ledger = ledgerOf([
        (Day(2028, 1, 5), {'Income:Salary': '-1000', 'Assets:Cash': '1000'}),
        (Day(2030, 2, 4), {'Equity:Opening': '-300', 'Assets:Wallet': '300'}),
        (Day(2030, 11, 6), {'Income:Salary': '-10', 'Assets:Cash': '10'}),
      ]);
      final of = LedgerNow(ledger);
      final report = reportOf(ReportSpan.twelve, of: of);
      final earlier = reportOf(ReportSpan.twelve, back: 1, of: of);
      expect(report.all.from, Decimal.parse('1300'));
      expect(earlier.all.to, report.all.from);
      expect(
        earlier.notes.map((note) => note.text),
        contains(contains('is taken to be the same in the months before')),
      );
      final row = earlier.accounts.single;
      final ReportParts(:parts) = ReportPartsQuery(
        (line: row.line, month: earlier.months.last),
        period: earlier.period,
        today: today,
      ).answer(of);
      expect(sum(parts.map((part) => part.amount.amount)), row.amounts.last);
    });

    test('the CPF has a line of its own in Income, and is no part of what was kept', () {
      final ledger = ledgerOf([
        (
          Day(2030, 11, 3),
          {'Income:Salary': '-1370', 'Assets:Cash': '1000', 'Assets:CPF:Ordinary': '370'},
        ),
        (Day(2030, 11, 9), {'Assets:CPF:Ordinary': '-50', 'Expenses:Health': '50'}),
        (Day(2030, 11, 9), {'Assets:Cash': '-200', 'Expenses:Health': '200'}),
      ]);
      final report = reportOf(ReportSpan.three, of: LedgerNow(ledger));
      expect(report.cameIn.single.total, Decimal.parse('1000'));
      expect(report.cpf!.total, Decimal.parse('370'));
      expect(report.wentOut.single.total, Decimal.parse('200'));
      final (:title, :text) = report.say(ReportKind.cash);
      expect(title, r'You kept S$800, 80% of what came in');
      expect(report.briefly(ReportKind.cash), isNot(contains('null')));
      expect(text, r'Another S$370 went to CPF. S$50 was paid from CPF, and isn’t in this.');
      // The first screen says the same.
      final Spending(:cameIn, :wentOut, :kept, :paidFromCpf, :rows) = SpendingQuery(
        month: Month(2030, 11),
        whose: const Everyone(),
        today: today,
      ).answer(LedgerNow(ledger));
      expect(
        [
          for (final money in [cameIn, wentOut, kept, paidFromCpf, rows.single.amount]) money.text,
        ],
        [r'S$1,000.00', r'S$200.00', r'S$800.00', r'S$50.00', r'S$200.00'],
      );
      expect(
        [for (final part in report.parts) (part.name, part.amounts.single)],
        [('Kept', Decimal.parse('800')), ('CPF', Decimal.parse('320'))],
      );
      expect(
        [for (final row in report.accounts) (row.name, row.total)],
        [('Cash', Decimal.parse('800')), ('Retirement', Decimal.parse('320'))],
      );
      final parts = ReportPartsQuery(
        (line: report.cpf!.line, month: Month(2030, 11)),
        period: report.period,
        today: today,
      ).answer(LedgerNow(ledger)).parts;
      expect(parts.single.amount.text, r'S$370.00');
    });
  });
}
