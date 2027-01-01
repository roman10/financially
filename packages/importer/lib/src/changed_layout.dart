import 'package:toml/toml.dart';

import 'facts.dart';
import 'format.dart';
import 'labels.dart';
import 'values.dart';

/// A file of a kind that the app knows, whose columns the bank has changed since.
class ChangedLayout {
  const ChangedLayout(this.labels, {required this.gone, required this.added});

  /// What its columns hold, as far as [Labels.before] tells. The rest is a guess from the file.
  final Labels labels;
  Format get before => labels.before!;

  /// The names of the columns that aren't there any more, and of those that are new.
  final List<String> gone, added;
}

/// The one of [formats] that [table] was laid out like before the bank changed it. Null if none is
/// close enough, or if what a format says of its columns can't be carried over to this file.
///
/// It is still about the same accounts, so if a format finds their number, it has to be here too.
ChangedLayout? changedLayout(LabelTable table, LabelGuess guess, List<Format> formats) {
  if (guess.header == null) return null;
  (ChangedLayout, double)? best;
  for (final format in formats) {
    if (!canCarryOver(format)) continue;
    final moved = MovedColumns(format, guess.names);
    final likeness = moved.likeness, isSameBank = _findsNumber(format, table, guess.header!);
    // Banks can rename nearly everything at once, but then the number is still where it was. If that
    // has moved instead, the file has to say clearly where it is now.
    if (moved.shared < 2 || likeness < (isSameBank ?? false ? 0.3 : 0.5)) continue;
    if (isSameBank == false && !guess.numbers.any(isSurelyNumber)) continue;
    final near = likeness + moved.inPlace / 1000;
    if (near <= (best?.$2 ?? 0)) continue;
    if (_labels(format, moved, table, guess) case final labels?) {
      best = (ChangedLayout(labels, gone: moved.gone, added: moved.added), near);
    }
  }
  return best?.$1;
}

/// Whether a file whose columns have these [names] still has all that [format] can't do without.
bool canCarryOverTo(Format format, List<String> names) =>
    MovedColumns(format, names).all(_needed(format)) != null;

/// The columns that say something about a row that would no longer be noticed without them.
Iterable<int> _needed(Format format) {
  final Format(:columns, :direction, :fee, :continued) = format;
  return [
    ?direction?.column,
    ?fee?.column,
    ?columns.account,
    ?columns.currency,
    ...columns.expect.keys,
    ...?continued?.text,
    ?continued?.account,
    ?continued?.currency,
  ];
}

/// Whether a format is only about what labels can say too, and about facts above the table and lines
/// between its rows.
bool canCarryOver(Format format) => format.match.header.isNotEmpty && isPlain(format);

/// Whether a format reads a simple table: rows of money, in one CSV file or sheet.
bool isPlain(Format format) =>
    format.pdfEnd == null &&
    format.match.isOneSheet &&
    format.trades == null &&
    format.holdings == null &&
    format.accounts.isEmpty &&
    format.balances.isEmpty &&
    format.split == null &&
    format.read.day.hasYear;

/// Where the columns of a format are in a file that has other names in its header.
class MovedColumns {
  MovedColumns(this.format, List<String> names)
    : _names = [for (final name in names) columnKey(name)],
      _written = names;
  final Format format;
  final List<String> _names, _written;

  /// The column that was the one at [before]. Null if its name isn't there, or is there twice.
  int? now(int before) {
    if (before >= format.match.header.length) return null;
    final wanted = {for (final name in format.match.header[before]) columnKey(name)};
    final at = [
      for (final (i, name) in _names.indexed)
        if (name.isNotEmpty && wanted.contains(name)) i,
    ];
    return at.length == 1 ? at.single : null;
  }

  /// Null if one of [before] isn't there any more.
  List<int>? all(Iterable<int> before) {
    final found = [for (final at in before) now(at)];
    return found.contains(null) ? null : found.cast<int>();
  }

  Iterable<int> get _before => Iterable.generate(format.match.header.length);
  int get shared => _before.where((at) => now(at) != null).length;

