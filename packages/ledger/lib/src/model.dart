import 'day.dart';
import 'decimal.dart';

/// Turns account names into the permanent ids that are stored, and back.
///
/// Stored entries refer to accounts by id, so renaming an account is a single change.
abstract interface class AccountCodec {
  String idFor(String name);
  String nameFor(String id);
}

/// Stores names as they are. Useful in tests and anywhere no ledger is involved.
class PlainAccounts implements AccountCodec {
  const PlainAccounts();
  @override
  String idFor(String name) => name;
  @override
  String nameFor(String id) => id;
}

/// The fields of an entry as JSON-safe values. Absent means null, empty or default.
typedef Fields = Map<String, Object?>;

// ---------------------------------------------------------------------------
// Values, as found in metadata and custom entries

sealed class Value {
  const Value();

  Object? toJson(AccountCodec accounts) => switch (this) {
    TextValue(:final text) => text,
    NumberValue(:final number) => {'number': number.toString()},
    AmountValue(:final number, :final currency) => {
      'number': number.toString(),
      'currency': currency,
    },
    DayValue(:final day) => {'date': day.iso},
    AccountValue(:final account) => {'account': accounts.idFor(account)},
    CurrencyValue(:final currency) => {'currency': currency},
    TagValue(:final tag) => {'tag': tag},
    LinkValue(:final link) => {'link': link},
    BoolValue(:final value) => value,
    NullValue() => null,
  };

  static Value fromJson(Object? json, AccountCodec accounts) => switch (json) {
    null => const NullValue(),
    String text => TextValue(text),
    bool value => BoolValue(value),
    {'number': String n, 'currency': String c} => AmountValue(Decimal.parse(n), c),
    {'number': String n} => NumberValue(Decimal.parse(n)),
    {'currency': String c} => CurrencyValue(c),
    {'date': String d} => DayValue(Day.parse(d)),
    {'account': String a} => AccountValue(accounts.nameFor(a)),
    {'tag': String t} => TagValue(t),
    {'link': String l} => LinkValue(l),
    _ => throw FormatException('Unknown value', '$json'),
  };
}

class TextValue extends Value {
  const TextValue(this.text);
  final String text;
}

class NumberValue extends Value {
  const NumberValue(this.number);
  final Decimal number;
}

class AmountValue extends Value {
  const AmountValue(this.number, this.currency);
  final Decimal number;
  final String currency;
}

class DayValue extends Value {
  const DayValue(this.day);
  final Day day;
}

class AccountValue extends Value {
  const AccountValue(this.account);
  final String account;
}

class CurrencyValue extends Value {
  const CurrencyValue(this.currency);
  final String currency;
}

/// Without the leading `#`.
class TagValue extends Value {
  const TagValue(this.tag);
  final String tag;
}

/// Without the leading `^`.
class LinkValue extends Value {
  const LinkValue(this.link);
  final String link;
}

class BoolValue extends Value {
  const BoolValue(this.value);
  final bool value;
}

/// A metadata key written with no value.
class NullValue extends Value {
  const NullValue();
}

typedef Meta = Map<String, Value>;

Map<String, Object?> _metaToJson(Meta meta, AccountCodec a) => {
  for (final MapEntry(:key, :value) in meta.entries) key: value.toJson(a),
};

Meta _metaFromJson(Object? json, AccountCodec a) => {
  for (final MapEntry(:key, :value)
      in ((json ?? const <String, Object?>{}) as Map<String, Object?>).entries)
    key: Value.fromJson(value, a),
};

List<String> _strings(Object? json) => [for (final s in (json ?? const []) as List) s as String];
Decimal? _decimal(Object? json) => json == null ? null : Decimal.parse(json as String);

// ---------------------------------------------------------------------------
// Entries

/// What every dated entry has in common.
class Head {
  const Head(
    this.day, {
    this.id,
    this.meta = const {},
    this.tags = const [],
    this.links = const [],
    this.before = const [],
    this.comment,
    this.after = const [],
  });

  /// Permanent id. Null until the entry is saved. Written to Beancount as `fin-id` metadata.
  final String? id;
  final Day day;
  final Meta meta;

  /// Without `#` and `^`, in the order written.
  final List<String> tags, links;

  /// Whole comment lines above the entry, verbatim.
  final List<String> before;

  /// The comment at the end of the entry's first line, verbatim from its `;`.
  final String? comment;

  /// Whole comment lines inside the entry with no posting below them, verbatim and trimmed.
  final List<String> after;

  Head withId(String? id) => Head(
    day,
    id: id,
    meta: meta,
    tags: tags,
    links: links,
    before: before,
    comment: comment,
    after: after,
  );
}

