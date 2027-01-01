import 'package:ledger/ledger.dart' show BankAccountState, Day;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/held.dart';
import '../shared/cover.dart';
import '../shared/days.dart';

/// An account that no file is about in some months, although there should be one.
class MissingFiles {
  const MissingFiles(this.account, this.title, this.months, this.span);

  /// In the ledger, and what it is called.
  final String account, title;

  /// A year of them, as in an `AccountInFiles`.
  final List<(Month, Known)> months;

  /// `for October`, `since October` or `for 3 months`.
  final String span;
}

/// The accounts with months that have no file, those with the most of them first.
class MissingFilesQuery extends LedgerQuery<List<MissingFiles>> {
  const MissingFilesQuery({required this.today});
  final Day today;
  @override
  Object? get given => today;

  @override
  List<MissingFiles> answer(LedgerNow now) {
    int count(MissingFiles of) => of.months.where((month) => month.$2 == Known.noFile).length;
    return missingFiles(now, today)..sort((a, b) {
      final byCount = count(b).compareTo(count(a));
      return byCount != 0 ? byCount : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
  }
}

/// The same in the order of the accounts in the ledger.
List<MissingFiles> missingFiles(LedgerNow now, Day today) {
  final all = monthsOfAccounts(now, today);
  return [
    for (final MapEntry(key: account, value: months) in all.entries)
      if (months.any((month) => month.$2 == Known.noFile))
        MissingFiles(account, now.names.of(account), months, _span(months, today)),
  ];
}

String _span(List<(Month, Known)> months, Day today) {
  final missing = [
    for (final (i, (_, known)) in months.indexed)
      if (known == Known.noFile) i,
  ];
  final first = months[missing.first].$1.near(today);
  if (missing.length == 1) return 'for $first';
  if (missing.length == months.length) return 'for a year or longer';
  return missing.length == months.length - missing.first
      ? 'since $first'
      : 'for ${missing.length} months';
}

/// What the files say about each account in the last year of months, the newest last. With several
/// currencies, the one that needs a look most counts.
Map<String, List<(Month, Known)>> monthsOfAccounts(LedgerNow now, Day today) {
  final newest = now.cover.newestAt(today);
  if (newest == null) return const {};
  final months = monthsUntil(newest), wealth = Wealth(now, months);
  final all = <String, List<(Month, Known)>>{};
  for (final cover in now.cover.accounts) {
    final BankAccountState(:name, :currency) = cover.state;
    final its = [
      for (final (i, month) in months.indexed)
        (month, cover.inMonth(month, isEmpty: wealth.isNothing((name, currency), i))),
    ];
    final before = all[name];
    all[name] = before == null
        ? its
        : [
            for (final (i, (month, known)) in its.indexed)
              (
                month,
                _byNeed.indexOf(known) < _byNeed.indexOf(before[i].$2) ? known : before[i].$2,
              ),
          ];
  }
  return all;
}

const _byNeed = [
  Known.gap,
  Known.noFile,
  Known.noBalance,
  Known.addsUp,
  Known.nothing, //
];
