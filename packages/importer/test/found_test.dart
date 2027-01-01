import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'xlsx_writer.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('found_test'));
  tearDown(() => folder.deleteSync(recursive: true));
  String write(String name, [String text = 'a']) =>
      (File(p.join(folder.path, name))
            ..createSync(recursive: true)
            ..writeAsStringSync(text))
          .path;

  test('files are found once, by name, folder after folder', () async {
    final b = write('b.csv'), books = write('books.txt', '2030-01-01 open Assets:Tin\n');
    write('a/2.PDF');
    write('a/1.xlsx');
    write('a/.hidden.csv');
    write('a/photo.jpg');
    write('c.csv');
    Link(p.join(folder.path, 'a', 'again.csv')).createSync(b);
    Link(p.join(folder.path, 'a', 'nowhere.csv')).createSync(p.join(folder.path, 'gone'));
    Link(p.join(folder.path, 'a', 'round')).createSync(folder.path);

    final all = await Found.search([folder.path]);
    // The file is met first through its link.
    expect(all.bankFiles.values, ['a/1.xlsx', 'a/2.PDF', 'a/again.csv', 'c.csv']);
    expect(all.otherKinds, {'.jpg': 1, '.txt': 1});
    expect(all.unreadable, [('a/nowhere.csv', 'this link leads nowhere.')]);

    final named = await Found.search([b, books, p.join(folder.path, 'a'), 'gone.csv', b]);
    expect(named.beancount, [books]);
    expect(named.missing, ['gone.csv']);
    expect(named.bankFiles.keys.first, b);
    expect((await Found.search([b], areApart: true)).bankFiles, {b: 'b.csv'});
  });

  test('other things go on meanwhile, and can stop it', () async {
    for (var i = 0; i < 300; i++) {
      write('$i/file.csv');
    }
    var checks = 0, isStopped = false;
    Timer.run(() => isStopped = true);
    await expectLater(
      Found.search([folder.path], check: () => isStopped ? throw StateError('Stop') : checks++),
      throwsStateError,
    );
    expect(checks, lessThan(300));
  });

  test('a ZIP file is like a folder of the bank files in it', () {
    List<String> names(Map<String, Object> files) => [
      for (final (name, _) in unpacked('march.zip', zip(files))) name,
    ];
    final both = unpacked(
      'a/march.zip',
      zip({'usd.csv': 'b', 'in/sgd.CSV': 'a', 'read me.txt': ''}),
    );
    expect(
      [for (final (name, bytes) in both) (name, String.fromCharCodes(bytes))],
      [('a/march.zip/in/sgd.CSV', 'a'), ('a/march.zip/usd.csv', 'b')],
    );
    expect(names({'../../a.csv': '', '/b.csv': '', r'c\d.csv': ''}), [
      'march.zip/a.csv',
      'march.zip/b.csv',
      'march.zip/c/d.csv',
    ]);
    expect(names({'a.csv': '', '__MACOSX/._a.csv': '', '.b.csv': ''}), ['march.zip/a.csv']);
    expect(
      () => names({'photo.jpg': ''}),
      throwsA(isA<NotRecognised>().having((e) => e.isUnknown, 'isUnknown', isFalse)),
    );
  });

  test('what is no ZIP file, or can’t be opened, stays as it is', () {
    void isKept(List<int> bytes) {
      final file = Uint8List.fromList(bytes);
      expect(unpacked('march', file), [('march', file)]);
    }

    isKept([]);
    isKept('Day,Amount'.codeUnits);
    isKept(xlsx([]));
    final whole = zip({'a.csv': 'Day,Amount'});
    isKept(whole.sublist(0, whole.length - 5));
    isKept(zip({'a.csv': 'Day,Amount'}, sizes: {'a.csv': 3}));
    // Its list says that it has a password.
    final list = String.fromCharCodes(whole).indexOf('PK\x01\x02');
    isKept([...whole]..[list + 8] = 1);
  });

  test('a ZIP file is found in a folder, unless it is far too large for a bank', () async {
    write('march.zip');
    File(p.join(folder.path, 'photos.zip')).openSync(mode: FileMode.write)
      ..truncateSync(33 << 20)
      ..closeSync();
    final all = await Found.search([folder.path]);
    expect(all.bankFiles.values, ['march.zip']);
    expect(all.otherKinds, {'.zip': 1});
  });
}
