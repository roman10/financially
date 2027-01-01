import 'package:ledger/statement.dart' show Day, Decimal;
import 'package:toml/toml.dart';

import 'values.dart';

/// How one bank lays out one kind of file, read from a small TOML file. It holds nothing personal.
///
/// Every key is explained in `formats/README.md`.
class Format {
  Format._({
    required this.text,
    required this.id,
    required this.bank,
    required this.ledgerAccount,
    required this.accounts,
    required this.balances,
    required this.currency,
    required this.currencyInName,
    required this.currencies,
    required this.words,
    required this.note,
    required this.notNeeded,
    required this.match,
    required this.pdfEnd,
    required this.pdfEndsWithPage,
    required this.pdfPage,
    required this.pdfNotRead,
    required this.pdfSkip,
    required this.pdfBeside,
    required this.pdfHeaderLines,
    required this.pdfCentred,
    required this.pdfCloseColumns,
    required this.holdings,
    required this.split,
    required this.find,
    required this.columns,
    required this.direction,
    required this.read,
    required this.rows,
    required this.fee,
    required this.foreign,
    required this.ownMoney,
    required this.continued,
    required this.trades,
    required this.shareSplits,
  });

  /// Throws a [FormatException] whose message is one plain sentence, starting with [source], the
  /// name of the file [toml] came from.
  factory Format.parse(String toml, {String? source}) {
    final file = source ?? 'This format';
    final Map<String, dynamic> map;
    try {
      map = TomlDocument.parse(toml).toMap();
    } on TomlParserException catch (e) {
      // The parser stops after the last thing it understood.
      final rest = toml.substring(e.offset);
      final at = e.offset + rest.length - rest.trimLeft().length;
      final line = '\n'.allMatches(toml.substring(0, at)).length + 1;
      throw FormatException('$file: what starts on line $line isn’t valid TOML.');
    } on TomlRedefinitionException catch (e) {
      throw FormatException('$file: “${e.name}” is there twice.');
    } on TomlException {
      throw FormatException('$file: this isn’t valid TOML.');
    }
    return _FormatReader(file, map, toml).read();
  }

  /// The TOML that it was made of.
  final String text;
  final String id;

  /// The same for every format of one bank.
  final String bank;

  /// Empty if [accounts] say it.
  final String ledgerAccount;

  /// The kinds of account that the tables of one file can be about.
  final List<AccountKind> accounts;

  /// Lines that say what is in an account, without its rows.
  final List<BalanceLine> balances;

  /// Set if every file of this format is in one currency.
  final String? currency;

  /// Currencies to look for in the name of a file that doesn't say which one it is in.
  final List<String> currencyInName;

  /// What the file says instead of the three letters of a currency.
  final Map<String, String> currencies;

  /// What a row is about in plain words, by what a cell with its text says instead.
  final Map<String, String> words;

  /// What a person has to check in every file of this kind.
  final String? note;

  /// Set if everything in these files also comes in another file: which one that is. The rows are
  /// read, so that a line that isn't understood is noticed, and then left out.
  final String? notNeeded;

  final Match match;

  /// Set if the files are PDFs: what fits the first line below the table on each page.
  final RegExp? pdfEnd;

  /// Whether nothing is below a table on its page. Then [pdfEnd] fits nothing.
  final bool pdfEndsWithPage;

  /// Where a page of a PDF says which one it is, and how many there are.
  final RegExp? pdfPage;

  /// Lines outside the tables of a PDF about something the app can't read yet.
  final List<RegExp> pdfNotRead;

  /// Those that look like rows but say nothing that a table doesn't say too.
  final List<RegExp> pdfSkip;

  /// Whether something else can stand to the right of the table.
  final bool pdfBeside;

  /// How many lines the names of the columns take at most.
  final int pdfHeaderLines;

  /// Whether a cell with several lines has the others of its row beside the middle of it.
  final bool pdfCentred;

  /// Whether there can be as little room between two columns as between two words.
  final bool pdfCloseColumns;

  /// Set if a PDF also has tables of what each account holds.
  final Holdings? holdings;

  /// Set if one column holds several facts.
  final ColumnSplit? split;
  final Find find;
  final Columns columns;

  /// Set if amounts are all positive and another column says which way the money went.
  final Direction? direction;
  final Read read;
  final Rows rows;

  /// Set if an amount can have a fee in it.
  final Fee? fee;

  /// Set if the text of a row can name its money in another currency: the letters of that, and how much.
  final RegExp? foreign;

  /// Lines about money that goes to another account of the same person or business, or comes from one.
  final List<RegExp> ownMoney;

  /// Set if a line without a day carries on the row above it.
  final Continued? continued;

  /// Set if the rows are investments that arrived or left.
  final Trades? trades;

  /// The share splits that are known.
  final List<ShareSplit> shareSplits;

  /// Every key a format can have, in its table. The empty name is for keys outside any table.
  static const keys = {
    '': ['id', 'bank', 'account', 'currency', 'currency_in_name', 'note', 'not_needed'],
    'currencies': <String>[],
    'words': <String>[],
    'match': ['header', 'more_columns', 'contains', 'sheet_above', 'sheet', 'shape'],
    'pdf': [
      'end', 'ends_with_page', 'page', 'not_read', 'skip', 'beside', 'header_lines', 'centred', //
      'close_columns',
    ],
    'accounts': ['above', 'column', 'worth', 'sums', 'account'],
    'balances': ['line', 'currency', 'account', 'loan', 'total'],
    'split': ['column', 'pattern'],
    'find': ['account', 'currency', 'opening_balance', 'balance', 'balance_day'],
    'columns': [
      'day', 'purchased', 'text', 'reference', 'amount', 'money_in', 'money_out', 'balance', //
      'foreign_amount', 'foreign_currency', 'account', 'currency',
    ],
    'direction': ['column', 'money_in', 'money_out'],
    'read': [
      'day', 'balance_day', 'old_units_day', 'separator', 'decimal_comma', 'minus', //
      'plus', 'symbol', 'thousands', 'owed_is_positive', 'ends_on_balance_day',
    ],
    'rows': [
      'skip', 'pending', 'old_units', 'opening_balance', 'closing_balance', //
      'days_overlap', 'balance_optional', 'not_in_balance',
    ],
    'fee': ['column', 'unless'],
    'foreign': ['pattern'],
    'own_money': ['rows'],
    'expect': <String>[],
    'continued': ['text', 'amount', 'account', 'currency', 'price_currency'],
    'trades': [
      'action', 'arrived', 'vested', 'left', 'given_and_sold', 'moved', 'units', 'price', //
      'commodity', 'name', 'cash', 'signed', 'place',
    ],
    'places': <String>[],
    'new_units': <String>[],
    'since_split': <String>[],
    'holdings': [
      'header', 'header_lines', 'name', 'commodity', 'opening', 'arrived', 'left', 'closing', //
      'units', 'skip', 'total', 'income', 'income_rows', 'sum', //
      'lines', 'closing_line', 'own_code', 'cost', 'total_cost', 'code', 'marks',
    ],
  };
}

