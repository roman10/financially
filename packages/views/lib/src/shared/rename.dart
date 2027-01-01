import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import 'message.dart';
import 'names.dart';
import 'opens.dart';

/// Gives an account or a category another name on screen, or its own again if [name] is empty.
///
/// The name is kept with the account's open, so it can have any letters, goes along when the ledger
/// is exported, and the account in the ledger stays what it was.
class RenameAccount extends LedgerChange<Message> {
  const RenameAccount(this.account, this.name);
  final String account, name;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger, :names) = now;
    final open = openOf(ledger, account);
    if (open == null) throw ArgumentError('Nothing has used this account yet.');
    final wanted = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final other in ledger.entries.whereType<Open>()) {
      if (other.account != account && names.of(other.account) == wanted) {
        throw ArgumentError('Another account is called “$wanted” already.');
      }
    }
    final batch = ledger.save(
      wanted.isEmpty
          ? 'Took away the name ${names.of(account)}'
          : 'Renamed ${names.of(account)} to $wanted',
      [openWith(open, nameKey, wanted)],
    );
    return Message(wanted.isEmpty ? 'Name taken away' : 'Renamed to $wanted', undo: batch?.id);
  }
}
