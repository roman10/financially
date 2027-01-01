import 'package:ledger/ledger.dart' show BankText;
import 'package:test/test.dart';
import 'package:views/src/review/guess.dart';

void main() {
  /// What a row of a bank sounds like. Money left, unless the text starts with a plus.
  String? guess(String text) => guessFor(
    BankText.read(text.replaceFirst('+', '')),
    isOut: !text.startsWith('+'),
    mainCurrency: 'SGD',
  );
  void check(Map<String, String?> expected) =>
      expect({for (final text in expected.keys) text: guess(text)?.split(':').last}, expected);

  test('names that everybody here knows, also of several words', () {
    check({
      'YA KUN KAYA - OWL HILL': 'Eating-Out',
      'OLD CHANG KEE-FINCH MRT': null, // Two meanings.
      'NTUC FP - OWL HILL': 'Groceries',
      'NTUC FOODFARE': 'Eating-Out',
      'NTUC INCOME': 'Bills',
      '7-ELEVEN 0123': 'Groceries',
      'SP DIGITAL PTE LTD': 'Bills',
      'SMRT 0123': 'Transport',
      'TAX FREE HERON': 'Shopping',
      'IRAS': 'Tax',
      // Only a part of a name, or in another order.
      'KUN YA': null,
      'OLD HERON KEE': null,
      'GRABBLE': null,
    });
  });

  test('money in is income, and not what the name sells', () {
    check({
      '+DIVIDEND HERON': 'Dividends',
      '+BONUS INTEREST': 'Interest',
      '+GIRO SALARY HERON WORKS': 'Salary',
      '+CASH REBATE': 'Other-Income',
      '+HERON BAKERY': null,
    });
  });

  test('a fee is one whatever it was for, also when it is given back', () {
    check({
      'Fee for: Card transaction of 90 JPY issued by Finch Bakery TOKYO Finch Bakery TOKYO': 'Fees',
      'CARD ANNUAL FEE': 'Fees',
      '+ANNUAL FEE WAIVER': 'Fees',
      'ASSETS SERVICE FEE': 'Fees',
      'HERON SCHOOL FEES': 'Kids',
    });
  });

  test('a card that is used in a country near here was for a trip', () {
    String paid(String currency, String shop) =>
        'Card transaction of 90 $currency issued by $shop CITY $shop CITY';
    check({
      paid('JPY', 'Finch'): 'Travel',
      paid('JPY', 'Finch Hotel'): 'Travel',
      paid('JPY', 'Finch Bakery'): null,
      paid('SGD', 'Finch'): null,
      paid('USD', 'Finch'): null,
    });
  });

  test('the words of the bank don’t count, and what a person typed does', () {
    check({
      'FAST PAYMENT OTHR-0123456789 via PayNow-Mobile to HERON': null,
      'FAST PAYMENT OTHR-lunch via PayNow-Mobile to HERON': 'Eating-Out',
      // The bank cuts names off after 16 letters.
      'FAST PAYMENT OTHR-1 via PayNow-UEN to HERONS RESTAURAN': 'Eating-Out',
      'FAST PAYMENT OTHR-1 via PayNow-UEN to HERON OWL SINGAP': null,
    });
  });
}
