import 'package:ledger/statement.dart';

import 'labels.dart';
import 'rows.dart';
import 'values.dart';

/// Something that a line above the table says about all of the file, such as the number of the
/// account, with the pattern that finds it in the next file.
class Fact {
  const Fact({required this.about, required this.value, required this.pattern, this.day});

  /// What stands before it, such as `Account Number:`.
  final String about;

  /// As the bank wrote it.
  final String value;

  /// For `[find]` in a format. It has none of [value] in it.
  final String pattern;

  /// Of which day it is, for a balance whose day the file gives.
  final FactDay? day;

  @override
  bool operator ==(Object other) =>
      other is Fact && other.pattern == pattern && other.day?.pattern == day?.pattern;

  @override
  int get hashCode => Object.hash(pattern, day?.pattern);
}

/// A day above the table.
class FactDay {
  const FactDay({required this.pattern, required this.way, required this.means});

  /// Finds it.
  final String pattern;

  /// How it is written, as a format says it.
  final String way;
  final Day means;
}

/// What the lines above the line [header] of [table] can say the number of the account is. Those that
/// call it an account or a card come first.
List<Fact> numbersAbove(LabelTable table, int? header) {
  final found = <Fact>[];
  for (final line in _above(table, header)) {
    for (final (:before, :about, :cell) in _cellsWithAbout(line, table)) {
      final value = _numberAtEnd.firstMatch(cell)?[1];
      if (value == null || RegExp(r'\d').allMatches(value).length < 6) continue;
      if (waysToReadDays([value, value]).isNotEmpty) continue;
      found.add(
        Fact(about: about, value: value, pattern: '$before(?<![\\d-])$_number${_end(table)}'),
      );
    }
  }
  return _once(found, first: _isAccount.hasMatch);
}

/// Whether [fact] is the number of the account, as far as its own words tell.
bool isSurelyNumber(Fact fact) => _isAccount.hasMatch(fact.about);

/// Whether [fact] is what the account held after the rows. What is available can leave out some.
bool isSurelyBalance(Fact fact) => !_isAvailable.hasMatch(fact.about);

/// What the lines above the line [header] of [table] can say the balance is. What was posted comes
/// before what is available, which leaves out what is still pending.
List<Fact> balancesAbove(LabelTable table, int? header, {bool decimalComma = false}) {
  final day = _dayAbove(table, header), found = <Fact>[];
  final amount = decimalComma ? r'-?[\d.]*\d(?:,\d+)?' : r'-?[\d,]*\d(?:\.\d+)?';
  final whole = RegExp('^(?:[A-Z]{3} )?($amount)\$');
  for (final line in _above(table, header)) {
    for (final (:before, :about, :cell) in _cellsWithAbout(line, table)) {
      if (!_isBalance.hasMatch(about) || _isOtherBalance.hasMatch(about)) continue;
      final value = whole.firstMatch(cell)?[1];
      if (value == null) continue;
      found.add(
        Fact(
          about: about,
          value: cell,
          pattern: '$before(?:[A-Z]{3} )?($amount)${_end(table)}',
          day: day,
        ),
      );
    }
  }
  return _once(found, first: (about) => !_isAvailable.hasMatch(about));
}

/// What the lines above the line [header] of [table] can say the currency is: three capital letters at
/// the start or at the end of a cell. They can also be the short name of a bank.
List<Fact> currenciesAbove(LabelTable table, int? header) {
  final found = <Fact>[], between = table.separator ?? ',';
  final end = _end(table);
  for (final line in _above(table, header)) {
    final first = line.cells.indexWhere((cell) => cell.isNotEmpty);
    if (first < 0) continue;
    void add(String about, String value, String pattern) {
      // What stands before it can have such a word too.
      if (RegExp(pattern).firstMatch(line.joined(between))?[1] != value) return;
      found.add(Fact(about: about, value: value, pattern: pattern));
    }

    for (final (:before, :about, :cell) in _cellsWithAbout(line, table)) {
      if (_startsWithCurrency.firstMatch(cell) case final start?) {
        // Its cell can go on, as with `SGD 450.75`, so the pattern says that anything can come after it.
        add(about, start[1]!, '$before([A-Z]{3})(?:[^A-Za-z].*)?\$');
      }
    }
    final said = line.cells[first];
    if (_endsWithCurrency.firstMatch(said) case final last?) {
      final about = said.substring(0, said.length - last[1]!.length);
      final start = '^${RegExp.escape(between) * first}';
      add(about.trim(), last[1]!, '$start${_plain(about)}([A-Z]{3})$end');
    }
  }
  return _once(found, first: RegExp('currency|ccy', caseSensitive: false).hasMatch);
}

