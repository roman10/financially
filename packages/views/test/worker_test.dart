import 'dart:io';
import 'dart:isolate';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_text/pdf_text.dart';
import 'package:test/test.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

class Payees extends LedgerQuery<List<String?>> {
  const Payees();
  @override
  List<String?> answer(LedgerNow now) => [
    for (final entry in now.ledger.entries)
      if (entry is Transaction) entry.payee,
  ];
}

class Fails extends LedgerQuery<void> {
  const Fails(this.error);
  final Object error;
  @override
  void answer(LedgerNow now) => throw error;
}

/// Its answer can't be copied, and it can't be itself with something in [kept].
class Unsendable extends LedgerQuery<Object> {
  const Unsendable([this.kept]);
  final Object? kept;
  @override
  Object answer(LedgerNow now) => now;
}

/// Waits between its parts, as an import does between files.
class Add extends LedgerChange<Message> {
  const Add(this.names, {this.wait = Duration.zero});
  final List<String> names;
  final Duration wait;

  @override
  Future<Message> make(LedgerNow now, void Function(Object) tell) async {
    for (final name in names) {
      tell(name);
      await Future<void>.delayed(wait);
      now.ledger.enter(
        'Added $name',
        Transaction(
          Head(Day(2030, 1, 1)),
          flag: '*',
          payee: name,
          postings: [
            Posting('Expenses:Food', number: Decimal.one, currency: 'SGD'),
            Posting('Assets:Cash', number: -Decimal.one, currency: 'SGD'),
          ],
        ),
      );
    }
    return Message('Added ${names.length}', undo: lastChange(now.ledger)?.batchId);
  }
}

class Nothing extends LedgerChange<void> {
  const Nothing();
  @override
  void make(LedgerNow now, void Function(Object) tell) {}
}

class ReadPages extends LedgerQuery<int> {
  const ReadPages(this.file);
  final DemoFile file;
  @override
  int answer(LedgerNow now) => readPdf(file.bytes).length;
}

