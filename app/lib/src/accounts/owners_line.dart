import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'owner_choices.dart';

/// Whose [account] is, to be changed with a tap. It belongs right below the name of the account.
/// Nothing if it can't belong to anybody.
class OwnersLine extends StatelessWidget {
  const OwnersLine(this.account, {super.key});
  final String account;

  @override
  Widget build(BuildContext context) {
    final query = OwnersQuery(account);
    return LedgerBuilder(
      // What is open for one account isn't about the next.
      key: ValueKey(account),
      query: query,
      builder: (context, shown) => shown == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: OwnerChoices(
                account,
                owners: shown.owners,
                people: shown.everyone,
                query: query,
                canAdd: true,
                about: (count) => Text(switch (count) {
                  0 => 'Whose is it?',
                  1 => 'Belongs to',
                  _ => 'Belongs in equal parts to',
                }, style: TextStyle(color: context.tones.ink2)),
              ),
            ),
    );
  }
}
