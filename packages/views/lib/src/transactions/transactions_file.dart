import 'dart:convert';
import 'dart:typed_data';

import 'package:ledger/ledger.dart' show Day, Decimal, Transaction;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/money.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import '../year_end/year_end_files.dart' show shortName;
import 'about.dart';
import 'lines.dart';

/// Transactions in a CSV file, and what to call it.
class TransactionsFile {
  const TransactionsFile(this.name, this.bytes, {required this.count});
  final String name;
  final Uint8List bytes;

  /// How many transactions are in it. Some have several lines.
  final int count;
}

/// The transactions that fit a filter, as the list has them, for a spreadsheet or another app.
///
/// The amounts are money. What moved between own accounts has a line for each of them, so that they add up
/// to what came in and went out. What moved no money that is known, such as shares that somebody was
/// given, has a line without an amount. The same number in the last column says which lines are one
/// transaction.
class TransactionsFileQuery extends LedgerQuery<TransactionsFile> {
  const TransactionsFileQuery(this.filter, {required this.ledger, required this.today});
  final TransactionFilter filter;

  /// What the ledger is called. Empty if it has no name.
  final String ledger;
  final Day today;
  @override
  Object? get given => (filter, ledger, today);

  @override
  bool get isExact => true;

  static const _head = [
    'Date',
    'Description',
    'Category',
    'Suggested category',
    'Account',
    'Amount',
    'Currency',
    'Original text',
    'Transaction',
  ];

  @override
  TransactionsFile answer(LedgerNow now) {
    final found = Lines.of(now).where(filter, today: today).toList();
    final out = StringBuffer();
    void write(List<String> fields) => out.write('${fields.map(_quoted).join(',')}\r\n');
    write(_head);
    for (final (i, (:row, counted: _, :inFile, :category)) in found.indexed) {
      if (inFile.isEmpty) {
        write([
          row.day.iso,
          for (final text in [row.title, category, row.suggestion?.name ?? '', row.account])
            _harmless(text),
          '',
          '',
          _harmless(switch (now.ledger.entry(row.entryId)) {
            final Transaction entry => textOf(entry),
            _ => '',
          }),
          '${i + 1}',
        ]);
      }
      for (final MapEntry(key: (:entry, :account, :currency), value: amount) in _sumsOf(
        inFile,
      ).entries) {
        final money = now.names.amount(amount, currency);
        write([
          entry.day.iso,
          _harmless(row.title),
          _harmless(category),
          _harmless(row.suggestion?.name ?? ''),
          // What was for a category isn't in an account, so the row says where the money was.
          _harmless(_isAccount(account) ? now.names.of(account) : row.account),
          _written(amount, isMoney: money.isMoney && hasCents(currency)),
          _harmless(money.called ?? currency),
          _harmless(textOf(entry)),
          '${i + 1}',
        ]);
      }
    }
    final about = filter.isEmpty ? '' : aboutFilter(now, filter, found, today: today).title;
    final name = [
      if (ledger.isNotEmpty) ledger,
      'Transactions',
      if (about.isNotEmpty) about,
    ].join(' ');
    // Without the mark at the start, Excel takes “é” for two letters.
    final bytes = utf8.encode('\ufeff$out');
    return TransactionsFile(
      // A search can be longer than a name of a file.
      '${shortName(name)}.csv',
      bytes,
      count: found.length,
    );
  }

  static bool _isAccount(String account) =>
      account.startsWith('Assets:') || account.startsWith('Liabilities:');

  /// One amount for each account and currency of a transaction.
  static Map<({Transaction entry, String account, String currency}), Decimal> _sumsOf(
    List<FiledPut> puts,
  ) {
    final sums = <({Transaction entry, String account, String currency}), Decimal>{};
    for (final (:entry, :put) in puts) {
      final key = (
        entry: entry,
        // Several categories are one line, as in the list.
        account: _isAccount(put.account) ? put.account : '',
        currency: put.currency,
      );
      sums[key] = (sums[key] ?? Decimal.zero) + put.number;
    }
    return sums;
  }

  /// `-1234.50`, which every program reads as a number.
  static String _written(Decimal amount, {required bool isMoney}) {
    final digits = amount.trimmed;
    return '${isMoney && digits.scale < 2 ? digits.withScale(2) : digits}';
  }

  static final _formula = RegExp(r'^\s*[=+\-@\t\r]');

  /// [text] so that no spreadsheet takes it for a formula, whatever a bank or somebody who paid wrote. See
  /// https://owasp.org/www-community/attacks/CSV_Injection.
  static String _harmless(String text) => _formula.hasMatch(text) ? "'$text" : text;

  static String _quoted(String text) =>
      text.contains(RegExp('[",\r\n]')) ? '"${text.replaceAll('"', '""')}"' : text;
}
