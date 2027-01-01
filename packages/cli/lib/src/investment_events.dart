import 'package:ledger/ledger.dart';

import 'account_names.dart';
import 'answers.dart';
import 'command.dart';

/// Records something that happened to an investment and isn't a trade.
abstract class EventCommand extends LedgerCommand {
  EventCommand(super.out) {
    argParser.addOption('on', help: 'The day. Today if you leave it out.', valueHelp: 'YYYY-MM-DD');
  }

  Day get on {
    final day = switch (argResults!.option('on')) {
      null => today(),
      final text => parseDay(text),
    };
    return day.compareTo(today()) > 0 ? throw Stop('${day.iso} hasn’t come yet.') : day;
  }

  /// The code of an investment as the ledger writes it.
  String codeOf(Ledger ledger, String text) {
    final held = {
      for (final BookedTransaction(:postings) in ledger.book.transactions)
        for (final BookedPosting(:currency, :lot) in postings)
          if (lot != null) currency,
    };
    final code = text.toUpperCase();
    return held.contains(code)
        ? code
        : throw Stop('The ledger has no investment “$text”. See what it has with: fin holdings');
  }

  /// The currency that units of [code] have their cost in, for money that came or went with them.
  String currencyOf(Ledger ledger, String code) {
    final all = {
      for (final Holding(:currency, :lot) in ledger.book.holdings())
        if (currency == code && lot != null) lot.currency,
    };
    return all.singleOrNull ??
        (throw Stop(
          all.isEmpty
              ? 'The ledger has no $code any more.'
              : '$code has costs in ${all.join(' and ')}, so this can’t be entered yet.',
        ));
  }

  int record(Ledger ledger, String label, InvestmentEvent event, String said) {
    final batch = orStop(() => ledger.record(label, event));
    out.writeln(batch == null ? 'The ledger has that already.' : said);
    sayHowToUndo(batch);
    return 0;
  }
}

class SplitCommand extends EventCommand {
  SplitCommand(super.out);
  @override
  String get name => 'split';
  @override
  String get description =>
      'Say that a share was split, or that several became one. The day is the first with the new '
      'units.';
  @override
  String get invocation => 'fin split <what> <new units> for <old units>';

  @override
  int act(Ledger ledger, List<String> rest) {
    if (rest case [final what, final now, 'for', final before]) {
      final split = Split(
        codeOf(ledger, what),
        on,
        now: parseAmount(now),
        before: parseAmount(before),
      );
      if (split.now == split.before) throw const Stop('That would change nothing.');
      final said = '${split.now} ${split.commodity} for every ${split.before}';
      return record(ledger, 'Recorded $said', split, '$said from ${split.day.iso} on.');
    }
    throw const Stop('Say it like this: fin split ACME 20 for 1 --on 2030-04-02');
  }
}

class MoveCommand extends EventCommand {
  MoveCommand(super.out) {
    argParser
      ..addOption('from', help: 'The account that they left.', valueHelp: 'account')
      ..addOption('to', help: 'The account that they went to.', valueHelp: 'account');
  }
  @override
  String get name => 'move';
  @override
  String get description =>
      'Say that units of an investment went to another of your accounts, such as to another broker. '
      'They keep what they cost and when they were bought.';
  @override
  String get invocation => 'fin move <units> <what> --from <account> --to <account>';

  @override
  int act(Ledger ledger, List<String> rest) {
    final from = argResults!.option('from'), to = argResults!.option('to');
    if (rest case [final units, final what] when from != null && to != null) {
      final names = AccountNames(ledger), left = names.own(from), reached = names.own(to);
      final move = orStop(
        () => UnitsMoved(codeOf(ledger, what), on, parseAmount(units), from: left, to: reached),
      );
      final said = '${move.units} ${move.commodity} from $left to $reached';
      return record(ledger, 'Moved $said', move, 'Moved $said on ${move.day.iso}.');
    }
    throw const Stop('Say it like this: fin move 10 ACME --from old-broker --to new-broker');
  }
}

class MergerCommand extends EventCommand {
  MergerCommand(super.out) {
    argParser
      ..addOption('cash', help: 'The money that came too, for all.', valueHelp: 'amount')
      ..addOption('to', help: 'The account that got that money.', valueHelp: 'account')
      ..addOption('price', help: 'What one new share was worth then.', valueHelp: 'amount');
  }
  @override
  String get name => 'merger';
  @override
  String get description =>
      'Say that shares of one company became shares of another. The new ones keep the cost and the '
      'day of the old ones. Money that came too is a sale of a part.';
  @override
  String get invocation => 'fin merger <what> <new units> <new code> for <old units>';

