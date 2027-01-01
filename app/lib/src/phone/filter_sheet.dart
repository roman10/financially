import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../transactions/filter_bar.dart' show ChangedFilter;
import 'phone_page.dart';
import 'phone_sheet.dart';

/// What of a filter is in its sheet. What is searched for has the field, and whose money it is has
/// its own place at the top of the page.
extension InSheet on TransactionFilter {
  int get count => [account, category, period, payeeOf].nonNulls.length + (isUnsorted ? 1 : 0);

  TransactionFilter get withoutSheet => TransactionFilter(search: search, whose: whose);
}

/// One thing that the list can be filtered by. Each of its [choices] has the filter it leads to.
class _Part {
  const _Part(this.name, this.all, {required this.without, required this.choices});

  /// “Month”
  final String name;

  /// “All months”, which is [without] it.
  final String all;
  final TransactionFilter without;
  final List<({String name, TransactionFilter to, bool isChosen})> choices;

  /// What it is now. Null if it is all of them, or something that [choices] don't know yet.
  String? get chosen => choices.where((choice) => choice.isChosen).firstOrNull?.name;

  static List<_Part> of(TransactionFilter filter, FilterChoices choices, Day today) {
    final FilterChoices(:accounts, :categories, :months, :periods, :payee) = choices;
    return [
      _Part(
        'Month',
        'All months',
        without: filter.withPeriod(null),
        choices: [
          for (final (:period, :name) in [
            ...periods,
            for (final month in months) (period: month.only, name: month.near(today)),
          ])
            (name: name, to: filter.withPeriod(period), isChosen: period == filter.period),
        ],
      ),
      _Part(
        'Account',
        'All accounts',
        without: filter.withAccount(null),
        choices: [
          for (final (:account, :name) in accounts)
            (name: name, to: filter.withAccount(account), isChosen: account == filter.account),
        ],
      ),
      _Part(
        'Category',
        'All categories',
        without: filter.withCategory(null),
        choices: [
          for (final (:account, :name) in categories)
            (name: name, to: filter.withCategory(account), isChosen: account == filter.category),
        ],
      ),
      // A transaction leads to its payee. There are too many to choose from here.
      if (payee != null && filter.payeeOf == payee.entryId)
        _Part(
          'Payee',
          'All payees',
          without: filter.withPayee(null),
          choices: [(name: payee.name, to: filter, isChosen: true)],
        ),
    ];
  }
}

/// Opens the sheet, and says how much is chosen there.
class FilterButton extends StatelessWidget {
  const FilterButton(this.filter, {required this.onChanged, super.key});
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onChanged;

  void _open(BuildContext context) {
    // The keyboard would be in the way, and come back afterwards.
    FocusScope.of(context).unfocus();
    // The sheet is above it.
    final App(:ledger, :today) = App.of(context);
    unawaited(showPhoneSheet<void>(context, (_) => _FilterSheet(filter, ledger, today, onChanged)));
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, count = filter.count;
    return Pressable(
      onPressed: () => _open(context),
      label: count == 0 ? 'Filter' : 'Filter, $count chosen',
      radius: Sizes.buttonRadius,
      builder: (context, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: count == 0 ? null : tones.chosen,
          border: Border.all(color: count == 0 ? tones.line2 : tones.chosen),
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              count == 0 ? 'Filter' : 'Filter, $count',
              style: count == 0 ? Type.name : Type.strong,
            ),
          ),
        ),
      ),
    );
  }
}

/// What is chosen in the sheet. A tap takes it away.
class FilterChips extends StatelessWidget {
  const FilterChips(this.filter, {required this.onChanged, super.key});
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final today = App.of(context).today;
    return LedgerBuilder(
      // Also asked while there is nothing to show, so that the sheet has all of it when it opens.
      query: FilterChoicesQuery(filter, today),
      builder: (context, choices) {
        final chips = [
          for (final part in _Part.of(filter, choices, today))
            if (part.chosen case final name?) _Chip(name, onPressed: () => onChanged(part.without)),
          if (filter.isUnsorted)
            _Chip('Not sorted', onPressed: () => onChanged(filter.withUnsorted(false))),
        ];
        if (chips.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(phoneEdge, 1, phoneEdge, 6),
          child: Wrap(spacing: 8, runSpacing: 8, children: chips),
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.name, {required this.onPressed});
  final String name;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Pressable(
      onPressed: onPressed,
      label: 'Remove filter: $name',
      radius: Sizes.buttonRadius,
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        decoration: BoxDecoration(
          color: tones.chosen,
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Flexible(
              child: Text(name, textWidthBasis: TextWidthBasis.longestLine, style: Type.strong),
            ),
            GlyphIcon(Glyph.cross, size: 14, color: tones.ink2),
          ],
        ),
      ),
    );
  }
}

