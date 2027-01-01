import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

import 'bank_statements.dart';

void main() {
  test('what only this device needs stays in its file, and goes nowhere else', () {
    final folder = Directory.systemTemp.createTempSync('local');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/a.fin';
    var ledger = Ledger.open(path);
    final before = ledger.local.version;
    ledger.local.put('thing', {
      'b': {'size': 2},
      'a': {'size': 1},
    });
    expect(ledger.local.version, isNot(before));
    expect(ledger.changes.log(), isEmpty);
    ledger.close();

    ledger = Ledger.open(path);
    addTearDown(ledger.close);
    expect(ledger.local.all('thing'), {
      'a': {'size': 1},
      'b': {'size': 2},
    });
    ledger.local.put('thing', {
      'a': null,
      'b': {'size': 3},
    });
    expect(ledger.local.get('thing', 'a'), isNull);
    expect(ledger.local.get('thing', 'b'), {'size': 3});
    expect(ledger.local.all('other'), isEmpty);

    final other = Ledger.inMemory();
    addTearDown(other.close);
    exchange(ledger, other);
    expect(other.local.all('thing'), isEmpty);
    expect(ledger.exportBeancount(), isNot(contains('size')));
  });

  test('it saves all of it or nothing', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    expect(
      () => ledger.local.put('thing', {
        'a': {'size': 1},
        'b': {'size': Object()},
      }),
      throwsA(anything),
    );
    expect(ledger.local.all('thing'), isEmpty);
  });
}
