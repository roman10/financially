import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'sum_lines.dart';

/// What the home or other thing in [account] cost, part by part, and how that compares with what it is
/// worth today. Nothing for any other account.
class CostLines extends StatelessWidget {
  const CostLines(this.account, {this.padding = EdgeInsets.zero, super.key});
  final String account;

  /// Around it if it is there.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    key: ValueKey(account),
    query: CostQuery(account, today: App.of(context).today),
    builder: (context, shown) {
      if (shown == null) return const SizedBox.shrink();
      final CostShown(:parts, :total, :worth, :difference) = shown;
      return Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Semantics(header: true, child: Text('What it cost', style: Type.heading)),
            SumLines(
              [
                for (final (:name, :amount) in parts) (name: name, amount: amount, opens: null),
                (name: 'Total cost', amount: total, opens: null),
                (name: 'Worth now', amount: worth, opens: null),
                if (difference != null) (name: 'Difference', amount: difference, opens: null),
              ],
              results: {parts.length, if (difference != null) parts.length + 2},
            ),
          ],
        ),
      );
    },
  );
}
