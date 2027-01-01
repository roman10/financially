import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../review/guess.dart';
import '../review/review.dart';
import '../review/seen.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import 'line.dart';
import 'own.dart';
import 'shares.dart';
import 'understood.dart';

export 'understood.dart' hide purposeNamed, whenOf;

/// What [line] means on the day that it is typed.
class UnderstandQuery extends LedgerQuery<Understood> {
  const UnderstandQuery(this.line, {required this.today});
  final String line;
  final Day today;
  @override
  Object? get given => (line, today);

  /// They see what they type, and what comes of it.
  @override
  bool get isExact => true;

  @override
  Understood answer(LedgerNow now) => understandShares(line, now, today: today) ?? _asMoney(now);

  Understood _asMoney(LedgerNow now) {
    final own = OwnAccounts.of(now), said = Line.of(line, today: today, names: own.numbers);
    final Line(:words, :amount, :currency) = said;
    Understood needs(String text) => Understood(line, text);
    if (amount == null) {
      final shares = KnownShares.of(now).example;
      return needs(shares == null ? own.hint : '${own.hint} Shares go in as $shares.');
    }
    if (amount.isZero) return needs('Type an amount above zero.');
    final day = said.day ?? today;
    if (day.compareTo(today) > 0) return needs('${day.full} hasn’t come yet.');

    final purposes = Purposes.of(now);
    final isOut = !said.isIn && !_isIncome(words, purposes.income);
    Own? account, destination;
    // “from dbs to ocbc” and “to ocbc from dbs”, or only one of the two.
    for (var i = 0; i < 2; i++) {
      final Mention? found = own.atEndOf(words);
      if (found == null) break;
      final rest = words.sublist(0, words.length - found.length);
      final isTo = isOut && _to.contains(rest.lastOrNull?.toLowerCase());
      if (isTo ? destination != null : account != null) break;
      if (found.fitting.length > 1) {
        return needs(OwnAccounts.whichOf(found));
      }
      final one = found.fitting.single;
      isTo ? destination = one : account = one;
      while (joiningWords.contains(rest.lastOrNull?.toLowerCase())) {
        rest.removeLast();
      }
      words
        ..clear()
        ..addAll(rest);
    }

    Purpose? purpose = destination == null ? null : _purposeOf(destination);
    if (purpose == null) {
      final all = purposes.categories(isOut: isOut);
      final at = words.lastIndexWhere((word) => word.toLowerCase() == 'for');
      if (at >= 0 && at + 1 < words.length) {
        purpose = purposeNamed(words.skip(at + 1).join(' '), all);
        if (purpose != null) words.length = at;
      }
      purpose ??= purposeNamed(words.join(' '), all);
    }
    final title = words.isNotEmpty
        ? capital(words.join(' ').replaceFirst(_loose, ''))
        : destination == null
        ? purpose?.name
        : 'Transfer';
    if (title == null) return needs('What was it for? Add a word or two.');
    if (purpose == null) {
      final known =
          _usualFor(now, title, isOut: isOut) ??
          guessFrom(title, isOut: isOut, isCompany: now.names.isCompany);
      purpose = known == null ? null : Purpose(now.names.of(known), account: known);
    }

    if (account == null && purpose?.account == cashAccount) {
      return needs('Which account did it leave? ${own.examples ?? 'Add its name'}.');
    }
    account ??= own.cash;
    if (account.account == purpose?.account) {
      return needs('It can’t go from ${account.name} to itself. Name another account.');
    }
    final money = _moneyIn(now, account, amount, currency);
    if (money == null) {
      final held = own.currenciesOf(account).map((c) => currencySymbols[c] ?? c).join(' and ');
      return needs('${account.name} is in $held. Type how much of that it was.');
    }
    final entry = NewEntry(
      title: title,
      day: day,
      money: money,
      account: _purposeOf(account),
      purpose: purpose,
      isOut: isOut,
    );
    return Understood(line, _inFull(entry), entry);
  }

  static Purpose _purposeOf(Own own) => Purpose(own.name, account: own.account);

  String _inFull(NewEntry entry) {
    final NewEntry(:title, :day, :money, :account, :purpose, :isOut) = entry;
    final when = whenOf(day, today);
    String called(Purpose own) => own.account == cashAccount ? 'cash' : own.name;
    if (purpose != null && purpose.isOwnAccount) {
      return '$title, $money from ${called(account)} to ${called(purpose)}, $when.';
    }
    final where = isOut
        ? 'paid ${account.account == cashAccount ? 'in' : 'with'} ${called(account)}, $when'
        : 'into ${called(account)}, $when';
    final what = '$title, $money${isOut ? '' : ' received'}.';
    return purpose == null
        ? '$what ${capital(where)}. Review will ask what it was for.'
        : '$what Filed under ${purpose.name}, $where.';
  }

