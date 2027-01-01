import 'dart:math';

import '../model.dart';
import 'scanner.dart' show closingLine, endsInsideQuotes, isHeading;

/// Numbers end at this column where they fit, so amounts line up across the whole file.
const _numberEnd = 60;

/// Writes a ledger as Beancount text. The same input always gives the same bytes.
///
/// Entries are written in [Entry.compare] order. With [ids], each saved entry carries its
/// permanent id as `fin-id` metadata, so the file can be edited and imported again.
String printBeancount({
  List<Setting> settings = const [],
  required Iterable<Entry> entries,
  List<String> trailing = const [],
  bool ids = true,
}) {
  final out = StringBuffer();
  void block(String text, List<String> before, {required bool gap}) {
    if (gap && out.isNotEmpty) out.writeln();
    for (final line in before) {
      out.writeln(_topComment(line));
    }
    if (text.isNotEmpty) out.writeln(text);
  }

  Setting? lastSetting;
  for (final setting in settings) {
    // Without a blank line, indented raw text would be read as part of the raw text above it.
    final joins = setting.runtimeType == lastSetting.runtimeType && setting is! RawSetting;
    block(_setting(setting), setting.before, gap: !joins || setting.before.isNotEmpty);
    lastSetting = setting;
  }

  // Sorting in Dart can swap entries that tie, so ties are settled by position.
  final sorted = entries.indexed.toList()
    ..sort((x, y) {
      final order = Entry.compare(x.$2, y.$2);
      return order != 0 ? order : x.$1.compareTo(y.$1);
    });
  // Prices, opens and the like read best as a list when each takes one line.
  String? lastLine;
  for (final (_, entry) in sorted) {
    final text = printEntry(entry, ids: ids);
    final line = text.contains('\n') || entry is Raw ? null : entry.kind;
    block(
      text,
      entry.head.before,
      gap: line == null || line != lastLine || entry.head.before.isNotEmpty,
    );
    lastLine = line;
  }

  if (trailing.isNotEmpty) block('', trailing, gap: true);
  return out.toString();
}

/// One entry on its own, without comments above it or a trailing newline.
String printEntry(Entry entry, {bool ids = true}) {
  final head = entry.head, id = ids ? head.id : null;
  if (entry is Raw) return _raw(entry, id);

  final day = head.day.iso;
  final first = switch (entry) {
    Transaction(:final flag, :final payee, :final narration) => [
      day,
      flag,
      if (payee != null) _quote(payee),
      if ((narration ?? (payee == null ? null : '')) case final text?) _quote(text),
    ].join(' '),
    Open(:final account, :final currencies, :final booking) => [
      '$day open $account',
      if (currencies.isNotEmpty) currencies.map(_spaced).join(',').trimRight(),
      if (booking != null) _quote(booking),
    ].join(' '),
    Close(:final account) => '$day close $account',
    Commodity(:final currency) => '$day commodity $currency',
    Balance(:final account, :final number, :final currency, :final tolerance) => _aligned(
      '$day balance $account',
      tolerance == null ? '$number' : '$number ~ $tolerance',
      currency,
    ),
    Pad(:final account, :final from) => '$day pad $account $from',
    Price(:final currency, :final number, :final quote) => _aligned(
      '$day price $currency',
      '$number',
      quote,
    ),
    Note(:final account, :final text) => '$day note $account ${_quote(text)}',
    Event(:final name, :final value) => '$day event ${_quote(name)} ${_quote(value)}',
    Query(:final name, :final sql) => '$day query ${_quote(name)} ${_quote(sql)}',
    Document(:final account, :final path) => '$day document $account ${_quote(path)}',
    Custom(:final name, :final values) => '$day custom ${_quote(name)}${_customValues(values)}',
    Raw() => throw StateError('Handled above'),
  };
  final labels = {for (final tag in head.tags) '#$tag', for (final link in head.links) '^$link'};
  final takesLabels = entry is Transaction || entry is Note || entry is Document;

  return [
    [first, if (takesLabels) ...labels, ?_comment(head.comment)].join(' '),
    if (id != null) '  fin-id: ${_quote(id)}',
    ..._meta(_besides(id, head.meta), '  '),
    if (entry is Transaction) ..._postings(entry.postings),
    for (final line in head.after) '  ${_comment(line)}',
    // Beancount has no place for these on other entries, so they are written for people to read.
    if (!takesLabels && labels.isNotEmpty) '  ; ${labels.join(' ')}',
  ].join('\n');
}

/// Raw text can't be changed, so what belongs to it is switched on above it and off below it.
String _raw(Raw entry, String? id) {
  final tags = entry.head.tags.toSet(), meta = _besides(id, entry.head.meta);
  return [
    for (final tag in tags) 'pushtag #$tag',
    if (id != null) 'pushmeta fin-id: ${_quote(id)}',
    for (final line in _meta(meta, '')) 'pushmeta $line',
    _unread(entry.text),
    for (final key in meta.keys) 'popmeta $key:',
    if (id != null) 'popmeta fin-id:',
    for (final tag in tags) 'poptag #$tag',
  ].join('\n');
}

