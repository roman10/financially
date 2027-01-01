import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import 'balances.dart';
import 'command.dart';

/// A command about each investment in each account.
abstract class _InvestmentsCommand extends LedgerCommand {
  _InvestmentsCommand(super.out) {
    addDayOption();
  }
  @override
  bool get takesArguments => false;

  /// Later than any price.
  static final _latest = Day(9999, 12, 31);

  /// Those that it is about.
  bool isShown(Position position) => true;

  /// Their titles.
  List<String> get columns;

  /// The columns with numbers, counted from 0.
  Set<int> get numbers;

  List<String> rowOf(Position position, Gains gains, Prices prices);

  @override
  int act(Ledger ledger, List<String> rest) {
    final prices = Prices.of(ledger);
    final positions = Investments.of(
      ledger.book,
      on: day,
      names: prices.assets.names,
    ).positions.where(isShown).toList();
    table([
      columns,
      for (final position in positions)
        rowOf(position, Gains.of([position], prices, on: day ?? _latest), prices),
    ], right: numbers);
    final short = {
      for (final Position(:wasShort, :commodity) in positions)
        if (wasShort) commodity,
    };
    if (short.isNotEmpty) {
      out.writeln(
        '\nMore of ${short.join(', ')} was sold than had come in. Selling what one doesn’t have yet '
        'isn’t supported, so what was gained isn’t known.',
      );
    }
    sayOldUnits(ledger, {for (final Position(:account) in positions) account});
    return 0;
  }

  static String _money(Decimal? amount) => amount == null ? 'unknown' : '${amount.withScale(2)}';
}

class HoldingsCommand extends _InvestmentsCommand {
  HoldingsCommand(super.out);
  @override
  String get name => 'holdings';
  @override
  String get description =>
      'Investments: how many units, what they cost, what they were last worth.';

  @override
  bool isShown(Position position) => position.isHeld;
  @override
  List<String> get columns => ['Account', 'Units', '', 'Cost', 'Value', '', 'Average cost'];
  @override
  Set<int> get numbers => {1, 3, 4, 6};

  @override
  List<String> rowOf(Position position, Gains gains, Prices prices) => [
    position.account,
    '${gains.units}',
    position.commodity,
    _InvestmentsCommand._money(gains.cost),
    _InvestmentsCommand._money(gains.worth),
    position.currency,
    switch (gains.averageCost) {
      final each? => '$each',
      null => '',
    },
  ];
}

class GainsCommand extends _InvestmentsCommand {
  GainsCommand(super.out);
  @override
  String get name => 'gains';
  @override
  String get description =>
      'Investments: what was gained on those held, by sales and with dividends, and the return on the '
      'money for the time that it was invested.';

  @override
  List<String> get columns => [
    'Account',
    '',
    'Held',
    'Sold',
    'Dividends',
    'Fees',
    'After fees',
    '',
    'Return',
  ];
  @override
  Set<int> get numbers => {2, 3, 4, 5, 6};

  @override
  List<String> rowOf(Position position, Gains gains, Prices prices) => [
    position.account,
    position.commodity,
    for (final amount in [gains.onHeld, gains.onSold, gains.dividends, gains.fees, gains.afterFees])
      _InvestmentsCommand._money(amount),
    position.currency,
    switch (Return.of([gains], prices, on: day ?? today())) {
      null => '',
      Return(:final rate, :final days, :final isYearly) =>
        '${(rate * 100).toStringAsFixed(1)}% ${isYearly ? 'a year' : 'in $days days'}',
    },
  ];
}