/// A share split, which gave [now] units for every [before] that a person had.
class ShareSplit {
  const ShareSplit(this.said, {required this.now, required this.before, this.last});

  /// What the line that [Rows.oldUnits] finds says about this split, and about no other. If the split
  /// has a [last] day, it is what the commodity is called instead.
  final RegExp said;
  final Decimal now, before;

  /// The last day in units from before it. Then no line tells of the split, and the file has all of
  /// its rows as they are since then.
  final Day? last;
}

/// What a file must look like to be read with a format. [header] or [shape] is empty, or both if it
/// only has tables of what accounts hold.
class Match {
  const Match({
    required this.header,
    required this.moreColumns,
    required this.contains,
    required this.sheetAbove,
    required this.sheet,
    required this.shape,
  });

  /// The names of the columns. Some can have several.
  final List<List<String>> header;
  final bool moreColumns;

  /// What must fit a line above the table, or in a PDF any line that isn't in one.
  final RegExp? contains;

  /// For an Excel file with two sheets: the name of the first, whose rows are above the header.
  final String? sheetAbove;

  /// For an Excel file with several sheets: the name of the one with the table. What the others say
  /// can be found too.
  final String? sheet;
  bool get isOneSheet => sheetAbove == null && sheet == null;

  /// For a file without a header: a pattern for each column.
  final List<RegExp> shape;
}

/// A column that is cut into pieces, one for each group of [pattern]. They become columns after the
/// last one.
class ColumnSplit {
  const ColumnSplit(this.column, this.pattern, this.pieces);
  final int column;
  final RegExp pattern;

  /// How many there are.
  final int pieces;
}

/// A kind of account in a file that is about several. Either [above] or [column] is set.
class AccountKind {
  const AccountKind(
    this.ledgerAccount, {
    this.above,
    this.column,
    this.worth,
    this.sums = const {},
  });
  final String ledgerAccount;

  /// A table is about this kind if this fits the nearest line above it. Its group, if it has one, is
  /// the number of the account.
  final RegExp? above;

  /// The column that has what each row changes in this account.
  final int? column;

  /// Fits a line outside the tables with what all of the account was worth, first before the rows
  /// and then after them.
  final RegExp? worth;

  /// By what [Direction.column] says in some rows: what fits a line outside the tables with what all
  /// of those rows come to. It is for rows without an amount.
  final Map<String, RegExp> sums;

  /// Whether [above] finds the number of the account.
  bool get hasNumber => above != null && _groups(above!.pattern) > 0;

  /// For the number of the account, if all kinds share the one that the file gives.
  String get name => ledgerAccount.split(':').last.replaceAll('-', '');
}

/// An account of which a file only says the balance, or one whose table can leave it out.
class BalanceLine {
  const BalanceLine(
    this.ledgerAccount,
    this.line, {
    required this.currency,
    this.isLoan = false,
    this.total,
  });
  final String ledgerAccount;

  /// Fits the line outside the tables that says it. Its groups are the number of the account, the
  /// currency unless it is always the same, and the balance.
  final RegExp line;
  final String? currency;

  /// Whether it says what is owed for a loan, at the end of the day of the file's balance.
  final bool isLoan;

  /// Fits the line with the total of these accounts, with one group around that. They then share the
  /// [currency].
  final RegExp? total;
}

/// Patterns for facts written above the table. The first group is the value.
class Find {
  const Find({this.account, this.currency, this.openingBalance, this.balance, this.balanceDay});
  final RegExp? account, currency, openingBalance, balance, balanceDay;
}

/// Where each fact is in a row, counted from 0.
class Columns {
  const Columns({
    required this.count,
    required this.day,
    required this.purchased,
    required this.text,
    required this.reference,
    required this.amount,
    required this.moneyIn,
    required this.moneyOut,
    required this.balance,
    required this.foreignAmount,
    required this.foreignCurrency,
    required this.account,
    required this.currency,
    required this.expect,
  });

  /// For a file without rows.
  static const none = Columns(
    count: 0,
    day: 0,
    purchased: null,
    text: [],
    reference: null,
    amount: [],
    moneyIn: null,
    moneyOut: null,
    balance: null,
    foreignAmount: null,
    foreignCurrency: null,
    account: null,
    currency: null,
    expect: {},
  );

  /// How many the format names, with the pieces of a column that is split.
  final int count;
  final int day;
  final int? purchased, reference, moneyIn, moneyOut, balance;
  final int? foreignAmount, foreignCurrency, account, currency;
  final List<int> text;

  /// The amount is in the only one of these that isn't blank.
  final List<int> amount;

  /// What a column may hold. A row with anything else there isn't understood.
  final Map<int, List<String>> expect;
}

/// A column that says which way the money of a row went.
class Direction {
  const Direction({required this.column, required this.moneyIn, required this.moneyOut});
  final int column;
  final List<String> moneyIn, moneyOut;
}

/// How values are written.
class Read {
  const Read({
    required this.day,
    required this.balanceDay,
    required this.oldUnitsDay,
    required this.separator,
    required this.numbers,
    required this.owedIsPositive,
  });
  final DayPattern day;

  /// How the day of the balance is written. It always has a year, and [day] may not.
  final DayPattern balanceDay;

  /// How the day is written that a line about old units can name.
  final DayPattern oldUnitsDay;
  final String separator;

  /// How amounts and balances are written.
  final NumberStyle numbers;

  /// On a card, whether amounts and balances are what is owed, so that a purchase is positive.
  final bool owedIsPositive;
}

/// Lines that aren't rows of their own.
class Rows {
  const Rows({
    required this.skip,
    required this.pending,
    required this.oldUnits,
    required this.openingBalance,
    required this.closingBalance,
    required this.daysOverlap,
    required this.balanceOptional,
    required this.notInBalance,
  });

  /// Lines that say nothing worth knowing, lines about what the bank hasn't posted yet, and lines
  /// by which the bank says that some units are from before a share split. The first group of those
  /// can be the last day with old units.
  final List<RegExp> skip, pending, oldUnits;

  /// The line whose amount is the balance before the rows that follow it. A file about several
  /// statements has one for each.
  final RegExp? openingBalance;

  /// The line that has the balance after all rows of the account.
  final RegExp? closingBalance;

  /// Whether the last rows of one statement can have later days than the first rows of the next.
  final bool daysOverlap;

  /// Whether a row can lack its balance, such as where a bank only says it at the end of a day.
  final bool balanceOptional;

  /// A row that the balance beside it leaves out, because an earlier one already had it.
  final RegExp? notInBalance;

  /// Whether both balances are on lines that look the same, so that the first is the opening one.
  bool get balancesLookAlike =>
      openingBalance != null && openingBalance!.pattern == closingBalance?.pattern;
}

