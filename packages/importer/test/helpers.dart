import 'dart:convert';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/statement.dart';

Uint8List bytesOf(String text) => utf8.encode(text);

/// What was read from a file, one line for each statement, row and problem.
List<String> describe(StatementFile file) => [
  for (final s in file.statements) ...[
    [
      s.account.bank, s.account.ledgerAccount, s.account.number, s.currency, s.proof.name, //
      if (s.missing != null) 'missing ${s.missing}',
    ].join(' '),
    for (final b in s.stated) 'start of ${b.day.iso}: ${b.amount}',
    if (s.undated case final amount?) 'at some moment: $amount',
    for (final r in s.rows) _row(r),
  ],
  for (final p in file.problems) 'line ${p.line} ${p.code}: ${p.message}',
];

String _row(StatementRow r) => [
  r.line == r.endLine ? '${r.line}' : '${r.line}-${r.endLine}',
  r.day.iso,
  if (r.purchased != null) '(${r.purchased!.iso})',
  '${r.amount ?? 'no money'}',
  if (r.foreign case final f?) '(${f.number} ${f.currency})',
  if (r.trade case final t?)
    '[${t.quantity} ${t.commodity}${t.price == null ? '' : ' @ ${t.price}'}'
        '${t.givenBy == null ? '' : ' by ${t.givenBy!.name}'}'
        '${t.heldIn == null ? '' : ' in ${t.heldIn}'}]',
  if (r.reference != null) '#${r.reference}',
  '| ${r.text}',
].join(' ');

/// A small format for tests that need to change one part of it.
String testFormat({
  String id = 'test',
  String top = 'currency = "SGD"',
  String header = '"Date", "Details", "Out", "In"',
  String match = '',
  String find = '',
  String columns = 'money_out = "Out"\nmoney_in = "In"',
  String read = '',
  String tables = '',
}) =>
    '''
id = "$id"
bank = "Test Bank"
account = "Assets:Test"
$top
[match]
header = [$header]
$match
[find]
$find
[columns]
day = "Date"
text = "Details"
$columns
[read]
day = "%Y-%m-%d"
$read
$tables
''';

/// [csv] as [format] reads it.
List<String> readWith(String format, String csv, {String name = 'test.csv'}) =>
    describe(readStatement(name, bytesOf(csv), [Format.parse(format)]));
