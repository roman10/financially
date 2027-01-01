import 'dart:async';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paired_store/paired_store.dart' show SecretStore;
import 'package:pursefolk/src/devices/desktop_host.dart';
import 'package:pursefolk/src/files/take_files.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledger_mark.dart';
import 'package:pursefolk/src/ledger/ledger_switcher.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/safety/device_check.dart';
import 'package:pursefolk/src/shell/drop_area.dart';
import 'package:pursefolk/src/shell/ledger_menu.dart';
import 'package:pursefolk/src/shell/sections.dart';
import 'package:pursefolk/src/shell/start.dart';
import 'package:pursefolk/src/shell/window_frame.dart';

import '../../packages/importer/test/pdf_test.dart' show cards;
import 'files_support.dart' show locked;
import 'sharing_support.dart';
import 'support.dart';

/// The whole app, with real ledgers in isolates of their own.
void main() {
  late Directory dir;
  late Map<String, String> kept;
  late Ledgers ledgers;

  /// Ids of those that wait for what a phone has.
  late Set<String> waiting;
  Ledgers make({bool areShared = true}) => Ledgers(
    firstPath: '${dir.path}/ledger.fin',
    othersFolder: '${dir.path}/ledgers',
    list: _Item(kept, 'list'),
    keysOf: (id) => _Item(kept, id),
    formats: '${dir.path}/formats',
    secretsOf: areShared ? (id) => _Shared(isAwaiting: waiting.contains(id)) : null,
  );
  setUp(() {
    dir = Directory.systemTemp.createTempSync('several_test');
    kept = {};
    waiting = {};
    ledgers = make();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> until(WidgetTester tester, bool Function() isDone) async {
    // Twice in a row, because what was just chosen is on screen only a frame later.
    for (var i = 0, times = 0; i < 1000 && times < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
      times = isDone() ? times + 1 : 0;
    }
    expect(isDone(), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
  }

  App app(WidgetTester tester) => App.of(tester.element(find.byType(WindowFrame)));

  /// Whether the ledger called [name] is on screen.
  bool isOpen(WidgetTester tester, String name) =>
      find.byType(DropArea).evaluate().isNotEmpty && app(tester).switcher!.current.name == name;

  Future<Set<String?>> payees(WidgetTester tester) async =>
      (await tester.runAsync(() => app(tester).ledger.ask(const Payees())))!;

  Future<void> fill(String id, String payee) async {
    final link = (await (await ledgers.openerOf(id)).open())!;
    await link.change(Spend(payee));
    await link.close();
  }

  Future<void> start(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    DesktopHost? host,
    Safety? safety,
  }) async {
    await setUpView(
      tester,
      size: const Size(Sizes.leastWidth, Sizes.leastHeight),
      brightness: brightness,
    );
    await tester.pumpWidget(
      Pursefolk(
        key: UniqueKey(),
        safety: safety,
        home: Start.several(() async => ledgers, host: (_) => host),
      ),
    );
    await until(tester, () => find.byType(DropArea).evaluate().isNotEmpty);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    });
  }

  /// Family with Owl in it, and Acme with Heron.
  Future<NamedLedger> two(WidgetTester tester) async => (await tester.runAsync(() async {
    final acme = await ledgers.add('Acme', LedgerKind.company, also: {NamedLedger.first: 'Family'});
    await fill(NamedLedger.first, 'Owl');
    await fill(acme.id, 'Heron');
    return acme;
  }))!;

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder menu() => find.byType(LedgerMenu);
  Future<void> choose(WidgetTester tester, String item) async {
    await tap(tester, menu());
    expect(strays(tester), isEmpty);
    await tap(tester, find.widgetWithText(MenuItemButton, item));
  }

  testApp('with one ledger nothing speaks of others, until File, New Ledger', (tester) async {
    await tester.runAsync(() => fill(NamedLedger.first, 'Owl'));
    await start(tester);
    expect(menu(), findsNothing);
    expect(menus(tester)['New Entry']!.act, isNotNull);

    menus(tester)['New Ledger…']!.act!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(menus(tester)['New Entry']!.act, isNull, reason: 'A sheet lies over it.');
    final create = find.text('Create');
    await tap(tester, create);
    expect(create, findsOne, reason: 'It has no name yet.');

    final [name, first] = tester.widgetList<Input>(find.byType(Input)).toList();
    expect(first.label, contains('ledger you have now'));
    await tester.enterText(find.byWidget(name), 'Acme');
    await tester.enterText(find.byType(Input).last, 'acme');
    await tester.pump();
    await tap(tester, create);
    await until(tester, () => find.textContaining('Two ledgers can’t').evaluate().isNotEmpty);
    await tester.enterText(find.byType(Input).last, 'Family');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => isOpen(tester, 'Acme'));
    expect(find.text('Drop Acme’s statements here'), findsOne);
    expect(await payees(tester), isEmpty);

    await choose(tester, 'Family');
    await until(tester, () => isOpen(tester, 'Family'));
    expect(await payees(tester), {'Owl'});
  });

  testApp('it comes back to where the person was, with the keyboard too', (tester) async {
    await two(tester);
    await start(tester);
    await pressCommand(tester, LogicalKeyboardKey.digit6);
    expect(app(tester).places.section, Section.transactions);

    Future<void> press(LogicalKeyboardKey digit) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyDownEvent(commandKey);
      await tester.sendKeyEvent(digit);
      await tester.sendKeyUpEvent(commandKey);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
      await tester.pump();
    }

    await press(LogicalKeyboardKey.digit2);
    expect(find.byType(WindowFrame), findsNothing);
    expect(find.text('Acme'), findsOne, reason: 'The sidebar is there meanwhile.');
    expect(find.text('Transactions'), findsOne);
    // The one at the bottom of Acme's comes once it is open.
    List<Rect> rows() => [
      for (final group in const Sections.company().groups)
        for (final section in group) tester.getRect(sidebarRow(section)),
    ];
    final before = rows();
    await until(tester, () => isOpen(tester, 'Acme'));
    expect(rows(), before, reason: 'No row jumps.');
    expect(app(tester).places.section, Section.overview);
    expect(await payees(tester), {'Heron'});
    await press(LogicalKeyboardKey.digit1);
    await until(tester, () => isOpen(tester, 'Family'));
    expect(app(tester).places.section, Section.transactions);
    // The next start opens the one that was open last.
    expect((await tester.runAsync(ledgers.read))!.current.name, 'Family');
  });

  testApp('whoever changes their mind gets the last one they chose', (tester) async {
    final acme = await two(tester);
    await start(tester);
    final switcher = app(tester).switcher!, family = switcher.current;
    for (final ledger in [acme, family, acme, family, acme]) {
      switcher.open(ledger);
      await tester.pump();
    }
    await until(tester, () => isOpen(tester, 'Acme'));
    expect(await payees(tester), {'Heron'});
  });

  testApp('what was just changed is saved before another one opens', (tester) async {
    final acme = await two(tester);
    await start(tester);
    final switcher = app(tester).switcher!, family = switcher.current;
    unawaited(app(tester).ledger.change(const Spend('Late')));
    switcher.open(acme);
    await until(tester, () => isOpen(tester, 'Acme'));
    switcher.open(family);
    await until(tester, () => isOpen(tester, 'Family'));
    expect(await payees(tester), {'Owl', 'Late'});
  });

  testApp('that a new one can’t go to a phone is still said once it is open', (tester) async {
    ledgers = make(areShared: false);
    await two(tester);
    await start(tester, host: PretendedMac()..promises = false);
    final before = app(tester).toasts;
    await app(tester).switcher!.create('Nori', LedgerKind.company, phones: {'a'});
    await until(tester, () => isOpen(tester, 'Nori'));
    expect(app(tester).toasts, isNot(same(before)));
    expect(app(tester).toasts.shown?.stays, isTrue);
    expect(find.textContaining('choose it for the phone in Devices'), findsOne);
  });

  group('while files are imported', () {
    /// Begins an import that is still running when this is done.
    Future<void> import(WidgetTester tester, List<String> paths) async {
      unawaited(app(tester).imports.take(TakenFiles(paths)));
      await tester.pump();
      expect(app(tester).switcher!.isImporting, isTrue);
    }

    /// Of an account that Family has already.
    Future<String> bankFile(WidgetTester tester) async {
      final [first, ..., bill] = [
        ...Demo(months: 3).files.where((file) => file.name.endsWith('.pdf')),
      ];
      final before = File('${dir.path}/${first.name}')..writeAsBytesSync(first.bytes);
      await tester.runAsync(() => app(tester).ledger.change(ImportFiles([before.path])));
      app(tester).toasts.dismiss();
      return (File('${dir.path}/${bill.name.split('/').last}')..writeAsBytesSync(bill.bytes)).path;
    }

    testApp('it asks, and opens the other one when that is done', (tester) async {
      await two(tester);
      await start(tester);
      final file = await bankFile(tester);
      await import(tester, [file]);
      await choose(tester, 'Acme');
      // The import can be done by now.
      if (find.text('Switch when it’s done').evaluate().isNotEmpty) {
        expect(find.text('Family is still importing'), findsOne);
        await tap(tester, find.text('Switch when it’s done'));
      }
      await until(tester, () => isOpen(tester, 'Acme'));
      await choose(tester, 'Family');
      await until(tester, () => isOpen(tester, 'Family'));
      final files = await tester.runAsync(() => app(tester).ledger.ask(const FilesQuery()));
      expect(files, hasLength(2));
    });

    testApp('it says what came of it over there', (tester) async {
      final acme = await two(tester);
      await start(tester);
      final file = await bankFile(tester), switcher = app(tester).switcher!;
      await import(tester, [file]);
      switcher.open(acme);
      expect((switcher.current.name, switcher.next?.name), ('Family', 'Acme'));
      await tester.pump();
      expect(find.text('Acme opens when this import is done'), findsOne);
      await until(tester, () => isOpen(tester, 'Acme'));
      expect(app(tester).toasts.shown?.text, startsWith('Family: 1 file read'));
      expect(app(tester).toasts.shown?.actions, isEmpty);
    });

    testApp('it stays if the import needs the person', (tester) async {
      final acme = await two(tester);
      await start(tester);
      final odd = File('${dir.path}/odd.csv')..writeAsStringSync('a,b\n1,2\n');
      final bill = File('${dir.path}/cards.pdf')
        ..writeAsBytesSync(locked('cards.pdf', cards, 'kite').bytes);
      final switcher = app(tester).switcher!;
      for (final file in [odd, bill]) {
        await import(tester, [file.path]);
        switcher.open(acme);
        await until(tester, () => !switcher.isImporting);
        expect((switcher.current.name, switcher.next), ('Family', null));
        expect(app(tester).toasts.shown?.text, contains('Acme isn’t open yet'));
      }
    });

    group('one that is made for a phone', () {
      late PretendedMac mac;
      setUp(() {
        mac = PretendedMac();
        // The phones are pretended, so nothing is really shared.
        ledgers = make(areShared: false);
      });

      Future<LedgerSwitcher> create(WidgetTester tester, List<String> files) async {
        final switcher = app(tester).switcher!;
        await import(tester, files);
        await switcher.create('Nori', LedgerKind.company, phones: {'a'});
        expect((switcher.current.name, switcher.next?.name), ('Family', 'Nori'));
        expect(app(tester).toasts.shown?.text, 'Nori opens when this import is done');
        return switcher;
      }

      testApp('is promised to it at once', (tester) async {
        await two(tester);
        await start(tester, host: mac);
        final switcher = await create(tester, [await bankFile(tester)]);
        expect(mac.asked, {
          switcher.next!.id: {'a'},
        });
        await until(tester, () => isOpen(tester, 'Nori'));
        expect(app(tester).toasts.shown?.text, startsWith('Family: 1 file read'));
        expect(app(tester).toasts.shown?.stays, isFalse);
      });

      testApp('says that it can’t be promised with what came of the import', (tester) async {
        mac.promises = false;
        await two(tester);
        await start(tester, host: mac);
        await create(tester, [await bankFile(tester)]);
        await until(tester, () => isOpen(tester, 'Nori'));
        final said = app(tester).toasts.shown!;
        expect(said.text, startsWith('Family: 1 file read'));
        expect(said.text, contains('. Nori is made, but it won’t go to your phone'));
        expect(said.stays, isTrue);
      });

      testApp('says so later if the import needs the person first', (tester) async {
        mac.promises = false;
        await two(tester);
        await start(tester, host: mac);
        final file = File('${dir.path}/odd.csv')..writeAsStringSync('a,b\n1,2\n');
        final switcher = await create(tester, [file.path]);
        await until(tester, () => !switcher.isImporting);
        expect(app(tester).toasts.shown?.text, contains('Nori isn’t open yet'));
        switcher.open(switcher.ledgers.last);
        await until(tester, () => isOpen(tester, 'Nori'));
        expect(app(tester).toasts.shown?.text, startsWith('Nori is made, but it won’t go'));
      });
    });

    testApp('nothing can be removed', (tester) async {
      final acme = await two(tester);
      await start(tester);
      final file = await bankFile(tester), switcher = app(tester).switcher!;
      await import(tester, [file]);
      await expectLater(switcher.remove(acme), throwsA(isA<LedgerTrouble>()));
      await until(tester, () => !switcher.isImporting);
    });
  });

  group('files go to the ledger they belong to', () {
    final demo = Demo(months: 3);
    String write(DemoFile file, {String folder = 'files'}) =>
        (File('${dir.path}/$folder/${file.name}')
              ..createSync(recursive: true)
              ..writeAsBytesSync(file.bytes))
            .path;

    /// Those of one account, oldest first.
    List<DemoFile> of(String name) => [
      ...demo.files.where((file) => file.name.toLowerCase().contains(name)),
    ];
    Future<void> give(String id, List<String> paths) async {
      final link = (await (await ledgers.openerOf(id)).open())!;
      await link.change(ImportFiles(paths));
      await link.close();
    }

    Future<int> count(WidgetTester tester) async =>
        (await tester.runAsync(() => app(tester).ledger.ask(const FilesQuery())))!.length;
    Finder title(String text) => find.textContaining(text);
    Future<void> take(WidgetTester tester, List<String> paths) async {
      unawaited(app(tester).imports.take(TakenFiles(paths)));
      await tester.pump();
      await until(
        tester,
        () => app(tester).imports.progress == null || app(tester).switcher!.isSheetOpen,
      );
    }

    /// Family has OCBC, and Acme has UOB.
    Future<NamedLedger> filled(WidgetTester tester) async => (await tester.runAsync(() async {
      final acme = await ledgers.add(
        'Acme',
        LedgerKind.company,
        also: {NamedLedger.first: 'Family'},
      );
      await give(NamedLedger.first, [write(of('360').first)]);
      await give(acme.id, [write(of('uob-visa').first)]);
      return acme;
    }))!;

    testApp('nothing is asked about an account that is here', (tester) async {
      await filled(tester);
      await start(tester);
      await take(tester, [write(of('360')[1])]);
      expect(app(tester).imports.question, isNull);
      expect(await count(tester), 2);
    });

    testApp('one of another ledger goes there, and can be taken back', (tester) async {
      await filled(tester);
      await start(tester);
      await pressCommand(tester, LogicalKeyboardKey.digit6);
      await take(tester, [write(of('uob-visa')[1])]);
      expect(title('This looks like Acme’s'), findsOne);
      expect(title('You’re in Family.'), findsOne);
      await tap(tester, find.text('Add to Acme'));
      await until(tester, () => app(tester).toasts.shown != null);
      expect(app(tester).toasts.shown!.text, startsWith('Acme: 1 file read, with '));
      expect(app(tester).places.section, Section.transactions, reason: 'As if nothing happened.');
      expect(await count(tester), 1);
      await tap(tester, find.text('Undo'));
      await until(tester, () => title('Taken back from Acme').evaluate().isNotEmpty);
      await choose(tester, 'Acme');
      await until(tester, () => isOpen(tester, 'Acme'));
      expect(await count(tester), 1);
    });

    testApp('one that needs a password goes there too, and leaves nothing behind', (tester) async {
      await filled(tester);
      await start(tester);
      app(tester).places.show(Section.transactions);
      await tester.pump();
      await take(tester, [write(locked('cards.pdf', cards, 'kite'))]);
      Future<void> type() async {
        await tester.enterText(find.byType(EditableText), 'kite');
        await tester.pump();
        await tap(tester, find.text('Open'));
        await until(tester, () => app(tester).imports.question != null);
      }

      // The import is over, but its page first asks the ledger which accounts were in the files.
      await until(tester, () => title('1 file needs a password').evaluate().isNotEmpty);
      await type();
      await tap(tester, find.widgetWithText(Pressable, 'Acme').last);
      await until(tester, () => app(tester).imports.progress == null);
      expect(app(tester).toasts.shown!.text, startsWith('Acme: 1 file read'));
      expect(app(tester).places.section, Section.transactions);
      expect(app(tester).imports.ended!.isSettled, isTrue);
      expect(await count(tester), 1);
    });

    testApp('it can be added here anyway, or not at all', (tester) async {
      await filled(tester);
      await start(tester);
      final file = write(of('uob-visa')[1]);
      await take(tester, [file]);
      await tap(tester, find.text('Don’t add it'));
      await until(tester, () => app(tester).toasts.shown != null);
      expect(app(tester).toasts.shown!.text, 'Nothing was added');
      expect(await count(tester), 1);
      await take(tester, [file]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await until(tester, () => app(tester).imports.progress == null);
      expect(await count(tester), 1);
      await take(tester, [file]);
      await tap(tester, find.text('Add to Family anyway'));
      await until(tester, () => app(tester).imports.progress == null);
      expect(await count(tester), 2);
    });

    testApp('a new account is asked about once, with one click', (tester) async {
      final acme = await filled(tester);
      await start(tester);
      final [first, second, ...] = of('dbs-sgd');
      await take(tester, [write(first)]);
      expect(title('Which ledger is this account for?'), findsOne);
      final pick = find.widgetWithText(Pressable, 'Acme');
      await tap(tester, pick.last);
      await until(tester, () => app(tester).toasts.shown != null);
      expect(await count(tester), 1);
      await tap(tester, find.text('Open Acme'));
      await until(tester, () => isOpen(tester, 'Acme'));
      expect(await count(tester), 2);
      await take(tester, [write(second)]);
      expect(app(tester).imports.question, isNull);
      expect(app(tester).switcher!.current.id, acme.id);
      expect(await count(tester), 3);
    });

    testApp('an empty ledger takes a new account without a question', (tester) async {
      final acme = (await tester.runAsync(() async {
        await give(NamedLedger.first, [write(of('360').first)]);
        final acme = await ledgers.add(
          'Acme',
          LedgerKind.company,
          also: {NamedLedger.first: 'Family'},
        );
        await ledgers.setCurrent(acme.id);
        return acme;
      }))!;
      await start(tester);
      expect(app(tester).switcher!.current.id, acme.id);
      await take(tester, [write(of('uob-visa').first)]);
      expect(app(tester).imports.question, isNull);
      expect(await count(tester), 1);
      // But not one that is Family's.
      await take(tester, [write(of('360')[1])]);
      expect(title('This looks like Family’s'), findsOne);
      await tap(tester, find.text('Don’t add it'));
    });

    testApp('a mixed folder is sorted', (tester) async {
      await filled(tester);
      await start(tester);
      for (final file in [of('360')[1], of('uob-visa')[1], of('dbs-sgd').first]) {
        write(file, folder: 'mixed');
      }
      File('${dir.path}/mixed/odd.csv').writeAsStringSync('a,b\n1,2\n');
      await take(tester, ['${dir.path}/mixed']);
      expect(title('3 files for your ledgers'), findsOne);
      expect(title('Say where the new one goes'), findsOne);
      await tap(tester, find.text('Add all'));
      expect(app(tester).imports.question, isNotNull, reason: 'The new one has no ledger yet.');
      await tap(tester, find.bySemanticsLabel(RegExp('^Acme, for DBS')).first);
      await tap(tester, find.text('Add all'));
      await until(tester, () => app(tester).toasts.shown != null);
      expect(app(tester).toasts.shown!.text, startsWith('Acme: 2 files read, with '));
      expect(await count(tester), 2);
      // It is said that it couldn’t be read, once the list of files has come.
      await until(tester, () => title('odd.csv').evaluate().isNotEmpty);
      await choose(tester, 'Acme');
      await until(tester, () => isOpen(tester, 'Acme'));
      expect(await count(tester), 3);
    });

    testApp('the first files of a ledger still offer its recovery key', (tester) async {
      await tester.runAsync(() async {
        await ledgers.add('Acme', LedgerKind.company, also: {NamedLedger.first: 'Family'});
        await give(NamedLedger.first, [write(of('360').first)]);
      });
      await start(tester);
      await take(tester, [write(of('uob-visa').first)]);
      await tap(tester, find.widgetWithText(Pressable, 'Acme').last);
      await until(tester, () => app(tester).toasts.shown != null);
      await tap(tester, find.text('Open Acme'));
      await until(tester, () => find.text('Save recovery key…').evaluate().isNotEmpty);
    });

    testApp('one that can’t be opened is no choice, and it says so', (tester) async {
      final acme = await filled(tester);
      kept.remove(acme.id);
      await start(tester);
      await take(tester, [write(of('uob-visa')[1])]);
      expect(title('Acme can’t be opened now'), findsOne);
      expect(find.widgetWithText(Pressable, 'Family'), findsWidgets);
      expect(find.bySemanticsLabel('Add to Acme'), findsNothing);
      await tap(tester, find.text('Cancel'));
    });

    testApp('one that waits for a phone gets nothing', (tester) async {
      final acme = await filled(tester);
      await start(tester);
      waiting.add(acme.id);
      await take(tester, [write(of('uob-visa')[1])]);
      expect(find.bySemanticsLabel('Add to Acme'), findsNothing);
      await tap(tester, find.text('Cancel'));
    });

    testApp('switching meanwhile waits for the answer', (tester) async {
      final acme = await filled(tester);
      await start(tester);
      final switcher = app(tester).switcher!;
      unawaited(app(tester).imports.take(TakenFiles([write(of('uob-visa')[1])])));
      switcher.open(acme);
      await until(tester, () => switcher.isSheetOpen);
      expect((switcher.current.name, switcher.next?.name), ('Family', 'Acme'));
      await tap(tester, find.text('Add to Acme'));
      await until(tester, () => isOpen(tester, 'Acme'));
      expect(app(tester).toasts.shown!.text, startsWith('Acme: 1 file read'));
      expect(await count(tester), 2);
    });
  });

  testApp('ledgers are named, removed and put back', (tester) async {
    await two(tester);
    await start(tester);
    await choose(tester, 'Manage ledgers…');
    await tester.enterText(find.byType(Input).last, 'Acme Pte Ltd');
    await tap(tester, find.text('Remove…').last);
    await until(tester, () => find.text('Remove Acme Pte Ltd?').evaluate().isNotEmpty);
    final remove = find.text('Remove Acme Pte Ltd');
    await tap(tester, remove);
    expect(app(tester).switcher!.ledgers, hasLength(2), reason: 'The name isn’t typed yet.');

    final saved = '${dir.path}/saved.beancount';
    FileSelectorPlatform.instance = _Saves(saved);
    await tap(tester, find.textContaining('Save its entries'));
    await until(tester, () => find.textContaining('are saved').evaluate().isNotEmpty);
    expect(File(saved).readAsStringSync(), contains('Heron'));

    await tester.enterText(find.byType(Input), 'acme pte ltd');
    await tester.pump();
    await tap(tester, remove);
    await until(tester, () => menu().evaluate().isEmpty);
    expect(find.textContaining('Acme Pte Ltd is removed'), findsOne);

    menus(tester)['Manage Ledgers…']!.act!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove…'), findsNothing);
    await tap(tester, find.text('Put back'));
    await until(tester, () => find.text('Remove…').evaluate().length == 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Your ledgers'), findsNothing);
    await choose(tester, 'Acme Pte Ltd');
    await until(tester, () => isOpen(tester, 'Acme Pte Ltd'));
    expect(await payees(tester), {'Heron'});
  });

  testApp('the categories follow the kind, also once it changes', (tester) async {
    Future<bool> hasSales() async =>
        (await tester.runAsync(() => app(tester).ledger.ask(const ReviewQuery(null))))!
            .purposes
            .income
            .any((purpose) => purpose.name == 'Sales');
    final acme = await two(tester);
    await start(tester);
    expect(await hasSales(), isFalse);
    final switcher = app(tester).switcher!..open(acme);
    await until(tester, () => isOpen(tester, 'Acme'));
    expect(await hasSales(), isTrue);
    await tester.runAsync(() => switcher.edit({acme.id: ('Acme', LedgerKind.household)}));
    await tester.pump();
    expect(await hasSales(), isFalse);
  });

  testApp('removing the open one opens another', (tester) async {
    final acme = await two(tester);
    await tester.runAsync(() => ledgers.setCurrent(acme.id));
    await start(tester);
    expect(isOpen(tester, 'Acme'), isTrue);
    unawaited(app(tester).switcher!.remove(acme));
    await until(tester, () => isOpen(tester, 'Family'));
    await until(tester, () => app(tester).toasts.shown != null);
    expect(app(tester).toasts.shown!.text, contains('Acme is removed'));
    expect(await payees(tester), {'Owl'});
  });

  testApp('one that needs its recovery key doesn’t shut the others out', (tester) async {
    final acme = await two(tester);
    final key = kept.remove(acme.id)!;
    await start(tester);
    await choose(tester, 'Acme');
    await until(tester, () => find.text('Acme needs its recovery key').evaluate().isNotEmpty);
    await choose(tester, 'Family');
    await until(tester, () => isOpen(tester, 'Family'));

    await choose(tester, 'Acme');
    await until(tester, () => find.text('Acme needs its recovery key').evaluate().isNotEmpty);
    await tester.enterText(find.byType(Input), key);
    await tap(tester, find.text('Open'));
    await until(tester, () => isOpen(tester, 'Acme'));
    expect(await payees(tester), {'Heron'});
  });

  testApp('the file with the recovery key says which ledger it opens', (tester) async {
    await two(tester);
    await start(tester);
    final saved = '${dir.path}/key.txt', save = _Saves(saved);
    FileSelectorPlatform.instance = save;
    unawaited(app(tester).saveKey!());
    await until(tester, () => app(tester).toasts.shown != null);
    expect(save.suggested, 'Pursefolk Recovery Key Family.txt');
    expect(File(saved).readAsStringSync(), startsWith('Pursefolk recovery key for Family\n'));
    expect(LedgerKey.find(File(saved).readAsStringSync()), kept['first']);
  });

  testApp('neither the recovery key nor the entries are saved for somebody else', (tester) async {
    await two(tester);
    final check = PretendedCheck(Checked.no);
    await start(tester, safety: Safety.passing(check: check));
    final saved = '${dir.path}/saved.txt';
    FileSelectorPlatform.instance = _Saves(saved);
    await tester.runAsync(app(tester).saveKey!);
    await choose(tester, 'Manage ledgers…');
    await tap(tester, find.text('Remove…').last);
    await until(tester, () => find.text('Remove Acme?').evaluate().isNotEmpty);
    await tap(tester, find.textContaining('Save its entries'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(check.reasons, ['save your recovery key', 'save your entries as a file']);
    expect(File(saved).existsSync(), isFalse);
  });

  testApp('the menu and the sheets fit the smallest window, in the dark too', (tester) async {
    await two(tester);
    await tester.runAsync(() async {
      for (var i = 0; i < 9; i++) {
        await ledgers.add('A company with quite a long name number $i', LedgerKind.company);
      }
    });
    for (final brightness in Brightness.values) {
      await start(tester, brightness: brightness);
      await tap(tester, menu());
      expect(find.byType(LedgerMark), findsAtLeast(10));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      for (final sheet in ['New Ledger…', 'Manage Ledgers…']) {
        menus(tester)[sheet]!.act!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }
    }
  });
}

class _Item implements KeyStore {
  const _Item(this._kept, this._name);
  final Map<String, String> _kept;
  final String _name;

  @override
  Future<String?> read() async => _kept[_name];
  @override
  Future<void> write(String key) async => _kept[_name] = key;
  @override
  Future<void> delete() async => _kept.remove(_name);
}

class _Shared implements SecretStore {
  const _Shared({required this.isAwaiting});
  final bool isAwaiting;

  @override
  Future<String?> read(String name) async => isAwaiting ? '{"key":"k","ledger":null}' : null;
  @override
  Future<void> write(String name, String value) async {}
  @override
  Future<void> delete(String name) async {}
}

/// Saves wherever it is asked to at [path].
class _Saves extends FileSelectorPlatform {
  _Saves(this.path);
  final String path;
  String? suggested;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    suggested = options.suggestedName;
    return FileSaveLocation(path);
  }
}
