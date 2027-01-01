import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// An old and a new download of one Wise account in SGD.
const older = '''
TransferWise ID,Date,Amount,Currency,Description,Payment Reference,Running Balance,Exchange From,Exchange To,Exchange Rate,Payer Name,Payee Name,Payee Account Number,Merchant,Card Last Four Digits,Card Holder Full Name,Attachment,Note,Total fees,Exchange To Amount
CARD-4,28-03-2030,10.00,SGD,Card transaction of EUR issued by Example Cafe,,99.90,SGD,EUR,0.68,,,,Example Cafe,,,,,0.10,6.80
FEE-CARD-4,28-03-2030,-0.10,SGD,Wise Charges for: CARD-4,,89.90,,,,,Wise,,,,,,,0,
CARD-4,28-03-2030,-10.00,SGD,Card transaction of EUR issued by Example Cafe,,90.00,SGD,EUR,0.68,,,,Example Cafe,,,,,0.10,6.80
FEE-BALANCE-2,12-03-2030,-0.20,SGD,Wise Charges for: BALANCE-2,,100.00,,,,,Wise,,,,,,,0,
BALANCE-2,12-03-2030,-49.80,SGD,Converted SGD to USD,,100.20,SGD,USD,0.74,,,,,,,,,0.20,36.85
TRANSFER-1,02-03-2030,150.00,SGD,Received money from EXAMPLE PERSON,,150.00,,,,EXAMPLE PERSON,,,,,,,,0,
''';
const _columns =
    'TransferWise ID,Date,Date Time,Amount,Currency,Description,Payment Reference,Running Balance,'
    'Exchange From,Exchange To,Exchange Rate,Payer Name,Payee Name,Payee Account Number,Merchant,'
    'Card Last Four Digits,Card Holder Full Name,Attachment,Note,Total fees,Exchange To Amount,'
    'Transaction Type,Transaction Details Type\n';
const newer =
    '$_columns'
    'CARD-4,28-03-2030,28-03-2030 10:00:00.000,10.00,SGD,Card transaction of 6.80 EUR issued by '
    'Example Cafe,,99.90,SGD,EUR,0.68,,,,Example Cafe,,,,,0.10,6.80,CREDIT,CARD\n'
    'CARD-4,28-03-2030,28-03-2030 09:00:00.000,-10.10,SGD,Card transaction of 6.80 EUR issued by '
    'Example Cafe,,89.90,SGD,EUR,0.68,,,,Example Cafe,,,,,0.10,6.80,DEBIT,CARD\n'
    'BALANCE-2,12-03-2030,12-03-2030 09:00:00.000,-50.00,SGD,Converted 50.00 SGD to 36.85 USD,,'
    '100.00,SGD,USD,0.74,,,,,,,,,0.20,36.85,DEBIT,CONVERSION\n'
    'TRANSFER-1,02-03-2030,02-03-2030 09:00:00.000,150.00,SGD,Received money from EXAMPLE PERSON,,'
    '150.00,,,,EXAMPLE PERSON,,,,,,,,0.00,,CREDIT,DEPOSIT\n';
const newerUsd =
    '$_columns'
    'BALANCE-2,12-03-2030,12-03-2030 09:00:00.000,36.85,USD,Converted 50.00 SGD to 36.85 USD,,'
    '36.85,SGD,USD,0.74,,,,,,,,,0.00,36.85,CREDIT,CONVERSION\n';

Statement wise(String csv) =>
    readStatement('wise.csv', bytesOf(csv), builtInFormats()).statements.single;

/// The two Morgan Stanley reports about releases.
const netShares = r'''
Date,Order Number,Plan,Type,Order Status,Price,Quantity,Net Share Proceeds,Net Share Proceeds,Tax Payment Method
01-Mar-2030,N/A,EXA Units,Released Shares,Completed,$10.00,1.500,$0.00,0.000,N/A
15-Mar-2030,N/A,EXA Units,Released Shares,Completed,$11.00,20.000,$0.00,0.000,N/A
''';
const releases = r'''
Vest Date,Order Number,Plan,Type,Status,Price,Quantity,Net Cash Proceeds,Net Share Proceeds,Tax Payment Method
01-Mar-2030,EXAMPLE1,EXA Units,Release,Complete,$10.00,1.500,$0.00,1.500,Fractional Shares
15-Mar-2030,EXAMPLE2,EXA Units,Release,Complete,$11.00,20.000,$0.00,20.000,Fractional Shares
''';

/// Files of one bank in different layouts can show the same rows. The ledger knows them by account,
/// day and amount, or units, so those have to be the same whichever file they come from.
void main() {
  group('the newer Wise files', () {
    test('give the same days and amounts as the older ones, so a row in both counts once', () {
      List<(Day, Decimal?)> rows(Statement s) => [for (final r in s.rows) (r.day, r.amount)];
      final now = wise(newer), before = wise(older);
      expect(rows(now), rows(before));
      expect(
        [for (final b in now.stated) (b.day, b.amount)],
        [for (final b in before.stated) (b.day, b.amount)],
      );
      expect([now.proof, before.proof], [Proof.addsUp, Proof.addsUp]);
    });

    test('say of money that is converted what it became, without the fee', () {
      final out = wise(newer).rows.firstWhere((row) => row.reference == 'BALANCE-2');
      final into = wise(newerUsd).rows.single;
      expect(out.amount, Decimal.parse('-49.80'));
      expect(out.foreign!.currency, 'USD');
      expect(-out.foreign!.number, into.amount);
      expect((into.reference, into.day), (out.reference, out.day));
      expect(into.foreign, isNull);
    });
  });

  group('the Morgan Stanley report with a number for each release', () {
    test('gives the same units as the one with net shares, so a release in both counts once', () {
      List<Object?> rows(String csv) {
        final Statement(:account, :currency, :rows) = readStatement(
          'releases.csv',
          bytesOf(csv),
          builtInFormats(),
        ).statements.single;
        return [
          (account.bank, account.number, account.ledgerAccount, currency),
          for (final StatementRow(:day, :trade) in rows)
            (day, trade!.commodity, trade.quantity, trade.price),
        ];
      }

      expect(rows(releases), rows(netShares));
    });

    test('reports a release that paid out money', () {
      final file = readStatement(
        'releases.csv',
        bytesOf(releases.replaceFirst(r'$0.00,20.000', r'$4.00,20.000')),
        builtInFormats(),
      );
      expect(file.statements.single.rows, hasLength(1));
      expect(file.problems.last.code, StatementFile.unreadRow);
    });
  });
}
