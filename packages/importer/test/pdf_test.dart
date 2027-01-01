import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:pdf_text/pdf_text.dart';
import 'package:test/test.dart';

import '../../pdf_text/test/pdf_writer.dart';
import 'helpers.dart';

/// An invented statement about two cards. A row of the first is cut by the end of its page.
const cards = [
  '''
Statement Summary
Statement Date   14 JAN 2031
KITE CARD      1111-2222-3333-4444   NOOR EXAMPLE   185.30
5555-666666-77777   NOOR EXAMPLE   40.00

KITE CARD
1111-2222-3333-4444 NOOR EXAMPLE
Post     Trans    Description of Transaction          Transaction Amount
Date     Date                                                        SGD
                  PREVIOUS BALANCE                                200.00
16 DEC   14 DEC   KITE CAFE   SINGAPORE                            12.50
                  Ref No. : 70000000000000000000001
28 DEC   28 DEC   PAYMENT THANK YOU                               200.00 CR
02 JAN   31 DEC   LANTERN BOOKS   OSLO                             72.80
                  Ref No. : 70000000000000000000002

Please note that you have to pay by the due date.
United Overseas Bank Limited   80 Example Street
''',
  '''
1111-2222-3333-4444 NOOR EXAMPLE (continued)
Post     Trans    Description of Transaction          Transaction Amount
Date     Date                                                        SGD
                  USD 54.00
14 JAN   13 JAN   KITE CAFE   SINGAPORE                           100.00
                  SUB TOTAL                                       185.30
                  TOTAL BALANCE FOR KITE CARD                     185.30
5555-666666-77777   NOOR EXAMPLE
Post     Trans    Description of Transaction          Transaction Amount
Date     Date                                                        SGD
                  PREVIOUS BALANCE                                  5.00 CR
05 JAN   05 JAN   HARBOUR GYM                                      45.00
                  SUB TOTAL                                        40.00
                  TOTAL BALANCE FOR HARBOUR CARD                   40.00
----- End of Transaction Details -----
United Overseas Bank Limited   80 Example Street
''',
];

const savings = [
  '''
Statement of Account
Period: 01 Dec 2030 to 31 Dec 2030
United Overseas Bank Limited   80 Example Street
''',
  '''
Account Transaction Details
One Account    700-000-123-4
Date     Description                    Withdrawals     Deposits     Balance
                                                SGD          SGD         SGD
01 Dec   BALANCE B/F                                                1,000.00
06 Dec   Bill Payment   BY GIRO               50.00                   950.00
         mBK-Kite Power
31 Dec   Interest Credit                                    0.40      950.40
Please note that you have 14 days to tell us of mistakes.
United Overseas Bank Limited   80 Example Street
''',
  '''
One Account    700-000-123-4 (continued)
Date     Description                    Withdrawals     Deposits     Balance
                                                SGD          SGD         SGD
31 Dec   Salary                                         5,000.00    5,950.40
         Total                                50.00     5,000.40    5,950.40
----- End of Transaction Details -----
United Overseas Bank Limited   80 Example Street
''',
];

