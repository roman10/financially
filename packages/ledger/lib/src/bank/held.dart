import 'dart:convert';

import '../change_store.dart';
import '../changes/json.dart';
import '../day.dart';
import '../decimal.dart';
import '../ids.dart';
import '../investments/events/said.dart';
import '../investments/events/split.dart';
import '../model.dart';
import '../statement.dart';
import 'file_splits.dart';
import 'matching.dart';
import 'versions.dart';

/// A row as one file shows it.
class HeldRow {
  HeldRow(this.id, this.row, this.from, {this.savedAs, this.savedTrade});

  /// Of its record and its evidence.
  final String id;
  final StatementRow row;
  final HeldStatement from;

  /// What it says of a trade, in the units of its day, which can differ from those in the file. Null
  /// if it isn't about one.
  late final Trade? trade;

  /// The same for rows that share an account, a currency, a day and an amount, or units for a
  /// trade. Not every file says what a trade cost.
  late final group = groupWith(trade);

  /// The transaction it stood for when it was saved. Null if it is new.
  final String? savedAs;

  /// The transaction it stands for. Set by [matchRows].
  late String entryId;

  /// For a row with the money of a trade that another row tells more about: the transaction for that
  /// trade, which then has this money too. [savedTrade] is what it was when it was saved.
  String? tradeId;
  final String? savedTrade;

  String groupWith(Trade? trade) => jsonEncode([
    from.accountId,
    from.statement.currency,
    row.day.iso,
    ...switch (trade) {
      Trade(:final commodity, :final quantity) => [commodity, '${quantity.trimmed}'],
      null => ['${row.amount?.trimmed}'],
    },
  ]);
}

/// What a file says about one account in one currency.
class HeldStatement {
  HeldStatement(this.id, this.fileId, this.fileName, this.statement)
    : accountId = bankAccountId(statement.account);

  factory HeldStatement.read(String fileId, String fileName, Statement statement) {
    final contents = [
      fileId,
      _statementFields(statement),
      for (final row in statement.rows) [row.line, row.endLine, rowFields(row)],
      for (final split in statement.splits) _splitFields(split),
    ];
    final id = IdMaker.of(contents, day: statement.rows.firstOrNull?.day);
    final held = HeldStatement(id, fileId, fileName, statement);
    for (final (index, row) in statement.rows.indexed) {
      held.rows.add(HeldRow(IdMaker.of(['record', id, index], day: row.day), row, held));
    }
    return held;
  }

  /// Made from everything read, so reading the file in another way gives another statement.
  final String id;
  final String fileId, fileName, accountId;
  final Statement statement;
  final rows = <HeldRow>[];
}

/// The same for one account however a file writes its bank and number. Without a number, only where
/// the account belongs and what a person calls it can tell two accounts of a bank apart.
///
/// It is also the permanent id of its account in the ledger.
String bankAccountId(BankAccount account) {
  String plain(String text) => text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
  return IdMaker.of([
    'bank-account',
    plain(account.bank),
    plain(account.number),
    if (account.number.isEmpty) ...[
      account.ledgerAccount,
      // Not if there is none, because the accounts from before there were labels have an id too.
      if (account.label.isNotEmpty) plain(account.label),
    ],
  ]);
}

/// The bank files a ledger holds.
///
/// They are saved as items that never change, only come and go with the import they belong to.
/// Apart from the last kind, their ids are made from their contents.
///
/// - `file`: its name, size and format.
/// - `statement`: what the file says about one account in one currency, without the rows.
/// - `record`: a row.
/// - `stated-split`: a share split that a statement tells of. It is apart so that a version from before
///   there were any refuses it, and doesn't take the old units for new ones.
/// - `evidence` with the id of a record: its place in the file and the transaction it stands for,
///   which is the one for its trade if it has that. See [entryIn].
/// - `evidence` with a list of statements: that an import brought them in, and the problems in the
///   file that last. A file is held for as long as one of these is.
///
/// Two devices can import one file and then undo either import, which leaves some items in the
/// wrong state. [changes] puts that right.
class BankFiles {
  static const kinds = {'file', 'statement', 'record', _split, 'evidence'};
  static const _split = 'stated-split';

