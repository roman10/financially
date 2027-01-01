import 'dart:io';
import 'dart:math';

import 'package:ledger/src/beancount/parser.dart';
import 'package:ledger/src/beancount/printer.dart';
import 'package:ledger/src/day.dart';
import 'package:ledger/src/decimal.dart';
import 'package:ledger/src/model.dart';
import 'package:test/test.dart';

final _fixtures = Directory('test/fixtures').existsSync()
    ? 'test/fixtures'
    : 'packages/ledger/test/fixtures';

String _print(ParsedFile file, {bool ids = true}) => printBeancount(
  settings: [for (final s in file.settings) s.value],
  entries: [for (final e in file.entries) e.value],
  trailing: file.trailing,
  ids: ids,
);

final _day = Day(2026, 1, 2);
final _five = Decimal.parse('5.00');

void main() {
  test('writes a readable file', () {
    final text = printBeancount(
      settings: const [
        Option('title', 'Mine'),
        Option('operating_currency', 'SGD'),
        Plugin('a.b', before: ['; why'], comment: '; c'),
      ],
      entries: [
        Transaction(
          Head(
            _day,
            id: 'id1',
            tags: const ['food'],
            links: const ['r-1'],
            before: const ['* January'],
            comment: '; beside',
            after: const ['; last'],
          ),
          payee: 'Kopitiam',
          narration: 'Lunch "set"',
          postings: [
            Posting('Assets:Cash', number: -_five, currency: 'SGD', comment: '; coins'),
            const Posting(
              'Expenses:Food',
              flag: '!',
              before: ['; above'],
              meta: {'seat': TextValue('12')},
            ),
          ],
        ),
        Open(Head(_day), 'Expenses:Food'),
        Open(Head(_day), 'Assets:Cash', currencies: const ['SGD', 'V'], booking: 'FIFO'),
        Price(Head(_day), 'USD', Decimal.parse('1.35'), 'SGD'),
        Balance(Head(_day), 'Assets:Cash', _five, 'SGD', tolerance: Decimal.parse('0.01')),
      ],
      trailing: const ['; the end'],
    );
    expect(text, '''
option "title" "Mine"
option "operating_currency" "SGD"

; why
plugin "a.b" ; c

2026-01-02 open Expenses:Food
2026-01-02 open Assets:Cash SGD,V "FIFO"

2026-01-02 balance Assets:Cash                   5.00 ~ 0.01 SGD

2026-01-02 price USD                                    1.35 SGD

* January
2026-01-02 * "Kopitiam" "Lunch \\"set\\"" #food ^r-1 ; beside
  fin-id: "id1"
  Assets:Cash                                          -5.00 SGD ; coins
  ; above
  ! Expenses:Food
    seat: "12"
  ; last

; the end
''');
  });

  test('a long account name moves the amounts of its own entry only', () {
    final long = 'Assets:${'Long' * 15}';
    final text = printEntry(
      Transaction(
        Head(_day),
        postings: [
          Posting(long, number: _five, currency: 'SGD'),
          Posting('Assets:Cash', number: -_five, currency: 'SGD'),
        ],
      ),
    );
    final [_, first, second] = text.split('\n');
    expect(first, '  $long  5.00 SGD');
    expect(second.length, first.length);
  });

  test('leaves ids out when asked', () {
    final entry = Close(Head(_day, id: 'abc'), 'Assets:Cash');
    expect(printEntry(entry, ids: false), '2026-01-02 close Assets:Cash');
    expect(printEntry(entry), '2026-01-02 close Assets:Cash\n  fin-id: "abc"');
  });

  test('costs and prices read back as they were', () {
    for (final written in [
      '{}',
      '{100 USD}',
      '{{500 USD}}',
      '{100 # 5 USD}',
      '{USD}',
      '{100}',
      '{V }',
      '{100 USD, 2026-01-01, "lot \\"1\\""}',
      '{*}',
      '{100 USD, *}',
      '@',
      '@@',
      '@ 1.35 SGD',
      '@@ 135 SGD',
      '@ SGD',
      '{} @ 1.35 SGD',
    ]) {
      final text = '2026-01-02 *\n  Assets:Cash  1 ABC $written\n';
      final printed = printEntry(parseBeancount(text).entries.single.value);
      expect(printed, endsWith(' 1 ABC $written'));
    }
  });

  test('raw text is not changed, and carries its id, tags and details around it', () {
    final raw = Raw(
      Head(_day, id: 'abc', tags: const ['t'], meta: const {'kk': BoolValue(true)}),
      '2026-01-02 nonsense "x"\n    odd:   spacing',
    );
    expect(printEntry(raw), '''
pushtag #t
pushmeta fin-id: "abc"
pushmeta kk: TRUE
2026-01-02 nonsense "x"
    odd:   spacing
popmeta kk:
popmeta fin-id:
poptag #t''');
    final back = parseBeancount(printEntry(raw));
    expect(back.problems.single.code, 'unreadable-entry');
    expect(
      back.entries.single.value.toFields(const PlainAccounts()),
      raw.toFields(const PlainAccounts()),
    );
    expect(back.entries.single.value.id, 'abc');
  });

  test('raw text with an open quote cannot swallow what follows', () {
    final text = printBeancount(
      entries: [
        Raw(Head(_day), '2026-01-02 note Assets:Cash "never closed'),
        Event(Head(Day(2026, 1, 3)), 'city', 'Taipei'),
      ],
    );
    expect('"'.allMatches(text.split('2026-01-03').first), hasLength(2));
    final back = parseBeancount(text);
    expect((back.entries.first.value as Raw).text, '2026-01-02 note Assets:Cash "never closed');
    expect(back.entries.last.value, isA<Event>());
    expect(_print(back), text);
  });

  test('raw text with a quote inside an unknown word is closed too', () {
    // Beancount takes `oops"` as one word, so for it the last quote opens a text.
    const text = '2026-01-02 oops" "x';
    final printed = printBeancount(
      entries: [Raw(Head(_day), text), Event(Head(Day(2026, 1, 3)), 'city', 'Taipei')],
    );
    expect(printed, startsWith('$text\n; " was never closed above.\n'));
    expect(_print(parseBeancount(printed)), printed);
  });

  test('raw lines next to each other stay apart', () {
    final printed = printBeancount(
      settings: const [RawSetting('oops'), RawSetting('  oops')],
      entries: const [],
    );
    expect(parseBeancount(printed).settings, hasLength(2));
  });

  test('a new id replaces an empty fin-id, and labels are written once', () {
    final entry = Note(
      Head(
        _day,
        id: 'abc',
        meta: const {'fin-id': TextValue('')},
        tags: const ['t', 't'],
        links: const ['l', 'l'],
      ),
      'Assets:Cash',
      'x',
    );
    expect(printEntry(entry), '2026-01-02 note Assets:Cash "x" #t ^l\n  fin-id: "abc"');
    expect(printEntry(entry, ids: false), endsWith('\n  fin-id: ""'));
    final raw = Raw(Head(_day, id: 'abc', meta: entry.head.meta, tags: const ['t', 't']), 'x');
    expect(printEntry(raw), 'pushtag #t\npushmeta fin-id: "abc"\nx\npopmeta fin-id:\npoptag #t');
  });

  test('what Beancount has no place for is still written', () {
    expect(
      printEntry(Close(Head(_day, tags: const ['t'], links: const ['l']), 'Assets:Cash')),
      '2026-01-02 close Assets:Cash\n  ; #t ^l',
    );
    expect(
      printEntry(Close(Head(_day, meta: const {'see': LinkValue('l')}), 'Assets:Cash')),
      '2026-01-02 close Assets:Cash\n  see: "^l"',
    );
    expect(
      printEntry(
        Custom(Head(_day), 'x', [
          NumberValue(_five),
          NumberValue(-_five),
          const CurrencyValue('SGD'),
          const TagValue('t'),
          const NullValue(),
        ]),
      ),
      '2026-01-02 custom "x" 5.00 (-5.00) "SGD" "#t" ""',
    );
    expect(
      printBeancount(
        entries: const [],
        trailing: const ['no semicolon', '* heading', 'two\nlines'],
      ),
      '; no semicolon\n* heading\n; two lines\n',
    );
  });

  test('entries that tie keep their order', () {
    final entries = [for (var i = 0; i < 100; i++) Event(Head(_day), 'n', '$i')];
    final back = parseBeancount(printBeancount(entries: entries)).entries;
    expect([for (final e in back) (e.value as Event).value], [for (var i = 0; i < 100; i++) '$i']);
  });

  group('writing, reading and writing again gives the same bytes', () {
    for (final name in ['torture', 'broken']) {
      for (final (form, change) in [
        ('as it is', (String s) => s),
        ('with Windows line endings', (String s) => s.replaceAll('\n', '\r\n')),
        ('with a byte order mark', (String s) => '\uFEFF$s'),
      ]) {
        test('$name.beancount $form', () {
          final text = change(File('$_fixtures/$name.beancount').readAsStringSync());
          final first = _print(parseBeancount(text));
          expect(_print(parseBeancount(first)), first);
        });
      }
    }

    test('entries made by the app, with any text in them', () {
      for (var seed = 0; seed < 400; seed++) {
        final random = _Entries(Random(seed));
        final entries = [for (var i = 0; i < 8; i++) random.entry(i)];
        final trailing = random.comments();
        final first = printBeancount(entries: entries, trailing: trailing);
        final back = parseBeancount(first);
        expect(_print(back), first, reason: 'seed $seed');
        expect(back.problems, isEmpty, reason: 'seed $seed');

        final sorted = entries..sort(Entry.compare);
        expect(back.entries.map((e) => _meaning(e.value)), sorted.map(_meaning), reason: '$seed');
      }
    });

    test('damaged files', () {
      final text = File('$_fixtures/torture.beancount').readAsStringSync();
      for (var seed = 0; seed < 300; seed++) {
        final first = _print(parseBeancount(_damage(text, Random(seed))));
        expect(_print(parseBeancount(first)), first, reason: 'seed $seed');
      }
    });
  });

  test('no comment in the torture file is lost', () {
    final text = File('$_fixtures/torture.beancount').readAsStringSync();
    final printed = _print(parseBeancount(text));
    final comments = [
      for (final m in RegExp(r'^[*:!&#].*|(?<!\S);.*', multiLine: true).allMatches(text)) m[0]!,
    ];
    expect(comments.length, greaterThan(30));
    for (final comment in comments) {
      expect(printed, contains(comment));
    }
  });
}

