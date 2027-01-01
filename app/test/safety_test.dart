import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/devices/devices_screen.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/safety/allow.dart';
import 'package:pursefolk/src/safety/device_check.dart';
import 'package:pursefolk/src/shell/drop_area.dart';
import 'package:desktop_drop/desktop_drop.dart' show DropTarget;

import 'phone/phone_support.dart';
import 'sharing_support.dart';
import 'support.dart';

class _Store implements SafetyStore {
  _Store([this.kept]);
  String? kept;
  bool isBroken = false;

  Map<String, Object?> get all => jsonDecode(kept!) as Map<String, Object?>;

  @override
  Future<String?> read() async => isBroken ? throw const LedgerTrouble('Locked.') : kept;
  @override
  Future<void> write(String kept) async =>
      isBroken ? throw const LedgerTrouble('Locked.') : this.kept = kept;
}

/// Says nothing until the test does.
class _SlowCheck implements DeviceCheck {
  final asked = <Completer<Checked>>[];
  @override
  Future<bool> get isPossible async => true;
  @override
  Future<Checked> ask(String reason) => (asked..add(Completer())).last.future;
}

const _locks = '{"locks":true}';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  var now = DateTime(2030, 12, 16, 9);
  setUp(() => now = DateTime(2030, 12, 16, 9));
  Safety safetyOf(_Store store, DeviceCheck check) =>
      Safety(check: check, store: store, now: () => now);

  void go(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
  const leaving = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const coming = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];
  final locked = find.text('Pursefolk is locked');

  group('what the person chose', () {
    test('is kept, and is there the next time', () async {
      final store = _Store(), safety = safetyOf(store, PretendedCheck());
      expect(safety.isLocked, isTrue, reason: 'Nobody knows yet whether it is.');
      expect(safety.hidesAmounts, isTrue);
      await safety.load();
      expect((safety.isLocked, safety.hidesAmounts, safety.mayOffer), (false, false, true));
      safety.hidesAmounts = true;
      expect(await safety.setLocks(true), Checked.yes);
      expect((safety.isLocked, safety.mayOffer), (false, false));

      final next = safetyOf(store, PretendedCheck());
      await next.load();
      expect((next.hidesAmounts, next.locks, next.isLocked), (true, true, true));
    });

    test('is taken for the safe one if it can’t be read', () async {
      final safety = safetyOf(_Store()..isBroken = true, PretendedCheck());
      await safety.load();
      expect((safety.hidesAmounts, safety.isLocked, safety.mayOffer), (true, true, false));
    });

    test('needs the device to turn the lock on or off', () async {
      final check = PretendedCheck(Checked.no), store = _Store(), safety = safetyOf(store, check);
      await safety.load();
      for (final answer in [Checked.no, Checked.cantTell]) {
        check.answer = answer;
        expect(await safety.setLocks(true), answer);
        expect(safety.locks, isFalse);
      }
      check.answer = Checked.yes;
      await safety.setLocks(true);
      check.answer = Checked.no;
      await safety.setLocks(false);
      expect(safety.locks, isTrue);
      // The passcode that the lock was about is gone.
      check.answer = Checked.cantTell;
      await safety.setLocks(false);
      expect(safety.locks, isFalse);
    });

    test('isn’t a lock if it can’t be kept', () async {
      final store = _Store(), safety = safetyOf(store, PretendedCheck());
      await safety.load();
      store.isBroken = true;
      await expectLater(safety.setLocks(true), throwsA(isA<LedgerTrouble>()));
      expect(safety.locks, isFalse);
    });

    test('only one question at a time', () async {
      final check = _SlowCheck(), safety = safetyOf(_Store(), check);
      final first = safety.ask('one');
      expect(await safety.ask('two'), Checked.no);
      check.asked.single.complete(Checked.yes);
      expect(await first, Checked.yes);
    });
  });

  group('the lock', () {
    testPhone('opens with the phone’s own question, and asks again only after a while', (
      tester,
    ) async {
      final check = PretendedCheck(Checked.no), safety = safetyOf(_Store(_locks), check);
      await pumpPhone(tester, demo, safety: safety);
      // It isn’t known yet whether there is a lock, so nothing is in sight and nothing asks.
      expect(locked, findsNothing);
      expect(find.semantics.byLabel(RegExp('Net worth')), findsNothing);
      expect(check.reasons, isEmpty);

      await safety.load();
      await tester.pumpAndSettle();
      expect(check.reasons, ['open Pursefolk']);
      expect(locked, findsOne);
      expect(find.semantics.byLabel(RegExp('Net worth')), findsNothing);
      await tester.tap(find.text('Overview').last, warnIfMissed: false);
      check.answer = Checked.yes;
      await tester.tap(find.widgetWithText(Button, 'Open'));
      await tester.pumpAndSettle();
      expect(locked, findsNothing);
      expect(find.semantics.byLabel(RegExp('Net worth')), findsAny);

      go(tester, leaving);
      now = now.add(const Duration(seconds: 50));
      go(tester, coming);
      await tester.pumpAndSettle();
      expect(locked, findsNothing);
      expect(check.reasons, hasLength(2));

      check.answer = Checked.no;
      go(tester, leaving);
      now = now.add(const Duration(minutes: 1));
      go(tester, coming);
      await tester.pumpAndSettle();
      expect(locked, findsOne);
      expect(check.reasons, hasLength(3));
      // Some phones leave the app to ask, and coming back from that asks nothing.
      go(tester, leaving);
      go(tester, coming);
      await tester.pumpAndSettle();
      expect(check.reasons, hasLength(3));
    });

    testPhone('a clock that was put back doesn’t open it', (tester) async {
      final safety = safetyOf(_Store(_locks), PretendedCheck());
      await safety.load();
      await pumpPhone(tester, demo, safety: safety);
      expect(safety.isLocked, isFalse);
      go(tester, leaving);
      now = now.subtract(const Duration(hours: 1));
      (safety.check as PretendedCheck).answer = Checked.no;
      go(tester, coming);
      await tester.pumpAndSettle();
      expect(locked, findsOne);
    });

    testPhone('a slow answer to the question isn’t time away', (tester) async {
      final check = _SlowCheck(), safety = safetyOf(_Store(_locks), check);
      await safety.load();
      await pumpPhone(tester, demo, safety: safety);
      expect(check.asked, hasLength(1));
      go(tester, leaving);
      now = now.add(const Duration(minutes: 3));
      check.asked.single.complete(Checked.yes);
      await tester.pump();
      go(tester, coming);
      await tester.pumpAndSettle();
      expect((safety.isLocked, check.asked.length), (false, 1));
    });

    testPhone('covers the app on the way out, if there is a lock', (tester) async {
      for (final kept in [_locks, '{}']) {
        final safety = safetyOf(_Store(kept), PretendedCheck());
        await safety.load();
        await pumpPhone(tester, demo, safety: safety);
        go(tester, [AppLifecycleState.inactive]);
        await tester.pump();
        // The one that VoiceOver gets, which is what is in sight too.
        expect(
          find.semantics.byLabel(RegExp('Net worth')),
          kept == _locks ? findsNothing : findsAny,
        );
        expect(locked, findsNothing);
        go(tester, [AppLifecycleState.resumed]);
        await tester.pumpAndSettle();
        expect(find.semantics.byLabel(RegExp('Net worth')), findsAny);
      }
    });

    testPhone('without a passcode any more it keeps nobody out', (tester) async {
      final safety = safetyOf(_Store(_locks), PretendedCheck(Checked.cantTell));
      await safety.load();
      await pumpPhone(tester, demo, safety: safety);
      await tester.pumpAndSettle();
      expect(locked, findsNothing);
    });

    testMac('comes after a while without a hand on the Mac, and keeps what was there', (
      tester,
    ) async {
      final check = PretendedCheck(), safety = safetyOf(_Store(_locks), check);
      await safety.load();
      check.answer = Checked.no;
      await pumpApp(tester, demo, safety: safety, place: const TransactionsPlace(isAdding: true));
      expect(locked, findsOne);
      expect(check.reasons, hasLength(1), reason: 'Somebody just opened it.');
      check.answer = Checked.yes;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(locked, findsNothing);

      final line = find.byType(EditableText).last;
      await tester.enterText(line, '12.50 Lunch');
      now = now.add(const Duration(minutes: 14));
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      now = now.add(const Duration(minutes: 14));
      await tester.pump(const Duration(seconds: 20));
      expect(locked, findsNothing);
      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(locked, findsOne);
      expect(check.reasons, hasLength(2), reason: 'Nobody may be there, so it waits.');
      final wasFocused = tester.widget<EditableText>(line).focusNode;
      expect(wasFocused.hasFocus, isFalse);

      await tester.tap(find.widgetWithText(Button, 'Open'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(line).controller.text, '12.50 Lunch');
      expect(wasFocused.hasFocus, isTrue);
    });

    testMac('comes before the first key after the Mac slept', (tester) async {
      final safety = safetyOf(_Store('{}'), PretendedCheck());
      await safety.load();
      await safety.setLocks(true);
      final app = await pumpApp(tester, demo, safety: safety);
      now = now.add(const Duration(hours: 8));
      await pressCommand(tester, LogicalKeyboardKey.digit2);
      expect(locked, findsOne);
      expect(app.places.section, Section.overview);
    });

    testMac('takes the menus along, and files that are dropped', (tester) async {
      final safety = safetyOf(_Store('{}'), PretendedCheck());
      await safety.load();
      await pumpApp(tester, demo, safety: safety, sharing: PretendedSharing());
      expect(menus(tester).keys, contains('Lock When You’re Away…'));
      menus(tester)['Lock When You’re Away…']!.act!();
      await tester.pumpAndSettle();
      expect(find.text('Pursefolk locks when you’re away'), findsOne);
      menus(tester)['Lock Now']!.act!();
      await tester.pumpAndSettle();
      expect(locked, findsOne);
      const harmless = {'Close Window', 'Cut', 'Copy', 'Paste', 'Select All'};
      for (final MapEntry(key: label, value: command) in menus(tester).entries) {
        if (!harmless.contains(label)) expect(command.act, isNull, reason: label);
      }
      expect(menus(tester).keys.where((label) => label.contains('“')), isEmpty);
      final drop = find.descendant(of: find.byType(DropArea), matching: find.byType(DropTarget));
      expect(tester.widget<DropTarget>(drop).enable, isFalse);
    });

    testLinux('isn’t offered where nothing could open it', (tester) async {
      final safety = Safety(check: SystemCheck(), store: _Store());
      await safety.load();
      await pumpApp(tester, demo, safety: safety);
      expect(menus(tester).keys.where((label) => label.contains('Lock')), isEmpty);
      expect(await safety.ask('anything'), Checked.cantTell);
    });

    testPhone('is offered once, and can be changed on the Sync page', (tester) async {
      final store = _Store(), check = PretendedCheck(), safety = safetyOf(store, check);
      await safety.load();
      final toasts = Toasts();
      addTearDown(toasts.dispose);
      Future<void> open() async {
        await tester.pumpWidget(
          Pursefolk(
            key: UniqueKey(),
            safety: safety,
            home: OffersLock(toasts: toasts, child: const SizedBox.expand()),
          ),
        );
        await tester.pumpAndSettle();
      }

      await setUpView(tester, size: phoneSize);
      await open();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(store.all['wasOffered'], isTrue);
      await open();
      expect(find.text('Not now'), findsNothing);

      await pumpPhone(tester, demo, safety: safety, place: const DevicesPlace());
      await tester.ensureVisible(find.text('Lock Pursefolk when you’re away'));
      await tester.tap(find.text('Lock Pursefolk when you’re away'));
      await tester.pumpAndSettle();
      expect((safety.locks, store.all['locks']), (true, true));
      check.answer = Checked.no;
      await tester.tap(find.text('Stop locking Pursefolk'));
      await tester.pumpAndSettle();
      expect(safety.locks, isTrue);
    });
  });

  group('what gives a ledger away', () {
    testApp('a code for a phone needs the person, each time', (tester) async {
      final check = PretendedCheck(Checked.no), sharing = PretendedSharing();
      final safety = Safety.passing(check: check);
      await pumpApp(tester, demo, place: const DevicesPlace(), sharing: sharing, safety: safety);
      await tester.tap(find.text('Pair a phone'));
      await tester.pumpAndSettle();
      expect(sharing.given, isEmpty);
      check.answer = Checked.yes;
      await tester.tap(find.text('Pair a phone'));
      await tester.pump();
      expect(sharing.given, [null]);
      expect(check.reasons, hasLength(2));

      check.answer = Checked.no;
      sharing.set(() => sharing.hasCodeRunOut = true);
      await tester.pump();
      await tester.tap(find.text('Show a new code'));
      await tester.pump();
      expect(sharing.newCodes, 0);
      check.answer = Checked.yes;
      await tester.tap(find.text('Show a new code'));
      await tester.pump();
      expect(sharing.newCodes, 1);
      expect(find.byType(PairingCode), findsOne);
    });

    testPhone('a phone’s ledger goes to an empty computer only for the person', (tester) async {
      for (final (answer, hasMoved) in [
        (Checked.no, false),
        (Checked.yes, true),
        // The yes on the page before is all that there is.
        (Checked.cantTell, true),
      ]) {
        final sync = PretendedSync()..emptyMac = 'Mac', check = PretendedCheck(answer);
        await pumpPhone(
          tester,
          demo,
          sync: sync,
          place: const DevicesPlace(),
          safety: Safety.passing(check: check),
        );
        await tester.ensureVisible(find.text('Scan a code on your computer'));
        await tester.tap(find.text('Scan a code on your computer'));
        await tester.pumpAndSettle();
        tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen('code');
        await tester.pumpAndSettle();
        expect(check.reasons, isEmpty);
        await tester.tap(find.text('Put it there'));
        await tester.pumpAndSettle();
        expect(check.reasons, ['put your ledger on this computer']);
        expect(sync.hasMoved, hasMoved);
      }
    });

    testApp('a computer that can’t tell says so, and leaves it to the person', (tester) async {
      final sharing = PretendedSharing();
      final safety = Safety.passing(check: PretendedCheck(Checked.cantTell));
      await pumpApp(tester, demo, place: const DevicesPlace(), sharing: sharing, safety: safety);
      for (final (answer, given) in [('Cancel', 0), ('Show the code', 1)]) {
        await tester.tap(find.text('Pair a phone'));
        await tester.pumpAndSettle();
        expect(find.text('This ${ThisDevice.name} can’t check that it’s you'), findsOne);
        await tester.tap(find.text(answer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(sharing.given, hasLength(given));
      }
    });
  });
}
