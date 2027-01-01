/// Two versions of the app that work out different entries from the same bank files.
library;

import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:ledger/src/bank/derivation.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

const _account = 'Assets:Kestrel:1234', _food = 'Expenses:Food';

/// The version that the older devices have, which nothing had to be told about.
const Derivation _first = (number: 1, rework: null);

/// The next version writes the bank's text in capitals.
void _inCapitals(Map<String, Entry> entries) => entries.updateAll(
  (_, entry) => switch (entry) {
    Transaction(:final narration?) => edited(entry, narration: narration.toUpperCase()),
    _ => entry,
  },
);
const Derivation _next = (number: 3, rework: _inCapitals);

/// The same difference without a raised number, which is what must never be released.
const Derivation _unnumbered = (number: 1, rework: _inCapitals);

final _january = file('january.csv', [
  statement(
    [row('2026-01-05', '-12.50', 'Lunch'), row('2026-01-09', '-3.20', 'Bus')],
    stated: [held('2026-01-01', '100.00')],
  ),
]);
final _february = file('february.csv', [
  statement([row('2026-02-05', '-8.00', 'Tea')]),
]);

Transaction _typed(String day, String amount, String text) => Transaction(
  Head(Day.parse(day)),
  narration: text,
  postings: [
    Posting(_food, number: d(amount), currency: 'SGD'),
    Posting(_account, number: -d(amount), currency: 'SGD'),
  ],
);

