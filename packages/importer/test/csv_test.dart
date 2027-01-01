import 'dart:convert';
import 'dart:typed_data';

import 'package:importer/src/csv.dart';
import 'package:test/test.dart';

/// Each row as the lines it starts and ends on, and its cells.
List<String> read(String text, {String separator = ','}) => [
  for (final r in readCsv(text, separator: separator))
    '${r.line}-${r.endLine} ${jsonEncode(r.cells)}',
];

void main() {
  test('cells are trimmed, and empty ones are kept', () {
    expect(read(' a ,b,,'), ['1-1 ["a","b","",""]']);
  });

  test('quotes can hold separators, quotes and line breaks', () {
    expect(read('"a, b","say ""hi""","one\ntwo"\nnext'), [
      r'1-2 ["a, b","say \"hi\"","one\ntwo"]',
      '3-3 ["next"]',
    ]);
  });

  test('every kind of line break counts as one line', () {
    for (final eol in ['\n', '\r\n', '\r']) {
      expect(read('a$eol"b${eol}c$eol",d$eol${eol}e$eol'), [
        '1-1 ["a"]',
        '2-4 ${jsonEncode(['b${eol}c', 'd'])}',
        '5-5 [""]',
        '6-6 ["e"]',
      ], reason: jsonEncode(eol));
    }
  });

  test('a quote that is never closed is an ordinary character', () {
    expect(read('a,"b\nc,d'), [r'1-1 ["a","\"b"]', '2-2 ["c","d"]']);
  });

  test('a quote that isn’t around a whole cell is an ordinary character', () {
    expect(read('5" pipe,b\n"c" '), [r'1-1 ["5\" pipe","b"]', '2-2 ["c"]']);
    expect(read('1,"5 inch" pipe,a\n2,"b",c'), [
      r'1-1 ["1","\"5 inch\" pipe","a"]',
      '2-2 ["2","b","c"]',
    ]);
    expect(read('1,"pipe,a\n2,"b",c'), [r'1-1 ["1","\"pipe","a"]', '2-2 ["2","b","c"]']);
  });

  test('other separators', () {
    expect(read('a;"b;c";d,e', separator: ';'), ['1-1 ["a","b;c","d,e"]']);
    expect(read('a\tb', separator: '\t'), ['1-1 ["a","b"]']);
  });

  test('an empty file has no rows', () => expect(readCsv(''), isEmpty));

  test('a cell past the end is empty', () => expect(readCsv('a').single[5], ''));

  test('text is UTF-8, or Latin-1 when it can’t be', () {
    String? decode(List<int> bytes) => decodeText(Uint8List.fromList(bytes));
    expect(decode(utf8.encode('Café')), 'Café');
    expect(decode([0xef, 0xbb, 0xbf, ...utf8.encode('Café')]), 'Café');
    expect(decode(latin1.encode('Café')), 'Café');
    // As Windows writes them: €5 – “Café”.
    expect(
      decode([0x80, 0x35, 0x20, 0x96, 0x20, 0x93, ...latin1.encode('Café'), 0x94]),
      '€5 – “Café”',
    );
    expect(decode([0x50, 0x4b, 0, 0]), isNull);
  });
}