  /// [said] has what people told of investments, if that isn't all saved yet.
  BankFiles(ChangeStore store, {SaidEvents? said})
    : _said = [...(said ?? SaidEvents(store, _plain)).counting.values.whereType<Split>()] {
    final evidence = <String, Item>{};
    for (final item in store.all('evidence', evenDeleted: true)) {
      switch (item.fields) {
        case {'file': final String file, 'statements': final List<Object?> statements}:
          _everHeld.add(file);
          if (_isDeleted(item)) continue;
          (_imports[file] ??= []).add(item.id);
          // If devices read the file in different ways, the last import counts.
          _readings[file] = statements.cast();
          _problems[file] = (item.fields['problems'] ?? const []) as List<Object?>;
        case {'record': String()}:
          evidence[item.id] = item;
      }
    }
    for (final item in store.all('file', evenDeleted: true)) {
      if (_everHeld.contains(item.id)) _saved.add((item, item.id));
      _names[item.id] = item.fields['name'] as String? ?? 'a file';
    }

    final rows = <String, List<(int index, String id, StatementRow row, Fields evidence)>>{};
    for (final item in store.all('record', evenDeleted: true)) {
      final shown = evidence[item.id];
      if ((item.fields, shown?.fields) case (
        {'statement': final String statement, 'index': final int index},
        {'place': {'line': final int line, 'endLine': final int endLine}, 'entry': String()},
      )) {
        _saved
          ..add((item, statement))
          ..add((shown!, statement));
        (rows[statement] ??= []).add((
          index,
          item.id,
          _rowFrom(item.fields, (line, endLine)),
          shown.fields,
        ));
      }
    }
    final splits = <String, List<StatedSplit>>{};
    for (final item in store.all(_split, evenDeleted: true)) {
      if (item.fields case {'statement': final String statement, 'commodity': String()}) {
        _saved.add((item, statement));
        (splits[statement] ??= []).add(_splitFrom(item.fields));
      }
    }
    final held = {for (final ids in _readings.values) ...ids};
    for (final item in store.all('statement', evenDeleted: true)) {
      final Item(:id, :fields) = item;
      final file = fields['file'];
      if (file is! String) continue;
      _saved.add((item, id));
      final inOrder = (rows[id] ?? [])..sort((a, b) => a.$1.compareTo(b.$1));
      final statement = _statementFrom(fields, [
        for (final (_, _, row, _) in inOrder) row,
      ], splits[id] ?? const []);
      final from = HeldStatement(id, file, _names[file] ?? 'a file', statement);
      for (final (_, id, row, shown) in inOrder) {
        from.rows.add(
          HeldRow(
            id,
            row,
            from,
            savedAs: shown['entry'] as String,
            savedTrade: shown['trade'] as String?,
          ),
        );
      }
      (held.contains(id) ? statements : _gone).add(from);
    }
    for (final statements in _byFile(statements).values) {
      _countNew(statements);
    }
    for (final Item(:fields) in store.all('bank-balance')) {
      final StatedBalance(:day, :amount) = _balanceFrom(fields);
      typed[(fields['account'] as String, fields['currency'] as String, day)] = amount;
    }
  }

  /// Every statement of the files held.
  final statements = <HeldStatement>[];

  /// The balances that people gave. The newest counts.
  final typed = <(String accountId, String currency, Day), Decimal>{};

  /// The statements of files that were taken back, or that are now read in another way.
  final _gone = <HeldStatement>[];

  final List<Split> _said;

  /// Use it after adding files.
  late final splits = FileSplits(statements, _said, _notesOnUnits);

  late final _taken = () {
    for (final row in [...statements, ..._gone].expand((statement) => statement.rows)) {
      row.trade = splits.tradeOf(row.row, row.from);
    }
    return takeVersions(matchRows(statements, _gone));
  }();

  /// Each different row once, with the transaction it stands for. Use it after adding files.
  List<HeldRow> get rows => _taken.$1;

  /// The files that say different things about trades.
  List<Disagreement> get disagreements => _taken.$2;

  /// The statements in each file held, and the imports that brought it in.
  final _readings = <String, List<String>>{}, _imports = <String, List<String>>{};

  /// The problems of each file held that last, as `[code, line, message]`.
  final _problems = <String, List<Object?>>{};
  final _names = <String, String>{};
  final _everHeld = <String>{};

  /// The most copies of a row that any one file shows, by group.
  final _copies = <String, int>{};

  /// The files that [add] found to be read in another way, as they were and as they are now.
  final _readAgain = <(List<HeldRow>, List<HeldRow>)>[];

