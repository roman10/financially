import 'labels.dart';
import 'rows.dart';
import 'values.dart';

/// Whether [rows] look like those of a statement: some have a day and an amount. It is asked of files
/// that no format fits, because folders are full of others, and nobody has to do anything about those.
bool isLikeStatement(Iterable<Row> rows, {int least = 1}) {
  var found = 0;
  for (final row in rows) {
    // The amount has to be a cell of its own, or every letter with a day in it would be like one.
    if (row.cells.any(_hasDay.hasMatch) && row.cells.any((cell) => _amount.hasMatch(cell.trim()))) {
      if (++found >= least) return true;
    }
  }
  return false;
}

const _month = '(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*';

/// A day anywhere in a cell, also with a time after it, or without a year.
final _hasDay = RegExp(
  '(?<![\\d.,])(?:'
  r'\d{4}([-/.])\d{1,2}\1\d{1,2}'
  r'|\d{1,2}([-/.])\d{1,2}\2(?:\d{4}|\d{2})'
  '|\\d{1,2}[- /]?$_month\\b'
  '|$_month[- /]?\\d{1,2}'
  r'|\d{1,2}/\d{1,2}'
  r')(?![\d,])',
  caseSensitive: false,
);

/// With or without a currency, a sign, or letters such as CR.
final _amount = RegExp(
  r'^\(?[-+−]?\s?(?:[A-Z]{3}|[A-Z]{0,2}[$€£¥₹])?\s?[-+−]?'
  r'(?:\d+|\d{1,3}(?:[.,\u0020\u00a0’]\d{2,3})+)(?:[.,]\d{1,3})?'
  r'\)?\s?(?:-|[A-Z]{2,3}|[$€£])?$',
);

/// What the file [name] or the lines above its table suggest that the bank is called, for a person to
/// confirm. Null if nothing does. [known] are the names of banks that the app has formats for.
String? bankFor(
  LabelTable table,
  LabelGuess guess,
  String name, {
  Iterable<String> known = const [],
}) {
  final above = [
    for (final line in table.lines)
      if (guess.header case final header? when line.line < header)
        for (final cell in line.cells)
          if (cell.trim().isNotEmpty) singleSpaced(cell),
  ];
  final file = _wordsOf(name.split(RegExp(r'[/\\]')).last.replaceFirst(RegExp(r'\.\w{1,5}$'), ''));

  // A name that the app has is surely one, and is written as it should be.
  if (bankNamedIn([...above, file.join(' ')], known) case final bank?) return bank;
  // Others above the table can be the name of the person, so one has to say that it is of a bank.
  for (final cell in above) {
    if (RegExp(r'[\d:@]').hasMatch(cell)) continue;
    final words = _wordsOf(cell);
    while (words.isNotEmpty && _saysNothing(words.last)) {
      words.removeLast();
    }
    if (words.isEmpty || words.length > 5 || words.every(_saysNothing)) continue;
    if (words.any((word) => _isOfBank.contains(word.toLowerCase()))) return _named(words);
  }
  final start = file.skipWhile(_saysNothing).takeWhile((word) => !_saysNothing(word)).toList();
  return start.isEmpty || start.length > 3 || start.join().length < 3 ? null : _named(start);
}

/// The first of [banks] that one of [texts] names, in the order of the texts. Null if none does.
String? bankNamedIn(Iterable<String> texts, Iterable<String> banks) {
  final byLength = banks.toSet().toList()..sort((a, b) => b.length.compareTo(a.length));
  for (final text in texts) {
    for (final bank in byLength) {
      if (RegExp(
        '(?<![A-Za-z])${RegExp.escape(bank)}(?![A-Za-z])',
        caseSensitive: false,
      ).hasMatch(text)) {
        return bank;
      }
    }
  }
  return null;
}

