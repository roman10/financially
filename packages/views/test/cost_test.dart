/// What a home cost, part by part.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/views.dart';

const home = 'Assets:Property:Kite-Lodge', later = 'Liabilities:Property:Kite-Lodge';

String bought(String cost, String lines) =>
    '''
2030-01-01 open Assets:Cash
2030-01-01 open $home
2030-01-01 open $later
  pays-for: $home
  not-due: TRUE
2030-01-01 commodity KITE-LODGE
  name: "Kite Lodge"
  type: "property"
2030-01-02 * "Bought from the plan"
  $home  1 KITE-LODGE$cost
$lines
''';

const parts =
    '''
  $later  -800000.00 SGD
    cost-part: "Price"
  $later  -18600.00 SGD
    cost-part: "Stamp duty"
  $later  -2500.00 SGD
    cost-part: "Legal fees"''';
const worth = '2030-04-01 price KITE-LODGE 810000 SGD\n';

void main() {
  final today = Day(2030, 4, 10);
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  void importText(String text) {
    final folder = Directory.systemTemp.createTempSync('cost');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.beancount')..writeAsStringSync(text);
    ledger.importBeancount(file.path);
  }

  CostShown? cost([String account = home]) =>
      CostQuery(account, today: today).answer(LedgerNow(ledger));
  List<String> named() => [for (final part in cost()!.parts) '${part.name} ${part.amount.number}'];

  test('has a line for each part, and compares with what it is worth', () {
    importText(bought(' {821100.00 SGD}', parts) + worth);
    expect(named(), ['Price 800,000.00', 'Stamp duty 18,600.00', 'Legal fees 2,500.00']);
    expect(cost()!.total.number, '821,100.00');
    expect(cost()!.worth!.number, '810,000.00');
    expect(cost()!.difference!.number, '−11,100.00');
    expect(cost(later), isNull);
    expect(cost('Assets:Cash'), isNull);
  });

  test('paying the duty takes it from what isn’t due yet, and isn’t spending', () {
    importText('''
${bought(' {821100.00 SGD}', parts)}
2030-01-20 * "Tax office"
  Assets:Cash  -18600.00 SGD
  $later
2030-01-21 * "Kopi"
  Assets:Cash  -10.00 SGD
  Expenses:Food
$worth''');
    final spending = SpendingQuery(
      month: Month(2030, 1),
      whose: const Everyone(),
      today: today,
    ).answer(LedgerNow(ledger));
    expect(spending.sorted.number, '10.00');
    final things = DebtsQuery(home, today: today).answer(LedgerNow(ledger))! as ThingShown;
    expect(things.notDue!.number, '802,500.00');
    final rows = TransactionsQuery(
      const TransactionFilter(account: later),
      today: today,
    ).answer(LedgerNow(ledger)).rows;
    expect([for (final row in rows) row.amount], contains('−821,100.00'));
  });

  test('has only the total if the parts aren’t all of it', () {
    importText(bought(' {821100.00 SGD}', parts.replaceFirst('    cost-part: "Price"\n', '')));
    expect(cost()!.parts, isEmpty);
    expect(cost()!.total.number, '821,100.00');
  });

  test('says nothing if nobody knows what it cost', () {
    importText(bought('', '  Equity:Opening  -1 KITE-LODGE') + worth);
    expect(cost(), isNull);
  });

  test('the parts go along when the ledger is exported', () {
    importText(bought(' {821100.00 SGD}', parts));
    expect(ledger.exportBeancount(), contains('cost-part: "Stamp duty"'));
  });
}
