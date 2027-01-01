/// Writes files as banks do, with invented rows. All money is in cents.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:ledger/ledger.dart';

import '../shared/days.dart';
import 'pdf.dart';

/// A row at a bank. [balance] is what the account holds after it.
typedef BankRow = ({
  Day day,
  Day purchased,
  String text,
  int amount,
  int balance,
  Conversion? conversion,
});

/// Money of one currency that became money of another. Both rows have the same [id].
typedef Conversion = ({String id, int amount, String from, int becomes, String to});

typedef DemoFile = ({String name, Uint8List bytes});

String cents(int amount, {bool grouped = false}) {
  final digits = '${amount.abs() ~/ 100}';
  final units = grouped ? digits.replaceAll(RegExp(r'(?<=\d)(?=(\d{3})+$)'), ',') : digits;
  return '${amount < 0 ? '-' : ''}$units.${'${amount.abs() % 100}'.padLeft(2, '0')}';
}

String _slashed(Day day) => day.iso.split('-').reversed.join('/');
String _dashed(Day day) => day.iso.split('-').reversed.join('-');
String _two(int n) => '$n'.padLeft(2, '0');
String _words(Day day) => '${_two(day.start.day)} ${day.month.short} ${day.start.year}';
String _out(BankRow row) => row.amount < 0 ? cents(-row.amount) : '';
String _in(BankRow row) => row.amount < 0 ? '' : cents(row.amount);

/// A bill of [uobCard] whose first row has lost its days, so that nothing can be made of it.
DemoFile withoutDays(DemoFile bill) {
  var text = latin1.decode(bill.bytes);
  final days = RegExp(r'(?<=\()\d\d [A-Z]{3}(?=\) Tj)').allMatches(text).take(2).toList();
  for (final day in days) {
    text = text.replaceRange(day.start, day.end, ' ' * 6);
  }
  return (name: bill.name, bytes: latin1.encode(text));
}

DemoFile _csv(String name, List<String> lines) =>
    (name: name, bytes: utf8.encode(lines.join('\n')));

DemoFile dbs(String currency, Day until, List<BankRow> rows, int balance) =>
    _csv('dbs-${currency.toLowerCase()}-${until.month.iso}.csv', [
      'Account Details For:,DBS Multi-Currency Account 111-222222-5,,,,,,,,,,',
      'Statement as at:,${_words(until)},,,,,,,,,,',
      ',,,,,,,,,,,',
      'Currency:,$currency - ${currency == 'SGD' ? 'Singapore' : 'United States'} Dollar,,,,,,,,,,',
      ',,,,,,,,,,,',
      'Available Balance:,$currency ${cents(balance)},,,,,,,,,,',
      'Ledger Balance:,$currency ${cents(balance)},,,,,,,,,,',
      ',,,,,,,,,,,',
      'Transaction Date,Value Date,Statement Code,Description,Supplementary Code,'
          'Supplementary Code Description,Client Reference,Additional Reference,Status,Currency,'
          'Debit Amount,Credit Amount',
      for (final row in rows.reversed)
        '${_words(row.day)},,ICT,${row.text},${row.text},FAST Payment,,,Settled,$currency,'
            '${_out(row)},${_in(row)}',
    ]);

DemoFile uobSavings(Month month, List<BankRow> rows) => _csv('uob-one-${month.iso}.csv', [
  'United Overseas Bank Limited. Company Reg No. 000000000X,,,,',
  ',,,,',
  'Account Statement Details,,,,',
  ',,,,',
  'Account Number:,1112223334,SGD,,',
  'Account Type:,One Account,,,',
  'Statement Period:,${_words(month.first)} To ${_words(month.last)},,,',
  'Transaction Date,Transaction Description,Withdrawal,Deposit,Available Balance',
  for (final row in rows.reversed)
    '${_words(row.day)},${row.text},${_out(row)},${_in(row)},${cents(row.balance)}',
]);

