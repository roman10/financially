import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks for something that a person owns and that no bank file is about.
class AssetForm extends StatefulWidget {
  const AssetForm({required this.currency, required this.onDone, super.key});

  /// What its price is in.
  final String currency;
  final VoidCallback onDone;

  @override
  State<AssetForm> createState() => _AssetFormState();
}

class _AssetFormState extends State<AssetForm> {
  final _name = TextEditingController(), _worth = TextEditingController();
  final _units = TextEditingController(text: '1'), _focus = FocusNode();
  late final _day = TextEditingController(text: App.of(context).today.full);
  AssetKind _kind = AssetKind.property;

  bool get _isTicker => _kind == AssetKind.share || _kind == AssetKind.crypto;

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  Future<void> _save() async {
    final app = App.of(context);
    final said = await app.ledger.change(
      AddAsset(
        name: _name.text,
        kind: _kind,
        // There is only one of a home.
        units: _kind == AssetKind.property ? '1' : _units.text,
        worth: _worth.text,
        day: _day.text,
        currency: widget.currency,
        today: app.today,
      ),
    );
    if (!mounted) return;
    said == null ? _focus.requestFocus() : widget.onDone();
  }

  @override
  void dispose() {
    for (final field in [_name, _worth, _units, _day]) {
      field.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOne = _kind == AssetKind.property;
    Widget field(String label, TextEditingController text, {String? hint, FocusNode? focus}) =>
        Expanded(
          child: Input(
            label: label,
            hint: hint,
            controller: text,
            focusNode: focus,
            onSubmitted: (_) => unawaited(_save()),
          ),
        );
    return SmallForm(
      asks: 'What do you own, and what is it worth?',
      done: 'Add',
      onDone: () => unawaited(_save()),
      onCancel: widget.onDone,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final kind in AssetKind.values)
              if (kind != AssetKind.currency)
                Choice(
                  kind.title,
                  isSelected: kind == _kind,
                  onPressed: () => setState(() => _kind = kind),
                ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            field(
              _isTicker ? 'Ticker' : 'Name',
              _name,
              hint: switch (_kind) {
                AssetKind.property => 'Name, such as Bedok flat',
                AssetKind.collectible => 'Name, such as 1967 gold coin',
                _ when _isTicker => 'Ticker, such as ACME',
                _ => null,
              },
              focus: _focus,
            ),
            if (!isOne) field('How many', _units),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            field(
              isOne ? 'Worth in ${widget.currency}' : 'Worth of one in ${widget.currency}',
              _worth,
            ),
            field('Day', _day),
          ],
        ),
      ],
    );
  }
}
