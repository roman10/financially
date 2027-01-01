import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'balance_form.dart';
import 'rise_form.dart';

/// What only the person can do, with what makes the numbers wrong first.
class NeedsList extends StatelessWidget {
  const NeedsList(this.today, {this.whose = const Everyone(), super.key});
  final Day today;

  /// Whom the rest of the screen is about. What has to be done is for everyone, and says so then.
  final Whose whose;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text('Needs you', style: Type.heading)),
            if (whose case OnePerson(:final name))
              Text(
                'For everyone’s money, not only $name’s',
                style: Type.small.copyWith(color: context.tones.ink3),
              ),
          ],
        ),
      ),
      LedgerBuilder(
        query: NeedsQuery(today: today),
        builder: (context, needs) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (needs.isEmpty)
              Text(
                'Nothing. Everything adds up and is sorted.',
                style: TextStyle(color: context.tones.ink2),
              ),
            for (final (i, need) in needs.indexed) ...[
              if (i > 0) const Rule(),
              _NeedRow(
                need,
                // Only these have something that stays while others come and go.
                key: switch (need) {
                  Need(balance: (:final account, :final currency, isOwed: _, name: _, first: _)) =>
                    ValueKey((account, currency)),
                  Need(rise: final rise?) => ValueKey((rise.account, rise.currency, rise.from)),
                  _ => null,
                },
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _NeedRow extends StatefulWidget {
  const _NeedRow(this.need, {super.key});
  final Need need;

  @override
  State<_NeedRow> createState() => _NeedRowState();
}

class _NeedRowState extends State<_NeedRow> {
  final _focus = FocusNode();
  bool _isOpen = false;

  void _close() {
    setState(() => _isOpen = false);
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Whether it can be done here. A phone has no prices to set.
  bool _isHere(BuildContext context) =>
      !isPhone(context) ||
      widget.need.balance != null ||
      widget.need.rise != null ||
      switch (widget.need.opens) {
        FilesPlace() || ReviewPlace() || TransactionsPlace() => true,
        _ => false,
      };

  @override
  Widget build(BuildContext context) {
    final Need(:title, :detail, :opens, :balance, :rise) = widget.need;
    final isHere = _isHere(context), isOwn = App.of(context).sync?.isOwn ?? false;
    final action = isHere
        ? widget.need.action
        : isOwn
        ? 'On a computer'
        : 'On your computer';
    final tones = context.tones;
    // Then there is no room for two things beside each other, and nothing may be cut off.
    final isLarge = hasLargeText(context), isWhole = isLarge || isPhone(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          onPressed: !isHere
              ? null
              : balance == null && rise == null
              ? () => App.of(context).places.open(opens)
              : () => setState(() => _isOpen = !_isOpen),
          focusNode: _focus,
          label: '$title. $detail. $action',
          builder: (context, state) {
            final name = Text(
              title,
              maxLines: isWhole ? null : 2,
              overflow: isWhole ? null : TextOverflow.ellipsis,
              style: Type.strong.copyWith(
                decoration: state.isHovered ? TextDecoration.underline : null,
              ),
            );
            final does = Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Flexible(
                  child: Text(
                    action,
                    style: isHere
                        ? Type.label.copyWith(color: tones.lead)
                        : TextStyle(color: tones.ink3),
                  ),
                ),
                if (isHere)
                  balance == null && rise == null
                      ? const PressSign(Glyph.forward)
                      : PressSign(Glyph.down, isTurned: _isOpen),
              ],
            );
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 1,
                children: [
                  if (isLarge)
                    name
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Expanded(child: name),
                        does,
                      ],
                    ),
                  Text(
                    detail,
                    maxLines: isWhole ? null : 3,
                    overflow: isWhole ? null : TextOverflow.ellipsis,
                    style: TextStyle(color: tones.ink2),
                  ),
                  if (isLarge) does,
                ],
              ),
            );
          },
        ),
        if (_isOpen && balance != null) BalanceForm(balance, onDone: _close),
        if (_isOpen && rise != null) RiseForm(rise, onDone: _close),
      ],
    );
  }
}
