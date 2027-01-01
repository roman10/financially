import 'package:material_ui/material_ui.dart';

import '../parts/switch_mark.dart';
import '../screen.dart';

/// What the person wants AI apps for. [isDirect] is whether one files what it sorts, or only suggests it.
typedef ChosenUses = ({Set<AgentUse> uses, bool isDirect});

/// Nothing, so that whatever an AI app gets was chosen.
const noUses = (uses: <AgentUse>{}, isDirect: false);

/// What an AI app can help with, with what it sees and changes for that. Several can be chosen.
class UsePicker extends StatelessWidget {
  const UsePicker(this.chosen, {required this.onChanged, this.autofocus = false, super.key});
  final ChosenUses chosen;
  final ValueChanged<ChosenUses> onChanged;

  /// Whether the first has the focus.
  final bool autofocus;

  /// How wide one has to be to stand beside another.
  static const _least = 250.0, _gap = 10.0;

  void _toggle(AgentUse use) {
    final (:uses, :isDirect) = chosen;
    onChanged((
      uses: uses.contains(use) ? ({...uses}..remove(use)) : {...uses, use},
      isDirect: isDirect,
    ));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isWide =
          constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(_least) * 2 + _gap;
      Widget card(AgentUse use) => _Card(
        use,
        isChosen: chosen.uses.contains(use),
        isDirect: chosen.isDirect,
        autofocus: autofocus && use == AgentUse.values.first,
        onPressed: () => _toggle(use),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          if (!isWide)
            for (final use in AgentUse.values) card(use)
          else
            for (var i = 0; i < AgentUse.values.length; i += 2)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: _gap,
                  children: [
                    for (final use in AgentUse.values.skip(i).take(2)) Expanded(child: card(use)),
                  ],
                ),
              ),
          if (chosen.uses.contains(AgentUse.sort)) _howToSort(context),
        ],
      );
    },
  );

  Widget _howToSort(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text('When it sorts', style: Type.label),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (isDirect, title) in const [
              (false, 'Suggest, and I’ll accept'),
              (true, 'File directly, and I can undo'),
            ])
              Choice(
                title,
                isSelected: chosen.isDirect == isDirect,
                onPressed: () => onChanged((uses: chosen.uses, isDirect: isDirect)),
              ),
          ],
        ),
        Text(
          chosen.isDirect
              ? 'It files what isn’t sorted yet. What you sorted yourself stays as it is.'
              : 'Its suggestions wait in Review. Nothing is filed until you accept.',
          style: Type.small.copyWith(color: context.tones.ink2),
        ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card(
    this.use, {
    required this.isChosen,
    required this.isDirect,
    required this.autofocus,
    required this.onPressed,
  });
  final AgentUse use;
  final bool isChosen, isDirect, autofocus;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final changes = use == AgentUse.sort && isDirect ? AgentUse.filesDirectly : use.changes;
    Widget line(String name, String text) => Text.rich(
      TextSpan(
        style: Type.small.copyWith(color: tones.ink2),
        children: [
          TextSpan(
            text: '$name: ',
            style: TextStyle(color: tones.ink3),
          ),
          TextSpan(text: text),
        ],
      ),
    );
    return Pressable(
      onPressed: onPressed,
      isSelected: isChosen,
      autofocus: autofocus,
      label: '${use.title}. ${use.example} Sees: ${use.sees}. Changes: $changes',
      radius: 10,
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: isChosen
              ? tones.chosen
              : state.isHovered
              ? tones.sunk
              : null,
          border: Border.all(color: isChosen ? tones.lead : tones.line2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              TickMark(isOn: isChosen),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(use.title, style: Type.label),
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 8),
                      child: Text(use.example, style: TextStyle(color: tones.ink2)),
                    ),
                    line('Sees', use.sees),
                    line('Changes', changes),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
