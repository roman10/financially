import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:pursefolk/src/phone/add_page.dart';
import 'package:pursefolk/src/phone/ledger_choice.dart';
import 'package:pursefolk/src/phone/recent_list.dart';

import '../contrast.dart';
import '../support.dart';
import 'phone_support.dart';

/// Adding again what was typed lately: from the held button of the dock, and on the page of a new entry.
void main() {
  late Ledger demo;
  setUp(() => demo = demoLedger());
  tearDown(() => demo.close());

  Finder plus() => find.bySemanticsLabel('Add an entry');
  final list = find.byType(RecentList);
  int count(Ledger ledger) => ledger.entries.whereType<Transaction>().length;
  TextEditingValue typed(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText).hitTestable()).controller.value;
  Finder row(String amount) => find.descendant(of: list, matching: find.text(amount));

  Future<void> hold(WidgetTester tester) async {
    await tester.longPress(plus().hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  void add(Ledger ledger, String line) {
    final now = LedgerNow(ledger);
    final entry = UnderstandQuery(line, today: Demo.defaultToday).answer(now).entry!;
    AddEntry(entry).make(now, (_) {});
  }

  testPhone('one that is chosen is filled in, and only added by the button', (tester) async {
    final buzzes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'HapticFeedback.vibrate') buzzes.add(call.arguments);
      return null;
    });
    final app = await pumpPhone(tester, demo), before = count(demo);
    await hold(tester);
    expect(list, findsOne);
    expect(app.places.current, isA<OverviewPlace>());
    expect(buzzes, contains('HapticFeedbackType.mediumImpact'));

    await tap(tester, row(r'S$1.80'));
    expect(find.byType(AddPage), findsOne);
    expect(list, findsNothing);
    expect(typed(tester).text, '1.80 Kopi');
    expect(typed(tester).selection, const TextSelection.collapsed(offset: 9));
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    expect(find.text(r'Kopi, S$1.80. Filed under Eating out, paid in cash, today.'), findsOne);
    expect(count(demo), before);

    await tap(tester, find.text('Add'));
    expect(count(demo), before + 1);
    final entry = demo.entries.whereType<Transaction>().last;
    expect((entry.payee, entry.day), ('Kopi', Demo.defaultToday));
    expect(app.places.current, isA<OverviewPlace>());
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('a tap still opens an empty page', (tester) async {
    await pumpPhone(tester, demo);
    await tap(tester, plus());
    expect(find.byType(AddPage), findsOne);
    expect(typed(tester).text, isEmpty);
  });

  testPhone('back and a tap beside it close it, and nothing else', (tester) async {
    final app = await pumpPhone(tester, demo, place: const TransactionsPlace());
    final place = app.places.current;
    for (final close in [
      () => tester.binding.handlePopRoute(),
      () => tester.tapAt(const Offset(30, 120)),
    ]) {
      await hold(tester);
      expect(list, findsOne);
      await close();
      await tester.pumpAndSettle();
      expect(list, findsNothing);
      expect(app.places.current, same(place));
    }
  });

  testPhone('it is above the button, also of a folded dock', (tester) async {
    await pumpPhone(tester, demo, place: const TransactionsPlace());
    await hold(tester);
    expect(tester.getRect(list).bottom, lessThan(tester.getRect(plus()).top));
    await tap(tester, row(r'S$28.00'));
    expect(typed(tester).text, '28.00 Haircut');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.dragFrom(const Offset(195, 400), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Show the other pages')), findsOne);
    await hold(tester);
    expect(tester.getRect(list).bottom, lessThan(tester.getRect(plus()).top));
    expect(row(r'S$28.00').hitTestable(), findsOne);
  });

  testPhone('the page has them while nothing is typed', (tester) async {
    final app = await pumpPhone(tester, demo), before = count(demo);
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    expect(list, findsOne);
    await tester.enterText(find.byType(EditableText), '4');
    await tester.pumpAndSettle();
    expect(list, findsNothing);
    await tester.enterText(find.byType(EditableText), '');
    await tester.pumpAndSettle();
    await tap(tester, row(r'S$28.00'));
    expect(typed(tester).text, '28.00 Haircut');
    expect(typed(tester).selection.baseOffset, 13);
    expect(list, findsNothing);
    expect(count(demo), before);

    // The same one again, after the line was emptied.
    await tester.enterText(find.byType(EditableText), '');
    await tester.pumpAndSettle();
    await tap(tester, row(r'S$28.00'));
    expect(typed(tester).text, '28.00 Haircut');
  });

  testPhone('the last of them can be scrolled above the keyboard', (tester) async {
    final app = await pumpPhone(tester, demo, size: smallPhone);
    app.places.open(const TransactionsPlace(isAdding: true));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(160, 250), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.getRect(row(r'S$96.55')).bottom, lessThan(568 - 260));
  });

  testPhone('without any, holding opens the page, which says nothing of them', (tester) async {
    final empty = Ledger.inMemory();
    addTearDown(empty.close);
    await pumpPhone(tester, empty);
    await hold(tester);
    expect(find.byType(AddPage), findsOne);
    expect(typed(tester).text, isEmpty);
    expect(find.text('Add again'), findsNothing);
  });

  testPhone('the page has those of the ledger that it goes into', (tester) async {
    final other = Ledger.inMemory();
    addTearDown(other.close);
    add(other, '7 stamps for shopping');
    final phones = PretendedLedgers(PretendedLedgers.familyAndCompany, {'b': other});
    final before = count(demo);
    await pumpPhone(tester, demo, phones: phones);
    await hold(tester);
    expect(row('Haircut'), findsOne);
    expect(row('Stamps'), findsNothing);
    await tester.tapAt(const Offset(30, 120));
    await tester.pumpAndSettle();

    await tap(tester, plus());
    expect(row('Haircut'), findsOne);
    await tap(tester, find.byType(LedgerPill).hitTestable());
    await tap(tester, find.text('Acme').hitTestable().last);
    expect(row('Haircut'), findsNothing);
    await tap(tester, row('Stamps'));
    await tap(tester, find.text('Add to Acme'));
    expect((count(demo), count(other)), (before, 2));
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testPhone('nothing moves for those who want less motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPhone(tester, demo);
    await tester.longPress(plus());
    await tester.pump();
    await tester.pump();
    final before = tester.getRect(list);
    await tester.pumpAndSettle();
    expect(tester.getRect(list), before);
  });

  testPhone('a screen reader finds it among the actions of the button', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPhone(tester, demo);
    const again = CustomSemanticsAction(label: 'Add again');
    final button = tester.getSemantics(plus());
    expect(
      button,
      isSemantics(
        label: 'Add an entry',
        isButton: true,
        hasTapAction: true,
        customActions: [again],
      ),
    );
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.customAction,
        viewId: tester.view.viewId,
        nodeId: button.id,
        arguments: CustomSemanticsAction.getIdentifier(again),
      ),
    );
    await tester.pumpAndSettle();
    expect(list, findsOne);
    expect(find.bySemanticsLabel('Kopi, Eating out · Cash, S\$1.80'), findsOne);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  for (final brightness in Brightness.values) {
    testPhone('fits the smallest phone with double text, ${brightness.name}', (tester) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      add(
        demo,
        '1234567.50 a very long name that nobody can read on a small phone with uob card 4417',
      );
      final app = await pumpPhone(tester, demo, size: smallPhone, brightness: brightness);
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textStandsOut));
      }

      await hold(tester);
      await check();
      expect(tester.getRect(find.byType(SingleChildScrollView).last).top, greaterThanOrEqualTo(0));
      await tester.ensureVisible(row(r'S$32.75'));
      await tester.pumpAndSettle();
      await tap(tester, row(r'S$32.75'));
      expect(typed(tester).text, '32.75 Lunch with Noor with uob card 4417');
      app.places.replace(const TransactionsPlace(isAdding: true));
      await tester.enterText(find.byType(EditableText), '');
      await tester.pumpAndSettle();
      await check();
      handle.dispose();
    });
  }
}