  /// Items as saved, with the file or statement they come and go with.
  final _saved = <(Item, String)>[];
  final _new = <Change>[];

  /// The names of the files that [add] took in.
  final added = <String>[];

  /// The problems in the files held that make what an account shows wrong.
  List<Problem> get problems => [
    for (final MapEntry(key: file, value: problems) in _problems.entries)
      for (final problem in problems)
        if (problem case [final String code, final int line, final String message])
          Problem(code, message, source: _names[file], line: line == 0 ? null : line, fileId: file),
  ];

  /// How many different notes the file has about units from before a share split that the format
  /// doesn't know.
  int _notesOnUnits(String fileId) => {
    for (final problem in _problems[fileId] ?? const [])
      if (problem case [StatementFile.oldUnits, _, final String message]) message,
  }.length;

  static bool _isDeleted(Item item) => item.fields['deleted'] == true;

  static Map<String, List<HeldStatement>> _byFile(List<HeldStatement> statements) {
    final files = <String, List<HeldStatement>>{};
    for (final statement in statements) {
      (files[statement.fileId] ??= []).add(statement);
    }
    return files;
  }

  /// How many rows of a file no other file has shown so far.
  int _countNew(List<HeldStatement> file) {
    final copies = <String, int>{};
    for (final row in file.expand((statement) => statement.rows)) {
      // As the files say it, because the splits in those that come next aren't known yet.
      final group = row.groupWith(row.row.trade);
      copies[group] = (copies[group] ?? 0) + 1;
    }
    var added = 0;
    copies.forEach((group, count) {
      final before = _copies[group] ?? 0;
      if (count > before) {
        added += count - before;
        _copies[group] = count;
      }
    });
    return added;
  }

  static List<Object?> _lastingIn(StatementFile file) => [
    for (final Problem(:code, :line, :message) in file.problems)
      if (StatementFile.lasting.contains(code)) [code, line ?? 0, message],
  ];

  bool _isHeldAs(String fileId, List<String> ids, List<Object?> problems) =>
      sameJson(_readings[fileId], ids) && sameJson(_problems[fileId], problems);

  /// Whether the file [fileId] is held and says just what [file] does, so that [add] would leave it.
  bool isReadAs(StatementFile file, {required String fileId}) => _isHeldAs(fileId, [
    for (final statement in file.statements) HeldStatement.read(fileId, file.name, statement).id,
  ], _lastingIn(file));

  /// How many rows of a file held couldn't be read.
  int unreadIn(String fileId) => (_problems[fileId] ?? const [])
      .where((problem) => problem is List && problem.first == StatementFile.unreadRow)
      .length;

  /// Adds a file and returns how many of its rows are new, and how many aren't. A file that is
  /// already held stays as it is, unless it is now read in another way.
  (int, int) add(StatementFile file, {required String fileId, required String importId}) {
    final read = [
      for (final statement in file.statements) HeldStatement.read(fileId, file.name, statement),
    ];
    final ids = [for (final statement in read) statement.id];
    final rows = [for (final statement in read) ...statement.rows];
    final problems = _lastingIn(file);
    if (_isHeldAs(fileId, ids, problems)) return (0, rows.length);

    added.add(file.name);
    final newRows = _countNew(read);
    final before = statements.where((statement) => statement.fileId == fileId).toList();
    if (before.isNotEmpty) {
      _readAgain.add(([for (final statement in before) ...statement.rows], rows));
      _gone.addAll(before);
    }
    statements
      ..removeWhere(before.contains)
      ..addAll(read);
    _new.addAll([
      Change('file', fileId, {
        'name': file.name,
        'format': file.format,
        'size': file.bytes.length,
        'password': ?file.password,
        'deleted': null,
      }),
      for (final id in _imports[fileId] ?? const <String>[])
        Change('evidence', id, const {'deleted': true}),
      Change('evidence', importId, {
        'file': fileId,
        'statements': ids,
        if (problems.isNotEmpty) 'problems': problems,
      }),
      for (final HeldStatement(:id, :accountId, :statement, :rows) in read) ...[
        Change('statement', id, {
          'file': fileId,
          'account': accountId,
          ..._statementFields(statement),
          'deleted': null,
        }),
        for (final split in statement.splits)
          Change(_split, IdMaker.of([_split, id, _splitFields(split)]), {
            'statement': id,
            ..._splitFields(split),
            'deleted': null,
          }),
        for (final (index, HeldRow(:id, :row, from: HeldStatement(id: statement)))
            in rows.indexed) ...[
          Change('record', id, {
            'statement': statement,
            'index': index,
            ...rowFields(row),
            'deleted': null,
          }),
          Change('evidence', id, {
            'record': id,
            'file': fileId,
            'place': {
              'line': row.line,
              'endLine': row.endLine,
              if (row.places.isNotEmpty) 'inPdf': [for (final place in row.places) place.toJson()],
            },
            'deleted': null,
          }),
        ],
      ],
    ]);
    _readings[fileId] = ids;
    _problems[fileId] = problems;
    _names[fileId] = file.name;
    _imports[fileId] = [importId];
    return (newRows, rows.length - newRows);
  }

