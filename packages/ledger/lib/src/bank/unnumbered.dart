import '../day.dart';
import '../decimal.dart';
import '../statement.dart';
import 'held.dart';

/// Files with the accounts they are about, and those that only a person can tell the account of.
class PlacedFiles {
  const PlacedFiles(this.sure, this.asked);

  /// Ready to import, in the order given.
  final List<StatementFile> sure;
  final List<WhichAccount> asked;
}

/// Asks which account some [files] are of. They give no number, and they don't go on from the only
/// account there is, or there are several.
class WhichAccount {
  const WhichAccount(this.files, this.known);

  /// They go on from one another, so one answer is for all of them. The oldest first.
  final List<StatementFile> files;

  /// The accounts they can be of, if it isn't another one. Some can come with the files that are
  /// sure.
  final List<BankAccount> known;
}

/// Finds the account of each of [files] that gives no number for it.
///
/// Without a number, the files of two people at one bank look the same, and as one account their
/// balances would never fit. So a file goes to the only account there is unless it speaks against
/// that, and where there are several, only to one that it goes on from. Everything else is asked.
///
/// A file that is held already stays where it is, unless a person has [said] something else.
PlacedFiles placeFiles(
  BankFiles held,
  List<StatementFile> files, {
  required Map<StatementFile, String> said,
  required String Function(StatementFile file) fileIdOf,
  required String? Function(String fileId) formatOf,
}) {
  final groups = <_Group>[], labels = <String, String>{};
  _Group known(String label, String bank) {
    for (final group in groups) {
      if (group.bank == _plain(bank) && group.label != null) {
        if (_plain(group.label!) == _plain(label)) return group;
      }
    }
    final group = _Group(_plain(bank), label);
    groups.add(group);
    return group;
  }

  for (final HeldStatement(:fileId, :statement) in held.statements) {
    final BankAccount(:bank, :number, :label) = statement.account;
    if (number.isNotEmpty) continue;
    labels[fileId] = label;
    known(label, bank).seen.add(_Seen(statement, formatOf(fileId)));
  }

  final open = <(StatementFile, List<_Seen>)>[], placed = <StatementFile, String>{};
  for (final file in files) {
    final seen = _seenIn(file);
    if (seen.isEmpty) continue;
    final label = said[file]?.trim() ?? labels[fileIdOf(file)];
    if (label == null) {
      open.add((file, seen));
      continue;
    }
    if (label.isNotEmpty && !label.contains(_letter)) {
      throw ArgumentError('“$label” can’t be a name for an account. Use letters or digits.');
    }
    final group = known(label, seen.first.bank);
    placed[file] = group.label!;
    group.seen.addAll(seen);
  }

  _sortByDay(open);
  for (final (file, seen) in open) {
    final possible = [
      for (final group in groups)
        if (group.bank == seen.first.bank && group.isLike(seen)) group,
    ];
    final fitting = possible.where((group) => group.fits(seen) == true).toList();
    final _Group group;
    if (possible.isEmpty) {
      group = known('', seen.first.bank);
    } else if (fitting.length == 1) {
      group = fitting.single;
    } else if (possible.length == 1 && possible.single.fits(seen) == null) {
      group = possible.single;
    } else {
      groups.add(group = _Group(seen.first.bank, null));
    }
    group.seen.addAll(seen);
    group.label == null ? group.asked.add(file) : placed[file] = group.label!;
  }

  return PlacedFiles(
    [
      for (final file in files)
        if (placed[file] case final label?)
          labelled(file, label)
        else if (!groups.any((group) => group.asked.contains(file)))
          file,
    ],
    [
      for (final group in groups)
        if (group.asked.isNotEmpty)
          WhichAccount(group.asked, [
            for (final other in groups)
              if (other.label case final label? when other.bank == group.bank)
                if (other.isLike(group.seen))
                  _withLabel(
                    other.seen.firstWhere((seen) => group.has(seen.where)).statement.account,
                    label,
                  ),
          ]),
    ],
  );
}

