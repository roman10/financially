import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const key = "K7QF-it's-a-key";

void main() {
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('encryption_test');
    path = p.join(dir.path, 'a.fin');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void fill(Ledger ledger) {
    ledger.enter(
      'Added lunch',
      Transaction(
        Head(Day(2030, 3, 12)),
        flag: '*',
        payee: 'Tiffin Corner',
        postings: [
          Posting('Expenses:Food', number: Decimal.parse('12.50'), currency: 'SGD'),
          Posting('Assets:Cash', number: Decimal.parse('-12.50'), currency: 'SGD'),
        ],
      ),
    );
    ledger.importStatements([
      StatementFile(
        name: 'kestrel.csv',
        bytes: utf8.encode('Kestrel Bookshop,4.20'),
        format: 'kestrel',
        statements: const [],
        problems: const [],
      ),
    ]);
  }

  /// Everything on disk, with what SQLite keeps beside the file while it is open.
  String onDisk() =>
      [for (final file in dir.listSync().whereType<File>()) latin1.decode(file.readAsBytesSync())]
          .join();

  Iterable<String?> payees(Ledger ledger) =>
      ledger.entries.whereType<Transaction>().map((entry) => entry.payee);

  test('nothing on disk can be read without the key', () {
    const secrets = ['Tiffin', 'Kestrel', 'Expenses', 'CREATE TABLE', 'SQLite format'];
    final plain = Ledger.open(path);
    fill(plain);
    for (final secret in secrets) {
      expect(onDisk(), contains(secret));
    }
    plain.close();
    dir.listSync().forEach((file) => file.deleteSync());

    final ledger = Ledger.open(path, key: key);
    fill(ledger);
    expect(dir.listSync(), hasLength(greaterThan(1)), reason: 'The log is beside the file.');
    for (final secret in secrets) {
      expect(onDisk(), isNot(contains(secret)));
    }
    ledger.close();
    for (final secret in secrets) {
      expect(onDisk(), isNot(contains(secret)));
    }
  });

  test('an empty key is refused, because nothing would be encrypted', () {
    expect(() => Ledger.open(path, key: ''), throwsA(isA<WrongKeyException>()));
    expect(File(path).existsSync(), isFalse);
  });

  test('only the key opens it', () {
    final ledger = Ledger.open(path, key: key);
    fill(ledger);
    final file = ledger.changes.all('file').single.id;
    ledger.close();
    final before = File(path).readAsBytesSync();

    expect(() => Ledger.open(path, key: 'K7QF'), throwsA(isA<WrongKeyException>()));
    expect(
      () => Ledger.open(path),
      throwsA(
        isA<FormatException>().having((e) => e.message, 'message', contains('the app has locked')),
      ),
    );
    expect(File(path).readAsBytesSync(), before);

    final again = Ledger.open(path, key: key);
    addTearDown(again.close);
    expect(payees(again), contains('Tiffin Corner'));
    expect(utf8.decode(again.fileBytes(file) ?? Uint8List(0)), contains('Kestrel'));
  });

  test('a ledger without a key opens as before, and no key opens it', () {
    final ledger = Ledger.open(path);
    fill(ledger);
    ledger.close();
    final before = File(path).readAsBytesSync();
    expect(latin1.decode(before), startsWith('SQLite format 3'));

    expect(() => Ledger.open(path, key: key), throwsA(isA<WrongKeyException>()));
    expect(File(path).readAsBytesSync(), before);
    final again = Ledger.open(path);
    addTearDown(again.close);
    expect(payees(again), contains('Tiffin Corner'));
  });
}