  /// Adds a balance under an [id] of its own, so that a device that gives the same one and takes it
  /// back leaves this one alone.
  void addTyped(String id, String accountId, String currency, StatedBalance balance) {
    final key = (accountId, currency, balance.day);
    if (typed[key] == balance.amount) return;
    typed[key] = balance.amount;
    _new.add(
      Change('bank-balance', id, {
        'account': accountId,
        'currency': currency,
        ..._balanceFields(balance),
      }),
    );
  }

  /// Transactions that a row stood for before its file was read in another way, with the one it
  /// stands for now. Only where the amount and units are the same, and no file shows the old one.
  Map<String, String> get moved {
    final shown = {for (final row in rows) row.entryId}, now = <String, String>{};
    for (final (before, after) in _readAgain) {
      final byLine = {for (final held in after) held.row.line: held};
      for (final HeldRow(:savedAs, :row, :trade) in before) {
        final held = byLine[row.line];
        if (savedAs == null || held == null || shown.contains(savedAs)) continue;
        final other = held.trade;
        if ((row.amount, trade?.commodity, trade?.quantity) ==
            (held.row.amount, other?.commodity, other?.quantity)) {
          now[savedAs] = held.entryId;
        }
      }
    }
    return now;
  }

  /// What has to be saved for the items in the ledger to match the files held. Use it after
  /// [HeldRow.tradeId] is set.
  List<Change> get changes {
    // This finds which transaction each row stands for.
    rows;
    final held = {..._readings.keys, for (final ids in _readings.values) ...ids};
    return [
      ..._new,
      for (final statement in statements)
        for (final HeldRow(:id, :savedAs, :entryId, :savedTrade, :tradeId) in statement.rows)
          if (savedAs != entryId || savedTrade != tradeId)
            Change('evidence', id, {
              if (savedAs != entryId) 'entry': entryId,
              if (savedTrade != tradeId) 'trade': tradeId,
            }),
      for (final (item, owner) in _saved)
        if (held.contains(owner) == _isDeleted(item))
          Change(item.kind, item.id, {'deleted': _isDeleted(item) ? null : true}),
    ];
  }
}

/// The entry that a row of a file or a part of it stands for, by the fields of its `evidence`. Null if
/// that is about a whole file.
String? entryIn(Fields evidence) => (evidence['trade'] ?? evidence['entry']) as String?;

// ---------------------------------------------------------------------------
// Fields

const _plain = PlainAccounts();

Fields _statementFields(Statement statement) => {
  'bank': statement.account.bank,
  'number': statement.account.number,
  'ledgerAccount': statement.account.ledgerAccount,
  // Not if there is none, because the id of a statement is made from these.
  if (statement.account.label case final label when label.isNotEmpty) 'label': label,
  'currency': statement.currency,
  'first': ?statement.rows.firstOrNull?.day.iso,
  'last': ?statement.rows.lastOrNull?.day.iso,
  'proof': statement.proof.name,
  'missing': ?statement.missing?.toString(),
  if (statement.stated.isNotEmpty)
    'stated': [for (final balance in statement.stated) _balanceFields(balance)],
  'undated': ?statement.undated?.toString(),
  if (statement.holdings case final holdings?) 'holdings': _holdingsFields(holdings),
  // Also not if it's false.
  if (statement.isLoan) 'isLoan': true,
};

Fields _holdingsFields(StatedHoldings holdings) => {
  'day': holdings.day.iso,
  'isComplete': holdings.isComplete,
  'all': [
    for (final StatedHolding(:commodity, :units, :worth, :name, :cost, :ownCode) in holdings.all)
      {
        'commodity': commodity,
        'units': '$units',
        'worth': '$worth',
        'name': ?name,
        'cost': ?cost?.toString(),
        'ownCode': ?ownCode,
      },
  ],
};