/// A fee that is part of the amount of a row. It becomes a row of its own.
class Fee {
  const Fee({required this.column, required this.unless});
  final int column;

  /// Lines that name a fee, although it isn't in their amount.
  final List<RegExp> unless;
}

/// Where a line that carries on the row above it has more facts about that row.
class Continued {
  const Continued({
    required this.text,
    required this.amount,
    this.account,
    this.currency,
    this.priceCurrency,
  });
  final List<int> text;

  /// Whether it can have the amount and the balance, if the lines above it have none.
  final bool amount;
  final int? account, currency, priceCurrency;
}

/// How to read units of an investment that arrived or left.
class Trades {
  const Trades({
    required this.action,
    required this.arrived,
    required this.vested,
    required this.left,
    required this.givenAndSold,
    required this.moved,
    required this.units,
    required this.price,
    required this.commodity,
    required this.name,
    required this.cash,
    required this.signed,
    required this.place,
    required this.places,
  });
  final int action, units;
  final int? price;

  /// What a person calls the investment.
  final int? name;

  /// The values of [action] that mean units arrived, and those that mean they left.
  final List<String> arrived, left;

  /// Those of [arrived] that mean an employer gave them.
  final List<String> vested;

  /// Those of [left] whose units came as a dividend the same day, without a row that says so.
  final List<String> givenAndSold;

  /// The values of [action] that mean units were moved without money, such as for a rights issue.
  final List<String> moved;

  /// Text, and columns to put between it.
  final List<Object> commodity;

  /// Whether the money comes from the same account and goes back to it, so that other rows are about
  /// that money alone.
  final bool cash;

  /// Whether the sign of the amount in those other rows says which way the money went. They have no
  /// units.
  final bool signed;

  /// The column that says where the units are held, and the ledger account for what it can say. One that
  /// isn't among [places] is the account that the file is about.
  final int? place;
  final Map<String, String> places;
}

/// How to read a table of what an account holds.
class Holdings {
  const Holdings({
    required this.header,
    required this.headerLines,
    required this.name,
    required this.commodity,
    required this.code,
    required this.marks,
    required this.opening,
    required this.arrived,
    required this.left,
    required this.closing,
    required this.units,
    required this.skip,
    required this.total,
    required this.income,
    required this.incomeRows,
    required this.sum,
    required this.lines,
    required this.closingLine,
    required this.ownCode,
    required this.cost,
    required this.totalCost,
  });

  /// The names of the columns. Some can have several.
  final List<List<String>> header;

  /// How many lines they take at most.
  final int headerLines;
  final int name;

  /// Finds the commodity in the name, or in the column [code] if there is one.
  final RegExp commodity;
  final int? code;

  /// Fits what can stand before a name and isn't a part of it, such as the number of a footnote.
  final RegExp? marks;

  /// Finds what only this bank calls an investment, in a name that [commodity] doesn't fit.
  final RegExp? ownCode;

  /// How many lines with numbers each investment takes, and the names of the columns too. If there are
  /// several, only the first has its name, and other lines without units aren't about one.
  final int lines;

  /// Which of these lines has what the units were worth, counted from 1.
  final int closingLine;

  /// The column with what was paid for the units that there are.
  final int? cost;

  /// The column with what the units were worth before the rows. It is only there if the rows are
  /// checked with it.
  final int? opening;

  /// The columns that can have what the units were worth after the rows. The first that isn't blank
  /// counts.
  final List<int> closing;

  /// The columns with what was paid for units in the rows, and what they were sold for.
  final int? arrived, left;

  /// The column with how many there are after the rows.
  final int units;

  /// Names of lines that aren't investments.
  final List<RegExp> skip;

  /// Fits lines outside the tables that say what some of the investments are worth together, or what
  /// they cost.
  final RegExp? total, totalCost;

  /// The column with what each investment paid into the account, and what [Direction.column] says in
  /// the rows with those payments. They are for rows without an amount.
  final int? income;
  final List<String> incomeRows;

  /// Fits the name of the line with the sum of all. Its [income] can have that of an investment that
  /// is gone, and so has no line any more.
  final RegExp? sum;
}

/// Turns TOML into a [Format], and every mistake in it into one plain sentence.
class _FormatReader {
  _FormatReader(this.file, this.map, this.text);
  final String file, text;
  final Map<String, dynamic> map;
  List<List<String>> _header = const [];
  int _count = 0;

  Never _fail(String message) => throw FormatException('$file: $message');

  static String _path(String table, String key) => table.isEmpty ? key : '$table.$key';

