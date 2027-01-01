import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'owner_choices.dart';

/// Every account with the names of all people beside it, to tap whose it is. Each tap counts at
/// once, and can be taken back.
class OwnersList extends StatefulWidget {
  const OwnersList({required this.padding, super.key});
  final EdgeInsets padding;

  @override
  State<OwnersList> createState() => _OwnersListState();
}

class _OwnersListState extends State<OwnersList> {
  final _name = TextEditingController(), _focus = FocusNode();

  /// Those who were added here. The ledger only knows them once something is theirs.
  final _added = <String>[];

  void _add(List<String> known) {
    final typed = [
      for (final name in _name.text.split(','))
        if (onOneLine(name) case final name when name.isNotEmpty) name,
    ];
    final there = {for (final name in known) name.toLowerCase()};
    setState(() {
      _added.addAll([
        for (final name in typed)
          if (there.add(name.toLowerCase())) name,
      ]);
      _name.clear();
    });
    _focus.requestFocus();
  }

  void _giveTheRest(String name) => unawaited(App.of(context).ledger.change(GiveTheRest(name)));

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: const AllOwnersQuery(),
    builder: (context, accounts) {
      final owning = {for (final account in accounts) ...account.owners};
      final written = {for (final name in owning) name.toLowerCase()};
      final people = [
        ...owning,
        for (final name in _added)
          if (!written.contains(name.toLowerCase())) name,
      ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      final left = accounts.where((account) => account.owners.isEmpty).length;
      final quiet = TextStyle(color: context.tones.ink2);
      return ListView(
        key: const PageStorageKey('owners'),
        padding: widget.padding,
        children: [
          Text(
            people.isEmpty
                ? 'Who has accounts here? Add each person, and then tap what is theirs.'
                : 'Tap whose each account is. If people share one, tap all of them: each has an '
                      'equal part.',
            style: quiet,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 18),
            child: Row(
              spacing: 8,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: Input(
                      label: 'Add a person',
                      hint: people.isEmpty ? 'Name, such as Mei' : null,
                      controller: _name,
                      focusNode: _focus,
                      autofocus: people.isEmpty,
                      corrects: false,
                      onSubmitted: (_) => _add(people),
                    ),
                  ),
                ),
                Button('Add', isQuiet: people.isNotEmpty, onPressed: () => _add(people)),
              ],
            ),
          ),
          if (accounts.isEmpty) Text('No accounts yet.', style: quiet),
          for (final account in accounts) ...[const Rule(), _Account(account, people: people)],
          if (people.isNotEmpty && left > 0) ...[
            const Rule(),
            _Rest(left, people: people, onTap: _giveTheRest),
          ],
        ],
      );
    },
  );
}

/// A name with the people beside it, or below it where there is little room.
class _Beside extends StatelessWidget {
  const _Beside({required this.name, required this.people});
  final Widget name;

  /// Null if there is nobody yet.
  final Widget? people;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: LayoutBuilder(
      builder: (context, space) => space.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [name, ?people],
            )
          : Row(
              spacing: 16,
              children: [
                SizedBox(width: 260, child: name),
                if (people case final people?) Expanded(child: people),
              ],
            ),
    ),
  );
}

class _Account extends StatelessWidget {
  const _Account(this.account, {required this.people});
  final OwnedAccount account;
  final List<String> people;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: account.name,
    child: _Beside(
      name: ExcludeSemantics(child: Text(account.name, style: Type.name)),
      people: people.isEmpty
          ? null
          : OwnerChoices(
              // What was tapped for one account isn't about the next.
              key: ValueKey(account.account),
              account.account,
              owners: account.owners,
              people: people,
              query: const AllOwnersQuery(),
            ),
    ),
  );
}

/// Most accounts are often one person's, who doesn't have to tap each.
class _Rest extends StatelessWidget {
  const _Rest(this.count, {required this.people, required this.onTap});
  final int count;
  final List<String> people;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => _Beside(
    name: Text(
      count == 1 ? 'The one that is nobody’s yet' : 'All $count that are nobody’s yet',
      style: TextStyle(color: context.tones.ink2),
    ),
    people: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final name in people)
          Button('Give to $name', isQuiet: true, onPressed: () => onTap(name)),
      ],
    ),
  );
}
