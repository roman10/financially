import 'package:ledger/ledger.dart';

import 'accounts.dart';
import 'command.dart';

class BalancesCommand extends LedgerCommand {
  BalancesCommand(super.out) {
    addDayOption();
  }
  @override
  String get name => 'balances';
  @override
  String get description => 'What each account holds.';
  @override
  String get invocation => 'fin balances [account]';

  @override
  int act(Ledger ledger, List<String> rest) {
    final only = rest.join(' ').toLowerCase();
    final balances = [
      for (final MapEntry(key: account, value: amounts) in ledger.book.balances(on: day).entries)
        if (account.toLowerCase().contains(only)) (account, amounts),
    ];
    if (balances.isEmpty && only.isNotEmpty) {
      throw Stop('No account with “${rest.join(' ')}” in its name holds anything.');
    }
    final unknown = {
      for (final account in ledger.bankAccounts)
        if (needsBalance(account)) (account.name, account.currency): account.first,
    };
    table(
      [
        for (final (account, amounts) in balances)
          for (final MapEntry(key: currency, value: number) in amounts.entries)
            [
              account,
              '$number',
              currency,
              if (unknown[(account, currency)] case final first?)
                'without what was there before ${first.iso}'
              else
                '',
            ],
      ],
      right: {1},
    );
    sayOldUnits(ledger, {for (final (account, _) in balances) account});
    return 0;
  }
}

extension OldUnits on LedgerCommand {
  /// Says which of [accounts] show units that can't be right.
  void sayOldUnits(Ledger ledger, Set<String> accounts) {
    for (final BankAccountState(:name, :hasOldUnits) in ledger.bankAccounts) {
      if (!hasOldUnits || !accounts.contains(name)) continue;
      out.writeln(
        '\nThe units of $name are wrong, because some rows are in units from before a share split '
        'that the ledger doesn’t know. Add it, such as with: fin split ACME 20 for 1 --on 2030-04-02',
      );
    }
  }
}
