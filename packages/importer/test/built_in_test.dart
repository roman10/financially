import 'dart:io';

import 'package:importer/importer.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../tool/embed_formats.dart';
import 'helpers.dart';

void main() {
  test(
    'the formats in the app are the ones in formats/, and it notices when it reads files anew',
    () {
      expect(
        File(builtInFile).readAsStringSync(),
        embed('.'),
        reason: 'Run “dart run tool/embed_formats.dart”.',
      );
    },
  );

  test('each file is named after its format', () {
    final names = [
      for (final f in Directory('formats').listSync())
        if (p.extension(f.path) == '.toml') p.basenameWithoutExtension(f.path),
    ];
    expect([for (final f in builtInFormats()) f.id], unorderedEquals(names));
  });

  group('a person’s own formats', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('formats'));
    tearDown(() => folder.deleteSync(recursive: true));
    void write(String name, String text) => File(p.join(folder.path, name)).writeAsStringSync(text);

    test('are the TOML files in the folder', () {
      write('b.toml', testFormat(id: 'b'));
      write('a.TOML', testFormat(id: 'a'));
      write('notes.txt', 'not a format');
      expect([for (final f in formatsIn(folder.path)) f.id], ['a', 'b']);
    });

    test('are none without a folder', () {
      expect(formatsIn(p.join(folder.path, 'missing')), isEmpty);
    });

    test('replace a built-in one with the same id', () {
      write('mine.toml', testFormat(id: 'wise.balance'));
      write('new.toml', testFormat(id: 'xx.new'));
      final all = mergeFormats(builtInFormats(), formatsIn(folder.path));
      expect(all, hasLength(builtInFormats().length + 1));
      expect(all.singleWhere((f) => f.id == 'wise.balance').bank, 'Test Bank');
    });

    test('with a mistake are named', () {
      write('mine.toml', 'id = "mine"');
      expect(
        () => formatsIn(folder.path),
        throwsA(isFormatException.having((e) => e.message, 'message', startsWith('mine.toml: '))),
      );
    });

    test('can’t share an id', () {
      write('a.toml', testFormat(id: 'same'));
      write('b.toml', testFormat(id: 'same'));
      expect(
        () => formatsIn(folder.path),
        throwsA(
          isFormatException.having(
            (e) => e.message,
            'message',
            'b.toml: “id” is same, which a.toml already has.',
          ),
        ),
      );
    });

    test('that aren’t text are named', () {
      File(p.join(folder.path, 'x.toml')).writeAsBytesSync([0xff, 0xfe, 0xfd]);
      expect(
        () => formatsIn(folder.path),
        throwsA(
          isFormatException.having(
            (e) => e.message,
            'message',
            'x.toml: this file can’t be read as text.',
          ),
        ),
      );
    });
  });
}
