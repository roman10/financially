/// Compares every balance and lot with the installed Beancount, on invented ledgers. Skipped where
/// Beancount or the private comparison script is missing: see oracle.dart.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'bank_statements.dart';
import 'oracle.dart' as beancount;

/// A lot as text. Repeating decimals can differ in their last digit, so numbers are cut short.
String _line(String account, Decimal number, String currency, [Lot? lot]) {
  String short(Decimal number) => '${number.withScale(20)}';
  final cost = lot == null ? '' : ' ${short(lot.cost)} ${lot.currency} ${lot.day.iso} ${lot.label}';
  return '$account ${short(number)} $currency$cost';
}

/// Returns what Beancount complains about.
List<Object?> _compare(String path, List<String?> days) {
  final file = loadBeancount(path);
  final book = Book.of(
    file.entries.map((entry) => entry.value),
    settings: file.settings.map((setting) => setting.value),
  );
  expect(book.transactions, isNotEmpty);
  var errors = const <Object?>[];

  for (final day in days) {
    final on = day == null ? null : Day.parse(day);
    final run = Process.runSync(beancount.python, [
      beancount.oracle,
      'state',
      path,
      if (day != null) ...['--on', day],
    ]);
    final state = jsonDecode(run.stdout as String) as Map<String, Object?>;
    errors = state['errors']! as List<Object?>;

    final balances = [
      for (final MapEntry(key: account, value: held)
          in (state['balances']! as Map<String, Object?>).entries)
        for (final MapEntry(key: currency, value: number)
            in (held! as Map<String, Object?>).entries)
          _line(account, Decimal.parse(number! as String), currency),
    ];
    expect([
      for (final MapEntry(key: account, value: held) in book.balances(on: on).entries)
        for (final MapEntry(key: currency, value: number) in held.entries)
          _line(account, number, currency),
    ], unorderedEquals(balances));

    final lots = [
      for (final [account as String, number as String, currency as String, lot as List<Object?>?]
          in (state['lots']! as List<Object?>).cast<List<Object?>>())
        _line(account, Decimal.parse(number), currency, switch (lot) {
          [final String cost, final String currency, final String day, final String? label] => Lot(
            Decimal.parse(cost),
            currency,
            Day.parse(day),
            label,
          ),
          _ => null,
        }),
    ];
    expect([
      for (final Holding(:account, :number, :currency, :lot) in book.holdings(on: on))
        _line(account, number, currency, lot),
    ], unorderedEquals(lots));
  }
  return errors;
}

/// Files cut from an invented history of money, purchases and sales, with the balances it had.
List<StatementFile> _bankFiles(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  Decimal money(int most) => d('${random.nextInt(most) + 1}.${10 + random.nextInt(90)}');
  Day dayOf(int day) => Day(2026, 1, 1).addDays(day);
  const days = 60;
  final cash = <(int, Decimal)>[], shares = <StatementRow>[], held = <String, int>{};
  for (var day = 0; day < days; day++) {
    for (var n = random.nextInt(3); n > 0; n--) {
      cash.add((day, pick([money(9), -money(9), Decimal.zero])));
    }
    final commodity = pick(['ACME', 'BRIO']), units = 1 + random.nextInt(9);
    final price = pick([d('10'), d('3.333'), d('12.5')]), paid = d('$units') * price;
    final has = held[commodity] ?? 0, sells = has > 0 && random.nextInt(3) == 0;
    final count = sells ? -min(has, units) : units;
    held[commodity] = has + count;
    final worth = sells ? d('${-count}') * price - d('0.35') : -(paid + pick([d('1.20'), d('0')]));
    // Some files leave out the money or the price.
    final (gives, asks) = pick([(true, true), (true, false), (false, true)]);
    shares.add(
      row(
        dayOf(day).iso,
        gives ? '${worth.withScale(2)}' : null,
        'TRADE $day',
        trade: trade('$count', commodity, asks ? '$price' : null),
      ),
    );
  }
  Decimal before(int day) =>
      cash.where((c) => c.$1 < day).fold(d('250.00'), (sum, c) => sum + c.$2);
  return [
    for (var from = 0; from < days; from += 10)
      file('$from.csv', [
        statement(
          [
            for (final (day, amount) in cash)
              if (day >= from && day < from + 15) row(dayOf(day).iso, '$amount', 'ROW $day'),
          ],
          stated: [
            StatedBalance(dayOf(from), before(from)),
            StatedBalance(dayOf(from + 15), before(from + 15)),
          ],
        ),
        statement(
          [
            for (final trade in shares)
              if (trade.day.compareTo(dayOf(from)) >= 0 &&
                  trade.day.compareTo(dayOf(from + 15)) < 0)
                trade,
          ],
          ledgerAccount: 'Assets:Kestrel:Shares',
          number: '700005678',
          currency: 'USD',
        ),
      ]),
  ];
}

