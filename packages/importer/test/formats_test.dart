import 'dart:io';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers.dart';

const _whoseDollars =
    'line null format-note: This report writes “\$” without saying whose dollars, and some downloads '
    'have been in another currency than US dollars. It was read as US dollars, so compare a price in '
    'it with the one that day on Morgan Stanley’s website. If they differ, undo this import.';

/// What the invented file for each format is read as.
const expected = {
  'saxo.cash.usd': [
    'Saxo Assets:Saxo 11111222222 USD addsUp',
    'start of 2030-03-04: 0',
    'start of 2030-03-28: 50.00',
    '4 2030-03-04 50 | DEPOSIT (0000000) Invented',
    '3 2030-03-28 0.25 | Corporate Actions EXA:xnys',
    '2 2030-03-28 -60.5 | Shares EXA:xnys 1',
  ],
  'sg.citi.card': [
    'Citi Liabilities:Citi:Card 1111222233334444 SGD noBalance',
    '4 2030-03-02 -8.80 | EXAMPLE CAFE SINGAPORE SG',
    '3 2030-03-15 1250.00 | PAYMENT, THANK YOU',
    '2 2030-03-21 -14.05 | EXAMPLE CAFÉ PARIS FR XXXX-XXXX-XXXX-4444',
    '1 2030-03-21 -8.80 | EXAMPLE CAFE SINGAPORE SG',
  ],
  // Its oldest row has a comma that isn't quoted.
  'sg.dbs.account': [
    'DBS Assets:DBS 1112222223 USD unproven',
    'start of 2030-03-20: 1025.00',
    '24 2030-03-04 300.00 | TT INVENTED CORP SALARY FOR MARCH WITH BONUS',
    '23 2030-03-11 0.45 | INT',
    '22 2030-03-20 -25.00 | ITR EXAMPLE TRANSFER OTHER:EXAMPLE PERSON',
  ],
  // The same charge twice in one file is two charges.
  'sg.dbs.account.v2': [
    'DBS Assets:DBS 111222223 SGD unproven',
    'start of 2030-03-20: 500.00',
    '22 2030-03-02 75.00 | ICT Incoming PayNow From: EXAMPLE PERSON Lunch drinks',
    '21 2030-03-18 -3.20 | POS EXAMPLE CAFE SINGAPORE 18MAR 1111-2222',
    '20 2030-03-18 -3.20 | POS EXAMPLE CAFE SINGAPORE 18MAR 1111-2222',
  ],
  // One charge isn't settled yet, and the bank gives no text for interest.
  'sg.dbs.account.v3': [
    'DBS Assets:DBS 1112222225 SGD unproven',
    '13 2030-03-02 75 | FAST Payment PayNow Transfer 0000001 From: EXAMPLE PERSON Lunch',
    '12 2030-03-11 0.45 | Interest Earned',
    '10 2030-03-20 -3.20 | Card Transaction EXAMPLE CAFE SINGAPORE 18MAR 1111-2222',
    'line 11 unreadable-row: This line has “Pending” where only “Settled” is understood.',
  ],
  'sg.dbs.account.v4': [
    'DBS Assets:DBS 111222223 SGD unproven',
    '11 2030-03-02 75 | ICT PayNow Transfer 0000001 From: EXAMPLE PERSON OTHR Lunch',
    '10 2030-03-11 0.45 | INT',
    '8 2030-03-20 -3.2 | MST EXAMPLE CAFE, SINGAPORE 18MAR 1111-2222 0001',
    'line 9 unreadable-row: This line has “Pending” where only “Settled” is understood.',
  ],
  'sg.dbs.srs': [
    'DBS Assets:DBS:SRS 11112222223444 SGD unproven',
    'start of 2030-03-20: 80.00',
    '25 2030-03-01 1000.00 | CON CONTRIBUTION',
    '24 2030-03-15 -920.00 | BUY EXAMPLE FUND',
  ],
  'sg.dbs.srs.v2': [
    'DBS Assets:DBS:SRS 11112222223444 SGD unproven',
    'start of 2030-03-20: 80.00',
    '13 2030-03-01 1000.00 #EX0000001 | CONTRIBUTION CR-A/1',
    '14 2030-03-15 -920.00 #EX0000002 | BUY : SSB GX30040A 400401 DR-A/1',
  ],
  'sg.hsbc.account.sgd': [
    'HSBC Assets:HSBC  SGD addsUp',
    'start of 2030-03-01: 49.50',
    'start of 2030-03-28: 999.55',
    '4 2030-03-01 1200.00 | INVENTED CORP SALARY',
    '3 2030-03-12 0.05 | CREDIT INTEREST',
    '2 2030-03-12 -250.00 | BILL PAYMENT EXAMPLE CARD',
    '1 2030-03-28 30.00 | EXAMPLE PERSON LUNCH',
  ],
  // Four facts are in one column, and a payment has only three of them.
  'sg.hsbc.card': [
    'HSBC Liabilities:HSBC:Card 4444 SGD noBalance',
    '4 2030-03-02 (2030-03-01) 17.50 (10.00 GBP) | INVENTED BOOKS LONDON GB',
    '3 2030-03-15 1250.00 | PAYMENT - THANK YOU',
    '2 2030-03-19 (2030-03-17) -1817.50 (-1065.00 GBP) | INVENTED BOOKS LONDON GB',
    '1 2030-03-21 (2030-03-19) -6.40 | EXAMPLE CAFE SINGAPORE SG',
  ],
  // Its balance has no day, so the ledger gets it without one.
  'sg.ocbc.account': [
    'OCBC Assets:OCBC 111222222333 SGD unproven',
    'at some moment: 2000.00',
    '14-15 2030-03-01 0.05 | INTEREST CREDIT',
    '11-13 2030-03-15 3000.00 | GIRO - SALARY INVENTED CORP MARCH REF 0000',
    '9-10 2030-03-15 -12.50 | DEBIT PURCHASE xx-0000 EXAMPLE BAKERY SINGAPORE',
    '7-8 2030-03-28 -1250.00 | FUND TRANSFER OTHR - Example rent to EXAMPLE PERSON',
  ],
  // Both cards are on one bill.
  'sg.ocbc.card': [
    'OCBC Liabilities:OCBC:Card 1111222233334444 SGD noBalance',
    '16 2030-03-05 10.00 | -5555 EXAMPLE TOYS SINGAPORE SG',
    '11 2030-03-18 -1.19 | EXAMPLE BUS SINGAPORE SG',
    '10 2030-03-18 -1.19 | EXAMPLE BUS SINGAPORE SG',
    '9 2030-03-18 1234.50 | PAYMENT BY INTERNET',
    '15 2030-03-20 -45.00 | -5555 EXAMPLE TOYS SINGAPORE SG',
    '8 2030-03-21 -6.40 | EXAMPLE CAFE SINGAPORE SG',
  ],
  'sg.ocbc.securities': [
    'OCBC Assets:OCBC:Securities 1234567 SGD noBalance',
    '7-8 2030-03-02 -2865.00 [1500 SGX-5EX @ 1.90000 in Assets:CDP] #0000000001 | '
        'CDP Buy 5EX INVENTED REIT SGX Stock',
    '5-6 2030-03-14 -1510.00 [1000 SGX-EXA @ 1.50000 in Assets:OCBC:SRS] #0000000002 | '
        'SRS Buy EXA EXAMPLE BANK SGX Stock',
    '3-4 2030-03-28 990.00 [-500 SGX-5EX @ 2.00000 in Assets:CDP] #0000000003 | '
        'CDP Sell 5EX INVENTED REIT SGX Stock',
  ],
  'sg.ocbc.srs': [
    'OCBC Assets:OCBC:SRS 111222222333 SGD noBalance',
    '6 2030-03-01 5000.00 | CONTRIBUTION',
    '5 2030-03-04 -2000.00 | BUY EXAMPLE FUND',
    '4 2030-03-27 12.34 | DIVIDENDS FOR EXAMPLE FUND',
  ],
  // The bank prints foreign refunds without a minus.
  'sg.uob.card': [
    'UOB Liabilities:UOB:Card 1111222233334444 SGD addsUp',
    'start of 2030-02-20: -250',
    'start of 2030-03-12: -100.00',
    '19 2030-02-20 250.00 | PAYMENT RECEIVED',
    '17-18 2030-03-01 (2030-02-27) -117.50 (-65.00 GBP) | '
        'INVENTED BOOKS LONDON GB Ref No: 00000000000000000000002',
    '15-16 2030-03-05 (2030-03-01) 17.50 (10.00 GBP) | '
        'INVENTED BOOKS LONDON GB Ref No: 00000000000000000000003',
    '13-14 2030-03-12 (2030-03-10) -40.00 | '
        'EXAMPLE CAFE SINGAPORE SG Ref No: 00000000000000000000004',
    '12 2030-03-12 3.20 | EXAMPLE CASHBACK',
  ],
  // Two statements, each below the balance of the one before it, and a charge that isn't posted yet.
  'sg.uob.card.history': [
    'UOB Liabilities:UOB:Card 1111222233335555 SGD unproven',
    'start of 2030-02-20: -250.00',
    'start of 2030-03-14: -57.50',
    '20 2030-02-20 250.00 | PAYMENT RECEIVED',
    '18-19 2030-03-01 (2030-02-27) -75.00 (-41.50 GBP) | '
        'INVENTED BOOKS LONDON GB Ref No: 00000000000000000000002',
    '16-17 2030-03-12 (2030-03-10) 17.50 (10.00 GBP) | '
        'INVENTED BOOKS LONDON GB Ref No: 00000000000000000000003',
    '14 2030-03-14 57.50 | PAYMENT RECEIVED',
    '12-13 2030-03-18 (2030-03-17) -40.00 | '
        'EXAMPLE CAFE SINGAPORE SG Ref No: 00000000000000000000004',
    'line 11 pending-row: The bank hasn’t posted this yet, so it was left out. A later download '
        'will have it.',
  ],
  // The names of its two day columns are the wrong way round.
  'sg.uob.card.v2': [
    'UOB Liabilities:UOB:Card 1111222233334444 SGD unproven',
    'start of 2030-03-12: -60.00',
    '12 2030-02-18 (2030-02-15) -20.50 | '
        'Example Cafe Singapore Ref No. : 00000000000000000000005',
    '11 2030-02-20 (2030-02-19) 136.80 | PAYMENT RECEIVED',
    '13 2030-03-04 (2030-03-03) -39.50 | '
        'Invented Books London Ref No. : 00000000000000000000006',
  ],
  'sg.uob.card.v3': [
    'UOB Liabilities:UOB:Card 1111222233334444 SGD unproven',
    'start of 2030-03-12: -20.00',
    '12 2030-02-15 (2030-02-13) -20.00 | EXAMPLE CAFE SINGAPORE',
    '13 2030-03-12 (2030-03-09) -40.00 | INVENTED BOOKS LONDON',
    '11 2030-03-12 (2030-03-11) 4.75 | EXAMPLE CASHBACK',
  ],
  'sg.uob.savings': [
    'UOB Assets:UOB 1112223334 SGD addsUp',
    'start of 2030-03-03: 995.00',
    'start of 2030-03-31: 750.00',
    '16 2030-03-03 5 | One Bonus Interest',
    '13-15 2030-03-12 -250.00 | Bill Payment EXAMPLE CARD 1111222233334444',
    '10-12 2030-03-31 30.00 | Inward Credit-FAST Example lunch EXAMPLE PERSON',
    '9 2030-03-31 1.25 | Interest Credit',
  ],
  // It doesn't say its currency, only the name of a product that is always in Singapore dollars.
  'sg.uob.savings.one-account': [
    'UOB Assets:UOB 1112223335 SGD addsUp',
    'start of 2030-03-12: 1000.00',
    'start of 2030-03-31: 750.00',
    '10-11 2030-03-12 -250.00 | Bill Payment EXAMPLE CARD',
    '9 2030-03-31 1.25 | Interest Credit',
  ],
  // No money moves when shares are released.
  'us.morgan-stanley.releases': [
    'Morgan Stanley Assets:MorganStanley  USD noBalance',
    '2 2030-03-01 no money [1.500 EXA-UNITS @ 10.00 by employer] | Released Shares EXA Units',
    '3 2030-03-01 no money [1.500 EXA-UNITS @ 10.00 by employer] | Released Shares EXA Units',
    '4 2030-03-15 no money [20.000 EXA-UNITS @ 1011.00 by employer] | Released Shares EXA Units',
    _whoseDollars,
  ],
  // The same releases as in the file above, and one that isn't complete.
  'us.morgan-stanley.releases.v2': [
    'Morgan Stanley Assets:MorganStanley  USD noBalance',
    '2 2030-03-01 no money [1.500 EXA-UNITS @ 10.00 by employer] #EXAMPLE1 | Release EXA Units',
    '3 2030-03-01 no money [1.500 EXA-UNITS @ 10.00 by employer] #EXAMPLE2 | Release EXA Units',
    '4 2030-03-15 no money [20.000 EXA-UNITS @ 1011.00 by employer] #EXAMPLE3 | Release EXA Units',
    _whoseDollars,
    'line 5 unreadable-row: This line has “Pending” where only “Complete” is understood.',
  ],
  // The note under the table says that units are old.
  'us.morgan-stanley.withdrawals': [
    'Morgan Stanley Assets:MorganStanley  USD noBalance',
    // No file says that the shares of a dividend came in.
    '2 2030-03-05 no money [0.50 EXA-UNITS @ 10.00 by dividend] #EXAMPLE1 | Dividend EXA Units',
    '2 2030-03-05 4.99 [-0.50 EXA-UNITS @ 10.00] #EXAMPLE1 | Dividend EXA Units',
    '3 2030-03-20 3035.95 [-3.00 EXA-UNITS @ 1012.00] #EXAMPLE2 | Sale EXA Units',
    _whoseDollars,
    'line 4 old-units: Some units here are from before a share split that isn’t known, so the '
        'units the account shows are wrong until you add that split. The bank says: “Please note that any Example share '
        'sales, on or prior to March 10, 2030 are in units from before the split.”',
  ],
  // The money of sales, which were read with it.
  'us.morgan-stanley.wires': [
    'line null not-needed: This report only shows the money of sales being sent to your bank. The '
        'sales are in the Withdrawals Report, so import that one. The 2 rows here were left out.',
  ],
  'wise.balance': [
    'Wise Assets:Wise  SGD addsUp',
    'start of 2030-03-02: 0.00',
    'start of 2030-03-28: 150.00',
    '5 2030-03-02 200.00 #TRANSFER-1 | Received money from EXAMPLE PERSON For lunch',
    '4 2030-03-12 -50.00 (-37.00 USD) #BALANCE-2 | Converted SGD to USD',
    '3 2030-03-28 -10.00 (-6.80 EUR) #CARD-3 | '
        'Card transaction of EUR issued by Example Cafe Example Cafe a coffee, and cake',
    '2 2030-03-28 -0.10 #FEE-CARD-3 | Wise Charges for: CARD-3',
  ],
  // The tax on a fee, and a fee that was given back, stay in the amount of their row. A kind of row that
  // the format has no words for stays as the file has it.
  'stripe.balance': [
    'Stripe Assets:Stripe  SGD noBalance',
    '10 2030-03-04 80.00 #txn_00000000000000000000001 | Card payment',
    '10 2030-03-04 -3.22 #txn_00000000000000000000001 | Fee for: Card payment',
    '9 2030-03-04 80.00 #txn_00000000000000000000002 | Card payment',
    '9 2030-03-04 -3.22 #txn_00000000000000000000002 | Fee for: Card payment',
    '7 2030-03-12 -2.18 #txn_00000000000000000000004 | Stripe fee',
    '6 2030-03-20 -60.00 #txn_00000000000000000000005 | Payout to your bank',
    '4 2030-03-21 60.00 #txn_00000000000000000000007 | Payout that failed',
    '2 2030-03-28 1.00 #txn_00000000000000000000009 | adjustment_for_example',
    'Stripe Assets:Stripe  USD noBalance',
    '8 2030-03-11 1200.00 #txn_00000000000000000000003 | Card payment',
    '8 2030-03-11 -41.30 #txn_00000000000000000000003 | Fee for: Card payment',
    '5 2030-03-20 -40.00 #txn_00000000000000000000006 | Payout to your bank',
    '5 2030-03-20 -1.50 #txn_00000000000000000000006 | Fee for: Payout to your bank',
    '3 2030-03-25 -19.50 #txn_00000000000000000000008 | Refund',
  ],
  // The first three are also in the file above, where the fee has a row of its own. The refund names
  // the fee of the purchase, but doesn't have it in its amount.
  'wise.balance.v2': [
    'Wise Assets:Wise  SGD addsUp',
    'start of 2030-03-02: 0.00',
    'start of 2030-04-05: 199.40',
    '7 2030-03-02 200.00 #TRANSFER-1 | Received money from EXAMPLE PERSON For lunch',
    '6 2030-03-12 -50.00 (-37.00 USD) #BALANCE-2 | Converted 50.00 SGD to 37.00 USD',
    '5 2030-03-28 -10.00 (-6.80 EUR) #CARD-3 | '
        'Card transaction of 6.80 EUR issued by Example Cafe Example Cafe a coffee, and cake',
    '5 2030-03-28 -0.10 #CARD-3 | '
        'Fee for: Card transaction of 6.80 EUR issued by Example Cafe Example Cafe a coffee, and cake',
    '4 2030-04-02 50.00 #TRANSFER-4 | Received money from EXAMPLE PERSON For books',
    '4 2030-04-02 -0.50 #TRANSFER-4 | Fee for: Received money from EXAMPLE PERSON For books',
    '3 2030-04-03 10.00 (6.80 EUR) #CARD-3 | '
        'Card transaction of 6.80 EUR issued by Example Cafe Example Cafe',
    '2 2030-04-05 -0.30 #ACCRUAL_CHECKOUT-invoice-5 | SGD Assets service fee',
  ],
};

