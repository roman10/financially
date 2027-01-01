import 'package:material_ui/material_ui.dart';

import '../accounts/account_about.dart';
import '../accounts/account_edit.dart';
import '../accounts/whose_switch.dart';
import '../screen.dart';
import '../transactions/suggested.dart' show Accepting;
import '../transactions/transaction_tile.dart';
import 'phone_page.dart';
import 'sync_line.dart';
import 'whose_choice.dart';

/// All about one account, with its transactions below.
class AccountPage extends StatefulWidget {
  const AccountPage(this.place, {super.key});
  final AccountsPlace place;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> with Accepting<AccountPage> {
  bool _isEditing = false;

  @override
  Widget build(BuildContext context) {
    final AccountsPlace(:account!, :whose, :month) = widget.place;
    return LedgerBuilder(
      query: AccountQuery(account, whose: whose, month: month, today: App.of(context).today),
      waiting: const PhonePage(title: '', child: SizedBox.shrink()),
      builder: (context, shown) => shown == null
          ? const PhonePage(
              title: 'Account',
              child: EmptyState(title: 'There is nothing about this account'),
            )
          : PhonePage(
              title: shown.row.name,
              trailing: !shown.canEdit || _isEditing
                  ? null
                  : TextLink(
                      'Edit',
                      label: 'Edit ${shown.row.name}',
                      onPressed: () => setState(() => _isEditing = true),
                      isAlone: true,
                      align: TextAlign.end,
                    ),
              child: PullToSync(child: _list(shown)),
            ),
    );
  }

  Widget _list(AccountShown shown) {
    final AccountShown(:row, :list) = shown;
    final App(:places, :today) = App.of(context);
    final rows = list.rows;
    forgetAccepted(rows);
    Widget inset(Widget child, {double top = 0}) =>
        Padding(padding: EdgeInsets.fromLTRB(10, top, 10, 0), child: child);
    void showOf(Whose whose) => places.replace(
      AccountsPlace(account: row.account, whose: whose, month: widget.place.month),
    );
    final top = <Widget>[
      if (_isEditing)
        inset(
          AccountEdit(
            row.account,
            name: row.name,
            onDone: () => setState(() => _isEditing = false),
          ),
          top: 6,
        ),
      if (shown.owners.length > 1)
        inset(
          WhoseSwitch(
            shown.whose,
            among: shown.owners,
            onChanged: showOf,
            menu: (chosen, people) => WhoseButton(chosen, among: people, onChanged: showOf),
          ),
          top: 8,
        ),
      inset(AccountAbout(shown), top: 8),
      inset(
        top: 18,
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Semantics(header: true, child: Text('Transactions', style: Type.heading)),
            if (rows.isNotEmpty)
              TextLink(
                'Search',
                sign: Glyph.forward,
                label: 'Search in its transactions',
                onPressed: () => places.open(TransactionsPlace(filter: list.filter)),
                isAlone: true,
                align: TextAlign.end,
              ),
          ],
        ),
      ),
      if (rows.isEmpty)
        inset(Text('None yet.', style: TextStyle(color: context.tones.ink2)), top: 4),
    ];
    return ListView.builder(
      key: const PageStorageKey('account'),
      physics: pullable,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(phoneEdge - 10, 0, phoneEdge - 10, pageEnd(context)),
      itemCount: top.length + rows.length,
      itemBuilder: (context, at) {
        if (at < top.length) return top[at];
        final i = at - top.length, one = rows[i];
        final tile = TransactionTile(
          one,
          within: row.name,
          isAccepted: isAccepted(one),
          onAccepted: ({required isTap}) => take(one, isTap: isTap),
          onPressed: () => open(one),
        );
        if (i > 0 && rows[i - 1].day == one.day) return tile;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [GroupLabel(one.day.near(today)), tile],
        );
      },
    );
  }
}
