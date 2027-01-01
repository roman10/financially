/// Statements of DBS and OCBC, drawn here with invented rows. The account numbers are those of the
/// CSV files in `fixtures/`.
library;

import 'dart:io';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'pdf_portfolio_test.dart' show heldIn;
import 'pdf_test.dart' show changed, read;

/// An account with two currencies, whose dollars go on on another page, and a fixed deposit.
const dbs = [
  '''
Consolidated Statement
Account Summary as at 31 Dec 2030
Kite Account                 111-222222-5            SGD           120.75        120.75
FIXED DEPOSIT                7000-00000001-2         USD         3,000.00      3,900.00
Page 1 of 3
''',
  '''
Transaction Details as at 31 Dec 2030
Kite Account   Account No. 111-222222-5
Date         Description                    Withdrawal (-)    Deposit (+)     Balance
  CURRENCY: SINGAPORE DOLLAR
             Balance Brought Forward                                       SGD 100.00
02/12/2030   Advice Bill Payment                    412.35                   312.35-
             KITE POWER
03/12/2030   Advice FAST Payment / Receipt                          433.10    120.75
31/12/2030                                                                    120.75
             Total Balance Carried Forward in SGD:  412.35          433.10    120.75
Date         Description                    Withdrawal (-)    Deposit (+)     Balance
  CURRENCY: UNITED STATES DOLLAR
             Balance Brought Forward                                     USD 5,000.00
10/12/2030   Fixed Deposit Principal Amount                       2,000.00  7,000.00
             7000-00000001-2
             Balance Carried Forward                                     USD 7,000.00
Transaction Details as of 31 Dec 2030   Page 2 of 3
''',
  '''
Kite Account   Account No. 111-222222-5
Date         Description                    Withdrawal (-)    Deposit (+)     Balance
w
             Balance Brought Forward                                     USD 7,000.00
11/12/2030   Advice                               1,000.00                  6,000.00
             Total Balance Carried Forward in USD:  1,000.00       2,000.00  6,000.00
             Indicative in SGD @ 1.300000                                    7,800.00
Fixed Deposit   Account No. 7000-00000001-2
  CURRENCY: US DOLLAR
Date         Deposit No.    Period                    Description    Interest Amt    Principal
10/12/2030   700000001      10/06/2030 - 10/12/2030   Withdrawal                      2,000.00
             700000001      10/06/2030 - 10/12/2030   Interest              40.00      4.00000
Deposit No.   Period                      Description/     Interest Amt        Principal
700000002     10/10/2030 - 10/01/2031                             30.00         3,000.00
              Total Principal Amount in USD:                                    3,000.00
Transaction Details as of 31 Dec 2030   Page 3 of 3
''',
];

