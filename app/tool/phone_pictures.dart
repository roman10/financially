import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/ledger/ledgers.dart';
import 'package:pursefolk/src/about/licences.dart';
import 'package:pursefolk/src/phone/begin_screen.dart';
import 'package:pursefolk/src/phone/filter_sheet.dart';
import 'package:pursefolk/src/phone/ledger_choice.dart';
import 'package:pursefolk/src/phone/page_button.dart';
import 'package:pursefolk/src/phone/phone_frame.dart';
import 'package:pursefolk/src/phone/phone_scale.dart';
import 'package:pursefolk/src/phone/phone_start.dart' show filesWait;
import 'package:pursefolk/src/phone/scan_screen.dart';
import 'package:pursefolk/src/phone/trouble.dart';
import 'package:pursefolk/src/pursefolk.dart';
import 'package:pursefolk/src/safety/allow.dart';
import 'package:pursefolk/src/safety/device_check.dart';

import '../../packages/importer/test/pdf_test.dart' show cards;
import '../../packages/views/test/unknown_banks.dart';
import '../test/files_support.dart';
import '../test/phone/import_support.dart';
import '../test/phone/phone_support.dart';
import 'scenes/reports.dart' show companyLedger, rent, travel;

final _harbour = [
  for (final MapEntry(key: name, value: text) in harbourTrust(months: 12).entries)
    (name: name, bytes: utf8.encode(text)),
];
final _card = (name: 'export.csv', bytes: utf8.encode(lanternCard));
final _demo = Demo(months: 3);

class _NoStore implements SafetyStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String kept) async {}
}

const _longLedgers = [
  NamedLedger(id: 'first', name: 'The Featherstonehaugh family', kind: LedgerKind.household),
  NamedLedger(id: 'b', name: 'Acme Holdings International', kind: LedgerKind.company),
];

