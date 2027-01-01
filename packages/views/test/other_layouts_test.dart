import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/views.dart';

import '../../importer/test/other_layouts.dart';

/// A ledger on a computer that has no formats yet, also not those that come with the app.
class _Bare extends LedgerNow {
  _Bare() : super(Ledger.inMemory());

  @override
  List<Format> formats() => const [];
}

/// What the app makes of files with a layout that it doesn't know, before and after a person says yes.
void main() {
  final now = _Bare();
  tearDownAll(() => now.ledger.close());

  Future<LayoutAsked?> ask(String name, Uint8List bytes) async {
    final file = FileLeft(name, const [], isUnknown: true, table: TableFile.of(name, bytes));
    return (await LayoutAsked.among([file], now)).asked.singleOrNull;
  }

  LayoutShown shown(LayoutAsked asked, {bool? isSpent}) {
    final (:currency, :isOwed, :day, isSpent: _) = LayoutShownQuery.firstAnswer(asked);
    return LayoutShownQuery(asked, (
      currency: currency,
      isOwed: isOwed,
      day: day.isEmpty ? asked.days.first.pattern : day,
      isSpent: isSpent,
    ), today: Day(2030, 6, 15)).answer(now);
  }

  List<StatementRow> rowsOf(Iterable<Statement> statements) => [
    for (final Statement(:rows) in statements) ...rows,
  ];
  Decimal sumOf(Iterable<StatementRow> rows) =>
      rows.map((row) => row.amount ?? Decimal.zero).fold(Decimal.zero, (sum, of) => sum + of);

  List<StatementRow> read(String name, Uint8List bytes, Labels labels) {
    final Labelled(:read, :needs) = readLabelled(
      name,
      bytes,
      labels.changed(bank: 'Example Bank'),
      id: 'own.x',
    );
    expect(needs, isEmpty);
    return rowsOf(read!.statements);
  }

  /// The rows once a person has said yes, and which way money went if that is asked. [sum] is what they
  /// know that it comes to.
  List<StatementRow> readRight(String name, Uint8List bytes, LayoutAsked asked, Decimal sum) {
    final first = shown(asked), rows = read(name, bytes, first.labels);
    if (sumOf(rows) == sum) return rows;
    expect(first.payment, isNotNull, reason: 'nobody could notice that it is wrong');
    final other = [
      for (final isSpent in [true, false]) read(name, bytes, shown(asked, isSpent: isSpent).labels),
    ];
    return other.firstWhere((rows) => sumOf(rows) == sum, orElse: () => rows);
  }

  group('a layout that banks use is read', () {
    for (final MapEntry(key: name, value: (:csv, :rows, :sum, :last)) in otherLayouts.entries) {
      test(name, () async {
        final bytes = utf8.encode(csv), asked = await ask('$name.csv', bytes);
        expect(asked, isNotNull);
        final found = readRight('$name.csv', bytes, asked!, Decimal.parse(sum));
        expect((found.length, '${sumOf(found)}'), (rows, sum));
        expect(found.last.text, last);
        expect({for (final row in found) row.day.start.year}, {2030});
      });
    }
  });

  for (final MapEntry(key: name, value: csv) in unsureLayouts.entries) {
    test('nothing is guessed about $name', () async {
      expect(await ask('$name.csv', utf8.encode(csv)), isNull);
    });
  }

  // Whatever it says about files of banks that it knows can be compared with what they really hold.
  test('what it guesses about files of real layouts is right', () async {
    final left = <String>[];
    final files = [
      for (final file in Directory('../importer/test/fixtures').listSync())
        // Stripe has its fees in a column that nobody can point at.
        if (file is File && p.extension(file.path) == '.csv' && !file.path.contains('stripe')) file,
    ]..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = p.basename(file.path), bytes = file.readAsBytesSync();
      final asked = await ask(name, bytes);
      if (asked == null) {
        left.add(p.basenameWithoutExtension(name));
        continue;
      }
      final real = rowsOf(readStatement(name, bytes, builtInFormats()).statements);
      final found = readRight(name, bytes, asked, sumOf(real));
      expect(sumOf(found), sumOf(real), reason: name);
      expect({for (final row in found) row.day}, {for (final row in real) row.day}, reason: name);
    }
    expect(left, [
      // Two cards.
      'sg.ocbc.card',
      // Units of investments, and what came of them.
      'sg.ocbc.securities',
      'us.morgan-stanley.releases',
      'us.morgan-stanley.releases.v2',
      'us.morgan-stanley.wires',
      'us.morgan-stanley.withdrawals',
    ]);
  });
}