/// Tables that say their currency in the header: a savings account with a payment that was taken
/// back, and the account for CPF investments, which has another column and no balance in its rows.
const posb = [
  '''
Consolidated Statement
Account Summary as at 30 Apr 2030
Kite Savings Account         111-22222-3             SGD         1,455.00      1,455.00
FIXED DEPOSIT                7000-00000002-3         SGD         5,000.00      5,000.00
CPF Investment Account                                         Total: SGD 980.40
Account                      Account No.                      Cash Balance (SGD)
CPFIS-OA                     700-000001-2-333                              20.40
Account Summary as of 30 Apr 2030   Page 1 of 4
''',
  '''
CPF Investment Account                                         Total: SGD 980.40
Name                    Free Qty*   Pending Sales   Unit Cost#   Total Cost   Market Value##
                                    (Qty/ SGD)      (SGD)        (SGD)        (SGD)
l Equities/ Bonds/
Unit Trusts/ Gold
TB AB30101C 300930      10.00                       95.00        950.00       960.00
                                                                              s
                        Total:                                   950.00       960.00
Account Summary as of 30 Apr 2030   Page 2 of 4
''',
  '''
Transaction Details as at 30 Apr 2030
Kite Savings Account   Account No. 111-22222-3
Date         Description                    Withdrawal (-)    Deposit (+)     Balance (SGD)
             Balance Brought Forward                                               1,500.00
09/04/2030   Cash Withdrawal                         80.00                         1,420.00
             1111,KITE PLAZA
09/04/2030   Cash Withdrawal                         80.00-                        1,500.00
             1111,KITE PLAZA
10/04/2030   Fixed Deposit Placement              1,000.00                           500.00
             7000000000023
             Balance Carried Forward                                                 500.00
Transaction Details as of 30 Apr 2030   Page 3 of 4
''',
  '''
Kite Savings Account   Account No. 111-22222-3
Date         Description                    Withdrawal (-)    Deposit (+)     Balance (SGD)
             Balance Brought Forward                                                 500.00
30/04/2030   Salary                                             955.00             1,455.00
   4         4                              4                 4               4
             Total Balance Carried Forward:       1,080.00      955.00             1,455.00
Fixed Deposit   Account No. 7000-00000002-3
  CURRENCY: SINGAPORE DOLLAR
Deposit No.   Period                      Description/     Interest Amt        Principal
700000003     10/04/2030 - 10/04/2031                             30.00         1,000.00
              Total Principal Amount in SGD:                                    5,000.00
CPF Investment Account   Account No. 700-000001-2-333
Period: 01/04/2030 - 30/04/2030
Date         Description          Contract No.   Withdrawal (-)   Deposit (+)   Balance (SGD)
             Balance Brought Forward                                                     0.00
06/04/2030   TRANSFER FROM CPF                                           2.18
06/04/2030   SERVICE CHARGE                                2.18
06/04/2030                                                                               0.00
23/04/2030   SELL           20    KITE2                                 20.40
             TB AB29101C 290430
             Total Balance Carried Forward:                2.18         22.58           20.40
Transaction Details as of 30 Apr 2030   Page 4 of 4
''',
];

/// An account for retirement money, whose bonds have no price yet.
const retirement = [
  '''
Consolidated Statement
Account Summary as at 30 Apr 2030
Supplementary Retirement Scheme Account                        Total: SGD 16,402.98
Account                      Account No.                         Cash Balance (SGD)
SRS Account                  1111-222222-3-444                               402.98
Name                    Free Qty*    Total Cost    Market Value##   Unrealised
                                     (SGD)         (SGD)            Profit/Loss
                                                                    (SGD)
l Equities/Loan/Stock/Bonds
SSB GX30040A 400401     6,000.00     6,000.00
SSB GX30050B 400501     10,000.00    10,000.00
                        Total:       16,000.00
Account Summary as of 30 Apr 2030   Page 1 of 2
''',
  '''
Transaction Details as at 30 Apr 2030
Supplementary Retirement Scheme Account   Account No. 1111-222222-3-444
Date         Description                    Withdrawal (-)    Deposit (+)     Balance (SGD)
             Balance Brought Forward                                              10,296.22
01/04/2030   BUY - 10000.00 SSB GX30050B 400501  10,000.00                           296.22
01/04/2030   INT PYMT : SSB GX30040A 400401                     106.76               402.98
             Total Balance Carried Forward:                                          402.98
Transaction Details as of 30 Apr 2030   Page 2 of 2
''',
];

/// A year of an account for a child.
const child = [
  '''
Page 1 of 1
As at 31 Dec 2030
Details of Your Kite Child Account                     Account No.: 111-33333-4
DATE     DETAILS OF TRANSACTIONS             WITHDRAWAL(\$)    DEPOSIT(\$)     BALANCE(\$)
         Balance Brought Forward                                              1,000.00
31 Jan   Interest Earned                                          1.10        1,001.10
03 Feb   FAST Payment / Receipt                                 100.00        1,101.10
         From: KITE SCHOOLS
31 Dec   Interest Earned                                          1.20        1,102.30
         Total                                     0.00         102.30
         Balance Carried Forward                                              1,102.30
         Total Interest Earned in a Year                          2.30
Message For You
''',
];

