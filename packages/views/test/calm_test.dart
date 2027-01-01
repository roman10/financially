import 'package:test/test.dart';
import 'package:views/src/shared/calm.dart';

void main() {
  void becomes(Map<String, String> expected) =>
      expect({for (final text in expected.keys) text: calm(text)}, expected);

  test('capitals are for names, and small words are small', () {
    becomes({
      'KITE CAFE SINGAPORE': 'Kite Cafe Singapore',
      'TINDER AND THYME': 'Tinder and Thyme',
      'THE OWL SHOP - WEST': 'The Owl Shop - West',
      'HERON PTE. LTD.': 'Heron Pte. Ltd.',
      'NG WEI LING': 'Ng Wei Ling',
      'MCSAMPLE’S NEW-TOWN': 'McSample’s New-Town',
      "HERON'S O'SAMPLE BAR": "Heron's O'Sample Bar",
      'STREAMBOX.EXAMPLE': 'Streambox.example',
      'ÉCOLE HÉRON': 'École Héron',
      '7-SAMPLES': '7-Samples',
    });
  });

  test('what is short for something stays', () {
    becomes({
      'NTUC FOODFARE': 'NTUC Foodfare',
      'TRANSFER TO UOB': 'Transfer to UOB',
      'BHX HERON 3M PS5 REF A12BC34': 'BHX Heron 3M PS5 Ref A12BC34',
      'INCOMING PAYNOW': 'Incoming PayNow',
      'DBS': 'DBS',
      'KFC 12': 'KFC 12',
      'GIRO': 'GIRO',
    });
    expect(calm('DIVIDEND HERN'), 'Dividend Hern');
    expect(calm('DIVIDEND HERN', codes: {'HERN'}), 'Dividend HERN');
    expect(calm('DIVIDEND HERN', codes: {'KITE'}), 'Dividend Hern');
  });

  test('a text with small letters of its own stays, unless most of it is loud', () {
    becomes({
      'Dinner with ANN': 'Dinner with ANN',
      'eBay HERON': 'eBay HERON',
      'Interest Earned': 'Interest Earned',
      'FAST Payment Interest Earned': 'FAST Payment Interest Earned',
      'FAST Payment TRANSFER TO OCBC 360': 'FAST Payment Transfer to OCBC 360',
      'FAST Payment GIRO SALARY LANTERN LABS': 'FAST Payment GIRO Salary Lantern Labs',
      '午饭 ANN': '午饭 ANN',
      '': '',
    });
  });
}