/// Puts together those of [files] that are about the same accounts. Files without a number are only
/// together if one goes on from the other.
List<List<StatementFile>> groupByAccount(List<StatementFile> files) {
  final numbered = <String, List<StatementFile>>{};
  final others = <(List<_Seen>, List<StatementFile>)>[];
  final open = <(StatementFile, List<_Seen>)>[];
  for (final file in files) {
    if (file.statements.every((statement) => statement.account.number.isEmpty)) {
      open.add((file, _seenIn(file)));
    } else {
      final ids = {for (final statement in file.statements) bankAccountId(statement.account)};
      (numbered[(ids.toList()..sort()).join(' ')] ??= []).add(file);
    }
  }
  _sortByDay(open);
  for (final (file, seen) in open) {
    final goesOn = others.where((group) => _goOn(group.$1, seen)).firstOrNull;
    if (goesOn == null) {
      others.add((seen, [file]));
    } else {
      goesOn.$1.addAll(seen);
      goesOn.$2.add(file);
    }
  }
  return [...numbered.values, for (final (_, files) in others) files];
}

/// Whether each of [groups] is about an account that is in [held]. Null if the files give no number
/// and are only of the same kind as one there.
List<bool?> whetherHeld(
  BankFiles held,
  List<List<StatementFile>> groups, {
  required String Function(StatementFile file) fileIdOf,
}) {
  final fileIds = <String>{}, accounts = <String>{}, unnumbered = <_Seen>[];
  for (final HeldStatement(:fileId, :accountId, :statement) in held.statements) {
    fileIds.add(fileId);
    if (statement.account.number.isEmpty) {
      unnumbered.add(_Seen(statement, null));
    } else {
      accounts.add(accountId);
    }
  }
  bool? of(StatementFile file) {
    if (fileIds.contains(fileIdOf(file))) return true;
    for (final Statement(:account) in file.statements) {
      if (account.number.isNotEmpty && accounts.contains(bankAccountId(account))) return true;
    }
    final seen = _seenIn(file);
    if (_goOn(unnumbered, seen)) return true;
    final isLike = seen.any(
      (one) => unnumbered.any((other) => other.bank == one.bank && other.where == one.where),
    );
    return isLike ? null : false;
  }

  return [
    for (final files in groups)
      if (files.map(of).toList() case final all)
        all.contains(true) ? true : (all.contains(null) ? null : false),
  ];
}

List<_Seen> _seenIn(StatementFile file) => [
  for (final statement in file.statements)
    if (statement.account.number.isEmpty) _Seen(statement, file.format),
];

bool _goOn(List<_Seen> known, List<_Seen> others) =>
    others.any((other) => known.any((one) => one.bank == other.bank && (one.fits(other) ?? false)));

/// In this order, each goes on from the one before.
void _sortByDay(List<(StatementFile, List<_Seen>)> open) => open.sort(
  (a, b) => (a.$2.firstOrNull?.first ?? _never).compareTo(b.$2.firstOrNull?.first ?? _never),
);

final _letter = RegExp(r'[\p{L}\p{Nd}]', unicode: true);
final _never = Day(9999, 12, 31);
String _plain(String text) => text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

/// [file] with [label] for the accounts in it that have no number.
StatementFile labelled(StatementFile file, String label) => StatementFile(
  name: file.name,
  bytes: file.bytes,
  format: file.format,
  password: file.password,
  problems: file.problems,
  statements: [
    for (final statement in file.statements)
      statement.account.number.isEmpty
          ? statement.of(_withLabel(statement.account, label))
          : statement,
  ],
);

BankAccount _withLabel(BankAccount account, String label) => BankAccount(
  bank: account.bank,
  number: account.number,
  ledgerAccount: account.ledgerAccount,
  label: label,
);

/// What is known to be of one account of a bank, or of one that has to be [asked] about.
class _Group {
  _Group(this.bank, this.label);
  final String bank;

  /// Null if nobody has said which account it is.
  final String? label;
  final seen = <_Seen>[];
  final asked = <StatementFile>[];

  bool has(String where) => seen.any((one) => one.where == where);

