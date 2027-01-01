import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isCurrency;

import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import 'kind.dart';
import 'now.dart';
import 'requests.dart';

/// What Beancount calls the currency that totals are in. A file can name several, the first counts.
const _currency = 'operating_currency';

/// How Fava, which shows Beancount files, writes when a financial year ends: `03-31`. The day is
/// always the last of the month here.
const _favaOption = 'fava-option', _yearEnd = 'fiscal-year-end';
final _yearEndId = IdMaker.of(['fiscal-year-end']);
final _monthAndDay = RegExp(r'^(0[1-9]|1[0-2])-\d\d$');

/// The currency that somebody chose for the totals of a business. Null if nobody did.
String? chosenCurrency(Ledger ledger) => ledger.settings
    .whereType<Option>()
    .where((option) => option.name == _currency && isCurrency(option.value))
    .firstOrNull
    ?.value;

/// The financial year of a business, which is the calendar year unless somebody said otherwise.
FinancialYear financialYearOf(Ledger ledger) => switch (_saidYearEnd(ledger)?.values) {
  [_, TextValue(:final text)] => FinancialYear(
    int.parse(_monthAndDay.firstMatch(text)?[1] ?? '12'),
  ),
  _ => FinancialYear.calendar,
};

Custom? _saidYearEnd(Ledger ledger) => ledger.entries
    .whereType<Custom>()
    .where(
      (entry) => switch (entry) {
        Custom(name: _favaOption, values: [TextValue(text: _yearEnd), TextValue()]) => true,
        _ => false,
      },
    )
    .lastOrNull;

/// What a person can say about the reports of a business.
class CompanySettings {
  const CompanySettings({
    required this.currency,
    required this.usual,
    required this.currencies,
    required this.year,
  });

  /// The currency they chose. Null if it is still the [usual] one.
  final String? currency;

  /// The currency that most accounts are in, which counts until they choose one.
  final String usual;

  /// Those to choose from. The ones in the ledger are first.
  final List<String> currencies;
  final FinancialYear year;
}

/// Null for a household, and for an empty ledger: whatever is said there would make it look as if it
/// had begun.
class CompanySettingsQuery extends LedgerQuery<CompanySettings?> {
  const CompanySettingsQuery();

  @override
  CompanySettings? answer(LedgerNow now) {
    final ledger = now.ledger;
    if (!isOfCompany(ledger) || _isEmpty(ledger)) return null;
    final chosen = chosenCurrency(ledger), assets = now.prices.assets;
    final used = {
      for (final account in ledger.bankAccounts) account.currency,
      for (final BookedTransaction(:postings) in ledger.book.transactions)
        for (final BookedPosting(:currency) in postings) currency,
    }.where((code) => isCurrency(code) && assets.isMoney(code)).toList()..sort();
    return CompanySettings(
      currency: chosen,
      usual: now.usualCurrency,
      currencies: [
        ...{...used, ...currencySymbols.keys, ?chosen},
      ],
      year: now.financialYear,
    );
  }
}

bool _isEmpty(Ledger ledger) => ledger.changes.hasNone('entry') && ledger.changes.hasNone('file');

/// Says which currency the totals of a business are in, and when its financial year ends. Every device
/// with the ledger gets that, and one undo takes it back.
class SaveCompanySettings extends LedgerChange<Message> {
  const SaveCompanySettings({required this.currency, required this.yearEnd, required this.today});

  /// Null for the one that most accounts are in.
  final String? currency;

  /// The last month of the year, from 1 to 12.
  final int yearEnd;
  final Day today;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final ledger = now.ledger, currency = this.currency;
    if (!isOfCompany(ledger) || _isEmpty(ledger)) {
      throw ArgumentError('Only a company that has something in its ledger has these.');
    }
    if (currency != null && !isCurrency(currency)) {
      throw ArgumentError('$currency isn’t a currency.');
    }
    final year = FinancialYear(yearEnd), before = _saidYearEnd(ledger);
    final isNewYear = year != now.financialYear, isNewCurrency = currency != chosenCurrency(ledger);
    final said = [
      if (isNewCurrency) 'Totals are in ${currency ?? now.usualCurrency}',
      if (isNewYear)
        isNewCurrency
            ? 'the financial year ends in ${year.endName}'
            : 'The financial year ends in ${year.endName}',
    ].join(', and ');
    if (said.isEmpty) return const Message('Nothing was changed');
    // The day of a leap year isn't in every one.
    final lastDay = Month(2030, yearEnd).last.iso.substring(5);
    final batch = ledger.save(
      said,
      [
        if (isNewYear)
          Custom(before?.head ?? Head(today, id: _yearEndId), _favaOption, [
            const TextValue(_yearEnd),
            TextValue(lastDay),
          ]),
      ],
      options: {if (isNewCurrency) _currency: currency},
    );
    return Message(said, undo: batch?.id);
  }
}
