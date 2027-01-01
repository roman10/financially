/// Filling in amounts and matching sales to lots. Expected results were checked against Beancount
/// 3.1.0.
library;

import 'package:ledger/src/beancount/parser.dart';
import 'package:ledger/src/book.dart';
import 'package:test/test.dart';

const _accounts = '''
2026-01-01 open Assets:Cash
2026-01-01 open Assets:Bank
2026-01-01 open Assets:Broker
2026-01-01 open Expenses:Food
''';

Book _book(String text) {
  final file = parseBeancount(_accounts + text);
  expect(file.problems, isEmpty);
  return Book.of(file.entries.map((e) => e.value), settings: file.settings.map((s) => s.value));
}

String _show(BookedPosting posting) {
  final BookedPosting(:account, :number, :currency, :lot, :price, :priceCurrency) = posting;
  return [
    '$account $number $currency',
    if (lot != null)
      '{${[lot.cost, lot.currency, lot.day.iso, if (lot.label != null) lot.label].join(' ')}}',
    if (price != null) '@ $price $priceCurrency',
  ].join(' ');
}

/// The postings of the last transaction.
List<String> _last(Book book) => [...book.transactions.last.postings.map(_show)];

List<String> _codes(Book book) => [for (final problem in book.problems) problem.code];

/// Checks what one transaction, written without its first line, is worked out to be.
void _expect(String postings, List<String> expected, {String settings = '', String before = ''}) {
  final book = _book('$settings\n$before\n2026-02-01 * "Test"\n$postings');
  expect(_codes(book), isEmpty);
  expect(_last(book), expected);
}

/// Checks that a transaction is left out, and why.
void _expectLeftOut(String postings, String code, {String before = ''}) {
  final booked = _book(before).transactions.length;
  final book = _book('$before\n2026-02-01 * "Test"\n$postings');
  expect(_codes(book), [code]);
  expect(book.problems.single.entry?.day.iso, '2026-02-01');
  expect(book.transactions, hasLength(booked));
}

