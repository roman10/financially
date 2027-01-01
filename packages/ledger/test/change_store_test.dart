import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ledger/src/change_store.dart';
import 'package:ledger/src/changes/stamp.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const hour = 60 * 60 * 1000, day = 24 * hour;
const noon = 1767268800000; // 2026-01-01 12:00 UTC

/// A clock that moves on by a second at each reading, and can be set.
class Clock {
  Clock([this.time = noon]);
  int time;
  int call() => time += 1000;
}

ChangeStore open(String device, {Database? db, int Function()? now}) {
  if (db == null) {
    db = sqlite3.openInMemory();
    addTearDown(db.close);
  }
  return ChangeStore.open(db, device: device, now: now ?? Clock().call);
}

Change note(String id, Map<String, Object?> patch) => Change('note', id, patch);

/// What the other device sees after the batches have travelled as text.
List<Batch> sent(Iterable<Batch> batches) => [
  for (final b in batches)
    Batch.fromJson(jsonDecode(jsonEncode(b.toJson())) as Map<String, Object?>),
];

int sync(ChangeStore from, ChangeStore to) => to.receive(sent(from.since(to.known)));

Map<String, Object?>? fields(ChangeStore store, String id) => store.get('note', id)?.fields;

/// [batch] with some parts of its JSON replaced.
Batch altered(Batch batch, Map<String, Object?> parts) => Batch.fromJson({
  ...sent([batch]).single.toJson(),
  ...parts,
});

Matcher throwsMessage<T>(String text) =>
    throwsA(isA<T>().having((e) => (e as dynamic).message as String, 'message', contains(text)));

/// Everything the store can tell about its contents, as comparable JSON.
Object? contents(ChangeStore store) => {
  'log': [for (final b in store.log()) b.toJson()],
  'known': store.known,
  for (final kind in ['note', 'tag'])
    kind: {for (final item in store.all(kind)) item.id: item.fields},
};

