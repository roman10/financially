import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const small = '''
option "title" "Mina's money"
option "operating_currency" "SGD"

2026-01-01 open Assets:Bank:Kestrel SGD
2026-01-01 open Assets:Broker
2026-01-01 open Expenses:Food
2026-01-01 open Equity:Opening

2026-01-01 * "Opening balance"
  Assets:Bank:Kestrel  1000.00 SGD
  Equity:Opening

; Lunch with Noor
2026-01-05 * "Tiffin Corner" "Lunch" #work
  Expenses:Food  12.50 SGD
  Assets:Bank:Kestrel

2026-01-06 * "Buy fund"
  Assets:Broker  10 LION {20.00 SGD}
  Assets:Bank:Kestrel

2026-01-07 price LION 21.00 SGD
2026-01-08 balance Assets:Bank:Kestrel 787.50 SGD
2026-01-09 frobnicate Assets:Broker "from the future"
''';

void main() {
  late Directory dir;
  late Ledger ledger;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ledger_test');
    ledger = Ledger.inMemory();
  });
  tearDown(() {
    ledger.close();
    dir.deleteSync(recursive: true);
  });

  String file(String text, [String name = 'main.beancount']) =>
      (File(p.join(dir.path, name))..writeAsStringSync(text)).path;

  Transaction lunch(Ledger l) =>
      l.entries.whereType<Transaction>().singleWhere((t) => t.payee == 'Tiffin Corner');

  test('imports, works out balances and keeps what it cannot read', () {
    final r = ledger.importBeancount(file(small));
    expect(r.added, 10);
    expect(r.problems, hasLength(1));
    expect(ledger.book.balances()['Assets:Bank:Kestrel']!['SGD'], Decimal.parse('787.50'));
    expect(ledger.entries.whereType<Raw>().single.text, contains('frobnicate'));
    expect(
      ledger.exportBeancount(),
      contains('2026-01-09 frobnicate Assets:Broker "from the future"'),
    );
  });

  for (final ids in [true, false]) {
    test('export, import, export gives the same file ${ids ? 'with' : 'without'} ids', () {
      ledger.importBeancount(file(small));
      final first = ledger.exportBeancount(ids: ids);
      final other = Ledger.inMemory();
      addTearDown(other.close);
      other.importBeancount(file(first, 'export.beancount'));
      expect(other.exportBeancount(ids: ids), first);
    });

    test('its own export ${ids ? 'with' : 'without'} ids adds nothing', () {
      ledger.importBeancount(file(small));
      final before = ledger.changes.log().length;
      final r = ledger.importBeancount(file(ledger.exportBeancount(ids: ids), 'export.beancount'));
      expect((r.batch, r.added, r.changed, r.alreadyThere), (null, 0, 0, 10));
      expect(ledger.changes.log(), hasLength(before));
    });
  }

  test('spaces at the end of comments don’t make its own export look edited', () {
    final spaced = small
        .replaceFirst('; Lunch with Noor', '  ; Lunch with Noor  ')
        .replaceFirst('#work', '#work ; tip included  ')
        .replaceFirst('12.50 SGD', '12.50 SGD ; two sets \t');
    ledger.importBeancount(file(spaced));
    expect(ledger.exportBeancount(), contains('; two sets\n'));
    final r = ledger.importBeancount(file(ledger.exportBeancount(), 'export.beancount'));
    expect((r.batch, r.changed), (null, 0));
  });

  test('importing the same file again adds nothing, even after an edit here', () {
    final path = file(small);
    ledger.importBeancount(path);
    ledger.delete('Deleted lunch', [lunch(ledger).id!]);
    expect(ledger.importBeancount(path).batch, isNull);
    expect(ledger.entries, hasLength(9));
  });

  test('importing the same file again doesn’t bring old settings back', () {
    file(small);
    final path = '${dir.path}/./main.beancount';
    ledger.importBeancount(path);
    ledger.importBeancount(file('option "title" "Household"\n', 'title.beancount'));
    expect(ledger.importBeancount(path).batch, isNull);
    expect(ledger.settings.whereType<Option>().map((o) => o.value), contains('Household'));
    expect(ledger.settings, hasLength(2));
  });

  test('an edited export updates only what was edited', () {
    ledger.importBeancount(file(small));
    final id = lunch(ledger).id!;
    final edited = ledger.exportBeancount().replaceFirst('"Lunch"', '"Lunch with Noor"');
    final r = ledger.importBeancount(file(edited, 'edited.beancount'));
    expect((r.added, r.changed), (0, 1));
    expect(lunch(ledger).narration, 'Lunch with Noor');
    expect(lunch(ledger).id, id);
    final patch = r.batch!.changes.singleWhere((c) => c.kind == 'entry').patch;
    expect(patch.keys, ['narration']);
  });

  test('a copy made in an export without its id is a new entry', () {
    ledger.importBeancount(file(small));
    final text = ledger.exportBeancount();
    final copy = printEntry(lunch(ledger), ids: false);
    final r = ledger.importBeancount(file('$text\n$copy\n', 'copied.beancount'));
    expect((r.added, r.changed), (1, 0));
  });

  test('two identical entries in one file are both kept', () {
    const coffee = '\n2026-02-01 * "Coffee"\n  Expenses:Food  5 SGD\n  Assets:Bank:Kestrel\n';
    expect(ledger.importBeancount(file('$small$coffee$coffee')).added, 12);
    expect(ledger.importBeancount(file('$small$coffee$coffee$coffee')).added, 1);
  });

  test('undo takes a whole import back, and undoing that brings it back', () {
    final path = file(small);
    final batch = ledger.importBeancount(path).batch!;
    final text = ledger.exportBeancount();
    final undo = ledger.undo(batch.id);
    expect(undo.skipped, isEmpty);
    expect(ledger.entries, isEmpty);
    expect(ledger.settings, isEmpty);
    ledger.undo(undo.batch!.id);
    expect(ledger.exportBeancount(), text);
  });

  test('undoing an import leaves an entry that was edited since, whole', () {
    final batch = ledger.importBeancount(file(small)).batch!;
    final t = lunch(ledger);
    ledger.save('Tagged lunch', [
      Transaction(
        Head(t.day, id: t.id, tags: ['work', 'noor']),
        payee: t.payee,
        narration: t.narration,
        postings: t.postings,
      ),
    ]);
    final text = printEntry(lunch(ledger));
    final skipped = ledger.undo(batch.id).skipped;
    expect({for (final (_, id, _) in skipped) id}, {t.id});
    expect(printEntry(ledger.entries.single), text);
  });

  test('an edit that arrives before the entry itself waits for it', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    final add = ledger.importBeancount(file(small)).batch!;
    final t = lunch(ledger);
    final edit = ledger.save('Edited lunch', [
      Transaction(t.head, payee: t.payee, narration: 'Brunch', postings: t.postings),
    ])!;
    other.receive([edit]);
    expect(other.entries, isEmpty);
    other.receive([add]);
    expect(other.exportBeancount(), ledger.exportBeancount());
  });

  test('a file can be imported again after its import was undone', () {
    final path = file(small);
    ledger.undo(ledger.importBeancount(path).batch!.id);
    expect(ledger.importBeancount(path).added, 10);
  });

  test('evidence points at the line and the file is kept', () {
    ledger.importBeancount(file(small));
    final e = ledger.evidenceFor(lunch(ledger).id!).single;
    expect(e.fileName, 'main.beancount');
    final line = e.place['line'] as int;
    expect(small.split('\n')[line - 1], startsWith('2026-01-05'));
    expect(String.fromCharCodes(ledger.fileBytes(e.fileId)!), small);
  });

  test('renaming an account changes every entry with one small change', () {
    ledger.importBeancount(file(small));
    final batch = ledger.renameAccount('Assets:Bank', 'Assets:Banks')!;
    expect(batch.changes, hasLength(1));
    expect(ledger.book.balances().keys, contains('Assets:Banks:Kestrel'));
    expect(ledger.exportBeancount(), isNot(contains('Assets:Bank:')));
    ledger.undo(batch.id);
    expect(ledger.book.balances().keys, contains('Assets:Bank:Kestrel'));
    expect(() => ledger.renameAccount('Expenses:Food', 'Assets:Broker'), throwsArgumentError);
  });

  test('a new account can take the old name of a renamed one', () {
    ledger.importBeancount(file(small));
    ledger.renameAccount('Expenses:Food', 'Expenses:Eating');
    ledger.save('Added', [
      Open(Head(Day(2026, 3, 1)), 'Expenses:Food'),
      Transaction(
        Head(Day(2026, 3, 1)),
        narration: 'Groceries',
        postings: [
          Posting('Expenses:Food', number: Decimal.parse('30.00'), currency: 'SGD'),
          const Posting('Assets:Bank:Kestrel'),
        ],
      ),
    ]);
    final balances = ledger.book.balances();
    expect(balances['Expenses:Eating']!['SGD'], Decimal.parse('12.50'));
    expect(balances['Expenses:Food']!['SGD'], Decimal.parse('30.00'));
  });

  test('two devices end up with the same ledger', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger.importBeancount(file(small));
    other.receive(ledger.changes.since(other.changes.known));
    ledger.renameAccount('Expenses:Food', 'Expenses:Eating');
    final t = lunch(other);
    other.save('Edited lunch', [
      Transaction(t.head, flag: t.flag, payee: t.payee, narration: 'Brunch', postings: t.postings),
    ]);
    ledger.receive(other.changes.since(ledger.changes.known));
    other.receive(ledger.changes.since(other.changes.known));
    expect(ledger.exportBeancount(), other.exportBeancount());
    expect(lunch(ledger).narration, 'Brunch');
    expect(lunch(ledger).postings.first.account, 'Expenses:Eating');
  });

  /// Gives each of two ledgers what only the other has.
  void sync(Ledger a, Ledger b) {
    b.receive(a.changes.since(b.changes.known));
    a.receive(b.changes.since(a.changes.known));
  }

  void expectOwnExportAddsNothing(Ledger l) {
    for (final ids in [true, false]) {
      final r = l.importBeancount(file(l.exportBeancount(ids: ids), 'own.beancount'));
      expect((r.batch, r.added, r.changed), (null, 0, 0), reason: 'ids: $ids');
    }
  }

  test('devices that share a ledger give it the same id, and other ledgers have another', () {
    final phone = Ledger.inMemory(), other = Ledger.inMemory();
    addTearDown(phone.close);
    addTearDown(other.close);
    expect(ledger.id, isNull);
    ledger.importBeancount(file(small));
    final id = ledger.id;
    sync(ledger, phone);
    phone.renameAccount('Expenses:Food', 'Expenses:Eating');
    sync(ledger, phone);
    expect([id, ledger.id, phone.id], everyElement(isNotNull));
    expect((ledger.id, phone.id), (id, id));
    other.importBeancount(file(small));
    expect(other.id, isNot(id));
  });

  test('another device can read every kind of entry', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger
      ..importBeancount('test/fixtures/torture.beancount')
      ..importBeancount(file(small));
    expect({for (final entry in ledger.entries) entry.kind}, Entry.kinds);
    sync(ledger, other);
    expect(other.exportBeancount(), ledger.exportBeancount());
  });

  test('changes that only a newer version knows are refused, and nothing is saved', () {
    final add = ledger.importBeancount(file(small)).batch!;
    final text = ledger.exportBeancount(), seen = ledger.changes.log().length;
    final json = add.toJson();
    for (final newer in [
      const Change('entry', 'x', {'type': 'loan', 'day': '2026-03-06'}),
      const Change('budget', 'food', {'limit': '5'}),
    ]) {
      final batch = Batch.fromJson({
        ...json,
        'id': IdMaker().next(),
        'device': 'newer',
        'stamp': '${add.stamp.substring(0, 23)}newer',
      });
      batch.changes.add(newer);
      expect(() => ledger.receive([batch]), throwsA(isA<NewerVersionException>()));
    }
    expect(ledger.exportBeancount(), text);
    expect(ledger.changes.log(), hasLength(seen));
  });

  test('an entry two devices turn into different kinds can still be read', () {
    final other = Ledger.inMemory(), late = Ledger.inMemory();
    addTearDown(other.close);
    addTearDown(late.close);
    ledger.importBeancount(file('2026-01-09 note Assets:Broker "Call them"\n'));
    sync(ledger, other);
    final head = ledger.entries.single.head;
    ledger.save('Price', [Price(head, 'LION', Decimal.parse('21'), 'SGD')]);
    // The account stays as it was, so this change doesn't mention it, but the other clears it.
    other.save('Balance', [Balance(head, 'Assets:Broker', Decimal.parse('5'), 'LION')]);
    sync(ledger, other);
    expect(ledger.entries, hasLength(1));
    expect(ledger.exportBeancount(), other.exportBeancount());
    expectOwnExportAddsNothing(ledger);

    final [balance, price, add] = ledger.changes.log();
    late.receive([price]);
    late.receive([balance]);
    expect(late.entries, isEmpty);
    late.receive([add]);
    expect(late.exportBeancount(), ledger.exportBeancount());
  });

  test('text that can’t be read stays on the day written in it', () {
    ledger.importBeancount(file(small));
    final raw = ledger.entries.whereType<Raw>().single;
    final edit = ledger.save('Fixed', [Event(raw.head, 'frob', 'Broker')])!;
    ledger.save('Moved', [Event(Head(Day(2026, 1, 2), id: raw.id), 'frob', 'Broker')]);
    ledger.undo(edit.id);
    expect(ledger.entries.whereType<Raw>().single.day, raw.day);
  });

  test('an edit isn’t undone before the entry itself has arrived', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    final add = ledger.importBeancount(file(small)).batch!;
    final t = lunch(ledger);
    final edit = ledger.save('Edited lunch', [
      Transaction(t.head, payee: t.payee, narration: 'Brunch', postings: t.postings),
    ])!;
    other.receive([edit]);
    expect(other.undo(edit.id).skipped, [('entry', t.id, 'narration')]);
    other.receive([add]);
    expect(lunch(other).narration, 'Brunch');
    expect(other.undo(edit.id).skipped, isEmpty);
    expect(lunch(other).narration, 'Lunch');
  });

  test('its own export adds nothing, whatever the text can’t say', () {
    ledger.importBeancount(file('$small\n2026-02-01 event "city" "Ipoh"\n  fin-id: ""\n'));
    final head = Head(
      Day(2026, 2, 2),
      meta: {'receipt': const LinkValue('r1')},
      comment: 'no semicolon',
    );
    ledger.save('Added', [
      Transaction(head, payee: 'Tiffin Room', postings: lunch(ledger).postings),
    ]);
    expectOwnExportAddsNothing(ledger);
  });

  test('a detail added without a value counts as an edit', () {
    ledger.importBeancount(file('2026-02-01 event "city" "Ipoh"\n  seen: TRUE\n'));
    final edited = ledger.exportBeancount().replaceFirst(
      '  seen: TRUE',
      '  seen: TRUE\n  checked:',
    );
    expect(ledger.importBeancount(file(edited, 'edited.beancount')).changed, 1);
    expect(ledger.exportBeancount(), contains('  checked:'));
  });

  test('a copy with its id still on it is a new entry, even with an earlier date', () {
    ledger.importBeancount(file(small));
    final original = lunch(ledger);
    final copy = printEntry(original).replaceFirst('2026-01-05', '2026-01-02');
    final r = ledger.importBeancount(
      file('${ledger.exportBeancount()}\n$copy\n', 'copied.beancount'),
    );
    expect((r.added, r.changed), (1, 0));
    expect(r.problems.where((p) => p.code == 'id-replaced'), hasLength(1));
    expect(ledger.entry(original.id!)!.day, original.day);
  });

  test('an entry just like one in a file imported before is kept', () {
    const coffee = '2026-02-01 * "Coffee"\n  Expenses:Food  5 SGD\n  Assets:Bank:Kestrel\n';
    ledger.importBeancount(file(coffee, 'february.beancount'));
    ledger.importBeancount(file('include "february.beancount"\n\n$coffee'));
    expect(ledger.entries, hasLength(2));
  });

  test('comments at the end are kept once, from every file', () {
    final path = file('include "february.beancount"\n\n; one\n');
    file('; two\n', 'february.beancount');
    ledger.importBeancount(path);
    expect(ledger.trailing, ['; one', '; two']);
    file('2026-02-01 event "city" "Ipoh"\n\n; two\n; three\n', 'february.beancount');
    ledger.importBeancount(path);
    expect(ledger.trailing, ['; one', '; two', '; three']);
  });

  test('a file two devices imported can be imported again once both are undone', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    final path = file(small);
    final first = ledger.importBeancount(path).batch!, second = other.importBeancount(path).batch!;
    sync(ledger, other);
    ledger.undo(first.id);
    expect(ledger.importBeancount(path).added, 0);
    ledger.undo(second.id);
    expect(ledger.importBeancount(path).added, 10);
  });

  test('renaming an account that two devices gave one name moves all of it', () {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    ledger.importBeancount(file(small));
    sync(ledger, other);
    ledger.renameAccount('Expenses:Food', 'Assets:Shared');
    other.renameAccount('Assets:Broker', 'Assets:Shared');
    sync(ledger, other);
    expectOwnExportAddsNothing(ledger);
    ledger.renameAccount('Assets:Shared', 'Assets:Joint');
    expect(accountNames(ledger.entries), isNot(contains('Assets:Shared')));
  });

  test('refuses what could not be exported and read back', () {
    ledger.importBeancount(file(small));
    final before = ledger.changes.log().length;
    expect(() => ledger.renameAccount('Expenses:Food', 'Eating out'), throwsArgumentError);
    expect(() => ledger.save('Added', [Open(Head(Day(2026, 2, 1)), 'food')]), throwsArgumentError);
    expect(ledger.renameAccount('Expenses:Food', 'Expenses:Food'), isNull);
    expect(ledger.changes.log(), hasLength(before));
  });

  test('a ledger needs a file name', () {
    expect(() => Ledger.open(''), throwsA(isA<FileSystemException>()));
  });

  test('a ledger file opens again with everything in it', () {
    final path = p.join(dir.path, 'a.fin');
    final first = Ledger.open(path)..importBeancount(file(small));
    final text = first.exportBeancount();
    first.close();
    final again = Ledger.open(path);
    addTearDown(again.close);
    expect(again.exportBeancount(), text);
  });
}
