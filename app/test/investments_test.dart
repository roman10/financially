import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show EditableText;

import 'package:pursefolk/src/investments/event_forms.dart';

import 'investments_support.dart';
import 'support.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  testApp('it says what is there once there are investments', (tester) async {
    ledger.enter('Added lunch', lunch);
    final app = await pumpApp(tester, ledger, place: const InvestmentsPlace());
    expect(find.text('No investments yet'), findsOne);
    await app.ledger.change(const AddPortfolio());
    await tester.pumpAndSettle();
    expect(find.text('What you have'), findsOne);
    expect(find.text('What you sold'), findsOne);
    expect(find.textContaining('what all of NEST cost'), findsOne);
    expect(find.textContaining(r'S$2.50 of dividends that don’t say'), findsOne);
  });

  testApp('one opens to what its gain is made of, and that to the transactions', (tester) async {
    const AddPortfolio().make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(tester, ledger);
    await pressCommand(tester, LogicalKeyboardKey.digit3);
    expect(app.places.section, Section.investments);
    expect(find.text('30 became 10'), findsNothing);

    // The first has the keyboard.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect((app.places.current as InvestmentsPlace).code, 'KITE');
    expect(find.text('10 became 30'), findsOne);
    expect(find.text(r'Sold 12 for US$1,416.00'), findsOne);
    expect(find.text(r'+US$216.00'), findsWidgets);
    expect(find.text(r'Dividend of US$6.00'), findsOne);
    expect(find.text(r'They cost US$100.00 each, on average'), findsOne);
    expect(find.textContaining('Return in'), findsWidgets);

    await tester.tap(find.text(r'Sold 12 for US$1,416.00'));
    await tester.pumpAndSettle();
    expect((app.places.current as TransactionsPlace).entryId, isNotNull);
    app.places.back();
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining(r'US$121.00 each'));
    await tester.pumpAndSettle();
    expect((app.places.current as PricesPlace).code, 'KITE');
  });

  testApp('a split and a move are added where the investment is', (tester) async {
    const AddPortfolio().make(LedgerNow(ledger), (_) {});
    final app = await pumpApp(tester, ledger, place: const InvestmentsPlace(code: 'HERON'));
    Finder field(int index) => find.byType(EditableText).at(index);
    Future<void> press(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    await press(find.text('Add a share split'));
    await tester.enterText(field(0), '2');
    await tester.enterText(field(2), 'some day');
    await press(find.text('Save'));
    expect(find.textContaining('Write the day like'), findsOne);
    await tester.enterText(field(2), '1 Mar 2030');
    await press(find.text('Save'));
    expect(find.text('8 became 16'), findsOne);
    expect(find.text('Save'), findsNothing);

    await press(find.text('Add a move to another account'));
    await tester.enterText(field(0), '6');
    await tester.enterText(field(1), '1 Apr 2030');
    await press(find.text('To which account?'));
    await press(find.text('Other broker').last);
    await press(find.text('Save'));
    expect(find.textContaining('6 moved from Broker to Other'), findsOne);
    expect(app.places.section, Section.investments);
  });

  testApp('a merger with money is added where the investment is', (tester) async {
    const AddPortfolio().make(LedgerNow(ledger), (_) {});
    await pumpApp(tester, ledger, place: const InvestmentsPlace(code: 'HERON'));
    Future<void> press(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    await press(find.text('Add a merger'));
    for (final (i, text) in ['owl', '1', '2', '1 Mar 2030', '400', '300'].indexed) {
      await tester.enterText(find.byType(EditableText).at(i), text);
    }
    await press(find.text('Save'));
    expect(find.textContaining('Choose the account that got the money'), findsOne);
    await press(find.text('Which account got the money?'));
    await press(find.text('Other broker').last);
    await press(find.text('Save'));
    expect(find.text('Save'), findsNothing);
    expect(find.text('OWL'), findsWidgets);
    expect(find.text('Merger, 1 OWL for 2 HERON'), findsOne);
    expect(ledger.book.problems.where((one) => one.message.contains('OWL')), isEmpty);
  });

  testApp('every form fits the smallest window', (tester) async {
    const AddPortfolio().make(LedgerNow(ledger), (_) {});
    for (final form in EventForm.values) {
      await pumpApp(
        tester,
        ledger,
        place: const InvestmentsPlace(code: 'HERON'),
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
      );
      final link = find.text(form.link);
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsOne, reason: form.name);
      expect(tester.takeException(), isNull, reason: form.name);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  testApp('it says what it can’t tell, and fits the smallest window', (tester) async {
    const AddPortfolio().make(LedgerNow(ledger), (_) {});
    for (final brightness in Brightness.values) {
      await pumpApp(
        tester,
        ledger,
        place: const InvestmentsPlace(code: 'WREN'),
        size: const Size(Sizes.leastWidth, Sizes.leastHeight),
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('More was sold than had come in'), findsOne);
      expect(find.text('not known'), findsWidgets);
      expect(find.text('Without WREN.'), findsOne);
    }
  });
}