/// Makes a picture of each page of the phone, in light and dark. See the README.
///
///     flutter test tool/phone_pictures.dart --dart-define=to=/a/folder
void main() {
  const to = String.fromEnvironment('to'), only = String.fromEnvironment('only');
  const size = Size(
    1.0 * int.fromEnvironment('width', defaultValue: 390),
    1.0 * int.fromEnvironment('height', defaultValue: 844),
  );
  // As a person can choose it in the settings of the phone, in percent.
  const text = int.fromEnvironment('text', defaultValue: 100) / 100;
  late Ledger demo;
  setUpAll(() {
    if (to.isEmpty) throw ArgumentError('Give a folder with --dart-define=to=/a/folder.');
    Directory(to).createSync(recursive: true);
    demo = demoLedger();
  });
  tearDownAll(() => demo.close());

  Future<void> type(WidgetTester tester, String line) async {
    await tester.enterText(find.byType(EditableText), line);
  }

  final scenes = <String, Future<void> Function(WidgetTester, Brightness)>{
    for (final (name, place) in [
      ('overview', const OverviewPlace()),
      ('accounts', const AccountsPlace()),
      ('account', const AccountsPlace(account: 'Liabilities:UOB:Card:4417')),
      ('reports', const ReportsPlace()),
      ('reports-income', const ReportsPlace(kind: ReportKind.income)),
      ('reports-assets', const ReportsPlace(kind: ReportKind.assets)),
      ('reports-month', ReportsPlace(month: Month(2030, 8))),
      ('reports-assets-month', ReportsPlace(kind: ReportKind.assets, month: Month(2030, 8))),
      ('overview-month', OverviewPlace(month: Month(2029, 12))),
      ('reports-line', ReportsPlace(cell: travel)),
      ('reports-line-all', const ReportsPlace(cell: rent)),
      ('transactions', const TransactionsPlace()),
      ('filtered', const TransactionsPlace(filter: TransactionFilter(category: 'Expenses'))),
      ('add', const TransactionsPlace(isAdding: true)),
      ('sync', const DevicesPlace()),
    ])
      name: (tester, brightness) async {
        final app = await pumpPhone(tester, demo, size: size, brightness: brightness);
        const {'add', 'sync', 'account'}.contains(name)
            ? app.places.open(place)
            : app.places.reset(place);
        await tester.pumpAndSettle();
        if (name == 'add') await type(tester, '4.50 kopi cash');
      },
    for (final (name, place) in [
      ('company-overview', const OverviewPlace()),
      ('company-accounts', const AccountsPlace()),
      ('company-reports', const ReportsPlace()),
      ('company-reports-income', const ReportsPlace(kind: ReportKind.income)),
      ('company-reports-assets', const ReportsPlace(kind: ReportKind.assets)),
      ('company-settings', const DevicesPlace()),
    ])
      name: (tester, brightness) async {
        final ledger = companyLedger();
        addTearDown(ledger.close);
        final app = await pumpPhone(tester, ledger, size: size, brightness: brightness);
        app.places.reset(place);
        await tester.pumpAndSettle();
        if (name.startsWith('company-reports-')) {
          await tester.drag(find.byType(ListView), const Offset(0, -500));
        }
        if (name == 'company-settings') {
          final link = find.text('Reporting currency and financial year');
          await tester.ensureVisible(link);
          await tester.pumpAndSettle();
          await tester.tap(link);
        }
      },
    // Only the accounts that need a look, of everyone and of one person.
    for (final name in ['accounts-look', 'accounts-look-person'])
      name: (tester, brightness) async {
        final ledger = demoLedger(), isOne = name == 'accounts-look-person';
        addTearDown(ledger.close);
        if (isOne) shareAccounts(ledger);
        final app = await pumpPhone(tester, ledger, size: size, brightness: brightness);
        app.places.reset(AccountsPlace(whose: isOne ? const OnePerson('Mei') : const Everyone()));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Show'));
      },
    for (final (name, place) in [
      ('overview-years', const OverviewPlace(period: AllTime())),
      ('overview-years-table', const OverviewPlace(period: AllTime(), isTable: true)),
      ('overview-years-choose', const OverviewPlace(period: AllTime())),
      ('overview-years-own', OverviewPlace(period: Between(Month(2027, 3), Month(2028, 8)))),
    ])
      name: (tester, brightness) async {
        await pumpPhone(tester, longLedger, place: place, size: size, brightness: brightness);
        if (name != 'overview-years-choose') return;
        // It is in a menu if the text is large.
        final isMenu = find.text('Custom').evaluate().isEmpty;
        final button = find.text(isMenu ? 'All time' : 'Custom');
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        if (!isMenu) return;
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose the months…'));
      },
    // Several filters at once, their sheet, and one of its lists. With somebody chosen too.
    for (final name in [
      'filters',
      'filters-person',
      'filters-none',
      'filters-sheet',
      'filters-sheet-none',
      'filters-choose',
    ])
      name: (tester, brightness) async {
        final ledger = demoLedger(), isOne = name == 'filters-person';
        addTearDown(ledger.close);
        if (isOne) shareAccounts(ledger);
        final app = await pumpPhone(tester, ledger, size: size, brightness: brightness);
        app.places.reset(
          TransactionsPlace(
            filter: TransactionFilter(
              account: name == 'filters-sheet-none' ? null : 'Liabilities:UOB:Card:4417',
              category: name == 'filters-sheet-none' ? null : 'Expenses:Eating-Out',
              period: name == 'filters-sheet-none' ? null : Month(2030, 11).only,
              isUnsorted: name != 'filters-sheet-none',
              search: name == 'filters-none' ? 'nobody' : '',
              whose: isOne ? const OnePerson('Mei') : const Everyone(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (name != 'filters-choose' && !name.startsWith('filters-sheet')) return;
        await tester.tap(find.byType(FilterButton).hitTestable());
        await tester.pumpAndSettle();
        if (name == 'filters-choose') await tester.tap(find.text('Category'));
      },
    for (final name in ['transaction', 'transaction-payee'])
      name: (tester, brightness) async {
        const filter = TransactionFilter(search: 'orchid cabs 20.17');
        const place = TransactionsPlace(filter: filter);
        await pumpPhone(tester, demo, place: place, size: size, brightness: brightness);
        Future<void> open(String text) async {
          final scrollable = find.byWidgetPredicate(
            (it) => it is Scrollable && it.axisDirection == AxisDirection.down,
          );
          // The other scrollables are fields to type in.
          final list = find.ancestor(of: find.byType(Viewport), matching: scrollable);
          await tester.scrollUntilVisible(find.text(text), 100, scrollable: list.last);
          await tester.ensureVisible(find.text(text));
          await tester.pumpAndSettle();
          await tester.tap(find.text(text));
          await tester.pumpAndSettle();
        }

        await open('Orchid Cabs Singapore');
        if (name == 'transaction-payee') await open('Others like this');
      },
    // The dock after somebody scrolled down.
    for (final (name, place) in [
      ('folded', const TransactionsPlace()),
      ('reports-folded', const ReportsPlace()),
    ])
      name: (tester, brightness) async {
        await pumpPhone(tester, demo, place: place, size: size, brightness: brightness);
        await tester.dragFrom(size.center(Offset.zero), const Offset(0, -160));
      },
    // What was typed lately, from the held button, also of a folded dock, and on the page.
    for (final name in ['again', 'again-folded', 'again-page'])
      name: (tester, brightness) async {
        const place = TransactionsPlace();
        final app = await pumpPhone(tester, demo, place: place, size: size, brightness: brightness);
        if (name == 'again-page') {
          return app.places.open(const TransactionsPlace(isAdding: true));
        }
        if (name == 'again-folded') {
          await tester.dragFrom(size.center(Offset.zero), const Offset(0, -160));
          await tester.pumpAndSettle();
        }
        await tester.longPress(find.bySemanticsLabel('Add an entry'));
      },
    'detail': (tester, brightness) async {
      final app = await pumpPhone(tester, demo, size: size, brightness: brightness);
      app.places.reset(const TransactionsPlace());
      await tester.pumpAndSettle();
      final list = await app.ledger.ask(
        TransactionsQuery(const TransactionFilter(), today: app.today),
      );
      app.places.open(TransactionsPlace(entryId: list.rows[4].entryId));
    },
    'file': (tester, brightness) async {
      final app = await pumpPhone(tester, demo, size: size, brightness: brightness);
      final file = demo.changes.all('file').first.id;
      app.places.open(FilesPlace(fileId: file, line: 9));
    },
    'files': (tester, brightness) async {
      final app = await pumpPhone(tester, demo, size: size, brightness: brightness);
      app.places.open(const FilesPlace());
    },
    // An import, from the first file to what came of it.
    for (final (name, files) in [
      ('import', _demo.files.where((file) => file.name.contains('uob-one')).take(1)),
      ('import-many', _demo.files),
      ('import-reading', _demo.files),
      ('import-account', [mine, hers]),
      ('import-naming', [mine, hers]),
      ('import-answered', [mine, hers, odd]),
      ('import-odd', [odd]),
      ('import-password', [locked('cards.pdf', cards, 'kite'), ..._demo.files.take(1)]),
      ('import-wrong', [locked('cards.pdf', cards, 'kite')]),
      ('import-layout', _harbour.take(1)),
      ('import-layout-many', _harbour),
      ('import-layout-card', [_card]),
      ('import-failed', _demo.files.take(1)),
      ('import-ledger', _demo.files.take(1)),
      ('import-elsewhere', _demo.files.take(1)),
    ])
      name: (tester, brightness) async {
        final own = Ledger.inMemory(), acme = Ledger.inMemory();
        addTearDown(own.close);
        addTearDown(acme.close);
        final isSeveral = const {'import-ledger', 'import-elsewhere'}.contains(name);
        if (isSeveral) await give(tester, own, [mine]);
        final app = await pumpPhone(
          tester,
          own,
          sync: PretendedSync()..sendsFiles = true,
          phones: isSeveral ? LedgersInMemory({'b': acme}) : null,
          size: size,
          brightness: brightness,
        );
        app.places.open(const FilesPlace());
        final TakenFiles(:paths) = copies([...files]);
        final failed = name == 'import-failed' ? 1 : 0;
        unawaited(app.imports.take(TakenFiles.copied(paths, failed: failed)));
        if (name == 'import-reading') {
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 200));
          }
          return;
        }
        await settle(tester, app);
        Future<void> choose(String text) async {
          await tester.ensureVisible(find.text(text));
          await tester.pumpAndSettle();
          await tester.tap(find.text(text));
          if (name != 'import-naming') await settle(tester, app);
        }

        if (name == 'import-naming') await choose('Another account…');
        if (name == 'import-wrong') {
          await tester.enterText(find.byType(EditableText), 'Kite 2030');
          await tester.pump();
          await choose('Open');
        }
        if (name == 'import-answered') await choose('HSBC');
        if (name == 'import-elsewhere') await choose('Acme');
      },
    for (final name in ['prices', 'prices-off', 'prices-several'])
      name: (tester, brightness) async {
        final ledger = demoLedger()..enter('Added dollars', dollars);
        addTearDown(ledger.close);
        final app = await pumpPhone(
          tester,
          ledger,
          phones: name == 'prices-several' ? PretendedLedgers() : null,
          size: size,
          brightness: brightness,
        );
        if (name == 'prices-off') await app.ledger.change(const FetchRates(isOn: false));
        app.toasts.dismiss();
        app.places.open(const PricesPlace());
      },
    'trouble': (tester, brightness) async {
      final sync = PretendedSync()..trouble = removedTrouble;
      final app = await pumpPhone(tester, demo, sync: sync, size: size, brightness: brightness);
      app.places.open(const DevicesPlace());
    },
    'trouble-overview': (tester, brightness) async {
      final ledger = demoLedger(), sync = PretendedSync()..trouble = removedTrouble;
      addTearDown(ledger.close);
      shareAccounts(ledger);
      await pumpPhone(tester, ledger, sync: sync, size: size, brightness: brightness);
    },
    'owners-choose': (tester, brightness) async {
      final ledger = demoLedger();
      addTearDown(ledger.close);
      shareAccounts(ledger, people: ['Adrian', 'Mei', 'Ming']);
      const place = OverviewPlace(whose: OnePerson('Mei'));
      await pumpPhone(tester, ledger, place: place, size: size, brightness: brightness);
      await tester.tap(find.byType(PageButton).hitTestable());
    },
    'sync-away': (tester, brightness) async {
      final sync = PretendedSync()..isAway = true;
      final app = await pumpPhone(tester, demo, sync: sync, size: size, brightness: brightness);
      app.places.open(const DevicesPlace());
    },
    for (final name in [
      'several',
      'several-choose',
      'several-add',
      'several-add-to',
      'several-gone',
    ])
      name: (tester, brightness) async {
        final app = await pumpPhone(
          tester,
          demo,
          sync: name == 'several-gone' ? (PretendedSync()..trouble = notGivenTrouble) : null,
          phones: PretendedLedgers(const [
            ...PretendedLedgers.familyAndCompany,
            NamedLedger(id: 'c', name: 'Heron & Kite Trading', kind: LedgerKind.company),
          ]),
          size: size,
          brightness: brightness,
        );
        if (name == 'several-gone') app.places.open(const DevicesPlace());
        if (name.startsWith('several-add')) {
          app.places.open(const TransactionsPlace(isAdding: true));
          await tester.pumpAndSettle();
          await type(tester, '4.50 kopi cash');
          await tester.pumpAndSettle();
        }
        if (name != 'several-choose' && name != 'several-add-to') return;
        final isAdding = name == 'several-add-to';
        await tester.tap(find.byType(isAdding ? LedgerPill : PageButton).hitTestable());
      },
    // Each main page with several owners, several ledgers, and both, and what there is to choose. In
    // the last ones the names are long, with one ledger and with several.
    for (final who in ['owners', 'ledgers', 'both', 'person', 'choose', 'long-owners', 'long-both'])
      for (final (page, open) in <(String, Place Function(Whose))>[
        ('overview', (whose) => OverviewPlace(whose: whose)),
        ('accounts', (whose) => AccountsPlace(whose: whose)),
        ('reports', (whose) => ReportsPlace(whose: whose)),
        ('reports-assets', (whose) => ReportsPlace(whose: whose, kind: ReportKind.assets)),
        ('transactions', (whose) => TransactionsPlace(filter: TransactionFilter(whose: whose))),
      ])
        if (who != 'choose' || page == 'overview')
          'who-$page-$who': (tester, brightness) async {
            final ledger = demoLedger(), isLong = who.startsWith('long');
            addTearDown(ledger.close);
            final people = isLong
                ? ['Adrian Featherstonehaugh', 'Mei Lin-Hohenberg', 'Theo']
                : ['Adrian', 'Mei', 'Theo'];
            if (who != 'ledgers') shareAccounts(ledger, people: people);
            final app = await pumpPhone(
              tester,
              ledger,
              phones: who.endsWith('owners')
                  ? null
                  : PretendedLedgers(isLong ? _longLedgers : PretendedLedgers.familyAndCompany),
              size: size,
              brightness: brightness,
            );
            final isOne = who == 'person' || who == 'choose' || who == 'long-both';
            app.places.reset(open(isOne ? OnePerson(people[1]) : const Everyone()));
            await tester.pumpAndSettle();
            if (who == 'choose') await tester.tap(find.byType(PageButton).hitTestable());
          },
    // Four people and amounts of seven digits, which need the most room.
    for (final (page, place) in [
      ('overview', const OverviewPlace()),
      ('accounts', const AccountsPlace()),
      ('reports', const ReportsPlace()),
      ('reports-month', ReportsPlace(month: Month(2030, 8))),
      ('choose', const OverviewPlace()),
    ])
      'large-$page': (tester, brightness) async {
        final ledger = largeLedger();
        addTearDown(ledger.close);
        final app = await pumpPhone(tester, ledger, size: size, brightness: brightness);
        app.places.reset(place);
        await tester.pumpAndSettle();
        if (page == 'choose') await tester.tap(find.byType(PageButton).hitTestable());
      },
    // Each kind of question, what is typed for one, and what comes after an answer.
    for (final (name, steps) in [
      ('review', const <String>[]),
      ('review-which', ['Later']),
      ('review-typed', ['Later', 'Later']),
      ('review-guesses', ['Later', 'Later', 'Later']),
      ('review-for', ['8 left', 'TINDER AND THYME']),
      ('review-owners-which', ['Later']),
      ('review-owners-guesses', ['Later', 'Later', 'Later']),
      ('review-owners-for', ['8 left', 'TINDER AND THYME']),
      ('review-typing', ['8 left', 'TINDER AND THYME', 'Type what it was for']),
      ('review-filed', ['8 left', 'TINDER AND THYME', 'Eating out']),
      ('review-change', ['KITE CAFE SINGAPORE']),
      ('review-changed', ['Later', 'Later', 'Later', 'NOVA STORES', 'Groceries']),
      ('review-owners-changed', ['Later', 'Later', 'Later', 'NOVA STORES', 'Groceries']),
      ('review-group', ['KITE CAFE SINGAPORE', 'Ask about it by itself']),
      ('review-income', ['8 left', 'DEPOSIT WISE', 'My own account…']),
      ('review-list', ['8 left']),
      ('review-done', const <String>[]),
      ('review-everywhere', const <String>[]),
    ])
      name: (tester, brightness) async {
        final ledger = demoLedger();
        addTearDown(ledger.close);
        if (name.startsWith('review-owners')) shareAccounts(ledger);
        final app = await pumpPhone(tester, ledger, size: size, brightness: brightness);
        app.places.open(
          name == 'review-everywhere' ? const ReviewPlace.everywhere() : const ReviewPlace(),
        );
        await tester.pumpAndSettle();
        Future<void> tap(String text) async {
          // It can cover what comes next.
          app.toasts.dismiss();
          await tester.pumpAndSettle();
          final found = find.text(text);
          if (found.evaluate().isEmpty) {
            await tester.scrollUntilVisible(found, 80, scrollable: find.byType(Scrollable).last);
          }
          await tester.ensureVisible(found.last);
          await tester.pumpAndSettle();
          await tester.tap(found.hitTestable().last);
          await tester.pumpAndSettle();
          // Until it isn't taken for a double tap any more.
          await tester.pump(const Duration(milliseconds: 400));
        }

        for (final step in steps) {
          await tap(step);
        }
        if (name == 'review-typing') await type(tester, 'gifts');
        while (name == 'review-done' && find.text('Go on with October').evaluate().isEmpty) {
          final all = find.textContaining('Yes, file'), neither = find.text('Neither');
          final answer = [
            all,
            neither,
            find.text('Shopping'),
          ].firstWhere((it) => it.evaluate().isNotEmpty);
          await tap(tester.widget<Text>(answer).data!);
        }
      },
    'move': (tester, brightness) async {
      await pumpApp(
        tester,
        demo,
        size: size,
        brightness: brightness,
        child: PhoneScale(
          child: ScanScreen(
            sync: PretendedSync()
              ..emptyMac = 'Mei’s MacBook'
              ..bankFiles = (here: 9, all: 12, missing: ['a', 'b', 'c']),
            openSettings: () async {},
            scanner: pretendedScanner,
          ),
        ),
      );
      tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen('something');
    },
    for (final (name, place) in [
      ('hidden-overview', const OverviewPlace()),
      ('hidden-accounts', const AccountsPlace()),
      ('hidden-reports', const ReportsPlace()),
      ('hidden-transactions', const TransactionsPlace()),
    ])
      name: (tester, brightness) => pumpPhone(
        tester,
        demo,
        safety: Safety.passing()..hidesAmounts = true,
        size: size,
        brightness: brightness,
        place: place,
      ),
    for (final name in ['lock', 'lock-sync', 'lock-offer'])
      name: (tester, brightness) async {
        final check = PretendedCheck(), safety = Safety(check: check);
        await safety.load();
        if (name == 'lock-offer') {
          final safety = Safety(check: check, store: _NoStore());
          await safety.load();
          await pumpPhone(
            tester,
            demo,
            safety: safety,
            size: size,
            brightness: brightness,
            place: const OverviewPlace(),
          );
          final app = App.of(tester.element(find.byType(PhoneFrame)));
          await tester.pumpWidget(
            Pursefolk(
              safety: safety,
              home: PhoneScale(
                child: OffersLock(toasts: app.toasts, child: const SizedBox.expand()),
              ),
            ),
          );
          return;
        }
        await pumpPhone(
          tester,
          demo,
          safety: safety,
          size: size,
          brightness: brightness,
          place: name == 'lock' ? const OverviewPlace() : const DevicesPlace(),
        );
        if (name == 'lock-sync') return;
        await safety.setLocks(true);
        check.answer = Checked.no;
        safety.lock();
      },
    'begin': (tester, brightness) async {
      await pumpApp(
        tester,
        demo,
        size: size,
        brightness: brightness,
        child: PhoneScale(
          child: BeginScreen(
            sync: PretendedSync(),
            openSettings: () async {},
            scanner: pretendedScanner,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    },
    'begun': (tester, brightness) async {
      final ledger = Ledger.inMemory();
      addTearDown(ledger.close);
      final sync = PretendedSync()
        ..isOwn = true
        ..isPaired = false;
      await pumpPhone(tester, ledger, sync: sync, size: size, brightness: brightness);
    },
    for (final name in ['own-sync', 'about', 'privacy', 'licences', 'licence'])
      name: (tester, brightness) async {
        final sync = PretendedSync()
          ..isOwn = true
          ..isPaired = false;
        final app = await pumpPhone(tester, demo, sync: sync, size: size, brightness: brightness);
        app.places.open(const DevicesPlace());
        await tester.pumpAndSettle();
        if (name == 'own-sync') return;
        Future<void> open(String label) async {
          // With large text it is further down, and the dock is over the end.
          await tester.dragUntilVisible(
            find.text(label).hitTestable(),
            find.byType(Scrollable).hitTestable().first,
            const Offset(0, -80),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
          await tester.pump();
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
          await tester.pumpAndSettle();
        }

        await open('Help, privacy and licences');
        if (name == 'privacy') await open('Privacy');
        if (name.startsWith('licence')) await open('Licences');
        if (name == 'licence') await open('Figtree');
      },
    for (final name in ['scan', 'scan-again', 'scan-shared'])
      name: (tester, brightness) async {
        final hasTrouble = name == 'scan-again';
        await pumpApp(
          tester,
          demo,
          size: size,
          brightness: brightness,
          child: PhoneScale(
            child: ScanScreen(
              sync: PretendedSync()
                ..pairTrouble = wordsFor(const FormatException(), isPairing: true),
              openSettings: () async {},
              scanner: pretendedScanner,
              note: name == 'scan-shared' ? filesWait : null,
            ),
          ),
        );
        if (hasTrouble) {
          tester.widget<PretendedCamera>(find.byType(PretendedCamera)).seen('something');
        }
      },
  };
  addLicences();
  for (final MapEntry(key: name, value: show) in scenes.entries) {
    if (!name.startsWith(only)) continue;
    for (final brightness in Brightness.values) {
      testWidgets('$name ${brightness.name}', (tester) async {
        debugDisableShadows = false;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        try {
          await show(tester, brightness);
          // Something that turns never comes to rest.
          if (name != 'import-reading') await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final view = tester.binding.renderViews.single;
            final image = await (view.debugLayer! as OffsetLayer).toImage(
              view.paintBounds,
              pixelRatio: 2,
            );
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            File('$to/$name-${brightness.name}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        } finally {
          debugDisableShadows = true;
        }
      }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
    }
  }
}
