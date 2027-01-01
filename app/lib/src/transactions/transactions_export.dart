import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../safety/allow.dart';
import '../screen.dart';
import '../shell/save_key.dart';

/// Saves the transactions in the list as a CSV file.
class TransactionsExport extends StatefulWidget {
  const TransactionsExport(this.filter, {super.key});
  final TransactionFilter filter;

  @override
  State<TransactionsExport> createState() => _TransactionsExportState();
}

class _TransactionsExportState extends State<TransactionsExport> {
  bool _isBusy = false;

  Future<void> _save() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final filter = widget.filter;
    final App(:ledger, :today, :toasts, :switcher) = App.of(context);
    try {
      if (!await mayGiveAway(
        context,
        reason: 'save transactions as a file',
        risk: 'Nothing encrypts the file, so whoever has it can read it.',
        action: 'Save the file',
        switcher: switcher,
      )) {
        return;
      }
      final file = await ledger.ask(
        TransactionsFileQuery(filter, ledger: switcher?.current.name ?? '', today: today),
      );
      if (file.count == 0) return toasts.show('There are no transactions here to save');
      final isSaved = await saveBytes(file.bytes, name: file.name, what: 'The file', kind: 'CSV');
      if (isSaved) {
        toasts.show('${counted(file.count, 'transaction')} saved. The file isn’t encrypted');
      }
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Button(
    'Export…',
    says: 'Export these transactions as a CSV file',
    isQuiet: true,
    onPressed: _isBusy ? null : () => unawaited(_save()),
  );
}
