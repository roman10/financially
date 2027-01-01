import 'package:test/test.dart';

import 'helpers.dart';

const header = 'Date,Details,Out,In\n';

void main() {
  /// Everything after the line about the account.
  List<String> read(String rows, {String? format}) =>
      readWith(format ?? testFormat(), '$header$rows').skip(1).toList();

  group('a line that can’t be understood is a problem', () {
    final cases = {
      ',Lunch,5,': 'This line has no day.',
      '1 March,Lunch,5,': '“1 March” isn’t a day.',
      '2030-03-01,Lunch,five,': '“five” isn’t a number.',
      '2030-03-01,Lunch,"5,20",': '“5,20” isn’t a number.',
      '2030-03-01,Lunch,,': 'This line has no amount.',
      '2030-03-01,Lunch,5,6': 'This line has money both in and out.',
      '2030-03-01,Lunch,-5,': 'This line has an amount below zero, so its direction isn’t clear.',
      '2030-03-01,Lunch,5,,extra': 'This line has more columns than the header.',
      'Total': '“Total” isn’t a day.',
    };
    for (final MapEntry(key: line, value: message) in cases.entries) {
      test(line, () {
        expect(read('2030-03-02,Dinner,9,\n$line\n'), [
          '2 2030-03-02 -9 | Dinner',
          'line 3 unreadable-row: $message',
        ]);
      });
    }
  });

  test('zero is an amount', () {
    expect(read('2030-03-01,Free,0.00,0\n2030-03-01,Free,0.00,\n2030-03-01,Free,,0\n'), [
      '4 2030-03-01 0 | Free',
      '3 2030-03-01 0.00 | Free',
      '2 2030-03-01 0.00 | Free',
    ]);
  });

  test('blank lines, repeated headers and lines with a rule are skipped', () {
    final format = testFormat(tables: "[rows]\nskip = ['^Total,', '^Page [0-9]+\$']");
    expect(
      read(
        '2030-03-02,Dinner,9,\n,,,\n\nPage   2\n$header 2030-03-01,Lunch,5,\nTotal,,14,\n',
        format: format,
      ),
      ['7 2030-03-01 -5 | Lunch', '2 2030-03-02 -9 | Dinner'],
    );
  });

  test('values as another country writes them', () {
    final format = testFormat(
      top: 'currency = "EUR"',
      columns: 'amount = "Out"',
      read: 'separator = ";"\ndecimal_comma = true',
    );
    expect(readWith(format, 'Date;Details;Out;In\n2030-03-01;"Mittag; Kaffee";-1.234,50;\n'), [
      'Test Bank Assets:Test  EUR noBalance',
      '2 2030-03-01 -1234.50 | Mittag; Kaffee',
    ]);
  });

  test('one amount in either of two columns', () {
    final format = testFormat(columns: 'amount = ["Out", "In"]');
    expect(
      read('2030-03-01,Lunch,-5,\n2030-03-02,Refund,,5\n2030-03-03,Both,1,2\n', format: format),
      [
        '2 2030-03-01 -5 | Lunch',
        '3 2030-03-02 5 | Refund',
        'line 4 unreadable-row: This line has more than one amount.',
      ],
    );
  });

  test('only values the format expects', () {
    final format = testFormat(tables: '[expect]\n"Details" = ["Lunch", "Dinner"]');
    expect(read('2030-03-01,Lunch,5,\n2030-03-02,Pending,5,\n', format: format), [
      '2 2030-03-01 -5 | Lunch',
      'line 3 unreadable-row: This line has “Pending” where only “Lunch” or “Dinner” is understood.',
    ]);
  });

  test('a foreign amount is left out if it is the same currency', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum", "Foreign", "Of"',
      columns: 'amount = "Sum"\nforeign_amount = "Foreign"\nforeign_currency = "Of"',
    );
    expect(
      readWith(
        format,
        'Date,Details,Sum,Foreign,Of\n'
        '2030-03-01,A,-5,5,SGD\n2030-03-02,B,-5,3,EUR\n2030-03-03,C,-5,,\n2030-03-04,D,-5,3,€\n',
      ),
      [
        'Test Bank Assets:Test  SGD noBalance',
        '2 2030-03-01 -5 | A',
        '3 2030-03-02 -5 (-3 EUR) | B',
        '4 2030-03-03 -5 | C',
        'line 5 unreadable-row: “€” isn’t a currency.',
      ],
    );
  });

  group('lines without a day', () {
    final format = testFormat(tables: '[continued]\ntext = "Details"');

    test('carry on the row above, whatever is between them', () {
      expect(read('2030-03-01,Lunch,5,\n\n,with, friends,\n,and cake,,\n', format: format), [
        '2-5 2030-03-01 -5 | Lunch with friends and cake',
      ]);
    });

    test('can’t have an amount', () {
      expect(read('2030-03-01,Lunch,5,\n,Tip,1,\n', format: format), [
        '2 2030-03-01 -5 | Lunch',
        'line 3 unreadable-row: This line has a number but no day, so it isn’t clear what it is.',
      ]);
    });

    test('need a row above them that was read', () {
      expect(read(',Lunch,,\n2030-03-01,Lunch,five,\n,more,,\n', format: format), [
        'line 2 unreadable-row: This line has no day, and no row above it.',
        'line 3 unreadable-row: “five” isn’t a number.',
        'line 4 unreadable-row: This line belongs to the row above it, which couldn’t be read.',
      ]);
    });

    test('don’t carry on past a header', () {
      expect(read('2030-03-01,Lunch,5,\n$header,more,,\n', format: format), [
        '2 2030-03-01 -5 | Lunch',
        'line 4 unreadable-row: This line has no day, and no row above it.',
      ]);
    });
  });

  group('several accounts and currencies in one file', () {
    final format = testFormat(
      top: '',
      header: '"Date", "Details", "Sum", "Account", "Currency", "Left"',
      columns: 'amount = "Sum"\naccount = "Account"\ncurrency = "Currency"\nbalance = "Left"',
    );
    const names = 'Date,Details,Sum,Account,Currency,Left\n';

    test('are a statement each, with a proof each', () {
      expect(
        readWith(
          format,
          '${names}2030-03-01,A,5,1-1,SGD,5\n2030-03-01,B,7,1-1,USD,7\n'
          '2030-03-02,C,2,2-2,SGD,2\n2030-03-02,D,1,1-1,SGD,7\n',
        ),
        [
          'Test Bank Assets:Test 11 SGD doesNotAddUp missing 1',
          '2 2030-03-01 5 | A',
          '5 2030-03-02 1 | D',
          'Test Bank Assets:Test 11 USD addsUp',
          'start of 2030-03-01: 0',
          '3 2030-03-01 7 | B',
          'Test Bank Assets:Test 22 SGD addsUp',
          'start of 2030-03-02: 0',
          '4 2030-03-02 2 | C',
        ],
      );
    });

    test('can have the letters of a currency small, but no other word is one', () {
      final read = readWith(
        format,
        '${names}2030-03-01,A,5,1-1,sgd,5\n2030-03-01,B,7,1-1,usd,7\n2030-03-02,C,7,1-1,abc,7\n',
      );
      expect(read, contains('Test Bank Assets:Test 11 USD addsUp'));
      expect(read.last, 'line 4 unreadable-row: “abc” isn’t a currency.');
    });

    test('need a currency in every row', () {
      expect(readWith(format, '${names}2030-03-01,A,5,1-1,,5\n2030-03-01,A,5,1-1,Sing,5\n'), [
        'line 2 unreadable-row: This line doesn’t say which currency it is in.',
        'line 3 unreadable-row: “Sing” isn’t a currency.',
      ]);
    });
  });

  group('trades', () {
    final format = testFormat(
      header: '"Date", "Details", "Units", "Price", "Sum"',
      columns: 'amount = "Sum"',
      tables:
          '[trades]\naction = "Details"\narrived = ["Buy"]\nleft = ["Sell"]\n'
          'units = "Units"\nprice = "Price"\ncommodity = "{Details}"',
    );
    List<String> trades(String rows) =>
        readWith(format, 'Date,Details,Units,Price,Sum\n$rows').skip(1).toList();

    test('take their direction from what happened, not from the sign of the units', () {
      expect(trades('2030-03-01,Buy,10,2,20\n2030-03-02,Buy,10,2,-20\n2030-03-03,Sell,-10,,20\n'), [
        '2 2030-03-01 -20 [10 BUY @ 2] | Buy',
        '3 2030-03-02 -20 [10 BUY @ 2] | Buy',
        '4 2030-03-03 20 [-10 SELL] | Sell',
      ]);
    });

    test('that cost more to sell than they brought in keep the sign the bank gives', () {
      expect(trades('2030-03-02,Sell,10,2,-1.50\n'), ['2 2030-03-02 -1.50 [-10 SELL @ 2] | Sell']);
    });

    test('say where the units are if the format knows it, also for units that were given', () {
      final format = testFormat(
        header: '"Date", "Details", "Units", "Price", "Sum", "Kept"',
        columns: 'amount = "Sum"',
        tables:
            '[trades]\naction = "Details"\narrived = ["Buy"]\ngiven_and_sold = ["Dividend"]\n'
            'units = "Units"\nprice = "Price"\ncommodity = "{Details}"\nplace = "Kept"\n'
            '[places]\nDepot = "Assets:Depot"\n',
      );
      expect(
        readWith(
          format,
          'Date,Details,Units,Price,Sum,Kept\n2030-03-01,Buy,10,2,20,Depot\n'
          '2030-03-02,Buy,10,2,20,Here\n2030-03-03,Buy,10,2,20,\n'
          '2030-03-04,Dividend,1,2,2,Depot\n',
        ).skip(1),
        [
          '2 2030-03-01 -20 [10 BUY @ 2 in Assets:Depot] | Buy',
          '3 2030-03-02 -20 [10 BUY @ 2] | Buy',
          '4 2030-03-03 -20 [10 BUY @ 2] | Buy',
          '5 2030-03-04 no money [1 DIVIDEND @ 2 by dividend in Assets:Depot] | Dividend',
          '5 2030-03-04 2 [-1 DIVIDEND @ 2 in Assets:Depot] | Dividend',
        ],
      );
    });

    test('are never guessed', () {
      expect(
        trades(
          '2030-03-01,Bonus,10,2,20\n2030-03-01,Buy,,2,20\n2030-03-01,Buy,-1,2,20\n'
          '2030-03-01,Buy,1,2,\n',
        ),
        [
          'line 2 unreadable-row: “Bonus” isn’t a kind of trade this format explains.',
          'line 3 unreadable-row: This line has no units.',
          'line 4 unreadable-row: “Buy” has units below zero, so it isn’t clear whether they arrived.',
          'line 5 unreadable-row: This line has no amount.',
        ],
      );
    });
  });
}
