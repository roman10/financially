import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../devices/devices_screen.dart' show lastSyncInWords;
import '../ledger/ledger_mark.dart';
import '../ledger/ledgers.dart';
import '../screen.dart';
import 'page_button.dart';
import 'phone_ledgers.dart';
import 'phone_sheet.dart';
import 'sync_line.dart';

/// Which ledger this is, over a page of one that isn't here yet, with the others in a sheet. Nothing
/// is shown if there is only one. The main pages have a [PageButton] instead.
class LedgerSwitch extends StatelessWidget {
  const LedgerSwitch({super.key});

  Future<void> _choose(BuildContext context) async {
    final App(:phones, :toasts) = App.of(context);
    final chosen = await chooseLedger(
      context,
      title: 'Your ledgers',
      selected: phones!.current!.id,
      saysSync: true,
    );
    if (chosen == null) return;
    try {
      await phones.switchTo(chosen.id);
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phones = App.of(context).phones;
    if (phones == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: phones,
      builder: (context, _) {
        final current = phones.current;
        if (!phones.isMany || current == null) return const SizedBox.shrink();
        return LedgerPill(
          current,
          label: 'Ledger: ${current.title}. Switch ledger',
          onPressed: () => unawaited(_choose(context)),
        );
      },
    );
  }
}

/// A ledger, and that another one can be chosen.
class LedgerPill extends StatelessWidget {
  const LedgerPill(this.ledger, {required this.label, required this.onPressed, super.key});
  final NamedLedger ledger;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    label: label,
    radius: 99,
    builder: (context, _) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 9,
        children: [
          LedgerMark(ledger, size: 26),
          Flexible(
            child: Text(
              ledger.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textWidthBasis: TextWidthBasis.longestLine,
              style: Type.heading,
            ),
          ),
          GlyphIcon(Glyph.down, size: 16, color: context.tones.ink2),
        ],
      ),
    ),
  );
}

/// Asks for one of the phone's ledgers. Null if the person changed their mind. See [LedgerChoices] for
/// [saysSync].
Future<NamedLedger?> chooseLedger(
  BuildContext context, {
  required String title,
  required String selected,
  bool saysSync = false,
}) {
  final App(:phones, :today) = App.of(context);
  return showPhoneSheet(
    context,
    (context) => SheetList(
      title: title,
      children: [LedgerChoices(phones!, today: today, selected: selected, saysSync: saysSync)],
    ),
  );
}

/// The ledgers of the phone in a sheet, which closes with the one that is pressed. With [saysSync] it
/// says when each last synced, and how to get another.
class LedgerChoices extends StatelessWidget {
  const LedgerChoices(
    this.phones, {
    required this.today,
    required this.selected,
    this.saysSync = false,
    super.key,
  });
  final PhoneLedgers phones;
  final Day today;
  final String selected;
  final bool saysSync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: phones,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final ledger in phones.ledgers)
          if (phones.stateOf(ledger) case (:final lastSync, :final hasTrouble, :final isOwn))
            LedgerChoice(
              ledger,
              onPressed: () => Navigator.of(context).pop(ledger),
              isSelected: ledger.id == selected,
              said: !saysSync
                  ? null
                  : hasTrouble
                  ? 'Not syncing'
                  : isOwn
                  ? onlyHere
                  : lastSyncInWords(lastSync, today),
              hasTrouble: hasTrouble,
            ),
        if (saysSync)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
            child: Text(
              'To add a ledger, make it on your computer. Then choose it for this phone in Devices.',
              style: TextStyle(color: context.tones.ink2),
            ),
          ),
      ],
    ),
  );
}

/// One of the ledgers to choose from.
class LedgerChoice extends StatelessWidget {
  const LedgerChoice(
    this.ledger, {
    required this.onPressed,
    this.isSelected = false,
    this.said,
    this.hasTrouble = false,
    super.key,
  });
  final NamedLedger ledger;
  final VoidCallback onPressed;
  final bool isSelected;

  /// Below its name. Can be about trouble.
  final String? said;
  final bool hasTrouble;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return SheetChoice(
      onPressed: onPressed,
      isSelected: isSelected,
      label: [ledger.title, ?said].join(', '),
      child: Row(
        spacing: 14,
        children: [
          LedgerMark(ledger, size: 38),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The top of a page has no room for all of a long name, so it is here.
                Text(ledger.title, style: Type.heading),
                if (said case final said?)
                  Text(
                    said,
                    style: Type.small.copyWith(color: hasTrouble ? tones.gap : tones.ink2),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
