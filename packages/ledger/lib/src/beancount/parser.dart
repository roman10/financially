import '../day.dart';
import '../decimal.dart';
import '../model.dart';
import 'scanner.dart';

/// An entry and where it was written.
class Located<T> {
  const Located(this.value, {required this.source, required this.line, required this.endLine});
  final T value;
  final String source;

  /// 1-based, inclusive. Comment lines above the entry are not counted.
  final int line, endLine;
}

class ParsedFile {
  const ParsedFile({
    required this.settings,
    required this.includes,
    required this.entries,
    required this.trailing,
    required this.problems,
  });

  /// `option`, `plugin` and unreadable undated lines, in order.
  final List<Located<Setting>> settings;

  /// Paths as written in `include`.
  final List<Located<String>> includes;

  /// In the order written, not sorted.
  final List<Located<Entry>> entries;

  /// Comment lines after the last entry.
  final List<String> trailing;
  final List<Problem> problems;
}

/// Reads one Beancount file. Never throws on bad input: anything it can't read is kept as [Raw]
/// or [RawSetting] and reported as a problem.
///
/// What Beancount rejects is kept raw, so that both programs see the same entries.
ParsedFile parseBeancount(String text, {String source = 'input'}) =>
    _Parser(Scanner(text), source).parse();

const _idKey = 'fin-id';

/// An invisible mark some Windows programs put at the start of a file. Joining files leaves more
/// of them further down.
const _byteOrderMark = '\uFEFF';

class _Parser {
  _Parser(this._in, this._source);
  final Scanner _in;
  final String _source;

  final _settings = <Located<Setting>>[];
  final _includes = <Located<String>>[];
  final _entries = <Located<Entry>>[];
  final _problems = <Problem>[];

  /// Comment lines waiting for the entry or setting below them.
  var _comments = <String>[];

  /// What `pushtag` and `pushmeta` have switched on, and where.
  final _pushedTags = <(String, int)>[];
  final _pushedMeta = <(String, Value, int)>[];

  /// Where the ones that reached an entry were written.
  final _usedPushes = <int>{};

  /// The first part of every account name. The `name_…` options change these.
  final _roots = {
    for (final name in ['assets', 'liabilities', 'equity', 'income', 'expenses'])
      'name_$name': name[0].toUpperCase() + name.substring(1),
  };
  final _knownAccounts = <String>{};
  static final _accountStart = RegExp(r'^([^:]+):[\p{Lu}\p{Nd}]', unicode: true);

  ParsedFile parse() {
    while (!_in.atEnd) {
      if (_in.take(_byteOrderMark)) continue;
      final start = _in.at, problems = _problems.length;
      try {
        _item();
      } on Unreadable catch (e) {
        _problems.length = problems;
        _keepRaw(start, e);
      }
    }
    for (final (tag, at) in _pushedTags) {
      _report('push-without-pop', '“#$tag” is switched on here but never off with poptag.', at);
    }
    for (final (key, _, at) in _pushedMeta) {
      _report('push-without-pop', '“$key” is switched on here but never off with popmeta.', at);
    }
    return ParsedFile(
      settings: _settings,
      includes: _includes,
      entries: _entries,
      trailing: _comments,
      problems: _problems,
    );
  }

  // -------------------------------------------------------------------------
  // Places

  /// Where each line starts.
  late final List<int> _lines = () {
    final starts = [0];
    for (var i = _in.text.indexOf('\n'); i >= 0; i = _in.text.indexOf('\n', i + 1)) {
      starts.add(i + 1);
    }
    return starts;
  }();

  int _lineOf(int at) {
    var low = 0, high = _lines.length;
    while (high - low > 1) {
      final middle = (low + high) ~/ 2;
      _lines[middle] <= at ? low = middle : high = middle;
    }
    return low + 1;
  }

  Located<T> _located<T>(T value, int start) => Located(
    value,
    source: _source,
    line: _lineOf(start),
    endLine: _lineOf(_in.at > start ? _in.at - 1 : start),
  );