StatedHoldings _holdingsFrom(Fields f) => StatedHoldings(Day.parse(f['day'] as String), [
  for (final holding in (f['all'] as List).cast<Fields>())
    StatedHolding(
      commodity: holding['commodity'] as String,
      units: Decimal.parse(holding['units'] as String),
      worth: Decimal.parse(holding['worth'] as String),
      name: holding['name'] as String?,
      cost: _decimal(holding['cost']),
      ownCode: holding['ownCode'] as String?,
    ),
], isComplete: f['isComplete'] as bool);

/// The bank account that the fields of a `statement` are about.
BankAccount bankAccountFrom(Fields f) => BankAccount(
  bank: f['bank'] as String,
  number: f['number'] as String,
  ledgerAccount: f['ledgerAccount'] as String,
  label: f['label'] as String? ?? '',
);

Fields _splitFields(StatedSplit stated) => {
  'commodity': stated.split.commodity,
  'day': stated.split.day.iso,
  'now': '${stated.split.now}',
  'before': '${stated.split.before}',
  if (stated.isInRows) 'isInRows': true,
};
StatedSplit _splitFrom(Fields f) =>
    StatedSplit(Split.fromFields(f, _plain), isInRows: f['isInRows'] == true);

Statement _statementFrom(Fields f, List<StatementRow> rows, List<StatedSplit> splits) => Statement(
  account: bankAccountFrom(f),
  currency: f['currency'] as String,
  rows: rows,
  stated: [
    for (final balance in (f['stated'] ?? const []) as List)
      _balanceFrom(balance as Map<String, Object?>),
  ],
  holdings: f['holdings'] == null ? null : _holdingsFrom(f['holdings'] as Fields),
  splits: splits,
  undated: _decimal(f['undated']),
  proof: Proof.values.byName(f['proof'] as String),
  missing: _decimal(f['missing']),
  isLoan: f['isLoan'] == true,
);

Fields _balanceFields(StatedBalance balance) => {
  'day': balance.day.iso,
  'amount': '${balance.amount}',
};

StatedBalance _balanceFrom(Fields f) =>
    StatedBalance(Day.parse(f['day'] as String), Decimal.parse(f['amount'] as String));

/// Everything the bank says about a row, without its place in the file.
Fields rowFields(StatementRow row) => {
  'day': row.day.iso,
  'purchased': ?row.purchased?.iso,
  'amount': ?row.amount?.toString(),
  'text': row.text,
  'reference': ?row.reference,
  'foreign': ?row.foreign?.toJson(_plain),
  if (row.isOwnMoney) 'isOwnMoney': true,
  if (row.trade case Trade(
    :final commodity,
    :final quantity,
    :final price,
    :final isPaidHere,
    :final givenBy,
    :final name,
    :final heldIn,
  ))
    'trade': {
      'commodity': commodity,
      'quantity': '$quantity',
      'price': ?price?.toString(),
      if (isPaidHere) 'isPaidHere': true,
      'givenBy': ?givenBy?.name,
      'name': ?name,
      'heldIn': ?heldIn,
    },
};

StatementRow _rowFrom(Fields f, (int, int) place) => StatementRow(
  line: place.$1,
  endLine: place.$2,
  day: Day.parse(f['day'] as String),
  purchased: f['purchased'] == null ? null : Day.parse(f['purchased'] as String),
  amount: _decimal(f['amount']),
  text: f['text'] as String,
  reference: f['reference'] as String?,
  foreign: f['foreign'] == null ? null : Value.fromJson(f['foreign'], _plain) as AmountValue,
  trade: f['trade'] == null ? null : _tradeFrom(f['trade'] as Map<String, Object?>),
  isOwnMoney: f['isOwnMoney'] == true,
);

Trade _tradeFrom(Fields f) => Trade(
  commodity: f['commodity'] as String,
  quantity: Decimal.parse(f['quantity'] as String),
  price: _decimal(f['price']),
  isPaidHere: f['isPaidHere'] == true,
  givenBy: GivenBy.values.asNameMap()[f['givenBy']],
  name: f['name'] as String?,
  heldIn: f['heldIn'] as String?,
);

Decimal? _decimal(Object? json) => json == null ? null : Decimal.parse(json as String);