  Format read() {
    _checkKeys();
    final match = _match(), split = _split();
    final trades = _hasTable('trades') ? _trades() : null;
    final accounts = _accounts(), balances = _balances();
    final hasRows = match.header.isNotEmpty || match.shape.isNotEmpty;
    final columns = hasRows
        ? _columns(trades: trades != null, ofAccounts: [for (final kind in accounts) ?kind.column])
        : Columns.none;
    final direction = _hasTable('direction')
        ? Direction(
            column: _column('direction', 'column') ?? _missing('direction.column'),
            moneyIn: _texts('direction', 'money_in') ?? _missing('direction.money_in'),
            moneyOut: _texts('direction', 'money_out') ?? _missing('direction.money_out'),
          )
        : null;
    final hasCash = trades?.cash ?? false;
    if (direction != null && (columns.amount.isEmpty || trades != null && !hasCash)) {
      _fail(
        '[direction] needs “columns.amount”, and can’t be used with [trades] without “trades.cash”.',
      );
    }
    if (hasCash && columns.amount.isEmpty) _fail('“trades.cash” needs “columns.amount”.');
    if ((trades?.signed ?? false) && (!hasCash || direction != null)) {
      _fail('“trades.signed” needs “trades.cash”, and can’t be used with [direction].');
    }
    final fee = _hasTable('fee')
        ? Fee(
            column: _column('fee', 'column') ?? _missing('fee.column'),
            unless: _regExps('fee', 'unless'),
          )
        : null;
    if (fee != null && trades != null) _fail('[fee] can’t be used with [trades].');
    final foreign = _foreign(columns);
    final continued = _hasTable('continued')
        ? Continued(
            text: _columnList('continued', 'text') ?? _missing('continued.text'),
            amount: _flag('continued', 'amount'),
            account: _column('continued', 'account'),
            currency: _column('continued', 'currency'),
            priceCurrency: _column('continued', 'price_currency'),
          )
        : null;
    final find = Find(
      account: _pattern('find', 'account'),
      currency: _pattern('find', 'currency'),
      openingBalance: _pattern('find', 'opening_balance'),
      balance: _pattern('find', 'balance'),
      balanceDay: _pattern('find', 'balance_day'),
    );
    if (match.shape.isNotEmpty && _hasTable('find')) {
      _fail('[find] looks above the header, so it can’t be used with “match.shape”.');
    }
    final openingBalance = _pattern('rows', 'opening_balance', value: false);
    final closingBalance = _pattern('rows', 'closing_balance', value: false);
    if (closingBalance != null && find.balance != null) {
      _fail('the closing balance must come from only one of find.balance or rows.closing_balance.');
    }
    final hasWorth = accounts.any((kind) => kind.worth != null);
    for (final said in accounts.expand((kind) => kind.sums.keys)) {
      _checkSaid('accounts.sums', said, direction);
    }
    // With both balances, a file about several accounts is noticed when it's read.
    final hasBoth = find.openingBalance != null;
    if (hasBoth && find.balance == null) _fail('“find.opening_balance” needs “find.balance”.');
    final pdfEnd = _pdfEnd();
    if (pdfEnd != null && find.balance != null && !hasBoth) {
      _fail(
        '“find.balance” can’t be used with [pdf], because a PDF can be about several accounts. Use '
        '“rows.closing_balance”.',
      );
    }
    final read = _read();
    if (!read.day.hasYear && (find.balanceDay == null || _text('read', 'balance_day') == null)) {
      _fail(
        '“read.day” has no year (%Y or %y), so “find.balance_day” and “read.balance_day” must give '
        'a day that has one.',
      );
    }
    if (!read.balanceDay.hasYear) {
      _fail('“read.balance_day” must have a year (%Y or %y).');
    }
    if (read.day.hasYear &&
        find.balanceDay != null &&
        find.balance == null &&
        closingBalance == null &&
        hasRows &&
        !hasWorth) {
      _fail('“find.balance_day” needs “find.balance” or “rows.closing_balance” as well.');
    }
    final daysOverlap = _flag('rows', 'days_overlap');
    if (daysOverlap && (find.balanceDay == null || (find.balance ?? closingBalance) == null)) {
      _fail(
        '“rows.days_overlap” needs “find.balance_day”, and “find.balance” or '
        '“rows.closing_balance”.',
      );
    }
    for (final (key, pattern) in [
      ('rows.opening_balance', openingBalance),
      ('rows.closing_balance', closingBalance),
    ]) {
      if (pattern != null &&
          columns.balance == null &&
          columns.amount.length != 1 &&
          accounts.every((kind) => kind.column == null)) {
        _fail('“$key” needs “columns.balance”, or one column in “columns.amount”.');
      }
    }
    for (final (key, pattern) in [
      if (!hasBoth) ('find.balance', find.balance),
      ('rows.opening_balance', openingBalance),
      ('rows.closing_balance', closingBalance),
    ]) {
      // The line of a balance in the table can have it in the same column as the rows.
      final isAbove = pattern == find.balance;
      final others = {
        if (isAbove) 'columns.balance': columns.balance,
        'columns.account': columns.account,
        'columns.currency': columns.currency,
        'continued.account': continued?.account,
        'continued.currency': continued?.currency,
      };
      if (pattern != null && others.values.nonNulls.isNotEmpty) {
        _fail(
          '“$key” is for one account${isAbove ? ' whose rows have no balance' : ''}, so it can’t '
          'be used with ${_and(others.keys, 'or')}.',
        );
      }
    }
    final fixed = _text('', 'currency');
    final inName = _texts('', 'currency_in_name') ?? const [];
    final currencies = {
      for (final MapEntry(:key, :value) in _table('currencies').entries)
        key: value is String ? value : _fail('“currencies.$key” must be text in quotes.'),
    };
    for (final currency in [?fixed, ...inName, ...currencies.values]) {
      if (!isCurrency(currency)) {
        _fail('the currency “$currency” must be three capital letters, such as SGD.');
      }
    }
    final sources = {
      'currency': fixed != null,
      'currency_in_name': inName.isNotEmpty,
      'find.currency': find.currency != null,
      'columns.currency': columns.currency != null,
      'continued.currency': continued?.currency != null,
    };
    if (sources.values.where((set) => set).length != 1) {
      _fail('the currency must come from exactly one of ${_and(sources.keys, 'or')}.');
    }
    // Kinds of account can share a number that the file gives once.
    final numbered = accounts.where((kind) => kind.hasNumber);
    if ([find.account, columns.account, continued?.account, numbered.firstOrNull].nonNulls.length >
            1 ||
        accounts.isNotEmpty && (columns.account ?? continued?.account) != null) {
      _fail(
        'the account number must come from only one of find.account, columns.account, '
        'continued.account or [[accounts]].',
      );
    }
    if (accounts.isNotEmpty && pdfEnd == null) _fail('[[accounts]] can only be used with [pdf].');
    if (balances.isNotEmpty && (pdfEnd == null || find.balanceDay == null)) {
      _fail(
        '[[balances]] can only be used with [pdf], and needs “find.balance_day”, which says when '
        'the accounts held them.',
      );
    }
    if (accounts.isNotEmpty && map.containsKey('account')) {
      _fail('“account” can’t be used with [[accounts]], where each has its own.');
    }
    return Format._(
      text: text,
      id: _need('', 'id'),
      bank: _need('', 'bank'),
      ledgerAccount: accounts.isEmpty ? _ledgerAccount(map, 'account') : '',
      accounts: accounts,
      balances: balances,
      currency: fixed,
      currencyInName: inName,
      currencies: currencies,
      words: {
        for (final MapEntry(:key, :value) in _table('words').entries)
          key: value is String && value.trim().isNotEmpty
              ? value
              : _fail('“words.$key” must be text in quotes.'),
      },
      note: _text('', 'note'),
      notNeeded: _text('', 'not_needed'),
      match: match,
      pdfEnd: pdfEnd,
      pdfEndsWithPage: _flag('pdf', 'ends_with_page'),
      pdfPage: _pdfPage(),
      pdfNotRead: _regExps('pdf', 'not_read'),
      pdfSkip: _regExps('pdf', 'skip'),
      pdfBeside: _flag('pdf', 'beside'),
      pdfHeaderLines: _upToNine('pdf', 'header_lines'),
      pdfCentred: _flag('pdf', 'centred'),
      pdfCloseColumns: _flag('pdf', 'close_columns'),
      holdings: _hasTable('holdings')
          ? _holdings(direction, hasWorth: hasWorth, hasDay: find.balanceDay != null)
          : null,
      split: split,
      find: find,
      columns: columns,
      direction: direction,
      read: read,
      rows: Rows(
        skip: _regExps('rows', 'skip'),
        pending: _regExps('rows', 'pending'),
        oldUnits: _regExps('rows', 'old_units'),
        openingBalance: openingBalance,
        closingBalance: closingBalance,
        daysOverlap: daysOverlap,
        balanceOptional: _flag('rows', 'balance_optional'),
        notInBalance: _pattern('rows', 'not_in_balance', value: false),
      ),
      fee: fee,
      foreign: foreign,
      ownMoney: _ownMoney(),
      continued: continued,
      trades: trades,
      shareSplits: _shareSplits(),
    );
  }

