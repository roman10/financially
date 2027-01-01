import 'package:pursefolk/src/entry/entry_line.dart';

import '../../test/support.dart';
import 'scene.dart';

Scene _typed(String name, String line) => Scene(
  name,
  const TransactionsPlace(isAdding: true),
  act: (tester, app) async {
    final entry = find.descendant(of: find.byType(EntryLine), matching: find.byType(Input));
    await tester.enterText(entry, line);
    await tester.pumpAndSettle();
  },
);

final entry = [
  const Scene('entry', TransactionsPlace(isAdding: true)),
  _typed('entry-typed', '32 grab uob visa'),
  _typed('entry-which', '32 grab visa'),
  _typed(
    'entry-long',
    '1,234.50 dinner for everybody who came to the opening of the new shop, with drinks and a cake '
        'for the children, and taxis home for those who live far away, paid with uob visa',
  ),
];
