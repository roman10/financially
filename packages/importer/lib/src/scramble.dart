import 'dart:math';
import 'dart:typed_data';

import 'package:ledger/statement.dart';

import 'format.dart' hide Match;
import 'labels.dart';
import 'recognise.dart';
import 'rows.dart';
import 'values.dart';

/// A made-up file that is laid out like a bank's file, so that somebody can show how that looks
/// without showing what is in it. Null if [bytes] isn't a table, such as a PDF.
///
/// It is always CSV. The names of the columns stay, and so do words that any bank's file has, such
/// as `Statement` or `SGD`. Everything else is replaced, also what nothing here understands: each
/// letter by another letter, and each digit by another digit. The days all move by the same time, and
/// where the bank says what the account held after each row, the made-up rows add up as well.
///
/// With the [format] that reads the file, that says what its columns hold, and otherwise they are
/// guessed. [names] are what its columns are called instead, and [keep] are words that stay above and
/// below the rows, and in them where the format expects them. [random] is only for tests: whoever could guess it could undo this.
String? scrambled(
  Uint8List bytes, {
  Format? format,
  List<String>? names,
  Set<String> keep = const {},
  Random? random,
}) {
  final table = tableToLabel(bytes);
  if (table == null) return null;
  final layout = format == null ? _Layout.guessed(guessLabels(table)) : _Layout.of(format, table);
  return _Scrambler(table, layout, names, keep, random ?? Random.secure()).csv();
}

/// What the columns of a file hold.
class _Layout {
  _Layout.guessed(LabelGuess guess)
    : header = guess.header,
      day = switch (guess.days.firstOrNull) {
        final way? => DayPattern.tryParse(way.pattern),
        null => null,
      },
      dayAt = guess.columns.indexOf(ColumnLabel.day),
      plus = _of(guess, const {ColumnLabel.amount, ColumnLabel.moneyIn}),
      minus = _of(guess, const {ColumnLabel.moneyOut}),
      balance = _of(guess, const {ColumnLabel.balance}).firstOrNull,
      style = guess.style,
      direction = _of(guess, const {ColumnLabel.direction}).firstOrNull,
      outWords = ColumnLabel.moneyOutWords.toSet(),
      currency = _of(guess, const {ColumnLabel.currency}).firstOrNull,
      kept = const {};

  _Layout.of(Format format, LabelTable table)
    : header = format.match.header.isEmpty
          ? null
          : table.lines.where((line) => isHeader(line, format.match)).firstOrNull?.line,
      day = format.read.day,
      dayAt = format.columns.day,
      plus = [...format.columns.amount, ?format.columns.moneyIn],
      minus = [?format.columns.moneyOut],
      balance = format.columns.balance,
      style = format.read.numbers,
      direction = format.direction?.column,
      outWords = {...?format.direction?.moneyOut},
      currency = format.columns.currency,
      kept = {
        for (final MapEntry(:key, :value) in format.columns.expect.entries) key: value.toSet(),
        if (format.direction case final direction?)
          direction.column: {...direction.moneyIn, ...direction.moneyOut},
        if (format.words.isNotEmpty)
          for (final column in format.columns.text) column: {...format.words.keys},
      };

  static List<int> _of(LabelGuess guess, Set<ColumnLabel> labels) => [
    for (final (at, label) in guess.columns.indexed)
      if (labels.contains(label)) at,
  ];

  /// The line with the names of the columns, or null.
  final int? header;
  final DayPattern? day;
  final int dayAt;
  final List<int> plus, minus;
  final int? balance;

  /// How amounts are written.
  final NumberStyle style;

  /// The column that says which way an amount went, and the words for money out.
  final int? direction;
  final Set<String> outWords;

  /// The column that says which currency an amount is in. Its letters can be small.
  final int? currency;

  /// Words that a format has for certain columns.
  final Map<int, Set<String>> kept;
}

class _Scrambler {
  _Scrambler(this.table, this.layout, this.names, this.keep, this.random);
  final LabelTable table;
  final _Layout layout;
  final List<String>? names;
  final Set<String> keep;
  final Random random;

