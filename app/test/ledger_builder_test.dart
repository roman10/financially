import 'dart:async';

import 'package:flutter/widgets.dart';

import 'support.dart';

void main() {
  /// Pumps a builder that says what it shows, over a link that answers when the test wants it to.
  Future<(_SlowLink, void Function(String), List<String>)> pump(WidgetTester tester) async {
    final link = _SlowLink(), shown = <String>[];
    final line = ValueNotifier('a');
    addTearDown(line.dispose);
    final ledger = Ledger.inMemory();
    addTearDown(ledger.close);
    await pumpApp(
      tester,
      ledger,
      link: link,
      child: ValueListenableBuilder(
        valueListenable: line,
        builder: (context, value, _) => LedgerBuilder(
          query: _Echo(value),
          waiting: const Text('waiting'),
          builder: (context, answer) {
            shown.add(answer);
            return Text(answer);
          },
        ),
      ),
    );
    return (link, (String value) => line.value = value, shown);
  }

  testApp('shows the last answer until the next is there, and asks only for the newest', (
    tester,
  ) async {
    final (link, type, shown) = await pump(tester);
    expect(find.text('waiting'), findsOne);
    await link.answerNext(tester);
    expect(find.text('a1'), findsOne);

    for (final line in ['ab', 'abc', 'abcd']) {
      type(line);
      await tester.pump();
    }
    expect(find.text('a1'), findsOne);
    expect(link.waiting, ['ab']);
    await link.answerNext(tester);
    expect(link.waiting, ['abcd'], reason: 'Nobody waits for abc any more.');
    await link.answerNext(tester);
    expect(find.text('abcd1'), findsOne);

    // Back to one it knows, at once, and only then asked again if something changed.
    type('a');
    await tester.pump();
    expect(find.text('a1'), findsOne);
    expect(link.waiting, isEmpty);
    link.hasChanged();
    await tester.pump();
    expect(find.text('a1'), findsOne);
    expect(link.waiting, ['a']);
    // Another change while it waits makes the answer old before it is there.
    link.hasChanged();
    await link.answerNext(tester);
    expect(link.waiting, ['a']);
    await link.answerNext(tester);
    expect(find.text('a3'), findsOne);
    expect(link.waiting, isEmpty);
  });

  testApp('says why there is no answer, and goes on with the next', (tester) async {
    final (link, type, _) = await pump(tester);
    link.refuses = true;
    await link.answerNext(tester);
    expect(find.text('No.'), findsOne);
    link.refuses = false;
    type('b');
    await tester.pump();
    await link.answerNext(tester);
    expect(find.text('b1'), findsOne);
  });
}

class _Echo extends LedgerQuery<String> {
  const _Echo(this.line);
  final String line;
  @override
  Object? get given => line;
  @override
  String answer(LedgerNow now) => line;
}

class _SlowLink implements LedgerLink {
  final _asked = <(String, Completer<void>)>[];
  final _count = <String, int>{};
  final _changed = StreamController<void>.broadcast(sync: true);
  bool refuses = false;

  List<String> get waiting => [for (final (line, _) in _asked) line];

  Future<void> answerNext(WidgetTester tester) async {
    _asked.removeAt(0).$2.complete();
    await tester.pumpAndSettle();
  }

  void hasChanged() => _changed.add(null);

  @override
  Stream<void> get changed => _changed.stream;

  @override
  Future<T> ask<T>(LedgerQuery<T> query) async {
    // Whether an AI app is connected, which every window asks.
    if (query is AgentKeysQuery) return const <String, String>{} as T;
    final line = (query as _Echo).line, answered = Completer<void>();
    _asked.add((line, answered));
    await answered.future;
    if (refuses) throw const LedgerTrouble('No.');
    return '$line${_count[line] = (_count[line] ?? 0) + 1}' as T;
  }

  @override
  Future<T> change<T>(
    LedgerChange<T> change, {
    void Function(Object)? onTold,
    Cancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Future<void> close() async {}
}
