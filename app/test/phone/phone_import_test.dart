import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/files/ribbon.dart';
import 'package:pursefolk/src/phone/import_page.dart';
import 'package:pursefolk/src/phone/phone_imports.dart';

import '../../../packages/importer/test/pdf_test.dart' show cards, savings;
import '../../../packages/views/test/unknown_banks.dart';
import '../files_support.dart';
import 'import_support.dart';
import 'phone_support.dart';

/// Bank files on the phone: which are missing, adding some, and what only the person knows.
void main() {
  final demo = Demo(months: 3);
  List<DemoFile> of(String name) => [
    ...demo.files.where((file) => file.name.toLowerCase().contains(name)),
  ];
  Ledger empty() {
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    return ledger;
  }

  PhoneImports importsOf(App app) => app.imports as PhoneImports;

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).hitTestable().first);
    // Not until all is still, because a file may be read now.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  bool isOnImport(App app) =>
      app.places.current is FilesPlace && find.byType(ImportPage).evaluate().isNotEmpty;

  testPhone('the files page has what is missing first, and opens files and accounts', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpPhone(tester, ledger);
    app.places.open(const FilesPlace());
    await tester.pumpAndSettle();
    expect(find.text('Choose files'), findsOne);
    expect(find.text('Missing'), findsOne);
    expect(find.byType(LabelledRibbon), findsWidgets);
    await tap(tester, 'Citi card •••• 7731');
    expect(app.places.current, isA<AccountsPlace>());
    app.places.back();
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.text('Needs you'), 200, scrollable: list.first);
    await tester.pumpAndSettle();
    await tap(tester, 'UOB card •••• 4417');
    expect((app.places.current as FilesPlace).fileId, isNotNull);
  });

  testPhone('the overview leads to the missing files, and the accounts to all', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final app = await pumpPhone(tester, ledger);
    final need = find.bySemanticsLabel(RegExp('Add files'));
    await Scrollable.ensureVisible(tester.element(need), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(need);
    await tester.pumpAndSettle();
    expect(app.places.current, isA<FilesPlace>());
    app.places.reset(const AccountsPlace());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Your bank files'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Your bank files');
    expect(find.text('Choose files'), findsOne);
  });

  testPhone('chosen files are added at once, their copies go, and it can be taken back', (
    tester,
  ) async {
    final ledger = empty(), files = copies(of('uob-one').take(1).toList());
    final sync = PretendedSync()..sendsFiles = true;
    final app = await pumpPhone(tester, ledger, sync: sync, pickFiles: () async => files);
    app.places.open(const FilesPlace());
    await tester.pumpAndSettle();
    await tap(tester, 'Choose files');
    await settle(tester, app);
    expect(find.textContaining(RegExp(r'^\d+ new rows in UOB\s••••\s3334$')), findsOne);
    expect(find.textContaining('none is missing'), findsOne);
    expect(find.text('It is on its way to your computer.'), findsOne);
    expect(sync.adding, 1);
    expect(File(files.paths.single).existsSync(), isFalse);
    expect(app.toasts.shown, isNull, reason: 'The page says it.');

    sync.set(() => sync.isAway = true);
    await tester.pumpAndSettle();
    expect(find.textContaining('the next time Pursefolk is open there'), findsOne);
    sync.set(() => sync.sendsFiles = false);
    await tester.pumpAndSettle();
    expect(find.text('Your computer has it too.'), findsOne);

    await tap(tester, 'Take it back');
    await settle(tester, app);
    expect(ledger.bankAccounts, isEmpty);
    expect(isOnImport(app), isFalse);
    expect(app.toasts.shown!.text, startsWith('Took back'));
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  testPhone('what it asks about the new rows is one tap away', (tester) async {
    final ledger = empty();
    final app = await pumpPhone(tester, ledger, pickFiles: () async => copies(demo.files));
    unawaited(importsOf(app).choose());
    await settle(tester, app);
    await tester.tap(find.textContaining(RegExp(r'^Review \d+ questions?$')));
    await tester.pumpAndSettle();
    expect(app.places.current, isA<ReviewPlace>());
    expect(app.places.trail.whereType<FilesPlace>(), isEmpty);
  });

  testPhone('changing one’s mind in the picker changes nothing', (tester) async {
    final app = await pumpPhone(tester, empty());
    await importsOf(app).choose();
    await tester.pumpAndSettle();
    expect(app.places.current, isA<OverviewPlace>());
    expect(app.toasts.shown, isNull);
  });

  testPhone('a file that is no statement says so', (tester) async {
    final app = await pumpPhone(tester, empty(), pickFiles: () async => copies([odd]));
    unawaited(importsOf(app).choose());
    await settle(tester, app);
    expect(find.text('This file couldn’t be read'), findsOne);
    expect(find.text('packing-list.csv'), findsOne);
    expect(find.textContaining('doesn’t look like a statement'), findsOne);
    expect(find.text('Take it back'), findsNothing);
    expect(find.text('Choose other files'), findsOne);
    await tap(tester, 'Done');
    expect(app.places.current, isA<OverviewPlace>());
  });

  final harbour = [
    for (final MapEntry(key: name, value: text) in harbourTrust(months: 2).entries)
      (name: name, bytes: utf8.encode(text)),
  ];

  testPhone('files with a new layout are added after one answer, and the next one at once', (
    tester,
  ) async {
    final ledger = empty(), app = await pumpPhone(tester, ledger);
    unawaited(app.imports.take(copies([harbour.first, mine])));
    await settle(tester, app);
    expect(find.text('Is this from Harbour Trust?'), findsOne);
    expect(find.text('3 rows in January. They add up to the balance your bank gives.'), findsOne);
    await tap(tester, 'Yes, add it');
    await settle(tester, app);
    expect(find.text('5 new rows in 2 accounts'), findsOne);
    expect(find.textContaining('from Harbour Trust is read without asking.'), findsOne);
    expect(ledger.formats, hasLength(1), reason: 'the computer needs it too');
    await tap(tester, 'Done');

    unawaited(app.imports.take(copies([harbour.last])));
    await settle(tester, app);
    expect(find.textContaining('3 new rows in Harbour Trust'), findsOne);
    await tap(tester, 'Done');
  });

  testPhone('who says no to a layout hears where else its columns can be said', (tester) async {
    final ledger = empty(), app = await pumpPhone(tester, ledger);
    unawaited(app.imports.take(copies(harbour)));
    await settle(tester, app);
    expect(find.text('Are these 2 files from Harbour Trust?'), findsOne);
    await tap(tester, 'No');
    await settle(tester, app);
    expect(find.text('None of them could be read'), findsOne);
    expect(find.textContaining('on your computer'), findsNWidgets(2));
    expect(ledger.entries, isEmpty);
    await tap(tester, 'Done');
  });

  testPhone('it asks which account a file is of, and adds to what came of the rest', (
    tester,
  ) async {
    final ledger = empty();
    final app = await pumpPhone(tester, ledger);
    app.places.open(const FilesPlace());
    unawaited(app.imports.take(copies([mine, hers])));
    await settle(tester, app);
    expect(find.text('Which account is this?'), findsOne);
    expect(find.text('hers SGD.csv'), findsOne);
    await tap(tester, 'Another account…');
    await tester.enterText(find.byType(EditableText), 'Mei');
    await tester.pumpAndSettle();
    await tap(tester, 'Add to this account');
    await settle(tester, app);
    expect(find.text('4 new rows in 2 accounts'), findsOne);
    expect(find.text('HSBC Mei'), findsOne);
    await tap(tester, 'Take it back');
    await settle(tester, app);
    expect(ledger.bankAccounts, isEmpty);
    expect(app.toasts.shown!.text, 'Everything was taken back');
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  testPhone('one that nobody wants to say the account of isn’t added', (tester) async {
    final ledger = empty();
    await give(tester, ledger, [mine]);
    final app = await pumpPhone(tester, ledger);
    app.places.open(const FilesPlace());
    Future<void> ask() async {
      unawaited(app.imports.take(copies([hers])));
      await settle(tester, app);
      expect(find.text('Which account is this?'), findsOne);
      expect(find.text('HSBC'), findsOne);
    }

    await ask();
    await tap(tester, 'Don’t add this file');
    expect((isOnImport(app), app.toasts.shown!.text), (false, 'Nothing was added'));

    await ask();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect((isOnImport(app), app.toasts.shown!.text), (false, '1 file wasn’t added'));
    expect(ledger.bankAccounts, hasLength(1));
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  testPhone('files that come while it asks wait until that is said', (tester) async {
    final ledger = empty(), later = copies(of('uob-one').take(1).toList());
    await give(tester, ledger, [mine]);
    final app = await pumpPhone(tester, ledger);
    unawaited(app.imports.take(copies([hers])));
    await settle(tester, app);
    await app.imports.take(later);
    await tester.pumpAndSettle();
    expect(find.text('Which account is this?'), findsOne);
    expect(File(later.paths.single).existsSync(), isTrue);
    await tap(tester, 'Don’t add this file');
    await settle(tester, app);
    expect(find.textContaining('new rows in UOB'), findsOne);
    expect(File(later.paths.single).existsSync(), isFalse);
  });

  testPhone('leaving it while it reads isn’t a trap, and only trouble comes back', (tester) async {
    final app = await pumpPhone(tester, empty(), pickFiles: () async => copies([odd]));
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Or add a bank file'));
    await tester.pump();
    expect(app.places.trail.map((place) => place.runtimeType), [OverviewPlace, FilesPlace]);
    app.places.back();
    await settle(tester, app);
    expect(find.text('This file couldn’t be read'), findsOne);
    await tap(tester, 'Done');
    expect(app.places.current, isA<OverviewPlace>());

    unawaited(app.imports.take(copies(of('uob-one').take(1).toList())));
    app.places.back();
    await settle(tester, app);
    expect((isOnImport(app), app.toasts.shown!.text), (false, '1 file read, with 8 new rows'));
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  testPhone('files that come while others are read are added to what came of those', (
    tester,
  ) async {
    final app = await pumpPhone(tester, empty());
    unawaited(app.imports.take(copies([odd])));
    unawaited(app.imports.take(copies(of('uob-one').take(1).toList())));
    await settle(tester, app);
    expect(find.textContaining('new rows in UOB'), findsOne);
    expect(find.text('packing-list.csv'), findsOne);
  });

  testPhone('a locked file asks for its password, and says so if that is wrong', (tester) async {
    final app = await pumpPhone(tester, empty(), size: const Size(360, 640));
    final files = [locked('cards.pdf', cards, 'kite'), locked('savings.pdf', savings, 'owl')];
    unawaited(app.imports.take(copies(files)));
    await settle(tester, app);
    expect(find.text('2 files need a password'), findsOne);
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).obscureText, isTrue);
    await tap(tester, 'Show password');
    expect(tester.widget<EditableText>(field).obscureText, isFalse);

    Future<void> type(String password) async {
      await tester.enterText(field, password);
      await tester.pump();
      await tester.tap(find.text('Open'));
      await settle(tester, app);
    }

    await type('Kite');
    expect(find.text('That password doesn’t open it.'), findsOne);
    expect(tester.widget<EditableText>(field).controller.text, 'Kite');
    await tester.enterText(field, 'Kit');
    await tester.pump();
    expect(find.text('That password doesn’t open it.'), findsNothing);

    // It opens the first, and the other is asked about again.
    await type('kite');
    expect(find.text('1 file needs a password'), findsOne);
    expect(find.text('savings.pdf'), findsOne);
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    // The buttons are over the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Open')).bottom, lessThan(640 - 260));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tap(tester, 'Don’t add this file');
    expect(find.textContaining('new rows in'), findsOne);
    await tap(tester, 'Done');
  });

  testPhone('there is room for a password in the largest text, over the keyboard', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await pumpPhone(tester, empty(), size: const Size(320, 568));
    unawaited(app.imports.take(copies([locked('cards.pdf', cards, 'kite')])));
    await settle(tester, app);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(EditableText));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText).hitTestable(), findsOne);
    await tester.enterText(find.byType(EditableText), 'kite');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await settle(tester, app);
    expect(find.textContaining('new rows in'), findsOne);
  });

  testPhone('a file that is left out while its password is tried isn’t added', (tester) async {
    final ledger = empty(), app = await pumpPhone(tester, ledger);
    unawaited(app.imports.take(copies([locked('cards.pdf', cards, 'kite')])));
    await settle(tester, app);
    final imports = importsOf(app), said = imports.toSay! as PasswordToSay;
    final opened = imports.sayPassword(said, 'kite');
    imports.leaveOut(said);
    expect(await tester.runAsync(() => opened), isTrue);
    await settle(tester, app);
    expect((isOnImport(app), ledger.changes.length), (false, 0));
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  testPhone('leaving a locked file out leaves nothing behind', (tester) async {
    final ledger = empty(), app = await pumpPhone(tester, ledger);
    unawaited(app.imports.take(copies([locked('cards.pdf', cards, 'kite')])));
    await settle(tester, app);
    await tap(tester, 'Don’t add this file');
    expect((isOnImport(app), app.toasts.shown!.text), (false, 'Nothing was added'));
    expect(ledger.changes.length, 0);
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  /// Until the link holds back another change.
  Future<void> untilSent(WidgetTester tester, SlowLink link, int count) async {
    for (var i = 0; i < 300 && link.sent.length < count; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(link.sent, hasLength(count));
    // The page comes in.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testPhone('an import can be cancelled until it is saved, and goes back', (tester) async {
    final ledger = empty(), link = SlowLink(LedgerDesk(ledger));
    final app = await pumpPhone(tester, ledger, link: link);
    app.places.open(const FilesPlace());
    final files = copies(of('uob-one').take(1).toList());
    unawaited(app.imports.take(files));
    await untilSent(tester, link, 1);
    expect(find.text('Reading the file…'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('Cancel'), findsNothing, reason: 'it was heard');
    link.release();
    await settle(tester, app);
    expect(isOnImport(app), isFalse);
    expect(app.places.current, isA<FilesPlace>(), reason: 'it was there before');
    expect(app.toasts.shown!.text, 'Nothing was added');
    expect(File(files.paths.single).existsSync(), isFalse);
    expect(ledger.changes.length, 0);

    unawaited(app.imports.take(copies(of('uob-one').take(1).toList())));
    await untilSent(tester, link, 2);
    expect(find.text('Cancel'), findsOne);
    link.release();
    await untilSent(tester, link, 3);
    expect(link.sent.last, isA<SaveFiles>());
    expect(find.text('Cancel'), findsNothing);
    link.release();
    await settle(tester, app);
    expect(find.textContaining('new rows in UOB'), findsOne);
  });

  testPhone('cancelling leaves what came of the import before, and files that wait', (
    tester,
  ) async {
    final ledger = empty(), link = SlowLink(LedgerDesk(ledger));
    final app = await pumpPhone(tester, ledger, link: link);
    unawaited(app.imports.take(copies([odd])));
    await untilSent(tester, link, 1);
    link.release();
    await untilSent(tester, link, 2);
    link.release();
    await settle(tester, app);
    expect(find.text('packing-list.csv'), findsOne);

    // From its page, others are chosen.
    unawaited(app.imports.take(copies(of('dbs').take(1).toList())));
    await untilSent(tester, link, 3);
    await tester.tap(find.text('Cancel'));
    link.release();
    await settle(tester, app);
    expect(isOnImport(app), isTrue);
    expect(find.text('packing-list.csv'), findsOne);
    expect(app.toasts.shown!.text, 'Nothing was added');

    unawaited(app.imports.take(copies(of('dbs').take(1).toList())));
    await untilSent(tester, link, 4);
    final later = copies(of('uob-one').take(1).toList());
    await app.imports.take(later);
    await tester.tap(find.text('Cancel'));
    link.release();
    await untilSent(tester, link, 5);
    link.release();
    await untilSent(tester, link, 6);
    link.release();
    await settle(tester, app);
    expect(find.textContaining('new rows in UOB'), findsOne);
    expect(find.text('packing-list.csv'), findsOne);
    expect(File(later.paths.single).existsSync(), isFalse);
    expect(ledger.bankAccounts, hasLength(1));
  });

  testPhone('cancelling after a password asks for it again', (tester) async {
    final ledger = empty(), link = SlowLink(LedgerDesk(ledger));
    final app = await pumpPhone(tester, ledger, link: link);
    unawaited(app.imports.take(copies([locked('cards.pdf', cards, 'kite')])));
    await untilSent(tester, link, 1);
    link.release();
    await untilSent(tester, link, 2);
    link.release();
    await settle(tester, app);
    final said = importsOf(app).toSay;
    await tester.enterText(find.byType(EditableText), 'kite');
    await tester.pump();
    await tester.tap(find.text('Open'));
    await untilSent(tester, link, 3);
    await tester.tap(find.text('Cancel'));
    link.release();
    await settle(tester, app);
    expect(isOnImport(app), isTrue);
    expect(importsOf(app).toSay, same(said));
    expect(find.text('1 file needs a password'), findsOne);
    expect(app.toasts.shown!.text, 'Nothing was added');
    expect(ledger.changes.length, 0);
    app.toasts.dismiss();
    await tester.pumpAndSettle();
  });

  testPhone('a double tap doesn’t answer the next question too', (tester) async {
    final ledger = empty();
    await give(tester, ledger, [mine]);
    final other = (name: 'theirs USD.csv', bytes: hers.bytes);
    final app = await pumpPhone(tester, ledger);
    unawaited(app.imports.take(copies([hers, other])));
    await settle(tester, app);
    final asked = importsOf(app).toSay;
    final no = find.textContaining('Don’t add');
    await tester.tap(no);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(no);
    await tester.pumpAndSettle();
    expect(importsOf(app).toSay, isNotNull);
    expect(importsOf(app).toSay, isNot(asked));
  });

  testPhone('it doesn’t say that files go to a Mac that took the phone off its list', (
    tester,
  ) async {
    final sync = PretendedSync()..sendsFiles = true;
    final app = await pumpPhone(tester, empty(), sync: sync);
    unawaited(app.imports.take(copies(of('uob-one').take(1).toList())));
    await settle(tester, app);
    expect(find.textContaining('your computer'), findsOne);
    sync.set(() => sync.isRemoved = true);
    await tester.pumpAndSettle();
    expect(find.textContaining('your computer'), findsNothing);
  });

  group('with several ledgers', () {
    /// One ledger has UOB, and the one on screen has DBS.
    Future<(App, LedgersInMemory)> open(WidgetTester tester, List<DemoFile> files) async {
      final acme = empty(), family = empty();
      await give(tester, acme, of('uob-one').take(1).toList());
      await give(tester, family, of('dbs').take(1).toList());
      final ledgers = LedgersInMemory({'b': acme});
      final app = await pumpPhone(
        tester,
        family,
        phones: ledgers,
        pickFiles: () async => copies(files),
      );
      unawaited(importsOf(app).choose());
      await settle(tester, app);
      return (app, ledgers);
    }

    testPhone('a file goes to the one that has its account, and the page says so', (tester) async {
      final (app, ledgers) = await open(tester, [of('uob-one')[1]]);
      expect(find.text('Added to Acme'), findsOne);
      expect(find.textContaining('new rows in UOB'), findsOne);
      expect(ledgers.others['b']!.changes.all('file'), hasLength(2));
      await tap(tester, 'Open Acme');
      expect(ledgers.switched, ['b']);
      await tap(tester, 'Take it back');
      expect(ledgers.takenBack, ['b']);
      app.toasts.dismiss();
      await tester.pumpAndSettle();
    });

    testPhone('locked files that aren’t added don’t take others with them', (tester) async {
      final locks = [locked('cards.pdf', cards, 'kite'), locked('savings.pdf', savings, 'owl')];
      final (app, ledgers) = await open(tester, locks);
      Future<void> type(String password) async {
        await tester.enterText(find.byType(EditableText), password);
        await tester.pump();
        await tester.tap(find.text('Open'));
        await settle(tester, app);
      }

      await type('kite');
      expect(find.text('Which ledger is this for?'), findsOne);
      while (find.text('Which ledger is this for?').evaluate().isNotEmpty) {
        await tap(tester, 'Don’t add this file');
        await settle(tester, app);
      }
      expect(find.text('1 file needs a password'), findsOne);
      expect(find.text('savings.pdf'), findsOne);
      await type('owl');
      expect(find.text('Which ledger is this for?'), findsOne);

      // Leaving the page ends all of it, and the next files are taken.
      app.places.back();
      await settle(tester, app);
      expect((isOnImport(app), importsOf(app).toSay), (false, null));
      unawaited(app.imports.take(copies([of('uob-one')[1]])));
      await settle(tester, app);
      expect(find.text('Added to Acme'), findsOne);
      expect(ledgers.others['b']!.changes.all('file'), hasLength(2));
      app.toasts.dismiss();
      await tester.pumpAndSettle();
    });

    testPhone('a password that another ledger has isn’t asked for', (tester) async {
      final acme = empty(), family = empty();
      await tester.runAsync(() async {
        final desk = LedgerDesk(acme);
        final path = copies([locked('cards.pdf', cards, 'kite')]).paths.single;
        final read = await desk.change(ReadFiles([path]));
        await desk.change(SaveFiles(await desk.change(ReadFiles.unlocking(read.locked, 'kite'))));
      });
      await give(tester, family, of('dbs').take(1).toList());
      final app = await pumpPhone(tester, family, phones: LedgersInMemory({'b': acme}));
      final (:name, :bytes) = locked('cards.pdf', cards, 'kite');
      final next = (name: name, bytes: Uint8List.fromList([...bytes, 0x0a]));
      unawaited(app.imports.take(copies([next])));
      await settle(tester, app);
      expect(find.text('Added to Acme'), findsOne);
      app.toasts.dismiss();
      await tester.pumpAndSettle();
    });

    testPhone('it asks for one that none has, once for each account', (tester) async {
      final (app, ledgers) = await open(tester, [of('uob-one')[1], ...of('ocbc').take(1)]);
      expect(find.text('Which ledger is this for?'), findsOne);
      expect(find.text('Family'), findsOne);
      await tap(tester, 'Acme');
      await settle(tester, app);
      expect(find.text('Added to Acme'), findsOne);
      expect(ledgers.others['b']!.changes.all('file'), hasLength(3));
    });

    testPhone('what couldn’t be read doesn’t hide what was added elsewhere', (tester) async {
      await open(tester, [of('uob-one')[1], odd]);
      expect(find.text('Added to Acme'), findsOne);
      expect(find.text('packing-list.csv'), findsOne);
      expect(find.textContaining('Nothing was added'), findsNothing);
    });

    testPhone('refusing all of it adds nothing', (tester) async {
      final (app, ledgers) = await open(tester, of('ocbc').take(1).toList());
      await tap(tester, 'Don’t add this file');
      await settle(tester, app);
      expect((isOnImport(app), app.toasts.shown!.text), (false, 'Nothing was added'));
      expect(ledgers.others['b']!.changes.all('file'), hasLength(1));
      app.toasts.dismiss();
      await tester.pumpAndSettle();
    });
  });

  for (final size in [phoneSize, smallPhone]) {
    testPhone('everything fits in large text, ${size.width.round()} wide', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await pumpPhone(tester, empty(), size: size);
      app.places.open(const FilesPlace());
      await tester.pumpAndSettle();
      unawaited(app.imports.take(copies([mine, hers, odd])));
      await settle(tester, app);
      expect(find.text('Which account is this?'), findsOne);
      await tap(tester, 'HSBC');
      await settle(tester, app);
      expect(find.text('Done'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testPhone('a new layout fits in large text, ${size.width.round()} wide', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final safety = Safety.passing();
      final app = await pumpPhone(tester, empty(), size: size, safety: safety);
      final card = (name: 'lantern-card.csv', bytes: utf8.encode(lanternCard));
      unawaited(app.imports.take(copies([...harbour, card])));
      await settle(tester, app);
      expect(tester.takeException(), isNull);
      await tap(tester, 'Yes, add both');
      await settle(tester, app);
      expect(find.text('Is this from Lantern?'), findsOne);
      expect(tester.takeException(), isNull);
      safety.hidesAmounts = true;
      await settle(tester, app);
      expect(find.textContaining('S\$120.00'), findsNothing);
      final link = find.descendant(of: find.byType(AmountsLink), matching: find.byType(Pressable));
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      expect(tester.getSize(link).height, greaterThanOrEqualTo(44));
      await tester.tap(link);
      await settle(tester, app);
      expect(find.textContaining('S\$120.00'), findsOne);
      expect(tester.takeException(), isNull);
      await tap(tester, 'Choose');
      await tester.pumpAndSettle();
      await tap(tester, 'Yes, I spent it');
      await tester.pumpAndSettle();
      await tap(tester, 'Yes, add it');
      await settle(tester, app);
      expect(find.text('9 new rows in 2 accounts'), findsOne);
      expect(tester.takeException(), isNull);
    });
  }
}
