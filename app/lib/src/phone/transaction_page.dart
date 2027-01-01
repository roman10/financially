import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../transactions/transaction_detail.dart';
import '../transactions/filter_bar.dart' show ChangedFilter;
import 'phone_page.dart';
import 'phone_tab.dart';

/// All about one transaction. What it was for can be changed here too.
class TransactionPage extends StatefulWidget {
  const TransactionPage(this.entryId, {super.key});
  final String entryId;

  @override
  State<TransactionPage> createState() => _TransactionPageState();
}

class _TransactionPageState extends State<TransactionPage> {
  bool _isPicking = false;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    return PhonePage(
      title: '',
      child: LedgerBuilder(
        query: TransactionDetailQuery(widget.entryId, today: today),
        builder: (context, detail) => detail == null
            ? const EmptyState(title: 'It isn’t in the ledger any more')
            : TransactionDetailView(
                detail,
                isPicking: _isPicking,
                onPicking: (isPicking) => setState(() => _isPicking = isPicking),
                showsLedger: false,
                onDeleted: places.back,
                shown: null,
                onMore: (filter) => places.open(
                  TransactionsPlace(filter: filter.withWhose(PhoneTab.whoseIn(places.trail))),
                ),
              ),
      ),
    );
  }
}
