import 'package:material_ui/material_ui.dart';

import '../theme/tones.dart';
import '../theme/type.dart';
import 'ledgers.dart';

/// The first letter of a ledger's name. A household is round and plum, and a company square and
/// slate, so that they are told apart without the colour too.
class LedgerMark extends StatelessWidget {
  LedgerMark(NamedLedger ledger, {double size = 20, Key? key})
    : this.of(ledger.name, ledger.kind, size: size, key: key);
  const LedgerMark.of(this.name, this.kind, {this.size = 20, super.key});
  final String name;
  final LedgerKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, isHousehold = kind == LedgerKind.household;
    final first = name.trim().characters.firstOrNull?.toUpperCase() ?? '·';
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isHousehold ? tones.lead : tones.proof,
          borderRadius: BorderRadius.circular(isHousehold ? size / 2 : size * 0.27),
        ),
        child: Text(
          first,
          textScaler: TextScaler.noScaling,
          style: type(
            size * 0.55,
            weight: 700,
            height: 1,
            color: isHousehold ? tones.onLead : tones.paper,
          ),
        ),
      ),
    );
  }
}
