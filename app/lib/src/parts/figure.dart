import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../theme/tones.dart';
import '../theme/type.dart';

/// The number that a screen is about, in three sizes.
class Figure extends StatelessWidget {
  const Figure(this.worth, {this.isSmall = false, this.isUnderlined = false, super.key});
  final Money worth;

  /// Whether other numbers matter as much on the screen.
  final bool isSmall;

  /// As what leads somewhere is under the pointer.
  final bool isUnderlined;

  @override
  Widget build(BuildContext context) {
    final (symbol, units, cents) = worth.parts;
    return Semantics(
      label: Money.isHidden ? 'Hidden' : worth.text,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: isSmall ? 3 : 4, right: isSmall ? 3 : 4),
              child: Text(symbol, style: type(isSmall ? 15 : 22, weight: 520)),
            ),
            Text.rich(
              TextSpan(
                text: units,
                children: [
                  TextSpan(
                    text: cents,
                    style: TextStyle(color: context.tones.ink3),
                  ),
                ],
              ),
              style: (isSmall ? Type.smallFigure : Type.figure).copyWith(
                decoration: isUnderlined ? TextDecoration.underline : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
