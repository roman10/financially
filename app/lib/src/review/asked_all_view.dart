import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'question_page.dart';

/// One row of the list, which does [onPressed].
typedef PartRow = Widget Function(BuildContext context, VoidCallback onPressed);

/// Is all of this right? With the rows under what each would be filed as.
class AskedAllView extends StatelessWidget {
  const AskedAllView(
    this.asked, {
    required this.scroll,
    required this.onAccepted,
    required this.onChanged,
    required this.rowBuilder,
    this.onIgnored,
    super.key,
  });
  final AskedAll asked;

  /// Asks about them as if nobody had suggested anything. Only for what an AI app suggested.
  final VoidCallback? onIgnored;
  final ScrollController scroll;

  /// Null if the button for it is elsewhere.
  final VoidCallback? onAccepted;

  /// Files nothing yet. The purpose that was proposed takes a change back.
  final void Function(AskedFor part, Purpose purpose) onChanged;

  /// Puts what a row opens around it, a menu or a sheet.
  final Widget Function(AskedFor part, PartRow row) rowBuilder;

  static const _width = 748.0;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final lines = <Object>[
      for (final (purpose, parts) in asked.byPurpose) ...[(purpose, parts), ...parts],
    ];
    return QuestionPage(
      scroll: scroll,
      hasAmounts: true,
      question: asked.question,
      explanation: asked.explanation,
      slivers: [
        SliverList.builder(
          itemCount: lines.length,
          // An open menu stays with its row when others go.
          findChildIndexCallback: (key) {
            final at = lines.indexWhere((line) => _keyOf(line) == key);
            return at < 0 ? null : at;
          },
          itemBuilder: (context, i) => Align(
            key: _keyOf(lines[i]),
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: _width,
              child: switch (lines[i]) {
                (final Purpose purpose, final List<AskedFor> parts) => _Heading(purpose, parts),
                final AskedFor part => _Part(
                  part,
                  reason: asked.reasonFor(part),
                  onUndone: () => onChanged(part, part.proposal!.purpose),
                  rowBuilder: (row) => rowBuilder(part, row),
                ),
                _ => null,
              },
            ),
          ),
        ),
      ],
      children: [
        if (onAccepted case final onAccepted?) ...[
          const SizedBox(height: 22),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Button(asked.answer, hint: 'return', onPressed: onAccepted),
              if (onIgnored case final onIgnored?)
                TextLink('Ignore these suggestions', onPressed: onIgnored),
            ],
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

Key _keyOf(Object line) => switch (line) {
  AskedFor(:final id) => ValueKey(id),
  (final Purpose purpose, _) => ValueKey(purpose),
  _ => throw ArgumentError.value(line),
};

class _Heading extends StatelessWidget {
  const _Heading(this.purpose, this.parts);
  final Purpose purpose;
  final List<AskedFor> parts;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Text(
        purpose.name,
        maxLines: hasLargeText(context) ? null : 1,
        overflow: hasLargeText(context) ? null : TextOverflow.ellipsis,
        style: Type.heading,
      ),
    ),
  );
}

class _Part extends StatelessWidget {
  const _Part(this.part, {required this.reason, required this.onUndone, required this.rowBuilder});
  final AskedFor part;

  /// What the guess goes by, if the page doesn't say so for all of them.
  final String? reason;
  final VoidCallback onUndone;
  final Widget Function(PartRow row) rowBuilder;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final AskedFor(:title, :changedTo, :proposal) = part;
    final before = proposal!.purpose.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Always here, so that it keeps the focus when it is changed.
        rowBuilder(_row),
        // Beside what can be pressed and not in it, so that VoiceOver and Tab find both.
        if (changedTo != null)
          Padding(
            padding: EdgeInsets.only(bottom: isPhone(context) ? 0 : 7),
            child: Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Instead of $before.', style: TextStyle(color: context.tones.ink2)),
                TextLink(
                  'Undo',
                  label: 'Undo: $title is $before again',
                  isAlone: true,
                  onPressed: onUndone,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, VoidCallback onPressed) =>
      AmountsHere.write(context, () => _written(context, onPressed));

  Widget _written(BuildContext context, VoidCallback onPressed) {
    final AskedFor(:rows, :newest, :title, :total, :changedTo, :proposal) = part;
    final tones = context.tones;
    // Already as text, because the builder below is called later.
    final size = (part.isOut ? total.negated : total).text;
    final when = rows.length == 1 ? newest.day.short : counted(rows.length, 'time');
    // Around what is under the pointer. A finger has none.
    final edge = isPhone(context) ? 0.0 : 10.0;
    final says = [
      '$title, $when, $size, ${newest.whoseAccount}.',
      if (changedTo != null) '${changedTo.name} instead of ${proposal!.purpose.name}.',
      ?reason,
      'Change',
    ];
    return Transform.translate(
      // So that the texts line up with the question.
      offset: Offset(-edge, 0),
      child: ListRow(
        onPressed: onPressed,
        label: says.join(' '),
        padding: EdgeInsets.symmetric(horizontal: edge, vertical: 7),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final ink2 = TextStyle(color: tones.ink2), isLarge = hasLargeText(context);
            Widget line(String text, [TextStyle? style, int most = 1]) => Text(
              text,
              maxLines: isLarge ? null : most,
              overflow: isLarge ? null : TextOverflow.ellipsis,
              style: style,
            );
            final amount = Text(size, textAlign: TextAlign.right, style: Type.name);
            final change = changedTo == null ? const _Change() : _ChangedTo(changedTo);
            final why = [if (reason case final reason?) Text(reason, style: ink2)];
            if (constraints.maxWidth < 520) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        line(title),
                        if (isLarge) line(size, Type.name),
                        line('$when, ${newest.whoseAccount}', ink2, 2),
                        ...why,
                        if (isLarge) Padding(padding: const EdgeInsets.only(top: 4), child: change),
                      ],
                    ),
                  ),
                  if (!isLarge)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        spacing: 3,
                        children: [amount, change],
                      ),
                    ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 14,
                  children: [
                    Expanded(flex: 3, child: line(title)),
                    Expanded(flex: 2, child: line(newest.whoseAccount, ink2, 2)),
                    SizedBox(width: 58, child: Text(when, style: ink2)),
                    SizedBox(width: 86, child: amount),
                    // As wide for all rows, so that the others line up.
                    SizedBox(
                      width: 100,
                      child: Align(alignment: Alignment.topRight, child: change),
                    ),
                  ],
                ),
                for (final line in why)
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 490), child: line),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Says what pressing the row does. The row is what can be pressed. There is one in every row, so it
/// leaves the colour of what to press to the button that files them all.
class _Change extends StatelessWidget {
  const _Change();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      Text('Change', style: Type.name.copyWith(color: context.tones.ink2)),
      PressSign(Glyph.down, color: context.tones.wentOut),
    ],
  );
}

/// What the person wants instead, in the place of [_Change].
class _ChangedTo extends StatelessWidget {
  const _ChangedTo(this.purpose);
  final Purpose purpose;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.tones.chosen,
      borderRadius: BorderRadius.circular(Sizes.rowRadius),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Text(purpose.name, style: type(13, weight: 600)),
    ),
  );
}
