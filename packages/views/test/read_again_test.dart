import 'dart:io';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/views.dart';

/// Files that a ledger holds are read once more after what reads them has changed. Here that is a
/// format of a person's own, which stands for those that come with the app.
void main() {
  late Directory folder;
  late Ledger ledger;
  late LedgerDesk desk;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('pursefolk-read-again');
    ledger = Ledger.inMemory();
    desk = LedgerDesk(ledger, folder: FormatsFolder(p.join(folder.path, 'formats')));
  });
  tearDown(() async {
    await desk.close();
    folder.deleteSync(recursive: true);
  });

  void format({String more = '', String text = 'Details', String amount = 'Amount'}) =>
      File(p.join(folder.path, 'formats', 'own.broker.toml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
id = "own.broker"
bank = "Broker"
account = "Assets:Broker"
currency = "USD"
[match]
header = ["Date", "Details", "Kind", "Units", "Price", "Amount"]
[columns]
day = "Date"
text = "$text"
amount = "$amount"
[read]
day = "%Y-%m-%d"
$more
''');

  Future<ImportReport> import() {
    final path = p.join(folder.path, 'broker.csv');
    File(path).writeAsStringSync('''
Date,Details,Kind,Units,Price,Amount
2030-01-05,LUNCH AT THE FAIR,CARD,,,-12.50
2030-01-07,SALARY,CREDIT,,,900.00
''');
    return desk.change(ImportFiles([path]));
  }

  Future<bool> readAgain() async {
    final (:fileIds, :reading) = await desk.ask(const FilesToCheckQuery());
    return desk.change(
      ReadAgain([
        for (final id in fileIds)
          if (await desk.ask(IsReadBetterQuery(id))) id,
      ], reading: reading),
    );
  }

  List<Transaction> rows() => [...ledger.entries.whereType<Transaction>()];
  Future<int> toCheck() async => (await desk.ask(const FilesToCheckQuery())).fileIds.length;

  test('what is read better takes the place of what was there, once, and can be undone', () async {
    format();
    await import();
    expect(await toCheck(), 1);
    expect(await readAgain(), isFalse, reason: 'it says the same');
    expect(await toCheck(), 0);

    final [lunch, _] = rows();
    ledger.categorise({lunch.id!: 'Expenses:Eating-Out'});
    final before = ledger.exportBeancount();

    format(text: 'Kind');
    expect(await toCheck(), 1);
    expect(await readAgain(), isTrue);
    final said = (await desk.ask(const RereadQuery()))!;
    expect(said.text, '1 file read again, because the app reads it better now');
    final [now, salary] = rows();
    expect(now.id, lunch.id);
    expect(now.postings.map((posting) => posting.account), contains('Expenses:Eating-Out'));
    expect(ledger.exportBeancount(), contains('CREDIT'));
    expect(ledger.exportBeancount(), isNot(contains('SALARY')));
    expect(salary.id, isNotNull);
    expect(await readAgain(), isFalse);

    await desk.change(TakeBack(said.batchId));
    expect(ledger.exportBeancount(), before);
    expect(await toCheck(), 0, reason: 'undoing it lasts');
  });

  test('money that was changed is matched once a format says what the text names', () async {
    String own(String more) =>
        '''
id = "own.exchange"
bank = "Exchange"
account = "Assets:Exchange"
[match]
header = ["Date", "Text", "Money", "In"]
[columns]
day = "Date"
text = "Text"
amount = "Money"
currency = "In"
[read]
day = "%Y-%m-%d"
$more
''';
    final file = File(p.join(folder.path, 'formats', 'own.exchange.toml'))
      ..createSync(recursive: true)
      ..writeAsStringSync(own(''));
    final csv = p.join(folder.path, 'exchange.csv');
    File(csv).writeAsStringSync('''
Date,Text,Money,In
2030-01-05,Conversion Buy SGD 130.00 1 USD = 1.300000 SGD,-100.00,USD
2030-01-05,Conversion Sell USD 100.00 1 USD = 1.300000 SGD,130.00,SGD
''');
    await desk.change(ImportFiles([csv]));
    expect((ledger.transfers.length, ledger.questions.length), (0, 2));

    file.writeAsStringSync(
      own(
        r"[foreign]"
        '\n'
        r"pattern = '^Conversion (?:Buy|Sell) ([A-Z]{3}) ([\d.]+)'",
      ),
    );
    expect(await readAgain(), isTrue);
    expect((ledger.transfers.length, ledger.questions.length), (1, 0));
  });

  test('what is read worse, or not at all, stays as it was', () async {
    format();
    await import();
    final before = ledger.exportBeancount();
    // The amounts aren't numbers there, so no row can be read.
    format(amount: 'Kind');
    expect(await toCheck(), 1);
    expect(await readAgain(), isFalse);
    expect(ledger.exportBeancount(), before);

    // As on another device, which has the person's own formats from the ledger alone.
    File(p.join(folder.path, 'formats', 'own.broker.toml')).deleteSync();
    expect(await toCheck(), 0);
    expect(await readAgain(), isFalse);
    expect(ledger.exportBeancount(), before);
  });

  test('a reading without any rows doesn’t take the place of one that has some', () async {
    format();
    await import();
    final before = ledger.exportBeancount();
    format(more: "[rows]\nskip = ['.']");
    expect(await toCheck(), 1);
    expect(await readAgain(), isFalse);
    expect(ledger.exportBeancount(), before);
  });

  test('a format of the app takes over from one that took dollars for the main currency', () async {
    const own = '''
id = "own.stripe"
bank = "Stripe"
account = "Assets:Stripe"
currency = "SGD"
[match]
header = [
  "id", "Type", "Source", "Amount", "Fee", "Net", "Currency", "Created (UTC)", "Available On (UTC)",
]
[columns]
day = "Created (UTC)"
text = "Source"
amount = "Amount"
[read]
day = "%Y-%m-%d %t"
''';
    File(p.join(folder.path, 'formats', 'own.stripe.toml'))
      ..createSync(recursive: true)
      ..writeAsStringSync(own);
    final csv = File('../importer/test/fixtures/stripe.balance.csv').readAsBytesSync();
    ledger.importStatements([
      readStatement('stripe.csv', csv, [Format.parse(own)]),
    ]);
    Set<String> currencies() => {for (final state in ledger.bankAccounts) state.currency};
    expect(rows(), hasLength(9));
    expect(currencies(), {'SGD'});

    expect(await readAgain(), isTrue);
    // Four of them have a fee, which is a row of its own.
    expect(rows(), hasLength(13));
    expect(currencies(), {'SGD', 'USD'});
    expect(
      {for (final state in ledger.bankAccounts) state.account.ledgerAccount},
      {'Assets:Stripe'},
    );
    expect(ledger.exportBeancount(), isNot(contains('ch_0')));
    expect(await readAgain(), isFalse);
  });

  test('a file that was taken back isn’t read again', () async {
    format();
    await desk.change(TakeBack((await import()).undo!));
    format(text: 'Kind');
    expect(await toCheck(), 0);
    expect(ledger.entries, isEmpty);
  });

  group('what is different in a file read again', () {
    String? row(RereadRow? row) =>
        row == null ? null : '${row.line} ${row.day.iso} ${row.text} ${row.money?.signed}';
    Future<List<(String?, String?)>> rowsOf(Reread said) async => [
      for (final (:before, :now) in said.files.single.rows) (row(before), row(now)),
    ];
    Future<Reread?> toSee() => desk.ask(const RereadQuery());

    test('is each row before and now, until somebody has seen it', () async {
      format();
      await import();
      expect(await toSee(), isNull);
      expect(await desk.ask(const HasRereadQuery()), isFalse);
      format(text: 'Kind');
      await readAgain();

      final said = (await toSee())!;
      expect(await desk.ask(const HasRereadQuery()), isTrue);
      expect(said.files.single.name, 'broker.csv');
      expect(said.files.single.isThere, isTrue);
      expect(await rowsOf(said), [
        (r'2 2030-01-05 LUNCH AT THE FAIR −US$12.50', r'2 2030-01-05 CARD −US$12.50'),
        (r'3 2030-01-07 SALARY +US$900.00', r'3 2030-01-07 CREDIT +US$900.00'),
      ]);

      // Not changes to the ledger, so there is nothing to take back or to send to other devices.
      final length = ledger.changes.length;
      await desk.change(DismissReread(said.batchId));
      expect(await toSee(), isNull);
      expect(await desk.ask(const HasRereadQuery()), isFalse);
      expect(ledger.changes.length, length);
      expect(ledger.exportBeancount(), contains('CREDIT'));
    });

    test('has rows that are gone and new, and leaves out those that say the same', () async {
      format(more: "[rows]\nskip = ['LUNCH']");
      await import();
      format(more: "[rows]\nskip = ['SALARY']");
      expect(await readAgain(), isTrue);
      expect(await rowsOf((await toSee())!), [
        (null, r'2 2030-01-05 LUNCH AT THE FAIR −US$12.50'),
        (r'3 2030-01-07 SALARY +US$900.00', null),
      ]);

      format();
      expect(await readAgain(), isTrue);
      // The newest, and then the one before it.
      final said = (await toSee())!;
      expect(await rowsOf(said), [(null, r'3 2030-01-07 SALARY +US$900.00')]);
      await desk.change(DismissReread(said.batchId));
      expect((await toSee())!.files.single.rows, hasLength(2));
    });

    test('goes when it is taken back, and is there again when that is', () async {
      format();
      await import();
      format(text: 'Kind');
      await readAgain();
      final said = (await toSee())!;
      final undo = await desk.change(TakeBack(said.batchId));
      expect(await toSee(), isNull);
      await desk.change(TakeBack(undo.undo!));
      expect((await toSee())?.batchId, said.batchId);
    });
  });
}
