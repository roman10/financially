import 'dart:convert';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isOwned;

import '../files/held.dart';
import '../ledger/company.dart';
import '../ledger/kind.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/accounts.dart';
import '../overview/held.dart';
import '../reports/report.dart';
import '../reports/report_words.dart';
import '../review/proposed.dart';
import '../shared/days.dart';
import '../shared/words.dart';
import '../transactions/sides.dart' show isToReview;
import 'workbook.dart';
import 'year_end.dart';
import 'zip.dart';

/// A ZIP file for the accountant of a business, and what to call it.
class YearEndFiles {
  const YearEndFiles(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// A financial year in an Excel workbook, with the files of the banks beside it if [withBankFiles]. Null
/// if there is nothing of that year.
class YearEndFilesQuery extends LedgerQuery<YearEndFiles?> {
  const YearEndFilesQuery({
    required this.year,
    required this.company,
    required this.withBankFiles,
    required this.today,
  });
  final int year;

  /// What the ledger is called. Empty if it has no name.
  final String company;
  final bool withBankFiles;
  final Day today;
  @override
  Object? get given => (year, company, withBankFiles, today);

  @override
  bool get isExact => true;

  @override
  YearEndFiles? answer(LedgerNow now) {
    if (!isOfCompany(now.ledger)) return null;
    final made = reportOfYear(now, year, today: today);
    if (made == null) return null;
    final title = [
      if (company.isNotEmpty) company,
      'year end ${now.financialYear.nameOf(year)}',
    ].join(' ');
    final files = _bankFiles(now, made.report.period);
    final workbook = workbookOf(_Workbook(now, this, made, files).sheets, on: today);
    final name = safeName(capital(title));
    return YearEndFiles(
      '$name.zip',
      zipOf({
        '$name.xlsx': workbook,
        for (final (:file, :name, isLocked: _) in files)
          if (withBankFiles && name != null) 'Bank files/$name': now.ledger.fileBytes(file.id)!,
      }, on: today),
    );
  }

  /// Each with the name that it has in the ZIP file. That is null if only another device has it.
  static List<_BankFile> _bankFiles(LedgerNow now, MonthRange period) {
    final taken = <String>{};
    String nameOf(HeldFile file) {
      final name = safeName(file.fileName), dot = name.lastIndexOf('.');
      final (start, end) = dot > 0 ? (name.substring(0, dot), name.substring(dot)) : (name, '');
      // Banks give every download the same name, and not all systems tell capitals apart.
      for (var i = 1; ; i++) {
        final free = i == 1 ? name : '$start ($i)$end';
        if (taken.add(free.toLowerCase())) return free;
      }
    }

    return [
      for (final file in filesIn(now, period))
        (
          file: file,
          name: now.ledger.hasFile(file.id) ? nameOf(file) : null,
          isLocked: now.ledger.filePassword(file.id) != null,
        ),
    ];
  }
}

typedef _BankFile = ({HeldFile file, String? name, bool isLocked});

/// [name] as every system takes it for a file. It can’t lead to another folder.
String safeName(String name) {
  final safe = name.replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), '-').trim();
  return safe.replaceAll('.', '').isEmpty ? 'File' : safe;
}

/// [safeName] of [name], cut off where a system could refuse it: most take 255 bytes, with its ending.
String shortName(String name) {
  final cut = StringBuffer();
  var bytes = 0;
  for (final rune in safeName(name).runes) {
    final letter = String.fromCharCode(rune);
    if ((bytes += utf8.encode(letter).length) > 200) break;
    cut.write(letter);
  }
  return '$cut'.trim();
}

class _Workbook {
  _Workbook(this._now, this._query, this._made, this._files);
  final LedgerNow _now;
  final YearEndFilesQuery _query;
  final ({Report report, Accounts accounts, Wealth wealth, int at}) _made;
  final List<_BankFile> _files;

  Report get _report => _made.report;
  String get _currency => _report.currency;
  MonthRange get _period => _report.period;
  late final String _year = _now.financialYear.nameOf(_query.year);
  late final Proposed _proposed = Proposed.of(_now);

  List<Sheet> get sheets => [
    _about,
    _profitAndLoss,
    _balanceSheet,
    _cashFlow,
    _journal,
    _bankFiles,
  ];

  static const _none = <Cell?>[];
  static Cell _text(String text) => Cell.text(text);
  static Cell _strong(String text) => Cell.text(text, Look.strong);
  static List<Cell?> _title(String text) => [Cell.text(text, Look.title)];
  static List<Cell?> _head(List<String> names) => [
    for (final name in names) Cell.text(name, Look.head),
  ];

