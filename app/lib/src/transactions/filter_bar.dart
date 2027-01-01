import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The same filter with one part changed.
extension ChangedFilter on TransactionFilter {
  /// All about the account that it shows, still for the same person. Null if it shows none.
  AccountsPlace? get accountPlace =>
      account == null ? null : AccountsPlace(account: account, whose: whose);

  TransactionFilter withAccount(String? account) => _with(account: () => account);
  TransactionFilter withCategory(String? category) =>
      _with(category: () => category, isAsInReport: false);
  TransactionFilter withPeriod(MonthRange? period) => _with(period: () => period);
  TransactionFilter withPayee(String? entryId) => _with(payeeOf: () => entryId);
  TransactionFilter withSearch(String search) => _with(search: search);
  TransactionFilter withUnsorted(bool isUnsorted) => _with(isUnsorted: isUnsorted);
  TransactionFilter withWhose(Whose whose) => _with(whose: whose);

  /// Without anything that narrows the list. It stays about the same person, unless there was nothing
  /// else to take away.
  TransactionFilter get cleared {
    final theirs = TransactionFilter(whose: whose);
    return this == theirs ? const TransactionFilter() : theirs;
  }

  /// What can be null is given by a function, so that null can be said too.
  TransactionFilter _with({
    String? Function()? account,
    String? Function()? category,
    MonthRange? Function()? period,
    String? Function()? payeeOf,
    bool? isUnsorted,
    String? search,
    Whose? whose,
    bool? isAsInReport,
  }) => TransactionFilter(
    account: account == null ? this.account : account(),
    category: category == null ? this.category : category(),
    period: period == null ? this.period : period(),
    payeeOf: payeeOf == null ? this.payeeOf : payeeOf(),
    isUnsorted: isUnsorted ?? this.isUnsorted,
    search: search ?? this.search,
    whose: whose ?? this.whose,
    isAsInReport: isAsInReport ?? this.isAsInReport,
  );
}

/// The one payee that the list is about, which a transaction leads to. There are too many to choose
/// from here.
class PayeeChoice extends StatelessWidget {
  const PayeeChoice(this.payee, {required this.onCleared, super.key});
  final ({String entryId, String name}) payee;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) => ChoiceMenu(
    label: 'Payee',
    all: 'All payees',
    closed: 'Payee',
    chosen: payee.entryId,
    choices: [(payee.entryId, payee.name)],
    onChosen: (entryId) => entryId == null ? onCleared() : null,
  );
}

/// What to show: the account, the category, the months, and what isn't sorted.
class FilterBar extends StatelessWidget {
  const FilterBar({required this.filter, required this.onChanged, super.key});
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onChanged;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: FilterChoicesQuery(filter, App.of(context).today),
    waiting: const SizedBox(height: 30),
    builder: (context, choices) {
      final FilterChoices(:accounts, :categories, :months, :periods, :hasUnsorted, :payee) =
          choices;
      final TransactionFilter(:account, :category, :period, :isUnsorted) = filter;
      final today = App.of(context).today;
      // Only a chosen name can be long, and “All categories” has to be readable beside it.
      Widget fit(Object? chosen, Widget menu) => chosen == null ? menu : Flexible(child: menu);
      // In a narrow list, what isn't sorted goes below the menus.
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (payee != null)
                Flexible(
                  child: PayeeChoice(payee, onCleared: () => onChanged(filter.withPayee(null))),
                ),
              fit(
                account,
                ChoiceMenu(
                  label: 'Account',
                  all: 'All accounts',
                  chosen: account,
                  choices: [for (final (:account, :name) in accounts) (account, name)],
                  onChosen: (account) => onChanged(filter.withAccount(account)),
                ),
              ),
              fit(
                category,
                ChoiceMenu(
                  label: 'Category',
                  all: 'All categories',
                  chosen: category,
                  choices: [for (final (:account, :name) in categories) (account, name)],
                  onChosen: (category) => onChanged(filter.withCategory(category)),
                ),
              ),
              fit(
                period,
                ChoiceMenu(
                  label: 'Period',
                  all: 'All months',
                  chosen: period,
                  choices: [
                    for (final (:period, :name) in periods) (period, name),
                    for (final month in months) (month.only, month.near(today)),
                  ],
                  onChosen: (period) => onChanged(filter.withPeriod(period)),
                ),
              ),
            ],
          ),
          if (hasUnsorted || isUnsorted)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Choice(
                'Not sorted yet',
                isSelected: isUnsorted,
                onPressed: () => onChanged(filter.withUnsorted(!isUnsorted)),
              ),
            ),
        ],
      );
    },
  );
}