void main() {
  group('missing amounts', () {
    test('one empty posting balances every currency', () {
      _expect(
        '''
  Assets:Cash  10.00 USD
  Assets:Bank  5 CAD
  Expenses:Food
''',
        [
          'Assets:Cash 10.00 USD',
          'Expenses:Food -10.00 USD',
          'Assets:Bank 5 CAD',
          'Expenses:Food -5 CAD',
        ],
      );
    });

    test('an empty posting that isn\'t needed disappears', () {
      _expect(
        '''
  Assets:Cash  10.00 USD
  Assets:Bank  -10.00 USD
  Expenses:Food
''',
        ['Assets:Cash 10.00 USD', 'Assets:Bank -10.00 USD'],
      );
    });

    test('each currency can miss one number', () {
      _expect(
        '''
  Assets:Cash  10.00 USD
  Assets:Bank  USD
  Assets:Cash  5 CAD
  Assets:Bank  CAD
''',
        [
          'Assets:Cash 10.00 USD',
          'Assets:Bank -10.00 USD',
          'Assets:Cash 5 CAD',
          'Assets:Bank -5 CAD',
        ],
      );
    });

    test('a missing currency comes from the only other one', () {
      _expect(
        '''
  Assets:Cash  10
  Assets:Bank  -10 USD
''',
        ['Assets:Cash 10 USD', 'Assets:Bank -10 USD'],
      );
    });

    test('or from what the account holds', () {
      _expect(
        '''
  Assets:Cash  -4
  Expenses:Food
''',
        ['Assets:Cash -4 CAD', 'Expenses:Food 4 CAD'],
        before: '''
2026-01-05 * "Cash"
  Assets:Cash  20 CAD
  Assets:Bank  -20 CAD
''',
      );
    });

    test('cost, price and units', () {
      _expect(
        '''
  Assets:Broker  4 HOOL {USD}
  Assets:Cash  -50 USD
''',
        ['Assets:Broker 4 HOOL {12.5 USD 2026-02-01}', 'Assets:Cash -50 USD'],
      );
      _expect(
        '''
  Assets:Broker  -4 HOOL @ USD
  Assets:Cash  50 USD
''',
        ['Assets:Broker -4 HOOL @ 12.5 USD', 'Assets:Cash 50 USD'],
      );
      _expect(
        '''
  Assets:Broker  HOOL {12.5 USD}
  Assets:Cash  -50 USD
''',
        ['Assets:Broker 4 HOOL {12.5 USD 2026-02-01}', 'Assets:Cash -50 USD'],
      );
      _expect(
        '''
  Assets:Broker  HOOL {10 # 20 USD, 2026-01-20}
  Assets:Cash  -60 USD
''',
        ['Assets:Broker 4 HOOL {15 USD 2026-01-20}', 'Assets:Cash -60 USD'],
      );
    });

    test('too little to go on', () {
      _expectLeftOut('''
  Assets:Cash  10 USD
  Assets:Bank
  Expenses:Food
''', BookProblem.severalAmountsMissing);
      _expectLeftOut('''
  Assets:Bank  USD
  Expenses:Food  USD
''', BookProblem.severalAmountsMissing);
      _expectLeftOut('''
  Assets:Cash  10
  Expenses:Food
''', BookProblem.currencyUnclear);
      _expectLeftOut('''
  Assets:Broker  HOOL {{50 USD}}
  Assets:Cash  -50 USD
''', BookProblem.amountNotSolvable);
    });

    test('one currency can fail while the others stay', () {
      final book = _book('''
2026-02-01 * "Test"
  Assets:Cash  10 USD
  Assets:Bank  -10 USD
  Assets:Cash  CAD
  Assets:Bank  CAD
''');
      expect(_codes(book), [BookProblem.severalAmountsMissing]);
      expect(_last(book), ['Assets:Cash 10 USD', 'Assets:Bank -10 USD']);
    });
  });

  group('costs and prices', () {
    test('every way to write them', () {
      for (final (written, booked) in [
        ('{12.00 USD}', '{12.00 USD 2026-02-01}'),
        ('{{48.00 USD}}', '{12.00 USD 2026-02-01}'),
        ('{11.00 # 4.00 USD}', '{12.00 USD 2026-02-01}'),
        ('{12.00 USD, 2026-01-15, "gift"}', '{12.00 USD 2026-01-15 gift}'),
        ('{12.00 USD} @ 13.00 USD', '{12.00 USD 2026-02-01} @ 13.00 USD'),
        ('@ 12.00 USD', '@ 12.00 USD'),
        ('@@ 48.00 USD', '@ 12.00 USD'),
      ]) {
        _expect(
          '''
  Assets:Broker  4 HOOL $written
  Assets:Cash  -48.00 USD
''',
          ['Assets:Broker 4 HOOL $booked', 'Assets:Cash -48.00 USD'],
        );
      }
    });

    test('a total is positive even when selling', () {
      _expect(
        '''
  Assets:Broker  -4 HOOL @@ 48 USD
  Assets:Cash
''',
        ['Assets:Broker -4 HOOL @ 12 USD', 'Assets:Cash 48 USD'],
      );
    });

    test('things that can\'t be right are kept and reported', () {
      for (final (posting, code) in [
        ('4 HOOL @ -12 USD', BookProblem.negativePrice),
        ('-4 HOOL {-12 USD}', BookProblem.negativeCost),
        ('0 HOOL {12 USD}\n  Assets:Broker  48 USD', BookProblem.zeroAmountAtCost),
        ('4 HOOL {12 USD} @ 13 CAD', BookProblem.costPriceCurrenciesDiffer),
      ]) {
        final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  $posting
  Assets:Cash  -48 USD
''');
        expect(_codes(book), [code]);
        expect(book.transactions, hasLength(1));
      }
    });

    test('a price that is worked out is never negative', () {
      final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  4 HOOL @ USD
  Assets:Cash  50 USD
''');
      expect(_codes(book), [BookProblem.notBalanced]);
      expect(_last(book).first, 'Assets:Broker 4 HOOL @ 12.5 USD');
    });

    test('a total price needs an amount', () {
      final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  HOOL @@ 48 USD
  Assets:Cash  -48 USD
''');
      expect(_codes(book), [BookProblem.totalPriceWithoutAmount, BookProblem.notBalanced]);
      expect(_last(book), ['Assets:Cash -48 USD']);
    });

    test('a total price without an amount is ignored, along with its currency', () {
      for (final (price, currency) in [('@@ USD', 'USD'), ('@@ 4 USD', 'CAD')]) {
        final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  HOOL {10 $currency, 2026-01-15} $price
  Assets:Cash  -50 $currency
''');
        expect(_codes(book), [BookProblem.totalPriceWithoutAmount]);
        expect(_last(book).first, 'Assets:Broker 5 HOOL {10 $currency 2026-01-15}');
      }
      // The cost has no currency of its own, so it takes the one the rest balances in.
      final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  HOOL {10, 2026-01-15} @@ 4 USD
  Assets:Cash  -50 CAD
''');
      expect(_codes(book), [BookProblem.totalPriceWithoutAmount]);
      expect(_last(book).first, 'Assets:Broker 5 HOOL {10 CAD 2026-01-15}');
    });
  });

  group('tolerance', () {
    void check(String first, String second, {required bool balances, String settings = ''}) {
      final book = _book('''
$settings
2026-02-01 * "Test"
  Assets:Cash  $first
  Assets:Bank  $second
''');
      expect(_codes(book), balances ? isEmpty : [BookProblem.notBalanced]);
      expect(book.transactions, hasLength(1), reason: 'It is kept either way');
    }

    test('is half of the last digit written', () {
      check('5.005 USD', '-5.00 USD', balances: true);
      check('5.0051 USD', '-5.00 USD', balances: false);
      check('5.1 USD', '-5 USD', balances: false);
      check('5.1 USD', '-5.0 USD', balances: false);
      check('5.05 USD', '-5.0 USD', balances: true);
    });

    test('is nothing for whole numbers', () {
      check('1 HOOL @ 5.01 USD', '-5 USD', balances: false);
    });

    test('follows the options', () {
      const multiplier = 'option "inferred_tolerance_multiplier" "1.1"';
      check('5.011 USD', '-5.00 USD', balances: true, settings: multiplier);
      const byDefault = 'option "inferred_tolerance_default" "USD:0.02"';
      check('5.02 USD', '-5 USD', balances: true, settings: byDefault);
      check('5.02 CAD', '-5 CAD', balances: false, settings: byDefault);
      const forAll = 'option "inferred_tolerance_default" "*:0.02"';
      check('1 HOOL @ 5.02 CAD', '-5 CAD', balances: true, settings: forAll);
    });

    test('can come from the cost', () {
      const fromCost = 'option "infer_tolerance_from_cost" "TRUE"';
      check('1.01 HOOL {10 USD}', '-10.05 USD', balances: false);
      check('1.01 HOOL {10 USD}', '-10.05 USD', balances: true, settings: fromCost);
      check('1.01 HOOL @ 10 USD', '-10.05 USD', balances: true, settings: fromCost);
      check('1.01 HOOL {1000 USD}', '-1010.51 USD', balances: false, settings: fromCost);
    });

    test('rounds amounts that are filled in', () {
      for (final (other, filledIn) in [
        ('0.10 USD', '-12.45'), // 12.44556
        ('0.1 USD', '-12.4'), // 12.44556
        ('1 USD', '-13.34556'),
      ]) {
        final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  1 HOOL @ 12.34556 USD
  Assets:Cash  $other
  Assets:Bank
''');
        expect(_codes(book), isEmpty);
        expect(_last(book).last, 'Assets:Bank $filledIn USD');
      }
    });

    test('ignores the digits of amounts that are filled in', () {
      final book = _book('''
2026-02-01 * "Test"
  Assets:Broker  1 HOOL @ 5.003 USD
  Assets:Bank  -5 USD
  Assets:Bank  USD @ 2 CAD
  Assets:Cash  -7 CAD
''');
      expect(_last(book)[2], 'Assets:Bank 3.5 USD @ 2 CAD');
      expect(_codes(book), [BookProblem.notBalanced]);
    });

    test('doesn\'t round when the tolerance has many digits', () {
      _expect(
        '''
  Assets:Broker  1 HOOL @ 1234.56789 USD
  Assets:Bank
''',
        ['Assets:Broker 1 HOOL @ 1234.56789 USD', 'Assets:Bank -1234.56789 USD'],
        settings: 'option "inferred_tolerance_default" "USD:0.50005"',
      );
    });

    test('rounds to tens when the tolerance is that large', () {
      _expect(
        '''
  Assets:Broker  1 HOOL @ 1234.56 USD
  Assets:Bank
''',
        ['Assets:Broker 1 HOOL @ 1234.56 USD', 'Assets:Bank -1230 USD'],
        settings: 'option "inferred_tolerance_default" "USD:5"',
      );
    });
  });

  group('sales', () {
    String ledger(String method, String sale) =>
        '''
2026-01-01 open Assets:Shares "$method"
2026-01-02 * "Buy"
  Assets:Shares  5 HOOL {10 USD}
  Assets:Cash
2026-01-03 * "Buy"
  Assets:Shares  3 HOOL {12 USD, "bonus"}
  Assets:Cash
2026-01-04 * "Buy"
  Assets:Shares  5 HOOL {11 USD}
  Assets:Cash
2026-02-01 * "Sell"
  Assets:Shares  $sale
  Assets:Cash
''';

    void sells(String method, String sale, List<String> expected) {
      final book = _book(ledger(method, sale));
      expect(_codes(book), isEmpty, reason: '$method $sale');
      expect(
        [
          for (final posting in book.transactions.last.postings)
            if (posting.lot case final lot?) '${posting.number} at ${lot.cost} ${lot.day.iso}',
        ],
        expected,
        reason: '$method $sale',
      );
    }

    void fails(String method, String sale, String code) {
      final book = _book(ledger(method, sale));
      expect(_codes(book), [code], reason: '$method $sale');
      expect(book.transactions, hasLength(3));
    }

    test('match by cost, date, label or total', () {
      for (final method in ['STRICT', 'STRICT_WITH_SIZE', 'FIFO', 'LIFO', 'HIFO']) {
        for (final match in [
          '{12 USD}',
          '{12.00 USD}',
          '{2026-01-03}',
          '{"bonus"}',
          '{12 USD, 2026-01-03, "bonus"}',
          '{{24 USD}}',
        ]) {
          sells(method, '-2 HOOL $match', ['-2 at 12 2026-01-03']);
        }
        fails(method, '-2 HOOL {13 USD}', BookProblem.noMatchingLot);
        fails(method, '-2 HOOL {12 USD, 2026-01-02}', BookProblem.noMatchingLot);
        fails(method, '-4 HOOL {12 USD}', BookProblem.notEnoughHeld);
      }
    });

    test('STRICT needs one match, or all of them', () {
      fails('STRICT', '-5 HOOL {}', BookProblem.ambiguousLots);
      fails('STRICT', '-14 HOOL {}', BookProblem.ambiguousLots);
      sells('STRICT', '-13 HOOL {}', [
        '-5 at 10 2026-01-02',
        '-3 at 12 2026-01-03',
        '-5 at 11 2026-01-04',
      ]);
    });

    test('STRICT_WITH_SIZE also takes the oldest lot of the same size', () {
      sells('STRICT_WITH_SIZE', '-5 HOOL {}', ['-5 at 10 2026-01-02']);
      sells('STRICT_WITH_SIZE', '-3 HOOL {}', ['-3 at 12 2026-01-03']);
      fails('STRICT_WITH_SIZE', '-4 HOOL {}', BookProblem.ambiguousLots);
    });

    test('FIFO, LIFO and HIFO take lots in order', () {
      sells('FIFO', '-6 HOOL {}', ['-5 at 10 2026-01-02', '-1 at 12 2026-01-03']);
      sells('LIFO', '-6 HOOL {}', ['-5 at 11 2026-01-04', '-1 at 12 2026-01-03']);
      sells('HIFO', '-6 HOOL {}', ['-3 at 12 2026-01-03', '-3 at 11 2026-01-04']);
      for (final method in ['FIFO', 'LIFO', 'HIFO']) {
        fails(method, '-14 HOOL {}', BookProblem.notEnoughHeld);
      }
    });

    test('NONE never matches', () {
      sells('NONE', '-6 HOOL {12 USD}', ['-6 at 12 2026-02-01']);
    });

    test('AVERAGE and merging aren\'t supported', () {
      fails('AVERAGE', '-1 HOOL {}', BookProblem.averageNotSupported);
      final merged = _book(ledger('FIFO', '-1 HOOL {*}'));
      expect(_codes(merged), [BookProblem.mergeNotSupported]);
      expect(_show(merged.transactions.last.postings.first), contains('{10 USD 2026-01-02}'));
    });

    test('the ledger\'s method applies where an account has none', () {
      const text = '''
option "booking_method" "LIFO"
2026-01-02 * "Buy"
  Assets:Broker  5 HOOL {10 USD}
  Assets:Cash
2026-01-03 * "Buy"
  Assets:Broker  5 HOOL {12 USD}
  Assets:Cash
2026-02-01 * "Sell"
  Assets:Broker  -1 HOOL {}
  Assets:Cash
''';
      expect(_last(_book(text)).first, 'Assets:Broker -1 HOOL {12 USD 2026-01-03}');
    });

    test('see what earlier sales in the transaction took, but not what it bought', () {
      final twice = _book(ledger('FIFO', '-4 HOOL {}\n  Assets:Shares  -2 HOOL {}'));
      expect(
        [for (final posting in twice.transactions.last.postings) '${posting.number}'],
        ['-4', '-1', '-1', '62'],
      );
      final swap = _book(ledger('FIFO', '2 HOOL {9 USD}\n  Assets:Shares  -2 HOOL {9 USD}'));
      expect(_codes(swap), [BookProblem.noMatchingLot]);
    });

    test('buying back closes a short position', () {
      final book = _book('''
2026-01-02 * "Short"
  Assets:Broker  -5 HOOL {10 USD}
  Assets:Cash
2026-02-01 * "Cover"
  Assets:Broker  3 HOOL {}
  Assets:Cash
''');
      expect(_codes(book), isEmpty);
      expect(_last(book), ['Assets:Broker 3 HOOL {10 USD 2026-01-02}', 'Assets:Cash -30 USD']);
    });

    test('a posting points back to what was written', () {
      final book = _book(ledger('FIFO', '-6 HOOL {}'));
      final [first, second, cash] = book.transactions.last.postings;
      expect(first.source, same(second.source));
      expect(cash.source?.account, 'Assets:Cash');
    });
  });
}
