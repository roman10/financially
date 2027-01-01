import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'account_pane.dart';
import 'accounts_list.dart';
import 'whose_switch.dart';

/// Every account and what it is worth, with all about the chosen one beside them.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen(this.place, {super.key});
  final AccountsPlace place;

  @override
  Widget build(BuildContext context) {
    final App(:places, :today) = App.of(context);
    final AccountsPlace(:account, :whose, :month) = place;
    return Column(
      children: [
        TopBar(
          'Accounts',
          children: [
            WhoseSwitch(
              whose,
              most: 420,
              hasSetup: true,
              onChanged: (whose) =>
                  places.replace(AccountsPlace(account: account, whose: whose, month: month)),
            ),
          ],
        ),
        Expanded(
          child: LedgerBuilder(
            query: OverviewQuery.ofAccounts(month: month, whose: whose, today: today),
            builder: (context, overview) {
              // The first one, unless another was asked for. That doesn't have to be in the list: it can
              // be empty, or somebody else's.
              final chosen = account ?? overview?.groups.firstOrNull?.rows.firstOrNull?.account;
              if (overview == null || chosen == null) {
                return const EmptyState(
                  title: 'No accounts yet',
                  text: 'Import a statement, or add an entry.',
                );
              }
              return ResizableSplit(
                list: AccountsList(
                  overview,
                  chosen: chosen,
                  onChosen: (account) =>
                      places.replace(AccountsPlace(account: account, whose: whose, month: month)),
                  onNewest: () => places.replace(AccountsPlace(account: account, whose: whose)),
                ),
                detail: AccountPane(
                  AccountsPlace(account: chosen, whose: overview.whose, month: month),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
