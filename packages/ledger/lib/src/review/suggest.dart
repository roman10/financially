import 'dart:math';

import '../day.dart';
import '../decimal.dart';
import 'bank_text.dart';

/// What a person chose for a row that had no category.
class Choice {
  const Choice({
    required this.id,
    required this.day,
    required this.text,
    this.payee,
    required this.bankAccount,
    required this.amount,
    required this.account,
  });

  /// Of the entry it was made in. No two choices share one.
  final String id;
  final Day day;

  /// What the bank wrote.
  final String text;
  final String? payee;

  /// The account that the row belongs to.
  final String bankAccount;

  /// Negative if money left [bankAccount].
  final Decimal amount;

  /// The account that was chosen, such as `Expenses:Food`.
  final String account;
}

/// What a row could be for.
class Suggestion {
  const Suggestion(this.account, {this.basedOn, required this.isSure});
  final String account;

  /// The latest choice that supports it. Null if none does, but the bank's text has the number of a
  /// loan or a card that was paid.
  final Choice? basedOn;

  /// Whether a person can accept it together with others, without looking at each.
  final bool isSure;

  /// The same, for a person to look at first.
  Suggestion get unsure => Suggestion(account, basedOn: basedOn, isSure: false);
}

/// Suggests what rows are for from what a person chose before, and from nothing else.
///
/// Making one takes much longer than asking it, so keep it until the choices change. The order of
/// the choices makes no difference.
class Suggester {
  factory Suggester(Iterable<Choice> choices) {
    final sorted = choices.toList()
      ..sort((a, b) => a.day == b.day ? a.id.compareTo(b.id) : a.day.compareTo(b.day));
    return Suggester._(
      _Index([for (final choice in sorted) (choice, choice.text)]),
      _Index([
        for (final choice in sorted)
          if (choice.payee case final payee?) (choice, payee),
      ]),
    );
  }
  Suggester._(this._texts, this._payees);

  final _Index _texts, _payees;

  /// Null if no earlier choice is close enough.
  Suggestion? suggest({
    required String text,
    String? payee,
    required String bankAccount,
    required Decimal amount,
  }) {
    final byText = _texts.suggest(text, bankAccount, amount);
    final byPayee = payee == null ? null : _payees.suggest(payee, bankAccount, amount);
    if (byText == null || byPayee == null) return byPayee ?? byText;
    if (byPayee.account != byText.account) return byPayee.unsure;
    return byPayee.isSure ? byPayee : byText;
  }
}

// These numbers were chosen by replaying two years of a real ledger. Those near them do about as
// well.

/// How much of what a row says an earlier text has to say too, from 0 to 1. And how much less of it
/// every text with another answer has to say.
const _enough = .7, _clear = .2;

/// What a choice counts beside the next one for the same words, and beside one that is from the
/// same account, or goes the same way, or has the same number in it.
const _older = .7, _unlike = .1;

/// The part of the count that a sure answer needs. It takes six more choices after an exception, and
/// nine after a change of mind.
const _nearlyAll = .95;

/// An amount this many times the largest so far is worth a look.
final _unusual = Decimal(BigInt.from(5));

/// Earlier choices by the words that the bank wrote.
class _Index {
  _Index(List<(Choice, String)> choices) {
    for (final (choice, text) in choices) {
      final (:words, :numbers) = _read(text);
      if (words.isEmpty) continue;
      final said = _said[words.join(' ')] ??= () {
        final said = _Said(words.toSet());
        for (final word in said.words) {
          (_saidWith[word] ??= []).add(said);
        }
        return said;
      }();
      said.choices.add((choice, numbers));
      _accounts.add(choice.account);
    }
  }

  final _said = <String, _Said>{};
  final _saidWith = <String, List<_Said>>{};
  final _accounts = <String>{};
  final _tells = <String, double>{};

  /// How much a word tells about what a row is for: nothing if it comes with every account alike,
  /// as the name of a city does, and the most if it comes with one only, or is new.
  double _telling(String word) => _tells[word] ??= () {
    final counts = <String, int>{}, saidWith = _saidWith[word] ?? const [];
    for (final said in saidWith) {
      final account = said.choices.last.$1.account;
      counts[account] = (counts[account] ?? 0) + 1;
    }
    // The most, less the entropy of the accounts it comes with.
    var telling = _most;
    for (final count in counts.values) {
      final part = count / saidWith.length;
      telling += part * log(part);
    }
    return max(0.0, telling);
  }();

  double get _most => log(_accounts.length + 1);

