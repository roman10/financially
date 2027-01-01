import 'package:ledger/ledger.dart';

/// What each debt pays for, such as a loan for a home, and which debts aren't due yet.
class PaysFor {
  PaysFor._(this._things, this._notDue);

  /// With [among], only the debts that it is true for, and what they pay for only if it is true for that
  /// too.
  factory PaysFor.of(Iterable<Entry> entries, {bool Function(String account)? among}) {
    final things = <String, String>{}, notDue = <String>{};
    for (final open in entries.whereType<Open>()) {
      if (!open.account.startsWith('Liabilities:')) continue;
      if (among != null && !among(open.account)) continue;
      // Only something that a person has can be paid for.
      final thing = paysForIn(open);
      if (thing != null && thing.startsWith('Assets:')) {
        if (among == null || among(thing)) things[open.account] = thing;
      }
      if (isNotDueIn(open)) notDue.add(open.account);
    }
    return PaysFor._(things, notDue);
  }

  /// By the account of the debt.
  final Map<String, String> _things;
  final Set<String> _notDue;

  /// The account of what the debt in [account] pays for. Null if nobody has said.
  String? thingOf(String account) => _things[account];

  /// Whether what is owed in [account] was agreed on, but isn't due yet.
  bool isNotDue(String account) => _notDue.contains(account);

  /// Every debt that isn't due yet.
  Iterable<String> get notDue => _notDue;

  /// Every debt that pays for what is in [account], those that aren't due yet first.
  List<String> debtsFor(String account) {
    final all = [
      for (final MapEntry(key: debt, value: thing) in _things.entries)
        if (thing == account) debt,
    ]..sort();
    return [...all.where(isNotDue), ...all.where((debt) => !isNotDue(debt))];
  }
}
