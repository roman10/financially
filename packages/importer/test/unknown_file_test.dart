import 'package:importer/importer.dart';
import 'package:importer/src/unknown_file.dart' show isLikeStatement;
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  String? bank(String csv, {String name = 'export.csv', List<String> known = const []}) {
    final table = tableToLabel(bytesOf(csv))!;
    return bankFor(table, guessLabels(table), name, known: known);
  }

  const rows = 'Date,Details,Amount\n14/03/2030,KITE CAFE,-3.00\n15/03/2030,OWL BOOKS,-4.00\n';

  group('the name of the bank', () {
    test('is above the table, where a word says that it is one', () {
      expect(bank('Harbour Trust\n\n$rows'), 'Harbour Trust');
      expect(bank('HARBOUR BANK Account Statement\n\n$rows'), 'Harbour Bank');
      expect(bank('Account of:,Mei Tan\nLantern Credit Union\n\n$rows'), 'Lantern Credit Union');
    });

    test('isn’t that of a person', () {
      expect(bank('MEI TAN\nAccount:,000-11111-2\n\n$rows'), isNull);
    });

    test('is in the name of the file otherwise, without what says nothing', () {
      for (final (name, found) in [
        ('lantern-2030-03.csv', 'Lantern'),
        ('Statements/Kite Money statement.csv', 'Kite Money'),
        ('transactions_owl_march.csv', 'Owl'),
        ('TransactionHistory (3).csv', null),
        ('export.csv', null),
        ('2030-03.csv', null),
      ]) {
        expect(bank(rows, name: name), found, reason: name);
      }
    });

    test('is written like that of a bank that the app knows', () {
      expect(bank(rows, name: 'dbs_march.csv', known: ['DBS', 'UOB']), 'DBS');
      expect(bank('Welcome to uob online\n\n$rows', known: ['DBS', 'UOB']), 'UOB');
      expect(bank(rows, name: 'cuobra.csv', known: ['UOB']), 'Cuobra');
    });
  });

  test('a card is told by its words, or by purchases without a minus', () {
    bool isCard(String csv, [String name = 'export.csv']) {
      final table = tableToLabel(bytesOf(csv))!;
      return isLikeCard(table, guessLabels(table), name);
    }

    expect(isCard(rows), isFalse);
    expect(isCard(rows, 'credit-card.csv'), isTrue);
    expect(isCard('Credit limit:,5000.00\n\n$rows'), isTrue);
    expect(isCard(rows.replaceAll('-', '')), isTrue);
    // More can come into an account than goes out of it.
    expect(
      isCard('Date,Details,Amount,Balance\n14/03/2030,PAY,3.00,13.00\n15/03/2030,PAY,4.00,17.00\n'),
      isFalse,
    );
  });

  test('a statement has rows with a day and an amount', () {
    bool isLike(String csv) => isLikeStatement(tableToLabel(bytesOf(csv))!.lines);
    expect(isLike(rows), isTrue);
    for (final (day, amount) in [
      ('2030-03-04 09:30:00', '-4.50'),
      ('4 Mar', r'$1,204.50'),
      ('Mar 4', '(12.00)'),
      ('04.03.2030', '1.204,50 EUR'),
      ('04/03', 'SGD 12.00 CR'),
    ]) {
      expect(isLike('Day;What;Sum\n$day;KITE CAFE;"$amount"\n'), isTrue, reason: '$day $amount');
    }
    expect(isLike('Item,Count\nSocks,4\nMap,1\n'), isFalse);
    expect(isLike('Name,Born\nMei,4 March 2001\n'), isFalse);
  });

  group('what a file that nothing fits could be', () {
    NotRecognised refused(String csv) {
      try {
        readStatement('odd.csv', bytesOf(csv), const []);
      } on NotRecognised catch (e) {
        return e;
      }
      fail('It was read.');
    }

    test('is said with why it isn’t read', () {
      expect((refused(rows).isUnknown, refused(rows).isLikeStatement), (true, true));
      final list = refused('Item,Count\nSocks,4\n');
      expect((list.isUnknown, list.isLikeStatement), (true, false));
    });
  });

  group('labels', () {
    Labels of(String csv, {String currency = 'SGD'}) =>
        guessLabels(tableToLabel(bytesOf(csv))!)
            .labels(bank: 'Example Bank', isOwed: false, currency: currency);

    test('are turned around where nothing but the names say which way money went', () {
      final one = of(rows);
      expect(one.turned!.owedIsPositive, isTrue);
      final two = of('Date,Details,Out,In\n14/03/2030,CAFE,3.00,\n15/03/2030,PAY,,4.00\n');
      expect(two.turned!.columns.sublist(2), [ColumnLabel.moneyIn, ColumnLabel.moneyOut]);
      expect(two.turned!.turned, two);
    });

    test('find the currency of the next file where this one says it', () {
      String file(String currency) => 'Example Bank\nCurrency:,$currency\n\n$rows';
      final labels = of(file('SGD'));
      final toml = labels.toToml(id: 'own.x');
      expect(toml, isNot(contains('currency = "SGD"')));
      final format = Format.parse(toml);
      for (final currency in ['SGD', 'USD']) {
        final read = readStatement('a.csv', bytesOf(file(currency)), [format]);
        expect(read.statements.single.currency, currency);
      }
      // A person who says another one knows better.
      expect(labels.changed(currency: 'EUR').toToml(id: 'own.x'), contains('currency = "EUR"'));
    });

    test('read a file that says its currency beside a balance or with its name', () {
      for (final (line, currency) in [
        ('Available Balance:,SGD 450.75', 'SGD'),
        ('Currency:,USD - US Dollar', 'USD'),
        ('Credit limit,"SGD 10,000.00"', 'SGD'),
      ]) {
        final csv = '$line\n\n$rows',
            format = Format.parse(of(csv, currency: currency).toToml(id: 'own.x'));
        final read = readStatement('a.csv', bytesOf(csv), [format]);
        expect(read.statements.single.currency, currency, reason: line);
      }
    });

    test('leave out lines that only repeat what the rows say', () {
      final labels = of(
        'Date,Details,Out,In,Balance\n01/03/2030,Opening balance,,,10.00\n14/03/2030,CAFE,3.00,,7.00\n'
        '15/03/2030,TOTAL,2.00,,5.00\n,Total,5.00,,\n',
      );
      expect(labels.skip, hasLength(2));
      final read = readLabelled('a.csv', bytesOf(rows), labels, id: 'own.x');
      expect(read.needs, isNotEmpty, reason: 'it is another layout');
      bool isLeftOut(String line) => labels.skip.any((pattern) => RegExp(pattern).hasMatch(line));
      expect(isLeftOut('01/04/2030,Opening balance,,,5.00'), isTrue);
      expect(isLeftOut('01/04/2030,Opening balance as at 31 Mar 2030,,,5.00'), isTrue);
      expect(isLeftOut('01/04/2030,Opening balance: 5.00,,,5.00'), isTrue);
      expect(isLeftOut('01/04/2030,Opening balance yoga,2.00,,5.00'), isFalse);
      expect(isLeftOut(',Total,99.00,,'), isTrue);
      expect(isLeftOut('15/03/2030,TOTAL,2.00,,5.00'), isFalse, reason: 'a shop has that name');
    });

    test('never keep what else a line says that the app leaves out by itself', () {
      for (final said in ['Total for Example Person', 'Opening balance of Example Person']) {
        final labels = of('$rows,$said,,\n');
        expect(labels.skip, isEmpty, reason: said);
        expect(labels.toToml(id: 'own.x'), isNot(contains('Person')));
      }
    });

    test('don’t take the short name of a bank for a currency that is found', () {
      expect(of('DBS:,DBS Bank\n\n$rows').toToml(id: 'own.x'), contains('currency = "SGD"'));
    });
  });
}
