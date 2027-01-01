import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../shared/days.dart';

/// What is known about the rows of a file, from the best to what a person should look at first.
enum FileState {
  /// They lead from one balance of the bank to another, so none is missing.
  proven,

  /// Nothing says whether they are all there.
  unproven,

  /// Some lines couldn't be read, so some may be missing.
  unread,

  /// They don't lead to the bank's balance.
  missing;

  /// Whether a person has to do something about it.
  bool get needsYou => index >= unread.index;

  FileState or(FileState other) => other.index > index ? other : this;
}

/// What a file says about one account in one currency.
class HeldPart {
  HeldPart(this.id, this.fields, {required this.account, required this.title, required bool fits})
    : proof = Proof.values.byName(fields['proof'] as String),
      state = switch (fields['proof']) {
        'addsUp' => FileState.proven,
        _ when fits => FileState.proven,
        'doesNotAddUp' => FileState.missing,
        _ => FileState.unproven,
      };
  final String id;
  final Map<String, Object?> fields;

  /// In the ledger.
  final String account;
  String get accountId => fields['account'] as String;

  /// What the account is called, with the currency if it has several.
  final String title;
  final Proof proof;
  final FileState state;

  String get currency => fields['currency'] as String;
  Day? get first => _day(fields['first']);
  Day? get last => _day(fields['last']);
  Decimal? get missing => switch (fields['missing']) {
    final String missing => Decimal.parse(missing),
    _ => null,
  };

  /// The last day that the bank gives a balance for, if the file has any. What is owed for a loan is
  /// from the end of its day, and so saved for the start of the next.
  Day? get lastStated => switch (fields['stated']) {
    [..., {'day': final String day}] =>
      fields['isLoan'] == true ? _day(day)!.addDays(-1) : _day(day),
    _ => null,
  };

  static Day? _day(Object? iso) => iso == null ? null : Day.parse(iso as String);
}

/// A line that says something the app couldn't make sense of, as it was saved.
typedef HeldProblem = ({String code, int? line, String message});

/// A file in the ledger, without its rows.
class HeldFile {
  HeldFile(this.id, this.name, this.format, this.parts, this.problems);
  final String id;

  /// What it was called, with the folders it was in.
  final String name;

  /// What read it.
  final String format;
  final List<HeldPart> parts;
  final List<HeldProblem> problems;

  bool get isBeancount => format == 'beancount';

  String get fileName => name.split('/').last;

  /// What it is about: its accounts, or its own name.
  late final String title = switch ([
    ...{for (final part in parts) part.title},
  ]) {
    [] => fileName,
    [final only] => only,
    [final one, final other] => '$one and $other',
    [final one, ...final others] => '$one and ${others.length} others',
  };

  /// `CSV`, `PDF`, `Excel`, or `Beancount`.
  String get kind {
    if (isBeancount) return 'Beancount';
    final ending = fileName.contains('.') ? fileName.split('.').last.toUpperCase() : '';
    return switch (ending) {
      'PDF' || 'CSV' => ending,
      'XLS' || 'XLSX' => 'Excel',
      _ => 'File',
    };
  }

  /// The days of its first and last row.
  late final (Day, Day)? days = switch ([
    for (final part in parts) ...[?part.first, ?part.last],
  ]..sort()) {
    [] => null,
    final days => (days.first, days.last),
  };

  /// The month it is from. A bill has the day it was made, which can be after its last row.
  late final Month? month = switch ([
    ?days?.$2,
    if (kind == 'PDF')
      for (final part in parts) ?part.lastStated,
  ]..sort()) {
    [] => null,
    final days => days.last.month,
  };

  /// [month], unless its rows go on for longer than a bill's.
  Month? get onlyMonth => switch (days) {
    (final first, final last) when first.addDays(35).compareTo(last) < 0 => null,
    _ => month,
  };

  late final FileState state = () {
    // An account without any rows has none that could be missing.
    final shown = parts.where((part) => part.first != null || part.state != FileState.unproven);
    if (shown.isEmpty) return FileState.unproven;
    final rows = shown.fold(FileState.proven, (state, part) => state.or(part.state));
    // If the rows add up without a line, nothing is missing.
    return unreadLines > 0 && rows != FileState.proven ? rows.or(FileState.unread) : rows;
  }();

  late final int unreadLines = problems
      .where((problem) => problem.code == StatementFile.unreadRow)
      .length;
}