final _startsWithCurrency = RegExp(r'^([A-Z]{3})(?![A-Za-z])');
final _endsWithCurrency = RegExp(r'[A-Za-z:].*(?<![A-Za-z])([A-Z]{3})$');

FactDay? _dayAbove(LabelTable table, int? header) {
  for (final line in _above(table, header)) {
    for (final (:before, :about, :cell) in _cellsWithAbout(line, table)) {
      if (!_isDayOfBalance.hasMatch(about)) continue;
      final ways = waysToReadDays([cell, cell]);
      // Which of several it is, the file doesn't say.
      if (ways.length != 1) continue;
      return FactDay(
        pattern: '$before(${dayShape(ways.single)})${_end(table)}',
        way: ways.single,
        means: DayPattern.tryParse(ways.single)!.parse(singleSpaced(cell))!,
      );
    }
  }
  return null;
}

/// A pattern that a line like [line] fits, by what its first cell with anything in it says. Null if
/// that is no word, because such a pattern would fit rows.
String? patternForLine(Row line, {required String? separator}) {
  final at = line.cells.indexWhere((cell) => cell.isNotEmpty);
  if (at < 0) return null;
  final said = singleSpaced(line.cells[at]);
  if (!RegExp('[A-Za-z]{2}').hasMatch(said)) return null;
  final between = RegExp.escape(separator ?? ',');
  return '^${between * at}${_plain(said)}(?:$between|\$)';
}

/// The lines above the table. None if no line has the names of the columns, because then nothing
/// tells where it starts.
Iterable<Row> _above(LabelTable table, int? header) =>
    header == null ? const [] : table.lines.takeWhile((line) => line.line < header);

/// Each cell of [line] that something says what it is about: the first cell of the line, or what
/// stands before a colon in the cell itself. `before` is the pattern for all that comes before it.
Iterable<({String before, String about, String cell})> _cellsWithAbout(
  Row line,
  LabelTable table,
) sync* {
  final between = RegExp.escape(table.separator ?? ',');
  final first = line.cells.indexWhere((cell) => cell.isNotEmpty);
  if (first < 0) return;
  final about = line.cells[first], start = '^${between * first}';
  for (final (i, cell) in line.cells.indexed) {
    if (i <= first || cell.isEmpty) continue;
    if (!RegExp('[A-Za-z]').hasMatch(about)) break;
    // What stands between is about this account alone, such as the name of its kind.
    yield (before: '$start${_plain(about)}$between.*?', about: about, cell: cell);
  }
  final colon = about.lastIndexOf(':');
  if (colon > 0 && colon < about.length - 1) {
    final said = about.substring(0, colon + 1);
    yield (
      before: '$start${_plain(said)}.*?',
      about: said,
      cell: about.substring(colon + 1).trim(),
    );
  } else if (_numberAtEnd.firstMatch(about) case final found? when found.start > 0) {
    final said = about.substring(0, about.length - found[1]!.length);
    yield (before: '$start${_plain(said)}', about: said.trim(), cell: found[1]!);
  }
}

/// [text] as a pattern, in which any number stands for another.
String _plain(String text) =>
    text.splitMapJoin(RegExp(r'\d+'), onMatch: (_) => r'\d+', onNonMatch: RegExp.escape);

/// Digits, also with spaces or dashes between them.
const _number = r'(\d[\d -]{4,}\d)';
final _numberAtEnd = RegExp('(?<![\\d.,-])$_number\$');
String _end(LabelTable table) => '(?=${RegExp.escape(table.separator ?? ',')}|\$)';

final _isAccount = RegExp(r'account|\bcard\b|a/c', caseSensitive: false);
final _isBalance = RegExp('balance', caseSensitive: false);
final _isOtherBalance = RegExp('opening|previous|limit|contribution|start', caseSensitive: false);
final _isAvailable = RegExp('available', caseSensitive: false);
final _isDayOfBalance = RegExp(
  r'\bas (at|of|on)\b|statement date|balance date',
  caseSensitive: false,
);

/// Each pattern once, those that [first] is true for before the others.
List<Fact> _once(List<Fact> found, {required bool Function(String about) first}) {
  final once = {for (final fact in found.reversed) fact.pattern: fact};
  final inOrder = [
    for (final fact in found)
      if (identical(once[fact.pattern], fact)) fact,
  ];
  return [
    ...inOrder.where((fact) => first(fact.about)),
    ...inOrder.where((fact) => !first(fact.about)),
  ];
}
