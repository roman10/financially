import 'package:ledger/ledger.dart';

/// The entry that opens [account]. What people say about an account is kept in its metadata, so it
/// goes along when the ledger is exported. Null if nothing has used the account yet.
Open? openOf(Ledger ledger, String account) =>
    ledger.entries.whereType<Open>().where((open) => open.account == account).firstOrNull;

/// The same with [text] under [key] in its metadata, or without it if [text] is empty.
Open openWith(Open open, String key, String text) =>
    openWithAll(open, {key: text.isEmpty ? null : TextValue(text)});

/// The same with these [values] in its metadata. Null takes a key away.
Open openWithAll(Open open, Map<String, Value?> values) {
  final Head(:day, :id, :meta, :tags, :links, :before, :comment, :after) = open.head;
  return Open(
    Head(
      day,
      id: id,
      meta: {
        for (final MapEntry(:key, :value) in meta.entries)
          if (!values.containsKey(key)) key: value,
        for (final MapEntry(:key, :value) in values.entries) key: ?value,
      },
      tags: tags,
      links: links,
      before: before,
      comment: comment,
      after: after,
    ),
    open.account,
    currencies: open.currencies,
    booking: open.booking,
  );
}
