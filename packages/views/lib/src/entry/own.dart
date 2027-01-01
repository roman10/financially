import '../ledger/now.dart';
import '../shared/names.dart';
import '../shared/words.dart';

/// Words between what a line is about and the account that money or shares went to.
const intoWords = {'to', 'into', 'in'};

/// The same for the account that paid.
const fromWords = {'from', 'with', 'by', 'using', 'paid', 'via'};

/// All that can be before the name of an account.
const joiningWords = {...intoWords, ...fromWords, 'on', 'my', 'the', 'and'};

/// One of a person's own accounts, with the words that it can be called by.
typedef Own = ({
  String account,
  String name,
  Set<String> words,
  Set<String> others,

  /// Not if its files only show trades. Nobody pays with shares.
  bool hasMoney,
});

/// Where a line names an account: what it says, in how many words, and what that can be.
typedef Mention = ({String said, int length, List<Own> fitting});

/// A person's own accounts, as a line can name them.
class OwnAccounts {
  OwnAccounts(this._now)
    : _all = [
        for (final account in ownAccounts(_now.ledger))
          (
            account: account,
            name: _now.names.of(account),
            words: wordsOfName(_now.names.of(account)).toSet(),
            others: account.startsWith('Liabilities:') ? _forCards : const {},
            hasMoney: !_now.ledger.bankAccounts.any(
              (state) => state.name == account && state.onlyTrades,
            ),
          ),
      ];

  factory OwnAccounts.of(LedgerNow now) => _known[now] ??= OwnAccounts(now);
  static final _known = Expando<OwnAccounts>();

  final LedgerNow _now;
  final List<Own> _all;
  late final _withMoney = _all.where((own) => own.hasMoney).toList();

  /// Digits that an account can be called by.
  late final Set<String> numbers = {for (final own in _all) ...own.words.where(_isNumber.hasMatch)};
  static final _isNumber = RegExp(r'^\d+$');

  Own get cash => _all.firstWhere((own) => own.account == cashAccount);

  Own? of(String account) => _all.where((own) => own.account == account).firstOrNull;

  /// Empty if nothing says which it has, as for cash.
  Set<String> currenciesOf(Own own) => {
    for (final state in _now.ledger.bankAccounts)
      if (state.name == own.account) state.currency,
  };

  static const _forCards = {'card', 'credit', 'visa', 'mastercard', 'amex'};

  /// They don't tell which account it is.
  static const _vague = {'my', 'the', 'account', 'bank'};

  /// The account that the last of [words] name, with as many of them as can be about it. One that
  /// only has shares counts if [orShares].
  Mention? atEndOf(List<String> words, {bool orShares = false}) {
    for (var length = words.length.clamp(0, 5); length > 0; length--) {
      final said = words.sublist(words.length - length).join(' ');
      final wanted = wordsOfName(said).toSet().difference(_vague);
      if (wanted.isEmpty) continue;
      final fitting = [
        for (final own in orShares ? _all : _withMoney)
          if (own.words.union(own.others).containsAll(wanted)) own,
      ];
      // “Joint” is that account, also if there is a “Joint savings”.
      final exact = fitting.where((own) => own.words.difference(_vague).length == wanted.length);
      final best = exact.length == 1 ? exact.toList() : fitting;
      if (best.isNotEmpty) return (said: said, length: length, fitting: best);
    }
    return null;
  }

  /// As few words as tell a line that it is [account]. Null if a line can't name it.
  String? wordsFor(String account) {
    final all = wordsOfName(_now.names.of(account)).toList();
    return [
          for (final word in all)
            if (!_isNumber.hasMatch(word)) [word],
          all,
        ]
        .where((words) => atEndOf(words)?.fitting.singleOrNull?.account == account)
        .firstOrNull
        ?.join(' ');
  }

  /// What a line says that names more than one account.
  static String whichOf(Mention found) =>
      '“${found.said}” can be ${either([for (final own in found.fitting.take(3)) own.name])}. '
      'Add another word of its name.';

  /// What a line needs, with words that fit this person's own accounts.
  late final String hint = switch (examples) {
    final examples? => 'Type an amount and what it was for. $examples if it wasn’t cash.',
    null => 'Type an amount and what it was for, such as 4.50 kopi.',
  };

  /// `Add “uob”, “dbs” or “one”`
  late final String? examples = () {
    final words = [
      for (final own in _withMoney)
        if (own.account != cashAccount)
          ?own.words
              .where((word) => !numbers.contains(word))
              .where((word) => _withMoney.where((other) => other.words.contains(word)).length == 1)
              .firstOrNull,
    ].take(3).map((word) => '“$word”').toList();
    if (words.isEmpty) return null;
    final last = words.removeLast();
    return 'Add ${words.isEmpty ? '' : '${words.join(', ')} or '}$last';
  }();
}

/// The words and numbers in a name, in small letters.
Iterable<String> wordsOfName(String name) =>
    _word.allMatches(name.toLowerCase()).map((match) => match[0]!);
final _word = RegExp(r'[\p{L}\p{Nd}]+', unicode: true);
