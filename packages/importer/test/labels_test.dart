import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Everything a person has to say for the invented bank below.
Labels labelsFor(
  String csv, {
  String bank = 'Example Bank',
  bool isOwed = false,
  String? currency = 'SGD',
}) {
  final guess = guessLabels(tableToLabel(bytesOf(csv))!);
  final labels = guess.labels(bank: bank, isOwed: isOwed, currency: currency);
  // Where the file doesn't say how its dates read, the person settles it with the likeliest way.
  return labels.day.isNotEmpty || guess.days.isEmpty
      ? labels
      : labels.changed(day: guess.days.first.pattern);
}

LabelGuess guessFor(String csv) => guessLabels(tableToLabel(bytesOf(csv))!);

/// What the labels read from the file.
Labelled read(String csv, Labels labels, {String name = 'statement.csv'}) =>
    readLabelled(name, bytesOf(csv), labels, id: 'own.example-bank');

/// The lines of what was read, as the other tests of this package describe them.
List<String> lines(String csv, Labels labels) => describe(read(csv, labels).read!);

/// A file with a title above its header, money in and out in two columns, and a balance.
const twoColumns = '''
Example Bank account activity
Account:,000-11111-2

Date,Details,Paid out,Paid in,Balance
01/03/2030,SALARY,,"1,200.00","1,230.00"
28/03/2030,EXAMPLE CAFE,30.00,,"1,200.00"
31/03/2030,BOOKS ONLINE,45.50,,"1,154.50"
''';

/// A card, where what was spent is written without a minus and money back has CR behind it.
const owedCard = '''
Card Statement
Posted,Description,Amount
03/04/2030,EXAMPLE CAFE,30.00
04/04/2030,REFUND OF FARE,12.40 CR
05/04/2030,BOOKS ONLINE,45.50
''';