/// The rows of the derived table, with batches named by id because their row numbers depend on
/// the order they arrived in.
List<Object?> stateRows(Database db) => db.select('''
  SELECT kind, item, field, value, batches.id FROM state JOIN batches ON n = batch
  ORDER BY kind, item, field''').rows;

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('change_store_test'));
  tearDown(() => folder.deleteSync(recursive: true));
  String path(String name) => '${folder.path}/$name';

  group('commit', () {
    test('sets, changes and clears fields', () {
      final store = open('a');
      store.commit('Add', [
        note('1', {'title': 'Milk', 'size': 2}),
      ]);
      expect(fields(store, '1'), {'title': 'Milk', 'size': 2});
      store.commit('Edit', [
        note('1', {'title': 'Oat milk', 'size': null}),
      ]);
      expect(fields(store, '1'), {'title': 'Oat milk'});
      expect(store.get('note', '2'), isNull);
      expect(store.get('tag', '1'), isNull);
    });

    test('returns the saved batch', () {
      final store = open('a');
      final first = store.commit('Add', [
        note('1', {'title': 'Milk'}),
      ])!;
      final second = store.commit('Tidy', [
        note('1', {'size': 1}),
      ], actor: Actor.app)!;
      expect((first.seq, first.actor, first.label, first.device), (1, Actor.person, 'Add', 'a'));
      expect((second.seq, second.actor, second.undoes), (2, Actor.app, null));
      expect(second.stamp.compareTo(first.stamp), isPositive);
      expect(second.id, isNot(first.id));
      expect(
        store.log().map((b) => jsonEncode(b.toJson())),
        [second, first].map((b) => jsonEncode(b.toJson())),
      );
      expect(store.log(limit: 1).single.id, second.id);
    });

    test('drops fields that already have the value, and empty batches', () {
      final store = open('a');
      expect(store.commit('Nothing', []), isNull);
      expect(
        store.commit('Clear nothing', [
          note('1', {'title': null}),
          note('2', {}),
        ]),
        isNull,
      );
      store.commit('Add', [
        note('1', {'title': 'Milk', 'size': 2}),
      ]);
      expect(
        store.commit('Same', [
          note('1', {'title': 'Milk', 'size': 2, 'colour': null}),
        ]),
        isNull,
      );
      final batch = store.commit('Half', [
        note('1', {'title': 'Milk', 'size': 3}),
        note('2', {'title': null}),
      ])!;
      expect(batch.changes.single.patch, {'size': 3});
      expect(store.log(), hasLength(2));
      expect(store.known, {'a': 2});
    });

    test('joins changes to the same item, later ones winning', () {
      final store = open('a');
      final batch = store.commit('Add', [
        note('1', {'title': 'Milk', 'size': 1}),
        note('2', {'title': 'Eggs'}),
        note('1', {'title': 'Tea', 'colour': 'green'}),
      ])!;
      expect(batch.changes.map((c) => c.id), ['1', '2']);
      expect(batch.changes.first.patch, {'title': 'Tea', 'size': 1, 'colour': 'green'});
    });

    test('compares values by content and keeps key order', () {
      final store = open('a');
      store.commit('Add', [
        note('1', {
          'z': 1,
          'a': {
            'y': [
              1,
              {'q': null, 'b': true},
            ],
            'x': 'text',
          },
        }),
      ]);
      expect(
        store.commit('Same, other order', [
          note('1', {
            'a': {
              'x': 'text',
              'y': [
                1,
                {'b': true, 'q': null},
              ],
            },
          }),
        ]),
        isNull,
      );
      expect(
        jsonEncode(store.log().single.changes.single.patch),
        '{"z":1,"a":{"y":[1,{"q":null,"b":true}],"x":"text"}}',
      );
      expect(jsonEncode(fields(store, '1')!['a']), '{"y":[1,{"q":null,"b":true}],"x":"text"}');
    });

    test('tells apart values that are nearly the same', () {
      final store = open('a');
      final values = <Object?>[
        [1, 2],
        [1],
        [2, 1],
        [1, 2, null],
        {'a': 1, 'b': null},
        {'a': 1},
        {'a': 1, 'c': null},
        {'a': null, 'b': 1},
        '1',
        1,
        true,
        'true',
        9007199254740993,
        9007199254740992.0,
        [],
        <String, Object?>{},
      ];
      for (final (i, one) in values.indexed) {
        for (final (j, other) in values.indexed) {
          store.commit('One', [
            note('$i $j', {'v': one}),
          ]);
          final batch = store.commit('Other', [
            note('$i $j', {'v': other}),
          ]);
          expect(batch, i == j ? isNull : isNotNull, reason: '$one, then $other');
        }
      }
    });

    test('keeps any JSON value and any text', () {
      final store = open('a'), other = open('b');
      final values = <String, Object?>{
        'big': 9007199254740993,
        'small': -9223372036854775808,
        'fraction': 0.1,
        'whole': 1.0,
        'yes': true,
        'no': false,
        'empty': '',
        'text': 'a\u0000b "quoted" \n 早 😀',
        'half': 'cut \uD83D',
        'list': <Object?>[],
        'object': <String, Object?>{},
        'nested': [
          null,
          [
            [{}],
          ],
        ],
        'odd \u0000 field 😀': 1,
      };
      store.commit('Odd 早 😀', [Change('kind \u0000', "id'; --", values)]);
      sync(store, other);
      for (final s in [store, other]) {
        expect(s.get('kind \u0000', "id'; --")!.fields, values);
        expect(s.all('kind \u0000').single.fields, values);
        expect(s.history('kind \u0000', "id'; --").single.label, 'Odd 早 😀');
      }
      expect(contents(other), contents(store));
    });

    test('isn\'t affected by later changes to the values passed in or handed out', () {
      final store = open('a');
      final list = [1, 2];
      final patch = <String, Object?>{'list': list};
      final batch = store.commit('Add', [note('1', patch)])!;
      list.add(3);
      patch['more'] = 1;
      expect(batch.changes.single.patch, {
        'list': [1, 2],
      });
      (fields(store, '1')!['list'] as List).clear();
      expect(fields(store, '1'), {
        'list': [1, 2],
      });
    });

    test('refuses what can\'t be stored, and saves nothing', () {
      final store = open('a');
      for (final bad in [
        note('1', {'when': DateTime(2026)}),
        note('1', {'n': double.nan}),
        note('1', {
          'n': [double.infinity],
        }),
        note('1', {
          'n': {1: 'x'},
        }),
        note('1', {'': 1}),
        note('', {'n': 1}),
        const Change('', '1', {'n': 1}),
        note('\uD83D', {'n': 1}),
        note('\uFEFF1', {'n': 1}),
        note('1', {'\uFEFFn': 1}),
        note('1', {'deleted': 'yes'}),
        note('1', {'deleted': false}),
      ]) {
        expect(
          () => store.commit('Bad', [
            note('0', {'ok': 1}),
            bad,
          ]),
          throwsMessage<ArgumentError>('Nothing was saved because'),
        );
      }
      expect(store.log(), isEmpty);
      expect(store.all('note'), isEmpty);
    });

    test('drops byte order marks from the start of a label', () {
      final store = open('a'), other = open('b');
      final batch = store.commit('\uFEFF\uFEFFLunch', [
        note('1', {'n': 1}),
      ])!;
      expect(batch.label, 'Lunch');
      sync(store, other);
      expect(store.receive(sent(other.log())), 0);
    });

    test('mends a label cut in the middle of a character', () {
      final store = open('a'), other = open('b');
      final batch = store.commit('Lunch \uD83D', [
        note('1', {'n': 1}),
      ])!;
      expect(batch.label, 'Lunch \uFFFD');
      expect(sync(store, other), 1);
      expect(other.receive([batch]), 0);
    });

    test('leaves nothing behind when saving fails half way', () {
      final db = sqlite3.openInMemory();
      addTearDown(db.close);
      final store = open('a', db: db);
      final kept = store.commit('Add', [
        note('1', {'n': 1}),
      ])!;
      final before = contents(store);
      db.execute('''
        CREATE TEMP TRIGGER fail BEFORE INSERT ON main.state WHEN new.value = '"boom"'
        BEGIN SELECT raise(ABORT, 'boom'); END''');
      final change = [
        note('1', {'n': 2}),
        note('2', {'n': 1, 'm': 'boom'}),
      ];
      expect(() => store.commit('Fail', change), throwsA(isA<SqliteException>()));
      final other = open('b');
      final good = other.commit('Good', [
        note('3', {'n': 1}),
      ])!;
      final bad = other.commit('Bad', change)!;
      expect(() => store.receive([good, bad]), throwsA(isA<SqliteException>()));
      expect(contents(store), before);

      db.execute(
        "DROP TRIGGER fail; CREATE TEMP TRIGGER fail BEFORE INSERT ON main.state "
        "WHEN new.field = 'deleted' BEGIN SELECT raise(ABORT, 'boom'); END",
      );
      expect(() => store.undo(kept.id), throwsA(isA<SqliteException>()));
      expect(contents(store), before);
      db.execute('DROP TRIGGER fail');
      expect(store.receive([good, bad]), 2);
      expect(
        store.commit('Next', [
          note('1', {'n': 9}),
        ])!.seq,
        2,
      );
    });
  });

  group('reading', () {
    test('lists items by id without deleted ones', () {
      final store = open('a');
      store.commit('Add', [
        for (final id in ['c', 'a', 'b']) note(id, {'title': id}),
        const Change('tag', 'x', {'name': 'x'}),
      ]);
      expect(store.all('note').map((i) => (i.kind, i.id, i.fields['title'])), [
        ('note', 'a', 'a'),
        ('note', 'b', 'b'),
        ('note', 'c', 'c'),
      ]);
      store.commit('Remove', [
        note('b', {'deleted': true}),
      ]);
      expect(store.all('note').map((i) => i.id), ['a', 'c']);
      expect(store.all('note', evenDeleted: true).map((i) => i.id), ['a', 'b', 'c']);
      expect(store.get('note', 'b'), isNull);
      store.commit('Edit while deleted', [
        note('b', {'title': 'B'}),
      ]);
      expect(store.get('note', 'b'), isNull);
      store.commit('Bring back', [
        note('b', {'deleted': null}),
      ]);
      expect(fields(store, 'b'), {'title': 'B'});
      expect(store.all('nothing'), isEmpty);
    });

    test('puts new items where SQLite would, whatever is in their names', () {
      final db = sqlite3.openInMemory();
      addTearDown(db.close);
      final store = open('a', db: db);
      expect(store.all('note'), isEmpty);
      // Dart itself would put the emoji before the ligature.
      for (final id in ['😀', 'ﬁ', 'é', 'z', 'ab', 'a', '😀a', '🍎']) {
        store.commit('Add', [
          note(id, {'n': 1}),
        ]);
      }
      final ids = [for (final item in store.all('note')) item.id];
      expect(ids, ['a', 'ab', 'z', 'é', 'ﬁ', '🍎', '😀', '😀a']);
      expect([for (final item in open('a', db: db).all('note')) item.id], ids);
    });

    test('gives items that nobody can change, because everybody gets the same', () {
      final store = open('a');
      store.commit('Add', [
        note('1', {
          'list': [
            {'n': 1},
          ],
        }),
      ]);
      void isFixed() {
        final fields = store.all('note').single.fields, list = fields['list']! as List;
        expect(() => fields['n'] = 1, throwsUnsupportedError);
        expect(list.clear, throwsUnsupportedError);
        expect(() => (list.single as Map)['n'] = 2, throwsUnsupportedError);
      }

      isFixed();
      store.commit('Edit', [
        note('1', {'n': 2}),
      ]);
      isFixed();
    });

    test('forgets what was taken back again', () {
      final store = open('a');
      store.commit('Add', [
        note('1', {'n': 1}),
      ]);
      final before = contents(store);
      expect(
        () => store.together(() {
          store.commit('Edit', [
            note('1', {'n': 2}),
            note('2', {'n': 1}),
          ]);
          expect(store.all('note').map((i) => i.fields['n']), [2, 1]);
          throw StateError('Stop.');
        }),
        throwsStateError,
      );
      expect(contents(store), before);
    });

    test('says whether there is anything of a kind', () {
      final store = open('a');
      expect(store.hasNone('note'), isTrue);
      store.commit('Add', [
        note('1', {'n': 1}),
        note('2', {'n': 1}),
      ]);
      expect((store.hasNone('note'), store.hasNone('tag')), (false, true));
      store.commit('Remove', [
        note('1', {'deleted': true}),
      ]);
      expect(store.hasNone('note'), isFalse);
      store.commit('Remove', [
        note('2', {'deleted': true}),
      ]);
      expect(store.hasNone('note'), isTrue);
      store.commit('Bring back', [
        note('2', {'deleted': null}),
      ]);
      expect(store.hasNone('note'), isFalse);
      store.commit('Clear', [
        note('2', {'n': null}),
      ]);
      expect(store.hasNone('note'), isTrue);
    });

    test('gives the history of one item, oldest first, with whole batches', () {
      final store = open('a');
      store.commit('One', [
        note('1', {'n': 1}),
        note('2', {'n': 1}),
      ]);
      store.commit('Two', [
        note('2', {'n': 2}),
      ]);
      store.commit('Three', [
        note('1', {'n': 3}),
      ]);
      expect(store.history('note', '1').map((b) => b.label), ['One', 'Three']);
      expect(store.history('note', '1').first.changes, hasLength(2));
      expect(store.history('note', '9'), isEmpty);
      final [last, ...] = store.log(withChanges: false);
      expect(last.label, 'Three');
      expect(last.changes, isEmpty);
      expect(store.history('note', '1', withChanges: false).first.changes, isEmpty);
    });
  });

  group('undo', () {
    late ChangeStore store;
    setUp(() => store = open('a'));
    Batch set(String id, Map<String, Object?> patch, [String label = 'Edit']) =>
        store.commit(label, [note(id, patch)])!;

    test('restores the values from just before the batch', () {
      set('1', {'title': 'Milk', 'size': 1});
      final edit = set('1', {'title': 'Tea', 'size': null, 'colour': 'green'});
      final result = store.undo(edit.id);
      expect(fields(store, '1'), {'title': 'Milk', 'size': 1});
      expect(result.skipped, isEmpty);
      expect(result.batch!.undoes, edit.id);
      expect(result.batch!.actor, Actor.person);
      expect(result.batch!.changes.single.patch, {'title': 'Milk', 'size': 1, 'colour': null});
      expect(store.log(), hasLength(3));
    });

    test('removes an item the batch created, and redo brings it back', () {
      final add = set('1', {'title': 'Milk'}, 'Add milk');
      final undone = store.undo(add.id).batch!;
      expect(store.get('note', '1'), isNull);
      expect(store.all('note'), isEmpty);
      final redone = store.undo(undone.id).batch!;
      expect(fields(store, '1'), {'title': 'Milk'});
      store.undo(redone.id);
      expect(store.get('note', '1'), isNull);
      expect(store.log().map((b) => b.label), [
        'Undo: Add milk',
        'Redo: Add milk',
        'Undo: Add milk',
        'Add milk',
      ]);
    });

    test('brings back a deleted item', () {
      set('1', {'title': 'Milk'});
      final removed = set('1', {'deleted': true});
      store.undo(removed.id);
      expect(fields(store, '1'), {'title': 'Milk'});
    });

    test('skips and reports fields changed later', () {
      set('1', {'title': 'Milk', 'size': 1});
      final edit = set('1', {'title': 'Tea', 'size': 2});
      set('1', {'title': 'Coffee'});
      final result = store.undo(edit.id);
      expect(result.skipped, [('note', '1', 'title')]);
      expect(fields(store, '1'), {'title': 'Coffee', 'size': 1});
    });

    test('leaves an item the batch created whole if it was changed later', () {
      final add = store.commit('Add', [
        note('1', {'title': 'Milk', 'size': 1}),
        note('2', {'title': 'Eggs'}),
      ])!;
      final edit = set('1', {'colour': 'white'});
      final result = store.undo(add.id);
      expect(result.skipped, [('note', '1', 'title'), ('note', '1', 'size')]);
      expect(fields(store, '1'), {'title': 'Milk', 'size': 1, 'colour': 'white'});
      expect(store.get('note', '2'), isNull);

      store.undo(edit.id);
      expect(store.undo(add.id).skipped, isEmpty);
      expect(store.get('note', '1'), isNull);
    });

    test('leaves an item the batch brought back whole if it was changed later', () {
      final add = set('1', {'title': 'Milk'});
      final redo = store.undo(store.undo(add.id).batch!.id).batch!;
      final edit = set('1', {'title': 'Tea'});
      final result = store.undo(redo.id);
      expect(result.skipped, [('note', '1', 'deleted')]);
      expect(fields(store, '1'), {'title': 'Tea'});

      store.undo(edit.id);
      expect(store.undo(redo.id).skipped, isEmpty);
      expect(store.get('note', '1'), isNull);
    });

    test('of a new item leaves nothing half there when another device edits it meanwhile', () {
      final other = open('b');
      final add = set('1', {'title': 'Milk', 'size': 1});
      sync(store, other);
      final undone = store.undo(add.id).batch!;
      other.commit('Edit', [
        note('1', {'colour': 'white'}),
      ]);
      sync(store, other);
      sync(other, store);
      expect(store.get('note', '1'), isNull);
      expect(contents(other), contents(store));
      store.undo(undone.id);
      expect(fields(store, '1'), {'title': 'Milk', 'size': 1, 'colour': 'white'});
    });

    test('skips a field changed later even if it has the same value again', () {
      final first = set('1', {'n': 1});
      set('1', {'n': 2});
      set('1', {'n': 1});
      final result = store.undo(first.id);
      expect(result.batch, isNull);
      expect(result.skipped, [('note', '1', 'n')]);
      expect(store.log(), hasLength(3));
    });

    test('does nothing the second time', () {
      set('1', {'n': 1});
      final edit = set('1', {'n': 2});
      store.undo(edit.id);
      final again = store.undo(edit.id);
      expect(again.batch, isNull);
      expect(again.skipped, isEmpty);
      expect(fields(store, '1'), {'n': 1});
    });

    test('works back through several changes, then forward again', () {
      final batches = [
        for (var n = 1; n <= 4; n++) set('1', {'n': n}),
      ];
      final undos = <Batch>[];
      for (final batch in batches.reversed) {
        final result = store.undo(batch.id);
        expect(result.skipped, isEmpty);
        undos.add(result.batch!);
        expect(fields(store, '1')?['n'], batch.seq == 1 ? null : batch.seq - 1);
      }
      for (final (i, undo) in undos.reversed.indexed) {
        expect(store.undo(undo.id).skipped, isEmpty);
        expect(fields(store, '1'), {'n': i + 1});
      }
      store.undo(batches.last.id);
      expect(fields(store, '1'), {'n': 3});
    });

    test('doesn\'t look past an undo to reach a change made before a real one', () {
      final one = set('1', {'n': 1});
      set('1', {'n': 2});
      final three = set('1', {'n': 3});
      store.undo(three.id);
      expect(store.undo(one.id).skipped, [('note', '1', 'n')]);
      expect(fields(store, '1'), {'n': 2});
    });

    test('can be repeated after a new change', () {
      final one = set('1', {'n': 1});
      store.undo(one.id);
      set('1', {'n': 5});
      final result = store.undo(one.id);
      expect(result.batch, isNull);
      expect(result.skipped, [('note', '1', 'n')]);
    });

    test('refuses an id that isn\'t in the log', () {
      set('1', {'n': 1});
      expect(() => store.undo('nope'), throwsMessage<ArgumentError>('not found'));
    });

    test('works for a batch made on another device', () {
      final other = open('b');
      set('1', {'title': 'Milk', 'size': 1});
      sync(store, other);
      final edit = other.commit('Edit', [
        note('1', {'title': 'Tea', 'size': 2}),
      ])!;
      sync(other, store);
      set('1', {'size': 3});
      final result = store.undo(edit.id);
      expect(result.skipped, [('note', '1', 'size')]);
      expect(result.batch!.device, 'a');
      expect(fields(store, '1'), {'title': 'Milk', 'size': 3});
      sync(store, other);
      expect(contents(other), contents(store));
      other.undo(result.batch!.id);
      expect(fields(other, '1'), {'title': 'Tea', 'size': 3});
    });

    test('uses the value before the batch by stamp, not by arrival', () {
      var time = noon;
      store = open('a', now: () => time);
      final late = open('b', now: () => noon + 5);
      final before = late.commit('Between', [
        note('1', {'n': 'b'}),
      ])!;
      set('1', {'n': 'a'});
      time = noon + 10;
      final last = set('1', {'n': 'c'});
      store.receive([before]);
      expect(fields(store, '1'), {'n': 'c'});
      store.undo(last.id);
      expect(fields(store, '1'), {'n': 'b'});
    });

    test('works again after a redo by a device that hadn\'t heard of another undo', () {
      final now = Clock().call, store = open('a', now: now), other = open('b', now: now);
      final add = store.commit('Add', [
        note('1', {'n': 1}),
      ])!;
      store.commit('Before', [
        note('2', {'n': 1}),
      ]);
      final edit = store.commit('Edit', [
        note('2', {'n': 2}),
      ])!;
      sync(store, other);
      for (final batch in [add, edit]) {
        other.undo(batch.id);
        store.undo(store.undo(batch.id).batch!.id);
      }
      sync(other, store);
      expect(fields(store, '1'), {'n': 1});
      expect(fields(store, '2'), {'n': 2});
      for (final batch in [add, edit]) {
        expect(store.undo(batch.id).skipped, isEmpty);
        expect(store.undo(batch.id).batch, isNull);
      }
      expect(fields(store, '1'), isNull);
      expect(fields(store, '2'), {'n': 1});
    });

    test('doesn\'t look past an undo by a device that hadn\'t heard of the batch', () {
      final now = Clock().call, store = open('a', now: now), other = open('b', now: now);
      store.commit('Add', [
        note('1', {'title': 'Milk'}),
      ]);
      final edit = store.commit('Edit', [
        note('1', {'n': 2}),
      ])!;
      sync(store, other);
      final late = store.commit('Late', [
        note('1', {'n': 3}),
      ])!;
      other.undo(edit.id);
      sync(other, store);
      expect(fields(store, '1'), {'title': 'Milk'});
      expect(store.undo(late.id).skipped, [('note', '1', 'n')]);
      expect(fields(store, '1'), {'title': 'Milk'});
    });

    test(
      'removes an item whole when an older import of it, then undone, has only arrived in part',
      () {
        final a = open('a'), b = open('b', now: Clock(noon + day).call);
        final first = a.commit('Import', [
          note('1', {'n': 1, 'text': 'x'}),
        ])!;
        final redone = a.undo(a.undo(first.id).batch!.id).batch!;
        b.receive(sent([redone]));
        final second = b.commit('Import', [
          note('1', {'n': 1, 'text': 'x'}),
        ])!;
        expect(b.undo(second.id).batch!.changes.single.patch, {'deleted': true});
        sync(a, b);
        b.commit('Bring back', [
          note('1', {'deleted': null}),
        ]);
        expect(fields(b, '1'), {'n': 1, 'text': 'x'});
      },
    );

    test('leaves nothing to report where another undo already removed the whole item', () {
      final now = Clock().call, store = open('a', now: now), other = open('b', now: now);
      final add = store.commit('Add', [
        note('1', {'n': 1}),
      ])!;
      sync(store, other);
      other.commit('Edit', [
        note('1', {'n': 2}),
      ]);
      store.undo(add.id);
      sync(other, store);
      expect(fields(store, '1'), isNull);
      final UndoResult(:batch, :skipped) = store.undo(add.id);
      expect(batch, isNull);
      expect(skipped, isEmpty);
    });

    test('counts an undo whose target hasn\'t arrived as a later change', () {
      final other = open('b');
      final one = set('1', {'n': 1});
      sync(store, other);
      final two = other.commit('Two', [
        note('1', {'n': 2}),
      ])!;
      final undone = other.undo(two.id).batch!;
      store.receive([undone]);
      expect(store.undo(one.id).skipped, [('note', '1', 'n')]);
      store.receive([two]);
      expect(store.undo(one.id).skipped, isEmpty);
      expect(store.get('note', '1'), isNull);
    });
  });

  group('stamps', () {
    void expectRising(ChangeStore store) {
      final stamps = [for (final b in store.log().reversed) b.stamp];
      expect(stamps.toSet(), hasLength(stamps.length));
      expect([...stamps]..sort(), stamps);
      expect(stamps.map((s) => s.length).toSet(), hasLength(1));
    }

    test('rise when the clock stands still, jumps back or is far ahead', () {
      var time = noon;
      final store = open('a', now: () => time);
      final times = [
        noon, noon, noon - 400 * day, 0, -5, noon + 1, noon + 90000 * day, //
        noon, 1 << 60, noon, noon + 2,
      ];
      for (final (i, t) in times.indexed) {
        time = t;
        store.commit('Edit', [
          note('1', {'n': i}),
        ]);
        expect(fields(store, '1'), {'n': i});
      }
      expect(store.log(), hasLength(times.length));
      expect([for (final b in store.log().reversed) b.seq], [for (var i = 1; i <= 11; i++) i]);
      expectRising(store);
      expect(open('b', now: () => 1 << 60).receive(sent(store.log())), times.length);
    });

    test('are later than anything received, and after reopening', () {
      final ahead = open('b', now: () => noon + day);
      final db = sqlite3.openInMemory();
      addTearDown(db.close);
      final store = open('a', db: db, now: () => noon);
      ahead.commit('Ahead', [
        note('1', {'n': 1}),
      ]);
      sync(ahead, store);
      store.commit('After', [
        note('1', {'n': 2}),
      ]);
      expect(fields(store, '1'), {'n': 2});
      final reopened = open('a', db: db, now: () => noon - hour);
      reopened.commit('Later', [
        note('1', {'n': 3}),
      ]);
      expectRising(reopened);
      sync(reopened, ahead);
      expect(fields(ahead, '1'), {'n': 3});
    });

    test('carry into the time when the count is full', () {
      final full = '${'$noon'.padLeft(15, '0')}-999999-z';
      expect(isStampOf('z', full), isTrue);
      final next = nextStamp('a', latest: full, now: noon);
      expect(next, '${'${noon + 1}'.padLeft(15, '0')}-000000-a');
      expect(next.compareTo(full), isPositive);
      expect(
        () => nextStamp('a', latest: '253402300799999-999999-z', now: noon),
        throwsMessage<StateError>('clock'),
      );
    });

    test('tie on time and count are settled by device, the same way everywhere', () {
      final a = open('a', now: () => noon), b = open('b', now: () => noon);
      a.commit('A', [
        note('1', {'n': 'a'}),
      ]);
      b.commit('B', [
        note('1', {'n': 'b'}),
      ]);
      sync(a, b);
      sync(b, a);
      expect(fields(a, '1'), {'n': 'b'});
      expect(contents(a), contents(b));
    });
  });

  group('sync', () {
    test('keeps both changes when devices edit different fields of one item', () {
      final a = open('a'), b = open('b');
      a.commit('Add', [
        note('1', {'title': 'Milk', 'size': 1}),
      ]);
      sync(a, b);
      a.commit('A', [
        note('1', {'title': 'Tea'}),
      ]);
      b.commit('B', [
        note('1', {'size': 2}),
      ]);
      sync(a, b);
      sync(b, a);
      expect(fields(a, '1'), {'title': 'Tea', 'size': 2});
      expect(contents(a), contents(b));
    });

    test('doesn\'t let a late batch replace newer values or cleared fields', () {
      final a = open('a'), b = open('b', now: Clock(noon + day).call);
      final old = a.commit('Old', [
        note('1', {'title': 'Old', 'size': 1, 'colour': 'red'}),
      ])!;
      b.commit('New', [
        note('1', {'title': 'New', 'size': 5}),
      ]);
      b.commit('Clear', [
        note('1', {'size': null}),
      ]);
      b.receive([old]);
      expect(fields(b, '1'), {'title': 'New', 'colour': 'red'});
    });

    test('ignores batches it already has', () {
      final a = open('a'), b = open('b');
      final batch = a.commit('Add', [
        note('1', {
          'v': {'x': 1, 'y': 2},
        }),
      ])!;
      expect(b.receive([batch, batch]), 1);
      final before = contents(b);
      expect(b.receive(sent([batch])), 0);
      final reordered = altered(batch, {
        'changes': [
          {
            'patch': {
              'v': {'y': 2, 'x': 1},
            },
            'id': '1',
            'kind': 'note',
          },
        ],
      });
      expect(b.receive([reordered]), 0);
      expect(a.receive([batch]), 0);
      expect(contents(b), before);
    });

    test('tracks what is known around gaps', () {
      final a = open('a'), b = open('b');
      final batches = [
        for (var n = 1; n <= 5; n++)
          a.commit('Edit', [
            note('$n', {'n': n}),
          ])!,
      ];
      expect(a.known, {'a': 5});
      expect(b.known, isEmpty);
      b.receive([batches[2]]);
      expect(b.known, isEmpty);
      expect(fields(b, '3'), {'n': 3});
      b.receive([batches[4], batches[0]]);
      expect(b.known, {'a': 1});
      expect(a.since(b.known).map((x) => x.seq), [2, 3, 4, 5]);
      b.receive([batches[1]]);
      expect(b.known, {'a': 3});
      expect(sync(a, b), 1);
      expect(b.known, {'a': 5});
      expect(a.since(b.known), isEmpty);
      expect(contents(a), contents(b));
    });

    test('passes on batches from a third device, in stamp order', () {
      final a = open('a'), b = open('b', now: Clock(noon + 500).call), c = open('c');
      for (var n = 0; n < 3; n++) {
        a.commit('A', [
          note('a', {'n': n}),
        ]);
        b.commit('B', [
          note('b', {'n': n}),
        ]);
      }
      sync(a, b);
      final batches = b.since({'a': 1});
      expect(batches.map((x) => '${x.device}${x.seq}'), ['b1', 'a2', 'b2', 'a3', 'b3']);
      sync(b, c);
      expect(contents(c), contents(b));
    });

    test('works with any allowed device name', () {
      final a = open(r'''a "b" \c.d['e'] / {f}~'''), b = open('b');
      a.commit('Add', [
        note('1', {'n': 1}),
      ]);
      expect(sync(a, b), 1);
      expect(b.known, a.known);
      expect(a.since(b.known), isEmpty);
    });

    test('continues its own numbering after getting its batches back', () {
      final a = open('a'), b = open('b');
      final batches = [
        for (var n = 1; n <= 3; n++)
          a.commit('Edit', [
            note('1', {'n': n}),
          ])!,
      ];
      sync(a, b);
      final restored = open('a', now: () => noon - hour);
      restored.receive([batches[2]]);
      final next = restored.commit('Next', [
        note('1', {'n': 4}),
      ])!;
      expect(next.seq, 4);
      expect(b.receive([next]), 1);
      expect(fields(b, '1'), {'n': 4});
    });

    test('takes a batch from the future once its time is near', () {
      var time = noon - 2 * day;
      final a = open('a', now: () => noon), b = open('b', now: () => time);
      final batch = a.commit('Early', [
        note('1', {'n': 1}),
      ])!;
      expect(() => b.receive([batch]), throwsA(isA<ClockException>()));
      time = noon - day;
      expect(b.receive([batch]), 1);
      // It is here now, even if the clock is put back.
      time = noon - 9 * day;
      expect(b.receive([batch]), 0);
    });

    test('has the same first batch everywhere, once everything has arrived', () {
      final a = open('a'), b = open('b', now: () => noon - hour), c = open('c');
      expect(a.firstId, isNull);
      final first = a.commit('One', [
        note('1', {'n': 1}),
      ])!;
      a.undo(first.id);
      sync(a, b);
      b.commit('Two', [
        note('1', {'n': 2}),
      ]);
      for (final batch in b.log()) {
        c.receive([batch]);
      }
      expect([a.firstId, b.firstId, c.firstId], [first.id, first.id, first.id]);
    });

    group('refuses the whole call for', () {
      late ChangeStore a, b;
      late Batch first, second;
      setUp(() {
        a = open('a');
        b = open('b');
        first = a.commit('One', [
          note('1', {'n': 1}),
        ])!;
        second = a.commit('Two', [
          note('1', {'n': 2}),
        ])!;
        b.receive([first]);
        final before = contents(b);
        addTearDown(() => expect(contents(b), before));
      });

      test('a batch that clashes with a stored one', () {
        final changed = altered(first, {'label': 'Other'});
        final sameSeq = altered(second, {'seq': 1});
        final sameStamp = altered(second, {'stamp': first.stamp});
        final sameId = altered(second, {'id': first.id});
        final otherValue = altered(first, {
          'changes': [
            {
              'kind': 'note',
              'id': '1',
              'patch': {'n': 7},
            },
          ],
        });
        for (final bad in [changed, sameSeq, sameStamp, sameId, otherValue]) {
          final good = a.log().first;
          expect(() => b.receive([good, bad]), throwsMessage<FormatException>('clashes'));
        }
      });

      test('a batch from too far in the future', () {
        final ahead = open('z', now: () => noon + day + hour);
        // This clock is nearly right, but it goes on from the latest change that it has heard of.
        final after = open('c', now: () => noon + 2 * hour);
        final early = ahead.commit('Early', [
          note('1', {'n': 3}),
        ])!;
        after.receive([early]);
        final next = after.commit('After', [
          note('1', {'n': 4}),
        ])!;
        expect(
          () => b.receive([second, next, early]),
          throwsA(isA<ClockException>().having((e) => e.device, 'device', 'z')),
        );
      });

      test('a malformed batch', () {
        Map<String, Object?> change(Map<String, Object?> patch, {String id = '1'}) => {
          'kind': 'note',
          'id': id,
          'patch': patch,
        };
        for (final bad in <Map<String, Object?>>[
          {'id': ''},
          {'device': 'b'},
          {'device': ''},
          {'device': 'é', 'stamp': '${second.stamp.substring(0, 23)}é'},
          {'stamp': 'yesterday'},
          {'stamp': second.stamp.substring(1)},
          {'stamp': '999999999999999-000000-a'},
          {'seq': 0},
          {'label': '\uD83D'},
          {'label': '\uFEFFx'},
          {'undoes': ''},
          {'changes': <Object?>[]},
          {
            'changes': [change({})],
          },
          {
            'changes': [
              change({'n': 1}),
              change({'m': 1}),
            ],
          },
          {
            'changes': [
              change({'': 1}),
            ],
          },
          {
            'changes': [
              change({'deleted': 1}),
            ],
          },
          {
            'changes': [
              change({'n': 1}, id: ''),
            ],
          },
        ]) {
          expect(
            () => b.receive([second, altered(second, bad)]),
            throwsMessage<FormatException>('damaged'),
            reason: '$bad',
          );
        }
        final notJson = Batch(
          id: second.id,
          stamp: second.stamp,
          device: 'a',
          seq: 2,
          actor: Actor.person,
          label: '',
          changes: [
            note('1', {'when': DateTime(2026)}),
          ],
        );
        expect(() => b.receive([notJson]), throwsMessage<FormatException>('damaged'));
      });

      test('JSON that isn\'t a batch', () {
        final json = second.toJson();
        for (final key in json.keys) {
          expect(
            () => Batch.fromJson({...json}..remove(key)),
            throwsMessage<FormatException>('damaged'),
          );
          expect(
            () => Batch.fromJson({...json, key: 1.5}),
            throwsMessage<FormatException>('damaged'),
          );
        }
        for (final bad in [
          {'undoes': 3},
          {
            'changes': [1],
          },
          {
            'changes': [
              {'kind': 'note', 'id': '1'},
            ],
          },
          {
            'changes': [
              {'kind': 'note', 'id': '1', 'patch': <Object?>[]},
            ],
          },
        ]) {
          expect(
            () => Batch.fromJson({...json, ...bad}),
            throwsMessage<FormatException>('damaged'),
          );
        }
        for (final newer in [
          {'actor': 'robot'},
          {'extra': 1},
          {'format': 2, 'label': null},
          {
            'changes': [
              {'kind': 'note', 'id': '1', 'patch': <String, Object?>{}, 'extra': 1},
            ],
          },
          {
            'changes': [
              {'kind': 'note', 'id': '1', 'moved': 'a'},
            ],
          },
        ]) {
          expect(() => Batch.fromJson({...json, ...newer}), throwsA(isA<NewerVersionException>()));
        }
      });
    });
  });

  group('an agent', () {
    test('is named in what it changes, and in what other devices get', () {
      final a = open('a'), b = open('b');
      final batch = a.byAgent(
        'Claude Desktop',
        () => a.commit('Add', [
          note('1', {'n': 1}),
        ]),
      )!;
      expect((batch.actor, batch.agent), (Actor.agent, 'Claude Desktop'));
      sync(a, b);
      final there = b.log().single;
      expect((there.actor, there.agent), (Actor.agent, 'Claude Desktop'));
      final undone = b.undo(batch.id).batch!;
      expect((undone.actor, undone.agent), (Actor.person, null));
      expect(b.all('note'), isEmpty);
    });

    test('counts only for what is done meanwhile, and never for the app', () {
      final store = open('a');
      Batch add(String id, Actor actor) => store.commit('Add', [
        note(id, {'n': 1}),
      ], actor: actor)!;
      store.byAgent('Robot', () {
        expect(add('1', Actor.app).agent, isNull);
        expect(store.log().first.actor, Actor.app);
        expect(store.byAgent('Other', () => add('2', Actor.person)).agent, 'Other');
        expect(add('3', Actor.person).agent, 'Robot');
      });
      expect(() => store.byAgent('Robot', () => throw StateError('')), throwsStateError);
      expect(add('4', Actor.person).agent, isNull);
      expect(() => add('5', Actor.agent), throwsArgumentError);
    });

    test('needs a name that fits on a line', () {
      final store = open('a');
      for (final bad in ['', ' a', 'a\nb', 'a\u202eb', 'a\ud800', 'a' * 65]) {
        expect(() => store.byAgent(bad, () {}), throwsArgumentError, reason: bad);
      }
    });

    test('is refused from another device if it isn\'t whole', () {
      final a = open('a'), b = open('b');
      final batch = a.commit('Add', [
        note('1', {'n': 1}),
      ])!;
      for (final bad in [
        {'actor': 'agent'},
        {'agent': 'Robot'},
        {'actor': 'app', 'agent': 'Robot'},
        {'actor': 'agent', 'agent': 'a\nb'},
        {'actor': 'agent', 'agent': 'a\ud800'},
      ]) {
        expect(
          () => b.receive([altered(batch, bad)]),
          throwsMessage<FormatException>('who made it'),
          reason: '$bad',
        );
      }
    });
  });

  group('files', () {
    test('remember their contents and device', () {
      var db = sqlite3.open(path('a.db'));
      var store = ChangeStore.open(db, device: 'phone');
      final batch = store.commit('Add', [
        note('1', {'n': 1}),
      ])!;
      store.undo(batch.id);
      final before = contents(store);
      expect(db.select('PRAGMA journal_mode').single.columnAt(0), 'wal');
      expect(db.select('PRAGMA foreign_keys').single.columnAt(0), 1);
      expect(db.select('PRAGMA synchronous').single.columnAt(0), 2);
      db.close();

      db = sqlite3.open(path('a.db'));
      addTearDown(db.close);
      store = ChangeStore.open(db);
      expect(store.device, 'phone');
      expect(contents(store), before);
      expect(ChangeStore.open(db, device: 'laptop').device, 'phone');
    });

    test('get a device name of their own if none is given', () {
      final names = {
        for (final name in ['a.db', 'b.db'])
          () {
            final db = sqlite3.open(path(name));
            addTearDown(db.close);
            return ChangeStore.open(db).device;
          }(),
      };
      expect(names, hasLength(2));
      expect(names.map((n) => n.length), [26, 26]);
      expect(() => open('téléphone'), throwsMessage<ArgumentError>('device name'));
      expect(() => open(''), throwsMessage<ArgumentError>('device name'));
    });

    group('put back from a backup', () {
      late Database db;
      late ChangeStore a, b, restored;
      late DeviceMark early, late;
      setUp(() {
        db = sqlite3.open(path('a.db'));
        addTearDown(db.close);
        a = open('a', db: db);
        b = open('b');
        a.commit('One', [
          note('1', {'n': 1}),
        ]);
        early = a.mark;
        db.execute("VACUUM INTO '${path('backup.db')}'");
        a.commit('Two', [
          note('1', {'n': 2}),
        ]);
        late = a.mark;
        sync(a, b);
        final copy = sqlite3.open(path('backup.db'));
        addTearDown(copy.close);
        restored = open('a', db: copy);
      });

      test('are noticed by the mark', () {
        expect(late, (device: 'a', latest: a.log().first.id));
        expect([a.goesOnFrom(late), a.goesOnFrom(early)], [true, true]);
        expect([restored.goesOnFrom(late), restored.goesOnFrom(early)], [false, true]);
        // One more change gives it as many as there were, but not the same ones.
        restored.commit('Other', [
          note('1', {'n': 3}),
        ]);
        expect(restored.goesOnFrom(late), isFalse);
        expect(b.goesOnFrom(late), isFalse);
        final empty = open('a');
        expect(empty.mark, (device: 'a', latest: null));
        expect([empty.latestTime, a.latestTime], [isNull, isNotNull]);
        expect([a.has(late.latest!), restored.has(late.latest!)], [true, false]);
        expect(a.goesOnFrom(empty.mark), isTrue);
      });

      test('go on as a new device, and lose nothing', () {
        restored.startAsNewDevice();
        final next = restored.commit('Next', [
          note('2', {'n': 3}),
        ])!;
        expect((next.device, next.seq), (restored.device, 1));
        expect(next.device, hasLength(26));
        expect(restored.mark, (device: next.device, latest: next.id));
        expect(restored.log().last.device, 'a');
        sync(restored, b);
        sync(b, restored);
        expect(contents(restored), contents(b));
        expect(
          [fields(b, '1'), fields(b, '2')],
          [
            {'n': 2},
            {'n': 3},
          ],
        );
      });

      test('clash with the changes that were sent if they keep the name', () {
        final next = restored.commit('Next', [
          note('2', {'n': 3}),
        ])!;
        expect(() => b.receive([next]), throwsMessage<FormatException>('clashes'));
      });

      test('have the new name in every connection', () {
        final other = sqlite3.open(path('backup.db'));
        addTearDown(other.close);
        final store = open('a', db: other);
        restored.startAsNewDevice();
        final batch = store.commit('Next', [
          note('2', {'n': 3}),
        ])!;
        expect(batch.device, restored.device);
      });
    });

    test('can be shared by two connections', () {
      final stores = [
        for (var i = 0; i < 2; i++)
          () {
            final db = sqlite3.open(path('shared.db'));
            addTearDown(db.close);
            return ChangeStore.open(db, device: 'a', now: Clock(noon - i * day).call);
          }(),
      ];
      for (var n = 0; n < 10; n++) {
        stores[n % 2].commit('Edit', [
          note('1', {'n': n}),
        ]);
        expect(fields(stores[(n + 1) % 2], '1'), {'n': n});
        for (final store in stores) {
          expect(store.all('note').single.fields, {'n': n});
        }
      }
      expect(stores.first.log().map((b) => b.seq), [for (var n = 10; n > 0; n--) n]);
    });

    test('can be created by several connections at once', () async {
      for (var round = 0; round < 20; round++) {
        final file = path('$round.db'),
            start = DateTime.now().add(const Duration(milliseconds: 10));
        await Future.wait([for (var i = 0; i < 4; i++) _openAndCommit(file, '$i', start)]);
        final db = sqlite3.open(file);
        addTearDown(db.close);
        expect(ChangeStore.open(db).known.values, [4]);
      }
    });

    test('from a newer version are refused and left as they are', () {
      final file = File(path('newer.db'));
      var db = sqlite3.open(file.path);
      ChangeStore.open(db, device: 'a');
      db.execute('PRAGMA journal_mode = DELETE');
      db.userVersion = 99;
      db.close();
      final bytes = file.readAsBytesSync();
      db = sqlite3.open(file.path);
      expect(() => ChangeStore.open(db), throwsMessage<FormatException>('newer version'));
      db.close();
      expect(file.readAsBytesSync(), bytes);
    });

    test('from before agents could change anything are moved over', () {
      final file = path('old.db');
      var db = sqlite3.open(file);
      final before = ChangeStore.open(db, device: 'a').commit('Add', [
        note('1', {'n': 1}),
      ])!;
      db
        ..execute('ALTER TABLE batches DROP COLUMN agent')
        ..userVersion = 1
        ..close();
      for (var i = 0; i < 2; i++) {
        db = sqlite3.open(file);
        final store = ChangeStore.open(db);
        expect(db.userVersion, 2);
        expect(store.log().last.toJson(), before.toJson());
        store.byAgent(
          'Robot',
          () => store.commit('Edit', [
            note('1', {'n': i + 2}),
          ]),
        );
        expect(store.log().first.agent, 'Robot');
        db.close();
      }
    });

    test('that aren\'t ours are refused and left as they are', () {
      final foreign = File(path('foreign.db')), versioned = File(path('versioned.db'));
      sqlite3.open(foreign.path)
        ..execute('CREATE TABLE recipes (name TEXT)')
        ..close();
      sqlite3.open(versioned.path)
        ..userVersion = 1
        ..close();
      final text = File(path('text.db'))..writeAsStringSync('Not a database. ' * 100);
      for (final file in [foreign, versioned, text]) {
        final bytes = file.readAsBytesSync();
        final db = sqlite3.open(file.path);
        expect(
          () => ChangeStore.open(db, device: 'a'),
          throwsMessage<FormatException>('not a Pursefolk ledger'),
        );
        db.close();
        expect(file.readAsBytesSync(), bytes);
      }
    });
  });

  test('rebuild recreates the state from the log', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final store = open('a', db: db);
    final add = store.commit('Add', [
      note('1', {'title': 'Milk', 'size': 1}),
      note('2', {'title': 'Eggs'}),
    ])!;
    store.commit('Edit', [
      note('1', {'title': 'Tea', 'size': null}),
      note('2', {'deleted': true}),
    ]);
    store.undo(add.id);
    final before = contents(store), rows = stateRows(db);
    store.rebuild();
    expect(stateRows(db), rows);
    db.execute('DELETE FROM state');
    expect(store.all('note'), isEmpty);
    store.rebuild();
    expect(stateRows(db), rows);
    expect(contents(store), before);
  });

  group('three devices in random order', () {
    for (var seed = 0; seed < 100; seed++) {
      test('seed $seed', () => _randomSync(Random(seed)));
    }
  });

  test('commits 20,000 changes in one batch within two seconds', () {
    final db = sqlite3.open(path('large.db'));
    addTearDown(db.close);
    final store = open('a', db: db);
    final watch = Stopwatch()..start();
    store.commit('Import', [
      for (var i = 0; i < 20000; i++) note('$i', {'title': 'Item $i'}),
    ]);
    expect(watch.elapsedMilliseconds, lessThan(2000));
  });
}

