import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../screen.dart';

/// Where a person says what money was for: the likeliest categories, all others as they type, and
/// a new one if there is none.
class CategoryPicker extends StatefulWidget {
  const CategoryPicker({
    required this.filed,
    required this.takesFocus,
    required this.onPicked,
    required this.onClose,
    this.suggestion,
    super.key,
  });
  final Filed filed;

  /// Whether the person asked for it, and wants to type.
  final bool takesFocus;

  /// With what it is called.
  final void Function(FileUnder change, String name) onPicked;

  /// Escape.
  final VoidCallback onClose;

  /// What Return takes while nothing is typed. Null if nothing is sure enough for that.
  final Category? suggestion;

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  bool _showsAccounts = false;

  /// As many as fit in about three lines.
  static const _few = 9;

  @override
  void initState() {
    super.initState();
    if (widget.takesFocus) _focus.requestFocus();
  }

  @override
  void didUpdateWidget(CategoryPicker old) {
    super.didUpdateWidget(old);
    if (widget.takesFocus && !old.takesFocus) _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    _input.dispose();
    super.dispose();
  }

  void _pick(Category to) =>
      widget.onPicked(FileUnder([widget.filed.entryId], to.account), to.name);

  void _make(String name) => widget.onPicked(
    FileUnder.named([widget.filed.entryId], name, isIncome: widget.filed.isIncome),
    name,
  );

  @override
  Widget build(BuildContext context) {
    final Filed(:account, :categories, :accounts, :isIncome) = widget.filed;
    final tones = context.tones;
    final typed = _input.text.trim();
    final found = typed.isEmpty
        ? categories
        : foundBy(typed, [...categories, ...accounts], (category) => category.name);
    final made = newNameFrom(typed, found.map((category) => category.name));
    // Return takes what was typed, so a new category needs its whole name and no other that fits.
    final suggestion = widget.suggestion;
    final first = typed.isEmpty ? (widget.takesFocus ? suggestion : null) : found.firstOrNull;
    void submit() {
      if (first != null) {
        _pick(first);
      } else if (made != null) {
        _make(made);
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        // What was typed counts here too, and not what is suggested.
        if (typed.isNotEmpty) CommandKey.and(LogicalKeyboardKey.enter): submit,
      },
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Input(
              label: 'Find or make a category',
              controller: _input,
              focusNode: _focus,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => submit(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final category in found.take(_few))
                  Choice(
                    category.name,
                    isSelected: category.account == account,
                    onPressed: () => _pick(category),
                  ),
                if (made != null)
                  Choice('New: $made', isSelected: false, onPressed: () => _make(made)),
              ],
            ),
            if ((first != null || made != null) && !isPhone(context))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(switch (first) {
                  null => 'Return makes “$made”',
                  final own when accounts.contains(own) =>
                    'Return makes it a transfer ${isIncome ? 'from' : 'to'} ${own.name}',
                  final category => 'Return files it under ${category.name}',
                }, style: Type.small.copyWith(color: tones.ink3)),
              )
            else if (suggestion != null && !isPhone(context))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${CommandKey.write('Return')} files it under ${suggestion.name}',
                  style: Type.small.copyWith(color: tones.ink3),
                ),
              ),
            if (typed.isEmpty && accounts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _showsAccounts
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Text(
                            isIncome ? 'It came from' : 'It went to',
                            style: Type.body.copyWith(color: tones.ink2),
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final own in accounts)
                                Choice(
                                  own.name,
                                  isSelected: own.account == account,
                                  onPressed: () => _pick(own),
                                ),
                            ],
                          ),
                        ],
                      )
                    : TextLink(
                        isIncome
                            ? 'It came from one of my accounts'
                            : 'It went to one of my accounts',
                        onPressed: () => setState(() => _showsAccounts = true),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}
