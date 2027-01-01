import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';
import 'package:prices/sources.dart';
import 'package:prices/src/sources/web.dart' show priceFrom, rounded;
import 'package:test/test.dart';

/// What the sources answer here is written by hand, in the shape that their documentation gives.
void main() {
  final asked = <Request>[];
  setUp(asked.clear);

  Web web(Object? Function(Uri) answer) => Web(
    MockClient((request) async {
      asked.add(request);
      return switch (answer(request.url)) {
        final int code => Response('', code),
        final String text => Response(text, 200),
        final json => Response(jsonEncode(json), 200),
      };
    }),
  );
  Day day(String iso) => Day.parse(iso);
  String said(FoundPrice p) => '${p.day.iso} ${p.of} ${p.number} ${p.currency}';
  Matcher fails(String why) =>
      throwsA(isA<SourceException>().having((e) => e.message, 'message', contains(why)));

  final usd = Wanted.rate('USD', 'SGD', from: day('2029-01-01'), to: day('2030-01-03'));
  final eur = Wanted.rate('EUR', 'SGD', from: day('2029-01-01'), to: day('2030-01-03'));
  final gbp = Wanted.rate('GBP', 'SGD', from: day('2029-01-01'), to: day('2030-01-03'));

  group('Frankfurter', () {
    test('is asked for whole years of the same currencies, whatever is wanted', () async {
      final fetched = await Frankfurter(
        web(
          (url) => [
            for (final (quote, rate) in [('USD', 1.1), ('SGD', 1.43), ('GBP', 0.9)])
              {
                'date': url.queryParameters['from'] == '2030-01-01' ? '2030-01-02' : '2029-06-01',
                'base': 'EUR',
                'quote': quote,
                'rate': rate,
              },
          ],
        ),
      ).fetch([usd, eur]);
      expect(fetched.prices.map(said), [
        '2029-06-01 USD 1.3 SGD',
        '2029-06-01 EUR 1.43 SGD',
        '2030-01-02 USD 1.3 SGD',
        '2030-01-02 EUR 1.43 SGD',
      ]);
      expect(fetched.done, [usd, eur]);
      expect(
        [
          for (final Request(:url) in asked)
            (url.queryParameters['from'], url.queryParameters['to']),
        ],
        [('2029-01-01', '2029-12-31'), ('2030-01-01', null)],
      );
      final once = asked.first.url;
      asked.clear();
      await Frankfurter(web((_) => <Object>[])).fetch([usd]);
      expect(asked.first.url, once);
    });

    test('has no shares, and no currencies that it doesn’t know', () {
      final source = Frankfurter(web((_) => 500));
      expect(source.has(usd), isTrue);
      expect(source.has(Wanted.rate('MVR', 'SGD', from: usd.from, to: usd.to)), isFalse);
      final ref = PriceRef.parse('USD:frankfurter/ACME').single;
      expect(source.has(Wanted.asset('ACME', ref, from: usd.from, to: usd.to)), isFalse);
    });

    test('says so if it has no answer, or one that makes no sense', () {
      expect(Frankfurter(web((_) => 503)).fetch([usd]), fails('error 503'));
      expect(Frankfurter(web((_) => 'no JSON')).fetch([usd]), fails('can’t read'));
      expect(Frankfurter(web((_) => {'message': 'x'})).fetch([usd]), fails('can’t read'));
      final offline = Web(MockClient((_) => throw ClientException('at https://…')));
      expect(Frankfurter(offline).fetch([usd]), fails('online'));
    });
  });

  test('the other source of rates gets the last day of each month, and isn’t done', () async {
    final wanted = Wanted.rate('USD', 'SGD', from: day('2029-11-01'), to: day('2030-01-03'));
    final fetched = await CurrencyApi(
      web((url) {
        if (url.host == 'cdn.jsdelivr.net') return 404;
        final day = url.host.split('.').first;
        return {
          'date': day == 'latest' ? '2030-01-03' : day,
          'eur': {'usd': 1.25, 'sgd': 1.5, 'btc': 0.00001},
        };
      }),
    ).fetch([wanted]);
    expect(fetched.prices.map(said), [
      '2030-01-03 USD 1.2 SGD',
      '2029-12-31 USD 1.2 SGD',
      '2029-11-30 USD 1.2 SGD',
    ]);
    expect(fetched.done, isEmpty);
  });

  group('Twelve Data', () {
    Wanted share(String ref) => Wanted.asset(
      'ACME',
      PriceRef.parse(ref).single,
      from: day('2030-01-01'),
      to: day('2030-01-09'),
    );
    Map<String, Object?> answer({String currency = 'USD', String close = '10.50000'}) => {
      'meta': {'symbol': 'ACME', 'currency': currency},
      'values': [
        {'datetime': '2030-01-03', 'close': close},
        {'datetime': '2029-12-31', 'close': '9'},
        {'datetime': 'soon', 'close': '9'},
      ],
      'status': 'ok',
    };

    test('is asked with the key in a header, and nothing about how many there are', () async {
      final source = TwelveData(web((_) => answer()), key: 'a-key');
      final fetched = await source.fetch([share('USD:twelvedata/ACME:XNYS')]);
      expect(fetched.prices.map(said), ['2030-01-03 ACME 10.5 USD']);
      final Request(:url, :headers, :followRedirects) = asked.single;
      expect(headers['Authorization'], 'apikey a-key');
      expect(followRedirects, isFalse);
      expect('$url', isNot(contains('a-key')));
      expect(url.queryParameters, {
        'symbol': 'ACME',
        'mic_code': 'XNYS',
        'interval': '1day',
        'start_date': '2030-01-01',
        'end_date': '2030-01-10',
        'outputsize': '5000',
        'adjust': 'none',
      });
    });

    test('gives pence as pounds, and refuses a share in another currency', () async {
      final source = TwelveData(
        web((_) => answer(currency: 'GBp', close: '250')),
        key: 'k',
      );
      expect((await source.fetch([share('GBP:twelvedata/ACME')])).prices.map(said), [
        '2030-01-03 ACME 2.5 GBP',
      ]);
      final other = await source.fetch([share('USD:twelvedata/ACME')]);
      expect(other.prices, isEmpty);
      expect(other.troubles.values.single, contains('in GBP and not in USD'));
    });

    test('has no currency with a long name, and no more days than it was asked for', () async {
      final wanted = [share('USD:twelvedata/ACME')];
      final long = TwelveData(web((_) => answer(currency: 'X' * 100000)), key: 'k');
      expect((await long.fetch(wanted)).troubles.values.single, contains('can’t read'));
      final many = TwelveData(
        web(
          (_) => {
            'meta': {'currency': 'USD'},
            'values': List.filled(5001, {'datetime': '2030-01-03', 'close': '9'}),
          },
        ),
        key: 'k',
      );
      expect((await many.fetch(wanted)).prices, hasLength(5000));
    });

    test('keeps what it got before it was asked too often', () async {
      var count = 0;
      final source = TwelveData(
        web((_) => ++count == 2 ? {'code': 429, 'status': 'error'} : answer()),
        key: 'k',
      );
      final all = [
        for (final symbol in ['ACME', 'KITE', 'LION']) share('USD:twelvedata/$symbol'),
      ];
      final fetched = await source.fetch(all);
      expect(count, 2);
      expect(fetched.done, [all.first]);
      expect(fetched.later, all.skip(1));
      expect(fetched.troubles.keys, [all[1].key]);

      // The minute can be used up before the first one.
      count = 1;
      expect((await source.fetch(all)).later, all);
    });

    test('says which one it doesn’t have, and that a key is wrong', () async {
      for (final (code, why) in [
        (404, 'has no prices for “ACME”'),
        (401, 'didn’t accept the key'),
      ]) {
        final source = TwelveData(web((_) => {'code': code, 'status': 'error'}), key: 'k');
        final fetched = await source.fetch([share('USD:twelvedata/ACME')]);
        expect(fetched.troubles.values.single, contains(why));
      }
    });
  });

  group('An answer from a real server', () {
    /// The other side of each connection. It ends when the app ends it.
    final ended = <Future<void>>[];
    late IOClient client;
    setUp(() {
      ended.clear();
      client = IOClient();
      addTearDown(client.close);
    });

    /// Writes [head] and then [part] again and again until the app has enough.
    Future<Uri> endless(String head, {String? part}) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final socket = await request.response.detachSocket(writeHeaders: false);
        final end = Completer<void>();
        ended.add(end.future);
        Timer? timer;
        void stop([Object? _]) {
          timer?.cancel();
          socket.destroy();
          if (!end.isCompleted) end.complete();
        }

        addTearDown(stop);
        socket.done.then(stop, onError: stop).ignore();
        socket.listen(null, onDone: stop, onError: stop);
        socket.write(head);
        if (part != null) {
          timer = Timer.periodic(const Duration(milliseconds: 5), (_) => socket.write(part));
        }
      });
      return Uri.parse('http://127.0.0.1:${server.port}/secret');
    }

    const soon = Duration(seconds: 5), short = Duration(milliseconds: 200);
    const ok = 'HTTP/1.1 200 OK\r\n\r\n';

    Future<void> hasEnded() => ended.single.timeout(soon);

    test('without an end is ended once it is too large', () async {
      final url = await endless(ok, part: ' ' * 1000);
      await expectLater(Web(client, limit: 10000).json(url), fails('can’t read'));
      await hasEnded();
    });

    test('without an end is ended once time is up', () async {
      final url = await endless(ok, part: ' ');
      final late = throwsA(
        isA<SourceException>()
            .having((e) => e.isWait, 'isWait', isTrue)
            .having((e) => e.message, 'message', 'took too long to answer.'),
      );
      await expectLater(Web(client, timeout: short).json(url), late);
      await hasEnded();
    });

    test('that never begins is ended once time is up', () async {
      final url = await endless('');
      await expectLater(Web(client, timeout: short).json(url), fails('too long'));
      await hasEnded();
    });

    test('that is an error or sends the app elsewhere isn’t downloaded', () async {
      for (final status in ['500 Oops', '302 Found\r\nLocation: /else']) {
        ended.clear();
        final url = await endless('HTTP/1.1 $status\r\n\r\n', part: ' ' * 1000);
        await expectLater(Web(client).json(url), fails('error ${status.substring(0, 3)}'));
        await hasEnded();
      }
    });

    test('is counted after unzipping', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final zipped = gzip.encode(utf8.encode('[${' ' * (8 << 20)}1]'));
      expect(zipped.length, lessThan(10000));
      server.listen((request) {
        request.response
          ..headers.set('content-encoding', 'gzip')
          ..add(zipped)
          ..close().ignore();
      });
      final url = Uri.parse('http://127.0.0.1:${server.port}/');
      final counting = _Counting(client);
      await expectLater(Web(counting, limit: 100000).json(url), fails('can’t read'));
      expect(counting.bytes, lessThan(1 << 20));
      expect(await Web(client, limit: (8 << 20) + 3).json(url), [1]);
    });
  });

  test('an answer that comes after the timeout isn’t downloaded', () async {
    final answer = Completer<http.StreamedResponse>();
    var isEnded = false;
    final body = StreamController<List<int>>(onCancel: () => isEnded = true);
    final web = Web(
      MockClient.streaming((_, _) => answer.future),
      timeout: const Duration(milliseconds: 20),
    );
    await expectLater(web.json(Uri.https('example.com')), fails('too long'));
    answer.complete(http.StreamedResponse(body.stream, 200));
    await pumpEventQueue();
    expect(isEnded, isTrue);
  });

  group('several sources', () {
    test('are asked one after the other, for what is still missing', () async {
      final fetched = await PriceFetcher([
        const _Source('first', fails: true),
        const _Source('second', only: 'USD'),
        const _Source('third'),
      ]).fetch([usd, eur]);
      expect(
        [for (final price in fetched.prices) (price.of, price.source)],
        [('USD', 'second'), ('EUR', 'third')],
      );
      expect(fetched.done, [usd, eur]);
      expect(fetched.troubles, isEmpty);
    });

    test('lose nothing by one that fails in a way that nobody thought of', () async {
      final bugs = <Object>[];
      final fetched = await PriceFetcher([
        const _Source('first', only: 'USD'),
        const _Source('second', breaks: true),
        const _Source('third', breaks: true, breaksEarly: true),
        const _Source('fourth', only: 'EUR'),
      ], onBug: (error, _) => bugs.add(error)).fetch([usd, eur, gbp]);
      expect([for (final price in fetched.prices) price.source], ['first', 'fourth']);
      expect(fetched.done, [usd, eur]);
      expect(fetched.troubles, {'GBP SGD': 'third gave an answer that the app can’t read.'});
      expect(bugs, [isUnsupportedError, isStateError]);
    });

    test('say why if none has it', () async {
      final fetched = await const PriceFetcher([_Source('first', fails: true)]).fetch([usd]);
      expect(fetched.troubles, {'USD SGD': 'first is closed.'});
      expect(fetched.done, isEmpty);
    });
  });

  test('odd numbers are left out, and never lose what else there is', () {
    expect(
      [
        for (final json in ['1E2', '1e-7', 1e-7, '0x10', ' 5 ', 1e300, 'NaN', '-1', 0, null])
          '${priceFrom(json)}',
      ],
      [
        '100',
        '0.0000001',
        '0.0000001',
        isA<String>(),
        isA<String>(),
        isA<String>(),
        'null',
        'null',
        'null',
        'null',
      ],
    );
  });

  test('a long number is left out before it costs any time', () {
    // The zeros of this one would take minutes.
    final clock = Stopwatch()..start();
    expect(priceFrom('1.${'0' * 400000}'), isNull);
    expect(priceFrom('9' * 41), isNull);
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
    // The longest that a number in JSON gets, and one with all digits that are worked out.
    expect('${priceFrom(0.000012345678901234)}', '0.000012345678901234');
    expect('${priceFrom(1.2345678901234567e-7)}', '0.000000123456789');
    expect('${priceFrom('0.${'1234567' * 4}')}', '0.${'1234567' * 4}');
    expect('${priceFrom('9' * 40)}', '9' * 40);
  });

  test('a number that is almost nothing isn’t a price of nothing', () async {
    expect(priceFrom(1e-20), isNull);
    expect(priceFrom('1e-20'), isNull);
    expect('${rounded(Decimal.parse('1') / Decimal.parse('1${'0' * 30}'))}', '0');

    final fetched = await Frankfurter(
      web(
        (_) => [
          for (final (day, rate) in [
            ('2030-01-01', 1e-20),
            // This one is above zero, but not what a euro of it is worth.
            ('2030-01-02', '1${'0' * 30}'),
            ('2030-01-03', 1.25),
          ])
            for (final (quote, number) in [('USD', rate), ('SGD', 1.5)])
              {'date': day, 'quote': quote, 'rate': number},
        ],
      ),
    ).fetch([Wanted.rate('USD', 'SGD', from: day('2030-01-01'), to: day('2030-01-03'))]);
    expect(fetched.prices.map(said), ['2030-01-03 USD 1.2 SGD']);
  });

  test('what can’t be reached now is asked for again soon, and not tomorrow', () async {
    var isOnline = false;
    final web = Web(
      MockClient((_) async => isOnline ? http.Response('[]', 200) : throw http.ClientException('')),
    );
    final rate = Wanted.rate('USD', 'SGD', from: Day(2030, 1, 1), to: Day(2030, 6, 10));
    final fetcher = PriceFetcher([Frankfurter(web), CurrencyApi(web)]);
    final fetched = await fetcher.fetch([rate]);
    expect(fetched.later, [rate]);
    expect(fetched.troubles.values.single, contains('online'));

    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    final kept = FetchedPrices(ledger.local)..keep([rate], fetched, today: rate.to);
    expect(kept.troubles, hasLength(1));
    expect(kept.missingOf([rate], today: rate.to), [rate]);
    isOnline = true;
    kept.keep([rate], await fetcher.fetch([rate]), today: rate.to);
    expect(kept.missingOf([rate], today: rate.to), isEmpty);
  });

  group('HDB flats', () {
    Map<String, Object?> sale(
      String month,
      int price, {
      String area = '100',
      String town = 'BEDOK',
    }) => {
      'month': month,
      'town': town,
      'flat_type': '4 ROOM',
      'floor_area_sqm': area,
      'resale_price': '$price',
    };
    HdbSales sales(List<Object?> records) => HdbSales(
      web(
        (_) => {
          'success': true,
          'result': {'records': records},
        },
      ),
    );
    final records = [
      for (var i = 0; i < 5; i++) sale('2030-0${i + 1}', 500000 + i * 10000),
      sale('2029-01', 100000),
      sale('2030-05', 900000, town: 'YISHUN'),
      {'month': 'soon'},
    ];
    const flat = HdbFlat(town: 'BEDOK', type: '4 ROOM');

    test('are compared with the sales of the last half year there', () async {
      final ValueRange(:low, :middle, :high, sales: count, :since) = (await sales(records)
          .rangeFor(flat))!;
      expect(
        ('$low', '$middle', '$high', count, since),
        ('510000', '520000', '530000', 5, '2029-12'),
      );
      expect(jsonDecode(asked.single.url.queryParameters['filters']!), {
        'town': 'BEDOK',
        'flat_type': '4 ROOM',
      });
    });

    test('are compared by their size if that is known', () async {
      const small = HdbFlat(town: 'BEDOK', type: '4 ROOM', size: 90);
      expect('${(await sales(records).rangeFor(small))!.middle}', '468000');
    });

    test('get no guess from only a few sales', () async {
      expect(await sales(records.take(4).toList()).rangeFor(flat), isNull);
      expect(await sales(const []).rangeFor(flat), isNull);
      expect(HdbSales(web((_) => {'success': false})).rangeFor(flat), fails('can’t read'));
    });

    test('were not sold in the year 0, and are no more than were asked for', () async {
      final old = [for (var i = 0; i < 9; i++) sale('0000-03', 500000)];
      expect(await sales(old).rangeFor(flat), isNull);
      final many = List.filled(1001, sale('2030-05', 500000));
      expect((await sales(many).rangeFor(flat))!.sales, 1000);
    });

    test('are understood as a person writes them', () {
      String typed(String town, String type, [String size = '']) =>
          '${HdbFlat.typed(town: town, type: type, size: size)}';
      expect(typed(' bedok', '4', '92'), 'BEDOK, 4 ROOM, 92');
      expect(typed('Toa  Payoh', '5-room'), 'TOA PAYOH, 5 ROOM');
      expect(typed('whampoa', 'exec'), 'KALLANG/WHAMPOA, EXECUTIVE');
      expect(() => typed('Bukit', '4'), throwsFormatException);
      expect(() => typed('Bedok', 'big'), throwsFormatException);
      expect(() => typed('Bedok', '4', '9000'), throwsFormatException);
    });

    test('are kept as a text', () {
      const kallang = HdbFlat(town: 'KALLANG/WHAMPOA', type: '5 ROOM', size: 110);
      final HdbFlat(:town, :type, :size) = HdbFlat.tryParse('$kallang')!;
      expect((town, type, size), ('KALLANG/WHAMPOA', '5 ROOM', 110));
      expect(HdbFlat.tryParse('$flat')!.size, isNull);
      expect(HdbFlat.tryParse('PARIS, 4 ROOM'), isNull);
    });
  });
}

class _Source implements PriceSource {
  const _Source(
    this.id, {
    this.only,
    this.fails = false,
    this.breaks = false,
    this.breaksEarly = false,
  });
  @override
  final String id;
  final String? only;
  final bool fails, breaks, breaksEarly;
  @override
  String get name => id;
  @override
  bool has(Wanted wanted) =>
      breaksEarly ? throw StateError('early') : only == null || wanted.of == only;
  @override
  Future<Fetched> fetch(List<Wanted> wanted) async => breaks
      ? throw UnsupportedError('Division by zero')
      : fails
      ? throw const SourceException('is closed.')
      : Fetched(
          prices: [
            for (final Wanted(:of, :currency, :to) in wanted)
              FoundPrice(of, Decimal.one, currency!, to, source: id),
          ],
          done: wanted,
        );
}

/// Counts what comes out of [_inner], as it is unzipped.
class _Counting extends http.BaseClient {
  _Counting(this._inner);
  final http.Client _inner;
  var bytes = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final answer = await _inner.send(request);
    return http.StreamedResponse(
      answer.stream.map((part) {
        bytes += part.length;
        return part;
      }),
      answer.statusCode,
    );
  }
}