  static final _loose = RegExp(r'[\s,;:.]+$');
  static const _to = {'to', 'into'};
  static const _received = {'received', 'refund', 'refunded', 'reimbursed', 'reimbursement'};

  static bool _isIncome(List<String> words, List<Purpose> income) {
    final text = ' ${words.join(' ').toLowerCase()} ';
    return words.any((word) => _received.contains(word.toLowerCase())) ||
        income.any((purpose) => text.contains(' ${purpose.name.toLowerCase()} ')) ||
        guessFrom(text, isOut: false)?.startsWith('Income:') == true;
  }

  /// Null if [account] doesn't have that currency.
  static Money? _moneyIn(LedgerNow now, Own account, Decimal amount, String? currency) {
    final held = OwnAccounts.of(now).currenciesOf(account), main = now.mainCurrency;
    bool isDollar(String currency) => currencySymbols[currency]?.endsWith(r'$') ?? false;
    final fits = held.isEmpty
        ? [currency == null || (currency == r'$' && isDollar(main)) ? main : currency]
        : [
            for (final one in held)
              if (currency == null || (currency == r'$' ? isDollar(one) : one == currency)) one,
          ];
    if (fits.isEmpty) return null;
    final chosen = fits.contains(main) ? main : fits.first;
    return Money(amount, chosen == r'$' ? 'USD' : chosen);
  }
}

/// What a person filed earlier, by the words in it and whether money left. The newest is last.
final _filed = Expando<Map<(bool, String), String>>();

/// The account for what [title] was filed under the last time, or something with all its words.
String? _usualFor(LedgerNow now, String title, {required bool isOut}) {
  final filed = _filed[now] ??= () {
    final found = <(bool, String), String>{};
    for (final entry in now.ledger.entries.whereType<Transaction>()) {
      for (final Posting(:account, :number) in entry.postings) {
        if (!isCategory(account) || number == null) continue;
        // What the bank took for a payment says nothing about the payee.
        final text = readOf(entry).fee ?? now.titleOf(entry);
        final key = (!number.isNegative, wordsIn(text).join(' '));
        found.remove(key);
        found[key] = account;
      }
    }
    return found;
  }();
  final wanted = wordsIn(title).toSet();
  if (wanted.isEmpty) return null;
  if (filed[(isOut, wordsIn(title).join(' '))] case final account?) return account;
  String? newest;
  filed.forEach((key, account) {
    if (key.$1 == isOut && key.$2.split(' ').toSet().containsAll(wanted)) newest = account;
  });
  return newest;
}

/// Adds what a person typed. If the bank shows it already or later, it counts once.
class AddEntry extends LedgerChange<Message> {
  const AddEntry(this.entry);
  final NewEntry entry;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final NewEntry(:title, :day, :money, :account, :purpose, :isOut, :shares, :what) = entry;
    final Money(:amount, :currency) = money;
    final isSale = shares != null && isOut;
    final other = purpose?.account ?? (isOut ? expensesToReview : incomeToReview);
    final batch = now.ledger.enter(
      'Added $what',
      Transaction(
        Head(day),
        flag: '*',
        payee: title,
        postings: [
          Posting(other, number: isOut ? amount : -amount, currency: currency),
          if (shares == null)
            Posting(account.account!, number: isOut ? -amount : amount, currency: currency)
          else if (isSale)
            Posting(
              account.account!,
              number: -shares.number,
              currency: shares.code,
              cost: CostSpec(currency: shares.price.currency),
              price: PriceSpec(number: shares.price.amount, currency: shares.price.currency),
            )
          else
            Posting(
              account.account!,
              number: shares.number,
              currency: shares.code,
              cost: CostSpec(perUnit: shares.price.amount, currency: shares.price.currency),
            ),
          // Worked out from the lots that are sold.
          if (isSale) const Posting(capitalGains),
        ],
      ),
    );
    final ids = {for (final change in batch.changes) change.id};
    if (isSale) {
      final its = {
        ...ids,
        for (final match in now.ledger.typedMatches)
          if (ids.contains(match.typed)) match.row,
      };
      // An account from a Beancount file can ask for the lots, and then nothing is sold. One that isn't
      // open yet is no reason: a device with a newer version of the app opens it after the next sync.
      const notOpen = {BookProblem.accountNotOpen, BookProblem.accountUsedBeforeOpen};
      if (now.ledger.book.problems.any(
        (problem) => !notOpen.contains(problem.code) && its.contains(problem.entry?.id),
      )) {
        now.ledger
          ..undo(batch.id)
          ..settle();
        throw ArgumentError(
          'The ledger can’t tell which of the $what were sold, so add this sale in a Beancount file.',
        );
      }
    }
    final isShown = now.ledger.typedMatches.any((match) => ids.contains(match.typed));
    final done = '$what ${isSale ? 'sold' : 'added'}';
    return Message(
      isShown ? '$done. The bank shows it already, so it counts once.' : done,
      undo: batch.id,
    );
  }
}
