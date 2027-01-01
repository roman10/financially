/// Statements of CPF, StashAway and Saxo, drawn here with invented rows. The account number of Saxo is
/// that of the CSV file in `fixtures/`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import '../../pdf_text/test/pdf_writer.dart';
import 'helpers.dart';
import 'pdf_test.dart' show changed, refuses;

/// Transfers between the three accounts are one row, and the names of the columns take three lines.
const history = [
  '''
Transaction history
(From 01 Jan 2030 to 31 Mar 2030)
(CPF Account Number: S0000000X)
                              For Mth/                Ordinary       Special        MediSave
Date          Code                        Ref
                              Year of                 Account (\$)    Account (\$)    Account (\$)
01 Jan 2030   BAL                                     1,000.00       500.00         200.00
05 Feb 2030   CON             JAN 2030    A           230.10         60.20          80.30
06 Feb 2030   TRF                                     -300.00        300.00         0.00
1 of 2
''',
  '''
Transaction history
(From 01 Jan 2030 to 31 Mar 2030)
(CPF Account Number: S0000000X)
                              For Mth/                Ordinary       Special        MediSave
Date          Code                        Ref
                              Year of                 Account (\$)    Account (\$)    Account (\$)
20 Mar 2030   PMI                         KITE        0.00           0.00           -90.05
31 Mar 2030   BAL                                     930.10         860.20         190.25
REF A : Kite Pte Ltd
2 of 2
''',
];

/// A year later, with interest. Its days have no year, and the last ones are those of the statement.
const yearly = [
  '''
Yearly Statement of Account for 2030
(CPF Account Number: S0000000X)
Your balances
1 of 2
''',
  '''
3. CPF transactions
(For 01 Jan 2030 to 31 Dec 2030)
(CPF Account Number: S0000000X)
                              For Mth/                Ordinary       Special        MediSave
Date          Code                        Ref
                              Year of                 Account (\$)    Account (\$)    Account (\$)
01 JAN        BAL                                     \$1,000.00      \$500.00        \$200.00
05 FEB        CON             JAN 2030    A           \$230.10        \$60.20         \$80.30
31 DEC        INT             2030                    \$25.00         \$20.00         \$8.00
31 DEC        BAL                                     \$1,255.10      \$580.20        \$288.30
See Appendix for definition of abbreviations.
2 of 2
''',
];

/// Two portfolios. The second has no transactions. Two names in the header are one word, as in the
/// real files, and a name takes two lines.
const portfolios = [
  '''
Monthly Statement
01 Mar 2030 - 31 Mar 2030
0000AB12
PORTFOLIO SUMMARY
Reporting Currency: SGD
Simple Plus         \$0.00        \$1,000.00     \$47.10     -\$0.50     \$1,046.60
Simple Guaranteed   \$500.00      -             \$1.00      -          \$501.00
PORTFOLIO DETAILS / 1
''',
  '''
0000AB12
Simple Plus
Reporting Currency: SGD
                         Opening Balance   Bought    Sold      Rebates   Closing BalanceProfit/Loss %   Total
                         Outstanding                                                                    Units
Kite Money Fund          \$0.00             \$800.00   \$105.00   \$0.00     \$742.00        5.00%           350.0000
Class A (KITEFND)
Cash SGD                 \$1,000.00         -         -         \$0.00     \$304.60                        304.60
Total                    \$1,000.00         \$800.00   \$105.00   \$0.00     \$1,046.60
2
''',
  '''
0000AB12
Simple Plus
Reporting Currency: SGD
Date          Transaction                Units       Value Per Unit   Total Value   Total Value
                                                     (SGD)            (SGD)         (SGD)
02 Mar 2030   Deposit                    -           -                1,000.00      -
04 Mar 2030   Buy KITEFND                400.0000    2.00             800.00        -
12 Mar 2030   Sell                       50.0000     2.10             105.00        -
              KITEFND
30 Mar 2030   Management fee (0.2%       -           -                0.50          -
              a year)
31 Mar 2030   Dividend rebate            -           -                0.10          -
3
''',
  '''
0000AB12
Simple Guaranteed (1 Month)
Reporting Currency: SGD
                         Opening Balance   Investment   Redemption   Dividends   Closing Balance   Profit/Loss %   Total
                         Outstanding                                                                               Units
Locked Fund (LOCKED)     \$500.00           -            -            -           \$501.00           0.20%           500.0000
Total                    \$500.00           -            -            -           \$501.00
4
''',
];

