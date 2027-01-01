import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../parts/this_device.dart';
import '../devices/phone_ledgers.dart';
import '../devices/sharing.dart';
import '../ledger/ledger_mark.dart';
import '../ledger/ledger_switcher.dart';
import '../ledger/ledgers.dart';
import '../parts/buttons.dart';
import '../parts/fields.dart';
import '../parts/glyph.dart';
import '../parts/pressable.dart';
import '../parts/segmented.dart';
import '../parts/sheet.dart';
import '../safety/allow.dart';
import '../theme/sizes.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'save_key.dart';
import 'toasts.dart';

/// Opens [ledger]. While files are being imported it asks first, because that has to be done before.
void goToLedger(BuildContext context, LedgerSwitcher switcher, NamedLedger ledger) {
  if (!switcher.isImporting || ledger.id == switcher.current.id) return switcher.open(ledger);
  unawaited(_show(Navigator.of(context), switcher, (_) => _Wait(switcher, ledger)));
}

/// Asks what a new ledger is called, makes it and opens it.
void showNewLedger(BuildContext context, LedgerSwitcher switcher) =>
    unawaited(_show(Navigator.of(context), switcher, (_) => _New(switcher)));

/// All ledgers, to name or remove them.
void showLedgers(BuildContext context, LedgerSwitcher switcher) =>
    unawaited(_manage(Navigator.of(context), switcher));

Future<void> _manage(NavigatorState navigator, LedgerSwitcher switcher) async {
  final toRemove = await _show<NamedLedger>(navigator, switcher, (_) => _Manage(switcher));
  if (toRemove == null || !navigator.mounted) return;
  final isRemoved = await _show<bool>(navigator, switcher, (_) => _Remove(switcher, toRemove));
  // Back to where it came from, unless it is done.
  if (isRemoved != true && navigator.mounted) await _manage(navigator, switcher);
}

Future<T?> _show<T>(NavigatorState navigator, LedgerSwitcher switcher, WidgetBuilder builder) =>
    switcher.whileSheet(showSheet<T>(navigator, builder));

/// Does what the sheet is for, or says why it can't be done.
mixin _Tries<W extends StatefulWidget> on State<W> {
  String? trouble;
  bool isBusy = false;

  Future<void> attempt(Future<void> Function() body, {Object? result, bool closes = true}) async {
    if (isBusy) return;
    setState(() {
      isBusy = true;
      trouble = null;
    });
    String? why;
    try {
      await body();
    } catch (e, stack) {
      final trouble = LedgerTrouble.from(e, stack);
      logDetails(trouble);
      why = trouble.message;
    }
    if (!mounted) return;
    if (why == null && closes) return Navigator.of(context).pop(result);
    setState(() {
      isBusy = false;
      trouble = why;
    });
  }
}

class _Wait extends StatelessWidget {
  const _Wait(this.switcher, this.ledger);
  final LedgerSwitcher switcher;
  final NamedLedger ledger;

  @override
  Widget build(BuildContext context) => Sheet(
    title: '${switcher.current.title} is still importing',
    text: '${ledger.title} can open as soon as that’s done.',
    actions: [
      const CancelButton(label: 'Stay here'),
      Button(
        'Switch when it’s done',
        autofocus: true,
        onPressed: () {
          Navigator.of(context).pop();
          // At once if it is done by now.
          switcher.open(ledger);
        },
      ),
    ],
  );
}

class _New extends StatefulWidget {
  const _New(this.switcher);
  final LedgerSwitcher switcher;

  @override
  State<_New> createState() => _NewState();
}

class _NewState extends State<_New> with _Tries {
  final _name = TextEditingController();

  /// With two of them, each needs a name.
  late final _others = {
    for (final ledger in widget.switcher.ledgers)
      if (ledger.name.isEmpty) ledger.id: TextEditingController(),
  };
  var _kind = LedgerKind.company;

  /// None is chosen beforehand, because whoever has the phone can read the ledger.
  List<PairedDevice> _phones = const [];
  final _chosen = <String>{};

  Iterable<TextEditingController> get _all => [_name, ..._others.values];
  bool get _isReady => !isBusy && _all.every((typed) => typed.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    for (final typed in _all) {
      typed.addListener(() => setState(() {}));
    }
    unawaited(_findPhones());
  }

  Future<void> _findPhones() async {
    final phones = await widget.switcher.phones();
    if (mounted && phones.isNotEmpty) setState(() => _phones = phones);
  }

