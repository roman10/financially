import 'dart:convert';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import '../shared/days.dart';
import '../shared/rename.dart';
import '../ledger/now.dart';
import 'banks.dart';
import 'life.dart';

/// An invented person's bank files, and a ledger made from them as the app would.
///
/// They have most of what the app has to deal with: several currencies, a conversion, units of a
/// fund, a card bill as a PDF that doesn't add up, a card whose bank gives no balance and that has a
/// month without a file, transfers, and all kinds of questions. What it was for is known until three
/// months before the end.
class Demo {
  /// [today] is a day in the month after the last one in the files. It can be any, so that a demo to
  /// try by hand can be about now.
  factory Demo({Day? today, int months = 14}) {
    final now = today ?? defaultToday;
    return Demo._(now, DemoLife(now.month + -months, months));
  }
  Demo._(this.today, this._life);

  static final defaultToday = Day(2030, 12, 16);

  final Day today;
  final DemoLife _life;

  Month get lastMonth => today.month + -1;
  List<Month> get months => [for (var m = 0; m < _life.count; m++) _life.first + m];

  /// The files that are in the ledger.
  late final List<DemoFile> files = [
    for (final month in months) ..._filesOf(month),
    ocbcSecurities(_life.trades),
    ..._bills(),
  ];

  /// Files to import by hand: one that is in the ledger already, one that isn't, and one that no
  /// format fits.
  late final List<DemoFile> others = [
    files.first,
    wise('SGD', lastMonth, _life.wiseSgd.rowsOf(lastMonth)),
    (name: 'packing-list.csv', bytes: utf8.encode('Item,Count\nSocks,4\nMap,1\n')),
  ];

  /// A bank file that no format fits, to label the columns of. It isn't in [others], so that a
  /// demo of an import by hand stays as it was.
  late final DemoFile toLabel = unknownBank(lastMonth);

  List<DemoFile> _filesOf(Month month) => [
    dbs('SGD', month.last, _life.dbs.rowsOf(month), _life.dbs.balanceOn(month.last)),
    dbs('USD', month.last, _life.dbsUsd.rowsOf(month), _life.dbsUsd.balanceOn(month.last)),
    uobSavings(month, _life.uob.rowsOf(month)),
    ocbc(month, _life.ocbc.rowsOf(month), _life.ocbc.balanceOn(month.last)),
    // The month without a file.
    if (month != lastMonth + -2) citi(month, _life.citi.rowsOf(month)),
    // The last month hasn't been saved yet.
    if (month != lastMonth) ...[
      for (final (currency, account) in [
        ('SGD', _life.wiseSgd),
        ('USD', _life.wiseUsd),
        ('JPY', _life.wiseJpy),
      ])
        if (account.rowsOf(month) case final rows when rows.isNotEmpty) wise(currency, month, rows),
    ],
    if (_life.saxo.rowsOf(month) case final rows when rows.isNotEmpty) saxo(month, rows),
  ];

  Iterable<DemoFile> _bills() sync* {
    final days = [
      for (final day in _life.billDays)
        if (day.compareTo(today) <= 0) day,
    ];
    for (final (i, day) in days.indexed) {
      final since = i == 0 ? null : days[i - 1], isLast = i == days.length - 1;
      yield uobCard(
        day,
        [
          for (final row in _life.visa.rows(day))
            if (since == null || row.day.compareTo(since) > 0) row,
        ],
        before: -_life.visa.balanceOn(since ?? _life.first.first.addDays(-1)),
        total: -_life.visa.balanceOn(day) + (isLast ? DemoLife.missing : 0),
      );
    }
  }

  /// Fills an empty [ledger]: the files, a name for one account, what the person entered, and what
  /// the older rows were for.
  void fill(Ledger ledger) {
    final formats = builtInFormats();
    ledger.importStatements([
      for (final file in files) readStatement(file.name, file.bytes, formats),
    ]);
    RenameAccount('Assets:UOB:3334', 'UOB One').make(LedgerNow(ledger), (_) {});
    _enter(ledger);
    _sort(ledger);
  }

  void _enter(Ledger ledger) {
    void enter(int day, String payee, String amount, String category, String account) {
      final number = Decimal.parse(amount);
      ledger.enter(
        'Added $payee, S\$$amount',
        Transaction(
          Head(lastMonth.first.addDays(day - 1)),
          flag: '*',
          payee: payee,
          postings: [
            Posting(category, number: number, currency: 'SGD'),
            Posting(account, number: -number, currency: 'SGD'),
          ],
        ),
      );
    }

    // Only one row fits this one, and two fit the next.
    enter(9, 'Lunch with Noor', '32.75', 'Expenses:Eating-Out', 'Liabilities:UOB:Card:4417');
    enter(8, 'Dinner', '96.55', 'Expenses:Eating-Out', 'Liabilities:Citi:Card:7731');
    enter(12, 'Kopi', '4.50', 'Expenses:Eating-Out', 'Assets:Cash');
    enter(18, 'Haircut', '28.00', 'Expenses:Health', 'Assets:Cash');
    enter(27, 'Kopi', '1.80', 'Expenses:Eating-Out', 'Assets:Cash');
  }

  void _sort(Ledger ledger) {
    final until = (lastMonth + -3).last;
    final categories = <String, String>{};
    var nova = 0;
    for (final question in ledger.questions.whereType<WhatFor>()) {
      final Movement(:entry, :bankText, :isAtBank) = question.about;
      if (!isAtBank || entry.day.compareTo(until) > 0) continue;
      final category = _categoryOf(bankText!);
      if (category == null) continue;
      final isOther = bankText.contains('NOVA') && nova++ % 2 == 1;
      categories[entry.id!] = isOther ? 'Expenses:Shopping' : category;
    }
    ledger.categorise(categories, label: 'Sorted ${categories.length} transactions');
  }

  String? _categoryOf(String bankText) {
    for (final MapEntry(:key, :value) in known.entries) {
      if (bankText.contains(key)) return value;
    }
    for (final (name, category, _) in shops) {
      if (bankText.contains(name)) return category;
    }
    return null;
  }
}