const savings = [
  '''
INFORMATION AT A GLANCE
31 DEC 2030
KITE ACCOUNT                     111222222333                     944.33
       Your Total Singapore Dollar Deposits                       944.33
Loans                            Account Number   OD Limit   Outstanding
HOUSING LOAN                     580011110000                 200,000.00
       Your Total Singapore Dollar Loans                      200,000.00
''',
  '''
31 DEC 2030
KITE ACCOUNT
Account No. 111222222333
Transaction   Value
Date      Date      Description              Cheque   Withdrawal     Deposit     Balance
                    BALANCE B/F                                                 1,000.00
05 DEC    06 DEC    FAST PAYMENT                           50.00                  950.00
Deposit Insurance Scheme
Singapore dollar deposits are insured up to S\$100,000 for each depositor.
''',
  '''
31 DEC 2030
KITE ACCOUNT
Account No. 111222222333
Transaction   Value
Date      Date      Description              Cheque   Withdrawal     Deposit     Balance
                    to NOOR EXAMPLE
31 DEC    31 DEC    NETS QR                                 6.00                  944.00
01 JAN    31 DEC    INTEREST CREDIT                                     0.33      944.33
                    BALANCE C/F                                                   944.33
                    Total Withdrawals/Deposits             56.00        0.33
Deposit Insurance Scheme
''',
];

/// A statement of one account, which has no page about all of them. The period says what day it is.
const alone = [
  '''
KITE 88 ACCOUNT                                  1 DEC 2030 TO 31 DEC 2030
Account No. 111222222333
Transaction   Value
Date      Date      Description              Cheque   Withdrawal     Deposit     Balance
                    BALANCE B/F                                                 1,000.00
05 DEC    06 DEC    FAST PAYMENT                           50.00                  950.00
                    to NOOR EXAMPLE
31 DEC    31 DEC    INTEREST CREDIT                                     0.33      950.33
                    BALANCE C/F                                                   950.33
                    Total Withdrawals/Deposits             50.00        0.33
CHECK YOUR STATEMENT
Deposit Insurance Scheme
''',
];

const card = [
  '''
STATEMENT DATE    PAYMENT DUE DATE    TOTAL AMOUNT DUE
01-01-2031        24-01-2031          S\$62.50
TRANSACTION DATE     DESCRIPTION                                AMOUNT (SGD)
KITE CREDIT CARD
NOOR EXAMPLE         1111-2222-3333-4444
                     LAST MONTH'S BALANCE                             200.00
30/11                KITE CAFE   SINGAPORE   SG                        13.70
                     USD 9.35
15/12                PAYMENT BY INTERNET                            (200.00)
KITE0001(2)   00001 - PAGE 1 OF 2
''',
  '''
TRANSACTION DATE     DESCRIPTION                                AMOUNT (SGD)
01/01                LANTERN BOOKS   OSLO                              50.80
28/12                CASH REBATE                                      (2.00)
                     SUBTOTAL                                          62.50
                     TOTAL                                             62.50
                     TOTAL AMOUNT DUE                                  62.50
KITE0001(2)   00001 - PAGE 2 OF 2
''',
];

const srs = [
  '''
SUPPLEMENTARY RETIREMENT SCHEME
STATEMENT OF ACCOUNT FROM:   DEC TO DEC 2030   PAGE   1
ACCOUNT NUMBER   111-222222-333
DATE    DESCRIPTION                       DEBIT (\$)   CREDIT (\$)    BALANCE (\$)
01DEC   BAL. BROUGHT FORWARD                                             500.00
09DEC   CR DIVIDENDS FOR KITE                              20.00         520.00
12DEC   KITE FUND PURCHASE                 300.00                        220.00
        10 UNITS
SECURITY INVESTMENT ACTIVITY
01DEC   KITE FUND    BALANCE BROUGHT FORWARD          0
12DEC   KITE         PURCHASE          +10            10
INVESTMENT VALUE AS OF THIS MONTH
------------------------------------------------------------------------
Investment                                   Quantity           Cost (\$)
                                     Quantity On Hold  Mkt Valuation (\$)
                                  Quantity Receivable   at   31/12/2030
Exchange Traded Fund
KITEF KITE FUND                               10.0000             300.50
                                               0.0000             312.00
                                               0.0000
                                                        ---------------
                                                                  300.50
                                                                  312.00
Singapore Savings Bond
GX30040A SSB GX30040A 400401               2,000.0000           2,000.00
                                               0.0000           2,000.00
The Kite Bank Limited
Co. Reg. No.: 000000000X
X0001/PG 1 OF 2 (0001)
Please advise us at once.
''',
  '''
ACCOUNT NUMBER   111-222222-333
DATE    DESCRIPTION                       DEBIT (\$)   CREDIT (\$)    BALANCE (\$)
INVESTMENT VALUE AS OF THIS MONTH
------------------------------------------------------------------------
Investment                                   Quantity           Cost (\$)
                                     Quantity On Hold  Mkt Valuation (\$)
                                  Quantity Receivable   at   31/12/2030
                                               0.0000
Shares
LANTERN LANTERN TRUST LTD                    100.0000             150.25
                                             100.0000             140.00
                                               5.0000
Total Cost (\$)                                                 2,450.75
OTHER INFORMATION
X0001/PG 2 OF 2 (0001)
Accumulated SRS Withdrawal   :   \$   0.00
''',
];