  void _report(String code, String message, int at, {Entry? entry}) =>
      _problems.add(Problem(code, message, entry: entry, source: _source, line: _lineOf(at)));

  // -------------------------------------------------------------------------
  // Unindented lines

  /// Reads one line, or one entry with all its lines. Changes nothing if it throws.
  void _item() {
    final start = _in.at, indented = _in.isIndented(start);
    _in.skipSpaces();
    if (_in.atEnd || _in.next == Scanner.newline) {
      _in.endLine();
    } else if (_in.next == Scanner.semicolon || !indented && isHeading(_in.text, start)) {
      _in.at = start;
      _comments.add(_in.restOfLine().trimLeft());
      _in.endLine();
    } else if (_in.dateAt(_in.at) != null) {
      if (indented) _report('indented-entry', 'An entry must not have spaces before it.', start);
      _entry(start);
    } else if (indented) {
      _in.fail('This line has spaces before it, but there is no entry right above it.');
    } else {
      _undated(start);
    }
  }

  List<String> _takeComments() {
    final comments = _comments;
    _comments = [];
    return comments;
  }

  void _undated(int start) {
    switch (_in.keyword()) {
      case 'option':
        final name = _text('the name of the option in quotes'), value = _text('a value in quotes');
        final comment = _in.endLine();
        if (_roots.containsKey(name)) {
          _roots[name] = value;
          _knownAccounts.clear();
        }
        _settings.add(
          _located(Option(name, value, before: _takeComments(), comment: comment), start),
        );
      case 'plugin':
        final module = _text('the name of the plugin in quotes');
        _in.skipSpaces();
        final config = _in.string(), comment = _in.endLine();
        _settings.add(
          _located(
            Plugin(module, config: config, before: _takeComments(), comment: comment),
            start,
          ),
        );
      case 'include':
        final path = _text('the name of a file in quotes');
        _keepComment(_in.endLine());
        _includes.add(_located(path, start));
      case 'pushtag':
        final tag = _tag();
        _keepComment(_in.endLine());
        _pushedTags.add((tag, start));
      case 'poptag':
        final tag = _tag();
        _keepComment(_in.endLine());
        final last = _pushedTags.lastIndexWhere((pushed) => pushed.$1 == tag);
        if (last >= 0) {
          _reportUnused('#$tag', _pushedTags.removeAt(last).$2);
        } else {
          _report('pop-without-push', '“#$tag” is switched off here but was never on.', start);
        }
      case 'pushmeta':
        final key = _key(), value = _value() ?? const NullValue();
        _keepComment(_in.endLine());
        _pushedMeta.add((key, value, start));
      case 'popmeta':
        final key = _key();
        _keepComment(_in.endLine());
        final last = _pushedMeta.lastIndexWhere((pushed) => pushed.$1 == key);
        if (last >= 0) {
          _reportUnused(key, _pushedMeta.removeAt(last).$3);
        } else {
          _report('pop-without-push', '“$key” is switched off here but was never on.', start);
        }
      default:
        _in.fail('This line is not an entry, a setting or a comment.', start);
    }
  }

  void _reportUnused(String what, int at) {
    if (_usedPushes.contains(at)) return;
    _report(
      'unused-push',
      '“$what” is switched on here, but no entry takes it, so it is left out.',
      at,
    );
  }

  void _keepComment(String? comment) {
    if (comment != null) _comments.add(comment);
  }

  // -------------------------------------------------------------------------
  // Entries

