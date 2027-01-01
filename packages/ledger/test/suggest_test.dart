import 'dart:math';

import 'package:ledger/ledger.dart';
import 'package:ledger/src/review/suggest.dart';
import 'package:test/test.dart';

const card = 'Liabilities:Bank:Card', savings = 'Assets:Bank:Savings';
const groceries = 'Expenses:Groceries', food = 'Expenses:Food', rent = 'Expenses:Rent';

var _made = 0;

/// Every shop here is invented.
Choice chose(
  String account,
  String text, {
  String day = '2026-01-10',
  String? payee,
  String amount = '-10.00',
  String bank = card,
}) => Choice(
  id: 'entry ${'${_made++}'.padLeft(6, '0')}',
  day: Day.parse(day),
  text: text,
  payee: payee,
  bankAccount: bank,
  amount: Decimal.parse(amount),
  account: account,
);

/// Enough other choices to show which words come with everything.
final others = [
  for (final (account, shop) in [
    (food, 'NOODLE BAR'),
    (food, 'BLUE KETTLE'),
    ('Expenses:Health', 'TOOTH CLINIC'),
    ('Expenses:Clothes', 'SOCK DRAWER'),
    ('Expenses:Books', 'PAPER MOON'),
    ('Expenses:Travel', 'SLOW TRAINS'),
    ('Expenses:Pets', 'GOLDFISH WORLD'),
  ])
    chose(account, 'POS $shop RIVER MALL HARBOUR CITY HC'),
];

Suggestion? ask(
  Iterable<Choice> choices,
  String text, {
  String? payee,
  String amount = '-12.00',
  String bank = card,
}) =>
    Suggester([...others, ...choices])
        .suggest(text: text, payee: payee, bankAccount: bank, amount: Decimal.parse(amount));

/// The account, with a question mark if it isn't sure.
String? answer(Suggestion? suggestion) =>
    suggestion == null ? null : '${suggestion.account}${suggestion.isSure ? '' : '?'}';

/// One choice a day, all with the same text.
List<Choice> inTurn(List<String> accounts, {String text = 'POS TWO DOORS HARBOUR CITY HC'}) => [
  for (final (i, account) in accounts.indexed)
    chose(account, text, day: '2026-02-${'${i + 1}'.padLeft(2, '0')}'),
];

