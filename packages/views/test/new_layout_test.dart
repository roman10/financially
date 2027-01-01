import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

import 'unknown_banks.dart';

final _today = Day(2030, 6, 15);

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('pursefolk-layouts'));
  tearDown(() => folder.deleteSync(recursive: true));

  /// With a folder for formats, as on a computer, or without one, as on a phone.
  LedgerNow open({bool isPhone = false}) {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final formats = isPhone ? null : FormatsFolder(p.join(folder.path, 'formats'));
    return LedgerNow(ledger, folder: formats);
  }

  List<String> write(Map<String, String> files) => [
    for (final MapEntry(key: name, value: text) in files.entries)
      (File(p.join(folder.path, name))..writeAsStringSync(text)).path,
  ];
  Future<ImportReport> import(LedgerNow now, Map<String, String> files) =>
      ImportFiles(write(files)).make(now, (_) {});

  LayoutShown shown(LedgerNow now, LayoutAsked asked, {LayoutAnswer? said}) => LayoutShownQuery(
    asked,
    said ?? LayoutShownQuery.firstAnswer(asked),
    today: _today,
  ).answer(now);

  /// What the app does once a person has said yes.
  Future<ImportReport> keep(LedgerNow now, LayoutAsked asked, Labels labels) async {
    final others = [...asked.tables], file = others.removeAt(asked.from);
    final read = await ReadFiles.keeping(KeepFormat(file, labels, others: others))
        .make(now, (_) {});
    return SaveFiles(read).make(now, (_) {});
  }

  test('files with one layout need one answer, and the next one needs none', () async {
    final now = open();
    final report = await import(now, harbourTrust(months: 6));
    expect([...report.taken, ...report.left], isEmpty);
    final asked = report.layouts.single;
    expect(asked.files, hasLength(6));
    expect(asked.question, 'Are these 6 files from Harbour Trust?');
    expect(report.title(0), asked.question);
    expect(report.text, '6 files need one answer');
    expect((asked.labels.currency, asked.labels.isOwed), ('SGD', false));
    expect((asked.days.length, asked.payment), (0, null));

    final LayoutShown(:labels, :found, :examples, :payment, :isWrong) = shown(now, asked);
    expect(found, '18 rows from January to June. All 6 files add up.');
    expect((payment, isWrong), (null, false));
    expect(examples, [
      (text: '25 Jan, you got money from SALARY OWL AND SONS', amount: '+S\$4,855.00'),
      (text: '28 Jan, you paid RENT 14 KITE STREET', amount: '−S\$1,850.00'),
      (text: '28 Jun, the account held', amount: 'S\$18,829.00'),
    ]);
    expect(now.ledger.entries, isEmpty, reason: 'nothing is saved before the answer');

    final kept = await keep(now, asked, labels);
    expect((kept.taken.length, kept.added), (6, 18));
    expect((kept.isAsking, kept.left.length), (false, 0));
    expect(
      kept.about,
      contains('The next file like this from Harbour Trust is read without asking.'),
    );

    final next = await import(LedgerNow(now.ledger, folder: now.folder), {
      'harbour-7.csv': harbourTrust(months: 7).values.last,
    });
    expect((next.taken.length, next.isAsking, next.learned), (1, false, null));
  });

  test('a phone keeps the answer in the ledger, for the other devices too', () async {
    final now = open(isPhone: true);
    final files = harbourTrust(months: 2);
    final asked = (await import(now, files)).layouts.single;
    final kept = await keep(now, asked, shown(now, asked).labels);
    expect(kept.taken, hasLength(2));
    expect(now.ledger.formats.keys.single, startsWith('own.harbour-trust-'));
    final next = await import(LedgerNow(now.ledger), {
      'other.csv': harbourTrust(months: 3).values.last,
    });
    expect(next.taken, hasLength(1));
  });

  test('without a balance, one payment tells which way money went', () async {
    final now = open();
    final asked = (await import(now, {'lantern-card.csv': lanternCard})).layouts.single;
    expect(asked.question, 'Is this from Lantern?');
    expect(asked.labels.isOwed, isTrue);
    final first = LayoutShownQuery.firstAnswer(asked);
    LayoutAnswer said({required bool isSpent, bool isOwed = true}) =>
        (currency: 'SGD', isOwed: isOwed, day: first.day, isSpent: isSpent);

    final before = shown(now, asked);
    expect(before.payment, 'Did you spend S\$120.00 at KITE CAFE on 28 March?');
    expect(before.found, '3 rows in March. The file has no balance to check them against.');
    expect(before.examples, isEmpty, reason: 'they would say what isn’t known yet');

    for (final isOwed in [true, false]) {
      final spent = shown(now, asked, said: said(isSpent: true, isOwed: isOwed));
      expect(spent.examples.last, (
        text: '28 Mar, you paid KITE CAFE',
        amount: '−S\$120.00',
      ), reason: 'whatever kind of account it is');
      expect(
        (spent.payment, spent.paymentText),
        isOwed
            ? (before.payment, null)
            : (
                'Did S\$120.00 leave this account or come in on 28 March?',
                'The file calls it “KITE CAFE”.',
              ),
      );
      final got = shown(now, asked, said: said(isSpent: false, isOwed: isOwed));
      expect(got.examples.first.amount, '+S\$120.00');
    }
    final spent = shown(now, asked, said: said(isSpent: true));
    await keep(now, asked, spent.labels);
    expect([
      for (final Transaction(:postings) in now.ledger.entries.whereType<Transaction>())
        '${postings.first.number}',
    ], containsAll(['-120.00', '-14.50', '20.00']));
  });

  test('days that can be read in two ways are asked about, and only then', () async {
    final now = open(), demo = Demo(months: 2);
    final report = await import(now, {demo.toLabel.name: utf8.decode(demo.toLabel.bytes)});
    final asked = report.layouts.single;
    expect(asked.question, 'Is this from Harbour Trust Bank?');
    expect(asked.days, hasLength(2));
    expect(asked.labels.day, isEmpty, reason: 'nothing is chosen for the person');
    final before = shown(now, asked);
    expect(before.found, '7 rows. They add up to the balance your bank gives.');
    expect(before.examples.first.text, 'You got money from Salary — Lantern Labs');
  });

  test('what isn’t a statement needs nothing, and what is one says why', () async {
    final report = await import(open(), {
      'packing-list.csv': 'Item,Count\nSocks,4\nMap,1\n',
      // Its days start with their names, which no format can say yet.
      'named-days.csv':
          'Type,Completed Date,Description,Amount\n'
          'CARD,Mon 04 Mar 2030,KITE CAFE,-4.50\nCARD,Tue 05 Mar 2030,OWL BOOKS,-9.50\n',
    });
    expect(report.layouts, isEmpty);
    final [list, named] = report.left;
    expect((list.canLabel, named.canLabel), (false, true));
    expect(
      list.why(canLabelHere: true),
      'This doesn’t look like a statement, so it was left alone.',
    );
    expect(named.why(canLabelHere: false), contains('on your computer'));
    expect(report.tables, [named.table]);
  });

  test('each layout has its question, and an answer leaves the other', () async {
    final now = open();
    final report = await import(now, {...harbourTrust(months: 3), 'lantern.csv': lanternCard});
    expect(report.layouts, hasLength(2));
    expect(report.text, '4 files need 2 answers');
    final [harbour, lantern] = report.layouts;
    final [file, ...others] = [...harbour.tables, ...lantern.tables];
    final read = await ReadFiles.keeping(
      KeepFormat(file, shown(now, harbour).labels, others: others),
    ).make(now, (_) {});
    final next = await SaveFiles(read).make(now, (_) {});
    expect(next.taken, hasLength(3));
    expect(next.layouts.single.names, ['lantern.csv']);
    expect(next.title(1), '3 files are in. 1 file needs one answer.');
  });

  test('files in two currencies are read each in its own', () async {
    final now = open();
    String of(String currency) => owlBank(currency);
    final asked = (await import(now, {'a.csv': of('SGD'), 'b.csv': of('USD')})).layouts.single;
    expect(asked.files, hasLength(2));
    final kept = await keep(now, asked, shown(now, asked).labels);
    expect(kept.taken, hasLength(2));
    expect({for (final state in now.ledger.bankAccounts) state.currency}, {'SGD', 'USD'});
  });

  test(
    'a row that breaks the balance is said, and columns that make none add up aren’t asked',
    () async {
      final now = open(), files = harbourTrust(months: 3);
      final name = files.keys.last;
      files[name] = files[name]!.replaceFirst('1850.00', '1850.10');
      final asked = (await import(now, files)).layouts.single;
      expect(shown(now, asked).found, contains('2 of 3 files add up.'));
      final odd = await import(now, {name: files[name]!});
      expect(odd.layouts, isEmpty);
      expect(odd.left.single.canLabel, isTrue);
    },
  );

  test('amounts are hidden in it like everywhere', () async {
    final now = open();
    final [asked] = (await import(now, {'lantern.csv': lanternCard})).layouts;
    Money.isHidden = true;
    addTearDown(() => Money.isHidden = false);
    expect(shown(now, asked).payment, 'Did you spend S\$•••• at KITE CAFE on 28 March?');
    final first = LayoutShownQuery.firstAnswer(asked);
    LayoutShownQuery query({required bool isExact}) =>
        LayoutShownQuery(asked, first, today: _today, isExact: isExact);
    expect(query(isExact: true), isNot(query(isExact: false)));
    final desk = LedgerDesk(now.ledger);
    expect((await desk.ask(query(isExact: false))).payment, contains('S\$••••'));
    expect((await desk.ask(query(isExact: true))).payment, contains('S\$120.00'));
  });
}
