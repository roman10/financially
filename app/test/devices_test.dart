import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show CircularProgressIndicator;
import 'package:paired_store/paired_store.dart';
import 'package:pursefolk/src/devices/devices_screen.dart';
import 'package:pursefolk/src/devices/desktop_host.dart';
import 'package:pursefolk/src/devices/desktop_sharing.dart';
import 'package:pursefolk/src/devices/secrets.dart';
import 'package:pursefolk/src/ledger/key_store.dart';
import 'package:pursefolk/src/ledger/ledger_switcher.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/parts/sheet.dart';
import 'package:pursefolk/src/safety/device_check.dart';
import 'package:pursefolk/src/shell/drop_area.dart';
import 'package:pursefolk/src/shell/ledger_sheets.dart';
import 'package:pursefolk/src/shell/window_frame.dart';
import 'package:sodium/sodium.dart';
import 'package:sync/sync.dart';
import 'package:wifi/wifi.dart';

import 'sharing_support.dart';
import 'support.dart';

void main() {
  group('the screen', () {
    late Ledger demo;
    late PretendedSharing sharing;
    setUpAll(() => demo = demoLedger());
    tearDownAll(() => demo.close());
    setUp(() => sharing = PretendedSharing());

    Future<App> pump(WidgetTester tester) =>
        pumpApp(tester, demo, place: const DevicesPlace(), sharing: sharing);

    testApp('a phone is paired by scanning, and nothing else is asked', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Pair a phone'));
      await tester.pump();
      expect(find.text('Getting your ledger ready…'), findsOne);
      expect(find.byType(CircularProgressIndicator), findsOne);
      sharing.set(() => sharing.code = 'pursefolk-test:one');
      await tester.pump();
      expect(find.byType(QrPicture), findsOne);
      expect(sharing.given, [null], reason: 'With one ledger there is nothing to choose.');
      expect(find.byType(Input), findsNothing);
      // The code is a secret.
      expect(find.bySemanticsLabel('Code to scan with your phone'), findsOne);
      expect(find.textContaining('pursefolk-test'), findsNothing);

      sharing.set(() {
        sharing
          ..isPairing = false
          ..code = null
          ..devices = [_phone]
          ..joined = _phone;
      });
      await tester.pump();
      expect(find.text('Mei’s phone is paired.'), findsOne);
      expect(find.text('Not synced yet'), findsOne);
      expect(find.byType(QrPicture), findsNothing);
    });

    testApp('a phone that gave up is not called paired', (tester) async {
      sharing.notJoined = 'iPhone';
      await pump(tester);
      expect(find.text('iPhone wasn’t paired. The phone says why.'), findsOne);
      await tester.tap(find.text('Show a new code'));
      expect(sharing.newCodes, 1);
    });

    testApp('without a network there is no code, and it says so', (tester) async {
      sharing
        ..isPairing = true
        ..isOnNetwork = false;
      await pump(tester);
      expect(find.text('This ${ThisDevice.name} isn’t on a network'), findsOne);
      expect(find.byType(QrPicture), findsNothing);
      await tester.tap(find.text('Try again'));
      expect(sharing.newCodes, 1);
      sharing.set(
        () => sharing
          ..isOnNetwork = true
          ..code = 'pursefolk-test:one',
      );
      await tester.pump();
      expect(find.byType(QrPicture), findsOne);
    });

    testApp('a phone gets a name on this Mac', (tester) async {
      sharing.devices = [_phone];
      await pump(tester);
      expect(find.textContaining('Paired '), findsNothing, reason: 'Nobody knows when.');
      await tester.tap(find.text('Rename…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(Input), 'Kitchen');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Kitchen'), findsOne);
      expect(find.text('Mei’s phone'), findsNothing);

      await tester.tap(find.text('Rename…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Kitchen'), findsOne);
    });

    test('says when a phone was paired', () {
      final today = Day(2030, 12, 16);
      expect(pairedInWords(DateTime(2030, 12, 16, 9), today), 'Paired today');
      expect(pairedInWords(DateTime(2030, 3, 3), today), 'Paired 3 Mar');
      expect(pairedInWords(DateTime(2029, 3, 3), today), 'Paired 3 Mar 2029');
    });

    testApp('the sidebar marks Devices while it needs the person', (tester) async {
      await pumpApp(tester, demo, sharing: sharing);
      final marked = find.bySemanticsLabel(RegExp('Devices.*needs you'));
      expect(marked, findsNothing);
      sharing.set(() => sharing.keepsOldKey = true);
      await tester.pump();
      expect(marked, findsOne);
      sharing.set(
        () => sharing
          ..keepsOldKey = false
          ..trouble = 'Check the clock.',
      );
      await tester.pump();
      expect(marked, findsOne);
      sharing.set(() => sharing.trouble = null);
      await tester.pump();
      expect(marked, findsNothing);
    });

    testApp('a phone is removed once the person is sure', (tester) async {
      sharing.devices = [_phone];
      await pump(tester);
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      expect(find.text('Remove Mei’s phone?'), findsOne);
      expect(find.textContaining('keeps what it has, but gets nothing new. To come'), findsOne);
      expect(find.textContaining('scan a code'), findsOne);
      expect(sharing.removed, isEmpty);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(sharing.removed, ['a']);
      expect(find.byType(Sheet), findsNothing);
      expect(find.text('Pair a phone'), findsOne);
    });

    testApp('a phone stays if the person changes their mind', (tester) async {
      sharing.devices = [_phone];
      await pump(tester);
      Future<void> stays(String how, Future<void> Function() leave) async {
        await tester.tap(find.text('Remove…'));
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsOne);
        await leave();
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsNothing, reason: how);
        expect(sharing.removed, isEmpty, reason: how);
      }

      await stays('cancel', () => tester.tap(find.text('Cancel')));
      await stays('escape', () => tester.sendKeyEvent(LogicalKeyboardKey.escape));
      await stays('return', () => tester.sendKeyEvent(LogicalKeyboardKey.enter));
      await stays('a click beside it', () => tester.tapAt(const Offset(5, 5)));
      expect(find.text('Mei’s phone'), findsOne);
    });

    testApp('says that a phone still has the old key, and replaces it', (tester) async {
      sharing
        ..devices = [_phone]
        ..keepsOldKey = true;
      await pumpApp(
        tester,
        demo,
        place: const DevicesPlace(),
        sharing: sharing,
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
      );
      expect(find.textContaining('still has its old key'), findsOne);
      await tester.tap(find.text('Replace the key now'));
      await tester.pump();
      expect(sharing.keepsOldKey, isFalse);
      expect(find.textContaining('still has its old key'), findsNothing);
    });

    testApp('says who may see the code, and shows a new one once it ran out', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Pair a phone'));
      sharing.set(() => sharing.code = 'pursefolk-test:one');
      await tester.pump();
      expect(
        find.text('This code gives a phone your whole ledger, so nobody else should see it.'),
        findsOne,
      );
      sharing.set(
        () => sharing
          ..code = null
          ..hasCodeRunOut = true,
      );
      await tester.pump();
      expect(find.text('The code has run out'), findsOne);
      expect(find.byType(QrPicture), findsNothing);
      expect(find.text('Getting your ledger ready…'), findsNothing);
      await tester.tap(find.text('Show a new code'));
      await tester.pump();
      expect(sharing.newCodes, 1);
      expect(find.text('Getting your ledger ready…'), findsOne);

      sharing.set(() => sharing.hasCodeRunOut = true);
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(find.text('Pair a phone'), findsOne);
    });

    testApp('the code is gone when the person goes elsewhere', (tester) async {
      final app = await pump(tester);
      await tester.tap(find.text('Pair a phone'));
      await tester.pump();
      app.places.show(Section.overview);
      await tester.pumpAndSettle();
      expect(sharing.isPairing, isFalse);
    });

    testApp('says what to do when something is wrong', (tester) async {
      sharing
        ..trouble = 'Check the clock.'
        ..isOnNetwork = false
        ..isPairing = true;
      await pump(tester);
      expect(find.text('Check the clock.'), findsOne);
      expect(find.textContaining('isn’t on a network'), findsOne);
    });

    testApp('it is in the sidebar and the menu only if the ledger can be shared', (tester) async {
      final app = await pumpApp(tester, demo, sharing: sharing);
      await tester.tap(find.text('Devices'));
      await tester.pumpAndSettle();
      expect(app.places.section, Section.devices);
      await pressCommand(tester, LogicalKeyboardKey.digit1);
      await pressCommand(tester, LogicalKeyboardKey.digit9);
      expect(app.places.section, Section.devices);

      final other = await pumpApp(tester, demo);
      expect(find.text('Devices'), findsNothing);
      await pressCommand(tester, LogicalKeyboardKey.digit9);
      expect(other.places.section, Section.overview);
    });

    testApp('says which port a firewall has to let through, where none asks', (tester) async {
      await pump(tester);
      sharing.set(() => sharing.isPairing = true);
      await tester.pump();
      final port = find.textContaining('let TCP port 45874 through the firewall');
      sharing.set(() => sharing.port = 45874);
      await tester.pump();
      expect(port, findsNothing, reason: 'There is nothing to scan yet.');
      sharing.set(() => sharing.code = 'pursefolk-test:one');
      await tester.pump();
      expect(port, defaultTargetPlatform == TargetPlatform.linux ? findsOne : findsNothing);
    });

    testApp('it fits the smallest window, in the dark too', (tester) async {
      sharing
        ..isPairing = true
        ..port = 45874
        ..trouble = 'Something long. ' * 12
        ..code = 'pursefolk-test:${'x' * 300}';
      await pumpApp(
        tester,
        demo,
        place: const DevicesPlace(),
        sharing: sharing,
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
        brightness: Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    });

    group('with several ledgers', () {
      late LedgerSwitcher switcher;
      setUp(() async {
        final kept = <String, String>{};
        final ledgers = Ledgers(
          firstPath: '/none/ledger.fin',
          othersFolder: '/none',
          list: _Item(kept, 'list'),
          keysOf: (id) => _Item(kept, id),
          formats: '/none',
        );
        await ledgers.add('Acme', LedgerKind.company, also: {NamedLedger.first: 'Family'});
        switcher = LedgerSwitcher(ledgers, await ledgers.read(), today: () => Demo.defaultToday);
      });
      tearDown(() => switcher.dispose());

      Future<void> pumpMany(WidgetTester tester, {Safety? safety}) => pumpApp(
        tester,
        demo,
        safety: safety,
        place: const DevicesPlace(),
        sharing: sharing,
        switcher: switcher,
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
      );
      String acme() => switcher.ledgers.last.id;
      Finder choice(String name) =>
          find.descendant(of: find.byType(Sheet), matching: find.text(name));

      testApp('it is asked which ones a phone gets, and the open one is chosen', (tester) async {
        // Without one a spinner turns, and nothing ever settles.
        sharing.code = 'pursefolk-test:one';
        await pumpMany(tester);
        await tester.tap(find.text('Pair a phone'));
        await tester.pumpAndSettle();
        expect(switcher.isSheetOpen, isTrue);
        expect(sharing.isPairing, isFalse);
        await tester.tap(choice('Family'));
        await tester.pump();
        await tester.tap(find.text('Show the code'));
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsOne, reason: 'A phone without a ledger is of no use.');
        await tester.tap(choice('Family'));
        await tester.tap(choice('Acme'));
        await tester.pump();
        await tester.tap(find.text('Show the code'));
        await tester.pumpAndSettle();
        expect(sharing.isPairing, isTrue);
        expect(sharing.given.single, {'first', acme()});
        expect(find.textContaining('gives a phone all of the ledgers that you chose'), findsOne);
      });

      testApp('nothing happens if it is cancelled', (tester) async {
        await pumpMany(tester);
        await tester.tap(find.text('Pair a phone'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect((sharing.isPairing, switcher.isSheetOpen), (false, false));
      });

      testApp('nothing else goes on while it is asked whether to remove a phone', (tester) async {
        sharing.devices = [_phone];
        await pumpMany(tester);
        await tester.tap(find.text('Remove…'));
        await tester.pumpAndSettle();
        expect(switcher.isSheetOpen, isTrue);
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect((sharing.removed.single, switcher.isSheetOpen), ('a', false));
      });

      testApp('each phone says what it gets, and that can be changed', (tester) async {
        sharing.devices = [_phone];
        await pumpMany(tester);
        expect(find.text('Gets Family'), findsOne);
        await tester.tap(find.text('Choose ledgers…'));
        await tester.pumpAndSettle();
        await tester.tap(choice('Acme'));
        await tester.pump();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text('Gets Family and Acme'), findsOne);
      });

      testApp('it asks the person before a phone gets more, and not for less', (tester) async {
        final check = PretendedCheck(Checked.no);
        sharing.devices = [_phone];
        Future<void> choose(String ledger) async {
          await pumpMany(tester, safety: Safety.passing(check: check));
          await tester.tap(find.text('Choose ledgers…'));
          await tester.pumpAndSettle();
          await tester.tap(choice(ledger));
          await tester.pump();
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
        }

        await choose('Acme');
        expect(check.reasons, hasLength(1));
        expect(find.text('Gets Family'), findsOne);
        check.answer = Checked.yes;
        await choose('Acme');
        expect(check.reasons, hasLength(2));
        expect(find.text('Gets Family and Acme'), findsOne);
        await choose('Family');
        expect(check.reasons, hasLength(2));
        expect(find.text('Gets Acme'), findsOne);
      });

      testApp('a phone says what it was promised, which can be taken back', (tester) async {
        sharing
          ..devices = [_phone]
          ..promised = {acme()};
        await pumpMany(tester);
        expect(find.text('Gets Family'), findsOne);
        expect(find.text('Gets Acme once there is something in it'), findsOne);
        await tester.tap(find.bySemanticsLabel('Choose ledgers for Mei’s phone…'));
        await tester.pumpAndSettle();
        await tester.tap(choice('Acme'));
        await tester.pump();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(sharing.given.single, {'first'}, reason: 'It was ticked.');
      });
    });

    group('a new ledger', () {
      Future<(LedgerSwitcher, Toasts)> pumpSheet(
        WidgetTester tester,
        PretendedMac? host, {
        Safety? safety,
      }) async {
        // Here, because what waits in `setUp` doesn't go on during a test.
        final kept = <String, String>{}, toasts = Toasts();
        final ledgers = Ledgers(
          firstPath: '/none/ledger.fin',
          othersFolder: '/none',
          list: _Item(kept, 'list'),
          keysOf: (id) => _Item(kept, id),
          formats: '/none',
        );
        final switcher = LedgerSwitcher(
          ledgers,
          await ledgers.read(),
          today: () => Demo.defaultToday,
          host: host,
        )..toasts = toasts;
        addTearDown(switcher.dispose);
        addTearDown(toasts.dispose);
        await pumpApp(
          tester,
          demo,
          sharing: sharing,
          switcher: switcher,
          safety: safety,
          size: const Size(Sizes.leastWidth, Sizes.leastHeight),
        );
        showNewLedger(tester.element(find.byType(WindowFrame)), switcher);
        await tester.pumpAndSettle();
        return (switcher, toasts);
      }

      Future<void> create(WidgetTester tester, {String first = 'Family'}) async {
        final typed = find.descendant(of: find.byType(Sheet), matching: find.byType(Input));
        await tester.enterText(typed.first, 'Acme');
        await tester.enterText(typed.last, first);
        await tester.pump();
        await tester.ensureVisible(find.text('Create'));
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
      }

      Future<void> tick(WidgetTester tester, String phone) async {
        await tester.ensureVisible(find.text(phone));
        await tester.tap(find.text(phone));
        await tester.pump();
      }

      testApp('is promised to the phones that are ticked, and to no other', (tester) async {
        final host = PretendedMac();
        final (switcher, _) = await pumpSheet(tester, host);
        expect(find.text('Also put it on'), findsOne);
        expect(tester.takeException(), isNull);
        await tick(tester, 'Mei’s phone');
        await tick(tester, 'Old phone');
        await tick(tester, 'Old phone');
        await create(tester, first: 'acme');
        expect(find.textContaining('Two ledgers can’t'), findsOne);
        expect(host.asked, isEmpty, reason: 'Nothing was made.');
        await create(tester);
        expect(find.byType(Sheet), findsNothing);
        expect(host.asked, {
          switcher.ledgers.last.id: {'a'},
        });
      });

      testApp('is only made for a phone if the person says so', (tester) async {
        final host = PretendedMac(), check = PretendedCheck(Checked.no);
        final (switcher, _) = await pumpSheet(tester, host, safety: Safety.passing(check: check));
        await tick(tester, 'Mei’s phone');
        await create(tester);
        expect((switcher.isMany, host.asked.isEmpty), (false, true));
        check.answer = Checked.yes;
        await create(tester);
        expect((switcher.isMany, host.asked.isEmpty), (true, false));
      });

      testApp('goes to no phone if none is ticked', (tester) async {
        final host = PretendedMac();
        final (switcher, toasts) = await pumpSheet(tester, host);
        await create(tester);
        expect((switcher.current.name, toasts.shown), ('Acme', null));
        expect(host.asked, isEmpty);
      });

      for (final (why, host) in [
        ('none is paired', PretendedMac()..phones = const []),
        ('they can’t be known', PretendedMac()..isBroken = true),
        ('nothing is shared', null),
      ]) {
        testApp('says nothing of phones if $why', (tester) async {
          final (switcher, _) = await pumpSheet(tester, host);
          expect(find.text('Also put it on'), findsNothing);
          await create(tester);
          expect(switcher.current.name, 'Acme');
        });
      }

      testApp('is there once, and says what to do, if it can’t be promised', (tester) async {
        final host = PretendedMac()..promises = false;
        final (switcher, toasts) = await pumpSheet(tester, host);
        await tick(tester, 'Mei’s phone');
        await create(tester);
        expect(find.byType(Sheet), findsNothing);
        expect([for (final ledger in switcher.ledgers) ledger.name], ['Family', 'Acme']);
        expect(toasts.shown!.text, contains('choose it for the phone in Devices'));
        expect(toasts.shown!.stays, isTrue);
      });
    });

    group('an empty Mac', () {
      late Ledger empty;
      setUp(() => empty = Ledger.inMemory());
      tearDown(() => empty.close());

      testApp('gets the ledger of a phone, or stops waiting for it', (tester) async {
        await pumpApp(tester, empty, sharing: sharing);
        expect(find.text('Drop your statements here'), findsOne);
        expect(find.textContaining('Want it on your phone too?'), findsOne);
        await tester.tap(find.text('Get your ledger from your phone'));
        await tester.pump();
        expect(find.text('Drop your statements here'), findsNothing);
        sharing.set(() => sharing.code = 'pursefolk-test:one');
        await tester.pump();
        expect(find.byType(QrPicture), findsOne);

        sharing.set(() => sharing.devices = [_phone]);
        await tester.pump();
        expect(find.byType(QrPicture), findsNothing);
        expect(find.text('Getting your ledger from Mei’s phone'), findsOne);
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        expect(find.text('Drop your statements here'), findsOne);
      });

      testApp('waits on when the code has run out, and shows a new one', (tester) async {
        const size = Size(Sizes.leastWidth, Sizes.leastHeight);
        sharing
          ..isAwaiting = true
          ..code = 'pursefolk-test:one';
        await pumpApp(tester, empty, sharing: sharing, size: size);
        expect(find.textContaining('nobody else should see it'), findsOne);
        sharing.set(
          () => sharing
            ..code = null
            ..hasCodeRunOut = true,
        );
        await tester.pump();
        expect(find.text('The code has run out'), findsOne);
        expect(find.textContaining('still waits for your ledger'), findsOne);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Show a new code'));
        await tester.pump();
        expect((sharing.newCodes, sharing.isAwaiting), (1, true));

        // A phone that used the last code goes on.
        sharing.set(
          () => sharing
            ..devices = [_phone]
            ..hasCodeRunOut = true,
        );
        await tester.pump();
        expect(find.text('Getting your ledger from Mei’s phone'), findsOne);
      });

      testApp('takes nothing else meanwhile', (tester) async {
        sharing
          ..isAwaiting = true
          // Without one a spinner turns, and nothing ever settles.
          ..code = 'pursefolk-test:one';
        final app = await pumpApp(tester, empty, sharing: sharing);
        await pressCommand(tester, LogicalKeyboardKey.keyN);
        expect(app.places.current, isNot(isA<TransactionsPlace>()));
        expect(find.byType(Input), findsNothing);
        expect(find.byType(DropArea), findsNothing);
      });

      testApp('says what is wrong, and tries again', (tester) async {
        sharing
          ..isAwaiting = true
          ..trouble = 'Check the clock.';
        await pumpApp(tester, empty, sharing: sharing);
        expect(find.text('Check the clock.'), findsOne);
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(sharing.trouble, isNull);
      });

      testApp('fits the smallest window', (tester) async {
        const size = Size(Sizes.leastWidth, Sizes.leastHeight);
        await pumpApp(tester, empty, sharing: sharing, size: size);
        sharing
          ..isAwaiting = true
          ..code = 'pursefolk-test:${'x' * 300}';
        await pumpApp(tester, empty, sharing: sharing, size: size, brightness: Brightness.dark);
        expect(find.byType(QrPicture), findsOne);
        expect(tester.takeException(), isNull);
      });

      testApp('says nothing of phones if it can’t be shared', (tester) async {
        await pumpApp(tester, empty);
        expect(find.text('Get your ledger from your phone'), findsNothing);
      });
    });

    testApp('says how many bank files are still to come', (tester) async {
      sharing
        ..devices = [_phone]
        ..filesToCome = 1200;
      await pump(tester);
      expect(
        find.textContaining('1,200 bank files aren’t on this ${ThisDevice.name} yet'),
        findsOne,
      );
    });

    test('the last sync in words', () {
      final today = Day(2030, 12, 5);
      expect(lastSyncInWords(null, today), 'Not synced yet');
      expect(lastSyncInWords(DateTime(2030, 12, 5, 9, 5), today), 'Synced today at 9:05');
      expect(lastSyncInWords(DateTime(2030, 12, 4, 23, 5), today), 'Synced 4 Dec at 23:05');
      expect(lastSyncInWords(DateTime(2029, 12, 5, 9, 5), today), 'Synced 5 Dec 2029 at 9:05');
    });
  });

  /// The ledger's own isolate, real files and real TLS connections. Only Bonjour is pretended.
  group('sharing', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final network = PretendedNetwork();
    late Directory root;
    late LedgerLink link;
    late DesktopSharing sharing;
    late List<String> asked;
    setUpAll(() async {
      HttpOverrides.global = null;
      sodium = await SodiumInit.init();
    });

    DesktopSharing newSharing({
      Duration wait = const Duration(milliseconds: 20),
      Duration showsCodes = const Duration(minutes: 5),
      Duration looksForNetwork = const Duration(seconds: 2),
    }) => sharingOf(
      link,
      folder: '${root.path}/sharing',
      secrets: TrialSecrets('${root.path}/secrets.json'),
      onAsked: (what) => asked.add(what),
      wait: wait,
      showsCodes: showsCodes,
      looksForNetwork: looksForNetwork,
    );

    setUp(() async {
      asked = [];
      network.start();
      root = Directory.systemTemp.createTempSync('devices_test');
      link = await LedgerWorker.open('${root.path}/ledger.fin');
      sharing = newSharing();
    });
    tearDown(() async {
      await closeSharing(sharing);
      await link.close();
      root.deleteSync(recursive: true);
    });

    Future<_Phone> pair(String name) async {
      final phone = _Phone(root, name);
      addTearDown(phone.close);
      await phone.pair(sharing.code!);
      return phone;
    }

    test('nothing is shared or listens before the first code', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      await until(() => sharing.devices?.isEmpty ?? false);
      expect(network.port, isNull);
      expect(asked, isEmpty);
      expect(Directory('${root.path}/sharing').existsSync(), isFalse);
    });

    test('an empty ledger says what to do first', () async {
      await sharing.start();
      await sharing.showCode();
      expect(sharing.trouble, contains('still empty'));
      expect((sharing.code, sharing.isPairing), (null, false));
    });

    test(
      'the Mac stays awake for phones, even if they could only connect the second time',
      () async {
        await link.change(const Spend('Mac'));
        await sharing.start();
        final secrets = _FailsOnce(TrialSecrets('${root.path}/other.json'), 'given-ledgers');
        final host = DesktopHost(
          names: testNames,
          secrets: secrets,
          help: DesktopHelp(
            leaveOutOfBackups: (_) async {},
            stayResponsive: ({required isOn}) async => asked.add(isOn ? 'stay awake' : 'rest'),
            computerName: () async => 'Mac',
          ),
        );
        addTearDown(host.close);
        await host.begin(link, sharing.place);
        await expectLater(host.serve(), throwsStateError);
        expect(asked, isNot(contains('stay awake')));
        await host.serve();
        await host.serve();
        expect(asked.where((what) => what == 'stay awake'), hasLength(1));
        await host.close();
        expect(asked.last, 'rest');
      },
    );

    test('a phone gets the ledger, and changes go both ways by themselves', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      await sharing.showCode();
      expect(sharing.trouble, isNull);
      expect(asked, ['no backup of this-device', 'stay awake']);

      final phone = await pair('phone');
      await until(() => sharing.joined?.name == 'phone');
      expect((sharing.code, sharing.isPairing), (null, false));
      await phone.sync();
      expect(phone.payees, {'Mac'});
      await until(() => sharing.devices!.single.lastSync != null);

      phone.spend('Phone');
      await phone.sync();
      await untilAsync(() async => (await link.ask(const Payees())).contains('Phone'));

      await link.change(const Spend('Later'));
      await untilAsync(() async {
        await phone.sync();
        return phone.payees.contains('Later');
      });
    });

    test('it goes on by itself after a restart, and one click shuts a phone out', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      await sharing.showCode();
      final phone = await pair('phone'), code = File('${root.path}/secrets.json');
      await phone.sync();
      await closeSharing(sharing);
      expect(asked.last, 'rest');
      expect(network.port, isNull);

      sharing = newSharing();
      asked.clear();
      await sharing.start();
      // Its folder is a new one if this Mac was put back from a backup. See S11.
      expect(asked.first, 'no backup of this-device');
      await until(() => network.port != null && sharing.devices?.length == 1);
      phone.spend('Phone');
      await phone.sync();
      await untilAsync(() async => (await link.ask(const Payees())).contains('Phone'));

      await sharing.remove(sharing.devices!.single.id);
      expect(sharing.devices, isEmpty);
      await expectLater(phone.sync(), throwsA(isA<LanAccessRevoked>()));
      expect(code.existsSync(), isTrue);
    });

    test('what was changed just before closing is there for the phone the next time', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      await sharing.showCode();
      final phone = await pair('phone');
      await phone.sync();
      await closeSharing(sharing);

      // Long enough that it never syncs by itself.
      sharing = newSharing(wait: const Duration(hours: 1));
      await sharing.start();
      await until(() => network.port != null);
      await link.change(const Spend('Last'));
      await closeSharing(sharing);
      // Another ledger is open meanwhile, so nothing but the sealed files can say it.
      final device = Device.open(
        Ledger.open('${root.path}/other.fin'),
        sodium: sodium,
        statePath: '${root.path}/other.sqlite',
        markPath: '${root.path}/other.json',
      )..join(Welcome(phone._key, ledgerId: phone._device.ledger.id, now: DateTime.now()));
      await Sync(device, FolderStore('${root.path}/sharing/shared'), phone._key).run();
      expect(payeesIn(device.ledger), {'Mac', 'Last'});
      device.close();
      device.ledger.close();
    });

    test('the first sync waits, so that the person sees something first', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      await sharing.showCode();
      await closeSharing(sharing);

      final watched = _Watched(link);
      sharing = sharingOf(
        watched,
        folder: '${root.path}/sharing',
        secrets: TrialSecrets('${root.path}/secrets.json'),
        wait: const Duration(milliseconds: 300),
      );
      await sharing.start();
      await until(() => network.port != null);
      expect(watched.changes, ['OpenShared']);
      await until(() => watched.changes.contains('SyncShared'));
    });

    test('without a network there is no code, and one comes by itself after that', () async {
      await link.change(const Spend('Mac'));
      await closeSharing(sharing);
      sharing = newSharing(looksForNetwork: const Duration(milliseconds: 50));
      await sharing.start();
      network.hasWifi = false;
      await sharing.showCode();
      expect((sharing.code, sharing.isOnNetwork, sharing.isPairing), (null, false, true));
      network.hasWifi = true;
      await until(() => sharing.code != null);
      expect(sharing.isOnNetwork, isTrue);
      await pair('phone');
      await until(() => sharing.joined?.name == 'phone');
    });

    test('a phone can be paired although the names of others can’t be read', () async {
      await TrialSecrets('${root.path}/secrets.json').write('known-phones', 'not JSON');
      await link.change(const Spend('Mac'));
      await sharing.start();
      await sharing.showCode();
      expect(sharing.trouble, isNull);
      await pair('phone');
      await until(() => sharing.joined != null);
      expect(sharing.devices!.single.pairedAt, isNotNull);
    });

    test('the name and the day of a phone are kept, and go with it', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      await sharing.showCode();
      final phone = await pair('iPhone');
      await until(() => sharing.joined != null);
      final id = sharing.devices!.single.id, pairedAt = sharing.devices!.single.pairedAt!;
      expect(DateTime.now().difference(pairedAt).inMinutes, 0);
      await sharing.rename(id, ' Kitchen\u202e ');
      expect(sharing.devices!.single.name, 'Kitchen');
      // It says its own name with each sync.
      await phone.sync();
      await until(() => sharing.devices!.single.lastSync != null);
      expect(sharing.devices!.single.name, 'Kitchen');

      await closeSharing(sharing);
      sharing = newSharing();
      await sharing.start();
      await until(() => sharing.devices?.isNotEmpty ?? false);
      final kept = sharing.devices!.single;
      expect(kept.name, 'Kitchen');
      expect(kept.pairedAt!.millisecondsSinceEpoch, pairedAt.millisecondsSinceEpoch);
      await sharing.rename(id, '');
      expect(sharing.devices!.single.name, 'iPhone');
      await sharing.remove(id);
      expect(sharing.devices, isEmpty);
      expect(sharing.notJoined, isNull);
      expect(File('${root.path}/secrets.json').readAsStringSync(), isNot(contains(id)));
    });

    test('a code that was hidden while it was made isn’t shown', () async {
      await link.change(const Spend('Mac'));
      await sharing.start();
      final showing = sharing.showCode();
      sharing.hideCode();
      await showing;
      expect((sharing.code, sharing.isPairing), (null, false));
    });

    group('S10: codes run out', () {
      const short = Duration(milliseconds: 600);
      setUp(() async {
        await link.change(const Spend('Mac'));
        await closeSharing(sharing);
        sharing = newSharing(showsCodes: short);
        await sharing.start();
      });

      test('and nobody can use the last one, until the person asks again', () async {
        await sharing.showCode();
        final first = sharing.code!;
        expect(sharing.hasCodeRunOut, isFalse);
        await until(() => sharing.hasCodeRunOut);
        expect((sharing.code, sharing.isPairing), (null, true));
        final late = _Phone(root, 'late');
        addTearDown(late.close);
        await expectLater(late.pair(first), throwsA(anything));
        expect(sharing.devices, isEmpty);

        await sharing.showNewCode();
        expect(sharing.hasCodeRunOut, isFalse);
        expect(sharing.code, isNot(first));
        final phone = await pair('phone');
        await until(() => sharing.joined?.name == 'phone');
        await phone.sync();
        expect(phone.payees, {'Mac'});
        // The time of a code that was used is over too.
        await Future<void>.delayed(short * 1.5);
        expect((sharing.hasCodeRunOut, sharing.isPairing), (false, false));
        expect(sharing.joined?.name, 'phone');
      });

      test('but not for a phone that has just used it', () async {
        await sharing.showCode();
        final code = sharing.code!, onPeers = sharing.host.onPeers;
        // The Mac only hears of the phone once there is no code any more.
        sharing.host.onPeers = null;
        final phone = _Phone(root, 'phone');
        addTearDown(phone.close);
        await phone.pair(code);
        await until(() => sharing.hasCodeRunOut);
        sharing.host.onPeers = onPeers;
        onPeers!();
        await until(() => sharing.joined?.name == 'phone');
        expect((sharing.hasCodeRunOut, sharing.isPairing), (false, false));
        await phone.sync();
        expect(phone.payees, {'Mac'});
      });

      test('and going elsewhere ends them', () async {
        await sharing.showCode();
        await until(() => sharing.hasCodeRunOut);
        sharing.hideCode();
        expect((sharing.hasCodeRunOut, sharing.isPairing), (false, false));
      });
    });
  });
}