void main() {
  test('the same shop is known by its words, whatever dates and references come with them', () {
    final choices = [
      chose(groceries, 'POS GREEN BASKET 03/01/26 HARBOUR CITY HC REF 3141592653'),
      chose(
        groceries,
        'POS GREEN BASKET 11/01/26 HARBOUR CITY HC REF A12BC3400DE5',
        day: '2026-01-12',
      ),
    ];
    final found = ask(choices, 'Pos  Green Basket 09/02/26 HARBOUR CITY HC Ref 2718281828')!;
    expect(answer(found), groceries);
    expect(found.basedOn, choices.last);
    for (final other in [
      'POS GREEN BASKET HARBOUR CITY HC REF Q77ABCD12345XY0Z',
      'POS GREEN BASKET HARBOUR CITY HC REF ZZ12345E',
      // A city can be stuck to the number after it.
      'POS GREEN BASKET HARBOUR CITY123456 HC REF',
    ]) {
      expect(answer(ask(choices, other)), groceries, reason: other);
    }
  });

  test('the same payee is known in every form that a bank has for it', () {
    final choices = [
      chose(food, 'FAST PAYMENT OTHR-lunch via PayNow-UEN to GREEN BASKET'),
      chose(food, 'FAST PAYMENT OTHR-0123456789 to GREEN BASKETvia PayNow-UEN'),
    ];
    expect(answer(ask(choices, 'FAST PAYMENT 01234567 ABCD 0123456789OTHR GREEN BASKET')), food);
    // The words of the bank and what was typed don’t make two shops alike.
    expect(ask(choices, 'FAST PAYMENT OTHR-lunch via PayNow-UEN to TIN WHISTLE'), isNull);
    // What a bank took for a payment isn’t for what was bought.
    const paid = 'Card transaction of 9 JPY issued by Green Basket TOKYO Green Basket TOKYO';
    final abroad = [chose(food, paid), chose(food, paid)];
    expect(answer(ask(abroad, paid)), food);
    expect(ask(abroad, 'Fee for: $paid'), isNull);
  });

  test('one earlier choice is not enough to be sure', () {
    final once = [chose(groceries, 'POS GREEN BASKET HARBOUR CITY HC')];
    expect(answer(ask(once, 'POS GREEN BASKET HARBOUR CITY HC')), '$groceries?');
  });

  test('another branch of a known shop is suggested, and a neighbour of one is not', () {
    final choices = [
      for (final (i, branch) in ['HILL STREET', 'OLD PORT', 'STATION'].indexed)
        chose(
          groceries,
          'POS GREEN BASKET FOODS $branch HARBOUR CITY HC',
          day: '2026-02-0${i + 1}',
        ),
    ];
    final found = ask(choices, 'POS GREEN BASKET FOODS AIRPORT HARBOUR CITY HC')!;
    expect(answer(found), '$groceries?');
    expect(found.basedOn, choices.last);
    expect(ask(choices, 'POS GREEN BASKET CAR WASH HARBOUR CITY HC'), isNull);
    expect(ask(choices, 'POS LAMP HOUSE HILL STREET HARBOUR CITY HC'), isNull);
    expect(ask(choices, 'POS LAMP HOUSE RIVER MALL HARBOUR CITY HC'), isNull);

    // Nothing in this one is new, so it can be sure.
    const known = 'POS GREEN BASKET FOODS HARBOUR';
    expect(answer(ask(choices, known)), groceries);
    expect(answer(ask(choices, known, amount: '12.00')), '$groceries?');
    expect(answer(ask(choices.skip(1), known)), '$groceries?');
    final paint = chose('Expenses:Home', 'POS GREEN PAINT AND BRUSHES HARBOUR CITY HC');
    expect(answer(ask([...choices, paint], known)), '$groceries?');
  });

  test('a name that was used for two things leads to no answer for another branch', () {
    final choices = [
      chose(groceries, 'POS GREEN BASKET FOODS OLD PORT HARBOUR CITY HC'),
      chose(food, 'POS GREEN BASKET FOODS STATION HARBOUR CITY HC'),
    ];
    expect(ask(choices, 'POS GREEN BASKET FOODS HARBOUR CITY HC'), isNull);
  });

  test('later choices count for more, and an exception does not change the answer', () {
    String? after(List<String> accounts) =>
        answer(ask(inTurn(accounts), 'POS TWO DOORS HARBOUR CITY HC'));
    final usual = List.filled(10, groceries);
    expect(after(usual), groceries);
    expect(after([...usual, food]), '$groceries?');
    expect(after([...usual, food, food]), '$food?');
    // In the end the earlier ones no longer matter.
    expect(after([...usual, ...List.filled(9, food)]), food);
    expect(after([food, groceries, food, groceries, food]), '$food?');
    final found = ask(inTurn([...usual, food]), 'POS TWO DOORS HARBOUR CITY HC')!;
    expect(found.basedOn!.day, '2026-02-10');
  });

  test('the same words in another account, or for money coming in, are weaker', () {
    final choices = [
      ...inTurn(List.filled(3, 'Expenses:Fees:Card'), text: 'SERVICE CHARGE'),
      for (final amount in ['5.00', '6.00'])
        chose('Income:Refunds', 'SERVICE CHARGE', amount: amount),
      for (final amount in ['-1.00', '-2.00'])
        chose('Expenses:Fees:Savings', 'SERVICE CHARGE', amount: amount, bank: savings),
    ];
    expect(ask(choices, 'SERVICE CHARGE')!.account, 'Expenses:Fees:Card');
    expect(ask(choices, 'SERVICE CHARGE', amount: '5.00')!.account, 'Income:Refunds');
    expect(ask(choices, 'SERVICE CHARGE', bank: savings)!.account, 'Expenses:Fees:Savings');

    final shop = inTurn(List.filled(5, groceries));
    const text = 'POS TWO DOORS HARBOUR CITY HC';
    expect(answer(ask(shop, text)), groceries);
    expect(answer(ask(shop, text, bank: savings)), '$groceries?');
    expect(answer(ask(shop, text, amount: '12.00')), '$groceries?');
  });

  test('a number that comes back says who was paid', () {
    final choices = [
      for (final (i, (account, to)) in [
        (rent, '10020030'),
        (rent, '10020030'),
        ('Expenses:Childcare', '55566677'),
        ('Expenses:Childcare', '55566677'),
      ].indexed)
        chose(account, 'TRANSFER TO $to REF 90${i}1234', day: '2026-02-0${i + 1}'),
    ];
    expect(ask(choices, 'TRANSFER TO 10020030 REF 9091234')!.account, rent);
    expect(ask(choices, 'TRANSFER TO 55566677 REF 9091234')!.account, 'Expenses:Childcare');

    final landlord = choices.take(2);
    expect(answer(ask(landlord, 'TRANSFER TO 10020030 REF 9091234')), rent);
    expect(answer(ask(landlord, 'TRANSFER TO 88899900 REF 9091234')), '$rent?');

    // A reference can come back once, for example with a refund.
    final shop = [
      for (final reference in ['9000001', '9000001', '9000002', '9000003', '9000004'])
        chose(groceries, 'POS TWO DOORS REF $reference'),
    ];
    expect(answer(ask(shop, 'POS TWO DOORS REF 9000005')), groceries);
  });

  test('an amount far above the earlier ones is worth a look', () {
    final choices = inTurn(List.filled(4, groceries));
    const text = 'POS TWO DOORS HARBOUR CITY HC';
    expect(answer(ask(choices, text, amount: '-50.00')), groceries);
    expect(answer(ask(choices, text, amount: '-50.01')), '$groceries?');
  });

  test('a payee counts like a text of its own', () {
    final choices = [
      chose(food, 'QR 12345 XQ', payee: 'Corner Café'),
      chose(food, 'QR 67890 ZR', payee: 'Corner Café'),
      ...inTurn(List.filled(3, groceries)),
    ];
    expect(answer(ask(choices, '', payee: 'corner café')), food);
    expect(answer(ask(choices, 'QR 55555 JJ', payee: 'Corner Café')), food);
    expect(answer(ask(choices, 'QR 55555 XQ', payee: 'Corner Café')), food);
    // The two disagree, so it follows the payee and isn't sure.
    const text = 'POS TWO DOORS HARBOUR CITY HC';
    expect(answer(ask(choices, text, payee: 'Corner Café')), '$food?');
    expect(answer(ask(choices, text, payee: 'Somebody New')), groceries);
  });

  test('nothing to go by gives no answer', () {
    const row = 'POS GREEN BASKET HARBOUR CITY HC';
    final empty = Suggester(const []);
    expect(empty.suggest(text: row, bankAccount: card, amount: Decimal.one), isNull);
    final numbersOnly = [chose(rent, '123456'), chose(rent, '')];
    expect(ask(numbersOnly, '123456'), isNull);
    expect(ask(numbersOnly, ''), isNull);
  });

  test('other scripts work too', () {
    final choices = [
      for (final number in ['12345678', '23456789']) chose(food, '消费 小面馆 $number'),
    ];
    expect(answer(ask(choices, '消费 小面馆 87654321')), food);
  });

  group('with many choices', () {
    final random = Random(7);
    const accounts = 40, shops = 2000, places = 30;
    String text(int shop) =>
        'POS SHOP${_letters(shop)} ${_letters(shop % 300)}X PLACE${_letters(random.nextInt(places))} '
        'HARBOUR CITY HC REF ${random.nextInt(1 << 32)}';
    Choice choice() {
      final shop = random.nextInt(shops);
      final account = random.nextInt(20) == 0 ? random.nextInt(accounts) : shop % accounts;
      return chose(
        'Expenses:${_letters(account)}',
        text(shop),
        // Many on one day, so that the id has to decide.
        day: '2026-03-${'${random.nextInt(9) + 1}'.padLeft(2, '0')}',
        payee: random.nextInt(3) == 0 ? 'Shop ${_letters(shop)}' : null,
        amount: '${random.nextInt(9000) - 8000}.25',
        bank: random.nextBool() ? card : savings,
      );
    }

    final choices = [for (var i = 0; i < 10000; i++) choice()];
    final rows = [for (var i = 0; i < 1000; i++) choice()];
    List<(String?, bool)> answers(Iterable<Choice> choices) {
      final suggester = Suggester(choices);
      return [
        for (final Choice(:text, :payee, :bankAccount, :amount) in rows)
          switch (suggester.suggest(
            text: text,
            payee: payee,
            bankAccount: bankAccount,
            amount: amount,
          )) {
            null => (null, false),
            Suggestion(:final basedOn, :final isSure) => (basedOn!.id, isSure),
          },
      ];
    }

    test('their order makes no difference', () {
      final inOrder = answers(choices);
      expect(inOrder.where((answer) => answer.$2), isNotEmpty);
      expect(inOrder.where((answer) => answer.$1 == null), isNotEmpty);
      for (var i = 0; i < 3; i++) {
        expect(answers([...choices]..shuffle(random)), inOrder);
      }
    });

    test('it answers 1,000 rows from 10,000 choices quickly', () {
      final watch = Stopwatch()..start();
      answers(choices);
      // About a tenth of a second. The limit leaves room for a busy computer.
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });
}

/// A number as letters, because numbers aren't words.
String _letters(int number) =>
    [for (final digit in '$number'.codeUnits) String.fromCharCode(digit - 48 + 97)].join();