/// Something that happened, or was stated, on a day.
sealed class Entry {
  const Entry(this.head);
  final Head head;

  String? get id => head.id;
  Day get day => head.day;

  /// The name this kind of entry is stored under, one of [kinds]. Never change one: saved ledgers
  /// use it.
  String get kind;

  /// What [fromFields] can read.
  static const kinds = {
    'transaction', 'open', 'close', 'commodity', 'balance', 'pad', 'price', 'note', 'event', //
    'query', 'document', 'custom', 'raw',
  };

  /// Beancount applies entries on the same day in this order: opens, balances, the rest,
  /// documents, closes.
  int get rank => switch (this) {
    Open() => -2,
    Balance() => -1,
    Document() => 1,
    Close() => 2,
    _ => 0,
  };

  Fields _fields(AccountCodec a);

  Fields toFields(AccountCodec a) {
    final fields = <String, Object?>{
      'day': head.day.iso,
      'meta': _metaToJson(head.meta, a),
      'tags': head.tags,
      'links': head.links,
      'before': head.before,
      'comment': head.comment,
      'after': head.after,
      ..._fields(a),
    };
    fields.removeWhere((_, v) => v == null || v is List && v.isEmpty || v is Map && v.isEmpty);
    return fields;
  }

  static Entry fromFields(String kind, String? id, Fields f, AccountCodec a) {
    final head = Head(
      Day.parse(f['day'] as String),
      id: id,
      meta: _metaFromJson(f['meta'], a),
      tags: _strings(f['tags']),
      links: _strings(f['links']),
      before: _strings(f['before']),
      comment: f['comment'] as String?,
      after: _strings(f['after']),
    );
    String text(String key) => f[key] as String;
    String account([String key = 'account']) => a.nameFor(text(key));
    return switch (kind) {
      'transaction' => Transaction(
        head,
        flag: text('flag'),
        payee: f['payee'] as String?,
        narration: f['narration'] as String?,
        postings: [
          for (final p in (f['postings'] ?? const []) as List)
            Posting.fromJson(p as Map<String, Object?>, a),
        ],
      ),
      'open' => Open(
        head,
        account(),
        currencies: _strings(f['currencies']),
        booking: f['booking'] as String?,
      ),
      'close' => Close(head, account()),
      'commodity' => Commodity(head, text('currency')),
      'balance' => Balance(
        head,
        account(),
        Decimal.parse(text('number')),
        text('currency'),
        tolerance: _decimal(f['tolerance']),
      ),
      'pad' => Pad(head, account(), from: account('from')),
      'price' => Price(head, text('currency'), Decimal.parse(text('number')), text('quote')),
      'note' => Note(head, account(), text('text')),
      'event' => Event(head, text('name'), text('value')),
      'query' => Query(head, text('name'), text('sql')),
      'document' => Document(head, account(), text('path')),
      'custom' => Custom(head, text('name'), [
        for (final v in (f['values'] ?? const []) as List) Value.fromJson(v, a),
      ]),
      'raw' => Raw(head, text('text')),
      _ => throw FormatException('Unknown entry kind', kind),
    };
  }

  Entry withId(String? id) =>
      fromFields(kind, id, toFields(const PlainAccounts()), const PlainAccounts());

  /// The order entries are applied and exported in. Ids are created in time order, so entries
  /// that tie on day and rank stay in the order they were added.
  static int compare(Entry x, Entry y) {
    final byDay = x.day.compareTo(y.day);
    if (byDay != 0) return byDay;
    final byRank = x.rank.compareTo(y.rank);
    if (byRank != 0) return byRank;
    return (x.id ?? '').compareTo(y.id ?? '');
  }
}

/// The core noun: something that happened to money, made of postings that add up to zero.
class Transaction extends Entry {
  const Transaction(
    super.head, {
    this.flag = '*',
    this.payee,
    this.narration,
    this.postings = const [],
  });

  /// `*` is settled, `!` needs review. Beancount allows other single characters.
  final String flag;
  final String? payee;
  final String? narration;
  final List<Posting> postings;

  @override
  String get kind => 'transaction';
  @override
  Fields _fields(AccountCodec a) => {
    'flag': flag,
    'payee': payee,
    'narration': narration,
    'postings': [for (final p in postings) p.toJson(a)],
  };
}

/// One side of a transaction, as written. Missing amounts stay missing here; booking fills
/// them in without changing what was written.
class Posting {
  const Posting(
    this.account, {
    this.number,
    this.currency,
    this.cost,
    this.price,
    this.flag,
    this.meta = const {},
    this.before = const [],
    this.comment,
  });

