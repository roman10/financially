import '../bank/app_accounts.dart';
import '../bank/bank_row.dart';
import '../bank/conversions.dart';
import '../bank/matches.dart';
import '../bank/results.dart';
import '../bank/transfers.dart' show mostDaysToCard, namesWhole;
import '../bank/typed_entries.dart';
import '../decimal.dart';
import '../investments/units.dart';
import '../investments/unsaid_money.dart';
import '../model.dart';
import 'bank_text.dart';
import 'suggest.dart';

/// What an entry did to an account that is a person's own, such as one at a bank.
class Movement {
  const Movement(
    this.entry, {
    required this.account,
    required this.amount,
    required this.currency,
    this.bankText,
  });
  final Transaction entry;
  final String account, currency;

  /// Negative if money left [account].
  final Decimal amount;

  /// What the bank wrote, also if a person has changed that in [entry]. Null if this isn't a bank's
  /// row but something that a person entered, or that came with a Beancount file.
  final String? bankText;
  bool get isAtBank => bankText != null;

  /// Where the rest of the entry says that the money went or came from.
  Set<String> get others => {
    for (final p in entry.postings)
      if (p.account != account) p.account,
  };
}

/// Something that only a person can tell.
sealed class Question {
  const Question(this.about);

  /// No two questions are about one entry.
  final Movement about;
}

/// Which entry is about the same money? Answer with [Ledger.sayTheSame] for one of the
/// [candidates], or with [Ledger.sayNotTheSame] for all of them.
///
/// A candidate can be in more than one of these. It is never what another question is about.
class WhichEntry extends Question {
  const WhichEntry(this.kind, super.about, this.candidates);
  final MatchKind kind;
  final List<Movement> candidates;
}

/// What was the money for? Answer with [Ledger.categorise], also to accept the [suggestion].
///
/// For a side of a transfer it is only about what didn't arrive, such as a fee.
class WhatFor extends Question {
  const WhatFor(super.about, this.suggestion);

  /// Null if nothing that a person chose before is close enough, and it doesn't pay a loan or a card.
  final Suggestion? suggestion;
}

/// The questions about the entries of a ledger, and what follows from the answers.
class Review {
  /// [_entries] are those that count, and [_open] the accounts for what nobody has settled.
  /// [_moneyOfEvents] has the ids of those for the money of what happened to investments, and
  /// [_filedByAgents] of those that an AI app was the last to change.
  Review(
    this._entries,
    this._matches,
    this._open, {
    required this._moneyOfEvents,
    required this._inTransit,
    required this._elsewhere,
    this._filedByAgents = const {},
    required List<BankAccountState> bankAccounts,
  }) : _bankAccounts = {for (final account in bankAccounts) account.name},
       _loans = [
         for (final account in bankAccounts)
           if (account.isLoan) account,
       ],
       _cards = [
         for (final account in bankAccounts)
           if (!account.isLoan && account.name.startsWith('Liabilities:')) account,
       ];

  final Iterable<Transaction> _entries;
  final Matches _matches;
  final Set<String> _open, _bankAccounts, _moneyOfEvents, _filedByAgents;
  final List<BankAccountState> _loans, _cards;
  final String _inTransit, _elsewhere;

  Map<String, BankRow> get _rows => _matches.rows;

  /// About matches first, because an answer to one can settle what its entries were for. Then by
  /// day.
  late final List<Question> questions = _findQuestions();