void main() {
  Ledger device([Derivation derivation = _first]) {
    final ledger = Ledger.inMemory(derivation: derivation);
    addTearDown(ledger.close);
    return ledger;
  }

  /// Syncs until nothing new comes, and returns how many batches that added.
  int syncAll(Ledger a, Ledger b) {
    final before = a.changes.length;
    for (var round = 0; round < 5; round++) {
      final length = a.changes.length;
      exchange(a, b);
      a.settle();
      b.settle();
      exchange(a, b);
      if (a.changes.length == length) return length - before;
    }
    return a.changes.length - before;
  }

  void expectAlike(Ledger a, Ledger b) {
    expect(a.changes.length, b.changes.length);
    expect(saved(a), saved(b));
    expect(Derivations.highest(a.changes), Derivations.highest(b.changes));
  }

  List<Item> claims(Ledger ledger) => ledger.changes.all(Derivations.kind, evenDeleted: true);
  Transaction at(Ledger ledger, String day) =>
      ledger.entries.whereType<Transaction>().singleWhere((entry) => entry.day.iso == day);

  /// A device with this version and one with the next, after the second has worked on the ledger.
  (Ledger older, Ledger newer) shared() {
    final older = device(), newer = device(_next);
    older.importStatements([_january]);
    syncAll(older, newer);
    expectAlike(older, newer);
    return (older, newer);
  }

  test('without a raised version, two devices rewrite each other’s entries for ever', () {
    final a = device(), b = device(_unnumbered);
    a.importStatements([_january]);
    exchange(a, b);
    for (var round = 0; round < 5; round++) {
      final length = a.changes.length;
      b.settle();
      exchange(a, b);
      a.settle();
      exchange(a, b);
      expect(a.changes.length, length + 2);
    }
  });

  test('with it, the older one leaves them to the newer one, and the exchange ends', () {
    final (older, newer) = shared();
    expect(at(older, '2026-01-05').narration, 'LUNCH');
    expect(claims(older).map((item) => item.id), ['3']);
    // It went with the entries that differ.
    final batch = older.changes.history(Derivations.kind, '3').single;
    expect(batch.actor, Actor.app);
    expect(batch.changes.map((change) => change.kind).toSet(), {'entry', Derivations.kind});
    expect(older.settle(), isNull);
    expect(newer.settle(), isNull);
    expect(syncAll(older, newer), 0);
  });

  test('also if the older one had worked on them without having heard of it', () {
    final older = device(), newer = device(_next);
    older.importStatements([_january]);
    exchange(older, newer);
    newer.settle();
    older.importStatements([_february]);
    expect(syncAll(older, newer), lessThanOrEqualTo(3));
    expectAlike(older, newer);
    expect(at(older, '2026-02-05').narration, 'TEA');
    expect(syncAll(older, newer), 0);
  });

  test('the older one still saves what a person does, and the newer one settles it', () {
    final (older, newer) = shared();
    final length = older.changes.length;
    final entered = older.enter('Entered', _typed('2026-01-05', '12.50', 'With Noor'));
    final bus = at(older, '2026-01-09').id!;
    expect(older.categorise({bus: 'Expenses:Travel'}), isNotNull);
    expect(older.changes.length, length + 2);
    // Nothing has opened the accounts yet, or matched the row.
    expect(older.entries.whereType<Open>().map((open) => open.account), isNot(contains(_food)));
    expect(older.entries.whereType<Transaction>(), hasLength(3));
    expect(older.typedMatches, isEmpty);

    exchange(older, newer);
    expect(newer.settle(), isNotNull);
    exchange(older, newer);
    expectAlike(older, newer);
    expect(
      older.entries.whereType<Open>().map((open) => open.account),
      containsAll([_food, 'Expenses:Travel']),
    );
    expect(older.entries.whereType<Transaction>(), hasLength(2));
    final row = at(older, '2026-01-05');
    expect(row.narration, 'With Noor');
    expect(older.typedMatches.single.row, row.id);
    expect(entered.changes.map((change) => change.id), contains(newer.typedMatches.single.typed));
    expect(older.entry(bus), isA<Transaction>().having((e) => e.flag, 'flag', '*'));
    expect(older.book.problems, isEmpty);
    expect(syncAll(older, newer), 0);
  });

  test('a category goes to the entry that the older one shows, not to a row it would match', () {
    final (older, newer) = shared();
    final id = older
        .enter('Entered', _typed('2026-01-05', '12.50', 'With Noor'))
        .changes
        .singleWhere((change) => change.patch['type'] == 'transaction')
        .id;
    older.categorise({id: 'Expenses:Fun'});
    syncAll(older, newer);
    expectAlike(older, newer);
    expect(at(older, '2026-01-05').postings.map((p) => p.account), contains('Expenses:Fun'));
    expect(older.typedMatches.single.typed, id);
  });

  test('the older one matches nothing with a row that only a file still shows', () {
    // The newer version changes another entry, so that an undo takes this one away.
    final older = device(),
        newer = device((
          number: 3,
          rework: (entries) => entries.removeWhere((_, entry) => entry.day.iso == '2026-01-09'),
        ));
    final first = older.importStatements([_january]).batch!;
    older.importStatements([
      file('again.csv', [
        statement([row('2026-01-05', '-12.50', 'Lunch')]),
      ]),
    ]);
    exchange(older, newer);
    newer.settle();
    exchange(older, newer);
    older.undo(first.id);
    older.enter('Entered', _typed('2026-01-05', '12.50', 'With Noor'));
    expect(older.typedMatches, isEmpty);
    expect(at(older, '2026-01-05').narration, 'With Noor');

    syncAll(older, newer);
    expectAlike(older, newer);
    expect(at(older, '2026-01-05').id, older.typedMatches.single.row);
  });

  test('the older one saves, deletes, renames and takes back', () {
    final (older, newer) = shared();
    final bus = at(older, '2026-01-09');
    expect(older.save('Changed', [edited(bus, narration: 'Night bus')]), isNotNull);
    expect(older.renameAccount(_account, 'Assets:Mine'), isNotNull);
    final deleted = older.delete('Deleted', [bus.id!])!;
    expect(older.undo(deleted.id).batch, isNotNull);
    expect(older.settle(), isNull);
    syncAll(older, newer);
    expectAlike(older, newer);
    expect(at(newer, '2026-01-09').narration, 'Night bus');
    expect(newer.bankAccounts.single.name, 'Assets:Mine');
  });

  test('the older one refuses what it can’t do without working out the rest', () {
    final (older, _) = shared();
    final folder = Directory.systemTemp.createTempSync('derivation');
    addTearDown(() => folder.deleteSync(recursive: true));
    final text = File('${folder.path}/ledger.txt')
      ..writeAsStringSync('2026-01-01 open Assets:Cash\n');
    final [first, second] = [
      for (final day in ['2026-01-05', '2026-01-09']) at(older, day).id!,
    ];
    final length = older.changes.length, before = saved(older);
    for (final refused in [
      () => older.importStatements([_february]),
      // Also what is here already.
      () => older.importStatements([_january]),
      () => older.importBeancount(text.path),
      () => older.setBalance(_account, held('2026-02-01', '84.30'), 'SGD'),
      () => older.record(
        'Split',
        Split('KITE', Day.parse('2026-01-06'), now: d('2'), before: d('1')),
      ),
      () => older.sayTheSame(first, second),
      () => older.sayNotTheSame(first, [second]),
    ]) {
      expect(
        refused,
        throwsA(
          isA<OutdatedException>().having((e) => e.message, 'message', contains('update the app')),
        ),
      );
    }
    expect(older.changes.length, length);
    expect(saved(older), before);
    final fileId = device().importStatements([_february]).files.single.id;
    expect(older.hasFile(fileId), isFalse);
  });

  test('taking back the batch that brought the version doesn’t bring the older one back', () {
    final older = device(), newer = device(_next);
    final batch = newer.importStatements([_january]).batch!;
    expect(batch.changes.map((change) => change.kind), contains(Derivations.kind));
    exchange(older, newer);
    final undone = older.undo(batch.id);
    expect(undone.batch, isNotNull);
    expect(undone.skipped, isEmpty);
    expect(older.changes.all(Derivations.kind), isEmpty);
    expect(older.settle(), isNull);
    expect(() => older.importStatements([_january]), throwsA(isA<OutdatedException>()));
    syncAll(older, newer);
    expectAlike(older, newer);
    expect(Derivations.highest(older.changes), 3);
    // The newer one goes on, and has no need to say it again.
    expect(newer.importStatements([_january]).batch, isNotNull);
    expect(newer.changes.all(Derivations.kind), isEmpty);
    expect(syncAll(newer, older), 0);
  });

  test('what is left of the version after an undo isn’t reported', () {
    final a = device(_next), b = device(_next);
    final first = a.importStatements([_january]).batch!;
    b.importStatements([_february]);
    exchange(a, b);
    expect(a.undo(first.id).skipped.where((left) => left.$1 == Derivations.kind), isEmpty);
  });

  test('two devices that say it at the same time agree', () {
    final a = device(_next), b = device(_next);
    a.importStatements([_january]);
    b.importStatements([_february]);
    syncAll(a, b);
    expectAlike(a, b);
    expect(claims(a).map((item) => item.fields), [
      {'used': true},
    ]);
    expect(a.changes.history(Derivations.kind, '3'), hasLength(2));
    expect(syncAll(a, b), 0);
  });

  test('a version that arrives late never lowers a higher one', () {
    final (older, newer) = shared();
    final newest = device((number: 4, rework: null));
    exchange(older, newest);
    expect(newest.settle(), isNotNull);
    expect(newer.importStatements([_february]).batch, isNotNull);
    syncAll(newer, newest);
    expect(Derivations.highest(newer.changes), 4);
    expect(newer.settle(), isNull);
    expect(claims(newest).map((item) => item.id), ['3', '4']);
    expect(syncAll(newer, newest), 0);
    expectAlike(newer, newest);
  });

  test('the first version says nothing', () {
    expect(_next.number, currentDerivation + 1);
    final ledger = device()
      ..importStatements([_january])
      ..enter('Entered', _typed('2026-01-05', '12.50', 'With Noor'))
      ..setBalance(_account, held('2026-02-01', '84.30'), 'SGD')
      ..settle();
    expect(claims(ledger), isEmpty);
    expect(Derivations.highest(ledger.changes), 1);
  });

  test('the next version says nothing by itself', () {
    final empty = device(_next);
    expect(empty.settle(), isNull);
    expect(empty.id, isNull);

    // Nor where it works out the same.
    final older = device(), same = device((number: 3, rework: null));
    older.importStatements([_january]);
    exchange(older, same);
    expect(same.settle(), isNull);
    expect(claims(same), isEmpty);
    expect(syncAll(older, same), 0);
  });

  test('ids that aren’t whole numbers above zero are passed over', () {
    final ledger = device();
    ledger.changes.commit('Odd', [
      for (final id in ['0', '-3', '02', '2.0', '+4', ' 5', '0x9', 'two', '9' * 30])
        Change(Derivations.kind, id, const {'used': true}),
    ]);
    expect(Derivations.highest(ledger.changes), 1);
    expect(ledger.importStatements([_january]).batch, isNotNull);
    final other = device();
    expect(other.receive(ledger.changes.since(const {})), 2);
    expect(other.settle(), isNull);
  });

  test('another process with a newer version stops this one at once', () {
    final folder = Directory.systemTemp.createTempSync('derivation');
    addTearDown(() => folder.deleteSync(recursive: true));
    final older = Ledger.open('${folder.path}/one.ledger');
    addTearDown(older.close);
    older.importStatements([_january]);
    expect(older.settle(), isNull);
    final newer = Ledger.open('${folder.path}/one.ledger', derivation: _next);
    addTearDown(newer.close);
    expect(newer.settle(), isNotNull);
    expect(() => older.importStatements([_february]), throwsA(isA<OutdatedException>()));
    expect(older.settle(), isNull);
    expect(newer.settle(), isNull);
  });
}