DemoFile ocbc(Month month, List<BankRow> rows, int balance) => _csv('360-${month.iso}.csv', [
  'Account details for:,360 Account 111-222222-333',
  'Available Balance,"${cents(balance, grouped: true)}"',
  'Ledger Balance,"${cents(balance, grouped: true)}"',
  '',
  'Transaction History',
  'Transaction date,Value date,Description,Withdrawals(SGD),Deposits(SGD)',
  for (final row in rows.reversed)
    '${_slashed(row.day)},${_slashed(row.day)},${row.text},${_out(row)},${_in(row)}',
]);

DemoFile citi(Month month, List<BankRow> rows) => _csv('citi-${month.iso}.csv', [
  for (final row in rows.reversed)
    '"${_slashed(row.day)}","${row.text}","${_out(row).isEmpty ? '' : '-${_out(row)}'}",'
        '"${_in(row)}","\'5555222233337731\'"',
]);

/// A file from a bank the app has no format for, so that somebody has to label its columns: its
/// name stands above the names of the columns, money in and money out are apart, the balance is
/// written with a thousands separator, and the days don't say which number is the month.
DemoFile unknownBank(Month month) {
  const rows = [
    (2, 'Salary — Lantern Labs', 412000),
    (4, 'Hillside Rent', -240000),
    (5, 'Bright Power', -18100),
    (8, 'Kestrel Mobile', -4815),
    (9, 'Greenhouse Grocers', -8640),
    (11, 'Transfer to Savings Plus', -50000),
    (12, 'Refund — Cycle Works', 7420),
  ];
  final lines = [
    'Harbour Trust Bank,,,,',
    'Account activity for 88-214-7,,,,',
    ',,,,',
    'Posted,Narrative,Paid Out,Paid In,Running Balance',
  ];
  var balance = 418650;
  for (final (day, text, amount) in rows) {
    balance += amount;
    lines.add(
      '${_slashed(month.first.addDays(day - 1))},$text,${amount < 0 ? cents(-amount) : ''},'
      '${amount < 0 ? '' : cents(amount)},"${cents(balance, grouped: true)}"',
    );
  }
  return _csv('harbour-trust-${month.iso}.csv', lines);
}

DemoFile saxo(Month month, List<BankRow> rows) => _csv('saxo-usd-${month.iso}.csv', [
  'Account ID,Posting Date,Value Date,Event,Net Change,Cash Balance,Comment',
  for (final row in rows.reversed)
    '11111/222222,${_words(row.day).replaceAll(' ', '-')},${_words(row.day).replaceAll(' ', '-')},'
        '${row.text},${cents(row.amount)},${cents(row.balance)},',
]);

DemoFile wise(String currency, Month month, List<BankRow> rows) => _csv(
  'wise-${currency.toLowerCase()}-${month.iso}.csv',
  [
    'TransferWise ID,Date,Date Time,Amount,Currency,Description,Payment Reference,Running Balance,'
        'Exchange From,Exchange To,Exchange Rate,Payer Name,Payee Name,Payee Account Number,'
        'Merchant,Card Last Four Digits,Card Holder Full Name,Attachment,Note,Total fees,'
        'Exchange To Amount,Transaction Type,Transaction Details Type',
    for (final (i, row) in rows.indexed.toList().reversed)
      [
        row.conversion?.id ?? 'TRANSFER-${month.iso}-$currency-$i',
        _dashed(row.day),
        '${_dashed(row.day)} 09:30:00.000',
        cents(row.amount),
        currency,
        if (row.conversion case (:final amount, :final from, :final becomes, :final to, id: _))
          'Converted ${cents(amount)} $from to ${cents(becomes)} $to'
        else
          row.text,
        '',
        cents(row.balance),
        if (row.conversion case (:final amount, :final from, :final becomes, :final to, id: _))
          '$from,$to,${(becomes / amount).toStringAsFixed(4)}'
        else
          ',,',
        ',,,,,,,',
        '0.00',
        row.conversion == null ? '' : cents(row.conversion!.becomes),
        row.amount < 0 ? 'DEBIT' : 'CREDIT',
        row.conversion == null ? 'TRANSFER' : 'CONVERSION',
      ].join(','),
  ],
);

