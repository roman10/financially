/// The commands to answer what only a person can tell, on invented bank files.
library;

import 'dart:io';

import 'package:fin/fin.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const kestrel = 'Assets:Kestrel:1234', osprey = 'Assets:Osprey:9876';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('review_test');
    for (final bank in ['Kestrel', 'Osprey']) {
      File(p.join(dir.path, 'formats', '$bank.toml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
id = "xx.${bank.toLowerCase()}"
bank = "$bank"
account = "Assets:$bank"
currency = "SGD"
[match]
header = ["Date", "$bank", "Amount"]
[find]
account = 'Account:,(\\d+)'
[columns]
day = "Date"
text = "$bank"
amount = "Amount"
[read]
day = "%Y-%m-%d"
''');
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(int, String)> run(List<String> args) async {
    final out = StringBuffer(), ledger = p.join(dir.path, 'a.fin');
    final environment = {'FIN_FORMATS': p.join(dir.path, 'formats')};
    final code = await runFin(
      ['-l', ledger, ...args],
      out: out,
      err: out,
      environment: environment,
    );
    return (code, '$out');
  }

  /// Runs what a person would type, in which only the last word can have spaces.
  Future<String> fin(String command, [String? last]) async {
    final (code, said) = await run([...command.split(' '), ?last]);
    expect(code, 0, reason: said);
    return said;
  }

  Future<void> refused(String command, String reason, [String? last]) async {
    final (code, said) = await run([...command.split(' '), ?last]);
    expect(said, contains(reason));
    expect(said.trim().split('\n'), hasLength(1));
    expect(code, 2);
  }

  var files = 0;

  /// Imports a file from a bank with [rows] of a day, what it says and an amount.
  Future<void> import(String bank, String number, List<String> rows) async {
    final path = p.join(dir.path, '${files++}.csv');
    File(
      path,
    ).writeAsStringSync('Account:,$number\nDate,$bank,Amount\n${rows.map((r) => '$r\n').join()}');
    expect((await run(['import', path])).$2, contains('Added ${rows.length} row'));
  }

  Future<void> importKestrel(List<String> rows) => import('Kestrel', '700001234', rows);
  Future<void> importOsprey(List<String> rows) => import('Osprey', '55009876', rows);

  /// The command after [label] in what `fin review` said, without `fin`.
  String commandIn(String said, String label) =>
      RegExp('$label fin (.+)', multiLine: true).firstMatch(said)![1]!;

  /// Does what a change said takes it back.
  Future<void> takeBack(String said) => fin(commandIn(said, 'To take it back:'));

  test('rows alike are one question, and answering it leads to sure suggestions', () async {
    await importKestrel([
      for (var day = 10; day < 24; day++) '2026-03-$day,KOPI TIAM 812345$day,-4.50',
      '2026-03-30,BOOK SHOP,-20.00',
      '2026-03-31,KOPI TIAM 81234531,1.00',
      '2026-04-02,KOPI TIAM 81234502,-5.00',
    ]);
    final all = await fin('export');
    final said = await fin('review --in 2026-03');
    expect(said, startsWith('  16 entries to say what the money was for, in 3 questions\n'));
    expect(said, contains('2026-03-23  4.50 SGD from $kestrel  KOPI TIAM 81234523\n'));
    expect(said, contains('and 4 more like them\n'));
    expect(said, contains(RegExp(r'BOOK SHOP\n  What was it for\? fin category \w{4} <what for>')));

    final answer = commandIn(said, 'What were they for\\?');
    await refused(answer.replaceFirst(' <what for>', ''), 'no category called', 'food');
    final done = await fin(answer.replaceFirst(' <what for>', ''), 'Expenses:Food');
    expect(done, contains('Put 10 entries in Expenses:Food.\nExpenses:Food is new.\n'));
    expect(done, contains('5 more entries have a sure suggestion now.'));

    final next = await fin('review');
    expect(next, contains('5 entries with a sure suggestion. See them: fin review --sure.'));
    final sure = await fin('review --sure -n 2');
    expect(sure, contains('5.00 SGD from $kestrel  KOPI TIAM 81234502\n'));
    expect(sure, contains('  for Expenses:Food, as on 2026-03-23\n'));
    expect(sure, contains('Page 1 of 3. To see the next: fin review --sure -n 2 --page 2\n'));

    final march = await fin('accept --in 2026-03');
    expect(march, startsWith('Accepted 4 suggestions:\n  4  Expenses:Food\n'));
    final rest = await fin('accept');
    expect(rest, startsWith('Accepted 1 suggestion:\n'));
    expect(await fin('accept'), 'There is no sure suggestion to accept.\n');
    expect(await fin('balances food'), 'Expenses:Food  68.00  SGD\n');

    for (final change in [rest, march, done]) {
      await takeBack(change);
    }
    expect(await fin('export'), all);
  });

  test('a suggestion that isn’t sure waits for a yes or a no', () async {
    await importKestrel([
      '2026-03-02,KOPI TIAM,-4.50',
      '2026-03-03,KOPI TIAM JURONG,-4.50',
      '2026-03-04,CLINIC,-60.00',
      '2026-03-05,ACME PAYROLL,900.00',
    ]);
    final [clinic, kopi, pay] = [
      for (final text in ['CLINIC', 'KOPI TIAM JURONG', 'ACME PAYROLL'])
        RegExp('$text\n(?:  .*\n)?.*fin category (\\w+)').firstMatch(await fin('review'))![1]!,
    ];
    await refused('category $pay pay', 'such as Income:Salary');
    await refused('accept $clinic', 'Say what it was for: fin category $clinic <what for>');
    await fin('category $kopi Expenses:Food');
    final said = await fin('review');
    expect(said, contains('  Was it for Expenses:Food, like “KOPI TIAM JURONG” on 2026-03-03?\n'));
    expect(await fin('accept'), 'There is no sure suggestion to accept.\n');
    final yes = commandIn(said, 'Yes:');
    final other = RegExp(r'category (\w+) Expenses:Food').firstMatch(yes)![1]!;
    expect(await fin('accept $other'), startsWith('Accepted 1 suggestion:\n  1  Expenses:Food\n'));
    expect(await fin(yes), 'Already in Expenses:Food.\n');
    // The end of a name is enough, in any case, and what is there can be changed.
    expect(await fin('category $clinic FOOD'), startsWith('Put 1 entry in Expenses:Food.\nTo '));
    expect(await fin('category $clinic Food'), 'Already in Expenses:Food.\n');
    expect(await fin('category $clinic Expenses:Health'), contains('Expenses:Health is new.'));
    await refused('category $clinic heal', 'called “heal” yet, but there is Expenses:Health. To');
    expect(await fin('balances health'), 'Expenses:Health  60.00  SGD\n');
    // Entries can also be looked at by the end of their id.
    expect(await fin('show $clinic'), contains('Expenses:Health'));
  });

  test('money between accounts is matched, asked about, and kept apart again', () async {
    await importKestrel([
      '2026-03-02,TO 55009876,-100.00',
      '2026-03-10,MOVED,-70.00',
      '2026-03-31,SAVINGS,-30.00',
    ]);
    await importOsprey([
      '2026-03-02,INWARD,100.00',
      '2026-03-10,CREDIT,70.00',
      '2026-03-11,CREDIT,70.00',
      '2026-04-01,INWARD,30.00',
    ]);
    final said = await fin('review');
    expect(said, startsWith('  2 questions about money between your accounts\n'));
    expect(said, contains('MOVED\n  Did it go to one of these?\n    2026-03-10  70.00 SGD to'));
    expect(said, contains('SAVINGS\n  Did it go here?\n'));
    expect(await fin('review --in 2026-04'), startsWith('  1 question about money between'));

    final moved = said.substring(said.indexOf('MOVED'));
    final same = await fin(commandIn(moved, 'Yes:'));
    expect(same, startsWith('70.00 SGD moved from $kestrel to $osprey.\n'));
    expect(await fin(commandIn(moved, 'Yes:')), 'That was said already.\n');
    final apart = await fin(commandIn(said, 'No:'));
    expect(apart, startsWith('Kept apart: 2026-03-31  30.00 SGD from $kestrel  SAVINGS\n'));
    expect(await fin('review'), startsWith('  3 entries to say what the money was for\n'));

    // Only what nobody said is there to check.
    final matched = await fin('review --matched');
    expect(matched, startsWith('1 pair matched automatically:\n'));
    expect(matched, contains('  One names the number of the other account. If not: fin not-same'));
    final undone = await fin(commandIn(matched, 'If not:'));
    expect(await fin('review --matched'), 'Nothing was matched automatically.\n');
    await takeBack(undone);
    expect(await fin('review --matched'), matched);
  });

  test('nothing is said to count once while only a newer version can save that', () async {
    await importKestrel(['2026-03-02,KOPI TIAM,-4.50']);
    // Whatever that version works out counts as its own.
    Ledger.open(p.join(dir.path, 'a.fin'), derivation: (number: 3, rework: null))
      ..setBalance(kestrel, StatedBalance(Day(2026, 3, 1), Decimal.parse('100')), 'SGD')
      ..close();
    final added = await fin('add 4.50 --from 1234 --for Expenses:Food --on 2026-03-02');
    expect(added, isNot(contains('counts once')));
    expect(await fin('balances kestrel'), startsWith('$kestrel  91.00  SGD'));
  });

  test('what a person enters counts once, whether the bank shows it before or after', () async {
    await importKestrel(['2026-03-02,KOPI TIAM,-4.50', '2026-03-10,SUPER MART,-30.00']);
    final first = await fin(
      'add 4.50 --from 1234 --for Expenses:Food --on 2026-03-01',
      'Breakfast with Ann',
    );
    expect(
      first,
      startsWith(
        'Entered: 2026-03-01  4.50 SGD from $kestrel to Expenses:Food  Breakfast with Ann\n'
        'Expenses:Food is new.\n'
        'The bank shows it too, on 2026-03-02, so it counts once.\n'
        'To take it back: fin undo ',
      ),
    );
    expect(await fin('balances kestrel'), startsWith('$kestrel  -34.50  SGD'));
    final matched = await fin('review --matched');
    expect(matched, contains('SGD from $kestrel  KOPI TIAM\n2026-03-01'));
    expect(matched, contains('Breakfast with Ann (what you entered)\n  Only this fits what'));
    await takeBack(await fin(commandIn(matched, 'If not:')));

    // The amount isn't quite the bank's, so only a person can tell.
    final near = await fin('add 30.10 --from 1234 --for food --on 2026-03-10 Groceries');
    expect(near, contains('SGD from $kestrel to Expenses:Food  Groceries\n\nThe bank may show it'));
    expect(near, contains('  You entered it. Does the bank show it as this?\n'));
    expect(await fin('review'), contains('  1 question about what you entered yourself\n'));
    expect(
      await fin(commandIn(near, 'Yes:')),
      startsWith('What you entered and what the bank shows count as one now.\n'),
    );
    expect(await fin('balances kestrel'), startsWith('$kestrel  -34.50  SGD'));

    // Cash from the bank, which shows it later.
    await fin('add 50 SGD --from 1234 --to Assets:Cash --on 2026-03-15 Cash');
    await fin('add 1,000.00 --to cash --for Income:Gifts --on 2026-03-16');
    await importKestrel(['2026-03-16,ATM,-50.00']);
    expect(await fin('balances cash'), 'Assets:Cash  1050.00  SGD\n');
    expect(await fin('balances kestrel'), startsWith('$kestrel  -84.50  SGD'));
    expect(await fin('review'), 'Nothing to answer.\n');
    expect(await fin('check'), startsWith('No problems'));
  });

  test('a transfer that lost a fee is asked about, and then what the fee was for', () async {
    await importKestrel(['2026-03-02,SENT,-100.50']);
    await fin('add 100 --from 1234 --to $osprey --on 2026-03-02');
    await importOsprey(['2026-03-03,RECEIVED,100.00']);
    final said = await fin('review');
    expect(
      said,
      contains('Did it come from here?\n    2026-03-02  100.50 SGD from $kestrel  SENT\n'),
    );
    final same = await fin(commandIn(said, 'Yes:'));
    expect(same, startsWith('100.50 SGD moved from $kestrel to $osprey.\n0.50 SGD less arrived. '));
    final answer = commandIn(same, 'What was that for\\?');
    expect(
      await fin('review'),
      contains('0.50 SGD from $kestrel  SENT\n  What was it for? fin $answer'),
    );
    await fin(answer.replaceFirst(' <what for>', ''), 'Expenses:Fees');
    expect(await fin('review'), 'Nothing to answer.\n');
    expect(await fin('balances fees'), 'Expenses:Fees  0.50  SGD\n');
  });

  test('money changed into another currency is matched, or asked about', () async {
    File(p.join(dir.path, 'formats', 'Wren.toml')).writeAsStringSync('''
id = "xx.wren"
bank = "Wren"
account = "Assets:Wren"
[match]
header = ["Date", "Wren", "Amount", "Currency", "Id", "Became", "In"]
[columns]
day = "Date"
text = "Wren"
amount = "Amount"
currency = "Currency"
reference = "Id"
foreign_amount = "Became"
foreign_currency = "In"
[read]
day = "%Y-%m-%d"
''');
    final path = p.join(dir.path, 'wren.csv');
    File(path).writeAsStringSync('''
Date,Wren,Amount,Currency,Id,Became,In
2026-03-02,Changed,-50.00,SGD,FX-1,37.00,USD
2026-03-02,Changed,37.00,USD,FX-1,,
2026-03-02,Fee,-0.20,SGD,FX-1,,
2026-03-05,Holiday,-70.00,SGD,,,
2026-03-05,Holiday,51.80,USD,,,
2026-03-09,Lunch,-6.00,USD,,,
''');
    await run(['import', path]);
    final matched = await fin('review --matched');
    expect(matched, contains('The bank gave both the same reference. If not: fin not-same'));

    final said = await fin('review');
    expect(
      said,
      contains(
        '2026-03-05  70.00 SGD from Assets:Wren  Holiday\n  Was it changed into this?\n'
        '    2026-03-05  51.80 USD to Assets:Wren  Holiday\n',
      ),
    );
    final same = await fin(commandIn(said, 'Yes:'));
    expect(same, startsWith('70.00 SGD from Assets:Wren became 51.80 USD in Assets:Wren.\n'));
    expect(await fin('review'), isNot(contains('Holiday')));
    final exported = await fin('export');
    expect(exported, contains(RegExp(r'Assets:In-Transit +37\.00 USD @@ 50\.00 SGD')));
    expect(exported, contains(RegExp(r'Assets:In-Transit +51\.80 USD @@ 70\.00 SGD')));
    expect(await fin('balances'), isNot(contains('In-Transit')));
    await takeBack(same);
    expect(await fin('review'), said);
    expect(await fin('check'), startsWith('No problems'));
  });

  test('an investment can be kept apart too', () async {
    final path = p.join(dir.path, 'shares.beancount');
    File(path).writeAsStringSync('''
2020-01-01 open Assets:Broker
2020-01-01 open Assets:Cash
2026-03-02 * "Shares"
  Assets:Broker  1 ACME {5 SGD}
  Assets:Cash
''');
    await run(['import', path]);
    await fin('add 5 --from cash --for Expenses:Food --on 2026-03-02 Lunch');
    final [shares, lunch] = [
      for (final text in ['Shares', 'Lunch'])
        RegExp(r'^Id +(\w+)', multiLine: true).firstMatch(await fin('show', text))![1]!,
    ];
    expect(await fin('not-same $shares $lunch'), startsWith('Kept apart.\nTo take it back: '));
  });

  test('an id needs as much of its end as no other has', () async {
    String entry(String id) =>
        '2026-03-02 ! "$id"\n  fin-id: "01kjnxge007tp950fee95$id"\n'
        '  Assets:Cash  -1 SGD\n  Expenses:To-Review\n';
    final file = File(p.join(dir.path, 'a.beancount'))
      ..writeAsStringSync('${entry('9nd6y')}${entry('8nd6y')}${entry('0abcd')}');
    await run(['import', file.path]);
    final said = await fin('review');
    expect(said, contains(RegExp('fin category (8nd6y 9nd6y|9nd6y 8nd6y) ')));
    expect(said, contains('fin category abcd '));
    await refused('category nd6y Expenses:Food', '2 entries have an id that ends in “nd6y”');
    expect((await fin('show nd6y')).trim().split('\n'), hasLength(2));
    expect(await fin('category 9ND6Y Expenses:Food'), startsWith('Put 1 entry'));
  });

  test('bad input gets one sentence, and nothing changes', () async {
    await importKestrel(['2026-03-02,KOPI TIAM,-4.50', '2026-03-03,CLINIC,-60.00']);
    await importOsprey(['2026-03-05,INTEREST,1.00']);
    final before = await fin('export');
    final id = RegExp(r'fin category (\w+)').firstMatch(await fin('review'))![1]!;
    for (final (command, reason) in [
      ('review --in March', '“March” isn’t a month or a year'),
      ('review --in 2026-13', '“2026-13” isn’t a month or a year'),
      ('review --page 9', 'There is only 1 page.'),
      ('review -n none', '--number needs a whole number above zero, not “none”.'),
      ('review --sure --matched', 'Choose one'),
      ('category food', 'Give one or more ids'),
      ('category uuuu food', 'No entry has an id that ends in “uuuu”'),
      ('category $id food', 'There is no category called “food” yet.'),
      ('category $id Expenses:food', '“Expenses:food” can’t be the name of a category.'),
      ('category $id Expenses:To-Review', 'nobody has sorted out'),
      ('category $id 9876', 'The money is already in or out of'),
      ('accept uuuu', 'No entry has an id'),
      ('same $id', 'Give the ids of two entries.'),
      ('same $id $id', 'These are one entry.'),
      ('not-same $id', 'at least two'),
      ('not-same $id $id', 'These are one entry.'),
      ('add', 'Start with the amount'),
      ('add lots --from 1234 --for Expenses:Food', '“lots” isn’t an amount above zero.'),
      ('add 0 --from 1234 --for Expenses:Food', '“0” isn’t an amount above zero.'),
      ('add 5 --for Expenses:Food', 'Say which account the money left'),
      ('add 5 --from 1234', 'Say what it was for with --for, or name your other account with --to'),
      ('add 5 --from 1234 --to 9876 --for Expenses:Food', 'is still yours'),
      ('add 5 --from 1234 --to 1234', 'change one of them'),
      ('add 5 --from cash --for Expenses:Food', 'There is no account called “cash” yet.'),
      ('add 5 --from Assets:Cash --for Expenses:Food', 'Add the currency after the amount'),
      ('add 5 USD --from 1234 --for Expenses:Food', '$kestrel is in SGD'),
      ('add 5 --from 1234 --for Expenses:Food --on soon', '“soon” isn’t a date'),
    ]) {
      await refused(command, reason);
    }
    expect(await fin('export'), before);
  });
}
