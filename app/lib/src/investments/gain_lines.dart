import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// How a gain adds up: on what is held, by sales, with dividends, the fees, and what is left. Then how
/// much that is for the time.
class GainLines extends StatelessWidget {
  const GainLines(this.gain, this.returned, {super.key});
  final GainShown gain;
  final ReturnShown? returned;

  @override
  Widget build(BuildContext context) {
    final GainShown(:onHeld, :onSold, :dividends, :fees, :afterFees) = gain;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GainLine('On what you have', onHeld),
        GainLine('From sales', onSold),
        GainLine('Dividends', dividends),
        GainLine('Fees', fees),
        const Padding(padding: EdgeInsets.symmetric(vertical: 5), child: Rule()),
        GainLine('After fees', afterFees, isTotal: true),
        if (returned case ReturnShown(:final label, :final text, :final isGain))
          _Line(label, Text(text, style: TextStyle(color: isGain ? context.tones.cameIn : null))),
      ],
    );
  }
}

class GainLine extends StatelessWidget {
  const GainLine(this.name, this.amount, {this.isTotal = false, super.key});
  final String name;

  /// Null if nobody can tell.
  final Money? amount;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    final style = isTotal ? Type.strong : null;
    return _Line(name, GainText(amount, style: style), style: style);
  }
}

class _Line extends StatelessWidget {
  const _Line(this.name, this.value, {this.style});
  final String name;
  final Widget value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(name, style: style)),
          value,
        ],
      ),
    ),
  );
}

/// An amount with its sign, and green if it is above zero.
class GainText extends StatelessWidget {
  const GainText(this.amount, {this.style, super.key});
  final Money? amount;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, amount = this.amount;
    return Text(
      amount?.signed ?? 'not known',
      style: (style ?? const TextStyle()).copyWith(
        color: amount == null
            ? tones.ink3
            : amount.amount.sign > 0
            ? tones.cameIn
            : null,
      ),
    );
  }
}
