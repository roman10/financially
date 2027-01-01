import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'state_mark.dart';

/// What a person says about files with a layout that is new to the app. The same on every device.
class LayoutSaid extends ChangeNotifier {
  LayoutSaid(this.asked) {
    bank.addListener(notifyListeners);
    currency.addListener(_onCurrency);
  }
  final LayoutAsked asked;
  late final bank = TextEditingController(text: asked.labels.bank);
  late final currency = TextEditingController(text: asked.labels.currency ?? '');

  LayoutAnswer get answer => _answer;
  late LayoutAnswer _answer = LayoutShownQuery.firstAnswer(asked);

  void _onCurrency() {
    final typed = _typedCurrency;
    // Half of one would only make everything vanish that is worked out with it.
    if (_answer.currency != null && isCurrency(typed)) {
      _answer = (
        currency: typed,
        isOwed: _answer.isOwed,
        day: _answer.day,
        isSpent: _answer.isSpent,
      );
    }
    notifyListeners();
  }

  String get _typedCurrency => currency.text.trim().toUpperCase();

  void say({bool? isOwed, String? day, bool? isSpent}) {
    _answer = (
      currency: _answer.currency,
      isOwed: isOwed ?? _answer.isOwed,
      day: day ?? _answer.day,
      isSpent: isSpent ?? _answer.isSpent,
    );
    notifyListeners();
  }

  /// What to read the files with. Null while something isn't said yet, or if it can't be right. [shown]
  /// can still be about an answer before this one.
  Labels? labelsOf(LayoutShown shown) {
    if (shown.said != _answer || shown.isWrong) return null;
    if (_answer.currency != null && _typedCurrency != _answer.currency) return null;
    if (shown.payment != null && _answer.isSpent == null) return null;
    final labels = shown.labels.changed(bank: bank.text.trim());
    return labels.needs.isEmpty ? labels : null;
  }

  @override
  void dispose() {
    bank.dispose();
    currency.dispose();
    super.dispose();
  }
}

/// `Yes, add all 12`
String addThem(LayoutAsked asked) => switch (asked.files.length) {
  1 => 'Yes, add it',
  2 => 'Yes, add both',
  final count => 'Yes, add all $count',
};

/// What the app makes of the files, with what only the person can say below it.
class LayoutDetails extends StatelessWidget {
  const LayoutDetails(this.said, this.shown, {this.isBankAsked = false, super.key});
  final LayoutSaid said;
  final LayoutShown shown;

  /// Whether the name of the bank is the first thing to type.
  final bool isBankAsked;

  /// Why it is asked, and what comes of it.
  static const about =
      'Pursefolk hasn’t seen this layout before, so check what it made of it. Nothing is added until '
      'you say so.';

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final LayoutShown(:found, :examples, :payment, :paymentText, :isWrong) = shown;
    final LayoutSaid(:asked, :answer) = said;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 9,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: StateMark(
                  isWrong
                      ? FileState.missing
                      : shown.isProven
                      ? FileState.proven
                      : FileState.unproven,
                  size: 17,
                ),
              ),
              Expanded(
                child: Text(found, style: isWrong ? TextStyle(color: tones.gap) : null),
              ),
            ],
          ),
        ),
        if (examples.isNotEmpty && payment == null) const AmountsLink(),
        if (examples.isNotEmpty)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [for (final example in examples) _Example(example)],
            ),
          ),
        if (asked.days case [final first, ...])
          _Choice<String>(
            question: 'Which day is ${first.example}?',
            options: {for (final day in asked.days) day.pattern: day.means.long},
            chosen: answer.day.isEmpty ? null : answer.day,
            onChosen: (day) => said.say(day: day),
          ),
        if (payment != null)
          _Choice<bool>(
            question: payment,
            below: [if (paymentText != null) Text(paymentText), const AmountsLink()],
            options: shown.said.isOwed
                ? const {true: 'Yes, I spent it', false: 'No, I got it'}
                : const {true: 'It left', false: 'It came in'},
            chosen: answer.isSpent,
            onChosen: (isSpent) => said.say(isSpent: isSpent),
          ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: Input(
                label: 'The name of the bank',
                hint: 'Your bank’s name',
                controller: said.bank,
                autofocus: isBankAsked,
                corrects: false,
              ),
            ),
            if (answer.currency != null)
              SizedBox(
                width: isPhone(context) ? 96 : 86,
                child: Input(
                  label: 'The currency of the amounts',
                  hint: 'SGD',
                  controller: said.currency,
                  corrects: false,
                ),
              ),
          ],
        ),
        _Choice<bool>(
          label: 'What this account is',
          options: const {false: 'Money you have', true: 'Money you owe'},
          chosen: answer.isOwed,
          onChosen: (isOwed) => said.say(isOwed: isOwed),
        ),
      ],
    );
  }
}

