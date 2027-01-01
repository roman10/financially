import '../day.dart';
import '../decimal.dart';

/// Thrown where the text stops making sense. The parser catches it and keeps the text as it is.
class Unreadable implements Exception {
  const Unreadable(this.message, this.at);
  final String message;
  final int at;
}

const _tagCharacters = r'A-Za-z0-9/_.\-';

final _heading = RegExp('[*:!&?%](?=[^\n])|#(?=[^\n$_tagCharacters])');

/// Whether Beancount skips the unindented line at [at] because of its first character. This is
/// what lets people use org-mode headings such as `* Accounts`.
bool isHeading(String text, [int at = 0]) => _heading.matchAsPrefix(text, at) != null;

/// Written below raw text with a missing closing quote, and skipped when read back. Without it
/// Beancount would take the entries that follow for part of the quoted text.
const closingLine = '; " was never closed above.';

/// Whether a quote in [text] is opened and never closed.
///
/// Beancount reads a word it doesn't know up to the next space, quotes and semicolons included, so
/// `oops" "x` ends inside quotes for it even though the quotes pair up. Either reading counts.
bool endsInsideQuotes(String text) =>
    _endsInsideQuotes(text, wholeWords: false) || _endsInsideQuotes(text, wholeWords: true);

final _wordStart = RegExp(r'[^ \t\r\n";{}(),*!&?%|@~+/\-]');
final _wordEnd = RegExp(r'[ \t\r\n]|(?<=:)"');

bool _endsInsideQuotes(String text, {required bool wholeWords}) {
  var inside = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '"') {
      inside = !inside;
    } else if (inside) {
      if (c == '\\') i++;
    } else if (c == ';' || wholeWords && c.contains(_wordStart)) {
      final end = text.indexOf(c == ';' ? '\n' : _wordEnd, i);
      if (end < 0) return false;
      i = end - 1;
    }
  }
  return inside;
}

/// Reads the smallest pieces of Beancount text, one after another. Methods that can return null
/// do so, without moving, when something else comes next.
class Scanner {
  Scanner(this.text);
  final String text;
  int at = 0;

  static const newline = 0x0a, quote = 0x22, semicolon = 0x3b;
  static const _tab = 0x09, _return = 0x0d, _space = 0x20, _backslash = 0x5c, _slash = 0x2f;

  static final _date = RegExp(r'(\d{4})[-/](\d+)[-/](\d+)');
  static final _digits = RegExp(r'\d+(?:,\d+)*(?:\.\d*)?');
  static final _badCommas = RegExp(r'^\d{4,},|,(?!\d{3}(?:[,.]|$))');
  // A one-letter currency needs a space after it, or Beancount can't tell what it is.
  static final _word = RegExp(
    r"[A-Z][A-Z0-9'._-]*[A-Z0-9]|/[A-Z0-9'._-]*[A-Z](?:[A-Z0-9'._-]*[A-Z0-9])?|[A-Z](?=\s|$)",
  );
  static const _nameCharacter = r'A-Za-z0-9\u0080-\uffff\-';
  static final _account = RegExp(
    '[A-Z\\u0080-\\uffff][$_nameCharacter]*(?::[A-Z0-9\\u0080-\\uffff][$_nameCharacter]*)+',
  );
  static final _key = RegExp(r'([a-z][A-Za-z0-9_-]+):');
  static final _keyword = RegExp(r'[a-z]+(?![A-Za-z0-9_:-])');
  static final _tag = RegExp('#([$_tagCharacters]+)');
  static final _link = RegExp('\\^([$_tagCharacters]+)');
  static final _flag = RegExp('[*!&?%]|#(?![$_tagCharacters])|[A-Z](?=\\s|\$)');
  static final _escape = RegExp(r'\\(.)', dotAll: true);

  bool get atEnd => at >= text.length;

  /// The character here, or -1 at the end of the text.
  int get next => at < text.length ? text.codeUnitAt(at) : -1;

  bool take(String piece) {
    if (!text.startsWith(piece, at)) return false;
    at += piece.length;
    return true;
  }

  void skipSpaces() => at = pastSpaces(at);

  /// Whether the line starting at [line] has spaces in front.
  bool isIndented(int line) =>
      line < text.length && (text.codeUnitAt(line) == _space || text.codeUnitAt(line) == _tab);

