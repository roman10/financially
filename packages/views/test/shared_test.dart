import 'dart:convert';
import 'dart:io';

import 'package:importer/importer.dart' show builtInFormats, readStatement;
import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

void main() {
  Money money(String amount, [String currency = 'SGD']) => Money(Decimal.parse(amount), currency);

  test('money is written as people write it, and no digit is lost', () {
    expect(money('1234.5').text, r'S$1,234.50');
    expect(money('-1234567.891').text, r'−S$1,234,567.891');
    expect(money('0').signed, r'S$0.00');
    expect(money('12').signed, r'+S$12.00');
    expect(money('-12').signedNumber, '−12.00');
    expect(money('138000.00', 'JPY').text, '¥138,000');
    expect(money('12', 'CHF').text, 'CHF\u00a012.00');
    expect(money('1500', 'SGX-Z74').text, '1,500\u00a0SGX-Z74');
    expect(money('999999.50').whole, r'S$1,000,000');
    expect(money('-597857.19').parts, (r'−S$', '597,857', '.19'));
    expect(money('12.50'), money('12.5'));
  });

  test('days and months', () {
    final day = Day(2030, 11, 3), today = Day(2030, 12, 1);
    expect((day.short, day.long, day.full), ('3 Nov', '3 November', '3 Nov 2030'));
    expect((day.near(today), Day(2029, 12, 31).near(today)), ('3 Nov', '31 Dec 2029'));
    expect(day.month.near(today), 'November');
    expect(Month(2030, 1).near(Day(2031, 1, 1)), 'January 2030');
    expect((Month(2030, 11) + 2, Month(2030, 1) + -14), (Month(2031, 1), Month(2028, 11)));
    expect((Month(2028, 2).first, Month(2028, 2).last), (Day(2028, 2, 1), Day(2028, 2, 29)));
  });

  group('names', () {
    Names of(Iterable<String> accounts) {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.save('Opened', [for (final a in accounts) Open(Head(Day(2030, 1, 1)), a)]);
      return Names.of(ledger);
    }

    test('are words', () {
      final names = of(['Expenses:Home:Other', 'Expenses:Food:Other', 'Assets:Broker:Cash']);
      expect(names.of('Expenses:Food:EatingOut'), 'Eating out');
      expect(names.of('Expenses:Eating-Out'), 'Eating out');
      expect(names.of('Expenses:Bus-MRT'), 'Bus MRT');
      expect(names.of('Income:To-Review'), 'Not sorted yet');
      expect(names.of('Assets:Broker:Cash'), 'Broker cash');
      expect(names.of('Expenses:Home:Other'), 'Home, other');
      expect(names.of('Expenses:Food:Other'), 'Food, other');
      final categories = [for (final c in names.categories) c.name];
      expect(categories, containsAll(['Tax', 'Fees', 'Dividends']));
      expect(categories, isNot(contains('Not sorted yet')));
    });

    test('lead back to an account', () {
      final names = of(['Expenses:Food:Lunch']);
      expect(names.accountFor('lunch '), 'Expenses:Food:Lunch');
      expect(names.accountFor('eating out'), 'Expenses:Eating-Out');
      expect(names.accountFor('Kids’ school'), 'Expenses:Kids-School');
      expect(names.accountFor('Gifts', isIncome: true), 'Income:Gifts');
      expect(names.accountFor(' ?'), isNull);
    });
  });

  test(
    'bank accounts have their bank and the end of their number, or the name a person gave',
    () async {
      final ledger = Ledger.inMemory(), desk = LedgerDesk(ledger);
      addTearDown(desk.close);
      Demo().fill(ledger);
      Names names() => Names.of(ledger);
      expect(names().of('Assets:DBS:2225'), 'DBS •••• 2225');
      expect(names().of('Liabilities:UOB:Card:4417'), 'UOB card •••• 4417');
      expect(names().of('Assets:Wise'), 'Wise');
      expect(names().of('Assets:UOB:3334'), 'UOB One');

      final said = await desk.change(const RenameAccount('Assets:DBS:2225', '  Mum & me '));
      expect(said.text, 'Renamed to Mum & me');
      expect(names().of('Assets:DBS:2225'), 'Mum & me');
      ledger.settle();
      expect(names().of('Assets:DBS:2225'), 'Mum & me');
      await expectLater(
        desk.change(const RenameAccount('Assets:Wise', 'Mum & me')),
        throwsA(isA<LedgerTrouble>()),
      );

      final back = await desk.change(TakeBack(said.undo!));
      expect(names().of('Assets:DBS:2225'), 'DBS •••• 2225');
      await desk.change(TakeBack(back.undo!));
      expect(names().of('Assets:DBS:2225'), 'Mum & me');
      await desk.change(const RenameAccount('Assets:DBS:2225', ''));
      expect(names().of('Assets:DBS:2225'), 'DBS •••• 2225');
    },
  );

  test('an account belongs to the people somebody said, however their names are written', () async {
    final ledger = Ledger.inMemory(), desk = LedgerDesk(ledger);
    addTearDown(desk.close);
    // An earlier file comes later, which opens the accounts on an earlier day.
    final formats = builtInFormats();
    final files = [for (final file in Demo().files) readStatement(file.name, file.bytes, formats)];
    ledger.importStatements(files.sublist(30));
    ledger.settle();
    const dbs = 'Assets:DBS:2225', uob = 'Assets:UOB:3334';
    Future<AccountOwners?> of(String account) => desk.ask(OwnersQuery(account));
    void expectOwners(AccountOwners? shown, List<String> owners, List<String> everyone) {
      expect(shown!.owners, owners);
      expect(shown.everyone, everyone);
    }

    expectOwners(await of(dbs), [], []);
    await desk.change(const RenameAccount(dbs, 'Ours'));
    final said = await desk.change(const SetOwners(dbs, ['Mei', ' Adrian ,mei', '']));
    expect(said.text, 'Ours belongs to Adrian and Mei');
    await desk.change(const SetOwners(uob, ['THEO, MEI']));
    expectOwners(await of(uob), ['Mei', 'THEO'], ['Adrian', 'Mei', 'THEO']);

    // It stays with the account, beside its name.
    ledger.importStatements(files.sublist(0, 30));
    ledger.settle();
    expectOwners(await of(dbs), ['Adrian', 'Mei'], ['Adrian', 'Mei', 'THEO']);
    expect(Names.of(ledger).of(dbs), 'Ours');
    final again = Ledger.inMemory();
    addTearDown(again.close);
    final folder = Directory.systemTemp.createTempSync('owners');
    addTearDown(() => folder.deleteSync(recursive: true));
    final export = File('${folder.path}/all.beancount')
      ..writeAsStringSync(ledger.exportBeancount());
    again.importBeancount(export.path);
    expect(OwnersQuery(dbs).answer(LedgerNow(again))!.owners, ['Adrian', 'Mei']);

    final none = await desk.change(const SetOwners(dbs, []));
    expect(none.text, 'Ours has no owner now');
    expectOwners(await of(dbs), [], ['Mei', 'THEO']);
    await desk.change(TakeBack(none.undo!));
    expectOwners(await of(dbs), ['Adrian', 'Mei'], ['Adrian', 'Mei', 'THEO']);

    for (final account in ['Expenses:Groceries', inTransit, 'Assets:Nowhere']) {
      expect(await of(account), isNull);
      await expectLater(
        desk.change(SetOwners(account, const ['Mei'])),
        throwsA(isA<LedgerTrouble>()),
      );
    }
  });

  test('a bank’s own names for its accounts stay as they are, without a number that all share', () {
    Names of(Iterable<(String, String)> accounts) {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      ledger.importStatements([
        for (final (at, number) in accounts)
          StatementFile(
            name: '$number.pdf',
            bytes: utf8.encode('$at $number'),
            format: 'sg.example',
            statements: [
              Statement(
                account: BankAccount(bank: at.split(':')[1], number: number, ledgerAccount: at),
                currency: 'SGD',
                rows: [
                  StatementRow(
                    line: 1,
                    day: Day(2030, 1, 7),
                    amount: Decimal.parse('5'),
                    text: 'INTEREST',
                  ),
                ],
                proof: Proof.noBalance,
              ),
            ],
          ),
      ]);
      return Names.of(ledger);
    }

    const first = [
      ('Assets:CPF:Ordinary', 'OrdinaryS0000000X'),
      ('Assets:CPF:MediSave', 'MediSaveS0000000X'),
      ('Assets:StashAway:Simple-Plus', '20001'),
      ('Assets:StashAway:Income-Investing', '20002'),
      ('Assets:DBS:SRS', '4444'),
      ('Liabilities:HSBC:Loan', '5555'),
    ];
    final names = of(first);
    const shown = {
      'Assets:CPF:Ordinary:000X': 'CPF Ordinary',
      'Assets:CPF:MediSave:000X': 'CPF MediSave',
      'Assets:StashAway:Simple-Plus:0001': 'StashAway Simple Plus •••• 0001',
      'Assets:StashAway:Income-Investing:0002': 'StashAway Income Investing •••• 0002',
      'Assets:DBS:SRS:4444': 'DBS SRS •••• 4444',
      'Liabilities:HSBC:Loan:5555': 'HSBC loan •••• 5555',
    };
    expect({for (final account in shown.keys) account: names.of(account)}, shown);
    // With somebody else's beside them, the number says whose it is.
    final both = of([...first, ('Assets:CPF:MediSave', 'MediSaveS0000001Y')]);
    expect(both.of('Assets:CPF:Ordinary:000X'), 'CPF Ordinary •••• 000X');
    expect(both.of('Assets:CPF:MediSave:001Y'), 'CPF MediSave •••• 001Y');
  });

  test('a change is called what people call its accounts and days', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    Demo().fill(ledger);
    String said(String label) => labelInWords(label, () => Names.of(ledger));
    expect(
      said('Set the balance of Liabilities:UOB:Card:4417 on 2030-11-03'),
      'Set the balance of UOB card •••• 4417 on 3 Nov 2030',
    );
    expect(
      said('Renamed Expenses:Eating-Out to Expenses:Food:Lunch'),
      'Renamed Eating out to Lunch',
    );
    for (final plain in [
      'Imported 2030-11-03.csv',
      'Add “Assets: a book”',
      'Sorted 3 transactions',
    ]) {
      expect(said(plain), plain);
      labelInWords(plain, () => fail('Nothing has to be worked out for “$plain”.'));
    }
  });

  test('the last change is the newest by a person that still counts', () async {
    final ledger = Ledger.inMemory(), desk = LedgerDesk(ledger);
    addTearDown(desk.close);
    Future<String?> last() async => (await desk.ask(const ShellQuery())).lastChange?.label;
    expect(await last(), isNull);
    expect((await desk.ask(const ShellQuery())).isEmpty, isTrue);
    for (final name in ['A', 'B']) {
      ledger.save(name, [Open(Head(Day(2030, 1, 1)), 'Assets:$name')]);
    }
    expect(await last(), 'B');
    final undone = await desk.change(TakeBack(lastChange(ledger)!.batchId));
    expect(undone.text, 'Took back “B”');
    expect(await last(), 'A');
    await desk.change(TakeBack(undone.undo!));
    expect(await last(), 'B');
  });

  test('the last change is found however much was undone since', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    for (var i = 0; i < 40; i++) {
      ledger.save('$i', [Open(Head(Day(2030, 1, 1)), 'Assets:A$i')]);
    }
    for (var i = 39; i > 0; i--) {
      ledger.undo(lastChange(ledger)!.batchId);
    }
    expect(lastChange(ledger)?.label, '0');
    ledger.undo(lastChange(ledger)!.batchId);
    expect(lastChange(ledger), isNull);
  });

  test('a recovery key is found in what a person pastes, and mistakes are noticed', () {
    final key = LedgerKey.random();
    expect(key, matches(RegExp(r'^([0-9A-Z]{4}-){6}[0-9A-Z]{4}$')));
    expect(LedgerKey.random(), isNot(key));
    expect(LedgerKey.find('Keep this safe with your will\n\n  $key\n\nMade today'), key);
    expect(LedgerKey.find(key.toLowerCase().replaceAll('-', ' ')), key);
    expect(LedgerKey.find(key.replaceAll('-', '').replaceAll('0', 'O')), key);
    expect(LedgerKey.find(''), isNull);
    for (var i = 0; i < key.length; i++) {
      if (key[i] == '-') continue;
      final other = key[i] == 'A' ? 'B' : 'A';
      expect(LedgerKey.find(key.replaceRange(i, i + 1, other)), isNull);
    }
  });
}
