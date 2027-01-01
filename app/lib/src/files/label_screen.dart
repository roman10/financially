import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'proof_view.dart';
import 'row_list.dart';
import 'table_view.dart';

/// A file that no format fits, with a word to put on each of its columns. It shows at once what the
/// rows would be and whether they add up, and nothing is imported before the person says so.
///
/// The words a person chooses are kept as a small file beside the ledger, so that the next file
/// with the same columns is read without asking again.
class LabelScreen extends StatelessWidget {
  const LabelScreen(this.file, {this.guessed, super.key});

  /// It isn't in the ledger.
  final TableFile file;

  /// To begin with. Null for what its contents suggest.
  final Labels? guessed;

  /// Leaves the file unlabelled, for wherever the person came from.
  static void _leave(BuildContext context) {
    final places = App.of(context).places;
    places.canGoBack ? places.back() : places.replace(const FilesPlace());
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TopBar(
        'Label the columns',
        hint: 'Your bank’s own words stay in the file',
        children: [Button('Not now', isQuiet: true, onPressed: () => _leave(context))],
      ),
      Expanded(
        child: LedgerBuilder(
          query: FileToLabelQuery(file),
          builder: (context, shown) =>
              _Labelling(file, shown, guessed: guessed, key: ObjectKey(file)),
        ),
      ),
    ],
  );
}

/// The table on the left, and on the right what is still to say and what comes of it.
class _Labelling extends StatefulWidget {
  const _Labelling(this.file, this.shown, {required this.guessed, super.key});
  final TableFile file;
  final FileToLabel shown;
  final Labels? guessed;

  @override
  State<_Labelling> createState() => _LabellingState();
}

class _LabellingState extends State<_Labelling> {
  late Labels _labels = widget.guessed ?? widget.shown.changed?.labels ?? _guessed;
  late final _bank = TextEditingController(text: _labels.bank);
  late final _currency = TextEditingController(text: _labels.currency ?? '');

  Labels get _guessed => widget.shown.guess.labels(
    bank: widget.shown.bank,
    isOwed: false,
    currency: widget.shown.currency,
  );

  /// Starts again from what the file alone says, because it isn't from the bank it looks like.
  void _isAnother() {
    _change(_guessed);
    _bank.text = _labels.bank;
    _currency.text = _labels.currency ?? '';
  }

  @override
  void dispose() {
    _bank.dispose();
    _currency.dispose();
    super.dispose();
  }

  void _change(Labels labels) => setState(() => _labels = labels);

  /// Money owed is written both ways: this bank's way is what its own numbers suggest.
  void _setOwed(bool isOwed) => _change(
    _labels.changed(isOwed: isOwed, owedIsPositive: isOwed && widget.shown.guess.arePositive),
  );

  void _setColumn(int at, ColumnLabel label) {
    final columns = [..._labels.columns];
    // Only one column can hold most things, so the one that held it before lets go.
    if (label.isOnlyOne) {
      for (final (i, chosen) in columns.indexed) {
        if (chosen == label) columns[i] = ColumnLabel.nothing;
      }
    }
    columns[at] = label;
    _change(_labels.changed(columns: columns));
  }

  /// The Files screen takes over from here: it shows how the import goes and what came of it.
  void _keep() => unawaited(Imports.of(context).keepLabels(widget.file, _labels));

  @override
  Widget build(BuildContext context) => AmountsHere(what: 'file', builder: _content);