  List<Question> _findQuestions() {
    final byId = {for (final entry in _entries) entry.id!: entry};
    final sides = {
      for (final Transfer(:from, :to) in _matches.transfers) ...[from, to],
    };
    // What a question about a match may settle.
    final skipped = <String>{};
    // The other side of that is in the transaction for what happened.
    final known = {
      ..._moneyOfEvents,
      for (final TypedMatch(:typed, :row) in _matches.typed)
        if (_moneyOfEvents.contains(typed)) row,
    };
    final found = <Question>[];
    for (final MatchQuestion(:kind, :about, :candidates) in _matches.questions) {
      final accounts = {
        for (final id in [about, ...candidates]) ?_rows[id]?.account,
      };
      Movement? movement(String id) => switch (byId[id]) {
        final entry? => movementOf(entry, among: accounts),
        null => null,
      };
      // Something can be missing here until the ledger is settled.
      final others = [for (final id in candidates) ?movement(id)];
      if (movement(about) case final about? when others.isNotEmpty) {
        found.add(WhichEntry(kind, about, others));
        skipped.addAll([about.entry.id!, for (final other in others) other.entry.id!]);
      }
    }
    for (final entry in _entries) {
      if (skipped.contains(entry.id)) continue;
      if (sides.contains(entry.id)) {
        if (_leftOf(entry) case final about?) found.add(WhatFor(about, null));
        continue;
      }
      if (!entry.postings.any((p) => _open.contains(p.account))) continue;
      if (known.contains(entry.id) && !entry.postings.any((p) => _isUnsorted(p.account))) continue;
      // What units cost was for them. Only the bank's row for the money is missing.
      if (_rows[entry.id]?.isTrade ?? false) continue;
      if (movementOf(entry) case final about?) found.add(WhatFor(about, _suggestionFor(about)));
    }
    return found;
  }

  /// What one side of a transfer has besides the money that was on its way, such as a fee. Null if
  /// nothing of that is open.
  Movement? _leftOf(Transaction side) {
    if (movementOf(side) case Movement(:final account, :final currency, :final bankText)) {
      final left = side.postings
          .where((p) => _isUnsorted(p.account) && p.currency == currency)
          .fold(Decimal.zero, (sum, p) => sum + (p.number ?? Decimal.zero));
      if (left.isZero) return null;
      return Movement(
        side,
        account: account,
        amount: -left,
        currency: currency,
        bankText: bankText,
      );
    }
    return null;
  }

  bool _isUnsorted(String account) => _open.contains(account) && account != _inTransit;

  /// Null for a purchase or sale of an investment, unless a file has it and doesn't say which account
  /// paid. Then it is the money that came there for it.
  ///
  /// If an entry is about several accounts, the first one [among] these counts, or else the first
  /// that holds money.
  Movement? movementOf(Transaction entry, {Set<String> among = const {}}) {
    if (_rows[entry.id] case BankRow(:final account, :final amount, :final currency, :final text)) {
      return Movement(entry, account: account, amount: amount, currency: currency, bankText: text);
    }
    if (entry.isTrade) return null;
    final accounts = {
      for (final p in entry.postings)
        if (!_open.contains(p.account)) p.account,
    };
    for (final some in [among, accounts.where(_holdsMoney).toSet(), accounts]) {
      if (expectedIn(entry, some).firstOrNull case Expected(
        :final account,
        :final amount,
        :final currency,
      )) {
        return Movement(entry, account: account, amount: amount, currency: currency);
      }
    }
    return null;
  }

  static bool _holdsMoney(String account) =>
      account.startsWith('Assets:') || account.startsWith('Liabilities:');

  // ---- Suggestions

  late final _suggester = Suggester([for (final entry in _entries) ?_choiceIn(entry)]);

  /// What a person chose for all of the money in [entry]. Null if nobody did, or if they split it.
  /// What an AI app filed is no choice of theirs, so nothing is learned from it.
  Choice? _choiceIn(Transaction entry) {
    if (_filedByAgents.contains(entry.id)) return null;
    final about = movementOf(entry);
    // Nobody chose what the interest on a loan is for.
    if (_loans.any((loan) => loan.name == about?.account)) return null;
    // The app itself only uses open accounts, also for a transfer that it found.
    if (about?.others.singleOrNull case final account?
        when !_open.contains(account) && account != _elsewhere) {
      return Choice(
        id: entry.id!,
        day: entry.day,
        text: _textOf(about!),
        payee: entry.payee,
        bankAccount: about.account,
        amount: about.amount,
        account: account,
      );
    }
    return null;
  }

