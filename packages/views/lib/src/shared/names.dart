import 'package:ledger/ledger.dart';

import '../ledger/kind.dart';
import 'money.dart';
import 'pays_for.dart';
import 'words.dart';

/// The metadata of an account's open that holds the name a person gave it.
const nameKey = 'name';

/// A category, with the account that stands for it in the ledger.
typedef Category = ({String account, String name});

/// What people have before they make their own, as in most budgets. `Income:` is for money in.
const _starters = [
  'Expenses:Groceries',
  'Expenses:Eating-Out',
  'Expenses:Transport',
  'Expenses:Bills',
  'Expenses:Kids',
  'Expenses:Shopping',
  'Expenses:Household',
  'Expenses:Health',
  'Expenses:Travel',
  'Expenses:Books',
  'Expenses:Tax',
  tradeFees,
  'Income:Salary',
  'Income:Interest',
  dividendIncome,
  vestedShares,
  'Income:Other-Income',
];

/// The same for the ledger of a business.
const _companyStarters = [
  'Expenses:Cost-Of-Sales',
  'Expenses:Software-And-Hosting',
  'Expenses:Contractors',
  'Expenses:Salaries-And-CPF',
  'Expenses:Professional-Fees',
  'Expenses:Marketing',
  'Expenses:Travel',
  'Expenses:Meals-And-Entertainment',
  'Expenses:Office-And-Equipment',
  'Expenses:Rent',
  'Expenses:Insurance',
  'Expenses:Tax-And-Government-Fees',
  tradeFees,
  salesIncome,
  'Income:Interest',
  'Income:Other-Income',
  putInByOwner,
  paidToOwner,
];

/// What a business sells. A refund to a customer takes from it.
const salesIncome = 'Income:Sales';

/// What the owner of a business put in it and took out. The business earned or spent none of that.
const putInByOwner = 'Equity:Put-In-By-Owner', paidToOwner = 'Equity:Paid-To-Owner';
bool isOwnersMoney(String account) => account == putInByOwner || account == paidToOwner;

/// What a business owes its owner, because they lent it money or paid something for it. Unlike what they
/// [putInByOwner], it has to be paid back, so it is an account with a debt and not a category.
const loanFromOwner = 'Liabilities:Loan-From-Owner';

/// Income that nobody gets a refund of.
const _neverRefunded = {'Income:Interest', dividendIncome, vestedShares, 'Income:Other-Income'};

/// What accounts and categories are called on screen.
///
/// A bank account is “DBS •••• 1234” and `Expenses:Eating-Out` is “Eating out”, unless a person
/// gave it a name of their own.
class Names {
  Names._(this._names, this._units, this.categories, {required this.isCompany});

  /// With [among], as if there were no other accounts and categories but the usual ones. A name can
  /// depend on others: those that are alike are told apart, and a debt is called after what it is for.
  factory Names.of(Ledger ledger, {Set<String>? among}) {
    final isCompany = isOfCompany(ledger), starters = isCompany ? _companyStarters : _starters;
    bool has(String account) => among?.contains(account) ?? true;
    final banks = {
      for (final state in ledger.bankAccounts)
        if (has(state.name)) state.name: state.account,
    };
    final given = <String, String>{}, units = <String, String>{}, used = <String>{...banks.keys};
    for (final entry in ledger.entries) {
      switch (entry) {
        case Open(:final account, :final head) when has(account):
          used.add(account);
          if (head.meta[nameKey] case TextValue(:final text)) given[account] = text;
        case Commodity(:final currency, :final head):
          if (head.meta[nameOfCommodity] case TextValue(:final text)) units[currency] = text;
        case Transaction(:final postings):
          used.addAll([
            for (final posting in postings)
              if (has(posting.account)) posting.account,
          ]);
        default:
          break;
      }
    }
    final names = {
      for (final account in {...used, ...starters})
        account:
            given[account] ??
            switch (banks[account]) {
              final bank? => _bankName(account, bank, banks.values),
              null when isCompany && account == tradeFees => 'Bank and payment fees',
              // Files of the bank came later. The rest of what is filed here is from before them.
              null when banks.values.any((bank) => elsewhereAt(bank.bank) == account) =>
                '${_ownName(account)} without a file',
              null => _ownName(account),
            },
    };
    // Debts are called after what they pay for, unless somebody gave them a name.
    final paysFor = PaysFor.of(ledger.entries, among: has);
    final debts = {
      for (final account in names.keys)
        if (paysFor.thingOf(account) case final thing? when names.containsKey(thing))
          if (!given.containsKey(account)) account: thing,
    };
    _tellApart(names, {...given.keys, ...banks.keys, ...debts.keys});
    _nameDebts(names, debts, paysFor);
    final categories = [
      for (final account in {...starters, ...used.toList()..sort()})
        if (isCategory(account)) (account: account, name: names[account]!),
    ];
    return Names._(names, units, List.unmodifiable(categories), isCompany: isCompany);
  }