  void _checkKeys() {
    final tables = Format.keys.keys.where((t) => t.isNotEmpty);
    for (final MapEntry(:key, :value) in map.entries) {
      if (key == 'accounts' || key == 'balances') {
        // They are lists of tables, which _tables checks.
      } else if (tables.contains(key)) {
        if (value is! Map) _fail('“$key” must be a table, written as [$key].');
        final known = Format.keys[key]!;
        for (final inner in value.keys) {
          if (known.isNotEmpty && !known.contains(inner)) {
            _fail(
              '“$key.$inner” isn’t a key a format can have. In [$key] it can have ${_and(known)}.',
            );
          }
        }
      } else if (!Format.keys['']!.contains(key)) {
        _fail(
          '“$key” isn’t a key a format can have. It can have ${_and(Format.keys['']!)}, and '
          'the tables ${_and(tables)}.',
        );
      }
    }
  }

  Match _match() {
    final header = _table('match').containsKey('header') ? _names('match') : null;
    final shape = _texts('match', 'shape');
    if (header == null && shape == null && _hasTable('holdings')) {
      // Then the file only has tables of what accounts hold, and only this says what it is.
      if (_text('match', 'contains') == null) _missing('match.contains');
      for (final table in [
        'columns',
        'rows',
        'trades',
        'split',
        'continued',
        'direction',
        'fee',
        'own_money',
      ]) {
        if (_hasTable(table)) _fail('[$table] is about rows, so it needs “match.header”.');
      }
    } else if ((header == null) == (shape == null)) {
      _fail('[match] must have either “header” or “shape”, and not both.');
    }
    for (final key in ['more_columns', 'contains', 'sheet_above', 'sheet']) {
      if (shape != null && _table('match').containsKey(key)) {
        _fail('“match.$key” is about a header, so it can’t be used with “match.shape”.');
      }
    }
    final sheetAbove = _text('match', 'sheet_above'), sheet = _text('match', 'sheet');
    if (sheetAbove != null && sheet != null) {
      _fail('[match] can’t have both “sheet_above” and “sheet”.');
    }
    if (header != null &&
        header.any((names) => names.length > 1 && names.contains('')) &&
        !_hasTable('pdf')) {
      _fail('a column that some tables don’t have can only be in the header of a [pdf].');
    }
    _header = [
      for (final names in header ?? const <List<String>>[]) [...names.map(columnKey)],
    ];
    _count = (header ?? shape ?? const []).length;
    return Match(
      header: header ?? const [],
      moreColumns: _flag('match', 'more_columns'),
      contains: _pattern('match', 'contains', value: false),
      sheetAbove: sheetAbove,
      sheet: sheet,
      shape: [for (final p in shape ?? const <String>[]) _regExp('match', 'shape', '^(?:$p)\$')],
    );
  }

  RegExp? _pdfEnd() {
    if (!_hasTable('pdf')) return null;
    for (final (table, key) in [
      ('match', 'shape'),
      ('match', 'more_columns'),
      ('match', 'sheet_above'),
      ('match', 'sheet'),
      ('read', 'separator'),
    ]) {
      if (_table(table).containsKey(key)) {
        _fail('“$table.$key” can’t be used with [pdf], where the header says where columns are.');
      }
    }
    final end = _pattern('pdf', 'end', value: false);
    if (!_flag('pdf', 'ends_with_page')) return end ?? _missing('pdf.end');
    if (end != null) _fail('“pdf.end” can’t be used with “pdf.ends_with_page”.');
    return RegExp('(?!)');
  }

  RegExp? _pdfPage() {
    final text = _text('pdf', 'page');
    if (text == null) return null;
    final pattern = _regExp('pdf', 'page', text);
    if (_groups(text) != 2) {
      _fail(
        '“pdf.page” must have round brackets around the number of the page, and around how many '
        'there are.',
      );
    }
    return pattern;
  }

  /// The tables that are each written as [[key]].
  List<Map<String, dynamic>> _tables(String key) {
    final list = map[key], known = Format.keys[key]!;
    if (list == null) return const [];
    if (list is! List || list.isEmpty || list.any((table) => table is! Map<String, dynamic>)) {
      _fail('“$key” must be a list of tables, each written as [[$key]].');
    }
    final tables = list.cast<Map<String, dynamic>>();
    for (final inner in tables.expand((table) => table.keys)) {
      if (known.contains(inner)) continue;
      _fail('“$key.$inner” isn’t a key a format can have. In [[$key]] it can have ${_and(known)}.');
    }
    return tables;
  }

  List<AccountKind> _accounts() {
    final kinds = _tables('accounts');
    final byColumn = kinds.any((kind) => kind.containsKey('column'));
    return [for (final kind in kinds) _kind(kind, byColumn: byColumn)];
  }

  RegExp? _patternIn(Map<String, dynamic> table, String name, String key) => switch (table[key]) {
    null => null,
    String text when text.isNotEmpty => _regExp(name, key, text),
    _ => _fail('“$name.$key” must be text in quotes, and not empty.'),
  };

  List<BalanceLine> _balances() => [
    for (final table in _tables('balances'))
      () {
        final line = _patternIn(table, 'balances', 'line') ?? _missing('balances.line');
        final currency = switch (table['currency']) {
          null => null,
          final String text when isCurrency(text) => text,
          _ => _fail('“balances.currency” must be three capital letters, such as SGD.'),
        };
        if (_groups(line.pattern) != (currency == null ? 3 : 2)) {
          _fail(
            '“balances.line” must have round brackets around the number of the account, around the '
            'currency unless “balances.currency” says it, and around the balance.',
          );
        }
        final total = _patternIn(table, 'balances', 'total');
        if (total != null && (currency == null || _groups(total.pattern) != 1)) {
          _fail(
            '“balances.total” must have round brackets around the total, and needs '
            '“balances.currency”.',
          );
        }
        return BalanceLine(
          _ledgerAccount(table, 'balances.account'),
          line,
          currency: currency,
          isLoan: switch (table['loan']) {
            null => false,
            final bool value => value,
            _ => _fail('“balances.loan” must be true or false.'),
          },
          total: total,
        );
      }(),
  ];

