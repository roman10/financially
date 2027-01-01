import 'dart:io';
import 'dart:math';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const csv = '''
Savings account of Jane Example 111-222222-3
Ledger Balance as at 31 Mar 2030,"11,993.00"

Date,Narrative,Amount,Card of Jane
01/03/2030,SALARY,"12,000.00",x
28/03/2030,EXAMPLE CAFE,-3.50,x
29/03/2030,EXAMPLE CAFE,-3.50,x
Total for Jane Example,,"11,993.00",
''';

/// The format that a person's labels make for [text].
Format labelled(String text) {
  final table = tableToLabel(bytesOf(text))!;
  final labels = guessLabels(table).labels(bank: 'My Bank', isOwed: false, currency: 'SGD');
  final skip = [?patternForLine(table.lines.last, separator: ',')];
  final toml = labels.changed(skip: skip).toToml(id: 'own.my-bank-123456');
  // Whatever a person writes into their own file is only for them.
  return Format.parse('# Jane’s number is 99887766\n$toml');
}

SharedFormat share(String text, {Set<String> without = const {}, int seed = 1}) =>
    shareFormat(labelled(text), bytesOf(text), without: without, random: Random(seed))!;

void main() {
  test('the format reads the sample, whose rows and account are made up', () {
    final shared = share(csv);
    expect(shared.problem, isNull);
    expect(shared.rows, 3);
    expect(shared.name, 'my-bank');
    final format = Format.parse(shared.format);
    expect(format.id, 'my-bank');
    final read = readStatement('my-bank.csv', bytesOf(shared.sample), [format]);
    expect(read.statements.single.account.number, isNot('1112222223'));
    expect(read.statements.single.account.number, hasLength(10));
    for (final real in ['222222', 'SALARY', 'CAFE', '12,000.00', '/03/2030']) {
      expect(shared.sample, isNot(contains(real)));
    }
    for (final real in ['222222', '11,993', '99887766', 'Jane’s']) {
      expect(shared.format, isNot(contains(real)));
    }
  });

  test('points out the words that could be a name, and not those of any bank', () {
    expect(share(csv).words, containsAll(['Jane', 'Example', 'Narrative']));
    expect(share(csv).words, isNot(contains('Savings')));
    expect(share(csv).words, isNot(contains('Date')));
  });

  test('leaves words out of both files, and the format still reads them', () {
    final shared = share(csv, without: {'jane', 'Example'});
    expect(shared.problem, isNull);
    expect(shared.rows, 3);
    for (final text in [shared.format, shared.sample]) {
      expect(text, isNot(contains('Jane')));
      expect(text, isNot(contains('Example')));
      expect(text, contains('Column 4'));
    }
    expect(shared.format, contains('^Savings account of .*? '));
    // They can still be put back.
    expect(shared.words, containsAll(['Jane', 'Example']));
  });

  test('without the names it still reads the file of somebody else', () {
    final plain = csv.replaceFirst('Card of Jane', 'Card');
    final format = Format.parse(share(plain, without: {'Jane', 'Example'}).format);
    final other = plain
        .replaceAll('Jane Example', 'Mary Ann Invented')
        .replaceFirst('111-', '333-');
    final read = readStatement('b.csv', bytesOf(other), [format]);
    expect(read.statements.single.account.number, '3332222223');
    expect(read.statements.single.rows, hasLength(3));
    expect(read.problems.where((p) => p.code == StatementFile.unreadRow), isEmpty);
  });

  test('a group of a pattern isn’t taken for a word', () {
    final format = Format.parse(testFormat(tables: '[rows]\nskip = ["^(?:Jane|Zed) "]'));
    final file = bytesOf('Date,Details,Out,In\n2030-03-01,RENT,,5.00\nJane x,,,\n');
    final shared = shareFormat(format, file, without: {'Jane'})!;
    expect(shared.format, contains('^(?:.*?|Zed) '));
    expect(shared.words, containsAll(['Jane', 'Zed']));
  });

  test('a pattern with no word left is gone, instead of fitting every line', () {
    final text = csv.replaceFirst('Total for Jane Example', 'Jane');
    final shared = share(text, without: {'Jane'});
    expect(Format.parse(shared.format).rows.skip, isEmpty);
    expect(shared.rows, 3);
  });

  test('a number in the name of a column is always left out', () {
    final text = csv.replaceFirst('Narrative', 'Card 12345678');
    final shared = share(text);
    expect('${shared.format}${shared.sample}', isNot(contains('12345678')));
    expect(shared.problem, isNull);
  });

  test('says so if the format can’t read a made-up file', () {
    final format = Format.parse(testFormat(tables: '[expect]\nDetails = ["RENT PAID"]'));
    final file = bytesOf('Date,Details,Out,In\n2030-03-01,SALARY,,5.00\n');
    expect(shareFormat(format, file)!.problem, contains('nothing to share'));
  });

  test('a word that the rows have to have can be left out only with those rows', () {
    final format = Format.parse(testFormat(tables: '[expect]\nDetails = ["RENT JANE", "FEE"]'));
    final file = bytesOf('Date,Details,Out,In\n2030-03-01,RENT JANE,,5.00\n2030-03-02,FEE,,5.00\n');
    final whole = shareFormat(format, file)!;
    expect(whole.problem, isNull);
    expect(whole.words, contains('JANE'));
    final less = shareFormat(format, file, without: {'JANE'})!;
    expect('${less.format}${less.sample}', isNot(contains('JANE')));
    expect(less.problem, isNotNull);
  });

  test('leaves out what a code is called with a word that is left out', () {
    final format = Format.parse(
      testFormat(tables: '[words]\nRNT = "Rent of Jane"\nFEE = "Bank fee"'),
    );
    final file = bytesOf('Date,Details,Out,In\n2030-03-01,RNT,,5.00\n2030-03-02,FEE,,5.00\n');
    expect(shareFormat(format, file)!.words, contains('Jane'));
    final less = shareFormat(format, file, without: {'Jane'})!;
    expect('${less.format}${less.sample}', isNot(contains('Jane')));
    expect(less.format, contains('Bank fee'));
    expect(less.problem, isNull);
  });

  test('a PDF, or a format for one, can’t be shared', () {
    expect(shareFormat(labelled(csv), bytesOf('%PDF-1.4')), isNull);
    final pdf = builtInFormats().firstWhere((format) => !canShare(format));
    expect(shareFormat(pdf, bytesOf(csv)), isNull);
  });

  test('works for the files that the app knows', () {
    final formats = builtInFormats();
    var made = 0;
    final unable = <String>{};
    for (final file in Directory('test/fixtures').listSync().whereType<File>()) {
      final bytes = file.readAsBytesSync(), name = file.uri.pathSegments.last;
      final Format format;
      try {
        final id = readStatement(name, bytes, formats).format;
        format = formats.firstWhere((format) => format.id == id);
      } on NotRecognised {
        continue;
      }
      for (var seed = 0; seed < 5; seed++) {
        final shared = shareFormat(format, bytes, random: Random(seed));
        if (shared == null) continue;
        shared.problem == null ? made++ : unable.add(name);
      }
    }
    // Two take the currency from the name of the file, and one needs words of the bank in a row.
    expect(unable, {'saxo.cash.usd.csv', 'sg.hsbc.account.sgd.csv', 'us.morgan-stanley.wires.csv'});
    expect(made, greaterThan(80));
  });
}