  /// Whether any of [others] is of the same kind of account. A card doesn't go on from savings.
  bool isLike(List<_Seen> others) => others.any((other) => has(other.where));

  /// Whether [others] go on from what is here, or null if nothing speaks for that or against it.
  bool? fits(List<_Seen> others) {
    bool? fits;
    for (final other in others) {
      for (final one in seen) {
        switch (one.fits(other)) {
          case true:
            return true;
          case false:
            fits = false;
          case null:
        }
      }
    }
    return fits;
  }
}

/// A statement without a number, with what the account held before and after its rows.
class _Seen {
  factory _Seen(Statement statement, String? format) {
    final Statement(:rows, :stated) = statement;
    Decimal? at(StatedBalance? known, bool Function(Day day) isBetween, {required bool isAfter}) {
      if (known == null) return null;
      return rows.where((row) => isBetween(row.day)).fold<Decimal>(known.amount, (sum, row) {
        // What a trade cost in another account isn't in the balance here.
        final amount = (row.trade?.isPaidHere ?? true) ? row.amount ?? Decimal.zero : Decimal.zero;
        return isAfter ? sum + amount : sum - amount;
      });
    }

    final byDay = stated.toList()..sort((a, b) => a.day.compareTo(b.day));
    final first = byDay.firstOrNull, last = byDay.lastOrNull;
    return _Seen._(
      statement,
      format,
      opening: at(first, (day) => day.compareTo(first!.day) < 0, isAfter: false),
      closing: at(last, (day) => day.compareTo(last!.day) >= 0, isAfter: true),
    );
  }
  _Seen._(this.statement, this.format, {required this.opening, required this.closing});

  final Statement statement;
  final String? format;
  final Decimal? opening, closing;

  String get bank => _plain(statement.account.bank);
  String get where => statement.account.ledgerAccount;

  Day? get first => statement.rows.firstOrNull?.day ?? statement.stated.firstOrNull?.day;
  Day? get last => statement.rows.lastOrNull?.day ?? statement.stated.lastOrNull?.day;

  /// Whether both are of one account, or null if that can't be told from them.
  bool? fits(_Seen other) {
    if (where != other.where || statement.currency != other.statement.currency) return null;
    final (first, last) = (this.first, this.last);
    final (otherFirst, otherLast) = (other.first, other.last);
    if (first == null || last == null || otherFirst == null || otherLast == null) return null;

    // Files that cover the same days have the same rows there.
    final from = first.compareTo(otherFirst) > 0 ? first : otherFirst;
    final to = last.compareTo(otherLast) < 0 ? last : otherLast;
    if (from.compareTo(to) <= 0) {
      final here = _rowsIn(from, to), there = other._rowsIn(from, to);
      final fewer = here.length < there.length ? here.length : there.length;
      final same = here.where(there.remove).length;
      if (same > 0 && same * 2 >= fewer) return true;
      // The first and last day can be in both files with only some of their rows. Another format can
      // show something else, such as sales and not purchases.
      final isInside = _hasRowInside(from, to) || other._hasRowInside(from, to);
      if (isInside && format == other.format) return false;
    }

    // One starts with what the other ended with.
    final (before, after) = first.compareTo(otherFirst) <= 0 ? (this, other) : (other, this);
    final (ended, started) = (before.closing, after.opening);
    if (ended == null || started == null) return null;
    if (ended != started) return false;
    // Many accounts are empty at some time.
    return ended.isZero ? null : true;
  }

  List<Object> _rowsIn(Day from, Day to) => [
    for (final StatementRow(:day, :amount, :trade) in statement.rows)
      if (day.compareTo(from) >= 0 && day.compareTo(to) <= 0)
        trade == null
            ? (day.iso, '${amount?.trimmed}')
            : (day.iso, trade.commodity, '${trade.quantity.trimmed}'),
  ];

  bool _hasRowInside(Day from, Day to) =>
      statement.rows.any((row) => row.day.compareTo(from) > 0 && row.day.compareTo(to) < 0);
}