  void _entry(int start) {
    final day = _in.day()!;
    _in.skipSpaces();
    final tags = <String>[], links = <String>[];
    final kindAt = _in.at;
    final flag = _in.flag(), kind = flag == null ? _in.keyword() : 'txn';
    final Entry Function(Head head, List<Posting> postings) build;
    switch (kind) {
      case 'txn':
        final (payee, narration) = _payeeAndNarration();
        _tagsAndLinks(tags, links);
        build = (head, postings) => Transaction(
          head,
          flag: flag ?? '*',
          payee: payee,
          narration: narration,
          postings: postings,
        );
      case 'open':
        final account = _account(), currencies = <String>[];
        _in.skipSpaces();
        if (_in.currency() case final first?) currencies.add(first);
        while (_takes(',')) {
          currencies.add(_currency());
        }
        final booking = _in.string();
        build = (head, _) => Open(head, account, currencies: currencies, booking: booking);
      case 'close':
        final account = _account();
        build = (head, _) => Close(head, account);
      case 'commodity':
        final currency = _currency();
        build = (head, _) => Commodity(head, currency);
      case 'balance':
        final account = _account(), number = _number();
        final tolerance = _takes('~') ? _number() : null;
        final currency = _currency();
        build = (head, _) => Balance(head, account, number, currency, tolerance: tolerance);
      case 'pad':
        final account = _account(), from = _account();
        build = (head, _) => Pad(head, account, from: from);
      case 'price':
        final currency = _currency(), number = _number(), quote = _currency();
        build = (head, _) => Price(head, currency, number, quote);
      case 'note':
        final account = _account(), text = _text('the note in quotes');
        _tagsAndLinks(tags, links);
        build = (head, _) => Note(head, account, text);
      case 'event':
        final name = _text('the name of the event in quotes'), value = _text('a value in quotes');
        build = (head, _) => Event(head, name, value);
      case 'query':
        final name = _text('the name of the query in quotes'), sql = _text('the query in quotes');
        build = (head, _) => Query(head, name, sql);
      case 'document':
        final account = _account(), path = _text('the name of a file in quotes');
        _tagsAndLinks(tags, links);
        build = (head, _) => Document(head, account, path);
      case 'custom':
        final name = _text('a name in quotes'), values = _customValues();
        build = (head, _) => Custom(head, name, values);
      default:
        _in.at = kindAt;
        _in.expected('a kind of entry such as “open” or “*” after the date');
    }
    final isTransaction = kind == 'txn';
    final comment = _in.endLine();

    // Everything indented below. Comment lines wait in [loose] for a posting to follow them.
    final meta = <String, Value>{}, loose = <String>[], postings = <Posting>[];
    var current = meta;
    while (_isInside(_in.at)) {
      _in.skipSpaces();
      final line = _in.at;
      if (_in.next == Scanner.semicolon) {
        loose.add(_in.restOfLine().trim());
        _in.endLine();
      } else if (_in.key() case final key?) {
        final value = _value() ?? const NullValue(), comment = _in.endLine();
        if (current.containsKey(key)) {
          _report('repeated-key', '“$key” is given twice; only the first one counts.', line);
          final text = _in.text.substring(line, _in.at).trim();
          loose.addAll(text.split('\n').map((l) => '; ${l.trimRight()}'));
        } else {
          current[key] = value;
          if (comment != null) loose.add(comment.trim());
        }
      } else if (!isTransaction) {
        _in.fail('Only details such as “category: "Food"” can go below this kind of entry.');
      } else if (_tagsAndLinks(tags, links)) {
        if (postings.isNotEmpty) {
          _report('late-tag', 'Tags and links must come before the first account line.', line);
        }
        if (_in.endLine() case final comment?) loose.add(comment.trim());
      } else {
        current = {};
        postings.add(_posting([...loose], current));
        loose.clear();
      }
    }
    if (_detachedAfter(_in.at) case final line? when isTransaction && !_couldBeWhole(postings)) {
      _in.fail(
        'A blank or unindented line above cuts this off from the entry it belongs to.',
        line,
      );
    }

    final pushed = _pushedMetaNow(all: isTransaction);
    final id = _takeId(meta) ?? _takeId(pushed);
    if (isTransaction) pushed.forEach((key, value) => meta.putIfAbsent(key, () => value));
    if (isTransaction || kind == 'note' || kind == 'document') _addPushedTags(tags);
    final head = Head(
      day,
      id: id,
      meta: meta,
      tags: tags,
      links: links,
      before: _takeComments(),
      comment: comment,
      after: loose,
    );
    _entries.add(_located(build(head, postings), start));
  }

