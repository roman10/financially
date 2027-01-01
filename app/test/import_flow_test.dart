import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/ledger.dart';
import 'package:pursefolk/src/files/import_flow.dart';
import 'package:pursefolk/src/files/take_files.dart';
import 'package:pursefolk/src/ledger/ledger_model.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/shell/toasts.dart';
import 'package:views/demo.dart';
import 'package:views/views.dart';

/// Only remembers what a device would show.
class _Flow extends ImportFlow {
  _Flow(super.ledger, {super.beside});
  final said = <String>[];

  @override
  void onBegun() => said.add('begun');
  @override
  bool isAskedAbout(List<LockedFile> files) => true;
  @override
  void onBusy() => said.add('busy');
  @override
  void onTrouble(LedgerTrouble trouble) => said.add(trouble.message);
  @override
  void onEnded(ImportEnded ended) => said.add('ended');
}

const _home = NamedLedger(id: 'home', name: 'Home', kind: LedgerKind.household);
const _studio = NamedLedger(id: 'studio', name: 'Studio', kind: LedgerKind.company);

/// Another ledger, which has the accounts of everything.
class _Studio implements LedgersBeside {
  _Studio(this.link, {this.onAsked});
  final LedgerLink? link;

  /// Called before each answer, and before anything is saved.
  final void Function(Object request)? onAsked;

  @override
  bool get isMany => true;

  @override
  List<NamedLedger> get ledgers => const [_home, _studio];

  @override
  NamedLedger get current => _home;

  @override
  Future<T?> askBeside<T>(NamedLedger ledger, LedgerQuery<T> query) async {
    onAsked?.call(query);
    return switch (query) {
      BelongingQuery(:final together) =>
        (isEmpty: false, known: [for (final _ in together) true]) as T,
      _ => await link?.ask(query),
    };
  }

  @override
  Future<SavedBeside> save(NamedLedger ledger, LedgerChange<ImportReport> change) async {
    onAsked?.call(change);
    return SavedBeside(
      ledger,
      await (link?.change(change) ?? (throw const LedgerTrouble('It is locked.'))),
    );
  }
}

