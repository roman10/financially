import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ledger/ledger.dart' show CostSpec, Head, Posting, Transaction;

import '../support.dart';

/// Answers only once [gate] is done.
class _Slow implements LedgerLink {
  _Slow(this._desk);
  final LedgerDesk _desk;
  var gate = Completer<void>()..complete();

  @override
  Future<T> ask<T>(LedgerQuery<T> query) async {
    await gate.future;
    return _desk.ask(query);
  }

  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object)? onTold,
    Cancellation? cancellation,
  }) => _desk.change(change, onTold: onTold, cancellation: cancellation);
  @override
  Stream<void> get changed => _desk.changed;
  @override
  Future<void> close() => _desk.close();
}

void main() {
  const place = TransactionsPlace(isAdding: true);
  final line = find.descendant(of: find.byType(Panel), matching: find.byType(EditableText));

  /// With something in it already, because an empty one shows where to drop files.
  Ledger withLunch() {
    final ledger = Ledger.inMemory()..enter('Added lunch', lunch);
    addTearDown(ledger.close);
    return ledger;
  }

  String text(WidgetTester tester) => tester.widget<EditableText>(line).controller.text;
  Iterable<String?> payees(Ledger ledger) =>
      ledger.entries.whereType<Transaction>().map((entry) => entry.payee);

  testApp('a line is shown as it is understood, added with return, and then the next one', (
    tester,
  ) async {
    final ledger = withLunch(), app = await pumpApp(tester, ledger, place: place);
    Pressable add() => tester.widget(find.widgetWithText(Pressable, 'Add').last);
    expect(find.textContaining('Type an amount and what it was for'), findsOne);
    await tester.enterText(line, 'kopi');
    await tester.pumpAndSettle();
    expect(add().onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(text(tester), 'kopi');

    await tester.enterText(line, '4.50 kopi');
    await tester.pumpAndSettle();
    expect(add().onPressed, isNotNull);
    expect(find.text(r'Kopi, S$4.50. Filed under Eating out, paid in cash, today.'), findsOne);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(r'Kopi, S$4.50 added'), findsOne);
    expect(text(tester), '');
    expect(tester.widget<EditableText>(line).focusNode.hasPrimaryFocus, isTrue);
    expect(payees(ledger), ['Lunch', 'Kopi']);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(payees(ledger), ['Lunch']);

    await tester.tap(line);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(line, findsNothing);
    expect((app.places.current as TransactionsPlace).isAdding, isFalse);
  });

  testApp('return adds what is typed, also before it is shown as understood', (tester) async {
    final ledger = withLunch(), slow = _Slow(LedgerDesk(ledger));
    await pumpApp(tester, ledger, place: place, link: slow);
    await tester.enterText(line, '4.50 kopi');
    await tester.pumpAndSettle();

    slow.gate = Completer();
    await tester.enterText(line, '14.50 kopi and toast');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(text(tester), '');
    slow.gate.complete();
    await tester.pumpAndSettle();
    expect(payees(ledger), ['Lunch', 'Kopi and toast']);

    // What isn't enough comes back.
    slow.gate = Completer();
    await tester.enterText(line, 'toast');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    slow.gate.complete();
    await tester.pumpAndSettle();
    expect(text(tester), 'toast');
    expect(payees(ledger), hasLength(2));
  });

  testApp('shares are shown with what they cost, and added', (tester) async {
    final ledger = withLunch()
      ..enter(
        'Added shares',
        Transaction(
          Head(Day(2030, 3, 1)),
          flag: '*',
          payee: 'Shares',
          postings: [
            Posting(
              'Assets:Heron',
              number: Decimal.parse('10'),
              currency: 'ACME',
              cost: CostSpec(perUnit: Decimal.parse('20'), currency: 'USD'),
            ),
            const Posting('Income:Salary'),
          ],
        ),
      );
    await pumpApp(tester, ledger, place: place);
    expect(find.textContaining('Shares go in as “10 acme at 20.50 dividend”.'), findsOne);
    await tester.enterText(line, '1.5 acme at 24 dividend');
    await tester.pumpAndSettle();
    expect(
      find.text(
        '1.5\u00a0ACME at US\$24.00, US\$36.00 in all. '
        'Filed under Dividends, into Heron, today.',
      ),
      findsOne,
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('1.5\u00a0ACME added'), findsOne);
    expect(payees(ledger), containsAll(['Lunch', 'Shares', 'Dividend']));
  });
}