/// The [HeldFile.month] of each file that has one, by id. Unlike [HeldFiles], this only reads what is
/// saved about them.
Map<String, Month> monthsOfFiles(Ledger ledger) {
  final parts = <String, List<HeldPart>>{};
  for (final Item(:id, :fields) in ledger.changes.all('statement')) {
    (parts[fields['file'] as String] ??= []).add(
      HeldPart(id, fields, account: '', title: '', fits: false),
    );
  }
  return {
    for (final Item(:id, :fields) in ledger.changes.all('file'))
      id: ?HeldFile(id, fields['name'] as String? ?? '', '', parts[id] ?? const [], const []).month,
  };
}

/// Where a row stands: its evidence, and what the bank says about it. A Beancount file has no
/// `record`.
typedef HeldRow = ({Item evidence, Item? record});

/// Every file in the ledger. Worked out once, and again after a change.
class HeldFiles {
  HeldFiles._(this._now);
  factory HeldFiles.of(LedgerNow now) => _known[now] ??= HeldFiles._(now);
  static final _known = Expando<HeldFiles>();

  final LedgerNow _now;
  late final _evidence = _now.ledger.changes.all('evidence');

  /// By bank account, as in [BankAccountState].
  late final Map<String, List<BankAccountState>> _accounts = () {
    final byId = <String, List<BankAccountState>>{};
    for (final state in _now.ledger.bankAccounts) {
      (byId[bankAccountId(state.account)] ??= []).add(state);
    }
    return byId;
  }();

  late final Map<String, HeldFile> byId = () {
    final ledger = _now.ledger, fits = ledger.statementsThatFit;
    final parts = <String, List<HeldPart>>{}, problems = <String, List<HeldProblem>>{};
    for (final Item(:id, :fields) in ledger.changes.all('statement')) {
      final states = _accounts[fields['account']] ?? const [];
      if (states.isEmpty) continue;
      final name = _now.names.of(states.first.name);
      (parts[fields['file'] as String] ??= []).add(
        HeldPart(
          id,
          fields,
          account: states.first.name,
          title: states.length > 1 ? '$name ${fields['currency']}' : name,
          fits: fits.contains(id),
        ),
      );
    }
    for (final Item(:fields) in _evidence) {
      if (fields case {'file': final String file, 'problems': final List<Object?> found}) {
        problems[file] = [
          for (final problem in found)
            if (problem case [final String code, final int line, final String message])
              (code: code, line: line == 0 ? null : line, message: message),
        ];
      }
    }
    return {
      for (final Item(:id, :fields) in ledger.changes.all('file'))
        id: HeldFile(
          id,
          fields['name'] as String? ?? 'A file',
          fields['format'] as String? ?? '',
          (parts[id] ?? [])..sort((a, b) => a.title.compareTo(b.title)),
          problems[id] ?? const [],
        ),
    };
  }();

  late final _records = {for (final record in _now.ledger.changes.all('record')) record.id: record};

  /// By file, in the order of its lines.
  late final Map<String, List<HeldRow>> rows = () {
    final byFile = <String, List<HeldRow>>{};
    for (final evidence in _evidence) {
      if (evidence.fields case {
        'file': final String file,
        'place': {'line': int()},
        'entry': String(),
      }) {
        (byFile[file] ??= []).add((evidence: evidence, record: _records[evidence.id]));
      }
    }
    int line(HeldRow row) => (row.evidence.fields['place'] as Map)['line'] as int;
    for (final rows in byFile.values) {
      rows.sort((a, b) {
        final byLine = line(a).compareTo(line(b));
        return byLine != 0 ? byLine : a.evidence.id.compareTo(b.evidence.id);
      });
    }
    return byFile;
  }();

  /// How many files show each transaction.
  late final Map<String, int> _shown = () {
    final counts = <String, int>{};
    for (final Item(:fields) in _evidence) {
      if (entryIn(fields) case final entry?) counts[entry] = (counts[entry] ?? 0) + 1;
    }
    return counts;
  }();

  bool isElsewhere(String entryId) => (_shown[entryId] ?? 0) > 1;

  /// What each posting comes to, for entries that a person wrote and left an amount out of.
  late final booked = {
    for (final BookedTransaction(:entry, :postings) in _now.ledger.book.transactions)
      if (entry is Transaction) entry.id!: postings,
  };

  late final entries = {
    for (final entry in _now.ledger.entries)
      if (entry is Transaction) entry.id!: entry,
  };
}