/// Whether the rows of the file are about shares and such, as far as the names of its columns tell. A
/// format that a person makes with labels only reads money.
bool isLikeTrades(LabelGuess guess) =>
    guess.names.any((name) => _isOfTrades.hasMatch(name.trim().toLowerCase()));

final _isOfTrades = RegExp(
  r'^(?:(?:no\.?|number) of )?(?:quantity|qty|ticker|symbol|isin|cusip|units|shares)$',
);

/// Whether the file is about a card, as far as its name and the lines above its table tell, or the
/// numbers in it: on most cards, what was bought has no minus. With a balance after each row it is rather
/// an account into which more came than went out.
bool isLikeCard(LabelTable table, LabelGuess guess, String name) {
  bool isOnlyAmount() =>
      guess.arePositive &&
      guess.columns.contains(ColumnLabel.amount) &&
      !guess.columns.contains(ColumnLabel.balance) &&
      !guess.columns.contains(ColumnLabel.direction);
  final header = guess.header;
  return isOnlyAmount() ||
      [
        name.split(RegExp(r'[/\\]')).last,
        for (final line in table.lines)
          if (header != null && line.line < header) line.cells.join(' '),
      ].any(_isCard.hasMatch);
}

final _isCard = RegExp(
  r'(?<![a-z])(?:credit[ _-]?cards?|visa|mastercard|amex|american express)(?![a-z])|'
  r'credit limit|minimum payment',
  caseSensitive: false,
);

/// The words in a text, also those run together as in `TransactionHistory`.
List<String> _wordsOf(String text) => [
  for (final word
      in text
          .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
          // A number ends a name, so it stays as a word that says nothing.
          .split(RegExp(r"[^\p{L}\p{Nd}&'’]+", unicode: true)))
    if (word.isNotEmpty) word,
];

bool _saysNothing(String word) =>
    RegExp(r'\d').hasMatch(word) ||
    RegExp('^$_month\$', caseSensitive: false).hasMatch(word) ||
    _others.contains(word.toLowerCase());

/// Words in the names of files, and above tables, that aren't the name of a bank.
const _others = {
  ...{'account', 'accounts', 'acct', 'activity', 'all', 'balance', 'balances', 'copy', 'csv'},
  ...{'current', 'checking', 'chequing', 'credit', 'debit', 'card', 'cards', 'data', 'date'},
  ...{'details', 'detail', 'document', 'download', 'downloads', 'estatement', 'estatements', 'e'},
  ...{'export', 'exports', 'file', 'files', 'for', 'from', 'history', 'list', 'my', 'monthly'},
  ...{
    'new',
    'of',
    'online',
    'period',
    'posted',
    'recent',
    'report',
    'results',
    'savings',
    'saving',
  },
  ...{'search', 'sheet', 'statement', 'statements', 'stmt', 'summary', 'table', 'temp', 'the'},
  ...{'to', 'transaction', 'transactions', 'txn', 'txns', 'trans', 'untitled', 'xls', 'xlsx'},
  ...{'year', 'ytd', 'visa', 'mastercard', 'personal', 'business', 'joint', 'final', 'test'},
  ...{'sgd', 'usd', 'eur', 'gbp', 'aud', 'myr', 'inr', 'hkd', 'jpy', 'cny', 'cad', 'nzd', 'chf'},
};

const _isOfBank = {
  ...{'bank', 'banque', 'banco', 'banca', 'banking', 'building', 'society', 'sparkasse', 'trust'},
  ...{'union', 'financial', 'finance', 'capital', 'securities', 'raiffeisen', 'volksbank'},
};

/// Words all in capitals are written like others, unless they are short and may be letters, as in `DBS`.
String _named(List<String> words) => [
  for (final word in words)
    if (word == word.toUpperCase() && (word.length > 4 || _isOfBank.contains(word.toLowerCase())))
      '${word[0]}${word.substring(1).toLowerCase()}'
    else
      '${word[0].toUpperCase()}${word.substring(1)}',
].join(' ');