  final String account;
  final Decimal? number;
  final String? currency;
  final CostSpec? cost;
  final PriceSpec? price;
  final String? flag;
  final Meta meta;

  /// Whole comment lines above the posting, verbatim and trimmed.
  final List<String> before;

  /// The comment at the end of the posting's line, verbatim from its `;`.
  final String? comment;

  Fields toJson(AccountCodec a) => {
    'account': a.idFor(account),
    'number': ?number?.toString(),
    'currency': ?currency,
    'cost': ?cost?.toJson(),
    'price': ?price?.toJson(),
    'flag': ?flag,
    if (meta.isNotEmpty) 'meta': _metaToJson(meta, a),
    if (before.isNotEmpty) 'before': before,
    'comment': ?comment,
  };

  static Posting fromJson(Fields f, AccountCodec a) => Posting(
    a.nameFor(f['account'] as String),
    number: _decimal(f['number']),
    currency: f['currency'] as String?,
    cost: f['cost'] == null ? null : CostSpec.fromJson(f['cost'] as Map<String, Object?>),
    price: f['price'] == null ? null : PriceSpec.fromJson(f['price'] as Map<String, Object?>),
    flag: f['flag'] as String?,
    meta: _metaFromJson(f['meta'], a),
    before: _strings(f['before']),
    comment: f['comment'] as String?,
  );
}

/// The part in braces, as written. When buying it sets the cost of the new lot; when selling
/// it picks which lots to take from. `{}` has every field null.
class CostSpec {
  const CostSpec({
    this.perUnit,
    this.total,
    this.currency,
    this.day,
    this.label,
    this.merge = false,
  });

  /// `{100 USD}` sets [perUnit], `{{500 USD}}` sets [total], `{100 # 5 USD}` sets both.
  final Decimal? perUnit, total;
  final String? currency;
  final Day? day;
  final String? label;

  /// `{*}`.
  final bool merge;

  Fields toJson() => {
    'perUnit': ?perUnit?.toString(),
    'total': ?total?.toString(),
    'currency': ?currency,
    'day': ?day?.iso,
    'label': ?label,
    if (merge) 'merge': true,
  };

  static CostSpec fromJson(Fields f) => CostSpec(
    perUnit: _decimal(f['perUnit']),
    total: _decimal(f['total']),
    currency: f['currency'] as String?,
    day: f['day'] == null ? null : Day.parse(f['day'] as String),
    label: f['label'] as String?,
    merge: f['merge'] == true,
  );
}

/// The part after `@` (per unit) or `@@` (for the whole posting), as written.
class PriceSpec {
  const PriceSpec({this.number, this.currency, this.total = false});
  final Decimal? number;
  final String? currency;
  final bool total;

  Fields toJson() => {
    'number': ?number?.toString(),
    'currency': ?currency,
    if (total) 'total': true,
  };

  static PriceSpec fromJson(Fields f) => PriceSpec(
    number: _decimal(f['number']),
    currency: f['currency'] as String?,
    total: f['total'] == true,
  );
}

class Open extends Entry {
  const Open(super.head, this.account, {this.currencies = const [], this.booking});
  final String account;
  final List<String> currencies;

  /// How a sale picks lots, such as `STRICT` or `FIFO`. Null uses the ledger's default.
  final String? booking;
  @override
  String get kind => 'open';
  @override
  Fields _fields(AccountCodec a) => {
    'account': a.idFor(account),
    'currencies': currencies,
    'booking': booking,
  };
}

class Close extends Entry {
  const Close(super.head, this.account);
  final String account;
  @override
  String get kind => 'close';
  @override
  Fields _fields(AccountCodec a) => {'account': a.idFor(account)};
}

class Commodity extends Entry {
  const Commodity(super.head, this.currency);
  final String currency;
  @override
  String get kind => 'commodity';
  @override
  Fields _fields(AccountCodec a) => {'currency': currency};
}

/// States what an account held at the start of a day.
class Balance extends Entry {
  const Balance(super.head, this.account, this.number, this.currency, {this.tolerance});
  final String account;
  final Decimal number;
  final String currency;
  final Decimal? tolerance;
  @override
  String get kind => 'balance';
  @override
  Fields _fields(AccountCodec a) => {
    'account': a.idFor(account),
    'number': number.toString(),
    'currency': currency,
    'tolerance': tolerance?.toString(),
  };
}