  /// Amounts that were worked out from rates have more digits.
  static Decimal _cents(Decimal amount) => amount.withScale(2);
  static Decimal _sum(Iterable<Decimal> all) =>
      all.fold(Decimal.zero, (sum, amount) => sum + amount);
  static final _zero = Decimal.zero.withScale(2);

  String get _span => '${_period.first.first.full} to ${_lastDay.full}';

  /// The last day that is in it, which is today in a year that isn't over.
  Day get _lastDay {
    final last = _period.last.last;
    return last.compareTo(_query.today) > 0 ? _query.today : last;
  }

  // ---- What it is

  Sheet get _about {
    final checks = checksOf(_now, _report, _made.wealth, _made.at, today: _query.today);
    final isOver = _now.financialYear.months(_query.year).last.last.compareTo(_query.today) < 0;
    final open = [
      for (final check in checks)
        for (final issue in check.issues) (check, issue),
    ];
    Cell wrapped(String text) => Cell.text(text, Look.wrapped);
    return Sheet(
      'Read me first',
      widths: const [26, 96],
      rows: [
        _title(['Year end $_year', if (_query.company.isNotEmpty) _query.company].join(', ')),
        _none,
        [_strong('Period'), wrapped('$_span${isOver ? '' : '. The year isn’t over yet.'}')],
        [
          _strong('Reporting currency'),
          wrapped(
            chosenCurrency(_now.ledger) == null
                ? '$_currency, because most accounts are in it'
                : _currency,
          ),
        ],
        [
          _strong('Made'),
          wrapped('${_query.today.full} with Pursefolk, from the files of the banks'),
        ],
        [
          _strong('Basis'),
          wrapped(
            'Cash basis: income and costs count on the day the money moved. These are working papers, '
            'and not financial statements that are ready to file.',
          ),
        ],
        [
          _strong('Other currencies'),
          wrapped(
            'Income and costs are at the exchange rate of their day, and what was held at the rate of '
            'the last day, or the nearest one known.',
          ),
        ],
        if (_unsorted case final percent?)
          [
            _strong('Provisional'),
            wrapped('${unsortedNote(percent)}, so the profit can still change a lot.'),
          ],
        _none,
        [Cell.text('Still open', Look.head), const Cell.text('', Look.head)],
        if (open.isEmpty)
          [
            _text('Nothing'),
            wrapped('No bank file is missing, the balances add up, and everything is sorted.'),
          ]
        else
          for (final (check, issue) in open)
            [wrapped(check.title), wrapped('${issue.title}. ${issue.detail}')],
        _none,
        [Cell.text('Not in here', Look.head), const Cell.text('', Look.head)],
        for (final (name, why) in notInBankFiles) [wrapped(name), wrapped(why)],
        _none,
        [Cell.text('Sheets', Look.head), const Cell.text('', Look.head)],
        for (final (name, what) in const [
          ('Profit and loss', 'Income and costs by category, for the year and each month'),
          ('Balance sheet', 'What each account held and owed, and why the net assets changed'),
          ('Cash flow', 'Where cash came from and went'),
          ('Journal', 'Every transaction, with a debit or credit for each account and category'),
          ('Bank files', 'The files that all of this is from'),
        ])
          [_text(name), wrapped(what)],
      ],
    );
  }

  // ---- Profit and loss

  late final int? _unsorted = unsortedPart(_report);

  /// What a row counted, in cents. The sums are of these, so that everybody can add them up.
  static List<Decimal> _centsOf(ReportRow row) => row.amounts.map(_cents).toList();

  Decimal _totalOf(List<ReportRow> rows) => _sum(rows.expand(_centsOf));
  late final Decimal _profit = _totalOf(_report.cameIn) - _totalOf(_report.wentOut);

  /// What [rows] come to in each month.
  List<Decimal> _sumsOf(List<ReportRow> rows) => [
    for (var i = 0; i < _report.months.length; i++)
      _sum([_zero, for (final row in rows) _cents(row.amounts[i])]),
  ];

