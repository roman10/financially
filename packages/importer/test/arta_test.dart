/// A statement of Arta Finance, drawn here with invented rows. Like the real ones, it has as little
/// room between some of its columns as between two words.
library;

import 'package:test/test.dart';

import 'helpers.dart';
import 'pdf_portfolio_test.dart' show heldIn, isTold, read;
import 'pdf_test.dart' show changed;

/// A note that is paid back in shares and money, one that nobody knows the worth of, and shares that
/// go to another part of the account. The numbers of footnotes stand before some names.
const statement = [
  '''
KIM EXAMPLE              Account Number: X00-000001
Asset Summary
Percent    Asset Type                                 Prior Year-End       Last Period       This Period
100%       Account Total                              \$0.00                \$1,800.00         \$1,461.50
Web Site: HTTPS://ARTAFINANCE.COM
Page 1 of 3
''',
  '''
Account Number: X00-000001
March 1, 2030 - March 31, 2030
Money Market Fund Detail
Date        Activity Type        Description                Amount            Balance
Current Yield: 3.28% Activity Ending: 03/31/30
03/01/30    Opening Balance                                 1,000.00          1,000.00
03/05/30    Withdrawal           MONEY FUND REDEMPTION      -500.00           500.00
03/31/30    Closing Balance                                                   \$851.50
Portfolio Holdings
                                          Quantity         Opening Balance   Closing Balance   Income
EXAMPLE US DOLLAR FUND                    851.5000         1,000.00          851.50            0.00
TOTAL CASH, MONEY FUNDS AND BANK DEPOSITS                  \$1,000.00         \$851.50           \$0.00
                                                                                                    Unrealized    Estimated       Estimated   Accrued
                                  Security Identifier   Quantity      Market Price   Market Value   Gain/Loss     Annual Income   Yield       Interest
FIXED INCOME/DEBT SECURITIES 52.00% of Portfolio
Corporate Bonds
* KITE BANK NOTES LNKD TO         PER000AA1             500.0000      98.0000        490.00         -10.00        5.00            1.00%       0.10
OTTER ISIN#XS0000000001
Total Corporate Bonds                                                                \$490.00        -\$10.00       \$5.00                       \$0.10
Foreign Bonds
*,5 HARBOR BANK 6MH NTS           PER000BB2             200.0000      N/A            N/A            N/A
Total Foreign Bonds                                                                  \$0.00          \$0.00
TOTAL FIXED INCOME/DEBT SECURITIES                                                   \$490.00        -\$10.00       \$5.00                       \$0.10
Page 2 of 3
''',
  '''
Account Number: X00-000001
March 1, 2030 - March 31, 2030
                                                                                                    Estimated       Estimated
                                  Security Identifier   Quantity      Market Price   Market Value   Annual Income   Yield
EQUITIES 13.00% of Portfolio
1LANTERN A.S. ADR                 LNTN                  6.0000        20.0000        120.00         2.40            2.00%
Total Common Stocks                                                                  \$120.00        \$2.40
TOTAL EQUITIES                                                                       \$120.00        \$2.40
Total Portfolio Holdings                                                             \$1,461.50
Transactions by Type of Activity
Process/   Trade/
Settlement Transaction
Date       Date        Activity Type              Description                              Quantity        Price       Accrued Interest    Amount Currency
Securities Bought and Sold
03/05/30      02/26/30 PURCHASED                  KITE BANK NOTES LNKD TO                  500.0000        100.0000                        -500.00   USD
                       PER000AA1                  OTTER ISIN#XS0000000001
03/20/30      03/19/30 SOLD                       3M EXAMPLE CO                            -10.0000        20.0500                         200.29    USD
                       MMMX
03/22/30               MERGER SECURITY EXCHANGED  OTTER BANK NOTES                         -300.0000                                       45.00     USD
                       000000033                  LNKD TO LANTERN
03/22/30               MERGER SECURITY EXCHANGED  LANTERN A.S. ADR                         6.0000                                          0.00      DKK
                       LNTN                       ADR SAME CUSIP
Total Securities Bought and Sold
DANISH KRONE                                                                                                        0.00                0.00      DKK
U.S. DOLLARS                                                                                                        0.00                -254.71   USD
Dividends and Interest
03/12/30               FOREIGN BOND INTEREST      500 KITE BANK NOTES LNKD TO                                                              7.50      USD
                       Taxable                    OTTER RD 03/11 PD 03/12/30
                       PER000AA1
03/29/30               MONEY FUND INCOME          EXAMPLE US DOLLAR                                                                        1.21      USD
                       Taxable                    FUND
Total Dividends and Interest - U.S. DOLLARS                                                                         0.00                8.71
Distributions
03/14/30               SECURITY REDEEMED          GROVE BANK NOTES                         -100.0000                                       100.00    USD
                       000000044
Total Distributions - U.S. DOLLARS                                                                                  0.00                100.00
Fees
03/04/30               MANAGEMENT FEE PAID        MANAGEMENT FEE                                                                           -2.50     USD
Total Fees - U.S. DOLLARS                                                                                           0.00                -2.50
Other Transactions
03/26/30               ACTIVITY WITHIN YOUR ACCT  LANTERN A.S. ADR                         -6.0000                                         0.00      USD
                       LNTN                       TRANSFER TO MARGIN
03/26/30               ACTIVITY WITHIN YOUR ACCT  LANTERN A.S. ADR                         6.0000                                          0.00      USD
                       LNTN                       TRANSFER FROM CASH
Total Other Transactions - U.S. DOLLARS                                                                             0.00                0.00
Total Value of Transactions                                                                                         0.00                -148.50   USD
Page 3 of 3
''',
];

