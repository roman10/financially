import 'package:ledger/ledger.dart';
import 'package:test/test.dart';

void main() {
  test('the name is found in what the bank wrote around it', () {
    final expected = {
      'Card transaction of 2,188 JPY issued by Sampleshop TOKYO Sampleshop TOKYO':
          'Sampleshop, Tokyo',
      'Card transaction of 9.00 MYR issued by Owl Cars 24 0123456 MELAKA Owl Cars 24 0123456 MELAKA':
          'Owl Cars 24, Melaka',
      'Card transaction of 9.00 EUR issued by HERON PARIS HERON PARIS': 'HERON PARIS',
      'FAST PAYMENT OTHR-0123456789 via PayNow-UEN to SAMPLE FOOD C': 'SAMPLE FOOD C',
      'FAST PAYMENT OTHR-0123456789 to SAMPLE FOOD Cvia PayNow-UEN': 'SAMPLE FOOD C',
      'FAST PAYMENT 0123456789 ABCD 0123456789OTHR SAMPLE FOOD': 'SAMPLE FOOD',
      'ICT PayNow Transfer 0123456 To: HERON PTE. LTD. OTHR AB0123456789': 'HERON PTE. LTD.',
      'NETS QR OWL STALL 11 NETS QR PURCHASE 0123456': 'OWL STALL 11',
      'Debit Card Transaction OWL SHOP SI SGP 02JAN 0000-0000-0000-0000 0123456': 'OWL SHOP',
      'NETS Debit-Consumer OWL SHOP 01234567 xx0000': 'OWL SHOP',
      'OWL SHOP - WEST SINGAPORE SG Ref No: 0123456789': 'OWL SHOP - WEST',
      'KrisPay*Owl Shop Singapore SG': 'Owl Shop',
      'Grab* A-1B2C3D4E5F6G': 'Grab',
      'GRAB*1B2C3D4E5F SINGAPORE SG': 'GRAB',
      'sampleshop0123456789': 'sampleshop',
      // Nothing to take away.
      'Dinner with Ann': 'Dinner with Ann',
      'BANK OF SINGAPORE': 'BANK OF SINGAPORE',
      'FAST PAYMENT': 'FAST PAYMENT',
      '0123456789': '0123456789',
      '': '',
    };
    expect({for (final text in expected.keys) text: BankText.read(text).title}, expected);
  });

  test('what a person typed is kept, and a reference isn’t', () {
    String? typed(String text) => BankText.read(text).typed;
    expect(typed('FAST PAYMENT OTHR-lunch T2 via PayNow-UEN to SAMPLE FOOD C'), 'lunch T2');
    expect(typed('FAST PAYMENT OTHR SAMPLE FOOD ABCD 0123456789 for Ann'), 'for Ann');
    expect(typed('ICT PayNow Transfer 0123456 To: ANN OTHR 午饭'), '午饭');
    expect(typed('FAST PAYMENT OTHR-0123456789 via PayNow-UEN to SAMPLE FOOD C'), isNull);
    expect(typed('ICT PayNow Transfer 0123456 To: ANN OTHR PayNow Transfer'), isNull);
  });

  test('a fee says what it was for, and is one kind whatever that was', () {
    final BankText(:title, :fee) = BankText.read(
      'Fee for: Card transaction of 9 JPY issued by Sampleshop TOKYO Sampleshop TOKYO',
    );
    expect((title, fee), ('Fee for Sampleshop, Tokyo', 'Card payment fee'));
    expect(BankText.read('Fee for: Converted 9.00 SGD to 900 JPY').fee, 'Fee for changing money');
    expect(BankText.read('FEE FOREST CAFE').fee, isNull);
  });

  test('a service is only named if nothing says which shop it was for', () {
    String? service(String text) => BankText.read(text).service;
    expect(service('PAYNOW - SUPPORTED BY 2C2P PTE'), '2C2P');
    expect(service('FAST PAYMENT via PayNow-UEN to HITPAY PTE. LTD. OTHR-A0123456789'), 'HITPAY');
    expect(service('Card transaction of 9 USD issued by Stripe DUBLIN Stripe DUBLIN'), 'Stripe');
    for (final text in [
      '2C2P * OWL SHOP',
      'OWL SHOP SUPPORTED BY 2C2P PTE',
      'FAST PAYMENT OTHR-lunch via PayNow-UEN to HITPAY PTE. LTD.',
      'OWL SHOP',
      'PAYNOW',
      '',
    ]) {
      expect(service(text), isNull, reason: text);
    }
  });

  group('payees', () {
    /// Those of [texts] that are for one payee, together.
    List<List<String>> together(List<String> texts) {
      final payees = Payees(texts.map(BankText.read)), found = <String, List<String>>{};
      for (final text in texts) {
        (found[payees.likeness(BankText.read(text), text)] ??= []).add(text);
      }
      return found.values.toList();
    }

    void same(List<String> texts) => expect(together(texts), [texts]);
    void apart(List<String> texts) => expect(together(texts), [
      for (final text in texts) [text],
    ]);

    test('are the same whatever the amount, the reference and the form', () {
      same([
        'Card transaction of 2,188 JPY issued by Sampleshop TOKYO Sampleshop TOKYO',
        'Card transaction of 9.00 USD issued by Sampleshop TOKYO Sampleshop TOKYO',
      ]);
      same([
        'FAST PAYMENT OTHR-0123456789 via PayNow-UEN to SAMPLE FOOD C',
        'FAST PAYMENT OTHR-lunch to SAMPLE FOOD Cvia PayNow-UEN',
        'FAST PAYMENT 0123456789 ABCD 0123456789OTHR SAMPLE FOOD',
      ]);
      same(['Grab* A-1B2C3D4E5F6G', 'Grab* 9Z8Y7X6W5V4U', 'GRAB SINGAPORE SG']);
      same(['OWL 12', 'OWL 13']);
      same(['HERON GIRO SHARE PLAN B', 'SHARE PLAN B HERON GIRO']);
      same(['OWL SHOP PTE LTD', 'OWL SHOP']);
    });

    test('are apart when they can be two', () {
      apart([
        'Card transaction of 9 JPY issued by Sampleshop TOKYO Sampleshop TOKYO',
        'Card transaction of 9 JPY issued by Sampleshop OSAKA Sampleshop OSAKA',
      ]);
      apart([
        'NETS QR OWL STALL 11 NETS QR PURCHASE 0123456',
        'NETS QR OWL STALL 12 NETS QR PURCHASE 0123456',
      ]);
      // It can be the start of either.
      apart([
        'FAST PAYMENT OTHR SAMPLE FOOD CO ABCD 0123456789',
        'FAST PAYMENT OTHR-1 via PayNow-UEN to SAMPLE FOOD COUR',
        'FAST PAYMENT OTHR-1 via PayNow-UEN to SAMPLE FOOD CORN',
      ]);
      // Not cut off, so it is all of the name.
      apart([
        'FAST PAYMENT OTHR SAMPLE ABCD 0123456789',
        'FAST PAYMENT OTHR-1 via PayNow-UEN to SAMPLE TOYS',
      ]);
      // The names of people can have the same words.
      apart(['ANN LEE', 'LEE ANN']);
      apart(['DIVIDENDS FOR X12', 'DIVIDENDS FOR Y12']);
      // Many shops are paid through one service.
      apart([
        'FAST PAYMENT via PayNow-UEN to HITPAY PTE. LTD. OTHR-A0123456789',
        'FAST PAYMENT via PayNow-UEN to HITPAY PTE. LTD. OTHR-B0123456789',
      ]);
    });

    test('a person can be paid for many things, and a business mostly for one', () {
      apart([
        'FAST PAYMENT OTHR-lunch via PayNow-Mobile to ANN',
        'FAST PAYMENT OTHR-piano via PayNow-Mobile to ANN',
      ]);
      same([
        'FAST PAYMENT OTHR-lunch via PayNow-UEN to HERON FOOD',
        'FAST PAYMENT OTHR-dinner via PayNow-UEN to HERON FOOD',
      ]);
    });
  });
}
