import 'dart:io';

import 'package:ledger/src/beancount/parser.dart';
import 'package:ledger/src/decimal.dart';
import 'package:ledger/src/model.dart';
import 'package:test/test.dart';

final _fixtures = Directory('test/fixtures').existsSync()
    ? 'test/fixtures'
    : 'packages/ledger/test/fixtures';

/// The only entry in [text], which must have no problems.
T _one<T extends Entry>(String text) {
  final file = parseBeancount(text);
  expect(file.problems.map((p) => p.message), isEmpty);
  return file.entries.single.value as T;
}

Map<String, Object?> _fields(Entry entry) => entry.toFields(const PlainAccounts());

/// The only posting of a transaction with [line] in it.
Posting _posting(String line) =>
    _one<Transaction>('2026-01-02 * "x"\n  Assets:Cash $line\n').postings.single;

List<(String, int?)> _problems(String text) => [
  for (final p in parseBeancount(text).problems) (p.code, p.line),
];

/// The reason [text] is kept raw, after checking that all of it is.
String _rawReason(String text) {
  final file = parseBeancount('$text\n2026-12-31 event "next" "fine"\n');
  expect(file.entries, hasLength(2));
  expect((file.entries.first.value as Raw).text, text);
  expect(file.entries.last.value, isA<Event>());
  return file.problems.single.message;
}

