import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import 'command.dart';

class PriceCommand extends LedgerCommand {
  PriceCommand(super.out) {
    argParser.addOption('on', help: 'The day. Today if you leave it out.', valueHelp: 'YYYY-MM-DD');
  }
  @override
  String get name => 'price';
  @override
  String get description => 'Say what one of something was worth, such as a home or a share.';
  @override
  String get invocation => 'fin price <what> <amount> <currency>';

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest.length != 3) {
      throw const Stop('Say it like this: fin price BEDOK-FLAT 850,000 SGD');
    }
    final [what, amount, currency] = rest;
    final number = parseAmount(amount);
    if (!isCurrency(currency)) throw Stop('“$currency” isn’t a currency. Write it like SGD.');
    final held = {
      for (final amounts in ledger.book.balances().values) ...amounts.keys,
      for (final asset in Assets.of(ledger.entries).said) asset.code,
    };
    if (!held.contains(what) || what == currency) {
      throw Stop('The ledger has no “$what”. See what it has with: fin balances');
    }
    final day = switch (argResults!.option('on')) {
      null => today(),
      final text => parseDay(text),
    };
    final Batch? batch;
    try {
      batch = ledger.save('Priced $what at $number $currency', [
        Price(Head(day), what, number, currency),
      ]);
    } on ArgumentError catch (e) {
      throw Stop('${e.message}');
    }
    out.writeln('1 $what was worth $number $currency on ${day.iso}.');
    sayHowToUndo(batch);
    return 0;
  }
}
