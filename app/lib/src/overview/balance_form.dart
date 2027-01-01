import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks what an account held on one day. The bank shows it on its site or on a statement.
class BalanceForm extends StatefulWidget {
  const BalanceForm(this.of, {required this.onDone, super.key});
  final WantedBalance of;
  final VoidCallback onDone;

  @override
  State<BalanceForm> createState() => _BalanceFormState();
}

class _BalanceFormState extends State<BalanceForm> {
  final _amount = TextEditingController(), _focus = FocusNode();
  late final _day = TextEditingController(text: widget.of.first?.full);

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  Future<void> _save() async {
    if (_amount.text.trim().isEmpty) return;
    final change = SetBalance(widget.of, amount: _amount.text, day: _day.text);
    final said = await App.of(context).ledger.change(change);
    if (!mounted) return;
    // What is wrong with it was shown like after every change.
    said == null ? _focus.requestFocus() : widget.onDone();
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    _day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final WantedBalance(:isOwed, :currency) = widget.of;
    return SmallForm(
      asks: isOwed
          ? 'How much was owed at the start of this day?'
          : 'How much was in it at the start of this day?',
      onDone: () => unawaited(_save()),
      onCancel: widget.onDone,
      children: [
        FieldRow([
          Input(label: 'Day', controller: _day, onSubmitted: (_) => _save()),
          Input(
            label: 'Amount in $currency',
            controller: _amount,
            focusNode: _focus,
            onSubmitted: (_) => _save(),
          ),
        ]),
      ],
    );
  }
}
