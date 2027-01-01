import 'package:ledger/ledger.dart';

import '../ledger/kind.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import 'message.dart';
import 'opens.dart';
import 'pays_for.dart';
import 'words.dart';

/// Whose each account is. Those of a shared account have equal parts of it.
///
/// There is no list of people apart from this: somebody who owns nothing any more isn't in it.
class Owners {
  Owners._(this._byAccount, this.everyone);

  /// What isn't due yet belongs to whoever owns the thing that it [paysFor], unless somebody has said
  /// something else.
  factory Owners.of(Ledger ledger, PaysFor paysFor) {
    final written = {
      for (final open in ledger.entries.whereType<Open>())
        if (ownersIn(open) case final people when people.isNotEmpty) open.account: people,
    };
    // Somebody can have written “mei” in a Beancount file, which is Mei all the same.
    final everyone = _once(written.values.expand((people) => people), const []);
    return Owners._({
      for (final account in paysFor.notDue)
        if (written[paysFor.thingOf(account)] case final people?) account: _once(people, everyone),
      for (final MapEntry(key: account, value: people) in written.entries)
        account: _once(people, everyone),
    }, everyone);
  }

  final Map<String, List<String>> _byAccount;

  /// Everybody who owns an account, in the order of the alphabet.
  final List<String> everyone;

  /// In the order of the alphabet. Empty if nobody has said whose it is.
  List<String> of(String account) => _byAccount[account] ?? const [];
}

List<String> _split(String text) => [
  for (final part in text.split(','))
    if (onOneLine(part) case final name when name.isNotEmpty) name,
];

/// Each of [people] once, however their name is written, and as [known] has it if it does.
List<String> _once(Iterable<String> people, List<String> known) {
  final spelled = <String, String>{};
  for (final name in [...known, ...people.toList()..sort()]) {
    spelled.putIfAbsent(name.toLowerCase(), () => name);
  }
  return [
    for (final name in {for (final name in people) name.toLowerCase()}.toList()..sort())
      spelled[name]!,
  ];
}

/// Whose one account is, and who else there is to choose from.
typedef AccountOwners = ({List<String> owners, List<String> everyone});

/// Null if the account can't belong to anybody: it isn't in use yet, or it is a category. A business
/// has no people of its own, so it is only asked there if somebody was named before.
class OwnersQuery extends LedgerQuery<AccountOwners?> {
  const OwnersQuery(this.account);
  final String account;
  @override
  Object? get given => account;
  @override
  bool get isQuick => true;

  @override
  AccountOwners? answer(LedgerNow now) =>
      canBeOwned(account) &&
          openOf(now.ledger, account) != null &&
          (!isOfCompany(now.ledger) || now.owners.everyone.isNotEmpty)
      ? (owners: now.owners.of(account), everyone: now.owners.everyone)
      : null;
}

/// Whether an account can be somebody's. Money on its way between two accounts belongs to whoever sent it.
bool canBeOwned(String account) =>
    (account.startsWith('Assets:') || account.startsWith('Liabilities:')) && account != inTransit;

/// Everybody who owns an account.
class PeopleQuery extends LedgerQuery<List<String>> {
  const PeopleQuery();
  @override
  bool get isQuick => true;
  @override
  List<String> answer(LedgerNow now) => now.owners.everyone;
}

/// An account that can be somebody's, with its name on screen.
typedef OwnedAccount = ({String account, String name, List<String> owners});

/// Every account that can be somebody's, by name.
class AllOwnersQuery extends LedgerQuery<List<OwnedAccount>> {
  const AllOwnersQuery();
  @override
  bool get isQuick => true;

  @override
  List<OwnedAccount> answer(LedgerNow now) => [
    for (final account in _accountsIn(now.ledger))
      (account: account, name: now.names.of(account), owners: now.owners.of(account)),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

Set<String> _accountsIn(Ledger ledger) => {
  for (final Open(:account) in ledger.entries.whereType<Open>())
    if (canBeOwned(account)) account,
};

/// Changes the owners of some accounts.
sealed class _OwnersChange extends LedgerChange<Message> {
  const _OwnersChange();

  Message _save(LedgerNow now, Map<String, List<String>> owners, String said) {
    // It takes too long to settle each time that somebody taps a name. Whether that is needed depends
    // on the trades in bank files and on what accounts are called, and not on who owns them. So it is
    // asked before saving, which forgets all that was worked out.
    final movesUnits = owners.keys.any(now.ledger.placesUnitsByOwnersOf);
    final batch = now.ledger.save(said, [
      for (final MapEntry(key: account, value: people) in owners.entries)
        openWith(openOf(now.ledger, account)!, ownersKey, people.join(', ')),
    ]);
    if (movesUnits) now.ledger.settle();
    return Message(said, undo: batch?.id);
  }

  Message _saveOne(LedgerNow now, String account, Iterable<String> people) {
    if (openOf(now.ledger, account) == null) {
      throw ArgumentError('Nothing has used this account yet.');
    }
    if (!canBeOwned(account)) throw ArgumentError('This can’t belong to anybody.');
    final wanted = _once(people.expand(_split), now.owners.everyone), name = now.names.of(account);
    final thing = now.paysFor.isNotDue(account) ? now.paysFor.thingOf(account) : null;
    final others = thing == null ? const <String>[] : now.owners.of(thing);
    return _save(
      now,
      {account: wanted},
      switch (wanted) {
        [] when others.isNotEmpty =>
          '$name belongs to ${listed(others)}, like ${now.names.of(thing!)}',
        [] => '$name has no owner now',
        _ => '$name belongs to ${listed(wanted)}',
      },
    );
  }
}

/// Says whose an account is, or that nobody has said so if [people] is empty. A name can have
/// several in it, with commas between them.
class SetOwners extends _OwnersChange {
  const SetOwners(this.account, this.people);
  final String account;
  final List<String> people;

  @override
  Message make(LedgerNow now, void Function(Object) tell) => _saveOne(now, account, people);
}

/// Says that an account is, or isn't, somebody's, and leaves its other owners. So several can be
/// said one after the other without waiting to see each.
class SetOwner extends _OwnersChange {
  const SetOwner(this.account, this.name, {required this.isOwner});
  final String account, name;
  final bool isOwner;

  @override
  Message make(LedgerNow now, void Function(Object) tell) => _saveOne(now, account, [
    for (final other in now.owners.of(account))
      if (other.toLowerCase() != name.toLowerCase()) other,
    if (isOwner) name,
  ]);
}

/// Says that every account that nobody has said the owner of is somebody's.
class GiveTheRest extends _OwnersChange {
  const GiveTheRest(this.name);
  final String name;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final people = _once(_split(name), now.owners.everyone);
    if (people.isEmpty) throw ArgumentError('Whose are they?');
    final rest = [
      for (final account in _accountsIn(now.ledger))
        if (now.owners.of(account).isEmpty) account,
    ];
    final belong = rest.length == 1 ? 'account belongs' : 'accounts belong';
    return _save(now, {
      for (final account in rest) account: people,
    }, '${rest.length} $belong to ${listed(people)}');
  }
}
