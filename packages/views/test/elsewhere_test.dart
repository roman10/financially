import 'dart:convert';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/src/overview/held.dart' show Wealth;
import 'package:views/src/reports/flows.dart';
import 'package:views/views.dart';

/// Money in accounts of the person's own that no file is about.
void main() {
  late Ledger own;
  setUp(() => own = Ledger.inMemory());
  tearDown(() => own.close());
  LedgerNow now() => LedgerNow(own);
  Decimal d(String text) => Decimal.parse(text);

  void import(String bank, List<(int day, String amount, String text, bool isOwn)> rows) =>
      own.importStatements([
        StatementFile(
          name: '$bank.csv',
          bytes: utf8.encode('$bank $rows'),
          format: 'test',
          statements: [
            Statement(
              account: BankAccount(bank: bank, number: '', ledgerAccount: 'Assets:$bank'),
              currency: 'SGD',
              proof: Proof.unproven,
              stated: [StatedBalance(Day(2030, 3, 1), d('10.00'))],
              rows: [
                for (final (i, (day, amount, text, isOwn)) in rows.indexed)
                  StatementRow(
                    line: i + 2,
                    day: Day(2030, 3, day),
                    amount: d(amount),
                    text: text,
                    isOwnMoney: isOwn,
                  ),
              ],
            ),
          ],
        ),
      ]);
  void keep(String bank) => own.local.put('not-in', {
    bank: {'name': '$bank.pdf', 'why': 'unread', 'bank': bank, 'before': 0},
  });
  AskedFor asked() => const ReviewQuery(null).answer(now()).asked.whereType<AskedFor>().first;
  Purposes purposes() => const ReviewQuery(null).answer(now()).purposes;
  List<String> choices(String typed, {bool wantsAccount = false}) => [
    for (final purpose in purposes().matching(typed, isOut: true, wantsAccount: wantsAccount))
      purpose.choice,
  ];

  test('what a service paid out is neither spent, nor in the net worth', () {
    import('Osprey', [
      (2, '90.00', 'Card payment', false),
      (4, '-80.00', 'Payout', true),
      (5, '-30.00', 'Payout', true),
      (6, '30.00', 'Payout that failed', true),
    ]);
    final flows = Flows.of(now(), const Everyone());
    final sums = flows.sumsIn(Month(2030, 3));
    expect((sums.cameIn, sums.wentOut), (d('90.00'), Decimal.zero));
    expect(flows.other(OtherChange.notCounted, Month(2030, 3)), d('-80.00'));
    final worth = Wealth(now(), [Month(2030, 3)]).totalAt(0);
    expect(worth.amount, d('20.00'));
    final names = now().names;
    expect(names.of(elsewhere), 'Your own bank');
    final rows = [
      for (final group in OverviewQuery(today: Day(2030, 3, 31)).answer(now())!.groups)
        ...group.rows,
    ];
    final row = rows.singleWhere((row) => row.account == elsewhere);
    expect((row.worth, row.problem, row.note), (null, '', 'no file from there yet'));
    expect(names.of(elsewhereAt('Standard Chartered')!), 'Standard Chartered');
  });

  test('a bank whose files aren’t in yet can be chosen by its name', () {
    import('Kestrel', [(4, '-25.00', 'TRANSFER 881', false), (9, '-7.00', 'TRANSFER 881', false)]);
    keep('Wise');
    expect([for (final purpose in purposes().accounts) purpose.name], ['Kestrel', 'Cash', 'Wise']);

    final wise = purposes().accounts.last;
    expect(wise.isOwnAccount, isTrue);
    final said = FileAnswers([FiledAs.of(asked(), wise)]).make(now(), (_) {});
    expect(said.text, '2 transactions filed under Wise');
    expect(own.questions, isEmpty);
    expect([for (final purpose in purposes().accounts) purpose.name], ['Kestrel', 'Cash', 'Wise']);
    expect(Flows.of(now(), const Everyone()).sumsIn(Month(2030, 3)).wentOut, Decimal.zero);

    // Its file has only one of them.
    import('Wise', [(5, '25.00', 'Received', false)]);
    expect(own.transfers.single.reason, MatchReason.written);
    expect(now().names.of(elsewhereAt('Wise')!), 'Wise without a file');
  });

  test('any other bank is found by typing', () {
    import('Kestrel', [(4, '-25.00', 'TRANSFER 881', false)]);
    expect(choices('Mayb'), ['My account: Maybank', 'New: Mayb']);
    expect(choices('maybank'), ['My account: Maybank', 'New: Maybank']);
    expect(choices('Heron'), ['New: Heron']);
    expect(choices('Heron', wantsAccount: true), ['My account: Heron', 'New: Heron']);
    expect(choices('Kestrel', wantsAccount: true), ['Kestrel']);
    expect(choices('?', wantsAccount: true), isEmpty);
  });
}
