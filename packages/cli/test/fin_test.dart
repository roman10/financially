import 'dart:io';

import 'package:fin/fin.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../importer/test/pdf_portfolio_test.dart' as portfolio;
import '../../importer/test/saxo_test.dart' as saxo;
import '../../importer/test/xls_writer.dart';
import '../../importer/test/xlsx_test.dart' as excel;
import '../../pdf_text/test/pdf_writer.dart';

const text = '''
2026-01-01 open Assets:Kestrel SGD
2026-01-01 open Assets:Broker
2026-01-01 open Equity:Opening
2026-01-01 * "Opening balance"
  Assets:Kestrel  1000.00 SGD
  Equity:Opening
2026-01-06 * "Buy fund"
  Assets:Broker  10 LION {20.00 SGD}
  Assets:Kestrel
2026-01-07 price LION 21.00 SGD
''';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fin_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  String at(String name) => p.join(dir.path, name);
  String write(String name, String content) => (File(at(name))..writeAsStringSync(content)).path;

  Future<(int, String)> fin(List<String> args, {Map<String, String> environment = const {}}) async {
    final out = StringBuffer();
    final code = await runFin(
      ['-l', at('a.fin'), ...args],
      out: out,
      err: out,
      environment: environment,
    );
    return (code, '$out');
  }

  Future<void> expectRefused(List<String> args, String reason) async {
    final (code, said) = await fin(args);
    expect(said, contains(reason));
    expect(code, 2);
  }

  void expectSays((int, String) result, int code, Object? matcher) {
    expect(result.$2, matcher);
    expect(result.$1, code);
  }

  test('a price that is typed counts for its day, and an export has it', () async {
    await fin(['import', write('a.beancount', text)]);
    expectSays(
      await fin(['price', 'LION', '1,022.50', 'SGD', '--on', '2026-01-09']),
      0,
      startsWith('1 LION was worth 1022.50 SGD on 2026-01-09.\nTo take it back: fin undo '),
    );
    expect((await fin(['holdings'])).$2, contains('10225.00'));
    expect((await fin(['holdings', '--at', '2026-01-08'])).$2, contains('210.00'));
    expect((await fin(['export'])).$2, matches(RegExp('2026-01-09 price LION +1022.50 SGD')));
    await expectRefused(['price', 'LION'], 'Say it like this');
    await expectRefused(['price', 'LION', 'much', 'SGD'], '“much” isn’t an amount');
    await expectRefused(['price', 'LION', '4', 'LION'], '“LION” isn’t a currency');
    await expectRefused(['price', 'TIGER', '4', 'SGD'], 'The ledger has no “TIGER”');
  });

  test('import, look around, undo', () async {
    final (code, imported) = await fin(['import', write('a.beancount', text)]);
    expect(code, 0, reason: imported);
    expect(imported, contains('Added 6, changed 0, already there 0.'));
    expect(await fin(['check']), (0, 'No problems in 6 entries.\n'));
    expect((await fin(['balances', 'kestrel'])).$2, 'Assets:Kestrel  800.00  SGD\n');
    expect((await fin(['balances', '--at', '2026-01-05'])).$2, isNot(contains('LION')));
    expect(
      (await fin(['holdings'])).$2,
      contains(RegExp(r'Assets:Broker +10 +LION +200.00 +210.00 +SGD')),
    );
    final shown = (await fin(['show', 'buy', 'fund'])).$2;
    expect(shown, contains('From  a.beancount, lines 7 to 9\n'));
    expect((await fin(['undo'])).$2, contains('Took back “Imported a.beancount”.'));
    expect((await fin(['balances'])).$2, isEmpty);
    expect((await fin(['undo'])).$1, 2);
  });

  test('mergers, spin-offs and rights are recorded', () async {
    await fin(['import', write('a.beancount', text)]);
    await expectRefused(['spin-off', 'LION', '1', 'LION-R', 'for', '2'], 'fin spin-off ACME');
    expectSays(
      await fin([
        ...['spin-off', 'lion', '1', 'lion-r', 'for', '2', '--cost', '0', '--on', '2026-01-08'],
      ]),
      0,
      contains('1 LION-R for every 2 LION from 2026-01-08 on.'),
    );
    await expectRefused(['use-rights', '4', 'LION-R'], 'fin use-rights 10 ACME-R');
    expectSays(
      await fin([
        ...['use-rights', '4', 'LION-R', 'for', '4', 'LION', '--paid', '60'],
        ...['--in', 'broker', '--from', 'kestrel', '--on', '2026-01-09'],
      ]),
      0,
      contains('Bought 4 LION with 4 LION-R on 2026-01-09.'),
    );
    expect((await fin(['balances', 'kestrel'])).$2, contains('740.00'));
    await expectRefused(['expire', '1', 'LION-R'], 'fin expire 10 ACME-R');
    expectSays(
      await fin(['expire', '1', 'LION-R', '--in', 'broker', '--on', '2026-01-10']),
      0,
      contains('1 LION-R gone on 2026-01-10.'),
    );
    final merger = ['merger', 'LION', '1', 'TIGER', 'for', '2', '--on', '2026-01-11'];
    await expectRefused([...merger, '--cash', '10'], 'If money came too');
    expectSays(
      await fin([...merger, '--cash', '70', '--to', 'kestrel', '--price', '30']),
      0,
      contains('1 TIGER for every 2 LION from 2026-01-11 on.'),
    );
    expect(
      (await fin(['holdings'])).$2,
      allOf(contains(RegExp(r'Broker +7 +TIGER +195.00')), isNot(contains('LION'))),
    );
    expect((await fin(['balances', 'kestrel'])).$2, contains('810.00'));
    expectSays(await fin(['check']), 0, anything);
  });

  test('a split and a move of units are recorded, and can be taken back', () async {
    await fin(['import', write('a.beancount', text)]);
    await expectRefused(['split', 'LION', '3'], 'Say it like this: fin split');
    await expectRefused([
      'split',
      'TIGER',
      '3',
      'for',
      '1',
    ], 'The ledger has no investment “TIGER”');
    await expectRefused(['split', 'LION', '3', 'for', '3'], 'That would change nothing');
    await expectRefused([
      'split',
      'LION',
      '3',
      'for',
      '1',
      '--on',
      '2999-01-01',
    ], 'hasn’t come yet');
    await expectRefused([
      ...['split', 'LION', '3', 'for', '1', '--on', '2026-01-02'],
    ], 'The ledger has no LION from before 2026-01-02.');
    expectSays(
      await fin(['split', 'lion', '3', 'for', '1', '--on', '2026-01-08']),
      0,
      allOf(contains('3 LION for every 1 from 2026-01-08 on.'), contains('fin undo')),
    );
    expectSays(
      await fin(['split', 'LION', '3', 'for', '1', '--on', '2026-01-08']),
      0,
      contains('has that already'),
    );
    // Nothing was gained by it, and the price from before it is for an old one.
    expect((await fin(['gains'])).$2, contains(RegExp('LION +10.00 +0.00')));

    await expectRefused(['move', '3', 'LION', '--from', 'broker'], 'Say it like this: fin move');
    final move = ['--from', 'broker', '--to', 'Assets:Heron', '--on', '2026-01-09'];
    await expectRefused(['move', '31', 'LION', ...move], 'Only 30 of the 31 LION');
    expectSays(
      await fin(['move', '12', 'LION', ...move]),
      0,
      contains('Moved 12 LION from Assets:Broker to Assets:Heron on 2026-01-09.'),
    );
    expect(
      (await fin(['balances'])).$2,
      allOf(contains(RegExp('Assets:Heron +12 +LION')), contains(RegExp('Broker +18 +LION'))),
    );
    expectSays(await fin(['check']), 0, anything);
    await fin(['undo']);
    expect((await fin(['balances'])).$2, isNot(contains('Heron')));
  });

  test('gains are on what is held and by sales, less the fees', () async {
    final file = write('a.beancount', '''
$text
2026-01-08 * "Sell some"
  Assets:Broker  -4 LION {} @ 23.00 SGD
  Expenses:Fees  2.00 SGD
  Assets:Kestrel  90.00 SGD
  Income:Gains
2026-01-08 open Expenses:Fees
2026-01-08 open Income:Gains
''');
    await fin(['import', file]);
    Matcher row(String held, String sold, String paid, String fees, String after) =>
        contains(RegExp('Assets:Broker +LION +$held +$sold +$paid +$fees +$after +SGD'));
    // What some were sold for is their newest price.
    expect((await fin(['gains'])).$2, row('18.00', '12.00', '0.00', '2.00', '28.00'));
    expect(
      (await fin(['gains', '--at', '2026-01-07'])).$2,
      row('10.00', '0.00', '0.00', '0.00', '10.00'),
    );
    expect((await fin(['gains', '--at', '2026-01-08'])).$2, contains('SGD  14.0% in 2 days'));
    expect((await fin(['holdings'])).$2, contains(RegExp(r'LION +120.00 +138.00 +SGD +20.0000')));

    final short = write('b.beancount', '''
2026-01-01 open Assets:Other
2026-01-09 * "Sell first"
  Assets:Other  -10 KITE {5.00 SGD}
  Assets:Kestrel  50.00 SGD
''');
    await fin(['import', short]);
    final said = (await fin(['gains'])).$2;
    expect(
      said,
      contains(RegExp('Assets:Other +KITE +unknown +unknown +0.00 +0.00 +unknown +SGD')),
    );
    expect(said, contains('More of KITE was sold than had come in.'));
  });

  test('says what is wrong and sets the exit code', () async {
    expect((await fin(['balances'])).$1, 2);
    expect((await fin(['import', at('missing')])).$2, contains('There is no file or folder at'));
    expect(File(at('a.fin')).existsSync(), isFalse);
    write('a.fin', 'not a ledger, just text that is long enough to look at');
    expect(await fin(['check']), (
      2,
      'This file is not a Pursefolk ledger, or the app has locked it, so choose another.\n',
    ));
    File(at('a.fin')).deleteSync();
    expect((await fin(['nonsense'])).$1, 2);
    await fin([
      'import',
      write('b.beancount', text.replaceFirst('  Equity:Opening\n', '  Equity:Opening  5 SGD\n')),
    ]);
    expect((await fin(['check'])).$1, 1);
    expect((await fin(['balances', '--at', 'soon'])).$2, contains('isn’t a date'));
  });

  test('undo takes back a change that an undo brought back', () async {
    final imported = (await fin(['import', write('a.beancount', text)])).$2;
    await fin(['undo']);
    final undo = (await fin(['log'])).$2.split(' ').first;
    expect((await fin(['undo', undo])).$2, contains('Took back “Undo: Imported a.beancount”.'));
    expect((await fin(['undo'])).$2, contains('Took back “Imported a.beancount”.'));
    expect((await fin(['undo', imported.trim().split(' ').last, undo])).$1, 2);
  });

  test('an export never replaces the ledger itself', () async {
    await fin(['import', write('a.beancount', text)]);
    Link(at('link.fin')).createSync(at('a.fin'));
    for (final name in ['a.fin', 'link.fin']) {
      await expectRefused(['export', '-o', at(name)], 'is the ledger itself');
    }
    expect((await fin(['check'])).$1, 0);
  });

  test('files and folders that can’t be used are told apart from problems in a file', () async {
    final folder = Directory(at('folder'))..createSync();
    final path = write('a.beancount', text);
    Process.runSync('chmod', ['000', write('locked.beancount', text)]);
    await expectRefused(['import', at('locked.beancount')], 'Permission denied');
    await expectRefused(['import', folder.path], 'no file here that can be read');
    expect(File(at('a.fin')).existsSync(), isFalse);
    await expectRefused(['-l', folder.path, 'check'], 'can’t be a ledger');
    await expectRefused(['-l', '', 'import', path], 'can’t be a ledger');
    await expectRefused(['-l', at('no/a.fin'), 'import', path], 'no folder');

    await fin(['import', path]);
    await expectRefused(['check', path], 'does not take any arguments');
    Process.runSync('chmod', ['444', at('a.fin')]);
    await expectRefused(['undo'], 'Nothing was saved');
  });

  test('a damaged ledger is reported plainly', () async {
    await fin(['import', write('a.beancount', text * 200)]);
    final file = File(at('a.fin')), bytes = file.readAsBytesSync();
    file.writeAsBytesSync(bytes..fillRange(bytes.length ~/ 2, bytes.length, 7));
    await expectRefused(['balances'], 'may be damaged');
  });

  group('Bank files', () {
    final fixtures = p.join('..', 'importer', 'test', 'fixtures');

    /// A file from an invented bank, whose format is in the folder that [bank] uses. Each row is a
    /// day, what it says, its amount and the balance after it.
    String write(String name, String rows) {
      final path = at(name);
      Directory(p.dirname(path)).createSync(recursive: true);
      File(path).writeAsStringSync('Account:,700001234\nDate,Details,Amount,Balance\n$rows');
      return path;
    }

    Future<(int, String)> bank(List<String> args) =>
        fin(args, environment: {'FIN_FORMATS': at('formats')});

    setUp(() {
      File(at('formats/kestrel.toml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
id = "xx.kestrel"
bank = "Kestrel"
account = "Assets:Kestrel"
currency = "SGD"
[match]
header = ["Date", "Details", "Amount", "Balance"]
[find]
account = 'Account:,(\\d+)'
[columns]
day = "Date"
text = "Details"
amount = "Amount"
balance = "Balance"
[read]
day = "%Y-%m-%d"
''');
    });

    const january = '2026-01-05,LUNCH,-5.00,95.00\n2026-01-20,SALARY,900.00,995.00\n';
    const february = '2026-01-20,SALARY,900.00,995.00\n2026-02-03,LUNCH,-5.00,990.00\n';

    test('in a folder are imported as one change, and only once', () async {
      for (final file in Directory(fixtures).listSync().cast<File>()) {
        final folder = p.basename(file.path).startsWith('sg.') ? 'files/2030' : 'files';
        Directory(at(folder)).createSync(recursive: true);
        file.copySync(at('$folder/${p.basename(file.path)}'));
      }
      for (final name in ['a.doc', '2030/b.DOC', 'notes', '.hidden.csv']) {
        File(at('files/$name')).writeAsStringSync('x');
      }
      Link(at('files/again')).createSync(at('files'));

      final (code, said) = await fin(['import', at('files'), at('files/2030/sg.citi.card.csv')]);
      expect(said, contains('Read 27 bank files:\n'));
      expect(said, contains(RegExp(r'^  sg\.uob\.card\.v2 +1$', multiLine: true)));
      expect(said, contains('Added 92 rows, already there 11.\nTo take it back: fin undo '));
      expect(said, contains('searched for CSV, Excel and PDF: '));
      expect(said, allOf(contains('2 .doc'), contains('1 without an ending')));
      expect(said, isNot(contains('hidden')));
      expect(said, contains('fin set-balance Liabilities:Citi:Card:4444 2030-03-02 <amount> SGD'));
      // Four invented files have a row that isn't final, one has units from before a share split,
      // three say something else about one card on one day, and three don't say whose dollars they
      // are in.
      expect(said, contains('10 things to look at:\n'));
      expect(said, contains('  files/us.morgan-stanley.withdrawals.csv:4: Some units'));
      expect(
        said,
        contains('  files/2030/sg.uob.card.history.csv:11: The bank hasn’t posted this'),
      );
      expect(code, 1);

      final again = (await fin(['import', at('files')])).$2;
      expect(again, contains('Added 0 rows, already there 103.\n'));
      expect(again, isNot(contains('To take it back')));
      expect((await fin(['log'])).$2.trim().split('\n'), hasLength(1));

      expect((await fin(['undo'])).$2, contains('Took back “Imported 27 files”.\n'));
      expect((await fin(['accounts'])).$2, contains('No bank files yet.'));
      expect((await fin(['balances'])).$2, isEmpty);
    });

    test('can be XLS, and have the same rows as a CSV', () async {
      final sheet = xls([
        ['Account:', '700001234'],
        ['Date', 'Details', 'Amount', 'Balance'],
        [DateTime.utc(2026, 1, 20), 'SALARY', 900, 995],
        [DateTime.utc(2026, 2, 3), 'DINNER', const Shown(-5, 4), const Shown(990, 4)],
      ]);
      write('files/jan.csv', january);
      File(at('files/FEB.XLS')).writeAsBytesSync(sheet);
      File(at('files/cut.xls')).writeAsBytesSync(sheet.sublist(0, sheet.length ~/ 2));
      File(at('files/mar.ods')).writeAsStringSync('x');
      final (code, said) = await bank(['import', at('files')]);
      expect(said, contains('Read 2 bank files:\n  xx.kestrel  2\nAdded 3 rows, already there 1.'));
      expect(said, contains('  cut.xls: This Excel file is damaged or only a part of it'));
      expect(said, contains('searched for CSV, Excel and PDF: 1 .ods.'));
      expect(code, 1);
      expect((await bank(['balances', 'kestrel'])).$2, contains('990.00'));
      expect((await bank(['show', 'dinner'])).$2, contains('FEB.XLS, line 4\n'));
      expect(
        (await bank(['formats', at('files/FEB.XLS')])).$2,
        startsWith('FEB.XLS fits xx.kestrel.\n'),
      );
      // By its own name it's told what to do, although a folder leaves it alone.
      File(at('files/mar.ods')).writeAsStringSync('PK\x03\x04 content.xml');
      await expectRefused(['import', at('files/mar.ods')], 'This is a ZIP file');
    });

    test('can be made up, for showing somebody how they look', () async {
      Directory(at('files')).createSync();
      final file = at('files/saxo_USD.csv');
      File(p.join(fixtures, 'saxo.cash.usd.csv')).copySync(file);
      final (code, said) = await fin(['sample', file, '--to', at('files/made_USD.csv')]);
      expect(code, 0);
      expect(said, contains('Read it before you give it to anybody.'));
      expect(
        (await fin(['formats', at('files/made_USD.csv')])).$2,
        startsWith('made_USD.csv fits saxo.cash.\n'),
      );
      // Never over a file that is there, such as the one from the bank.
      await expectRefused(['sample', file, '--to', file], 'There is something at');
      File(at('files/a.pdf')).writeAsStringSync('%PDF-1.4');
      await expectRefused(['sample', at('files/a.pdf')], 'Only CSV and Excel files');
    });

    test('can have the same rows as CSV, XLSX and PDF, which count once', () async {
      Directory(at('files')).createSync();
      File(p.join(fixtures, 'saxo.cash.usd.csv')).copySync(at('files/usd.csv'));
      File(at('files/usd.xlsx')).writeAsBytesSync(excel.saxo());
      File(at('files/usd.pdf')).writeAsBytesSync(portfolio.bytesFor(portfolio.saxo));
      final said = (await fin(['import', at('files')])).$2;
      expect(said, contains('Read 3 bank files:'));
      expect(said, contains('Added 4 rows, already there 6.'));
      expect((await fin(['import', at('files')])).$2, contains('Added 0 rows, already there 10.'));
      expect((await fin(['balances', 'Assets:Saxo'])).$2, contains('-11.25'));
    });

    test('can be about investments, whose money comes from the same account', () async {
      Directory(at('files')).createSync();
      File(at('files/mar.pdf')).writeAsBytesSync(portfolio.bytesFor(portfolio.portfolios));
      File(at('files/cpf.pdf')).writeAsBytesSync(portfolio.bytesFor(portfolio.history));
      for (final said in ['Added 11 rows, already there 0.', 'Added 0 rows, already there 11.']) {
        expect((await fin(['import', at('files')])).$2, contains(said));
      }
      final held = (await fin(['balances', 'StashAway'])).$2;
      expect(held, allOf(contains('304.60  SGD'), contains('350.0000  KITEFND')));
      expect((await fin(['holdings'])).$2, matches(RegExp('350.0000 +KITEFND +700.00 +742.00')));
      expect((await fin(['balances', 'CPF'])).$2, contains('930.10  SGD'));
      // One of the funds came before this file, which lists it without saying where it is from.
      expectSays(
        await fin(['check']),
        1,
        allOf(startsWith('1 problem:\n'), contains('held 500 Locked Fund more at the end of')),
      );
    });

    test('can be of another account than the one there, if they give no number', () async {
      String hsbc(String name, String rows) =>
          (File(at('$name SGD.csv'))..writeAsStringSync(rows)).path;
      final mine = hsbc('mine', '05/01/2030,PAY,100.00,150.00\n');
      final hers = hsbc('hers', '07/01/2030,PAY,900.00,2900.00\n');
      await fin(['import', mine]);
      expectSays(
        await fin(['import', hers]),
        1,
        allOf(
          contains('Added 0 rows'),
          contains('hers SGD.csv'),
          contains('--account Assets:HSBC'),
        ),
      );
      await expectRefused(['import', hers, '--account', 'Assets:Nest'], 'No bank file is about');
      await expectRefused(['import', hers, '--account', '?'], 'can’t be a name');
      expect((await fin(['import', hers, '--account', 'Mei'])).$2, contains('Added 1 row,'));
      expect(
        (await fin(['balances', 'HSBC'])).$2,
        allOf(contains(RegExp(r'Assets:HSBC:Mei +2900\.00')), contains(' 150.00  SGD')),
      );
      // The files of either are known by what they go on from.
      final next = hsbc('next', '09/01/2030,RAIL,-5.00,2895.00\n');
      await fin(['import', next]);
      expect((await fin(['balances', 'HSBC'])).$2, contains('2895.00'));
    });

    test('can be a broker’s trades, whose money is in the account statement too', () async {
      Directory(at('files')).createSync();
      const cash = '''
Account ID,Posting Date,Value Date,Event,Net Change,Cash Balance,Comment
11111/222222,31-Mar-2030,31-Mar-2030,Custody Fee,-1,8.50,
11111/222222,01-Mar-2030,03-Mar-2030,Tax KITE:xnys 7000000001,-0.50,9.50,
11111/222222,01-Mar-2030,03-Mar-2030,Shares KITE:xnys 7000000001,-60,10,
11111/222222,01-Mar-2030,01-Mar-2030,DEPOSIT  (0000000),70,70,
''';
      File(at('files/cash.USD.csv')).writeAsStringSync(cash);
      File(at('files/trades.xlsx')).writeAsBytesSync(saxo.trades([saxo.bought]));
      File(at('files/held.pdf')).writeAsBytesSync(portfolio.bytesFor(saxo.portfolio));
      expect((await fin(['import', at('files')])).$2, contains('Added 5 rows, already there 0.'));
      expect(
        (await fin(['balances', 'Assets:Saxo'])).$2,
        allOf(contains(RegExp(r' 8\.5 +USD')), contains(RegExp(r'10 +US0000000011'))),
      );
      final exported = (await fin(['export'])).$2;
      expect(exported, contains('US0000000011 {{60.5 USD}}'));
      expect(exported, contains('  name: "Example Kites Inc. - A"'));
      expect(exported, contains(RegExp(r'2030-03-31 price IE0000000033 +199\.8 USD')));
      // This portfolio is about more than what was bought here.
      final (code, said) = await fin(['check']);
      expect(code, 1);
      expect(said, startsWith('1 problem:\n'));
      expect(said, contains('more and 4 Example Kites Inc. - A less at the end of 2030-03-31'));
    });

    group('that are PDFs', () {
      const month = '''
Period: 01 Dec 2030 to 31 Dec 2030
One Account    700-000-123-4
Date     Description                    Withdrawals     Deposits     Balance
                                                SGD          SGD         SGD
01 Dec   BALANCE B/F                                                1,000.00
06 Dec   KITE POWER                           50.00                   950.00
         Total                                50.00         0.00      950.00
----- End of Transaction Details -----
United Overseas Bank Limited   80 Example Street
''';
      const letter = 'Dear customer, thank you for staying with us for all these many years.';
      final statement = pdf([typed(month)]);

      test('are found among others in a folder, and each other one is named', () async {
        Directory(at('files')).createSync();
        File(at('files/Dec.PDF')).writeAsBytesSync(statement);
        for (var i = 0; i < 25; i++) {
          File(at('files/letter$i.pdf')).writeAsBytesSync(pdf([typed(letter)]));
        }
        File(at('files/scan.pdf')).writeAsBytesSync(pdf([picture]));
        final (code, said) = await fin(['import', at('files')]);
        expect(said, contains('  sg.uob.savings.statement  1\nAdded 1 row, already there 0.\n'));
        expect(said, contains('26 files weren’t recognised:\n'));
        for (var i = 0; i < 25; i++) {
          expect(said, contains('  letter$i.pdf: No format fits this PDF.\n'));
        }
        expect(said, contains('  scan.pdf: No text could be made out in this PDF.'));
        expect(code, 1);
        expect((await fin(['import', at('files/Dec.PDF')])).$2, contains('Added 0 rows'));
      });

      test('count a row once that a CSV of the same month has too', () async {
        Directory(at('files')).createSync();
        File(at('files/dec.pdf')).writeAsBytesSync(statement);
        write('files/dec.csv', '''
Account Number:,7000001234,SGD

Transaction Date,Transaction Description,Withdrawal,Deposit,Available Balance
06 Dec 2030,Kite Power,50.00,,950.00
''');
        final (code, said) = await fin(['import', at('files')]);
        expect(said, contains('Added 1 row, already there 1.\n'));
        expect(code, 0);
        expect((await fin(['balances', 'uob'])).$2, contains('950.00'));
      });

      test('say what else they have that can’t be read yet, which is no mistake', () async {
        final loan = pdf([
          typed('''
INFORMATION AT A GLANCE
31 DEC 2030
Your Total Singapore Dollar Loans        200,000.00
Account No. 700000001234
Date     Date     Description        Cheque   Withdrawal   Deposit      Balance
                  BALANCE B/F                                          1,000.00
06 DEC   06 DEC   KITE POWER                       50.00                 950.00
                  BALANCE C/F                                            950.00
Deposit Insurance Scheme
'''),
        ]);
        File(at('dec.pdf')).writeAsBytesSync(loan);
        final (code, said) = await fin(['import', at('dec.pdf')]);
        expect(said, contains('Added 1 row, already there 0.\n'));
        expect(said, isNot(contains('to look at')));
        expect(
          said,
          contains(
            '1 thing to know:\n  dec.pdf: On page 1, “Your Total Singapore Dollar Loans '
            '200,000.00”: This total has something in it that the app can’t read yet.',
          ),
        );
        expect(code, 0);
      });

      test('say what is owed for a loan, and what was paid for it is one answer away', () async {
        String ofMonth(String month, String owed, String before, String after) =>
            '''
INFORMATION AT A GLANCE
31 $month 2031
HOUSING LOAN    580011110000                                               $owed
Your Total Singapore Dollar Loans                                          $owed
Account No. 700000001234
Date     Date     Description                Cheque   Withdrawal   Deposit      Balance
                  BALANCE B/F                                                   $before
03 $month   03 $month   LOAN PAYMENT 580011110000             3,000.00                $after
                  BALANCE C/F                                                   $after
Deposit Insurance Scheme
''';
        Directory(at('files')).createSync();
        for (final (name, text) in [
          ('jan', ofMonth('JAN', '400,000.00', '9,000.00', '6,000.00')),
          ('mar', ofMonth('MAR', '398,000.10', '6,000.00', '3,000.00')),
        ]) {
          File(at('files/$name.pdf')).writeAsBytesSync(pdf([typed(text)]));
        }
        final (code, said) = await fin(['import', at('files')]);
        expect(said, contains('Added 2 rows, already there 0.\n'));
        expect(said, isNot(contains('to know')));
        expect(code, 0);
        const loan = 'Liabilities:OCBC:Loan:0000';
        expect(
          (await fin(['review', '--sure'])).$2,
          contains('  for $loan, because the bank’s text has its number\n'),
        );
        expect((await fin(['accept'])).$2, startsWith('Accepted 2 suggestions:\n  2  $loan\n'));
        final (_, balances) = await fin(['balances', 'loan']);
        expect(balances, contains(RegExp('$loan +-398000.10  SGD\n')));
        expect(balances, contains(RegExp(r'Expenses:Loan-Interest +1000.10  SGD\n')));
        expect((await fin(['check'])).$1, 0);
      });

      test('are read by the built program from any folder', () {
        final built = Process.runSync(Platform.resolvedExecutable, [
          ...['build', 'cli', '-t', p.join('bin', 'fin.dart'), '-o', at('built')],
        ]);
        expect(built.exitCode, 0, reason: '${built.stdout}${built.stderr}');
        File(at('dec.pdf')).writeAsBytesSync(statement);
        // As if it had been moved to another computer, with nothing else around it.
        Directory(at('built/bundle')).renameSync(at('moved'));
        for (final folder in [dir.path, '/']) {
          final ran = Process.runSync(at('moved/bin/fin'), [
            'formats',
            at('dec.pdf'),
          ], workingDirectory: folder);
          expect('${ran.stdout}${ran.stderr}', contains('The rows add up to the bank’s balance.'));
          expect(ran.exitCode, 0);
        }
      }, timeout: const Timeout(Duration(minutes: 2)));
    });

    test('that can’t be read don’t stop the others', () async {
      write('files/good.csv', january);
      write('files/locked.csv', january);
      Process.runSync('chmod', ['000', at('files/locked.csv')]);
      Directory(at('files/closed')).createSync();
      Process.runSync('chmod', ['000', at('files/closed')]);
      addTearDown(() => Process.runSync('chmod', ['700', at('files/closed')]));
      File(at('files/odd.csv')).writeAsStringSync('One,Two,Three\n1,2,3\n');
      File(at('b.beancount')).writeAsStringSync(text);
      final (code, said) = await bank(['import', at('files'), at('b.beancount')]);
      expect(code, 1);
      expect(said, contains('b.beancount:\nAdded 6, changed 0'));
      expect(said, contains('Added 2 rows, already there 0.'));
      expect(said, contains('1 file wasn’t recognised:\n  files/odd.csv: No format fits'));
      expect(said, contains('2 files or folders couldn’t be read:\n'));
      expect('Permission denied.'.allMatches(said), hasLength(2));
    });

    test('that are all unreadable start no ledger', () async {
      File(at('odd.csv')).writeAsStringSync('One,Two,Three\n1,2,3\n');
      expectSays(
        await bank(['import', at('odd.csv')]),
        2,
        contains('odd.csv: No format fits this'),
      );
      expect(File(at('a.fin')).existsSync(), isFalse);
      await expectRefused(['import', at('odd.csv'), at('gone.csv')], 'no file or folder at');
    });

    test('that don’t add up are named, until the balances around them show they do', () async {
      final odd = write('odd.csv', '2026-01-05,A,-5.00,95.00\n2026-01-20,B,10.00,107.00\n');
      final (code, said) = await bank(['import', odd]);
      expect(code, 1);
      expect(
        said,
        contains('1 file doesn’t add up to the bank’s own balance:\n  odd.csv: by 2.00 SGD.\n'),
      );
      expect((await bank(['check'])).$2, contains('odd.csv: The rows in this file miss'));

      await bank(['set-balance', 'Assets:Kestrel:1234', '2026-01-05', '100']);
      await bank(['set-balance', 'Assets:Kestrel:1234', '2026-02-01', '105']);
      expect((await bank(['check'])).$1, 0);
      expectSays(
        await bank(['import', odd]),
        0,
        contains('odd.csv: the rows miss the balance in this file by 2.00 SGD'),
      );
    });

    test('that don’t add up are named again when they come back under another name', () async {
      const rows = '2026-01-05,A,-5.00,95.00\n2026-01-20,B,10.00,107.00\n';
      await bank(['import', write('odd.csv', rows)]);
      final (code, said) = await bank(['import', write('again.csv', rows)]);
      expect(code, 1);
      expect(said, contains('add up to the bank’s own balance:\n  again.csv: by 2.00 SGD.\n'));
      expect(said, isNot(contains('fit the balances')));
    });

    test('are told from Beancount files by what is in them, whatever they are called', () async {
      const entries =
          '2026-01-01 open Assets:Cash\n2026-01-01 open Income:Pay\n'
          '2026-01-02 * "Pay"\n  Assets:Cash  5.00 SGD\n  Income:Pay\n';
      for (final (i, name) in ['main.txt', 'ledger', 'old.ledger'].indexed) {
        final path = at(name);
        File(path).writeAsStringSync(entries);
        expectSays(await bank(['import', path]), 0, startsWith('Added ${i == 0 ? 3 : 0}, '));
      }
      final saved = write('jan.csv', january);
      final renamed = File(saved).renameSync(at('january.download')).path;
      expectSays(await bank(['import', renamed]), 0, contains('Added 2 rows'));
      expectSays(
        await bank(['import', (File(at('note.txt'))..writeAsStringSync('hello')).path]),
        2,
        contains('note.txt'),
      );
    });

    test('that tell of a share split leave nothing to do about it', () async {
      final sales = File(p.join(fixtures, 'us.morgan-stanley.withdrawals.csv')).readAsStringSync();
      final path = at('sales.csv');
      File(path).writeAsStringSync(
        '${sales.substring(0, sales.indexOf('Please note')).replaceAll('Mar-2030', 'Jul-2022')}'
        'Please note that any Alphabet share sales, transfers, or deposits that occurred on or '
        'prior to the July 15, 2022 stock split are reflected in pre-split.\n',
      );
      expect(
        (await fin(['formats', path])).$2,
        contains('1 thing to know:\n  sales.csv:4: One trade here is from before'),
      );
    });

    test('that aren’t needed are left out, and nothing has to be done', () async {
      final path = p.join(fixtures, 'us.morgan-stanley.wires.csv');
      const note = '1 thing to know:\n  us.morgan-stanley.wires.csv: This report only shows';
      expectSays(await fin(['formats', path]), 0, contains(note));
      expectSays(
        await fin(['import', path]),
        0,
        allOf(contains('Added 0 rows, already there 0.\n'), contains(note)),
      );
    });

    test('that don’t say whose dollars they are in are something to look at', () async {
      final path = p.join(fixtures, 'us.morgan-stanley.releases.csv');
      const note = '1 thing to look at:\n  us.morgan-stanley.releases.csv: This report writes “\$”';
      expectSays(await fin(['formats', path]), 1, contains(note));
      expectSays(await fin(['import', path]), 1, contains(note));
    });

    test('that give trades other prices are reported until one is undone', () async {
      final path = p.join(fixtures, 'us.morgan-stanley.releases.csv');
      await fin(['import', path]);
      final before = (await fin(['export'])).$2;
      expect(before, contains('{1011.00 USD}'));

      final report = File(path).readAsStringSync();
      final other = report.replaceAll(r'$10.00', r'$13.00').replaceAll(r'$1,011.00', r'$1,314.30');
      expectSays(
        await fin(['import', write('dollars.csv', other)]),
        1,
        allOf(contains('2 things to look at:'), contains('give different prices for 3 trades: ')),
      );
      final problem = allOf(
        startsWith('1 problem:\n  '),
        contains('us.morgan-stanley.releases.csv'),
        contains('dollars.csv'),
        contains('so undo its import'),
      );
      expectSays(await fin(['check']), 1, problem);

      await fin(['undo']);
      expectSays(await fin(['check']), 0, startsWith('No problems'));
      expect((await fin(['export'])).$2, before);
    });

    test('are tried on their own with fin formats', () async {
      final path = write('a.csv', '${january}2026-01-21,MUDDLE,five,1000.00\n');
      final (code, said) = await fin(['formats', '--formats', at('formats'), path]);
      expect(code, 1);
      expect(
        said,
        'a.csv fits xx.kestrel.\n'
        '\n'
        'Assets:Kestrel, number 700001234, SGD: 2 rows from 2026-01-05 to 2026-01-20.\n'
        'The rows add up to the bank’s balance.\n'
        '  2026-01-05   -5.00  LUNCH\n'
        '  2026-01-20  900.00  SALARY\n'
        '\n'
        '1 thing to look at:\n'
        '  a.csv:5: “five” isn’t a number.\n',
      );
      expect(File(at('a.fin')).existsSync(), isFalse);

      expectSays(
        await fin(['formats', p.join(fixtures, 'sg.ocbc.securities.csv')]),
        0,
        contains(RegExp('-500 SGX-5EX at 2.00000 in Assets:CDP  +CDP Sell')),
      );
      expectSays(
        await fin(['formats', path]),
        1,
        startsWith('a.csv can’t be read.\n  No format fits this file.\n'),
      );
    });

    test('have formats that are listed, with a person’s own', () async {
      final (code, said) = await bank(['formats']);
      expect(code, 0);
      expect(said, contains(RegExp(r'^sg\.uob\.savings +UOB +Assets:UOB$', multiLine: true)));
      expect(
        said,
        contains(RegExp(r' HSBC +Assets:HSBC, Liabilities:HSBC:Loan$', multiLine: true)),
      );
      expect(
        said,
        contains(RegExp(r'^xx\.kestrel +Kestrel +Assets:Kestrel +yours$', multiLine: true)),
      );
      expect((await fin(['formats'])).$2, isNot(contains('xx.kestrel')));
      await expectRefused(['formats', '--formats', at('none')], 'There is no folder at');
      await expectRefused(['formats', at('gone.csv')], 'Can’t use');
      await expectRefused(['formats', 'a', 'b'], 'one file at a time');
      File(at('formats/bad.toml')).writeAsStringSync('id = "bad"');
      expectSays(await bank(['import', write('a.csv', january)]), 2, startsWith('bad.toml: '));
    });

    test('that share a row are both named by fin show, and either undo leaves it', () async {
      await bank(['import', write('jan.csv', january)]);
      await bank(['import', write('feb.csv', february)]);
      final shown = (await bank(['show', 'salary'])).$2;
      expect(shown, contains('From  jan.csv, line 4\n'));
      expect(shown, contains('From  feb.csv, line 3\n'));

      expect((await bank(['undo'])).$2, 'Took back “Imported feb.csv”.\n');
      expect((await bank(['balances', 'kestrel'])).$2, contains(' 995.00 '));
      final jan = RegExp(r'^(\S+)  Imported jan', multiLine: true);
      await bank(['import', at('feb.csv')]);
      final id = jan.firstMatch((await bank(['log'])).$2)![1]!;
      expect((await bank(['undo', id])).$2, 'Took back “Imported jan.csv”.\n');
      final left = (await bank(['show', 'salary'])).$2;
      expect(left, isNot(contains('jan.csv, line')));
      expect(left, contains('feb.csv, line 3'));
      expect((await bank(['balances', 'kestrel'])).$2, contains(' 990.00 '));
      expect((await bank(['check'])).$1, 0);
    });

    test('lead to updates by the app, which undo passes over', () async {
      await bank(['import', write('jan.csv', january)]);
      await bank(['import', write('feb.csv', february)]);
      await bank([
        'undo',
        (await bank(['log'])).$2.split('\n')[1].split(' ').first,
      ]);
      final log = (await bank(['log'])).$2;
      expect(log, contains('Updated from bank files'));
      final app = RegExp(r'^(\S+)  Updated', multiLine: true).firstMatch(log)![1]!;
      expectSays(await bank(['undo', app]), 2, contains('Undo the import instead'));
      expect((await bank(['undo'])).$2, 'Took back “Imported feb.csv”.\n');
      expect((await bank(['undo'])).$1, 2);
    });

    test('leave gaps that accounts and check describe once', () async {
      await bank(['import', write('jan.csv', january)]);
      // Ten less than January ended with.
      await bank([
        'import',
        write('mar.csv', '2026-03-02,LUNCH,-5.00,980.00\n2026-03-05,LUNCH,-5.00,975.00\n'),
      ]);
      const gap =
          'Assets:Kestrel:1234: 10.00 SGD going out is missing between 2026-01-20 and 2026-03-01, '
          'or one of the balances is wrong. The next balance is off for the same reason.\n';
      expect(await bank(['check']), (1, '1 problem:\n  $gap'));
      final (code, said) = await bank(['accounts']);
      expect(code, 0);
      expect(
        said,
        contains(RegExp(r'Assets:Kestrel:1234 +SGD +2026-01-05 +2026-03-05 +4 +known\n')),
      );
      expect(said, contains('Something is missing or wrong:\n  $gap'));
    });

    test('with one balance that the others don’t fit are told apart from missing rows', () async {
      await bank(['import', write('jan.csv', january)]);
      await bank(['set-balance', 'Assets:Kestrel:1234', '2026-01-10', '94']);
      expect(await bank(['check']), (
        1,
        '1 problem:\n'
            '  Assets:Kestrel:1234: the balance at the start of 2026-01-10 is 1.00 SGD too low, '
            'but the ones before and after it fit each other. If the bank shows another, set it '
            'with fin set-balance.\n',
      ));
    });

    test('without a balance get one from a person', () async {
      await fin(['import', p.join(fixtures, 'sg.citi.card.csv')]);
      const card = 'Liabilities:Citi:Card:4444';
      expect((await fin(['balances', 'citi'])).$2, contains('without what was there before'));
      expect((await fin(['accounts'])).$2, contains('fin set-balance $card 2030-03-02 <amount>'));

      expectSays(
        await fin(['set-balance', card, '2030-03-02', '-1,500.00']),
        0,
        startsWith('Set: at the start of 2030-03-02, $card owed 1500.00'),
      );
      expect((await fin(['balances', 'citi'])).$2, '$card  -281.65  SGD\n');
      expect((await fin(['accounts'])).$2, isNot(contains('set-balance')));
      final again = (await fin(['set-balance', card, '2030-03-02', '-1500.00', 'sgd'])).$2;
      expect(again, 'Already there: at the start of 2030-03-02, $card owed 1500.00 SGD.\n');
      expect(
        (await fin(['set-balance', card, '2030-03-02', '1500'])).$2,
        contains('If that is what you owed, give it as -1500.'),
      );
      await fin(['undo']);
      await fin(['undo']);
      expect((await fin(['balances', 'citi'])).$2, contains('without what was there before'));
    });

    test('are named when a balance can’t be set', () async {
      await fin([
        'import',
        for (final name in ['sg.citi.card', 'wise.balance']) p.join(fixtures, '$name.csv'),
      ]);
      const card = 'Liabilities:Citi:Card:4444';
      await expectRefused(['set-balance', card, '2030-03-02'], 'Give an account, a day');
      await expectRefused(['set-balance', 'Assets:Citi', '2030-03-02', '5'], 'No bank file is');
      await expectRefused(['set-balance', card, 'May', '5'], 'isn’t a date');
      for (final amount in ['1,50', 'five', '1.', '--5', '']) {
        await expectRefused(['set-balance', card, '2030-03-02', amount], 'isn’t an amount');
      }
      await expectRefused(['set-balance', card, '2030-03-02', '5', 'USD'], 'are in SGD, not USD');
    });

    test('in several currencies need to know which balance is meant', () async {
      final wise = File(p.join(fixtures, 'wise.balance.csv')).readAsStringSync();
      File(at('usd.csv')).writeAsStringSync(wise.replaceAll('SGD', 'USD'));
      await fin(['import', p.join(fixtures, 'wise.balance.csv'), at('usd.csv')]);
      await expectRefused(['set-balance', 'Assets:Wise', '2030-03-01', '5'], 'has SGD and USD');
      expect((await fin(['set-balance', 'Assets:Wise', '2030-03-01', '0', 'USD'])).$1, 0);
    });
  });
}
