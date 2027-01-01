import 'package:material_ui/material_ui.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/phone/ledger_choice.dart';
import 'package:pursefolk/src/phone/page_button.dart';
import 'package:pursefolk/src/phone/trouble.dart';
import 'package:pursefolk/src/phone/whose_choice.dart';

import '../contrast.dart';
import '../support.dart';
import 'phone_support.dart';

/// Which of several ledgers is on the phone's screen, and where an entry goes.
void main() {
  late Ledger demo, other;
  late PretendedLedgers phones;
  setUp(() {
    demo = demoLedger();
    other = demoLedger();
    phones = PretendedLedgers(PretendedLedgers.familyAndCompany, {'b': other});
  });
  tearDown(() {
    demo.close();
    other.close();
  });

  Future<void> tap(WidgetTester tester, Object what) async {
    await tester.tap(what is Finder ? what : find.text(what as String).hitTestable().last);
    await tester.pumpAndSettle();
  }

  /// The button at the top of a main page, whose label has [words].
  Finder labelled(String words) => find
      .byWidgetPredicate((it) => it is Pressable && (it.label?.contains(words) ?? false))
      .hitTestable();

  int count(Ledger ledger) => ledger.entries.whereType<Transaction>().length;

  testPhone('only the Sync page speaks of others while there is one', (tester) async {
    phones.ledgers = [phones.ledgers.first];
    final app = await pumpPhone(tester, demo, phones: phones);
    expect(find.byType(LedgerPill), findsNothing);
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    expect(find.byType(LedgerPill), findsNothing);
    expect(find.text('Add').hitTestable(), findsOne);
  });

  testPhone('the Sync page says how to get another, while there is one and all is well', (
    tester,
  ) async {
    final all = phones.ledgers, sync = PretendedSync(), hint = find.textContaining('Want another');
    phones.ledgers = [all.first];
    final app = await pumpPhone(tester, demo, phones: phones, sync: sync);
    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    expect(hint, findsOne);
    sync.set(() => sync.trouble = notGivenTrouble);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    sync.set(() => sync.trouble = null);
    phones
      ..ledgers = all
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
  });

  testPhone('it says how to get another where they are switched, not for an entry', (tester) async {
    final app = await pumpPhone(tester, demo, phones: phones);
    final hint = find.textContaining('To add a ledger, make it on your computer');
    await tap(tester, find.byType(PageButton).hitTestable());
    expect(hint, findsOne);
    await tap(tester, 'Family');
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    await tap(tester, find.byType(LedgerPill).hitTestable());
    expect(find.text('Acme').hitTestable(), findsWidgets);
    expect(hint, findsNothing);
  });

  testPhone('every main page says which one it is, and another can be chosen', (tester) async {
    await pumpPhone(tester, demo, phones: phones);
    for (final tab in ['Overview', 'Accounts', 'Transactions', 'Reports']) {
      await tap(tester, tab);
      expect(labelled('Ledger: Family'), findsOne, reason: tab);
    }
    await tap(tester, labelled('Ledger: Family'));
    expect(find.text('Your ledgers'), findsOne);
    expect(find.text('Synced today at 9:05').hitTestable(), findsWidgets);
    await tap(tester, 'Acme');
    expect(phones.switched, ['b']);
    expect(find.text('Your ledgers'), findsNothing);
  });

  testPhone('it says why another one can’t be opened', (tester) async {
    await pumpPhone(tester, demo, phones: phones);
    phones.trouble = const LedgerTrouble('Its disk is full.');
    await tap(tester, labelled('Ledger: Family'));
    await tap(tester, 'Acme');
    expect(find.text('Its disk is full.'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('an entry goes to the one that was chosen, and only there', (tester) async {
    final app = await pumpPhone(tester, demo, phones: phones);
    final before = (count(demo), count(other));
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '4.50 kopi cash');
    await tester.pumpAndSettle();
    expect(find.text('Add to Family'), findsOne);
    await tap(tester, find.byType(LedgerPill).hitTestable());
    await tap(tester, 'Acme');
    expect(find.textContaining('Kopi, S\$4.50.'), findsOne, reason: 'The line stays.');
    await tester.tap(find.text('Add to Acme'));
    await tester.tap(find.text('Add to Acme'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect((count(demo), count(other)), (before.$1, before.$2 + 1));
    expect(find.textContaining('Acme: Kopi'), findsOne);
    expect(phones.givenBack, ['b to sync']);
    expect(app.places.current, isA<OverviewPlace>());
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('nothing goes into one that hasn’t come from the Mac yet', (tester) async {
    phones.hasOthers = false;
    final app = await pumpPhone(tester, demo, phones: phones), before = count(other);
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    await tap(tester, find.byType(LedgerPill).hitTestable());
    await tap(tester, 'Acme');
    expect(find.textContaining('Acme isn’t on this phone yet.'), findsOne);
    expect(find.text('Add to Family'), findsOne);
    expect((phones.givenBack.single, count(other)), ('b', before));
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('whoever leaves without adding gives the other one back', (tester) async {
    final app = await pumpPhone(tester, demo, phones: phones);
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    await tap(tester, find.byType(LedgerPill).hitTestable());
    await tap(tester, 'Acme');
    await tap(tester, find.byType(LedgerPill).hitTestable());
    await tap(tester, 'Family');
    expect(phones.givenBack, ['b']);
    await tap(tester, find.byType(LedgerPill).hitTestable());
    await tap(tester, 'Acme');
    app.places.back();
    await tester.pumpAndSettle();
    expect(phones.givenBack, ['b', 'b']);
  });

  testPhone('one that the Mac took away can be removed, others can’t', (tester) async {
    final sync = PretendedSync();
    final app = await pumpPhone(tester, demo, phones: phones, sync: sync);
    app.places.open(const DevicesPlace());
    await tester.pumpAndSettle();
    expect(find.text('Sync Family'), findsOne);
    expect(find.text('Remove Family from this phone'), findsNothing);
    sync.set(() => sync.trouble = notGivenTrouble);
    await tester.pumpAndSettle();
    await tap(tester, 'Remove Family from this phone');
    await tap(tester, 'Cancel');
    expect(phones.removed, isEmpty);
    await tap(tester, 'Remove Family from this phone');
    await tap(tester, 'Remove');
    expect(phones.removed, ['first']);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  for (final brightness in Brightness.values) {
    testPhone('fits the smallest phone with double text, ${brightness.name}', (tester) async {
      final handle = tester.ensureSemantics();
      phones.ledgers = [
        for (var i = 0; i < 12; i++)
          NamedLedger(id: '$i', name: 'Heron and Kite Trading $i', kind: LedgerKind.company),
      ];
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await pumpPhone(
        tester,
        demo,
        phones: phones,
        size: smallPhone,
        brightness: brightness,
      );
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textStandsOut));
      }

      await check();
      await tap(tester, find.byType(PageButton).hitTestable());
      await check();
      await tester.ensureVisible(find.text('Heron and Kite Trading 11'));
      await tester.pumpAndSettle();
      await tap(tester, 'Heron and Kite Trading 11');
      expect(phones.switched, ['11']);
      app.places.open(const TransactionsPlace(isAdding: true));
      await tester.pumpAndSettle();
      expect(find.byType(LedgerPill).hitTestable(), findsOne);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  }

  group('the top of the main pages', () {
    const tabs = ['Overview', 'Accounts', 'Transactions', 'Reports'];
    final names = find.byType(Segmented<Whose>).hitTestable();
    final button = find.byType(PageButton).hitTestable();
    final eye = find.byType(AmountsEye).hitTestable();
    Whose whose(App app) => switch (app.places.current) {
      OverviewPlace(:final whose) ||
      AccountsPlace(:final whose) ||
      ReportsPlace(:final whose) => whose,
      TransactionsPlace(:final filter) => filter.whose,
      final other => throw StateError('$other'),
    };

    testPhone('it leads to the Sync page at once while there is nothing to choose', (tester) async {
      final app = await pumpPhone(tester, demo);
      for (final tab in tabs) {
        await tap(tester, tab);
        expect(names, findsNothing, reason: tab);
        await tap(tester, button);
        expect(app.places.current, isA<DevicesPlace>(), reason: tab);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });

    testPhone('nobody is there to choose before somebody owns something', (tester) async {
      await pumpPhone(tester, demo, phones: phones);
      await tap(tester, button);
      expect(find.text('Your ledgers'), findsOne);
      expect(find.text('Whose money'), findsNothing);
    });

    for (final isMany in [false, true]) {
      final how = isMany ? 'several ledgers' : 'one ledger';
      testPhone('the eye and the button are in the same place of each, with $how', (tester) async {
        shareAccounts(demo);
        await pumpPhone(tester, demo, phones: isMany ? phones : null);
        final eyes = <Rect>{}, buttons = <Rect>{};
        for (final tab in tabs) {
          await tap(tester, tab);
          expect(names, findsNothing, reason: tab);
          expect(eye, findsOne, reason: tab);
          eyes.add(tester.getRect(eye));
          buttons.add(tester.getRect(button));
          final title = tester.getRect(find.text(tab).hitTestable().first);
          expect(eyes.last.center.dy, moreOrLessEquals(title.center.dy, epsilon: 1), reason: tab);
          expect(title.right, lessThanOrEqualTo(eyes.last.left), reason: tab);
        }
        expect(eyes, hasLength(1));
        expect(buttons, hasLength(1));
        expect(eyes.single.size, const Size(44, 44));
        expect(buttons.single.size, const Size(44, 44));
        expect(buttons.single.right, 376, reason: 'What is seen of it ends 6 before that.');
        expect(eyes.single.right, buttons.single.left);
      });
    }

    testPhone('somebody is chosen for the page as it is now, and stays', (tester) async {
      shareAccounts(demo);
      final app = await pumpPhone(tester, demo, phones: phones);
      await tap(tester, 'Reports');
      app.places.replace(const ReportsPlace(kind: ReportKind.income));
      await tester.pumpAndSettle();
      await tap(tester, labelled('Whose money: Everyone. Ledger: Family. Synced today'));
      expect(find.text('Whose money'), findsOne);
      await tap(tester, 'Mei');
      expect(find.text('Whose money'), findsNothing);
      expect(whose(app), const OnePerson('Mei'));
      expect((app.places.current as ReportsPlace).kind, ReportKind.income);
      await tap(tester, 'Overview');
      expect(whose(app), const OnePerson('Mei'));

      final before = tester.getRect(button);
      await tester.dragFrom(const Offset(195, 600), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getRect(button), before);
      await tap(tester, labelled('Whose money: Mei'));
      await tap(tester, 'Everyone');
      expect(whose(app), const Everyone());
    });

    testPhone('each says in words whose money it is about', (tester) async {
      shareAccounts(demo);
      final app = await pumpPhone(tester, demo);
      const mei = OnePerson('Mei');
      for (final place in const [
        OverviewPlace(whose: mei),
        AccountsPlace(whose: mei),
        ReportsPlace(whose: mei),
        ReportsPlace(whose: mei, kind: ReportKind.assets),
        TransactionsPlace(filter: TransactionFilter(whose: mei)),
        TransactionsPlace(
          filter: TransactionFilter(whose: mei, category: 'Expenses'),
        ),
        TransactionsPlace(
          filter: TransactionFilter(whose: mei, search: 'nobody'),
        ),
        TransactionsPlace(
          filter: TransactionFilter(whose: mei, account: 'Assets:None'),
        ),
      ]) {
        app.places.reset(place);
        await tester.pumpAndSettle();
        final said = find.textContaining('Mei’s').hitTestable();
        expect(said, findsWidgets, reason: '$place');
        expect(tester.getRect(said.first).top, lessThan(260), reason: '$place');
      }
    });

    testPhone('the sheet leads to whose each account is and to the Sync page', (tester) async {
      shareAccounts(demo);
      final app = await pumpPhone(tester, demo, phones: phones);
      for (final (text, place) in [
        ('Say whose each account is', isA<OwnersPlace>()),
        ('Your computer and prices', isA<DevicesPlace>()),
      ]) {
        await tap(tester, button);
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tap(tester, text);
        expect(app.places.current, place);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(app.places.current, isA<OverviewPlace>());
      }
    });

    testPhone('the sheet speaks of the lock if the phone can have one', (tester) async {
      shareAccounts(demo);
      final safety = Safety.passing();
      await safety.load();
      await pumpPhone(tester, demo, phones: phones, safety: safety);
      await tap(tester, button);
      expect(find.text('Your computer, prices and app lock'), findsOne);
    });

    testPhone('it says on each what keeps the phone from syncing, and leads there', (tester) async {
      shareAccounts(demo);
      final sync = PretendedSync(),
          said = find.textContaining('Not syncing. See why').hitTestable();
      final app = await pumpPhone(tester, demo, sync: sync);
      expect(said, findsNothing);
      sync.set(() => sync.isAway = true);
      await tester.pumpAndSettle();
      expect(said, findsNothing, reason: 'That is normal.');

      sync.set(() => sync.trouble = removedTrouble);
      await tester.pumpAndSettle();
      for (final tab in tabs) {
        await tap(tester, tab);
        expect(said, findsOne, reason: tab);
        expect(labelled('Whose money: Everyone. Not syncing'), findsOne, reason: tab);
      }
      await tap(tester, button);
      expect(find.text('Not syncing').hitTestable(), findsOne);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, said);
      expect(app.places.current, isA<DevicesPlace>());
    });

    testPhone('nothing moves while it syncs', (tester) async {
      final sync = PretendedSync(), line = find.byType(LinearProgressIndicator).hitTestable();
      await pumpPhone(tester, demo, sync: sync);
      final worth = find.text('Net worth, 30 November'), before = tester.getRect(worth);
      expect(line, findsNothing);
      sync.set(() => sync.isSyncing = true);
      await tester.pump();
      expect(line, findsOne);
      expect(tester.getRect(worth), before);
      expect(labelled('Syncing…'), findsOne);
      sync.set(() => sync.isSyncing = false);
      await tester.pump();
      expect(line, findsNothing);
    });

    testPhone('a page that another one led to has the names in it', (tester) async {
      shareAccounts(demo);
      final app = await pumpPhone(tester, demo, phones: phones);
      app.places.open(const TransactionsPlace(filter: TransactionFilter(whose: OnePerson('Mei'))));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Back').hitTestable(), findsOne);
      expect(names, findsOne);
      expect(button, findsNothing);
      expect(eye, findsOne);
    });

    testPhone('names that don’t fit there are in a sheet', (tester) async {
      const long = ['Adrian Featherstonehaugh', 'Mei Lin-Hohenberg', 'Theo'];
      shareAccounts(demo, people: long);
      final app = await pumpPhone(tester, demo);
      app.places.open(const TransactionsPlace());
      await tester.pumpAndSettle();
      expect(names, findsNothing);
      await tap(tester, find.byType(WhoseButton).hitTestable());
      await tap(tester, 'Mei Lin-Hohenberg');
      expect(whose(app), OnePerson(long[1]));
    });

    testPhone('somebody who owns nothing any more isn’t there to choose', (tester) async {
      shareAccounts(demo);
      const gone = OverviewPlace(whose: OnePerson('Grandma'));
      await pumpPhone(tester, demo, phones: phones, place: gone);
      await tap(tester, labelled('Whose money: Everyone'));
      expect(find.text('Grandma'), findsNothing);
    });

    testPhone('nothing is cut off on the smallest phone with long names and large text', (
      tester,
    ) async {
      const people = ['Adrian Featherstonehaugh', 'Mei', 'Theo'];
      shareAccounts(demo, people: people);
      phones.ledgers = const [
        NamedLedger(id: 'a', name: 'The Featherstonehaugh family', kind: LedgerKind.household),
        NamedLedger(id: 'b', name: 'Acme', kind: LedgerKind.company),
      ];
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final sync = PretendedSync()..trouble = removedTrouble;
        for (final (title, place) in [
          ('Overview', OverviewPlace(whose: OnePerson(people.first))),
          ('Accounts', AccountsPlace(whose: OnePerson(people.first))),
          ('Reports', ReportsPlace(whose: OnePerson(people.first))),
          (
            'Transactions',
            TransactionsPlace(filter: TransactionFilter(whose: OnePerson(people.first))),
          ),
        ]) {
          final why = '$title at $scale';
          await pumpPhone(tester, demo, phones: phones, sync: sync, place: place, size: smallPhone);
          expect(tester.takeException(), isNull, reason: why);
          final at = tester.getRect(find.text(title).hitTestable().first);
          final right = tester.getRect(button), left = tester.getRect(eye);
          expect(at.right, lessThanOrEqualTo(scale == 1 ? left.left : 306), reason: why);
          if (scale == 2) expect(left.top, greaterThanOrEqualTo(at.bottom), reason: why);
          expect(right.right, moreOrLessEquals(306), reason: why);
          expect(right.size, within(distance: 0.01, from: const Size(44, 44)), reason: why);
          expect(find.textContaining('Not syncing. See why').hitTestable(), findsOne, reason: why);
        }
        await tap(tester, button);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('Theo'));
        await tester.pumpAndSettle();
        await tap(tester, 'Theo');
      }
    });
  });

  test('the first letters of a name tell it from the others', () {
    String of(String name, List<String> among) => initialsOf(name, among: among);
    expect(of('Mei', ['Adrian', 'Mei']), 'M');
    expect(
      [
        for (final it in ['Ming', 'Mia']) of(it, ['Ming', 'Mia']),
      ],
      ['MN', 'MA'],
    );
    const lins = ['Mei Lin', 'Mei Tan'];
    expect([for (final it in lins) of(it, lins)], ['ML', 'MT']);
    const inside = ['Mei', 'Meiling'];
    expect([for (final it in inside) of(it, inside)], ['ME', 'ML']);
    expect(of('é', ['é', 'Émile']), 'É');
    expect(of(' ', [' ']), '·');
  });
}
