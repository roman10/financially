import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../safety/allow.dart';
import '../parts/switch_mark.dart';
import '../screen.dart';
import '../shell/save_key.dart';

/// Saves a year for an accountant, as one file.
class AccountantFiles extends StatefulWidget {
  const AccountantFiles(this.end, {super.key});
  final YearEnd end;

  @override
  State<AccountantFiles> createState() => _AccountantFilesState();
}

class _AccountantFilesState extends State<AccountantFiles> {
  bool _wantsBankFiles = true, _isBusy = false;
  bool get _withBankFiles => _wantsBankFiles && widget.end.files > 0;

  Future<void> _save() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final App(:ledger, :today, :toasts, :switcher) = App.of(context);
    try {
      if (!await mayGiveAway(
        context,
        reason: 'save a year of the company as a file',
        risk: 'Nothing encrypts the file, so whoever has it can read it.',
        action: 'Save the file',
        switcher: switcher,
      )) {
        return;
      }
      final made = await ledger.ask(
        YearEndFilesQuery(
          year: widget.end.year,
          company: switcher?.current.name ?? '',
          withBankFiles: _withBankFiles,
          today: today,
        ),
      );
      if (made == null) return;
      final isSaved = await saveBytes(made.bytes, name: made.name, what: 'The year', kind: 'ZIP');
      if (isSaved) {
        toasts.show(
          '${widget.end.name} saved. It isn’t encrypted, so send it only to your accountant',
        );
      }
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final YearEnd(:files, :locked, :elsewhere, :transactions) = widget.end;
    final small = Type.small.copyWith(color: context.tones.ink2);
    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text('For your accountant', style: Type.heading)),
          const SizedBox(height: 4),
          Text(
            'An Excel workbook with the profit and loss, the balance sheet, the cash flow, '
            '${counted(transactions, 'transaction')} and what is still open.',
            style: TextStyle(color: context.tones.ink2),
          ),
          if (files > 0) ...[
            const SizedBox(height: 10),
            _BankFilesToo(
              files,
              isOn: _wantsBankFiles,
              onChanged: (isOn) => setState(() => _wantsBankFiles = isOn),
            ),
          ],
          if (_withBankFiles && locked > 0)
            Text(
              '${counted(locked, 'file needs', 'files need')} a password to open. Send that '
              'separately.',
              style: small,
            ),
          if (_withBankFiles && elsewhere > 0)
            Text(
              '${counted(elsewhere, 'other is', 'others are')} only on another device, and left out.',
              style: small,
            ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: Button(
              'Save for accountant…',
              onPressed: _isBusy ? null : () => unawaited(_save()),
            ),
          ),
        ],
      ),
    );
  }
}

class _BankFilesToo extends StatelessWidget {
  const _BankFilesToo(this.files, {required this.isOn, required this.onChanged});
  final int files;
  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = 'With ${files == 1 ? 'the bank file' : 'the $files bank files'} it is from';
    return Semantics(
      checked: isOn,
      child: Pressable(
        onPressed: () => onChanged(!isOn),
        label: label,
        radius: Sizes.rowRadius,
        builder: (context, state) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            spacing: 9,
            children: [
              TickMark(isOn: isOn),
              Expanded(child: Text(label, style: Type.name)),
            ],
          ),
        ),
      ),
    );
  }
}
