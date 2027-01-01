import 'dart:async';
import 'dart:io';

import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/files/reading_again.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledger_opener.dart';
import 'package:pursefolk/src/shell/start.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'sharing_support.dart';
import 'support.dart';

void main() {
  late Directory dir;
  late String path;
  late _Keys keys;
  // What seals the files is loaded once and kept. On the fake clock of one test, the next would wait for
  // it for ever.
  setUpAll(() async {
    final ledger = Ledger.inMemory();
    const damaged = SharedLedger(key: 'damaged', ledgerId: 'a');
    final sync = LedgerDesk(ledger).change(const SyncShared(SharingFiles('/nowhere'), damaged));
    await expectLater(sync, throwsA(isA<LedgerTrouble>()));
    ledger.close();
  });
  setUp(() {
    dir = Directory.systemTemp.createTempSync('start_test');
    path = '${dir.path}/ledger.fin';
    keys = _Keys();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> make() async {
    final link = (await LedgerOpener(path: path, keys: keys).open())!;
    await link.close();
  }

  group('opening', () {
    test('makes a key and an encrypted ledger the first time, and uses them after that', () async {
      await make();
      final key = keys.key;
      expect(LedgerKey.find(key!), key);
      expect(String.fromCharCodes(File(path).readAsBytesSync().take(6)), isNot('SQLite'));
      await make();
      expect(keys.key, key);
      final text = await LedgerOpener(path: path, keys: keys).recoveryText();
      expect(text, allOf(contains(key), contains('shares with your phones')));
    });

    test('never makes a new key or ledger over one that needs its key', () async {
      await make();
      final before = File(path).readAsBytesSync(), key = keys.key!;
      for (final lost in [null, LedgerKey.random()]) {
        keys.key = lost;
        expect(await LedgerOpener(path: path, keys: keys).open(), isNull);
        expect(keys.key, lost);
      }
      keys.trouble = const LedgerTrouble('The Keychain is locked.');
      await expectLater(LedgerOpener(path: path, keys: keys).open(), throwsA(isA<LedgerTrouble>()));
      expect(File(path).readAsBytesSync(), before);

      keys.trouble = null;
      await expectLater(
        LedgerOpener(path: path, keys: keys).recover(LedgerKey.random()),
        throwsA(isA<LedgerTrouble>()),
      );
      expect(keys.key, isNot(key));
      final link = await LedgerOpener(path: path, keys: keys).recover('My key: $key');
      await link.close();
      expect(keys.key, key);
    });

    test('says that the file is damaged if its own key doesn’t open it', () async {
      await make();
      File(path).writeAsBytesSync(List.filled(8192, 7));
      final opener = LedgerOpener(path: path, keys: keys);
      expect(await opener.open(), isNull);
      await expectLater(
        opener.recover(keys.key!),
        throwsA(isA<LedgerTrouble>().having((t) => t.message, 'message', contains('damaged'))),
      );
    });

    test('makes no ledger if the Keychain doesn’t keep the key', () async {
      keys.forgets = true;
      await expectLater(LedgerOpener(path: path, keys: keys).open(), throwsA(isA<LedgerTrouble>()));
      expect(File(path).existsSync(), isFalse);
    });

    test('a trial has no key', () async {
      await (await LedgerOpener.trial(path).open())!.close();
      expect(String.fromCharCodes(File(path).readAsBytesSync().take(6)), 'SQLite');
      expect(await LedgerOpener.trial(path).recoveryText(), isNull);
    });
  });

  /// Lets the ledger's own isolate work until [text] is there.
  Future<void> pumpUntil(WidgetTester tester, String text) async {
    for (var i = 0; i < 200 && find.text(text).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text(text), findsWidgets);
  }

  testApp('asks for the recovery key, and opens the ledger with it', (tester) async {
    await tester.runAsync(make);
    final key = keys.key!;
    keys.key = null;
    await tester.pumpWidget(
      Pursefolk(
        home: Start(() async => LedgerOpener(path: path, keys: keys)),
      ),
    );
    await pumpUntil(tester, 'Your ledger needs its recovery key');

    await tester.enterText(find.byType(Input), key.substring(1));
    await tester.tap(find.text('Open'));
    await pumpUntil(
      tester,
      'This isn’t a whole recovery key. It has 7 groups of 4 letters and digits.',
    );
    await tester.enterText(find.byType(Input), LedgerKey.random());
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpUntil(tester, 'This key doesn’t open the ledger, so check it.');
    expect(keys.key, isNull);

    await tester.enterText(find.byType(Input), key.toLowerCase());
    await tester.tap(find.text('Open'));
    await pumpUntil(tester, 'Drop your statements here');
    expect(keys.key, key);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  });

  testApp('answers that wait for the ledger are saved before the app quits', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final slow = SlowLink(LedgerDesk(ledger));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(Sizes.windowWidth, Sizes.windowHeight);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Pursefolk(home: Start(() async => _Opens(slow))));
    await tester.pumpAndSettle();
    await pressCommand(tester, LogicalKeyboardKey.digit5);
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
    }
    expect(slow.sent, hasLength(1));

    unawaited(tester.binding.handleRequestAppExit());
    Future<void> settle() async {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    await settle();
    slow.release();
    await settle();
    expect(slow.sent, hasLength(2));
    expect(slow.isClosed, isFalse);
    slow.release();
    await settle();
    expect(slow.isClosed, isTrue);
  });

  testApp('a shared ledger is checked before anything else can change it', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final slow = SlowLink(LedgerDesk(ledger)), secrets = TrialSecrets('${dir.path}/secrets.json');
    await secrets.write('shared-ledger', '{"key": "damaged", "ledger": "a"}');
    late DesktopSharing sharing;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(Sizes.windowWidth, Sizes.windowHeight);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Pursefolk(
        home: Start(
          () async => _Opens(slow),
          share: (link, _) => sharing = sharingOf(
            link,
            folder: '${dir.path}/sharing',
            secrets: secrets,
            computerName: null,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(slow.sent.single, isA<OpenShared>());

    // The sync comes later, but the ledger isn't closed before it or under it.
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    unawaited(tester.binding.handleRequestAppExit());
    await settle();
    expect(slow.sent.last, isA<SyncShared>());
    slow.release();
    await settle();
    expect(slow.isClosed, isFalse);
    slow.release();
    await settle();
    expect(slow.isClosed, isTrue);
    expect(sharing.trouble, isNotNull);
  });

  testApp('shows what fin did in the meantime when the person comes back', (tester) async {
    Future<void> state(AppLifecycleState state) async {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pumpAndSettle();
    }

    final ledger = Ledger.open(path);
    await tester.pumpWidget(Pursefolk(home: Start(() async => _Opens(LedgerDesk(ledger)))));
    await tester.pumpAndSettle();
    expect(find.text('Drop your statements here'), findsOne);
    await state(AppLifecycleState.inactive);

    Ledger.open(path)
      ..enter('Add lunch', lunch)
      ..close();
    await state(AppLifecycleState.resumed);
    expect(find.text('Drop your statements here'), findsNothing);
  });

  testApp('files are read again after the app reads them better, and that can be undone', (
    tester,
  ) async {
    await setUpView(tester, size: const Size(Sizes.windowWidth, Sizes.windowHeight));
    void format(String text) => File('${dir.path}/formats/own.broker.toml')
      ..createSync(recursive: true)
      ..writeAsStringSync('''
id = "own.broker"
bank = "Broker"
account = "Assets:Broker"
currency = "USD"
[match]
header = ["Date", "Details", "Kind", "Amount"]
[columns]
day = "Date"
text = "$text"
amount = "Amount"
[read]
day = "%Y-%m-%d"
''');
    format('Kind');
    final file = File('${dir.path}/broker.csv')
      ..writeAsStringSync('Date,Details,Kind,Amount\n2030-01-05,LUNCH AT THE FAIR,CARD,-12.50\n');
    final ledger = Ledger.inMemory();
    LedgerDesk desk() => LedgerDesk(ledger, folder: FormatsFolder('${dir.path}/formats'));
    await tester.runAsync(() => desk().change(ImportFiles([file.path])));
    format('Details');

    await tester.pumpWidget(Pursefolk(home: Start(() async => _Opens(desk()))));
    await tester.pumpAndSettle();
    expect(ledger.exportBeancount(), isNot(contains('LUNCH')));
    await tester.pump(ReadingAgain.pause);
    await tester.pumpAndSettle();
    expect(ledger.exportBeancount(), contains('LUNCH'));
    // It waits in Files, and doesn't interrupt.
    expect(find.textContaining('read again'), findsNothing);
    final marked = find.bySemanticsLabel('Files, some read again');
    await tester.tap(marked);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 file read again'), findsOne);

    await tester.tap(find.text('See what changed'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Changed, 5 Jan 2030, LUNCH AT THE FAIR, −US\$12.50, was CARD'),
      findsOne,
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(ledger.exportBeancount(), isNot(contains('LUNCH')));
    expect(marked, findsNothing);
    expect(find.text('See what changed'), findsNothing);

    // Taking that back brings both back, until somebody has seen it.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(marked, findsOne);
    await tester.tap(find.text('See what changed'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^Changed, ')));
    await tester.pumpAndSettle();
    expect(find.text('What changed'), findsNothing);
    await pressKeys(tester, CommandKey.back);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('See what changed'), findsNothing);
    expect(marked, findsNothing);
    expect(ledger.exportBeancount(), contains('LUNCH'));
  });

  testApp('a file that can’t be looked at again doesn’t keep the others from it', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    final link = _FailsOnce(ledger);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(Sizes.windowWidth, Sizes.windowHeight);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Pursefolk(home: Start(() async => _Opens(link))));
    await tester.pumpAndSettle();
    await tester.pump(ReadingAgain.pause);
    await tester.pumpAndSettle();
    expect(link.asked, greaterThan(1));
    expect((await link.ask(const FilesToCheckQuery())).fileIds, isEmpty);
  });

  testApp('says so if the app can’t even find out where the ledger is', (tester) async {
    await tester.pumpWidget(
      Pursefolk(home: Start(() async => throw PlatformException(code: 'failed'))),
    );
    await pumpUntil(tester, 'Your ledger can’t be opened');
  });

  testApp('says why the ledger can’t be opened, and tries again', (tester) async {
    keys.trouble = const LedgerTrouble('The Keychain is locked. Unlock it and try again.');
    await tester.pumpWidget(
      Pursefolk(
        home: Start(() async => LedgerOpener(path: path, keys: keys)),
      ),
    );
    await pumpUntil(tester, 'The Keychain is locked. Unlock it and try again.');
    keys.trouble = null;
    await tester.tap(find.text('Try again'));
    await pumpUntil(tester, 'Drop your statements here');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  });
}

class _Opens extends LedgerOpener {
  const _Opens(this._link) : super.trial('');
  final LedgerLink _link;

  @override
  Future<LedgerLink?> open() async => _link;
}

/// Can't say anything about the first file that is looked at again.
class _FailsOnce extends LedgerDesk {
  _FailsOnce(super.ledger);
  int asked = 0;

  @override
  Future<T> ask<T>(LedgerQuery<T> query) async {
    if (query is IsReadBetterQuery && asked++ == 0) throw const LedgerTrouble('It is damaged.');
    return super.ask(query);
  }
}

class _Keys implements KeyStore {
  String? key;
  LedgerTrouble? trouble;
  bool forgets = false;

  @override
  Future<String?> read() async => trouble == null ? key : throw trouble!;
  @override
  Future<void> write(String key) async {
    if (!forgets) this.key = key;
  }

  @override
  Future<void> delete() async => key = null;
}