  int pastSpaces(int from) {
    var i = from;
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (c != _space && c != _tab && c != _return) break;
      i++;
    }
    return i;
  }

  /// Everything up to the end of the line, without spaces at its end, leaving the line break.
  String restOfLine() {
    final start = at, end = text.indexOf('\n', at);
    at = end < 0 ? text.length : end;
    return text.substring(start, at).trimRight();
  }

  /// Moves to the next line and returns the comment at the end of this one, if there is one.
  String? endLine() {
    skipSpaces();
    final comment = next == semicolon ? restOfLine() : null;
    if (!atEnd && next != newline) fail('Did not expect “$_found” here.');
    if (!atEnd) at++;
    return comment;
  }

  Never fail(String message, [int? where]) => throw Unreadable(message, where ?? at);

  Never expected(String what) => fail(
    atEnd || next == newline
        ? 'Expected $what, but the line ends.'
        : 'Expected $what, but found “$_found”.',
  );

  String get _found {
    final start = at, rest = restOfLine().split(' ').first;
    at = start;
    return rest.length > 30 ? '${rest.substring(0, 30)}…' : rest;
  }

  String? _match(RegExp pattern, [int group = 0]) {
    final m = pattern.matchAsPrefix(text, at);
    if (m == null) return null;
    at = m.end;
    return m[group];
  }

  /// A lowercase word such as `open` or `option`.
  String? keyword() => _match(_keyword);
  String? key() => _match(_key, 1);
  String? tag() => _match(_tag, 1);
  String? link() => _match(_link, 1);
  String? flag() => _match(_flag);
  String? account() => _match(_account);

  /// A currency, or one of the words `TRUE`, `FALSE` and `NULL`.
  String? currencyOrWord() => _match(_word);

  String? currency() {
    final start = at, word = currencyOrWord();
    if (word != 'TRUE' && word != 'FALSE' && word != 'NULL') return word;
    at = start;
    return null;
  }

  /// Whether [text] is a currency and nothing else.
  static bool isCurrency(String text) {
    final scanner = Scanner(text);
    return scanner.currency() != null && scanner.atEnd;
  }

  /// Year, month and day as written, which might not be a real day.
  (int, int, int)? dateAt(int from) {
    // Every number is checked for being a date, so look before trying the pattern.
    if (from + 4 >= text.length) return null;
    final separator = text.codeUnitAt(from + 4);
    if (separator != 0x2d && separator != _slash) return null;
    final m = _date.matchAsPrefix(text, from);
    if (m == null) return null;
    return (int.parse(m[1]!), int.tryParse(m[2]!) ?? 99, int.tryParse(m[3]!) ?? 99);
  }

  Day? day() {
    final date = dateAt(at);
    if (date == null) return null;
    final start = at, written = _match(_date)!;
    try {
      return Day(date.$1, date.$2, date.$3);
    } on FormatException {
      fail('There is no such day as $written.', start);
    }
  }

  /// Where the text that opens at [open] closes, or null if it never does.
  int? closingQuote(int open) {
    for (var i = open + 1; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == quote) return i;
      if (c == _backslash) i++;
    }
    return null;
  }

  /// Text in double quotes. It can run over several lines.
  String? string() {
    if (next != quote) return null;
    final close = closingQuote(at);
    if (close == null) fail('This text is missing its closing quote.');
    final start = at, raw = text.substring(at + 1, close);
    at = close + 1;
    if (!raw.contains('\\')) return raw;
    return raw.replaceAllMapped(
      _escape,
      (m) => switch (m[1]!) {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        'b' => '\b',
        'f' => '\f',
        '\n' => fail('A line inside quotes cannot end with a backslash.', start),
        final other => other,
      },
    );
  }

  /// A number, or a calculation such as `(10 + 2.50) * 3`.
  Decimal? number() {
    final c = next;
    final starts = c >= 0x30 && c <= 0x39 || c == 0x2b || c == 0x2d || c == 0x28;
    return starts ? _sum(0) : null;
  }

  Decimal _sum(int depth) {
    var value = _product(depth);
    while (true) {
      skipSpaces();
      if (take('+')) {
        value += _product(depth);
      } else if (take('-')) {
        value -= _product(depth);
      } else {
        return value;
      }
    }
  }

  Decimal _product(int depth) {
    var value = _factor(depth);
    while (true) {
      skipSpaces();
      if (take('*')) {
        value *= _factor(depth);
      } else if (next == _slash && _word.matchAsPrefix(text, at) == null) {
        final slash = at++, divisor = _factor(depth);
        if (divisor.isZero) fail('This divides by zero.', slash);
        value /= divisor;
      } else {
        return value; // Also at `/ES`, which is a currency.
      }
    }
  }

  Decimal _factor(int depth) {
    if (depth > 200) fail('This calculation has too many brackets or signs.');
    skipSpaces();
    if (take('-')) return -_factor(depth + 1);
    if (take('+')) return _factor(depth + 1);
    if (take('(')) {
      final value = _sum(depth + 1);
      if (!take(')')) expected('a closing bracket');
      return value;
    }
    final start = at;
    if (dateAt(at) != null) expected('a number');
    final digits = _match(_digits) ?? expected('a number');
    if (digits.contains(',') && _badCommas.hasMatch(digits)) {
      fail('“$digits” has a comma in the wrong place.', start);
    }
    return Decimal.parse(digits);
  }
}
