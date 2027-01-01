import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:ledger/ledger.dart';

/// A bank file that is made up.
StatementFile inventedFile(int month, int account, {Random? random}) {
  final chance = random ?? Random(month * 10 + account);
  Day on(int day) => Day(2020 + month ~/ 12, month % 12 + 1, day);
  final name = 'bank-$account-${on(1).iso}';
  return StatementFile(
    name: name,
    bytes: utf8.encode('Invented file $name'),
    format: 'sg.kestrel.account',
    statements: [
      Statement(
        account: BankAccount(
          bank: 'Kestrel',
          number: '70000000$account',
          ledgerAccount: 'Assets:Kestrel$account',
        ),
        currency: 'SGD',
        rows: [
          for (var i = 0; i < 50; i++)
            StatementRow(
              line: i + 2,
              day: on(i ~/ 2 + 1),
              amount: Decimal.parse('-${chance.nextInt(300)}.${10 + chance.nextInt(90)}'),
              text: 'CARD ${chance.nextInt(1 << 32)} SHOP ${chance.nextInt(400)} SINGAPORE',
            ),
        ],
        proof: Proof.noBalance,
      ),
    ],
  );
}

void addSpending(Ledger ledger, String text) => ledger.save('Added $text', [
  Transaction(
    Head(Day(2026, 3, 5)),
    payee: text,
    postings: [
      Posting('Assets:Cash', number: Decimal.parse('-4.20'), currency: 'SGD'),
      Posting('Expenses:Food', number: Decimal.parse('4.20'), currency: 'SGD'),
    ],
  ),
]);

/// A short sum of everything saved in [ledger], history included. Two devices with the same one have
/// the same ledger.
String contentsOf(Ledger ledger) {
  final batches = ledger.changes.log();
  final text = StringBuffer();
  for (final batch in batches) {
    text.writeln(jsonEncode(batch.toJson()));
  }
  final kinds = {for (final batch in batches) ...batch.changes.map((change) => change.kind)};
  for (final kind in kinds.toList()..sort()) {
    for (final Item(:id, :fields) in ledger.changes.all(kind, evenDeleted: true)) {
      text.writeln(jsonEncode([kind, id, fields]));
    }
  }
  text.write(ledger.exportBeancount());
  return '${sha256.convert(utf8.encode('$text'))}'.substring(0, 16);
}