  /// Whether these postings make sense without more of them, so that stray lines further down must
  /// come from something else.
  static bool _couldBeWhole(List<Posting> postings) {
    if (postings.length < 2) return false;
    final sums = <String, Decimal>{};
    for (final Posting(:number, :currency, :cost, :price) in postings) {
      if (number == null || currency == null || cost != null || price != null) return true;
      sums[currency] = (sums[currency] ?? Decimal.zero) + number;
    }
    return sums.values.every((sum) => sum.isZero);
  }

  /// What `pushmeta` gives the entry being read. As in Beancount only transactions take details,
  /// but any entry can take its id this way.
  Meta _pushedMetaNow({required bool all}) {
    final now = <String, (Value, int)>{};
    for (final (key, value, at) in _pushedMeta) {
      if (all || key == _idKey) now[key] = (value, at);
    }
    _usedPushes.addAll([for (final (_, at) in now.values) at]);
    return {for (final MapEntry(:key, :value) in now.entries) key: value.$1};
  }

  void _addPushedTags(List<String> tags) {
    for (final (tag, at) in _pushedTags) {
      _usedPushes.add(at);
      if (!tags.contains(tag)) tags.add(tag);
    }
  }

  static String? _takeId(Meta meta) {
    if (meta[_idKey] case TextValue(:final text) when text.isNotEmpty) {
      meta.remove(_idKey);
      return text;
    }
    return null;
  }

  (String?, String?) _payeeAndNarration() {
    final start = _in.at, texts = <String>[];
    var pipe = false;
    while (true) {
      _in.skipSpaces();
      if (_in.string() case final text?) {
        texts.add(text);
      } else if (_in.take('|')) {
        pipe = true;
      } else {
        break;
      }
    }
    if (texts.length > 2) {
      _in.fail('A transaction can have two texts at most: who it was with, and what for.', start);
    }
    if (pipe) _report('old-separator', 'Beancount no longer allows “|” between texts.', start);
    return (texts.length == 2 ? texts.first : null, texts.lastOrNull);
  }

  /// Reads any tags and links here. Returns whether there were any.
  bool _tagsAndLinks(List<String> tags, List<String> links) {
    var found = false;
    while (true) {
      _in.skipSpaces();
      if (_in.tag() case final tag?) {
        if (!tags.contains(tag)) tags.add(tag);
      } else if (_in.link() case final link?) {
        if (!links.contains(link)) links.add(link);
      } else {
        return found;
      }
      found = true;
    }
  }

  Posting _posting(List<String> before, Meta meta) {
    final flag = _in.flag(), account = _account();
    _in.skipSpaces();
    final number = _in.number();
    _in.skipSpaces();
    final currency = _in.currency();
    _in.skipSpaces();
    final cost = _cost();
    _in.skipSpaces();
    final price = _price();
    return Posting(
      account,
      number: number,
      currency: currency,
      cost: cost,
      price: price,
      flag: flag,
      meta: meta,
      before: before,
      comment: _in.endLine(),
    );
  }

  PriceSpec? _price() {
    if (!_in.take('@')) return null;
    final total = _in.take('@');
    _in.skipSpaces();
    final number = _in.number();
    _in.skipSpaces();
    return PriceSpec(number: number, currency: _in.currency(), total: total);
  }