  /// How many are where they were. Of two layouts with the same names, it tells which one it was.
  int get inPlace => _before.where((at) => now(at) == at).length;
  double get likeness {
    final count = _names.where((name) => name.isNotEmpty).length;
    return shared / (count + format.match.header.length - shared);
  }

  List<String> get gone => [
    for (final at in _before)
      if (now(at) == null) format.match.header[at].first,
  ];
  List<String> get added {
    final kept = {for (final at in _before) ?now(at)};
    return [
      for (final (i, name) in _written.indexed)
        if (name.isNotEmpty && !kept.contains(i)) name,
    ];
  }
}

/// Null if [format] doesn't look for a number above the table.
bool? _findsNumber(Format format, LabelTable table, int header) => switch (format.find.account) {
  null => null,
  final pattern => findsAbove(pattern, table, header, format.read.separator),
};

/// Whether a line above the line [header] fits [pattern].
bool findsAbove(RegExp pattern, LabelTable table, int header, String separator) => table.lines
    .takeWhile((line) => line.line < header)
    .any((line) => pattern.firstMatch(line.joined(separator))?[0] != null);

Labels? _labels(Format format, MovedColumns moved, LabelTable table, LabelGuess guess) {
  final Format(:columns, :find, :read) = format;
  if (moved.all(_needed(format)) == null) return null;
  // Without it the person has to say it.
  final isCurrencyGone =
      find.currency != null && !findsAbove(find.currency!, table, guess.header!, read.separator);
  final isBalanceGone =
      find.balance != null && !findsAbove(find.balance!, table, guess.header!, read.separator);

  final labels = List.filled(guess.columns.length, ColumnLabel.nothing);
  void put(ColumnLabel label, Iterable<int?> before) {
    for (final at in before.nonNulls) {
      if (moved.now(at) case final now?) labels[now] = label;
    }
  }

  void guessed(Set<ColumnLabel> kinds) {
    for (final (i, label) in guess.columns.indexed) {
      if (kinds.contains(label) && labels[i] == ColumnLabel.nothing) labels[i] = label;
    }
  }

  put(ColumnLabel.text, columns.text);
  put(ColumnLabel.reference, [columns.reference]);
  put(ColumnLabel.balance, [columns.balance]);
  put(ColumnLabel.currency, [columns.currency]);
  put(ColumnLabel.day, [columns.day]);
  if (!labels.contains(ColumnLabel.day)) {
    final purchased = columns.purchased == null ? null : moved.now(columns.purchased!);
    final at = guess.columns.indexOf(ColumnLabel.day);
    if (at >= 0 && at != purchased) labels[at] = ColumnLabel.day;
  }
  // What says most about a row can be new, and nothing would tell that it is missing.
  guessed(const {ColumnLabel.text});
  final lines = [
    for (final line in table.lines)
      if (line.line > guess.header!)
        [for (var i = 0; i < labels.length; i++) singleSpaced(line[i])],
  ];
  // Columns of text that are gone can have become several.
  if (moved.all(columns.text) == null) {
    final kept = {for (var at = 0; at < format.match.header.length; at++) ?moved.now(at)};
    for (final (at, name) in guess.names.indexed) {
      if (kept.contains(at) || labels[at] != ColumnLabel.nothing) continue;
      final said = {
        for (final line in lines)
          if (!isBlank(line[at])) line[at],
      };
      final isText = said.length > 1 && said.any(RegExp('[A-Za-z]{2}').hasMatch);
      if (isText && !_isNoText.hasMatch(columnKey(name)) && waysToReadDays(said).isEmpty) {
        labels[at] = ColumnLabel.text;
      }
    }
  }
  _withoutRepeats(labels, lines);
  final money = [...columns.amount, ?columns.moneyIn, ?columns.moneyOut];
  if (moved.all(money) != null) {
    put(ColumnLabel.amount, columns.amount);
    put(ColumnLabel.moneyIn, [columns.moneyIn]);
    put(ColumnLabel.moneyOut, [columns.moneyOut]);
    put(ColumnLabel.direction, [format.direction?.column]);
  } else {
    guessed(const {
      ColumnLabel.amount,
      ColumnLabel.moneyIn,
      ColumnLabel.moneyOut,
      ColumnLabel.direction,
    });
  }

  final dayAt = labels.indexOf(ColumnLabel.day);
  final ways = dayAt < 0
      ? const <String>[]
      : waysToReadDays([
          for (final line in table.lines)
            if (line.line > guess.header!) line[dayAt],
        ]);
  final before = read.day.pattern;
  return Labels(
    bank: format.bank,
    isOwed: format.ledgerAccount.startsWith('Liabilities:'),
    columns: labels,
    header: guess.header,
    names: guess.names,
    day: ways.contains(before) ? before : (ways.length == 1 ? ways.single : ''),
    // Nothing is what makes the person say it.
    currency: isCurrencyGone && !labels.contains(ColumnLabel.currency)
        ? guess.currency ?? ''
        : format.currency,
    separator: guess.separator,
    style: NumberStyle(
      decimalComma: guess.style.decimalComma,
      minus: read.numbers.minus ?? guess.style.minus,
      plus: read.numbers.plus ?? guess.style.plus,
      symbol: read.numbers.symbol ?? guess.style.symbol,
      thousands: read.numbers.thousands ?? guess.style.thousands,
    ),
    owedIsPositive: read.owedIsPositive,
    // What the format itself looks for is left to it.
    account: _findsNumber(format, table, guess.header!) == false
        ? guess.numbers.where(isSurelyNumber).firstOrNull
        : null,
    balance: isBalanceGone ? guess.balances.where(isSurelyBalance).firstOrNull : null,
    carriesOn: format.continued != null || guess.carriesOn,
    before: format,
  );
}

