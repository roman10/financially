import 'dart:convert';
import 'dart:io';

import 'package:ledger/src/beancount/loader.dart';
import 'package:ledger/src/beancount/parser.dart';
import 'package:ledger/src/model.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('beancount_loader'));
  tearDown(() => folder.deleteSync(recursive: true));

  void write(String name, String text) => File(p.join(folder.path, name))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  ParsedFile load([String name = 'main.beancount']) => loadBeancount(p.join(folder.path, name));

  String nameOf(String source) => p.relative(source, from: folder.path);

  List<(String, String?, int?)> problems(ParsedFile file) => [
    for (final x in file.problems) (x.code, x.source == null ? null : nameOf(x.source!), x.line),
  ];

  List<String> events(ParsedFile file) => [
    for (final e in file.entries)
      if (e.value case Event(:final value)) value,
  ];

  String event(String value, {String day = '2026-01-02'}) => '$day event "n" "$value"\n';

  test('includes are relative to the file that names them', () {
    write('main.beancount', 'include "sub/a.beancount"\n${event('main', day: '2026-01-03')}');
    write('sub/a.beancount', 'include "deep/b.beancount"\ninclude "../c.beancount"\n${event('a')}');
    write('sub/deep/b.beancount', event('b', day: '2026-01-01'));
    write('c.beancount', event('c', day: '2026-01-04'));
    final file = load();
    expect(file.problems, isEmpty);
    expect(events(file), ['b', 'a', 'main', 'c']);
    expect(nameOf(file.entries.first.source), 'sub/deep/b.beancount');
  });

  test('wildcards', () {
    for (final name in ['a1', 'a2', 'b1', '.hidden', 'x/c', 'x/y/d', '.git/e']) {
      write('all/$name.beancount', event(name));
    }
    write('all/a3.txt', event('not a match'));
    Set<String> found(String pattern) {
      write('main.beancount', 'include "$pattern"');
      final file = load();
      expect(file.problems, isEmpty, reason: pattern);
      return events(file).toSet();
    }

    expect(found('all/*.beancount'), {'a1', 'a2', 'b1'});
    expect(found('all/a?.beancount'), {'a1', 'a2'});
    expect(found('all/[ab]1.beancount'), {'a1', 'b1'});
    expect(found('all/a[!1].beancount'), {'a2'});
    expect(found('all/**/*.beancount'), {'a1', 'a2', 'b1', 'x/c', 'x/y/d'});
    expect(found('*/x/*.beancount'), {'x/c'});
  });

  test('wildcards follow links to folders, but not in circles', () {
    write('all/a.beancount', event('a'));
    write('elsewhere/b.beancount', event('b'));
    Link(p.join(folder.path, 'all/link')).createSync('../elsewhere');
    Link(p.join(folder.path, 'all/circle')).createSync('.');
    write('main.beancount', 'include "all/**/*.beancount"');
    final file = load();
    expect(file.problems, isEmpty);
    expect(events(file), unorderedEquals(['a', 'b']));
  });

  test('a link to a file that is gone is reported', () {
    write('all/a.beancount', event('a'));
    Link(p.join(folder.path, 'all/b.beancount')).createSync('gone');
    write('main.beancount', 'include "all/*.beancount"');
    final file = load();
    expect(events(file), ['a']);
    expect(problems(file), [('missing-file', 'all/b.beancount', null)]);
  });

  test('a file that is missing is reported where it is named', () {
    write('main.beancount', '\ninclude "gone.beancount"\ninclude "[z-a]*.b"\n${event('main')}');
    final file = load();
    expect(events(file), ['main']);
    expect(problems(file), [
      ('missing-file', 'main.beancount', 2),
      ('missing-file', 'main.beancount', 3),
    ]);
    expect(problems(load('nowhere.beancount')), [('missing-file', 'nowhere.beancount', null)]);
  });

  test('a file is read once, even in a circle', () {
    write('main.beancount', 'include "a.beancount"\ninclude "./x/../a.beancount"\n');
    write('a.beancount', 'include "main.beancount"\n${event('a')}');
    final file = load();
    expect(events(file), ['a']);
    expect(problems(file), [
      ('repeated-include', 'main.beancount', 2),
      ('repeated-include', 'a.beancount', 1),
    ]);
  });

  test('entries on one day go by kind, then line, then file', () {
    write('main.beancount', '''
include "a.beancount"
${event('main 2')}2026-01-02 close Assets:Cash
''');
    write('a.beancount', '''
${event('a 1')}${event('a 2')}${event('a 3')}2026-01-02 open Assets:Cash
''');
    final file = load();
    expect(file.entries.first.value, isA<Open>());
    expect(events(file), ['a 1', 'main 2', 'a 2', 'a 3']);
    expect(file.entries.last.value, isA<Close>());
  });

  test('settings count only in the main file, apart from the currencies', () {
    write('main.beancount', '''
option "title" "Mine"
option "operating_currency" "SGD"
plugin "a.b"
include "a.beancount"
''');
    write('a.beancount', '''
; about the title
option "title" "Theirs"
option "operating_currency" "SGD"
option "operating_currency" "USD"
plugin "a.b"
plugin "c.d"
not a setting
''');
    final file = load();
    expect(
      [
        for (final s in file.settings)
          switch (s.value) {
            Option(:final name, :final value) => '$name $value',
            Plugin(:final module) => module,
            RawSetting(:final text) => text,
          },
      ],
      ['title Mine', 'operating_currency SGD', 'a.b', 'operating_currency USD', 'not a setting'],
    );
    expect(problems(file), [
      ('unreadable-line', 'a.beancount', 7),
      ('ignored-setting', 'a.beancount', 2),
      ('ignored-setting', 'a.beancount', 6),
    ]);
    expect(file.trailing, ['; about the title']);
  });

  test('tags switched on in one file do not reach another', () {
    write('main.beancount', 'pushtag #t\ninclude "a.beancount"\n2026-01-02 * "main"\npoptag #t\n');
    write('a.beancount', '2026-01-02 * "a"\n');
    expect(
      [for (final e in load().entries) (nameOf(e.source), e.value.head.tags.length)],
      [('a.beancount', 0), ('main.beancount', 1)],
    );
  });

  test('document paths keep pointing at the same file', () {
    write('main.beancount', 'include "sub/a.beancount"\n2026-01-01 document Assets:Cash "m.pdf"\n');
    write('sub/a.beancount', '''
2026-01-02 document Assets:Cash "a.pdf"
2026-01-03 document Assets:Cash "../b.pdf"
2026-01-04 document Assets:Cash "/tmp/c.pdf"
''');
    expect(
      [for (final e in load().entries) (e.value as Document).path],
      ['m.pdf', 'sub/a.pdf', 'b.pdf', '/tmp/c.pdf'],
    );
  });

  test('a file that is not UTF-8 is read as Latin-1 and reported', () {
    File(p.join(folder.path, 'main.beancount')).writeAsBytesSync(latin1.encode(event('Café')));
    final file = load();
    expect(events(file), ['Café']);
    expect(problems(file), [('not-utf8', 'main.beancount', null)]);
  });
}