  late final String _names = namesOn(table, layout.header).join('\n');

  /// Whether these really are names of columns, and not an address, say, above rows without any.
  late final bool _areNames = _word
      .allMatches(_names)
      .map((word) => word[0]!.toLowerCase())
      .any((word) => _usual.contains(word) || _namesElsewhere.contains(word));
  late final int _dayAt = layout.dayAt;
  late final DayPattern? _day = layout.day;
  late final Set<int> _moneyAt = {...layout.plus, ...layout.minus, ?layout.balance};

  /// The new word for each one that was replaced, so that what was the same still is.
  final _words = <String, String>{};

  /// What each balance has become, by what it was.
  final _balances = <Decimal, Decimal>{};

  /// What the cells with money have become, by line and column.
  final _money = <(int, int), String>{};

  /// By how many days all of them move.
  late final int _later = _move();

  String csv() {
    _makeMoney();
    final between = table.separator ?? ',';
    final out = StringBuffer();
    var next = 1;
    for (final line in table.lines) {
      // Blank lines are part of the layout.
      for (; next < line.line; next++) {
        out.writeln();
      }
      next = line.endLine + 1;
      out.writeln(_line(line).map((cell) => _quoted(cell, between)).join(between));
    }
    return '$out';
  }

  List<String> _line(Row line) {
    final isHeader = layout.header != null && namesOn(table, line.line).join('\n') == _names;
    if (names case final names? when isHeader) {
      return [for (var at = 0; at < line.cells.length; at++) at < names.length ? names[at] : ''];
    }
    // A bank can put the number of an account in the name of a column.
    if (isHeader && _areNames) {
      return [for (final cell in line.cells) cell.replaceAllMapped(_longNumber, _digits)];
    }
    final isRow = _isRow(line);
    return [
      for (final (at, cell) in line.cells.indexed)
        _money[(line.line, at)] ?? (isRow ? _cell(cell, at) : _said(cell)),
    ];
  }

  bool _isRow(Row line) =>
      line.line > (layout.header ?? 0) &&
      _day != null &&
      _dayAt >= 0 &&
      _day.parse(line[_dayAt]) != null;

  /// A cell of a row. Only one that is nothing but a word that any bank uses stays.
  String _cell(String cell, int at) {
    if (isBlank(cell) || _isKept(cell)) return cell;
    if (at == layout.currency && isKnownCurrency(currencyNamed(cell))) return cell;
    if ((layout.kept[at]?.contains(cell) ?? false) &&
        _word.allMatches(cell).every((word) => _isKept(word[0]!) || keep.contains(word[0]!))) {
      return cell;
    }
    if (at == layout.direction && _directions.contains(cell)) return cell;
    // Without anything between its digits, only its column tells that it is a day.
    if (at == _dayAt) {
      if (_day!.parse(cell) case final day?) {
        return _written(day.addDays(_later), _day.pattern, like: cell);
      }
    }
    final isMoney = _moneyAt.contains(at);
    // Digits that are the same in two amounts mean nothing, but in two references they do.
    if (_number(cell) != null && (isMoney || RegExp(r'[.,]\d').hasMatch(cell))) {
      return _madeUp(cell);
    }
    return _withDays(cell, (rest) => rest.replaceAllMapped(_word, _new));
  }

  /// A cell of a line that isn't a row, where every word that any bank uses stays.
  String _said(String cell) => _withDays(
    cell,
    (rest) => rest.replaceAllMapped(
      _word,
      (word) => _isKept(word[0]!) || keep.contains(word[0]!) ? word[0]! : _new(word),
    ),
  );

  static bool _isKept(String word) => isUsualWord(word);