/// A ledger with every kind of cost, sale and gap, many of which can't be worked out.
String _randomLedger(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  String account() => pick(const ['Assets:A', 'Assets:A:Sub', 'Assets:B', 'Assets:C', 'Assets:D']);
  String money() => pick(const ['USD', 'USD', 'CAD']);
  String shares() => pick(const ['HOOL', 'HOOL', 'LION']);
  String each() => pick(const ['10', '11', '10.00', '12.5', '3.333']);
  String day() => '2026-01-${10 + random.nextInt(15)}';
  String lot() => pick([
    '{}',
    '{}',
    '{${each()} ${money()}}',
    '{${each()} ${money()}, ${day()}}',
    '{${each()} ${money()}, "x"}',
    '{{${each()} ${money()}}}',
    '{${each()} # ${each()} ${money()}}',
    '{${money()}}',
    '{${day()}}',
  ]);
  String price() =>
      pick(['', '', ' @ ${each()} ${money()}', ' @@ ${each()} ${money()}', ' @ ${money()}']);
  String amount() => '${pick(const ['', '-'])}${pick(const ['5', '7.5', '20.00', '1.255'])}';

  String posting() => switch (random.nextInt(10)) {
    < 4 => '${pick(const ['1', '2', '3', '2.00'])} ${shares()} ${lot()}${price()}',
    < 7 => '-${pick(const ['1', '2', '3', '1.5'])} ${shares()} ${lot()}${price()}',
    7 => '${amount()} ${shares()}${price()}',
    _ => '${amount()} ${money()}',
  };

  final text = StringBuffer(
    'option "infer_tolerance_from_cost" "${pick(const ['TRUE', 'FALSE'])}"\n',
  );
  for (final (index, name) in ['A', 'A:Sub', 'B', 'C', 'D'].indexed) {
    final method = const ['STRICT', 'FIFO', 'LIFO', 'HIFO', 'STRICT_WITH_SIZE'][index];
    text.writeln('2026-01-01 open Assets:$name "$method"');
  }
  text.writeln('2026-01-01 open Equity:Opening');
  for (var i = 0; i < 400; i++) {
    switch (random.nextInt(12)) {
      case 0:
        text.writeln('${day()} pad ${account()} Equity:Opening');
      case 1:
        text.writeln('${day()} balance ${account()} ${amount()} ${money()}');
      default:
        text.writeln('${day()} * "Number $i"');
        for (var n = random.nextInt(3); n >= 0; n--) {
          text.writeln('  ${account()}  ${posting()}');
        }
        text.writeln('  ${account()}');
    }
  }
  return '$text';
}

void main() {
  final skip = beancount.without([beancount.python, beancount.example]);

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('book_oracle'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('Beancount\'s own example', () {
    final path = p.join(folder.path, 'example.beancount');
    Process.runSync(beancount.example, [
      '--seed',
      '1',
      '--date-begin',
      '2023-01-01',
      '--date-end',
      '2025-12-31',
      '-o',
      path,
    ]);
    _compare(path, [null, '2023-06-30', '2024-06-30', '2025-06-30']);
  }, skip: skip);

  test('bank files', () {
    for (var seed = 0; seed < 4; seed++) {
      final ledger = Ledger.inMemory();
      final random = Random(seed);
      for (final file in _bankFiles(random)..shuffle(random)) {
        ledger.importStatements([file]);
      }
      final problems = [...ledger.fileProblems, ...ledger.book.problems];
      final path = p.join(folder.path, 'bank$seed.beancount');
      File(path).writeAsStringSync(ledger.exportBeancount());
      ledger.close();
      expect(problems.map((problem) => problem.message), isEmpty, reason: 'seed $seed');
      expect(_compare(path, ['2026-01-20', null]), isEmpty, reason: 'seed $seed');
    }
  }, skip: skip);

  test('random ledgers', () {
    for (var seed = 0; seed < 5; seed++) {
      final path = p.join(folder.path, '$seed.beancount');
      File(path).writeAsStringSync(_randomLedger(Random(seed)));
      _compare(path, [null, '2026-01-16']);
    }
  }, skip: skip);
}
