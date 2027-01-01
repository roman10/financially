import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../screen.dart';

/// Where a person types what they paid, such as “4.50 kopi cash”, with what it is understood as.
/// The transactions screen has it above its list while `TransactionsPlace.isAdding`.
///
/// It stays open after each, because there are often several.
class EntryLine extends StatefulWidget {
  const EntryLine({required this.onClose, super.key});

  /// When the person is done with it.
  final VoidCallback onClose;

  @override
  State<EntryLine> createState() => _EntryLineState();
}

class _EntryLineState extends State<EntryLine> {
  final _line = TextEditingController(), _focus = FocusNode();

  @override
  void dispose() {
    _line.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Adds what [shown] says, or what the line is understood as if that isn't there yet.
  Future<void> _add(Understood shown) async {
    final App(:ledger, :today) = App.of(context);
    final line = _line.text;
    _focus.requestFocus();
    if (shown.line == line && shown.entry == null) return;
    // At once, so that the next one can be typed while this one is added.
    setState(_line.clear);
    final understood = shown.line == line
        ? shown
        : await ledger.ask(UnderstandQuery(line, today: today));
    final entry = understood.entry;
    if (entry != null && await ledger.change(AddEntry(entry)) != null) return;
    // It is still there to be changed, unless the person went on.
    if (mounted && _line.text.isEmpty) {
      setState(
        () => _line.value = TextEditingValue(
          text: line,
          selection: TextSelection.collapsed(offset: line.length),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final App(:today) = App.of(context);
    final tones = context.tones;
    return LedgerBuilder(
      query: UnderstandQuery(_line.text, today: today),
      waiting: _panel(tones, const Understood('', '')),
      builder: (context, understood) => _panel(tones, understood),
    );
  }

  Widget _panel(Tones tones, Understood understood) {
    void add() => unawaited(_add(understood));
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onClose},
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Input(
                    label: 'What did you pay?',
                    hint: '4.50 kopi cash',
                    controller: _line,
                    focusNode: _focus,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => add(),
                  ),
                ),
                Button('Cancel', isQuiet: true, onPressed: widget.onClose),
                Button(
                  'Add',
                  hint: 'return',
                  onPressed: understood.entry == null || _line.text.isEmpty ? null : add,
                ),
              ],
            ),
            // VoiceOver reads it when it changes.
            Semantics(
              liveRegion: true,
              child: Text(understood.text, style: TextStyle(color: tones.ink2)),
            ),
          ],
        ),
      ),
    );
  }
}
