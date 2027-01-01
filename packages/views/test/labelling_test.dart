import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart' show Format, builtInFormats, idForOwnFormat, readStatement;
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

/// What the format is called that is made for the bank in these tests.
final isHarbourTrust = matches(r'^own\.harbour-trust-[0-9a-f]{6}$');

void main() {
  late Directory folder;
  late TableFile toLabel;
  late String formats;

  /// A file that no format fits, and an empty folder for the formats a person makes.
  setUp(() {
    folder = Directory.systemTemp.createTempSync('pursefolk-labelling');
    final demo = Demo(months: 2);
    toLabel = TableFile.of(demo.toLabel.name, demo.toLabel.bytes)!;
    formats = p.join(folder.path, 'formats');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  /// A ledger with nothing in it, which keeps the formats a person makes in [formats].
  (Ledger, LedgerNow) open() {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    return (ledger, LedgerNow(ledger, folder: FormatsFolder(formats)));
  }

  /// Keeps a format and imports the file it was made for, as the app does.
  Future<ImportReport> import(KeepFormat keep, LedgerNow now) async =>
      SaveFiles(await ReadFiles.keeping(keep).make(now, (_) {})).make(now, (_) {});

  /// The labels a person would end up with: what the file suggests, the name of the bank, and the
  /// one thing the file can't say.
  Labels labelled(LedgerNow now, {String bank = 'Harbour Trust', TableFile? of}) {
    final file = FileToLabelQuery(of ?? toLabel).answer(now);
    final guess = file.guess;
    return guess
        .labels(bank: bank, isOwed: false, currency: file.currency)
        .changed(day: guess.days.first.pattern);
  }

  group('a file whose columns the bank has changed', () {
    final changed = TableFile.of(
      'card.csv',
      utf8.encode('''
Account Number:,1111222233334444,SGD,,,
Account Type:,EXAMPLE CARD,,,,
Statement Date:,12 Mar 2030,,,,
Statement Balance:,55.25,SGD,,,
Posting Date,Bought On,Description,Transaction Amount(Local),Status
12 MAR 2030,11 MAR 2030,EXAMPLE CASHBACK,-4.75,Posted
15 FEB 2030,13 FEB 2030,EXAMPLE CAFE SINGAPORE,20.00,Posted
12 MAR 2030,09 MAR 2030,INVENTED BOOKS LONDON,40.00,Posted
13 MAR 2030,12 MAR 2030,INVENTED TAXI,9.00,Pending
Total of page 1,,,55.25
'''),
    )!;

    test('starts from the format that knew it, and names what is different', () {
      final (_, now) = open();
      final file = FileToLabelQuery(changed).answer(now);
      expect(file.changed!.before.bank, 'UOB');
      expect(file.changed!.gone, ['Trans Date']);
      expect(file.changed!.added, ['Bought On', 'Status']);

      final preview = LabelPreviewQuery(changed, file.changed!.labels).answer(now);
      expect(preview.needs, isEmpty);
      expect(preview.file!.rows, hasLength(3));
      expect(preview.file!.parts.single.isOwed, isTrue);
      expect(preview.unread.single.text, startsWith('Total of page 1'));

      // Leaving out that line is all that is still to do, and the balance is then the bank's.
      final labels = file.changed!.labels.changed(skip: [preview.unread.single.pattern]);
      final after = LabelPreviewQuery(changed, labels).answer(now);
      expect(after.unread, isEmpty);
      expect(after.file!.notes.where((note) => note.isUnread), isEmpty);
    });

    test('goes to the account that the files before it are in', () async {
      final (ledger, now) = open();
      final before = utf8
          .decode(changed.bytes)
          .replaceFirst('Bought On', 'Trans Date')
          .replaceFirst(',Status', '')
          .replaceAll(RegExp(r',Posted|.*Pending\n|Total of.*\n'), '');
      final old = File(p.join(folder.path, 'old.csv'))..writeAsStringSync(before);
      await SaveFiles(await ReadFiles([old.path]).make(now, (_) {})).make(now, (_) {});
      final account = ledger.bankAccounts.single.account;

      final labels = FileToLabelQuery(changed).answer(now).changed!.labels;
      final report = await import(KeepFormat(changed, labels), now);
      expect(report.left, isEmpty);
      expect(bankAccountId(ledger.bankAccounts.single.account), bankAccountId(account));
      // Both have the same three rows, which are there once.
      expect(report.taken.single.added, 0);
      expect(
        File(Directory(formats).listSync().single.path).readAsStringSync(),
        isNot(contains('1111222233334444')),
      );
    });

    test('a file of a bank that nobody knows isn’t taken for one', () {
      final (_, now) = open();
      expect(FileToLabelQuery(toLabel).answer(now).changed, isNull);
    });
  });

  test('a file that no format fits is shown as a table, with the columns guessed', () {
    final (_, now) = open();
    final file = FileToLabelQuery(toLabel).answer(now);
    expect(file.name, endsWith('.csv'));
    expect(file.currency, 'SGD');

    final table = file.table;
    expect(table.lines.first.cells.first, 'Harbour Trust Bank');
    expect(table.lines, hasLength(10));

    final guess = file.guess;
    expect(guess.header, 4);
    expect(guess.names, ['Posted', 'Narrative', 'Paid Out', 'Paid In', 'Running Balance']);
    expect(guess.columns, [
      ColumnLabel.day,
      ColumnLabel.text,
      ColumnLabel.moneyOut,
      ColumnLabel.moneyIn,
      ColumnLabel.balance,
    ]);
    // Every day in it is below the 13th, so the file alone doesn't say which number is the month.
    expect(guess.days.map((day) => day.pattern), ['%d/%m/%Y', '%m/%d/%Y']);
    expect(guess.days.first.example, '02/11/2030');
  });

  test('the name of the bank and the way the days read are still needed', () {
    final (_, now) = open();
    final file = FileToLabelQuery(toLabel).answer(now);
    final guess = file.guess;
    final labels = guess.labels(bank: '', isOwed: false, currency: file.currency);
    expect(LabelPreviewQuery(toLabel, labels).answer(now).needs, [
      'Write the name of the bank.',
      'Say how the dates are written, with the year in them.',
    ]);
  });

  test('the labels show the rows that would come of them, and that they add up', () {
    final (_, now) = open();
    final preview = LabelPreviewQuery(toLabel, labelled(now)).answer(now);
    expect(preview.needs, isEmpty);

    final file = preview.file!;
    expect(file.name, endsWith('.csv'));
    expect(file.kind, 'CSV');
    expect(file.rows, hasLength(7));
    expect(file.rows.first.title, 'Salary — Lantern Labs');
    expect(file.rows.first.day, Day(2030, 11, 2));
    expect(file.notes, isEmpty);

    final part = file.parts.single;
    expect(part.title, 'Harbour Trust');
    expect(part.proof, Proof.addsUp);
    expect(part.state, FileState.proven);
    expect(part.closing!.text, 'S\$5,165.15');
    expect(part.missing, isNull);
  });

  test('the other way round, the days are read the other way', () {
    final (_, now) = open();
    final labels = labelled(now).changed(day: '%m/%d/%Y');
    final preview = LabelPreviewQuery(toLabel, labels).answer(now);
    expect(preview.file!.rows.first.day, Day(2030, 2, 11));
  });

  test('a wrong label is caught, because the rows don’t add up', () {
    final (_, now) = open();
    final labels = labelled(now).changed(
      // Money in and money out the wrong way round.
      columns: [
        ColumnLabel.day,
        ColumnLabel.text,
        ColumnLabel.moneyIn,
        ColumnLabel.moneyOut,
        ColumnLabel.balance,
      ],
    );
    final part = LabelPreviewQuery(toLabel, labels).answer(now).file!.parts.single;
    expect(part.proof, Proof.doesNotAddUp);
    expect(part.state, FileState.missing);
    expect(part.missing, isNotNull);
  });

  test('nothing is saved until the format is kept, and then the file is imported', () async {
    final (_, now) = open();
    LabelPreviewQuery(toLabel, labelled(now)).answer(now);
    expect(Directory(formats).existsSync(), isFalse);
    expect(now.folder!.formats(), isEmpty);

    final report = await import(KeepFormat(toLabel, labelled(now)), now);
    expect(report.left, isEmpty);
    expect(report.taken.single.added, 7);
    expect(now.folder!.formats().map((format) => format.id), [isHarbourTrust]);
    expect(now.folder!.taken.single, isHarbourTrust);
  });

  test('the format is there again after a restart, and reads the next file like it', () async {
    final (_, first) = open();
    await import(KeepFormat(toLabel, labelled(first)), first);

    // As after the app was closed and opened again: another ledger, the same folder beside it.
    final (ledger, now) = open();
    expect(now.formats().map((format) => format.id), contains(isHarbourTrust));

    // The next month's file has the same columns, so nothing is asked again.
    final demo = Demo(months: 3);
    final next = p.join(folder.path, 'harbour-trust-later.csv');
    File(next).writeAsBytesSync(demo.toLabel.bytes);
    final report = await ImportFiles([next]).make(now, (_) {});
    expect(report.left, isEmpty);
    expect(report.taken.single.added, 7);
    expect(
      ledger.changes.all('file').map((file) => file.fields['format']),
      everyElement(isHarbourTrust),
    );
  });

  test('a format goes to other devices with the first file that was read with it', () async {
    final (ledger, now) = open();
    final report = await import(KeepFormat(toLabel, labelled(now)), now);
    expect(ledger.formats.keys, [isHarbourTrust]);

    // A phone has no folder.
    final phone = Ledger.inMemory();
    addTearDown(phone.close);
    phone
      ..receive(ledger.changes.since(phone.changes.known))
      ..keepFile(report.fileIds.single, toLabel.bytes);
    final there = LedgerNow(phone);
    expect(there.reading(), now.reading());
    final shown = FileQuery(report.fileIds.single).answer(there)!;
    expect((shown.source as TableSource).header, isNotNull);

    final next = p.join(folder.path, 'harbour-trust-later.csv');
    File(next).writeAsBytesSync(Demo(months: 3).toLabel.bytes);
    final added = await ImportFiles([next]).make(there, (_) {});
    expect(added.left, isEmpty);
    expect(added.taken.single.alreadyThere, 7);
    // It is there already.
    expect(phone.formats, ledger.formats);
  });

  test('a format of another ledger reads a file that nothing here fits', () async {
    final (ledger, now) = open();
    await import(KeepFormat(toLabel, labelled(now)), now);
    final phone = LedgerNow(Ledger.inMemory());
    addTearDown(phone.ledger.close);
    final path = p.join(folder.path, 'harbour-trust.csv');
    File(path).writeAsBytesSync(toLabel.bytes);
    final read = await ReadFiles([path]).make(phone, (_) {});
    expect(read.together, isEmpty);
    final known = const KnownFromFilesQuery().answer(LedgerNow(ledger));
    final again = await ReadFiles.again(read, [known]).make(phone, (_) {});
    expect((again.left.length, again.together.length), (0, 1));
    await SaveFiles(again).make(phone, (_) {});
    expect(phone.ledger.formats, ledger.formats);
  });

  test('a format in the ledger never stands in the way of one that comes with the app', () async {
    final (_, now) = open();
    final dbs = Demo(months: 3).files.first, path = p.join(folder.path, dbs.name);
    File(path).writeAsBytesSync(dbs.bytes);
    // As after an update that brought a format for a bank that a person had labelled.
    final id = readStatement(dbs.name, dbs.bytes, builtInFormats()).format;
    final format = builtInFormats().firstWhere((format) => format.id == id);
    now.ledger.keepFormats({
      'own.dbs': format.text.replaceFirst('id = "${format.id}"', 'id = "own.dbs"'),
    });
    final read = await ReadFiles([path]).make(now, (_) {});
    expect(read.left, isEmpty);
    final report = await SaveFiles(read).make(now, (_) {});
    final file = now.ledger.changes.get('file', report.fileIds.single)!;
    expect(file.fields['format'], format.id);
  });

  test('nor does one in the folder, unless it has the same id', () async {
    final (_, now) = open();
    final dbs = Demo(months: 3).files.first, path = p.join(folder.path, dbs.name);
    File(path).writeAsBytesSync(dbs.bytes);
    final id = readStatement(dbs.name, dbs.bytes, builtInFormats()).format;
    final text = builtInFormats().firstWhere((format) => format.id == id).text;
    now.folder!.keep('own.dbs', text.replaceFirst('id = "$id"', 'id = "own.dbs"'));
    var read = await ReadFiles([path]).make(now, (_) {});
    expect(read.left, isEmpty);
    var report = await SaveFiles(read).make(now, (_) {});
    expect(now.ledger.changes.get('file', report.fileIds.single)!.fields['format'], id);
    expect(now.ledger.formats, isEmpty);

    // A person can still put one in the place of one that comes with the app.
    File(p.join(formats, 'mine.toml'))
        .writeAsStringSync(text.replaceFirst('bank = "DBS"', 'bank = "Mine"'));
    final (_, other) = open();
    read = await ReadFiles([path]).make(other, (_) {});
    report = await SaveFiles(read).make(other, (_) {});
    expect(other.ledger.bankAccounts.single.account.bank, 'Mine');
  });

  test('one in the folder is read before one of the ledger for the same files', () async {
    final (ledger, now) = open();
    await import(KeepFormat(toLabel, labelled(now)), now);
    final text = ledger.formats.values.single, id = ledger.formats.keys.single;
    ledger.keepFormats({'own.other': text.replaceFirst('id = "$id"', 'id = "own.other"')});
    final path = p.join(folder.path, 'harbour-trust-later.csv');
    File(path).writeAsBytesSync(Demo(months: 3).toLabel.bytes);
    final read = await ReadFiles([path]).make(now, (_) {});
    expect(read.left, isEmpty);
    final report = await SaveFiles(read).make(now, (_) {});
    expect(ledger.changes.get('file', report.fileIds.single)!.fields['format'], id);
  });

  test('a format doesn’t say what the file was called', () async {
    final (ledger, now) = open();
    final file = TableFile.of('123-45678-9.csv', toLabel.bytes)!;
    await import(KeepFormat(file, labelled(now, of: file)), now);
    expect(now.folder!.formats().single.text, isNot(contains('45678')));
    expect(ledger.formats.values.single, isNot(contains('45678')));
  });

  group('after an update that brought a format for a bank that a person had labelled', () {
    final [dbs, later, ...] = [
      for (final file in Demo(months: 4).files)
        if (file.name.startsWith('dbs-sgd')) file,
    ];
    final id = readStatement(dbs.name, dbs.bytes, builtInFormats()).format;
    final builtIn = builtInFormats().firstWhere((format) => format.id == id);

    /// What labels can say of these files: the bank as a person calls it, and no number.
    String ownText({String bank = 'My Bank'}) => builtIn.text
        .replaceFirst('id = "$id"', 'id = "own.mine"')
        .replaceFirst('bank = "DBS"', 'bank = "$bank"')
        .replaceFirst('account = "Assets:DBS"', 'account = "Assets:MyBank"\ncurrency = "SGD"')
        .replaceFirst(RegExp(r'^\[find\][\s\S]*?(?=^\[)', multiLine: true), '');

    /// A ledger from before the update, with one file, and an account that the person has named.
    (Ledger, LedgerNow) before(String own) {
      final (ledger, now) = open();
      final format = Format.parse(own);
      ledger
        ..keepFormats({format.id: own})
        ..importStatements([
          readStatement(dbs.name, dbs.bytes, [format]),
        ]);
      final account = ledger.bankAccounts.single.name;
      SetOwners(account, const ['Mei']).make(LedgerNow(ledger), (_) {});
      return (ledger, now);
    }

    bool readAgain(Ledger ledger) {
      final now = LedgerNow(ledger, folder: FormatsFolder(formats));
      final (:fileIds, :reading) = const FilesToCheckQuery().answer(now);
      expect(fileIds, isNotEmpty);
      return ReadAgain(fileIds, reading: reading).make(now, (_) {});
    }

    Future<String> importLater(Ledger ledger) async {
      final path = p.join(folder.path, later.name);
      File(path).writeAsBytesSync(later.bytes);
      final now = LedgerNow(ledger, folder: FormatsFolder(formats));
      final report = await ImportFiles([path]).make(now, (_) {});
      expect(report.left, isEmpty);
      return ledger.changes.get('file', report.fileIds.single)!.fields['format']! as String;
    }

    for (final isInFolder in [false, true]) {
      test('its files stay in their account, ${isInFolder ? 'here' : 'on a phone'}', () async {
        final (ledger, now) = before(ownText());
        if (isInFolder) now.folder!.keep('own.mine', ownText());
        final was = ledger.exportBeancount();
        expect(readAgain(ledger), isFalse);
        expect(ledger.exportBeancount(), was);

        expect(await importLater(ledger), 'own.mine');
        final account = ledger.bankAccounts.single;
        expect(account.account.bank, 'My Bank');
        expect(LedgerNow(ledger).owners.of(account.name), ['Mei']);
      });
    }

    test('the app’s format is used if the account is the same', () async {
      // Such as one that a person wrote by hand, which finds the number too.
      final own = builtIn.text.replaceFirst('id = "$id"', 'id = "own.mine"');
      final (ledger, _) = before(own);
      expect(await importLater(ledger), id);
      expect(ledger.bankAccounts, hasLength(1));
      expect(LedgerNow(ledger).owners.of(ledger.bankAccounts.single.name), ['Mei']);
    });

    test('a file of another bank isn’t taken for one of this account', () async {
      // Any file with a day and three more columns fits it, as one without names does.
      final (ledger, now) = open();
      const own = '''
id = "own.mine"
bank = "My Bank"
account = "Assets:MyBank"
currency = "SGD"
[match]
shape = ['.*\\d.*', '.*', '.*', '.*']
[columns]
day = 1
text = 2
amount = 3
[read]
day = "%d/%m/%Y"
''';
      ledger
        ..keepFormats({'own.mine': own})
        ..importStatements([
          readStatement('mine.csv', utf8.encode('01/02/2030,TEA,-3,x\n02/02/2030,TEA,-4,y\n'), [
            Format.parse(own),
          ]),
        ]);
      final path = p.join(folder.path, 'TransactionHistory_SGD.csv');
      File(path).writeAsStringSync(
        '05/03/2030,EXAMPLE CAFE,-8.80,991.20\n04/03/2030,SALARY,900.00,1000.00\n',
      );
      final report = await ImportFiles([path]).make(now, (_) {});
      expect(report.left, isEmpty);
      expect(
        ledger.changes.get('file', report.fileIds.single)!.fields['format'],
        'sg.hsbc.account',
      );
    });
  });

  test('a file that is saved in another ledger takes its format there', () async {
    final (_, now) = open();
    final read = await ReadFiles.keeping(KeepFormat(toLabel, labelled(now))).make(now, (_) {});
    final other = Ledger.inMemory();
    addTearDown(other.close);
    await SaveFiles(read).make(LedgerNow(other), (_) {});
    expect(other.formats.keys, [isHarbourTrust]);
  });

  test('a cancelled import leaves no format, so that the file can be labelled again', () async {
    final (_, now) = open();
    final keep = KeepFormat(toLabel, labelled(now)), cancellation = Cancellation()..cancel();
    await expectLater(
      ReadFiles.keeping(keep).makeUnless(cancellation, now, (_) {}),
      throwsA(isA<Cancelled>()),
    );
    expect(now.folder!.taken, isEmpty);

    // It was cancelled once the file was read.
    final FilesRead(:kept) = await ReadFiles.keeping(keep).make(now, (_) {});
    expect(now.folder!.taken, {kept});
    ForgetFormat(kept!).make(now, (_) {});
    expect(now.folder!.taken, isEmpty);
    expect((await import(keep, now)).taken, hasLength(1));
  });

  test('a format a person makes never takes the place of one the app has', () {
    final (_, now) = open();
    final built = builtInFormats().first;
    final toml = labelled(now).toToml(id: built.id);
    expect(() => now.folder!.keep(built.id, toml), throwsA(isA<LedgerTrouble>()));
    expect(
      idForOwnFormat(
        labelled(now).changed(bank: built.bank),
        taken: {for (final format in builtInFormats()) format.id},
      ),
      isNot(anyOf([for (final format in builtInFormats()) format.id])),
    );
  });

  test('a second file of the same bank gets a format of its own', () async {
    final (_, now) = open();
    await import(KeepFormat(toLabel, labelled(now)), now);

    // The same bank, another kind of file: one column of amounts instead of two.
    final other = TableFile.of(
      'harbour-trust-card.csv',
      utf8.encode(
        'Txn Date,Details,Amount,Balance\n'
        '03/11/2030,Market Stall,-25.00,"1,975.00"\n'
        '06/11/2030,Bus Fare,-2.40,"1,972.60"\n',
      ),
    )!;
    await import(KeepFormat(other, labelled(now, of: other)), now);
    expect({for (final format in now.folder!.formats()) format.id}, hasLength(2));
    expect(now.folder!.formats().map((format) => format.id), everyElement(isHarbourTrust));
    expect(now.formats().where((format) => format.id.startsWith('own.')), hasLength(2));
  });

  test('a format that was spoiled by hand is left out and said to be trouble', () {
    final (_, now) = open();
    Directory(formats).createSync(recursive: true);
    File(p.join(formats, 'own.broken.toml')).writeAsStringSync('id = "own.broken"\nbank =\n');
    expect(now.folder!.formats(), isEmpty);
    expect(now.folder!.trouble, hasLength(1));
    expect(now.formats(), isNotEmpty);
  });

  test('only what has columns can be labelled', () {
    final pdf = Demo(months: 2).files.last;
    expect(TableFile.of(pdf.name, pdf.bytes), isNull);
    expect(TableFile.of('empty.csv', Uint8List(0)), isNull);
  });
}