  @override
  int act(Ledger ledger, List<String> rest) {
    final options = argResults!;
    final cash = options.option('cash'), to = options.option('to'), price = options.option('price');
    final hasAll = cash != null && to != null && price != null;
    final hasNone = cash == null && to == null && price == null;
    if (rest case [final what, final now, final into, 'for', final before] when hasAll || hasNone) {
      final code = codeOf(ledger, what);
      final merger = orStop(
        () => Merger(
          code,
          on,
          into: into.toUpperCase(),
          now: parseAmount(now),
          before: parseAmount(before),
          cash: cash == null
              ? null
              : MergerCash(
                  AmountValue(parseAmount(cash), currencyOf(ledger, code)),
                  to: AccountNames(ledger).own(to!),
                  newPrice: parseAmount(price!),
                ),
        ),
      );
      final said = '${merger.now} ${merger.into} for every ${merger.before} $code';
      return record(ledger, 'Recorded $said', merger, '$said from ${merger.day.iso} on.');
    }
    throw const Stop(
      'Say it like this: fin merger ACME 1 HERON for 3 --on 2030-04-02\n'
      'If money came too, add: --cash 500 --to broker --price 20.50',
    );
  }
}

class SpinOffCommand extends EventCommand {
  SpinOffCommand(super.out) {
    argParser.addOption(
      'cost',
      help: 'How much of the cost of the old ones goes to the new ones, in %. 0 for rights.',
      valueHelp: 'percent',
    );
  }
  @override
  String get name => 'spin-off';
  @override
  String get description =>
      'Say that a company gave shares of another company, or rights to buy more, for its own. '
      'Companies publish which part of the cost goes to the new ones.';
  @override
  String get invocation => 'fin spin-off <what> <new units> <new code> for <old units> --cost <%>';

  @override
  int act(Ledger ledger, List<String> rest) {
    final cost = argResults!.option('cost');
    if (rest case [final what, final now, final into, 'for', final before] when cost != null) {
      final spinOff = orStop(
        () => SpinOff(
          codeOf(ledger, what),
          on,
          into: into.toUpperCase(),
          now: parseAmount(now),
          before: parseAmount(before),
          costPart: _partFrom(cost),
        ),
      );
      final SpinOff(:commodity, :day) = spinOff;
      final said = '${spinOff.now} ${spinOff.into} for every ${spinOff.before} $commodity';
      return record(ledger, 'Recorded $said', spinOff, '$said from ${day.iso} on.');
    }
    throw const Stop('Say it like this: fin spin-off ACME 1 HERON for 5 --cost 12.5');
  }

  /// Unlike an amount, it can be zero.
  static Decimal _partFrom(String text) => switch (Decimal.tryParse(text.replaceFirst('%', ''))) {
    final percent? => percent * Decimal.parse('0.01'),
    null => throw Stop('“$text” isn’t a part of the cost. Write it like 12.5.'),
  };
}

class RightsCommand extends EventCommand {
  RightsCommand(super.out) {
    argParser
      ..addOption('in', help: 'The account that the rights are in.', valueHelp: 'account')
      ..addOption('from', help: 'The account that paid.', valueHelp: 'account')
      ..addOption('paid', help: 'What was paid for all.', valueHelp: 'amount');
  }
  @override
  String get name => 'use-rights';
  @override
  String get description =>
      'Say that you bought shares with rights. They cost what you paid and what the rights cost.';
  @override
  String get invocation =>
      'fin use-rights <units> <rights> for <new units> <what> --paid <amount> --in <account> '
      '--from <account>';

  @override
  int act(Ledger ledger, List<String> rest) {
    final options = argResults!;
    final (paid, account, from) = (
      options.option('paid'),
      options.option('in'),
      options.option('from'),
    );
    if (rest case [final units, final what, 'for', final got, final into]
        when paid != null && account != null && from != null) {
      final names = AccountNames(ledger), code = codeOf(ledger, what);
      final used = orStop(
        () => RightsUsed(
          code,
          on,
          parseAmount(units),
          account: names.own(account),
          into: into.toUpperCase(),
          got: parseAmount(got),
          paid: AmountValue(parseAmount(paid), currencyOf(ledger, code)),
          from: names.own(from),
        ),
      );
      final said = '${used.got} ${used.into} with ${used.units} $code';
      return record(ledger, 'Bought $said', used, 'Bought $said on ${used.day.iso}.');
    }
    throw const Stop(
      'Say it like this: fin use-rights 10 ACME-R for 10 ACME --paid 150 --in broker --from bank',
    );
  }
}

class ExpireCommand extends EventCommand {
  ExpireCommand(super.out) {
    argParser.addOption('in', help: 'The account that they were in.', valueHelp: 'account');
  }
  @override
  String get name => 'expire';
  @override
  String get description =>
      'Say that units are gone and nothing came for them, such as rights that you didn’t use. What '
      'they cost is a loss.';
  @override
  String get invocation => 'fin expire <units> <what> --in <account>';

  @override
  int act(Ledger ledger, List<String> rest) {
    final account = argResults!.option('in');
    if (rest case [final units, final what] when account != null) {
      final gone = orStop(
        () => UnitsExpired(
          codeOf(ledger, what),
          on,
          parseAmount(units),
          account: AccountNames(ledger).own(account),
        ),
      );
      final said = '${gone.units} ${gone.commodity}';
      return record(ledger, 'Took out $said', gone, '$said gone on ${gone.day.iso}.');
    }
    throw const Stop('Say it like this: fin expire 10 ACME-R --in broker');
  }
}