Future<void> _openAndCommit(String file, String id, DateTime start) => Isolate.run(() {
  while (DateTime.now().isBefore(start)) {}
  final db = sqlite3.open(file);
  try {
    ChangeStore.open(db).commit('Add', [
      note(id, {'n': 1}),
    ]);
  } finally {
    db.close();
  }
});

/// Devices edit, undo and swap batches at random, then swap everything. Each result is checked
/// against a plain calculation from the full list of batches.
void _randomSync(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  // One clock is right, one is ahead and one jumps about.
  var time = noon;
  final clocks = [
    () => time += random.nextInt(3),
    () => time + 11 * hour,
    () => time + random.nextInt(20 * hour) - 10 * hour,
  ];
  final databases = [for (var i = 0; i < 4; i++) sqlite3.openInMemory()];
  addTearDown(() {
    for (final db in databases) {
      db.close();
    }
  });
  final stores = [for (var i = 0; i < 3; i++) open('abc'[i], db: databases[i], now: clocks[i])];
  final values = <Object?>[
    null, 1, 2.5, 'text', true, [], //
    {'x': 1, 'y': 2},
    {'y': 2, 'x': 1},
    [
      1,
      {'z': null},
    ],
  ];
  final everything = <String, Batch>{};

  void check(ChangeStore store) {
    final log = store.log();
    final latest = <(String, String), Map<String, Object?>>{};
    for (final change in log.reversed.expand((b) => b.changes)) {
      (latest[(change.kind, change.id)] ??= {}).addAll(change.patch);
    }
    for (final MapEntry(key: (kind, id), value: patch) in latest.entries) {
      final expected = {...patch}..removeWhere((_, value) => value == null);
      final gone = expected.isEmpty || expected['deleted'] == true;
      expect(store.get(kind, id)?.fields, gone ? null : expected);
    }
    expect([...log.map((b) => b.stamp)]..sort((x, y) => y.compareTo(x)), log.map((b) => b.stamp));

    // What it remembers is what somebody who opens the file now would read. The last one is new.
    final at = stores.indexOf(store);
    final other = ChangeStore.open(databases[at < 0 ? 3 : at]);
    for (final kind in ['note', 'tag']) {
      List<Object?> all(ChangeStore store, {required bool evenDeleted}) => [
        for (final item in store.all(kind, evenDeleted: evenDeleted)) (item.id, '${item.fields}'),
      ];
      for (final evenDeleted in [true, false]) {
        expect(all(store, evenDeleted: evenDeleted), all(other, evenDeleted: evenDeleted));
      }
      expect(store.hasNone(kind), store.all(kind).isEmpty);
    }
  }

  void checkedUndo(ChangeStore store, Batch target) {
    final log = store.log();
    final UndoResult(:batch, :skipped) = store.undo(target.id);
    if (batch != null) everything[batch.id] = batch;
    for (final Change(:kind, :id, :patch) in target.changes) {
      final restored = batch?.changes.where((c) => c.kind == kind && c.id == id).firstOrNull?.patch;
      final onItem = [
        for (final b in log)
          if (b.changes.any((c) => c.kind == kind && c.id == id)) b,
      ];
      final kept = {
        for (final s in skipped)
          if (s.$1 == kind && s.$2 == id) s.$3,
      };
      final creator = onItem
          .where(
            (b) => b.changes.any(
              (c) =>
                  c.kind == kind && c.id == id && c.patch.keys.any((field) => field != 'deleted'),
            ),
          )
          .lastOrNull;
      if (creator?.id == target.id && patch['deleted'] != true) {
        // The batch created the item, so it goes whole or stays whole.
        if (restored != null) {
          expect(restored, {'deleted': true});
          expect(store.get(kind, id), isNull);
          expect(kept, isEmpty);
        } else if (kept.isNotEmpty) {
          expect(kept, patch.keys.toSet());
        }
        if (onItem.first.id == target.id) expect(restored, isNotNull);
        if (onItem.first.undoes == target.id) expect((restored, kept.length), (null, 0));
        if (onItem.first.undoes == null && onItem.first.id != target.id) expect(kept, isNotEmpty);
        continue;
      }
      if (patch.containsKey('deleted') && patch['deleted'] == null) {
        // The batch brought the item back, so it stays whole if anything has changed it since.
        final isChanged = onItem.first.id != target.id && onItem.first.undoes == null;
        if (isChanged || kept.isNotEmpty) {
          expect(restored, isNull);
          expect(kept, patch.keys.toSet());
          continue;
        }
      }
      for (final field in patch.keys) {
        final touching = [
          for (final b in log)
            for (final c in b.changes)
              if (c.kind == kind && c.id == id && c.patch.containsKey(field)) (b, c.patch[field]),
        ];
        final place = touching.indexWhere((t) => t.$1.id == target.id);
        final isRestored = restored?.containsKey(field) ?? false;
        final isSkipped = skipped.contains((kind, id, field));
        if (place == 0) expect(isRestored, isTrue);
        if (touching.first.$1.undoes == target.id) expect(isRestored || isSkipped, isFalse);
        if (touching.first.$1.undoes == null && place > 0) expect(isSkipped, isTrue);
        expect(isRestored && isSkipped, isFalse);
        if (isRestored) {
          expect(restored![field], place + 1 < touching.length ? touching[place + 1].$2 : null);
        }
      }
    }
  }

  for (var step = 0; step < 150; step++) {
    final store = pick(stores);
    switch (random.nextInt(10)) {
      case < 5:
        Batch? commit(Actor actor) => store.commit('Step $step', [
          for (var i = random.nextInt(3); i >= 0; i--)
            Change(pick(['note', 'tag']), pick(['1', '2', '3']), {
              for (var j = random.nextInt(3); j >= 0; j--) pick(['a', 'b', 'c']): pick(values),
              if (random.nextInt(6) == 0) 'deleted': pick([true, null]),
            }),
        ], actor: actor);
        final batch = switch (pick(Actor.values)) {
          Actor.agent => store.byAgent('Robot', () => commit(Actor.person)),
          final actor => commit(actor),
        };
        if (batch != null) everything[batch.id] = batch;
      case < 7:
        final log = store.log();
        // Mostly recent ones, as people do.
        if (log.isNotEmpty) checkedUndo(store, pick(log.take(pick([2, 5, 1000])).toList()));
      default:
        final from = pick(stores);
        final batches = [
          for (final batch in random.nextBool() ? from.since(store.known) : from.log())
            if (random.nextInt(3) > 0) batch,
        ]..shuffle(random);
        final held = {for (final b in store.log()) b.id};
        final fresh = {for (final b in batches) b.id}.difference(held).length;
        expect(store.receive(sent(batches)), fresh);
        if (random.nextBool()) expect(store.receive(batches), 0);
    }
    if (step % 10 == 0) stores.forEach(check);
  }

  // Two rounds are enough for everything to reach everyone.
  for (var round = 0; round < 2; round++) {
    for (final from in stores) {
      for (final to in stores) {
        sync(from, to);
      }
    }
  }
  final newcomer = open('d', db: databases[3], now: () => noon);
  for (final batch in sent(everything.values)..shuffle(random)) {
    expect(newcomer.receive([batch]), 1);
  }
  final all = [...stores, newcomer];
  final expected = contents(stores.first), rows = stateRows(databases.first);
  expect(stores.first.log(), hasLength(everything.length));
  for (final (i, store) in all.indexed) {
    check(store);
    expect(contents(store), expected);
    expect(stateRows(databases[i]), rows);
    for (final kind in ['note', 'tag']) {
      for (final id in ['1', '2', '3']) {
        expect(
          store.history(kind, id).map((b) => b.id),
          stores.first.history(kind, id).map((b) => b.id),
        );
      }
    }
    store.rebuild();
    expect(contents(store), expected);
    expect(stateRows(databases[i]), rows);
  }

  // The same undos have the same effect everywhere, whichever device they are made on.
  for (final target in (everything.values.toList()..shuffle(random)).take(20)) {
    final results = [
      for (final store in all)
        () {
          final UndoResult(:batch, :skipped) = store.undo(target.id);
          return (
            jsonEncode(batch?.toJson()['changes']),
            batch?.label,
            [for (final s in skipped) '$s'].join(),
          );
        }(),
    ];
    expect(results.toSet(), hasLength(1));
  }
}