  Suggestion? suggest(String text, String bankAccount, Decimal amount) {
    final (:words, :numbers) = _read(text);
    final row = (bankAccount: bankAccount, amount: amount, numbers: numbers);
    if (_said[words.join(' ')] case final said?) {
      final (:choice, :isSure) = said.vote(row);
      return Suggestion(choice.account, basedOn: choice, isSure: isSure);
    }

    // The name of who was paid is mostly the first word that isn't written for everyone.
    final name = words.where((word) => _telling(word) > _most / 2).firstOrNull;
    final alike = _saidWith[name];
    if (alike == null) return null;
    final telling = {for (final word in words) word: _telling(word)};
    final whole = telling.values.reduce((a, b) => a + b);
    final best = <String, (double, Choice)>{};
    for (final said in alike) {
      var part = 0.0;
      for (final MapEntry(key: word, :value) in telling.entries) {
        if (said.words.contains(word)) part += value / whole;
      }
      // Too little to be the answer, or to put it in doubt.
      if (part < _enough - _clear) continue;
      final (:choice, isSure: _) = said.vote(row);
      final other = best[choice.account];
      if (other == null || part > other.$1 || part == other.$1 && _isLater(choice, other.$2)) {
        best[choice.account] = (part, choice);
      }
    }
    if (best.isEmpty) return null;
    final [(part, choice), ...others] = best.values.toList()..sort((a, b) => b.$1.compareTo(a.$1));
    if (part < _enough || others.isNotEmpty && part - others.first.$1 < _clear) return null;

    // Sure only if nothing in the row is new, and the name is found in several texts and always for
    // the same thing.
    final earlier = alike.expand((said) => said.choices).map((of) => of.$1);
    return Suggestion(
      choice.account,
      basedOn: choice,
      isSure:
          alike.length >= 3 &&
          words.every(_saidWith.containsKey) &&
          earlier.every((other) => other.account == choice.account) &&
          earlier.any((other) => other.amount.isNegative == amount.isNegative),
    );
  }
}

bool _isLater(Choice a, Choice b) =>
    a.day == b.day ? a.id.compareTo(b.id) > 0 : a.day.compareTo(b.day) > 0;

typedef _Row = ({String bankAccount, Decimal amount, Set<String> numbers});

/// The choices for rows with the same words.
class _Said {
  _Said(this.words);
  final Set<String> words;

  /// Oldest first, each with the numbers in its text.
  final choices = <(Choice, Set<String>)>[];

  /// The latest choice of the account that counts for the most.
  ({Choice choice, bool isSure}) vote(_Row row) {
    final counts = <String, double>{}, latest = <String, Choice>{};
    var weight = 1.0, all = 0.0, like = 0, largest = Decimal.zero;
    // Those before the latest 20 count for less than a thousandth.
    for (final (choice, numbers) in choices.reversed.take(20)) {
      final isSameAccount = choice.bankAccount == row.bankAccount;
      final isSameWay = choice.amount.isNegative == row.amount.isNegative;
      if (isSameAccount && isSameWay) {
        like++;
        if (choice.amount.abs() > largest) largest = choice.amount.abs();
      }
      final count =
          weight *
          (isSameAccount ? 1 : _unlike) *
          (isSameWay ? 1 : _unlike) *
          (numbers.any(row.numbers.contains) ? 1 : _unlike);
      counts[choice.account] = (counts[choice.account] ?? 0) + count;
      latest[choice.account] ??= choice;
      all += count;
      weight *= _older;
    }
    final account = counts.keys.reduce((a, b) => counts[b]! > counts[a]! ? b : a);
    return (
      choice: latest[account]!,
      isSure:
          like >= 2 &&
          counts[account]! >= all * _nearlyAll &&
          row.amount.abs() <= largest * _unusual &&
          !(_numbersAreNames && !row.numbers.any(_numbers.contains)),
    );
  }

  late final _numbers = {for (final (_, numbers) in choices) ...numbers};

  /// Whether most of the choices share a number with another. Then it is an account or a contract,
  /// and a new number is somebody else. A reference is different every time.
  late final _numbersAreNames = () {
    final seen = <String>{}, again = <String>{};
    for (final (_, numbers) in choices) {
      again.addAll(numbers.where((number) => !seen.add(number)));
    }
    return choices.where((of) => of.$2.any(again.contains)).length * 2 > choices.length;
  }();
}

final _run = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final _part = RegExp(r'[\p{L}\p{M}]+|\p{N}+', unicode: true);
final _digit = RegExp(r'\p{N}', unicode: true);

/// The words in small letters that say who was paid and what for, so that all forms of a bank for one
/// payee are alike. Apart from them, the numbers and references that are long enough to belong to one
/// payment, one day or one payee, from all of the text.
({List<String> words, Set<String> numbers}) _read(String text) {
  final BankText(:name, :place, :typed, :fee, :isShop, :isPlain) = BankText.read(text);
  final said = fee ?? [name, ?place, if (!isShop) ?typed].join(' '), all = _split(text);
  return isPlain ? all : (words: _split(said).words, numbers: all.numbers);
}

({List<String> words, Set<String> numbers}) _split(String text) {
  final words = <String>[], numbers = <String>{};
  for (final match in _run.allMatches(text.toLowerCase())) {
    final run = match[0]!;
    if (!run.contains(_digit)) {
      words.add(run);
      continue;
    }
    if (run.length >= 5) numbers.add(run);
    // A word can be stuck to a number, as in `LONDON123456`. A reference has letters all over.
    final parts = [for (final part in _part.allMatches(run)) part[0]!];
    if (parts.length <= 3) {
      words.addAll(parts.where((part) => part.length > 2 && !part.startsWith(_digit)));
    }
  }
  return (words: words, numbers: numbers);
}
