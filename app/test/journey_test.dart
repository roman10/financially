import 'package:flutter/services.dart';

import 'files_support.dart';

/// All screens on one ledger, one after the other, as a person goes through them.
void main() {
  testApp('from the first files to the end of a month, and back again', (tester) async {
    final ledger = Ledger.inMemory(), demo = Demo();
    addTearDown(ledger.close);
    final app = await pumpApp(tester, ledger);
    // Changes that follow an import come through in real time.
    Future<void> press(LogicalKeyboardKey key, {bool withCommand = false}) async {
      await (withCommand ? pressCommand(tester, key) : tester.sendKeyEvent(key));
      await pumpPages(tester);
    }

    Future<void> tap(Finder what) async {
      await tester.tap(what);
      await pumpPages(tester);
    }

    // A folder with files goes in.
    expect(find.text('Overview'), findsNothing);
    await runImport(tester, app, [writeFiles(demo.files).path]);
    await pumpPages(tester);
    await press(LogicalKeyboardKey.enter);
    expect(app.places.section, Section.overview);

    // What doesn't add up leads to the file, and to what is missing in it.
    await tap(find.textContaining('UOB card •••• 4417 doesn’t add up'));
    expect(app.places.section, Section.files);
    expect(find.text('S\$1,173.00 missing'), findsWidgets);

    // The newest month is reviewed to its end with the keyboard only.
    await press(LogicalKeyboardKey.digit5, withCommand: true);
    final before = await app.ledger.ask(const ToReviewQuery());
    final MapEntry(key: month, value: questions) = before.entries.first;
    final nothingLeft = find.text('Nothing left in ${month.name}');
    var asked = 0;
    while (nothingLeft.evaluate().isEmpty) {
      expect(asked++, lessThanOrEqualTo(questions + 1), reason: 'an answer can ask one more');
      if (find.text('or use the arrow keys').evaluate().isNotEmpty) {
        await press(LogicalKeyboardKey.arrowRight);
      }
      await press(LogicalKeyboardKey.enter);
    }
    final after = await app.ledger.ask(const ToReviewQuery());
    expect(after, isNot(contains(month)));
    for (final MapEntry(key: month, value: left) in after.entries) {
      expect(left, lessThan(before[month]!), reason: 'what was answered helps with $month');
    }

    // Something paid in cash goes in, and is found again.
    await press(LogicalKeyboardKey.keyN, withCommand: true);
    tester.testTextInput.enterText('4.50 kopi');
    await pumpPages(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await press(LogicalKeyboardKey.keyF, withCommand: true);
    tester.testTextInput.enterText('kopi');
    await pumpPages(tester);
    expect(find.text('1 transaction. S\$4.50 went out.'), findsOne);

    // Every change can be taken back, one after the other, until nothing is left.
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.digit1, withCommand: true);
    var changes = 0;
    while ((await app.ledger.ask(const ShellQuery())).lastChange != null) {
      expect(changes++, lessThanOrEqualTo(asked + 2), reason: 'they are one entry, answers, files');
      await press(LogicalKeyboardKey.keyZ, withCommand: true);
    }
    expect(ledger.entries, isEmpty);
    expect(find.text('Overview'), findsNothing);
  });
}
