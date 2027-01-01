import 'package:ledger/ledger.dart';
import 'package:test/test.dart';
import 'package:views/views.dart';

import 'files.dart';

void main() {
  late Ledger ledger;
  setUp(() => ledger = Ledger.inMemory());
  tearDown(() => ledger.close());

  void import(List<StatementFile> files) => ledger.importStatements(files);
  void kestrel(List<(String, String, String)> rows) =>
      import([bankFile('Kestrel', '700001234', rows)]);
  Review review([Month? month]) => ReviewQuery(month).answer(LedgerNow(ledger));
  T make<T>(LedgerChange<T> change) => change.make(LedgerNow(ledger), (_) {}) as T;
  Purpose purpose(String name) => [
    ...review().purposes.spending,
    ...review().purposes.income,
    ...review().purposes.accounts,
  ].singleWhere((purpose) => purpose.name == name);
  Message file(Asked asked, String name) =>
      make(FileAnswers([FiledAs.of(asked as AskedFor, purpose(name))]));

  /// Each question on one line, as the list has it.
  List<String> listed(Iterable<Asked> asked) => [
    for (final asked in asked) '${asked.title} | ${asked.subtitle}',
  ];
  String accountOf(String text, String day) => ledger.entries
      .whereType<Transaction>()
      .singleWhere((entry) => entry.narration == text && entry.day.iso == '2030-$day')
      .postings
      .last
      .account;

  test('a month is asked about in as few questions as it can be', () {
    kestrel([
      ('02-20', '-3.00', 'FINCH 77'),
      ('03-01', '-4.00', 'FINCH 12 '),
      ('03-02', '-5.00', 'FINCH 13'),
      ('03-02', '6.00', 'FINCH 14'),
      ('03-03', '-7.00', 'HERON'),
      ('03-04', '-8.00', 'WREN BAKERY'),
      ('03-05', '-9.00', 'OWL TAXI'),
      ('03-06', '-9.50', 'OWL TAXI'),
      ('03-07', '-20.00', 'ATM 4 OWL ROAD'),
    ]);

    final Review(:month, :asked, :older, :newer, :next) = review();
    expect((month, older, newer), (Month(2030, 3), Month(2030, 2), null));
    expect(next, (month: Month(2030, 2), questions: 1));
    expect(listed(asked), [
      'Guesses | 4 transactions',
      'FINCH | 2 times, S\$9.00, Kestrel •••• 1234',
      'HERON | S\$7.00, Kestrel •••• 1234',
      'FINCH 14 | S\$6.00, Kestrel •••• 1234',
    ]);
    // The sidebar says the same.
    expect(questionsByMonth(LedgerNow(ledger)), {Month(2030, 3): 4, Month(2030, 2): 1});

    final guessed = asked.first as AskedAll;
    expect(guessed.question, 'Are these 4 guesses right?');
    // It is said once for all of them.
    expect(guessed.explanation, startsWith('You haven’t filed anything like these yet'));
    expect(guessed.parts.map(guessed.reasonFor), everyElement(isNull));
    expect(
      [
        for (final (purpose, parts) in guessed.byPurpose)
          for (final part in parts) '${purpose.name}: ${part.title}',
      ],
      ['Transport: OWL TAXI', 'Cash: ATM 4 OWL ROAD', 'Eating out: WREN BAKERY'],
    );
    expect(asked[1].question, 'What were these from “FINCH” for?');
    expect(asked[3].question, 'What was the money from “FINCH 14”?');
  });

  test('what was answered is left out at once, and one of many can be asked by itself', () {
    kestrel([
      ('03-04', '-8.00', 'WREN BAKERY'),
      ('03-05', '-9.00', 'OWL TAXI'),
      ('03-06', '-9.50', 'OWL TAXI'),
      ('03-07', '-6.00', 'HERON PIZZA'),
    ]);
    final shown = review(), all = shown.asked.single as AskedAll;
    final owl = all.parts.first;
    expect(owl.rows, hasLength(2));

    expect(listed(shown.left(answered: {owl.rows.last.entryId})), ['Guesses | 3 transactions']);
    final apart = shown.left(apart: {owl.id});
    expect(listed(apart), [
      'Guesses | 2 transactions',
      'OWL TAXI | 2 times, S\$18.50, Kestrel •••• 1234',
    ]);
    // One guess is no longer many.
    expect(
      shown.left(apart: {owl.id}, answered: {all.parts.last.id}),
      everyElement(isA<AskedFor>()),
    );
    expect(shown.left(answered: all.entryIds.toSet()), isEmpty);
  });

  group('One of many that is changed', () {
    /// The only list of the newest month, with [changes] from what is in it to something else.
    AskedAll changed(Map<String, Purpose> changes, {Set<String> apart = const {}}) {
      final shown = review();
      return shown
          .left(
            apart: apart,
            changes: {
              for (final asked in shown.asked.whereType<AskedAll>())
                for (final part in asked.parts)
                  if (changes[part.title] case final to?)
                    for (final id in part.entryIds)
                      id: (proposed: part.proposal!.purpose, purpose: to),
            },
          )
          .whereType<AskedAll>()
          .single;
    }

    test('stays where it is, and the question says so', () {
      kestrel([('03-04', '-8.00', 'WREN BAKERY'), ('03-05', '-9.00', 'OWL TAXI')]);
      final before = changed(const {}), after = changed({'WREN BAKERY': purpose('Groceries')});
      List<String> places(AskedAll all) => [
        for (final (purpose, parts) in all.byPurpose)
          for (final part in parts) '${purpose.name}: ${part.title}',
      ];
      expect(places(after), places(before));
      expect(after.question, 'Are these 2 right now?');
      expect(
        after.explanation,
        'You changed one. The other goes by the text alone. Nothing is filed until you say so.',
      );
      expect(after.answer, 'Yes, file both');

      final books = purpose('Books');
      final both = changed({'WREN BAKERY': books, 'OWL TAXI': books});
      expect(both.explanation, 'You changed both. Nothing is filed until you say so.');
      expect(make(FileAnswers(FiledAs.allOf(both))).text, '2 transactions filed under Books');
    });

    test('is filed with the others, each under its own category, with one undo', () {
      kestrel([
        ('03-04', '-8.00', 'WREN BAKERY'),
        ('03-05', '-9.00', 'OWL TAXI'),
        ('03-06', '-9.50', 'OWL TAXI'),
      ]);
      final all = changed({'OWL TAXI': purpose('Travel')});
      expect(all.explanation, startsWith('You changed 2 of them. The other goes by the text'));
      final message = make(FileAnswers(FiledAs.allOf(all)));
      // No single category is true for all.
      expect((message.text, message.also), ('3 transactions filed', null));
      expect(accountOf('WREN BAKERY', '03-04'), 'Expenses:Eating-Out');
      expect(accountOf('OWL TAXI', '03-05'), 'Expenses:Travel');
      expect(accountOf('OWL TAXI', '03-06'), 'Expenses:Travel');
      make(TakeBack(message.undo!));
      expect(listed(review().asked), ['Guesses | 3 transactions']);
    });

    test('is asked about with the list even when the others are gone', () {
      kestrel([('03-04', '-8.00', 'WREN BAKERY'), ('03-05', '-9.00', 'OWL TAXI')]);
      final owl = (review().asked.single as AskedAll).parts.singleWhere(
        (p) => p.title == 'OWL TAXI',
      );
      final one = changed({'WREN BAKERY': purpose('Books')}, apart: {owl.id});
      expect((one.count, one.question, one.answer), (1, 'Is this right now?', 'Yes, file it'));
      expect(one.explanation, 'You changed it. Nothing is filed until you say so.');
    });

    test('goes back to what is proposed once that is something else', () {
      kestrel([('03-04', '-8.00', 'WREN BAKERY'), ('03-05', '-9.00', 'OWL TAXI')]);
      final shown = review(), books = purpose('Books');
      final all = shown.left(
        changes: {
          for (final id in shown.asked.single.entryIds) id: (proposed: books, purpose: books),
        },
      );
      expect((all.single as AskedAll).changed, 0);
    });

    test('makes a new category once, also for money that came in', () {
      kestrel([
        ('02-05', '-9.00', 'OWL TAXI'),
        ('02-06', '9.00', 'OWL TAXI'),
        ('03-04', '-8.00', 'WREN BAKERY'),
        ('03-05', '-9.00', 'OWL TAXI'),
        ('03-06', '9.00', 'OWL TAXI'),
      ]);
      for (final asked in review(Month(2030, 2)).asked) {
        for (final part in asked is AskedAll ? asked.parts : [asked as AskedFor]) {
          make(FileAnswers([FiledAs.of(part, purpose('Transport'))]));
        }
      }
      final parts = (review().asked.first as AskedAll).parts;
      expect({for (final part in parts) part.isOut}, {true, false});
      const gifts = Purpose.made('Gifts and cards');
      final all = changed({for (final part in parts) part.title: gifts});
      expect(all.changed, 3);
      final message = make(FileAnswers(FiledAs.allOf(all)));
      expect(message.text, '3 transactions filed under Gifts and cards');
      final names = LedgerNow(ledger).names.categories.where((c) => c.name == 'Gifts and cards');
      expect(names.map((c) => c.account), ['Expenses:Gifts-And-Cards']);
    });
  });

  test('what was filed only once before is a guess like the others, in one question', () {
    kestrel([
      ('02-02', '-5.00', 'HERON'),
      ('02-03', '-6.00', 'FINCH'),
      ('02-04', '-7.00', 'OWL TAXI'),
      ('03-01', '-5.00', 'HERON'),
      ('03-02', '-6.00', 'FINCH'),
    ]);
    for (final asked in review().asked) {
      file(asked, 'Books');
    }
    final guesses = review(Month(2030, 2)).asked.single as AskedAll;
    expect(guesses.isSure, isFalse);
    expect(guesses.explanation, 'Change what is wrong, then file them together.');
    expect(
      {for (final part in guesses.parts) part.title: guesses.reasonFor(part)},
      {
        'HERON': 'You filed the same under Books on 1 March.',
        'FINCH': 'You filed the same under Books on 2 March.',
        'OWL TAXI': 'This looks like Transport, by the text alone.',
      },
    );
    expect(
      [for (final (purpose, parts) in guesses.byPurpose) (purpose.name, parts.length)],
      [('Books', 2), ('Transport', 1)],
    );
    expect(questionsByMonth(LedgerNow(ledger)), {Month(2030, 2): 1});
  });

  test('an answer is for all rows that are alike, and is proposed for the next ones', () {
    kestrel([
      ('02-02', '-5.00', 'FINCH 1'),
      ('03-01', '-4.00', 'FINCH 2'),
      ('03-02', '-5.00', 'FINCH 3'),
      ('03-03', '-6.00', 'HERON 3'),
    ]);
    final finch = review().asked.first as AskedFor;
    expect((finch.proposal, finch.elsewhere), (null, 1));
    final message = file(finch, 'Books');
    expect(message.text, '2 transactions filed under Books');
    expect(accountOf('FINCH 2', '03-01'), 'Expenses:Books');
    expect(accountOf('FINCH 1', '02-02'), 'Expenses:To-Review');
    expect(listed(review().asked), ['HERON 3 | S\$6.00, Kestrel •••• 1234']);

    // Now it is known, so it doesn't need looking at.
    final february = review(Month(2030, 2)).asked.single as AskedFor;
    expect(february.proposal!.isSure, isTrue);
    expect(february.explanation, contains('under Books on 2 March'));

    final (label, same) = message.also!;
    expect(label, 'Same for 1 in other months');
    final also = make(same);
    expect(also.text, 'Filed under Books');
    expect(accountOf('FINCH 1', '02-02'), 'Expenses:Books');
    make(TakeBack(also.undo!));
    make(TakeBack(message.undo!));
    expect(review().asked, hasLength(2));
    expect(accountOf('FINCH 2', '03-01'), 'Expenses:To-Review');
  });

  test('a payment with the number of a loan is sure, and says why', () {
    import([
      loanFile('02-28', '400000.00'),
      loanFile('03-31', '398000.10', paid: [('03-01', '3000.00')]),
    ]);
    final paid = review().asked.single as AskedFor;
    final Proposal(:isSure, :isGuess, :last, :purpose) = paid.proposal!;
    expect((isSure, isGuess, last), (true, false, null));
    expect(
      paid.explanation,
      'The bank’s text has the number of ${purpose.name}, so this went towards what you owe there.',
    );

    // Beside something that was filed before, both are true.
    kestrel([
      ('02-02', '-5.00', 'HERON'),
      ('02-09', '-5.00', 'HERON'),
      ('03-02', '-5.00', 'HERON'),
    ]);
    file(review(Month(2030, 2)).asked.single, 'Books');
    final all = review(Month(2030, 3)).asked.single as AskedAll;
    expect((all.isSure, all.title, all.question), (true, 'Nearly certain', 'Are these 2 right?'));
    expect(all.explanation, contains('or the bank’s text has the number of the loan they paid.'));
    expect(
      all.parts.map(all.reasonFor),
      unorderedEquals([null, 'The bank’s text has the number of ${purpose.name}.']),
    );

    make(FileAnswers([for (final part in all.parts) FiledAs.of(part, part.proposal!.purpose)]));
    expect(review().asked, isEmpty);
    expect(accountOf('LOAN PAYMENT 580011110000', '03-01'), 'Liabilities:Wren:Loan:0000');
  });

  test('what is proposed in all months is asked at once, and filed with one undo', () {
    kestrel([
      ('01-05', '-5.00', 'HERON'),
      ('01-06', '-5.00', 'HERON'),
      ('01-07', '-9.00', 'OWL TAXI'),
      ('02-05', '-5.00', 'HERON'),
      ('02-07', '-9.00', 'OWL TAXI'),
      ('02-08', '-7.00', 'FINCH'),
      ('03-04', '-8.00', 'WREN BAKERY'),
    ]);
    final january = review(Month(2030, 1));
    file(january.asked.singleWhere((asked) => asked.title == 'HERON'), 'Books');

    Review everywhere() => const ReviewQuery.everywhere().answer(LedgerNow(ledger));
    final all = everywhere();
    expect(all.month, isNull);
    // One that is sure is by itself, and the guesses of all months are together.
    expect(listed(all.left()), [
      'Guesses | 3 transactions',
      'FINCH | S\$7.00, Feb 2030',
      'HERON | S\$5.00, Kestrel •••• 1234',
    ]);
    final [sure, guesses] = all.asked.whereType<AskedAll>().toList();
    expect((sure.isSure, guesses.isSure), (true, false));
    expect(listed(guesses.parts), [
      'OWL TAXI | 2 times, S\$18.00, Kestrel •••• 1234',
      'WREN BAKERY | S\$8.00, Kestrel •••• 1234',
    ]);
    expect(guesses.parts.map((part) => part.elsewhere), everyElement(0));
    expect(review().isAskedElsewhere, isTrue);

    final filed = make(
      FileAnswers([
        for (final asked in [sure, guesses])
          for (final part in asked.parts) FiledAs.of(part, part.proposal!.purpose),
      ]),
    );
    expect(filed.text, '4 transactions filed');
    expect(listed(everywhere().asked), ['FINCH | S\$7.00, Feb 2030']);
    expect(listed(review().asked), ['FINCH | S\$7.00, Kestrel •••• 1234']);
    expect(review().isAskedElsewhere, isFalse);
    make(TakeBack(filed.undo!));
    expect(everywhere().asked, hasLength(3));
  });

  test('a payee of many months is asked about once, but a person in each month', () {
    kestrel([
      ('01-05', '-5.00', 'FINCH'),
      ('02-05', '-5.00', 'FINCH'),
      ('02-06', '-5.00', 'FINCH'),
      ('03-05', '-5.00', 'FINCH'),
      ('01-07', '-9.00', 'PAYPAL *PLOVER'),
      ('01-09', '-30.00', 'FAST PAYMENT via PayNow-Mobile to ANNA TAN'),
      ('03-09', '-40.00', 'FAST PAYMENT via PayNow-Mobile to ANNA TAN'),
      ('01-10', '-1.00', 'FUNDS TRANSFER'),
      ('02-10', '-2.00', 'FUNDS TRANSFER'),
    ]);
    Review everywhere() => const ReviewQuery.everywhere().answer(LedgerNow(ledger));
    final [finch, ...others] = everywhere().asked.cast<AskedFor>();
    expect(finch.subtitle, '4 times, S\$20.00, Jan 2030 to Mar 2030');
    expect(
      finch.explanation,
      'One answer is for all 4, from 5 Jan 2030 to 5 Mar 2030, and will be proposed for others '
      'like them.',
    );
    expect((finch.elsewhere, finch.rows.map((row) => row.day.short).first), (0, '5 Mar'));
    expect(others.map((asked) => asked.rows.length), everyElement(1));
    expect(others, hasLength(5));

    final filed = file(finch, 'Books');
    expect(filed.undo, isNotNull);
    expect(everywhere().asked, hasLength(5));
    make(TakeBack(filed.undo!));
    expect(everywhere().asked, hasLength(6));
  });

  test('a shop that several accounts paid is asked about once, for all months only', () {
    kestrel([
      ('01-05', '-5.00', 'FINCH'),
      ('02-05', '-6.00', 'FINCH'),
      ('02-06', '2.00', 'FINCH'),
      ('02-07', '-30.00', 'FAST PAYMENT via PayNow-Mobile to ANNA TAN'),
    ]);
    import([
      bankFile('Wren', '4000111122223333', [('02-09', '-7.00', 'FINCH')], isCard: true),
      bankFile('Heron', '800005678', [
        ('02-11', '-40.00', 'FAST PAYMENT via PayNow-Mobile to ANNA TAN'),
      ]),
      bankFile('Plover', '900004321', [('02-12', '-8.00', 'FINCH')], currency: 'USD'),
    ]);
    Review everywhere() => const ReviewQuery.everywhere().answer(LedgerNow(ledger));
    final asked = everywhere().asked.cast<AskedFor>().toList();
    // The refund, each account that paid Anna, and the other currency.
    expect(asked.map((asked) => asked.rows.length), [3, 1, 1, 1, 1]);
    final finch = asked.first;
    expect(finch.subtitle, '3 times, S\$18.00, Jan 2030 to Feb 2030');
    expect(finch.accounts, {'Liabilities:Wren:Card:3333', 'Assets:Kestrel:1234'});
    expect(
      finch.explanation,
      'One answer is for all 3 in 2 accounts, from 5 Jan 2030 to 9 Feb 2030, and will be proposed '
      'for others like them.',
    );
    expect(finch.elsewhere, 0);

    // A month still asks for each account.
    final february = review(Month(2030, 2)).asked.whereType<AskedFor>();
    expect(february.map((asked) => asked.accounts.length), everyElement(1));
    expect(february, hasLength(6));

    final filed = file(finch, 'Books');
    expect(accountOf('FINCH', '01-05'), 'Expenses:Books');
    expect(accountOf('FINCH', '02-09'), 'Expenses:Books');
    make(TakeBack(filed.undo!));
    expect(everywhere().asked, hasLength(5));
  });

  test('a payment with the number of a card is asked about, and says why', () {
    kestrel([('03-02', '-500.00', 'BILL PAYMENT 4000111122223333')]);
    import([
      bankFile('Wren', '4000111122223333', [('02-10', '-20.00', 'HERON')], isCard: true),
    ]);
    final paid = review().asked.whereType<AskedFor>().singleWhere((one) => one.proposal != null);
    final Proposal(:isSure, :hasNumber, :purpose) = paid.proposal!;
    expect((isSure, hasNumber, purpose.isOwnAccount), (false, true, true));
    expect(
      paid.explanation,
      'The bank’s text has the number of ${purpose.name}, so this most likely paid what you owed '
      'there.',
    );
  });

  test('one payee is one question, whatever the bank wrote around the name', () {
    kestrel([
      ('03-01', '-4.00', 'FAST PAYMENT OTHR-lunch via PayNow-UEN to HERON FOOD COUR'),
      ('03-02', '-5.00', 'FAST PAYMENT via PayNow-UEN to HERON FOOD COUR OTHR-0123456789AB'),
      ('03-03', '-6.00', 'FAST PAYMENT OTHR HERON FOOD CO ABCD 0123456789 dinner'),
      ('03-04', '-7.00', 'FAST PAYMENT OTHR-lunch via PayNow-UEN to OSPREY FOOD COU'),
      ('03-05', '-8.00', 'Card transaction of 2,188 JPY issued by Finch TOKYO Finch TOKYO'),
      ('03-06', '-9.00', 'Card transaction of 90 JPY issued by Finch TOKYO Finch TOKYO'),
      ('03-07', '-0.10', 'Fee for: Card transaction of 90 JPY issued by Finch TOKYO Finch TOKYO'),
      ('03-08', '-0.20', 'Fee for: Card transaction of 9 JPY issued by Owl OSAKA Owl OSAKA'),
    ]);
    final all = review().asked.single as AskedAll;
    expect(
      [
        for (final (purpose, parts) in all.byPurpose)
          for (final part in parts) '${purpose.name}: ${part.title}, ${part.rows.length}',
      ],
      [
        'Eating out: HERON FOOD COUR, “dinner” and “lunch”, 3',
        'Eating out: OSPREY FOOD COU, “lunch”, 1',
        'Fees: Card payment fee, 2',
        'Travel: Finch, Tokyo, 2',
      ],
    );
    final heron = all.parts.first;
    expect(heron.question, 'What were these from “HERON FOOD COUR” for?');
    expect(heron.explanation, startsWith('This looks like Eating out.'));
    // The rows below it are as the bank wrote them.
    expect(heron.newest.text, 'FAST PAYMENT OTHR HERON FOOD CO ABCD 0123456789 dinner');

    expect(file(heron, 'Kids').text, '3 transactions filed under Kids');
    expect(
      accountOf('FAST PAYMENT via PayNow-UEN to HERON FOOD COUR OTHR-0123456789AB', '03-02'),
      'Expenses:Kids',
    );
  });

  test('several answers are one change, and a category can be made on the way', () {
    kestrel([('03-01', '-4.00', 'FINCH'), ('03-02', '6.00', 'HERON'), ('03-03', '-9.00', 'WREN')]);
    final asked = review().asked.cast<AskedFor>();
    final [made] = review().purposes.matching(' bird food ', isOut: true);
    expect((made.name, made.isNew), ('Bird food', true));
    final message = make(
      FileAnswers([
        FiledAs.of(asked.singleWhere((a) => a.title == 'FINCH'), made),
        FiledAs.of(asked.singleWhere((a) => a.title == 'HERON'), const Purpose.made('Prizes')),
        FiledAs.of(asked.singleWhere((a) => a.title == 'WREN'), purpose('Cash')),
      ]),
    );
    expect(message.text, '3 transactions filed');
    expect(accountOf('FINCH', '03-01'), 'Expenses:Bird-Food');
    expect(accountOf('HERON', '03-02'), 'Income:Prizes');
    expect(accountOf('WREN', '03-03'), 'Assets:Cash');
    make(TakeBack(message.undo!));
    expect(review().asked, hasLength(3));
  });

  test('typing finds a name by its start, then by its words, and offers to make it last', () {
    kestrel([('03-01', '-4.00', 'FINCH')]);
    final Purposes(:matching) = review().purposes;
    List<String> found(String typed, {bool isOut = true}) => [
      for (final purpose in matching(typed, isOut: isOut))
        '${purpose.isNew ? 'new ' : ''}${purpose.name}',
    ];
    expect(found('t'), ['Transport', 'Travel', 'Tax']);
    expect(found('OUT'), ['Eating out', 'new OUT']);
    expect(found('eating out'), ['Eating out']);
    expect(found('kes'), ['Kestrel •••• 1234', 'new Kes']);
    expect(found('sal'), ['new Sal']);
    expect(found('sal', isOut: false), ['Salary', 'new Sal']);
    expect(found('??'), isEmpty);
  });

  test('a payment through a service may be for another shop, and the reason says so', () {
    kestrel([
      ('02-02', '-5.00', 'PAYNOW - SUPPORTED BY 2C2P PTE'),
      ('02-03', '-6.00', 'HERON'),
      ('03-01', '-5.00', 'PAYNOW - SUPPORTED BY 2C2P PTE'),
      ('03-02', '-6.00', 'HERON'),
    ]);
    for (final asked in review().asked) {
      file(asked, 'Books');
    }
    const reason =
        'You filed the same under Books on 1 March. 2C2P takes payments for many shops, so this '
        'may be another one.';
    final guesses = review(Month(2030, 2)).asked.single as AskedAll;
    final paid = guesses.parts.singleWhere((part) => part.title.contains('2C2P'));
    expect(guesses.reasonFor(paid), reason);
    expect(paid.explanation, reason);
  });

  group('whose account it is', () {
    void owners(String account, List<String> people) => make(SetOwners(account, people));
    void transfer({bool isCard = false}) => import([
      bankFile('Kestrel', '700001234', [('03-02', '-100.00', 'TO 550-09876')]),
      bankFile('Osprey', '55009876', [('03-03', '100.00', 'IN')], isCard: isCard),
    ]);
    const kestrel = 'Assets:Kestrel:1234', osprey = 'Assets:Osprey:9876';
    const seen = 'One transfer, seen from both sides';

    test('is only shown if there is more than one person', () {
      transfer();
      owners(kestrel, ['Wei']);
      var pair = review().matched.single;
      expect(pair.first.owners, isEmpty);
      expect((pair.first.wentWhere, pair.question), ('Left', seen));

      // Nobody has said whose the other one is.
      make(
        AddEntry(
          NewEntry(
            title: 'Kopi',
            day: Day(2030, 3, 1),
            money: Money(Decimal.one, 'SGD'),
            account: const Purpose('Cash', account: 'Assets:Cash'),
            purpose: null,
            isOut: true,
          ),
        ),
      );
      owners('Assets:Cash', ['Mei']);
      pair = review().matched.single;
      expect(
        (pair.first.wentWhere, pair.other.wentWhere, pair.question),
        ('Left Wei’s account', 'Reached', seen),
      );
      expect(pair.first.whoseAccount, 'Wei’s Kestrel •••• 1234');
      final typed = review().asked.cast<AskedFor>().singleWhere((asked) => asked.title == 'Kopi');
      expect(typed.newest.whoseAccount, 'Mei’s Cash');
      // It isn't said twice.
      make(const RenameAccount(kestrel, 'Wei savings'));
      expect(review().matched.single.first.whoseAccount, 'Wei savings');
    });

    test('tells who gave money to whom, and who only moved it', () {
      transfer();
      for (final (from, to, question) in [
        (['Wei'], ['Mei'], r'S$100.00 went from Wei to Mei'),
        (['Mei', 'Wei'], ['Theo'], r'S$100.00 went from Mei and Wei to Theo'),
        (['Mei', 'Wei'], ['Wei', 'Mei'], r'S$100.00 moved between Mei and Wei’s accounts'),
        (['Mei', 'Wei'], ['Mei'], seen),
      ]) {
        owners(kestrel, from);
        owners(osprey, to);
        expect(review().matched.single.question, question);
      }
    });

    test('isn’t in the heading of a payment on a card', () {
      transfer(isCard: true);
      owners(kestrel, ['Wei']);
      owners('Liabilities:Osprey:Card:9876', ['Mei']);
      final pair = review().matched.single;
      expect(pair.question, 'One payment, seen from both sides');
      expect(pair.other.wentWhere, 'Reached Mei’s account');
    });
  });

  test('the number that proves a match is marked in the text and in the name', () {
    import([
      bankFile('Kestrel', '700001234', [('03-02', '-100.00', 'TO 550-09876 NOW')]),
      bankFile('Osprey', '55009876', [('03-03', '100.00', 'IN')]),
    ]);
    MatchedPair pair() => review().matched.single;
    final MatchedPair(:first, :other, :isProven) = pair();
    expect(first.text.substring(first.proof!.start, first.proof!.end), '550-09876');
    expect((first.provenEnd, other.proof, other.provenEnd, isProven), (0, null, 4, true));

    make(const RenameAccount('Assets:Osprey:9876', 'Holidays'));
    expect((pair().other.provenEnd, pair().isProven), (0, true));
  });

  test('the number is not marked within a longer one', () {
    import([
      bankFile('Kestrel', '700001234', [('03-02', '-100.00', 'REF1987650 TRF XXXX9876')]),
      bankFile('Osprey', '55009876', [('03-03', '100.00', 'IN')]),
    ]);
    final first = review().matched.single.first;
    expect(first.text.substring(0, first.proof!.start), 'REF1987650 TRF XXXX');
  });

  group('the same money', () {
    void transfer({String osprey = 'IN'}) => import([
      bankFile('Kestrel', '700001234', [('03-02', '-100.00', 'MOVED')]),
      bankFile('Osprey', '55009876', [
        ('03-04', '100.00', '$osprey A'),
        ('03-02', '100.00', '$osprey B'),
      ]),
    ]);

    test('is asked with every row it can be, and the nearest is proposed', () {
      transfer();
      final asked = review().asked.single as AskedWhich;
      expect(asked.question, r'Which deposit is your S$100.00?');
      expect(asked.explanation, contains('Two deposits of S\$100.00 reached Osprey •••• 9876'));
      expect(asked.answers, ['2 Mar deposit', '4 Mar deposit', 'Neither']);
      expect(asked.nearest, 0);

      final said = make(SaySameMoney(asked.id, asked.candidates[1].entryId, kind: asked.kind));
      expect(said.text, 'Matched as one transfer');
      // The other deposit is still something. What the person matched isn't listed as found.
      expect(listed(review().asked), [r'IN B | S$100.00, Osprey •••• 9876']);
      expect(review().matched, isEmpty);

      make(TakeBack(said.undo!));
      make(
        SayOtherMoney(asked.id, [
          for (final other in asked.candidates) other.entryId,
        ], kind: asked.kind),
      );
      expect(review().asked, everyElement(isA<AskedFor>()));
      expect(review().asked, hasLength(3));
    });

    test('is shown when it was found, and can be taken apart', () {
      import([
        bankFile('Kestrel', '700001234', [('03-02', '-100.00', 'TO OSPREY 55009876')]),
        bankFile('Osprey', '55009876', [('03-03', '100.00', 'IN')]),
      ]);
      final pair = review().matched.single;
      expect(review().asked, isEmpty);
      expect(
        (pair.title, pair.subtitle),
        ('Transfer', r'S$100.00, Kestrel •••• 1234 to Osprey •••• 9876'),
      );
      expect(pair.explanation, startsWith('The bank’s text for one names the number'));
      final message = make(Separate(pair.id, pair.other.entryId));
      expect(message.text, 'Separated');
      expect(review().matched, isEmpty);
      // As `toDo` says.
      expect(review().asked, hasLength(2));
      expect(review().asked, everyElement(isA<AskedFor>()));
    });

    test('says so when it was changed into another currency', () {
      SeenRow row(String id, String amount, String currency) => SeenRow(
        entryId: id,
        account: 'Finch',
        ledgerAccount: 'Assets:Finch',
        day: Day(2030, 3, 2),
        money: Money(Decimal.parse(amount), currency),
        text: 'Changed',
        isAtBank: true,
      );
      final [out, into, other] = [
        row('a', '-100.00', 'SGD'),
        row('b', '74.00', 'USD'),
        row('c', '75.00', 'USD'),
      ];
      expect(
        AskedWhich(MatchKind.transfer, out, [into]).question,
        r'Did your S$100.00 become US$74.00?',
      );
      final which = AskedWhich(MatchKind.transfer, out, [into, other]);
      expect(which.question, r'What was your S$100.00 changed into?');
      expect(which.explanation, isNot(contains(' of ')));
      expect(which.answers, ['2 Mar deposit, first', '2 Mar deposit, second', 'Neither']);
      final pair = MatchedPair(
        id: 'a',
        first: out,
        other: into,
        kind: MatchKind.transfer,
        isCard: false,
        why: '',
      );
      expect((pair.title, pair.question), ('Changed money', r'S$100.00 became US$74.00'));
    });
  });

  test('a long name is short in the question, and whole in its row', () {
    final long = List.filled(12, 'FINCH AND SONS').join(' ');
    kestrel([('03-01', '-4.00', long)]);
    final asked = review().asked.single as AskedFor;
    expect(asked.question.length, lessThan(80));
    expect(asked.newest.text, long);
  });

  test('a row leads to its line in the file, and what a person entered to the transactions', () {
    kestrel([('03-01', '-4.00', 'FINCH')]);
    final id = (review().asked.single as AskedFor).newest.entryId;
    expect(
      WhereSeen(id).answer(LedgerNow(ledger)),
      isA<FilesPlace>().having((place) => place.line, 'line', 2),
    );
    make(
      AddEntry(
        NewEntry(
          title: 'Kopi',
          day: Day(2030, 3, 1),
          money: Money(Decimal.one, 'SGD'),
          account: const Purpose('Cash', account: 'Assets:Cash'),
          purpose: null,
          isOut: true,
        ),
      ),
    );
    final typed = review().asked.cast<AskedFor>().singleWhere((asked) => asked.title == 'Kopi');
    expect(typed.newest.isAtBank, isFalse);
    expect(
      WhereSeen(typed.id).answer(LedgerNow(ledger)),
      isA<TransactionsPlace>().having((place) => place.entryId, 'entryId', typed.id),
    );
  });

  test('an answer given while amounts are hidden is called what it always is', () {
    kestrel([('03-01', '-800.00', 'CONVERTED 800.00 SGD')]);
    addTearDown(() => Money.isHidden = false);
    Money.isHidden = true;
    final asked = review().asked.single as AskedFor;
    expect(asked.title, 'CONVERTED •••• SGD');
    final answer = FiledAs.of(asked, purpose('Groceries'));
    Money.exactly(() => make(FileAnswers([answer])));
    expect(lastChange(ledger)!.label, 'Filed CONVERTED 800.00 SGD under Groceries');
  });
}