/// Everything an entry says, leaving out comments, which may move to a line of their own.
Object? _meaning(Entry entry) {
  Object? strip(Object? json) => switch (json) {
    final Map<String, Object?> map => {
      for (final MapEntry(:key, :value) in map.entries)
        if (!const {'before', 'comment', 'after'}.contains(key)) key: strip(value),
    },
    final List<Object?> list => list.map(strip).toList(),
    _ => json,
  };
  return [entry.id, strip(entry.toFields(const PlainAccounts()))];
}

String _damage(String text, Random random) {
  const junk = [
    '"',
    '\n',
    '\n\n',
    ' ',
    ';',
    '#',
    '{',
    '}',
    '@',
    ',',
    '\\',
    '\r',
    '\t',
    '9',
    '\n  ',
  ];
  for (var n = random.nextInt(4) + 1; n > 0; n--) {
    final at = random.nextInt(text.length);
    text = text.replaceRange(at, at + random.nextInt(2), junk[random.nextInt(junk.length)]);
  }
  return text;
}

/// Makes entries of every kind out of the characters most likely to cause trouble.
class _Entries {
  _Entries(this._random);
  final Random _random;

  static const _pieces = [
    '"',
    r'\',
    '\n',
    '\r',
    '\r\n',
    '\t',
    '\b',
    '\f',
    ';',
    ' ',
    '#a',
    '^b',
    '* c',
    '{',
    '}',
    '@',
    '|', //
    '2026-01-01 open Assets:Cash', '\n2026-01-01 * "x"', '\n  kk: 1', 'é', '現金', '🍜', r'\n', 'abc',
  ];

