import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks how much of a transaction was for each of several categories. The first one always has what the
/// others leave.
class SplitForm extends StatefulWidget {
  const SplitForm(this.split, {required this.onDone, super.key});
  final MoneySplit split;
  final VoidCallback onDone;

  @override
  State<SplitForm> createState() => _SplitFormState();
}

class _SplitFormState extends State<SplitForm> {
  late Category? _first = widget.split.parts.first.$1;
  late final _others = [
    for (final (category, amount) in widget.split.parts.skip(1))
      _Part(category, Money(amount, widget.split.total.currency).exactNumber),
    if (!widget.split.isDone) _Part(null, ''),
  ];

  SplitDraft get _draft => SplitDraft(widget.split, _first, [
    for (final part in _others) (part.category, part.amount.text),
  ]);

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _others.first.focus.requestFocus();
  }

  @override
  void dispose() {
    for (final part in _others) {
      part.dispose();
    }
    super.dispose();
  }

  void _add() {
    final part = _Part(null, '');
    setState(() => _others.add(part));
    part.focus.requestFocus();
  }

  void _remove(_Part part) {
    setState(() => _others.remove(part));
    // Its field still uses them until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => part.dispose());
  }

  Future<void> _save() async {
    final SplitDraft(:problem, :parts) = _draft;
    if (problem != null) return;
    final said = await App.of(context).ledger.change(SplitInto(widget.split.entryId, parts));
    // What is wrong with it was shown like after every change.
    if (mounted && said != null) widget.onDone();
  }

  @override
  Widget build(BuildContext context) => AmountsHere(
    what: 'form',
    builder: (context) => AmountsHere.write(context, () => _content(context)),
  );

  Widget _content(BuildContext context) {
    final MoneySplit(:total, :categories) = widget.split;
    final SplitDraft(:rest, :problem) = _draft;
    Widget menu(Category? chosen, ValueChanged<Category?> onChosen) => ChoiceMenu<Category>(
      label: 'Category',
      all: 'Choose a category',
      chosen: chosen,
      choices: [for (final category in categories) (category, category.name)],
      onChosen: (category) => setState(() => onChosen(category)),
    );
    return SmallForm(
      asks: 'How much of $total was for what?',
      onDone: problem == null ? () => unawaited(_save()) : null,
      onCancel: widget.onDone,
      children: [
        const AmountsLink(),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: menu(_first, (category) => _first = category),
              ),
            ),
            // The rest, which isn't typed.
            Text(rest == null ? '' : Money(rest, total.currency).text),
          ],
        ),
        for (final part in _others)
          Row(
            key: ObjectKey(part),
            spacing: 8,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: menu(part.category, (category) => part.category = category),
                ),
              ),
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(110),
                child: Input(
                  label: 'Amount in ${total.currency}',
                  hint: 'Amount',
                  controller: part.amount,
                  focusNode: part.focus,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => unawaited(_save()),
                ),
              ),
              if (_others.length > 1 || widget.split.isDone)
                Pressable(
                  onPressed: () => _remove(part),
                  label: 'Remove ${part.category?.name ?? 'this part'}',
                  radius: Sizes.rowRadius,
                  builder: (context, _) => Padding(
                    padding: EdgeInsets.all(isPhone(context) ? 13 : 7),
                    child: GlyphIcon(Glyph.cross, size: 14, color: context.tones.ink2),
                  ),
                ),
            ],
          ),
        TextLink('Another part', onPressed: _add),
        if (problem != null) Text(problem, style: Type.small.copyWith(color: context.tones.ink2)),
      ],
    );
  }
}

/// What is typed for one category.
class _Part {
  _Part(this.category, String amount) : amount = TextEditingController(text: amount);
  Category? category;
  final TextEditingController amount;
  final focus = FocusNode();

  void dispose() {
    amount.dispose();
    focus.dispose();
  }
}
