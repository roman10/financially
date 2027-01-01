import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'debts_line.dart';
import 'owners_line.dart';

/// What a person can say about an account: its name, whose it is and what it is still paid for with.
/// That is mostly done once, so it is out of the way until somebody wants it. Escape leaves the name as
/// it was.
class AccountEdit extends StatefulWidget {
  const AccountEdit(this.account, {required this.name, required this.onDone, super.key});
  final String account;

  /// What it is called now.
  final String name;
  final VoidCallback onDone;

  @override
  State<AccountEdit> createState() => _AccountEditState();
}

class _AccountEditState extends State<AccountEdit> {
  late final _name = TextEditingController(text: widget.name);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // `autofocus` does nothing while something else has the keyboard, such as what opened this.
    _focus.requestFocus();
  }

  Future<void> _done() async {
    if (onOneLine(_name.text) != widget.name) {
      final change = RenameAccount(widget.account, _name.text);
      final said = await App.of(context).ledger.change(change);
      if (!mounted) return;
      // What is wrong with it was shown like after every change.
      if (said == null) return _focus.requestFocus();
    }
    widget.onDone();
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => widget.onDone())},
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text('What do you call it?', style: TextStyle(color: context.tones.ink2)),
          Input(
            label: 'Name',
            hint: 'The one it had at first',
            controller: _name,
            focusNode: _focus,
            corrects: false,
            onSubmitted: (_) => unawaited(_done()),
          ),
          OwnersLine(widget.account),
          DebtsLine(widget.account, padding: EdgeInsets.zero),
          Button('Done', onPressed: () => unawaited(_done())),
        ],
      ),
    ),
  );
}
