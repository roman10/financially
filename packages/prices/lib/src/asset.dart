import 'package:ledger/ledger.dart';

import 'currencies.dart';
import 'price_ref.dart';

/// What kind of thing has a price. Its name is what the ledger keeps, so it can't change.
enum AssetKind {
  currency('Currency', account: 'Cash', goodFor: _market),
  share('Share or fund', account: 'Shares', goodFor: _market),
  crypto('Crypto', account: 'Crypto', goodFor: _market),
  metal('Precious metal', account: 'Precious-Metals', goodFor: _market),
  property('Property', account: 'Property', goodFor: _valued),
  collectible('Collectible', account: 'Valuables', goodFor: _valued),
  other('Something else', account: 'Other', goodFor: _valued);

  const AssetKind(this.title, {required this.account, required this.goodFor});
  final String title;

  /// Under `Assets:`, where a new one goes.
  final String account;

  /// For how many days a price says enough about what one is worth.
  final int goodFor;

  /// Whether it has a price that somebody publishes. Otherwise a person has to say what it's worth.
  bool get isTraded => goodFor == _market;

  /// A statement comes each month, and some come late.
  static const _market = 45;

  /// Once a year is enough for a home.
  static const _valued = 400;
}

/// Something that has a price, with what a person says about it.
class Asset {
  const Asset(this.code, {this.name, required this.kind, this.refs = const [], this.home});

  /// What a `commodity` entry in the ledger says. All of it is metadata there, so Beancount files
  /// keep it.
  factory Asset._from(Commodity entry) {
    String? text(String key) => switch (entry.head.meta[key]) {
      TextValue(:final text) when text.trim().isNotEmpty => text.trim(),
      _ => null,
    };
    final kind = text(kindKey);
    return Asset(
      entry.currency,
      name: text(nameKey),
      kind: kind == null
          ? _usualKind(entry.currency)
          : AssetKind.values.asNameMap()[kind] ?? AssetKind.other,
      refs: PriceRef.parse(text(refKey) ?? ''),
      home: text(homeKey),
    );
  }

  static const nameKey = 'name', kindKey = 'type', refKey = 'price', homeKey = 'hdb-flat';

  /// Its name in the ledger, such as `USD`, `SGX-D05` or `BEDOK-FLAT`.
  final String code;

  /// What a person calls it. Null if they didn't say.
  final String? name;
  final AssetKind kind;

  /// Where its price can be fetched, if anywhere.
  final List<PriceRef> refs;

  /// Which flat it is, for a guess from what others were sold for. See `HdbFlat`.
  final String? home;
}

/// What isn't money is mostly from a bank that says what shares and funds somebody has.
AssetKind _usualKind(String code) => isCurrency(code) ? AssetKind.currency : AssetKind.share;

/// All that a ledger says about things that have a price.
class Assets {
  Assets.of(Iterable<Entry> entries)
    : _entries = {for (final entry in entries.whereType<Commodity>()) entry.currency: entry};

  /// If two entries are about one thing, the later one counts.
  final Map<String, Commodity> _entries;
  late final _said = _entries.map((code, entry) => MapEntry(code, Asset._from(entry)));

  /// Those that the ledger says something about.
  Iterable<Asset> get said => _said.values;

  /// What people call those that have a name, by code.
  late final Map<String, String> names = {for (final Asset(:code, :name) in said) code: ?name};

  /// Never null: what nobody said anything about is a currency if it has the code of one,
  /// and a share if not.
  Asset operator [](String code) => _said[code] ?? Asset(code, kind: _usualKind(code));

  /// Whether one of them is money. A share that has the code of a currency isn't, if the ledger
  /// says so.
  bool isMoney(String code) => this[code].kind == AssetKind.currency;

  /// Whether something in an account is an investment or something else that somebody owns, not
  /// money. What has a [lot] is, whatever it is called.
  bool isOwnedThing(String code, Lot? lot) => lot != null || !isMoney(code);

  /// The entry about [code] with other [meta], or a new one from [day]. Null takes a key away.
  Commodity entryWith(String code, Map<String, String?> meta, {required Day day}) {
    final before = _entries[code]?.head;
    final all = {
      ...?before?.meta,
      for (final MapEntry(:key, :value) in meta.entries)
        key: value == null ? null : TextValue(value),
    };
    return Commodity(
      Head(
        before?.day ?? day,
        id: before?.id,
        meta: {for (final MapEntry(:key, :value) in all.entries) key: ?value},
        tags: before?.tags ?? const [],
        links: before?.links ?? const [],
        before: before?.before ?? const [],
        comment: before?.comment,
        after: before?.after ?? const [],
      ),
      code,
    );
  }
}