String _unread(String text) => endsInsideQuotes(text) ? '$text\n$closingLine' : text;

String _setting(Setting setting) => [
  switch (setting) {
    Option(:final name, :final value) => 'option ${_quote(name)} ${_quote(value)}',
    Plugin(:final module, config: null) => 'plugin ${_quote(module)}',
    Plugin(:final module, :final config?) => 'plugin ${_quote(module)} ${_quote(config)}',
    RawSetting(:final text) => _unread(text),
  },
  ?_comment(setting.comment),
].join(' ');

Iterable<String> _postings(List<Posting> postings) sync* {
  final starts = [for (final p in postings) '  ${p.flag == null ? '' : '${p.flag} '}${p.account}'];
  final numbers = [for (final p in postings) p.number?.toString() ?? ''];
  // One long name moves the amounts of its own transaction only, not of the whole file.
  var end = _numberEnd;
  for (final (i, start) in starts.indexed) {
    end = max(end, start.length + 2 + numbers[i].length);
  }
  for (final (i, p) in postings.indexed) {
    final hasAmount = p.number != null || p.currency != null;
    yield* p.before.map((line) => '  ${_comment(line)}');
    yield [
      hasAmount ? _aligned(starts[i], numbers[i], p.currency, end: end) : starts[i],
      if (p.cost case final cost?) _cost(cost),
      if (p.price case final price?)
        [price.total ? '@@' : '@', ?price.number, ?price.currency].join(' '),
      ?_comment(p.comment),
    ].join(' ');
    yield* _meta(p.meta, '    ');
  }
}

String _aligned(String start, String number, String? currency, {int end = _numberEnd}) {
  final amount = [start.padRight(max(end - number.length, start.length + 2)), number].join();
  return currency == null ? amount : '$amount $currency';
}

String _cost(CostSpec cost) {
  final CostSpec(:perUnit, :total, :currency, :day, :label, :merge) = cost;
  final amount = [
    ?perUnit,
    if (perUnit != null && total != null) '#',
    ?total,
    if (currency != null) _spaced(currency),
  ].join(' ');
  final body = [
    if (amount.isNotEmpty) amount,
    ?day?.iso,
    if (label != null) _quote(label),
    if (merge) '*',
  ].join(', ');
  return perUnit == null && total != null ? '{{$body}}' : '{$body}';
}

/// Beancount can't read a one-letter currency with anything but a space after it.
String _spaced(String currency) => currency.length == 1 ? '$currency ' : currency;

/// An entry read with an empty or unusable `fin-id` still has it as a detail. Once the entry has
/// an [id], writing both would repeat the key.
Meta _besides(String? id, Meta meta) => id == null ? meta : ({...meta}..remove('fin-id'));

Iterable<String> _meta(Meta meta, String indent) => [
  for (final MapEntry(:key, :value) in meta.entries)
    value is NullValue ? '$indent$key:' : '$indent$key: ${_value(value)}',
];

String _value(Value value) => switch (value) {
  TextValue(:final text) => _quote(text),
  NumberValue(:final number) => '$number',
  AmountValue(:final number, :final currency) => '$number $currency',
  DayValue(:final day) => day.iso,
  AccountValue(:final account) => account,
  CurrencyValue(:final currency) => currency,
  TagValue(:final tag) => '#$tag',
  // Beancount allows tags as values but not links.
  LinkValue(:final link) => _quote('^$link'),
  BoolValue(:final value) => value ? 'TRUE' : 'FALSE',
  NullValue() => 'NULL',
};

String _customValues(List<Value> values) {
  final out = StringBuffer();
  Value? last;
  for (final value in values) {
    out.write(switch (value) {
      // `1 -2` would be read as a subtraction.
      NumberValue(:final number) when last is NumberValue && number.isNegative => ' ($number)',
      AmountValue(:final number, :final currency) when last is NumberValue && number.isNegative =>
        ' ($number) $currency',
      // Beancount accepts these in metadata but not here.
      CurrencyValue() || TagValue() => ' ${_quote(_value(value))}',
      NullValue() => ' ""',
      _ => ' ${_value(value)}',
    });
    last = value;
  }
  return out.toString();
}

final _special = RegExp('[\\\\"\b\f]|\r(?!\n)');

String _quote(String text) {
  if (!text.contains(_special)) return '"$text"';
  final escaped = text.replaceAllMapped(
    _special,
    (m) => switch (m[0]!) {
      '\b' => r'\b',
      '\f' => r'\f',
      '\r' => r'\r',
      final other => '\\$other',
    },
  );
  return '"$escaped"';
}

/// A comment as one line that can't be mistaken for anything else.
String? _comment(String? text) {
  if (text == null) return null;
  final line = text.replaceAll(_lineBreak, ' ').trim();
  return line.startsWith(';') ? line : '; $line'.trim();
}

String _topComment(String text) {
  final line = text.replaceAll(_lineBreak, ' ').trimRight();
  return isHeading(line) ? line : _comment(line)!;
}

final _lineBreak = RegExp('[\r\n]+');
