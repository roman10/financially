import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show BankAccount, Statement, StatementFile, StatementRow;

import 'files_support.dart';
import 'phone/phone_support.dart';

/// An account of the person's own at a bank whose files aren't here.
void main() {
  late Ledger own;
  setUp(() {
    own = Ledger.inMemory()
      ..importStatements([
        StatementFile(
          name: 'kestrel.csv',
          bytes: utf8.encode('kestrel'),
          format: 'test',
          statements: [
            Statement(
              account: const BankAccount(
                bank: 'Kestrel',
                number: '',
                ledgerAccount: 'Assets:Kestrel',
              ),
              currency: 'SGD',
              proof: Proof.noBalance,
              rows: [
                StatementRow(
                  line: 2,
                  day: Day(2030, 3, 4),
                  amount: Decimal.parse('-25.00'),
                  text: 'TRANSFER 881',
                ),
              ],
            ),
          ],
        ),
      ]);
    own.local.put('not-in', {
      'a': {'name': 'a.pdf', 'why': 'unread', 'bank': 'Wise', 'before': 0},
    });
  });
  tearDown(() => own.close());

  Set<String> filed() => {
    for (final entry in own.entries.whereType<Transaction>())
      for (final posting in entry.postings) posting.account,
  }..remove('Assets:Kestrel');

  testApp('is among the accounts, and another one can be typed', (tester) async {
    await pumpApp(tester, own, place: const ReviewPlace());
    expect(find.text('Wise'), findsNothing);
    await tester.tap(find.text('My own account…'));
    await tester.pumpAndSettle();
    expect(find.text('Wise'), findsOne);
    await tester.tap(find.text('Another bank…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Heron');
    await tester.pumpAndSettle();
    expect(find.text('My account: Heron'), findsOne);
    expect(find.text('New: Heron'), findsOne);
    expect(find.text('It went to Heron'), findsOne);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.text('My account: Heron'));
    await tester.pumpAndSettle();
    expect(filed(), {'Assets:Elsewhere:Heron'});
    await tester.pump(const Duration(seconds: 30));
  });

  testPhone('can be chosen and typed on the phone', (tester) async {
    await pumpPhone(tester, own, place: const ReviewPlace());
    await tester.tap(find.text('My own account…'));
    await tester.pumpAndSettle();
    expect(find.text('Wise'), findsOne);
    await tester.ensureVisible(find.text('Another bank…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another bank…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Heron');
    await tester.pumpAndSettle();
    await tester.tap(find.text('My account: Heron'));
    await tester.pumpAndSettle();
    expect(filed(), {'Assets:Elsewhere:Heron'});
    await tester.pump(const Duration(seconds: 30));
  });
}
