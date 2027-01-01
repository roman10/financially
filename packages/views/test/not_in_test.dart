import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/views.dart';

import '../../importer/test/pdf_portfolio_test.dart' show bytesFor;
import '../../pdf_text/test/pdf_writer.dart' show pdf, typed;
import '../../importer/test/xlsx_writer.dart' show zip;
import 'unknown_banks.dart';

/// Files that somebody gave the app, and that aren't in the ledger.
void main() {
  late Directory folder;
  late Ledger own;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('pursefolk-not-in');
    own = Ledger.inMemory();
  });
  tearDown(() {
    own.close();
    folder.deleteSync(recursive: true);
  });

  String write(String name, List<int> bytes) =>
      (File(p.join(folder.path, name))
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes))
          .path;

  Future<ImportReport> import(List<String> paths) =>
      ImportFiles(paths).make(LedgerNow(own), (_) {});
  List<NotIn> notIn() => const NotInQuery().answer(LedgerNow(own));
  Iterable<Need> needs() =>
      NeedsQuery(today: Day(2030, 4, 15))
          .answer(LedgerNow(own))
          .where((need) => need.title.endsWith('in yet'));
  Message leaveOut(NotIn of) => LeaveOut(of).make(LedgerNow(own), (_) {});
  List<NotIn> leftOut() => const LeftOutQuery().answer(LedgerNow(own));

  /// A statement that no format fits.
  List<int> unread(String bank, {String extra = ''}) => bytesFor([
    '$bank\nStatement of account $extra\n\n'
        'Date            Details               Amount\n'
        '4 Mar 2030      KITE CAFE              12.50\n'
        '5 Mar 2030      MARLOW MARKET          30.00\n'
        '6 Mar 2030      ISLAND RAIL             2.10\n'
        '7 Mar 2030      OWL BOOKS              18.00\n',
  ]);
  final stripe = File('../importer/test/fixtures/stripe.balance.csv').readAsBytesSync();
  final wise = File('../importer/test/fixtures/wise.balance.v2.csv').readAsBytesSync();
  final wiseBefore = File('../importer/test/fixtures/wise.balance.csv').readAsBytesSync();

  Future<ImportReport> several() => import([
    write('stripe.csv', stripe),
    write('a/one.pdf', unread('Wise Example Ltd')),
    write('a/two.pdf', unread('Wise Example Ltd', extra: 'in USD')),
    write('airwallex-march.pdf', unread('Example Pte. Ltd.')),
  ]);

  test('stay known by bank, with what to do about them', () async {
    final report = await several();
    expect(report.missedAmong(notIn()), 3);
    expect(report.title(1, missed: 3), '1 of 4 files is in');

    final [first, second] = notIn();
    expect((first.title, first.canAdd), ('Wise, 2 files', true));
    expect(first.names, ['one.pdf', 'two.pdf']);
    expect(first.how(canLabelHere: true), contains('choose CSV'));
    expect((second.title, second.canAdd), ('Airwallex, 1 file', false));
    expect(
      second.how(canLabelHere: true),
      startsWith('Pursefolk can’t read this PDF from Airwallex'),
    );

    final need = needs().single;
    expect(need.title, '3 files aren’t in yet');
    expect(
      need.detail,
      '2 from Wise and 1 from Airwallex. What you see isn’t complete without them.',
    );
    expect(need.action, 'Add files');
    expect(need.opens, isA<FilesPlace>().having((place) => place.isNotIn, 'isNotIn', isTrue));
  });

  test('are settled once as many others of the bank came, or if they are left out', () async {
    final report = await several();
    await import([write('wise-1.csv', wise)]);
    expect(notIn().first.title, 'Wise, 2 files', reason: 'one is still missing');
    await import([write('wise-2.csv', wiseBefore)]);
    expect(notIn().single.bank, 'Airwallex');
    expect(report.missedAmong(notIn()), 1);
    leaveOut(notIn().single);
    expect(notIn(), isEmpty);
    expect(needs(), isEmpty);
  });

  test('that are left out stay known, and can be put back', () async {
    final report = await several();
    final said = leaveOut(notIn().first);
    expect(said.text, 'Left out 2 files from Wise');
    expect(notIn().single.bank, 'Airwallex');
    expect(leftOut().single.title, 'Wise, 2 files');
    expect(report.missedAmong(notIn()), 1);

    final (label, undo) = said.also!;
    expect(label, 'Undo');
    expect(undo.make(LedgerNow(own), (_) {}), isA<Message>());
    expect(leftOut(), isEmpty);
    expect(notIn().first.title, 'Wise, 2 files');
    // As before, so other files of the bank still settle them.
    await import([write('wise-1.csv', wise), write('wise-2.csv', wiseBefore)]);
    expect(notIn().single.bank, 'Airwallex');
    leaveOut(notIn().single);
    ForgetNotIn(report.notIn).make(LedgerNow(own), (_) {});
    expect(leftOut(), isEmpty);
  });

  group('Wise’s transaction history', () {
    /// As Wise makes it, with a watermark between the lines.
    List<int> history(String first, String last, List<String> payments) => bytesFor([
      [
        'Wise Example Pte Ltd.\nstatement.\nan official\nTransaction history\nis not',
        '$first [GMT+08:00] - $last [GMT+08:00]',
        'This\nGenerated on: 21 December 2030 [GMT+08:00]',
        'Account Holder                    Membership',
        'EXAMPLE PTE. LTD.                 P123',
        'December 2030                     Fee         Amount',
        ...payments,
        '1 / 1',
      ].join('\n'),
    ]);
    String paid(String day, String amount) =>
        '$day | Transaction: CARD-3 | Category: Food        $amount';
    final before = history('1 January 2029', '31 December 2029', [
      'Spent by EXAMPLE PERSON | Example Cafe          6.80 EUR',
      'is not',
      paid('3 April 2029', '0.10 SGD     10.10 SGD'),
      'Card checked | Example Cafe                     0 USD',
      'This',
      paid('2 April 2029', '0 USD        0 USD'),
      'By EXAMPLE PERSON · Cancelled | Example Cafe    5 GBP',
      '1 / 2',
      paid('1 April 2029', '0 GBP        5 GBP'),
    ]);
    final after = history('1 January 2030', '21 December 2030', [
      '| Example Cafe                                  0 USD        12 USD',
      paid('12 March 2030', '1.23 SGD     SGD, USD'),
      for (final day in ['2 March 2030', '1 March 2030']) ...['| Kite', paid(day, '1 SGD   2 SGD')],
    ]);

    Future<void> both() => import([write('one.pdf', before), write('two.pdf', after)]);

    test('names the statements to get, by their dates and currencies', () async {
      await both();
      final of = notIn().single, instead = of.instead!;
      expect(of.how(canLabelHere: true), startsWith('These are Wise’s transaction history.'));
      expect(instead.title, 'Make 2 statements in Wise');
      expect(instead.choices, [
        ('Dates', '1 Jan to 31 Dec 2029\n1 Jan to 21 Dec 2030'),
        ('Currencies', 'SGD and USD'),
        ('File type', 'CSV'),
      ]);
      expect(instead.link.host, 'wise.com');
    });

    final sgd = utf8.decode(wise), usd = sgd.replaceAll('SGD', 'USD').replaceAll('CARD', 'CARDS');
    final empty = '${sgd.split('\n').first}\n';

    test('is settled by files with its payments, however many are in a ZIP file', () async {
      await both();
      final report = await import([
        write('2030_csv.zip', zip({'usd.csv': empty, 'eur.csv': '$empty\n', 'sgd.csv': sgd})),
      ]);
      expect(report.taken.map((of) => of.name), contains('2030_csv.zip/sgd.csv'));
      expect(report.taken, hasLength(3));
      expect(notIn().single.names, ['one.pdf', 'two.pdf'], reason: 'one is of USD too');
      await import([write('usd.csv', utf8.encode(usd))]);
      expect(notIn().single.names, ['one.pdf']);
      expect(notIn().single.instead!.choices.take(2), [
        ('Dates', '1 Jan to 31 Dec 2029'),
        ('Currencies', 'SGD'),
      ]);
      final earlier = utf8.encode(sgd.replaceAll('2030', '2029'));
      final asked = (await import([write('sgd.csv', earlier)])).asked.single;
      await SaveAnswered([(asked, asked.known.single.label)]).make(LedgerNow(own), (_) {});
      expect(notIn(), isEmpty);
    });

    test('isn’t waited for if its payments are there already, or come with it', () async {
      final csv = write('2030_csv.zip', zip({'usd.csv': usd, 'sgd.csv': sgd}));
      final report = await import([write('two.pdf', after), csv]);
      expect(notIn(), isEmpty);
      expect(report.missedAmong(notIn()), 0);
      await import([write('two.pdf', after)]);
      expect(notIn(), isEmpty);
      // Those files end in April.
      await import([
        write(
          'more.pdf',
          history('1 January 2030', '21 December 2030', [
            for (final month in ['March', 'April', 'May']) ...[
              '| Kite',
              paid('7 $month 2030', '1 SGD   2 SGD'),
            ],
          ]),
        ),
      ]);
      expect(notIn().single.names, ['more.pdf']);
    });

    test('of several years needs a statement for each', () async {
      await import([write('all.pdf', history('5 May 2028', '4 March 2030', []))]);
      expect(notIn(), isEmpty, reason: 'nothing was paid');
      await import([
        write(
          'all.pdf',
          history('5 May 2028', '4 March 2030', [
            for (var i = 1; i < 5; i++) ...['| Kite', paid('$i March 2030', '1 SGD   $i SGD')],
          ]),
        ),
      ]);
      expect(
        notIn().single.instead!.choices.first.$2,
        '5 May to 31 Dec 2028\n1 Jan to 31 Dec 2029\n1 Jan to 4 Mar 2030',
      );
    });

    test('is still known by what was kept before there was anything to say about it', () {
      own.local.put('not-in', {
        'a': {'name': 'a.pdf', 'why': 'unread', 'bank': 'Wise', 'before': 0},
      });
      expect(notIn().single.instead, isNull);
      expect(notIn().single.how(canLabelHere: true), contains('choose CSV'));
    });
  });

  test('a ZIP file without bank files says so, and isn’t waited for', () async {
    final report = await import([
      write('photos.zip', zip({'photo.jpg': 'a'})),
    ]);
    expect(
      report.left.single.why(canLabelHere: true),
      'There is no CSV, Excel or PDF file in this ZIP file.',
    );
    expect(notIn(), isEmpty);
  });

  test('are settled once they are in, also if that is taken back', () async {
    final bytes = pdf([typed('Kite')], password: 'kite');
    await import([write('uob.pdf', bytes)]);
    final locked = notIn().single;
    expect((locked.bank, locked.why, locked.canAdd), ('UOB', WhyNotIn.locked, true));
    leaveOut(locked);

    final MapEntry(key: name, value: text) = harbourTrust(months: 1).entries.single;
    final layout = (await import([write(name, utf8.encode(text))])).layouts.single;
    expect(notIn().single.why, WhyNotIn.layout);
    final labels = layout.labels.changed(bank: 'Harbour'), file = layout.tables.single;
    final read = await ReadFiles.keeping(KeepFormat(file, labels)).make(LedgerNow(own), (_) {});
    final saved = await SaveFiles(read).make(LedgerNow(own), (_) {});
    expect(saved.taken, hasLength(1));
    expect(notIn(), isEmpty);
    TakeBack(saved.undo!).make(LedgerNow(own), (_) {});
    expect(notIn(), isEmpty);
  });

  test('are only those that look like statements', () async {
    final report = await import([
      write('letter.pdf', bytesFor(['Hello world'])),
      write('packing-list.csv', utf8.encode('Item,Count\nSocks,4\n')),
      p.join(folder.path, 'gone.pdf'),
    ]);
    expect(report.left, hasLength(3));
    expect(notIn(), isEmpty);
    expect(needs(), isEmpty);
    expect(report.missedAmong(notIn()), 0);
  });

  test('an account in several currencies says how many rows are in each', () async {
    final report = await import([write('stripe.csv', stripe)]);
    AccountInFiles only() => AccountsInFilesQuery(
      report.fileIds,
      today: Day(2030, 4, 15),
    ).answer(LedgerNow(own))!.single;
    expect((only().title, only().rows), ('Stripe', r'8 rows in S$, 5 in US$'));
  });

  test('nothing is counted until somebody says what an account held', () async {
    await import([write('stripe.csv', stripe)]);
    Overview overview() => OverviewQuery(today: Day(2030, 4, 15)).answer(LedgerNow(own))!;
    final [first, second] = overview().uncounted;
    expect((first.name, second.name), ('Stripe SGD', 'Stripe USD'));
    SetBalance(first, amount: '100', day: '2030-03-01').make(LedgerNow(own), (_) {});
    expect(overview().uncounted, isEmpty);
    expect(overview().worth.amount.isZero, isFalse);
  });
}
