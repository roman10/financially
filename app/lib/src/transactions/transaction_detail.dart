import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../agents/words.dart';
import '../screen.dart';
import 'category_picker.dart';
import 'filter_bar.dart' show ChangedFilter;
import 'ledger_part.dart';
import 'split_form.dart';

/// All about the chosen transaction: what it was for, which can be changed here, and the lines it
/// came from.
class TransactionDetailView extends StatefulWidget {
  const TransactionDetailView(
    this.detail, {
    required this.isPicking,
    required this.onPicking,
    required this.showsLedger,
    required this.onDeleted,
    required this.shown,
    required this.onMore,
    this.suggestion,
    super.key,
  });
  final TransactionDetail detail;

  /// Whether the person is choosing another category.
  final bool isPicking;
  final ValueChanged<bool> onPicking;
  final bool showsLedger;
  final VoidCallback onDeleted;

  /// What the list beside it shows, which it doesn't have to lead to. Null if there is none.
  final TransactionFilter? shown;

  /// Shows others that are like it in some way.
  final ValueChanged<TransactionFilter> onMore;

  /// What it surely was for, if nobody has said so yet.
  final Category? suggestion;

  @override
  State<TransactionDetailView> createState() => _TransactionDetailViewState();
}

class _TransactionDetailViewState extends State<TransactionDetailView> {
  /// What the person just chose. The ledger can need a second, and it would look as if nothing
  /// happened.
  String? _chosen;

  /// Whether the person is splitting it between categories.
  bool _isSplitting = false;

  @override
  void didUpdateWidget(TransactionDetailView old) {
    super.didUpdateWidget(old);
    // Return opens the categories again.
    if (widget.detail.entryId != old.detail.entryId || widget.isPicking && !old.isPicking) {
      _isSplitting = false;
    }
    if (widget.detail != old.detail) _chosen = null;
  }

  Future<void> _file(FileUnder change, String name) async {
    setState(() => _chosen = name);
    widget.onPicking(false);
    final said = await App.of(context).ledger.change(change);
    // Nothing changed, so no new answer comes.
    if (mounted && said?.undo == null) setState(() => _chosen = null);
  }