  Suggestion? _suggestionFor(Movement about) {
    if (_loanPaidBy(about) case final loan?) return Suggestion(loan, isSure: true);
    final found = _suggester.suggest(
      text: _textOf(about),
      payee: about.entry.payee,
      bankAccount: about.account,
      amount: about.amount,
    );
    // A card is never sure either: its own row can still come. What was filed under a category time
    // and again counts for more.
    if (found == null || !found.isSure || _bankAccounts.contains(found.account)) {
      if (_cardPaidBy(about) case final card?) return Suggestion(card, isSure: false);
    }
    if (found == null || found.account == about.account) return null;
    // Only one of the two banks shows the money until the other row is there, so look first. And who
    // is paid through a service can be somebody else each time.
    final isUnclear =
        _bankAccounts.contains(found.account) ||
        BankText.read(about.entry.payee ?? _textOf(about)).service != null;
    return isUnclear ? found.unsure : found;
  }

  /// The loan whose whole number is in the bank's text for money that went out. No row will come for
  /// the other side, because no file has any for that loan.
  String? _loanPaidBy(Movement about) => _namedIn(about, _loans);

  /// The card whose whole number is in the bank's text for money that went out. Null if the card has
  /// a row that could be the other side, because then the two are one transfer and filing one of them
  /// under the card would count it twice.
  String? _cardPaidBy(Movement about) {
    final card = _namedIn(about, _cards);
    if (card == null || card == about.account) return null;
    final hasOther = _rows.values.any(
      (row) =>
          row.account == card &&
          row.currency == about.currency &&
          row.amount == -about.amount &&
          row.partner == null &&
          row.typed == null &&
          daysBetween(row.day, about.entry.day) <= mostDaysToCard,
    );
    return hasOther ? null : card;
  }

  /// The only one of [accounts] whose whole number is in the bank's text for money that went out.
  static String? _namedIn(Movement about, List<BankAccountState> accounts) {
    final Movement(:amount, :currency, :bankText) = about;
    if (bankText == null || !amount.isNegative) return null;
    return accounts
        .where((account) => account.currency == currency)
        .where((account) => namesWhole(account.account.number, text: bankText))
        .singleOrNull
        ?.name;
  }

  /// What the bank wrote, or a person if no bank did.
  static String _textOf(Movement about) =>
      about.bankText ?? [?about.entry.payee, ?about.entry.narration].join(' ');

  // ---- Answers

  /// [entry] once a person says that the money in it was for [account]. What they said before is
  /// replaced, but if they had split it, only what is still open. What is in transit stays so if
  /// anything else is open.
  ///
  /// Throws an [ArgumentError] that says why if that can't be.
  Transaction categorised(Transaction entry, String account) {
    if (entry.isTrade && (_rows[entry.id]?.isTrade ?? true)) {
      final isMatched = _rows[entry.id]?.partner != null;
      if (!isMatched || !entry.postings.any((p) => _isUnsorted(p.account))) {
        return _paidOrGiven(entry, account);
      }
    }
    final about = movementOf(entry);
    if (about == null) {
      throw ArgumentError('This entry has no amount, so nothing can be said about it.');
    }
    if (_open.contains(account)) {
      throw ArgumentError('$account is for what nobody has sorted out yet, so choose another.');
    }
    if (account == about.account) {
      throw ArgumentError('The money is already in or out of $account, so choose another account.');
    }
    final open = about.others.intersection(_open), unsorted = open.where(_isUnsorted).toSet();
    final changing = [
      unsorted,
      open,
      about.others,
    ].firstWhere((some) => some.isNotEmpty, orElse: () => const {});
    if (open.isEmpty && changing.length != 1) {
      throw ArgumentError(
        changing.isEmpty
            ? 'This entry only names one account, so change it in an exported file and import that.'
            : 'This is split over ${changing.join(' and ')}, so change the split in the app, or in an '
                  'exported file and import that.',
      );
    }
    return changed(
      entry,
      flag: entry.flag == '!' ? '*' : null,
      postings: [
        for (final p in entry.postings)
          if (!changing.contains(p.account))
            p
          else
            p.account == _inTransit
                ? outOfTransit(p, (_) => account)
                : changedPosting(p, account: account),
      ],
    );
  }

