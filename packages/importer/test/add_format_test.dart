import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../tool/add_format.dart';
import 'helpers.dart';

const _csv = '''
Savings account of Jane Example 111-222222-3
Date,Narration,Paid Out,Paid In,Balance
15/11/2030,SALARY,,"4,120.00","8,306.50"
16/11/2030,HILLSIDE RENT,"2,400.00",,"5,906.50"
17/11/2030,BRIGHT POWER,181.00,,"5,725.50"
''';

/// What the app saves for the file of somebody, or that file itself.
SharedFormat _shared(String text, {String bank = 'My Bank'}) {
  final table = tableToLabel(bytesOf(text))!;
  final labels = guessLabels(table).labels(bank: bank, isOwed: false, currency: 'SGD');
  final format = Format.parse('# Jane wrote this\n${labels.toToml(id: 'own.my-bank-1')}');
  return shareFormat(format, bytesOf(text))!;
}

void main() {
  late String package;
  late Directory folder;

  /// A copy of what the tool reads and writes, so that nothing here changes this package.
  setUp(() {
    folder = Directory.systemTemp.createTempSync('add-format');
    package = p.join(folder.path, 'importer');
    for (final part in [
      'formats',
      'test/fixtures',
      'lib',
      '../pdf_text/lib',
      '../picture_text/lib',
      '../picture_text/hook',
    ]) {
      final to = p.normalize(p.join(package, part));
      Directory(to).createSync(recursive: true);
      for (final file in Directory(part).listSync(recursive: true).whereType<File>()) {
        final copy = p.join(to, p.relative(file.path, from: part));
        Directory(p.dirname(copy)).createSync(recursive: true);
        file.copySync(copy);
      }
    }
    File('test/formats_test.dart').copySync(p.join(package, 'test/formats_test.dart'));
  });
  tearDown(() => folder.deleteSync(recursive: true));

  AddedFormat add(
    String format,
    String sample, {
    String id = 'xx.invented-test.account',
    String? bank,
    String? account,
    Set<String> without = const {},
  }) => AddedFormat.checked(
    package: package,
    id: id,
    format: format,
    sample: bytesOf(sample),
    bank: bank,
    account: account,
    without: without,
  );
  Matcher refuses(String because) =>
      throwsA(isA<CannotAdd>().having((e) => e.reason, 'reason', contains(because)));

  test('adds the format, its file, what is expected of that, and the format in the app', () {
    final shared = _shared(_csv);
    final added = add(shared.format, shared.sample, account: r'Assets:MyBank')..writeTo(package);
    String read(String path) => File(p.join(package, path)).readAsStringSync();
    final format = Format.parse(read('formats/xx.invented-test.account.toml'));
    expect(
      (format.id, format.bank, format.ledgerAccount),
      ('xx.invented-test.account', 'My Bank', 'Assets:MyBank'),
    );
    final file = readStatement(
      'x.csv',
      File(p.join(package, 'test/fixtures/xx.invented-test.account.csv')).readAsBytesSync(),
      formatsIn(p.join(package, 'formats')),
    );
    expect(file.format, format.id);
    expect(file.statements.single.rows, hasLength(3));
    expect(describe(file), describe(added.read));
    expect(
      read('test/formats_test.dart'),
      contains("  'xx.invented-test.account': [\n    'My Bank Assets:MyBank "),
    );
    expect(read('lib/src/built_in.g.dart'), contains("'xx.invented-test.account.toml': r"));
    expect(() => add(shared.format, shared.sample), refuses('already'));
  });

  test('makes a real file up, if somebody sends one after all', () {
    final added = add(_shared(_csv).format, _csv, without: {'Jane', 'Example'});
    for (final real in ['Jane', 'Example', '222222', 'HILLSIDE', '4,120.00', '15/11/2030']) {
      expect('${added.format}${added.sample}${added.report}', isNot(contains(real)));
    }
  });

  test('points out words that could be a name', () {
    expect(add(_shared(_csv).format, _csv).words, contains('Jane'));
  });

  test('refuses a file that the app reads already', () {
    final known = File('test/fixtures/sg.uob.card.csv').readAsStringSync();
    expect(() => add(testFormat(), known), refuses('already, with sg.uob.card'));
  });

  test('refuses a format that fits the files of another one', () {
    // Each column can also be called what DBS calls it.
    const names = {
      'Day': 'Transaction Date', 'Code': 'Transaction Code', 'What': 'Description', //
      'A': 'Transaction Ref1', 'B': 'Transaction Ref2', 'C': 'Transaction Ref3',
      'State': 'Status', 'Out': 'Debit Amount', 'In': 'Credit Amount',
    };
    final wide = testFormat(
      header: [for (final MapEntry(:key, :value) in names.entries) '["$key", "$value"]'].join(', '),
    ).replaceFirst('day = "Date"', 'day = "Day"').replaceFirst('text = "Details"', 'text = "What"');
    final file = '${names.keys.join(',')}\n2030-03-01,,RENT,,,,,5.00,\n';
    expect(() => add(wide, file), refuses('sg.dbs.account.v4.csv can’t be read any more'));
  });

  test('refuses a bank that is spelled in another way here', () {
    final shared = _shared(_csv, bank: 'dbs');
    expect(() => add(shared.format, shared.sample), refuses('--bank "DBS"'));
    final added = add(shared.format, shared.sample, bank: 'DBS');
    expect(added.notes, contains(contains('calls the bank “dbs”')));
  });

  test('refuses what it can’t check, and says why', () {
    final shared = _shared(_csv);
    expect(() => add('id = ', shared.sample), refuses('mistake'));
    expect(() => add(shared.format, 'a,b\n1,2\n'), refuses('doesn’t read'));
    for (final id in ['own.bank', '../bank.x', 'bank', 'XX.bank', 'xx..bank']) {
      expect(() => add(shared.format, shared.sample, id: id), refuses('can’t be an id'));
    }
    expect(
      () => AddedFormat.checked(
        package: package,
        id: 'xx.a',
        format: shared.format,
        sample: Uint8List(3 * 1024 * 1024),
      ),
      refuses('too large'),
    );
  });

  test('says so if no balance proves the amounts', () {
    const file = 'Date,Details,Out,In\n2030-03-01,RENT,5.00,\n';
    expect(add(testFormat(), file).notes, contains(startsWith('No balance proves')));
  });
}