  T _pick<T>(List<T> list) => list[_random.nextInt(list.length)];
  bool get _sometimes => _random.nextInt(3) == 0;

  String text() => [for (var n = _random.nextInt(5); n > 0; n--) _pick(_pieces)].join();
  List<String> comments() => [for (var n = _random.nextInt(3); n > 0; n--) text()];
  String? comment() => _sometimes ? text() : null;
  String account() => _pick(['Assets:Cash', 'Income:Job', 'Expenses:Food:2nd', 'Assets:Bank-現金']);
  String currency() => _pick(['SGD', 'V', '/ES', "X'Y.Z_A-1"]);
  Day day() => Day(2026, 1, 1 + _random.nextInt(3));
  Decimal number() => Decimal.parse(_pick(['0', '-1', '5.00', '-0.001', '1234567.89']));

  Meta meta() => {
    for (final key in ['kk', 'open', 'camelCase-1'])
      if (_sometimes)
        key: _pick([
          TextValue(text()),
          NumberValue(number()),
          AmountValue(number(), currency()),
          DayValue(day()),
          AccountValue(account()),
          CurrencyValue(currency()),
          const TagValue('t/1'),
          BoolValue(_sometimes),
          const NullValue(),
        ]),
  };

  Posting posting() {
    final total = _sometimes;
    return Posting(
      account(),
      number: _sometimes ? null : number(),
      currency: _sometimes ? null : currency(),
      cost: _sometimes
          ? CostSpec(
              perUnit: total ? null : number(),
              total: total || _sometimes ? number() : null,
              currency: currency(),
              day: _sometimes ? day() : null,
              label: _sometimes ? text() : null,
              merge: _sometimes,
            )
          : null,
      price: _sometimes
          ? PriceSpec(
              number: _sometimes ? null : number(),
              currency: _sometimes ? null : currency(),
              total: _sometimes,
            )
          : null,
      flag: _sometimes ? _pick(['!', '*', 'P', '#']) : null,
      meta: meta(),
      before: comments(),
      comment: comment(),
    );
  }