/// The line that names the card.
final _named = RegExp(r'NOOR EXAMPLE .*\n');

void main() {
  test('a DBS statement is read by account and currency, across its pages', () {
    expect(describe(read(dbs)), [
      'DBS Assets:DBS 1112222225 SGD addsUp',
      'start of 2030-12-02: 100.00',
      'start of 2030-12-03: -312.35',
      'start of 2030-12-31: 120.75',
      '11-12 2030-12-02 -412.35 | Advice Bill Payment KITE POWER',
      '13 2030-12-03 433.10 | Advice FAST Payment / Receipt',
      'DBS Assets:DBS 1112222225 USD addsUp',
      'start of 2030-12-10: 5000.00',
      'start of 2030-12-11: 7000.00',
      'start of 2030-12-31: 6000.00',
      '19-20 2030-12-10 2000.00 | Fixed Deposit Principal Amount 7000-00000001-2',
      '27 2030-12-11 -1000.00 | Advice',
      // From the first page, because this account has no rows that the app can read.
      'DBS Assets:DBS:Fixed-Deposit 7000000000012 USD unproven',
      'start of 2030-12-31: 3000.00',
      'line null not-read: This also has something the app can’t read yet, so it isn’t in the '
          'ledger: “10/12/2030 700000001 10/06/2030 - 10/12/2030 Withdrawal 2,000.00”.',
    ]);
  });

  test('a POSB statement is read with its CPF investments, whose rows have no balance', () {
    final file = read(posb);
    expect(describe(file), [
      'DBS Assets:DBS 111222223 SGD addsUp',
      'start of 2030-04-09: 1500.00',
      'start of 2030-04-30: 500.00',
      // What was taken back is below zero in the column it was in.
      '22-23 2030-04-09 -80.00 | Cash Withdrawal 1111,KITE PLAZA',
      '24-25 2030-04-09 80.00 | Cash Withdrawal 1111,KITE PLAZA',
      '26-27 2030-04-10 -1000.00 | Fixed Deposit Placement 7000000000023',
      '33 2030-04-30 955.00 | Salary',
      'DBS Assets:DBS:CPF 7000000012333 SGD addsUp',
      'start of 2030-04-06: 0.00',
      'start of 2030-04-30: 20.40',
      '45 2030-04-06 2.18 | TRANSFER FROM CPF',
      '46 2030-04-06 -2.18 | SERVICE CHARGE',
      '48-49 2030-04-23 20.40 | SELL 20 KITE2 TB AB29101C 290430',
      'DBS Assets:DBS:Fixed-Deposit 7000000000023 SGD unproven',
      'start of 2030-04-30: 5000.00',
    ]);
    expect(file.statements.map(heldIn), [
      isEmpty,
      ['2030-04-30', '10.00 TB-AB30101C for 960.00: null'],
      isEmpty,
    ]);
    // Only a payment with the balance after it is sure to have been taken back.
    final unsure = read(changed(posb, '80.00-                        1,500.00', '80.00-'));
    expect(unsure.problems.map((p) => p.code), contains('unreadable-row'));
    expect(unsure.statements.first.proof, Proof.doesNotAddUp);
    // Without anything bought, there is no table for it.
    final page = posb[1].split('\n');
    final none = read([
      posb.first,
      [page.first, ...page.skip(page.length - 2)].join('\n'),
      ...posb.skip(2),
    ]);
    expect(none.problems, isEmpty);
    expect(none.statements.expand(heldIn), isEmpty);
    // The first page has the balance if the table of the account doesn't.
    final short = read(
      changed(
        posb,
        'Total Balance Carried Forward:                2.18         22.58           20.40',
        'Total Balance Carried Forward:',
      ),
    );
    expect(short.problems, isEmpty);
    expect(short.statements[1].proof, Proof.addsUp);
    expect(short.statements[1].stated.last.amount, Decimal.parse('20.40'));
  });

  test('a DBS statement for retirement money has bonds, at cost if nobody knows their price', () {
    final file = read(retirement);
    expect(describe(file), [
      'DBS Assets:DBS:SRS 11112222223444 SGD addsUp',
      'start of 2030-04-01: 10296.22',
      'start of 2030-04-30: 402.98',
      '18 2030-04-01 -10000.00 | BUY - 10000.00 SSB GX30050B 400501',
      '19 2030-04-01 106.76 | INT PYMT : SSB GX30040A 400401',
    ]);
    expect(heldIn(file.statements.single), [
      '2030-04-30',
      '6000.00 SSB-GX30040A for 6000.00: null',
      '10000.00 SSB-GX30050B for 10000.00: null',
    ]);
    final wrong = read(changed(retirement, 'Total:       16,000.00', 'Total:       17,000.00'));
    expect(wrong.problems.single.message, contains('17000'));
  });

  test('a DBS statement about a year of a deposit account is read', () {
    expect(describe(read(child)), [
      'DBS Assets:DBS 111333334 SGD addsUp',
      'start of 2030-01-31: 1000.00',
      'start of 2030-12-31: 1101.10',
      '6 2030-01-31 1.10 | Interest Earned',
      '7-8 2030-02-03 100.00 | FAST Payment / Receipt From: KITE SCHOOLS',
      '9 2030-12-31 1.20 | Interest Earned',
    ]);
  });

  test('an OCBC savings statement is read by the day that the CSV has', () {
    expect(describe(read(savings)), [
      'OCBC Assets:OCBC 111222222333 SGD addsUp',
      'start of 2030-12-24: 950.00',
      '14-22 2030-12-05 -50.00 | FAST PAYMENT to NOOR EXAMPLE',
      '23 2030-12-31 -6.00 | NETS QR',
      '24 2031-01-01 0.33 | INTEREST CREDIT',
      // What is owed at the end of the day of the statement.
      'OCBC Liabilities:OCBC:Loan 580011110000 SGD unproven',
      'start of 2031-01-01: -200000.00',
    ]);
    expect(read(savings).statements.map((s) => s.isLoan), [false, true]);
    // The totals can be alone on the last page.
    final alone = changed(
      savings,
      RegExp(r'\n +Total Withdrawals').stringMatch(savings.last)!,
      '\nDeposit Insurance Scheme\nAccount No. 111222222333\n'
      'Date   Date   Description   Cheque   Withdrawal   Deposit   Balance\n'
      '                    Total Withdrawals',
    );
    expect(describe(read(alone)), describe(read(savings)));
    // Rows after the day of the statement don't mean that it's two downloads joined together.
    final twice = read(
      changed(
        savings,
        RegExp(r'31 DEC  .*\n').stringMatch(savings.last)!,
        '31 DEC    31 DEC    NETS QR                                 2.00                  948.00\n'
        '30 DEC    31 DEC    NETS QR                                 2.00                  946.00\n'
        '31 DEC    31 DEC    NETS QR                                 2.00                  944.00\n',
      ),
    );
    expect(twice.statements.first.rows, hasLength(5));
    expect(twice.statements.first.proof, Proof.addsUp);
  });

  test('an OCBC statement says so if it has loans that aren’t read', () {
    String? saidOf(String from, String to) {
      final file = read(changed(savings, from, to));
      expect(file.statements.first.proof, Proof.addsUp);
      final said = file.problems.map((p) => '${p.code}: ${p.message}').toList();
      expect(said.length, lessThan(2));
      return said.singleOrNull;
    }

    const line = 'HOUSING LOAN                     580011110000                 200,000.00';
    const total = '       Your Total Singapore Dollar Loans                      200,000.00';
    expect(
      saidOf(line, 'KITE LOAN                        580011110000                 200,000.00'),
      allOf(startsWith('not-read: '), contains(' Only 0 SGD of it is in the ledger.')),
    );
    expect(
      saidOf(total, total.replaceFirst('200,000.00', '205,000.00')),
      allOf(contains('205,000.00'), contains(' Only 200000.00 SGD of it is in the ledger.')),
    );
    expect(
      saidOf(total, '$total\n       Your Total US Dollar Loans                 7,000.00'),
      'not-read: This also has something the app can’t read yet, so it isn’t in the ledger: “Your '
      'Total US Dollar Loans 7,000.00”.',
    );
    // A second one is an account of its own.
    final two = read(
      changed(
        changed(savings, line, '$line\n${line.replaceFirst('580011110000', '580022220000')}'),
        total,
        total.replaceFirst('200,000.00', '400,000.00'),
      ),
    );
    expect(two.problems, isEmpty);
    expect(two.statements.map((s) => s.account.number), [
      '111222222333',
      '580011110000',
      '580022220000',
    ]);
  });

  test('an OCBC statement of one account has no page before its table', () {
    expect(describe(read(alone)), [
      'OCBC Assets:OCBC 111222222333 SGD addsUp',
      'start of 2030-12-24: 950.00',
      '6-7 2030-12-05 -50.00 | FAST PAYMENT to NOOR EXAMPLE',
      '8 2030-12-31 0.33 | INTEREST CREDIT',
    ]);
    // The table is much like that of others, so without the period it isn’t known.
    for (final other in [
      'KITE 88 ACCOUNT',
      '1 DEC 2030 TO 31 DEC 2030',
      'KITE 88 ACCOUNT                                  31 DEC 2030',
    ]) {
      expect(
        () => read(changed(alone, RegExp('KITE 88.*').stringMatch(alone.single)!, other)),
        throwsA(isA<NotRecognised>()),
        reason: other,
      );
    }
  });

  test('an OCBC card statement takes the account from a line in the table', () {
    expect(describe(read(card)), [
      'OCBC Liabilities:OCBC:Card 1111222233334444 SGD addsUp',
      'start of 2030-12-25: -13.70',
      '7-8 2030-11-30 -13.70 | KITE CAFE SINGAPORE SG USD 9.35',
      '9 2030-12-15 200.00 | PAYMENT BY INTERNET',
      '13 2030-12-28 2.00 | CASH REBATE',
      '12 2031-01-01 -50.80 | LANTERN BOOKS OSLO',
    ]);
  });

  test('an OCBC SRS statement is read for its cash and for what was paid for the investments', () {
    expect(describe(read(srs)), [
      'OCBC Assets:OCBC:SRS 111222222333 SGD addsUp',
      'start of 2030-12-09: 500.00',
      'start of 2030-12-12: 520.00',
      '6 2030-12-09 20.00 | CR DIVIDENDS FOR KITE',
      '7-8 2030-12-12 -300.00 | KITE FUND PURCHASE 10 UNITS',
    ]);
    final holdings = read(srs).statements.single.holdings!;
    expect(holdings.day.iso, '2030-12-31');
    expect(holdings.isComplete, isTrue);
    expect(
      [
        for (final StatedHolding(:commodity, :ownCode, :units, :cost, :worth, :name)
            in holdings.all)
          '$units $commodity ($ownCode) for $cost, worth $worth: $name',
      ],
      [
        '10.0000 OCBC-KITEF (KITEF) for 300.50, worth 312.00: KITE FUND',
        // The page ends between its lines.
        '2000.0000 SSB-GX30040A (null) for 2000.00, worth 2000.00: null',
        '100.0000 OCBC-LANTERN (LANTERN) for 150.25, worth 140.00: LANTERN TRUST LTD',
      ],
    );
  });

  test('the page number of a scanned SRS statement can have lost its spaces', () {
    final file = read(changed(srs, '/PG 2 OF 2 (', '/PG 2 OF 2('));
    expect(file.problems.map((one) => one.code), isNot(contains('page-missing')));
  });

  test('an OCBC SRS statement that isn’t clear about an investment says so', () {
    (List<String> held, bool isComplete, List<String> problems) after(String from, String to) {
      final file = read(changed(srs, from, to));
      final StatedHoldings(:all, :isComplete) = file.statements.single.holdings!;
      return (
        [for (final StatedHolding(:commodity) in all) commodity],
        isComplete,
        [for (final Problem(:message) in file.problems) message],
      );
    }

    const bond = 'GX30040A SSB GX30040A 400401               2,000.0000           2,000.00\n';
    for (final (from, to, left, message) in [
      (bond, '', 2, 'This line has a number but no name'),
      (bond, bond.replaceFirst('2,000.0000', '2,x00.0000'), 2, 'something else where a number'),
      (
        '                                               0.0000\nShares',
        'Shares',
        2,
        'Some of the lines below this one are missing.',
      ),
      ('  140.00', '  14x.00', 2, 'something else where a number should be'),
      ('  150.25', '  150.95', 3, 'has investments that cost 2450.75, but those that could be'),
      (RegExp('Total Cost.*').stringMatch(srs.last)!, '', 3, 'can’t find what all investments'),
    ]) {
      final (held, isComplete, problems) = after(from, to);
      expect(held, hasLength(left), reason: message);
      expect(isComplete, isFalse, reason: message);
      expect(problems.join('\n'), contains(message));
    }
  });

  test('an OCBC SRS statement without any investments says that there are none', () {
    final table = RegExp('Exchange Traded.*(?=The Kite)', dotAll: true).stringMatch(srs.first)!;
    final rest = RegExp(' +0.0000\nShares.*(?=OTHER)', dotAll: true).stringMatch(srs.last)!;
    final file = read(changed(changed(srs, table, ''), rest, ''));
    expect(file.problems, isEmpty);
    expect(heldIn(file.statements.single), ['2030-12-31']);
  });

  test('a statement is about the same account as the bank’s CSV file', () {
    for (final (pages, csv) in [
      (dbs, 'sg.dbs.account.v3'),
      (posb, 'sg.dbs.account.v4'),
      (retirement, 'sg.dbs.srs'),
      (retirement, 'sg.dbs.srs.v2'),
      (savings, 'sg.ocbc.account'),
      (alone, 'sg.ocbc.account'),
      (card, 'sg.ocbc.card'),
      (srs, 'sg.ocbc.srs'),
    ]) {
      Set<Object> accounts(StatementFile file) => {
        for (final Statement(account: BankAccount(:bank, :number, :ledgerAccount), :currency)
            in file.statements)
          (bank, number, ledgerAccount, currency),
      };
      final other = readStatement(
        'x.csv',
        File('test/fixtures/$csv.csv').readAsBytesSync(),
        builtInFormats(),
      );
      expect(other.format, csv);
      expect(accounts(read(pages)), containsAll(accounts(other)));
    }
  });

  test('whichever line with money is missing or can’t be read, a person is told', () {
    bool isTold(List<String> pages) {
      final StatementFile file;
      try {
        file = read(pages);
      } on NotRecognised {
        return true;
      }
      return file.problems.any((problem) => problem.code != 'not-read') ||
          file.statements.any((s) => s.proof == Proof.doesNotAddUp && s.missing != null);
    }

    for (final (pages, tables, lines) in [
      (dbs, 'CURRENCY: S.*Indicative', 8),
      (posb, 'Transaction Details as at.*Fixed Deposit   ', 6),
      (posb, 'Period: .*TB AB2', 4),
      (posb, 'TB AB30.*Page 2', 2),
      (retirement, 'SSB GX30040A.*Page 1', 3),
      (retirement, 'Balance Brought.*Page 2', 4),
      (child, 'Balance Brought.*Total  ', 4),
      (savings, 'BALANCE B/F.*Total', 5),
      (alone, 'BALANCE B/F.*Total', 4),
      (card, "LAST.* TOTAL  ", 6),
      (srs, 'BAL. BROUGHT.*SECURITY', 3),
      (srs, 'Exchange Traded.*Total Cost', 6),
    ]) {
      expect(isTold(pages), isFalse);
      final all = pages.join('\f'), table = RegExp(tables, dotAll: true).stringMatch(all)!;
      final money = RegExp(r'^.*   .*[\d,]+\.\d\d[-)]?$', multiLine: true);
      var tried = 0;
      for (final line in money.allMatches(table).map((m) => m[0]!)) {
        // These only repeat a balance, or are part of a text.
        final isNoRow = RegExp(
          r'^31/12|^06/04/2030 +0|  Balance Carried Forward|USD 7,000\.00|USD 9\.35|Forward +500\.00'
          r'|^ +[\d.]+$',
        );
        if (line.contains(isNoRow)) continue;
        tried++;
        // No other line is there to say that the last row of this one is missing. The next
        // statement does.
        final isOpenEnd = pages == srs && line.contains('PURCHASE');
        for (final instead in [
          if (!isOpenEnd) '',
          line.replaceFirst(RegExp(r'\.(?=\d\d[-)]?$)'), '.x'),
        ]) {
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

  group('a line in the table that names what the rows are about', () {
    test('has to be there, and in a known currency', () {
      String refusal(List<String> pages) {
        try {
          read(pages);
        } on NotRecognised catch (e) {
          return '$e';
        }
        return 'was read';
      }

      expect(
        refusal(changed(dbs, '  CURRENCY: SINGAPORE DOLLAR\n', '')),
        contains('its currency isn’t where the format looks for it'),
      );
      expect(
        refusal(changed(dbs, 'UNITED STATES DOLLAR', 'KITE CROWN')),
        contains('its currency is “KITE CROWN”, which isn’t one'),
      );
      expect(
        refusal(changed(card, 'NOOR EXAMPLE         1111-2222-3333-4444\n', '')),
        contains('its account number isn’t where the format looks for it'),
      );
    });

    test('is needed for each currency of one account', () {
      final file = read(changed(dbs, '  CURRENCY: UNITED STATES DOLLAR\n', ''));
      expect(file.problems.map((p) => p.code), contains('account-not-found'));
      expect(file.statements.first.rows, hasLength(2));
    });

    test('starts another account after the last balance of the one before', () {
      const kite = '''
TRANSACTION DATE     DESCRIPTION                                AMOUNT (SGD)
NOOR EXAMPLE         5555-6666-7777-8888
                     LAST MONTH'S BALANCE                               5.00
20/12                HARBOUR GYM                                       45.00
                     SUBTOTAL                                          50.00
''';
      final two = changed(
        card,
        'KITE0001(2)   00001 - PAGE 2',
        '${kite}KITE0001(2)   00001 - PAGE 2',
      );
      final first = describe(read(card));
      expect(describe(read(two)), [
        ...first,
        'OCBC Liabilities:OCBC:Card 5555666677778888 SGD addsUp',
        'start of 2030-12-25: -50.00',
        '20 2030-12-20 -45.00 | HARBOUR GYM',
      ]);
      // Without it, the rows can't be about the account before.
      final unnamed = read(changed(two, 'NOOR EXAMPLE         5555-6666-7777-8888\n', ''));
      expect(describe(unnamed).take(first.length), first);
      expect(unnamed.problems.single.code, 'account-not-found');
      // The next one is known again.
      final third = kite.replaceFirst('5555', '9999');
      final last = read(
        changed(two, '${kite}KITE0', '${kite.replaceFirst(_named, '')}${third}KITE0'),
      );
      expect(last.problems.single.code, 'account-not-found');
      expect(last.statements.map((s) => s.account.number), [
        '1111222233334444',
        '9999666677778888',
      ]);
    });
  });

  test('a format can’t have half of a page number', () {
    String? mistake(String toml) {
      try {
        Format.parse(toml);
      } on FormatException catch (e) {
        return e.message;
      }
      return null;
    }

    expect(
      mistake(testFormat(tables: "[pdf]\nend = 'End'\npage = 'Page (\\d+)'")),
      endsWith(
        '“pdf.page” must have round brackets around the number of the page, and around how many '
        'there are.',
      ),
    );
    expect(
      mistake(testFormat(tables: '[rows]\ndays_overlap = true')),
      endsWith(
        '“rows.days_overlap” needs “find.balance_day”, and “find.balance” or '
        '“rows.closing_balance”.',
      ),
    );
  });
}
