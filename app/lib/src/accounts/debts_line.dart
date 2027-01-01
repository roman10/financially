import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'sum_lines.dart';

/// What is still owed for what is in [account], or what it pays for if it is a debt itself, and the
/// way to say so. Nothing for any other account.
class DebtsLine extends StatelessWidget {
  const DebtsLine(
    this.account, {
    this.isOnlySaid = false,
    this.hasSum = true,
    this.padding = const EdgeInsets.only(top: 4),
    super.key,
  });
  final String account;

  /// Whether it only shows what was said, and nothing if that is nothing.
  final bool isOnlySaid;

  /// Whether what the thing comes to without its debts may be there. That is about today and about
  /// everybody who has a part of it.
  final bool hasSum;

  /// Around it if it is there.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    // What is open for one account isn't about the next.
    key: ValueKey(account),
    query: DebtsQuery(account, today: App.of(context).today),
    builder: (context, shown) => switch (shown) {
      null => const SizedBox.shrink(),
      final shown when !isOnlySaid => Padding(padding: padding, child: _Line(account, shown)),
      ThingShown(:final lines) =>
        lines.isEmpty || !hasSum
            ? const SizedBox.shrink()
            : Padding(padding: padding, child: SumLines(lines)),
      final DebtShown shown when shown.said.isEmpty => const SizedBox.shrink(),
      final DebtShown shown => Padding(padding: padding, child: Text('${capital(shown.said)}.')),
    },
  );
}

extension on DebtShown {
  /// “Pays for Kite Lodge, not due yet”
  String get said =>
      [if (thing != null) 'Pays for ${thing!.name}', if (isNotDue) 'not due yet'].join(', ');
}

class _Line extends StatefulWidget {
  const _Line(this.account, this.shown);
  final String account;
  final DebtsShown shown;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  bool _isOpen = false;

  void _close() => setState(() => _isOpen = false);
  void _open() => setState(() => _isOpen = true);

  @override
  Widget build(BuildContext context) => switch (widget.shown) {
    final ThingShown shown => _thing(shown),
    final DebtShown shown => _debt(shown),
  };

  Widget _thing(ThingShown shown) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      if (shown.lines.isNotEmpty) SumLines(shown.lines),
      if (_isOpen)
        _NotDueForm(widget.account, shown, onDone: _close)
      else
        TextLink(
          shown.notDue == null ? 'Say what isn’t due yet' : 'Change what isn’t due yet',
          sign: Glyph.down,
          onPressed: _open,
        ),
    ],
  );

  Widget _debt(DebtShown shown) {
    if (_isOpen) return _DebtForm(widget.account, shown, onDone: _close);
    if (shown.said.isEmpty) {
      return TextLink('Say what this pays for', sign: Glyph.down, onPressed: _open);
    }
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(shown.said, style: TextStyle(color: context.tones.ink2)),
        TextLink('Change', sign: Glyph.down, label: 'Change what this pays for', onPressed: _open),
      ],
    );
  }
}

/// Asks how much of what something costs isn't due yet.
class _NotDueForm extends StatefulWidget {
  const _NotDueForm(this.thing, this.shown, {required this.onDone});
  final String thing;
  final ThingShown shown;
  final VoidCallback onDone;

  @override
  State<_NotDueForm> createState() => _NotDueFormState();
}

class _NotDueFormState extends State<_NotDueForm> {
  late final _amount = TextEditingController(text: widget.shown.notDue?.exactNumber);
  late final _day = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_day.text.isEmpty) _day.text = App.of(context).today.full;
  }

  Future<void> _save() async {
    if (_amount.text.trim().isEmpty) return;
    final App(:ledger, :today) = App.of(context);
    final said = await ledger.change(
      SetNotDue(widget.thing, amount: _amount.text, day: _day.text, today: today),
    );
    if (!mounted) return;
    // What is wrong with it was shown like after every change.
    said == null ? _focus.requestFocus() : widget.onDone();
  }

  @override
  void dispose() {
    _amount.dispose();
    _day.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SmallForm(
    asks:
        'How much of the price of ${widget.shown.name} isn’t due yet, and since when is that so? '
        'Leave out what a bank has lent already.',
    onDone: () => unawaited(_save()),
    onCancel: widget.onDone,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: FieldRow([
          Input(label: 'Since', controller: _day, onSubmitted: (_) => unawaited(_save())),
          Input(
            label: 'Amount in ${widget.shown.currency}',
            controller: _amount,
            focusNode: _focus,
            onSubmitted: (_) => unawaited(_save()),
          ),
        ]),
      ),
    ],
  );
}

/// Asks what a debt pays for, and whether it is due.
class _DebtForm extends StatefulWidget {
  const _DebtForm(this.account, this.shown, {required this.onDone});
  final String account;
  final DebtShown shown;
  final VoidCallback onDone;

  @override
  State<_DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends State<_DebtForm> {
  late String? _thing = widget.shown.thing?.account;
  late bool _isNotDue = widget.shown.isNotDue;

  Future<void> _save() async {
    final change = SetDebt(widget.account, thing: _thing, isNotDue: _isNotDue);
    final said = await App.of(context).ledger.change(change);
    if (mounted && said != null) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final DebtShown(:things, :canBeNotDue) = widget.shown;
    Widget choices(List<Widget> all) => Wrap(spacing: 6, runSpacing: 6, children: all);
    return SmallForm(
      asks: 'What does this pay for?',
      onDone: () => unawaited(_save()),
      onCancel: widget.onDone,
      children: [
        choices([
          for (final (:account, :name) in things)
            Choice(
              name,
              isSelected: account == _thing,
              // Pressing it again takes it back.
              onPressed: () => setState(() => _thing = account == _thing ? null : account),
            ),
        ]),
        if (canBeNotDue)
          choices([
            for (final (value, name) in [(false, 'Owed now'), (true, 'Not due yet')])
              Choice(
                name,
                isSelected: value == _isNotDue,
                onPressed: () => setState(() => _isNotDue = value),
              ),
          ]),
      ],
    );
  }
}