/// It gives no amounts of rows, as since May 2026. The two purchases come to a cent less by their units
/// and prices than by the table, and an investment that is gone still paid 0.45.
const withoutAmounts = [
  '''
Monthly Statement
01 May 2030 - 31 May 2030
0000AB12
PORTFOLIO SUMMARY
Reporting Currency: SGD
Income Investing    \$1,000.00    -             \$17.73    -\$2.50     \$1,015.23
PORTFOLIO DETAILS / 1
''',
  '''
0000AB12
Income Investing
Reporting Currency: SGD
                         Opening Balance   Bought    Sold      Dividends   Closing Balance   Profit/Loss %   Total
                         Outstanding                                                                         Units
Kite Money Fund          \$500.00           \$40.02    -         \$3.10       \$545.00           1.00%           54.0010
Class A (KITEFND)
Lantern Fund (LANTERN)   \$400.00           -         \$25.00    \$4.20       \$380.00           1.00%           37.5000
Cash SGD                 \$100.00           -         -         -           \$90.23                            90.23
Total                    \$1,000.00         -         -         \$7.75       \$1,015.23
2
''',
  '''
0000AB12
Income Investing
Reporting Currency: SGD
Date          Transaction                Units       Value Per Unit   Total Value
                                                     (SGD)            (SGD)
02 May 2030   Management fee (0.2%       -           -                -
              a year)
06 May 2030   Buy KITEFND                2.0000      10.00            -
07 May 2030   Sell LANTERN               2.5000      10.00            -
14 May 2030   Dividend rebate            -           -                -
14 May 2030   Dividend rebate            -           -                -
22 May 2030   Dividend rebate            -           -                -
28 May 2030   Buy KITEFND                2.0010      10.00            -
3
''',
];

/// It has the rows of `saxo.cash.usd.csv` and one more. A `~` puts a line so close above the next one that they are in one row.
const saxo = [
  '''
Account Statement Report
''',
  '''
Account Statement, 11111/222222, USD
01-Mar-2030 - 31-Mar-2030
Start Cash Balance       Credited      Debited      End Cash Balance     Account value
0.00                     50.25         -61.50       -11.25               999.00
Posting Date   Value Date    Event                       Net Change    Cash Balance   Comment
~                             ADR charge for March of
~29-Mar-2030    30-Mar-2030                               -1.00         -11.25
                             EXA:xnys
28-Mar-2030    30-Mar-2030   Shares EXA:xnys 1           -60.50        -10.25
28-Mar-2030    28-Mar-2030   Corporate Actions EXA:xnys  0.25          50.25
''',
  '''
Generated at: 01-Apr-2030
Posting Date   Value Date    Event                       Net Change    Cash Balance   Comment
04-Mar-2030    04-Mar-2030   DEPOSIT (0000000)           50.00         50.00          Invented
''',
];

Uint8List bytesFor(List<String> pages) =>
    pdf([for (final page in pages) _typed(page)], mediaBox: [0, 0, 1000, 842]);

String _typed(String page) {
  final all = StringBuffer();
  var y = 810;
  for (final line in page.split('\n')) {
    final text = line.replaceFirst('~', '');
    for (final piece in RegExp(r'\S+( \S+)*').allMatches(text)) {
      all.write(drawn(piece[0]!, 20 + piece.start * 10 * letterWidth, y));
    }
    y -= line.startsWith('~') ? 6 : 14;
  }
  return '$all';
}

