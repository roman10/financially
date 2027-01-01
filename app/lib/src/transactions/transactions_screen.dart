import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../accounts/whose_switch.dart';
import '../entry/entry_line.dart';
import '../screen.dart';
import 'filter_bar.dart';
import 'ledger_switch.dart';
import 'transaction_detail.dart';
import 'transaction_list.dart';
import 'transactions_export.dart';

/// Every transaction, what they are filtered by, and all about the chosen one.
///
/// Another screen opens it with a [TransactionsPlace] that has a filter, or the id of a
/// transaction, or both. Without an id the first one is chosen.
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen(this.place, {super.key});
  final TransactionsPlace place;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  late final _search = TextEditingController(text: _filter.search);
  final _list = FocusNode(debugLabel: 'Transactions');
  bool _isPicking = false;

  /// What the detail is about, as the list has it.
  TransactionRow? _chosen;
  late bool _showsLedger = _storage?.readState(context, identifier: _ledgerView) == true;

  static const _ledgerView = 'Ledger view';
  PageStorageBucket? get _storage => PageStorage.maybeOf(context);
  TransactionFilter get _filter => widget.place.filter;
  Places get _places => App.of(context).places;

  @override
  void didUpdateWidget(TransactionsScreen old) {
    super.didUpdateWidget(old);
    if (_filter.search != _search.text) _search.text = _filter.search;
    final wasFirst = old.place.entryId == null;
    if (!wasFirst && widget.place.entryId != old.place.entryId || _filter != old.place.filter) {
      _isPicking = false;
    }
    if (old.place.isAdding && !widget.place.isAdding) _list.requestFocus();
  }

  @override
  void dispose() {
    _search.dispose();
    _list.dispose();
    super.dispose();
  }

  void _show(TransactionFilter filter, {String? entryId, bool? isAdding}) => _places.replace(
    TransactionsPlace(
      filter: filter,
      entryId: entryId,
      isAdding: isAdding ?? widget.place.isAdding,
    ),
  );

  void _choose(TransactionRow row) => _show(_filter, entryId: row.entryId);

  /// Wherever the keyboard is, because the detail says so.
  void _acceptChosen() {
    if (_chosen case final row? when row.suggestion != null) unawaited(_accept(row));
  }

  Future<bool> _accept(TransactionRow row) async {
    if (_isPicking) setState(() => _isPicking = false);
    _choose(row);
    final change = FileUnder([row.entryId], row.suggestion!.account);
    return (await App.of(context).ledger.change(change))?.undo != null;
  }

  void _chooseBeside(String id, List<TransactionRow> rows) {
    final after = rows.skipWhile((row) => !row.isAbout(id)).skip(1).firstOrNull;
    final before = rows.takeWhile((row) => !row.isAbout(id)).lastOrNull;
    _show(_filter, entryId: (after ?? before)?.entryId);
    _list.requestFocus();
  }

  /// A filter was chosen, so the arrow keys belong to the list again.
  void _filterBy(TransactionFilter filter, {String? entryId}) {
    _show(filter, entryId: entryId);
    _list.requestFocus();
  }

  void _pick(bool isPicking, String id) {
    setState(() => _isPicking = isPicking);
    // The first one is no longer the first if a new category takes it out of the list.
    if (widget.place.entryId == null) _show(_filter, entryId: id);
    if (!isPicking) _list.requestFocus();
  }

  void _showLedger(bool isOn) {
    setState(() => _showsLedger = isOn);
    _storage?.writeState(context, isOn, identifier: _ledgerView);
  }

  /// With less than this for the bar at the top, the search is narrower, so that a long name fits too.
  static const _wide = 960.0, _exportRoom = 66.0;

  @override
  Widget build(BuildContext context) {
    final App(:search, :today) = App.of(context);
    final TransactionsPlace(:filter, :entryId, :isAdding) = widget.place;
    return CallbackShortcuts(
      bindings: {CommandKey.and(LogicalKeyboardKey.enter): _acceptChosen},
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, space) => TopBar(
              'Transactions',
              children: [
                WhoseSwitch(
                  filter.whose,
                  // There is a lot beside it.
                  most: 0,
                  onChanged: (whose) => _filterBy(filter.withWhose(whose), entryId: entryId),
                ),
                CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.arrowDown): _list.requestFocus,
                  },
                  child: SearchField(
                    label: 'Search',
                    controller: _search,
                    focusNode: search,
                    width: space.maxWidth < _wide ? 230 - TopBar.eyeRoom - _exportRoom : 230,
                    onChanged: (text) => _show(filter.withSearch(text)),
                  ),
                ),
                Button(
                  'Add',
                  isQuiet: true,
                  onPressed: () => _show(filter, entryId: entryId, isAdding: true),
                ),
                TransactionsExport(filter),
                LedgerSwitch(isOn: _showsLedger, onChanged: _showLedger),
              ],
            ),
          ),
          Expanded(
            child: LedgerBuilder(
              query: TransactionsQuery(filter, today: today),
              builder: (context, list) {
                final chosen = entryId ?? list.rows.firstOrNull?.entryId;
                _chosen = chosen == null
                    ? null
                    : list.rows.where((row) => row.isAbout(chosen)).firstOrNull;
                return ResizableSplit(
                  list: _listColumn(list, chosen),
                  detail: chosen == null ? const SizedBox.shrink() : _detailOf(chosen, list),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _listColumn(TransactionList list, String? chosen) {
    final TransactionsPlace(:filter, :entryId, :isAdding) = widget.place;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isAdding)
          Padding(
            // So that the filters below it stay as they are when it comes and goes.
            key: const ValueKey('entry'),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
            child: EntryLine(onClose: () => _show(filter, entryId: entryId, isAdding: false)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: FilterBar(filter: filter, onChanged: _filterBy),
        ),
        if (list.about case final about? when !_isInVain(list))
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: _About(
              about,
              filter: list.filter,
              onShowAll: () => _filterBy(filter.cleared, entryId: entryId),
            ),
          ),
        if (list.filter == TransactionFilter(isUnsorted: list.filter.isUnsorted))
          _Suggestions(list.rows.where((row) => row.suggestion != null).length),
        Expanded(
          child: Stack(
            children: [
              TransactionListView(
                list: list,
                chosen: chosen,
                focusNode: _list,
                autofocus: !isAdding,
                onChosen: _choose,
                onAccepted: _accept,
                onReturn: () => chosen == null ? null : _pick(true, chosen),
                onSlash: App.of(context).search.requestFocus,
              ),
              if (list.rows.isEmpty)
                _Nothing(
                  list.filter,
                  onShowAll: _isInVain(list) ? () => _filterBy(filter.cleared) : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// A search that finds nothing needs no heading above the words that say so.
  static bool _isInVain(TransactionList list) =>
      list.rows.isEmpty && list.filter.search.trim().isNotEmpty;

  Widget _detailOf(String id, TransactionList list) => LedgerBuilder(
    query: TransactionDetailQuery(id, today: App.of(context).today),
    builder: (context, detail) => detail == null
        ? const EmptyState(title: 'It isn’t in the ledger any more')
        : TransactionDetailView(
            detail,
            isPicking: _isPicking,
            onPicking: (isPicking) => _pick(isPicking, id),
            showsLedger: _showsLedger,
            onDeleted: () => _chooseBeside(id, list.rows),
            shown: list.filter,
            // It stays chosen, to be found again among the others.
            onMore: (filter) => _places.open(
              TransactionsPlace(filter: filter.withWhose(_filter.whose), entryId: id),
            ),
            suggestion: _chosen?.suggestion,
          ),
  );
}

/// How many categories are suggested, and where they can be taken all at once.
class _Suggestions extends StatelessWidget {
  const _Suggestions(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => count < 2
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
          child: Wrap(
            spacing: 10,
            children: [
              Text(
                '${counted(count, 'transaction has', 'transactions have')} a suggested category.',
                style: TextStyle(color: context.tones.ink2),
              ),
              TextLink(
                'Accept them together',
                sign: Glyph.forward,
                onPressed: () => App.of(context).places.open(const ReviewPlace.everywhere()),
              ),
            ],
          ),
        );
}

/// What the filter shows, and the way back to everything.
class _About extends StatelessWidget {
  const _About(this.about, {required this.filter, required this.onShowAll});
  final AboutFilter about;

  final TransactionFilter filter;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final AboutFilter(:title, :text, :missing) = about;
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: type(15, weight: 620))),
                Text(text, style: TextStyle(color: context.tones.ink2)),
                if (missing != null) Text(missing, style: TextStyle(color: context.tones.gap)),
                if (filter.accountPlace case final place?)
                  TextLink(
                    'See the account',
                    sign: Glyph.forward,
                    onPressed: () => App.of(context).places.open(place),
                  ),
              ],
            ),
          ),
          Button('Show all', isQuiet: true, onPressed: onShowAll),
        ],
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.filter, {this.onShowAll});
  final TransactionFilter filter;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            filter.search.trim().isEmpty
                ? filter.isEmpty
                      ? 'No transactions yet'
                      : 'No transactions here'
                : 'No transactions match “${filter.search.trim()}”',
            textAlign: TextAlign.center,
            style: Type.heading,
          ),
          if (filter.search.trim().isNotEmpty)
            Text(
              'Try a payee, a category, “over 100” or “last month”.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.tones.ink2),
            ),
          if (onShowAll != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Button('Show all', isQuiet: true, onPressed: onShowAll),
            ),
        ],
      ),
    ),
  );
}
