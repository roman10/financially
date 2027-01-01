import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../accounts/whose_switch.dart';
import '../ledger/ledger_mark.dart';
import '../ledger/ledgers.dart';
import '../screen.dart';
import 'ledger_choice.dart';
import 'phone_sheet.dart';
import 'phone_sync.dart';
import 'sync_line.dart';
import 'whose_choice.dart';

/// What a main page is about, at the end of its top: whose money, and which ledger if there are
/// several. Its sheet has the others, and the way to the Sync page. With nothing to choose, it leads
/// there at once.
class PageButton extends StatelessWidget {
  const PageButton(this.whose, {required this.onChanged, super.key});
  final Whose whose;
  final ValueChanged<Whose> onChanged;

  /// How wide and high it is, and what is seen of that.
  static const size = 44.0, _seen = 32.0, edge = (size - _seen) / 2;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: const PeopleQuery(),
    waiting: const SizedBox.square(dimension: size),
    builder: (context, people) {
      final App(:sync, :phones) = App.of(context);
      return ListenableBuilder(
        listenable: Listenable.merge([sync, phones]),
        builder: (context, _) {
          final ledger = (phones?.isMany ?? false) ? phones!.current : null;
          if (ledger == null && people.isEmpty && sync == null) return const SizedBox.shrink();
          return _button(context, people, ledger);
        },
      );
    },
  );

  Widget _button(BuildContext context, List<String> people, NamedLedger? ledger) {
    final App(:sync, :places) = App.of(context);
    final chosen = WhoseSwitch.chosenIn(whose, people), tones = context.tones;
    final hasChoice = people.isNotEmpty || ledger != null;
    final initials = switch (chosen) {
      OnePerson(:final name) => initialsOf(name, among: people),
      Everyone() => null,
    };
    return Pressable(
      onPressed: hasChoice
          ? () => unawaited(_choose(context, chosen, people))
          : () => places.open(const DevicesPlace()),
      label: [
        if (people.isNotEmpty) 'Whose money: ${chosen.word}',
        if (ledger != null) 'Ledger: ${ledger.title}',
        if (sync != null) syncInWords(sync, App.of(context).today),
        hasChoice ? 'Switch, or see more about syncing' : 'More about syncing',
      ].join('. '),
      radius: 99,
      builder: (context, _) => SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (ledger != null && initials != null)
              // Aside, so that its letter isn't covered.
              Positioned(left: 4, top: 4, child: LedgerMark(ledger, size: 27))
            else if (ledger != null)
              LedgerMark(ledger, size: _seen)
            else if (initials != null)
              PersonMark(initials, size: _seen)
            else
              QuietMark(people.isEmpty ? Glyph.phone : Glyph.people, size: _seen),
            if (ledger != null && initials != null)
              Positioned(
                right: 3,
                bottom: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: tones.paper, shape: BoxShape.circle),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: PersonMark(initials, size: 18, isQuiet: true),
                  ),
                ),
              ),
            if (sync?.trouble != null)
              Positioned(
                right: 3,
                top: 3,
                child: Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    color: tones.gap,
                    shape: BoxShape.circle,
                    border: Border.all(color: tones.paper, width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _choose(BuildContext context, Whose shown, List<String> people) async {
    final App(:phones, :places, :sync, :toasts, :today) = App.of(context);
    final ledger = (phones?.isMany ?? false) ? phones!.current : null;
    final chosen = await showPhoneSheet<Object>(
      context,
      (context) => SheetList(
        title: ledger == null ? 'Whose money' : 'Your ledgers',
        children: [
          if (ledger != null)
            LedgerChoices(phones!, today: today, selected: ledger.id, saysSync: true),
          if (people.isNotEmpty) ...[
            if (ledger != null) const SheetHeading('Whose money'),
            ...whoseChoices(context, shown, people),
          ],
          if (sync != null) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Rule(),
            ),
            _SyncRow(sync, today: today),
          ],
        ],
      ),
    );
    switch (chosen) {
      case final Whose chosen when chosen != whose:
        onChanged(chosen);
      case final Place place:
        places.open(place);
      case NamedLedger(:final id):
        try {
          await phones!.switchTo(id);
        } on LedgerTrouble catch (trouble) {
          toasts.trouble(trouble);
        }
    }
  }
}

/// How syncing goes, and in the sheet the way to all about it.
class _SyncRow extends StatelessWidget {
  const _SyncRow(this.sync, {required this.today});
  final PhoneSync sync;
  final Day today;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final tones = context.tones, said = syncInWords(sync, today), safety = Safety.watch(context);
      // The Sync page only has the lock if the phone has something to open it with.
      final more = safety.locks || safety.canLock
          ? 'Your computer, prices and app lock'
          : 'Your computer and prices';
      return Pressable(
        onPressed: () => Navigator.of(context).pop(const DevicesPlace()),
        label: '$said. $more',
        radius: 12,
        builder: (context, state) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            spacing: 14,
            children: [
              const QuietMark(Glyph.phone, size: 34),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      said,
                      style: Type.heading.copyWith(color: sync.trouble == null ? null : tones.gap),
                    ),
                    Text(more, style: Type.small.copyWith(color: tones.ink2)),
                  ],
                ),
              ),
              PressSign.ofRow(context, state),
            ],
          ),
        ),
      );
    },
  );
}

/// The [initials] of somebody. It is [isQuiet] on the mark of a ledger, which has the colour itself.
class PersonMark extends StatelessWidget {
  const PersonMark(this.initials, {required this.size, this.isQuiet = false, super.key});
  final String initials;
  final double size;
  final bool isQuiet;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isQuiet ? tones.chosen : tones.lead,
          shape: BoxShape.circle,
        ),
        child: Text(
          initials,
          textScaler: TextScaler.noScaling,
          style: type(
            size * (initials.characters.length > 1 ? 0.42 : 0.52),
            weight: 680,
            height: 1,
            color: isQuiet ? tones.ink : tones.onLead,
          ),
        ),
      ),
    );
  }
}

/// A sign where a [PersonMark] can be too.
class QuietMark extends StatelessWidget {
  const QuietMark(this.glyph, {required this.size, super.key});
  final Glyph glyph;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tones.chosen, shape: BoxShape.circle),
      child: GlyphIcon(glyph, size: size * 0.56, color: tones.ink2),
    );
  }
}

/// The first letter of a name. With another one [among] them that starts with the same, also the
/// first letter that tells it from those.
String initialsOf(String name, {required List<String> among}) {
  List<String> lettersOf(String name) => [...name.trim().toUpperCase().characters];
  final letters = lettersOf(name);
  if (letters.isEmpty) return '·';
  final others = [
    for (final other in among)
      if (other != name)
        if (lettersOf(other) case final all when all.firstOrNull == letters.first) all,
  ];
  if (others.isEmpty || letters.length == 1) return letters.first;
  for (var i = 1; i < letters.length; i++) {
    if (letters[i] != ' ' && others.every((other) => other.elementAtOrNull(i) != letters[i])) {
      return letters.first + letters[i];
    }
  }
  return letters.first + letters[1];
}