/// What the statement says the account held in investments.
List<String> heldIn(Statement statement) => switch (statement.holdings) {
  null => const [],
  StatedHoldings(:final day, :final all, :final isComplete) => [
    '${day.iso}${isComplete ? '' : ' and maybe more'}',
    for (final StatedHolding(:units, :commodity, :worth, :name) in all)
      '$units $commodity for $worth: $name',
  ],
};

StatementFile read(List<String> pages) => readStatement('x.pdf', bytesFor(pages), builtInFormats());

/// Everything but what a person is only told about.
List<String> described(List<String> pages) => [
  for (final line in describe(read(pages)))
    if (!line.contains(RegExp('not-read|format-note'))) line,
];

/// Whether a person is told that something is wrong, other than what every file of the kind says.
bool isTold(List<String> pages) {
  final StatementFile file;
  try {
    file = read(pages);
  } on NotRecognised {
    return true;
  }
  return file.problems.any((p) => p.code != 'not-read' && p.code != 'format-note') ||
      file.statements.any((s) => s.proof == Proof.doesNotAddUp && s.missing != null);
}

void main() {
  test('a CPF history is read for each of the three accounts, across its pages', () {
    expect(described(history), [
      'CPF Assets:CPF:Ordinary OrdinaryS0000000X SGD addsUp',
      'start of 2030-02-05: 1000.00',
      'start of 2030-03-31: 930.10',
      '8 2030-02-05 230.10 | CON JAN 2030 A',
      '9 2030-02-06 -300.00 | TRF',
      'CPF Assets:CPF:Special SpecialS0000000X SGD addsUp',
      'start of 2030-02-05: 500.00',
      'start of 2030-03-31: 860.20',
      '8 2030-02-05 60.20 | CON JAN 2030 A',
      '9 2030-02-06 300.00 | TRF',
      'CPF Assets:CPF:MediSave MediSaveS0000000X SGD addsUp',
      'start of 2030-02-05: 200.00',
      'start of 2030-03-31: 190.25',
      '8 2030-02-05 80.30 | CON JAN 2030 A',
      '17 2030-03-20 -90.05 | PMI KITE',
    ]);
    // The closing balance can be alone on the last page, and looks like the opening one.
    final last = RegExp('20 Mar.*\n').stringMatch(history.last)!;
    final alone = [
      history.first.replaceFirst('1 of 2', '${last}1 of 2'),
      history.last.replaceFirst(last, ''),
    ];
    expect(isTold(alone), isFalse);
    expect(described(alone), hasLength(described(history).length));
  });

  test('balances that look the same don’t start another account on the next page', () {
    final format = Format.parse(
      testFormat(
        header: '"Date", "Details", "In", "Balance"',
        find: "account = '^Account ([0-9-]+)\$'\nbalance_day = '^To (.*)\$'",
        columns: 'amount = "In"\nbalance = "Balance"',
        tables: "[pdf]\nend = '^End'\n[rows]\nopening_balance = ',BAL,'\nclosing_balance = ',BAL,'",
      ),
    );
    const names = 'Date          Details       In       Balance';
    final file = readStatement(
      'x.pdf',
      bytesFor([
        'Account 000-1\nTo 2030-03-31\n$names\n2030-03-01    BAL                    5.00\n'
            '2030-03-02    KITE          2.00     7.00\nEnd of this page',
        '$names\n2030-03-31    BAL                    7.00\nEnd of the last page',
      ]),
      [format],
    );
    expect(describe(file), [
      'Test Bank Assets:Test 0001 SGD addsUp',
      'start of 2030-03-02: 5.00',
      'start of 2030-03-31: 7.00',
      '5 2030-03-02 2.00 | KITE',
    ]);
  });

  test('a yearly CPF statement gets its year from its last day', () {
    expect(described(yearly).take(6), [
      'CPF Assets:CPF:Ordinary OrdinaryS0000000X SGD addsUp',
      'start of 2030-02-05: 1000.00',
      'start of 2030-12-31: 1230.10',
      '12 2030-02-05 230.10 | CON JAN 2030 A',
      '13 2030-12-31 25.00 | INT 2030',
      'CPF Assets:CPF:Special SpecialS0000000X SGD addsUp',
    ]);
    // The closest 1 January would be the one after it.
    expect(
      described(changed(yearly, '05 FEB', '01 JAN')),
      contains(endsWith('2030-01-01 230.10 | CON JAN 2030 A')),
    );
  });

  test('a StashAway statement is read by portfolio, with units and what they cost', () {
    expect(described(portfolios), [
      'StashAway Assets:StashAway:Simple-Plus SimplePlus0000AB12 SGD addsUp',
      'start of 2030-03-02: 0.00',
      'start of 2030-03-31: 304.50',
      '24 2030-03-02 1000.00 | Deposit',
      '25 2030-03-04 -800.00 [400.0000 KITEFND @ 2.00] | Buy KITEFND',
      '26-27 2030-03-12 105.00 [-50.0000 KITEFND @ 2.10] | Sell KITEFND',
      '28-29 2030-03-30 -0.50 | Management fee (0.2% a year)',
      '30 2030-03-31 0.10 | Dividend rebate',
      'StashAway Assets:StashAway:Simple-Guaranteed SimpleGuaranteed0000AB12 SGD addsUp',
      'start of 2030-03-31: 0.00',
    ]);
    final StatementFile(:statements, :problems) = read(portfolios);
    expect(problems, isEmpty);
    expect(statements.map((statement) => heldIn(statement)), [
      ['2030-03-31', '350.0000 KITEFND for 742.00: Kite Money Fund Class A'],
      ['2030-03-31', '500.0000 LOCKED for 501.00: Locked Fund'],
    ]);
  });

  test('a StashAway statement can have one column of the total value, as since May 2026', () {
    final newer = [
      for (final page in portfolios)
        page
            .replaceAll('Total Value   Total Value', 'Total Value')
            .replaceAll('(SGD)            (SGD)         (SGD)', '(SGD)            (SGD)')
            .replaceAllMapped(
              RegExp(r'^(\d\d Mar 2030 .*\S) +-$', multiLine: true),
              (row) => row[1]!,
            ),
    ];
    expect(newer[2], isNot(portfolios[2]));
    expect(described(newer), described(portfolios));
    expect(read(newer).problems, isEmpty);
  });

  test('amounts that StashAway leaves out are worked out from the rest of the statement', () {
    expect(described(withoutAmounts), [
      'StashAway Assets:StashAway:Income-Investing IncomeInvesting0000AB12 SGD addsUp',
      'start of 2030-05-02: 100.00',
      'start of 2030-05-31: 90.23',
      '24-25 2030-05-02 -2.50 | Management fee (0.2% a year)',
      '26 2030-05-06 -20.00 [2.0000 KITEFND @ 10.00] | Buy KITEFND',
      '27 2030-05-07 25.00 [-2.5000 LANTERN @ 10.00] | Sell LANTERN',
      '28 2030-05-14 3.10 | Dividend rebate',
      '29 2030-05-14 4.20 | Dividend rebate',
      '30 2030-05-22 0.45 | Dividend rebate',
      '31 2030-05-28 -20.02 [2.0010 KITEFND @ 10.00] | Buy KITEFND',
      'line null amounts-worked-out: The bank doesn’t print the amounts of 7 rows here, so they were '
          'worked out from the rest of the statement. That leads to the balance it gives. It doesn’t '
          'say which investment paid on which day, so those amounts may have to be swapped.',
    ]);
    // One amount can be left out where the others are there.
    final one = changed(portfolios, '2.00             800.00', '2.00             -     ');
    expect(described(one).take(8), described(portfolios).take(8));
    expect(described(one).last, contains('the amount of 1 row here, so it was worked out'));
  });

  test('amounts that can’t be worked out, or don’t lead to the balance, are missing', () {
    final fee = RegExp('02 May.*\n.*a year.*\n').stringMatch(withoutAmounts.last)!;
    const paid = '22 May 2030   Dividend rebate            -           -                -\n';
    for (final (what, pages, rows) in [
      // The first has the fee on two lines, and both are reported.
      ('another fee', changed(withoutAmounts, '-\$2.50 ', '-\$2.60 '), 8),
      ('no fee', changed(withoutAmounts, '-\$2.50 ', '-       '), 8),
      ('a fee that isn’t a number', changed(withoutAmounts, '-\$2.50 ', 'none    '), 8),
      ('a row that isn’t there', changed(withoutAmounts, fee, ''), 6),
      ('a payment that isn’t there', changed(withoutAmounts, paid, ''), 7),
      ('one payment too many', changed(withoutAmounts, paid, paid * 2), 9),
      ('two fees', changed(withoutAmounts, fee, fee * 2), 10),
      ('no price', changed(withoutAmounts, '2.5000      10.00', '2.5000      -    '), 8),
      ('another price', changed(withoutAmounts, '2.5000      10.00', '2.5000      10.05'), 8),
      ('another sum', changed(withoutAmounts, '\$40.02 ', '\$41.02 '), 8),
      (
        'a deposit',
        changed(withoutAmounts, '2.0010      10.00', '-           -    ')
            .map(
              (page) => page.replaceFirst('28 May 2030   Buy KITEFND', '28 May 2030   Deposit    '),
            )
            .toList(),
        8,
      ),
    ]) {
      final StatementFile(:statements, :problems) = read(pages);
      expect(statements.single.rows, isEmpty, reason: what);
      final unread = problems.where((p) => p.code == StatementFile.unreadRow);
      expect(unread, hasLength(rows), reason: what);
      expect(unread.first.message, endsWith('This line has no amount.'), reason: what);
      expect(problems.map((p) => p.code), isNot(contains('amounts-worked-out')), reason: what);
      expect(statements.single.stated, isEmpty, reason: what);
    }
  });

  test('a deposit without an amount is what the statement says was paid in', () {
    final deposit = changed(
      changed(withoutAmounts, '-             \$17.73', '\$50.00        \$17.73'),
      '28 May 2030   Buy KITEFND                2.0010      10.00',
      '28 May 2030   Deposit                    -           -    ',
    );
    // Then only one purchase is left, and there is more money at the end.
    final fits = changed(
      changed(deposit, '\$40.02 ', '\$20.00 '),
      '\$1,015.23\nPORT',
      '\$1,085.25\nPORT',
    );
    expect(described(fits), contains('31 2030-05-28 50.00 | Deposit'));
    expect(read(fits).statements.single.proof, Proof.addsUp);
  });

  test('a StashAway statement without any transactions is read too', () {
    final quiet = [
      changed(portfolios, RegExp('Simple Plus  .*\n').stringMatch(portfolios.first)!, '').first,
      portfolios.last,
    ];
    expect(described(quiet), [
      'StashAway Assets:StashAway:Simple-Guaranteed SimpleGuaranteed0000AB12 SGD addsUp',
      'start of 2030-03-31: 0.00',
    ]);
  });

  test('units that differ from what the statement says are reported with the difference', () {
    for (final (from, to, said) in [
      (
        '5.00%           350.0000',
        '5.00%           351.0000',
        'holds 351.0000 KITEFND, but the rows lead to 350.0000',
      ),
      (
        '\$0.00             \$800.00   \$105.00   \$0.00     \$742',
        '\$0.00             \$810.00   \$105.00   \$0.00     \$742',
        '810.00 SGD was paid for KITEFND, but the rows have 800.00, so 10.00 is missing',
      ),
      ('Buy KITEFND', 'Buy LANTERN', 'The rows trade LANTERN, but it isn’t in the table'),
    ]) {
      final problems = read(changed(portfolios, from, to)).problems;
      expect(
        problems.map((p) => '${p.code} ${p.message}'),
        contains(allOf(startsWith('trades-differ'), contains(said))),
      );
    }
  });

  test('a Saxo statement has both balances, and rows whose text is around them', () {
    expect(described(saxo), [
      'Saxo Assets:Saxo 11111222222 USD addsUp',
      'start of 2030-03-04: 0.00',
      'start of 2030-03-29: -10.25',
      'start of 2030-03-31: -11.25',
      '14 2030-03-04 50.00 | DEPOSIT (0000000) Invented',
      '11 2030-03-28 0.25 | Corporate Actions EXA:xnys',
      '10 2030-03-28 -60.50 | Shares EXA:xnys 1',
      '7-9 2030-03-29 -1.00 | ADR charge for March of EXA:xnys',
    ]);
    expect(read(saxo).problems.single.message, contains('The report of your trades'));
    final csv = File('test/fixtures/saxo.cash.usd.csv').readAsBytesSync();
    final account = readStatement('usd.csv', csv, builtInFormats()).statements.single.account;
    final own = read(saxo).statements.single.account;
    expect(
      (own.bank, own.number, own.ledgerAccount),
      (
        account.bank, account.number, account.ledgerAccount, //
      ),
    );
  });

  test('whichever line with money is missing or can’t be read, a person is told', () {
    for (final (pages, tables, lines) in [
      (history, 'BAL.*REF A', 5),
      (yearly, 'BAL.*See', 4),
      (portfolios, r'Simple Plus   .*SUMMARY|Simple Plus   .*', 9),
      (saxo, 'End Cash.*', 5),
    ]) {
      expect(isTold(pages), isFalse);
      final all = pages.join('\f'), table = RegExp(tables, dotAll: true).stringMatch(all)!;
      var tried = 0;
      for (final line in RegExp(
        '^.*[0-9]\\.[0-9]{2}.*\$',
        multiLine: true,
      ).allMatches(table).map((m) => m[0]!)) {
        // The cash and the total repeat what the summary has.
        if (line.startsWith(RegExp('Cash|Total'))) continue;
        tried++;
        final money = RegExp(r'(?<=\d)\.(?=\d\d(?!.*[^ 0.$-]\.?\d*\.\d))');
        for (final instead in ['', line.replaceAll(money, '.x')]) {
          expect(
            isTold(all.replaceFirst(line, instead).split('\f')),
            isTrue,
            reason: '“$line” as “$instead”',
          );
        }
      }
      expect(tried, lines);
    }
  });

  test('a layout that has changed is refused or reported, never read in another way', () {
    for (final (pages, from, to) in [
      (yearly, 'Special        MediSave', 'MediSave       Special '),
      (yearly, 'Code                        Ref', 'Code                        Note'),
      (portfolios, 'Value Per Unit   Total', 'Total   Value Per Unit'),
      (portfolios, 'Investment   Redemption', 'Redemption   Investment'),
      (portfolios, 'Closing Balance   Profit', 'Final Balance     Profit'),
      (portfolios, 'Locked Fund (LOCKED)', 'Locked Fund         '),
      (portfolios, 'Simple Guaranteed (1 Month)', 'Simple Something (1 Month) '),
      (saxo, 'Account Statement Report', 'Report'),
    ]) {
      expect(isTold(changed(pages, from, to)), isTrue, reason: to);
    }
    // Also if the value is the same before and after, so that no money seems to be missing.
    final still = [for (final page in portfolios) page.replaceAll('\$501.00', '\$500.00')];
    expect(isTold(still), isFalse);
    expect(isTold(changed(still, 'Closing Balance   Profit', 'Final Balance     Profit')), isTrue);
    expect(
      () => read([for (final page in history) page.replaceAll('Ordinary ', 'Special  ')]),
      refuses(contains('No format fits this PDF')),
    );
    // Two people in one file.
    expect(
      () => read([history.first, history.last.replaceFirst('S0000000X', 'S1111111X')]),
      refuses(contains('more than one account number')),
    );
  });
}