  Future<void> _delete() async {
    final TransactionDetailView(:detail, :onDeleted) = widget;
    final said = await App.of(context).ledger.change(DeleteTyped(detail.entryId));
    if (mounted && said != null) onDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail, tones = context.tones, app = App.of(context);
    final TransactionDetail(:title, :note, :question, :sources, :typed, :match) = detail;
    final quiet = TextStyle(color: tones.ink3);
    return ListView(
      key: PageStorageKey('transaction ${detail.entryId}'),
      padding: EdgeInsets.fromLTRB(22, 22, 22, max(90, MediaQuery.paddingOf(context).bottom + 28)),
      children: [
        Semantics(
          header: true,
          child: Text(title.isEmpty ? 'No name' : title, style: type(19, weight: 600, height: 1.2)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(detail.amount, style: type(29, weight: 620, spacing: -0.02, height: 1.3)),
          ),
        ),
        Text(detail.where, style: quiet),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(note, style: quiet),
          ),
        if (detail.byAgent case final change?)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: _Said(
              hideAmountsIn(byAgentInWords(change)),
              'Undo',
              onPressed: () => unawaited(app.ledger.change(TakeBack(change.batchId))),
            ),
          ),
        if (question != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 8),
            child: Text(
              'It may be the same money as another transaction.',
              style: TextStyle(color: tones.ink2),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Button(
              'Answer in Review',
              isQuiet: true,
              onPressed: () => app.places.open(question),
            ),
          ),
        ],
        DetailHeading(detail.heading),
        if (detail.split case final split? when _isSplitting)
          SplitForm(
            split,
            key: ValueKey(split.entryId),
            onDone: () {
              setState(() => _isSplitting = false);
              // The arrow keys go through the list again.
              widget.onPicking(false);
            },
          )
        else ...[
          ..._parts(detail),
          if (detail.split case final split?)
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                split.isDone ? 'Change the split' : 'Split it between categories',
                onPressed: () {
                  widget.onPicking(false);
                  setState(() => _isSplitting = true);
                },
              ),
            ),
        ],
        ..._more(detail),
        if (widget.showsLedger) LedgerPart(detail),
        const DetailHeading('Where this came from'),
        for (final source in sources) SourceCard(source),
        if (typed != null)
          _Paper(
            title: Text(typed.title, style: TextStyle(color: tones.ink2)),
            text: title,
            amount: typed.amount,
          ),
        if (match != null)
          _Said(
            match.isTransfer
                ? 'These are the two sides of one transfer.'
                : 'What you typed and this line are the same.',
            'Separate them',
            onPressed: () => unawaited(app.ledger.change(Separate(match.entryId, match.otherId))),
          ),
        if (detail.canDelete)
          Align(
            alignment: Alignment.centerLeft,
            child: TextLink('Delete', onPressed: () => unawaited(_delete())),
          ),
      ],
    );
  }

  Iterable<Widget> _more(TransactionDetail detail) sync* {
    final shown = widget.shown?.withWhose(const Everyone());
    // All of a payee are alike, whichever led there.
    final isPayee = shown?.payeeOf != null && shown == TransactionFilter(payeeOf: shown!.payeeOf);
    final more = [
      for (final one in detail.more)
        if (one.filter != shown && !(isPayee && one.filter.payeeOf != null)) one,
    ];
    if (more.isEmpty) return;
    yield const DetailHeading('See more');
    yield Wrap(
      spacing: 6,
      runSpacing: isPhone(context) ? 0 : 6,
      children: [
        for (final (:name, :filter) in more) LinkChip(name, onPressed: () => widget.onMore(filter)),
      ],
    );
  }

  Iterable<Widget> _parts(TransactionDetail detail) sync* {
    // Read here and not in the loop: Dart before 3.14 reads a promoted variable's field ahead of the
    // loop, also when it is null, and the garbage collector then crashes on what it got
    // (dart-lang/sdk#63413).
    final filed = detail.filed, isUnsorted = filed?.isUnsorted ?? false;
    final picking = widget.isPicking || isUnsorted;
    for (final (i, (name, amount)) in detail.parts.indexed) {
      final canChange = filed != null && i == detail.changeable;
      yield Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: canChange
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: _FiledUnder(
                        _chosen ?? name,
                        isOpen: picking && _chosen == null,
                        onPressed: () => widget.onPicking(!widget.isPicking),
                      ),
                    )
                  : Text(name),
            ),
            Text(amount),
          ],
        ),
      );
      if (canChange && picking && _chosen == null) {
        yield CategoryPicker(
          filed: filed,
          // An unsorted one shows it at once, but the keyboard stays in the list until Return.
          takesFocus: widget.isPicking,
          suggestion: widget.suggestion,
          onPicked: (change, name) => unawaited(_file(change, name)),
          onClose: () => widget.onPicking(false),
        );
      }
    }
  }
}

/// The category, which opens the others.
class _FiledUnder extends StatelessWidget {
  const _FiledUnder(this.name, {required this.isOpen, required this.onPressed});
  final String name;

  /// Whether the others are below it.
  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => LinkChip(
    name,
    label: '$name, change',
    sign: Glyph.down,
    isTurned: isOpen,
    hasEdge: true,
    onPressed: onPressed,
  );
}

/// A line of a file, on the bank's paper.
class SourceCard extends StatelessWidget {
  const SourceCard(this.source, {super.key});
  final TransactionSource source;

  @override
  Widget build(BuildContext context) {
    final (:title, :fileName, :place, :text, :amount) = source;
    return _Paper(
      title: Tooltip(
        message: fileName,
        excludeFromSemantics: true,
        child: Text(title, style: TextStyle(color: context.tones.ink2)),
      ),
      link: TextLink(
        'Open',
        sign: Glyph.forward,
        label: 'Open $title',
        onPressed: () => App.of(context).places.open(place),
      ),
      text: text,
      amount: amount,
    );
  }
}

class _Paper extends StatelessWidget {
  const _Paper({required this.title, this.link, required this.text, required this.amount});
  final Widget title;
  final Widget? link;
  final String text, amount;

  Widget _written() => switch (amount) {
    // The line as it is in the file.
    '' when Money.isHidden => const Text(hiddenText),
    '' => Text(text, style: Type.code),
    _ => Text(hideAmountsIn(text)),
  };

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: title),
              ),
              ?link,
            ],
          ),
          BankPaper(
            child: Row(
              spacing: 12,
              children: [
                Expanded(child: _written()),
                if (amount.isNotEmpty) Highlight(child: Text(amount)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// What the app takes for true or an agent did, and how to say that it isn't so.
class _Said extends StatelessWidget {
  const _Said(this.text, this.no, {required this.onPressed});
  final String text, no;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      Text(text, style: TextStyle(color: context.tones.ink2)),
      TextLink(no, label: '$text $no', onPressed: onPressed),
    ],
  );
}
