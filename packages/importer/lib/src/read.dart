import 'dart:math';
import 'dart:typed_data';

import 'package:ledger/statement.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_text/pdf_text.dart' show unknownLetter;

import 'check.dart';
import 'format.dart';
import 'holdings.dart';
import 'open.dart';
import 'pdf.dart';
import 'recognise.dart';
import 'rows.dart';
import 'scan_days.dart';
import 'values.dart';

/// Reads a bank's file with the one format in [formats] that fits it. [name] is what to call it,
/// which can start with folders.
///
/// A PDF that needs a password is tried with each of [passwords].
///
/// Throws [NotRecognised] if none or several fit, or if the file doesn't say which account or
/// currency it is about where the format expects it.
StatementFile readStatement(
  String name,
  Uint8List bytes,
  List<Format> formats, {
  Iterable<String> passwords = const [],
}) {
  final RowSource source;
  try {
    source = openFile(bytes, passwords: passwords);
  } on CantOpen catch (e) {
    throw NotRecognised(name, [e.reason], needsPassword: e.needsPassword);
  }
  return readRecognised(name, bytes, source, recognise(name, source, formats));
}

/// Reads [source], which is what is in [bytes], with the format that fits it. Can also throw
/// [NotRecognised].
StatementFile readRecognised(String name, Uint8List bytes, RowSource source, Recognised file) {
  final isScan = source is PdfSource && source.scans.isNotEmpty;
  final (whole, daysToCheck) = isScan ? withDaysBetween(file) : (file, const <Row>[]);
  final reader = _Reader(name, whole, isCut: source.isCut)..read();
  final statements = reader.statements();
  if (isScan) {
    reader
      ..reportDays(daysToCheck)
      ..reportScans(source.scans, statements);
  }
  return StatementFile(
    name: name,
    bytes: bytes,
    format: file.format.id,
    statements: statements,
    problems: _byLine(reader.problems),
    password: source is PdfSource ? source.password : null,
  );
}

/// Those without a line come first, in the order in which they were found.
List<Problem> _byLine(List<Problem> problems) {
  final sorted = problems.indexed.toList()
    ..sort((a, b) {
      final byLine = (a.$2.line ?? 0).compareTo(b.$2.line ?? 0);
      return byLine != 0 ? byLine : a.$1.compareTo(b.$1);
    });
  return [for (final (_, problem) in sorted) problem];
}

/// A row as it is being read. Lines below it can still add to it.
class _Draft {
  _Draft(this.row, this.text, this.account, this.currency) : money = row, isLeftOut = false;

  /// For a row that isn't read, so that the lines below it have one that they carry on.
  _Draft.leftOut(this.row) : money = row, text = [], account = '', currency = '', isLeftOut = true;
  final Row row;
  final bool isLeftOut;

  /// The line that has its amount and balance.
  Row money;

  /// The lines below it that carry it on.
  final below = <Row>[];
  final List<String> text;
  String account, currency;
  String? priceCurrency;
}

/// A row for which the bank gives no amount.
class _LeftOut {
  const _LeftOut(this.draft, this.at, this.said, this.trade, this.withAmount);
  final _Draft draft;

  /// How many rows of its account that do have one come before it.
  final int at;

  /// What the column says that also says which way the money went.
  final String said;
  final Trade? trade;
  final CheckedRow Function(Decimal amount) withAmount;
}

/// What the file says about one account in one currency.
class _Held {
  /// In the order of the file.
  final rows = <CheckedRow>[];

  /// The rows that are left out of [rows], until their amounts are worked out.
  final leftOut = <_LeftOut>[];

  /// Each balance that is from before the rows that follow it, with how many rows came first.
  final openings = <(Decimal, int)>[];

  /// The balance on a line of its own after the rows.
  Decimal? closing;

  /// Whether the file has nothing about it except [closing].
  bool isOnlyBalance = false;

  /// Whether [closing] is what is owed for a loan, and nothing says how it came to that.
  bool isLoan = false;

  /// The investments after the rows. Null if the file doesn't say.
  List<Holding>? holdings;
}

/// Why a line can't be read, as one plain sentence.
class _Unclear implements Exception {
  const _Unclear(this.message);
  final String message;
}

/// Codes of problems where nothing went wrong and nothing has to be done. A note of a format isn't one,
/// because it asks a person to check something.
const onlyToKnow = {
  'repeated-row',
  'not-needed',
  'not-read',
  'share-split',
  'amounts-worked-out',
  'read-from-scan',
  'paid-back',
};

const _belongsToProblem = 'This line belongs to the row above it, which couldn’t be read.';

const _noAmount = 'This line has no amount.';

class _Reader {
  _Reader(this.name, this.file, {required this.isCut}) : format = file.format {
    _account = switch (file.parts.firstOrNull) {
      final part? => _accountOf(part) ?? (format.ledgerAccount, ''),
      _ => (format.ledgerAccount, ''),
    };
  }
  final String name;
  final Recognised file;

  /// Whether the file doesn't end with a line break, so that its last line can be half of one.
  final bool isCut;
  final Format format;
  Columns get columns => format.columns;

  /// How many columns the header has.
  late final int _width = switch (_header) {
    final header? when format.match.moreColumns => header.cells.length,
    _ => columns.count,
  };

  Row? get _header => file.parts.firstOrNull?.header;

  final problems = <Problem>[];

  /// By where they belong in the ledger, number and currency.
  final _accounts = <(String, String, String), _Held>{};

  /// Whether every line was understood, so that the rows are all there.
  bool _complete = true;

  /// The rows about units that were moved without money.
  final _moved = <Row>[];

  /// What the lines above the table being read say. An account is where it belongs in the ledger, and
  /// its number.
  late (String, String) _account;

  /// The number that all of `[[accounts]]` share. Null if each has its own.
  late final String? _sharedNumber = switch (format.find.account) {
    final pattern? when format.accounts.isNotEmpty => _onlyNumber(pattern),
    _ => null,
  };

  /// The accounts that have a column of their own.
  late final _byColumn = [
    for (final kind in format.accounts)
      if (kind.column != null) kind,
  ];
  late String _currency = _fileCurrency();

  late final bool _isPdf = format.pdfEnd != null;

  /// Whether it says what all of an account was worth, which proves its rows.
  late final bool _hasWorth = format.accounts.any((kind) => kind.worth != null);

  /// Whether amounts that the bank leaves out can be worked out. A fee would need its amount first.
  late final bool _worksOut = _hasWorth && columns.amount.isNotEmpty && format.fee == null;

  /// Whether it only says what one account holds.
  late final bool _onlyHoldings = columns.count == 0;

  /// The day of the balance, from a line outside the tables.
  late final Day? _balanceDay = switch (format.find.balanceDay) {
    final pattern? when _isPdf => _onlyDay(pattern),
    final pattern? => format.read.balanceDay.parse(_find(pattern, file.outside) ?? ''),
    _ => null,
  };

  /// The day that [pattern] finds in a PDF. Several statements can have been put together in one, and
  /// the day of the first would give rows of the others the wrong year.
  Day? _onlyDay(RegExp pattern) {
    final days = {
      for (final row in file.outside)
        if (_find(pattern, [row]) case final found?) ?format.read.balanceDay.parse(found),
    };
    if (days.length > 1) {
      throw NotRecognised(name, [
        'This PDF has more than one statement in it, such as those of ${days.first.iso} and '
            '${days.last.iso}.',
        'Save each one as a PDF of its own.',
      ]);
    }
    return days.firstOrNull;
  }

  String _onlyNumber(RegExp pattern) {
    final elsewhere = file.parts.expand((part) => part.elsewhere);
    final numbers = {
      for (final row in file.outside.followedBy(elsewhere))
        if (_find(pattern, [row]) case final found?) _plainNumber(found),
    };
    if (numbers.length > 1) {
      throw NotRecognised(name, [
        if (_isPdf) ...[
          'This PDF has the statements of more than one account number in it.',
          'Save each one as a PDF of its own.',
        ] else ...[
          'This file has rows of more than one account, and doesn’t say which row is about which.',
          'Download a file for each account.',
        ],
      ]);
    }
    return numbers.firstOrNull ?? _notFound('account number');
  }

