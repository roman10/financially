import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Whose money the screen is about: everyone's, or that of one person. It is there once somebody
/// has said whose an account is.
///
/// All names are beside each other if they fit, so that one tap is enough. Otherwise they are in a
/// menu.
class WhoseSwitch extends StatelessWidget {
  const WhoseSwitch(
    this.whose, {
    required this.onChanged,
    this.most = double.infinity,
    this.among,
    this.hasSetup = false,
    this.padding = EdgeInsets.zero,
    this.isLow = false,
    this.menu,
    super.key,
  });
  final Whose whose;
  final ValueChanged<Whose> onChanged;

  /// How wide it can be with all names beside each other.
  final double most;

  /// Who there is to choose besides everyone, if that isn't everybody who has an account.
  final List<String>? among;

  /// Whether it also leads to where a person says whose the accounts are, which it has to before
  /// there is anybody to choose.
  final bool hasSetup;

  /// Around it if it is there.
  final EdgeInsets padding;

  /// Whether the names are lower on a phone, as in [Segmented.isLow].
  final bool isLow;

  /// What takes the place of the menu if the names don't fit, with who is chosen and who there is.
  final Widget Function(Whose chosen, List<String> people)? menu;

  /// Who of [people] is chosen. Somebody who owns nothing any more isn't there to choose.
  static Whose chosenIn(Whose whose, List<String> people) => switch (whose) {
    OnePerson(:final name) when !people.contains(name) => const Everyone(),
    _ => whose,
  };

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: const PeopleQuery(),
    builder: (context, all) {
      final people = among ?? all;
      void setUp() => App.of(context).places.open(const OwnersPlace());
      if (people.isEmpty) {
        return hasSetup
            // The accounts of a business belong to it, and not to people.
            ? LedgerBuilder(
                query: const IsCompanyQuery(),
                builder: (context, isCompany) => isCompany
                    ? const SizedBox.shrink()
                    : Button('See it by person', isQuiet: true, onPressed: setUp),
              )
            : const SizedBox.shrink();
      }
      final options = <Whose, String>{
        const Everyone(): 'Everyone',
        for (final name in people) OnePerson(name): name,
      };
      final chosen = chosenIn(whose, people);
      final names = LayoutBuilder(
        builder: (context, space) {
          final room = most < space.maxWidth ? most : space.maxWidth;
          return Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: Segmented.widthOf(context, options.values) <= room
                ? Semantics(
                    container: true,
                    label: 'Whose money',
                    explicitChildNodes: true,
                    child: Segmented(
                      options: options,
                      selected: chosen,
                      onChanged: onChanged,
                      isLow: isLow,
                    ),
                  )
                : menu?.call(chosen, people) ??
                      ChoiceMenu<Whose>(
                        label: 'Whose money',
                        all: 'Everyone',
                        chosen: chosen is Everyone ? null : chosen,
                        choices: [for (final name in people) (OnePerson(name), name)],
                        onChosen: (whose) => onChanged(whose ?? const Everyone()),
                      ),
          );
        },
      );
      return Padding(
        padding: padding,
        child: !hasSetup
            ? names
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 14,
                children: [
                  names,
                  TextLink(
                    'Whose accounts',
                    sign: Glyph.forward,
                    label: 'Say whose each account is',
                    onPressed: setUp,
                  ),
                ],
              ),
      );
    },
  );
}