  CostSpec? _cost() {
    if (!_in.take('{')) return null;
    final braces = _in.take('{') ? '}}' : '}';
    Decimal? perUnit, total;
    String? currency, label;
    Day? day;
    var merge = false;
    Never twice(String what) => _in.fail('A cost can have only one $what.');

    if (_takes(braces)) return const CostSpec();
    do {
      _in.skipSpaces();
      if (_in.next == Scanner.quote) {
        if (label != null) twice('label');
        label = _in.string();
      } else if (_in.dateAt(_in.at) != null) {
        if (day != null) twice('date');
        day = _in.day();
      } else if (_in.take('*')) {
        merge = true;
      } else {
        if ((perUnit ?? total ?? currency) != null) twice('amount');
        final start = _in.at, first = _in.number();
        _in.skipSpaces();
        if (_in.tag() != null) _in.fail('Put a space after “#”, as in {100 # 5 USD}.', start);
        if (_in.take('#')) {
          _in.skipSpaces();
          final second = _in.number();
          _in.skipSpaces();
          currency = _in.currency();
          if (braces == '}}' || first == null || second == null || currency == null) {
            _in.fail('A cost with “#” needs both numbers, as in {100 # 5 USD}.', start);
          }
          (perUnit, total) = (first, second);
        } else {
          _in.skipSpaces();
          currency = _in.currency();
          if (first == null && currency == null) _in.expected('a cost, a date or a label');
          braces == '}}' ? total = first : perUnit = first;
        }
      }
    } while (_takes(','));
    if (!_takes(braces)) _in.expected('“$braces”');
    return CostSpec(
      perUnit: perUnit,
      total: total,
      currency: currency,
      day: day,
      label: label,
      merge: merge,
    );
  }

  // -------------------------------------------------------------------------
  // Parts of entries

  bool _takes(String piece) {
    _in.skipSpaces();
    return _in.take(piece);
  }

  String _text(String what) {
    _in.skipSpaces();
    return _in.string() ?? _in.expected(what);
  }

  String _currency() {
    _in.skipSpaces();
    return _in.currency() ?? _in.expected('a currency such as USD');
  }

  Decimal _number() {
    _in.skipSpaces();
    return _in.number() ?? _in.expected('a number');
  }

  String _tag() {
    _in.skipSpaces();
    return _in.tag() ?? _in.expected('a tag such as #trip');
  }

  String _key() {
    _in.skipSpaces();
    return _in.key() ?? _in.expected('a name followed by “:”');
  }

  String _account() {
    _in.skipSpaces();
    final start = _in.at;
    return _checked(_in.account() ?? _in.expected('an account such as Assets:Cash'), start);
  }

  String _checked(String account, int at) {
    if (_knownAccounts.contains(account)) return account;
    if (_roots.containsValue(_accountStart.firstMatch(account)?[1])) {
      _knownAccounts.add(account);
    } else {
      _report(
        'account-name',
        '“$account” is not a valid account name: it must start with ${_roots.values.join(', ')}, '
            'and the next part with a capital letter or a number.',
        at,
      );
    }
    return account;
  }

  Value? _value() {
    _in.skipSpaces();
    final start = _in.at;
    if (_in.string() case final text?) return TextValue(text);
    if (_in.day() case final day?) return DayValue(day);
    if (_in.number() case final number?) {
      _in.skipSpaces();
      final currency = _in.currency();
      return currency == null ? NumberValue(number) : AmountValue(number, currency);
    }
    if (_in.account() case final account?) return AccountValue(_checked(account, start));
    if (_in.tag() case final tag?) return TagValue(tag);
    return switch (_in.currencyOrWord()) {
      null => null,
      'TRUE' => const BoolValue(true),
      'FALSE' => const BoolValue(false),
      'NULL' => const NullValue(),
      final currency => CurrencyValue(currency),
    };
  }

  List<Value> _customValues() {
    final values = <Value>[];
    while (true) {
      _in.skipSpaces();
      final start = _in.at, value = _value();
      if (value == null) return values;
      if (value is TagValue || value is CurrencyValue || value is NullValue) {
        _in.fail('Put this in quotes, or use a number, a date, an account, TRUE or FALSE.', start);
      }
      values.add(value);
    }
  }

  // -------------------------------------------------------------------------
  // Keeping what can't be read

  /// The start of something new, for telling where a text with no closing quote should have ended.
  static final _newItem = RegExp(
    r';|\d{4}[-/]\d+[-/]\d+[ \t]+(?:[*!&#?%]|[A-Z][ \t]|(?:txn|open|close|commodity|balance|pad'
    r'|price|note|event|query|document|custom)\b)'
    r'|(?:option|plugin|include)[ \t]*"|(?:pushtag|poptag)[ \t]*#|(?:pushmeta|popmeta)[ \t]+[a-z]',
  );

