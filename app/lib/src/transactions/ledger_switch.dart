import 'package:material_ui/material_ui.dart';

import '../parts/switch_mark.dart';
import '../screen.dart';

/// Turns the Ledger view on and off.
class LedgerSwitch extends StatelessWidget {
  const LedgerSwitch({required this.isOn, required this.onChanged, super.key});
  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      toggled: isOn,
      child: Pressable(
        onPressed: () => onChanged(!isOn),
        label: 'Ledger view',
        radius: Sizes.rowRadius,
        builder: (context, state) => Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text('Ledger view', style: type(13, weight: 540)),
            SwitchMark(isOn: isOn),
          ],
        ),
      ),
    ),
  );
}