/// UOB's statements of a home loan, of two months in one file. It was paid off with 100.00 too much.
const homeLoan = [
  '''
NOOR EXAMPLE                          STATEMENT OF A/C FOR THE PERIOD
80 EXAMPLE STREET                     1 NOV 2030 TO 30 NOV 2030
                                      ACCOUNT NO.     : 700-0001234
                                      PAGE              1
DATE      DESCRIPTION            DEBIT       CREDIT     OUTSTANDING BALANCE
1NOV30    BALANCE B/F                                          1,000.00DR
9NOV30    KITE POWER                 50.00                     1,050.00DR
10NOV30   CASH - KITE BANK                      200.00           850.00DR
                                                                 012345
Please note that you have 14 days to tell us of mistakes.
United Overseas Bank Limited 80 Example Street
''',
  '''
NOOR EXAMPLE                          STATEMENT OF A/C FOR THE PERIOD
80 EXAMPLE STREET                     1 NOV 2030 TO 30 NOV 2030
                                      ACCOUNT NO.     : 700-0001234
                                      PAGE              2
DATE      DESCRIPTION            DEBIT       CREDIT     OUTSTANDING BALANCE
10NOV30   BALANCE B/F                                            850.00DR
30NOV30   KITE INTEREST               8.05                       858.05DR
                     TOTAL :         58.05      200.00
          TOTAL KITE CHARGE     :          8.05
          TOTAL KITE FEE        :           .00
United Overseas Bank Limited 80 Example Street
''',
  '''
NOOR EXAMPLE                          STATEMENT OF A/C FOR THE PERIOD
80 EXAMPLE STREET                     1 DEC 2030 TO 31 DEC 2030
                                      ACCOUNT NO.     : 700-0001234
                                      PAGE              1
DATE      DESCRIPTION            DEBIT       CREDIT     OUTSTANDING BALANCE
1DEC30    BALANCE B/F                                            858.05DR
5DEC30    LN PAYOFF                             965.00              6.95CR
6DEC30    KITE INTEREST               6.95                          .00
6DEC30 #  CREDIT ADVANCE PAYMENT    100.00                          .00
7DEC30 #  DR ADVANCE PAYMENT                    100.00              .00
                     TOTAL :        106.95    1,065.00
United Overseas Bank Limited 80 Example Street
''',
];

/// HSBC draws a picture for every letter. Its first page has something else beside the table.
const pictureCard = [
  '''
KITE CREDIT CARD
1111-2222-3333-4444
Statement period                      Total Due       Payment Due Date
From 14 DEC 2030 to 13 JAN 2031       185.30          05 Feb 2031
POST     TRAN                                               ACCOUNT SUMMARY         SGD
DATE     DATE     DESCRIPTION                AMOUNT(SGD)    Points Carried Forward   12
                  Noor Example 1111-XXXX-XXXX-4444
                  Previous Statement Balance        200.00
16 Dec   14 Dec   KITE CAFE                          12.50  Points Earned            13
                  SINGAPORE SG                              Points Expired          0.05
28 Dec   28 Dec   PAYMENT THANK YOU                 200.00CR
02 Jan   31 Dec   LANTERN BOOKS                      72.80
                  OSLO
Continued on next page                                      Points Expiring          25
''',
  '''
Statement From 14 DEC 2030 to 13 JAN 2031
POST     TRAN
DATE     DATE     DESCRIPTION                AMOUNT(SGD)
                  Noor Example 1111-XXXX-XXXX-4444
                  NO USD 54.00
13 Jan   13 Jan   KITE CAFE                         100.00
                  SINGAPORE SG
                  Total Due                         185.30
''',
];

/// HSBC's statement about all accounts. The money of a row is on its last line, and a page can end
/// before that.
const composite = [
  '''
Composite Statement
NOOR EXAMPLE      Statement Date   02FEB2031
SAVINGS ACCOUNT   SGD   700-000123-001   5.00
EVERYDAY GLOBAL ACC   700-000123-001
Date         Transaction Details          Deposits     Withdrawals     Balance (DR=Debit)
                                                                       SGD
             OPENING BALANCE                                           100.00
06Jan2031    KITE POWER
             GIRO
             REF KITE-00001                            50.00           50.00
31Jan2031    LANTERN BOOKS
BALANCE CARRIED FORWARD                                                50.00
''',
  '''
Composite Statement
EVERYDAY GLOBAL ACC   700-000123-001
Date         Transaction Details          Deposits     Withdrawals     Balance (DR=Debit)
             BALANCE BROUGHT FORWARD                                   50.00
             REF KITE-00002               1,000.00                     1,050.00
             CLOSING BALANCE                                           1,050.00
             Transaction Turnover         1,000.00     50.00
EVERYDAY GLOBAL ACC   700-000123-001
Date         Transaction Details          Deposits     Withdrawals     Balance (DR=Debit)
                                                                       USD
02Feb2031    BALANCE BROUGHT FORWARD                                   7.00
             CLOSING BALANCE                                           7.00
HOME LOAN   700-000123-002
Date         Transaction Details          Deposits     Withdrawals     Balance (DR=Debit)
                                                                       SGD
             OPENING BALANCE                                           2,000.00DR
03Jan2031    REPAYMENT
             REF LOAN-1                   500.00                       1,500.00DR
             CLOSING BALANCE                                           1,500.00DR
END OF STATEMENT
''',
];

