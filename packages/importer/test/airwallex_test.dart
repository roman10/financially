/// Airwallex's statement, drawn here with invented rows. The room between the lines is as in a real one.
library;

import 'dart:typed_data';

import 'package:importer/importer.dart';
import 'package:test/test.dart';

import '../../pdf_text/test/pdf_writer.dart';
import 'helpers.dart';

typedef _Row = ({
  String kind,
  String day,
  List<String> about,
  String? into,
  String? out,
  String after,
});

/// Has pieces of text whose boxes start [top] below the top of the page.
class _Page {
  final _drawn = StringBuffer();

  /// Letters are narrower than those that [drawn] makes, so that as many fit as in a real one.
  static const _narrow = 0.75;

  void left(num x, double top, String text, {double size = 10.4}) =>
      _drawn.write(drawn(text, x, 842 - top - size * 0.8, turn: '$_narrow 0 0 1', size: size));
  void right(num x, double top, String text) =>
      left(x - text.length * 10.4 * letterWidth * _narrow, top, text);

  @override
  String toString() => '$_drawn';
}

/// Each of [pages] has some rows. [gap] is the room between two of them.
Uint8List _statement(List<List<_Row>> pages, {required String end, double gap = 14}) => pdf([
  for (final (i, rows) in pages.indexed) _page(rows, i, pages.length + 1, end, gap),
  // The last one only explains things.
  '${_Page()
    ..right(565, 25, 'Web: airwallex.com')
    ..left(38, 96, 'Important information')
    ..left(38, 212, 'Card - Funds spent with a card.', size: 8.1)
    ..right(567, 817, 'Page ${pages.length + 1} of ${pages.length + 1}')}',
]);

String _page(List<_Row> rows, int at, int pages, String end, double gap) {
  final page = _Page()
    ..right(565, 25, 'Web: airwallex.com')
    ..right(565, 38, 'Email support: airwallex.com')
    ..left(38, 96, 'Account Holder')
    ..left(316.5, 96, 'Account Details')
    ..left(38, 112, 'EXAMPLE PTE. LTD.')
    ..left(316.5, 112, 'Account number: 1234567890');
  final isFirst = at == 0, isLast = at == pages - 2;
  if (isFirst) {
    page
      ..left(37.5, 183, 'USD Account Summary')
      ..left(37.5, 212, 'Starting balance on Jan 01 2030', size: 8.1)
      ..right(283, 212, '0.00 USD')
      ..left(37.5, 299, 'Ending balance on Dec 31 2030', size: 8.1)
      ..right(283, 299, end);
  }
  var y = isFirst ? 348.0 : 171.0;
  page
    ..left(38, y, 'USD Account Activity${isFirst ? '' : ' (Continued)'}')
    ..right(557, y, 'Jan 01 2030 to Dec 31 2030')
    ..left(38, y += 24, 'Date')
    ..left(109, y, 'Details')
    ..right(358.4, y, 'Credit')
    ..right(457.7, y, 'Debit')
    ..right(557, y, 'Balance');
  if (isFirst) {
    page
      ..left(109, y += 24, 'Starting balance')
      ..right(557, y, '0.00 USD');
    y += 25.9;
  } else {
    y += 21;
  }
  for (final (:kind, :day, :about, :into, :out, :after) in rows) {
    page.left(109, y, kind);
    for (final (i, line) in about.indexed) {
      page.left(109, y + 18.2 + 16 * i, line, size: 8.1);
    }
    final middle = y + 12.5 + 8 * (about.length - 2);
    page
      ..left(38, middle, day)
      ..right(557, middle, after);
    if (into != null) page.right(358.4, middle, into);
    if (out != null) page.right(457.7, middle, out);
    y += 12 + gap + 16 * about.length;
  }
  if (isLast) {
    page
      ..left(109, y, 'Ending balance')
      ..right(557, y, end);
  }
  page.right(567, 817, 'Page ${at + 1} of $pages');
  return '$page';
}