  /// [text] with its days moved and everything between them as [other] makes it.
  String _withDays(String text, String Function(String) other) => text.splitMapJoin(
    _anyDay,
    onMatch: (found) {
      final written = found[0]!;
      // The way of the rows if it is one, so that a day above them moves the same way.
      final ways = [
        if (_day != null && _day.parse(written) != null) _day.pattern,
        ...waysToReadDays([written, written]),
      ];
      if (ways.isEmpty) return other(written);
      final day = DayPattern.tryParse(ways.first)!.parse(written)!;
      return _written(day.addDays(_later), ways.first, like: written);
    },
    onNonMatch: other,
  );

  /// Moves the newest day to one in a year that is easy to tell from a real one.
  int _move() {
    final days = <Day>[
      if (_day != null && _dayAt >= 0)
        for (final line in table.lines)
          if (_isRow(line)) _day.parse(line[_dayAt])!,
    ]..sort();
    if (days.isEmpty) return 3000 + random.nextInt(2000);
    final ways = waysToReadDays([for (final day in days) _written(day, _day!.pattern, like: '')])
        .length;
    int by() => Day(2030, 1, 1).start.difference(days.last.start).inDays + random.nextInt(365);
    // If the days told which number is the month, they still should.
    for (var i = 0; i < 100; i++) {
      final later = by();
      final moved = [for (final day in days) _written(day.addDays(later), _day!.pattern, like: '')];
      if (days.length < 2 || waysToReadDays(moved).length == ways) return later;
    }
    return by();
  }

