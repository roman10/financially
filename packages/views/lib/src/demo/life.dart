import 'dart:math';

import 'package:ledger/ledger.dart';

import '../shared/days.dart';
import 'banks.dart';

/// Who the money goes to, with the category it is for and what it usually costs, in cents. The last
/// ones are new in the last months, so that nothing suggests a category.
const shops = [
  ('MARLOW MARKET', 'Expenses:Groceries', 6400),
  ('PEARL MINIMART', 'Expenses:Groceries', 1850),
  ('KITE CAFE', 'Expenses:Eating-Out', 980),
  ('SUNBIRD NOODLES', 'Expenses:Eating-Out', 760),
  ('COPPER KETTLE', 'Expenses:Eating-Out', 5200),
  ('ORCHID CABS', 'Expenses:Transport', 1720),
  ('ISLAND RAIL', 'Expenses:Transport', 2146),
  ('LANTERN BOOKS', 'Expenses:Books', 2480),
  ('WILLOW CLOTHING', 'Expenses:Shopping', 7990),
  ('PEBBLE PHARMACY', 'Expenses:Health', 2640),
  ('HARBOUR GYM', 'Expenses:Health', 8800),
  ('FINCH TOYS', 'Expenses:Kids', 3490),
  // Sometimes one and sometimes the other, so that a suggestion isn't sure.
  ('NOVA STORES', 'Expenses:Household', 4350),
  ('TINDER AND THYME', null, 6850),
  ('BRAMBLE STUDIO', null, 4200),
];

/// Everything else that the person knows the purpose of, by a part of the bank's text.
const known = {
  'HILLSIDE RENT': 'Expenses:Rent',
  'BRIGHT POWER': 'Expenses:Bills',
  'KESTREL MOBILE': 'Expenses:Bills',
  'STREAMBOX': 'Expenses:Bills',
  'LANTERN LABS': 'Income:Salary',
  'Interest': 'Income:Interest',
  'INTEREST': 'Income:Interest',
  'Dividend': 'Income:Dividends',
  'Ryokan': 'Expenses:Travel',
};

/// What happens at one bank account in one currency.
class DemoAccount {
  DemoAccount(this._opening);
  final int _opening;
  final _events =
      <({Day day, Day purchased, String text, int amount, Conversion? conversion, int order})>[];

  void add(Day day, String text, int amount, {Day? purchased, Conversion? conversion}) =>
      _events.add((
        day: day,
        purchased: purchased ?? day,
        text: text,
        amount: amount,
        conversion: conversion,
        order: _events.length,
      ));

  /// All rows up to the end of [until], oldest first.
  List<BankRow> rows(Day until) {
    var balance = _opening;
    return [
      for (final event
          in _events.toList()..sort((a, b) {
            final byDay = a.day.compareTo(b.day);
            return byDay != 0 ? byDay : a.order.compareTo(b.order);
          }))
        if (event.day.compareTo(until) <= 0)
          (
            day: event.day,
            purchased: event.purchased,
            text: event.text,
            amount: event.amount,
            balance: balance += event.amount,
            conversion: event.conversion,
          ),
    ];
  }

  List<BankRow> rowsOf(Month month) => [
    for (final row in rows(month.last))
      if (row.day.month == month) row,
  ];

  int balanceOn(Day day) => rows(day).lastOrNull?.balance ?? _opening;
}

/// The money of one invented person, from [first] for [count] months.
class DemoLife {
  DemoLife(this.first, this.count) {
    for (var m = 0; m < count; m++) {
      _live(first + m, left: count - 1 - m);
    }
  }

  final Month first;
  final int count;
  final _random = Random(7);

  final dbs = DemoAccount(812055), dbsUsd = DemoAccount(120000);
  final uob = DemoAccount(431020), ocbc = DemoAccount(2650000);
  final visa = DemoAccount(-64210), citi = DemoAccount(0);
  final wiseSgd = DemoAccount(0), wiseUsd = DemoAccount(0), wiseJpy = DemoAccount(0);
  final saxo = DemoAccount(0);
  final trades = <({Day day, String code, String name, int units, int price})>[];

  /// The day of each bill of the card.
  Iterable<Day> get billDays => [for (var m = 0; m <= count; m++) (first + m).first.addDays(11)];

  /// What the last bill counts and doesn't list.
  static const missing = 117300;

  int _about(int usual) => (usual * (0.75 + _random.nextDouble() / 2)).round();
  Day _in(Month month, [int until = 28]) => month.first.addDays(_random.nextInt(until));

