import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../accounts/whose_switch.dart';
import '../screen.dart';
import 'page_button.dart';
import 'phone_sheet.dart';

/// Whose money a page is about, for the [WhoseNames] in it. [PhonePage] gives it to what is in a page
/// that another one led to. The main pages have a button for that in their top.
class PageWhose extends InheritedWidget {
  const PageWhose(this.whose, {required this.onChanged, required super.child, super.key});
  final Whose whose;
  final ValueChanged<Whose> onChanged;

  @override
  bool updateShouldNotify(PageWhose old) => old.whose != whose || old.onChanged != onChanged;
}

/// The names of everyone whose money the page can be about, beside each other so that one tap is
/// enough. They aren't there on a main page, whose top has a button for that.
class WhoseNames extends StatelessWidget {
  const WhoseNames({
    this.padding = const EdgeInsets.only(bottom: gap),
    this.without = 0,
    super.key,
  });

  /// Between the names and what is under them.
  static const gap = 10.0;

  final EdgeInsets padding;

  /// How much room there is instead if there are no names.
  final double without;

  @override
  Widget build(BuildContext context) {
    final page = context.dependOnInheritedWidgetOfExactType<PageWhose>();
    final empty = SizedBox(height: without);
    if (page == null) return empty;
    return LedgerBuilder(
      query: const PeopleQuery(),
      waiting: empty,
      builder: (context, people) => people.isEmpty
          ? empty
          : WhoseSwitch(
              page.whose,
              onChanged: page.onChanged,
              padding: padding,
              isLow: true,
              menu: (chosen, people) =>
                  WhoseButton(chosen, among: people, onChanged: page.onChanged),
            ),
    );
  }
}

/// Whose money it is, and that it can be somebody else's. All names are in a sheet.
class WhoseButton extends StatelessWidget {
  const WhoseButton(this.whose, {required this.among, required this.onChanged, super.key});
  final Whose whose;
  final List<String> among;
  final ValueChanged<Whose> onChanged;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final name = whose.word;
    final isOne = whose is OnePerson, ink = isOne ? tones.lead : tones.ink2;
    return Pressable(
      onPressed: () => unawaited(_choose(context)),
      label: 'Whose money: $name. Switch person',
      radius: 99,
      builder: (context, _) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // As behind the chosen page in the dock.
                  color: isOne ? tones.lead.withValues(alpha: 0.12) : null,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Padding(
                  padding: isOne ? const EdgeInsets.fromLTRB(14, 6, 10, 6) : EdgeInsets.zero,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textWidthBasis: TextWidthBasis.longestLine,
                          style: Type.heading.copyWith(color: ink),
                        ),
                      ),
                      // Without a colour behind it, the arrow itself ends where the page does.
                      Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: isOne ? 1 : 0.8,
                        heightFactor: 1,
                        child: GlyphIcon(Glyph.down, size: 16, color: ink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _choose(BuildContext context) async {
    final places = App.of(context).places;
    final chosen = await showPhoneSheet<Object>(
      context,
      (context) => SheetList(title: 'Whose money', children: whoseChoices(context, whose, among)),
    );
    switch (chosen) {
      case final Whose chosen when chosen != whose:
        onChanged(chosen);
      case final Place place:
        places.open(place);
    }
  }
}

/// Everyone and each of the [people], and the way to say whose each account is. A sheet that has them
/// closes with a [Whose] or a [Place].
List<Widget> whoseChoices(BuildContext context, Whose whose, List<String> people) => [
  for (final one in [const Everyone(), for (final name in people) OnePerson(name)])
    SheetChoice(
      label: one.word,
      isSelected: one == whose,
      onPressed: () => Navigator.of(context).pop(one),
      child: Row(
        spacing: 14,
        children: [
          switch (one) {
            Everyone() => const QuietMark(Glyph.people, size: 34),
            OnePerson(:final name) => PersonMark(initialsOf(name, among: people), size: 34),
          },
          Expanded(child: Text(one.word, style: Type.heading)),
        ],
      ),
    ),
  Padding(
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextLink(
        'Say whose each account is',
        sign: Glyph.forward,
        isAlone: true,
        onPressed: () => Navigator.of(context).pop(const OwnersPlace()),
      ),
    ),
  ),
];

extension WhoseWord on Whose {
  String get word => switch (this) {
    OnePerson(:final name) => name,
    Everyone() => 'Everyone',
  };
}
