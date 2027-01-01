import 'package:importer/importer.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('a balance after every row', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum", "Left"',
      columns: 'amount = "Sum"\nbalance = "Left"',
    );
    List<String> read(String rows) => readWith(format, 'Date,Details,Sum,Left\n$rows');

    test('adds up, oldest first or newest first', () {
      const rows = ['2030-03-01,A,5,15', '2030-03-02,B,-3,12', '2030-03-02,C,1,13'];
      const proof = [
        'Test Bank Assets:Test  SGD addsUp',
        'start of 2030-03-01: 10',
        'start of 2030-03-02: 15',
      ];
      expect(read('${rows.join('\n')}\n').take(3), proof);
      expect(read('${rows.reversed.join('\n')}\n').take(3), proof);
    });

    test('decides the order of rows that are all on one day', () {
      for (final rows in ['A,5,15\n2030-03-01,B,-3,12', 'B,-3,12\n2030-03-01,A,5,15']) {
        final lines = read('2030-03-01,$rows\n');
        expect(lines.take(2), ['Test Bank Assets:Test  SGD addsUp', 'start of 2030-03-01: 10']);
        expect(lines.skip(2), [endsWith('| A'), endsWith('| B')]);
      }
    });

    test('adds up if the rows of a day are listed in another order than the balances', () {
      const proof = [
        'Test Bank Assets:Test  SGD addsUp',
        'start of 2030-03-01: 10',
        'start of 2030-03-03: 13',
      ];
      const first = '2030-03-01,A,5,15', last = '2030-03-03,E,1,14';
      const b = '2030-03-02,B,-3,12', c = '2030-03-02,C,4,16', d = '2030-03-02,D,-3,13';
      for (final day in [
        [b, c, d], [b, d, c], [c, b, d], [c, d, b], [d, b, c], [d, c, b], //
      ]) {
        expect(read('${[first, ...day, last].join('\n')}\n').take(3), proof, reason: '$day');
      }
    });

    test('adds up on a day that comes back to the same balance', () {
      // From 10: up to 15, down to 10, up to 17. The bank lists the last one first.
      expect(
        read('2030-03-01,Z,1,10\n2030-03-02,C,7,17\n2030-03-02,A,5,15\n2030-03-02,B,-5,10\n')
            .take(3),
        ['Test Bank Assets:Test  SGD addsUp', 'start of 2030-03-01: 9', 'start of 2030-03-02: 10'],
      );
    });

    test('never says that nothing is missing by an amount', () {
      // The sum fits, but no order of the rows leads from one balance to the next.
      expect(
        read('2030-03-01,A,5,15\n2030-03-02,B,1,99\n2030-03-03,C,1,17\n').first,
        'Test Bank Assets:Test  SGD unproven',
      );
    });

    test('gives no balance for a day that an unread line can be on', () {
      expect(read('2030-03-01,X,x,\n2030-03-01,A,5,15\n2030-03-02,B,-3,12\n').take(2), [
        'Test Bank Assets:Test  SGD addsUp',
        'start of 2030-03-02: 15',
      ]);
      expect(read('2030-03-01,X,x,\n2030-03-01,A,5,15\n').take(2), [
        'Test Bank Assets:Test  SGD addsUp',
        '3 2030-03-01 5 | A',
      ]);
    });

    test('shows that a row is missing, and gives no balance that may be wrong', () {
      expect(read('2030-03-01,A,5,15\n2030-03-02,B,-3,8\n2030-03-03,C,1,9\n'), [
        'Test Bank Assets:Test  SGD doesNotAddUp missing -4',
        '2 2030-03-01 5 | A',
        '3 2030-03-02 -3 | B',
        '4 2030-03-03 1 | C',
      ]);
    });

    test('isn’t enough if a line can’t be read', () {
      expect(read('2030-03-01,A,5,15\n2030-03-02,B,x,12\n2030-03-03,C,1,13\n'), [
        'Test Bank Assets:Test  SGD doesNotAddUp missing -3',
        '2 2030-03-01 5 | A',
        '4 2030-03-03 1 | C',
        'line 3 unreadable-row: “x” isn’t a number.',
      ]);
    });

    test('proves nothing without rows', () {
      expect(read(''), ['Test Bank Assets:Test  SGD noBalance']);
    });
  });

  group('one balance above the table', () {
    final format = testFormat(
      find: r"""balance = 'Balance:,(-?[\d.]+)'
balance_day = 'As at:,(\S+)'""",
    );
    List<String> read(String above, String rows) =>
        readWith(format, '${above}Date,Details,Out,In\n$rows');
    const above = 'Balance:,100\nAs at:,2030-03-05\n';

    test('is the balance at the start of its day once the rows of that day are taken off', () {
      expect(read(above, '2030-03-05,B,5,\n2030-03-01,A,,20\n').take(2), [
        'Test Bank Assets:Test  SGD unproven',
        'start of 2030-03-05: 105',
      ]);
    });

    test('can be from long after the newest row', () {
      expect(read(above, '2030-03-01,A,,20\n').take(2).last, 'start of 2030-03-05: 100');
    });

    test('still counts without any rows', () {
      expect(read(above, ''), ['Test Bank Assets:Test  SGD unproven', 'start of 2030-03-05: 100']);
    });

    test('isn’t certain if a line can’t be read', () {
      expect(read(above, '2030-03-05,B,x,\n2030-03-01,A,,20\n'), [
        'Test Bank Assets:Test  SGD unproven',
        '5 2030-03-01 20 | A',
        'line 4 unreadable-row: “x” isn’t a number.',
      ]);
    });

    test('isn’t certain if rows are newer than it', () {
      expect(read(above, '2030-03-06,B,5,\n2030-03-01,A,,20\n').take(2), [
        'Test Bank Assets:Test  SGD unproven',
        '5 2030-03-01 20 | A',
      ]);
    });

    test('is reported if it, or its day, isn’t there', () {
      const problem =
          'isn’t where format test looks for it, so it can’t be used to check the rows.';
      expect(read('As at:,2030-03-05\n', '2030-03-01,A,,20\n'), [
        'Test Bank Assets:Test  SGD noBalance',
        '3 2030-03-01 20 | A',
        'line null balance-not-found: The bank’s balance $problem',
      ]);
      expect(read('Balance:,100\n', '2030-03-01,A,,20\n'), [
        'Test Bank Assets:Test  SGD unproven',
        '3 2030-03-01 20 | A',
        'line null balance-not-found: The bank’s balance is here, but its day $problem',
      ]);
    });

    test('of two downloads joined together, whose shared rows are read once', () {
      // The second download, below, goes on where the first one starts. Both have all of 5 March.
      const rows =
          '2030-03-08,D,1,\n2030-03-05,C,2,\n2030-03-05,C,2,\n2030-03-05,C,2,\n2030-03-05,B,3,\n'
          '2030-03-01,A,,20\n';
      const joined =
          '2030-03-08,D,1,\n2030-03-05,C,2,\n2030-03-05,C,2,\n2030-03-05,B,3,\n'
          '2030-03-06,X,4,\n2030-03-05,C,2,\n2030-03-05,C,2,\n2030-03-05,B,3,\n2030-03-01,A,,20\n';
      const message =
          'This file looks like two downloads joined together, and this row is in both, so it was '
          'read once.';
      expect(read(above, joined), [
        'Test Bank Assets:Test  SGD unproven',
        '12 2030-03-01 20 | A',
        '11 2030-03-05 -3 | B',
        '10 2030-03-05 -2 | C',
        '9 2030-03-05 -2 | C',
        '8 2030-03-06 -4 | X',
        '4 2030-03-08 -1 | D',
        for (final line in [5, 6, 7]) 'line $line repeated-row: $message',
      ]);
      // Without a seam, three identical charges are three charges.
      expect(read(above, rows), hasLength(7));
    });
  });

  group('a balance before and after', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum"',
      find: r"""balance = 'Balance:,(-?[\d.]+)'
balance_day = 'As at:,(\S+)'""",
      columns: 'amount = "Sum"',
      read: 'owed_is_positive = true',
      tables: "[rows]\nopening_balance = '^,Before,'",
    );
    List<String> read(String rows) =>
        readWith(format, 'Balance:,30\nAs at:,2030-03-05\nDate,Details,Sum\n$rows');

    test('adds up', () {
      expect(read(',Before,20\n2030-03-01,Payment,-20\n2030-03-05,Shop,30\n'), [
        'Test Bank Assets:Test  SGD addsUp',
        'start of 2030-03-01: -20',
        'start of 2030-03-05: 0',
        '5 2030-03-01 20 | Payment',
        '6 2030-03-05 -30 | Shop',
      ]);
    });

    test('shows what is missing', () {
      expect(read(',Before,20\n2030-03-05,Shop,30\n'), [
        'Test Bank Assets:Test  SGD doesNotAddUp missing 20',
        'start of 2030-03-05: 0',
        '5 2030-03-05 -30 | Shop',
      ]);
    });

    test('has both of them as the bank says them, also if they don’t fit', () {
      const csv =
          'Balance:,30\nAs at:,2030-03-05\nDate,Details,Sum\n,Before,20\n2030-03-05,Shop,30\n';
      final file = readStatement('test.csv', bytesOf(csv), [Format.parse(format)]);
      final statement = file.statements.single;
      expect('${statement.opening}, then ${statement.closing}', '-20, then -30');
    });

    test('can’t have two before it', () {
      expect(
        read(',Before,20\n2030-03-01,Payment,-20\n,Before,0\n').last,
        'line 6 unreadable-row: This is a second opening balance.',
      );
    });

    test('proves nothing if the first one isn’t there', () {
      expect(read('2030-03-05,Shop,30\n').first, 'Test Bank Assets:Test  SGD unproven');
    });
  });

  group('a balance after every row, and before and after all of them', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum", "Left"',
      columns: 'amount = "Sum"\nbalance = "Left"',
      tables: "[rows]\nopening_balance = '^,Before,'\nclosing_balance = '^,After,'",
    );
    List<String> read(String rows) => readWith(format, 'Date,Details,Sum,Left\n$rows');
    const rows = '2030-03-01,A,5,15\n2030-03-02,B,-3,12\n';

    test('adds up', () {
      expect(read(',Before,,10\n$rows,After,,12\n').take(4), [
        'Test Bank Assets:Test  SGD addsUp',
        'start of 2030-03-01: 10',
        'start of 2030-03-02: 15',
        // The bank doesn't say the day of the last one.
        'at some moment: 12',
      ]);
    });

    test('shows what is missing before the first row or after the last', () {
      expect(read(',Before,,8\n$rows,After,,12\n').first, endsWith('doesNotAddUp missing 2'));
      expect(read(',Before,,10\n$rows,After,,9\n').first, endsWith('doesNotAddUp missing -3'));
    });

    test('proves nothing if the rows start from another balance', () {
      expect(read(',Before,,20\n$rows,After,,22\n').first, endsWith('unproven'));
    });

    test('is reported if one isn’t there', () {
      const place = 'isn’t where format test looks for it';
      expect(read('$rows,After,,12\n').last, contains('before the first row $place'));
      expect(read(',Before,,10\n$rows').last, contains('The bank’s balance $place'));
    });

    test('can’t be there twice', () {
      expect(
        read(',Before,,10\n$rows,After,,12\n,After,,12\n').last,
        'line 6 unreadable-row: This is a second closing balance.',
      );
    });
  });

  group('several statements in one file, each below the balance of the one before', () {
    final format = testFormat(
      header: '"Date", "Details", "Sum"',
      columns: 'amount = "Sum"',
      tables: "[rows]\nopening_balance = '^,Before,'",
    );
    List<String> read(String rows) => readWith(
      format,
      'Date,Details,Sum\n$rows',
    ).where((line) => line.startsWith(RegExp('Test|start|line'))).toList();

    // It held 10 before 1 March, 7 after that statement, and 2 after the next one.
    const first = ',Before,10\n2030-03-01,A,-1\n2030-03-05,B,-2\n';
    const second = ',Before,7\n2030-03-05,C,-5\n';
    const third = ',Before,2\n2030-03-09,D,-1\n';

    test('are checked against each other, whichever comes first', () {
      String newestFirst(String part) {
        final [before, ...rows] = part.trim().split('\n');
        return '${[before, ...rows.reversed].join('\n')}\n';
      }

      const expected = [
        // Nothing says what it held after the last row.
        'Test Bank Assets:Test  SGD unproven',
        'start of 2030-03-01: 10',
        // B was posted on the same day as C, but is on the statement before.
        'start of 2030-03-05: 9',
        'start of 2030-03-09: 2',
      ];
      expect(read('$first$second$third'), expected);
      expect(read([third, second, first].map(newestFirst).join()), expected);
    });

    test('are checked if there is only one row, whichever comes first', () {
      const only = ',Before,10\n2030-03-01,A,-3\n', none = ',Before,7\n';
      const expected = ['Test Bank Assets:Test  SGD unproven', 'start of 2030-03-01: 10'];
      expect(read('$only$none'), expected);
      expect(read('$none$only'), expected);
      expect(read(',Before,6\n$only').first, contains('doesNotAddUp missing'));
    });

    test('are checked by the balance after each row if there is one', () {
      final format = testFormat(
        header: '"Date", "Details", "Sum", "Left"',
        columns: 'amount = "Sum"\nbalance = "Left"',
        tables: "[rows]\nopening_balance = '^,Before,'",
      );
      const newestFirst =
          ',Before,,7\n2030-03-06,C,-1,1\n2030-03-05,B,-5,2\n,Before,,10\n2030-03-01,A,-3,7\n';
      expect(
        readWith(format, 'Date,Details,Sum,Left\n$newestFirst').first,
        'Test Bank Assets:Test  SGD addsUp',
      );
    });

    test('show what is missing between two of them', () {
      expect(
        read('$first${second.replaceFirst('-5', '-4')}$third').first,
        'Test Bank Assets:Test  SGD doesNotAddUp missing -1',
      );
    });

    test('say nothing for certain once a line can’t be read', () {
      expect(read('$first$second${third}2030-03-09,E,five\n'), [
        'Test Bank Assets:Test  SGD unproven',
        'line 9 unreadable-row: “five” isn’t a number.',
      ]);
      expect(read('$first${second.replaceFirst('-5', 'five')}$third'), [
        'Test Bank Assets:Test  SGD doesNotAddUp missing -5',
        'line 6 unreadable-row: “five” isn’t a number.',
      ]);
    });
  });
}