  Sheet get _profitAndLoss {
    final months = _report.months, hasBefore = _report.canCompare;
    final hasProposed = [..._report.cameIn, ..._report.wentOut].any((row) => row.isProposed);
    List<Cell?> line(
      String name,
      List<Decimal> amounts, {
      Decimal? before,
      Decimal? proposed,
      bool isStrong = false,
    }) => [
      isStrong ? _strong(name) : _text(name),
      Cell.amount(_sum(amounts), isStrong: isStrong),
      if (hasBefore) Cell.amount(before ?? _zero, isStrong: isStrong),
      if (hasProposed) proposed == null || proposed.isZero ? null : Cell.amount(proposed),
      for (final amount in amounts) Cell.amount(amount, isStrong: isStrong),
    ];
    Decimal beforeOf(ReportRow row) => _sum((row.before ?? const []).map(_cents));
    Iterable<List<Cell?>> part(String name, List<ReportRow> rows) => [
      [_strong(name)],
      for (final row in rows)
        line(
          row.name,
          _centsOf(row),
          before: beforeOf(row),
          proposed: _sum(row.proposed.map(_cents)),
        ),
      line(
        'Total ${name.toLowerCase()}',
        _sumsOf(rows),
        before: _sum(rows.map(beforeOf)),
        isStrong: true,
      ),
      _none,
    ];
    final cameIn = _report.cameIn, wentOut = _report.wentOut;
    final ins = _sumsOf(cameIn), outs = _sumsOf(wentOut);
    return Sheet(
      'Profit and loss',
      widths: [34, 16, if (hasBefore) 16, if (hasProposed) 18, for (final _ in months) 13],
      headRow: 3,
      rows: [
        _title('Profit and loss'),
        [
          _text(
            [
              '$_span, in $_currency',
              if (_unsorted case final percent?) 'Provisional: ${unsortedNote(percent)}',
            ].join('. '),
          ),
        ],
        _head([
          'Category',
          _year,
          if (hasBefore) 'Year before',
          if (hasProposed) 'Of it only proposed',
          for (final month in months) '${month.short} ${month.year}',
        ]),
        ...part('Income', cameIn),
        ...part('Costs', wentOut),
        line(
          profitName(_unsorted),
          [for (var i = 0; i < months.length; i++) ins[i] - outs[i]],
          before: _sum(cameIn.map(beforeOf)) - _sum(wentOut.map(beforeOf)),
          isStrong: true,
        ),
      ],
    );
  }

  // ---- Balance sheet

  Sheet get _balanceSheet {
    final (:report, :accounts, :wealth, :at) = _made;
    final start = at - report.months.length;
    final now = {for (final pile in wealth.at(at)) (pile.account, pile.amount.currency): pile};
    final before = {
      for (final pile in wealth.at(start)) (pile.account, pile.amount.currency): pile,
    };
    final groups = <String, List<PileKey>>{};
    for (final key in {...now.keys, ...before.keys}) {
      (groups[accounts.groupOf(key) ?? 'Other'] ??= []).add(key);
    }
    bool owes(String group) => isOwed(group);
    Decimal worth(Pile? pile, {required bool isOwed}) {
      final amount = _cents(pile?.worth?.amount ?? Decimal.zero);
      return isOwed ? -amount : amount;
    }

    List<Cell?> total(String name, Decimal amount, Decimal before) => [
      _strong(name),
      null,
      null,
      null,
      Cell.amount(amount, isStrong: true),
      Cell.amount(before, isStrong: true),
    ];
    ({List<List<Cell?>> rows, Decimal now, Decimal before}) side(
      String name, {
      required bool isOwed,
    }) {
      final rows = <List<Cell?>>[
        [_strong(name)],
      ];
      var sum = _zero, sumBefore = _zero;
      for (final MapEntry(key: group, value: keys) in groups.entries) {
        if (owes(group) != isOwed) continue;
        for (final key in keys..sort((a, b) => _nameOf(a).compareTo(_nameOf(b)))) {
          final pile = now[key], was = before[key];
          final amount = worth(pile, isOwed: isOwed), old = worth(was, isOwed: isOwed);
          sum += amount;
          sumBefore += old;
          final held = pile?.amount.amount ?? Decimal.zero;
          final rate = pile?.quote?.steps.map((step) => step.day).toList();
          rows.add([
            _text(_nameOf(key)),
            _text(key.$2),
            Cell.amount(isOwed ? -held : held),
            if (rate == null || rate.isEmpty) null else Cell.day((rate..sort()).first),
            if (pile != null && pile.worth == null) _text('Not counted') else Cell.amount(amount),
            if (was != null && was.worth == null) _text('Not counted') else Cell.amount(old),
          ]);
        }
      }
      rows
        ..add(total('Total ${name.toLowerCase()}', sum, sumBefore))
        ..add(_none);
      return (rows: rows, now: sum, before: sumBefore);
    }

    final assets = side('Assets', isOwed: false), debts = side('Liabilities', isOwed: true);
    final end = assets.now - debts.now, from = assets.before - debts.before;
    final leftOut = [
      for (final one in accounts.leftOut) [_text(one.text), _text(capital(one.why))],
    ];
    return Sheet(
      'Balance sheet',
      widths: const [38, 12, 18, 14, 18, 18],
      headRow: 3,
      rows: [
        _title('Balance sheet'),
        [_text('On ${_lastDay.full}, in $_currency')],
        _head([
          'Account',
          'Held in',
          'Amount in that',
          'Rate from',
          _lastDay.full,
          _period.first.first.addDays(-1).full,
        ]),
        ...assets.rows,
        ...debts.rows,
        total('Net assets', end, from),
        _none,
        [_strong('Why the net assets changed')],
        for (final (name, amount) in _changes(from: from, to: end))
          [_text(name), null, null, null, Cell.amount(amount)],
        total('Net assets on ${_lastDay.full}', end, from)..removeLast(),
        if (leftOut.isNotEmpty) ...[
          _none,
          [_strong('Not counted above')],
          ...leftOut,
        ],
      ],
    );
  }

