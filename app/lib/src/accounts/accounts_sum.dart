import 'package:material_ui/material_ui.dart';

import '../parts/figure.dart';
import '../phone/text_room.dart';
import '../screen.dart';

/// What all accounts come to, the day that this is from, and how much of it is owned and owed.
class AccountsSum extends StatelessWidget {
  const AccountsSum(this.overview, {required this.onNewest, super.key});
  final Overview overview;

  /// Leads back from another month.
  final VoidCallback onNewest;

  @override
  Widget build(BuildContext context) {
    final Overview(:worth, :month, :newest, :change, :withProblem) = overview;
    final today = App.of(context).today, tones = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Figure(worth, isSmall: true),
        const SizedBox(height: 2),
        DayLine(
          '${worthOn(overview, today)}${changeSince(change, month, today)}',
          later: overview.later,
          month: month,
          newest: newest,
          onNewest: onNewest,
        ),
        const SizedBox(height: 6),
        OwnedAndOwed(overview),
        if (withProblem > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${counted(withProblem, 'account needs', 'accounts need')} a look, in red below',
              style: TextStyle(color: tones.gap),
            ),
          ),
      ],
    );
  }
}

/// “Net worth on 30 November”, or “Mei’s net worth on 30 November”.
String worthOn(Overview overview, Day today) =>
    '${overview.worthName} on ${overview.day.longNear(today)}';

/// How much of the net worth is owned, and how much is owed if anything is. On a phone they are two
/// columns if they don't fit on one line.
class OwnedAndOwed extends StatelessWidget {
  const OwnedAndOwed(this.overview, {super.key});
  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final Overview(:owned, :owed, :isCompany) = overview;
    final (own, owe) = isCompany ? ('Assets', 'Liabilities') : ('Owned', 'Owed');
    final line = Wrap(
      spacing: _spacing,
      children: [_part(context, own, owned), if (!owed.amount.isZero) _part(context, owe, owed)],
    );
    if (!isPhone(context) || owed.amount.isZero) return line;
    return LayoutBuilder(
      builder: (context, space) {
        double widthOf(String text, [TextStyle style = const TextStyle()]) =>
            sizeOfText(context, text, style).width;
        final amounts = [
          for (final it in [owned, owed]) widthOf(it.whole, Type.strong),
        ];
        final onLine = widthOf('$own ') + widthOf('$owe ') + amounts[0] + amounts[1] + _spacing;
        final half = (space.maxWidth - _between) / 2;
        if (onLine <= space.maxWidth || amounts.any((width) => width > half)) return line;
        return Row(
          spacing: _between,
          children: [
            Expanded(child: _part(context, own, owned, isBelow: true)),
            Expanded(child: _part(context, owe, owed, isBelow: true)),
          ],
        );
      },
    );
  }

  static const _spacing = 18.0, _between = 8.0;

  Widget _part(BuildContext context, String name, Money money, {bool isBelow = false}) => Semantics(
    label: '$name: ${money.text}',
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        text: isBelow ? '$name\n' : '$name ',
        style: TextStyle(color: context.tones.ink2),
        children: [
          TextSpan(
            text: money.whole,
            style: Type.strong.copyWith(color: context.tones.ink),
          ),
        ],
      ),
    ),
  );
}

/// “, up S$1,234 since October”, or nothing if that isn't known.
String changeSince(Money? change, Month month, Day today) {
  if (change == null) return '';
  final before = (month + -1).near(today);
  return change.amount.isZero
      ? ', the same as in $before'
      : ', ${change.amount.sign > 0 ? 'up ${change.whole}' : 'down ${change.negated.whole}'} '
            'since $before';
}

/// The day that a balance is from, with what isn't in it yet, and the way back from another month.
class DayLine extends StatelessWidget {
  const DayLine(
    this.text, {
    required this.later,
    required this.month,
    required this.newest,
    required this.onNewest,
    super.key,
  });

  /// Null if that is said above the number already.
  final String? text;
  final Later? later;

  /// The month shown, and the last one that there is a balance for.
  final Month month, newest;
  final VoidCallback onNewest;

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    final tones = context.tones;
    final muted = TextStyle(color: tones.ink2);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (text != null) Text('$text.', style: muted),
        if (later case (:final count, :final opens))
          TextLink.fact(
            '${counted(count, 'later entry isn’t', 'later entries aren’t')} counted',
            onPressed: () => places.open(opens),
            isAlone: true,
          ),
        if (month != newest)
          TextLink('Back to ${newest.near(today)}', onPressed: onNewest, isAlone: true),
      ],
    );
  }
}
