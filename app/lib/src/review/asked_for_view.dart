import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'change_menu.dart' show otherBankName;
import 'question_page.dart';
import 'review_flow.dart';

/// What was it for? With everything it can be, and a field to find that by typing, or to make a new
/// category.
class AskedForView extends StatelessWidget {
  const AskedForView(
    this.asked, {
    required this.scroll,
    required this.groups,
    required this.chosen,
    required this.typed,
    required this.typing,
    required this.onTyped,
    required this.onFiled,
    required this.onAccounts,
    required this.onOtherBank,
    super.key,
  });
  final AskedFor asked;
  final ScrollController scroll;

  /// What can be chosen now.
  final List<PurposeGroup> groups;

  /// What return accepts, counted through all [groups]. Null if that is nothing yet.
  final int? chosen;
  final TextEditingController typed;
  final FocusNode typing;
  final ValueChanged<String> onTyped;
  final ValueChanged<Purpose> onFiled;

  /// Also shows the person's own accounts. Null if they aren't asked for now.
  final VoidCallback? onAccounts;

  /// For an account at a bank that isn't among them. Null if they aren't shown.
  final VoidCallback? onOtherBank;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final AskedFor(:rows, :newest) = asked;
    final purposes = [for (final (_, some) in groups) ...some];
    final accepted = chosen == null ? null : purposes[chosen!];
    final starts = <int>[0];
    for (final (_, some) in groups) {
      starts.add(starts.last + some.length);
    }
    return QuestionPage(
      scroll: scroll,
      hasAmounts: true,
      question: asked.question,
      explanation: asked.explanation,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: rows.length > 1 ? 560 : 420),
            child: rows.length > 1 ? SeenRows(asked) : SeenCard(newest),
          ),
        ),
        for (final (i, (name, some)) in groups.indexed) ...[
          if (name != null)
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: Text(name, style: TextStyle(color: context.tones.ink2)),
            ),
          _Chips(
            some,
            chosen: chosen == null ? null : chosen! - starts[i],
            onFiled: onFiled,
            more: [
              if (i == 0 && onAccounts != null) ('My own account…', onAccounts!),
              if (i == groups.length - 1 && onOtherBank != null) (otherBankName, onOtherBank!),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 210,
              child: Input(
                label: 'Find or make a category',
                hint: onOtherBank == null ? 'Type what it was for' : 'Type a category or a bank',
                controller: typed,
                focusNode: typing,
                onChanged: onTyped,
              ),
            ),
            if (accepted == null)
              Text('or use the arrow keys', style: TextStyle(color: context.tones.ink3))
            else
              Button(_accepting(accepted), hint: 'return', onPressed: () => onFiled(accepted)),
          ],
        ),
      ],
    );
  }

  String _accepting(Purpose purpose) {
    if (purpose.isNew) return 'Make “${purpose.name}”';
    if (purpose.isOwnAccount) return 'It ${asked.isOut ? 'went to' : 'came from'} ${purpose.name}';
    return 'File${asked.rows.length == 1 ? '' : ' all ${asked.rows.length}'} under ${purpose.name}';
  }
}

class _Chips extends StatelessWidget {
  const _Chips(this.purposes, {required this.chosen, required this.onFiled, required this.more});
  final List<Purpose> purposes;
  final int? chosen;
  final ValueChanged<Purpose> onFiled;

  /// What shows more of them, with what it is called.
  final List<(String, VoidCallback)> more;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 560),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (i, purpose) in purposes.indexed)
          Choice(purpose.choice, isSelected: i == chosen, onPressed: () => onFiled(purpose)),
        for (final (name, act) in more) Choice(name, isSelected: false, onPressed: act),
      ],
    ),
  );
}
