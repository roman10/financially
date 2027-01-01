import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:views/views.dart';

import '../app.dart';
import '../files/imports.dart';
import '../ledger/ledger_mark.dart';
import '../ledger/ledger_switcher.dart';
import '../ledger/ledgers.dart';
import '../ledger/sorting.dart';
import '../parts/buttons.dart';
import '../parts/menu.dart';
import '../parts/panel.dart';
import '../parts/pressable.dart';
import '../parts/sheet.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';

/// What the person says: a ledger for each of the files, or null to import none of them.
typedef _Said = Map<FilesTogether, NamedLedger>;

/// Asks [Imports.question] over the window, as soon as nothing else lies over it.
class AsksWhichLedger extends StatefulWidget {
  const AsksWhichLedger({required this.child, super.key});
  final Widget child;

  @override
  State<AsksWhichLedger> createState() => _AsksWhichLedgerState();
}

class _AsksWhichLedgerState extends State<AsksWhichLedger> {
  late final Imports _imports;
  LedgerSwitcher? _switcher;
  Sorting? _asked;
  Timer? _soon;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_switcher != null) return;
    final switcher = App.of(context).switcher;
    if (switcher == null) return;
    _imports = Imports.of(context)..addListener(_onChange);
    _switcher = switcher..addListener(_onChange);
    _onChange();
  }

  /// A little later, because one sheet can lead to the next.
  void _onChange() {
    _soon?.cancel();
    _soon = Timer(Duration.zero, _ask);
  }

  Future<void> _ask() async {
    if (!mounted) return;
    final sorting = _imports.question;
    if (sorting == null || sorting == _asked || _switcher!.isSheetOpen) return;
    _asked = sorting;
    final said = await _switcher!.whileSheet(
      showSheet<_Said>(
        Navigator.of(context),
        (_) => sorting.owner != null
            ? _Elsewhere(sorting)
            : sorting.files.length == 1
            ? _New(sorting)
            : _Several(sorting),
        // Reading them again could take long.
        closesBeside: false,
      ),
    );
    _imports.sortInto(said);
  }

  @override
  void dispose() {
    _soon?.cancel();
    if (_switcher case final switcher?) {
      switcher.removeListener(_onChange);
      _imports.removeListener(_onChange);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Escape closes it too.
class _Question extends StatelessWidget {
  const _Question(
    this.sorting, {
    required this.title,
    required this.text,
    required this.actions,
    this.children = const [],
    this.width = 460,
  });
  final Sorting sorting;
  final String title, text;
  final List<Widget> actions, children;
  final double width;

  @override
  Widget build(BuildContext context) {
    final unseen = [for (final ledger in sorting.unseen) ledger.title];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Sheet(
          title: title,
          width: width,
          text: [
            text,
            if (unseen.isNotEmpty)
              '${listed(unseen)} can’t be opened now, so ${unseen.length == 1 ? 'its' : 'their'} '
                  'accounts aren’t known.',
          ].join(' '),
          actions: actions,
          children: children,
        ),
      ),
    );
  }
}

/// All of it belongs to one other ledger.
class _Elsewhere extends StatelessWidget {
  const _Elsewhere(this.sorting);
  final Sorting sorting;

  @override
  Widget build(BuildContext context) {
    final owner = sorting.owner!, current = sorting.current;
    void add(NamedLedger ledger) =>
        Navigator.of(context)
            .pop<_Said>({for (final FilesFor(:files) in sorting.files) files: ledger});
    final titles = {for (final of in sorting.files) of.files.title}.toList();
    return _Question(
      sorting,
      title: 'This looks like ${owner.title}’s',
      text:
          '${listedUpTo(3, titles)} ${titles.length == 1 ? 'is' : 'are'} already in '
          '${owner.title}. You’re in ${current.title}.',
      actions: [
        const CancelButton(label: 'Don’t add it'),
        Button('Add to ${current.title} anyway', isQuiet: true, onPressed: () => add(current)),
        Button('Add to ${owner.title}', autofocus: true, onPressed: () => add(owner)),
      ],
    );
  }
}

/// One account that no ledger has, or that several can have. One click answers it.
class _New extends StatelessWidget {
  const _New(this.sorting);
  final Sorting sorting;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, files = sorting.files.single.files;
    return _Question(
      sorting,
      title: files.beancount == null
          ? 'Which ledger is this account for?'
          : 'Which ledger is this file for?',
      text: files.hasNumber
          ? 'You’ll be asked only once. Its next files go to the same place.'
          : files.beancount == null
          ? 'Its files don’t give a number, so they don’t say whose it is.'
          : 'It isn’t in any of them yet.',
      actions: const [CancelButton()],
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: tones.sunk,
            borderRadius: BorderRadius.circular(Sizes.buttonRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: _About(files),
          ),
        ),
        const SizedBox(height: 14),
        for (final ledger in sorting.ledgers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Pick(
              ledger,
              isOpen: ledger.id == sorting.current.id,
              onPressed: () => Navigator.of(context).pop<_Said>({files: ledger}),
            ),
          ),
      ],
    );
  }
}

