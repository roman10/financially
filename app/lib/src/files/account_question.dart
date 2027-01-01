import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Asks which accounts some files are of that don't say it themselves. Nothing of them is imported
/// before every question has an answer.
class AccountQuestions extends StatefulWidget {
  const AccountQuestions(this.asked, {this.hasTitle = true, super.key});
  final List<AccountAsked> asked;

  /// False if the page is only about this and has it as its own title.
  final bool hasTitle;

  @override
  State<AccountQuestions> createState() => _AccountQuestionsState();
}

class _AccountQuestionsState extends State<AccountQuestions> {
  /// The label of a known account for each question, or null for another one, which has the name that
  /// is typed.
  late final _chosen = <String?>[for (final _ in widget.asked) null];
  late final _typed = [for (final _ in widget.asked) TextEditingController()];

  @override
  void dispose() {
    for (final typed in _typed) {
      typed.dispose();
    }
    super.dispose();
  }

  String _answer(int i) => _chosen[i] ?? _typed[i].text.trim();
  bool _isAnswered(int i) => _chosen[i] != null || AccountAsked.isName(_typed[i].text);

  void _import() => unawaited(
    App.of(context).imports
        .answer([for (final (i, asked) in widget.asked.indexed) (asked, _answer(i))]),
  );

  @override
  Widget build(BuildContext context) {
    final canImport = [for (final (i, _) in widget.asked.indexed) i].every(_isAnswered);
    final files = widget.asked.fold(0, (sum, asked) => sum + asked.files.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.hasTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              header: true,
              child: Text(
                '${counted(files, 'file')} not imported yet: which account is this?',
                style: Type.heading,
              ),
            ),
          ),
        for (final (i, asked) in widget.asked.indexed) _question(context, i, asked),
        const SizedBox(height: 4),
        Button('Import with these accounts', onPressed: canImport ? _import : null),
      ],
    );
  }

  Widget _question(BuildContext context, int i, AccountAsked asked) {
    final AccountAsked(:names, :known) = asked;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  listedUpTo(3, names),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Type.name,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Text(
                    asked.why(App.of(context).today),
                    style: TextStyle(color: context.tones.ink2),
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceMenu<String>(
                label: 'Account of ${names.first}',
                all: 'Another account',
                chosen: _chosen[i],
                choices: [for (final (:label, :name) in known) (label, name)],
                onChosen: (label) => setState(() => _chosen[i] = label),
              ),
              if (_chosen[i] == null)
                SizedBox(
                  width: 260,
                  child: Input(
                    label: 'What you call this account',
                    hint: 'Its name, such as Mei or Savings',
                    controller: _typed[i],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
