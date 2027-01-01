import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('agent_record_test'));
  tearDown(() => folder.deleteSync(recursive: true));

  final noon = DateTime(2026, 1, 1, 12);
  int add(Ledger ledger, String connection, String kind, String what) => ledger.agentRecord.add(
    time: noon,
    connection: connection,
    kind: kind,
    fields: {'what': what},
  );
  List<Object?> said(Iterable<AgentRecorded> all) => [for (final one in all) one.fields['what']];

  test('is kept in the file, newest first', () {
    final path = '${folder.path}/a.fin';
    var ledger = Ledger.open(path, key: 'secret');
    add(ledger, 'a', 'read', '1');
    final second = add(ledger, 'b', 'write', '2');
    add(ledger, 'a', 'read', '3');
    ledger.agentRecord.complete(second, {'what': '2, done'});
    ledger.close();

    ledger = Ledger.open(path, key: 'secret');
    addTearDown(ledger.close);
    final record = ledger.agentRecord;
    expect(said(record.latest()), ['3', '2, done', '1']);
    expect(record.latest().first.time, noon);
    expect(said(record.latest(connection: 'a')), ['3', '1']);
    expect(said(record.latest(kind: 'write')), ['2, done']);
    expect(said(record.latest(limit: 1)), ['3']);
    expect(said(record.latest(before: second)), ['1']);
    record.clear();
    expect(record.latest(), isEmpty);
    expect(add(ledger, 'a', 'read', '4'), greaterThan(second), reason: 'numbers never come again');
  });

  test('loses only the oldest of one connection and kind when that is too much', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final record = ledger.agentRecord;
    add(ledger, 'a', 'write', 'kept');
    add(ledger, 'b', 'read', 'kept');
    for (var i = 0; i < 20; i++) {
      add(ledger, 'a', 'read', '$i'.padLeft(89, '0'));
    }
    // Each of them has 100 characters.
    expect(record.trim(connection: 'a', kind: 'read', most: 2000), isNull);
    expect(record.trim(connection: 'a', kind: 'read', most: 1000), (count: 11, last: noon));
    expect(record.latest(connection: 'a', kind: 'read'), hasLength(9));
    expect(said(record.latest(connection: 'a', kind: 'read')).first, endsWith('19'));
    expect(said(record.latest(kind: 'write')), ['kept']);
    expect(said(record.latest(connection: 'b')), ['kept']);
  });

  test('says whether there were many in a time', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    for (var i = 0; i < 3; i++) {
      add(ledger, 'a', 'read', '$i');
    }
    const minute = Duration(minutes: 1);
    bool has(int count, [DateTime? from, DateTime? to]) => ledger.agentRecord.hasBetween(
      from ?? noon,
      to ?? noon,
      count,
      connection: 'a',
      kind: 'read',
    );
    expect([has(3), has(4)], [true, false]);
    expect(has(1, noon.add(minute), noon.add(minute)), isFalse);
    expect(has(1, noon.subtract(minute), noon.subtract(minute)), isFalse);
  });

  test('gives its space back when it is cleared', () {
    final file = File('${folder.path}/b.fin'), ledger = Ledger.open(file.path, key: 'secret');
    final much = 'x' * (1 << 20);
    for (var i = 0; i < 10; i++) {
      add(ledger, 'a', 'read', much);
    }
    ledger.agentRecord.clear();
    ledger.close();
    expect(file.lengthSync(), lessThan(1 << 20));
    final again = Ledger.open(file.path, key: 'secret');
    addTearDown(again.close);
    expect(again.agentRecord.latest(), isEmpty);
  });

  test('is no part of the ledger', () {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    add(ledger, 'a', 'read', '1');
    expect(ledger.changes.log(), isEmpty);
    expect(ledger.exportBeancount(), isNot(contains('read')));
    expect(ledger.local.version, 0);
  });
}