  static String _written(Day day, String way, {required String like}) {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June', 'July', //
      'August', 'September', 'October', 'November', 'December',
    ];
    final letters = like.replaceAll(RegExp('[^A-Za-z]'), '');
    final isUpper = letters.isNotEmpty && letters == letters.toUpperCase();
    // Without a zero in front only if the bank leaves it out.
    final isShort = RegExp(r'(?<!\d)[1-9](?!\d)').hasMatch(like);
    String two(int n) => isShort ? '$n' : '$n'.padLeft(2, '0');
    final DateTime(:year, month: number, day: date) = day.start;
    final month = months[number - 1];
    return way.replaceAllMapped(RegExp('%.'), (part) {
      final text = switch (part[0]!) {
        '%d' => two(date),
        '%m' => two(number),
        '%b' => month.substring(0, 3),
        '%B' => month,
        '%Y' => '$year',
        '%t' => _otherTime(like),
        _ => '${year % 100}'.padLeft(2, '0'),
      };
      return isUpper ? text.toUpperCase() : text;
    });
  }

  /// Another time, written like the one in [like].
  static String _otherTime(String like) {
    final time = RegExp('$timeShape\$').firstMatch(like)?[0];
    if (time == null) return '12:00';
    var part = 0;
    return time.replaceAllMapped(RegExp(r'\d+'), (digits) {
      // Behind the seconds is a part of one, or how far the place is from Greenwich.
      const made = ['10', '30', '15'];
      return part < made.length ? made[part++] : digits[0]!;
    });
  }

  /// Makes up amounts for the rows, and the balances that follow from them.
  void _makeMoney() {
    final _Layout(balance: balanceAt, :plus, :minus, :direction, :outWords) = layout;
    if (balanceAt == null) return;
    final rows = [
      for (final line in table.lines)
        if (_isRow(line) && _number(line[balanceAt]) != null) line,
    ];
    if (rows.isEmpty) return;
    // On a card, money out adds to what is owed.
    var isTurned = false;
    Decimal change(Row row, Decimal? Function(int at) amount) {
      var sum = Decimal.zero;
      for (final at in plus) {
        sum += amount(at) ?? Decimal.zero;
      }
      for (final at in minus) {
        sum -= amount(at) ?? Decimal.zero;
      }
      final isOut = direction != null && outWords.contains(row[direction]);
      return isOut != isTurned ? -sum : sum;
    }

    bool runs(List<Row> rows) => Iterable<int>.generate(rows.length)
        .skip(1)
        .every(
          (i) =>
              _number(rows[i][balanceAt])! - _number(rows[i - 1][balanceAt])! ==
              change(rows[i], (at) => _number(rows[i][at])),
        );
    var inOrder = const <Row>[];
    for (final turned in [false, true]) {
      isTurned = turned;
      inOrder = [
        rows,
        [...rows.reversed],
      ].firstWhere(runs, orElse: () => const []);
      if (inOrder.isNotEmpty) break;
    }
    if (inOrder.isEmpty) return;

    var before =
        _number(inOrder.first[balanceAt])! -
        change(inOrder.first, (at) => _number(inOrder.first[at]));
    final was = [before], changes = [Decimal.zero];
    for (final row in inOrder) {
      for (final at in [...plus, ...minus]) {
        if (_number(row[at]) != null) _money[(row.line, at)] = _madeUp(row[at]);
      }
      changes.add(change(row, (at) => _number(_money[(row.line, at)] ?? '')));
      was.add(before = _number(row[balanceAt])!);
    }
    // It starts high enough that the account isn't suddenly below zero.
    var sum = Decimal.zero, lowest = Decimal.zero;
    for (final change in changes) {
      sum += change;
      if (sum.compareTo(lowest) < 0) lowest = sum;
    }
    var held = -lowest + Decimal(BigInt.from(10000 + random.nextInt(90000)), 2);
    for (final (i, change) in changes.indexed) {
      held += change;
      _balances[was[i]] = held;
      if (i == 0) continue;
      final row = inOrder[i - 1];
      _money[(row.line, balanceAt)] = _like(held, row[balanceAt]);
    }
    // The same balances can be above the rows, or below them.
    for (final line in table.lines) {
      if (_isRow(line)) continue;
      for (final (at, cell) in line.cells.indexed) {
        final (:before, :number) = _afterCurrency(cell);
        final now = _balances[_number(number)];
        if (now != null) _money[(line.line, at)] = '$before${_like(now, number)}';
      }
    }
  }

  static ({String before, String number}) _afterCurrency(String cell) {
    final found = RegExp(r'^([A-Z]{3} )(.*)$').firstMatch(cell);
    return found != null && isKnownCurrency(found[1]!.trim())
        ? (before: found[1]!, number: found[2]!)
        : (before: '', number: cell);
  }

  Decimal? _number(String cell) => isBlank(cell) ? null : layout.style.parse(singleSpaced(cell));

  /// A number with as many digits, written the same way.
  String _madeUp(String cell) {
    var isFirst = true;
    return cell.replaceAllMapped(RegExp(r'\d'), (digit) {
      if (isFirst && digit[0] == '0') return '0';
      final other = _other(digit[0]!, from: isFirst ? 1 : 0);
      isFirst = false;
      return other;
    });
  }

  /// [amount] as the bank wrote [cell].
  String _like(Decimal amount, String cell) {
    final plain = '${amount.isNegative ? -amount : amount}';
    final [whole, ...rest] = plain.split('.');
    final NumberStyle(:decimalComma, :minus, :plus) = layout.style;
    final comma = decimalComma ? ',' : '.';
    final thousands = layout.style.thousands ?? (decimalComma ? '.' : ',');
    final isGrouped = !RegExp(r'\d{4}').hasMatch(cell.split(comma).first);
    final grouped = isGrouped
        ? whole.replaceAllMapped(RegExp(r'(?<=\d)(?=(?:\d{3})+$)'), (_) => thousands)
        : whole;
    final number = [grouped, if (rest.isNotEmpty) rest.single.padRight(2, '0')].join(comma);
    // What stands beside it for the currency stays.
    final signs = RegExp(
      '[()+−-]${[?minus, ?plus].map((sign) => '|${RegExp.escape(sign)}').join()}',
    );
    final parts = RegExp(r'^(\D*)(?:\d.*\d|\d)(\D*)$').firstMatch(cell);
    final [before, behind] = [
      for (final part in [parts?[1] ?? '', parts?[2] ?? '']) part.replaceAll(signs, ''),
    ];
    final written = '$before$number$behind'.trim();
    if (!amount.isNegative) return plus == null ? written : '$written $plus';
    return switch (minus) {
      null => '-$written',
      '()' => '($written)',
      '-' => '$written-',
      final minus => '$written $minus',
    };
  }

  String _new(Match word) => _words[word[0]!] ??= () {
    final was = word[0]!;
    return was.replaceAllMapped(_letterOrDigit, (found) {
      final one = found[0]!;
      if (RegExp(r'\d').hasMatch(one)) return _other(one);
      if (RegExp('[a-z]').hasMatch(one)) return _letter(one, 'a');
      if (RegExp('[A-Z]').hasMatch(one)) return _letter(one, 'A');
      // Letters and numbers of every other script.
      return 'x';
    });
  }();

  String _digits(Match number) => number[0]!.split('').map(_other).join();

  String _other(String digit, {int from = 0}) {
    while (true) {
      final other = '${from + random.nextInt(10 - from)}';
      if (other != digit) return other;
    }
  }

  String _letter(String letter, String first) {
    while (true) {
      final other = String.fromCharCode(first.codeUnitAt(0) + random.nextInt(26));
      if (other != letter) return other;
    }
  }

  static String _quoted(String cell, String between) =>
      cell.contains(between) || cell.contains('"') || cell.contains('\n') || cell.contains('\r')
      ? '"${cell.replaceAll('"', '""')}"'
      : cell;
}

