import 'dart:convert';
import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

import '../../importer/test/pdf_portfolio_test.dart' show bytesFor, portfolios;
import '../../importer/test/pdf_test.dart' show cards, savings;
import '../../importer/test/xlsx_test.dart' show saxo;
import '../../pdf_text/test/pdf_writer.dart' show pdf, typed;
import 'files.dart';

void main() {
  final demo = Demo();
  final ledger = Ledger.inMemory();
  late LedgerNow now;
  late List<FileInList> files;
  setUpAll(() {
    demo.fill(ledger);
    now = LedgerNow(ledger);
    files = const FilesQuery().answer(now);
  });
  tearDownAll(ledger.close);

  FileShown shown(String title, String month) =>
      FileQuery(files.singleWhere((file) => file.title == title && file.month == month).id)
          .answer(now)!;

  test('the files say what they are about, and which ones don’t add up', () {
    expect(files, hasLength(demo.files.length));
    expect([for (final file in files) ?file.month], isSortedDown);

    final bill = files.singleWhere((file) => file.state.needsYou);
    expect((bill.title, bill.kind, bill.month), ('UOB card •••• 4417', 'PDF', '2030-12'));
    expect(bill.missing!.text, 'S\$1,173.00');
    expect(bill.period(demo.today), '15 Nov to 29 Nov');

    // An account that has several currencies says which one.
    expect(
      files.map((file) => file.title),
      containsAll(['UOB One', 'Wise JPY', 'DBS •••• 2225 USD']),
    );
  });

  test('the balances around a file prove it, if its own can’t', () {
    final dbs = files.where((file) => file.title == 'DBS •••• 2225 SGD').toList();
    final proofs = {for (final file in dbs) FileQuery(file.id).answer(now)!.parts.single.proof};
    expect(proofs, {Proof.unproven});
    expect(dbs.where((file) => file.state == FileState.unproven), hasLength(1));
    expect(files.where((file) => file.title.startsWith('Citi')).map((file) => file.state).toSet(), {
      FileState.unproven,
    });
  });

  test('a bill shows how it adds up as the bank does, and what is missing', () {
    final part = shown('UOB card •••• 4417', '2030-12').parts.single;
    expect((part.isOwed, part.isCard), (true, true));
    expect(part.reached!.amount + part.missing!.amount, part.closing!.amount);
    expect(part.missing!.text, 'S\$1,173.00');
    expect(part.off, part.missing);
    expect(part.opening!.amount.sign, 1);
    // Nothing in the file has that amount.
    expect(part.missingLine, isNull);

    final before = shown('UOB card •••• 4417', '2030-11').parts.single;
    expect((before.state, before.missing), (FileState.proven, null));
    expect(before.reached, before.closing);
    expect(before.closing, part.opening);
  });

  test('every row is where its file says it is', () {
    for (final file in files) {
      final FileShown(:rows, :source) = FileQuery(file.id).answer(now)!;
      expect(rows, isNotEmpty);
      switch (source) {
        case TableSource(:final lines):
          final byLine = {for (final (:line, endLine: _, :cells) in lines) line: cells};
          for (final row in rows) {
            final digits = row.money!.amount.abs().toString();
            expect(
              byLine[row.line]!.any((cell) => cell.replaceAll(',', '').contains(digits)),
              isTrue,
              reason: '${file.title}, line ${row.line}',
            );
          }
        case PagesSource(:final sizes):
          for (final row in rows) {
            expect(row.places, isNotEmpty);
            expect(
              row.places.map((place) => place.page),
              everyElement(inInclusiveRange(1, sizes.length)),
            );
            expect(row.places.map((place) => place.text).join(' '), contains(row.amount));
          }
        case NoSource() || TextSource():
          fail('${file.title} has no table or pages');
      }
    }
  });

  test('a table knows its header and the columns with amounts', () {
    final source = shown('Citi card •••• 7731', '2030-11').source as TableSource;
    for (final (:line, endLine: _, :cells) in source.lines) {
      if (line <= (source.header ?? 0)) continue;
      expect(source.numbers.where((i) => cells[i].contains('.')), isNotEmpty);
    }
    final dbs = shown('DBS •••• 2225 SGD', '2030-11').source as TableSource;
    final header = dbs.lines.singleWhere((line) => line.line == dbs.header).cells;
    expect([for (final i in dbs.numbers) header[i]], hasLength(greaterThan(1)));
    expect(header, everyElement(isNotEmpty));
  });

  test('rows are named, sorted and written as elsewhere in the app', () {
    final rows = [for (final file in files) ...FileQuery(file.id).answer(now)!.rows];
    expect(
      rows.map((row) => row.purpose),
      containsAll(['Groceries', 'Transfer', 'Not sorted yet']),
    );
    expect(rows.where((row) => row.purpose.contains(':')), isEmpty);
    expect(
      rows.where((row) => row.isOwed && row.money!.amount.sign > 0).map((row) => row.amount),
      everyElement(endsWith(' CR')),
    );
    final fund = rows.firstWhere((row) => row.amount.contains('SGX-KTE'));
    expect(fund.money!.currency, 'SGX-KTE');
  });

  test('a page is drawn as wide as it is asked for', () {
    final bill = files.firstWhere((file) => file.kind == 'PDF');
    final page = PageQuery(bill.id, 1, width: 300).answer(now)!;
    expect((page.width, page.height), (300, 425));
    expect(page.pixels, hasLength(300 * page.height * 4));
    expect(
      PageQuery(
        files.first.id == bill.id ? files.last.id : files.first.id,
        1,
        width: 300,
      ).answer(now),
      isNull,
    );
  });

  test('other screens can open the row that a transaction came from', () {
    final bill = shown('UOB card •••• 4417', '2030-12'), row = bill.rows.first;
    final [source] = TransactionDetailQuery(row.entryId!, today: demo.today).answer(now)!.sources;
    expect((source.place.fileId, source.place.line), (bill.id, row.line));
    // Under the month that the list of files has it, although the row can be from the one before.
    expect(source.title, startsWith('UOB card •••• 4417, December, page '));
  });

  test('the accounts in the files show which months are there and proven', () {
    final accounts = AccountsInFilesQuery(
      files.map((file) => file.id),
      today: demo.today,
    ).answer(now)!;
    final byTitle = {for (final account in accounts) account.title: account};
    expect(byTitle.keys, containsAll(['UOB One', 'Wise', 'Citi card •••• 7731']));

    final card = byTitle['UOB card •••• 4417']!;
    expect(card.months, hasLength(12));
    expect(card.months.last, (demo.lastMonth, Known.gap));
    expect(card.result, '14 proven, 1 gap');
    expect(files.singleWhere((file) => file.id == card.toLookAt).state, FileState.missing);
    expect(byTitle['UOB One']!.result, 'All proven');

    final citi = byTitle['Citi card •••• 7731']!;
    expect(citi.result, 'No balance to check, 1 month without a file');
    expect(
      [
        for (final (month, state) in citi.months)
          if (state == Known.noFile) month,
      ],
      [demo.lastMonth + -2],
    );
    // Files of one currency prove nothing about another that has none.
    expect(byTitle['Wise']!.result, '9 proven, 6 months without a file');
    // Only those that the files are about.
    expect(AccountsInFilesQuery([files.first.id], today: demo.today).answer(now), hasLength(1));
  });

  test('the accounts that lack files come with their months, the most missing first', () {
    final missing = MissingFilesQuery(today: demo.today).answer(now);
    expect({
      for (final MissingFiles(:title, :span) in missing) title: span,
    }, containsPair('Citi card •••• 7731', 'for September'));
    int count(MissingFiles of) => of.months.where((month) => month.$2 == Known.noFile).length;
    final counts = [for (final of in missing) count(of)];
    expect(counts, [...counts]..sort((a, b) => b.compareTo(a)));
    expect(counts, everyElement(greaterThan(0)));
    expect(missing.first.months, hasLength(12));
    expect(MissingFilesQuery(today: demo.today).answer(LedgerNow(Ledger.inMemory())), isEmpty);
  });

  test('a sentence says whether rows of an account can be missing', () {
    String isWhole(String title) => AccountsInFilesQuery([
      files.firstWhere((file) => file.title.startsWith(title)).id,
    ], today: demo.today).answer(now)!.single.isWhole;
    expect(isWhole('UOB One'), startsWith('The rows lead to the bank’s balance on '));
    expect(isWhole('UOB card •••• 4417'), startsWith('S\$1,173.00 is missing. '));
    expect(isWhole('Citi'), contains('nobody can tell whether some are missing'));
  });

  test('questions are counted by the files that they are about', () {
    final all = QuestionsInFilesQuery(files.map((file) => file.id)).answer(now);
    expect(all.count, greaterThan(0));
    final each = [
      for (final file in files) QuestionsInFilesQuery([file.id]).answer(now),
    ];
    expect(each.where((of) => of.count > 0), isNotEmpty);
    expect(
      each.every((of) => of.count <= all.count && (of.place == null) == (of.count == 0)),
      isTrue,
    );
    expect(QuestionsInFilesQuery(const []).answer(now), (count: 0, place: null));
  });

  group('importing', () {
    late Directory folder;
    late Ledger own;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('pursefolk-import');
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
    Future<(ImportReport, List<ImportProgress>)> import(List<String> paths) async {
      final told = <ImportProgress>[];
      final report = await ImportFiles(paths)
          .make(LedgerNow(own), (progress) => told.add(progress as ImportProgress));
      return (report, told);
    }

    test('a folder says what became of each file, and one undo takes it back', () async {
      for (final file in demo.files.take(3)) {
        write('2029/${file.name}', file.bytes);
      }
      write('packing-list.csv', utf8.encode('Item,Count\nSocks,4\nMap,1\n'));
      write('.hidden.csv', [1]);
      write('photo.jpg', [1]);
      final (report, told) = await import([folder.path]);
      expect(
        [for (final progress in told) (progress.done, progress.count)],
        [for (var i = 0; i <= 4; i++) (i, 4)],
      );
      expect(told.map((progress) => progress.file), contains(startsWith('DBS')));
      expect(report.taken, hasLength(3));
      expect(report.left.single.name, 'packing-list.csv');
      expect(report.left.single.reasons, isNotEmpty);
      expect(report.otherKinds, 1);
      expect(report.text, matches(r'^3 files read, with \d+ new rows$'));

      final (again, _) = await import([folder.path]);
      expect((again.text, again.undo), ('3 files read, and nothing in it was new', null));

      final id = report.taken.first.id!;
      expect(FileQuery(id).answer(LedgerNow(own))!.imported!.batchId, report.undo);
      TakeBack(report.undo!).make(LedgerNow(own), (_) {});
      expect(const FilesQuery().answer(LedgerNow(own)), isEmpty);
      expect(AccountsInFilesQuery([id], today: demo.today).answer(LedgerNow(own)), isNull);
      expect(FileQuery(id).answer(LedgerNow(own)), isNull);
      expect(own.entries.whereType<Transaction>(), isEmpty);
    });

    test('a file that doesn’t say whose it is waits for an answer if it doesn’t fit', () async {
      List<int> hsbc(List<String> lines) => utf8.encode('${lines.join('\n')}\n');
      final mine = write(
        'mine SGD.csv',
        hsbc(['20/01/2030,KITE CAFE,-30.00,120.00', '05/01/2030,PAY,100.00,150.00']),
      );
      final next = write('next SGD.csv', hsbc(['03/02/2030,MARLOW MARKET,-20.00,100.00']));
      final hers = write(
        'hers SGD.csv',
        hsbc(['25/01/2030,ISLAND RAIL,-10.00,2890.00', '07/01/2030,PAY,900.00,2900.00']),
      );
      final (report, _) = await import([hers, next, mine]);
      // Whichever starts first is the one without a label.
      expect([for (final file in report.taken) file.name], ['next SGD.csv', 'mine SGD.csv']);
      expect(report.text, '2 files read. You have to say which account 1 file is of');
      final asked = report.asked.single;
      expect(asked.bank, 'HSBC');
      expect(asked.names.single, 'hers SGD.csv');
      expect(asked.period(Day(2030, 2, 1)), '7 Jan to 25 Jan');
      expect(asked.known, [(label: '', name: 'HSBC')]);

      // As a copy from Mail, which is deleted as soon as it was read.
      File(hers).deleteSync();
      final answered = await SaveAnswered([(asked, 'Mei')]).make(LedgerNow(own), (_) {});
      expect(answered.left, isEmpty);
      expect(answered.asked, isEmpty);
      expect(answered.taken.single.added, 2);
      // Of January, the last month that both have files for.
      final overview = OverviewQuery(today: Day(2030, 2, 28)).answer(LedgerNow(own))!;
      expect(
        {
          for (final AccountGroup(:rows) in overview.groups)
            for (final AccountRow(:name, :worth) in rows) name: worth!.text,
        },
        {'HSBC': 'S\$120.00', 'HSBC Mei': 'S\$2,890.00'},
      );
      expect(overview.cells[Known.gap], 0);
      final titles = [for (final file in const FilesQuery().answer(LedgerNow(own))) file.title];
      expect(titles, unorderedEquals(['HSBC', 'HSBC', 'HSBC Mei']));

      // Said to be the same account, each still adds up, but not one after the other.
      TakeBack(answered.undo!).make(LedgerNow(own), (_) {});
      final wrong = await SaveAnswered([(asked, '')]).make(LedgerNow(own), (_) {});
      final accounts = AccountsInFilesQuery(wrong.fileIds, today: Day(2030, 2, 28));
      final only = accounts.answer(LedgerNow(own))!.single;
      expect((only.needsYou, only.result), (true, '3 proven, a gap between files'));
      expect(only.isWhole, contains('one of them is of another account'));
    });

    test('copies from another app have their own names, also if two have the same', () async {
      final [first, second, ...] = [...demo.files.where((file) => file.name.endsWith('.csv'))];
      final paths = [write('a1/export.csv', first.bytes), write('b2/export.csv', second.bytes)];
      final read = await ReadFiles(paths, areApart: true).make(LedgerNow(own), (_) {});
      final report = await SaveFiles(read).make(LedgerNow(own), (_) {});
      expect([for (final file in report.taken) file.name], ['export.csv', 'export.csv']);
      expect(const FilesQuery().answer(LedgerNow(own)), hasLength(2));
    });

    test('what came of it is said in a sentence, for a page with little room', () async {
      String short(ImportReport report) {
        final accounts = AccountsInFilesQuery(report.fileIds, today: demo.today);
        final (:title, about: _) = importInShort(report, accounts.answer(LedgerNow(own)) ?? []);
        return title;
      }

      final file = write('one.csv', demo.files.first.bytes);
      final odd = write('packing-list.csv', utf8.encode('Item,Count\nSocks,4\nMap,1\n'));
      expect(short((await import([file, odd])).$1), matches(r'^\d+ new rows in DBS •••• 2225'));
      expect(short((await import([file])).$1), 'Nothing in it was new');
      expect(short((await import([odd])).$1), 'This file couldn’t be read');
      expect((await import([odd])).$1.left.single.isUnknown, isTrue);
    });

    test('only a table that no format fits can have its columns labelled', () async {
      final table = write('packing-list.csv', utf8.encode('Item,Count\nSocks,4\nMap,1\n'));
      final letter = write('letter.pdf', bytesFor(['Hello world']));
      final (report, _) = await import([table, letter]);
      File(table).deleteSync();
      expect(
        {for (final file in report.left) file.name: file.table != null},
        {'packing-list.csv': true, 'letter.pdf': false},
      );
      final labelled = report.left.singleWhere((file) => file.table != null).table!;
      expect(FileToLabelQuery(labelled).answer(LedgerNow(own)).table.lines.first.cells, [
        'Item',
        'Count',
      ]);
    });

    test('what isn’t there or can’t be read is said, and nothing is changed', () async {
      final (report, _) = await import([p.join(folder.path, 'gone.pdf'), write('empty.csv', [])]);
      expect(report.taken, isEmpty);
      expect([for (final file in report.left) file.name], ['gone.pdf', 'empty.csv']);
      expect(report.text, 'None of it could be read');
      expect(own.changes.log(), isEmpty);
      final (nothing, _) = await import([
        (Directory(p.join(folder.path, 'none'))..createSync()).path,
      ]);
      expect(nothing.text, 'There is no file from a bank there');
    });

    test('what a trade cost is counted once, where the money for it is in the account', () async {
      await import([write('portfolios.pdf', bytesFor(portfolios))]);
      final file = const FilesQuery().answer(LedgerNow(own)).single;
      final parts = FileQuery(file.id).answer(LedgerNow(own))!.parts;
      final part = parts.singleWhere((part) => part.rows.isNotEmpty);
      expect(
        (part.state, part.more!.text, part.less!.text),
        (FileState.proven, 'S\$1,105.10', 'S\$800.50'),
      );
      expect(part.reached, part.closing);
    });

    test('what is owed for a loan has no rows that could be missing', () {
      own.importStatements([
        loanFile('02-28', '400000.00'),
        loanFile('03-31', '398000.10', paid: [('03-01', '3000.00')]),
      ]);
      final files = const FilesQuery().answer(LedgerNow(own));
      // Each is from the month at whose end that was owed, and only one of them proves anything.
      expect(
        [for (final file in files) (file.month, file.state)],
        [(Month(2030, 3), FileState.proven), (Month(2030, 2), FileState.unproven)],
      );
    });

    test('an Excel file of either kind says that it is one', () async {
      await import([write('saxo.xlsx', saxo())]);
      final file = const FilesQuery().answer(LedgerNow(own)).single;
      expect(file.kind, 'Excel');
      expect(FileQuery(file.id).answer(LedgerNow(own))!.source, isA<TableSource>());
    });

    test('what was read once can be saved in parts, in different ledgers', () async {
      for (final file in demo.files.take(4)) {
        write(file.name, file.bytes);
      }
      write('packing-list.csv', utf8.encode('Item,Count\nSocks,4\nMap,1\n'));
      final read = await ReadFiles([folder.path]).make(LedgerNow(own), (_) {});
      expect(own.changes.log(), isEmpty);
      expect(read.together, hasLength(greaterThan(1)));
      expect(read.together.first.title, contains('••••'));
      Belonging belonging(Ledger ledger) => BelongingQuery(read.together).answer(LedgerNow(ledger));
      expect(belonging(own).isEmpty, isTrue);
      expect(belonging(own).known, everyElement(isFalse));

      final other = Ledger.inMemory();
      addTearDown(other.close);
      final [first, ...rest] = read.together;
      final there = await SaveFiles(read.only([first])).make(LedgerNow(other), (_) {});
      expect((there.taken.length, there.isFirst), (first.count, true));
      expect(there.left, isEmpty);
      final here = await SaveFiles(
        read.but(rest),
        elsewhere: first.count,
      ).make(LedgerNow(own), (_) {});
      expect(here.left.single.name, 'packing-list.csv');
      expect(here.taken.length + there.taken.length, 4);
      expect(belonging(other).known, [true, for (final _ in rest) false]);
      expect(belonging(own).known, [false, for (final _ in rest) true]);

      final nothing = await SaveFiles(
        read.but(const []),
        elsewhere: 4,
      ).make(LedgerNow(own), (_) {});
      expect(nothing.text, '1 file not read');
    });

    test('a locked PDF waits for its password, which then opens the next ones too', () async {
      List<int> locked(List<String> pages, String password) =>
          pdf([for (final page in pages) typed(page)], password: password);
      final (report, _) = await import([
        write('cards.pdf', locked(cards, 'kite')),
        write('savings.pdf', locked(savings, 'owl')),
      ]);
      expect((report.isEmpty, report.isAsking), (true, true));
      expect(report.title(0), '2 files need a password');
      expect(own.changes.all('file'), isEmpty);

      final desk = LedgerDesk(own);
      expect(await desk.ask(OpensWithQuery(report.locked, 'Kite')), [false, false]);
      expect(await desk.ask(OpensWithQuery(report.locked, 'kite')), [true, false]);
      Future<ImportReport> unlock(int i, String password) async => await desk.change(
        SaveFiles(await desk.change(ReadFiles.unlocking([report.locked[i]], password))),
      );
      final opened = await unlock(0, 'kite');
      expect((opened.taken.single.added, opened.isAsking), (5, false));
      final FileShown(:source) = (await desk.ask(FileQuery(opened.fileIds.single)))!;
      expect(source, isA<PagesSource>());
      expect(await desk.ask(PageQuery(opened.fileIds.single, 1, width: 50)), isNotNull);
      expect(own.exportBeancount(), isNot(contains('kite')));

      await unlock(1, 'owl');
      expect(own.filePasswords, {'kite', 'owl'});
      final (next, _) = await import([
        write('cards-2.pdf', [...locked(cards, 'kite'), 0x0a]),
      ]);
      expect((next.taken.length, next.isAsking), (1, false));
    });

    test('accounts that were said for files of two imports stay apart', () async {
      List<int> rows(int month, int balance) => utf8.encode(
        '20/0$month/2030,KITE CAFE,-30.00,$balance.00\n'
        '05/0$month/2030,PAY,100.00,${balance + 30}.00\n',
      );
      // Each needs an answer, because the account that is here has other balances.
      await import([write('here SGD.csv', rows(1, 120))]);
      final (first, _) = await import([write('first SGD.csv', rows(3, 5000))]);
      final (second, _) = await import([write('second SGD.csv', rows(5, 900))]);
      final answered = await LedgerDesk(own)
          .change(SaveAnswered([(first.asked.single, 'Mei'), (second.asked.single, 'Arun')]));
      expect(answered.taken, hasLength(2));
      expect(own.bankAccounts.map((state) => state.account.label), {'', 'Mei', 'Arun'});
    });

    test('what another ledger knows opens a file that this one can’t', () async {
      final bytes = pdf([for (final page in cards) typed(page)], password: 'kite');
      final path = write('cards.pdf', bytes);
      final read = await ReadFiles([path, write('odd.csv', utf8.encode('Item,Count\nSocks,4\n'))])
          .make(LedgerNow(own), (_) {});
      expect(read.unread.map((file) => file.name), {'cards.pdf', 'odd.csv'});
      final again = await ReadFiles.again(read, [
        (formats: const {}, passwords: {'owl', 'kite'}),
      ]).make(LedgerNow(own), (_) {});
      expect((again.together.length, again.locked.length), (1, 0));
      expect(again.left.single.name, 'odd.csv');
      expect(again.count, 2);
      await SaveFiles(again).make(LedgerNow(own), (_) {});
      expect(own.filePasswords, {'kite'});
    });

    test('a Beancount file is known by what is in it, and guessed by its name', () async {
      final path = write('home.beancount', utf8.encode('2030-01-01 open Assets:Tin\n'));
      Future<bool?> isKnown() async {
        final read = await ReadFiles([path]).make(LedgerNow(own), (_) {});
        return BelongingQuery(read.together).answer(LedgerNow(own)).known.single;
      }

      expect(await isKnown(), isFalse);
      await import([path]);
      expect(await isKnown(), isTrue);
      write('home.beancount', utf8.encode('2030-01-01 open Assets:Box\n'));
      expect(await isKnown(), isNull);
    });

    test('questions are answered while files are read', () async {
      for (final (i, file) in demo.files.take(8).indexed) {
        write('$i.${file.name.split('.').last}', file.bytes);
      }
      final desk = LedgerDesk(own), order = <String>[];
      final importing = desk.change(ImportFiles([folder.path])).then((_) => order.add('import'));
      await desk.ask(const FilesQuery());
      order.add('question');
      await importing;
      expect(order, ['question', 'import']);
    });

    test('a Beancount file shows its lines', () async {
      final path = write(
        'home.beancount',
        utf8.encode(
          '2030-01-01 open Assets:Tin\n2030-01-01 open Expenses:Food\n\n'
          '2030-01-02 * "Bakery"\n  Expenses:Food  4.50 SGD\n  Assets:Tin\n',
        ),
      );
      final (report, _) = await import([path]);
      expect(report.undo, isNotNull);
      final file = FileQuery(report.taken.single.id!).answer(LedgerNow(own))!;
      expect((file.kind, file.title), ('Beancount', 'home.beancount'));
      final row = file.rows.single;
      expect((row.line, row.title, row.purpose, row.amount), (4, 'Bakery', 'Food', '−4.50'));
      expect((file.source as TextSource).lines[row.line - 1], contains('Bakery'));
    });

    test('a line without a day is pointed at, if it has the amount that is missing', () async {
      final bills = demo.files.where((file) => file.name.startsWith('uob-visa'));
      final (:name, :bytes) = withoutDays(bills.elementAt(5));
      final (report, _) = await import([write(name, bytes)]);
      final file = FileQuery(report.taken.single.id!).answer(LedgerNow(own))!;
      final part = file.parts.single, source = file.source as PagesSource;
      expect(file.state, FileState.missing);
      expect(part.missingLine!.page, 1);
      final note = file.notes.singleWhere((note) => note.isUnread);
      expect(note.line, part.missingLine!.line);
      expect(
        source.lines[note.line]!.map((place) => place.text).join(' '),
        contains(
          part.missing!.amount.sign > 0 ? part.missing!.number : part.missing!.negated.number,
        ),
      );
    });
  });
}

final isSortedDown = predicate<List<String>>((months) {
  for (var i = 1; i < months.length; i++) {
    if (months[i - 1].compareTo(months[i]) < 0) return false;
  }
  return true;
}, 'goes from new to old');
