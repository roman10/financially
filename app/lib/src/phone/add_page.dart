import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ledger/ledgers.dart';
import '../screen.dart';
import 'ledger_choice.dart';
import 'phone_imports.dart';
import 'phone_ledgers.dart';
import 'phone_page.dart';
import 'recent_list.dart';

/// Where a person types what they paid, with what it is understood as. It is saved on the phone at
/// once, and the Mac gets it with the next sync.
class AddPage extends StatefulWidget {
  const AddPage({this.line = '', super.key});

  /// What is typed already when it opens.
  final String line;

  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  late final _line = TextEditingController.fromValue(_atEnd(widget.line));
  final _input = FocusNode();
  bool _isAdding = false;

  /// The page can still be touched while it goes away.
  bool _isAdded = false;

  /// Where it goes if that isn't the ledger on screen, and the same once it is open.
  NamedLedger? _other;
  OpenLedger? _borrowed;

  late final _phones = App.of(context).phones;

  @override
  void dispose() {
    _giveBack();
    _line.dispose();
    _input.dispose();
    super.dispose();
  }

  /// Around the text of a row, so that it is in line with the rest.
  static const _rowEdge = 10.0;

  static TextEditingValue _atEnd(String line) => TextEditingValue(
    text: line,
    selection: TextSelection.collapsed(offset: line.length),
  );

  /// It isn't added before the person has seen what it is understood as.
  void _fill(Recent recent) {
    setState(() => _line.value = _atEnd(recent.line));
    _input.requestFocus();
  }

  void _giveBack({bool sync = false}) {
    if (_borrowed case final borrowed?) unawaited(_phones!.giveBack(borrowed, sync: sync));
    _borrowed = null;
  }

  Future<void> _choose() async {
    final phones = _phones!, current = phones.current!;
    final chosen = await chooseLedger(
      context,
      title: 'Add this to',
      selected: (_other ?? current).id,
    );
    if (chosen == null || !mounted || chosen.id == (_other ?? current).id) return;
    setState(() {
      _giveBack();
      _other = chosen.id == current.id ? null : chosen;
    });
    if (_other == null) return _input.requestFocus();
    try {
      final borrowed = await phones.borrow(chosen.id);
      if (!mounted || _other != chosen || _borrowed != null) return await phones.giveBack(borrowed);
      // It would begin as a ledger of its own.
      if (!borrowed.sync.hasLedger) {
        await phones.giveBack(borrowed);
        throw PhoneLedgers.notHereYet(chosen);
      }
      setState(() => _borrowed = borrowed);
      _input.requestFocus();
    } on LedgerTrouble catch (trouble) {
      if (!mounted) return;
      App.of(context).toasts.trouble(trouble);
      if (_other == chosen) setState(() => _other = null);
    }
  }

  /// Long after this page is gone.
  static Future<void> _takeBack(
    PhoneLedgers phones,
    Toasts toasts,
    NamedLedger from,
    String batchId,
  ) async {
    try {
      toasts.show((await phones.takeBack(from.id, [batchId])).text);
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    }
  }

  Future<void> _add() async {
    final App(:ledger, :today, :places, :toasts) = App.of(context);
    final line = _line.text, other = _other, borrowed = _borrowed;
    if (_isAdding || _isAdded || line.trim().isEmpty) return;
    if (other != null && borrowed == null) return;
    setState(() => _isAdding = true);
    try {
      final into = borrowed?.model ?? ledger;
      // What is on screen may still be about an earlier line.
      final entry = (await into.ask(UnderstandQuery(line, today: today))).entry;
      if (entry != null && borrowed != null) {
        final Message(:text, :undo) = await into.make(AddEntry(entry));
        _isAdded = true;
        toasts.show('${other!.title}: $text', [
          if (undo != null) ('Undo', () => unawaited(_takeBack(_phones!, toasts, other, undo))),
        ]);
        if (mounted) _giveBack(sync: true);
      } else {
        // A message tells of it, or why it couldn't be added.
        _isAdded = entry != null && await ledger.change(AddEntry(entry)) != null;
      }
      if (_isAdded && mounted) places.back();
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    } finally {
      if (mounted) setState(() => _isAdding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final App(:today) = App.of(context);
    final isMany = _phones?.isMany ?? false;
    final into = _other ?? _phones?.current, isOpen = _other == null || _borrowed != null;
    return PhonePage(
      title: 'New entry',
      trailing: isMany
          ? LedgerPill(
              into!,
              label: 'Goes into ${into.title}. Change ledger',
              onPressed: () => unawaited(_choose()),
            )
          : null,
      child: ListView(
        // Its end can also be scrolled above the keyboard.
        padding: EdgeInsets.fromLTRB(
          phoneEdge - _rowEdge,
          10,
          phoneEdge - _rowEdge,
          pageEnd(context) + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _rowEdge),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Input(
                  label: 'What did you pay?',
                  hint: '4.50 kopi cash',
                  controller: _line,
                  focusNode: _input,
                  autofocus: true,
                  corrects: false,
                  style: type(17),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => unawaited(_add()),
                ),
                if (!isOpen)
                  _understood(const Understood('', ''))
                else
                  LedgerBuilder(
                    // Another ledger has other accounts and categories.
                    key: ValueKey(_borrowed?.id),
                    of: _borrowed?.model,
                    query: UnderstandQuery(_line.text, today: today),
                    waiting: _understood(const Understood('', '')),
                    builder: (context, understood) => _understood(understood),
                  ),
              ],
            ),
          ),
          if (_line.text.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(_rowEdge, 8, _rowEdge, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextLink(
                  'Or add a bank file: PDF, CSV or Excel',
                  isAlone: true,
                  onPressed: () => unawaited(PhoneImports.of(context).choose(isInstead: true)),
                ),
              ),
            ),
          if (isOpen && _line.text.isEmpty)
            LedgerBuilder(
              // Those of the ledger that it goes into, which has accounts of its own.
              key: ValueKey(('recent', _borrowed?.id)),
              of: _borrowed?.model,
              query: RecentQuery(today: today),
              builder: (context, recent) => recent.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: RecentList(recent, onChosen: _fill),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _understood(Understood understood) {
    final isReady = understood.entry != null && understood.line == _line.text && !_isAdding;
    final name = (_phones?.isMany ?? false) ? (_other ?? _phones!.current!).title : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Semantics(
            liveRegion: true,
            child: Text(understood.text, style: type(14, color: context.tones.ink2)),
          ),
        ),
        Button(
          name == null ? 'Add' : 'Add to $name',
          onPressed: isReady ? () => unawaited(_add()) : null,
        ),
      ],
    );
  }
}
