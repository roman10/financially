import 'dart:typed_data';

import 'package:ledger/statement.dart';

import 'changed_layout.dart';
import 'facts.dart';
import 'fingerprint.dart';
import 'format.dart';
import 'open.dart';
import 'pdf.dart';
import 'read.dart';
import 'recognise.dart';
import 'rows.dart';
import 'values.dart';

/// What one column of a bank's file holds. A person chooses one for each column of a file that no
/// format fits, and those make a format.
enum ColumnLabel {
  /// Nothing the app needs.
  nothing,

  /// The day the bank counts the row from.
  day,

  /// What the bank wrote about the row.
  text,

  /// The bank's own reference for it.
  reference,

  /// Money in and money out, in one column. Several columns can have it if only one of them is ever
  /// filled in.
  amount,
  moneyIn,
  moneyOut,

  /// What the account held after the row. It checks every row.
  balance,
  currency,

  /// A word such as DR or CR that says which way the amount went, which has no sign then.
  direction;

  /// The words that banks use for money in and money out, as they write them.
  static final moneyInWords = _written(const [
    'CR', 'C', 'Credit', 'Deposit', 'In', 'Haben', 'Bij', //
  ]);
  static final moneyOutWords = _written(const [
    'DR', 'D', 'DB', 'Debit', 'Withdrawal', 'Out', 'Soll', 'Af', //
  ]);
  static List<String> _written(List<String> words) => [
    for (final word in words) ...{word, word.toUpperCase(), word.toLowerCase()},
  ];

  /// Whether a file can have only one column with this.
  bool get isOnlyOne => this != nothing && this != amount && this != text;
}

/// Something a bank's file doesn't say, which only a person can settle.
enum Unsettled {
  /// No column holds dates the app can read.
  dayColumn,

  /// Several do, and the bank doesn't say which day it counts a row from.
  whichDayColumn,

  /// The dates could be read as day before month or the other way round.
  dayOrder,

  /// Columns hold amounts, and nothing says which is money in and which is money out.
  whichWayRound;

  /// Whether [labels] settle this, so that what the file doesn't say needn't be said again.
  bool isSettledBy(Labels labels) => switch (this) {
    dayColumn || whichDayColumn => labels.of(ColumnLabel.day).length == 1,
    dayOrder => labels.day.isNotEmpty,
    whichWayRound =>
      labels.of(ColumnLabel.amount).isNotEmpty ||
          labels.of(ColumnLabel.moneyIn).isNotEmpty ||
          labels.of(ColumnLabel.moneyOut).isNotEmpty,
  };
}

/// A file that no format fits, as a table whose columns can be labelled.
class LabelTable {
  LabelTable(this.lines, {required this.separator});

  /// Every line of the file that isn't blank, from the top.
  final List<Row> lines;

  /// What stands between two cells. Null if the file itself says where each cell ends, as a sheet
  /// does.
  final String? separator;

  /// How many cells the widest line has.
  late final int width = lines.fold(0, (most, l) => l.cells.length > most ? l.cells.length : most);
}

/// Opens [bytes] as a table whose columns can be labelled. Null if this kind of file can't be:
/// a PDF, or one that can't be opened at all.
LabelTable? tableToLabel(Uint8List bytes) {
  final RowSource source;
  try {
    source = openFile(bytes);
  } on CantOpen {
    return null;
  }
  if (source is PdfSource) return null;
  final (lines, separator) = source.withoutFormat;
  final filled = [
    for (final line in lines)
      if (!line.isBlank) line,
  ];
  return filled.isEmpty ? null : LabelTable(filled, separator: separator);
}

/// A way to read the days in a column, with what it makes of one of them.
class DayGuess {
  const DayGuess(this.pattern, {required this.example, required this.means});

  /// How the days are written, as a format says it.
  final String pattern;

  /// A day from the file that tells this way apart from the others, and the day it is then.
  final String example;
  final Day means;
}

/// What the contents of a table suggest. Whatever the file alone can't settle, such as whether the
/// day or the month comes first, is left to the person.
class LabelGuess {
  const LabelGuess({
    required this.header,
    required this.names,
    required this.columns,
    required this.days,
    required this.currency,
    required this.separator,
    required this.style,
    required this.arePositive,
    required this.toSettle,
    this.numbers = const [],
    this.balances = const [],
    this.currencies = const [],
    this.skip = const [],
    this.carriesOn = false,
    this.isSeveral = false,
  });

  /// The line with the names of the columns, counted from 1. Null if the file seems to have none.
  final int? header;

  /// Those names, in order. Empty without a header.
  final List<String> names;

  /// What each column holds, one for each column of the table.
  final List<ColumnLabel> columns;

  /// The ways the days can be read, the most likely first. More than one means the file alone
  /// doesn't say which it is. Empty if no column holds days this app can read.
  final List<DayGuess> days;

  /// The currency, if a column doesn't hold it and the file says it beside the amounts or somewhere
  /// above the table.
  final String? currency;

  /// What stands between two cells. Null if the file itself says where each cell ends.
  final String? separator;

  /// How the amounts are written.
  final NumberStyle style;

  /// Whether the amounts are nearly all above zero, as they are on a card that shows what is owed.
  final bool arePositive;

  /// What the file doesn't say, for the person to settle. Each is what it is about and a plain
  /// sentence, so that the sentence can be left out once it is settled.
  final List<(Unsettled, String)> toSettle;

  /// What the lines above the table can say the number of the account is, and its balance. The most
  /// likely comes first.
  final List<Fact> numbers, balances;

  /// What those lines can say the currency is. Not all of them are one, because banks have short names
  /// too.
  final List<Fact> currencies;

  /// Patterns for lines that aren't rows and repeat what the rows say, such as a total, or the balance
  /// before the first of them. See [Labels.skip].
  final List<String> skip;

  /// Whether lines between two rows only have more of the text of the first.
  final bool carriesOn;

  /// Whether the names of the columns are there again below a line with a number, so that the table can
  /// be about several accounts or cards. Only a person knows whether they belong together.
  final bool isSeveral;

  /// These labels, with what only a person can say.
  Labels labels({required String bank, required bool isOwed, String? currency}) => Labels(
    bank: bank,
    isOwed: isOwed,
    columns: columns,
    header: header,
    names: names,
    // More than one way to read them is for the person to settle, so none is chosen for them.
    day: days.length == 1 ? days.single.pattern : '',
    currency: columns.contains(ColumnLabel.currency) ? null : currency ?? this.currency,
    separator: separator,
    style: style,
    owedIsPositive: isOwed && arePositive,
    account: numbers.where(isSurelyNumber).firstOrNull,
    balance: balances.where(isSurelyBalance).firstOrNull,
    currencyAbove: currencies.where((of) => of.value == (currency ?? this.currency)).firstOrNull,
    skip: skip,
    carriesOn: carriesOn,
  );
}

/// What a person says about a file that no format fits, so that the app can read it and every file
/// with the same layout after it.
class Labels {
  const Labels({
    required this.bank,
    required this.isOwed,
    required this.columns,
    this.header,
    this.names = const [],
    this.day = '',
    this.currency,
    this.separator,
    this.style = const NumberStyle(),
    this.owedIsPositive = false,
    this.account,
    this.balance,
    this.currencyAbove,
    this.skip = const [],
    this.carriesOn = false,
    this.before,
  });