void main() {
  for (final MapEntry(key: name, value: lines) in expected.entries) {
    test('$name.csv', () {
      final bytes = File('test/fixtures/$name.csv').readAsBytesSync();
      final file = readStatement('$name.csv', bytes, builtInFormats());
      expect(name, startsWith(file.format));
      expect(file.bytes, same(bytes));
      expect(describe(file), lines);
    });
  }

  test('a note about a share split is only for files with rows from before it', () {
    final sales = File('test/fixtures/us.morgan-stanley.withdrawals.csv').readAsStringSync();
    List<String> codes(String day) => [
      for (final problem in readStatement(
        'x.csv',
        bytesOf(sales.replaceFirst('March 10, 2030', day)),
        builtInFormats(),
      ).problems)
        problem.code,
    ];
    // The first sale is on 5 March.
    expect(codes('March 5, 2030'), contains(StatementFile.oldUnits));
    expect(codes('March 4, 2030'), ['format-note']);
    // If the day can't be read, they could be.
    expect(codes('the end of winter'), contains(StatementFile.oldUnits));
  });

  test('trades from before a share split that is known stay as they were, with the split', () {
    final sales = File('test/fixtures/us.morgan-stanley.withdrawals.csv')
        .readAsStringSync()
        .replaceAll('Mar-2030', 'Jul-2022');
    final rows = sales.substring(0, sales.indexOf('Please note'));
    List<String> read(String note) =>
        describe(readStatement('x.csv', bytesOf('$rows$note\n'), builtInFormats())).sublist(1);
    String note(String day) =>
        'Please note that any Alphabet share sales, transfers, or deposits that occurred on or prior '
        'to the $day stock split are reflected in pre-split.';

    const later = '3 2022-07-20 3035.95 [-3.00 EXA-UNITS @ 1012.00] #EXAMPLE2 | Sale EXA Units';
    const told =
        'line 4 share-split: One trade here is from before a share split that gave 20 for 1. The '
        'ledger has the units as they were then, and the split as an entry of its own.';
    expect(read(note('July 15, 2022')), [
      '2 2022-07-05 no money [0.50 EXA-UNITS @ 10.00 by dividend] #EXAMPLE1 | Dividend EXA Units',
      '2 2022-07-05 4.99 [-0.50 EXA-UNITS @ 10.00] #EXAMPLE1 | Dividend EXA Units',
      later,
      _whoseDollars,
      told,
    ]);
    List<String> splits(String text) => [
      for (final StatedSplit(:split, :isInRows) in readStatement(
        'x.csv',
        bytesOf(text),
        builtInFormats(),
      ).statements.single.splits)
        '${split.commodity} ${split.now} for ${split.before} from ${split.day.iso}'
            '${isInRows ? ' in the rows' : ''}',
    ];
    // Once, however often the file says it.
    final twice = '$rows${note('July 15, 2022')}\n${note('July 15, 2022')}\n';
    expect(splits(twice), ['EXA-UNITS 20 for 1 from 2022-07-16']);
    expect(splits('$rows${note('July 14, 2022')}\n'), isEmpty);
    // Another split gave something else.
    final unknown = read(note('July 14, 2022'));
    expect(unknown.first, contains('[0.50 EXA-UNITS @ 10.00 by dividend]'));
    expect(unknown.last, contains('old-units'));
    // Nothing here is that old.
    expect(
      readStatement(
        'x.csv',
        bytesOf('${rows.replaceAll('Jul-2022', 'Aug-2022')}${note('July 15, 2022')}\n'),
        builtInFormats(),
      ).problems.map((problem) => problem.code),
      ['format-note'],
    );
  });

  test('releases tell of the split that all of their units are since', () {
    for (final name in ['us.morgan-stanley.releases', 'us.morgan-stanley.releases.v2']) {
      final text = File('test/fixtures/$name.csv')
          .readAsStringSync()
          .replaceAll('EXA Units', 'GSU X');
      List<StatedSplit> splits(String year) => readStatement(
        'x.csv',
        bytesOf(text.replaceAll('Mar-2030', 'Mar-$year')),
        builtInFormats(),
      ).statements.single.splits;
      final StatedSplit(:split, :isInRows) = splits('2022').single;
      expect((split.commodity, split.day.iso, isInRows), ('GSU-X', '2022-07-16', true));
      expect(splits('2023'), isEmpty);
    }
  });

  test('every format has an invented file, and every file is tested', () {
    final files = [for (final f in Directory('test/fixtures').listSync()) p.basename(f.path)];
    expect(files, unorderedEquals([for (final name in expected.keys) '$name.csv']));
    // PDFs are drawn in tests of their own, and so are Excel files with several sheets.
    final asCsv = builtInFormats().where((f) => f.pdfEnd == null && f.match.isOneSheet);
    for (final format in asCsv) {
      expect(expected.keys, contains(startsWith(format.id)));
    }
  });

  group('the README', () {
    final readme = File('formats/README.md').readAsStringSync();
    String block(String kind) => RegExp('```$kind\n(.*?)```', dotAll: true).firstMatch(readme)![1]!;

    test('has an example that works', () {
      expect(readWith(block('toml'), block('csv')), [
        'Example Bank Assets:ExampleBank 000111112 SGD unproven',
        'start of 2030-03-31: 1170.00',
        '8 2030-03-01 1200.00 | SALARY',
        '6-7 2030-03-28 -30.00 | EXAMPLE CAFE TABLE 4',
      ]);
    });

    test('explains every key', () {
      // What is under each heading, by the table it names. The first heading names none.
      final tables = {
        for (final part in readme.split('\n### ').skip(1))
          (RegExp(r'^`\[+(\w+)').firstMatch(part)?[1] ?? ''): part,
      };
      expect(tables.keys, unorderedEquals(Format.keys.keys));
      for (final MapEntry(key: table, value: keys) in Format.keys.entries) {
        final explained = [
          for (final line in tables[table]!.split('\n'))
            if (line.startsWith('| `'))
              for (final m in RegExp('`([a-z_]+)`').allMatches(line.split('|')[1])) m[1],
        ];
        expect(explained, unorderedEquals(keys), reason: '[$table]');
      }
    });
  });
}