StatementFile read(List<String> pages) =>
    readStatement('x.pdf', drawnFrom(pages), builtInFormats());

Uint8List drawnFrom(List<String> pages) => pdf([for (final page in pages) typed(page)]);

/// The same, but with a picture for every letter.
StatementFile readPictures(List<String> pages) => readStatement(
  'x.pdf',
  pdf([for (final page in pages) typed(page, draw: pictured)]),
  builtInFormats(),
);

/// The pages with one part of them changed. It has to be there once.
List<String> changed(List<String> pages, String from, String to) {
  expect(from.allMatches(pages.join()), hasLength(1), reason: from);
  return [for (final page in pages) page.replaceFirst(from, to)];
}

Matcher refuses(Object? because) =>
    throwsA(isA<NotRecognised>().having((e) => e.reasons.join(' '), 'reasons', because));

void main() {
  test('a card statement is read card by card, across its pages', () {
    expect(describe(read(cards)), [
      'UOB Liabilities:UOB:Card 1111222233334444 SGD addsUp',
      'start of 2030-12-16: -200.00',
      // Without the row of that day, because the next statement can have more of them.
      'start of 2031-01-14: -85.30',
      '10-11 2030-12-16 (2030-12-14) -12.50 | KITE CAFE SINGAPORE Ref No. : 70000000000000000000001',
      '12 2030-12-28 200.00 | PAYMENT THANK YOU',
      '13-20 2031-01-02 (2030-12-31) -72.80 | '
          'LANTERN BOOKS OSLO Ref No. : 70000000000000000000002 USD 54.00',
      '21 2031-01-14 (2031-01-13) -100.00 | KITE CAFE SINGAPORE',
      'UOB Liabilities:UOB:Card 555566666677777 SGD addsUp',
      'start of 2031-01-05: 5.00',
      'start of 2031-01-14: -40.00',
      '28 2031-01-05 -45.00 | HARBOUR GYM',
    ]);
  });

  test('text up the margin isn’t part of the table beside it', () {
    final margin = drawn('FORM 0042 5.00', 590, 640, turn: '0 1 -1 0');
    final [first, second] = [for (final page in cards) typed(page)];
    final file = readStatement('x.pdf', pdf(['$first$margin', second]), builtInFormats());
    expect(file.problems, isEmpty);
    expect(file.statements.first.rows, hasLength(4));
  });

  test('a statement of a home loan is read, also of several months, and what was paid back counts once', () {
    final file = read(homeLoan);
    expect(file.format, 'sg.uob.loan.statement');
    expect(describe(file), [
      'UOB Liabilities:UOB:Loan 7000001234 SGD addsUp',
      'start of 2030-11-09: -1000.00',
      'start of 2030-12-06: 106.95',
      '7 2030-11-09 -50.00 | KITE POWER',
      '8 2030-11-10 200.00 | CASH - KITE BANK',
      '18 2030-11-30 -8.05 | KITE INTEREST',
      '29 2030-12-05 965.00 | LN PAYOFF',
      '30 2030-12-06 -6.95 | KITE INTEREST',
      '31 2030-12-06 -100.00 | CREDIT ADVANCE PAYMENT',
      'line null paid-back: On page 3, “7DEC30 # DR ADVANCE PAYMENT 100.00 .00”: More was paid than was '
          'owed. The balance leaves that out from the start, and this row and another one say that it was '
          'paid back. The ledger has that once, so this row was left out.',
    ]);
    // Any other gap is still one.
    for (final (from, to) in [
      ('965.00', '955.00'),
      ('CREDIT ADVANCE PAYMENT    100.00', 'CREDIT ADVANCE PAYMENT     90.00'),
    ]) {
      final other = read(changed(homeLoan, from, to));
      expect(other.statements.single.proof, Proof.doesNotAddUp);
      expect(other.statements.single.rows, hasLength(7));
    }
  });

  test('a savings statement is read with the balance after each row', () {
    expect(describe(read(savings)), [
      'UOB Assets:UOB 7000001234 SGD addsUp',
      'start of 2030-12-06: 1000.00',
      'start of 2030-12-31: 950.00',
      '9-10 2030-12-06 -50.00 | Bill Payment BY GIRO mBK-Kite Power',
      '11 2030-12-31 0.40 | Interest Credit',
      '17 2030-12-31 5000.00 | Salary',
    ]);
  });

  test('a card statement whose letters are pictures is read like any other', () {
    final file = readPictures(pictureCard);
    expect(describe(file), [
      'HSBC Liabilities:HSBC:Card 4444 SGD addsUp',
      'start of 2030-12-16: -200.00',
      'start of 2031-01-13: -85.30',
      '9-10 2030-12-16 (2030-12-14) -12.50 | KITE CAFE SINGAPORE SG',
      '11 2030-12-28 200.00 | PAYMENT THANK YOU',
      '12-19 2031-01-02 (2030-12-31) -72.80 | LANTERN BOOKS OSLO NO USD 54.00',
      '20-21 2031-01-13 -100.00 | KITE CAFE SINGAPORE SG',
    ]);
    final place = file.statements.single.rows.first.places.first;
    expect(place.text, '16 Dec 14 Dec KITE CAFE 12.50');

    // The same row in a CSV file has to be the same row in the ledger.
    final csv = readStatement(
      'x.csv',
      bytesOf('16/12/2030,KITE CAFE SINGAPORE SG 14/12/2030 •••• •••• •••• 4444,-12.50\n'),
      builtInFormats(),
    );
    expect(describe(csv).first, 'HSBC Liabilities:HSBC:Card 4444 SGD noBalance');
    expect(describe(csv).last, endsWith(describe(file)[3].substring('9-10 '.length)));
  });

  test('a row with a picture that isn’t known is reported and never guessed', () {
    for (final (from, to, said, rows) in [
      ('12.50', '1□.50', '“16 Dec 14 Dec KITE CAFE 1 � .50”', 3),
      ('16 Dec   14 Dec', '1□ Dec   14 Dec', '“1 � Dec 14 Dec KITE CAFE 12.50”', 3),
      ('LANTERN BOOKS', 'LANTERN B□OKS', '“02 Jan 31 Dec LANTERN B � OKS 72.80”', 3),
      ('OSLO', 'OS□O', '“OS � O”', 4),
    ]) {
      final file = readPictures(changed(pictureCard, from, to));
      expect(
        file.problems.first.message,
        'On page 1, $said: A letter in this line isn’t known. It is shown here as “�”.',
      );
      expect(file.statements.single.rows, hasLength(rows));
      expect(file.statements.single.proof, rows == 4 ? Proof.addsUp : Proof.doesNotAddUp);
    }
  });

  test('a letter that the bank itself has lost doesn’t matter in a CSV file', () {
    final csv = readStatement(
      'x.csv',
      bytesOf('16/12/2030,KITE CAF$unknownLetter 14/12/2030 •••• •••• •••• 4444,-12.50\n'),
      builtInFormats(),
    );
    expect(describe(csv).last, '1 2030-12-16 (2030-12-14) -12.50 | KITE CAF$unknownLetter');
  });

  test('a row whose money is further down is reported if its table isn’t found', () {
    final [first, second] = composite;
    final at = second.lastIndexOf('Deposits');
    final file = readPictures([first, second.replaceFirst('Deposits', 'Dep□sits', at)]);
    expect(file.statements.map((s) => s.account.ledgerAccount), everyElement('Assets:HSBC'));
    expect(
      file.problems.single.message,
      'On page 2, “03Jan2031 REPAYMENT”: This looks like a row, but it isn’t in a table.',
    );
  });

  test('the number of an account can be on a line in the table', () {
    final only = changed(pictureCard, '\n1111-2222-3333-4444\n', '\nNoor Example\n');
    expect(describe(readPictures(only)), describe(readPictures(pictureCard)));
  });

  test('a card of someone else on the same statement is never read as the first one', () {
    final [first, second] = pictureCard;
    final other = second.replaceFirst('1111-XXXX-XXXX-4444', '1111-XXXX-XXXX-5555');
    expect(readPictures([first, other]).problems, isNotEmpty);
    final inside = second.replaceFirst('13 Jan ', '${' ' * 18}Kim 1111-XXXX-XXXX-5555\n13 Jan ');
    expect(
      () => readPictures([first, inside]),
      refuses(startsWith('A line on page 2 starts another account')),
    );
  });

  test('a statement about several kinds of account and currencies is read one by one', () {
    expect(describe(read(composite)), [
      'HSBC Assets:HSBC  SGD addsUp',
      'start of 2031-01-06: 100.00',
      'start of 2031-01-31: 50.00',
      'start of 2031-02-02: 1050.00',
      '8-10 2031-01-06 -50.00 | KITE POWER GIRO REF KITE-00001',
      '11-17 2031-01-31 1000.00 | LANTERN BOOKS REF KITE-00002',
      'HSBC Assets:HSBC  USD addsUp',
      'start of 2031-02-02: 7.00',
      'HSBC Liabilities:HSBC:Loan 700000123002 SGD addsUp',
      'start of 2031-01-03: -2000.00',
      'start of 2031-02-02: -1500.00',
      '29-30 2031-01-03 500.00 | REPAYMENT REF LOAN-1',
    ]);
  });

  test('a kind of account that the format doesn’t know is left out, and said', () {
    final [first, second] = composite;
    final other = second.replaceFirst('HOME LOAN ', 'GOLD SAVER');
    final file = read([first, other]);
    expect(file.statements.map((s) => s.account.ledgerAccount), everyElement('Assets:HSBC'));
    expect(file.statements.expand((s) => s.rows), hasLength(2));
    expect(file.problems, isNotEmpty);
    // The one before it had no table in this currency, so nothing else tells them apart.
    final at = second.lastIndexOf('EVERYDAY GLOBAL ACC');
    final dollars = second.replaceFirst('EVERYDAY GLOBAL ACC', 'GOLD SAVER         ', at);
    final left = describe(read([first, dollars]));
    expect(left.where((line) => line.startsWith('HSBC')), [
      'HSBC Assets:HSBC  SGD addsUp',
      'HSBC Liabilities:HSBC:Loan 700000123002 SGD addsUp',
    ]);
    expect(left.last, contains('can’t find which account this table is about'));
    expect(
      () =>
          read([first.replaceFirst('EVERYDAY GLOBAL ACC   700-000123-001', 'GOLD SAVER'), second]),
      throwsA(isA<NotRecognised>()),
    );
  });

  test('a row whose lines have two amounts keeps the first, and the other is reported', () {
    final twice = changed(
      composite,
      '             GIRO\n',
      '             GIRO                                      9.00            91.00\n',
    );
    final file = read(twice);
    expect(file.statements.first.rows.first.amount, Decimal.parse('-9.00'));
    expect(file.statements.first.proof, Proof.doesNotAddUp);
    expect(
      file.problems.single.message,
      'On page 1, “REF KITE-00001 50.00 50.00”: This line has a number but no day, so it isn’t '
      'clear what it is.',
    );
  });

  test('the balance is that of the last day of the statement, whenever the last row was', () {
    final earlier = [for (final page in savings) page.replaceAll('\n31 Dec   ', '\n30 Dec   ')];
    expect(describe(read(earlier)).skip(1).take(3), [
      'start of 2030-12-06: 1000.00',
      'start of 2030-12-30: 950.00',
      'start of 2030-12-31: 5950.40',
    ]);
    final quiet = [
      savings.first,
      '''
One Account    700-000-123-4
Date     Description                    Withdrawals     Deposits     Balance
                                                SGD          SGD         SGD
01 Dec   BALANCE B/F                                                1,000.00
         Total                                 0.00         0.00    1,000.00
----- End of Transaction Details -----
''',
    ];
    expect(describe(read(quiet)), [
      'UOB Assets:UOB 7000001234 SGD addsUp',
      'start of 2030-12-31: 1000.00',
    ]);
  });

  test('every row can be found on its page again', () {
    for (final pages in [cards, savings]) {
      final bytes = drawnFrom(pages), onPage = readPdf(bytes);
      final file = readStatement('x.pdf', bytes, builtInFormats());
      for (final row in file.statements.expand((statement) => statement.rows)) {
        expect(row.places, hasLength(greaterThan(0)));
        for (final PagePlace(:page, :left, :top, :right, :bottom, :text) in row.places) {
          final PdfPage(:width, :height, :read) = onPage[page - 1];
          expect(read(Box(left * width, top * height, right * width, bottom * height)), text);
        }
      }
    }
    final cut = read(cards).statements.first.rows[2];
    expect(
      [for (final place in cut.places) '${place.page}: ${place.text}'],
      [
        '1: 02 JAN 31 DEC LANTERN BOOKS OSLO 72.80',
        '1: Ref No. : 70000000000000000000002',
        '2: USD 54.00',
      ],
    );
  });

  test('whichever line with money is missing or can’t be read, a person is told', () {
    for (final pages in [cards, savings, pictureCard, composite]) {
      expect(read(pages).problems, isEmpty);
      final money = RegExp(r'^.* {3}[\d,]+\.\d\d( ?CR|DR)?$', multiLine: true);
      var tried = 0;
      for (final line in pages.expand((page) => money.allMatches(page)).map((m) => m[0]!)) {
        // Neither these nor the list of cards say anything about a row.
        if (line.contains(RegExp('SUB TOTAL|NOOR|SAVINGS|Points|FORWARD  |Turnover'))) continue;
        tried++;
        final garbled = line.replaceFirst(RegExp(r'\.(?=\d\d( ?CR|DR)?$)'), '.x');
        for (final instead in ['', garbled]) {
          final file = read(changed(pages, line, instead));
          expect(
            file.problems.isNotEmpty ||
                file.statements.any((s) => s.proof == Proof.doesNotAddUp && s.missing != null),
            isTrue,
            reason: '“$line” as “$instead”',
          );
        }
      }
      expect(tried, {cards: 9, savings: 5, pictureCard: 5, composite: 8}[pages]);
    }
    // The first row and the last are out of reach of the balances beside the rows.
    final short = read(
      changed(
        savings,
        '06 Dec   Bill Payment   BY GIRO               50.00                   950.00',
        '',
      ),
    );
    expect(describe(short).first, endsWith('SGD doesNotAddUp missing -50.00'));
  });

  group('is reported with its page:', () {
    List<String> problems(List<String> pages) => [
      for (final problem in read(pages).problems) '$problem',
    ];

    test('a line that isn’t understood', () {
      final note = changed(
        savings,
        '         mBK-Kite Power',
        '         Held back                            20.00',
      );
      expect(problems(note), [
        'x.pdf: On page 2, “Held back 20.00”: This line has a number but no day, so it isn’t '
            'clear what it is.',
      ]);
    });

    test('a row outside the table', () {
      final after = changed(
        savings,
        '14 days to tell us of mistakes.',
        '14 days.\n07 Dec   A   FEE   FOR   PAPER   5.00',
      );
      expect(problems(after), [
        'x.pdf: On page 2, “07 Dec A FEE FOR PAPER 5.00”: This looks like a row, but it isn’t in a '
            'table.',
      ]);
    });

    test('a row beside the table', () {
      final fee = changed(pictureCard, 'Points Earned            13', '17 Dec   FEE   5.00');
      final file = readPictures(fee);
      expect(
        file.problems.single.message,
        'On page 1, “17 Dec FEE 5.00”: This looks like a row, but it isn’t in a table.',
      );
      expect(file.statements.single.rows, hasLength(4));
    });

    test('a table that doesn’t end where it should', () {
      final open = changed(savings, 'Please note that you have 14 days', 'You have 14 days');
      expect(
        problems(open).last,
        'x.pdf: On page 2, “Date Description Withdrawals Deposits Balance”: The table on this page '
        'doesn’t end where format sg.uob.savings.statement expects it, so what is below it may have '
        'been added to its last row.',
      );
    });

    test('a page that is only a picture', () {
      final bytes = pdf([for (final page in savings) typed(page), picture]);
      final file = readStatement('x.pdf', bytes, builtInFormats());
      expect(file.problems.single.message, 'Page 4 is only a picture, so nothing on it was read.');
    });
  });

  test('a table about an account that isn’t found is never read as more of the one before', () {
    const kite = '''
Kite Account   700-000-999-9
Date     Description                    Withdrawals     Deposits     Balance
                                                SGD          SGD         SGD
01 Dec   BALANCE B/F                                                   10.00
09 Dec   Kite Refund                                       90.00      100.00
         Total                                 0.00        90.00      100.00
''';
    final whole = describe(read(savings));
    final after = changed(savings, '----- End', '$kite----- End');
    // The table before has no last balance, so only the first one of this table tells them apart.
    final early = changed(savings, 'Please note', '${kite}Please note');
    for (final (pages, rows, page) in [
      (changed(cards, '\n5555-666666-77777   NOOR EXAMPLE\n', '\nNOOR EXAMPLE\n'), 4, 2),
      (after, 3, 3),
      // And here only that the table before had its last balance.
      (
        changed(after, RegExp(r'01 Dec   BALANCE B/F +10\.00\n').stringMatch(after.last)!, ''),
        3,
        3,
      ),
      (early, 3, 2),
    ]) {
      final file = read(pages);
      expect(file.statements.single.rows, hasLength(rows));
      expect(
        file.problems.last.message,
        allOf(
          startsWith('On page $page, “'),
          endsWith('can’t find which account this table is about, so its rows were left out.'),
        ),
      );
    }
    expect(describe(read(after)).take(whole.length), whole);
  });

  test('an account that starts inside a table is refused, with its page', () {
    final format = Format.parse(
      testFormat(find: r"account = '^No (\d+)'", tables: "[pdf]\nend = '^End'"),
    );
    final page = drawnFrom([
      'No 1\nDate         Details   Out    In\n2030-03-01   Lunch     5.00\n'
          'No 2\nDate         Details   Out    In\n2030-03-02   Dinner    9.00\nEnd',
    ]);
    expect(
      () => readStatement('x', page, [format]),
      refuses(
        'A line on page 1 starts another account, but the table above it hasn’t ended where format '
        'test expects it.',
      ),
    );
  });

  test('several statements in one PDF are refused, because their rows could get a wrong year', () {
    final later = [for (final page in cards) page.replaceAll('14 JAN 2031', '14 DEC 2031')];
    expect(
      () => read([...cards, ...later]),
      refuses(
        'This PDF has more than one statement in it, such as those of 2031-01-14 and 2031-12-14. '
        'Save each one as a PDF of its own.',
      ),
    );
  });

  test('a line to cut along isn’t added to the row above it', () {
    final cut = '-' * 90;
    for (final pages in [cards, savings]) {
      final lined = [
        for (final page in pages) page.replaceFirst('Please note', '$cut\nPlease note'),
      ];
      expect(describe(read(lined)).join(), isNot(contains('---')));
      expect(read(lined).problems, isEmpty);
    }
  });

  test('a text with a line like that of the closing balance doesn’t end the table', () {
    final file = read(changed(savings, 'mBK-Kite Power', 'Total'));
    expect(file.problems, isEmpty);
    expect(file.statements.single.rows.first.text, 'Bill Payment BY GIRO Total');
  });

  test('the year of a purchase is the one closest to the day it was posted', () {
    // In January, the July to come is closer than the one before.
    final late = read(changed(cards, '28 DEC   28 DEC', '28 DEC   10 JUL'))
        .statements
        .first
        .rows[1];
    expect((late.day.iso, late.purchased!.iso), ('2030-12-28', '2030-07-10'));
  });

  test('a format is either for PDFs or for other files', () {
    final names = ['Date', 'Details', 'Out', 'In'], row = ['2030-03-01', 'Lunch', '5.00', ''];
    final page = drawnFrom(['${names.join('   ')}\n${row.join('   ')}\nEnd\n${'word ' * 12}']);
    final csv = bytesOf('${names.join(',')}\n${row.join(',')}\n');
    final forCsv = [Format.parse(testFormat())];
    final forPdf = [Format.parse(testFormat(tables: "[pdf]\nend = '^End'"))];
    expect(readStatement('x', csv, forCsv).statements.single.rows, hasLength(1));
    expect(readStatement('x', page, forPdf).statements.single.rows, hasLength(1));
    expect(() => readStatement('x', csv, forPdf), refuses(startsWith('No format fits this file.')));
    expect(() => readStatement('x', page, forCsv), refuses('No format fits this PDF.'));
  });

  test('without the day of the statement no year is guessed', () {
    expect(
      () => read(changed(cards, 'Statement Date   14 JAN 2031', 'Statement Date')),
      refuses(contains('the day that says which year it is about')),
    );
  });

  test('a PDF that is cut off anywhere is refused, or a person is told', () {
    final whole = drawnFrom(savings);
    for (var end = 0; end < whole.length - 600; end += 61) {
      try {
        final file = readStatement('x.pdf', whole.sublist(0, end), builtInFormats());
        expect(file.problems, isNotEmpty, reason: '$end');
      } on NotRecognised {
        continue;
      }
    }
  });

  test('a PDF can have something before it starts', () {
    final late = Uint8List.fromList([...'\r\n'.codeUnits, ...drawnFrom(savings)]);
    expect(describe(readStatement('x.pdf', late, builtInFormats())), describe(read(savings)));
  });

  test('a PDF that isn’t a statement, or can’t be read, says so in one line', () {
    final letter = 'Dear customer, thank you for staying with us for so long.\n' * 3;
    expect(() => read([letter]), refuses('No format fits this PDF.'));
    // The bank has changed a name.
    expect(
      () => read([for (final page in savings) page.replaceAll('Deposits', 'Paid in ')]),
      refuses(
        'No format fits this PDF. A line on page 2 has these columns: “Date”, “Description”, '
        '“Withdrawals”, “Paid in”, “Balance”. That is close to format sg.uob.savings.statement, but '
        '“Deposits” is missing and “Paid in” is new.',
      ),
    );
    // Scans can have a page number typed on them.
    for (final page in [picture, '$picture${typed('Page 1 of 1')}']) {
      expect(
        () => readStatement('x.pdf', pdf([page]), builtInFormats()),
        refuses(startsWith('No text could be made out in this PDF.')),
      );
    }
    expect(
      () => readStatement('x.pdf', pdf([typed(letter)], password: 'secret'), builtInFormats()),
      refuses(startsWith('This PDF needs a password.')),
    );
    final dense = [for (var i = 0; i < 5001; i++) drawn('x', i % 49 * 12, i ~/ 49 * 8, size: 5)]
        .join();
    expect(
      () => readStatement('x.pdf', pdf([dense]), builtInFormats()),
      refuses(startsWith('This PDF has far more on one page than a bank’s statement would')),
    );
    expect(
      () => readStatement('x.pdf', bytesOf('%PDF-1.7'), builtInFormats()),
      refuses('This PDF is damaged. Download it again.'),
    );
  });
}
