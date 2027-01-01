import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks what one of something is worth.
class PriceForm extends StatefulWidget {
  const PriceForm(
    this.asset, {
    required this.amount,
    required this.today,
    required this.onDone,
    super.key,
  });
  final AssetShown asset;

  /// The text of the field, so that something else can fill it in.
  final TextEditingController amount;
  final Day today;
  final VoidCallback onDone;

  @override
  State<PriceForm> createState() => _PriceFormState();
}

class _PriceFormState extends State<PriceForm> {
  final _focus = FocusNode();
  late final _day = TextEditingController(text: widget.today.full);

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  Future<void> _save() async {
    final PriceForm(:asset, :amount, :today, :onDone) = widget;
    if (amount.text.trim().isEmpty) return _focus.requestFocus();
    final said = await App.of(context).ledger.change(
      SetPrice(
        asset.code,
        amount: amount.text,
        day: _day.text,
        currency: asset.currency,
        today: today,
      ),
    );
    if (!mounted) return;
    said == null ? _focus.requestFocus() : onDone();
  }

  @override
  void dispose() {
    _focus.dispose();
    _day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AssetShown(:isOne, :currency) = widget.asset;
    return SmallForm(
      asks: isOne ? 'What is it worth?' : 'What is one of them worth?',
      onDone: () => unawaited(_save()),
      onCancel: widget.onDone,
      children: [
        FieldRow([
          Input(
            label: 'Amount in $currency',
            controller: widget.amount,
            focusNode: _focus,
            onSubmitted: (_) => unawaited(_save()),
          ),
          Input(label: 'Day', controller: _day, onSubmitted: (_) => unawaited(_save())),
        ]),
      ],
    );
  }
}
