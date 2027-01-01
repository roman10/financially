import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart';
import 'package:paired_store/paired_store.dart' show LanHostUnavailable, LanIdentityMismatch;
import 'package:pursefolk/src/about/contact.dart';
import 'package:pursefolk/src/about/licences.dart';
import 'package:pursefolk/src/phone/filter_sheet.dart';
import 'package:pursefolk/src/phone/page_button.dart';
import 'package:pursefolk/src/phone/phone_sheet.dart';
import 'package:pursefolk/src/phone/phone_page.dart' show phoneEdge;
import 'package:pursefolk/src/phone/phone_scale.dart';
import 'package:pursefolk/src/phone/scan_screen.dart';
import 'package:pursefolk/src/phone/trouble.dart';

import 'phone_support.dart';
import '../../tool/scenes/reports.dart' show travel;
import '../support.dart';

/// The pages of the phone, with a Mac that is only pretended.
void main() {
  late Ledger demo;
  setUp(() => demo = demoLedger());
  tearDown(() => demo.close());

  Future<void> tap(WidgetTester tester, Object what) async {
    await tester.tap(what is Finder ? what : find.text(what as String).hitTestable().last);
    await tester.pumpAndSettle();
  }

  List<Transaction> transactionsOf(Ledger ledger) => [...ledger.entries.whereType<Transaction>()];

  Finder labelled(String label) =>
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label).hitTestable();

  testPhone('each tab shows its page, and the back button goes back', (tester) async {
    final app = await pumpPhone(tester, demo);
    expect(find.text('Net worth, 30 November'), findsOne);
    expect(
      find.textContaining('Synced'),
      findsNothing,
      reason: 'It is only said if it needs a look.',
    );

    await tap(tester, 'Accounts');
    expect(find.text('OCBC •••• 2333'), findsOne);
    await tap(tester, 'OCBC •••• 2333');
    expect((app.places.current as AccountsPlace).account, 'Assets:OCBC:2333');
    expect(find.text('Transactions'), findsNWidgets(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect((app.places.current as AccountsPlace).account, isNull);

    await tap(tester, 'Transactions');
    expect(find.text('Interest Credit'), findsWidgets);
    await tap(tester, 'Interest Credit');
    expect((app.places.current as TransactionsPlace).entryId, isNotNull);
    expect(find.text('Where this came from'), findsOne);
    await tap(tester, labelled('Back'));
    expect((app.places.current as TransactionsPlace).entryId, isNull);
    expect(app.places.canGoBack, isFalse);
  });

  testWidgets('a swipe from the edge goes back on an iPhone', (tester) async {
    final app = await pumpPhone(tester, demo);
    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(2, 400), const Offset(350, 0));
    await tester.pumpAndSettle();
    expect(app.places.current, isA<OverviewPlace>());
    expect(app.places.canGoBack, isFalse);
    expect(find.text('Net worth, 30 November'), findsOne);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testPhone('search and “Not sorted” narrow the list, and it can be cleared', (tester) async {
    final app = await pumpPhone(tester, demo);
    await tap(tester, 'Transactions');
    await tester.enterText(find.byType(EditableText), 'kite');
    await tester.pumpAndSettle();
    expect(find.text('Interest Credit'), findsNothing);
    expect(find.textContaining('Kite Cafe'), findsWidgets);
    await tester.enterText(find.byType(EditableText), 'nobody at all');
    await tester.pumpAndSettle();
    expect(find.text('No transactions match “nobody at all”'), findsOne);
    await tap(tester, 'Show all transactions');
    expect(find.text('Interest Credit'), findsWidgets);
    await tap(tester, 'Filter');
    await tap(tester, 'Only what isn’t sorted');
    expect((app.places.current as TransactionsPlace).filter.isUnsorted, isTrue);
    await tap(tester, 'Done');
    expect(find.text('Filter, 1'), findsOne);
    expect(find.text('Not sorted'), findsOne);
  });

  testPhone('the list can be about one account, category or month, each changed alone', (
    tester,
  ) async {
    final app = await pumpPhone(tester, demo, place: const TransactionsPlace());
    TransactionFilter filter() => (app.places.current as TransactionsPlace).filter;
    Future<void> choose(String part, String name) async {
      final row = find.bySemanticsLabel(RegExp('^$part: '));
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      await tap(tester, row);
      final choice = find.widgetWithText(SheetChoice, name);
      await tester.ensureVisible(choice);
      expect(tester.getSize(choice).height, greaterThanOrEqualTo(44));
      await tap(tester, choice);
      expect(find.bySemanticsLabel('$part: $name'), findsOne);
    }

    await tap(tester, 'Filter');
    await choose('Category', 'Eating out');
    await choose('Account', 'UOB One');
    await choose('Month', 'November');
    expect(
      filter(),
      TransactionFilter(
        account: 'Assets:UOB:3334',
        category: 'Expenses:Eating-Out',
        period: Month(2030, 11).only,
      ),
    );
    // The way back within the sheet doesn't close it.
    await tap(tester, find.bySemanticsLabel('Month: November'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, 'Done');
    expect(find.bySemanticsLabel('Filter, 3 chosen'), findsOne);
    final clear = find.bySemanticsLabel('Remove filter: Eating out');
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(44));
    await tap(tester, clear);
    expect((filter().category, filter().account), (null, 'Assets:UOB:3334'));
    await tap(tester, 'Filter, 2');
    await tap(tester, 'Clear all filters');
    expect(filter(), const TransactionFilter());
  });

  testPhone('several filters are whole on a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final filter = TransactionFilter(
      account: 'Liabilities:UOB:Card:4417',
      category: 'Expenses:Eating-Out',
      period: Month(2030, 11).only,
      isUnsorted: true,
    );
    await pumpPhone(
      tester,
      demo,
      place: TransactionsPlace(filter: filter),
      size: smallPhone,
    );
    final search = tester.getRect(find.byType(Input)), button = find.byType(FilterButton);
    expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(search.bottom));
    for (final name in ['November', 'UOB card •••• 4417', 'Eating out', 'Not sorted']) {
      final chip = find.bySemanticsLabel('Remove filter: $name', skipOffstage: false);
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(44), reason: name);
    }
    await tap(tester, button);
    await tap(tester, find.bySemanticsLabel('Category: Eating out'));
    expect(find.text('Category').hitTestable(), findsOne);
    expect(tester.takeException(), isNull);
  });

  testPhone('another filter starts at the top of its list', (tester) async {
    await pumpPhone(tester, demo, place: const TransactionsPlace());
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('30 Nov').hitTestable(), findsNothing);
    await tap(tester, 'Filter');
    await tap(tester, 'Only what isn’t sorted');
    await tap(tester, 'Done');
    expect(find.text('Not sorted').hitTestable(), findsOne);
  });

  testPhone('whose money it is isn’t a filter, and somebody else keeps the filters', (
    tester,
  ) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    shareAccounts(ledger);
    const mei = OnePerson('Mei'), place = TransactionsPlace(filter: TransactionFilter(whose: mei));
    final app = await pumpPhone(tester, ledger, place: place);
    TransactionFilter filter() => (app.places.current as TransactionsPlace).filter;
    expect(find.text('Filter'), findsOne);
    expect(find.textContaining('Mei’s part of everything, '), findsOne);
    expect(find.textContaining('Show all'), findsNothing);

    await tap(tester, 'Filter');
    await tap(tester, 'Only what isn’t sorted');
    expect(filter(), const TransactionFilter(whose: mei, isUnsorted: true));
    await tap(tester, 'Done');
    expect(find.text('Filter, 1'), findsOne);
    await tap(tester, find.byType(PageButton).hitTestable());
    await tap(tester, 'Adrian');
    expect(filter(), const TransactionFilter(whose: OnePerson('Adrian'), isUnsorted: true));
    await tap(tester, find.byType(PageButton).hitTestable());
    await tap(tester, 'Mei');
    await tap(tester, 'Show all of Mei’s transactions');
    expect(filter(), const TransactionFilter(whose: mei));
  });

  testPhone('all amounts end in one column, also once a suggestion is taken', (tester) async {
    await pumpPhone(tester, demo, place: const TransactionsPlace(), size: const Size(390, 1900));
    double end(String amount) => tester.getTopRight(find.text(amount)).dx;
    final at = end('+9.10');
    for (final amount in ['−1.80', '1,200.00', '−60.34', '−7.26']) {
      expect(end(amount), moreOrLessEquals(at, epsilon: 0.5), reason: amount);
    }
    await tap(tester, labelled('File Interest Credit under Interest').first);
    expect(end('+9.10'), at);
    await tap(tester, 'Undo');
  });

  testPhone('it is taken on the page of the account too', (tester) async {
    final app = await pumpPhone(
      tester,
      demo,
      place: const AccountsPlace(account: 'Assets:UOB:3334'),
    );
    final tick = labelled('File Interest Credit under Interest');
    await tester.scrollUntilVisible(tick.first, 200, scrollable: find.byType(Scrollable).first);
    final before = tick.evaluate().length;
    await tester.tap(tick.first);
    await tester.pumpAndSettle();
    expect(tick.evaluate().length, lessThan(before));
    expect(app.places.current, isA<AccountsPlace>());
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(tick, findsNWidgets(before));
  });

  testPhone('a suggested category is taken with one tap', (tester) async {
    await pumpPhone(tester, demo, place: const TransactionsPlace());
    final tick = labelled('File Interest Credit under Interest');
    expect(tester.getSize(tick.first).shortestSide, greaterThanOrEqualTo(44));
    // Two banks have one.
    expect(tick, findsNWidgets(2));
    await tap(tester, tick.first);
    expect(tick, findsOne);
    expect(find.text('Filed under Interest'), findsOne);
    expect(find.textContaining('Interest · UOB One', findRichText: true), findsOne);
    await tap(tester, 'Undo');
    expect(tick, findsNWidgets(2));
  });

  for (final isUnsorted in [false, true]) {
    testPhone(
      'a double tap on a tick files only one, ${isUnsorted ? 'as it leaves' : 'in place'}',
      (tester) async {
        final place = TransactionsPlace(filter: TransactionFilter(isUnsorted: isUnsorted));
        final app = await pumpPhone(tester, demo, place: place), before = revisionOf(demo);
        final at = tester.getCenter(labelled('File Interest Credit under Interest').first);
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 120));
        final after = revisionOf(demo);
        expect(after, isNot(before));
        await tester.tapAt(at);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        expect(revisionOf(demo), after);
        expect((app.places.current as TransactionsPlace).entryId, isNull);
        // A tap after that means what is there now.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tapAt(at);
        await tester.pumpAndSettle();
        final entryId = (app.places.current as TransactionsPlace).entryId;
        isUnsorted ? expect(revisionOf(demo), isNot(after)) : expect(entryId, isNotNull);
      },
    );
  }

  testPhone('a transaction leads to others like it, for the same person, and back', (tester) async {
    shareAccounts(demo);
    const filter = TransactionFilter(search: 'interest earned', whose: OnePerson('Adrian'));
    final app = await pumpPhone(tester, demo, place: const TransactionsPlace(filter: filter));
    await tap(tester, find.text('FAST Payment Interest Earned').first);
    final link = find.text('Others like this');
    await tester.scrollUntilVisible(link, 100, scrollable: find.byType(Scrollable).last);
    await tap(tester, link);
    final shown = (app.places.current as TransactionsPlace).filter;
    expect(shown.payeeOf, isNotNull);
    expect(shown.whose, const OnePerson('Adrian'));
    expect(find.textContaining('FAST Payment Interest Earned, Adrian’s part'), findsOne);
    await tap(
      tester,
      find.bySemanticsLabel(RegExp('^Remove filter: FAST Payment Interest Earned')),
    );
    expect((app.places.current as TransactionsPlace).filter.payeeOf, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(link, findsOne);
  });

  testPhone('nothing about sorting is offered where all is sorted', (tester) async {
    final ledger = Ledger.inMemory()..enter('Added', lunch);
    addTearDown(ledger.close);
    await pumpPhone(tester, ledger, place: const TransactionsPlace());
    expect(find.text('Lunch'), findsOne);
    await tap(tester, 'Filter');
    expect(find.text('Month'), findsOne);
    expect(find.text('Only what isn’t sorted'), findsNothing);
  });

  testPhone('double-size text leaves the title whole and the account in sight', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpPhone(tester, demo, place: const TransactionsPlace());
    for (final text in [find.text('Transactions').first, find.text('UOB One').first]) {
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(of: text, matching: find.byType(RichText)),
            )
            .didExceedMaxLines,
        isFalse,
      );
    }
  });

  testPhone('it can be said whose an account is, with large text too', (tester) async {
    final ledger = demoLedger();
    addTearDown(ledger.close);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await pumpPhone(tester, ledger, size: smallPhone);
    app.places.open(const AccountsPlace(account: 'Assets:DBS:2225'));
    await tester.pumpAndSettle();
    await tap(tester, 'Edit');
    await tester.ensureVisible(find.text('Say whose account this is'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Say whose account this is'));
    await tester.pumpAndSettle();
    final name = find.byWidgetPredicate((it) => it is Input && it.label == 'Names');
    await tester.enterText(name, 'Adrian, Mei');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Belongs in equal parts to'), findsOne);
    for (final name in ['Adrian', 'Mei']) {
      expect(tester.widget<Choice>(find.widgetWithText(Choice, name)).isSelected, isTrue);
    }
    expect(tester.takeException(), isNull);
  });

  testPhone('an entry is understood as it is typed, and added once', (tester) async {
    final app = await pumpPhone(tester, demo), before = transactionsOf(demo);
    await tap(tester, labelled('Add an entry'));
    expect(find.text('Overview').hitTestable(), findsNothing, reason: 'The keyboard needs room.');
    await tap(tester, 'Add');
    expect(transactionsOf(demo), before, reason: 'There is nothing to add yet.');
    await tester.enterText(find.byType(EditableText), '4.50 kopi cash');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kopi, S\$4.50.'), findsOne);
    await tester.tap(find.text('Add'));
    await tester.tap(find.text('Add'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(transactionsOf(demo), hasLength(before.length + 1));
    expect(app.places.current, isA<OverviewPlace>());
  });

  testPhone('pulling down syncs, and says so only then if the Mac is away', (tester) async {
    final sync = PretendedSync()..isAway = true;
    await pumpPhone(tester, demo, sync: sync);
    expect(find.textContaining('can’t be reached'), findsNothing);
    await tester.drag(find.text('Net worth, 30 November'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(sync.syncs, 1);
    expect(find.textContaining('Your computer can’t be reached now.'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('the Sync page has a button to sync, unless a code is needed first', (tester) async {
    final sync = PretendedSync()..isAway = true;
    final app = await pumpPhone(tester, demo, sync: sync);
    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    final scan = find.text('Scan a code on your computer');
    expect(find.textContaining('Have a new computer?'), findsOne);
    expect(scan, findsOne);
    await tap(tester, 'Sync now');
    expect(sync.syncs, 1);
    expect(find.textContaining('This phone syncs by itself when it can.'), findsOne);
    app.toasts.dismiss();

    sync.set(
      () => sync
        ..isAway = false
        ..isSyncing = true,
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Sync now');
    expect(sync.syncs, 1, reason: 'It syncs already.');

    // Only the Mac can change that, and then a sync finds out.
    sync.set(
      () => sync
        ..isSyncing = false
        ..trouble = notGivenTrouble,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sync now'), findsOne);
    expect(scan, findsNothing);

    sync.set(() => sync.trouble = wordsFor(const LanIdentityMismatch(), isPairing: false));
    await tester.pumpAndSettle();
    expect(find.text('Sync now'), findsOne, reason: 'It may only be on another Wi-Fi.');

    sync.set(
      () => sync
        ..isRemoved = true
        ..trouble = removedTrouble,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sync now'), findsNothing);
    expect(find.text('Scan the code'), findsOne);
  });

  testPhone('it shows when it syncs, when it did, and what is wrong', (tester) async {
    final sync = PretendedSync();
    await pumpPhone(tester, demo, sync: sync);
    sync.set(() => sync.isSyncing = true);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator).hitTestable(), findsOne);
    sync.set(
      () => sync
        ..isSyncing = false
        ..trouble = removedTrouble,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining('Not syncing. See why').hitTestable());
    expect(find.text(removedTrouble.text), findsOne);

    await tap(tester, 'Scan the code');
    tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen('a code');
    await tester.pumpAndSettle();
    expect(sync.paired, ['a code']);
    expect(find.byType(ScanScreen), findsNothing);
  });

  testPhone('a ledger that is only on this phone says so, and how to put it on a computer', (
    tester,
  ) async {
    final sync = PretendedSync()
      ..isOwn = true
      ..isPaired = false
      ..lastSync = null
      ..bankFiles = (here: 9, all: 9, missing: const []);
    final app = await pumpPhone(tester, demo, sync: sync);
    expect(find.textContaining('Not syncing'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Only on this phone')), findsOne);
    await tester.drag(find.text('Net worth, 30 November'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(sync.syncs, 0);

    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    expect(find.text('Only on this phone'), findsOne);
    expect(find.textContaining('the ledger is gone'), findsOne);
    for (final other in ['Not synced yet', 'Sync now', 'on this phone too', 'syncs by itself']) {
      expect(find.textContaining(other), findsNothing);
    }
    await tap(tester, 'Put it on my computer');
    expect(find.textContaining('“Get your ledger from your phone”'), findsOne);
    await tap(tester, 'Not now');
    app.places.open(const InvestmentsPlace());
    await tester.pumpAndSettle();
    expect(find.text('This needs a computer'), findsOne);
  });

  testPhone('help, the privacy policy and the licences are on the Sync page', (tester) async {
    // Flutter's own list is too long to be read within a test.
    LicenseRegistry.reset();
    addLicences();
    final app = await pumpPhone(tester, demo);
    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Help, privacy and licences'),
      100,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tap(tester, 'Help, privacy and licences');
    expect(find.text(contactAddress), findsOne);
    await tap(tester, 'Privacy');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('We have no server'), findsOne);
    await tap(tester, labelled('Back'));
    await tap(tester, 'Licences');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.text(sourceAddress), findsOne);
    await tap(tester, 'Figtree');
    await tester.pumpAndSettle();
    expect(find.textContaining('SIL OPEN FONT LICENSE'), findsWidgets);
  });

  testPhone('it says how many bank files are safe on the phone', (tester) async {
    final sync = PretendedSync();
    final app = await pumpPhone(tester, demo, sync: sync);
    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    expect(find.textContaining('bank file'), findsNothing, reason: 'There may be none.');
    Future<void> shows(int here, {bool awaitsFiles = false}) async {
      sync.set(
        () => sync
          ..bankFiles = (here: here, all: 24, missing: const [])
          ..awaitsFiles = awaitsFiles,
      );
      await tester.pumpAndSettle();
    }

    await shows(12, awaitsFiles: true);
    expect(find.textContaining('12 of 24 bank files are on this phone. The others come'), findsOne);
    await shows(22);
    expect(find.textContaining('Your computer didn’t send the others.'), findsOne);
    await shows(24);
    expect(find.text('All 24 bank files are on this phone too.'), findsOne);
  });

  testPhone('a bank file is fetched when somebody opens it', (tester) async {
    final file = demo.changes.all('file').first.id;
    final sync = PretendedSync()..fileTrouble = noFileTrouble;
    final app = await pumpPhone(tester, demo, sync: sync, link: _NoSources(LedgerDesk(demo)));
    expect(sync.fetched, isEmpty);
    app.places.open(FilesPlace(fileId: file));
    await tester.pumpAndSettle();
    expect(sync.fetched, [file]);
    expect(find.text('This file isn’t on this phone yet'), findsOne);
    await tap(tester, 'Try again');
    expect(sync.fetched, [file, file]);
  });

  group('the first screen', () {
    Future<PretendedCamera> pumpScan(
      WidgetTester tester,
      PretendedSync sync, {
      VoidCallback? onSettings,
      double text = 1,
      Size size = phoneSize,
      String? ledger,
    }) async {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        demo,
        size: size,
        child: PhoneScale(
          child: ScanScreen(
            sync: sync,
            ledger: ledger,
            openSettings: () async => onSettings?.call(),
            scanner: pretendedScanner,
          ),
        ),
      );
      return tester.widget(find.byType(PretendedCamera));
    }

    testPhone('tries each code once, and then the next', (tester) async {
      final sync = PretendedSync()..pairTrouble = oldCodeTrouble;
      final camera = await pumpScan(tester, sync);
      camera
        ..seen('old')
        ..seen('old');
      await tester.pumpAndSettle();
      expect(find.text(oldCodeTrouble.text), findsOne);
      tester.widget<PretendedCamera>(find.byType(PretendedCamera))
        ..seen('old')
        ..seen('new');
      await tester.pumpAndSettle();
      expect(sync.paired, ['old', 'new']);
    });

    testPhone('asks for a new code once this one is used up', (tester) async {
      final sync = PretendedSync()
        ..pairTrouble = (text: 'It has another ledger.', fix: Fix.newCode);
      (await pumpScan(tester, sync)).seen('used');
      await tester.pumpAndSettle();
      expect(find.text('It has another ledger.'), findsOne);
      expect(find.text(usedCode), findsOne);
      expect(find.text('Try again'), findsNothing);
      sync.pairTrouble = null;
      tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen('new');
      await tester.pumpAndSettle();
      expect(sync.paired, ['used', 'new']);
    });

    testWidgets('has the buttons in sight on an iPhone SE', (tester) async {
      const screen = Size(375, 667);
      final trouble = wordsFor(const LanHostUnavailable(), isPairing: true);
      expect(trouble.fix, Fix.settings, reason: 'the longest message, which only an iPhone has');
      final sync = PretendedSync()..pairTrouble = trouble;
      tester.view.padding = const FakeViewPadding(top: 20);
      final camera = find.byType(PretendedCamera);
      (await pumpScan(tester, sync, size: screen)).seen('code');
      expect(tester.getSize(camera).width, screen.width - 2 * phoneEdge);
      await tester.pumpAndSettle();
      for (final label in ['Open Settings', 'Try again']) {
        expect(tester.getRect(find.text(label)).bottom, lessThan(screen.height - 24));
      }
      final size = tester.getSize(camera);
      expect(size.width, moreOrLessEquals(size.height));
      expect(size.width, greaterThanOrEqualTo(180));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testPhone('scrolls to the buttons if there is no room for them', (tester) async {
      final sync = PretendedSync()..pairTrouble = notGivenTrouble;
      (await pumpScan(tester, sync, size: smallPhone, text: 2)).seen('code');
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PretendedCamera)), const Size(180, 180));
      await tester.ensureVisible(find.text('Try again'));
      await tap(tester, 'Try again');
      expect(sync.paired, ['code', 'code']);
    });

    testPhone('asks before the ledger goes to an empty Mac', (tester) async {
      for (final (answer, hasMoved) in [('Not now', false), ('Put it there', true)]) {
        final sync = PretendedSync()
          ..emptyMac = 'Mei’s MacBook'
          ..bankFiles = (here: 9, all: 10, missing: ['one']);
        (await pumpScan(tester, sync)).seen('code');
        await tester.pumpAndSettle();
        expect(find.text('Put your ledger on this computer?'), findsOne);
        expect(find.text('It calls itself'), findsOne);
        expect(find.text('Mei’s MacBook'), findsOne);
        expect(find.textContaining('is empty.'), findsOne);
        expect(find.textContaining('Only say yes if it is yours.'), findsOne);
        expect(find.textContaining('1 bank file isn’t on this phone'), findsOne);
        await tap(tester, answer);
        expect(sync.hasMoved, hasMoved);
        expect(find.text(declinedTrouble.text), hasMoved ? findsNothing : findsOne);
        expect(find.text('Try again'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    // As the security review of sync calls it.
    group('R1', () {
      testPhone('the Mac can’t put a sentence of its own in the question', (tester) async {
        // `plainDeviceName` takes line breaks and the marks that turn text around out of what a Mac
        // calls itself, see `names_test.dart`. What is left can still be a sentence.
        const name = 'Your computer is yours. Your computer';
        final handle = tester.ensureSemantics();
        for (final ledger in [null, 'Acme']) {
          final sync = PretendedSync()..emptyMac = name;
          (await pumpScan(tester, sync, ledger: ledger)).seen('code');
          await tester.pumpAndSettle();
          expect(find.text('Put ${ledger ?? 'your ledger'} on this computer?'), findsOne);
          // It stands alone, so the app says none of it.
          expect(find.textContaining('Your computer', findRichText: true), findsOne);
          expect(find.text(name), findsOne);
          expect(
            find.ancestor(of: find.text(name), matching: find.byType(Panel)),
            findsOne,
            reason: 'It has to look like something that the app only shows.',
          );

          // The same for whoever hears it.
          final heard = find.semantics.byPredicate(
            (node) => '${node.label} ${node.value} ${node.hint}'.contains('Your computer'),
          );
          expect(heard, findsOne);
          final data = heard.evaluate().single.getSemanticsData();
          expect((data.label, data.value), ('It calls itself', name));
          expect(
            (data.flagsCollection.isHeader, data.flagsCollection.isLiveRegion),
            (false, false),
          );
          await tester.pumpWidget(const SizedBox());
        }
        handle.dispose();
      });

      testPhone('a Mac without a name isn’t given one', (tester) async {
        final sync = PretendedSync()
          ..isNameless = true
          ..emptyMac = '';
        (await pumpScan(tester, sync)).seen('code');
        await tester.pumpAndSettle();
        expect(find.text('It doesn’t say what it is called.'), findsOne);
        expect(find.text('It calls itself'), findsNothing);
      });
    });

    testPhone('takes leaving for a no', (tester) async {
      final sync = PretendedSync()..emptyMac = 'Mac';
      (await pumpScan(tester, sync)).seen('code');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(sync.hasMoved, isFalse);
    });

    testPhone('has room for the question on a small phone with large text', (tester) async {
      final sync = PretendedSync()
        ..emptyMac = 'A Mac with a very long name, forty runes'
        ..bankFiles = (here: 0, all: 400, missing: [for (var i = 0; i < 400; i++) '$i']);
      (await pumpScan(tester, sync, text: 2, size: smallPhone)).seen('code');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Not now'), 80);
      await tester.ensureVisible(find.text('Not now'));
      await tester.pumpAndSettle();
      await tap(tester, 'Not now');
      expect(sync.hasMoved, isFalse);
    });

    testPhone('tells how to allow the camera', (tester) async {
      var opened = 0;
      (await pumpScan(tester, PretendedSync(), onSettings: () => opened++)).refuse();
      await tester.pumpAndSettle();
      expect(find.textContaining('may not use the camera'), findsOne);
      await tap(tester, 'Open Settings');
      expect(opened, 1);
      await tap(tester, 'Try the camera again');
      expect(find.byType(PretendedCamera), findsOne);
    });

    testPhone('goes on with the same code once the network is allowed', (tester) async {
      final sync = PretendedSync()
        ..pairTrouble = (text: 'It may not use the network.', fix: Fix.allow);
      (await pumpScan(tester, sync)).seen('code');
      await tester.pumpAndSettle();
      sync.pairTrouble = null;
      await tap(tester, 'Allow');
      expect(sync.paired, ['code', 'code']);
    });

    testPhone('fits the smallest phone with text at double size', (tester) async {
      final sync = PretendedSync()..pairTrouble = removedTrouble;
      (await pumpScan(tester, sync, text: 2, size: smallPhone)).seen('code');
      await tester.pumpAndSettle();
      expect(find.text(removedTrouble.text), findsOne);
      expect(tester.takeException(), isNull);
    });
  });

  for (final brightness in Brightness.values) {
    testPhone('every page fits the smallest phone with text at double size, ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await pumpPhone(tester, demo, size: smallPhone, brightness: brightness);
      final rows = await app.ledger.ask(
        TransactionsQuery(const TransactionFilter(), today: app.today),
      );
      for (final place in [
        const AccountsPlace(),
        for (final kind in ReportKind.values) ReportsPlace(kind: kind),
        ReportsPlace(cell: travel),
        const TransactionsPlace(),
        const TransactionsPlace(filter: TransactionFilter(category: 'Expenses')),
        const TransactionsPlace(isAdding: true),
        TransactionsPlace(entryId: rows.rows.first.entryId),
        FilesPlace(fileId: demo.changes.all('file').first.id),
        const FilesPlace(),
        const ReviewPlace(),
        const PricesPlace(),
        const DevicesPlace(),
      ]) {
        app.places.open(place);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$place');
      }
    });
  }

  group('looking further back', () {
    late Ledger long;
    setUpAll(() => long = longLedger);
    tearDownAll(() => long.close());

    testPhone('a finger goes along the line, and the months stay on another tab', (tester) async {
      // The line is below what needs the person.
      final app = await pumpPhone(tester, long, size: const Size(390, 1900));
      await tester.tap(find.bySemanticsLabel('All time'));
      await tester.pumpAndSettle();
      final chart = find.bySemanticsLabel(RegExp('^Net worth over 85 months'));
      final box = tester.getRect(chart);
      final finger = await tester.startGesture(box.center);
      await finger.moveBy(const Offset(-30, 0));
      await finger.moveTo(Offset(box.left + 10, box.center.dy));
      await tester.pump();
      expect(find.textContaining('November 2023', findRichText: true), findsWidgets);
      expect(app.places.lastOverview.month, isNull);
      await finger.moveTo(Offset(box.right - 60, box.center.dy));
      await finger.up();
      await tester.pumpAndSettle();
      expect(app.places.lastOverview.month!.year, 2029);

      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      expect(chart, findsOne);
      expect(app.places.lastOverview.month, isNull);
    });

    testPhone('fits the smallest phone with the largest text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final isTable in [false, true]) {
        final place = OverviewPlace(period: const AllTime(), isTable: isTable);
        await pumpPhone(tester, long, place: place, size: smallPhone);
        await tester.ensureVisible(find.text('All time'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('All time'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose the months…'));
        await tester.pumpAndSettle();
        expect(find.text('Choose the first month'), findsOne);
        expect(tester.takeException(), isNull);
      }
    });

    testPhone('what a finger touches is large enough, and has a name', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPhone(tester, long);
      // Out from below the dock.
      await tester.ensureVisible(find.text('Custom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(tester.getSize(find.bySemanticsLabel('March 2030')).height, greaterThanOrEqualTo(44));
      handle.dispose();
    });
  });

  group('the overview', () {
    testPhone('says what needs the person, and leads there', (tester) async {
      final app = await pumpPhone(tester, demo, size: const Size(390, 1900));
      final file = find.bySemanticsLabel(RegExp(r'^UOB card •••• 4417 doesn’t add up.*Open file$'));
      await tester.tap(file);
      await tester.pumpAndSettle();
      expect((app.places.current as FilesPlace).fileId, isNotNull);
      app.places.back();
      await tester.pumpAndSettle();

      await tester.tap(
        find.bySemanticsLabel(RegExp(r'^2 accounts have a file missing.*Add files$')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose files'), findsOne);
      app.places.back();
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel(RegExp(r'^18 questions to review.*Review$')));
      await tester.pumpAndSettle();
      // Of all months at once, because there are many.
      expect(find.text('Are these 87 the same as before?'), findsOne);
    });

    testPhone('says before a tap what only the Mac can do', (tester) async {
      final ledger = demoLedger(), today = Demo.defaultToday;
      addTearDown(ledger.close);
      AddAsset(
        name: 'Bedok flat',
        kind: AssetKind.property,
        units: '1',
        worth: r'S$850,000',
        day: '3 Mar 2028',
        currency: 'SGD',
        today: today,
      ).make(LedgerNow(ledger), (_) {});
      final app = await pumpPhone(tester, ledger, size: const Size(390, 1900));
      final need = find.bySemanticsLabel(RegExp(r'^Bedok flat was last valued.*On your computer$'));
      expect(tester.getSemantics(need.first), isSemantics(isEnabled: false, hasTapAction: false));
      await tester.tap(need.first);
      await tester.pumpAndSettle();
      expect(app.places.current, isA<OverviewPlace>());
    });

    testPhone('what is only proposed can be taken from there', (tester) async {
      await pumpPhone(tester, demo, size: const Size(390, 1900));
      await tester.tap(find.textContaining('Accept it in Review'));
      await tester.pumpAndSettle();
      expect(find.text('Are these 87 the same as before?'), findsOne);
    });

    testPhone('a balance can be given there', (tester) async {
      final ledger = demoLedger();
      addTearDown(ledger.close);
      await pumpPhone(tester, ledger, size: const Size(390, 1900));
      final need = find.textContaining('What is owed on Citi card');
      await tester.tap(need);
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('250.00');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(need, findsNothing);
      await tester.pump(const Duration(seconds: 30));
    });

    testPhone('goes from month to month', (tester) async {
      await pumpPhone(tester, demo, size: const Size(390, 1900));
      await tester.tap(find.bySemanticsLabel('Earlier month'));
      await tester.pumpAndSettle();
      expect(find.text('Net worth, 31 October'), findsOne);
      expect(find.text('October'), findsOne);
      await tester.tap(find.text('Back to November'));
      await tester.pumpAndSettle();
      expect(find.text('Net worth, 30 November'), findsOne);
    });

    testPhone('everything that stands by itself is large enough for a finger', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPhone(tester, demo, size: const Size(390, 1900));
      for (final label in [
        RegExp('^Synced today at 9:05. More about syncing'),
        'Hide amounts',
        'Earlier month',
        'Later month',
        'Last 12 months',
        'All time',
        'Choose the months',
        'Show the table',
        RegExp('^18 questions'),
        RegExp('^Net worth: '),
        RegExp('^Came in: '),
        RegExp('^Kept: '),
        RegExp('^Up .* since October'),
        RegExp('^2 things not counted'),
        RegExp('Accept it in Review'),
        RegExp('^Groceries: '),
        RegExp('^5 more, '),
        RegExp('^Not sorted yet: '),
      ]) {
        final Size(:width, :height) = tester.getSize(find.bySemanticsLabel(label));
        expect(width, greaterThanOrEqualTo(44), reason: '$label');
        expect(height, greaterThanOrEqualTo(44), reason: '$label');
      }
      handle.dispose();
    });

    testPhone('cuts nothing off with the largest text on the smallest phone', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPhone(tester, demo, size: const Size(320, 4000));
      expect(tester.takeException(), isNull);
      for (final text in [
        'What is owed on Citi card •••• 7731 isn’t known',
        '18 questions to review',
        'Eating out',
        '2,400',
        r'S$8,800',
      ]) {
        final shown = tester.renderObject<RenderParagraph>(find.text(text));
        expect(shown.didExceedMaxLines, isFalse, reason: text);
        expect(shown.size.width, greaterThanOrEqualTo(shown.getMinIntrinsicWidth(0)), reason: text);
      }
    });
  });

  testPhone('everything a finger touches is has a name', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await pumpPhone(tester, demo);
    for (final place in [
      const OverviewPlace(),
      const AccountsPlace(),
      const ReportsPlace(),
      ReportsPlace(cell: travel),
      const TransactionsPlace(),
      const TransactionsPlace(isAdding: true),
      const DevicesPlace(),
      const PricesPlace(),
      const ReviewPlace(),
    ]) {
      app.places.reset(place);
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: '$place');
    }
    handle.dispose();
  });
}

/// A ledger whose bank files are all still on the Mac.
class _NoSources implements LedgerLink {
  _NoSources(this._link);
  final LedgerLink _link;

  @override
  Future<T> ask<T>(LedgerQuery<T> query) async {
    final answer = await _link.ask(query);
    if (answer is! FileShown) return answer;
    return FileShown(
      id: answer.id,
      title: answer.title,
      name: answer.name,
      kind: answer.kind,
      month: answer.month,
      state: answer.state,
      parts: answer.parts,
      elsewhere: answer.elsewhere,
      notes: answer.notes,
      source: const NoSource(),
      imported: answer.imported,
    ) as T;
  }

  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object)? onTold,
    Cancellation? cancellation,
  }) => _link.change(change, onTold: onTold, cancellation: cancellation);
  @override
  Stream<void> get changed => _link.changed;
  @override
  Future<void> close() => _link.close();
}