  /// Whether these are for the ledger of a business.
  final bool isCompany;

  /// By account.
  final Map<String, String> _names;

  /// Of investments, by the code that the ledger has for them.
  final Map<String, String> _units;

  /// Those to choose from: the usual ones first, then a person's own. Not those for what isn't
  /// sorted yet.
  final List<Category> categories;

  /// Whether what a business paid out can be a refund of what came in under [account].
  bool isRefunded(String account) =>
      isCompany && isWithin(account, 'Income') && !_neverRefunded.contains(account);

  /// Whether money that went out can be filed under a category. What came in can be under any, because
  /// it can also be money back.
  bool canBePaid(String account) =>
      isWithin(account, 'Expenses') || isRefunded(account) || isOwnersMoney(account);

  String of(String account) => _names[account] ?? _ownName(account);

  /// An amount of money, or units with the name of what they are.
  Money amount(Decimal amount, String unit) =>
      Money(amount, unit, called: currencySymbols.containsKey(unit) ? null : _units[unit]);

  /// The account for a category that a person writes, which may be new. Null if a name can't be made
  /// of it, such as for `?`.
  String? accountFor(String category, {bool isIncome = false}) {
    final wanted = category.trim().toLowerCase(), top = isIncome ? 'Income' : 'Expenses';
    for (final (:account, :name) in categories) {
      if (name.toLowerCase() == wanted && account.startsWith('$top:')) return account;
    }
    // “Kids’ school” is one account called Kids-School.
    final words = _letters.allMatches(category.replaceAll(RegExp('[’\']'), ''));
    if (words.isEmpty) return null;
    return '$top:${[for (final word in words) capital(word[0]!)].join('-')}';
  }
}

/// Whether an account says what money was for.
bool isCategory(String account) =>
    (account.startsWith('Expenses:') || account.startsWith('Income:') || isOwnersMoney(account)) &&
    account != expensesToReview &&
    account != incomeToReview;

/// Whether [account] is [above] or under it, as `Expenses:Food:Lunch` is under `Expenses:Food`.
bool isWithin(String account, String above) => account == above || account.startsWith('$above:');

/// Where cash is, unless a person calls it something else.
const cashAccount = 'Assets:Cash';

/// The accounts that hold a person's own money, or what they owe: those of bank files first, then
/// the others that are in use, and cash also before it is. So is what a business owes its owner.
Iterable<String> ownAccounts(Ledger ledger) {
  final closed = {for (final close in ledger.entries.whereType<Close>()) close.account};
  return {
    for (final state in ledger.bankAccounts) state.name,
    cashAccount,
    if (isOfCompany(ledger) && !closed.contains(loanFromOwner)) loanFromOwner,
    for (final open in ledger.entries.whereType<Open>())
      if (open.account.startsWith('Assets:') || open.account.startsWith('Liabilities:'))
        if (open.account != inTransit && open.account != elsewhere)
          if (!closed.contains(open.account)) open.account,
  };
}

/// Those of [all] that a person finds by typing: the ones whose name starts with it, then the ones
/// with a word that does.
List<T> foundBy<T>(String typed, Iterable<T> all, String Function(T) nameOf) {
  final wanted = typed.trim().toLowerCase();
  if (wanted.isEmpty) return const [];
  final named = [for (final one in all) (nameOf(one).toLowerCase(), one)];
  return [
    for (final (name, one) in named)
      if (name.startsWith(wanted)) one,
    for (final (name, one) in named)
      if (!name.startsWith(wanted) && name.contains(' $wanted')) one,
  ];
}

/// What a new category is called that a person types. Null if one of [names] is that already, or if
/// it isn't more than a letter.
String? newNameFrom(String typed, Iterable<String> names) {
  final name = typed.trim(), wanted = name.toLowerCase();
  final canBeMade = _longEnough.hasMatch(name) && !names.any((n) => n.toLowerCase() == wanted);
  return canBeMade ? capital(name) : null;
}

