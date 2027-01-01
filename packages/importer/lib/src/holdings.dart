import 'package:ledger/statement.dart';

import 'format.dart';
import 'recognise.dart';
import 'rows.dart';
import 'values.dart';

/// What a statement says an account held in one investment.
class Holding {
  Holding(this.row, this._written);

  /// The line with its numbers, or the first of them.
  final Row row;

  /// The others.
  final _below = <Row>[];

  /// The name as it is in the table, which has the [commodity] in it.
  String _written;

  /// The rest of it.
  String name = '';
  String commodity = '';

  /// What only this bank calls it, if that is all that there is to call it by.
  String? ownCode;

  /// What it was worth before the rows and after them. Zero if the bank doesn't know.
  Decimal opening = Decimal.zero, closing = Decimal.zero;

  /// What was paid for units in the rows, and what they were sold for. Null if the bank doesn't say.
  Decimal? arrived, left;

  /// What was paid for the units that there are. Null if the bank doesn't say.
  Decimal? cost;

  /// What it paid into the account.
  Decimal income = Decimal.zero;

  /// How many there are after the rows.
  Decimal units = Decimal.zero;
}

/// Reads the [table] of what an account holds. [bank] is whose it is, and [unclear] is told about lines
/// that can't be understood.
List<Holding> readHoldings(
  Iterable<Row> table,
  Holdings format, {
  required String bank,
  required Decimal? Function(String cell) parse,
  required void Function(Row row, String why) unclear,
}) {
  final rows = table.where((row) => !row.isBlank);
  final all = format.lines > 1
      ? _overLines(rows, format, parse, unclear)
      : _onOneLine(rows, format, parse, unclear);
  all.removeWhere((holding) => format.skip.any((p) => p.hasMatch(singleSpaced(holding._written))));
  final read = <Holding>[];
  for (final holding in all) {
    final marked = singleSpaced(holding._written), marks = format.marks?.matchAsPrefix(marked);
    final written = marked.substring(marks?.end ?? 0);
    final RegExpMatch? known, found;
    if (format.code case final column?) {
      found = known = format.commodity.firstMatch(singleSpaced(holding.row[column]));
    } else {
      known = format.commodity.firstMatch(written);
      found = known ?? format.ownCode?.firstMatch(written);
    }
    final code = found?[1];
    final commodity = switch (code) {
      null => null,
      final code when known == null => commodityName('$bank-$code'),
      final code when format.code != null => commodityOf(code, bank: bank),
      final code => commodityName(code),
    };
    Decimal? number(int? column, {Row? of}) {
      final cell = column == null ? '' : (of ?? holding.row)[column];
      return isBlank(cell) ? Decimal.zero : parse(cell);
    }

    final last = format.closingLine == 1 ? holding.row : holding._below[format.closingLine - 2];
    final opening = number(format.opening), units = number(format.units);
    final closing = number(_closingIn(last, format), of: last);
    final arrived = number(format.arrived), left = number(format.left);
    final income = number(format.income), cost = number(format.cost);
    if (commodity == null ||
        opening == null ||
        closing == null ||
        units == null ||
        income == null ||
        arrived == null ||
        left == null ||
        cost == null) {
      unclear(
        holding.row,
        commodity == null
            ? 'This line doesn’t name an investment in the way that is expected.'
            : 'This line has something else where a number should be.',
      );
      continue;
    }
    read.add(
      holding
        ..commodity = commodity
        ..ownCode = known == null ? code : null
        ..name = format.code != null
            ? written
            : singleSpaced(written.replaceRange(found!.start, found.end, ' '))
        ..opening = opening
        ..closing = closing
        ..arrived = format.arrived == null ? null : arrived
        ..left = format.left == null ? null : left
        ..cost = format.cost == null ? null : cost
        ..income = income
        ..units = units,
    );
  }
  return read;
}

/// The investments in [rows] where each has its numbers on one line.
List<Holding> _onOneLine(
  Iterable<Row> rows,
  Holdings format,
  Decimal? Function(String cell) parse,
  void Function(Row row, String why) unclear,
) {
  final all = <Holding>[];
  // What is below a sum is the heading of other investments.
  var isAfterSum = false;
  for (final row in rows) {
    final closing = row[_closingIn(row, format)];
    // A line that a long name goes on in has nothing in the other columns. A bank can write that it
    // doesn't know what something is worth.
    if (row[format.opening ?? format.units].isNotEmpty &&
        (closing.contains(_digit) || closing.isNotEmpty && isBlank(closing))) {
      all.add(Holding(row, row[format.name]));
      isAfterSum = false;
    } else if (format.skip.any((p) => p.hasMatch(singleSpaced(row[format.name])))) {
      isAfterSum = true;
    } else if (isAfterSum && row.cells.every((cell) => parse(cell) == null)) {
      continue;
    } else if (all.isNotEmpty && row[format.name].isNotEmpty) {
      // A long name goes on below its first line, which has the numbers.
      all.last._written = '${all.last._written} ${row[format.name]}'.trim();
    } else if (row.cells.any((cell) => parse(cell) != null)) {
      unclear(row, _noName);
    }
  }
  return all;
}

