import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'balance_form.dart';

/// In place of a net worth of zero and a flat line, while nothing says what any account holds: asks for
/// that.
class Uncounted extends StatefulWidget {
  const Uncounted(this.balances, {required this.worthName, super.key});

  /// Not empty.
  final List<WantedBalance> balances;

  /// What the sum of them will be called.
  final String worthName;

  /// The others are among what needs the person.
  static const _most = 4;

  @override
  State<Uncounted> createState() => _UncountedState();
}

class _UncountedState extends State<Uncounted> {
  /// The account and currency that the person gives a balance for.
  (String, String)? _open;

  static (String, String) _keyOf(WantedBalance of) => (of.account, of.currency);

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, balances = [...widget.balances.take(Uncounted._most)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('Nothing to count yet', style: Type.question)),
        const SizedBox(height: 6),
        Text(
          'The files here say what came and went, but not how much there was. Give one balance for '
          'each account, and ${widget.worthName} counts from there.',
          style: TextStyle(color: tones.ink2),
        ),
        const SizedBox(height: 14),
        for (final balance in balances)
          if (_keyOf(balance) == _open) ...[
            Text(balance.name, style: Type.name),
            BalanceForm(balance, key: ValueKey(_open), onDone: () => setState(() => _open = null)),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Button(
                  '${balance.isOwed ? 'How much is owed on' : 'How much is in'} ${balance.name}?',
                  isQuiet: balance != balances.first || _open != null,
                  onPressed: () => setState(() => _open = _keyOf(balance)),
                ),
              ),
            ),
      ],
    );
  }
}