/// Everything in it is replaced: letters with the marks on them, and digits, of any script.
final _letterOrDigit = RegExp(r'[\p{L}\p{N}]\p{M}*', unicode: true);
final _word = RegExp(r'[\p{L}\p{N}][\p{L}\p{N}\p{M}]*', unicode: true);
final _longNumber = RegExp(r'\d{4,}');
final _anyDay = RegExp(
  r'(?<![\p{L}\d])(?:\d{1,4}[-/. ](?:\d{1,2}|[A-Za-z]{3,9})[-/. ]\d{2,4}|[A-Za-z]{3,9} \d{1,2}, \d{4})(?:[T, ]+'
  '$timeShape'
  r')?(?![\p{L}\d])',
  unicode: true,
);

/// Words that say nothing about a person. Anything that could be part of a name, of a place or of what
/// somebody bought isn't here, so that it is replaced.
const _usual = {
  'a/c', 'account', 'accounts', 'activity', 'amount', 'as', 'at', 'available', 'balance', //
  'bank', 'bf', 'branch', 'brought', 'by', 'card', 'carried', 'cf', 'closing', 'code', 'cr', //
  'credit', 'currency', 'current', 'date', 'db', 'debit', 'deposit', 'deposits', //
  'description', 'details', 'done', 'dr', 'end', 'ending', 'executed', 'failed', 'fee', 'fees', //
  'for', 'forward', 'from', 'history', 'in', 'interest', 'ledger', 'limit', 'list', 'n/a', //
  'no', 'number', 'of', 'on', 'opening', 'out', 'outstanding', 'payment', 'pending', //
  'period', 'posted', 'posting', 'previous', 'processing', 'reference', 'report', 'reversed', //
  'savings', 'settled', 'start', 'starting', 'statement', 'status', 'success', 'successful', //
  'the', 'to', 'total', 'totals', 'transaction', 'transactions', 'transfer', 'type', 'value', //
  'withdrawal', 'withdrawals', 'completed', 'cancelled',
};

/// Words that only names of columns have, in other languages. They tell that a line has such names, and
/// are replaced anywhere else.
const _namesElsewhere = {
  'datum',
  'buchungstag',
  'buchungsdatum',
  'betrag',
  'saldo',
  'soll',
  'haben',
  'verwendungszweck', //
  'naam', 'omschrijving', 'bedrag', 'rekening', 'libellé', 'libelle', 'débit', 'crédit', 'solde', //
  'fecha', 'concepto', 'importe', 'cargo', 'abono', 'belastung', 'gutschrift',
};

/// The words for which way money went are the same few for everyone.
final _directions = {...ColumnLabel.moneyInWords, ...ColumnLabel.moneyOutWords};

/// Whether any bank could write [word], so that it says nothing about a person.
bool isUsualWord(String word) => isKnownCurrency(word) || _usual.contains(word.toLowerCase());