const _noName = 'This line has a number but no name, so it isn’t clear what it is.';
final _digit = RegExp('[0-9]');

/// The investments in [rows] where each has several lines with numbers, and its name on the first. What
/// has no units is a heading, a sum, or something else on the page, which can also be between the lines
/// of one investment.
List<Holding> _overLines(
  Iterable<Row> rows,
  Holdings format,
  Decimal? Function(String cell) parse,
  void Function(Row row, String why) unclear,
) {
  final all = <Holding>[];
  bool isOpen() => all.isNotEmpty && all.last._below.length < format.lines - 1;
  void close() {
    if (isOpen()) unclear(all.removeLast().row, 'Some of the lines below this one are missing.');
  }

  for (final row in rows) {
    if (parse(row[format.units]) == null) {
      if (row[format.units].contains(_digit)) {
        unclear(row, 'This line has something else where a number should be.');
      }
    } else if (row[format.name].isNotEmpty) {
      close();
      all.add(Holding(row, row[format.name]));
    } else if (isOpen()) {
      all.last._below.add(row);
    } else {
      unclear(row, _noName);
    }
  }
  close();
  return all;
}

/// The column of [row] with what the units were worth after the rows.
int _closingIn(Row row, Holdings format) => format.closing.firstWhere(
  (column) => !isBlank(row[column]),
  orElse: () => format.closing.first,
);

/// What all investments in the table [part] paid into the account, by the line with their sum. Null
/// if there is none.
Decimal? incomeIn(Part part, Holdings format, {required Decimal? Function(String cell) parse}) {
  final Holdings(:income, :sum, :name) = format;
  if (income == null || sum == null) return null;
  final cells = [
    for (final row in part.table)
      if (sum.hasMatch(singleSpaced(row[name]))) row[income],
  ];
  if (cells.length != 1) return null;
  return isBlank(cells.single) ? Decimal.zero : parse(cells.single);
}

/// What each of [trades] came to, all of one investment and in one direction, with so many [places]
/// after the point. Null if one has no price, or if that doesn't fit the [sum] that the bank says.
List<Decimal>? tradeAmounts(List<Trade> trades, {required Decimal? sum, required int places}) {
  final amounts = <Decimal>[];
  // The bank worked with prices that it shows rounded, and each amount is rounded too, up or down.
  var rounded = Decimal.zero, largest = 0;
  for (final (i, Trade(:quantity, :price)) in trades.indexed) {
    if (price == null) return null;
    amounts.add((quantity.abs() * price).withScale(places));
    rounded += quantity.abs() * Decimal(BigInt.from(5), price.scale + 1);
    rounded += Decimal(BigInt.one, places);
    if (amounts[i] > amounts[largest]) largest = i;
  }
  if (sum == null) return amounts;
  final off = sum - amounts.fold(Decimal.zero, (all, amount) => all + amount);
  if (off.abs() > rounded) return null;
  amounts[largest] += off;
  return amounts;
}

/// How [rows] differ from what the bank says it paid and got for each of [holdings], as plain
/// sentences.
List<String> tradesMissing(List<Holding> holdings, List<StatementRow> rows, String currency) {
  final said = <String>[];
  final byCommodity = {for (final holding in holdings) holding.commodity: holding};
  final trades = [
    for (final row in rows)
      if (row.trade case final trade?) (trade, row.amount ?? Decimal.zero),
  ];
  for (final commodity in {...byCommodity.keys, for (final (trade, _) in trades) trade.commodity}) {
    final holding = byCommodity[commodity];
    var paid = Decimal.zero, got = Decimal.zero, units = Decimal.zero;
    for (final (trade, amount) in trades.where((t) => t.$1.commodity == commodity)) {
      trade.quantity.isNegative ? got += amount : paid -= amount;
      units += trade.quantity;
    }
    void compare(Decimal? bank, Decimal found, String what) {
      if (bank == null || bank == found) return;
      said.add(
        'By its own table, $bank $currency was $what $commodity, but the rows have $found, so '
        '${bank - found} is missing.',
      );
    }

    if (holding == null) {
      said.add('The rows trade $commodity, but it isn’t in the table of what the account holds.');
      continue;
    }
    compare(holding.arrived, paid, 'paid for');
    compare(holding.left, got, 'got for');
    // What there was before isn't said, except that it was nothing if it was worth nothing.
    if (holding.opening.isZero && holding.units != units) {
      said.add(
        'By its own table, it holds ${holding.units} $commodity, but the rows lead to $units.',
      );
    }
  }
  return said;
}
