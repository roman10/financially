import 'dart:io';

import 'support.dart';

/// Investments of an invented person: some sold, some moved and split, in two currencies, without a
/// price, without a cost, and sold before they were there.
class AddPortfolio extends LedgerChange<Message> {
  const AddPortfolio();
  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final folder = Directory.systemTemp.createTempSync('portfolio');
    try {
      final file = File('${folder.path}/portfolio.beancount')..writeAsStringSync(_text);
      now.ledger.importBeancount(file.path);
    } finally {
      folder.deleteSync(recursive: true);
    }
    return const Message('Portfolio added');
  }
}

const _text = '''
2030-01-01 open Assets:Cash
2030-01-01 open Assets:Broker "FIFO"
2030-01-01 open Assets:Other-Broker "FIFO"
2030-01-01 open Expenses:Fees
2030-01-01 open Income:Gains
2030-01-01 open Income:Salary
2030-01-01 open Income:Dividends
2030-01-01 open Equity:Opening
2030-01-01 commodity KITE
  name: "Kite Holdings"
2030-01-01 commodity NEST
  kind: "share"
2030-01-01 * "Before"
  Assets:Cash  20000.00 USD
  Assets:Cash  9000.00 SGD
  Equity:Opening
2030-01-07 * "Buy"
  Assets:Broker  10 KITE {300.00 USD}
  Expenses:Fees  4.50 USD
  Assets:Cash
2030-03-04 * "Three for one"
  Assets:Broker  -10 KITE {300.00 USD, 2030-01-07}
  Assets:Broker  30 KITE {100.00 USD, 2030-01-07}
2030-04-02 * "To the other broker"
  Assets:Broker  -10 KITE {}
  Assets:Other-Broker  10 KITE {100.00 USD, 2030-01-07}
2030-11-05 * "Sell"
  Assets:Broker  -12 KITE {} @ 118.00 USD
  Expenses:Fees  3.00 USD
  Assets:Cash  1413.00 USD
  Income:Gains
2030-02-05 * "Vest"
  Assets:Broker  8 HERON {150.00 USD}
  Income:Salary
2030-08-15 * "Dividend KITE"
  Assets:Cash  6.00 USD
  Income:Dividends
2030-08-16 * "Dividend"
  Assets:Cash  2.50 SGD
  Income:Dividends
2030-02-11 * "Buy"
  Assets:Broker  500 PEARL {2.00 SGD}
  Assets:Cash
2030-09-02 * "Sell"
  Assets:Broker  -500 PEARL {}
  Assets:Cash  880.00 SGD
  Income:Gains
2030-06-03 * "Sell first"
  Assets:Broker  -5 WREN {40.00 SGD}
  Assets:Cash
2030-06-04 * "From before"
  Assets:Broker  25 NEST
  Equity:Opening
2030-12-10 price KITE 121.00 USD
2030-12-10 price HERON 141.00 USD
2030-12-10 price USD 1.34 SGD
''';