  Entry entry(int index) {
    final kind = _random.nextInt(12), labels = const [0, 1, 2].contains(kind);
    final head = Head(
      day(),
      id: 'id$index',
      meta: meta(),
      tags: labels && _sometimes ? const ['a', 'b.c'] : const [],
      links: labels && _sometimes ? const ['r/1'] : const [],
      before: comments(),
      comment: comment(),
      after: comments(),
    );
    return switch (kind) {
      0 => Transaction(
        head,
        flag: _pick(['*', '!', 'P', '#']),
        payee: _sometimes ? text() : null,
        narration: text(),
        postings: [for (var n = _random.nextInt(4); n > 0; n--) posting()],
      ),
      1 => Note(head, account(), text()),
      2 => Document(head, account(), text()),
      3 => Open(
        head,
        account(),
        currencies: [for (var n = _random.nextInt(3); n > 0; n--) currency()],
        booking: _sometimes ? 'FIFO' : null,
      ),
      4 => Close(head, account()),
      5 => Commodity(head, currency()),
      6 => Balance(head, account(), number(), currency(), tolerance: _sometimes ? _tenth : null),
      7 => Pad(head, account(), from: account()),
      8 => Price(head, currency(), number(), currency()),
      9 => Event(head, text(), text()),
      10 => Query(head, text(), text()),
      _ => Custom(head, text(), [
        TextValue(text()),
        NumberValue(number()),
        AmountValue(number(), currency()),
        BoolValue(_sometimes),
        NumberValue(number()),
        DayValue(day()),
        AccountValue(account()),
      ]),
    };
  }

  static final _tenth = Decimal.parse('0.1');
}
