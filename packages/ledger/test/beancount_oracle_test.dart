/// Asks the installed Beancount whether files mean the same after we read and write them.
/// Skipped where Beancount or the private comparison script is missing: see oracle.dart.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ledger/src/beancount/loader.dart';
import 'package:ledger/src/beancount/printer.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'oracle.dart' as beancount;

void main() {
  final skip = beancount.without([beancount.python]);

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('beancount_oracle'));
  tearDown(() => folder.deleteSync(recursive: true));

  void check(String original, {int errors = 0}) {
    final file = loadBeancount(original);
    final written = File(p.join(folder.path, 'written.beancount'))
      ..writeAsStringSync(
        printBeancount(
          settings: [for (final s in file.settings) s.value],
          entries: [for (final e in file.entries) e.value],
          trailing: file.trailing,
        ),
      );
    final result = Process.runSync(beancount.python, [
      beancount.oracle,
      'same',
      original,
      written.path,
    ]);
    final answer = jsonDecode(result.stdout as String) as Map<String, Object?>;
    expect(answer['only_in_a'], 0);
    expect(answer['only_in_b'], 0);
    expect(answer['same_order'], true);
    expect(answer['options_differ'], isEmpty);
    expect(answer['errors'], [errors, errors]);
    final [before, after] = answer['entries'] as List;
    expect(before, after);
    expect(before, greaterThan(0));
  }

  test(
    'every feature',
    () => check(p.join(beancount.package, 'test/fixtures/torture.beancount')),
    skip: skip,
  );

  test('a file with includes', () {
    void write(String name, String text) => File(p.join(folder.path, name))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    write('main.beancount', '''
option "operating_currency" "SGD"
include "accounts.beancount"
include "years/*.beancount"
2026-01-03 * "main 4"
2026-01-03 * "main 5"
''');
    write('accounts.beancount', '''
option "operating_currency" "USD"
option "title" "Has no effect here"
2026-01-01 open Assets:Cash
2026-01-01 open Expenses:Food
''');
    for (var i = 12; i > 0; i--) {
      write('years/$i.beancount', '''
2026-01-03 * "file $i"
  Assets:Cash  -$i SGD
  Expenses:Food
2026-01-03 * "file $i again"
2026-01-03 note Assets:Cash "file $i"
''');
    }
    check(p.join(folder.path, 'main.beancount'));
  }, skip: skip);

  test('the example ledger that comes with Beancount', () {
    final example = p.join(folder.path, 'example.beancount');
    final made = Process.runSync(beancount.example, ['-o', example]);
    expect(made.exitCode, 0);
    check(example);
  }, skip: skip);
}