  AccountKind _kind(Map<String, dynamic> kind, {required bool byColumn}) {
    RegExp? pattern(String key) => _patternIn(kind, 'accounts', key);
    final account = _ledgerAccount(kind, 'accounts.account');
    final above = pattern('above'), worth = pattern('worth');
    if (byColumn) {
      if (above != null || worth != null) {
        _fail('“accounts.column” can’t be used with “accounts.above” or “accounts.worth”.');
      }
      final column = kind['column'] ?? _missing('accounts.column');
      return AccountKind(account, column: _resolve('accounts.column', column as Object));
    }
    if (above == null) _missing('accounts.above');
    if (worth != null && _groups(worth.pattern) != 2) {
      _fail(
        '“accounts.worth” must have round brackets around what the account was worth before the '
        'rows, and around what it was worth after them.',
      );
    }
    if (worth != null && _groups(above.pattern) > 0) {
      _fail(
        '“accounts.worth” can’t be used if “accounts.above” finds the number of the account. Use '
        '“find.account” for that.',
      );
    }
    return AccountKind(account, above: above, worth: worth, sums: _sums(kind['sums'], worth));
  }

  Map<String, RegExp> _sums(Object? table, RegExp? worth) {
    if (table == null) return const {};
    if (table is! Map<String, dynamic>) {
      _fail('“accounts.sums” must be a table, written as [accounts.sums] below its [[accounts]].');
    }
    if (worth == null) _fail('“accounts.sums” needs “accounts.worth”, which proves the amounts.');
    return {
      for (final said in table.keys)
        said: switch (_patternIn(table, 'accounts.sums', said)!) {
          final pattern when _groups(pattern.pattern) == 1 => pattern,
          _ => _fail(
            '“accounts.sums.$said” must have round brackets around what the rows come to.',
          ),
        },
    };
  }

  /// Nothing else says which way the money of a row without an amount went.
  void _checkSaid(String key, String said, Direction? direction) {
    if (direction != null &&
        (direction.moneyIn.contains(said) || direction.moneyOut.contains(said))) {
      return;
    }
    _fail('“$said” in “$key” must be in “direction.money_in” or “direction.money_out” too.');
  }

  /// The names of the columns in a header. Some can have several.
  List<List<String>> _names(String table) => switch (_table(table)['header']) {
    null => _missing('$table.header'),
    final List<dynamic> names when names.isNotEmpty => [
      for (final name in names)
        switch (name) {
          final String name => [name],
          final List<dynamic> names
              when names.every((name) => name is String) && names.any((name) => name != '') =>
            names.cast<String>(),
          _ => _fail('“$table.header” must be a list of names, or of lists of names.'),
        },
    ],
    _ => _fail('“$table.header” must be a list of names, or of lists of names.'),
  };

  Holdings _holdings(Direction? direction, {required bool hasWorth, required bool hasDay}) {
    if (!_hasTable('pdf')) _fail('[holdings] can only be used with [pdf].');
    if (!hasDay) {
      _fail('[holdings] needs “find.balance_day”, which says when an account held them.');
    }
    final header = _names('holdings');
    if (header.skip(1).any((names) => names.length == 1 && names.contains(''))) {
      _fail('only the first column in “holdings.header” can be without a name.');
    }
    int? columnOf(String key, Object? wanted) {
      if (wanted == null) return null;
      final at = switch (wanted) {
        final int number => number - 1,
        final String name => header.indexWhere(
          (names) => names.any((other) => columnKey(other) == columnKey(name)),
        ),
        _ => -1,
      };
      return at >= 0 && at < header.length
          ? at
          : _fail('“holdings.$key” must be a column in “holdings.header”, or its number.');
    }

    int? column(String key) => columnOf(key, _table('holdings')[key]);
    final opening = column('opening');
    if (hasWorth && opening == null) _missing('holdings.opening');
    if (!hasWorth && (opening ?? column('arrived') ?? column('left')) != null) {
      _fail(
        '“holdings.opening”, “arrived” and “left” are for checking rows, so they need '
        '“accounts.worth”.',
      );
    }
    final income = column('income');
    final incomeRows = _texts('holdings', 'income_rows') ?? const [];
    final sum = _pattern('holdings', 'sum', value: false);
    if (!hasWorth && (income != null || incomeRows.isNotEmpty || sum != null)) {
      _fail(
        '“holdings.income”, “income_rows” and “sum” are for rows without an amount, so they need '
        '“accounts.worth”, which proves the amounts.',
      );
    }
    if ((income == null) != incomeRows.isEmpty) {
      _fail('“holdings.income” and “holdings.income_rows” need each other.');
    }
    if (sum != null && income == null) _fail('“holdings.sum” needs “holdings.income”.');
    for (final said in incomeRows) {
      _checkSaid('holdings.income_rows', said, direction);
    }
    for (final total in const ['total', 'total_cost', 'lines']) {
      if (hasWorth && _table('holdings').containsKey(total)) {
        _fail('“holdings.$total” can’t be used with “accounts.worth”, which checks them already.');
      }
    }
    final cost = column('cost'), code = column('code');
    if (code != null && _table('holdings').containsKey('own_code')) {
      _fail(
        '“holdings.own_code” is looked for in names, so it can’t be used with “holdings.code”.',
      );
    }
    if (cost == null && _table('holdings').containsKey('total_cost')) {
      _fail('“holdings.total_cost” needs “holdings.cost”.');
    }
    final headerLines = _upToNine('holdings', 'header_lines');
    final lines = _upToNine('holdings', 'lines'),
        closingLine = _upToNine('holdings', 'closing_line');
    if (closingLine > lines) {
      _fail('“holdings.closing_line” must be one of the “holdings.lines” of each investment.');
    }
    if (lines > 1 && headerLines > 1) {
      _fail('“holdings.header” has to be in one line if “holdings.lines” says there are several.');
    }
    return Holdings(
      header: header,
      headerLines: headerLines,
      name: column('name') ?? _missing('holdings.name'),
      commodity:
          _pattern('holdings', 'commodity') ??
          (code == null ? _missing('holdings.commodity') : RegExp(r'^(.+)$')),
      code: code,
      marks: _pattern('holdings', 'marks', value: false),
      opening: opening,
      arrived: column('arrived'),
      left: column('left'),
      closing: switch (_table('holdings')['closing']) {
        final List<dynamic> all when all.isNotEmpty => [
          for (final one in all) columnOf('closing', one as Object)!,
        ],
        final one => [columnOf('closing', one) ?? _missing('holdings.closing')],
      },
      units: column('units') ?? _missing('holdings.units'),
      skip: _regExps('holdings', 'skip'),
      total: _pattern('holdings', 'total'),
      income: income,
      incomeRows: incomeRows,
      sum: sum,
      lines: lines,
      closingLine: closingLine,
      ownCode: _pattern('holdings', 'own_code'),
      cost: cost,
      totalCost: _pattern('holdings', 'total_cost'),
    );
  }

  int _upToNine(String table, String key) => switch (_table(table)[key]) {
    null => 1,
    final int count when count > 0 && count < 10 => count,
    _ => _fail('“${_path(table, key)}” must be a number from 1 to 9.'),
  };

