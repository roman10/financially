import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:download/download.dart';
import 'package:test/test.dart';

void main() {
  const file = [1, 2, 3, 4];
  late HttpServer server;
  late int asked;

  /// What the server does the first time, the second time and so on. The last one goes on.
  Future<void> serve(List<FutureOr<void> Function(HttpResponse)> answers) async {
    asked = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final answer = answers[asked < answers.length ? asked : answers.length - 1];
      asked++;
      await answer(request.response);
    });
  }

  Future<List<int>> get({List<int> expected = file}) => download(
    'http://127.0.0.1:${server.port}/library',
    hash: '${sha256.convert(expected)}',
    stall: const Duration(milliseconds: 300),
    pause: Duration.zero,
  );

  Future<void> whole(HttpResponse to) => (to..add(file)).close();
  Future<void> half(HttpResponse to) async {
    to.contentLength = file.length;
    to.add(file.sublist(0, 2));
    await to.flush();
  }

  Future<void> status(HttpResponse to, int code) => (to..statusCode = code).close();

  test('one that stops halfway, or never begins, is asked for again', () async {
    await serve([half, (_) {}, whole]);
    expect(await get(), file);
    expect(asked, 3);
  });

  test('one that never comes fails after some tries', () async {
    await serve([half]);
    await expectLater(get(), throwsA(isA<HttpException>()));
    expect(asked, 3);
  });

  test('a slow one takes as long as it needs', () async {
    await serve([
      (to) async {
        to.bufferOutput = false;
        for (final byte in file) {
          to.add([byte]);
          await to.flush();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        await to.close();
      },
    ]);
    expect(await get(), file);
    expect(asked, 1);
  });

  test('trouble at the server passes, and a file that isn’t there stays away', () async {
    await serve([(to) => status(to, 503), whole]);
    expect(await get(), file);
    await serve([(to) => status(to, 404)]);
    await expectLater(get(), throwsStateError);
    expect(asked, 1);
  });

  test('another file than expected is never used', () async {
    await serve([whole]);
    await expectLater(get(expected: [9]), throwsStateError);
    expect(asked, 1);
  });
}
