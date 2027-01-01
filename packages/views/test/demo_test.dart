import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

void main() {
  test('the demo has what the screens have to deal with', () {
    final demo = Demo(), ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    demo.fill(ledger);

    final accounts = ledger.bankAccounts;
    expect({for (final a in accounts) a.currency}, {'SGD', 'USD', 'JPY'});
    expect(
      [
        for (final a in accounts)
          if (!a.openingKnown && !a.onlyTrades) a.name,
      ],
      ['Liabilities:Citi:Card:7731'],
    );
    expect(ledger.book.balances()['Assets:OCBC:Securities:4567'], contains('SGX-KTE'));

    // Only the last bill doesn't add up.
    expect(ledger.filesNotAddingUp, hasLength(1));
    expect(
      [for (final gap in ledger.book.gaps) (gap.account, gap.missing)],
      [('Liabilities:UOB:Card:4417', Decimal.parse('-1173.00'))],
    );

    expect(ledger.transfers.length, greaterThan(40));
    expect(ledger.typedMatches, hasLength(1));
    final questions = ledger.questions;
    expect(
      {for (final q in questions.whereType<WhichEntry>()) (q.kind, q.candidates.length)},
      {(MatchKind.transfer, 2), (MatchKind.typed, 2)},
    );
    final suggestions = [for (final q in questions.whereType<WhatFor>()) q.suggestion];
    expect(suggestions.where((s) => s == null), isNotEmpty);
    expect(suggestions.where((s) => s != null && !s.isSure), isNotEmpty);
    expect(suggestions.where((s) => s != null && s.isSure).length, greaterThan(50));

    final byMonth = questionsByMonth(LedgerNow(ledger));
    expect(byMonth.keys.first, demo.lastMonth);
    expect(byMonth.length, greaterThan(3));

    final formats = builtInFormats();
    final [known, fresh, other] = demo.others;
    final result = ledger.importStatements([
      for (final file in [known, fresh]) readStatement(file.name, file.bytes, formats),
    ]);
    expect(result.files.first.added, 0);
    expect(result.files.last.added, greaterThan(0));
    expect(() => readStatement(other.name, other.bytes, formats), throwsA(isA<NotRecognised>()));
  });

  test('it can be about any time', () {
    for (final today in [Day(2027, 1, 1), Day(2028, 2, 29), Day(2031, 3, 31)]) {
      final demo = Demo(today: today, months: 5), ledger = Ledger.inMemory();
      demo.fill(ledger);
      expect(ledger.filesNotAddingUp, hasLength(1), reason: today.iso);
      expect(ledger.book.gaps, hasLength(1), reason: today.iso);
      expect(ledger.bankAccounts, hasLength(greaterThan(8)), reason: today.iso);
      ledger.close();
    }
  });
}
