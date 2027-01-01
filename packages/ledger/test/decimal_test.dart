import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

void main() {
  Decimal d(String s) => Decimal.parse(s);

  test('keeps the digits it was written with', () {
    for (final s in ['100.00', '-0.050', '0', '7', '-1234567.10']) {
      expect('${d(s)}', s);
    }
    expect('${d('1,234.50')}', '1234.50');
    expect('${d('.5')}', '0.5');
    expect('${d('5.')}', '5');
  });

  test('rejects text that is not a number', () {
    for (final s in ['', '.', '-', '1.2.3', '1e5', 'abc', '--1']) {
      expect(Decimal.tryParse(s), isNull, reason: s);
    }
  });

  test('adds, subtracts and multiplies exactly', () {
    expect('${d('0.1') + d('0.2')}', '0.3');
    expect('${d('100.00') - d('0.5')}', '99.50');
    expect('${d('1.10') * d('3')}', '3.30');
  });

  test('divides to 28 significant digits, half to even', () {
    expect('${d('10') / d('4')}', '2.5');
    expect('${d('100.00') / d('4')}', '25.00');
    expect('${d('1') / d('3')}', '0.${'3' * 28}');
    expect('${d('2') / d('3')}', '0.${'6' * 27}7');
    expect(() => d('1') / Decimal.zero, throwsUnsupportedError);
  });

  test('rounds half to even', () {
    expect('${d('2.345').withScale(2)}', '2.34');
    expect('${d('2.355').withScale(2)}', '2.36');
    expect('${d('-2.5').withScale(0)}', '-2');
    expect('${d('2.5').withScale(3)}', '2.500');
  });

  test('compares by value, not by digits', () {
    expect(d('1.0'), d('1.00'));
    expect(d('1.0').hashCode, d('1.00').hashCode);
    expect(d('0.00').hashCode, Decimal.zero.hashCode);
    expect(d('-1') < d('0.5'), isTrue);
  });

  test('days sort as text and count correctly', () {
    expect(Day.parse('2026/2/8').iso, '2026-02-08');
    expect(Day.tryParse('2026-02-30'), isNull);
    expect(Day.parse('2026-12-31').addDays(1).iso, '2027-01-01');
    expect(Day.parse('2024-03-01').addDays(-1).iso, '2024-02-29');
  });

  test('ids sort in the order they were made, even in the same millisecond', () {
    final ids = IdMaker(now: () => 1000);
    final made = [for (var i = 0; i < 5000; i++) ids.next()];
    expect([...made]..sort(), made);
    expect(made.toSet().length, made.length);
    expect(made.every(IdMaker.isId), isTrue);
  });

  test('ids stay random when the clock is wrong', () {
    expect(IdMaker(now: () => 0).next(), isNot(IdMaker(now: () => 0).next()));
    expect(IdMaker.isId(IdMaker(now: () => -5).next()), isTrue);
  });

  test('ids made from contents are the same everywhere and sort by day', () {
    String of(Object contents, [String? day, int later = 0]) =>
        IdMaker.of(contents, day: day == null ? null : Day.parse(day), later: later);
    // Written out, because ledgers hold these: another way to make them would add rows twice.
    expect(of(['row', 'x', 1], '2026-01-05'), '01ke5q86002zj62x5v3x41sp6k');
    expect(of(['row', 'x', 2], '2026-01-05'), isNot(of(['row', 'x', 1], '2026-01-05')));
    final sorted = [
      of('a'),
      of('b', '1950-01-01', 1),
      of('c', '2026-01-05'),
      of('d', '2026-01-05', 1),
      of('e', '2026-01-06'),
    ];
    expect([...sorted]..sort(), sorted);
    expect(sorted.every(IdMaker.isId), isTrue);
  });

  test('trims zeros at the end of a fraction only', () {
    expect(['1.50', '1.00', '100', '-0.10', '0.00', '100.0'].map((n) => '${d(n).trimmed}'), [
      '1.5',
      '1',
      '100',
      '-0.1',
      '0',
      '100',
    ]);
  });
}