  /// The name of the bank, as a person writes it.
  final String bank;

  /// Whether the file is about money owed, such as a card, and not money the person has.
  final bool isOwed;

  /// What each column holds, one for each column of the file.
  final List<ColumnLabel> columns;

  /// The line with the names of the columns, counted from 1. Null if the file has none, and the
  /// columns are then told apart by what is in them.
  final int? header;

  /// Those names, in order. Empty without a header.
  final List<String> names;

  /// How the days are written, as a format says it, such as `%d/%m/%Y`.
  final String day;

  /// The currency of every amount in the file. Null if a column holds it.
  final String? currency;

  /// What stands between two cells, if it isn't a comma and the file doesn't say itself.
  final String? separator;

  /// How the amounts are written.
  final NumberStyle style;

  /// On a card, whether a purchase is written without a minus, so that the numbers are what is
  /// owed. It turns around a single column of amounts, and the balance.
  final bool owedIsPositive;

  /// Where the number of the account is above the table. Without it, every file with this layout is
  /// about the same account.
  final Fact? account;

  /// Where the balance is above the table. It counts only with [canHaveBalanceAbove].
  final Fact? balance;

  /// Where the currency is above the table. It counts only while that is [currency], and then the next
  /// file can be in another one.
  final Fact? currencyAbove;

  /// Patterns for lines that aren't rows and say nothing worth knowing.
  final List<String> skip;

  /// Whether a line without a day has more of the text of the row above it.
  final bool carriesOn;

  /// The format that read this bank's files before it changed their columns. What only that one says
  /// still counts, such as where the number of the account is.
  final Format? before;

  /// Whether what is above the table can say the balance: it is about one account, and no column says
  /// more.
  bool get canHaveBalanceAbove =>
      header != null &&
      of(ColumnLabel.balance).isEmpty &&
      of(ColumnLabel.currency).isEmpty &&
      before?.columns.account == null;

  /// [currencyAbove], if it counts.
  Fact? get _foundCurrency =>
      header != null && before == null && currency != null && currencyAbove?.value == currency
      ? currencyAbove
      : null;

  /// Whether [before] says where the currency is.
  bool get _hasCurrencyBefore =>
      before != null && (before!.find.currency != null || before!.currencyInName.isNotEmpty);

  Labels changed({
    String? bank,
    bool? isOwed,
    List<ColumnLabel>? columns,
    int? header,
    bool clearHeader = false,
    List<String>? names,
    String? day,
    String? currency,
    bool clearCurrency = false,
    bool? owedIsPositive,
    Fact? account,
    bool clearAccount = false,
    Fact? balance,
    bool clearBalance = false,
    List<String>? skip,
    bool? carriesOn,
    Format? before,
  }) => Labels(
    bank: bank ?? this.bank,
    isOwed: isOwed ?? this.isOwed,
    columns: columns ?? this.columns,
    header: clearHeader ? null : header ?? this.header,
    names: names ?? this.names,
    day: day ?? this.day,
    currency: clearCurrency ? null : currency ?? this.currency,
    separator: separator,
    style: style,
    owedIsPositive: owedIsPositive ?? this.owedIsPositive,
    account: clearAccount ? null : account ?? this.account,
    balance: clearBalance ? null : balance ?? this.balance,
    currencyAbove: currencyAbove,
    skip: skip ?? this.skip,
    carriesOn: carriesOn ?? this.carriesOn,
    before: before ?? this.before,
  );

  /// The same with money in and money out the other way round. Null if the file itself says which is
  /// which, or if only [before] knows.
  Labels? get turned {
    if (before != null || of(ColumnLabel.direction).isNotEmpty) return null;
    // It would turn a balance around too, which nothing says is wrong.
    if (of(ColumnLabel.amount).isNotEmpty) {
      return changed(owedIsPositive: !owedIsPositive, clearBalance: !isOwed);
    }
    if (of(ColumnLabel.moneyIn).isEmpty || of(ColumnLabel.moneyOut).isEmpty) return null;
    return changed(
      columns: [
        for (final label in columns)
          switch (label) {
            ColumnLabel.moneyIn => ColumnLabel.moneyOut,
            ColumnLabel.moneyOut => ColumnLabel.moneyIn,
            _ => label,
          },
      ],
    );
  }

  /// Two labellings are the same if everything a person chose in them is.
  @override
  bool operator ==(Object other) => other is Labels && other._given == _given;

  @override
  int get hashCode => _given.hashCode;

  Object get _given => (
    bank,
    isOwed,
    [for (final label in columns) label.index].join(','),
    header,
    names.join('\u0000'),
    day,
    currency,
    separator,
    style,
    owedIsPositive,
    account,
    balance,
    _foundCurrency,
    skip.join('\u0000'),
    carriesOn,
    before?.text,
  );

  /// The columns with [label], counted from 0.
  List<int> of(ColumnLabel label) => [
    for (final (i, chosen) in columns.indexed)
      if (chosen == label) i,
  ];

  /// What is still needed before a format can be made, in plain sentences. Empty when nothing is.
  List<String> get needs {
    final days = of(ColumnLabel.day), amounts = of(ColumnLabel.amount);
    final moneyIn = of(ColumnLabel.moneyIn), moneyOut = of(ColumnLabel.moneyOut);
    final currencies = of(ColumnLabel.currency);
    return [
      if (bank.trim().isEmpty) 'Write the name of the bank.',
      for (final label in ColumnLabel.values)
        if (label.isOnlyOne && of(label).length > 1)
          'Only one column can hold ${_said[label]}, and you have marked ${of(label).length}.',
      if (days.isEmpty) 'Say which column has the date.',
      if (of(ColumnLabel.text).isEmpty) 'Say which column says what each row was.',
      if (amounts.isEmpty && moneyIn.isEmpty && moneyOut.isEmpty)
        'Say which column has the amount, or which two have money in and money out.',
      if (amounts.isNotEmpty && (moneyIn.isNotEmpty || moneyOut.isNotEmpty))
        'A file has either one column with the amount, or two with money in and money out, and not '
            'both.',
      if (amounts.isEmpty && (moneyIn.isEmpty) != (moneyOut.isEmpty))
        'Say which column has ${moneyIn.isEmpty ? 'money in' : 'money out'} as well.',
      if (of(ColumnLabel.direction).isNotEmpty && amounts.isEmpty)
        'A column that says which way money went needs one with the amount.',
      if (days.isNotEmpty && DayPattern.tryParse(day)?.hasYear != true)
        'Say how the dates are written, with the year in them.',
      if (before case final before? when !canCarryOverTo(before, names))
        'This line doesn’t have the names that a file of ${before.bank} has. Choose the line that '
            'does, or say that this is another kind of file.',
      if (currencies.isEmpty && currency == null && !_hasCurrencyBefore)
        'Say which currency the amounts are in.',
      if (currencies.isNotEmpty && currency != null)
        'The currency comes either from a column or from what you choose, and not from both.',
      if (currency case final chosen? when !isCurrency(chosen))
        'A currency is three capital letters, such as SGD.',
    ];
  }

  static const _said = {
    ColumnLabel.day: 'the date',
    ColumnLabel.reference: 'the reference',
    ColumnLabel.moneyIn: 'money in',
    ColumnLabel.moneyOut: 'money out',
    ColumnLabel.balance: 'the balance',
    ColumnLabel.currency: 'the currency',
    ColumnLabel.direction: 'which way money went',
  };