  String _nameOf(PileKey key) => _now.names.of(key.$1);

  /// From the net assets at the start to those at the end. The owner's money is in its two parts.
  List<(String, Decimal)> _changes({required Decimal from, required Decimal to}) {
    final cash = _report.cashIn(null), all = _report.all;
    final parts = [
      ('Net assets on ${_period.first.first.addDays(-1).full}', from),
      (profitName(_unsorted), _profit),
      ('Put in by owner', _cents(cash.putIn)),
      ('Paid to owner', _cents(cash.paidOut)),
      (_report.pricesName, _cents(all.prices)),
      for (final MapEntry(key: why, value: amount) in all.others.entries)
        if (why != OtherChange.owner) (ReportWords.nameOfOther(why), _cents(amount)),
      if (!all.cpf.isZero) ('CPF', _cents(all.cpf)),
    ];
    final rest = to - _sum(parts.map((part) => part.$2));
    return [
      for (final (i, part) in parts.indexed)
        if (i < 2 || !part.$2.isZero) part,
      if (!rest.isZero) (all.isClosed ? 'Rounding' : 'Not explained', rest),
    ];
  }

  // ---- Cash flow

  /// Its income and costs are those of the profit and loss to the cent, and every sum is that of the lines
  /// above it. What that leaves has a line of its own.
  Sheet get _cashFlow {
    final months = _report.months, changes = _report.cashChanges!;
    List<Decimal> cents(Iterable<Decimal> amounts) => amounts.map(_cents).toList();
    List<Decimal> together(Iterable<List<Decimal>> all) => [
      for (var i = 0; i < months.length; i++) _sum([_zero, for (final one in all) one[i]]),
    ];
    List<Cell?> line(String name, List<Decimal> amounts, {bool isStrong = false}) => [
      isStrong ? _strong(name) : _text(name),
      Cell.amount(_sum(amounts), isStrong: isStrong),
      for (final amount in amounts) Cell.amount(amount, isStrong: isStrong),
    ];
    List<Cell?> held(String name, Decimal all, Iterable<Decimal> amounts) => [
      _strong(name),
      Cell.amount(_cents(all), isStrong: true),
      for (final amount in cents(amounts)) Cell.amount(amount, isStrong: true),
    ];
    final groups = [
      for (final (:name, :sum, :parts) in _report.cashParts)
        (
          name: name,
          sum: sum,
          lines: name == _report.cashParts.first.name
              ? [
                  ('Income', _sumsOf(_report.cameIn)),
                  ('Costs', [for (final amount in _sumsOf(_report.wentOut)) -amount]),
                ]
              : [for (final part in parts) (part.name, cents(part.amounts))],
        ),
    ];
    final change = [for (final change in changes) _cents(change.to) - _cents(change.from)];
    final explained = together([
      for (final group in groups)
        for (final (_, amounts) in group.lines) amounts,
    ]);
    final rounding = [for (final (i, all) in change.indexed) all - explained[i]];
    return Sheet(
      'Cash flow',
      widths: [34, 16, for (final _ in months) 13],
      headRow: 3,
      rows: [
        _title('Cash flow'),
        [_text('$_span, in $_currency')],
        _head(['', _year, for (final month in months) '${month.short} ${month.year}']),
        held('Cash at the start', changes.first.from, changes.map((change) => change.from)),
        _none,
        for (final (:name, :sum, :lines) in groups) ...[
          [_strong(name)],
          for (final (name, amounts) in lines) line(name, amounts),
          line(sum, together(lines.map((line) => line.$2)), isStrong: true),
          _none,
        ],
        if (rounding.any((amount) => !amount.isZero)) line('Rounding', rounding),
        line('Change in cash', change, isStrong: true),
        held('Cash at the end', changes.last.to, changes.map((change) => change.to)),
      ],
    );
  }

