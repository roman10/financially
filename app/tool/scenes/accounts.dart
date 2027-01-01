import 'package:flutter/services.dart';

import '../../test/support.dart';
import 'overview.dart' show nameLongInPicture, shareInPicture;
import 'scene.dart';

const _card = 'Liabilities:UOB:Card:4417', _wise = 'Assets:Wise', _shared = 'Assets:OCBC:2333';

final accounts = [
  const Scene('accounts', AccountsPlace()),
  const Scene('accounts-gap', AccountsPlace(account: _card)),
  const Scene('accounts-currencies', AccountsPlace(account: _wise)),
  Scene('accounts-july', AccountsPlace(account: _shared, month: Month(2030, 7))),
  const Scene('accounts-edit', AccountsPlace(account: _shared), act: _edit),
  const Scene('accounts-edit-owners', AccountsPlace(account: 'Assets:DBS:2225'), act: _addOwner),
  const Scene('accounts-keys', AccountsPlace(), act: _walk),
  const Scene('accounts-long', AccountsPlace(account: _shared), act: nameLongInPicture),
  const Scene('accounts-everyone', AccountsPlace(account: _shared), act: shareInPicture),
  const Scene('accounts-person', AccountsPlace(whose: OnePerson('Mei')), act: shareInPicture),
  const Scene('accounts-owners', OwnersPlace(), act: shareInPicture),
  const Scene('accounts-owners-first', OwnersPlace()),
];

Future<void> _edit(WidgetTester tester, App app) => tester.tap(find.text('Edit'));

/// An account of two people, with the field for one more.
Future<void> _addOwner(WidgetTester tester, App app) async {
  await tester.runAsync(() async {
    await app.ledger.change(const SetOwners('Assets:UOB:3334', ['Theo']));
    await app.ledger.change(const SetOwners('Assets:DBS:2225', ['Adrian', 'Mei']));
  });
  app.toasts.dismiss();
  await tester.pumpAndSettle();
  await _edit(tester, app);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Somebody else'));
  await tester.pumpAndSettle();
}

/// Goes to the gap with the keyboard.
Future<void> _walk(WidgetTester tester, App app) async {
  for (final (key, times) in [
    (LogicalKeyboardKey.arrowDown, 8),
    (LogicalKeyboardKey.arrowRight, 12),
  ]) {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
  }
}