  String _ledgerAccount(Map<String, dynamic> table, String path, {String key = 'account'}) {
    final text = switch (table[key]) {
      null => _missing(path),
      String text when text.trim().isNotEmpty => text,
      _ => _fail('“$path” must be text in quotes, and not empty.'),
    };
    if (RegExp(r'^(Assets|Liabilities)(:[A-Z0-9][A-Za-z0-9-]*)+$').hasMatch(text)) return text;
    _fail(
      '“$path” must start with Assets or Liabilities and have at least one more part, such as '
      'Assets:Bank.',
    );
  }

  ColumnSplit? _split() {
    if (!_hasTable('split')) return null;
    // Rows under a header can have more cells than it, so the pieces would have no fixed place. In a
    // PDF they can't.
    if (!_table('match').containsKey('shape') && !_hasTable('pdf')) {
      _fail('[split] can only be used with “match.shape” or [pdf].');
    }
    final column = _column('split', 'column') ?? _missing('split.column');
    final text = _need('split', 'pattern');
    final pattern = _regExp('split', 'pattern', '^(?:$text)\$', value: true);
    final pieces = _groups(text);
    _count += pieces;
    return ColumnSplit(column, pattern, pieces);
  }

  Columns _columns({required bool trades, required List<int> ofAccounts}) {
    if (ofAccounts.isNotEmpty) {
      for (final key in ['amount', 'money_in', 'money_out', 'balance', 'foreign_amount']) {
        if (_table('columns').containsKey(key)) {
          _fail('“columns.$key” can’t be used with “accounts.column”.');
        }
      }
      if (trades || _hasTable('fee') || _hasTable('direction')) {
        _fail('“accounts.column” can’t be used with [trades], [fee] or [direction].');
      }
    }
    final amount = ofAccounts.isNotEmpty
        ? ofAccounts
        : _columnList('columns', 'amount') ?? const <int>[];
    final moneyIn = _column('columns', 'money_in'), moneyOut = _column('columns', 'money_out');
    if (amount.isNotEmpty && (moneyIn != null || moneyOut != null)) {
      _fail('[columns] can’t have “amount” together with “money_in” or “money_out”.');
    }
    if (amount.isEmpty && (moneyIn == null || moneyOut == null) && !trades) {
      _fail('[columns] must have either “amount”, or both “money_in” and “money_out”.');
    }
    if (trades && moneyIn != null) {
      _fail('[columns] can’t have “money_in” in a format with [trades]. Use “amount”.');
    }
    final foreignAmount = _column('columns', 'foreign_amount');
    final foreignCurrency = _column('columns', 'foreign_currency');
    if ((foreignAmount == null) != (foreignCurrency == null)) {
      _fail('[columns] needs “foreign_amount” and “foreign_currency” together.');
    }
    final expect = _table('expect');
    return Columns(
      count: _count,
      day: _column('columns', 'day') ?? _missing('columns.day'),
      purchased: _column('columns', 'purchased'),
      text: _columnList('columns', 'text') ?? _missing('columns.text'),
      reference: _column('columns', 'reference'),
      amount: amount,
      moneyIn: moneyIn,
      moneyOut: moneyOut,
      balance: _column('columns', 'balance'),
      foreignAmount: foreignAmount,
      foreignCurrency: foreignCurrency,
      account: _column('columns', 'account'),
      currency: _column('columns', 'currency'),
      expect: {
        for (final name in expect.keys) _resolve('expect.$name', name): _texts('expect', name)!,
      },
    );
  }

  List<RegExp> _ownMoney() {
    if (!_hasTable('own_money')) return const [];
    final rows = _regExps('own_money', 'rows');
    return rows.isEmpty ? _missing('own_money.rows') : rows;
  }

  RegExp? _foreign(Columns columns) {
    if (!_hasTable('foreign')) return null;
    if (columns.foreignAmount != null) {
      _fail('[foreign] can’t be used with “columns.foreign_amount”.');
    }
    final text = _need('foreign', 'pattern'), pattern = _regExp('foreign', 'pattern', text);
    if (_groups(text) != 2) {
      _fail(
        '“foreign.pattern” must have round brackets around the currency, and then around the amount.',
      );
    }
    return pattern;
  }

  Read _read() {
    final day = _need('read', 'day'), separator = _text('read', 'separator') ?? ',';
    if (separator.length != 1 || separator == '"') {
      _fail('“read.separator” must be one character, such as ";".');
    }
    final endsThere = _flag('read', 'ends_on_balance_day');
    DayPattern pattern(String key, String text) =>
        DayPattern.tryParse(text, neverLater: endsThere && key == 'day') ??
        _fail(
          '“read.$key” must have a day (%d), a month (%m, %b or %B) and a year (%Y or %y), such '
          'as "%d/%m/%Y".',
        );
    return Read(
      day: pattern('day', day),
      balanceDay: pattern('balance_day', _text('read', 'balance_day') ?? day),
      oldUnitsDay: pattern('old_units_day', _text('read', 'old_units_day') ?? day),
      separator: separator,
      numbers: NumberStyle(
        decimalComma: _flag('read', 'decimal_comma'),
        minus: _text('read', 'minus'),
        plus: _text('read', 'plus'),
        symbol: _text('read', 'symbol'),
        // It can be a space.
        thousands: _table('read')['thousands'] == ' ' ? ' ' : _text('read', 'thousands'),
      ),
      owedIsPositive: _flag('read', 'owed_is_positive'),
    );
  }

  Trades _trades() {
    final commodity = <Object>[];
    _need('trades', 'commodity').splitMapJoin(
      RegExp(r'\{([^{}]*)\}'),
      onMatch: (m) {
        commodity.add(_resolve('trades.commodity', m[1]!));
        return '';
      },
      onNonMatch: (text) {
        if (text.isNotEmpty) commodity.add(text);
        return '';
      },
    );
    if (!commodity.any((part) => part is int)) {
      _fail('“trades.commodity” must name a column in braces, such as "SGX-{Code}".');
    }
    final vested = _texts('trades', 'vested') ?? const [];
    final arrived = [...?_texts('trades', 'arrived'), ...vested];
    final givenAndSold = _texts('trades', 'given_and_sold') ?? const [];
    final left = [...?_texts('trades', 'left'), ...givenAndSold];
    if (arrived.isEmpty && left.isEmpty) _fail('[trades] must have “arrived”, “vested” or “left”.');
    final moved = _texts('trades', 'moved') ?? const [];
    if (moved.where({...arrived, ...left}.contains).firstOrNull case final both?) {
      _fail('“$both” can’t be in “trades.moved” and also mean that units were bought or sold.');
    }
    final place = _column('trades', 'place'), places = _table('places');
    if ((place == null) != places.isEmpty) _fail('“trades.place” and [places] need each other.');
    return Trades(
      action: _column('trades', 'action') ?? _missing('trades.action'),
      arrived: arrived,
      vested: vested,
      left: left,
      givenAndSold: givenAndSold,
      moved: moved,
      units: _column('trades', 'units') ?? _missing('trades.units'),
      price: _column('trades', 'price'),
      commodity: commodity,
      name: _column('trades', 'name'),
      cash: _flag('trades', 'cash'),
      signed: _flag('trades', 'signed'),
      place: place,
      places: {
        for (final said in places.keys) said: _ledgerAccount(places, 'places.$said', key: said),
      },
    );
  }

