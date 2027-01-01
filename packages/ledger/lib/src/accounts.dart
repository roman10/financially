import 'bank/held.dart';
import 'bank/names.dart';
import 'change_store.dart';
import 'ids.dart';
import 'model.dart';
import 'statement.dart';

/// An account's permanent id is the name it was first used with. Only a rename needs storing, so
/// two devices that meet the same account separately agree on its id, and undoing an import can't
/// leave other entries pointing at nothing.
///
/// The id of a bank account is its [bankAccountId], so that it stays the same account when its name
/// has to change because another one ends alike.
class Accounts implements AccountCodec {
  /// Counts the bank accounts in [files] too, which are about to be saved.
  Accounts(ChangeStore changes, {List<StatementFile> files = const []}) {
    for (final Item(:fields) in changes.all('statement', evenDeleted: true)) {
      if (fields.containsKey('bank')) {
        _addTo(fields['deleted'] == true ? _gone : _held, bankAccountFrom(fields));
      }
    }
    for (final item in changes.all('account')) {
      _given[item.id] = item.fields['name'] as String;
    }
    final before = files.isEmpty ? const <String, String>{} : bankAccountNames(_held, _given);
    for (final statement in files.expand((file) => file.statements)) {
      _addTo(_held, statement.account);
    }
    _gone.removeWhere((id, _) => _held.containsKey(id));
    _findNames();
    _keepNames(before, changes);
  }

  /// The accounts in the bank files held, and those only in files that were taken back, by id.
  final _held = <String, BankAccount>{}, _gone = <String, BankAccount>{};

  /// Names that people gave.
  final _given = <String, String>{};
  final _names = <String, String>{}, _idsByName = <String, String>{};

  /// Names that a Beancount file has for accounts that the app opened, even if they can't have them
  /// here because they would be above or below another.
  final _inBeancount = <String, String>{};

  /// What has to be saved along with entries that use these names.
  final added = <Change>[];

  /// The names of the ids looked up so far.
  final used = <String, String>{};

  Map<String, BankAccount> get bankAccounts => {..._gone, ..._held};

  /// Two formats of one bank can put an account in different places. Then the first in the alphabet
  /// counts, so that the order of the files makes no difference.
  static void _addTo(Map<String, BankAccount> accounts, BankAccount account) {
    String text(BankAccount a) => '${a.ledgerAccount} ${a.bank} ${a.number} ${a.label}';
    final id = bankAccountId(account), other = accounts[id];
    if (other == null || text(account).compareTo(text(other)) < 0) accounts[id] = account;
  }

  void _findNames() {
    final held = bankAccountNames(_held, _given);
    _names
      ..clear()
      ..addAll(_given)
      ..addAll(bankAccountNames(_gone, _given, taken: held));
    _idsByName.clear();
    _names.forEach((id, name) {
      // An account that people keep by hand can have the name of a bank account.
      if (IdMaker.isId(id) || !_idsByName.containsKey(name)) _idsByName[name] = id;
    });
    used.clear();
  }

  /// Lets bank accounts keep the name they had [before] the new files if people have opened an account
  /// with that name. What they wrote about it would no longer count for the bank account otherwise.
  void _keepNames(Map<String, String> before, ChangeStore changes) {
    final changed = {
      for (final MapEntry(key: id, value: name) in before.entries)
        if (_names[id] != name) name: id,
    };
    if (changed.isEmpty) return;
    for (final Item(:fields) in changes.all('entry')) {
      if (fields['type'] != 'open') continue;
      if (changed.remove(fields['account']) case final id?) _give(id, before[id]!);
    }
  }

  void _give(String id, String name) {
    _given[id] = name;
    added.add(Change('account', id, {'name': name, 'deleted': null}));
    _findNames();
  }

  /// Gives an account that the app opened the name it has in a Beancount file that came from this
  /// app. The name of a bank account is saved even if it is the usual one, which can change.
  void giveName(String id, String name) {
    if ((_given[id] ?? id) != name) _give(id, name);
    _inBeancount[name] = id;
  }

  /// The permanent id of the account that has this name now. Null if there is none that the app gave it to,
  /// as for one that nothing is known about but its name.
  String? knownIdFor(String name) => _inBeancount[name] ?? _idsByName[name];

  /// The name that the account with this [id] has now. Null if another one has that name.
  ///
  /// Names go to other accounts when files come and go, or when people rename them. So whoever keeps
  /// for long which account is meant has to keep its id, and ask here.
  String? currentNameOf(String id) {
    final name = _names[id] ?? (IdMaker.isId(id) ? null : id.split('~').first);
    return name != null && (_idsByName[name] ?? name) == id ? name : null;
  }

  @override
  String nameFor(String id) => used[id] ??=
      _names[id] ??
      // Until the file with this bank account arrives from another device.
      (IdMaker.isId(id) ? 'Assets:Unknown:${id.toUpperCase()}' : id.split('~').first);

  @override
  String idFor(String name) {
    final known = _inBeancount[name] ?? _idsByName[name];
    if (known != null) return known;
    if (!_names.containsKey(name)) return name;
    // The name was once the first name of another, renamed account.
    var n = 2;
    while (_names.containsKey('$name~$n')) {
      n++;
    }
    _give('$name~$n', name);
    return '$name~$n';
  }
}