late Sodium sodium;

/// Remembers which changes it was asked for.
class _Watched implements LedgerLink {
  _Watched(this._link);
  final LedgerLink _link;
  final changes = <String>[];

  @override
  Stream<void> get changed => _link.changed;
  @override
  Future<T> ask<T>(LedgerQuery<T> query) => _link.ask(query);
  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object progress)? onTold,
    Cancellation? cancellation,
  }) {
    changes.add('${change.runtimeType}');
    return _link.change(change, onTold: onTold, cancellation: cancellation);
  }

  @override
  Future<void> close() => _link.close();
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

const PairedDevice _phone = (
  id: 'a',
  name: 'Mei’s phone',
  lastSync: null,
  pairedAt: null,
  ledgers: {'first'},
);

/// What a phone will do.
class _Phone {
  _Phone(this.root, this.name) {
    Directory(_folder).createSync();
  }
  final Directory root;
  final String name;
  late WifiPeer _peer;
  late VaultKey _key;
  String get _folder => '${root.path}/$name';

  late final _device = Device.open(
    Ledger.open('$_folder/ledger.fin'),
    sodium: sodium,
    statePath: '$_folder/sync.sqlite',
    markPath: '$_folder/mark.json',
  );

  Future<void> pair(String code) async => _peer = await WifiPeer.join(
    names: testNames,
    stores: testNames.stores(TrialSecrets('$_folder/secrets.json')),
    sodium: sodium,
    text: code,
    name: name,
    accept: (welcomes) async {
      final welcome = welcomes.ledgers.single;
      _device.join(welcome);
      _key = welcome.key;
    },
  );

  Future<void> sync() => _peer.connected(
    sodium,
    (_, storeOf) => Sync(_device, storeOf(_key.vault), _key).run(),
    syncedAs: name,
  );

  void spend(String payee) => _device.ledger.enter('Added $payee', spending(payee));
  Set<String?> get payees => payeesIn(_device.ledger);

  void close() {
    _device.close();
    _device.ledger.close();
  }
}

class _FailsOnce implements SecretStore {
  _FailsOnce(this._secrets, this._name);
  final SecretStore _secrets;
  final String _name;
  bool _hasFailed = false;

  @override
  Future<String?> read(String name) {
    if (name != _name || _hasFailed) return _secrets.read(name);
    _hasFailed = true;
    throw StateError('Not now.');
  }

  @override
  Future<void> write(String name, String value) => _secrets.write(name, value);
  @override
  Future<void> delete(String name) => _secrets.delete(name);
}
