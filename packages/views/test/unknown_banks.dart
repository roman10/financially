/// Files of invented banks that no format fits.
library;

/// A file for each month from January 2030, with a balance that checks every row. The name of the bank
/// and the number of the account are above the table.
Map<String, String> harbourTrust({required int months}) {
  final files = <String, String>{};
  var held = 100000;
  String cents(int amount) => '${amount ~/ 100}.${'${amount % 100}'.padLeft(2, '0')}';
  for (var month = 1; month <= months; month++) {
    final of = '$month'.padLeft(2, '0');
    final lines = [
      'Harbour Trust',
      'Account number:,555-000111-2',
      '',
      'Date,Details,Paid out,Paid in,Balance',
    ];
    for (final (day, text, amount) in [
      (14, 'NOVA STORES', -3000 - month * 100),
      (25, 'SALARY OWL AND SONS', 485500),
      (28, 'RENT 14 KITE STREET', -185000),
    ]) {
      held += amount;
      final said = cents(amount.abs());
      lines.add('$day/$of/2030,$text,${amount < 0 ? '$said,' : ',$said'},${cents(held)}');
    }
    files['harbour-2030-$of.csv'] = '${lines.join('\n')}\n';
  }
  return files;
}

/// A card without a balance, on which a purchase has no minus.
const lanternCard = '''
Posted,Description,Amount
14/03/2030,OWL BOOKS,14.50
20/03/2030,REFUND OWL BOOKS,-20.00
28/03/2030,KITE CAFE,120.00
''';

/// An account whose currency is above the table.
String owlBank(String currency) =>
    '''
Owl Savings Bank
Account:,000-22222-2
Currency:,$currency

Date,Details,Paid out,Paid in,Balance
14/03/2030,NOVA STORES,20.00,,1000.00
15/03/2030,KITE CAFE,30.00,,970.00
18/03/2030,SALARY,,500.00,1470.00
''';
