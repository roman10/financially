import 'dart:io';

import 'package:ledger/ledger.dart' show Ledger;
import 'package:flutter_test/flutter_test.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/ledger/sorting.dart';
import 'package:views/views.dart';

void main() {
  NamedLedger named(String name) => NamedLedger(id: name, name: name, kind: LedgerKind.household);
  final family = named('Family'), acme = named('Acme'), nori = named('Nori');
  late List<FilesTogether> files;
  setUp(() async {
    // Beancount files, because they are the easiest to make. What they are doesn't matter here.
    final dir = Directory.systemTemp.createTempSync('sorting_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final paths = ['${dir.path}/a.beancount', '${dir.path}/b.beancount'];
    for (final path in paths) {
      File(path).writeAsStringSync('');
    }
    final desk = LedgerDesk(Ledger.inMemory());
    addTearDown(desk.close);
    files = (await desk.change(ReadFiles(paths))).together;
  });

  Sorting sort(Belonging here, [List<(NamedLedger, Belonging)> others = const []]) =>
      Sorting.of(files.sublist(0, here.known.length), current: family, here: here, others: others);
  Belonging has(List<bool?> known, {bool isEmpty = false}) => (isEmpty: isEmpty, known: known);
  List<(String?, bool)> into(Sorting sorting) => [
    for (final of in sorting.files) (of.ledger?.name, of.isKnown),
  ];

  test('what is known here stays, also if another one has it too', () {
    final sorting = sort(has([true]), [
      (acme, has([true])),
    ]);
    expect(into(sorting), [('Family', true)]);
    expect(sorting.isAsked, isFalse);
  });

  test('what is known in another one goes there, once that is confirmed', () {
    for (final here in [
      has([false]),
      has([null]),
      has([false], isEmpty: true),
    ]) {
      final sorting = sort(here, [
        (acme, has([true])),
        (nori, has([null])),
      ]);
      expect(into(sorting), [('Acme', true)]);
      expect(sorting.isAsked, isTrue);
      expect(sorting.owner, acme);
    }
  });

  test('what nobody has is asked, but not in an empty ledger', () {
    final sorting = sort(has([false]), [
      (acme, has([false])),
    ]);
    expect(into(sorting), [(null, false)]);
    expect((sorting.isAsked, sorting.owner), (true, null));
    expect(
      sort(has([false], isEmpty: true), [
        (acme, has([false])),
      ]).isAsked,
      isFalse,
    );
  });

  test('without a number it is asked if more than one can have it', () {
    expect(
      sort(has([null]), [
        (acme, has([false])),
      ]).isAsked,
      isFalse,
    );
    expect(
      into(
        sort(has([null]), [
          (acme, has([null])),
        ]),
      ),
      [(null, false)],
    );
    expect(
      into(
        sort(has([false]), [
          (acme, has([null])),
        ]),
      ),
      [(null, false)],
    );
    expect(
      into(
        sort(has([false], isEmpty: true), [
          (acme, has([null])),
        ]),
      ),
      [(null, false)],
    );
    expect(
      into(
        sort(has([false]), [
          (acme, has([true])),
          (nori, has([true])),
        ]),
      ),
      [(null, false)],
    );
  });

  test('what has to be said comes first', () {
    final sorting = sort(has([true, false]), [
      (acme, has([false, false])),
    ]);
    expect(into(sorting), [(null, false), ('Family', true)]);
    expect((sorting.owner, sorting.count), (null, 2));
  });
}