class _Example extends StatelessWidget {
  const _Example(this.example);
  final LayoutExample example;

  @override
  Widget build(BuildContext context) {
    final (:text, :amount) = example;
    final number = Text(
      amount,
      style: Type.label.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    return MergeSemantics(
      child: hasLargeText(context)
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(text), number])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(child: Text(text)),
                number,
              ],
            ),
    );
  }
}

/// One of a few, below what it is about.
class _Choice<T extends Object> extends StatelessWidget {
  const _Choice({
    this.question,
    this.label,
    this.below = const [],
    required this.options,
    required this.chosen,
    required this.onChosen,
    super.key,
  }) : assert(question != null || label != null);

  /// What VoiceOver says is [label] if it isn't to be read.
  final String? question, label;

  /// Between the question and its options.
  final List<Widget> below;
  final Map<T, String> options;

  /// Null before the person says it.
  final T? chosen;
  final ValueChanged<T> onChosen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      if (question case final question?) Text(question, style: Type.strong),
      ...below,
      LayoutBuilder(
        builder: (context, space) => Segmented.widthOf(context, options.values) <= space.maxWidth
            ? Semantics(
                container: true,
                explicitChildNodes: true,
                label: question ?? label,
                child: Segmented<T?>(
                  options: options,
                  selected: chosen,
                  onChanged: (option) => onChosen(option!),
                ),
              )
            : ChoiceMenu<T>(
                label: question ?? label!,
                all: 'Choose',
                chosen: chosen,
                choices: [
                  for (final MapEntry(key: option, value: word) in options.entries) (option, word),
                ],
                onChosen: (option) {
                  if (option != null) onChosen(option);
                },
              ),
      ),
    ],
  );
}

/// Asks about files with a layout that is new to the app, on the page about an import on a computer.
class LayoutQuestion extends StatefulWidget {
  const LayoutQuestion(
    this.asked, {
    this.hasTitle = true,
    this.isFirst = true,
    required this.onColumns,
    super.key,
  });
  final LayoutAsked asked;

  /// False if the page is only about this and has it as its own title.
  final bool hasTitle;

  /// Whether nothing else is asked before it. Only one button of a screen stands out.
  final bool isFirst;

  /// The person wants to say themselves what each column holds. It is told what they said until then.
  final ValueChanged<Labels> onColumns;

  @override
  State<LayoutQuestion> createState() => _LayoutQuestionState();
}

class _LayoutQuestionState extends State<LayoutQuestion> {
  late final _said = LayoutSaid(widget.asked);

  @override
  void dispose() {
    _said.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: ListenableBuilder(
        listenable: _said,
        builder: (context, _) => AmountsHere(
          what: 'question',
          builder: (context) => LedgerBuilder(
            query: LayoutShownQuery(
              widget.asked,
              _said.answer,
              today: App.of(context).today,
              isExact: AmountsHere.areShown(context),
            ),
            builder: _content,
          ),
        ),
      ),
    ),
  );

  Widget _content(BuildContext context, LayoutShown shown) {
    final asked = widget.asked, imports = App.of(context).imports;
    final labels = _said.labelsOf(shown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.hasTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(header: true, child: Text(asked.question, style: Type.heading)),
          ),
        Text(
          listedUpTo(3, asked.names),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Type.name,
        ),
        Text(LayoutDetails.about, style: TextStyle(color: context.tones.ink2)),
        const SizedBox(height: 14),
        LayoutDetails(_said, shown, isBankAsked: widget.isFirst && asked.labels.bank.isEmpty),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            Button(
              addThem(asked),
              isQuiet: !widget.isFirst,
              autofocus: widget.isFirst && labels != null,
              onPressed: labels == null ? null : () => unawaited(imports.keepLayout(asked, labels)),
            ),
            Button(
              'No, show the columns',
              isQuiet: true,
              onPressed: () => widget.onColumns(shown.labels.changed(bank: _said.bank.text.trim())),
            ),
          ],
        ),
      ],
    );
  }
}
