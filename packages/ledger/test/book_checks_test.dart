/// Pads, balances, accounts and settings. Expected results were checked against Beancount 3.1.0.
library;

import 'package:ledger/src/beancount/parser.dart';
import 'package:ledger/src/book.dart';
import 'package:ledger/src/day.dart';
import 'package:ledger/src/model.dart';
import 'package:test/test.dart';

const _accounts = '''
2026-01-01 open Assets:Bank
2026-01-01 open Assets:Bank:Savings
2026-01-01 open Assets:Banking
2026-01-01 open Expenses:Food
2026-01-01 open Equity:Opening
''';

Book _book(String text) {
  final file = parseBeancount(text);
  return Book.of(file.entries.map((e) => e.value), settings: file.settings.map((s) => s.value));
}

List<String> _codes(Book book) => [for (final problem in book.problems) problem.code];

void _expect(String text, List<String> codes) =>
    expect(_codes(_book('$_accounts$text')), codes, reason: text);

void main() {
  group('balances', () {
    const spend = '''
2026-01-05 * "Lunch"
  Assets:Bank:Savings  -10.00 USD
  Expenses:Food
''';

    test('are checked at the start of the day', () {
      _expect('$spend\n2026-01-05 balance Assets:Bank:Savings 0 USD', []);
      _expect('$spend\n2026-01-06 balance Assets:Bank:Savings -10 USD', []);
      _expect('$spend\n2026-01-06 balance Assets:Bank:Savings 0 USD', [BookProblem.balanceWrong]);
    });

    test('cover sub-accounts, but not accounts that only start the same', () {
      _expect('$spend\n2026-01-06 balance Assets:Bank -10 USD', []);
      _expect('''
2026-01-05 * "Lunch"
  Assets:Banking  -10.00 USD
  Expenses:Food
2026-01-06 balance Assets:Bank 0 USD
''', []);
    });

    test('allow one of the last digit, or what is written', () {
      for (final (balance, isRight) in [
        ('-10.01', true),
        ('-10.02', false),
        ('-10.1', true),
        ('-10.2', false),
        ('-11', false),
        ('-11 ~ 1', true),
        ('-11 ~ 0.9', false),
        ('-10.01 ~ 0', false),
      ]) {
        _expect('$spend\n2026-01-06 balance Assets:Bank:Savings $balance USD', [
          if (!isRight) BookProblem.balanceWrong,
        ]);
      }
    });

    test('add up lots of the same commodity', () {
      _expect('''
2026-01-05 * "Buy"
  Assets:Bank  2 HOOL {10 USD}
  Assets:Bank  3 HOOL {11 USD}
  Equity:Opening
2026-01-06 balance Assets:Bank 5 HOOL
''', []);
    });

    test('that are wrong for one reason show it once', () {
      final gaps = _book('''
2026-01-01 balance Assets:Bank 5.00 USD
2026-01-02 balance Assets:Bank 5.01 USD
2026-01-03 balance Assets:Bank 0.00 USD
2026-01-04 balance Assets:Bank 0.01 USD
2026-01-05 balance Assets:Bank -3.00 USD
2026-01-05 balance Assets:Bank:Savings 0.00 USD
''').gaps;
      expect(
        [for (final g in gaps) (g.account, g.from?.iso, g.to.iso, '${g.missing}')],
        [
          ('Assets:Bank', null, '2026-01-01', '5.00'),
          ('Assets:Bank', '2026-01-02', '2026-01-03', '-5.01'),
          ('Assets:Bank', '2026-01-04', '2026-01-05', '-3.00'),
        ],
      );
    });

    test('can\'t disagree on the same day', () {
      _expect(
        '''
2026-01-06 balance Assets:Bank 0 USD
2026-01-06 balance Assets:Bank 1 USD
''',
        [BookProblem.balanceWrong, BookProblem.balancesDisagree],
      );
    });
  });

  group('pads', () {
    /// Every posting a pad created.
    List<String> padded(Book book) => [
      for (final transaction in book.transactions)
        if (transaction.entry is Pad)
          for (final BookedPosting(:account, :number, :currency) in transaction.postings)
            '${transaction.day.iso} $account $number $currency',
    ];

    test('fill the gap to the next balance', () {
      final book = _book('''
$_accounts
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-05 * "Lunch"
  Assets:Bank  -10 USD
  Expenses:Food
2026-01-06 balance Assets:Bank 90 USD
''');
      expect(_codes(book), isEmpty);
      expect(padded(book), [
        '2026-01-02 Assets:Bank 100 USD',
        '2026-01-02 Equity:Opening -100 USD',
      ]);
      expect(book.transactions.first.entry, isA<Pad>());
      expect(book.transactions.first.postings.first.source, isNull);
    });

    test('fill each currency once', () {
      final book = _book('''
$_accounts
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-06 balance Assets:Bank 90 USD
2026-01-06 balance Assets:Bank 70 CAD
2026-01-07 balance Assets:Bank 80 USD
''');
      expect(_codes(book), [BookProblem.balanceWrong]);
      expect(padded(book), [
        '2026-01-02 Assets:Bank 90 USD',
        '2026-01-02 Equity:Opening -90 USD',
        '2026-01-02 Assets:Bank 70 CAD',
        '2026-01-02 Equity:Opening -70 CAD',
      ]);
    });

    test('count what sub-accounts hold', () {
      final book = _book('''
$_accounts
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-05 * "Lunch"
  Assets:Bank:Savings  -10 USD
  Expenses:Food
2026-01-06 balance Assets:Bank 90 USD
''');
      expect(_codes(book), isEmpty);
      expect(padded(book).first, '2026-01-02 Assets:Bank 100 USD');
    });

    test('that do nothing are reported', () {
      _expect('2026-01-02 pad Assets:Bank Equity:Opening', [BookProblem.padUnused]);
      _expect(
        '''
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-06 balance Assets:Bank 0 USD
''',
        [BookProblem.padUnused],
      );
      // The second pad takes over from the first.
      final book = _book('''
$_accounts
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-03 pad Assets:Bank Equity:Opening
2026-01-06 balance Assets:Bank 90 USD
''');
      expect(_codes(book), [BookProblem.padUnused]);
      expect(book.problems.single.entry?.day.iso, '2026-01-02');
      expect(padded(book).first, '2026-01-03 Assets:Bank 90 USD');
    });

    test('can\'t give lots a cost', () {
      final book = _book('''
$_accounts
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-03 * "Buy"
  Assets:Bank  2 HOOL {10 USD}
  Equity:Opening
2026-01-06 balance Assets:Bank 5 HOOL
''');
      expect(_codes(book), [BookProblem.padAtCost]);
      expect(padded(book).first, '2026-01-02 Assets:Bank 3 HOOL');
    });
  });

  group('accounts', () {
    String use(String day, [String account = 'Assets:Wallet', String currency = 'USD']) =>
        '''
$day * "Lunch"
  $account  -10 $currency
  Expenses:Food
''';

    test('must be open', () {
      const open = '2026-01-03 open Assets:Wallet\n2026-01-10 close Assets:Wallet\n';
      _expect(use('2026-01-03'), [BookProblem.accountNotOpen]);
      _expect(open + use('2026-01-02'), [BookProblem.accountUsedBeforeOpen]);
      _expect(open + use('2026-01-03'), []);
      _expect(open + use('2026-01-10'), []);
      _expect(open + use('2026-01-11'), [BookProblem.accountUsedAfterClose]);
      _expect('$open\n2026-01-11 balance Assets:Wallet 0 USD', []);
      _expect('$open\n2026-01-02 balance Assets:Wallet 0 USD', [BookProblem.accountUsedBeforeOpen]);
    });

    test('still count when they aren\'t', () {
      final book = _book(_accounts + use('2026-01-03'));
      expect('${book.balances()['Assets:Wallet']}', '{USD: -10}');
    });

    test('can open again after closing, which is reported', () {
      const twice = '''
2026-01-03 open Assets:Wallet
2026-01-10 close Assets:Wallet
2026-01-20 open Assets:Wallet
''';
      _expect(twice, [BookProblem.accountOpenedTwice]);
      _expect(twice + use('2026-01-11'), [
        BookProblem.accountUsedAfterClose,
        BookProblem.accountOpenedTwice,
      ]);
      _expect(twice + use('2026-01-21'), [BookProblem.accountOpenedTwice]);
    });

    test('close once, if open', () {
      _expect('2026-01-10 close Assets:Bank\n2026-01-11 close Assets:Bank', [
        BookProblem.accountClosedTwice,
      ]);
      _expect('2026-01-10 close Assets:Wallet', [BookProblem.accountNotOpen]);
    });

    test('hold only the currencies they allow', () {
      const open = '2026-01-01 open Assets:Wallet USD, CAD\n';
      _expect(open + use('2026-01-03', 'Assets:Wallet', 'CAD'), []);
      _expect(open + use('2026-01-03', 'Assets:Wallet', 'EUR'), [BookProblem.currencyNotAllowed]);
      _expect('$open\n2026-01-03 balance Assets:Wallet 0 EUR', [BookProblem.currencyNotAllowed]);
    });

    test('start with one of the five types, which can be renamed', () {
      const text = '''
option "name_assets" "Vermögen"
2026-01-01 open Vermögen:Bank
2026-01-01 open Expenses:Food
2026-01-03 * "Lunch"
  Vermögen:Bank  -10 USD
  Expenses:Food
''';
      expect(_codes(_book(text)), isEmpty);
      final wrong = _book('$text\n2026-01-01 open Assets:Bank');
      expect(_codes(wrong), [BookProblem.accountTypeUnknown]);
    });

    test('commodities are declared once', () {
      _expect('2026-01-01 commodity USD\n2026-01-02 commodity USD', [
        BookProblem.commodityDeclaredTwice,
      ]);
    });
  });

  group('settings', () {
    test('each plugin is reported', () {
      final book = _book('plugin "tools.one"\nplugin "tools.two" "x"\n$_accounts');
      expect(_codes(book), [BookProblem.pluginIgnored, BookProblem.pluginIgnored]);
      expect(book.problems.first.message, contains('tools.one'));
    });

    test('values that make no sense are reported and ignored', () {
      for (final option in [
        '"booking_method" "fifo"',
        '"inferred_tolerance_multiplier" "half"',
        '"inferred_tolerance_default" "0.01"',
        '"name_assets" "my money"',
      ]) {
        expect(
          _codes(_book('option $option\n${_accounts}2026-01-03 balance Assets:Bank 0 USD')),
          contains(BookProblem.optionInvalid),
          reason: option,
        );
      }
      final open = Open(Head(Day(2026, 1, 1)), 'Assets:Shares', booking: 'BEST');
      expect(_codes(Book.of([open])), [BookProblem.bookingMethodUnknown]);
    });

    test('raw processing leaves out pads and balances', () {
      const text =
          '''
$_accounts
2026-01-02 pad Assets:Bank Equity:Opening
2026-01-06 balance Assets:Bank 90 USD
''';
      final raw = _book('option "plugin_processing_mode" "raw"\n$text');
      expect(_codes(raw), isEmpty);
      expect(raw.transactions, isEmpty);
      final unknown = _book('option "plugin_processing_mode" "RAW"\n$text');
      expect(_codes(unknown), [BookProblem.optionInvalid]);
      expect(unknown.transactions, hasLength(1));
    });

    test('text that isn\'t understood is reported once and counts for nothing', () {
      final day = Day.parse('2026-01-03');
      final book = Book.of(
        [Raw(Head(day), '2026-01-03 * "Lunch"\n  Assets:Bank  1 USD USD')],
        settings: [const RawSetting('option "title"')],
      );
      expect(_codes(book), [BookProblem.settingIgnored, BookProblem.entryIgnored]);
      expect(book.transactions, isEmpty);
    });
  });

  test('entries can come in any order', () {
    final file = parseBeancount('''
2026-01-06 balance Assets:Bank 90 USD
2026-01-05 * "Lunch"
  Assets:Bank  -10 USD
  Expenses:Food
2026-01-02 pad Assets:Bank Equity:Opening
$_accounts
''');
    final entries = [for (final entry in file.entries) entry.value];
    expect(_codes(Book.of(entries)), isEmpty);
    expect(_codes(Book.of(entries.reversed)), isEmpty);
  });
}