  /// What the money in [entry] was for, as an amount above zero for each account. Null if a person
  /// can't split it, because it isn't only for categories: money that went to another account of their
  /// own or that is one side of a transfer, investments, and amounts that differ in sign or currency.
  Map<String, Decimal>? partsOf(Transaction entry) {
    if (entry.isTrade || _rows[entry.id]?.partner != null) return null;
    final about = movementOf(entry);
    if (about == null || about.amount.isZero) return null;
    final parts = <String, Decimal>{};
    for (final p in entry.postings) {
      if (p.account == about.account) continue;
      final Posting(:account, :number, :currency, :cost, :price) = p;
      if (!account.startsWith('Expenses:') && !account.startsWith('Income:')) return null;
      if (cost != null || price != null || currency != null && currency != about.currency) {
        return null;
      }
      // One without an amount has all of it if it is the only one.
      final part = number ?? (about.others.length == 1 ? -about.amount : null);
      if (part == null || part.sign != -about.amount.sign) return null;
      parts[account] = (parts[account] ?? Decimal.zero) + part.abs();
    }
    final sum = parts.values.fold(Decimal.zero, (sum, part) => sum + part);
    return sum == about.amount.abs() ? parts : null;
  }

  /// [entry] once a person says how much of its money was for each of some categories, with amounts
  /// above zero that come to all of it.
  ///
  /// Throws an [ArgumentError] that says why if that can't be.
  Transaction divided(Transaction entry, Map<String, Decimal> parts) {
    if (partsOf(entry) == null) {
      throw ArgumentError('This can’t be split, because it isn’t only for categories.');
    }
    final about = movementOf(entry)!;
    for (final MapEntry(key: account, value: part) in parts.entries) {
      if (_open.contains(account) ||
          !account.startsWith('Expenses:') && !account.startsWith('Income:')) {
        throw ArgumentError('Money can only be split between categories, and $account is none.');
      }
      if (part.sign <= 0) throw ArgumentError('Each part has to be more than zero.');
    }
    final sum = parts.values.fold(Decimal.zero, (sum, part) => sum + part);
    if (sum != about.amount.abs()) {
      throw ArgumentError('The parts come to $sum and not to ${about.amount.abs()}.');
    }
    return changed(
      entry,
      flag: entry.flag == '!' ? '*' : null,
      postings: [
        for (final p in entry.postings)
          if (p.account == about.account) p,
        for (final MapEntry(key: account, value: part) in parts.entries)
          changedPosting(
            // With what else a person wrote about it.
            entry.postings.where((p) => p.account == account).firstOrNull ?? Posting(account),
            number: about.amount.isNegative ? part : -part,
            currency: about.currency,
          ),
      ],
    );
  }

  Transaction _paidOrGiven(Transaction entry, String account) {
    final row = _rows[entry.id];
    // Its money is in no other account so far.
    if (row != null && row.partner == null && row.isUsable && isOwnAccount(account)) {
      if (account == row.account || account == _inTransit) {
        throw ArgumentError(
          'The units are in $account, so choose the account that the money was in.',
        );
      }
      final money = row.others.single;
      return changed(
        entry,
        flag: entry.flag == '!' ? '*' : null,
        postings: [
          for (final p in entry.postings)
            p.account == money.account && p.number == money.number
                ? changedPosting(p, account: account)
                : p,
        ],
      );
    }
    return _givenAs(entry, account);
  }

  Transaction _givenAs(Transaction entry, String account) {
    final source = entry.givenAs;
    if (source == null) {
      throw ArgumentError(
        'This is an investment that was bought or sold, so it isn’t for anything.',
      );
    }
    if (!account.startsWith('Income:') || _open.contains(account)) {
      throw ArgumentError(
        'These units can only be some kind of income, such as $vestedShares, so choose one.',
      );
    }
    return changed(
      entry,
      flag: entry.flag == '!' ? '*' : null,
      postings: [
        for (final p in entry.postings) p == source ? changedPosting(p, account: account) : p,
      ],
    );
  }
}