  Widget _content(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final isNarrow = box.maxWidth < 1120;
      final table = ColoredBox(
        color: context.tones.ground,
        child: CoveredFile(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                boxShadow: [BoxShadow(color: Tones.shadow, offset: Offset(0, 1), blurRadius: 3)],
              ),
              child: LinesView(
                // Which line has the names changes how the lines above it are shown.
                key: ValueKey(_labels.header),
                TableSource(
                  lines: widget.shown.table.lines,
                  header: _labels.header,
                  numbers: {
                    for (final (i, label) in _labels.columns.indexed)
                      if (_isMoney(label)) i,
                  },
                ),
                rows: const [],
                chosen: null,
                toLookAt: const {},
                isEnlarged: false,
                onChoose: (_) {},
                above: (column, width) => _ColumnLabel(
                  name: _nameOf(column),
                  number: column + 1,
                  chosen: _labels.columns[column],
                  onChosen: (label) => _setColumn(column, label),
                ),
              ),
            ),
          ),
        ),
      );
      final beside = _Beside(
        file: widget.file,
        isBelow: isNarrow,
        labels: _labels,
        guess: widget.shown.guess,
        bank: _bank,
        currency: _currency,
        onChange: _change,
        onOwed: _setOwed,
        onKeep: _keep,
        changed: _labels.before == null ? null : widget.shown.changed,
        onAnother: _isAnother,
      );
      return isNarrow
          ? Column(
              children: [
                Expanded(child: table),
                const Rule(),
                SizedBox(height: max(300, box.maxHeight * 0.55), child: beside),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: table),
                const Rule.upright(),
                SizedBox(width: box.maxWidth < 1280 ? 420 : 470, child: beside),
              ],
            );
    },
  );

  static bool _isMoney(ColumnLabel label) => const {
    ColumnLabel.amount,
    ColumnLabel.moneyIn,
    ColumnLabel.moneyOut,
    ColumnLabel.balance,
  }.contains(label);

  /// What the bank calls the column, on the line the person says holds the names.
  String _nameOf(int column) {
    final names = widget.shown.table.lines
        .where((line) => line.line == _labels.header)
        .firstOrNull
        ?.cells;
    final name = names == null || column >= names.length ? '' : names[column].trim();
    return name.isEmpty ? 'Column ${column + 1}' : name;
  }
}

/// What one column holds, above it.
class _ColumnLabel extends StatelessWidget {
  const _ColumnLabel({
    required this.name,
    required this.number,
    required this.chosen,
    required this.onChosen,
  });
  final String name;
  final int number;
  final ColumnLabel chosen;
  final ValueChanged<ColumnLabel> onChosen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 3),
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Type.small.copyWith(color: context.tones.ink3),
          ),
        ),
      ),
      ChoiceMenu<ColumnLabel>(
        label: 'Column $number, $name',
        all: labelWords[ColumnLabel.nothing]!,
        chosen: chosen == ColumnLabel.nothing ? null : chosen,
        choices: [
          for (final label in ColumnLabel.values)
            if (label != ColumnLabel.nothing) (label, labelWords[label]!),
        ],
        onChosen: (label) => onChosen(label ?? ColumnLabel.nothing),
      ),
    ],
  );
}

/// The questions only a person can answer, and what the labels make of the file.
class _Beside extends StatelessWidget {
  const _Beside({
    required this.file,
    required this.isBelow,
    required this.labels,
    required this.guess,
    required this.bank,
    required this.currency,
    required this.onChange,
    required this.onOwed,
    required this.onKeep,
    required this.changed,
    required this.onAnother,
  });
  final TableFile file;

  /// Whether it is below the table. It is wide and low there, so its two parts are beside each other.
  final bool isBelow;
  final Labels labels;
  final LabelGuess guess;
  final TextEditingController bank, currency;
  final ValueChanged<Labels> onChange;
  final ValueChanged<bool> onOwed;
  final VoidCallback onKeep, onAnother;

  /// What the bank changed, unless the person said that the file is another kind.
  final ChangedLayout? changed;

  @override
  Widget build(BuildContext context) {
    final questions = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (changed case final changed?) _Changed(changed, onAnother: onAnother),
          _Questions(
            labels: labels,
            guess: guess,
            bank: bank,
            currency: currency,
            onChange: onChange,
            onOwed: onOwed,
          ),
        ],
      ),
    );
    final preview = LedgerBuilder(
      query: LabelPreviewQuery(file, labels, isExact: AmountsHere.areShown(context)),
      builder: (context, preview) => _Preview(
        preview,
        onKeep: onKeep,
        onSkip: (pattern) => onChange(labels.changed(skip: [...labels.skip, pattern])),
      ),
    );
    if (isBelow) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: questions),
          const Rule.upright(),
          Expanded(child: preview),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            // What comes of the answers stays in sight.
            constraints: BoxConstraints(maxHeight: box.maxHeight * 0.55),
            child: questions,
          ),
          const Rule(),
          Expanded(child: preview),
        ],
      ),
    );
  }
}

