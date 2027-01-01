import 'package:material_ui/material_ui.dart';

import 'contrast.dart';
import 'support.dart';

void main() {
  /// Whether a thin word of [color] on white stands out.
  Future<bool> standsOut(WidgetTester tester, Color color, double size) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xffffffff),
          child: Center(
            child: Text(
              'Reports',
              style: TextStyle(fontSize: size, color: color),
            ),
          ),
        ),
      ),
    );
    final result = await textStandsOut.evaluate(tester);
    handle.dispose();
    return result.passed;
  }

  testWidgets('a small word needs a contrast of 4.5, and a large one of 3', (tester) async {
    // 4.7, 4.0 and 2.7.
    const enough = Color(0xff747474), less = Color(0xff7f7f7f), little = Color(0xff9e9e9e);
    expect(await standsOut(tester, enough, 10), isTrue);
    expect(await standsOut(tester, less, 10), isFalse);
    expect(await standsOut(tester, less, 20), isTrue);
    expect(await standsOut(tester, little, 20), isFalse);
  });
}