void main() {
  group('entries', () {
    test('transaction', () {
      expect(_fields(_one('2026-01-02 ! "Kopitiam" "Lunch" #food ^r-1 ; note\n  Assets:Cash\n')), {
        'day': '2026-01-02',
        'flag': '!',
        'payee': 'Kopitiam',
        'narration': 'Lunch',
        'tags': ['food'],
        'links': ['r-1'],
        'comment': '; note',
        'postings': [
          {'account': 'Assets:Cash'},
        ],
      });
      expect(_fields(_one('2026-01-02 txn')), {'day': '2026-01-02', 'flag': '*'});
      expect(_one<Transaction>('2026-01-02 * "Lunch"').payee, isNull);
      expect(_one<Transaction>('2026-01-02 P "Lunch"').flag, 'P');
      expect(_one<Transaction>('2026-01-02 # "Lunch"').flag, '#');
    });

    final others = {
      '2026-01-02 open Assets:Cash': {'account': 'Assets:Cash'},
      '2026/1/2 open Assets:Cash SGD, USD "FIFO"': {
        'account': 'Assets:Cash',
        'currencies': ['SGD', 'USD'],
        'booking': 'FIFO',
      },
      '2026-01-02 close Assets:Cash': {'account': 'Assets:Cash'},
      "2026-01-02 commodity X'Y.Z_A-1": {'currency': "X'Y.Z_A-1"},
      '2026-01-02 balance Assets:Cash 1,000.00 SGD': {
        'account': 'Assets:Cash',
        'number': '1000.00',
        'currency': 'SGD',
      },
      '2026-01-02 balance Assets:Cash 10 ~ 0.01 SGD': {
        'account': 'Assets:Cash',
        'number': '10',
        'tolerance': '0.01',
        'currency': 'SGD',
      },
      '2026-01-02 pad Assets:Cash Equity:Opening': {
        'account': 'Assets:Cash',
        'from': 'Equity:Opening',
      },
      '2026-01-02 price USD 1.35 SGD': {'currency': 'USD', 'number': '1.35', 'quote': 'SGD'},
      '2026-01-02 note Assets:Cash "Called" #bank ^t-1': {
        'account': 'Assets:Cash',
        'text': 'Called',
        'tags': ['bank'],
        'links': ['t-1'],
      },
      '2026-01-02 event "city" "Taipei"': {'name': 'city', 'value': 'Taipei'},
      '2026-01-02 query "all" "SELECT *"': {'name': 'all', 'sql': 'SELECT *'},
      '2026-01-02 document Assets:Cash "a.pdf" #scan': {
        'account': 'Assets:Cash',
        'path': 'a.pdf',
        'tags': ['scan'],
      },
      '2026-01-02 custom "budget" Expenses:Food "monthly" 400 SGD TRUE 2026-01-31 (-2)': {
        'name': 'budget',
        'values': [
          {'account': 'Expenses:Food'},
          'monthly',
          {'number': '400', 'currency': 'SGD'},
          true,
          {'date': '2026-01-31'},
          {'number': '-2'},
        ],
      },
    };
    others.forEach((text, fields) {
      test(text.split(' ')[1], () => expect(_fields(_one(text)), {'day': '2026-01-02', ...fields}));
    });

    test('tags and links can go on their own lines', () {
      final entry = _one('2026-01-02 * "x" #a\n  #b ^c ; why\n  ^d\n  Assets:Cash\n');
      expect(entry.head.tags, ['a', 'b']);
      expect(entry.head.links, ['c', 'd']);
      expect((entry as Transaction).postings.single.before, ['; why']);
    });

    test('details of every kind, on entries and postings', () {
      final entry = _one<Transaction>('''
2026-01-02 * "x"
  text: "a"
  number: 1,234.50
  amount: -12.00 SGD
  day: 2026-02-28
  account: Assets:Cash
  currency: USD
  tag: #t
  yes: TRUE
  no: FALSE
  null: NULL
  nothing:
  Assets:Cash
    seat: 12
''');
      expect(_fields(entry)['meta'], {
        'text': 'a',
        'number': {'number': '1234.50'},
        'amount': {'number': '-12.00', 'currency': 'SGD'},
        'day': {'date': '2026-02-28'},
        'account': {'account': 'Assets:Cash'},
        'currency': {'currency': 'USD'},
        'tag': {'tag': 't'},
        'yes': true,
        'no': false,
        'null': null,
        'nothing': null,
      });
      expect(entry.postings.single.meta.keys, ['seat']);
    });
  });

  test('missing and partly missing amounts', () {
    expect(_posting('').toJson(const PlainAccounts()), {'account': 'Assets:Cash'});
    expect(_posting('5.00').currency, isNull);
    expect(_posting('5.00').number, Decimal.parse('5'));
    expect(_posting('SGD').number, isNull);
    expect(_posting('SGD').currency, 'SGD');
  });

  test('costs', () {
    final costs = {
      '{}': <String, Object>{},
      '{100 USD}': {'perUnit': '100', 'currency': 'USD'},
      '{{500 USD}}': {'total': '500', 'currency': 'USD'},
      '{100 # 5 USD}': {'perUnit': '100', 'total': '5', 'currency': 'USD'},
      '{USD}': {'currency': 'USD'},
      '{2026-01-01}': {'day': '2026-01-01'},
      '{"lot"}': {'label': 'lot'},
      '{*}': {'merge': true},
      '{"lot", 2026-01-01, 100 USD}': {
        'perUnit': '100',
        'currency': 'USD',
        'day': '2026-01-01',
        'label': 'lot',
      },
    };
    costs.forEach((text, fields) => expect(_posting('1 ABC $text').cost!.toJson(), fields));
  });

  test('prices', () {
    final prices = {
      '@ 1.35 SGD': {'number': '1.35', 'currency': 'SGD'},
      '@@ 135 SGD': {'number': '135', 'currency': 'SGD', 'total': true},
      '@': <String, Object>{},
      '@@': {'total': true},
      '@ SGD': {'currency': 'SGD'},
      '@ 1.35': {'number': '1.35'},
    };
    prices.forEach((text, fields) => expect(_posting('1 USD $text').price!.toJson(), fields));
  });

  test('calculations', () {
    final sums = {
      '10 + 2.50 * 2': '15',
      '-(10+5.00)': '-15',
      '100 / 8': '12.5',
      '1 - 2 - 3': '-4',
      '-+5': '-5',
      '1,000,000.00': '1000000',
      '5.': '5',
    };
    sums.forEach((text, n) => expect(_posting('$text SGD').number, Decimal.parse(n), reason: text));
    expect(_posting('1 /ES').currency, '/ES');
  });

  test('text over several lines, with escapes', () {
    final entry = _one<Note>(
      '2026-01-02 note Assets:Cash "one\n2026-01-03 is no entry\n\\"two\\" \\\\ a\\tb\\n"',
    );
    expect(entry.text, 'one\n2026-01-03 is no entry\n"two" \\ a\tb\n');
    // A line in the text can end with a backslash only if the backslash is escaped.
    expect(_one<Note>('2026-01-02 note Assets:Cash "a\\\\\nb"').text, 'a\\\nb');
    expect(
      _rawReason('2026-01-02 note Assets:Cash "a\\\nb"'),
      'A line inside quotes cannot end with a backslash.',
    );
  });

  test('account names in other scripts and with other first parts', () {
    final file = parseBeancount('''
option "name_assets" "Vermögen"
2026-01-02 open Vermögen:Bank-現金:2nd
2026-01-02 open Assets:Cash
''');
    expect((file.entries.first.value as Open).account, 'Vermögen:Bank-現金:2nd');
    expect(file.problems.single.code, 'account-name');
    expect(file.problems.single.line, 3);
  });

  group('pushed tags and details', () {
    test('reach the entries Beancount gives them to', () {
      final file = parseBeancount('''
pushtag #trip
pushmeta place: "Taipei"
pushmeta place: "Tainan"
2026-01-02 * "one" #own
2026-01-02 * "two"
  place: "its own"
2026-01-02 note Assets:Cash "three"
2026-01-02 event "city" "four"
popmeta place:
2026-01-03 * "five"
popmeta place:
poptag #trip
2026-01-03 * "six"
''');
      expect(file.problems, isEmpty);
      expect(
        [
          for (final e in file.entries)
            (e.value.head.tags.join(' '), (e.value.head.meta['place'] as TextValue?)?.text),
        ],
        [
          ('own trip', 'Tainan'),
          ('trip', 'its own'),
          ('trip', null),
          ('', null),
          ('trip', 'Taipei'),
          ('', null),
        ],
      );
    });

    test('are reported when they never end or never began', () {
      expect(_problems('pushtag #a\npushmeta kk: 1\n'), [
        ('push-without-pop', 1),
        ('push-without-pop', 2),
      ]);
      expect(_problems('\npoptag #a\npopmeta kk:\n'), [
        ('pop-without-push', 2),
        ('pop-without-push', 3),
      ]);
    });

    test('are reported when no entry takes them', () {
      expect(_problems('pushtag #a\n2026-01-02 close Assets:Cash\npoptag #a\n'), [
        ('unused-push', 1),
      ]);
      expect(_problems('pushmeta kk: 1\n2026-01-02 close Assets:Cash\npopmeta kk:\n'), [
        ('unused-push', 1),
      ]);
    });
  });

  test('settings and includes', () {
    final file = parseBeancount('''
; about the title
option "title" "Mine" ; why
plugin "a.b"
plugin "c.d" "{'x': 1}"
include "accounts/*.beancount"
''');
    expect(file.problems, isEmpty);
    final [title, first, second] = [for (final s in file.settings) s.value];
    expect(title, isA<Option>().having((o) => (o.name, o.value), 'option', ('title', 'Mine')));
    expect(title.before, ['; about the title']);
    expect(title.comment, '; why');
    expect((first as Plugin).config, isNull);
    expect((second as Plugin).config, "{'x': 1}");
    expect(file.includes.single.value, 'accounts/*.beancount');
    expect(file.includes.single.line, 5);
  });

  test('fin-id becomes the id', () {
    final entry = _one('2026-01-02 close Assets:Cash\n  fin-id: "abc"\n  other: "x"\n');
    expect(entry.id, 'abc');
    expect(entry.head.meta.keys, ['other']);
  });

  group('comments', () {
    test('stay where they were', () {
      final file = parseBeancount('''
* Heading
; above
2026-01-02 * "x" ; beside
  ; above a posting
  Assets:Cash  1 SGD ; beside a posting
  ; at the end

#+STARTUP: showall
; last
''');
      expect(file.problems, isEmpty);
      final entry = file.entries.single.value as Transaction;
      expect(entry.head.before, ['* Heading', '; above']);
      expect(entry.head.comment, '; beside');
      expect(entry.head.after, ['; at the end']);
      expect(entry.postings.single.before, ['; above a posting']);
      expect(entry.postings.single.comment, '; beside a posting');
      expect(file.trailing, ['#+STARTUP: showall', '; last']);
    });

    test('beside lines that are not kept move to the next entry', () {
      final file = parseBeancount('''
include "a" ; one
pushtag #t ; two
2026-01-02 * "x"
  kk: 1 ; three
poptag #t ; four
''');
      final head = file.entries.single.value.head;
      expect(
        [...head.before, ...head.after, ...file.trailing],
        ['; one', '; two', '; three', '; four'],
      );
    });
  });

  test('Windows line endings and a byte order mark change nothing', () {
    const text = '; c\n2026-01-02 * "x" ; d\n  kk: 1\n  Assets:Cash  1 SGD ; e\n; f\n';
    final plain = parseBeancount(text),
        windows = parseBeancount('\uFEFF${text.replaceAll('\n', '\r\n')}');
    expect(windows.problems, isEmpty);
    expect(_fields(windows.entries.single.value), _fields(plain.entries.single.value));
    expect(windows.trailing, plain.trailing);
  });

  test('a heading mark alone on a Windows line is a comment', () {
    expect(_problems('*\r\n#\r\n'), isEmpty);
  });

  test('a byte order mark left between joined files changes nothing', () {
    final file = parseBeancount(
      '2026-01-02 close Assets:A\n\uFEFF2026-01-03 close Assets:B\n\uFEFF',
    );
    expect(file.problems, isEmpty);
    expect(file.entries, hasLength(2));
    expect(file.trailing, isEmpty);
  });

  test('where things are', () {
    final file = parseBeancount(
      '\n; c\n2026-01-02 * "x"\n  Assets:Cash\n  ; c\n\n2026-01-03 * "y"',
      source: 'a.beancount',
    );
    expect(
      [for (final e in file.entries) (e.source, e.line, e.endLine)],
      [('a.beancount', 3, 5), ('a.beancount', 7, 7)],
    );
  });

  group('mistakes', () {
    test('never touch the entries around them', () {
      final text = File('$_fixtures/broken.beancount').readAsStringSync();
      final file = parseBeancount(text), lines = text.split('\n');
      expect(
        [
          for (final e in file.entries)
            if (e.value case Transaction(:final narration)) narration,
        ],
        [for (var i = 1; i <= 8; i++) 'Good $i'],
      );
      expect(
        [for (final p in file.problems) (p.code, p.line, p.entry != null)],
        [
          ('unreadable-line', 3, false),
          ('unreadable-entry', 5, true),
          ('unreadable-entry', 12, true),
          ('unreadable-entry', 18, true),
          ('unreadable-entry', 26, true),
          ('unreadable-entry', 29, true),
          ('unreadable-entry', 35, true),
          ('unreadable-line', 37, false),
          ('unreadable-entry', 40, true),
        ],
      );
      for (final Located(:value, :line, :endLine) in [...file.entries, ...file.settings]) {
        final written = lines.sublist(line - 1, endLine).join('\n');
        if (value case Raw(:final text) || RawSetting(:final text)) expect(text, written);
      }
    });

    test('below a blank line leave the entry above alone', () {
      const stray = '  Assets:Cash  -1 SGD\n  Assets:Bank  1 SGD';
      for (final above in [
        '2026-01-02 open Assets:Cash',
        '2026-01-02 * "x"\n  Assets:Cash  2 SGD\n  Assets:Bank  -2 SGD',
        '2026-01-02 * "x"\n  Assets:Cash  2 SGD\n  Assets:Bank',
      ]) {
        final file = parseBeancount('$above\n\n$stray\n');
        expect(file.entries.single.value, isNot(isA<Raw>()), reason: above);
        expect((file.settings.single.value as RawSetting).text, stray);
        expect(file.problems.single.code, 'unreadable-line');
      }
      // Here the lines are the missing half of the entry, so the two are kept together.
      final cut = parseBeancount(
        '2026-01-02 * "x"\n  Assets:Cash  2 SGD\n\n  Assets:Bank  -2 SGD\n',
      );
      expect(cut.entries.single.value, isA<Raw>());
      expect(cut.settings, isEmpty);
    });

    test('say what is wrong', () {
      final reasons = {
        '2026-02-30 open Assets:Cash': 'There is no such day as 2026-02-30.',
        '2026-01-02 opne Assets:Cash':
            'Expected a kind of entry such as “open” or “*” after the date, but found “opne”.',
        '2026-01-02 open Cash': 'Expected an account such as Assets:Cash, but found “Cash”.',
        '2026-01-02 price USD 1,35 SGD': '“1,35” has a comma in the wrong place.',
        '2026-01-02 price USD 1/0 SGD': 'This divides by zero.',
        '2026-01-02 price USD (1 SGD': 'Expected a closing bracket, but found “SGD”.',
        '2026-01-02 event "a" "b': 'A text here is missing its closing quote.',
        '2026-01-02 * "a" "b" "c"':
            'A transaction can have two texts at most: who it was with, and what for.',
        '2026-01-02 custom "a" #tag':
            'Put this in quotes, or use a number, a date, an account, TRUE or FALSE.',
        '2026-01-02 open Assets:Cash\n  Assets:Cash':
            'Only details such as “category: "Food"” can go below this kind of entry.',
        '2026-01-02 *\n  Assets:Cash  1 ABC {1 USD, 2 USD}': 'A cost can have only one amount.',
        '2026-01-02 *\n  Assets:Cash  1 ABC {1 # USD}':
            'A cost with “#” needs both numbers, as in {100 # 5 USD}.',
        '2026-01-02 *\n  Assets:Cash  1 ABC {100 #5 USD}':
            'Put a space after “#”, as in {100 # 5 USD}.',
        '2026-01-02 price USD ${'(' * 100000}1 SGD':
            'This calculation has too many brackets or signs.',
        '2026-01-02 price USD ${'-' * 100000}1 SGD':
            'This calculation has too many brackets or signs.',
      };
      reasons.forEach((text, reason) => expect(_rawReason(text), reason));
    });

    test('Beancount forgives are kept and reported', () {
      expect(_problems('  2026-01-02 * "x"'), [('indented-entry', 1)]);
      expect(_problems('2026-01-02 * "x" | "y"'), [('old-separator', 1)]);
      expect(_problems('2026-01-02 *\n  Assets:Cash\n  #late'), [('late-tag', 3)]);

      final twice = parseBeancount('2026-01-02 * "x"\n  kk: 1\n  kk: 2\n');
      expect(twice.problems.single.code, 'repeated-key');
      expect(twice.entries.single.value.head.after, ['; kk: 2']);
    });

    test('keep the tags, details and id that were switched on', () {
      final file = parseBeancount(
        'pushtag #t\npushmeta fin-id: "abc"\n2026-01-02 nonsense\npopmeta fin-id:\npoptag #t\n',
      );
      final raw = file.entries.single.value as Raw;
      expect(raw.id, 'abc');
      expect(raw.head.tags, ['t']);
      expect(raw.text, '2026-01-02 nonsense');
    });
  });
}
