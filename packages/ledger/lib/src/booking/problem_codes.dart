/// Every problem code working out a ledger can report. Never change one: callers match on them.
abstract final class BookProblem {
  // Amounts that don't work out
  static const notBalanced = 'not-balanced';
  static const severalAmountsMissing = 'several-amounts-missing';
  static const amountNotSolvable = 'amount-not-solvable';
  static const currencyUnclear = 'currency-unclear';
  static const totalPriceWithoutAmount = 'total-price-without-amount';
  static const priceMissingAtCost = 'price-missing-at-cost';
  static const costPriceCurrenciesDiffer = 'cost-price-currencies-differ';
  static const negativePrice = 'negative-price';
  static const negativeCost = 'negative-cost';
  static const zeroAmountAtCost = 'zero-amount-at-cost';

  // Sales that don't match what is held
  static const noMatchingLot = 'no-matching-lot';
  static const ambiguousLots = 'ambiguous-lots';
  static const notEnoughHeld = 'not-enough-held';
  static const averageNotSupported = 'average-not-supported';
  static const mergeNotSupported = 'merge-not-supported';

  // Balances and pads
  static const balanceWrong = 'balance-wrong';
  static const balancesDisagree = 'balances-disagree';
  static const tradesDisagree = 'trades-disagree';
  static const unitsWrong = 'units-wrong';
  static const fileDoesNotAddUp = 'file-does-not-add-up';
  static const padUnused = 'pad-unused';
  static const padAtCost = 'pad-at-cost';

  // Accounts and commodities
  static const accountNotOpen = 'account-not-open';
  static const accountUsedBeforeOpen = 'account-used-before-open';
  static const accountUsedAfterClose = 'account-used-after-close';
  static const accountOpenedTwice = 'account-opened-twice';
  static const accountClosedTwice = 'account-closed-twice';
  static const accountTypeUnknown = 'account-type-unknown';
  static const currencyNotAllowed = 'currency-not-allowed';
  static const commodityDeclaredTwice = 'commodity-declared-twice';
  static const bookingMethodUnknown = 'booking-method-unknown';

  // Things that are kept but have no effect here
  static const optionInvalid = 'option-invalid';
  static const pluginIgnored = 'plugin-ignored';
  static const settingIgnored = 'setting-ignored';
  static const entryIgnored = 'entry-ignored';
}