/// Says that the bank seems to have changed its file, and what is different.
class _Changed extends StatelessWidget {
  const _Changed(this.changed, {required this.onAnother});
  final ChangedLayout changed;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      Semantics(
        header: true,
        child: Text('${changed.before.bank} seems to have changed this file', style: Type.heading),
      ),
      Text(
        [
          if (changed.added.isNotEmpty) 'New: ${changed.added.join(', ')}.',
          if (changed.gone.isNotEmpty) 'Not there any more: ${changed.gone.join(', ')}.',
          'Look at the words on the columns, and at the rows below.',
        ].join(' '),
        style: TextStyle(color: context.tones.ink2, height: 1.35),
      ),
      Button('This is another kind of file', isQuiet: true, onPressed: onAnother),
    ],
  );
}

class _Questions extends StatelessWidget {
  const _Questions({
    required this.labels,
    required this.guess,
    required this.bank,
    required this.currency,
    required this.onChange,
    required this.onOwed,
  });
  final Labels labels;
  final LabelGuess guess;
  final TextEditingController bank, currency;
  final ValueChanged<Labels> onChange;
  final ValueChanged<bool> onOwed;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final tones = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              flex: 3,
              child: Input(
                label: 'Which bank is this from?',
                hint: 'Your bank’s name',
                controller: bank,
                autofocus: true,
                onChanged: (name) => onChange(labels.changed(bank: name)),
              ),
            ),
            if (labels.currency != null)
              SizedBox(
                width: 86,
                child: Input(
                  label: 'Which currency are the amounts in?',
                  hint: 'SGD',
                  controller: currency,
                  onChanged: (said) =>
                      onChange(labels.changed(currency: said.trim().toUpperCase())),
                ),
              ),
          ],
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: Semantics(
                label: 'What this account is',
                child: Segmented<bool>(
                  options: const {false: 'Money you have', true: 'Money you owe'},
                  selected: labels.isOwed,
                  onChanged: onOwed,
                ),
              ),
            ),
          ],
        ),
        if (labels.isOwed)
          Semantics(
            label: 'How a purchase is written',
            child: Segmented<bool>(
              options: const {false: 'A purchase has a minus', true: 'A purchase has no minus'},
              selected: labels.owedIsPositive,
              onChanged: (said) => onChange(labels.changed(owedIsPositive: said)),
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (guess.days.length > 1)
              ChoiceMenu<String>(
                label: 'How the dates are written',
                all: 'Say how the dates are written',
                chosen: labels.day.isEmpty ? null : labels.day,
                choices: [
                  for (final day in guess.days)
                    (day.pattern, '${day.example} is ${day.means.full}'),
                ],
                onChosen: (day) => onChange(labels.changed(day: day ?? '')),
              ),
            ChoiceMenu<int>(
              label: 'Which line has the names of the columns',
              all: 'No line has the names',
              chosen: labels.header,
              choices: [for (final line in _lines) (line, 'Names are on line $line')],
              onChosen: (line) => onChange(labels.changed(header: line, clearHeader: line == null)),
            ),
            // What the format of a changed file finds itself isn't asked.
            if (labels.header != null &&
                guess.numbers.isNotEmpty &&
                (labels.before == null || labels.account != null))
              ChoiceMenu<Fact>(
                label: 'Which number is that of the account',
                all: 'No account number',
                chosen: labels.account,
                choices: [for (final fact in guess.numbers) (fact, 'Account ${fact.value}')],
                onChosen: (fact) =>
                    onChange(labels.changed(account: fact, clearAccount: fact == null)),
              ),
            if (labels.canHaveBalanceAbove &&
                guess.balances.isNotEmpty &&
                (labels.before == null || labels.balance != null))
              ChoiceMenu<Fact>(
                label: 'Which amount is the balance',
                all: 'No balance above the rows',
                chosen: labels.balance,
                choices: [
                  for (final fact in guess.balances)
                    (
                      fact,
                      '${fact.about.replaceFirst(RegExp(r':$'), '')} ${Money.isHidden ? Money.dots : fact.value}',
                    ),
                ],
                onChosen: (fact) =>
                    onChange(labels.changed(balance: fact, clearBalance: fact == null)),
              ),
            if (guess.carriesOn && labels.before == null)
              ChoiceMenu<bool>(
                label: 'What a line without a date is',
                all: 'Lines without a date aren’t read',
                chosen: labels.carriesOn ? true : null,
                choices: const [(true, 'Lines without a date go on with the row above')],
                onChosen: (carriesOn) => onChange(labels.changed(carriesOn: carriesOn ?? false)),
              ),
            if (labels.skip.isNotEmpty)
              Button(
                'Read ${counted(labels.skip.length, 'kind')} of line again',
                isQuiet: true,
                onPressed: () => onChange(labels.changed(skip: const [])),
              ),
          ],
        ),
        // What the file doesn't say, until the person has said it.
        for (final (what, said) in guess.toSettle)
          if (!what.isSettledBy(labels))
            Text(said, style: TextStyle(color: tones.ink2, height: 1.35)),
      ],
    );
  }

  /// The lines that could have the names: the one the file seems to use, and the few above it.
  List<int> get _lines {
    final header = guess.header ?? labels.header ?? 1;
    return [for (var line = 1; line <= header + 2; line++) line];
  }
}