/// Everything that the list can be filtered by. What is chosen counts at once, so that there is
/// nothing to confirm.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet(this.filter, this.ledger, this.today, this.onChanged);
  final TransactionFilter filter;
  final LedgerModel ledger;
  final Day today;
  final ValueChanged<TransactionFilter> onChanged;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late TransactionFilter _filter = widget.filter;

  /// The name of the part whose choices are shown. Null is all parts.
  String? _open;
  final _chosen = GlobalKey();

  void _show(TransactionFilter filter) {
    setState(() {
      _filter = filter;
      _open = null;
    });
    widget.onChanged(filter);
  }

  void _openPart(_Part part) {
    setState(() => _open = part.name);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // It can be far down.
      if (_chosen.currentContext case final chosen?) {
        unawaited(
          Scrollable.ensureVisible(
            chosen,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _open == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _open = null);
    },
    child: SafeArea(
      top: false,
      child: ConstrainedBox(
        // What is behind it stays in sight, so that it is clear where closing it leads.
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: LedgerBuilder(
          of: widget.ledger,
          query: FilterChoicesQuery(_filter, widget.today),
          builder: (context, choices) {
            final parts = _Part.of(_filter, choices, widget.today);
            final open = parts.where((part) => part.name == _open).firstOrNull;
            return AnimatedSize(
              duration: motion(context, 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                // Each starts at its top.
                key: ValueKey(open?.name),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  open == null ? _top() : _topOf(open),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: open == null
                            ? _all(parts, canSort: choices.hasUnsorted || _filter.isUnsorted)
                            : _choicesOf(open),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );

  /// One word that has to stay whole, however large the text is.
  static Widget _title(String text) => Semantics(
    header: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(text, maxLines: 1, style: Type.question),
    ),
  );

  Widget _top() => Padding(
    padding: const EdgeInsets.fromLTRB(22, 16, 12, 6),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        _title('Filter'),
        Pressable(
          onPressed: () => Navigator.of(context).pop(),
          builder: (context, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Text('Done', style: Type.label.copyWith(color: context.tones.lead)),
          ),
        ),
      ],
    ),
  );

  Widget _topOf(_Part part) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 16, 22, 6),
    child: Row(
      spacing: 2,
      children: [
        Pressable(
          onPressed: () => setState(() => _open = null),
          label: 'Back to all filters',
          builder: (context, _) =>
              const Padding(padding: EdgeInsets.all(12), child: GlyphIcon(Glyph.back, size: 20)),
        ),
        Expanded(child: _title(part.name)),
      ],
    ),
  );

  List<Widget> _all(List<_Part> parts, {required bool canSort}) => [
    for (final (i, part) in parts.indexed) ...[
      if (i > 0) const _Line(),
      _PartRow(part, onPressed: () => _openPart(part)),
    ],
    if (canSort) ...[
      const _Line(),
      _SwitchRow(
        'Only what isn’t sorted',
        isOn: _filter.isUnsorted,
        onPressed: () => _show(_filter.withUnsorted(!_filter.isUnsorted)),
      ),
    ],
    if (_filter.count > 0)
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextLink(
            'Clear all filters',
            isAlone: true,
            onPressed: () => _show(_filter.withoutSheet),
          ),
        ),
      ),
  ];

  List<Widget> _choicesOf(_Part part) => [
    for (final (:name, :to, :isChosen) in [
      (name: part.all, to: part.without, isChosen: part.chosen == null),
      ...part.choices,
    ])
      SheetChoice(
        key: isChosen ? _chosen : null,
        label: name,
        isSelected: isChosen,
        onPressed: () => isChosen ? setState(() => _open = null) : _show(to),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 24),
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Text(name, style: Type.name),
          ),
        ),
      ),
  ];
}

/// Between two rows, as wide as what they say.
class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Rule());
}

/// One of the parts and what it is now, with the way to its choices.
class _PartRow extends StatelessWidget {
  const _PartRow(this.part, {required this.onPressed});
  final _Part part;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, isLarge = hasLargeText(context);
    final _Part(:name, :all, :chosen) = part;
    final title = Text(name, style: Type.name);
    final value = Text(
      chosen ?? all,
      textAlign: isLarge ? TextAlign.start : TextAlign.end,
      style: chosen == null ? Type.body.copyWith(color: tones.ink2) : Type.strong,
    );
    return _SheetRow(
      onPressed: onPressed,
      label: '$name: ${chosen ?? all}',
      end: GlyphIcon(Glyph.forward, size: 14, color: tones.ink3),
      child: isLarge
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, value])
          : Row(
              spacing: 16,
              children: [
                title,
                Expanded(child: value),
              ],
            ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.name, {required this.isOn, required this.onPressed});
  final String name;
  final bool isOn;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return MergeSemantics(
      child: Semantics(
        toggled: isOn,
        child: _SheetRow(
          onPressed: onPressed,
          label: name,
          end: AnimatedContainer(
            duration: motion(context, 160),
            curve: Curves.easeOut,
            width: 46,
            height: 28,
            padding: const EdgeInsets.all(4),
            alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: isOn ? tones.lead : tones.sunk,
              border: Border.all(color: isOn ? tones.lead : tones.line2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOn ? tones.onLead : tones.ink3,
              ),
              child: const SizedBox.square(dimension: 18),
            ),
          ),
          child: Text(name, style: Type.name),
        ),
      ),
    );
  }
}

/// A row to press, with a sign at its end.
class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.onPressed,
    required this.label,
    required this.child,
    required this.end,
  });
  final VoidCallback onPressed;
  final String label;
  final Widget child, end;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    label: label,
    radius: 12,
    builder: (context, _) => Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Row(
        spacing: 8,
        children: [
          Expanded(child: child),
          end,
        ],
      ),
    ),
  );
}
