import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// What each kind of account comes to. Each opens its accounts.
class GroupTotals extends StatelessWidget {
  const GroupTotals(this.overview, {super.key});
  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final Overview(:groups, :whose, :month, :newest, :withProblem, :worth) = overview;
    final tones = context.tones, small = type(12, weight: 500, color: tones.ink3);
    void open([String? account]) => App.of(context).places
        .open(AccountsPlace(account: account, whose: whose, month: month == newest ? null : month));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _line(
            context,
            Semantics(header: true, child: Text('Accounts', style: Type.heading)),
            Text(
              'Since ${(month + -1).short}',
              textAlign: TextAlign.right,
              semanticsLabel: 'How much more that is than in ${(month + -1).name}',
              style: small,
            ),
            Text(
              worth.parts.$1.replaceFirst('−', ''),
              textAlign: TextAlign.right,
              semanticsLabel: 'What they are worth in ${worth.currency}',
              style: small,
            ),
          ),
        ),
        for (final group in groups) ...[
          const Rule(),
          _group(context, group, () => open(group.rows.first.account)),
        ],
        const Rule(),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 10,
            children: [
              TextLink('See all accounts', sign: Glyph.forward, onPressed: open),
              if (withProblem > 0)
                TextLink.fact(
                  '${counted(withProblem, 'of them needs', 'of them need')} a look',
                  onPressed: () => open(
                    [for (final group in groups) ...group.rows]
                        .firstWhere((row) => row.problem.isNotEmpty)
                        .account,
                  ),
                  style: TextStyle(color: tones.gap),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static Widget _line(
    BuildContext context,
    Widget name,
    Widget change,
    Widget worth, [
    Widget? sign,
  ]) => Row(
    spacing: 12,
    children: [
      Expanded(child: name),
      SizedBox(width: 100, child: change),
      SizedBox(width: 110, child: worth),
      SizedBox(width: PressSign.widthOf(context), child: sign),
    ],
  );

  Widget _group(BuildContext context, AccountGroup group, VoidCallback open) {
    final AccountGroup(:name, :worth, :change, :rows) = group;
    final tones = context.tones, isKnown = rows.any((row) => row.worth != null);
    final hasChanged = change != null && !change.amount.isZero;
    return Pressable(
      onPressed: open,
      isLink: true,
      label: [
        name,
        isKnown ? worth.text : 'Not counted',
        counted(rows.length, 'account'),
        if (hasChanged) '${change.signed} since ${(overview.month + -1).name}',
      ].join(', '),
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: _line(
          context,
          Text.rich(
            TextSpan(
              text: name,
              style: Type.name.copyWith(
                decoration: state.isHovered ? TextDecoration.underline : null,
              ),
              children: [
                TextSpan(
                  text: '  ${counted(rows.length, 'account')}',
                  style: Type.small.copyWith(color: tones.ink3, decoration: TextDecoration.none),
                ),
              ],
            ),
          ),
          Text(
            hasChanged ? change.signedNumber : '',
            textAlign: TextAlign.right,
            style: TextStyle(color: tones.ink2),
          ),
          Text(
            isKnown ? worth.number : 'not counted',
            textAlign: TextAlign.right,
            style: isKnown ? Type.name : TextStyle(color: tones.ink3),
          ),
          PressSign.ofRow(context, state),
        ),
      ),
    );
  }
}
