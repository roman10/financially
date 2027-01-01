import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:pursefolk/src/theme/scrolling.dart';

import 'support.dart';

void main() {
  late Ledger demo;
  setUpAll(() => demo = demoLedger());
  tearDownAll(() => demo.close());

  const flutters = BouncingScrollPhysics(decelerationRate: ScrollDecelerationRate.fast);
  const ours = MacScrollPhysics();

  FixedScrollMetrics at(double pixels) => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 10000,
    pixels: pixels,
    viewportDimension: 700,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 2,
  );

  testMac('a page of the Mac scrolls with them', (tester) async {
    await pumpApp(tester, demo);
    final page = find.descendant(
      of: find.byKey(const PageStorageKey('overview')),
      matching: find.byType(Scrollable),
    );
    expect(tester.state<ScrollableState>(page.first).position.physics, isA<MacScrollPhysics>());
  });

  testMac('the end of a page gives way steadily while rows pass under the pointer', (tester) async {
    await pumpApp(tester, demo, size: const Size(Sizes.leastWidth, Sizes.leastHeight));
    final page = find.descendant(
      of: find.byKey(const PageStorageKey('overview')),
      matching: find.byType(Scrollable),
    );
    final at = tester.getCenter(page.first);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at);
    await tester.pump();
    final position = tester.state<ScrollableState>(page.first).position;
    final fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await fingers.panZoomStart(at);
    var last = 0.0;
    for (var i = 1; i <= 80; i++) {
      await fingers.panZoomUpdate(at, pan: Offset(0, -12.0 * i));
      await tester.pump(const Duration(milliseconds: 8));
      expect(position.pixels, greaterThanOrEqualTo(last));
      last = position.pixels;
    }
    expect(last, greaterThan(position.maxScrollExtent + 50));
    await fingers.panZoomEnd();
    await tester.pumpAndSettle();
    expect(position.pixels, moreOrLessEquals(position.maxScrollExtent, epsilon: 1));
  });

  testApp('VoiceOver finds what is far below the window', (tester) async {
    await pumpApp(
      tester,
      demo,
      child: const PageScroll(
        padding: EdgeInsets.zero,
        child: Column(children: [SizedBox(height: 5000), Text('The end')]),
      ),
    );
    expect(find.semantics.byLabel('The end'), findsOne);
  });

  test('a flick goes further, but comes to an end', () {
    double end(ScrollPhysics physics) =>
        physics.createBallisticSimulation(at(1000), 1440)!.x(5) - 1000;
    expect(end(ours), greaterThan(end(flutters) * 1.3));
    expect(ours.createBallisticSimulation(at(1000), 1440)!.isDone(1.5), isTrue);
    expect(ours.createBallisticSimulation(at(1000), 0), isNull);
  });

  test('the end of a page gives way more, and springs back', () {
    double pull(ScrollPhysics physics) => physics.applyPhysicsToUserOffset(at(10020), -10).abs();
    expect(pull(ours), moreOrLessEquals(pull(flutters) * 2));
    expect(ours.createBallisticSimulation(at(10050), 0)!.x(3), moreOrLessEquals(10000, epsilon: 1));
  });
}