  void read() {
    if (!format.read.day.hasYear && _balanceDay == null) {
      throw NotRecognised(name, [
        'This file fits format ${format.id}, but the day that says which year it is about isn’t '
            'where the format looks for it.',
      ]);
    }
    for (final page in file.pictures) {
      _report('page-without-text', 'Page $page is only a picture, so nothing on it was read.');
    }
    if (_missingPage() case (final page, final of)?) {
      _report(
        'page-missing',
        'By the numbers on its pages, this PDF should have $of, and page $page isn’t here. Rows '
            'could be missing, so download it again.',
      );
    }
    Set<Row> thatFit(List<RegExp> patterns) => {
      if (patterns.isNotEmpty)
        for (final row in file.outside)
          if (patterns.any((p) => p.hasMatch(row.joined(format.read.separator)))) row,
    };
    final notRead = thatFit(format.pdfNotRead), known = {...notRead, ...thatFit(format.pdfSkip)};
    if (notRead.isNotEmpty) {
      _report(
        'not-read',
        'This also has something the app can’t read yet, so it isn’t in the ledger: '
            '${notRead.map((row) => '“${row.cells.map(singleSpaced).join(' ')}”').join(', ')}.',
      );
    }
    for (final row in file.outside.where(
      (row) =>
          // Without a table for them, the format isn't about rows.
          !_onlyHoldings && !known.contains(row) && _looksLikeRow(row, inColumns: !_isPdf),
    )) {
      _understood(
        row,
        () => throw _Unclear(
          _isPdf
              ? 'This looks like a row, but it isn’t in a table.'
              : 'This row is above the header.',
        ),
      );
    }
    final last = file.table.where((row) => !row.isBlank).lastOrNull;
    final rows = {
      for (final row in file.table)
        if (_dayIn(row) != null) row,
    };
    final usual = _usualCells(rows);
    _Draft? open;
    // Whether the row that a line would carry on is one that couldn't be read.
    var afterProblem = false;

    void close() {
      final draft = open;
      open = null;
      if (draft == null || draft.isLeftOut) return;
      _understoodAll(draft, () => _finish(draft));
    }

    void readRow(Row row) {
      final line = _line(row);
      final aboutOldUnits = [for (final p in format.rows.oldUnits) ?p.firstMatch(line)];
      if (_splitIn(row) case (final last, final split)?) {
        final old = rows.where((row) => _isUntil(last, row)).length;
        if (old > 0) {
          _report(
            'share-split',
            '${old == 1 ? 'One trade here is' : '$old trades here are'} from before a share split '
                'that gave ${split.now} for ${split.before}. The ledger has the units as they were '
                'then, and the split as an entry of its own.',
            row,
          );
        }
      } else if (aboutOldUnits.isNotEmpty && _hasOldUnits(rows, aboutOldUnits)) {
        // Banks that don't quote a sentence have it split at its commas.
        final said = row.cells.where((c) => c.isNotEmpty).map(singleSpaced).join(', ');
        _report(
          StatementFile.oldUnits,
          'Some units here are from before a share split that isn’t known, so the units the account '
          'shows are wrong until you add that split. The bank says: “$said”',
          row,
        );
      }
      final isSkipped = format.rows.skip.any((p) => p.hasMatch(line));
      // The day and the balance alone say nothing that the row before didn't.
      if (isSkipped && _looksLikeRow(row) && _moves.any((c) => _parse(row[c]) != null)) {
        _report(
          'row-skipped',
          'The format leaves this line out, although it has a day and an amount.',
          row,
        );
      }
      final isPending = format.rows.pending.any((p) => p.hasMatch(line));
      if (isPending) {
        _report(
          'pending-row',
          'The bank hasn’t posted this yet, so it was left out. A later download will have it.',
          row,
        );
      }
      // A page of a PDF can end in the middle of a row, and what is left out is then between its
      // lines.
      if (isSkipped && _isPdf) {
        _checkSameAccount(row);
        return;
      }
      if (aboutOldUnits.isNotEmpty || isSkipped || isPending || isHeader(row, format.match)) {
        close();
        afterProblem = false;
        return;
      }
      if ((format.rows.openingBalance?.hasMatch(line) ?? false) &&
          !(format.rows.balancesLookAlike && _current.openings.isNotEmpty)) {
        close();
        afterProblem = !_understood(row, () => _readOpening(row));
        return;
      }
      if (format.rows.closingBalance?.hasMatch(line) ?? false) {
        close();
        afterProblem = !_understood(row, () => _readClosing(row));
        return;
      }
      if (format.continued != null && isBlank(row[columns.day])) {
        _understood(row, () => _carryOn(open, row, afterProblem: afterProblem));
        return;
      }
      close();
      if (!rows.contains(row)) _checkSameAccount(row);
      if (format.trades case Trades(:final moved, :final action) when moved.contains(row[action])) {
        _moved.add(row);
        if (!_hasMoneyToo(row)) {
          afterProblem = false;
          open = _Draft.leftOut(row);
          return;
        }
      }
      afterProblem = !_understood(row, () {
        if (isCut && identical(row, last) && _isShort(row, rows)) {
          throw const _Unclear('The file ends in the middle of this line, so download it again.');
        }
        open = _start(row, usual);
      });
    }

    var isKnown = true;
    for (final part in file.parts) {
      // A table that names no account carries on the one before it, even in the middle of a row.
      final account = part == file.parts.first ? null : _accountOf(part);
      final isOther = account != null && account != _account;
      final currency = part == file.parts.first ? null : _currencyOf(part, needed: isOther);
      final isNewCurrency = currency != null && currency != _currency;
      // A bank can name an account once, above its tables in several currencies. But where not every
      // kind of account has a number there, one in another currency can be of a kind nobody listed.
      if (account == null && isNewCurrency && format.accounts.any((kind) => !kind.hasNumber)) {
        isKnown = false;
      } else if (isOther || isNewCurrency) {
        close();
        afterProblem = false;
        _account = account ?? _account;
        _currency = currency ?? _currency;
      }
      // One that names the account but not which of its currencies has to carry on a table too.
      final namesAll = account != null && (currency != null || format.find.currency == null);
      isKnown =
          namesAll ||
          isKnown && (account == null ? !_isOfAnotherAccount(part) : _current.closing == null);
      if (!isKnown) {
        close();
        _report(
          'account-not-found',
          'Format ${format.id} can’t find which account this table is about, so its rows were left '
              'out.',
          part.header,
        );
        continue;
      }
      part.table.where((row) => !row.isBlank).forEach(readRow);
      if (!part.hasEnd) {
        _report(
          'table-end-not-found',
          'The table on this page doesn’t end where format ${format.id} expects it, so what is '
              'below it may have been added to its last row.',
          part.header,
        );
      }
    }
    close();
    _reportMoved();
    if (_hasWorth) {
      _readWorth();
    } else if (format.holdings != null) {
      _readHoldings();
    }
    _readBalances();
  }

  /// Reads the lines that say what is in an account of which the file has no table, or one without
  /// its balance at the end.
  void _readBalances() {
    for (final row in file.outside) {
      for (final BalanceLine(:ledgerAccount, :line, currency: always, :isLoan) in format.balances) {
        final match = line.firstMatch(row.joined(format.read.separator));
        if (match == null) continue;
        _understood(row, () {
          final currency = always ?? _named(match[2]!), amount = _number(match[match.groupCount]!);
          if (amount == null || !isCurrency(currency)) {
            throw const _Unclear('This line should say how much is in an account.');
          }
          final held = _accounts.putIfAbsent(
            (ledgerAccount, _plainNumber(match[1]!), currency),
            () => _Held()
              ..isOnlyBalance = true
              ..isLoan = isLoan,
          );
          held.closing ??= isLoan ? -amount : _signed(amount);
        });
      }
    }
    for (final BalanceLine(:ledgerAccount, :currency, :total) in format.balances) {
      if (total != null) _checkTotal(total, ledgerAccount, currency!);
    }
  }

  /// Tells of accounts that no line was read for, because the bank's [total] has them too.
  void _checkTotal(RegExp total, String ledgerAccount, String currency) {
    for (final row in file.outside) {
      final match = total.firstMatch(row.joined(format.read.separator));
      if (match == null) continue;
      final read = _accounts.entries
          .where((of) => of.key.$1 == ledgerAccount && of.key.$3 == currency)
          .fold(Decimal.zero, (sum, of) => sum + (of.value.closing ?? Decimal.zero));
      if (_parse(match[1]!)?.abs() == read.abs()) continue;
      _report(
        'not-read',
        'This total has something in it that the app can’t read yet. Only ${read.abs()} $currency of it '
            'is in the ledger.',
        row,
      );
    }
  }

