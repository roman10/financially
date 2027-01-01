import 'package:ledger/ledger.dart';

import '../files/not_in.dart';
import '../ledger/now.dart';
import 'names.dart';

/// Banks where a person can have an account that no file here is about, which money can still have gone
/// to or come from. See [elsewhere].
class Banks {
  Banks._(this.waiting, this.others);

  factory Banks.of(LedgerNow now) => _known[now] ??= () {
    final ledger = now.ledger;
    // The accounts of the others can be chosen by themselves.
    final here = {for (final state in ledger.bankAccounts) state.account.bank};
    final own = {...ownAccounts(ledger)};
    Category? at(String bank) => switch (elsewhereAt(bank)) {
      final account? when !here.contains(bank) && !own.contains(account) => (
        account: account,
        name: bank,
      ),
      _ => null,
    };
    final waiting = {for (final of in notIn(now)) ?of.bank};
    return Banks._(
      [for (final bank in waiting) ?at(bank)],
      [
        for (final bank in banksKnown(now.formats()).toList()..sort())
          if (!waiting.contains(bank)) ?at(bank),
      ],
    );
  }();
  static final _known = Expando<Banks>();

  /// Those that somebody gave the app a file of that isn't in yet.
  final List<Category> waiting;

  /// The others that the app knows by name.
  final List<Category> others;

  /// The accounts at banks that a person finds by typing. If nobody knows a bank of that name,
  /// [takesAny] gives one at a bank called that.
  List<Category> matching(String typed, {required bool takesAny}) {
    final found = foundBy(typed, [...waiting, ...others], (bank) => bank.name);
    if (found.isNotEmpty || !takesAny) return found;
    final name = newNameFrom(typed, const []), account = name == null ? null : elsewhereAt(name);
    return [if (account != null) (account: account, name: name!)];
  }
}
