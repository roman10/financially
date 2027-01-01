import 'package:importer/src/values.dart';
import 'package:ledger/statement.dart';
import 'package:test/test.dart';

void main() {
  group('numbers', () {
    test('that are read', () {
      const cases = {
        '0': '0',
        '5': '5',
        '1234.50': '1234.50',
        '1,234.50': '1234.50',
        '1,234,567': '1234567',
        '-3.20': '-3.20',
        '+3': '3',
        '.45': '0.45',
        r'$1,011.00': '1011.00',
        r'-$4.99': '-4.99',
        '- 4.50': '-4.50',
        '−4.50': '-4.50',
      };
      for (final MapEntry(key: text, value: number) in cases.entries) {
        expect('${parseNumber(text)}', number, reason: text);
      }
    });

    test('that aren’t', () {
      for (final text in [
        '',
        '-',
        '.',
        '1,23',
        '12,34.00',
        '1.2.3',
        '1 234',
        '(5.00)',
        '5-',
        'x',
      ]) {
        expect(parseNumber(text), isNull, reason: text);
      }
    });

    test('with a decimal comma', () {
      expect('${parseNumber('1.234,50', decimalComma: true)}', '1234.50');
      expect('${parseNumber('0,5', decimalComma: true)}', '0.5');
      expect(parseNumber('1,234.50', decimalComma: true), isNull);
    });
  });

  test('numbers with a word instead of a minus sign', () {
    String? read(String text) => parseNumber(text, minus: 'CR')?.toString();
    expect(read('1,234.50 CR'), '-1234.50');
    expect(read('5.00CR'), '-5.00');
    expect(read('5.00'), '5.00');
    for (final text in ['5.00 DR', '-5.00 CR', 'CR', 'CR 5.00', '5.00 CR CR']) {
      expect(read(text), isNull, reason: text);
    }
  });

  test('numbers in brackets instead of a minus sign', () {
    String? read(String text) => parseNumber(text, minus: '()')?.toString();
    expect(read('(1,234.50)'), '-1234.50');
    expect(read(r'($5.00)'), '-5.00');
    expect(read('5.00'), '5.00');
    for (final text in ['(5.00', '5.00)', '(-5.00)', '()', '((5.00))', '-(5.00)']) {
      expect(read(text), isNull, reason: text);
    }
  });

  group('numbers as a bank writes them', () {
    test('with the sign of a currency before or behind', () {
      const style = NumberStyle(symbol: '£');
      for (final text in ['-£4.50', '£-4.50', '- £4.50', '-4.50', '-4.50 £', '-£ 4.50']) {
        expect('${style.parse(text)}', '-4.50', reason: text);
      }
      for (final text in ['€4.50', '££4.50', '£4.50£', '£']) {
        expect(style.parse(text), isNull, reason: text);
      }
      expect(
        '${const NumberStyle(symbol: '€', decimalComma: true).parse('1.234,50 €')}',
        '1234.50',
      );
      expect('${const NumberStyle(symbol: '£', minus: '()').parse('(£4.50)')}', '-4.50');
      expect('${const NumberStyle(symbol: r'S$').parse(r'S$4.50')}', '4.50');
    });

    test('with a word behind both kinds', () {
      const style = NumberStyle(minus: 'DR', plus: 'CR');
      expect('${style.parse('1,204.50 DR')}', '-1204.50');
      expect('${style.parse('4.50CR')}', '4.50');
      for (final text in ['-4.50 CR', '-4.50 DR', '4.50 CR DR', 'CR']) {
        expect(style.parse(text), isNull, reason: text);
      }
      expect('${const NumberStyle(minus: '-').parse('4.50-')}', '-4.50');
    });

    test('with something else between thousands', () {
      const swiss = NumberStyle(thousands: "'"),
          space = NumberStyle(thousands: ' ', decimalComma: true);
      expect('${swiss.parse("-1'234'567.50")}', '-1234567.50');
      expect('${space.parse('1 234,50')}', '1234.50');
      expect('${space.parse('1\u00a0234,50')}', '1234.50');
      expect(space.parse('12 34,50'), isNull);
      expect(space.parse('1 2345,50'), isNull);
    });
  });

  group('days', () {
    String? read(String pattern, String text) => DayPattern.tryParse(pattern)!.parse(text)?.iso;

    test('that are read', () {
      expect(read('%d %b %Y', '05 Mar 2030'), '2030-03-05');
      expect(read('%d %b %Y', '5  MAR 2030'), '2030-03-05');
      expect(read('%d-%b-%Y', '28-feb-2028'), '2028-02-28');
      expect(read('%d/%m/%Y', '03/04/2030'), '2030-04-03');
      expect(read('%m/%d/%y', '03/04/30'), '2030-03-04');
      expect(read('%m/%d/%y', '03/04/69'), '2069-03-04');
      expect(read('%m/%d/%y', '03/04/70'), '1970-03-04');
      expect(read('%d %B %Y', '1 September 2030'), '2030-09-01');
      expect(read('%Y%m%d', '20300405'), '2030-04-05');
      expect(read('%d %b %Y', '1 Sept 2030'), '2030-09-01');
      expect(read('%d/%m/%Y %t', '03/04/2030 23:59'), '2030-04-03');
      expect(read('%d/%m/%Y %t', '03/04/2030 11:59:01 pm'), '2030-04-03');
      expect(read('%Y-%m-%dT%t', '2030-04-03T23:59:01.123Z'), '2030-04-03');
    });

    test('that aren’t', () {
      expect(read('%d %b %Y', '31 Feb 2030'), isNull);
      expect(read('%d %b %Y', '05 Xyz 2030'), isNull);
      expect(read('%d %b %Y', '05/03/2030'), isNull);
      expect(read('%d %b %Y', '05 Mar 2030 10:00'), isNull);
      expect(read('%d %b %Y', ''), isNull);
      expect(read('%d/%m/%Y %t', '03/04/2030'), isNull);
      expect(read('%d/%m/%Y %t', '03/04/2030 5'), isNull);
      expect(read('%d %B %Y', '1 Sep 2030'), isNull);
      expect(read('%d/%m/%Y', '12/13/2030'), isNull);
    });

    test('without a year are the closest to a day that has one', () {
      String? near(String day, String text) =>
          DayPattern.tryParse('%d %b')!.parse(text, near: Day.parse(day))?.iso;
      expect(near('2031-01-14', '15 DEC'), '2030-12-15');
      expect(near('2031-01-14', '14 Jan'), '2031-01-14');
      expect(near('2030-12-31', '02 Jan'), '2031-01-02');
      expect(near('2032-03-14', '29 Feb'), '2032-02-29');
      // There is none near enough.
      expect(near('2031-03-14', '29 Feb'), isNull);
      // Half a year away on both sides.
      expect(near('2032-07-01', '31 Dec'), isNull);
      expect(DayPattern.tryParse('%d %b')!.parse('02 Jan'), isNull);
    });

    test('a pattern needs a day and a month, and a year at most once', () {
      for (final pattern in ['', '%d %Y', '%d %b %y %Y', '%d %b %m %Y', '%d %q %Y', '%d/%m/%']) {
        expect(DayPattern.tryParse(pattern), isNull, reason: pattern);
      }
    });
  });

  test('names for investments', () {
    expect(commodityName('SGX-5EX'), 'SGX-5EX');
    expect(commodityName('Invented Growth Fund (A)'), 'INVENTED-GROWTH-FUND-A');
    expect(commodityName('5EX'), isNull);
    expect(commodityName('X'), 'X');
    expect(commodityName('True'), isNull);
    expect(commodityName(''), isNull);
  });
}
