import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../transactions/suggested.dart' show Accepting;
import '../transactions/transaction_tile.dart';
import 'account_about.dart';
import 'account_edit.dart';

/// All about one account, beside the list of them.
class AccountPane extends StatefulWidget {
  const AccountPane(this.place, {super.key});
  final AccountsPlace place;

  @override
  State<AccountPane> createState() => _AccountPaneState();
}

class _AccountPaneState extends State<AccountPane> with Accepting<AccountPane> {
  final _button = FocusNode(debugLabel: 'Edit account');

  /// The account that is being edited.
  String? _edited;

  @override
  void didUpdateWidget(AccountPane old) {
    super.didUpdateWidget(old);
    if (widget.place.account != old.place.account) _edited = null;
  }

  void _close() {
    setState(() => _edited = null);
    // It is there again after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _button.requestFocus();
    });
  }

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AccountsPlace(:account!, :whose, :month) = widget.place;
    return LedgerBuilder(
      query: AccountQuery(account, whose: whose, month: month, today: App.of(context).today),
      builder: (context, shown) => shown == null
          ? const EmptyState(title: 'There is nothing about this account')
          : PageScroll(
              // So that each starts at its top.
              key: PageStorageKey('account ${shown.row.account}'),
              padding: const EdgeInsets.fromLTRB(9, 18, 9, 28),
              child: _content(context, shown),
            ),
    );
  }

  Widget _content(BuildContext context, AccountShown shown) {
    final AccountShown(:row, :list) = shown;
    final today = App.of(context).today, isEditing = _edited == row.account;
    forgetAccepted(list.rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _inside,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(
                    child: Semantics(header: true, child: Text(row.name, style: Type.title)),
                  ),
                  if (shown.canEdit && !isEditing)
                    Button(
                      'Edit',
                      isQuiet: true,
                      focusNode: _button,
                      onPressed: () => setState(() => _edited = row.account),
                    ),
                ],
              ),
              if (isEditing)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: AccountEdit(row.account, name: row.name, onDone: _close),
                ),
              AccountAbout(shown),
              const SizedBox(height: 18),
              Semantics(header: true, child: Text('Latest', style: Type.heading)),
            ],
          ),
        ),
        const SizedBox(height: 2),
        if (list.rows.isEmpty)
          Padding(
            padding: _inside,
            child: Text('No transactions yet.', style: TextStyle(color: context.tones.ink2)),
          )
        else ...[
          for (final latest in list.rows.take(_most))
            TransactionTile(
              latest,
              // So that the keyboard stays with it if another comes above it.
              key: ValueKey(latest.entryId),
              day: latest.day.near(today),
              within: row.name,
              isAccepted: isAccepted(latest),
              onAccepted: ({required isTap}) => take(latest, isTap: isTap),
              onPressed: () => open(latest),
            ),
          const SizedBox(height: 6),
          Container(
            alignment: Alignment.centerLeft,
            padding: _inside,
            child: TextLink(
              list.rows.length > _most
                  ? 'All ${counted(list.rows.length, 'transaction')}'
                  : 'Show in Transactions',
              sign: Glyph.forward,
              onPressed: () => App.of(context).places.open(TransactionsPlace(filter: list.filter)),
            ),
          ),
        ],
      ],
    );
  }

  /// The rows of the transactions are wider than the rest by what they have around their words.
  static const _inside = EdgeInsets.symmetric(horizontal: 11);

  /// How many of its transactions are here.
  static const _most = 8;
}