  /// Where these accounts belong in the ledger, made from the name of the bank.
  String get ledgerAccount {
    final name = bank
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .map((word) => word.isEmpty ? '' : '${word[0].toUpperCase()}${word.substring(1)}')
        .join();
    final start = name.replaceFirst(RegExp('^[^A-Z0-9]+'), '');
    return '${isOwed ? 'Liabilities' : 'Assets'}:${start.isEmpty ? 'Bank' : start}';
  }

  /// These labels as a format file, in the same language as the formats that come with the app.
  /// [id] is the name of the format. What the file is called isn't in it, because the name can have the
  /// number of an account in it.
  String toToml({required String id}) {
    if (before != null) return carriedOver(this, id: id);
    // Without a line of names, nothing tells what is above the table.
    final account = header == null ? null : this.account;
    final balance = canHaveBalanceAbove ? this.balance : null;
    final found = _foundCurrency;
    final lines = [
      '# Made by Pursefolk from the labels on the columns of a file.',
      'id = ${_text(id)}',
      'bank = ${_text(bank.trim())}',
      'account = ${_text(ledgerAccount)}',
      if (currency case final currency? when found == null) 'currency = ${_text(currency)}',
      '',
      '[match]',
      if (header != null)
        'header = [${[for (final name in headerNames) _text(name)].join(', ')}]'
      else
        'shape = [${[for (final p in _shape) _pattern(p)].join(', ')}]',
      if (account != null || balance != null || found != null) ...[
        '',
        '[find]',
        if (account != null) 'account = ${_text(account.pattern)}',
        if (found != null) 'currency = ${_text(found.pattern)}',
        if (balance != null) 'balance = ${_text(balance.pattern)}',
        if (balance?.day case final day?) 'balance_day = ${_text(day.pattern)}',
      ],
      '',
      '[columns]',
      for (final label in written.keys)
        if (of(label) case final found when found.isNotEmpty)
          '${written[label]} = ${found.length == 1 ? _column(found.single) : '[${found.map(_column).join(', ')}]'}',
      if (of(ColumnLabel.direction).firstOrNull case final at?) ...[
        '',
        '[direction]',
        'column = ${_column(at)}',
        'money_in = [${ColumnLabel.moneyInWords.map(_text).join(', ')}]',
        'money_out = [${ColumnLabel.moneyOutWords.map(_text).join(', ')}]',
      ],
      '',
      '[read]',
      'day = ${_text(day)}',
      if (balance?.day case final of?) 'balance_day = ${_text(of.way)}',
      if (separator case final separator? when separator != ',') 'separator = ${_text(separator)}',
      if (style.decimalComma) 'decimal_comma = true',
      for (final (key, said) in writtenStyle)
        if (said != null) '$key = ${_text(said)}',
      if (owedIsPositive) 'owed_is_positive = true',
      '',
      '[rows]',
      if (skip.isNotEmpty) 'skip = [${skip.map(_text).join(', ')}]',
      'pending = [${_text(pendingPattern)}]',
      if (carriesOn) ...[
        '',
        '[continued]',
        'text = [${of(ColumnLabel.text).map(_column).join(', ')}]',
      ],
    ];
    return '${lines.join('\n')}\n';
  }

  /// What `[read]` says about [style] besides the comma. The letters of a currency aren't in it, because
  /// those of the account are always understood, also if the next file is in another one.
  List<(String, String?)> get writtenStyle => [
    ('minus', style.minus),
    ('plus', style.plus),
    ('symbol', isCurrency(style.symbol ?? '') ? null : style.symbol),
    ('thousands', style.thousands),
  ];

  /// The keys that each label is written under, in the order a format file has them.
  static const written = {
    ColumnLabel.day: 'day',
    ColumnLabel.text: 'text',
    ColumnLabel.reference: 'reference',
    ColumnLabel.amount: 'amount',
    ColumnLabel.moneyIn: 'money_in',
    ColumnLabel.moneyOut: 'money_out',
    ColumnLabel.balance: 'balance',
    ColumnLabel.currency: 'currency',
  };

  /// Fits a row in which a cell says that the bank hasn't posted it yet. A person can't know that some
  /// rows of the next file will say so, so every format made from labels has it.
  String get pendingPattern {
    final between = RegExp.escape(separator ?? ',');
    return '(?:^|$between)(?:Pending|PENDING|pending)(?:$between|\$)';
  }

  /// The names that a header needs to have. Blank ones at the end aren't columns.
  List<String> get headerNames =>
      writtenNames.sublist(0, writtenNames.lastIndexWhere((name) => name.isNotEmpty) + 1);

  /// The names of the columns, as many as there are columns. A header can be shorter than the rows
  /// below it, and then the columns without a name can't be labelled.
  List<String> get writtenNames => [
    for (var i = 0; i < columns.length; i++) i < names.length ? names[i] : '',
  ];

  /// A column as its name, where that is clear, and as its number otherwise. Counted from 1 in a
  /// format file.
  String _column(int at) => switch (reference(at)) {
    final String name => _text(name),
    final number => '$number',
  };

  /// What a format calls the column [at]: its name, or its number.
  Object reference(int at) {
    final names = writtenNames;
    final name = at < names.length ? names[at] : '';
    final isClear =
        name.isNotEmpty &&
        int.tryParse(name) == null &&
        names.where((other) => columnKey(other) == columnKey(name)).length == 1;
    return isClear ? name : at + 1;
  }

  /// A pattern for each column of a file without a header, so that such a file is known by what is
  /// in it. Only the dates tell one bank's file from another's.
  List<String> get _shape => [
    for (final label in columns)
      if (label == ColumnLabel.day) '(?:${dayShape(day)})?' else '.*',
  ];

  /// Text as TOML writes it, in double quotes.
  static String _text(String text) {
    final escaped = text.replaceAll('\\', r'\\').replaceAll('"', r'\"');
    return '"${escaped.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')}"';
  }

  /// A pattern as TOML writes it, in single quotes, so that its backslashes stay as they are.
  static String _pattern(String pattern) => "'$pattern'";
}

/// What a day looks like that is written as [way] says.
String dayShape(String way) => way.splitMapJoin(
  RegExp('%.'),
  onMatch: (m) => switch (m[0]!) {
    '%d' || '%m' => r'\d{1,2}',
    '%Y' => r'\d{4}',
    '%y' => r'\d{2}',
    '%b' => '(?:[A-Za-z]{3}|[Ss]ept|SEPT)',
    '%B' => '[A-Za-z]{3,}',
    '%t' => '(?:$timeShape)',
    _ => RegExp.escape(m[0]!),
  },
  onNonMatch: RegExp.escape,
);

/// A format made from a person's labels, and what it reads from their file.
class Labelled {
  const Labelled.needs(this.needs) : toml = null, format = null, read = null;
  const Labelled.read(this.toml, this.format, this.read) : needs = const [];

  /// What the labels still need before a format can be made, in plain sentences.
  final List<String> needs;

  /// The format as a format file, ready to be kept. Null while something is in [needs].
  final String? toml;
  final Format? format;

