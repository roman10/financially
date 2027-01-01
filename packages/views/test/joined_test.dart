import 'dart:convert';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

import 'files.dart';

/// What two screens say about the same thing has to be the same.
void main() {
  final demo = Demo(), today = demo.today;
  final ledger = Ledger.inMemory();
  late LedgerNow now;
  late Overview overview;
  setUpAll(() {
    demo.fill(ledger);
    now = LedgerNow(ledger);
    overview = OverviewQuery(today: today).answer(now)!;
  });
  tearDownAll(ledger.close);

  /// The list that a place on another screen opens.
  TransactionList opened(Place place, [LedgerNow? of]) =>
      TransactionsQuery((place as TransactionsPlace).filter, today: today).answer(of ?? now);

  test('what was spent is the same on the first screen and above the list it opens', () {
    var converted = 0;
    for (final month in overview.months) {
      final spending = SpendingQuery(
        month: month,
        whose: const Everyone(),
        today: today,
      ).answer(now);
      void isSaid(Place place, Money amount, [Money? usual]) {
        final TransactionList(:rows, :about) = opened(place);
        if (rows.isEmpty) return expect(amount.amount.isZero, isTrue);
        expect(about!.text, contains(' ${amount.text}'), reason: about.title);
        if (usual != null && !usual.amount.isZero) {
          expect(about.text, endsWith('The months before came to ${usual.whole} on average.'));
        }
        if (about.text.contains('at the last rate known then')) converted++;
      }

      for (final SpendingRow(:amount, :usual, :opens) in spending.rows) {
        isSaid(opens, amount, usual);
      }
      final Spending(:sorted, :unsorted, :currency) = spending;
      isSaid(spending.opens, spending.wentOut);
      isSaid(spending.opensUnsorted, unsorted);
    }
    expect(converted, greaterThan(0));
  });

  test('a month of an account opens a file or a list that says the same about it', () {
    for (final AccountGroup(:rows) in overview.groups) {
      for (final MonthCell(:known, :opens) in [for (final row in rows) ...row.cells]) {
        final state = switch (opens) {
          FilesPlace(:final fileId?) => FileQuery(
            fileId,
          ).answer(now)!.parts.map((part) => part.state).reduce((a, b) => a.or(b)),
          _ => null,
        };
        switch (known) {
          case Known.addsUp:
            expect(state, FileState.proven);
          case Known.noBalance:
            expect(state, FileState.unproven);
          case Known.gap:
            expect(state, FileState.missing);
          case Known.noFile:
            expect(opens, const FilesPlace());
          case Known.nothing:
            expect(opens, isNull);
        }
      }
    }
  });

  test('an import shows the months of an account as the first screen does', () {
    final files = const FilesQuery().answer(now).map((file) => file.id);
    final accounts = AccountsInFilesQuery(files, today: today).answer(now)!;
    final shown = {
      for (final AccountGroup(:rows) in overview.groups)
        for (final AccountRow(:name, :cells) in rows)
          name: [for (final (i, cell) in cells.indexed) (overview.months[i], cell.known)],
    };
    final alike = accounts.where((account) => shown.containsKey(account.title));
    expect(alike, hasLength(greaterThan(5)));
    for (final AccountInFiles(:title, :months) in alike) {
      expect(months, shown[title], reason: title);
    }
  });

  test('a gap is told in the same words, also if no file has it', () {
    final needs = NeedsQuery(today: today).answer(now);
    final need = needs.firstWhere((need) => need.title.endsWith('doesn’t add up'));
    expect(FileQuery((need.opens as FilesPlace).fileId!).answer(now), isNotNull);
    const card = TransactionFilter(account: 'Liabilities:UOB:Card:4417');
    expect(opened(const TransactionsPlace(filter: card)).about!.missing, '${need.detail}.');
  });

  /// A file with a purchase on each of some [days] in October, and what the bank says it held then.
  StatementFile october(List<int> days, [Map<int, String> held = const {}]) {
    final file = bankFile('Kestrel', '700001234', [
      for (final day in days) ('10-$day', '-10.00', 'FINCH $day'),
    ]);
    final Statement(:account, :currency, :rows) = file.statements.single;
    return StatementFile(
      name: '$days $held.csv',
      bytes: utf8.encode('$days $held'),
      format: file.format,
      statements: [
        Statement(
          account: account,
          currency: currency,
          proof: held.isEmpty ? Proof.noBalance : Proof.addsUp,
          rows: rows,
          stated: [
            for (final MapEntry(key: day, value: amount) in held.entries)
              StatedBalance(Day(2030, 10, day), Decimal.parse(amount)),
          ],
        ),
      ],
    );
  }

  /// What the need and the month of an account with these [files] open.
  (Need, Place, LedgerNow) octoberOf(List<StatementFile> files) {
    final own = Ledger.inMemory()..importStatements(files);
    addTearDown(own.close);
    final now = LedgerNow(own), row = OverviewQuery(today: today).answer(now)!.groups.single.rows;
    return (NeedsQuery(today: today).answer(now).first, row.single.cells.last.opens!, now);
  }

  test('what is missing between two files is told by the list, as neither file shows it', () {
    final (need, month, now) = octoberOf([
      october([12], {11: '100.00', 14: '90.00'}),
      october([25], {21: '70.00', 28: '60.00'}),
    ]);
    expect(need.detail, r'S$20.00 that went out is missing between 14 Oct and 20 Oct');
    for (final place in [need.opens, month]) {
      expect(opened(place, now).about!.missing, '${need.detail}.');
    }
  });

  test('a month that adds up opens the file with the balances', () {
    final (_, month, now) = octoberOf([
      october([25], {21: '70.00', 28: '60.00'}),
      october([10, 25]),
    ]);
    final file = FileQuery((month as FilesPlace).fileId!).answer(now)!;
    expect(file.parts.single.state, FileState.proven);
  });
}