/// The account, and its files.
class _About extends StatelessWidget {
  const _About(this.files, {this.note});
  final FilesTogether files;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final names = [for (final name in files.names) name.split('/').last];
    final about = [
      ?note,
      if (names.length > 1)
        counted(names.length, 'file')
      else if (files.beancount == null)
        names.single,
    ].join(', ');
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(files.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.strong),
          if (about.isNotEmpty)
            Text(
              about,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Type.small.copyWith(color: context.tones.ink2),
            ),
        ],
      ),
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick(this.ledger, {required this.isOpen, required this.onPressed});
  final NamedLedger ledger;
  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Pressable(
      onPressed: onPressed,
      label: 'Add to ${ledger.title}${isOpen ? ', which is open' : ''}',
      radius: Sizes.buttonRadius,
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: state.isHovered ? tones.sunk : null,
          border: Border.all(color: tones.line2),
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(
            spacing: 11,
            children: [
              LedgerMark(ledger, size: 26),
              Expanded(
                child: Text(
                  ledger.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.strong,
                ),
              ),
              if (isOpen) Text('Open now', style: TextStyle(color: tones.ink2)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Files of several accounts, sorted as far as that is known.
class _Several extends StatefulWidget {
  const _Several(this.sorting);
  final Sorting sorting;

  @override
  State<_Several> createState() => _SeveralState();
}

class _SeveralState extends State<_Several> {
  late final Map<FilesTogether, NamedLedger?> _into = {
    for (final FilesFor(:files, :ledger) in widget.sorting.files) files: ledger,
  };
  late final _unknown = [
    for (final FilesFor(:files, :ledger) in widget.sorting.files)
      if (ledger == null) files,
  ];

  void _add() =>
      Navigator.of(context)
          .pop<_Said>({for (final MapEntry(:key, :value) in _into.entries) key: value!});

  @override
  Widget build(BuildContext context) {
    final Sorting(:files, :ledgers, :count) = widget.sorting;
    final isReady = _into.values.every((ledger) => ledger != null);
    final all = {for (final files in _unknown) _into[files]?.id};
    return _Question(
      widget.sorting,
      title: '${counted(count, 'file')} for your ledgers',
      text: switch (_unknown.length) {
        0 => 'Sorted by the accounts in them. Change any that are wrong.',
        1 => 'Sorted by the accounts in them. Say where the new one goes.',
        _ => 'Sorted by the accounts in them. Say where the new ones go.',
      },
      width: 600,
      actions: [
        const CancelButton(),
        Button('Add all', autofocus: _unknown.isEmpty, onPressed: isReady ? _add : null),
      ],
      children: [
        if (_unknown.length > 1) ...[
          _row(
            Text(
              _unknown.length == 2 ? 'Both new ones' : 'All ${_unknown.length} new ones',
              style: Type.strong,
            ),
            _Choice(
              'All new ones',
              ledgers,
              chosen: all.length == 1 ? all.single : null,
              onChosen: (ledger) => setState(() {
                for (final files in _unknown) {
                  _into[files] = ledger;
                }
              }),
            ),
          ),
          const Rule(),
        ],
        for (final (i, FilesFor(files: its, :ledger, :isKnown)) in files.indexed) ...[
          if (i > 0) const Rule(),
          _row(
            _About(its, note: isKnown ? 'Already in ${ledger!.title}' : 'New'),
            _Choice(
              its.title,
              ledgers,
              chosen: _into[its]?.id,
              onChosen: (ledger) => setState(() => _into[its] = ledger),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(Widget about, Widget choice) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      spacing: 14,
      children: [
        Expanded(child: about),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: choice),
      ],
    ),
  );
}

/// One of a few ledgers as buttons, or one of many from a menu.
class _Choice extends StatelessWidget {
  const _Choice(this.of, this.ledgers, {required this.chosen, required this.onChosen});

  /// What it is chosen for.
  final String of;
  final List<NamedLedger> ledgers;
  final String? chosen;
  final ValueChanged<NamedLedger> onChosen;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    if (ledgers.length > 4) {
      return ChoiceMenu<String>(
        label: 'Ledger for $of',
        all: 'Choose a ledger',
        chosen: chosen,
        choices: [for (final ledger in ledgers) (ledger.id, ledger.title)],
        onChosen: (id) {
          final ledger = ledgers.where((ledger) => ledger.id == id).firstOrNull;
          if (ledger != null) onChosen(ledger);
        },
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        for (final ledger in ledgers)
          Pressable(
            onPressed: () => onChosen(ledger),
            isSelected: ledger.id == chosen,
            label: '${ledger.title}, for $of',
            radius: Sizes.buttonRadius,
            builder: (context, state) {
              final isChosen = ledger.id == chosen;
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: isChosen
                      ? tones.ink
                      : state.isHovered
                      ? tones.sunk
                      : null,
                  border: Border.all(color: isChosen ? tones.ink : tones.line2),
                  borderRadius: BorderRadius.circular(Sizes.buttonRadius),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  child: Text(
                    ledger.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Type.label.copyWith(color: isChosen ? tones.onInk : null),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