  /// What the file says, read with [format] by the usual reader, with its balance checks and its
  /// report of every line it couldn't read. Null while something is in [needs].
  final StatementFile? read;
}

/// Reads the file [name] with a format made from [labels], under the name [id].
///
/// It is read as if the formats in [others] were there too, so that a file which another format
/// also fits is noticed instead of being read twice over.
Labelled readLabelled(
  String name,
  Uint8List bytes,
  Labels labels, {
  required String id,
  List<Format> others = const [],
}) {
  if (labels.needs case final needs when needs.isNotEmpty) return Labelled.needs(needs);
  final toml = labels.toToml(id: id);
  final Format format;
  try {
    format = Format.parse(toml);
  } on FormatException {
    // Every mistake a person can make is in `needs`, so this is one of ours.
    return const Labelled.needs(['These labels don’t make a format this app can use.']);
  }
  try {
    return Labelled.read(toml, format, readStatement(name, bytes, [...others, format]));
  } on NotRecognised {
    // Why the file can't be read is said in plain words, because a person reads it: what the app
    // says about formats it knows is of no help to somebody who is labelling columns.
    try {
      readStatement(name, bytes, others);
      return const Labelled.needs([
        'Another bank’s file looks just like this one, so this one can be read as it is. Go back '
            'and import it without labelling anything.',
      ]);
    } on NotRecognised {
      return const Labelled.needs([
        'Nothing could be read from this file with these words on its columns. Look again at the '
            'line with the names of the columns, and at what each column holds.',
      ]);
    }
  }
}

/// A name for a format of a person's own that no format in [taken] has, so that it never takes the
/// place of one that comes with the app.
///
/// Its end follows from what the [labels] say. Ledgers carry these formats to other devices, so two for
/// the same bank can meet that nobody could compare when they were made.
String idForOwnFormat(Labels labels, {required Set<String> taken}) {
  final slug = labels.bank
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp('^-+|-+\$'), '');
  final Labels(:isOwed, :columns, :header, :names, :day, :currency) = labels;
  final Labels(:separator, :style, :owedIsPositive) = labels;
  final Labels(:account, :balance, :skip, :carriesOn, :before) = labels;
  final said = fingerprint([
    for (final column in columns) column.name,
    ...names,
    for (final other in [isOwed, header == null, day, currency, separator, style.minus]) '$other',
    '${style.decimalComma} $owedIsPositive',
    // Only where they are said, so that the formats made before these were keep their names.
    for (final (key, said) in labels.writtenStyle.skip(1))
      if (said != null) '$key $said',
    if (account != null) 'account ${account.pattern}',
    if (balance != null) 'balance ${balance.pattern} ${balance.day?.pattern}',
    if (labels._foundCurrency case final found?) 'currency ${found.pattern}',
    if (skip.isNotEmpty) ...['skip', ...skip],
    if (carriesOn) 'carries on',
    if (before != null) 'before ${before.text}',
  ]);
  final name = 'own.${slug.isEmpty ? 'bank' : slug}-${said.padLeft(6, '0').substring(0, 6)}';
  if (!taken.contains(name)) return name;
  for (var n = 2; ; n++) {
    if (!taken.contains('$name.$n')) return '$name.$n';
  }
}

