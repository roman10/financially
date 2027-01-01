import 'dart:io';

import 'package:fin/fin.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Odd files, formats and arguments given to the command line. Everything here is invented.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fin_hostile'));
  tearDown(() => dir.deleteSync(recursive: true));

  String at(String name) => p.join(dir.path, name);
  String write(String name, String content) {
    final file = File(at(name))..createSync(recursive: true);
    return (file..writeAsStringSync(content)).path;
  }

  Future<(int, String)> fin(List<String> args) async {
    final out = StringBuffer();
    final code = await runFin(
      ['-l', at('a.fin'), ...args],
      out: out,
      err: out,
      environment: {'FIN_FORMATS': at('formats')},
    );
    return (code, '$out');
  }

  /// The balance of [account] as `fin balances` shows it.
  Future<String?> balance(String account) async {
    final shown = (await fin(['balances'])).$2;
    return RegExp('^${RegExp.escape(account)} +(\\S+)', multiLine: true).firstMatch(shown)?[1];
  }

  /// A format of an invented bank. Its files have [columns], and the account number if [numbered].
  void addFormat(
    String id, {
    String bank = 'Kestrel',
    String account = 'Assets:Kestrel',
    List<String> columns = const ['Date', 'Details', 'Amount', 'Balance'],
    bool numbered = false,
  }) => write('formats/$id.toml', '''
id = "$id"
bank = "$bank"
account = "$account"
currency = "SGD"
[match]
header = [${columns.map((c) => '"$c"').join(', ')}]
${numbered ? "[find]\naccount = 'Account:,([\\w ]+)'" : ''}
[columns]
day = "Date"
text = "Details"
amount = "Amount"
${columns.contains('Balance') ? 'balance = "Balance"' : ''}
[read]
day = "%Y-%m-%d"
''');

  const header = 'Date,Details,Amount,Balance\n';

  test('a download that was cut off doesn’t leave a wrong row beside the right one', () async {
    const card =
        'Account details for:,OCBC Example Credit Card 1111-2222-3333-4444\nCredit limit,1\n'
        'Transaction date,Description,Withdrawals (SGD),Deposits (SGD)\n'
        '21/03/2030,EXAMPLE CAFE,6.40,\n18/03/2030,EXAMPLE TOYS,845.00,\n';
    Directory(at('formats')).createSync();
    final cut = card.substring(0, card.indexOf('845.00') + 2);
    final (code, said) = await fin(['import', write('cut.csv', cut)]);
    expect(said, contains('cut.csv:5: The file ends in the middle of this line'));
    expect(code, 1);
    await fin(['import', write('whole.csv', card)]);
    expect(await balance('Liabilities:OCBC:Card:4444'), '-851.40');
  });

  group('an account that sits above another in the ledger', () {
    // Beancount would count what is in Assets:Kestrel:Fixed when it checks Assets:Kestrel, so the
    // first gets a name of its own.
    setUp(() {
      addFormat('xx.daily');
      addFormat(
        'xx.fixed',
        account: 'Assets:Kestrel:Fixed',
        columns: ['Date', 'Details', 'Amount', 'Balance', 'Rate'],
      );
      write('daily.csv', '${header}2030-03-01,A,-5.00,95.00\n2030-03-09,B,-5.00,90.00\n');
      write(
        'fixed.csv',
        'Date,Details,Amount,Balance,Rate\n2030-02-01,C,-400.00,600.00,\n'
            '2030-02-05,D,-1.00,599.00,\n',
      );
    });

    test('holds what its own file says', () async {
      await fin(['import', at('daily.csv'), at('fixed.csv')]);
      expect(await balance('Assets:Kestrel:Fixed'), '599.00');
      expect(await balance('Assets:Kestrel:No-Number'), '90.00');
    });

    test('has no problem that isn’t there', () async {
      await fin(['import', at('daily.csv'), at('fixed.csv')]);
      expect((await fin(['check'])).$2, startsWith('No problems'));
    });
  });

  group('one account that two files write differently isn’t counted twice', () {
    const rows = '2030-03-01,Rent,-400.00,600.00\n2030-03-05,Tea,-1.00,599.00\n';

    test('with small letters in its number', () async {
      addFormat('xx.kestrel', numbered: true);
      final a = write('a.csv', 'Account:,GB12ABCD1234\n$header$rows');
      final b = write('b.csv', 'Account:,gb12 abcd 1234\n$header$rows\n');
      await fin(['import', a, b]);
      expect(
        (await fin(['balances'])).$2,
        contains(RegExp(r'^Assets\S+ +599.00 ', multiLine: true)),
      );
    });

    test('with small letters in the name of the bank', () async {
      addFormat('xx.old', numbered: true);
      addFormat(
        'xx.new',
        bank: 'KESTREL',
        numbered: true,
        columns: ['Date', 'Details', 'Amount', 'Balance', 'Rate'],
      );
      await fin(['import', write('a.csv', 'Account:,700001234\n$header$rows')]);
      final other = '$header$rows'
          .replaceAll('Balance', 'Balance,Rate')
          .replaceAll('.00\n', '.00,\n');
      final (code, _) = await fin(['import', write('b.csv', 'Account:,700001234\n$other')]);
      expect(code, 0);
      expect(await balance('Assets:Kestrel:1234'), '599.00');
    });
  });

  test('a row on the first day there is doesn’t make the ledger unusable', () async {
    addFormat('xx.kestrel');
    // What some programs write when there is no day.
    await fin([
      'import',
      write('a.csv', '${header}0001-01-01,Odd,1.00,95.00\n2030-03-01,Tea,-1.00,94.00\n'),
    ]);
    for (final command in ['check', 'balances', 'export']) {
      final (code, said) = await fin([command]);
      expect(code, lessThan(2), reason: '$command: $said');
    }
  });

  group('lines that can’t be read', () {
    setUp(() => addFormat('xx.kestrel'));

    test('in files with the same name can be told apart', () async {
      final months = {
        for (final month in ['jan', 'feb'])
          month: write('files/$month/statement.csv', '${header}2030-01-05,TEA,$month,94.00\n'),
      };
      final asFolder = (await fin(['import', at('files')])).$2;
      final checked = (await fin(['check'])).$2;
      await fin(['undo']);
      final asFiles = (await fin(['import', ...months.values])).$2;
      for (final said in [asFolder, checked, asFiles]) {
        for (final month in months.keys) {
          expect(said, contains('  $month/statement.csv:2: “$month” isn’t a number.'));
        }
      }
    });

    test('can all be seen, however many there are', () async {
      final path = write('a.csv', '$header${'2030-01-05,TEA,x,94.00\n' * 30}');
      expect((await fin(['import', path])).$2, contains('and 10 more. To see everything about'));
      for (final command in [
        ['formats', path],
        ['check'],
      ]) {
        final said = (await fin(command)).$2;
        expect('isn’t a number'.allMatches(said), hasLength(30), reason: '$command');
      }
    });
  });

  test('units from before a share split are never shown as if they were right', () async {
    final released = write(
      'released.csv',
      'Date,Order Number,Plan,Type,Order Status,Price,Quantity,Net Share Proceeds,'
          'Net Share Proceeds,Tax Payment Method\n'
          '01-Mar-2030,1,EXA Units,Released Shares,Completed,\$10.00,80.000,0,0,N/A\n',
    );
    final sold = write(
      'sold.csv',
      'Execution Date,Order Number,Plan,Type,Order Status,Price,Quantity,Net Amount,'
          'Net Share Proceeds,Tax Payment Method\n'
          '20-Mar-2030,2,EXA Units,Sale,Complete,\$200.00,-3.00,\$600.00,0,N/A\n'
          'Please note that any sales on or prior to the April 1, 2030 stock split are pre-split.\n',
    );
    Directory(at('formats')).createSync();
    await fin(['import', released]);
    expect((await fin(['check'])).$1, 0);
    final (code, said) = await fin(['import', sold]);
    expect(said, contains('sold.csv:3: Some units here are from before a share split'));
    expect(code, 1);
    final (checked, found) = await fin(['check']);
    expect(found, contains('sold.csv:3: Some units here are from before a share split'));
    expect(checked, 1);
    for (final command in ['holdings', 'balances']) {
      final shown = (await fin([command])).$2;
      expect(shown, contains('The units of Assets:MorganStanley are wrong'), reason: command);
    }
    await fin(['undo']);
    expect((await fin(['holdings'])).$2, isNot(contains('wrong')));
  });

  test('awkward text comes back the same after an export', () async {
    addFormat('xx.kestrel');
    const text = r'SAY ""HI"" \ BACK\ ; not a comment #tag ^link 2030-01-01 * 😀 中文';
    await fin(['import', write('a.csv', '${header}2030-03-01,"$text",-5.00,95.00\n')]);
    await fin(['export', '-o', at('a.beancount')]);
    await fin(['undo']);
    expect((await fin(['import', at('a.beancount')])).$1, 0);
    expect((await fin(['show', '中文'])).$2, contains(r'\"HI\" \\ BACK\\ ; not'));
    expect(await balance('Assets:Kestrel'), '95.00');
  });

  test('a statement without rows is fine, and an empty file is named', () async {
    addFormat('xx.kestrel');
    expect((await fin(['import', write('a.csv', header)])).$1, 0);
    expect((await fin(['check'])).$1, 0);
    final (code, said) = await fin(['import', write('b.csv', '')]);
    expect(said, contains('b.csv: The file is empty.'));
    expect(code, 2);
  });

  test('wrong arguments are refused in words', () async {
    addFormat('xx.kestrel');
    final path = write('a.csv', '${header}2030-03-01,Tea,-1.00,94.00\n');
    await fin(['import', path]);
    final cases = {
      ['import']: 'Name the files',
      ['import', '']: 'There is no file',
      ['formats', dir.path]: 'Is a directory',
      ['formats', '--formats', path]: 'There is no folder',
      ['set-balance', 'Assets:Kestrel', '2030-02-30', '5']: 'isn’t a date',
      ['set-balance', 'Assets:Kestrel', '2030-03-01', '1e5']: 'isn’t an amount',
      ['set-balance', 'assets:kestrel', '2030-03-01', '5']: 'No bank file is about',
      ['balances', '--at', '2030-13-01']: 'isn’t a date',
      ['balances', 'Kestrle']: 'No account with “Kestrle” in its name',
      ['log', '-n', '-1']: 'whole number above zero',
      ['show']: 'Give an id',
      ['undo', 'zzz']: 'No change has the id',
      ['export', '-o', at('none/a')]: 'Can’t use',
      ['holdings', 'x']: 'does not take any arguments',
    };
    for (final MapEntry(key: args, value: reason) in cases.entries) {
      final (code, said) = await fin(args);
      expect(said, contains(reason), reason: '$args');
      expect(code, 2, reason: '$args');
    }
  });
}
