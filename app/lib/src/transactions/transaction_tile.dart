import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../screen.dart';
import 'suggested.dart';

/// Whether the person needs text so large that things don't fit beside each other.
bool _hasLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 16;

/// A transaction in two lines, where there is no room for columns. What is suggested can be taken: on
/// the Mac with a click on it or ⌘ Return, and on a phone with the tick beside it.
class TransactionTile extends StatelessWidget {
  const TransactionTile(
    this.row, {
    required this.onPressed,
    this.day,
    this.within,
    required this.isAccepted,
    required this.onAccepted,
    this.keepsTickRoom = false,
    super.key,
  });
  final TransactionRow row;
  final VoidCallback onPressed;

  /// The day it was on. Null if that is above it.
  final String? day;

  /// The name of the account that all around it are in, so that it needn't say it again.
  final String? within;

  /// Whether the person took what is suggested, which the ledger may not know yet.
  final bool isAccepted;

  /// Takes what is suggested. Says whether that was with the pointer or a finger, which can come down
  /// again right after.
  final void Function({required bool isTap}) onAccepted;

  /// Whether the room of the tick stays free without one, so that all amounts of a list end in one
  /// column. With large text they are below the name.
  final bool keepsTickRoom;

  /// How wide the tick is, with what is around it.
  static const _tickRoom = 48.0;

  @override
  Widget build(BuildContext context) {
    final TransactionRow(:title, :amount, :cameIn, :suggestion) = row;
    final purpose = isAccepted ? suggestion!.name : row.purpose;
    final isUnsorted = row.isUnsorted && !isAccepted;
    final canAccept = suggestion != null && !isAccepted;
    final account = row.account == within ? '' : row.account;
    final tones = context.tones, quiet = Type.small.copyWith(color: tones.ink3);
    final isLarge = _hasLargeText(context), name = title.isEmpty ? 'No name' : title;
    final money = Text(amount, style: Type.name.copyWith(color: cameIn ? tones.cameIn : null));
    final hasTick = canAccept && isPhone(context);
    Widget suggested(PressState state) {
      final category = suggestion!.name;
      return hasTick
          ? Suggested(category)
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onAccepted(isTap: true),
              child: Suggested(category, isReady: state.isHovered || state.isFocused),
            );
    }

    Widget about(PressState state) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, maxLines: isLarge ? 3 : 1, overflow: TextOverflow.ellipsis, style: Type.name),
        if (!canAccept)
          Text.rich(
            TextSpan(
              children: [
                if (day != null) TextSpan(text: '$day · '),
                TextSpan(
                  text: purpose,
                  style: isUnsorted ? type(12, weight: 600, color: tones.ink) : null,
                ),
                if (account.isNotEmpty) TextSpan(text: ' · $account'),
              ],
            ),
            maxLines: isLarge ? 3 : 1,
            overflow: TextOverflow.ellipsis,
            style: quiet,
          )
        else if (isLarge) ...[
          if (day case final day?) Text(day, style: quiet),
          suggested(state),
          if (account.isNotEmpty) Text(account, style: quiet),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              spacing: 6,
              children: [
                if (day case final day?) Text(day, style: quiet),
                if (day != null || account.isEmpty)
                  Flexible(child: suggested(state))
                else
                  // Mostly short, and then the account gets what is left.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.35),
                    child: suggested(state),
                  ),
                if (account.isNotEmpty)
                  Flexible(
                    child: Text(
                      account,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                  ),
              ],
            ),
          ),
        if (isLarge) money,
      ],
    );
    return CallbackShortcuts(
      bindings: {
        if (canAccept)
          for (final key in const [LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter])
            CommandKey.and(key, includeRepeats: false): () => onAccepted(isTap: false),
      },
      child: Row(
        children: [
          Expanded(
            child: ListRow.built(
              onPressed: onPressed,
              label: [
                if (title.isNotEmpty) title,
                ?day,
                purpose,
                if (canAccept) 'suggested ${suggestion.name}',
                if (account.isNotEmpty) account,
                amount,
              ].join(', '),
              // The tick has a name of its own.
              action: canAccept && !hasTick
                  ? ('File under ${suggestion.name}', () => onAccepted(isTap: false))
                  : null,
              padding: EdgeInsets.fromLTRB(
                11,
                10,
                hasTick
                    ? 4
                    : keepsTickRoom && !isLarge
                    ? 4 + _tickRoom
                    : 11,
                10,
              ),
              builder: (state) => isLarge
                  ? about(state)
                  : Row(
                      spacing: 12,
                      children: [
                        Expanded(child: about(state)),
                        money,
                      ],
                    ),
            ),
          ),
          if (hasTick)
            Pressable(
              onPressed: () => onAccepted(isTap: true),
              label: 'File $name under ${suggestion.name}',
              radius: 24,
              builder: (context, _) => Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: tones.line2),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: GlyphIcon(Glyph.tick, color: tones.lead, stroke: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