/// What the contents of [table] suggest about its columns.
LabelGuess guessLabels(LabelTable table) {
  final header = _headerOf(table);
  final names = header == null ? null : _namesOf(header).join('\n');
  final body = [
    for (final line in table.lines)
      // The names can be there again, such as above the rows of a second card.
      if (line.line > (header?.line ?? 0) && _namesOf(line).join('\n') != names) line,
  ];
  final width = table.width;
  List<String> cellsOf(List<Row> lines, int at) => [
    for (final line in lines)
      if (!isBlank(line[at])) singleSpaced(line[at]),
  ];

  // A day in one column, read in every way that fits all of them.
  final days = <int, List<String>>{
    for (var i = 0; i < width; i++)
      if (cellsOf(body, i) case final cells)
        // A file can have a single row, and then nothing else tells.
        if (waysToReadDays(body.length == 1 ? [...cells, ...cells] : cells) case final ways
            when ways.isNotEmpty)
          // The number of an account can look like a day too, if nothing is between its digits.
          if (!_packed.hasMatch(cells.first) || _isNameOfDay.hasMatch(_nameAt(header, i))) i: ways,
  };
  // The bank counts a row from the day it posted it, not from that of a purchase.
  final postedAt = days.keys.where((i) => _isPosted.hasMatch(_nameAt(header, i))).firstOrNull;
  // Nothing is posted before it was bought. A bank whose file says so has the names the wrong way round.
  final swappedAt = postedAt == null
      ? null
      : days.keys
            .where((i) => i != postedAt && _isBought.hasMatch(_nameAt(header, i)))
            .where((i) => _isNeverBefore(body, i, postedAt, days))
            .firstOrNull;
  final dayAt = swappedAt ?? postedAt ?? days.keys.firstOrNull;

  // Lines without a day can have anything in any column, so only the others say what a column holds.
  final patterns = [for (final way in days[dayAt] ?? const <String>[]) DayPattern.tryParse(way)!];
  bool hasDay(Row line) => patterns.any((way) => way.parse(line[dayAt!]) != null);
  final dated = dayAt == null ? const <Row>[] : [...body.where(hasDay)];
  final rows = dated.isEmpty ? body : dated;
  final cells = [for (var i = 0; i < width; i++) cellsOf(rows, i)];

  // How numbers are written has to be known before any of them can be read.
  final maybeNumbers = [
    for (var i = 0; i < width; i++)
      if (!days.containsKey(i) && _mostly(cells[i], _looksLikeNumber.hasMatch)) i,
  ];
  final style = _styleOf([for (final i in maybeNumbers) ...cells[i]]);
  Decimal? number(String cell) => isBlank(cell) ? null : style.parse(cell);
  final byName = {
    for (var i = 0; i < width; i++)
      if (!days.containsKey(i)) i: ?_labelNamed(header, i),
  };
  bool isInOrOut(int i) => _inAndOut.contains(byName[i]);
  final numbers = [
    for (final i in maybeNumbers)
      if (_mostly(cells[i], (cell) => number(cell) != null) &&
          !_isOfUnits.hasMatch(_nameAt(header, i)) &&
          // A column of nothing but zeros, such as a fee, tells nothing.
          (isInOrOut(i) || cells[i].any((cell) => !(number(cell)?.isZero ?? true))))
        i,
  ];
  // Nothing may have come in for a month. The next file has it in that column.
  final empty = [
    for (var i = 0; i < width; i++)
      if (cells[i].isEmpty && isInOrOut(i)) i,
  ];

  final labels = [for (var i = 0; i < width; i++) ColumnLabel.nothing];
  if (dayAt != null) labels[dayAt] = ColumnLabel.day;

  // Which column is the balance, and which hold the amounts, follows from the numbers themselves:
  // a balance is the one before it plus what the row changed.
  final chain = _chainOf([
    for (final i in numbers) [for (final line in rows) number(singleSpaced(line[i]))],
  ], numbers);
  final isHalf =
      empty.isNotEmpty &&
      chain != null &&
      chain.amounts.length == 1 &&
      chain.amounts.keys.every(isInOrOut);
  final found = isHalf ? null : chain;
  final toSettle = <(Unsettled, String)>[];
  if (found != null) {
    labels[found.balance] = ColumnLabel.balance;
    for (final MapEntry(key: at, value: label) in found.amounts.entries) {
      labels[at] = label;
    }
  } else {
    for (final MapEntry(key: at, value: label) in _amountsByName([
      ...numbers,
      ...empty,
    ], byName).entries) {
      labels[at] = label;
    }
    // One column of numbers that nothing else explains holds the amount. Two could be either way
    // round, and only a person knows.
    final left = [
      for (final i in numbers)
        if (labels[i] == ColumnLabel.nothing) i,
    ];
    // Of several, the one that is called the amount, if it isn't one in the currency of a purchase.
    final called = [
      for (final i in left)
        if (_nameAt(header, i) case final name
            when name.contains('amount') && !_isForeign.hasMatch(name))
          i,
    ];
    final hasAmount = labels.any(
      (label) =>
          const {ColumnLabel.amount, ColumnLabel.moneyIn, ColumnLabel.moneyOut}.contains(label),
    );
    if (left.length == 1 && !hasAmount) {
      labels[left.single] = ColumnLabel.amount;
    } else if (called.length == 1 && !hasAmount) {
      labels[called.single] = ColumnLabel.amount;
    } else if (left.length > 1 && !hasAmount) {
      toSettle.add((
        Unsettled.whichWayRound,
        '${left.length == 2 ? 'Two columns hold' : '${left.length} columns hold'} amounts, and the '
            'file doesn’t say which is money in and which is money out. Say which, and the balance '
            'will show whether it is right.',
      ));
    }
  }

  // The widest of what is left describes the rows. A column of three capital letters is a currency.
  final rest = [
    for (var i = 0; i < width; i++)
      if (labels[i] == ColumnLabel.nothing && !days.containsKey(i)) i,
  ];
  // So are other codes, such as the kind of a transaction.
  final codes = [
    for (final i in rest)
      if (_mostly(cells[i], (cell) => isCurrency(currencyNamed(cell))) &&
          !_isForeign.hasMatch(_nameAt(header, i)))
        i,
  ];
  final currencyAt =
      codes.where((i) => RegExp('currency|ccy').hasMatch(_nameAt(header, i))).firstOrNull ??
      codes
          .where((i) => !RegExp('code|type|ref').hasMatch(_nameAt(header, i)))
          // Other words can have three letters as well, so the name has to say it or the words do.
          .where(
            (i) =>
                _isOfCurrency.hasMatch(_nameAt(header, i)) ||
                cells[i].every((cell) => isKnownCurrency(currencyNamed(cell))),
          )
          .firstOrNull;
  if (currencyAt != null) labels[currencyAt] = ColumnLabel.currency;
  final amountsAt = [
    for (final (i, label) in labels.indexed)
      if (label == ColumnLabel.amount) i,
  ];
  final directions = {...ColumnLabel.moneyInWords, ...ColumnLabel.moneyOutWords};
  final directionAt =
      amountsAt.isNotEmpty &&
          amountsAt.every((i) => cells[i].every((c) => !(number(c)?.isNegative ?? false)))
      ? rest.where((i) => i != currencyAt && _mostly(cells[i], directions.contains)).firstOrNull
      : null;
  if (directionAt != null) labels[directionAt] = ColumnLabel.direction;
  // A header can have fewer names than there are cells below it. Those can't be labelled by themselves.
  final last = header == null ? width - 1 : _namesOf(header).length - 1;
  final maybeText = [
    for (final i in rest)
      if (i <= last && labels[i] == ColumnLabel.nothing && !numbers.contains(i))
        if (cells[i].isNotEmpty) i,
  ];
  final textAt = _textIn(maybeText, header, cells);
  if (textAt != null) {
    labels[textAt] = ColumnLabel.text;
    // A bank that doesn't quote its text splits it at its commas. Then some rows have more cells than
    // others, and the last columns have the rest of it.
    final widths = [for (final line in rows) line.cells.length]..sort();
    final isSplit =
        rows.any((line) => line.cells.skip(last + 1).any((cell) => cell.isNotEmpty)) ||
        widths.last > last + 1 && widths.first < widths.last;
    for (var i = last; isSplit && i >= 0 && !numbers.contains(i) && rest.contains(i); i--) {
      if (labels[i] == ColumnLabel.nothing) labels[i] = ColumnLabel.text;
    }
  }

  if (days.length > 1) {
    toSettle.add((
      Unsettled.whichDayColumn,
      'More than one column holds a date. The one to mark is the day the bank counts the row from.',
    ));
  }
  if (dayAt == null) {
    toSettle.add((
      Unsettled.dayColumn,
      'No column holds dates this app can read. They need a day, a month and a year.',
    ));
  }
  final ways = dayAt == null ? const <String>[] : days[dayAt]!;
  if (ways.length > 1) {
    toSettle.add((
      Unsettled.dayOrder,
      'The dates could be read in more than one way, so say which is right.',
    ));
  }
  // Another column can be the number of an account, or of a cheque.
  final isKnown = labels.contains(ColumnLabel.amount);
  final amounts = [
    for (final i in numbers)
      if (isKnown ? labels[i] == ColumnLabel.amount : labels[i] != ColumnLabel.balance) ...cells[i],
  ].map(number).nonNulls;
  return LabelGuess(
    header: header?.line,
    names: header == null ? const [] : _namesOf(header),
    columns: labels,
    days: _guesses(ways, dayAt == null ? const [] : cells[dayAt]),
    currency: _currencyOf(style.symbol) ?? _currencyAbove(table, header),
    separator: table.separator,
    style: style,
    arePositive:
        amounts.where((amount) => !amount.isNegative).length >
        amounts.where((amount) => amount.isNegative).length,
    toSettle: toSettle,
    numbers: numbersAbove(table, header?.line),
    balances: labels.contains(ColumnLabel.balance)
        ? const []
        : balancesAbove(table, header?.line, decimalComma: style.decimalComma),
    currencies: currenciesAbove(table, header?.line),
    skip: dayAt == null
        ? const []
        : _linesToSkip(
            body,
            table.separator,
            dayAt: dayAt,
            hasDay: hasDay,
            hasAmount: (line) => labels.indexed.any(
              (label) =>
                  const {
                    ColumnLabel.amount,
                    ColumnLabel.moneyIn,
                    ColumnLabel.moneyOut,
                  }.contains(label.$2) &&
                  !isBlank(line[label.$1]),
            ),
          ),
    carriesOn: textAt != null && dayAt != null && _carriesOn(body, textAt, hasDay, number),
    isSeveral: header != null && _isSeveral(table, header),
  );
}