final _longEnough = RegExp(r'[\p{L}\p{Nd}].*[\p{L}\p{Nd}]', unicode: true);
final _letters = RegExp(r'[\p{L}\p{Nd}]+', unicode: true);
final _parts = RegExp(r'\p{Lu}{2,}(?!\p{Ll})|\p{Lu}?[^\p{Lu}-]+|\p{Lu}', unicode: true);

/// `EatingOut` and `Eating-Out` are “Eating out”. Letters like SRS stay as they are.
String _words(String part) {
  final words = [
    for (final match in _parts.allMatches(part))
      match[0]!.length > 1 && match[0] == match[0]!.toUpperCase()
          ? match[0]!
          : match[0]!.toLowerCase(),
  ];
  return capital(words.join(' '));
}

/// An account that still has the name from its bank file shows its bank and number. One with
/// another name, for example from a Beancount file, shows that.
String _bankName(String account, BankAccount bank, Iterable<BankAccount> all) {
  final BankAccount(bank: at, :number, :ledgerAccount, :label) = bank;
  if (!isWithin(account, ledgerAccount) && !account.startsWith('$ledgerAccount-')) {
    return _ownName(account);
  }
  // What kind it is, as in `Liabilities:UOB:Card`. Others are the bank's own names for what it sells,
  // such as MediSave and Simple Plus, and stay as the format writes them.
  final kind = [
    for (final part in ledgerAccount.split(':').skip(2))
      _kinds.contains(part) ? part.toLowerCase() : part.replaceAll('-', ' '),
  ];
  String lastFour(String number) =>
      number.length > 4 ? number.substring(number.length - 4) : number;
  final alike = all.where(
    (o) => o.ledgerAccount == ledgerAccount && lastFour(o.number) == lastFour(number),
  );
  // All that a person has at the CPF is under one number, which then says nothing.
  final atBank = all.where((o) => o.bank == at);
  final isShared =
      atBank.length > 1 &&
      alike.length == 1 &&
      atBank.every((o) => lastFour(o.number) == lastFour(number));
  return [
    at,
    ...kind,
    if (number.isNotEmpty && !isShared) alike.length > 1 ? number : '•••• ${lastFour(number)}',
    if (number.isEmpty && label.isNotEmpty) label,
  ].join(' ');
}

/// Kinds of account that are plain words, unlike a name such as MediSave.
const _kinds = {'Card', 'Loan', 'Securities'};

String _ownName(String account) => switch (account) {
  expensesToReview || incomeToReview => 'Not sorted yet',
  inTransit => 'On its way',
  elsewhere => 'Your own bank',
  _ when isElsewhere(account) => account.split(':').skip(2).join(' ').replaceAll('-', ' '),
  openingBalances => 'Before the first file',
  _ when isCategory(account) => _words(account.split(':').last),
  _ => switch (account.split(':')) {
    [final top] => _words(top),
    [_, final first, ...final rest] => [
      _words(first),
      for (final part in rest) _words(part).toLowerCase(),
    ].join(' '),
    _ => account,
  },
};

/// Calls each of [debts] after what it is for, as in “Bedok flat loan”.
void _nameDebts(Map<String, String> names, Map<String, String> debts, PaysFor paysFor) {
  final wanted = <String, List<String>>{};
  for (final MapEntry(key: debt, value: thing) in debts.entries) {
    final name = '${names[thing]}${paysFor.isNotDue(debt) ? ', not due yet' : ' loan'}';
    (wanted[name] ??= []).add(debt);
  }
  final taken = {
    for (final MapEntry(key: account, value: name) in names.entries)
      if (!debts.containsKey(account)) name.toLowerCase(),
  };
  for (final MapEntry(key: name, value: alike) in wanted.entries) {
    final isClear = alike.length == 1 && !taken.contains(name.toLowerCase());
    for (final debt in alike) {
      names[debt] = isClear ? name : '$name, ${names[debt]}';
    }
  }
}

/// Puts the part above it before a name that two accounts would share, as in “Home, other”. Those
/// that are [settled] stay.
void _tellApart(Map<String, String> names, Set<String> settled) {
  final uses = <String, List<String>>{};
  names.forEach((account, name) {
    if (!settled.contains(account) && account != expensesToReview && account != incomeToReview) {
      (uses[name.toLowerCase()] ??= []).add(account);
    }
  });
  for (final accounts in uses.values.where((accounts) => accounts.length > 1)) {
    for (final account in accounts) {
      final parts = account.split(':');
      if (parts.length < 2) continue;
      final above = _words(parts[parts.length - 2]), name = names[account]!;
      names[account] = '$above, ${name == name.toUpperCase() ? name : name.toLowerCase()}';
    }
  }
}