void main() {
  late Directory folder;
  late Ledger own;
  late LedgerModel model;
  final demo = Demo(months: 2);
  setUp(() {
    folder = Directory.systemTemp.createTempSync('pursefolk-flow');
    own = Ledger.inMemory();
    model = LedgerModel(LedgerDesk(own), Toasts());
  });
  tearDown(() async {
    await model.close();
    own.close();
    folder.deleteSync(recursive: true);
  });
  File write(DemoFile file) => File('${folder.path}/${file.name}')..writeAsBytesSync(file.bytes);

  test('a copy is gone before the person is asked, and is saved when they answer', () async {
    final studio = Ledger.inMemory();
    addTearDown(studio.close);
    final flow = _Flow(model, beside: _Studio(LedgerDesk(studio)));
    addTearDown(flow.dispose);
    final file = write(demo.files.first);
    final taken = flow.take(TakenFiles([file.path], copies: [file.path]));
    while (flow.question == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(file.existsSync(), isFalse);
    expect(flow.progress, isNotNull);

    await flow.take(const TakenFiles(['other.csv']));
    expect(flow.said, ['begun', 'busy']);

    flow.sortInto({for (final of in flow.question!.files) of.files: _studio});
    await taken;
    final ended = flow.ended!;
    expect((ended.report, ended.hasFailed, flow.progress), (null, false, null));
    expect(ended.elsewhere.single, startsWith('Studio: 1 file read, with '));
    expect(studio.bankAccounts, isNotEmpty);
    expect(own.bankAccounts, isEmpty);
  });

  test('why nothing went to another ledger is said, and a refusal isn’t trouble', () async {
    final flow = _Flow(model, beside: _Studio(null));
    addTearDown(flow.dispose);
    final files = TakenFiles([write(demo.files.first).path]);
    for (final isRefused in [false, true]) {
      final taken = flow.take(files);
      while (flow.question == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      flow.sortInto(isRefused ? null : {for (final of in flow.question!.files) of.files: _studio});
      await taken;
      expect(flow.ended!.isRefused, isRefused);
      expect(flow.ended!.troubles, [if (!isRefused) 'Nothing was added to Studio. It is locked.']);
    }
    expect(File(files.paths.single).existsSync(), isTrue, reason: 'it isn’t a copy');
  });

  test('a copy of a Beancount file stays until it is saved', () async {
    final flow = _Flow(model);
    addTearDown(flow.dispose);
    final file = File('${folder.path}/books.beancount')
      ..writeAsStringSync(
        '2030-01-01 open Assets:Cash SGD\n2030-01-01 open Expenses:Food SGD\n'
        '2030-01-02 * "Kite Cafe"\n  Assets:Cash  -4 SGD\n  Expenses:Food  4 SGD\n',
      );
    await flow.take(TakenFiles([file.path], copies: [file.path]));
    expect(flow.ended!.report!.added, greaterThan(0));
    expect(file.existsSync(), isFalse);
  });

  test('closing the ledger waits for the files that are being read', () async {
    final flow = _Flow(model);
    addTearDown(flow.dispose);
    final paths = [for (final file in demo.files) write(file).path];
    final taken = flow.take(TakenFiles(paths, copies: paths));
    await flow.finish();
    await model.close();
    await taken;
    expect(flow.ended!.report!.taken, hasLength(paths.length));
  });

  test('nobody can answer any more while the ledger is being closed', () async {
    final flow = _Flow(model, beside: _Studio(null));
    addTearDown(flow.dispose);
    final taken = flow.take(TakenFiles([write(demo.files.first).path]));
    await flow.finish();
    await taken;
    expect((flow.question, flow.ended!.isRefused), (null, true));
  });

  group('cancelling', () {
    void expectCancelled(_Flow flow) {
      final ImportEnded(:isCancelled, :isRefused, :isSettled, :report, :saved) = flow.ended!;
      expect((isCancelled, isRefused, isSettled), (true, true, false));
      expect(report, isNull);
      expect(saved, isEmpty);
      expect((flow.progress, flow.question, flow.canCancel), (null, null, false));
      expect(own.changes.length, 0);
    }

    test('stops the reading, deletes the copies and lets the next files in', () async {
      final toasts = Toasts(), model = LedgerModel(LedgerDesk(own), toasts);
      final flow = _Flow(model);
      addTearDown(flow.dispose);
      final paths = [for (final file in demo.files) write(file).path];
      var most = 0;
      void cancelAtTwo() {
        final done = flow.progress?.done ?? 0;
        if (done > most) most = done;
        if (done == 2) flow.cancel();
      }

      flow.addListener(cancelAtTwo);
      expect(flow.canCancel, isFalse);
      final taken = flow.take(TakenFiles(paths, copies: paths));
      expect(flow.canCancel, isTrue);
      await flow.finish();
      await taken;
      expectCancelled(flow);
      expect(most, 2);
      expect(flow.said, ['begun', 'ended']);
      expect(toasts.shown, isNull, reason: 'it isn’t trouble');
      expect(paths.where((path) => File(path).existsSync()), isEmpty);

      flow.removeListener(cancelAtTwo);
      await flow.take(TakenFiles([write(demo.files.first).path]));
      expect(flow.ended!.report!.taken, hasLength(1));
    });

    test('works at once, before anything was read', () async {
      final flow = _Flow(model);
      addTearDown(flow.dispose);
      final taken = flow.take(TakenFiles([write(demo.files.first).path]));
      flow
        ..cancel()
        ..cancel();
      expect(flow.canCancel, isFalse);
      expect(flow.progress, isNotNull, reason: 'it stops soon');
      await taken;
      expectCancelled(flow);
    });

    test('is heard while other ledgers are asked, and saves nothing there', () async {
      final odd = (name: 'odd.csv', bytes: Uint8List.fromList('Item,Count\nSocks,4\n'.codeUnits));
      for (final (type, files) in [
        (KnownFromFilesQuery, [demo.files.first, odd]),
        (BelongingQuery, [demo.files.first]),
      ]) {
        final studio = Ledger.inMemory();
        addTearDown(studio.close);
        late final _Flow flow;
        final asked = <Type>[];
        flow = _Flow(
          model,
          beside: _Studio(
            LedgerDesk(studio),
            onAsked: (request) {
              asked.add(request.runtimeType);
              if (request.runtimeType == type) flow.cancel();
            },
          ),
        );
        addTearDown(flow.dispose);
        await flow.take(TakenFiles([for (final file in files) write(file).path]));
        expect(asked, [type]);
        expectCancelled(flow);
        expect(studio.changes.length, 0);
      }
    });

    test('comes too late once files are saved, in whichever ledger', () async {
      final studio = Ledger.inMemory();
      addTearDown(studio.close);
      late final _Flow flow;
      final could = <bool>[];
      flow = _Flow(
        model,
        beside: _Studio(
          LedgerDesk(studio),
          onAsked: (request) {
            if (request is! SaveFiles) return;
            could.add(flow.canCancel);
            flow.cancel();
          },
        ),
      );
      addTearDown(flow.dispose);
      final other = demo.files.firstWhere((file) => file.name.startsWith('uob-one'));
      final taken = flow.take(TakenFiles([write(demo.files.first).path, write(other).path]));
      while (flow.question == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(flow.canCancel, isFalse, reason: 'the question has its own way out');
      flow.cancel();
      expect(flow.question!.files, hasLength(2));
      flow.sortInto({
        for (final (i, of) in flow.question!.files.indexed) of.files: i == 0 ? _studio : _home,
      });
      await taken;
      expect(could, [false]);
      expect(flow.ended!.isCancelled, isFalse);
      expect(flow.ended!.saved, hasLength(1));
      expect(own.bankAccounts, hasLength(1));
      expect(studio.bankAccounts, hasLength(1));
    });

    test('is over between the last file and the first change', () async {
      final flow = _Flow(model);
      addTearDown(flow.dispose);
      final path = write(demo.files.first).path;
      flow.addListener(() {
        // All of it is read, and nothing is saved.
        if (flow.progress case ImportProgress(:final done) when done == 1) flow.cancel();
      });
      await flow.take(TakenFiles([path]));
      expectCancelled(flow);
    });

    test('forgets the format that was made for the file', () async {
      final formats = FormatsFolder('${folder.path}/formats');
      final desk = LedgerDesk(own, folder: formats), flow = _Flow(LedgerModel(desk, Toasts()));
      addTearDown(flow.dispose);
      final file = TableFile.of(demo.toLabel.name, demo.toLabel.bytes)!;
      final FileToLabel(:guess, :currency) = await desk.ask(FileToLabelQuery(file));
      final labels = guess
          .labels(bank: 'Harbour Trust', isOwed: false, currency: currency)
          .changed(day: guess.days.first.pattern);
      final kept = <int>[];
      void cancel() {
        if (flow.progress?.done != 1 || !flow.canCancel) return;
        kept.add(formats.taken.length);
        flow.cancel();
      }

      flow.addListener(cancel);
      await flow.keepFormat(file, labels);
      expectCancelled(flow);
      expect(kept, [1]);
      expect(formats.taken, isEmpty);
      flow.removeListener(cancel);
      await flow.keepFormat(file, labels);
      expect(flow.ended!.report!.taken, hasLength(1));
    });
  });
}