/// Trades of units, which show no balance.
DemoFile ocbcSecurities(List<({Day day, String code, String name, int units, int price})> trades) =>
    _csv('ocbc-securities.csv', [
      'Generated on 31-03-2030 09:00 SGT',
      'Date,Account,Code,Name,Action,Quantity,Price,Nett amount,Contract/Reference,',
      for (final (i, trade) in trades.indexed.toList().reversed) ...[
        '"${_slashed(trade.day)}","CDP","${trade.code}","${trade.name}",'
            '"${trade.units < 0 ? 'Sell' : 'Buy'}","${trade.units.abs()}","${cents(trade.price)}",'
            '"${cents(trade.units.abs() * trade.price + (trade.units < 0 ? -1070 : 1070))}",'
            '"${'${i + 1}'.padLeft(10, '0')}",',
        ',1234567,SGX,Stock,,,SGD,SGD,,',
      ],
    ]);

/// A card statement as a PDF. [before] and [total] are what was owed, as a card shows it. The total
/// can be another than the rows add up to.
DemoFile uobCard(Day day, List<BankRow> rows, {required int before, required int total}) {
  const card = '4417-2222-3333-4417', left = 48.0, right = 547.0, mostRows = 26;
  final pages = <PdfPage>[];
  var y = 0.0;
  late PdfPage page;
  void amount(int cents_, {bool isBold = false}) => page.text(
    '${cents(cents_.abs(), grouped: true)}${cents_ < 0 ? ' CR' : ''}',
    right,
    y,
    toLeft: true,
    isBold: isBold,
  );
  void start() {
    page = PdfPage();
    pages.add(page);
    page.text('ONE VISA CARD', left, 60, size: 13, isBold: true);
    y = 92;
    if (pages.length == 1) {
      page.text('Statement Summary', left, 88, isBold: true);
      page.text('Statement Date', left, 104);
      page.text(_words(day).toUpperCase(), 156, 104);
      page.text('Payment Due Date', left, 118);
      page.text(_words(day.addDays(21)).toUpperCase(), 156, 118);
      page.text('Total Amount Due', left, 132);
      page.text(cents(total, grouped: true), 156, 132, isBold: true);
      y = 172;
    }
    page.text('$card ALEX EXAMPLE${pages.length == 1 ? '' : ' (continued)'}', left, y);
    y += 20;
    page.text('Post', left, y, isBold: true);
    page.text('Trans', 100, y, isBold: true);
    page.text('Description of Transaction', 156, y, isBold: true);
    page.text('Transaction Amount', right, y, toLeft: true, isBold: true);
    y += 12;
    page.text('Date', left, y, isBold: true);
    page.text('Date', 100, y, isBold: true);
    page.text('SGD', right, y, toLeft: true, isBold: true);
    page.line(left, right, y + 6);
    y += 20;
  }

  void end() {
    page.line(left, right, 800);
    page.text('United Overseas Bank Limited   80 Example Street', left, 812, size: 7);
    page.text('Page ${pages.length}', right, 812, size: 7, toLeft: true);
  }

  String short(Day day) => _words(day).substring(0, 6).toUpperCase();
  start();
  page.text('PREVIOUS BALANCE', 156, y);
  amount(before);
  y += 18;
  for (final (i, row) in rows.indexed) {
    if (i > 0 && i % mostRows == 0) {
      end();
      start();
    }
    page.text(short(row.day), left, y);
    page.text(short(row.purchased), 100, y);
    page.text(row.text, 156, y);
    amount(-row.amount);
    y += 18;
  }
  page.line(left, right, y - 10);
  y += 4;
  page.text('SUB TOTAL', 156, y);
  amount(total);
  y += 18;
  page.text('TOTAL BALANCE FOR ONE VISA CARD', 156, y, isBold: true);
  amount(total, isBold: true);
  y += 30;
  page.text('Please note that you have to pay by the due date.', left, y);
  end();
  return (name: 'uob-visa-${day.month.iso}.pdf', bytes: pdf(pages));
}