  /// Units can go from one part of an account to another on the same day, and then nothing changes.
  void _leaveOutThereAndBack({required int name, required int units}) {
    for (final gone in [..._moved]) {
      final number = _parse(gone[units]);
      if (number == null || !number.isNegative || _hasMoneyToo(gone)) continue;
      final back = _moved.where(
        (row) =>
            row[columns.day] == gone[columns.day] &&
            row[name] == gone[name] &&
            _parse(row[units]) == -number &&
            !_hasMoneyToo(row),
      );
      if (back.firstOrNull case final row?) {
        _moved
          ..remove(row)
          ..remove(gone);
      }
    }
  }

  void _reportMoved() {
    if (_moved.isEmpty) return;
    final Trades(:name, :units) = format.trades!;
    if (name != null) _leaveOutThereAndBack(name: name, units: units);
    if (_moved.isEmpty) return;
    final names = {
      if (name != null)
        for (final row in _moved) singleSpaced(row[name]),
    };
    _report(
      'units-moved',
      '${_moved.length == 1 ? 'One row is' : '${_moved.length} rows are'} about units that came or '
          'went without money, such as in a rights issue or a merger, so '
          '${_moved.length == 1 ? 'it was' : 'they were'} left out. Check how many units there are '
          'now, and add what is missing yourself.'
          '${_moved.any(_hasMoneyToo) ? ' Money that came with them is in the ledger.' : ''}'
          '${names.isEmpty ? '' : ' This is about ${names.take(5).join(', ')}'
                    '${names.length > 5 ? ' and more' : ''}.'}',
      _moved.first,
    );
  }

  /// The investments in the table [part], and in [more] that carry it on. Null if it doesn't say which
  /// account it is about.
  ((String, String) account, List<Holding>)? _holdingsIn(Part part, {List<Part> more = const []}) {
    final account = _accountOf(part);
    if (account == null) {
      _complete = false;
      _report(
        'account-not-found',
        'Format ${format.id} can’t find which account this table is about, so it was left out.',
        part.header,
      );
      return null;
    }
    return (
      account,
      readHoldings(
        part.table.followedBy(more.expand((part) => part.table)),
        format.holdings!,
        bank: format.bank,
        parse: _parse,
        unclear: (row, why) => _understood(row, () => throw _Unclear(why)),
      ),
    );
  }

  /// Reads what each account holds, if the rows aren't checked with it.
  void _readHoldings() {
    final Holdings(:lines, :total, :totalCost) = format.holdings!;
    final parts = <Object, List<Part>>{}, all = <Holding>[];
    for (final part in file.holdings) {
      // A page can end between the lines of one investment.
      (parts[lines > 1 ? _accountOf(part) ?? part : part] ??= []).add(part);
    }
    for (final [part, ...more] in parts.values) {
      if (_holdingsIn(part, more: more) case ((final ledger, final number), final holdings)) {
        final currency = _onlyHoldings ? _currency : _currencyOf(part, needed: true) ?? _currency;
        ((_accounts[(ledger, number, currency)] ??= _Held()).holdings ??= []).addAll(holdings);
        all.addAll(holdings);
      }
    }
    Decimal sum(Decimal Function(Holding) of) =>
        all.fold(Decimal.zero, (sum, holding) => sum + of(holding));
    if (total != null) {
      _checkSum(total, sum((one) => one.closing), 'worth', isNeeded: file.holdings.isNotEmpty);
    }
    if (totalCost != null) {
      _checkSum(totalCost, sum((one) => one.cost!), 'that cost', isNeeded: all.isNotEmpty);
    }
  }

  /// Checks what all investments come to with the lines that [pattern] fits. Not every statement with
  /// rows is about an account that has some, and then such a line isn't needed.
  void _checkSum(RegExp pattern, Decimal sum, String what, {required bool isNeeded}) {
    final said = [
      for (final row in file.outside)
        if (pattern.firstMatch(row.joined(format.read.separator))?[1] case final text?)
          _parse(text),
    ];
    if (said.isEmpty && !isNeeded) return;
    if (said.isEmpty || said.contains(null)) {
      _complete = false;
      return _report(
        'balance-not-found',
        'Format ${format.id} can’t find what all investments come to, so some could be missing.',
      );
    }
    final total = said.nonNulls.fold(Decimal.zero, (all, some) => all + some);
    // Each of them is rounded, and so is the total.
    final count = file.holdings.fold(0, (all, part) => all + part.table.length) + said.length;
    if ((total - sum).abs() * Decimal.parse('200') > Decimal.parse('$count')) {
      _complete = false;
      _report(
        'balance-not-found',
        'By its own total, this has investments $what $total, but those that could be read come to '
            '$sum.',
      );
    }
  }

  /// Works out the money in each account from what all of it is worth, less what its investments are.
  /// Checks the trades with what the bank says about each investment.
  void _readWorth() {
    final byAccount = <(String, String), List<Holding>>{};
    final currencies = <(String, String), Set<String>>{};
    final income = <(String, String), Decimal>{};
    for (final part in file.holdings) {
      final (account, found) = _holdingsIn(part) ?? (null, const <Holding>[]);
      if (account == null) continue;
      (byAccount[account] ??= []).addAll(found);
      if (found.isNotEmpty) (currencies[account] ??= {}).add(_currencyOf(part, needed: true) ?? '');
      if (incomeIn(part, format.holdings!, parse: _parse) case final paid?) {
        income[account] = paid + (income[account] ?? Decimal.zero);
      }
    }
    final outside = file.outside.toList(), worth = <(String, String, String), (Decimal, Decimal)>{};
    for (final (i, row) in outside.indexed) {
      for (final kind in format.accounts) {
        final match = kind.worth?.firstMatch(row.joined(format.read.separator));
        if (match == null) continue;
        _understood(row, () {
          final before = _number(match[1]!), after = _number(match[2]!);
          final near = outside.take(i).toList().reversed;
          final currency = format.currency ?? _named(_find(format.find.currency!, near) ?? '');
          if (before == null || after == null || !isCurrency(currency)) {
            throw const _Unclear(
              'This line should say what the account was worth, before and after.',
            );
          }
          // The bank can have several of one kind.
          final (a, b) = worth[(kind.ledgerAccount, _numberOf(kind), currency)] ??= (
            Decimal.zero,
            Decimal.zero,
          );
          worth[(kind.ledgerAccount, _numberOf(kind), currency)] = (a + before, b + after);
        });
      }
    }
    void isMissing(String ledger, String what) {
      _complete = false;
      _report(
        'balance-not-found',
        'Format ${format.id} can’t find $what of $ledger, so what this says about it can’t be checked.',
      );
    }

    final withWorth = {for (final (ledger, number, _) in worth.keys) (ledger, number)};
    for (final account in byAccount.keys.where((account) => !withWorth.contains(account))) {
      isMissing(account.$1, 'the value');
    }
    for (final MapEntry(key: (ledger, number, currency), value: (before, after)) in worth.entries) {
      final holdings = byAccount[(ledger, number)] ?? const <Holding>[];
      if (format.holdings != null &&
          !byAccount.containsKey((ledger, number)) &&
          !(before.isZero && after.isZero)) {
        isMissing(ledger, 'the investments');
      }
      final held = _accounts[(ledger, number, currency)] ??= _Held();
      if (currencies[(ledger, number)]?.any((other) => other != currency) ?? false) {
        _report(
          'other-currency',
          'What $ledger is worth is in $currency, but not all its investments are, so its money '
              'can’t be checked.',
        );
        continue;
      }
      Decimal sum(Decimal Function(Holding) of) =>
          holdings.fold(Decimal.zero, (all, holding) => all + of(holding));
      final opening = before - sum((holding) => holding.opening);
      final closing = after - sum((holding) => holding.closing);
      held.openings.add((opening, 0));
      held.closing = closing;
      held.holdings = byAccount[(ledger, number)];
      if (held.leftOut.isNotEmpty) {
        final amounts = _amountsLeftOut(
          ledger,
          held.leftOut,
          holdings,
          income: income[(ledger, number)],
          places: max(before.scale, after.scale),
        );
        _fillIn(held, amounts, opening, closing);
      }
      final rows = [
        for (final checked in held.rows) ...checked.parts ?? [checked.row],
      ];
      for (final sentence in tradesMissing(holdings, rows, currency)) {
        _report('trades-differ', '$ledger: $sentence');
      }
    }
    _accounts.values.forEach(_leaveOut);
  }

  /// What each of [rows] came to, by what else the file says. Null if that doesn't say it for all.
  List<Decimal>? _amountsLeftOut(
    String ledgerAccount,
    List<_LeftOut> rows,
    List<Holding> holdings, {
    required Decimal? income,
    required int places,
  }) {
    final sums = {
      for (final kind in format.accounts)
        if (kind.ledgerAccount == ledgerAccount) ...kind.sums,
    };
    Decimal? add(Iterable<Decimal?> amounts) => amounts.isEmpty || amounts.contains(null)
        ? null
        : amounts.nonNulls.fold(Decimal.zero, (all, amount) => all! + amount);
    List<Decimal>? amountsOf(List<_LeftOut> rows) {
      final _LeftOut(:said, :trade) = rows.first;
      if (trade != null) {
        final Trade(:commodity, :quantity) = trade;
        return tradeAmounts(
          [for (final row in rows) row.trade!],
          sum: add([
            for (final holding in holdings.where((holding) => holding.commodity == commodity))
              quantity.isNegative ? holding.left : holding.arrived,
          ]),
          places: places,
        );
      }
      if (format.holdings?.incomeRows.contains(said) ?? false) {
        final paid = [
          for (final holding in holdings)
            if (!holding.income.isZero) holding.income,
        ];
        final rest = (income ?? Decimal.zero) - (add(paid) ?? Decimal.zero);
        return [...paid, if (rest > Decimal.zero) rest];
      }
      final sum = add([
        if (sums[said] case final pattern?)
          for (final row in file.outside)
            if (pattern.firstMatch(row.joined(format.read.separator))?[1] case final cell?)
              isBlank(cell) ? Decimal.zero : _parse(cell),
      ]);
      return sum == null ? null : [sum.abs()];
    }

    final alike = <Object, List<_LeftOut>>{};
    for (final row in rows) {
      final trade = row.trade;
      (alike[trade == null ? row.said : (trade.commodity, trade.quantity.isNegative)] ??= []).add(
        row,
      );
    }
    final amounts = <_LeftOut, Decimal>{};
    for (final rows in alike.values) {
      final found = amountsOf(rows);
      if (found?.length != rows.length) return null;
      for (final (i, row) in rows.indexed) {
        final isOut = switch (row.trade) {
          final trade? => !trade.quantity.isNegative,
          _ => format.direction!.moneyOut.contains(row.said),
        };
        amounts[row] = isOut ? -found![i] : found![i];
      }
    }
    return [for (final row in rows) amounts[row]!];
  }

  /// Puts the rows that [held] is without back into it with their [amounts], if those lead from its
  /// [opening] balance to the [closing] one. Nothing else proves them.
  void _fillIn(_Held held, List<Decimal>? amounts, Decimal opening, Decimal closing) {
    final sum = [
      for (final checked in held.rows) checked.row.amount ?? Decimal.zero,
      ...?amounts,
    ].fold(opening, (all, amount) => all + amount);
    if (amounts == null || sum != closing) return _leaveOut(held);
    final rows = held.leftOut;
    for (final (i, row) in rows.indexed.toList().reversed) {
      held.rows.insert(row.at, row.withAmount(amounts[i]));
    }
    final paid = rows.where((row) => format.holdings?.incomeRows.contains(row.said) ?? false);
    final days = {for (final row in paid) _dayIn(row.draft.row)};
    _report(
      'amounts-worked-out',
      'The bank doesn’t print the ${rows.length == 1 ? 'amount of 1 row' : 'amounts of ${rows.length} rows'} '
          'here, so ${rows.length == 1 ? 'it was' : 'they were'} worked out from the rest of the '
          'statement. That leads to the balance it gives.'
          '${days.length > 1 ? ' It doesn’t say which investment paid on which day, so those '
                    'amounts may have to be swapped.' : ''}',
    );
    rows.clear();
  }

  /// Reports the rows of [held] whose amounts couldn't be worked out.
  void _leaveOut(_Held held) {
    for (final row in held.leftOut) {
      _understoodAll(row.draft, () => throw const _Unclear(_noAmount));
    }
    held.leftOut.clear();
  }

  /// What [held] had in investments at the end of the day that the file is about.
  StatedHoldings? _statedHoldings(_Held held) {
    final day = _balanceDay, found = held.holdings;
    if (found == null) return null;
    if (day == null) {
      _report(
        'balance-not-found',
        'The day on which the account held these investments isn’t where format ${format.id} looks '
            'for it, so they were left out.',
      );
      return null;
    }
    // One can be in several tables.
    final all = <String, StatedHolding>{};
    for (final Holding(:commodity, :units, :closing, :name, :cost, :ownCode) in found) {
      final other = all[commodity];
      all[commodity] = StatedHolding(
        commodity: commodity,
        units: units + (other?.units ?? Decimal.zero),
        worth: closing + (other?.worth ?? Decimal.zero),
        name: name.isEmpty ? other?.name : name,
        cost: cost == null ? null : cost + (other?.cost ?? Decimal.zero),
        ownCode: ownCode,
      );
    }
    return StatedHoldings(day, [...all.values], isComplete: _complete);
  }

  /// The first page that isn't there, and how many there should be. A page can have no number, and one
  /// that is only a picture has none that can be read.
  (int, int)? _missingPage() {
    final pattern = format.pdfPage;
    if (pattern == null || file.pictures.isNotEmpty) return null;
    final pages = <int>{};
    var of = 0;
    for (final row in file.outside) {
      final match = pattern.firstMatch(row.joined(format.read.separator));
      if (match == null) continue;
      pages.add(int.tryParse(match[1] ?? '') ?? 0);
      of = max(of, int.tryParse(match[2] ?? '') ?? 0);
    }
    var page = 1;
    while (pages.contains(page)) {
      page++;
    }
    return page > of ? null : (page, of);
  }

  /// Whether one of [rows] can be in units from before a share split, by what the bank [said] below
  /// them. It can say the same in every download, with the last day that had such units.
  bool _hasOldUnits(Set<Row> rows, List<RegExpMatch> said) {
    final last = _lastDayIn(said);
    return last == null || rows.any((row) => _isUntil(last, row));
  }

  Day? _lastDayIn(List<RegExpMatch> said) => [
    for (final match in said)
      if (match.groupCount > 0) ?format.read.oldUnitsDay.parse(match[1] ?? ''),
  ].firstOrNull;

  /// Whether [row] isn't later than [last]. A row whose day can't be read could be.
  bool _isUntil(Day last, Row row) {
    final day = format.read.day.parse(row[columns.day], near: _balanceDay);
    return day == null || day.compareTo(last) <= 0;
  }

  /// The share split that [row] tells of, with the last day in units from before it. Null if the
  /// format doesn't know that split, or if the day isn't clear.
  (Day, ShareSplit)? _splitIn(Row row) {
    final known = format.shareSplits.where((split) => split.last == null);
    if (known.isEmpty) return null;
    final line = _line(row);
    final last = _lastDayIn([for (final p in format.rows.oldUnits) ?p.firstMatch(line)]);
    final split = known.where((split) => split.said.hasMatch(line)).firstOrNull;
    return last == null || split == null ? null : (last, split);
  }

  /// Each split that the file tells of. It can do so more than once.
  late final Map<ShareSplit, Day> _splits = {
    for (final row in file.table)
      if (_splitIn(row) case (final last, final split)?) split: last,
  };

  /// The splits that say something about [rows], for each investment in them.
  List<StatedSplit> _statedSplits(List<CheckedRow> rows) {
    if (format.shareSplits.isEmpty) return const [];
    // The first day of each.
    final first = <String, Day>{};
    for (final CheckedRow(row: StatementRow(:day, :trade)) in rows) {
      if (trade == null) continue;
      final known = first[trade.commodity];
      if (known == null || day.compareTo(known) < 0) first[trade.commodity] = day;
    }
    return [
      for (final split in format.shareSplits)
        if (split.last ?? _splits[split] case final last?)
          for (final MapEntry(key: commodity, value: day) in first.entries)
            if (day.compareTo(last) <= 0 && (split.last == null || split.said.hasMatch(commodity)))
              StatedSplit(
                Split(commodity, last.addDays(1), now: split.now, before: split.before),
                isInRows: split.last != null,
              ),
    ];
  }

  /// Whether [part], which names no account, can't carry on the table before it, because that one had
  /// its last balance or this one has a first balance of its own.
  bool _isOfAnotherAccount(Part part) {
    final Rows(:openingBalance, :closingBalance, :balancesLookAlike) = format.rows;
    if (part == file.parts.first || closingBalance == null) return false;
    final held = _current;
    return held.closing != null ||
        held.openings.isNotEmpty &&
            openingBalance != null &&
            !balancesLookAlike &&
            part.table.any((row) => openingBalance.hasMatch(_line(row)));
  }

  /// [row] as the patterns in `[rows]` see it.
  String _line(Row row) => singleSpaced(row.joined(format.read.separator));

  /// Tells of [rows] that have a day that isn't clear in the scan, but were read.
  void reportDays(List<Row> rows) {
    for (final row in rows) {
      if (_dayIn(row) case final day?) {
        _report(
          'check-day',
          'The day of this row isn’t clear in the scan. It was most likely ${day.iso}, so check that '
              'with the page.',
          row,
        );
      }
    }
  }

  /// Letters in a scan can be taken for others. Where the bank's balances agree, none that matters was.
  void reportScans(List<int> pages, List<Statement> statements) {
    final areProven = statements.every((statement) => statement.proof == Proof.addsUp);
    final what = pages.length == 1
        ? 'Page ${pages.single} is a scan'
        : '${pages.length} pages are scans';
    areProven
        ? _report(
            'read-from-scan',
            '$what. The amounts read from it add up to the bank’s balances.',
          )
        : _report(
            'check-scan',
            '$what, and the amounts read from it couldn’t all be checked against the bank’s balances. '
                'Compare them with the page.',
          );
  }

  void _report(String code, String message, [Row? row]) {
    // A line of a PDF has no number that a person could look for.
    final inPdf = row != null && row.places.isNotEmpty;
    final said = inPdf ? singleSpaced(row.places.map((place) => place.text).join(' ')) : '';
    problems.add(
      Problem(
        code,
        inPdf ? 'On page ${row.places.first.page}, “$said”: $message' : message,
        source: name,
        line: inPdf ? null : row?.line,
      ),
    );
  }

  /// Runs [step], and reports [row] if it can't be understood.
  bool _understood(Row row, void Function() step) {
    try {
      step();
      return true;
    } on _Unclear catch (e) {
      _complete = false;
      _report(StatementFile.unreadRow, e.message, row);
      return false;
    }
  }

  /// The same for [draft], whose lines below can't be read either then.
  void _understoodAll(_Draft draft, void Function() step) {
    if (_understood(draft.row, step)) return;
    for (final row in draft.below) {
      _understood(row, () => throw const _Unclear(_belongsToProblem));
    }
  }

  /// Columns that have money, or units.
  late final List<int> _numbers = [..._moves, ?columns.balance];

  /// Those of [_numbers] that change what the account holds.
  late final List<int> _moves = [
    ...columns.amount,
    ?columns.moneyIn,
    ?columns.moneyOut,
    ?format.trades?.units,
  ];

  Day? _dayIn(Row row) => format.read.day.parse(row[columns.day], near: anyDay);

  /// Without [inColumns], the cells of [row] aren't those of the table.
  bool _looksLikeRow(Row row, {bool inColumns = true}) =>
      _dayIn(row) != null &&
      // The money of a row can be on a line below it.
      (!inColumns && (format.continued?.amount ?? false) ||
          (inColumns ? _numbers.map((c) => row[c]) : row.cells).any(
            (cell) => _parse(cell) != null,
          ));

  /// How many cells a row normally has. Some banks end every row with a separator, but not the
  /// header.
  int _usualCells(Set<Row> rows) {
    final header = _header?.cells.length ?? columns.count;
    if (rows.length < 2) return header;
    final counts = <int, int>{};
    for (final row in rows) {
      counts[row.cells.length] = (counts[row.cells.length] ?? 0) + 1;
    }
    final most = counts.entries.reduce(
      (a, b) => b.value > a.value || b.value == a.value && b.key < a.key ? b : a,
    );
    return max(header, most.key);
  }

  /// Whether [row] has fewer cells than any other, or than the header if there is no other.
  bool _isShort(Row row, Set<Row> rows) {
    final others = [
      for (final other in rows)
        if (!identical(other, row)) other.cells.length,
    ];
    return others.isEmpty
        ? row.cells.length < _width
        : others.every((count) => row.cells.length < count);
  }

  /// One file can have several accounts below each other, each with a header.
  void _checkSameAccount(Row row) {
    final account = switch (format.find.account) {
      final pattern? => _find(pattern, [row]),
      _ => null,
    };
    final currency = switch (format.find.currency) {
      final pattern? => _find(pattern, [row]),
      _ => null,
    };
    if ((account == null || _plainNumber(account) == (_sharedNumber ?? _account.$2)) &&
        (currency == null || _named(currency) == _currency)) {
      return;
    }
    throw NotRecognised(name, [
      if (_isPdf)
        '${row.where} starts another account, but the table above it hasn’t ended where format '
            '${format.id} expects it.'
      else ...[
        '${row.where} starts another account, but only files about one account can be read.',
        'Save each account as a file of its own.',
      ],
    ]);
  }

  _Held _heldBy(String number, String currency) =>
      _accounts[(_account.$1, number, currency)] ??= _Held();

  /// The account that [kind] is, with the number that the file gives for all of them.
  _Held _heldIn(AccountKind kind) =>
      _accounts[(kind.ledgerAccount, _numberOf(kind), _currency)] ??= _Held();

  /// Two accounts of a bank can't have the same number, so the kind is part of a shared one.
  String _numberOf(AccountKind kind) => _sharedNumber == null ? '' : '${kind.name}$_sharedNumber';

  /// What the table being read is about. If it's about several accounts, all are read together, so
  /// the first can stand for them.
  _Held get _current =>
      _byColumn.isEmpty ? _heldBy(_account.$2, _currency) : _heldIn(_byColumn.first);

  /// Each account that a line with a balance is about, with that balance.
  Iterable<(_Held, Decimal?)> _balancesIn(Row row) => _byColumn.isEmpty
      ? [(_current, _balanceIn(row))]
      : [for (final kind in _byColumn) (_heldIn(kind), _number(row[kind.column!]))];

  void _readOpening(Row row) {
    for (final (held, amount) in _balancesIn(row)) {
      _open(held, amount);
    }
  }

  void _open(_Held held, Decimal? amount) {
    if (amount == null) throw const _Unclear('This line should have the opening balance.');
    // The balance after the rows is that of one statement.
    final hasClosing = format.find.balance != null || format.rows.closingBalance != null;
    if (held.openings.isNotEmpty && hasClosing) {
      // A table that goes on on the next page can start with what the account held so far.
      final soFar = held.rows.fold(
        held.openings.single.$1,
        (sum, checked) => sum + (checked.row.amount ?? Decimal.zero),
      );
      if (_isPdf && amount == soFar) return;
      throw _Unclear(
        _isPdf
            ? 'The rows of this account so far lead to $soFar, so some could be missing before this line.'
            : 'This is a second opening balance.',
      );
    }
    held.openings.add((amount, held.rows.length));
  }

  void _readClosing(Row row) {
    for (final (held, amount) in _balancesIn(row)) {
      if (amount == null) throw const _Unclear('This line should have the closing balance.');
      if (held.closing != null) throw const _Unclear('This is a second closing balance.');
      held.closing = amount;
    }
  }

  /// What a line in the table says the account held.
  Decimal? _balanceIn(Row row) {
    if (columns.balance case final c?) {
      final balance = _number(row[c]);
      return balance == null ? null : _signed(balance);
    }
    final amount = columns.amount.map((c) => _number(row[c])).nonNulls.singleOrNull;
    return amount == null ? null : _directed(row, amount);
  }

  /// [usual] is how many cells a row normally has.
  _Draft _start(Row row, int usual) {
    _checkLetters(row);
    final text = [for (final c in columns.text) format.words[row[c]] ?? row[c]];
    final extra = row.cells.skip(_width).where((c) => c.isNotEmpty);
    // Banks that don't quote their text split it at its commas.
    if (columns.text.contains(_width - 1)) {
      _checkCommas(row);
      text.addAll(extra);
    } else if (extra.isNotEmpty || row.cells.length > usual) {
      throw const _Unclear('This line has more columns than the header.');
    }
    for (final MapEntry(key: column, value: allowed) in columns.expect.entries) {
      if (!allowed.contains(row[column])) {
        throw _Unclear(
          'This line has “${row[column]}” where only ${allowed.map((a) => '“$a”').join(' or ')} '
          'is understood.',
        );
      }
    }
    final number = columns.account;
    final currency = columns.currency;
    return _Draft(
      row,
      text,
      number == null ? _account.$2 : _plainNumber(row[number]),
      currency == null ? _currency : _named(row[currency]),
    );
  }

  void _checkLetters(Row row) {
    // In other files it's the bank that has lost a letter, and the text is all that lacks it.
    if (_isPdf && row.cells.any((cell) => cell.contains(unknownLetter))) {
      throw const _Unclear(
        'A letter in this line isn’t known. It is shown here as “$unknownLetter”.',
      );
    }
  }

  /// Refuses a row if the commas in it can be understood in more than one way.
  void _checkCommas(Row row) {
    final Row(:cells) = row;
    final next = cells.indexWhere(
      (cell) => format.read.day.parse(cell, near: anyDay) != null,
      _width - 1,
    );
    if (next >= 0 && cells.skip(next + 1).any((cell) => _parse(cell) != null)) {
      throw const _Unclear('This line looks like two rows without a line break between them.');
    }
    final money = [...columns.amount, ?columns.moneyIn, ?columns.moneyOut];
    if (money.isEmpty) return;
    final first = money.reduce(min);
    if (!columns.text.any((column) => column < first)) return;
    // How precisely each cell is written, because a reference can be a whole number.
    Iterable<int> digits(int moved) => money
        .map((column) => row[column + moved])
        .where((cell) => !isBlank(cell))
        .map((cell) => _parse(cell)?.scale ?? -1);
    final now = digits(0).singleOrNull ?? -1;
    for (var moved = 1; moved <= cells.length - _width; moved++) {
      final instead = digits(moved).singleOrNull ?? -1;
      if (instead > 0 &&
          instead >= now &&
          cells.getRange(first, first + moved).every((cell) => cell.isNotEmpty)) {
        throw const _Unclear('A comma in the text makes it unclear which number is the amount.');
      }
    }
  }

  /// Adds a line without a day to the row above it.
  void _carryOn(_Draft? above, Row row, {required bool afterProblem}) {
    final continued = format.continued!;
    if (above == null) {
      throw _Unclear(
        afterProblem ? _belongsToProblem : 'This line has no day, and no row above it.',
      );
    }
    _checkLetters(row);
    final hasMoney =
        continued.amount &&
        _numbers.any((c) => row[c].contains(_digit)) &&
        _numbers.every((c) => isBlank(above.money[c]));
    final facts = {
      continued.account,
      continued.currency,
      continued.priceCurrency,
      if (hasMoney) ..._numbers,
    };
    final text = <String>[];
    for (final (i, cell) in row.cells.indexed) {
      if (cell.isEmpty || facts.contains(i)) continue;
      // The text may have been split at its commas, but money needs a row of its own, even if it
      // is written in a way that isn't understood.
      final isNumber = _numbers.contains(i) ? cell.contains(_digit) : _parse(cell) != null;
      if (!continued.text.contains(i) && isNumber) {
        throw const _Unclear('This line has a number but no day, so it isn’t clear what it is.');
      }
      text.add(cell);
    }
    above.text.addAll(text);
    if (hasMoney) above.money = row;
    if (continued.account case final c? when row[c].isNotEmpty) {
      above.account = _plainNumber(row[c]);
    }
    if (continued.currency case final c? when row[c].isNotEmpty) above.currency = _named(row[c]);
    if (continued.priceCurrency case final c? when row[c].isNotEmpty) {
      above.priceCurrency = _named(row[c]);
    }
    above.below.add(row);
  }

  void _finish(_Draft draft) {
    final row = _withPieces(draft), money = identical(draft.money, draft.row) ? row : draft.money;
    if (draft.account.isEmpty && (columns.account ?? format.continued?.account) != null) {
      throw const _Unclear('This line doesn’t say which account it belongs to.');
    }
    if (!isCurrency(draft.currency)) {
      throw _Unclear(
        draft.currency.isEmpty
            ? 'This line doesn’t say which currency it is in.'
            : '“${draft.currency}” isn’t a currency.',
      );
    }
    final day = _day(row[columns.day], near: _balanceDay);
    final purchased = switch (columns.purchased) {
      final c? when !isBlank(row[c]) => _day(row[c], near: day),
      _ => null,
    };
    final trade = _isTrade(row) ? _trade(format.trades!, row, draft) : null;
    final reference = switch (columns.reference) {
      final c? when !isBlank(row[c]) => singleSpaced(row[c]),
      _ => null,
    };
    final balance = switch (columns.balance) {
      final c? when format.rows.balanceOptional => _number(money[c]),
      final c? => _number(money[c]) ?? (throw const _Unclear('This line has no balance.')),
      _ => null,
    };
    final Match(:shape) = format.match;
    if (shape.isNotEmpty && !hasShape(row, shape, pieces: format.split?.pieces ?? 0)) {
      throw const _Unclear('This line isn’t laid out like the rest of the file.');
    }
    final text = singleSpaced(draft.text.join(' '));
    final isOwnMoney = trade == null && format.ownMoney.any((p) => p.hasMatch(_line(row)));
    StatementRow of(Decimal? amount, {String? part, Trade? given}) => StatementRow(
      line: row.line,
      endLine: (draft.below.lastOrNull ?? row).endLine,
      places: [...row.places, for (final line in draft.below) ...line.places],
      day: day,
      purchased: purchased == day ? null : purchased,
      amount: amount,
      text: part == null ? text : '$part for: $text',
      reference: reference,
      foreign: part == null ? _foreign(row, text, draft.currency, amount) : null,
      trade: part == null ? given ?? trade : null,
      isOwnMoney: isOwnMoney && part == null && given == null,
    );
    if (_byColumn.isNotEmpty) {
      final amounts = [
        for (final kind in _byColumn)
          (kind, _number(row[kind.column!]) ?? (throw const _Unclear(_noAmount))),
      ];
      for (final (kind, amount) in amounts) {
        if (!amount.isZero) _heldIn(kind).rows.add(CheckedRow(of(amount), null));
      }
      return;
    }
    CheckedRow withAmount(Decimal? amount) => CheckedRow(
      of(amount),
      balance == null ? null : _signed(balance),
      switch ((_fee(row, amount), trade)) {
        (final fee?, _) => [of(amount! + fee), of(-fee, part: 'Fee')],
        (_, final sold?) when format.trades!.givenAndSold.contains(row[format.trades!.action]) => [
          of(null, given: _arrivalOf(sold)),
          of(amount),
        ],
        _ => null,
      },
      format.rows.notInBalance?.hasMatch(_line(row)) ?? false,
    );
    final held = _heldBy(draft.account, draft.currency);
    if (_worksOut && columns.amount.every((c) => isBlank(money[c]))) {
      final said = format.direction == null ? '' : row[format.direction!.column];
      held.leftOut.add(_LeftOut(draft, held.rows.length, said, trade, withAmount));
      return;
    }
    held.rows.add(withAmount(_amount(money, trade)));
  }

  /// The row of [draft], in a PDF with the pieces of the column that is split. Its text can be on
  /// several lines.
  Row _withPieces(_Draft draft) {
    final _Draft(:row, :below) = draft;
    final split = format.split;
    if (split == null || !_isPdf) return row;
    final text = singleSpaced([row, ...below].map((line) => line[split.column]).join(' '));
    final found = split.pattern.firstMatch(text);
    return Row(
      [...row.cells, for (var i = 1; i <= split.pieces; i++) found?[i]?.trim() ?? ''],
      row.line,
      row.endLine,
      row.places,
    );
  }

  /// Whether money came with units that were moved, or was paid for that.
  bool _hasMoneyToo(Row row) =>
      format.trades!.signed && columns.amount.any((c) => !(_parse(row[c]) ?? Decimal.zero).isZero);

  bool _isTrade(Row row) {
    final trades = format.trades;
    if (trades == null) return false;
    final action = row[trades.action];
    if (trades.moved.contains(action)) return false;
    // One with units that isn't in a list is reported.
    if (trades.signed && isBlank(row[trades.units])) return false;
    return !trades.cash ||
        // Nothing says what the other rows are.
        format.direction == null ||
        trades.arrived.contains(action) ||
        trades.left.contains(action);
  }

  static final _firstDay = Day(1900, 1, 1), _lastDay = Day(2100, 1, 1);

  Day _day(String cell, {required Day? near}) {
    final written = singleSpaced(cell);
    if (written.isEmpty) throw const _Unclear('This line has no day.');
    final day = format.read.day.parse(cell, near: near);
    if (day == null && format.read.day.parse(cell, swapped: true, near: near) != null) {
      // Then other days, such as 03/04/2030, can be read but are wrong.
      throw NotRecognised(name, [
        'It has the day “$written”, so its days and months are the other way round from what '
            'format ${format.id} expects.',
      ]);
    }
    if (day == null) throw _Unclear('“$written” isn’t a day.');
    if (day.compareTo(_firstDay) < 0 || day.compareTo(_lastDay) > 0) {
      throw _Unclear('“$written” can’t be the right day.');
    }
    return day;
  }

  /// An amount can have the letters of the account's currency beside it.
  Decimal? _parse(String cell) =>
      format.read.numbers.parse(cell) ??
      (_currency.isNotEmpty && cell.contains(_currency)
          ? format.read.numbers.withSymbol(_currency).parse(cell)
          : null);

  /// Null if the cell is blank.
  Decimal? _number(String cell) => isBlank(cell)
      ? null
      : _parse(cell) ?? (throw _Unclear('“${singleSpaced(cell)}” isn’t a number.'));

  Decimal _signed(Decimal amount) => format.read.owedIsPositive ? -amount : amount;

  /// The change to what the account holds.
  Decimal? _amount(Row row, Trade? trade) {
    if (trade != null) {
      if (columns.amount.isEmpty) return null;
      final money = columns.amount.map((c) => _number(row[c])).nonNulls.singleOrNull;
      if (money == null) throw const _Unclear(_noAmount);
      // A sale below zero can be one whose fees were more than it brought in, so its sign stays.
      return trade.quantity.isNegative ? money : -money.abs();
    }
    if (columns.amount.isNotEmpty) {
      final found = columns.amount.map((c) => _number(row[c])).nonNulls.toList();
      return switch (found) {
        [final amount] => _directed(row, amount),
        [] => throw const _Unclear(_noAmount),
        _ => throw const _Unclear('This line has more than one amount.'),
      };
    }
    final moneyIn = _number(row[columns.moneyIn!]), moneyOut = _number(row[columns.moneyOut!]);
    if (moneyIn == null && moneyOut == null) throw const _Unclear(_noAmount);
    final a = moneyIn ?? Decimal.zero, b = moneyOut ?? Decimal.zero;
    // A payment that was taken back can be below zero, and the balance after it proves that.
    final hasProof = columns.balance != null && !isBlank(row[columns.balance!]);
    if ((a.isNegative || b.isNegative) && !hasProof) {
      throw const _Unclear('This line has an amount below zero, so its direction isn’t clear.');
    }
    if (!a.isZero && !b.isZero) {
      throw const _Unclear('This line has money both in and out.');
    }
    return a.isZero && moneyOut != null ? -b : a;
  }

  /// [amount] with the sign that [row] gives it.
  Decimal _directed(Row row, Decimal amount) {
    final direction = format.direction;
    if (direction == null) return _signed(amount);
    final Direction(:column, :moneyIn, :moneyOut) = direction;
    final said = row[column];
    if (!moneyIn.contains(said) && !moneyOut.contains(said)) {
      throw _Unclear('This line has “$said” where it should say which way the money went.');
    }
    if (amount.isNegative) {
      throw const _Unclear('This line has an amount below zero, so its direction isn’t clear.');
    }
    return moneyOut.contains(said) ? -amount : amount;
  }

  /// The part of [amount] that is a fee. Null if there is none, or if all of it is.
  Decimal? _fee(Row row, Decimal? amount) {
    final fee = format.fee;
    if (fee == null || amount == null || fee.unless.any((p) => p.hasMatch(_line(row)))) return null;
    final part = _number(row[fee.column]);
    if (part == null || part.isZero) return null;
    if (part.isNegative || amount.isNegative && part > -amount) {
      throw const _Unclear('This line has a fee that can’t be part of its amount.');
    }
    return part == -amount ? null : part;
  }

  AmountValue? _foreign(Row row, String text, String currency, Decimal? amount) {
    if (amount == null) return null;
    if (format.foreign?.firstMatch(text) case final found?) {
      // Only a hint in a text, so a row is no worse if it is something else.
      final of = found[1] ?? '', number = _parse(found[2] ?? '');
      if (number == null || number.isZero || of == currency || !isCurrency(of)) return null;
      return AmountValue(amount.isNegative ? -number.abs() : number.abs(), of);
    }
    if (columns.foreignAmount == null) return null;
    final number = _number(row[columns.foreignAmount!]);
    final of = _named(row[columns.foreignCurrency!]);
    if (number == null || isBlank(of) || of == currency) return null;
    if (!isCurrency(of)) throw _Unclear('“$of” isn’t a currency.');
    return AmountValue(amount.isNegative ? -number.abs() : number.abs(), of);
  }

  /// The [price] of one unit in the currency of the amount in [row]. A bond has its price in per cent
  /// of what is paid back for it, and some shares have theirs in pence.
  Decimal? _perUnit(Decimal? price, Decimal units, Row row) {
    final amount = columns.amount.map((c) => _number(row[c])).nonNulls.singleOrNull?.abs();
    if (price == null || amount == null || amount.isZero) return price;
    final hundredth = (units * price).abs() * Decimal(BigInt.one, 2);
    // The amount can have fees in it, and the interest that a bond has earned so far.
    final isInHundredths = (hundredth - amount).abs() * Decimal.parse('10') <= amount;
    return isInHundredths ? price * Decimal(BigInt.one, 2) : price;
  }

  Trade _trade(Trades trades, Row row, _Draft draft) {
    final action = row[trades.action];
    final arrived = trades.arrived.contains(action);
    if (!arrived && !trades.left.contains(action)) {
      throw _Unclear('“$action” isn’t a kind of trade this format explains.');
    }
    final units = _number(row[trades.units]);
    if (units == null || units.isZero) throw const _Unclear('This line has no units.');
    if (arrived && units.isNegative) {
      throw _Unclear('“$action” has units below zero, so it isn’t clear whether they arrived.');
    }
    final name = trades.commodity.map((p) => p is int ? row[p] : p).join();
    final commodity = commodityOf(name, bank: format.bank);
    if (commodity == null) {
      throw _Unclear('“$name” can’t be the name of an investment in the ledger.');
    }
    if (draft.priceCurrency != null && draft.priceCurrency != draft.currency) {
      throw _Unclear(
        'The price is in ${draft.priceCurrency} and the amount in ${draft.currency}, which isn’t '
        'supported yet.',
      );
    }
    final price = switch (trades.price) {
      final c? => _perUnit(_number(row[c]), units, draft.money),
      _ => null,
    };
    return Trade(
      commodity: commodity,
      quantity: arrived ? units : -units.abs(),
      price: price,
      isPaidHere: trades.cash,
      givenBy: trades.vested.contains(action) ? GivenBy.employer : null,
      name: switch (trades.name) {
        final c? when !isBlank(row[c]) => singleSpaced(row[c]),
        _ => null,
      },
      heldIn: switch (trades.place) {
        final c? => trades.places[row[c]],
        _ => null,
      },
    );
  }

  /// The arrival of the units that were [sold]. Nobody paid for them.
  static Trade _arrivalOf(Trade sold) => Trade(
    commodity: sold.commodity,
    quantity: -sold.quantity,
    price: sold.price,
    givenBy: GivenBy.dividend,
    name: sold.name,
    heldIn: sold.heldIn,
  );

  static final _digit = RegExp('[0-9]');
  static String _plainNumber(String text) => text.replaceAll(RegExp('[^A-Za-z0-9]'), '');

  /// What [pattern] finds in the first of [rows] it fits.
  ///
  /// Null if that starts or ends in the middle of a cell, unless the pattern says what comes after
  /// it. A balance can have DR after it, or a comma in it that the pattern doesn't allow.
  String? _find(RegExp pattern, Iterable<Row> rows) {
    for (final row in rows) {
      final match = pattern.firstMatch(row.joined(format.read.separator));
      if (match == null) continue;
      final found = match[1] ?? '';
      if (match[0]!.endsWith(found)) {
        var start = 0;
        final isWhole = row.cells.any((cell) {
          final end = start + cell.length;
          final isHere = start <= match.end - found.length && match.end == end;
          start = end + 1;
          return isHere;
        });
        if (!isWhole) return null;
      }
      return found.trim().isEmpty ? null : found.trim();
    }
    return null;
  }

  /// The lines that can say what a table is about. In a PDF the nearest one above it comes first,
  /// because the first page can have a list of all accounts. Then come its own that aren't rows, such
  /// as the second line of its header.
  Iterable<Row> _about(Part part) => _isPdf
      ? part.above.reversed.followedBy(part.table.where((row) => _dayIn(row) == null))
      : part.above.followedBy(part.elsewhere);

  /// The account that a table is about. Only the first has to say it.
  (String, String)? _accountOf(Part part) {
    final about = _about(part);
    final isFirst = part == file.parts.firstOrNull;
    if (format.accounts.isNotEmpty) {
      if (_byColumn.isNotEmpty) return ('', _sharedNumber ?? '');
      final found = about.map(_kindIn).nonNulls.firstOrNull;
      return found == null && isFirst ? _notFound('account') : found;
    }
    final number = switch (format.find.account) {
      final pattern? when part.elsewhere.isNotEmpty || _onlyHoldings => _onlyNumber(pattern),
      // It can be about the account that is named above another table before it.
      final pattern? when file.holdings.contains(part) => _find(pattern, _before(part)),
      final pattern? when !isFirst => _find(pattern, about),
      // The table before the first one with rows can only be about what the account holds.
      final pattern when file.holdings.isNotEmpty => _fact(
        pattern,
        'account number',
        about.followedBy(_before(part)),
      ),
      final pattern => _fact(pattern, 'account number', about),
    };
    return number == null ? null : (format.ledgerAccount, _plainNumber(number));
  }

  /// The lines outside the tables that are above [part], the nearest first.
  Iterable<Row> _before(Part part) =>
      file.outside.where((row) => row.line < part.header!.line).toList().reversed;

  /// The account that [row] names, if it is one of those that the format explains.
  (String, String)? _kindIn(Row row) {
    for (final kind in format.accounts) {
      final ledgerAccount = kind.ledgerAccount, above = kind.above!;
      final found = above.firstMatch(row.joined(format.read.separator));
      if (found == null) continue;
      if (_sharedNumber != null) return (ledgerAccount, _numberOf(kind));
      if (found.groupCount == 0) return (ledgerAccount, '');
      if (_find(above, [row]) case final number?) return (ledgerAccount, _plainNumber(number));
    }
    return null;
  }

  Never _notFound(String what) => throw NotRecognised(name, [
    'This file fits format ${format.id}, but its $what isn’t where the format looks for it.',
  ]);

  /// A fact from one of [rows]. The file can't be placed without it, so it can't be missing.
  String? _fact(RegExp? pattern, String what, Iterable<Row> rows) {
    if (pattern == null) return null;
    return _find(pattern, rows) ?? _notFound(what);
  }

  /// The three letters of the currency that the file calls [name].
  String _named(String name) => format.currencies[name] ?? currencyNamed(name);

  /// The currency that a table is in. In a PDF each can have its own, and its header can say it.
  String? _currencyOf(Part part, {required bool needed}) {
    final pattern = format.find.currency,
        about = [if (_isPdf) ?part.header].followedBy(_about(part));
    final found = needed || pattern == null
        ? _fact(pattern, 'currency', about)
        : _find(pattern, about);
    if (found == null) return null;
    if (isCurrency(_named(found))) return _named(found);
    throw NotRecognised(name, ['This file says its currency is “$found”, which isn’t one.']);
  }

  /// The currency that [pattern] finds outside the tables.
  String _onlyCurrency(RegExp pattern) {
    final found = {
      for (final row in file.outside)
        if (_find(pattern, [row]) case final found?) _named(found),
    };
    if (found.isEmpty) _notFound('currency');
    if (found.length == 1 && isCurrency(found.single)) return found.single;
    throw NotRecognised(name, [
      found.length == 1
          ? 'This file says its currency is “${found.single}”, which isn’t one.'
          : 'This file has tables in more than one currency: ${found.join(', ')}.',
    ]);
  }

  /// Empty if each row has its own.
  String _fileCurrency() {
    if (format.currency case final fixed?) return fixed;
    if (_onlyHoldings) {
      if (format.find.currency case final pattern?) return _onlyCurrency(pattern);
    } else {
      if (file.parts.isEmpty) return '';
      if (_currencyOf(file.parts.first, needed: true) case final found?) return found;
    }
    if (format.currencyInName.isEmpty) return '';
    // A folder doesn't count, because its name isn't there when the file is imported on its own.
    final own = name.split(RegExp(r'[/\\]')).last;
    final words = own.toUpperCase().split(RegExp('[^A-Z]+')).toSet();
    final named = format.currencyInName.where(words.contains).toList();
    if (named.length == 1) return named.single;
    if (named.length > 1) {
      throw NotRecognised(name, [
        'The name of this file has more than one currency in it: ${named.join(', ')}.',
        'Leave only the one that the amounts in it are in, and try again.',
      ]);
    }
    final [first, ...others] = format.currencyInName;
    final ending = p.extension(own);
    throw NotRecognised(name, [
      'Files from ${format.bank} don’t say which currency they are in, so the name of the file has to.',
      'If the amounts in it are in $first, rename it to '
          '“${p.basenameWithoutExtension(own)}.$first$ending” and try again.',
      if (others.isNotEmpty) 'If not, put the right one in place of $first: ${others.join(', ')}.',
    ]);
  }

  /// None if the format says that these files aren't needed.
  List<Statement> statements() {
    final Format(:note, :notNeeded) = format;
    if (note != null) _report('format-note', note);
    final all = _statements();
    if (notNeeded == null) return all;
    final count = all.fold(0, (sum, statement) => sum + statement.rows.length);
    _report(
      'not-needed',
      '$notNeeded ${count == 1 ? 'The 1 row here was' : 'The $count rows here were'} left out.',
    );
    return const [];
  }

  /// The rows of [held]. Tells of one that is left out because what it says is in another one.
  List<CheckedRow> _rowsOf(_Held held) {
    if (withPaidBack(held.rows) case (final rows, final left)?) {
      _report(
        'paid-back',
        'More was paid than was owed. The balance leaves that out from the start, and this row and '
            'another one say that it was paid back. The ledger has that once, so this row was left out.',
        Row(const [], left.line, left.endLine, left.places),
      );
      return rows;
    }
    return held.rows;
  }

  List<Statement> _statements() {
    if (_byColumn.isEmpty &&
        file.parts.isNotEmpty &&
        columns.account == null &&
        columns.currency == null &&
        format.continued?.account == null &&
        format.continued?.currency == null) {
      _heldBy(_account.$2, _currency);
    }
    return [
      for (final MapEntry(key: (ledgerAccount, number, currency), value: held) in _accounts.entries)
        checkStatement(
          account: BankAccount(bank: format.bank, number: number, ledgerAccount: ledgerAccount),
          currency: currency,
          rows: _rowsOf(held),
          openings: _openings(held),
          closing: _closing(held),
          complete: _complete,
          // Without rows, no other statement can have some of them.
          daysOverlap: format.rows.daysOverlap && !held.isOnlyBalance,
          isLoan: held.isLoan,
          holdings: _statedHoldings(held),
          splits: _statedSplits(held.rows),
          repeated: (row) => _report(
            'repeated-row',
            'This file looks like two downloads joined together, and this row is in both, so it '
                'was read once.',
            Row(const [], row.line, row.endLine, row.places),
          ),
        ),
    ];
  }

  /// The balances from before the rows, also if one stands outside the tables.
  List<(Decimal, int)> _openings(_Held held) {
    final pattern = format.find.openingBalance;
    if (pattern == null) return held.openings;
    if (_accounts.length > 1) {
      throw NotRecognised(name, const [
        'This file has one balance, but rows of more than one account.',
        'Save each account as a file of its own.',
      ]);
    }
    final amount = switch (_find(pattern, file.outside)) {
      final found? => _signedOrNull(_parse(found)),
      _ => null,
    };
    if (amount == null) _reportNoOpening();
    return [if (amount != null) (amount, 0)];
  }

  void _reportNoOpening() => _report(
    'balance-not-found',
    'The balance before the first row isn’t where format ${format.id} looks for it, so rows '
        'could be missing.',
  );

  ClosingBalance? _closing(_Held held) {
    final Format(:find, rows: Rows(:closingBalance, :openingBalance)) = format;
    if (held.isOnlyBalance) {
      // What was paid on the day itself is no longer owed.
      final day = held.isLoan ? _balanceDay?.addDays(1) : _balanceDay;
      return ClosingBalance(held.closing!, day, missedDay: day == null);
    }
    if (find.balance == null && closingBalance == null && !_hasWorth) return null;
    final amount = switch (find.balance) {
      final pattern? => switch (_find(pattern, file.outside)) {
        final found? => _signedOrNull(_parse(found)),
        _ => null,
      },
      _ => held.closing,
    };
    final missedDay = find.balanceDay != null && _balanceDay == null;
    if (amount == null || missedDay) {
      _report(
        'balance-not-found',
        'The bank’s balance${amount == null ? '' : ' is here, but its day'} isn’t where format '
            '${format.id} looks for it, so it can’t be used to check the rows.',
      );
    }
    if ((closingBalance != null && openingBalance != null || _hasWorth) && held.openings.isEmpty) {
      _reportNoOpening();
    }
    if (amount == null) return null;
    return ClosingBalance(amount, _balanceDay, missedDay: missedDay);
  }

  Decimal? _signedOrNull(Decimal? amount) => amount == null ? null : _signed(amount);
}
