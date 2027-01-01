import '../day.dart';
import '../model.dart';
import 'booked.dart';
import 'problem_codes.dart';
import 'rules.dart';

/// Checks that accounts and commodities are declared properly and used as declared. [entries] and
/// the [transactions] they led to must be in order.
void checkAccounts(
  List<Entry> entries,
  List<BookedTransaction> transactions,
  Rules rules,
  List<Problem> problems,
) {
  void report(String code, String message, Entry entry) =>
      problems.add(Problem(code, message, entry: entry));

  // If an account is opened twice, Beancount holds balances to the first list of currencies and
  // transactions to the last.
  final firstOpen = <String, Open>{};
  final lastCurrencies = <String, List<String>>{};
  for (final open in entries.whereType<Open>()) {
    firstOpen.putIfAbsent(open.account, () => open);
    if (open.currencies.isNotEmpty) lastCurrencies[open.account] = open.currencies;
  }

  final opened = <String>{}, closed = <String>{};
  final closedSince = <String, Day>{};
  final commodities = <String>{};
  final stated = <(Day, String, String), Balance>{};
  var next = 0;

  for (final entry in entries) {
    final postings = <BookedPosting>[];
    for (; next < transactions.length && transactions[next].entry == entry; next++) {
      postings.addAll(transactions[next].postings);
    }

    for (final account in _accountsIn(entry, postings)) {
      if (!rules.accountTypes.contains(account.split(':').first)) {
        report(
          BookProblem.accountTypeUnknown,
          '$account must start with one of ${rules.accountTypes.join(', ')}.',
          entry,
        );
      }
      if (entry is Open) continue;
      final open = firstOpen[account], closeDay = closedSince[account];
      if (open == null) {
        report(BookProblem.accountNotOpen, '$account is used but never opened.', entry);
      } else if (!opened.contains(account)) {
        report(
          BookProblem.accountUsedBeforeOpen,
          '$account is used before it opens on ${open.day.iso}.',
          entry,
        );
      } else if (closeDay != null && (entry is Transaction || entry is Pad)) {
        // Balances, notes and documents may still follow a closed account.
        report(
          BookProblem.accountUsedAfterClose,
          '$account is used after it closed on ${closeDay.iso}.',
          entry,
        );
      }
    }

    void checkCurrency(String account, String currency, List<String>? allowed) {
      if (allowed == null || allowed.isEmpty || allowed.contains(currency)) return;
      report(
        BookProblem.currencyNotAllowed,
        '$account may only hold ${allowed.join(', ')}, not $currency.',
        entry,
      );
    }

    for (final (account, currency) in {for (final p in postings) (p.account, p.currency)}) {
      checkCurrency(account, currency, lastCurrencies[account]);
    }

    switch (entry) {
      case Open(:final account):
        if (!opened.add(account)) {
          report(BookProblem.accountOpenedTwice, '$account was already opened.', entry);
        }
        closedSince.remove(account);
      case Close(:final account, :final day):
        if (!closed.add(account)) {
          report(BookProblem.accountClosedTwice, '$account was already closed.', entry);
        }
        closedSince[account] = day;
      case Commodity(:final currency):
        if (!commodities.add(currency)) {
          report(
            BookProblem.commodityDeclaredTwice,
            'The commodity $currency was already declared.',
            entry,
          );
        }
      case Balance(:final day, :final account, :final currency, :final number):
        checkCurrency(account, currency, firstOpen[account]?.currencies);
        final first = stated.putIfAbsent((day, account, currency), () => entry);
        if (first.number != number) {
          report(
            BookProblem.balancesDisagree,
            '$account has two different $currency balances on the same day.',
            entry,
          );
        }
      default:
        break;
    }
  }
}

Set<String> _accountsIn(Entry entry, List<BookedPosting> postings) => switch (entry) {
  Transaction() => {for (final posting in postings) posting.account},
  Pad(:final account, :final from) => {account, from},
  Open(:final account) ||
  Close(:final account) ||
  Balance(:final account) ||
  Note(:final account) ||
  Document(:final account) => {account},
  Commodity() || Price() || Event() || Query() || Custom() || Raw() => const {},
};