/// How the numbers in [cells] are written.
NumberStyle _styleOf(List<String> cells) {
  final numbers = [
    for (final cell in cells)
      if (_looksLikeNumber.firstMatch(cell)?.namedGroup('number') case final number?) number.trim(),
  ];
  final uses = <String, int>{};
  for (final cell in cells) {
    final found = _looksLikeNumber.firstMatch(cell);
    for (final symbol in [found?.namedGroup('before'), found?.namedGroup('behind')].nonNulls) {
      uses[symbol] = (uses[symbol] ?? 0) + 1;
    }
  }
  final (:minus, :plus) = _signsOf(cells);
  String? thousands() {
    for (final between in const [' ', '’', "'"]) {
      final isBetween = RegExp('^\\d{1,3}(?:$between\\d{3})+(?:[.,]\\d{1,2})?\$');
      // A number of an account can have spaces too, but no cents.
      if (numbers.any((n) => isBetween.hasMatch(n) && (between != ' ' || n.contains(_cents)))) {
        return between;
      }
    }
    return null;
  }

  final plain = NumberStyle(
    decimalComma: numbers.any(_decimalComma.hasMatch),
    minus: minus,
    plus: plus,
    thousands: thousands(),
  );
  // Another column can have the currency of a purchase, so the one that most have counts.
  final symbol = uses.isEmpty
      ? null
      : uses.entries.reduce((most, next) => next.value > most.value ? next : most).key;
  final isNeeded = symbol != null && cells.any((c) => c.contains(symbol) && plain.parse(c) == null);
  return isNeeded ? plain.withSymbol(symbol) : plain;
}

final _cents = RegExp(r'[.,]\d{1,2}$');

/// The currency that [symbol] is of. Null if several have it.
String? _currencyOf(String? symbol) => switch (symbol) {
  null => null,
  '€' => 'EUR',
  '£' => 'GBP',
  '₹' => 'INR',
  '฿' => 'THB',
  '₱' => 'PHP',
  '₩' => 'KRW',
  '₫' => 'VND',
  r'S$' => 'SGD',
  r'US$' => 'USD',
  r'HK$' => 'HKD',
  r'A$' => 'AUD',
  r'NZ$' => 'NZD',
  r'NT$' => 'TWD',
  'RM' => 'MYR',
  _ when isCurrency(symbol) => symbol,
  _ => null,
};

/// Names of the columns with a day, and of the one that the bank counts a row from.
final _isNameOfDay = RegExp('dat|day|tag|fecha|jour');
final _isPosted = RegExp('post|complet|booked');
final _isBought = RegExp('trans|purchase');

/// Whether the day in the column [at] is after the one in [other] in some of [lines], and before it in
/// none.
bool _isNeverBefore(List<Row> lines, int at, int other, Map<int, List<String>> days) {
  // With the day and the month either way round, which one is later isn't clear.
  if (days[at]!.length > 1 || days[other]!.length > 1) return false;
  final [first, second] = [
    for (final i in [at, other]) DayPattern.tryParse(days[i]!.single)!,
  ];
  var isAfter = false;
  for (final line in lines) {
    final day = first.parse(line[at]), than = second.parse(line[other]);
    if (day == null || than == null) continue;
    final order = day.compareTo(than);
    if (order < 0) return false;
    if (order > 0) isAfter = true;
  }
  return isAfter;
}

/// Which of the columns [at] says what a row was: the one whose name says so, and otherwise the one
/// with the most letters.
int? _textIn(List<int> at, Row? header, List<List<String>> cells) {
  if (at.isEmpty) return null;
  int letters(int i) => cells[i].fold(0, (sum, cell) => sum + cell.length);
  final said = [...at.where((i) => !_isKind.hasMatch(_nameAt(header, i)))];
  final byLetters = (said.isEmpty ? [...at] : said)
    ..sort((a, b) => letters(b).compareTo(letters(a)));
  for (final name in _textNames) {
    for (final i in byLetters) {
      // One that says far less than another only has a code.
      if (name.hasMatch(_nameAt(header, i)) && letters(i) * 2 >= letters(byLetters.first)) return i;
    }
  }
  return byLetters.first;
}

/// Names of the column that says what a row was, the surest first.
final _textNames = [
  RegExp('descri|narrat|particular|omschrijving|libell|concepto|beschreibung'),
  RegExp('merchant|payee|counterparty|beg(?:ue?|ü)nstigter|empf(?:ae?|ä)nger'),
  RegExp('verwendungszweck|buchungstext|details|memo|remark|^text|^name'),
];

/// Names of columns that only say of which kind a row is, or number it.
final _isKind = RegExp(
  r'type|category|code|status|state|currency|ccy|^id$|transactionid|time|cardno|cardnumber|ref|slip',
);

/// Patterns for those of [lines] that only repeat what the rows say. They fit nothing that a shop could
/// be called where a row can have it.
List<String> _linesToSkip(
  List<Row> lines,
  String? separator, {
  required int dayAt,
  required bool Function(Row) hasDay,
  required bool Function(Row) hasAmount,
}) {
  final between = RegExp.escape(separator ?? ',');
  // Which day it was can come after the words, but no other words can: a shop could have those.
  final rest = '(?:(?: as)? (?:at|of|on) \\d[^$between]*| *[^A-Za-z $between][^$between]*)?';
  String? balanceIn(Row line) {
    for (final cell in line.cells) {
      final words = _balanceWords.firstMatch(singleSpaced(cell))?[0];
      if (words != null && RegExp('^$words$rest\$').hasMatch(singleSpaced(cell))) return words;
    }
    return null;
  }

  return {
    for (final line in lines)
      if (!hasDay(line) || !hasAmount(line))
        if (balanceIn(line) case final words?)
          '(?:^|$between)$words$rest(?:$between|\$)'
        else if (line.cells.indexWhere((cell) => cell.isNotEmpty) case final first
            when !hasDay(line) &&
                // Then the day would be before it in a row.
                first >= dayAt &&
                _isTotal.hasMatch(singleSpaced(line[first])))
          ?patternForLine(line, separator: separator),
  }.toList();
}

final _balanceWords = RegExp(
  r'^(?:(?:opening|closing|previous|beginning|starting|ending) balance'
  r'|balance (?:b/?f|c/?f|(?:brought|carried) (?:forward|down))|[bc]/f)\b',
  caseSensitive: false,
);

/// Nothing but words that any bank uses, because they end up in the format, which isn't encrypted. A
/// person can still leave out a line that says more.
final _isTotal = RegExp(
  r'^(?:sub|grand )?-?totals?(?: (?:of|for|on) (?:this |the )?'
  r'(?:page|period|month|statement|account|card|transactions))?(?: \d+)?:?$',
  caseSensitive: false,
);

/// Whether the names in [header] are there again right below a line with the number of another account.
bool _isSeveral(LabelTable table, Row header) {
  final names = _namesOf(header).join('\n');
  Row? above;
  for (final line in table.lines) {
    if (line.line > header.line && above != null && _namesOf(line).join('\n') == names) {
      if (above.line != header.line && above.cells.any(RegExp(r'\d{4,}').hasMatch)) return true;
    }
    above = line;
  }
  return false;
}

/// Whether [lines] between two rows have more text for the first, and nothing else. A bank that doesn't
/// quote its text splits it at its commas, so it can go on in the next columns.
bool _carriesOn(
  List<Row> lines,
  int textAt,
  bool Function(Row) isRow,
  Decimal? Function(String) number,
) {
  var isAfterRow = false, isBetween = false;
  for (final line in lines) {
    if (isRow(line)) {
      if (isBetween) return true;
      isAfterRow = true;
      continue;
    }
    final said = [
      for (final (i, cell) in line.cells.indexed)
        if (cell.isNotEmpty) i,
    ];
    isBetween =
        isAfterRow &&
        said.isNotEmpty &&
        said.first == textAt &&
        said.last - said.first == said.length - 1 &&
        said.skip(1).every((i) => number(singleSpaced(line[i])) == null);
    isAfterRow = isBetween;
  }
  return false;
}