void main() {
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('worker_test');
    path = p.join(dir.path, 'a.fin');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('changes run in order and are kept in the encrypted file', () async {
    final worker = await LedgerWorker.open(path, key: 'one');
    var changed = 0;
    worker.changed.listen((_) => changed++);
    final told = <Object>[];
    // The second doesn't wait, and still comes last.
    final done = [
      worker.change(const Add(['a', 'b'], wait: Duration(milliseconds: 30)), onTold: told.add),
      worker.change(const Add(['c'])),
    ];
    expect(await worker.ask(const Payees()), isEmpty, reason: 'Queries don’t wait for a change.');
    final [_, last] = await Future.wait(done);
    expect(last.text, 'Added 1');
    expect(told, ['a', 'b']);
    expect(await worker.ask(const Payees()), ['a', 'b', 'c']);
    expect(changed, 2);
    await worker.change(const Nothing());
    await worker.change(TakeBack(last.undo!));
    expect(await worker.ask(const Payees()), ['a', 'b']);
    expect(changed, 3, reason: 'Nothing changed in between.');

    // What was asked for before is still done.
    final late = worker.change(const Add(['d'], wait: Duration(milliseconds: 30)));
    await worker.close();
    await late;
    await expectLater(worker.ask(const Payees()), throwsA(isA<LedgerTrouble>()));
    final again = await LedgerWorker.open(path, key: 'one');
    expect(await again.ask(const Payees()), ['a', 'b', 'd']);
    await again.close();
  });

  test('what another window or fin changed is there too, and is built on', () async {
    final one = await LedgerWorker.open(path, key: 'one');
    final two = await LedgerWorker.open(path, key: 'one');
    await one.change(const Add(['a']));
    expect(await one.ask(const Payees()), ['a']);
    expect(await two.ask(const Payees()), ['a']);
    var changed = 0;
    two.changed.listen((_) => changed++);
    await one.change(const Add(['b']));
    expect(await two.ask(const Payees()), ['a', 'b']);
    expect(changed, 1);

    // It knows the category that the other one has just made.
    const today = '2030-01-01';
    Future<void> rename(LedgerWorker by, String name) =>
        by.change(RenameAccount('Assets:Cash', name));
    await rename(one, 'Purse');
    await two.change(
      AddEntry((await two.ask(UnderstandQuery('7 owl purse', today: Day.parse(today)))).entry!),
    );
    expect(await one.ask(const Payees()), hasLength(3));
    await one.close();
    await two.close();
  });

  test('questions, answers and a typed line can be sent both ways', () async {
    final worker = await LedgerWorker.open(path);
    final today = Day(2030, 1, 2);
    Future<Message> add(String line) async =>
        worker.change(AddEntry((await worker.ask(UnderstandQuery(line, today: today))).entry!));
    await add('5 finch');
    await add('6 owl taxi yesterday');
    await add('7 heron 1/12');
    final review = await worker.ask(const ReviewQuery(null));
    final [asked as AskedFor] = review.asked;
    final filed = await worker.change(
      FileAnswers([FiledAs.of(asked, review.purposes.matching('birds', isOut: true).single)]),
    );
    expect(filed.text, 'Filed under Birds');
    expect(filed.revision, greaterThan(review.revision));
    expect((await worker.ask(const ReviewQuery(null))).month, Month(2029, 12));
    await worker.close();
  });

  test('says in plain words that the file or its folder is no good', () async {
    Matcher says(String words) =>
        isA<LedgerTrouble>().having((t) => '$t', 'text', allOf(contains(words), endsWith('.')));
    final worker = await LedgerWorker.open(path, key: 'one');
    await worker.change(Add([for (var i = 0; i < 200; i++) 'Owl $i']));
    await worker.close();
    final file = File(path), bytes = file.readAsBytesSync();
    Process.runSync('chmod', ['500', dir.path]);
    try {
      await expectLater(LedgerWorker.open(path, key: 'one'), throwsA(says('can be written')));
    } finally {
      Process.runSync('chmod', ['700', dir.path]);
    }
    file.writeAsBytesSync(bytes..fillRange(bytes.length ~/ 2, bytes.length, 7));
    final damaged = await LedgerWorker.open(path, key: 'one');
    await expectLater(damaged.ask(const Payees()), throwsA(says('is damaged')));
    await damaged.close();
  });

  test('says in plain words why it can’t open a ledger', () async {
    await (await LedgerWorker.open(path, key: 'one')).close();
    await expectLater(
      LedgerWorker.open(path, key: 'two'),
      throwsA(
        isA<LedgerTrouble>()
            .having((t) => t.isWrongKey, 'isWrongKey', isTrue)
            .having((t) => t.message, 'message', contains('doesn’t open')),
      ),
    );
    await expectLater(
      LedgerWorker.open(p.join(dir.path, 'missing', 'a.fin')),
      throwsA(
        isA<LedgerTrouble>()
            .having((t) => t.isWrongKey, 'isWrongKey', isFalse)
            .having((t) => t.message, 'message', contains('can’t be opened')),
      ),
    );
  });

  test('a query that fails says why and does no harm', () async {
    final worker = await LedgerWorker.open(path);
    addTearDown(worker.close);
    Future<LedgerTrouble> trouble(LedgerQuery<Object?> query) => worker
        .ask(query)
        .then((_) => fail('It should fail.'), onError: (Object e) => e as LedgerTrouble);
    expect((await trouble(Fails(ArgumentError('Give a day.')))).message, 'Give a day.');
    final bug = await trouble(Fails(StateError('secret')));
    expect(bug.message, isNot(contains('secret')));
    expect(bug.details, contains('secret'));
    expect((await trouble(const Unsendable())).details, contains('isolate message'));
    expect(
      (await trouble(Unsendable(ReceivePort()..close()))).details,
      contains('isolate message'),
    );
    expect(await worker.ask(const Payees()), isEmpty);
  });

  test('reads PDFs there too', () async {
    final worker = await LedgerWorker.open(path);
    addTearDown(worker.close);
    final bill = Demo(months: 3).files.lastWhere((file) => file.name.endsWith('.pdf'));
    expect(await worker.ask(ReadPages(bill)), greaterThan(0));
  });

  test('PDFs can be read in one ledger after another', () async {
    final bill = Demo(months: 3).files.lastWhere((file) => file.name.endsWith('.pdf'));
    for (var i = 0; i < 20; i++) {
      final worker = await LedgerWorker.open(p.join(dir.path, '${i % 2}.fin'));
      final reading = [for (var i = 0; i < 3; i++) worker.ask(ReadPages(bill))];
      await worker.close();
      expect(await Future.wait(reading), everyElement(greaterThan(0)));
    }
  });

  test('PDFs can be read in two ledgers at once', () async {
    // As on a phone, where the next ledger is on screen before the last one is closed.
    final bill = Demo(months: 3).files.lastWhere((file) => file.name.endsWith('.pdf'));
    final workers = [
      for (var i = 0; i < 2; i++) await LedgerWorker.open(p.join(dir.path, '$i.fin')),
    ];
    final reading = [
      for (var i = 0; i < 20; i++)
        for (final worker in workers) worker.ask(ReadPages(bill)),
    ];
    expect(await Future.wait(reading), everyElement(greaterThan(0)));
    for (final worker in workers) {
      await worker.close();
    }
  });

  test('files are imported, checked and drawn there, with word of each of them', () async {
    final worker = await LedgerWorker.open(path);
    final bill = Demo().files.last;
    final file = File(p.join(dir.path, bill.name))..writeAsBytesSync(bill.bytes);
    final told = <Object>[];
    final report = await worker.change(ImportFiles([file.path]), onTold: told.add);
    expect([for (final it in told.cast<ImportProgress>()) (it.done, it.count)], [(0, 1), (1, 1)]);

    final [shown] = await worker.ask(const FilesQuery());
    expect((shown.id, shown.state), (report.taken.single.id, FileState.missing));
    final PageShown(:width, :pixels) = (await worker.ask(PageQuery(shown.id, 1, width: 200)))!;
    expect(width, 200);
    expect(pixels.toSet().length, greaterThan(10), reason: 'something is printed there');
    await worker.close();
  });

  group('a change that is cancelled', () {
    final isCancelled = throwsA(isA<Cancelled>());

    test('isn’t begun, and those after it are made', () async {
      final worker = await LedgerWorker.open(path);
      addTearDown(worker.close);
      final cancellation = Cancellation();
      final first = worker.change(const Add(['a'], wait: Duration(milliseconds: 50)));
      final second = expectLater(
        worker.change(const Add(['b']), cancellation: cancellation),
        isCancelled,
      );
      final third = worker.change(const Add(['c']));
      cancellation.cancel();
      await Future.wait([first, second, third]);
      expect(await worker.ask(const Payees()), ['a', 'c']);
      await expectLater(worker.change(const Add(['d']), cancellation: cancellation), isCancelled);
      expect(await worker.ask(const Payees()), ['a', 'c']);
    });

    test('stops the search through folders', () async {
      final worker = await LedgerWorker.open(path);
      addTearDown(worker.close);
      final folder = Directory(p.join(dir.path, 'files'));
      for (var i = 0; i < 300; i++) {
        File(p.join(folder.path, '$i', 'a.csv')).createSync(recursive: true);
      }
      final cancellation = Cancellation(), told = <Object>[];
      final reading = expectLater(
        worker.change(ReadFiles([folder.path]), onTold: told.add, cancellation: cancellation),
        isCancelled,
      );
      cancellation.cancel();
      await reading;
      expect(told, isEmpty, reason: 'it was still looking');
    });

    test('stops between files, wherever they are read from', () async {
      final worker = await LedgerWorker.open(path);
      addTearDown(worker.close);
      final bytes = Demo(months: 1).files.first.bytes;
      final locked = [for (var i = 0; i < 400; i++) LockedFile('$i.csv', bytes)];
      final paths = [
        for (final LockedFile(:name, :bytes) in locked)
          (File(p.join(dir.path, name))..writeAsBytesSync(bytes)).path,
      ];
      for (final change in [ReadFiles(paths), ReadFiles.unlocking(locked, 'kite')]) {
        final cancellation = Cancellation(), told = <ImportProgress>[];
        await expectLater(
          worker.change(
            change,
            onTold: (progress) {
              told.add(progress as ImportProgress);
              if (progress.done == 1) cancellation.cancel();
            },
            cancellation: cancellation,
          ),
          isCancelled,
        );
        expect(told.last.done, lessThan(400));
        // It was made, so there is nothing to stop.
        final late = Cancellation();
        await worker.change(const Nothing(), cancellation: late);
        late.cancel();
        expect(await worker.ask(const FilesQuery()), isEmpty);
      }
    });
  });
}