/// The TOML of the format that [labels] were made from, for the columns of this file.
///
/// What only that format knows stays: where the number of the account is, which lines aren't rows, and
/// what the rows of a certain kind have to say.
String carriedOver(Labels labels, {required String id}) {
  final format = labels.before!, moved = MovedColumns(format, labels.names);
  final map = keysOf(format);
  Map<String, dynamic> table(String key) =>
      (map[key] ??= <String, dynamic>{}) as Map<String, dynamic>;
  Object at(int before) => labels.reference(moved.now(before)!);

  map['id'] = id;
  if (labels.bank.trim() != format.bank) map['bank'] = labels.bank.trim();
  if (labels.isOwed != format.ledgerAccount.startsWith('Liabilities:')) {
    map['account'] = labels.ledgerAccount;
  }
  switch (labels.currency) {
    case final currency?:
      map['currency'] = currency;
      map.remove('currency_in_name');
      table('find').remove('currency');
    case null:
      map.remove('currency');
      // A column that a person chose says it now.
      if (labels.of(ColumnLabel.currency).isNotEmpty) {
        map.remove('currency_in_name');
        table('find').remove('currency');
      }
  }
  table('match')
    ..['header'] = labels.headerNames
    ..remove('more_columns')
    // The new names say enough, and this can be about a line that isn't there any more.
    ..remove('contains');
  final Format(columns: was, :direction, :fee, :continued) = format;
  map['columns'] = {
    for (final MapEntry(key: label, value: key) in Labels.written.entries)
      if (labels.of(label) case final found when found.isNotEmpty)
        key: found.length == 1
            ? labels.reference(found.single)
            : [for (final at in found) labels.reference(at)],
    for (final (key, before) in [
      ('purchased', was.purchased),
      ('foreign_amount', was.foreignAmount),
      ('foreign_currency', was.foreignCurrency),
      ('account', was.account),
    ])
      if (before != null)
        if (moved.now(before) case final now? when labels.columns[now] == ColumnLabel.nothing)
          key: labels.reference(now),
  };
  // One of them alone says nothing.
  final now = table('columns');
  if (now.containsKey('foreign_amount') != now.containsKey('foreign_currency')) {
    now
      ..remove('foreign_amount')
      ..remove('foreign_currency');
  }
  switch (labels.of(ColumnLabel.direction).firstOrNull) {
    case null:
      map.remove('direction');
    case final now when direction != null:
      table('direction')['column'] = labels.reference(now);
    case final now:
      map['direction'] = {
        'column': labels.reference(now),
        'money_in': ColumnLabel.moneyInWords,
        'money_out': ColumnLabel.moneyOutWords,
      };
  }
  if (fee != null) table('fee')['column'] = at(fee.column);
  if (was.expect.isNotEmpty) {
    map['expect'] = {
      for (final MapEntry(key: before, :value) in was.expect.entries)
        labels.writtenNames[moved.now(before)!]: value,
    };
  }
  if (continued != null) {
    table('continued')['text'] = [for (final before in continued.text) at(before)];
    if (continued.account case final before?) table('continued')['account'] = at(before);
    if (continued.currency case final before?) table('continued')['currency'] = at(before);
  } else if (labels.carriesOn) {
    map['continued'] = {
      'text': [for (final at in labels.of(ColumnLabel.text)) labels.reference(at)],
    };
  }
  if (labels.account case final account?) table('find')['account'] = account.pattern;
  final read = table('read');
  if (format.find.balanceDay != null) read['balance_day'] = format.read.balanceDay.pattern;
  if (!labels.canHaveBalanceAbove) {
    table('find')
      ..remove('balance')
      ..remove('opening_balance');
    if (format.rows.closingBalance == null) {
      // Its day says nothing without it.
      table('find').remove('balance_day');
      read
        ..remove('balance_day')
        ..remove('ends_on_balance_day');
      table('rows').remove('days_overlap');
    }
  } else if (labels.balance case final balance?) {
    table('find')['balance'] = balance.pattern;
    if (balance.day case final day?) {
      table('find')['balance_day'] = day.pattern;
      read['balance_day'] = day.way;
    }
  }
  read['day'] = labels.day;
  for (final (key, value, isPlain) in <(String, Object?, bool)>[
    ('separator', labels.separator, labels.separator == null || labels.separator == ','),
    for (final (key, said) in labels.writtenStyle) (key, said, said == null),
    ('decimal_comma', true, !labels.style.decimalComma),
    ('owed_is_positive', true, !labels.owedIsPositive),
  ]) {
    isPlain ? read.remove(key) : read[key] = value;
  }
  final rows = table('rows');
  if (labels.skip.isNotEmpty) {
    rows['skip'] = {...?(rows['skip'] as List<dynamic>?), ...labels.skip}.toList();
  }
  rows['pending'] = {...?(rows['pending'] as List<dynamic>?), labels.pendingPattern}.toList();
  return '# Made by Pursefolk from the format ${format.id}, for a file with other columns.\n'
      '${TomlDocument.fromMap(map)}\n';
}

final _isNoText = RegExp('status|currency|ccy');

/// Takes the label off columns of text that only repeat what another one says too.
void _withoutRepeats(List<ColumnLabel> labels, List<List<String>> lines) {
  for (var at = 0; at < labels.length; at++) {
    if (labels[at] != ColumnLabel.text || lines.every((line) => line[at].isEmpty)) continue;
    final isRepeated = labels.indexed.any(
      (other) =>
          other.$2 == ColumnLabel.text &&
          other.$1 != at &&
          lines.every((line) => line[other.$1].contains(line[at])),
    );
    if (isRepeated) labels[at] = ColumnLabel.nothing;
  }
}

/// Everything that [format] says, to be changed. Comments aren't in it.
Map<String, dynamic> keysOf(Format format) =>
    _copy(TomlDocument.parse(format.text).toMap()) as Map<String, dynamic>;

Object? _copy(Object? value) => switch (value) {
  final Map<String, dynamic> map => {
    for (final MapEntry(:key, :value) in map.entries) key: _copy(value),
  },
  final List<dynamic> list => [for (final value in list) _copy(value)],
  _ => value,
};