  void _keepRaw(int start, Unreadable error) {
    final date = _in.dateAt(_in.pastSpaces(start));
    var end = _blockEnd(start);
    if (date != null) {
      for (var more = _detachedAfter(end); more != null; more = _detachedAfter(end)) {
        end = _blockEnd(more);
      }
    }
    var text = _in.text.substring(start, end).replaceAll('\r\n', '\n');
    if (text.endsWith('\n')) text = text.substring(0, text.length - 1);
    // An error past the end means a text ran on into whatever follows.
    final (message, at) = error.at < end
        ? (error.message, error.at)
        : ('A text here is missing its closing quote.', start);

    _in.at = end;
    if (date == null) {
      _settings.add(_located(RawSetting(text, before: _takeComments()), start));
      _report('unreadable-line', message, at);
    } else {
      final tags = <String>[], meta = _pushedMetaNow(all: true);
      _addPushedTags(tags);
      final id = _takeId(meta);
      final head = Head(_nearestDay(date), id: id, meta: meta, tags: tags, before: _takeComments());
      final raw = Raw(head, text);
      _entries.add(_located(raw, start));
      _report('unreadable-entry', message, at, entry: raw);
    }
    if (_in.take(closingLine)) _in.endLine();
  }

  static Day _nearestDay((int, int, int) date) {
    final year = date.$1.clamp(1, 9999), month = date.$2.clamp(1, 12);
    for (var day = date.$3.clamp(1, 31); ; day--) {
      if (Day.tryParse('${'$year'.padLeft(4, '0')}-$month-$day') case final real?) return real;
    }
  }

  /// Whether the line starting at [at] belongs to the entry above it: it is indented, isn't blank
  /// and isn't an entry itself.
  bool _isInside(int at) {
    final first = _in.pastSpaces(at);
    return _in.isIndented(at) &&
        first < _in.text.length &&
        _in.text.codeUnitAt(first) != Scanner.newline &&
        _in.dateAt(first) == null;
  }

  /// The next line below [at] that looks like part of an entry but comes after blank lines or
  /// comments, which end an entry. Null if there is none before the next entry or setting.
  int? _detachedAfter(int at) {
    final text = _in.text;
    for (var line = at; line < text.length;) {
      final first = _in.pastSpaces(line);
      if (first == text.length) return null;
      final c = text.codeUnitAt(first);
      final skipped =
          c == Scanner.newline || c == Scanner.semicolon || first == line && isHeading(text, line);
      if (!skipped) return _isInside(line) ? line : null;
      final end = text.indexOf('\n', first);
      if (end < 0) return null;
      line = end + 1;
    }
    return null;
  }

  /// The end of the line at [start] and the indented lines right below it.
  int _blockEnd(int start) {
    var end = _lineEnd(start);
    while (_isInside(end)) {
      end = _lineEnd(end);
    }
    return end;
  }

  /// The start of the line after the one at [from], counting text in quotes that runs over
  /// several lines as one line.
  int _lineEnd(int from) {
    final text = _in.text;
    for (var i = from; i < text.length; i++) {
      switch (text.codeUnitAt(i)) {
        case Scanner.newline:
          return i + 1;
        case Scanner.semicolon:
          final end = text.indexOf('\n', i);
          return end < 0 ? text.length : end + 1;
        case Scanner.quote:
          final close = _in.closingQuote(i);
          if (close != null && !_runsOn(i, close)) i = close;
      }
    }
    return text.length;
  }

  /// Whether the text between two quotes covers the start of another entry, which means the
  /// closing quote is missing and the second quote belongs to something else.
  bool _runsOn(int open, int close) {
    for (var i = _in.text.indexOf('\n', open); i >= 0 && i < close;) {
      if (_newItem.matchAsPrefix(_in.text, i + 1) != null) return true;
      i = _in.text.indexOf('\n', i + 1);
    }
    return false;
  }
}