  // ---- Every transaction

  Sheet get _journal {
    final rows = <List<Cell?>>[], shownIn = _fileOfEntries();
    final lines = [
      for (final (i, together) in journalOf(_now, _period).indexed)
        for (final booked in together) (i + 1, booked),
    ];
    for (final (number, BookedTransaction(:entry, :day, :postings)) in lines) {
      final (title, text) = switch (entry) {
        final Transaction entry => (_now.titleOf(entry), textOf(entry)),
        _ => ('Balance set by hand', ''),
      };
      for (final BookedPosting(:account, number: amount, :currency) in postings) {
        final proposed = _proposed.categoryFor(entry, account);
        final rate = _now.prices.of(currency, currency: _currency, on: day);
        rows.add([
          Cell.text('$number'),
          Cell.day(day),
          _text(title),
          _text(_now.names.of(proposed ?? account)),
          _text(_typeOf(account)),
          _text(currency),
          if (amount.isNegative) null else Cell.amount(amount),
          if (amount.isNegative) Cell.amount(-amount) else null,
          if (rate == null) null else Cell.amount(_cents(amount * rate.number)),
          _text(
            proposed != null
                ? 'Only proposed'
                : isToReview(account)
                ? 'Not sorted yet'
                : '',
          ),
          _text(text == title ? '' : text),
          _text(shownIn[entry.id] ?? ''),
        ]);
      }
    }
    return Sheet(
      'Journal',
      widths: const [7, 12, 34, 30, 11, 10, 15, 15, 17, 15, 44, 34],
      headRow: 3,
      rows: [
        _title('Journal'),
        [
          _text(
            '$_span. The lines with one number are one transaction. A transfer between two accounts can '
            'leave one and arrive at the other on different days.',
          ),
        ],
        _head([
          'No.',
          'Day',
          'With',
          'Account or category',
          'Type',
          'Currency',
          'Debit',
          'Credit',
          'In $_currency',
          'Status',
          'What the bank wrote',
          'File',
        ]),
        ...rows,
      ],
    );
  }

  static String _typeOf(String account) => switch (account.split(':').first) {
    'Income' => 'Income',
    'Expenses' => 'Cost',
    'Liabilities' => 'Liability',
    'Equity' => 'Equity',
    _ => isOwned(account) ? 'Asset' : '',
  };

  /// The name of a file that shows each transaction, as it is in the ZIP file.
  Map<String, String> _fileOfEntries() {
    final names = {
      for (final (:file, :name, isLocked: _) in _files) file.id: name ?? file.fileName,
    };
    return {
      for (final MapEntry(key: id, value: rows) in HeldFiles.of(_now).rows.entries)
        if (names[id] case final name?)
          for (final (:evidence, record: _) in rows) ?entryIn(evidence.fields): name,
    };
  }

  // ---- The files it is from

  Sheet get _bankFiles => Sheet(
    'Bank files',
    widths: const [44, 40, 12, 12, 22, 40],
    headRow: 3,
    rows: [
      _title('Bank files'),
      [
        _text(
          _query.withBankFiles
              ? 'They are in the folder “Bank files” beside this workbook.'
              : 'They were left out when this was saved.',
        ),
      ],
      _head(['File', 'Account', 'First day', 'Last day', 'Balances', 'To know']),
      for (final (:file, :name, :isLocked) in _files)
        [
          _text(name ?? file.fileName),
          _text(file.title),
          if (file.days case (final first, _)) Cell.day(first) else null,
          if (file.days case (_, final last)) Cell.day(last) else null,
          _text(switch (file.state) {
            FileState.proven => 'Add up',
            FileState.unproven => 'None to check with',
            FileState.unread => 'Some lines not read',
            FileState.missing => 'Don’t add up',
          }),
          _text(
            [
              if (isLocked) 'Needs its password to open',
              if (name == null) 'Only on another device',
            ].join('. '),
          ),
        ],
    ],
  );
}