/// The transactions the labels lead to, and whether they add up to the bank's own balance.
class _Preview extends StatelessWidget {
  const _Preview(this.preview, {required this.onKeep, required this.onSkip});
  final LabelPreview preview;
  final VoidCallback onKeep;

  /// Is told the pattern of the lines to leave out.
  final ValueChanged<String> onSkip;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final file = preview.file;
    if (file == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: Text('Still to say', style: Type.heading),
            ),
            const AmountsLink(),
            for (final needs in preview.needs)
              Text(needs, style: TextStyle(color: context.tones.ink2, height: 1.35)),
          ],
        ),
      );
    }
    // The account to show is the one that needs a look first.
    final part = file.parts.isEmpty
        ? null
        : file.parts.reduce((a, b) => b.state.index > a.state.index ? b : a);
    final unread = file.notes.where((note) => note.isUnread).length;
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
          child: Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              '${counted(file.rows.length, 'row')} read${file.parts.length > 1 ? ' in ${counted(file.parts.length, 'account')}' : ''}',
              style: Type.heading,
            ),
          ),
        ),
        const AmountsLink(padding: EdgeInsets.fromLTRB(18, 8, 18, 0)),
        if (part != null) ProofView(part, unread: unread),
        // One at a time: leaving out one kind of line shows the next.
        if (preview.unread.firstOrNull case final left?)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Text(
                    // Amounts can be written in any way here.
                    'Line ${left.line} isn’t read${Money.isHidden ? '' : ': ${left.text}'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Type.small.copyWith(color: context.tones.ink2, height: 1.35),
                  ),
                ),
                Button(
                  'Leave out lines like it',
                  isQuiet: true,
                  onPressed: () => onSkip(left.pattern),
                ),
              ],
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  // Some of the rows stay in sight, and the button below them always does.
                  constraints: BoxConstraints(maxHeight: box.maxHeight * 0.65),
                  child: SingleChildScrollView(child: about),
                ),
                const Rule(),
                Expanded(
                  child: file.rows.isEmpty
                      ? const EmptyState(
                          title: 'No row was read',
                          text: 'Change the words on the columns, and the rows show up here.',
                        )
                      : RowList(file, chosen: null, autofocus: false, onChoose: (_) {}),
                ),
              ],
            ),
          ),
        ),
        const Rule(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                'Nothing is imported until you say so. These words are kept, so the next file '
                'like this one is read without asking.',
                style: Type.small.copyWith(color: context.tones.ink2, height: 1.35),
              ),
              Row(
                children: [
                  Button('Import these rows', onPressed: file.rows.isEmpty ? null : onKeep),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The word for each thing a column can hold. Never the words a format file uses.
const labelWords = {
  ColumnLabel.nothing: 'Not used',
  ColumnLabel.day: 'Date',
  ColumnLabel.text: 'What it was',
  ColumnLabel.reference: 'The bank’s reference',
  ColumnLabel.amount: 'Amount',
  ColumnLabel.moneyIn: 'Money in',
  ColumnLabel.moneyOut: 'Money out',
  ColumnLabel.balance: 'Balance',
  ColumnLabel.currency: 'Currency',
  ColumnLabel.direction: 'In or out, such as CR or DR',
};