/// What was read, without the lines it was on.
List<String> rowsOf(List<String> pages) => [
  for (final line in describe(read(pages))) line.replaceFirst(RegExp(r'^\d+(-\d+)? '), ''),
];

/// What a person is told.
List<String> toldOf(List<String> pages) => [
  for (final problem in read(pages).problems) '${problem.code}: ${problem.message}',
];

void main() {
  test('the money and the trades of an account are read from one table', () {
    expect(rowsOf(statement).take(10), [
      'Arta Finance Assets:Arta X00000001 USD addsUp',
      'start of 2030-03-04: 1000.00',
      'start of 2030-03-31: 851.50',
      '2030-03-04 -2.50 | MANAGEMENT FEE PAID MANAGEMENT FEE',
      // Its price is in per cent.
      '2030-03-05 (2030-02-26) -500.00 [500.0000 PER000AA1 @ 1.000000] | '
          'PURCHASED KITE BANK NOTES LNKD TO PER000AA1 OTTER ISIN#XS0000000001',
      '2030-03-12 7.50 | FOREIGN BOND INTEREST 500 KITE BANK NOTES LNKD TO Taxable '
          'OTTER RD 03/11 PD 03/12/30 PER000AA1',
      // In the ledger, no name starts with a digit.
      '2030-03-14 100.00 [-100.0000 ARTA-FINANCE-000000044] | '
          'SECURITY REDEEMED GROVE BANK NOTES 000000044',
      '2030-03-20 (2030-03-19) 200.29 [-10.0000 MMMX @ 20.0500] | SOLD 3M EXAMPLE CO MMMX',
      '2030-03-22 45.00 | MERGER SECURITY EXCHANGED OTTER BANK NOTES 000000033 LNKD TO LANTERN',
      '2030-03-29 1.21 | MONEY FUND INCOME EXAMPLE US DOLLAR Taxable FUND',
    ]);
    expect(
      [for (final row in read(statement).statements.single.rows) ?row.trade?.name],
      ['KITE BANK NOTES LNKD TO', 'GROVE BANK NOTES', '3M EXAMPLE CO'],
    );
  });

  test('units that were exchanged are told, and those that only changed places aren’t', () {
    final [told] = toldOf(statement);
    expect(told, startsWith('units-moved: On page 3, “03/22/30 MERGER SECURITY EXCHANGED OTTER'));
    expect(told, contains(': 2 rows are about units that came or went'));
    expect(told, contains('Money that came with them is in the ledger.'));
    expect(told, endsWith('This is about OTTER BANK NOTES, LANTERN A.S. ADR.'));
    // One of six shares didn't come back.
    final [more] = toldOf(
      changed(
        statement,
        'LANTERN A.S. ADR                         6.0000                                          '
            '0.00      USD',
        'LANTERN A.S. ADR                         5.0000                                          '
            '0.00      USD',
      ),
    );
    expect(more, contains(': 4 rows are about units that came or went'));
  });

  test('what the account holds is read, also what nobody knows the worth of', () {
    expect(heldIn(read(statement).statements.single), [
      '2030-03-31',
      '500.0000 PER000AA1 for 490.00: KITE BANK NOTES LNKD TO OTTER ISIN#XS0000000001',
      '200.0000 PER000BB2 for 0: HARBOR BANK 6MH NTS',
      '6.0000 LNTN for 120.00: LANTERN A.S. ADR',
    ]);
    // A digit that belongs to the name stays, and the code can be a CUSIP.
    final other = changed(
      statement,
      '1LANTERN A.S. ADR                 LNTN     ',
      '3M EXAMPLE CO'
          '                     000000055',
    );
    expect(heldIn(read(other).statements.single).last, contains('ARTA-FINANCE-000000055 for'));
    expect(heldIn(read(other).statements.single).last, endsWith(': 3M EXAMPLE CO'));
  });

  test('a person is told if something is missing', () {
    for (final (from, to, code) in [
      ('-2.50     USD', '-2.60     USD', null),
      ('100.00    USD', 'x100.00   USD', 'unreadable-row'),
      ('SOLD   ', 'LENT   ', 'unreadable-row'),
      (
        'TOTAL EQUITIES                                                                       '
                r'\$120.00'
            .replaceAll(r'\', ''),
        'TOTAL EQUITIES${' ' * 71}'
            r'$130.00',
        'balance-not-found',
      ),
      ('Page 2 of 3', 'Page 1 of 3', 'page-missing'),
    ]) {
      final pages = changed(statement, from, to);
      expect(isTold(pages), isTrue, reason: from);
      if (code != null) expect(toldOf(pages).join('\n'), contains(code), reason: from);
    }
  });
}