  void _live(Month month, {required int left}) {
    Day on(int day) => month.first.addDays(day - 1);
    dbs
      ..add(on(1), 'STANDING ORDER HILLSIDE RENT', -240000)
      ..add(on(25), 'GIRO SALARY LANTERN LABS', 648000)
      ..add(on(26), 'TRANSFER TO OCBC 360 111-222222-333', -120000)
      ..add(on(26), 'TRANSFER TO UOB 1112223334', -260000)
      ..add(on(28), 'Interest Earned', 41);
    ocbc
      ..add(on(26), 'FUND TRANSFER FROM DBS 111-222222-5', 120000)
      ..add(month.last, 'INTEREST CREDIT', _about(4120));
    uob
      ..add(on(26), 'Inward Credit-FAST DBS 1112222225', 260000)
      ..add(on(4), 'BRIGHT POWER GIRO', -_about(18100))
      ..add(on(9), 'KESTREL MOBILE GIRO', -4815)
      ..add(month.last, 'Interest Credit', _about(980));
    dbsUsd.add(month.last, 'Interest Earned', 85);

    for (final (name, category, usual) in shops) {
      if (category == null && left > 1) continue;
      final times = usual < 1000
          ? 5
          : usual < 3000
          ? 2
          : 1;
      for (var i = 0; i < times; i++) {
        final day = _in(month), amount = -_about(usual);
        switch (_random.nextInt(6)) {
          case 0:
            uob.add(day, 'NETS Debit-Consumer $name', amount);
          case 1 || 2:
            citi.add(day.addDays(1), '$name SINGAPORE SG', amount);
          default:
            visa.add(
              day.addDays(1 + _random.nextInt(2)),
              '$name SINGAPORE',
              amount,
              purchased: day,
            );
        }
      }
    }
    visa.add(on(15), 'STREAMBOX.EXAMPLE', -2298, purchased: on(14));

    // Cards are paid from other accounts, whose text names the card.
    final bill = -visa.balanceOn(on(12)), owed = -citi.balanceOn(on(17));
    if (bill > 0) {
      uob.add(on(20), 'Bill Payment UOB CARD 4417222233334417', -bill);
      visa.add(on(20), 'PAYMENT THANK YOU', bill);
    }
    if (owed > 0) {
      ocbc.add(on(18), 'BILL PAYMENT CITI 5555222233337731', -owed);
      citi.add(on(18), 'PAYMENT THANK YOU', owed);
    }

    if (left % 3 == 0) {
      wiseSgd.add(on(6), 'Received money from ALEX EXAMPLE DBS', 90000);
      dbs.add(on(6), 'TRANSFER TO WISE', -90000);
      _convert(on(7), 'BALANCE-U${month.iso}', wiseSgd, 80000, 'SGD', wiseUsd, 59200, 'USD');
      wiseUsd.add(on(8), 'Sent money to SAXO', -50000);
      saxo.add(on(9), 'DEPOSIT WISE', 50000);
      ocbc.add(on(12), 'EPS SECURITIES 1234567', -101070);
      trades.add((
        day: on(12),
        code: 'KTE',
        name: 'KITE REIT',
        units: 1000,
        price: 100 + (count - left) % 7,
      ));
    }
    if (left % 3 == 1) saxo.add(on(17), 'Dividend HERON FUND', _about(2150));
    // A trip, paid in yen.
    if (left == 6) {
      wiseSgd.add(on(2), 'Received money from ALEX EXAMPLE DBS', 160000);
      dbs.add(on(2), 'TRANSFER TO WISE', -160000);
      _convert(on(2), 'BALANCE-J${month.iso}', wiseSgd, 140000, 'SGD', wiseJpy, 16100000, 'JPY');
      wiseJpy
        ..add(on(11), 'Card transaction issued by Ryokan Matsu', -9800000)
        ..add(on(14), 'Card transaction issued by Ryokan Umi', -4120000);
    }
    if (left == 3) {
      trades.add((day: on(21), code: 'KTE', name: 'KITE REIT', units: -500, price: 109));
      ocbc.add(on(21), 'EPS SECURITIES 1234567', 53430);
    }
    if (left == 0) _askAbout(on);
  }

  void _convert(
    Day day,
    String id,
    DemoAccount from,
    int amount,
    String currency,
    DemoAccount to,
    int becomes,
    String other,
  ) {
    final conversion = (id: id, amount: amount, from: currency, becomes: becomes, to: other);
    from.add(day, '', -amount, conversion: conversion);
    to.add(day, '', becomes, conversion: conversion);
  }

  /// What only a person can tell: which of two deposits a transfer is, and which of two rows the
  /// dinner is that they entered.
  void _askAbout(Day Function(int day) on) {
    dbs.add(on(3), 'PAYNOW TRANSFER ALEX', -80000);
    ocbc
      ..add(on(3), 'INCOMING FAST PAYMENT', 80000)
      ..add(on(4), 'INCOMING PAYNOW', 80000);
    citi
      ..add(on(8), 'COPPER KETTLE SINGAPORE SG', -9655)
      ..add(on(9), 'COPPER KETTLE ANNEX SINGAPORE SG', -9655);
    visa.add(on(10), 'KITE CAFE SINGAPORE', -3275, purchased: on(9));
  }
}