/// Fills the gap before the next balance by moving the difference in from another account.
class Pad extends Entry {
  const Pad(super.head, this.account, {required this.from});
  final String account;
  final String from;
  @override
  String get kind => 'pad';
  @override
  Fields _fields(AccountCodec a) => {'account': a.idFor(account), 'from': a.idFor(from)};
}

/// One unit of [currency] was worth [number] [quote].
class Price extends Entry {
  const Price(super.head, this.currency, this.number, this.quote);
  final String currency;
  final Decimal number;
  final String quote;
  @override
  String get kind => 'price';
  @override
  Fields _fields(AccountCodec a) => {
    'currency': currency,
    'number': number.toString(),
    'quote': quote,
  };
}

class Note extends Entry {
  const Note(super.head, this.account, this.text);
  final String account;
  final String text;
  @override
  String get kind => 'note';
  @override
  Fields _fields(AccountCodec a) => {'account': a.idFor(account), 'text': text};
}

class Event extends Entry {
  const Event(super.head, this.name, this.value);
  final String name;
  final String value;
  @override
  String get kind => 'event';
  @override
  Fields _fields(AccountCodec a) => {'name': name, 'value': value};
}

class Query extends Entry {
  const Query(super.head, this.name, this.sql);
  final String name;
  final String sql;
  @override
  String get kind => 'query';
  @override
  Fields _fields(AccountCodec a) => {'name': name, 'sql': sql};
}

class Document extends Entry {
  const Document(super.head, this.account, this.path);
  final String account;
  final String path;
  @override
  String get kind => 'document';
  @override
  Fields _fields(AccountCodec a) => {'account': a.idFor(account), 'path': path};
}

class Custom extends Entry {
  const Custom(super.head, this.name, this.values);
  final String name;
  final List<Value> values;
  @override
  String get kind => 'custom';
  @override
  Fields _fields(AccountCodec a) => {
    'name': name,
    // An empty value would be dropped as null, so values are always wrapped in the list.
    'values': [for (final v in values) v.toJson(a)],
  };
}

/// A dated entry this version can't read. It is kept exactly as written and exported unchanged.
class Raw extends Entry {
  const Raw(super.head, this.text);

  /// The whole entry, first line to last, without a trailing newline.
  final String text;
  @override
  String get kind => 'raw';
  @override
  Fields _fields(AccountCodec a) => {'text': text};
}

// ---------------------------------------------------------------------------
// Undated lines

/// A line that applies to the whole ledger, kept in the order written.
sealed class Setting {
  const Setting({this.before = const [], this.comment});

  /// Whole comment lines above it, verbatim.
  final List<String> before;
  final String? comment;

  Fields toFields() => {
    ...switch (this) {
      Option(:final name, :final value) => {'type': 'option', 'name': name, 'value': value},
      Plugin(:final module, :final config) => {
        'type': 'plugin',
        'module': module,
        'config': ?config,
      },
      RawSetting(:final text) => {'type': 'raw', 'text': text},
    },
    if (before.isNotEmpty) 'before': before,
    'comment': ?comment,
  };

  static Setting fromFields(Fields f) {
    final before = _strings(f['before']), comment = f['comment'] as String?;
    return switch (f['type']) {
      'option' => Option(
        f['name'] as String,
        f['value'] as String,
        before: before,
        comment: comment,
      ),
      'plugin' => Plugin(
        f['module'] as String,
        config: f['config'] as String?,
        before: before,
        comment: comment,
      ),
      'raw' => RawSetting(f['text'] as String, before: before, comment: comment),
      _ => throw FormatException('Unknown setting', '$f'),
    };
  }
}

class Option extends Setting {
  const Option(this.name, this.value, {super.before, super.comment});
  final String name, value;
}

class Plugin extends Setting {
  const Plugin(this.module, {this.config, super.before, super.comment});
  final String module;
  final String? config;
}

/// An undated line this version can't read, kept exactly as written.
class RawSetting extends Setting {
  const RawSetting(this.text, {super.before, super.comment});
  final String text;
}

// ---------------------------------------------------------------------------
// Problems

/// Something a person should know about. Importing and checking report these and carry on.
class Problem {
  const Problem(this.code, this.message, {this.entry, this.source, this.line, this.fileId});

  /// Stable, kebab-case, such as `not-balanced`. Safe to match on.
  final String code;

  /// One plain sentence.
  final String message;
  final Entry? entry;
  final String? source;
  final int? line;

  /// The file in the ledger that it is about, as several can have the name in [source].
  final String? fileId;

  @override
  String toString() => [
    if (source != null) '$source${line == null ? '' : ':$line'}: ',
    message,
    if (entry != null) ' (${entry!.day.iso})',
  ].join();
}