void main() {
  group('the guess', () {
    test('finds the header below a title, and what each column holds', () {
      final guess = guessFor(twoColumns);
      expect(guess.header, 4);
      expect(guess.names, ['Date', 'Details', 'Paid out', 'Paid in', 'Balance']);
      expect(guess.columns, [
        ColumnLabel.day,
        ColumnLabel.text,
        ColumnLabel.moneyOut,
        ColumnLabel.moneyIn,
        ColumnLabel.balance,
      ]);
      expect(guess.toSettle, isEmpty);
    });

    test('leaves the day and the month to the person when both orders fit', () {
      final guess = guessFor(
        twoColumns.replaceAll('28/03/2030', '04/03/2030').replaceAll('31/03/2030', '05/03/2030'),
      );
      expect([for (final day in guess.days) day.pattern], ['%d/%m/%Y', '%m/%d/%Y']);
      // The same day, read both ways, so that a person can see the difference.
      expect(
        [for (final day in guess.days) (day.example, day.means)],
        [('01/03/2030', Day(2030, 3, 1)), ('01/03/2030', Day(2030, 1, 3))],
      );
      expect(guess.toSettle.single.$1, Unsettled.dayOrder);
      expect(guess.toSettle.single.$2, contains('read in more than one way'));
      // Nothing is read until the person has settled it: no way is chosen for them.
      final labels = guess.labels(bank: 'Example Bank', isOwed: false, currency: 'SGD');
      expect(labels.day, isEmpty);
      expect(labels.needs, ['Say how the dates are written, with the year in them.']);
    });

    test('settles the order itself where only one of them fits every date', () {
      final guess = guessFor(twoColumns);
      expect([for (final day in guess.days) day.pattern], ['%d/%m/%Y']);
      expect(guess.days.single.means, Day(2030, 3, 1));
    });

    test('knows the ways a bank writes its days', () {
      String? wayFor(String written) => waysToReadDays([written, written]).firstOrNull;
      expect(wayFor('31 Mar 2030'), '%d %b %Y');
      expect(wayFor('31 March 2030'), '%d %B %Y');
      expect(wayFor('2030-03-31'), '%Y-%m-%d');
      expect(wayFor('31-03-2030'), '%d-%m-%Y');
      expect(wayFor('31.03.2030'), '%d.%m.%Y');
      expect(wayFor('03/31/30'), '%m/%d/%y');
      expect(wayFor('Mar 31, 2030'), '%b %d, %Y');
      // A day without a year can't be read without a balance day, which no column holds.
      expect(wayFor('31 Mar'), isNull);
      expect(wayFor('20300331'), '%Y%m%d');
      expect(wayFor('31 Sept 2030'), isNull);
      expect(wayFor('30 Sept 2030'), '%d %b %Y');
    });

    test('takes the day that a row was posted, also if the bank mixed up the names', () {
      int dayIn(String rows) =>
          guessFor('Transaction Date,Posting Date,Details,Amount\n$rows').columns
              .indexOf(ColumnLabel.day);
      expect(dayIn('13/03/2030,14/03/2030,CAFE,-3.00\n15/03/2030,15/03/2030,BOOKS,-2.00\n'), 1);
      expect(dayIn('14/03/2030,13/03/2030,CAFE,-3.00\n15/03/2030,15/03/2030,BOOKS,-2.00\n'), 0);
      // One row the other way is enough to trust the names.
      expect(dayIn('14/03/2030,13/03/2030,CAFE,-3.00\n15/03/2030,16/03/2030,BOOKS,-2.00\n'), 1);
    });

    test('finds a currency that few files are in by the name of its column, and no other code', () {
      List<ColumnLabel> columns(String name, String code) => guessFor(
        'Date,Details,$name,Amount\n14/03/2030,KITE CAFE,$code,-3.00\n15/03/2030,OWL BOOKS,$code,-2.00\n',
      ).columns;
      expect(columns('Currency', 'LKR')[2], ColumnLabel.currency);
      expect(columns('Ccy', 'KWD')[2], ColumnLabel.currency);
      expect(columns('Kind', 'EUR')[2], ColumnLabel.currency);
      expect(columns('Kind', 'POS')[2], ColumnLabel.nothing);
      // Some write it in small letters.
      expect(columns('Currency', 'usd')[2], ColumnLabel.currency);
      expect(columns('Kind', 'pos')[2], ColumnLabel.nothing);
    });

    test('knows a day with a time beside it', () {
      String? wayFor(String written) => waysToReadDays([written, written]).firstOrNull;
      expect(wayFor('31/03/2030 14:05'), '%d/%m/%Y %t');
      expect(wayFor('2030-03-31T14:05:09Z'), '%Y-%m-%dT%t');
      expect(wayFor('2030-03-31T14:05:09.123+08:00'), '%Y-%m-%dT%t');
      expect(wayFor('31 Mar 2030, 2:05 PM'), '%d %b %Y, %t');
      expect(wayFor('14:05'), isNull);
    });

    test('reads the last line of a file that isn’t a row', () {
      final guess = guessFor('${twoColumns}End of list,,,,\n');
      expect(guess.columns.first, ColumnLabel.day);
      expect([for (final day in guess.days) day.pattern], ['%d/%m/%Y']);
    });

    test('sees brackets, CR and a comma for the point', () {
      expect(guessFor(owedCard).style.minus, 'CR');
      expect(guessFor(twoColumns.replaceAll('30.00', '(30.00)')).style.minus, '()');
      expect(guessFor(twoColumns).style.minus, isNull);
      // A bank that writes 1.234,50 puts something else between its cells.
      final comma = twoColumns
          .replaceAll(',', ';')
          .replaceAll('"1;200.00"', '1.200,00')
          .replaceAll('"1;230.00"', '1.230,00')
          .replaceAll('"1;154.50"', '1.154,50')
          .replaceAll('30.00', '30,00')
          .replaceAll('45.50', '45,50');
      expect(guessFor(comma).style.decimalComma, isTrue);
      expect(guessFor(twoColumns).style.decimalComma, isFalse);
    });

    test('finds the currency where the file names it above the table', () {
      expect(guessFor(twoColumns).currency, isNull);
      expect(guessFor(twoColumns.replaceFirst('activity', 'activity in SGD')).currency, 'SGD');
    });

    test('says which column holds the currency, where one does', () {
      const perRow = '''
Date,Details,Amount,Currency,Balance
01/03/2030,SALARY,1200.00,SGD,1230.00
28/03/2030,EXAMPLE CAFE,-30.00,SGD,1200.00
31/03/2030,BOOKS ONLINE,-45.50,SGD,1154.50
''';
      expect(guessFor(perRow).columns, [
        ColumnLabel.day,
        ColumnLabel.text,
        ColumnLabel.amount,
        ColumnLabel.currency,
        ColumnLabel.balance,
      ]);
      // Then nothing is asked about the currency.
      expect(labelsFor(perRow, currency: 'SGD').needs, isEmpty);
    });

    test('asks which column is money in where there is no balance to tell', () {
      const noBalance = '''
Date,Details,Column A,Column B
01/03/2030,SALARY,,1200.00
28/03/2030,EXAMPLE CAFE,30.00,
''';
      final guess = guessFor(noBalance);
      expect(guess.columns, [
        ColumnLabel.day,
        ColumnLabel.text,
        ColumnLabel.nothing,
        ColumnLabel.nothing,
      ]);
      expect(guess.toSettle.single.$1, Unsettled.whichWayRound);
      expect(guess.toSettle.single.$2, contains('which is money in'));
      // Their names say it where the numbers can't.
      expect(guessFor(noBalance.replaceFirst('Column A,Column B', 'Debit,Credit')).columns, [
        ColumnLabel.day,
        ColumnLabel.text,
        ColumnLabel.moneyOut,
        ColumnLabel.moneyIn,
      ]);
    });

    test('says when a file has no column of dates it can read', () {
      const noDays = '''
Item,Count
Socks,4
Map,1
''';
      final guess = guessFor(noDays);
      expect(guess.days, isEmpty);
      expect(guess.toSettle.single.$1, Unsettled.dayColumn);
      expect(guess.toSettle.single.$2, contains('No column holds dates'));
      expect(labelsFor(noDays).needs, contains('Say which column has the date.'));
    });
  });

  group('the format it makes', () {
    test('reads the file through the usual reader, with its balances', () {
      expect(lines(twoColumns, labelsFor(twoColumns)), [
        'Example Bank Assets:ExampleBank 000111112 SGD addsUp',
        'start of 2030-03-01: 30.00',
        'start of 2030-03-31: 1200.00',
        '5 2030-03-01 1200.00 | SALARY',
        '6 2030-03-28 -30.00 | EXAMPLE CAFE',
        '7 2030-03-31 -45.50 | BOOKS ONLINE',
      ]);
    });

    test('is written in the language of the formats that come with the app', () {
      expect(labelsFor(twoColumns).toToml(id: 'own.example-bank'), '''
# Made by Pursefolk from the labels on the columns of a file.
id = "own.example-bank"
bank = "Example Bank"
account = "Assets:ExampleBank"
currency = "SGD"

[match]
header = ["Date", "Details", "Paid out", "Paid in", "Balance"]

[find]
account = "^Account:,.*?(?<![\\\\d-])(\\\\d[\\\\d -]{4,}\\\\d)(?=,|\$)"

[columns]
day = "Date"
text = "Details"
money_in = "Paid in"
money_out = "Paid out"
balance = "Balance"

[read]
day = "%d/%m/%Y"

[rows]
pending = ["(?:^|,)(?:Pending|PENDING|pending)(?:,|\$)"]
''');
    });

    test('puts money owed in another part of the ledger', () {
      final labels = labelsFor(owedCard, bank: 'Example Bank', isOwed: true);
      expect(labels.ledgerAccount, 'Liabilities:ExampleBank');
      expect(labels.owedIsPositive, isTrue);
      expect(lines(owedCard, labels), [
        'Example Bank Liabilities:ExampleBank  SGD noBalance',
        '3 2030-04-03 -30.00 | EXAMPLE CAFE',
        '4 2030-04-04 12.40 | REFUND OF FARE',
        '5 2030-04-05 -45.50 | BOOKS ONLINE',
      ]);
    });

    test('reads amounts in brackets as money that went out', () {
      final csv = twoColumns
          .replaceFirst('Paid out,Paid in,Balance', 'Amount,Balance')
          .replaceFirst(',,"1,200.00","1,230.00"', ',"1,200.00","1,230.00"')
          .replaceFirst('30.00,,"1,200.00"', '(30.00),"1,200.00"')
          .replaceFirst('45.50,,"1,154.50"', '(45.50),"1,154.50"');
      final labels = labelsFor(csv);
      expect(labels.style.minus, '()');
      expect(lines(csv, labels), [
        'Example Bank Assets:ExampleBank 000111112 SGD addsUp',
        'start of 2030-03-01: 30.00',
        'start of 2030-03-31: 1200.00',
        '5 2030-03-01 1200.00 | SALARY',
        '6 2030-03-28 -30.00 | EXAMPLE CAFE',
        '7 2030-03-31 -45.50 | BOOKS ONLINE',
      ]);
    });

    test('says which lines it couldn’t read instead of leaving them out', () {
      final csv = '${twoColumns}Carried forward,,,,"1,154.50"\n';
      final read = lines(csv, labelsFor(csv));
      expect(read, contains(contains('line 8 ${StatementFile.unreadRow}')));
      expect(read.last, contains('“Carried forward” isn’t a day.'));
    });

    test('shows that the rows don’t add up when a column is labelled the wrong way round', () {
      final labels = labelsFor(twoColumns);
      final swapped = labels.changed(
        columns: [
          ColumnLabel.day,
          ColumnLabel.text,
          ColumnLabel.moneyIn,
          ColumnLabel.moneyOut,
          ColumnLabel.balance,
        ],
      );
      expect(lines(twoColumns, swapped).first, contains('doesNotAddUp'));
      expect(lines(twoColumns, swapped).first, contains('missing'));
    });

    test('reads a file with no balance in it, and says so', () {
      final csv = twoColumns.replaceAll(RegExp(r',"1,\d\d\d\.\d\d"$', multiLine: true), '');
      final labels = labelsFor(csv.replaceFirst(',Balance', ''));
      expect(lines(csv.replaceFirst(',Balance', ''), labels).first, contains('noBalance'));
    });

    test('reads the same file twice the same way', () {
      final labels = labelsFor(twoColumns);
      expect(lines(twoColumns, labels), lines(twoColumns, labels));
      expect(
        read(twoColumns, labels).toml,
        read(
          twoColumns,
          labels,
          name: 'again.csv',
        ).toml!.replaceFirst('again.csv', 'statement.csv'),
      );
    });

    test('tells a file apart from one that another format reads', () {
      final labels = labelsFor(twoColumns);
      final own = Format.parse(labels.toToml(id: 'own.example-bank'));
      final clash = readLabelled(
        'statement.csv',
        bytesOf(twoColumns),
        labels,
        id: 'own.example-bank.2',
        others: [own],
      );
      expect(clash.read, isNull);
      expect(clash.needs, [contains('looks just like this one')]);
    });

    test('reads a file without a header by what is in it', () {
      const headerless = '''
01/03/2030,SALARY,1200.00
28/03/2030,EXAMPLE CAFE,-30.00
''';
      final guess = guessFor(headerless);
      expect(guess.header, isNull);
      expect(guess.names, isEmpty);
      final labels = guess
          .labels(bank: 'Example Bank', isOwed: false, currency: 'SGD')
          .changed(columns: [ColumnLabel.day, ColumnLabel.text, ColumnLabel.amount]);
      expect(labels.toToml(id: 'own.example-bank'), contains('shape = '));
      expect(labels.toToml(id: 'own.example-bank'), contains('day = 1'));
      expect(lines(headerless, labels), [
        'Example Bank Assets:ExampleBank  SGD noBalance',
        '1 2030-03-01 1200.00 | SALARY',
        '2 2030-03-28 -30.00 | EXAMPLE CAFE',
      ]);
    });

    test('reads a file whose cells are separated by a semicolon', () {
      final csv = twoColumns.replaceAll('"1,200.00"', '1200.00').replaceAll(',', ';');
      final labels = labelsFor(csv);
      expect(labels.separator, ';');
      expect(labels.toToml(id: 'own.example-bank'), contains('separator = ";"'));
      expect(lines(csv, labels).first, contains('Assets:ExampleBank'));
    });

    test('never takes the name of a format that comes with the app', () {
      final taken = {for (final format in builtInFormats()) format.id};
      final labels = labelsFor(twoColumns), id = idForOwnFormat(labels, taken: taken);
      expect(id, matches(r'^own\.example-bank-[0-9a-f]{6}$'));
      expect(taken, isNot(contains(id)));
      expect(idForOwnFormat(labels, taken: {...taken, id}), '$id.2');
      expect(idForOwnFormat(labels.changed(bank: '!'), taken: const {}), startsWith('own.bank-'));
    });

    test('is called the same on every device, and another layout isn’t', () {
      final labels = labelsFor(twoColumns);
      String id(Labels labels) => idForOwnFormat(labels, taken: const {});
      expect(id(labelsFor(twoColumns)), id(labels));
      expect(id(labels.changed(names: [...labels.names.reversed])), isNot(id(labels)));
      expect(id(labels.changed(day: '%m/%d/%Y')), isNot(id(labels)));
    });

    test('asks for what only a person can say', () {
      final labels = labelsFor(twoColumns);
      expect(labels.needs, isEmpty);
      expect(labels.changed(bank: ' ').needs, ['Write the name of the bank.']);
      expect(labels.changed(clearCurrency: true).needs, ['Say which currency the amounts are in.']);
      expect(labels.changed(currency: 'dollars').needs, [
        'A currency is three capital letters, such as SGD.',
      ]);
      expect(
        labels
            .changed(
              columns: [
                ColumnLabel.day,
                ColumnLabel.text,
                ColumnLabel.day,
                ColumnLabel.moneyIn,
                ColumnLabel.moneyOut,
              ],
            )
            .needs,
        ['Only one column can hold the date, and you have marked 2.'],
      );
      expect(
        labels
            .changed(
              columns: [
                ColumnLabel.day,
                ColumnLabel.text,
                ColumnLabel.amount,
                ColumnLabel.moneyIn,
                ColumnLabel.balance,
              ],
            )
            .needs,
        [contains('either one column with the amount')],
      );
      final noText = labels.changed(
        columns: [
          ColumnLabel.day,
          ColumnLabel.nothing,
          ColumnLabel.moneyOut,
          ColumnLabel.moneyIn,
          ColumnLabel.balance,
        ],
      );
      expect(noText.needs, ['Say which column says what each row was.']);
      expect(read(twoColumns, noText).read, isNull);
    });
  });

  group('what is above the table and between the rows', () {
    const withFacts = '''
Account Number:,111-222222-3,SGD
Statement date,31 Mar 2030
Available Balance:,"1,100.00"
Ledger Balance:,"1,170.00"
Date,Details,Amount,
01/03/2030,SALARY,"1,200.00",
28/03/2030,EXAMPLE CAFE,-30.00,
,ORCHARD ROAD,
30/03/2030,TAXI,-9.00,Pending
Total of page 1,,"1,170.00",
''';

    test('finds the number of the account and the balance with its day', () {
      final guess = guessFor(withFacts);
      expect(guess.numbers.single.value, '111-222222-3');
      expect(
        [for (final fact in guess.balances) fact.about],
        ['Ledger Balance:', 'Available Balance:'],
      );
      expect(guess.balances.first.day!.means, Day(2030, 3, 31));
      expect(guess.carriesOn, isTrue);
    });

    test('reads them, and leaves out what isn’t posted yet', () {
      final found = lines(withFacts, labelsFor(withFacts));
      expect(found.first, startsWith('Example Bank Assets:ExampleBank 1112222223 SGD'));
      expect(found, contains('7-8 2030-03-28 -30.00 | EXAMPLE CAFE ORCHARD ROAD'));
      expect(found, contains(startsWith('line 9 pending-row')));
      // The total of a page only repeats what the rows say.
      expect(found, isNot(contains(startsWith('line 10'))));
      final all = labelsFor(withFacts).changed(skip: const []);
      expect(lines(withFacts, all), contains(startsWith('line 10 unreadable-row')));
    });

    test('leaves out lines like one that a person points at', () {
      final table = tableToLabel(bytesOf(withFacts))!;
      final pattern = patternForLine(table.lines.last, separator: ',')!;
      expect(RegExp(pattern).hasMatch('Total of page 12,,5.00'), isTrue);
      expect(RegExp(pattern).hasMatch('Total of pages,,5.00'), isFalse);
      final found = lines(withFacts, labelsFor(withFacts).changed(skip: [pattern]));
      expect(found, isNot(contains(contains('unreadable-row'))));
      // Now that every line is understood, the balance says what the account held.
      expect(found, contains(contains(': 1170.00')));
      // A line that starts with a day or a number is a row.
      expect(patternForLine(table.lines[5], separator: ','), isNull);
    });

    test('never writes the number itself into the format', () {
      final toml = labelsFor(withFacts).toToml(id: 'own.x');
      expect(toml, isNot(contains('222222')));
      expect(toml, isNot(contains('1,170')));
    });

    test('two accounts of one bank stay two', () {
      final format = Format.parse(labelsFor(withFacts).toToml(id: 'own.x'));
      final other = withFacts.replaceFirst('111-222222-3', '111-222222-4');
      expect(
        describe(readStatement('b.csv', bytesOf(other), [format])).first,
        contains('1112222224'),
      );
    });

    test('a column of CR and DR says which way money went', () {
      const csv = '''
Date,Details,Code,Amount
01/03/2030,SALARY,CR,1200.00
28/03/2030,EXAMPLE CAFE,DR,30.00
''';
      final labels = labelsFor(csv);
      expect(labels.columns[2], ColumnLabel.direction);
      expect(
        lines(csv, labels),
        containsAll(['2 2030-03-01 1200.00 | SALARY', '3 2030-03-28 -30.00 | EXAMPLE CAFE']),
      );
    });

    test('a header with fewer names than a line above it has cells is found', () {
      const csv = '''
Example Bank,,,,,,
Date,Details,Amount
01/03/2030,SALARY,1200.00
28/03/2030,EXAMPLE CAFE,-30.00
''';
      expect(guessFor(csv).header, 2);
      expect(lines(csv, labelsFor(csv)), contains('4 2030-03-28 -30.00 | EXAMPLE CAFE'));
    });
  });

  group('the table', () {
    test('is every line of the file that has something in it', () {
      final table = tableToLabel(bytesOf(twoColumns))!;
      expect(table.width, 5);
      expect(table.separator, ',');
      expect([for (final line in table.lines) line.line], [1, 2, 4, 5, 6, 7]);
    });

    test('is nothing for a file that isn’t a table', () {
      expect(tableToLabel(bytesOf('%PDF-1.7\n')), isNull);
      expect(tableToLabel(bytesOf('')), isNull);
    });
  });
}