  @override
  void dispose() {
    for (final typed in _all) {
      typed.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    if (!_isReady) return;
    if (_chosen.isNotEmpty &&
        !await mayGiveAway(
          context,
          reason: 'put a ledger on a phone',
          risk: 'Whoever has the phone can read what is in the ledger.',
          action: 'Put it there',
        )) {
      return;
    }
    if (!mounted || !_isReady) return;
    unawaited(
      attempt(
        () => widget.switcher.create(
          _name.text,
          _kind,
          also: {for (final MapEntry(:key, :value) in _others.entries) key: value.text},
          phones: {..._chosen},
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Sheet(
    title: 'New ledger',
    text: 'Its accounts, categories and files are kept apart from your other ledgers.',
    trouble: trouble,
    actions: [
      const CancelButton(),
      Button('Create', hint: 'return', onPressed: _isReady ? () => unawaited(_create()) : null),
    ],
    children: [
      _Field(
        'Name',
        hint: 'Such as Northwind Studio',
        controller: _name,
        autofocus: true,
        onDone: () => unawaited(_create()),
      ),
      const SizedBox(height: 14),
      Row(
        spacing: 10,
        children: [
          for (final (kind, what) in [
            (LedgerKind.household, 'You, or your family'),
            (LedgerKind.company, 'A business of yours'),
          ])
            Expanded(
              child: _Kind(
                kind,
                what,
                name: _name.text,
                isChosen: kind == _kind,
                onChosen: () => setState(() => _kind = kind),
              ),
            ),
        ],
      ),
      for (final typed in _others.values) ...[
        const SizedBox(height: 18),
        _Field(
          'And what is the ledger you have now called?',
          hint: 'Such as Family',
          controller: typed,
          onDone: () => unawaited(_create()),
        ),
      ],
      if (_phones.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text('Also put it on', style: Type.label),
        const SizedBox(height: 2),
        Text(
          'Whoever has the phone can read it. It goes there once there is something in it.',
          style: Type.small.copyWith(color: context.tones.ink2),
        ),
        for (final phone in _phones)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Tick(
              phone.name,
              leading: GlyphIcon(Glyph.phone, color: context.tones.ink2),
              isOn: _chosen.contains(phone.id),
              onPressed: () => setState(() {
                if (!_chosen.remove(phone.id)) _chosen.add(phone.id);
              }),
            ),
          ),
      ],
    ],
  );
}

class _Field extends StatelessWidget {
  const _Field(
    this.label, {
    required this.controller,
    required this.onDone,
    this.hint,
    this.autofocus = false,
  });
  final String label;
  final String? hint;
  final TextEditingController controller;
  final bool autofocus;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 5,
    children: [
      ExcludeSemantics(child: Text(label, style: Type.label)),
      Input(
        label: label,
        hint: hint ?? '',
        controller: controller,
        autofocus: autofocus,
        corrects: false,
        onSubmitted: (_) => onDone(),
      ),
    ],
  );
}

class _Kind extends StatelessWidget {
  const _Kind(
    this.kind,
    this.what, {
    required this.name,
    required this.isChosen,
    required this.onChosen,
  });
  final LedgerKind kind;
  final String what, name;
  final bool isChosen;
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Pressable(
      onPressed: onChosen,
      isSelected: isChosen,
      label: '${kind.title}. $what',
      radius: Sizes.buttonRadius,
      builder: (context, state) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: state.isHovered && !isChosen ? tones.sunk : null,
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        // In front, so that a thicker line moves nothing.
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: isChosen ? tones.lead : tones.line2, width: isChosen ? 2 : 1),
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: Row(
          spacing: 10,
          children: [
            LedgerMark.of(name, kind, size: 26),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kind.title, style: Type.strong),
                  Text(what, style: Type.small.copyWith(color: tones.ink2)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Manage extends StatefulWidget {
  const _Manage(this.switcher);
  final LedgerSwitcher switcher;

  @override
  State<_Manage> createState() => _ManageState();
}

class _ManageState extends State<_Manage> with _Tries {
  final _names = <String, TextEditingController>{};
  final _kinds = <String, LedgerKind>{};

  TextEditingController _nameOf(NamedLedger ledger) =>
      _names[ledger.id] ??= TextEditingController(text: ledger.name)
        ..addListener(() => setState(() {}));
  LedgerKind _kindOf(NamedLedger ledger) => _kinds[ledger.id] ?? ledger.kind;

  @override
  void dispose() {
    for (final typed in _names.values) {
      typed.dispose();
    }
    super.dispose();
  }

  /// Only what is different, so that a name nobody gave yet isn't asked for.
  Future<void> _save() async {
    final edited = {
      for (final ledger in widget.switcher.ledgers)
        if (_nameOf(ledger).text.trim() != ledger.name || _kindOf(ledger) != ledger.kind)
          ledger.id: (_nameOf(ledger).text, _kindOf(ledger)),
    };
    if (edited.isNotEmpty) await widget.switcher.edit(edited);
  }

  void _done() => unawaited(attempt(_save));

  void _remove(NamedLedger ledger) => unawaited(
    attempt(() async {
      await _save();
      if (!mounted) return;
      final saved = widget.switcher.ledgers.firstWhere((other) => other.id == ledger.id);
      Navigator.of(context).pop(saved);
    }, closes: false),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.switcher,
    builder: (context, _) {
      final tones = context.tones;
      final LedgerSwitcher(:ledgers, :removed, :isMany, :isImporting, :today) = widget.switcher;
      return Sheet(
        title: 'Your ledgers',
        width: 580,
        trouble: trouble,
        actions: [Button('Done', hint: 'return', onPressed: isBusy ? null : _done)],
        children: [
          for (final ledger in ledgers)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                spacing: 10,
                children: [
                  LedgerMark.of(_nameOf(ledger).text, _kindOf(ledger), size: 26),
                  Expanded(
                    child: Input(
                      label: 'Name of ${ledger.title}',
                      hint: 'Name',
                      controller: _nameOf(ledger),
                      autofocus: ledger == ledgers.first,
                      corrects: false,
                      onSubmitted: (_) => _done(),
                    ),
                  ),
                  Segmented(
                    options: {for (final kind in LedgerKind.values) kind: kind.title},
                    selected: _kindOf(ledger),
                    onChanged: (kind) => setState(() => _kinds[ledger.id] = kind),
                  ),
                  // Its name has to be typed to remove it.
                  if (isMany)
                    TextLink(
                      'Remove…',
                      label: 'Remove ${ledger.title}…',
                      onPressed: isImporting || _nameOf(ledger).text.trim().isEmpty
                          ? null
                          : () => _remove(ledger),
                    ),
                ],
              ),
            ),
          if (removed.isNotEmpty) const SizedBox(height: 14),
          for (final ledger in removed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Text(
                      '${ledger.title} is removed. Kept until ${ledger.goes!.near(today())}.',
                      style: TextStyle(color: tones.ink2),
                    ),
                  ),
                  Button(
                    'Put back',
                    isQuiet: true,
                    onPressed: () => unawaited(widget.switcher.putBack(ledger)),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Remove extends StatefulWidget {
  const _Remove(this.switcher, this.ledger);
  final LedgerSwitcher switcher;
  final NamedLedger ledger;

  @override
  State<_Remove> createState() => _RemoveState();
}

class _RemoveState extends State<_Remove> with _Tries {
  final _typed = TextEditingController();
  bool _isExported = false;

  bool get _isSure =>
      !isBusy && _typed.text.trim().toLowerCase() == widget.ledger.name.toLowerCase();

  @override
  void initState() {
    super.initState();
    _typed.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _remove() {
    if (!_isSure) return;
    unawaited(attempt(() => widget.switcher.remove(widget.ledger), result: true));
  }

  Future<void> _export() async {
    final NamedLedger(:name) = widget.ledger;
    if (!await mayGiveAway(
      context,
      reason: 'save your entries as a file',
      risk: 'Nothing encrypts the file, so whoever has it can read it.',
      action: 'Save the file',
    )) {
      return;
    }
    final isSaved = await saveText(
      await widget.switcher.export(widget.ledger),
      name: '${inFileName(name)}.beancount',
      what: 'The copy',
    );
    if (isSaved && mounted) setState(() => _isExported = true);
  }

  @override
  Widget build(BuildContext context) {
    final NamedLedger(:name) = widget.ledger;
    final today = widget.switcher.today(), goes = today.addDays(Ledgers.keptFor);
    return Sheet(
      title: 'Remove $name?',
      text:
          'Its accounts, transactions and bank files leave this ${ThisDevice.name} on '
          '${goes.near(today)}. Until then you can put it back.',
      trouble: trouble,
      actions: [
        const CancelButton(),
        Button('Remove $name', onPressed: _isSure ? _remove : null),
      ],
      children: [
        _Field('Type $name to remove it', controller: _typed, autofocus: true, onDone: _remove),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: _isExported
              ? Text(
                  'Its entries are saved as a Beancount file.',
                  style: TextStyle(color: context.tones.ink2),
                )
              : TextLink(
                  'Save its entries as a file first…',
                  onPressed: isBusy ? null : () => unawaited(attempt(_export, closes: false)),
                ),
        ),
      ],
    );
  }
}
