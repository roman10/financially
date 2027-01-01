import 'package:args/args.dart';
import 'package:ledger/ledger.dart';

import 'command.dart';
import 'gaps.dart';

/// How to give the balance that isn't known, for a person to complete.
String howToSetBalance(BankAccountState account) =>
    'fin set-balance ${account.name} ${account.first?.iso ?? '<day>'} <amount> ${account.currency}';

/// Whether what the account holds can't be known until a person gives a balance.
bool needsBalance(BankAccountState account) => !account.openingKnown && !account.onlyTrades;

class AccountsCommand extends LedgerCommand {
  AccountsCommand(super.out);
  @override
  String get name => 'accounts';
  @override
  String get description => 'Bank accounts: the days their files cover, and what is missing.';
  @override
  bool get takesArguments => false;

  @override
  int act(Ledger ledger, List<String> rest) {
    final accounts = ledger.bankAccounts;
    if (accounts.isEmpty) {
      out.writeln('No bank files yet. Add some with: fin import <files or folders>');
      return 0;
    }
    table(
      [
        ['Account', '', 'First row', 'Last row', 'Rows', 'Opening balance'],
        for (final account in accounts)
          [
            account.name,
            account.currency,
            account.first?.iso ?? 'none',
            account.last?.iso ?? 'none',
            '${account.rows}',
            account.openingKnown
                ? 'known'
                : account.onlyTrades
                ? 'not needed'
                : 'not known',
          ],
      ],
      right: {4},
    );
    final names = {for (final account in accounts) account.name};
    final gaps = describeGaps(ledger.book, accounts: names);
    if (gaps.isNotEmpty) {
      out.writeln('\nSomething is missing or wrong:');
      list(gaps);
    }
    final unknown = accounts.where(needsBalance).toList();
    if (unknown.isNotEmpty) {
      out.writeln(
        '\nTo set an opening balance, give what the bank shows for the start of any day, below zero '
        'if it was owed:',
      );
      list([for (final account in unknown) howToSetBalance(account)]);
    }
    return 0;
  }
}

class SetBalanceCommand extends LedgerCommand {
  SetBalanceCommand(super.out);

  /// So that `-500` is an amount and not an option.
  @override
  final argParser = ArgParser(allowTrailingOptions: false);

  @override
  String get name => 'set-balance';
  @override
  String get description =>
      'Give what a bank account held at the start of a day, before anything that happened on it. '
      'Money owed is below zero, such as -500.';
  @override
  String get invocation => 'fin set-balance <account> <day> <amount> [currency]';

  static final _amount = RegExp(r'^[+-]?(\d{1,3}(,\d{3})+|\d+)(\.\d+)?$');

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.length < 3 || rest.length > 4) {
      usageException('Give an account, a day, an amount and, if it has several, the currency.');
    }
    final [name, dayText, amountText, ...] = rest;
    final states = ledger.bankAccounts.where((a) => a.name == name).toList();
    if (states.isEmpty) {
      throw Stop('No bank file is about an account called $name. To see them all: fin accounts');
    }
    final currencies = [for (final state in states) state.currency];
    final currency = rest.length == 4 ? rest[3].toUpperCase() : currencies.first;
    if (rest.length == 3 && currencies.length > 1) {
      throw Stop('$name has ${currencies.join(' and ')}, so add which one this is.');
    }
    if (!currencies.contains(currency)) {
      throw Stop('The bank files of $name are in ${currencies.join(' and ')}, not $currency.');
    }
    final day = parseDay(dayText);
    if (!_amount.hasMatch(amountText)) {
      throw Stop('“$amountText” isn’t an amount. Write it like 1234.50, or -1234.50 if owed.');
    }
    final amount = Decimal.parse(amountText.replaceAll(',', ''));
    final batch = ledger.setBalance(name, StatedBalance(day, amount), currency);
    final isOwed = amount.isNegative;
    out.writeln(
      '${batch == null ? 'Already there' : 'Set'}: at the start of ${day.iso}, $name '
      '${isOwed ? 'owed' : 'held'} ${amount.abs()} $currency.',
    );
    if (name.startsWith('Liabilities:') && !isOwed && !amount.isZero) {
      out.writeln('If that is what you owed, give it as -${amount.abs()}.');
    }
    sayHowToUndo(batch);
    return 0;
  }
}
