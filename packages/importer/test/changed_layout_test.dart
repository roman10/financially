import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final all = {for (final format in builtInFormats()) format.id: format};

  Uint8List fixture(String name) => File('test/fixtures/$name.csv').readAsBytesSync();

  /// What the app makes of the fixture [name] if [old] is all it knows of that bank.
  ChangedLayout? changed(String name, String old) {
    final table = tableToLabel(fixture(name))!;
    return changedLayout(table, guessLabels(table), [all[old]!]);
  }

  List<String> read(String name, Labels labels) {
    final Labelled(:read, :needs) = readLabelled('$name.csv', fixture(name), labels, id: 'own.x');
    expect(needs, isEmpty);
    return describe(read!);
  }

  group('real changes of a layout', () {
    test('a column with another name keeps the account, the balance and the purchase', () {
      final found = changed('sg.uob.card.v2', 'sg.uob.card')!;
      expect(found.before.id, 'sg.uob.card');
      expect(found.gone, hasLength(3));
      expect(read('sg.uob.card.v2', found.labels), [
        'UOB Liabilities:UOB:Card 1111222233334444 SGD unproven',
        startsWith('start of 2030-03-12: -60.00'),
        contains('-20.50 | Example Cafe'),
        contains('136.80 | PAYMENT RECEIVED'),
        contains('-39.50 | Invented Books'),
      ]);
    });

    test('a new description is read, and what isn’t posted is left out', () {
      final found = changed('sg.dbs.account.v3', 'sg.dbs.account')!;
      expect(found.added, containsAll(['Description', 'Status']));
      final lines = read('sg.dbs.account.v3', found.labels);
      expect(lines.first, startsWith('DBS Assets:DBS 1112222225 SGD'));
      expect(lines, contains(contains('EXAMPLE CAFE SINGAPORE')));
      expect(lines, contains(startsWith('line 11 pending-row')));
      expect(lines, isNot(contains(contains('INVENTED BOOKS'))));
    });

    test('a currency that isn’t there any more is for the person to say', () {
      final labels = changed('sg.dbs.account.v2', 'sg.dbs.account')!.labels;
      expect(labels.needs, ['A currency is three capital letters, such as SGD.']);
      final lines = read('sg.dbs.account.v2', labels.changed(currency: 'SGD'));
      expect(lines.first, startsWith('DBS Assets:DBS 111222223 SGD'));
      expect(lines, contains(contains('75.00 | ICT Incoming PayNow From: EXAMPLE PERSON Lunch')));
    });

    test('a column can say the currency instead of a line above the rows', () {
      final labels = changed('sg.dbs.account.v3', 'sg.dbs.account')!.labels;
      final columns = [...labels.columns];
      columns[labels.names.indexOf('Currency')] = ColumnLabel.currency;
      final said = labels.changed(columns: columns, clearCurrency: true);
      expect(read('sg.dbs.account.v3', said).first, startsWith('DBS Assets:DBS 1112222225 SGD'));
    });

    test('the day of a purchase isn’t taken for the day the bank counts from', () {
      final labels = changed('sg.uob.card.v3', 'sg.uob.card.v2')!.labels;
      expect(labels.needs, contains('Say which column has the date.'));
    });

    test('more columns than before change nothing', () {
      final found = changed('wise.balance.v2', 'wise.balance')!;
      expect(found.gone, isEmpty);
      expect(read('wise.balance.v2', found.labels).first, 'Wise Assets:Wise  SGD addsUp');
    });
  });

  test('whatever the labels are, they make a format', () {
    for (final file in Directory('test/fixtures').listSync().whereType<File>()) {
      final bytes = file.readAsBytesSync(), table = tableToLabel(bytes)!;
      final guess = guessLabels(table);
      final names = file.uri.pathSegments.last;
      void check(Labels labels, String what) {
        // What a person would still say.
        final said = labels.changed(
          day: labels.day.isEmpty ? guess.days.firstOrNull?.pattern : null,
          currency: labels.currency == '' ? 'SGD' : null,
        );
        for (final isOwed in [true, false]) {
          for (final some in [said, said.changed(clearAccount: true, clearBalance: true)]) {
            final labels = some.changed(isOwed: isOwed, skip: ['^Total,'], carriesOn: isOwed);
            if (labels.needs.isNotEmpty) continue;
            expect(() => Format.parse(labels.toToml(id: 'own.x')), returnsNormally, reason: what);
          }
        }
      }

      check(guess.labels(bank: 'Example', isOwed: false, currency: 'SGD'), names);
      for (final format in all.values) {
        if (changedLayout(table, guess, [format])?.labels case final labels?) {
          check(labels, '$names from ${format.id}');
        }
      }
    }
  });

  const old = '"Date", "Details", "Out", "In", "Kind"';
  Labels? repaired(String format, String csv) {
    final table = tableToLabel(bytesOf(csv))!;
    return changedLayout(table, guessLabels(table), [Format.parse(format)])?.labels;
  }

  const csv = '''
Account Number:,111-222222-3
Date,Details,Out,In,Kind,Place
2030-03-01,SALARY,,1200.00,Done,Here
2030-03-28,EXAMPLE CAFE,30.00,,Done,Here
2030-03-29,BOOKS,12.00,,Reversed,Here
Total,2,,,,
''';
  final strict = testFormat(
    header: old,
    find: "account = '^Account Number:,([\\d-]+)'",
    tables: "[rows]\nskip = ['^Total,']\n[expect]\nKind = [\"Done\"]",
  );

  test('what only the format knew still counts', () {
    final labels = repaired(strict, csv)!;
    final result = readLabelled('new.csv', bytesOf(csv), labels, id: 'own.x');
    expect(describe(result.read!), [
      'Test Bank Assets:Test 1112222223 SGD noBalance',
      '3 2030-03-01 1200.00 | SALARY',
      '4 2030-03-28 -30.00 | EXAMPLE CAFE',
      'line 5 unreadable-row: This line has “Reversed” where only “Done” is understood.',
    ]);
    // Neither the number nor the name of the file is kept with the format.
    expect(result.toml, isNot(contains('222222')));
    expect(result.toml, isNot(contains('new.csv')));
  });

  test('a format isn’t used without a column that it needs to check rows', () {
    expect(repaired(strict, csv.replaceFirst('Kind', 'Sort')), isNull);
  });

  test('a file of another bank isn’t taken for a changed one', () {
    const other = '''
Date,Memo,Value,Place,Total
2030-03-01,SALARY,1200.00,Here,1200.00
2030-03-28,EXAMPLE CAFE,-30.00,Here,1170.00
''';
    expect(repaired(strict, other), isNull);
    // With the same names it can be, unless the number of the account is nowhere.
    expect(repaired(strict, csv.replaceFirst('Account Number:,111-222222-3\n', '')), isNull);
  });

  test('the number of the account can have moved', () {
    final moved = csv.replaceFirst('Account Number:,', 'Your account,');
    final labels = repaired(strict, moved)!;
    final result = readLabelled('new.csv', bytesOf(moved), labels, id: 'own.x');
    expect(describe(result.read!).first, 'Test Bank Assets:Test 1112222223 SGD noBalance');
  });

  test('another line of names can’t be chosen by mistake', () {
    final labels = repaired(strict, csv)!.changed(names: ['One', 'Two', 'Three']);
    expect(labels.needs, [startsWith('This line doesn’t have the names that a file of Test Bank')]);
  });
}
