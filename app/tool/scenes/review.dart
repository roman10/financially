import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show EditableText, Scrollable;
import 'package:ledger/ledger.dart' show Batch, Head, Transaction;

import '../../test/support.dart';
import 'scene.dart';

typedef Act = Future<void> Function(WidgetTester tester, App app);

/// Chooses a row of the list.
Act _choose(String title) => (tester, app) async {
  // A list only has what is in sight, and one text can be there twice.
  final row = find.textContaining(title);
  for (var i = 0; row.evaluate().isEmpty && i < 99; i++) {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -60));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(row.first);
  await tester.pumpAndSettle();
  await tester.tap(row.first);
  await tester.pumpAndSettle();
};

/// Opens the menu of one of many that are asked together, in the list called [all].
Act _openChange(String title, {String all = 'Guesses'}) => (tester, app) async {
  await _choose(all)(tester, app);
  await tester.tap(find.textContaining(title).last);
  await tester.pumpAndSettle();
};

/// Asks about one of the guesses by itself.
Act _chooseGuess(String title) => (tester, app) async {
  await _openChange(title)(tester, app);
  await tester.tap(find.text('Ask about it by itself'));
  await tester.pumpAndSettle();
};

/// Changes the same one to what is found by typing.
Act _change(String title, String typed, {String all = 'Guesses'}) => (tester, app) async {
  await _openChange(title, all: all)(tester, app);
  await tester.enterText(find.byType(EditableText).last, typed);
  await _press(tester, LogicalKeyboardKey.enter);
};

/// The same window around another ledger, that this scene can change.
Act _with(Ledger Function() make, {Place place = const ReviewPlace(), Act? act}) =>
    (tester, app) async {
      final ledger = make();
      addTearDown(ledger.close);
      final next = await pumpApp(
        tester,
        ledger,
        place: place,
        size: tester.view.physicalSize,
        brightness: tester.platformDispatcher.platformBrightness,
      );
      await act?.call(tester, next);
    };

/// As it is right after the first import, when nobody has sorted anything.
Ledger unsorted() {
  final ledger = demoLedger();
  final Batch(:id) = ledger.changes.log().firstWhere((batch) => batch.label.startsWith('Sorted'));
  ledger.undo(id);
  return ledger;
}

/// With names that are far too long for any place on the screen.
Ledger _longNames() {
  final ledger = demoLedger(), now = LedgerNow(ledger);
  const long = 'Shared household account for bills, groceries, school and everything else';
  for (final account in ['Assets:UOB:3334', 'Assets:OCBC:2333', 'Liabilities:Citi:Card:7731']) {
    RenameAccount(account, '$long ${account.length}').make(now, (_) {});
  }
  RenameAccount(
    'Expenses:Eating-Out',
    'Eating out, takeaway and coffee with colleagues',
  ).make(now, (_) {});
  final wordy = [
    for (final entry in ledger.entries.whereType<Transaction>())
      if (entry.day.compareTo(Demo().lastMonth.first) >= 0)
        Transaction(
          Head(entry.day, id: entry.id, meta: entry.head.meta, links: entry.head.links),
          flag: entry.flag,
          payee:
              '${textOf(entry)} BRANCH AT THE CORNER OF ORCHARD ROAD AND SOMERSET REFERENCE NUMBER',
          narration: entry.narration,
          postings: entry.postings,
        ),
  ];
  ledger.save('Made long', wordy);
  return ledger;
}

/// With the accounts of three people.
Ledger _shared() {
  final ledger = demoLedger();
  shareAccounts(ledger);
  return ledger;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

final review = [
  const Scene('review-everywhere', ReviewPlace.everywhere()),
  const Scene('review', ReviewPlace()),
  Scene('review-which', const ReviewPlace(), act: _choose('Which deposit')),
  Scene('review-typed', const ReviewPlace(), act: _choose('Which one did')),
  Scene('review-for', const ReviewPlace(), act: _choose('TINDER')),
  Scene('review-guesses', const ReviewPlace(), act: _choose('Guesses')),
  Scene('review-change', const ReviewPlace(), act: _openChange('NOVA')),
  Scene('review-changed', const ReviewPlace(), act: _change('NOVA', 'groc')),
  Scene(
    'review-owners-change',
    const ReviewPlace(),
    act: _with(
      _shared,
      act: (tester, app) async {
        const all = 'The same as before';
        await _change('KITE CAFE', 'gifts for the family', all: all)(tester, app);
        await _openChange('KITE CAFE', all: all)(tester, app);
      },
    ),
  ),
  Scene(
    'review-owners-changed',
    const ReviewPlace(),
    act: _with(_shared, act: _change('NOVA', 'gifts for the family')),
  ),
  Scene('review-proposed', const ReviewPlace(), act: _chooseGuess('NOVA')),
  Scene('review-income', const ReviewPlace(), act: _choose('DEPOSIT WISE')),
  Scene('review-matched', const ReviewPlace(), act: _choose('Card payment')),
  Scene(
    'review-typing',
    const ReviewPlace(),
    act: (tester, app) async {
      await _choose('TINDER')(tester, app);
      await _press(tester, LogicalKeyboardKey.keyT);
    },
  ),
  Scene(
    'review-accounts',
    const ReviewPlace(),
    act: (tester, app) async {
      await _choose('DEPOSIT WISE')(tester, app);
      await tester.tap(find.text('My own account…'));
    },
  ),
  Scene('review-first', const ReviewPlace(), act: _with(unsorted)),
  Scene('review-group', const ReviewPlace(), act: _with(unsorted, act: _chooseGuess('KITE CAFE'))),
  Scene(
    'review-answered',
    const ReviewPlace(),
    act: _with(
      unsorted,
      act: (tester, app) async {
        await _choose('BRAMBLE')(tester, app);
        await _press(tester, LogicalKeyboardKey.arrowRight, 6);
        await _press(tester, LogicalKeyboardKey.enter);
      },
    ),
  ),
  Scene(
    'review-done',
    const ReviewPlace(),
    act: _with(
      demoLedger,
      act: (tester, app) async {
        for (var i = 0; i < 20 && find.text('Needs you').evaluate().isNotEmpty; i++) {
          if (find.text('return').evaluate().isEmpty) {
            await _press(tester, LogicalKeyboardKey.arrowRight);
          }
          await _press(tester, LogicalKeyboardKey.enter);
        }
      },
    ),
  ),
  Scene('review-owners', const ReviewPlace(), act: _with(_shared, act: _choose('Transfer'))),
  Scene(
    'review-owners-card',
    const ReviewPlace(),
    act: _with(_shared, act: _choose('Card payment')),
  ),
  Scene(
    'review-owners-which',
    const ReviewPlace(),
    act: _with(_shared, act: _choose('Which deposit')),
  ),
  Scene('review-owners-guesses', const ReviewPlace(), act: _with(_shared, act: _choose('Guesses'))),
  Scene('review-owners-for', const ReviewPlace(), act: _with(_shared, act: _choose('TINDER'))),
  Scene('review-long', const ReviewPlace(), act: _with(_longNames)),
  Scene(
    'review-long-which',
    const ReviewPlace(),
    act: _with(_longNames, act: _choose('Which deposit')),
  ),
  Scene('review-long-for', const ReviewPlace(), act: _with(_longNames, act: _choose('TINDER'))),
];
