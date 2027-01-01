import 'dart:io';

import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:views/views.dart';

Money money(String amount, [String currency = 'SGD']) => Money(Decimal.parse(amount), currency);

/// Lets others ask while it is being made, as an import does.
class Slow extends LedgerChange<Message> {
  const Slow();
  @override
  Future<Message> make(LedgerNow now, void Function(Object) tell) async {
    final before = money('1234.50').text;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final text = '$before and ${money('1234.50').text}';
    now.ledger.enter(
      text,
      Transaction(
        Head(Day(2030, 1, 1)),
        flag: '*',
        payee: 'Lunch',
        postings: [
          Posting('Expenses:Food', number: Decimal.one, currency: 'SGD'),
          Posting('Assets:Cash', number: -Decimal.one, currency: 'SGD'),
        ],
      ),
    );
    return Message(text);
  }
}

class Writes extends LedgerQuery<String> {
  const Writes();
  @override
  String answer(LedgerNow now) => money('1234.50').text;
}

void main() {
  tearDown(() => Money.isHidden = false);

  test('a hidden amount says its currency and its sign, and not how large it is', () {
    Money.isHidden = true;
    expect(money('1234.50').text, r'S$••••');
    expect(money('-3').text, r'−S$••••');
    expect(money('3').signed, r'+S$••••');
    expect(money('3').number, '••••');
    expect(money('-3').signedNumber, '−••••');
    expect(money('1234567').whole, r'S$••••');
    expect(money('-1234567').wholeNumber, '−••••');
    expect(money('12', 'CHF').text, 'CHF\u00a0••••');
    expect(Money(Decimal.parse('100'), 'Z74', called: 'Singtel').text, '••••\u00a0Singtel');
    expect(money('1234.50').parts, (r'S$', '••••', ''));
    expect('${money('1234.50')}', r'S$••••');
    expect(money('1234.50').exactNumber, '1,234.50');
    expect(percent(0.084), '+8.4%');
    Money.isHidden = false;
    expect(money('1234.50').text, r'S$1,234.50');
  });

  test('amounts are found in what was written, and nothing else', () {
    const said = {
      r'Kopi counts from S$1,234.50 on 3 December 2029':
          r'Kopi counts from S$•••• on 3 December 2029',
      r'−US$20.00, RM5 and CHF'
              '\u00a012':
          r'−US$••••, RM•••• and CHF'
          '\u00a0••••',
      '10\u00a0ACME gone': '••••\u00a0ACME gone',
      'NETS 84.30 GRAB 1,250': 'NETS •••• GRAB ••••',
      r'Paid $5': r'Paid $••••',
    };
    const others = [
      'Filed 12 transactions',
      'DBS 3 Dec 2030 and OCBC 360',
      'Up 1,250.0% or 12.50 %',
      '3.12.2029',
      'Account 123-45678-9',
    ];
    for (final text in said.keys) {
      expect(hideAmountsIn(text), text);
    }
    Money.isHidden = true;
    said.forEach((text, hidden) => expect(hideAmountsIn(text), hidden));
    for (final text in others) {
      expect(hideAmountsIn(text), text);
    }
  });

  final folder = Directory.systemTemp.createTempSync('hidden');
  tearDownAll(() => folder.deleteSync(recursive: true));

  for (final (name, open) in [
    ('here', () async => LedgerDesk(Ledger.inMemory())),
    ('in another isolate', () => LedgerWorker.open(p.join(folder.path, 'ledger.fin'))),
  ]) {
    test('a change never writes dots into the ledger, $name', () async {
      final LedgerLink link = await open();
      Money.isHidden = true;
      final making = link.change(const Slow());
      expect(await link.ask(const Writes()), r'S$••••');
      const exact = r'S$1,234.50 and S$1,234.50';
      expect((await making).text, exact);
      expect((await link.ask(const ShellQuery())).lastChange!.label, exact);
      expect(await link.ask(const ExportQuery()), isNot(contains('•')));

      // What is typed can be read, and what is offered to be typed again can be too.
      final today = Day(2030, 1, 2);
      final typed = await link.ask(UnderstandQuery('4.50 kopi', today: today));
      expect(typed.text, contains(r'S$4.50'));
      await link.change(AddEntry(typed.entry!));
      final recent = (await link.ask(RecentQuery(today: today))).first;
      expect(recent.line, contains('4.50'));
      expect(recent.amount, r'S$••••');

      Money.isHidden = false;
      expect(await link.ask(const Writes()), r'S$1,234.50');
      expect((await link.ask(const ShellQuery())).lastChange!.label, contains(r'S$4.50'));
      await link.close();
    });
  }
}
