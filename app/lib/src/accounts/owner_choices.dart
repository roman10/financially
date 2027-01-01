import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The names of [people], to tap whose [account] is. Each tap counts at once, and can be taken back.
///
/// A tap shows before the ledger has saved it. If it can't be saved, it goes back.
class OwnerChoices extends StatefulWidget {
  const OwnerChoices(
    this.account, {
    required this.owners,
    required this.people,
    required this.query,
    this.about,
    this.canAdd = false,
    super.key,
  });
  final String account;

  /// Whose it is, as the ledger has it, and everybody there is to choose from.
  final List<String> owners, people;

  /// What [owners] is the answer to. A tap is only forgotten once that answer has it too.
  final LedgerQuery<Object?> query;

  /// Goes before the names, and is told how many of them are chosen.
  final Widget Function(int count)? about;

  /// Whether somebody new can be typed here.
  final bool canAdd;

  @override
  State<OwnerChoices> createState() => _OwnerChoicesState();
}

/// Whether an account was said to be somebody's or not. Each tap makes another one.
class _Tap {
  _Tap({required this.isOwner});
  final bool isOwner;
}

class _OwnerChoicesState extends State<OwnerChoices> {
  /// The last tap on each name that the answer on screen may not have yet.
  final _taps = <String, _Tap>{};
  bool _isAdding = false;

  List<String> get _owners => _sorted({
    for (final name in widget.owners)
      if (_taps[name]?.isOwner ?? true) name,
    for (final MapEntry(key: name, value: tap) in _taps.entries)
      if (tap.isOwner) name,
  });

  static List<String> _sorted(Iterable<String> names) =>
      [...names]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  /// Says that the account is, or isn't, that of all in [names], as one change.
  Future<void> _say(List<String> names, {required bool isOwner}) async {
    if (names.isEmpty) return;
    final ledger = App.of(context).ledger, tap = _Tap(isOwner: isOwner);
    setState(() {
      for (final name in names) {
        _taps[name] = tap;
      }
    });
    final said = await ledger.change(SetOwner(widget.account, names.join(', '), isOwner: isOwner));
    // Why it couldn't be done was shown like after every change.
    if (said != null) await ledger.answerTo(widget.query).upToDate;
    // A later tap on the same name still counts.
    if (mounted) setState(() => _taps.removeWhere((_, last) => last == tap));
  }

  /// Several names can be typed, with commas between them. Those who are there already are only
  /// chosen, however their name is written.
  void _add(String typed) {
    setState(() => _isAdding = false);
    final known = {for (final name in widget.people) name.toLowerCase(): name};
    final names = {
      for (final part in typed.split(','))
        if (onOneLine(part) case final name when name.isNotEmpty)
          known.putIfAbsent(name.toLowerCase(), () => name),
    };
    unawaited(_say([...names], isOwner: true));
  }

  @override
  Widget build(BuildContext context) {
    final owners = _owners, people = _sorted({...widget.people, ..._taps.keys});
    void open() => setState(() => _isAdding = true);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (widget.about case final about? when people.isNotEmpty) about(owners.length),
        for (final name in people)
          if (owners.contains(name) case final isOwner)
            Choice(
              name,
              isSelected: isOwner,
              onPressed: () => unawaited(_say([name], isOwner: !isOwner)),
            ),
        if (_isAdding)
          _NewOwner(
            isFirst: people.isEmpty,
            onDone: _add,
            onCancel: () => setState(() => _isAdding = false),
          )
        else if (widget.canAdd)
          people.isEmpty
              ? TextLink('Say whose account this is', sign: Glyph.down, onPressed: open)
              : TextLink('Somebody else', label: 'Add another owner', onPressed: open),
      ],
    );
  }
}

/// Where somebody new is typed. Return adds them, and Escape doesn't.
class _NewOwner extends StatefulWidget {
  const _NewOwner({required this.isFirst, required this.onDone, required this.onCancel});

  /// Whether there is nobody else yet.
  final bool isFirst;
  final ValueChanged<String> onDone;
  final VoidCallback onCancel;

  @override
  State<_NewOwner> createState() => _NewOwnerState();
}

class _NewOwnerState extends State<_NewOwner> {
  final _name = TextEditingController(), _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => widget.onCancel())},
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Input(
              label: widget.isFirst ? 'Names' : 'Somebody else',
              hint: widget.isFirst ? 'Names, such as Adrian, Mei' : null,
              controller: _name,
              focusNode: _focus,
              corrects: false,
              onSubmitted: widget.onDone,
            ),
          ),
        ),
        Button('Add', isQuiet: true, onPressed: () => widget.onDone(_name.text)),
      ],
    ),
  );
}