const List<List<_Row>> _rows = [
  [
    (
      kind: 'Deposit',
      day: 'Mar 04 2030',
      about: ['SAMPLE CLIENT | Ref: INV-', 'AB12-0001 | EXAMPLE |', '1234567890 | 0000-', '4444'],
      into: '1,500.00 USD',
      out: null,
      after: '1,500.00 USD',
    ),
    (
      kind: 'Card',
      day: 'Mar 09 2030',
      about: ['KITE SHOP, SINGAPORE,', '(Example card): USD 20.00'],
      into: null,
      out: '20.00 USD',
      after: '1,480.00 USD',
    ),
    (
      kind: 'Card',
      day: 'Mar 12 2030',
      about: ['Lantern Travel, (Example', 'card): SGD 130.00', '1 USD = 1.300000 SGD'],
      into: null,
      out: '100.00 USD',
      after: '1,380.00 USD',
    ),
  ],
  [
    (
      kind: 'Payout',
      day: 'Apr 02 2030',
      about: ['Pay USD 80.00 to Harbour'],
      into: null,
      out: '80.00 USD',
      after: '1,300.00 USD',
    ),
    (
      kind: 'Deposit',
      day: 'Apr 05 2030',
      about: ['OTHER CLIENT | Ref: INV-', 'AB12-0002 | EXAMPLE |', '1234567890'],
      into: '200.00 USD',
      out: null,
      after: '1,500.00 USD',
    ),
  ],
];

void main() {
  final formats = builtInFormats();
  List<String> read(Uint8List bytes) => describe(readStatement('statement.pdf', bytes, formats));

  test('every line about a row is on that row, also those above its day', () {
    final said = read(_statement(_rows, end: '1,500.00 USD'));
    expect(said.first, 'Airwallex Assets:Airwallex 1234567890 USD addsUp');
    expect(
      [
        for (final line in said.skip(1))
          if (!line.startsWith('start of')) line.substring(line.indexOf(' ') + 1),
      ],
      [
        '2030-03-04 1500.00 | Deposit SAMPLE CLIENT | Ref: INV- AB12-0001 | EXAMPLE | 1234567890 | '
            '0000- 4444',
        '2030-03-09 -20.00 | Card KITE SHOP, SINGAPORE, (Example card): USD 20.00',
        '2030-03-12 -100.00 | Card Lantern Travel, (Example card): SGD 130.00 1 USD = 1.300000 SGD',
        '2030-04-02 -80.00 | Payout Pay USD 80.00 to Harbour',
        '2030-04-05 200.00 | Deposit OTHER CLIENT | Ref: INV- AB12-0002 | EXAMPLE | 1234567890',
      ],
    );
  });

  test('money that was changed names what it became, and a card’s doesn’t', () {
    final said = read(
      _statement([
        [
          _rows.first.first,
          (
            kind: 'Conversion',
            day: 'Mar 05 2030',
            about: ['Buy SGD 1,300.00', '1 USD = 1.300000 SGD'],
            into: null,
            out: '1,000.00 USD',
            after: '500.00 USD',
          ),
          (
            kind: 'Conversion',
            day: 'Mar 06 2030',
            about: ['Sell SGD', '130.00', '1 USD = 1.300000 SGD'],
            into: '100.00 USD',
            out: null,
            after: '600.00 USD',
          ),
        ],
      ], end: '600.00 USD'),
    );
    expect(said.first, endsWith('USD addsUp'));
    expect(said.join('\n'), contains('-1000.00 (-1300.00 SGD) | Conversion Buy SGD 1,300.00'));
    expect(said.join('\n'), contains(' 100.00 (130.00 SGD) | Conversion Sell SGD 130.00'));
    expect(said.join('\n'), isNot(contains('1500.00 (')));
  });

  test('rows can be closer together, but if nothing tells them apart, a person is told', () {
    final said = read(_statement(_rows, end: '1,500.00 USD'));
    expect(read(_statement(_rows, end: '1,500.00 USD', gap: 12)), said);
    final close = read(_statement(_rows, end: '1,500.00 USD', gap: 6));
    expect(close.where((line) => line.contains('unreadable-row')), hasLength(greaterThan(5)));
  });

  test('a file with only one row is read too', () {
    final said = read(
      _statement([
        [_rows.first.first],
      ], end: '1,500.00 USD'),
    );
    expect(said.first, endsWith('USD addsUp'));
    expect(
      said.last,
      contains('Deposit SAMPLE CLIENT | Ref: INV- AB12-0001 | EXAMPLE | 1234567890'),
    );
  });

  test('a row whose day can’t be read is reported, and the others are read', () {
    final rows = [
      [
        _rows.first.first,
        (
          kind: 'Card',
          day: 'Mar ?9 2030',
          about: ['KITE SHOP,', 'SINGAPORE'],
          into: null,
          out: '20.00 USD',
          after: '1,480.00 USD',
        ),
        _rows.first.last,
      ],
      _rows.last,
    ];
    final said = read(_statement(rows, end: '1,500.00 USD'));
    expect(said.where((line) => line.contains('unreadable-row')), isNotEmpty);
    expect(said.where((line) => line.contains(' | ')), hasLength(4));
    expect(said.first, contains('doesNotAddUp'));
  });
}