  List<ShareSplit> _shareSplits() {
    if (_hasTable('places') && !_hasTable('trades')) _fail('[places] needs [trades].');
    if (_hasTable('new_units') && (!_hasTable('trades') || _texts('rows', 'old_units') == null)) {
      _fail('[new_units] needs [trades], and “rows.old_units” for the lines that it is about.');
    }
    if (_hasTable('since_split') && !_hasTable('trades')) _fail('[since_split] needs [trades].');
    return [
      for (final said in _table('new_units').keys)
        if (_newForOld.firstMatch(_need('new_units', said)) case final match?)
          _shareSplit('new_units', said, match)
        else
          _fail('“new_units.$said” must be written like "20 for 1".'),
      for (final said in _table('since_split').keys)
        if (_newForOldAfter.firstMatch(_need('since_split', said)) case final match?
            when Day.tryParse(match[3]!) != null)
          _shareSplit('since_split', said, match, last: Day.parse(match[3]!))
        else
          _fail('“since_split.$said” must be written like "20 for 1 after 2030-03-10".'),
    ];
  }

  ShareSplit _shareSplit(String table, String said, RegExpMatch match, {Day? last}) => ShareSplit(
    _regExp(table, said, said),
    now: Decimal.parse(match[1]!),
    before: Decimal.parse(match[2]!),
    last: last,
  );

  static final _newForOld = RegExp(r'^([1-9]\d*) for ([1-9]\d*)$');
  static final _newForOldAfter = RegExp(r'^([1-9]\d*) for ([1-9]\d*) after (\d{4}-\d\d-\d\d)$');

  bool _hasTable(String name) => map.containsKey(name);
  Map<String, dynamic> _table(String name) =>
      name.isEmpty ? map : (map[name] as Map<String, dynamic>? ?? const {});

  Never _missing(String path) => _fail('“$path” is missing.');

  String? _text(String table, String key) => switch (_table(table)[key]) {
    null => null,
    String text when text.trim().isNotEmpty => text,
    _ => _fail('“${_path(table, key)}” must be text in quotes, and not empty.'),
  };

  String _need(String table, String key) => _text(table, key) ?? _missing(_path(table, key));

  bool _flag(String table, String key) => switch (_table(table)[key]) {
    null => false,
    bool value => value,
    _ => _fail('“${_path(table, key)}” must be true or false.'),
  };

  List<String>? _texts(String table, String key) => switch (_table(table)[key]) {
    null => null,
    List<dynamic> list when list.isNotEmpty && list.every((item) => item is String) => [
      for (final item in list) item as String,
    ],
    _ => _fail('“${_path(table, key)}” must be a list of texts, such as ["one", "two"].'),
  };

  int? _column(String table, String key) => switch (_table(table)[key]) {
    null => null,
    final Object value => _resolve(_path(table, key), value),
  };

  /// One column is allowed where there can be several.
  List<int>? _columnList(String table, String key) => switch (_table(table)[key]) {
    null => null,
    List<dynamic> list when list.isNotEmpty => [
      for (final item in list) _resolve(_path(table, key), item as Object),
    ],
    final Object value => [_resolve(_path(table, key), value)],
  };

  /// A column is written as its name in the header, or as its number counted from 1. The number can
  /// be text, because TOML has no other way to write a key.
  int _resolve(String path, Object column) {
    switch (column) {
      case int number:
        if (number >= 1 && number <= _count) return number - 1;
        _fail('“$path” is column $number, but [match] has $_count columns.');
      case String name:
        final key = columnKey(name), at = _header.indexWhere((names) => names.contains(key));
        if (at < 0) {
          if (int.tryParse(name) case final number?) return _resolve(path, number);
          _fail(
            _header.isEmpty
                ? '“$path” names “$name”, but a file without a header needs a column number.'
                : '“$path” names “$name”, which isn’t in “match.header”.',
          );
        }
        if (_header.lastIndexWhere((names) => names.contains(key)) != at) {
          _fail('“$path” names “$name”, which is in “match.header” twice. Use its number instead.');
        }
        return at;
      default:
        _fail('“$path” must be the name of a column, or its number.');
    }
  }

  RegExp? _pattern(String table, String key, {bool value = true}) {
    final text = _text(table, key);
    return text == null ? null : _regExp(table, key, text, value: value);
  }

  List<RegExp> _regExps(String table, String key) => [
    for (final text in _texts(table, key) ?? const <String>[])
      if (_regExp(table, key, text) case final pattern when !pattern.hasMatch(''))
        pattern
      else
        _fail(
          '“${_path(table, key)}” has a pattern that fits an empty line, and so every line: $text',
        ),
  ];

  /// With [value], the pattern has to have a group that holds the value.
  RegExp _regExp(String table, String key, String text, {bool value = false}) {
    final RegExp pattern;
    try {
      pattern = RegExp(text, multiLine: true);
    } on FormatException {
      _fail('“${_path(table, key)}” isn’t a pattern this app can use: $text');
    }
    if (_repeatsRepeat(text)) {
      _fail(
        '“${_path(table, key)}” repeats something that already repeats, such as (.*,)*, and that '
        'can take for ever: $text',
      );
    }
    if (value && _groups(text) == 0) {
      _fail('“${_path(table, key)}” must have round brackets around the part to keep.');
    }
    return pattern;
  }
}

/// How many groups [pattern] has that keep what they find.
int _groups(String pattern) => RegExp('$pattern|').firstMatch('')!.groupCount;

/// Whether a group with `*` or `+` in it is itself repeated. Trying every way to split a line over
/// such a pattern can take longer than anyone will wait.
bool _repeatsRepeat(String pattern) {
  final repeat = RegExp(r'[*+]|\{\d+,\d*\}');
  // For each group that is open, whether something in it repeats.
  final open = [false];
  final parts = RegExp(r'\\.|\[(?:\\.|[^\]\\])*\]|[()]|[*+]|\{\d+,\d*\}', dotAll: true);
  for (final part in parts.allMatches(pattern)) {
    switch (part[0]!) {
      case '(':
        open.add(false);
      case ')' when open.length > 1:
        final repeats = open.removeLast();
        if (repeats && repeat.matchAsPrefix(pattern, part.end) != null) return true;
        if (repeats) open.last = true;
      case final text when repeat.matchAsPrefix(text) != null:
        open.last = true;
    }
  }
  return false;
}

/// `a, b and c`.
String _and(Iterable<String> words, [String last = 'and']) => words.length < 2
    ? words.join()
    : '${words.take(words.length - 1).join(', ')} $last ${words.last}';
