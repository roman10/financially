import '../statement.dart';

/// Whether two account names are the same or one is above the other. Beancount then counts what
/// both hold in one balance.
bool overlap(String a, String b) => a == b || a.startsWith('$b:') || b.startsWith('$a:');

/// Names for bank [accounts], by id. No two overlap, because a bank's balance is for one account.
///
/// Those that people have [given] stay. The others are where the format puts the account, with the
/// last four characters of its number, or all of it if two accounts end alike. One without a number
/// has its label there, if it has one. Names that are
/// [taken] by others are left to them.
Map<String, String> bankAccountNames(
  Map<String, BankAccount> accounts,
  Map<String, String> given, {
  Map<String, String> taken = const {},
}) {
  final names = <String, String>{...taken}, uses = <String, int>{};
  for (final MapEntry(key: id, value: account) in accounts.entries) {
    if (given.containsKey(id)) continue;
    uses[_shortName(account)] = (uses[_shortName(account)] ?? 0) + 1;
  }
  Iterable<String> options(String id) sync* {
    final BankAccount(:ledgerAccount, :number) = accounts[id]!;
    final own = _whole(accounts[id]!);
    final code = id.substring(id.length - 5).toUpperCase();
    final whole = own.isEmpty ? 'No-Number' : own;
    final ends = [if (number.isNotEmpty) _lastFour(number), whole, '$whole-$code'];
    if (given[id] case final name?) {
      yield name;
      // Two devices can give two accounts the same name.
      yield* ends.map((end) => '$name-$end');
    } else if (uses[_shortName(accounts[id]!)] == 1) {
      yield _shortName(accounts[id]!);
    }
    yield '$ledgerAccount:$whole';
    yield '$ledgerAccount:$whole-$code';
    // Nothing with a colon will do under a name that a person gave to another account.
    yield* ends.map((end) => '$ledgerAccount-$end');
  }

  // The names that people gave come first, and lower ones before those above them.
  String wish(String id) => given[id] ?? _shortName(accounts[id]!);
  final ids = accounts.keys.toList()
    ..sort((a, b) {
      final byPerson = (given.containsKey(b) ? 1 : 0).compareTo(given.containsKey(a) ? 1 : 0);
      if (byPerson != 0) return byPerson;
      final byName = wish(b).compareTo(wish(a));
      return byName != 0 ? byName : a.compareTo(b);
    });
  for (final id in ids) {
    names[id] = options(id).firstWhere(
      (name) => !names.values.any((other) => overlap(name, other)),
      orElse: () => options(id).last,
    );
  }
  return names;
}

/// The name of an account with all of its number.
String longName(BankAccount account) => _below(account, _whole(account));

String _shortName(BankAccount account) =>
    _below(account, account.number.isEmpty ? _whole(account) : _lastFour(account.number));

String _below(BankAccount account, String own) =>
    own.isEmpty ? account.ledgerAccount : '${account.ledgerAccount}:$own';

/// All that tells an account apart, as part of a name. “Mei’s savings” is `Meis-Savings`.
String _whole(BankAccount account) => account.number.isNotEmpty
    ? account.number.toUpperCase()
    : [
        for (final word in _word.allMatches(account.label.replaceAll(RegExp('[’\']'), '')))
          word[0]![0].toUpperCase() + word[0]!.substring(1),
      ].join('-');
final _word = RegExp(r'[\p{L}\p{Nd}]+', unicode: true);

String _lastFour(String number) =>
    (number.length > 4 ? number.substring(number.length - 4) : number).toUpperCase();
