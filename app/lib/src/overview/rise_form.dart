import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks what a bank paid when it lent more on a loan. The app has worked out how much it most likely
/// was.
class RiseForm extends StatefulWidget {
  const RiseForm(this.of, {required this.onDone, super.key});
  final LoanRise of;
  final VoidCallback onDone;

  @override
  State<RiseForm> createState() => _RiseFormState();
}

class _RiseFormState extends State<RiseForm> {
  late String? _to = widget.of.guess;
  late final _amount = TextEditingController(
    text: Money(widget.of.likely, widget.of.currency).exactNumber,
  );
  late final _day = TextEditingController(text: widget.of.day.full);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  Future<void> _save() async {
    final to = _to;
    if (to == null || _amount.text.trim().isEmpty) return;
    final change = SayLent(widget.of, to: to, amount: _amount.text, day: _day.text);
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
    final LoanRise(:currency, :choices) = widget.of;
    return SmallForm(
      asks: 'What did the bank pay, and how much? The rest is interest.',
      onDone: _to == null ? null : () => unawaited(_save()),
      onCancel: widget.onDone,
      children: [
        ChoiceMenu<String>(
          label: 'What the bank paid',
          all: 'Choose what it paid',
          chosen: _to,
          choices: [for (final (:account, :name) in choices) (account, name)],
          onChosen: (to) => setState(() => _to = to),
        ),
        FieldRow([
          Input(label: 'Day', controller: _day, onSubmitted: (_) => unawaited(_save())),
          Input(
            label: 'Amount in $currency',
            controller: _amount,
            focusNode: _focus,
            onSubmitted: (_) => unawaited(_save()),
          ),
        ]),
      ],
    );
  }
}