/// Every way the days in [cells] could be written, the most likely first. More than one means that
/// the file alone doesn't say which it is, as `03/04/2030` doesn't.
///
/// A way that leaves cells unread is left out, unless no way reads them all: the line below a table
/// often isn't a row.
List<String> waysToReadDays(Iterable<String> cells) {
  final filled = [
    for (final cell in cells)
      if (!isBlank(cell)) singleSpaced(cell),
  ];
  if (filled.isEmpty) return const [];
  final read = <String, int>{};
  for (final pattern in _patternsLike(filled.first)) {
    final days = DayPattern.tryParse(pattern);
    if (days == null || !days.hasYear) continue;
    read[pattern] = filled.where((cell) => days.parse(cell) != null).length;
  }
  final most = read.values.fold(0, (most, n) => n > most ? n : most);
  if (most < 2 || most * 4 < filled.length * 3) return const [];
  return [
    for (final MapEntry(key: pattern, :value) in read.entries)
      if (value == most) pattern,
  ]..sort(_likelier);
}

bool _isDay(String cell) =>
    _patternsLike(cell).any((way) => DayPattern.tryParse(way)?.parse(cell) != null);

/// Each of [ways], with a day from [cells] that tells it apart from the others.
List<DayGuess> _guesses(List<String> ways, List<String> cells) {
  final patterns = [for (final way in ways) DayPattern.tryParse(way)!];
  final filled = [
    for (final cell in cells)
      if (!isBlank(cell)) singleSpaced(cell),
  ];
  // One that every way reads, and that they don't all agree about.
  final telling = filled.where((cell) {
    final read = [for (final pattern in patterns) pattern.parse(cell)];
    return !read.contains(null) && read.toSet().length == read.length;
  });
  final example = telling.firstOrNull ?? filled.firstOrNull;
  if (example == null) return const [];
  return [
    for (final (i, way) in ways.indexed)
      if (patterns[i].parse(example) case final day?) DayGuess(way, example: example, means: day),
  ];
}

/// Days before months, a year of four digits, and a short month name, as most banks write them.
int _likelier(String a, String b) {
  int score(String pattern) {
    final parts = RegExp('%.').allMatches(pattern).map((m) => m[0]).toList();
    final yearFirst = parts.first == '%Y' || parts.first == '%y';
    final dayFirst = parts.indexOf('%d') < parts.indexWhere((p) => p != '%d' && p != '%y');
    return (yearFirst != dayFirst ? 4 : 0) +
        (parts.contains('%Y') ? 2 : 0) +
        (parts.contains('%B') ? 0 : 1);
  }

  final by = score(b).compareTo(score(a));
  return by != 0 ? by : a.compareTo(b);
}

final _timeBehind = RegExp('(?<=\\d)([T, ]+)(?:$timeShape)\$');
final _packed = RegExp(r'^(?:19|20)\d\d(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])$');
final _digits = RegExp(r'^\d+$'), _letters = RegExp('^[A-Za-z]+\$');
final _piece = RegExp(r'\d+|[A-Za-z]+');

/// Every pattern that could be behind a day written like [cell], such as `%d/%m/%Y` and `%m/%d/%Y`
/// for `03/04/2030`.
List<String> _patternsLike(String cell) {
  // What stands before the time is the day.
  if (_timeBehind.firstMatch(cell) case final time?) {
    final day = cell.substring(0, time.start);
    return [for (final way in _patternsLike(day)) '$way${time[1]}%t'];
  }
  // Eight digits in a row are a day if they start with a year.
  if (_packed.hasMatch(cell)) return const ['%Y%m%d'];
  final pieces = _piece.allMatches(cell).toList();
  if (pieces.length < 2 || pieces.length > 3) return const [];
  final kinds = [
    for (final piece in pieces)
      switch (piece[0]!) {
        final text when _letters.hasMatch(text) => [
          text.length == 3 || text.toLowerCase() == 'sept' ? '%b' : '%B',
        ],
        final text when !_digits.hasMatch(text) => const <String>[],
        final text => switch (text.length) {
          4 => const ['%Y'],
          2 => const ['%d', '%m', '%y'],
          1 => const ['%d', '%m'],
          _ => const <String>[],
        },
      },
  ];
  var ways = <List<String>>[const []];
  for (final kind in kinds) {
    ways = [
      for (final so in ways)
        for (final part in kind) [...so, part],
    ];
  }
  return [
    for (final way in ways)
      // DayPattern itself refuses the rest, such as two months or no day.
      if (DayPattern.tryParse(_written(cell, pieces, way)) != null) _written(cell, pieces, way),
  ];
}

/// [cell] with each of its [pieces] written as [way] says, and everything between them as it is.
String _written(String cell, List<RegExpMatch> pieces, List<String> way) {
  final out = StringBuffer();
  var at = 0;
  for (final (i, piece) in pieces.indexed) {
    out
      ..write(cell.substring(at, piece.start).replaceAll('%', ''))
      ..write(way[i]);
    at = piece.end;
  }
  return (out..write(cell.substring(at).replaceAll('%', ''))).toString();
}

/// What the line numbered [header] calls the columns, in order. Empty if the file has no such line,
/// or if [header] is null because no line holds the names.
List<String> namesOn(LabelTable table, int? header) {
  if (header == null) return const [];
  for (final line in table.lines) {
    if (line.line == header) return _namesOf(line);
  }
  return const [];
}

/// What [header] calls the column [at], as names are compared. Empty if it has no name.
String _nameAt(Row? header, int at) =>
    header != null && at < header.cells.length ? columnKey(header[at]) : '';

/// The line with the names of the columns: the first one above the rows that is all words and has a
/// cell for every column. Null if the file has no such line.
Row? _headerOf(LabelTable table) {
  // Some banks write more separators than there are columns, so a row right below it tells more.
  for (final (i, line) in table.lines.indexed) {
    if (i >= _lookDown) break;
    final names = _namesOf(line);
    if (names.length < 3 || names.any((name) => !_isName.hasMatch(name))) continue;
    // The first can be the balance before the rows.
    for (final next in table.lines.skip(i + 1).take(2)) {
      if (_namesOf(next) case final cells when cells.length <= names.length) {
        if (cells.any(_isDay)) return line;
      }
    }
  }
  for (final (i, line) in table.lines.indexed) {
    if (i >= _lookDown) break;
    final names = _namesOf(line);
    if (names.length < table.width || names.any((name) => !_isName.hasMatch(name))) continue;
    // A header has rows below it.
    if (table.lines.skip(i + 1).any((row) => row.cells.where((c) => c.isNotEmpty).length > 1)) {
      return line;
    }
  }
  return null;
}

/// How far down the header is looked for, as when a format is matched.
const _lookDown = 60;

/// A word that a column can be called: it starts with a letter, after anything but a digit or a
/// sign.
final _isName = RegExp(r'^[^\d\s+-]*[A-Za-z]');

/// The cells of a line. Blank ones at the end aren't columns.
List<String> _namesOf(Row row) {
  var count = row.cells.length;
  while (count > 0 && row.cells[count - 1].isEmpty) {
    count--;
  }
  return [for (final cell in row.cells.take(count)) singleSpaced(cell)];
}

/// Anything that could be an amount: digits, with a sign, brackets, a currency or letters such as
/// CR around them.
final _looksLikeNumber = RegExp(
  '^\\(?(?:[-+−] ?)?(?<before>$_symbol)? ?(?:[-+−] ?)?(?<number>\\d[\\d.,’\' ]*)'
  '(?: ?(?:CR|DR|-))?(?: ?(?<behind>$_symbol))?\\)?\$',
);

/// What stands beside a number for its currency.
const _symbol = r'(?:[A-Z]{0,2}\$|[€£¥₹₩฿₱₫]|RM|Rs\.?|(?!CR|DR)[A-Z]{3})';

/// A number written like `1.234,50`, where the comma can only be the point.
final _decimalComma = RegExp(r'\d,\d{1,2}$');

/// What stands behind an amount below zero in [cells], if it isn't a minus sign before it, and behind
/// one that isn't. `()` if such an amount is in brackets.
({String? minus, String? plus}) _signsOf(List<String> cells) {
  if (cells.any((cell) => cell.startsWith('(') && cell.endsWith(')'))) {
    return (minus: '()', plus: null);
  }
  final [credit, debit, minus] = [
    for (final sign in const ['CR', 'DR', '-']) cells.any((cell) => cell.endsWith(sign)),
  ];
  // Where both are written, CR is money that came in. A card that writes only CR means money back, and
  // everything else was spent.
  return switch ((credit, debit)) {
    (true, true) => (minus: 'DR', plus: 'CR'),
    (true, false) => (minus: 'CR', plus: null),
    (false, true) => (minus: 'DR', plus: null),
    _ => (minus: minus ? '-' : null, plus: null),
  };
}

/// Whether nearly every cell is so, and at least one is. A column can be nearly empty, and a file
/// can end with a line that isn't a row.
bool _mostly(List<String> cells, bool Function(String) isSo) {
  final found = cells.where(isSo).length;
  return found >= 1 && found * 4 >= cells.length * 3;
}

/// Which column is the balance, and what the others hold, worked out from the numbers alone: a
/// balance is the one before it plus what the row changed. Null if none of them runs on like that.
///
/// The amounts are read as they are written, so a card whose balance is what is owed comes out the
/// other way round. The balance then doesn't add up, and the person turns it around.
({int balance, Map<int, ColumnLabel> amounts})? _chainOf(
  List<List<Decimal?>> values,
  List<int> numbers,
) {
  if (numbers.length < 2) return null;
  for (final (at, column) in numbers.indexed) {
    final others = [
      for (final (i, other) in numbers.indexed)
        if (i != at) (i, other),
    ];
    // One column of amounts, or two for money in and money out, either way round.
    final ways = <Map<int, ColumnLabel>>[
      if (others.length == 1) {others.single.$2: ColumnLabel.amount},
      if (others.length == 2) ...[
        {others.first.$2: ColumnLabel.moneyIn, others.last.$2: ColumnLabel.moneyOut},
        {others.first.$2: ColumnLabel.moneyOut, others.last.$2: ColumnLabel.moneyIn},
      ],
    ];
    for (final way in ways) {
      final change = [
        for (var row = 0; row < values[at].length; row++)
          others.fold<Decimal?>(Decimal.zero, (sum, other) {
            final amount = values[other.$1][row] ?? Decimal.zero;
            return sum == null
                ? null
                : way[other.$2] == ColumnLabel.moneyOut
                ? sum - amount
                : sum + amount;
          }),
      ];
      if (_runsOn(values[at], change)) return (balance: column, amounts: way);
    }
  }
  return null;
}

/// Whether each balance is the one before it plus what that row changed, wherever both are there.
bool _runsOn(List<Decimal?> balance, List<Decimal?> change) {
  bool runs(List<Decimal?> balance, List<Decimal?> change) {
    var steps = 0;
    for (var i = 1; i < balance.length; i++) {
      final before = balance[i - 1], after = balance[i], amount = change[i];
      if (before == null || after == null || amount == null) continue;
      if (after - before != amount) return false;
      steps++;
    }
    return steps >= 2;
  }

  // Many banks write the newest row first.
  return runs(balance, change) || runs([...balance.reversed], [...change.reversed]);
}

/// What the names of the columns say that the amounts are, where the numbers don't.
Map<int, ColumnLabel> _amountsByName(List<int> numbers, Map<int, ColumnLabel> byName) {
  final found = {for (final at in numbers) at: ?byName[at]};
  // Money in without money out, or two balances, say nothing.
  final labels = found.values.toList();
  if (labels.toSet().length != labels.length) return const {};
  if (labels.contains(ColumnLabel.moneyIn) != labels.contains(ColumnLabel.moneyOut)) {
    return {
      for (final MapEntry(:key, :value) in found.entries)
        if (value == ColumnLabel.balance) key: value,
    };
  }
  return found;
}

const _inAndOut = {ColumnLabel.moneyIn, ColumnLabel.moneyOut};

/// What the name of the column [at] says that it holds.
ColumnLabel? _labelNamed(Row? header, int at) {
  final name = _nameAt(header, at).replaceAll(RegExp('[éèê]'), 'e');
  for (final MapEntry(key: word, value: label) in _byName.entries) {
    if (name.contains(word)) return label;
  }
  return switch (_inOrOut.firstMatch(name)?[1]) {
    'in' => ColumnLabel.moneyIn,
    'out' => ColumnLabel.moneyOut,
    _ => null,
  };
}

final _isOfCurrency = RegExp('curr|ccy|w[aä]e?hrung|devise|moneda|divisa|valuta|munt');

/// Names of columns that count shares and such, and not money.
final _isOfUnits = RegExp('^(?:quantity|qty|units|shares)|netshare');

/// These are in too many other words, such as `Running total`.
final _inOrOut = RegExp('^(?:amount)?(in|out)(?![a-z])');

final _isForeign = RegExp('foreign|exchange|original|fee');

/// Words in the name of a column, and what a column called that holds. The first that is in a name
/// decides, so the longer words come first.
const _byName = {
  'paidin': ColumnLabel.moneyIn,
  'paidout': ColumnLabel.moneyOut,
  'moneyin': ColumnLabel.moneyIn,
  'moneyout': ColumnLabel.moneyOut,
  'balance': ColumnLabel.balance,
  'deposit': ColumnLabel.moneyIn,
  'withdraw': ColumnLabel.moneyOut,
  'credit': ColumnLabel.moneyIn,
  'debit': ColumnLabel.moneyOut,
  'saldo': ColumnLabel.balance,
  'solde': ColumnLabel.balance,
  'haben': ColumnLabel.moneyIn,
  'soll': ColumnLabel.moneyOut,
  'abono': ColumnLabel.moneyIn,
  'cargo': ColumnLabel.moneyOut,
};

/// A currency that the lines above the table name, such as in `Currency: SGD`. Null if they name
/// none, or more than one.
String? _currencyAbove(LabelTable table, Row? header) {
  final found = <String>{};
  for (final line in table.lines) {
    if (line.line >= (header?.line ?? _lookDown)) break;
    for (final cell in line.cells) {
      for (final word in singleSpaced(cell).split(RegExp(r'[^A-Za-z]+'))) {
        if (isCurrency(word)) found.add(word);
      }
    }
  }
  return found.length == 1 ? found.single : null;
}
