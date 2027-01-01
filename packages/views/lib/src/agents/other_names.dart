import '../entry/own.dart' show wordsOfName;
import '../ledger/now.dart';
import 'arguments.dart' show plain;

/// Finds the accounts that an agent can't see in what a bank or a person wrote.
///
/// Banks write the other account beside a transfer, also if the ledger can't tell yet that it is one, and
/// each writes it in its own way. So this rather finds one too many: a payee that isn't shown is a pity,
/// and an account that shows can't be taken back.
///
/// A name counts in any order and however it is written together: “Piggy Bank” is in `TOP UP BANK PIGGY`
/// and in `piggybank-07`. A word that says what kind of account it is, or that is in the name of one that
/// the agent sees, isn't enough by itself. So nothing is kept back because an account is called “Cash” or
/// “Savings”, which many payees have in their names too, and which say little about anybody.
class OtherNames {
  OtherNames(LedgerNow now, Set<String> hidden, Iterable<String> visible) {
    final known = {
      ..._kinds,
      for (final account in visible)
        for (final name in _namesOf(now, account)) ...wordsOfName(name),
    };
    final numbers = {for (final state in now.ledger.bankAccounts) state.name: state.account.number};
    for (final account in visible) {
      for (final name in [..._namesOf(now, account), ?numbers[account]]) {
        _seenParts.addAll(_partsOf(_digitsOf(name)));
      }
    }
    for (final account in hidden) {
      for (final name in _namesOf(now, account)) {
        final all = wordsOfName(name).toSet(), words = all.where((word) => !_number.hasMatch(word));
        final own = {
          for (final word in words)
            if (!known.contains(word) && _isLong(word, 3)) word,
        };
        if (own.isNotEmpty) {
          _words.add(own);
          if (words.join() case final joined when _isLong(joined, 5)) _joined.add(joined);
        }
        if (words.toSet() case final full when full.length > 1) _words.add(full);
        all.where(_number.hasMatch).forEach(_addNumber);
      }
      if (numbers[account] case final number?) _addNumber(number);
    }
  }

  /// What the person sees, and what the ledger has.
  static Iterable<String> _namesOf(LedgerNow now, String account) => [
    _ascii(now.names.of(account)),
    account.split(':').skip(1).join(' '),
  ];

  /// What kind of account one is, and what else many names have.
  static final _kinds = wordsOfName(
    'cash savings saving current checking account accounts acc bank card cards credit debit loan loans '
    'mortgage securities investment investments invest shares wallet deposit deposits fixed joint main '
    'personal everyday daily salary home house flat car my our the of for and at in to from other new old '
    'lent owed money fund funds',
  ).toSet();

  /// Each is all of the words of a name that tell which account it is.
  final _words = <Set<String>>[];
  final _joined = <String>{};

  /// Four digits, because many banks write only the last ones, or a number that is shorter.
  final _ends = <String>{}, _short = <String>{};

  /// Every six digits of a longer number, because a bank can leave out some at either end. Not those that
  /// an account that the agent sees has too, such as the digits of a branch.
  final _parts = <String>{}, _seenParts = <String>{};

  void _addNumber(String number) {
    final digits = _digitsOf(number);
    if (digits.isEmpty) return;
    if (digits.length < 4) {
      _short.add(digits);
      return;
    }
    void addEnd(String digits) {
      if (digits.length >= 4) _ends.add(digits.substring(digits.length - 4));
    }

    addEnd(digits);
    // In `1234-5678-01` other banks leave out the 01.
    if (_ending.firstMatch(_ascii(number)) case final match?) {
      addEnd(_digitsOf(number.substring(0, match.start)));
    }
    _parts.addAll(_partsOf(digits).where((part) => !_seenParts.contains(part)));
  }

  static const _least = 6;
  static Iterable<String> _partsOf(String digits) => [
    for (var i = 0; i + _least <= digits.length; i++) digits.substring(i, i + _least),
  ];

  /// With digits as in ASCII. Some banks and phones write others, such as `１２３`.
  static String _ascii(String text) => text.replaceAllMapped(_otherDigits, (match) {
    final unit = match[0]!.codeUnitAt(0);
    return '${unit - _zeros.lastWhere((zero) => zero <= unit)}';
  });
  static const _zeros = [0x660, 0x6F0, 0x966, 0xFF10];
  static final _otherDigits = RegExp(r'[\u0660-\u0669\u06F0-\u06F9\u0966-\u096F\uFF10-\uFF19]');
  static String _digitsOf(String text) => _ascii(text).replaceAll(_notDigits, '');

  final _known = <String, bool>{};
  bool areIn(String text) => _known[text] ??= _areIn(_ascii(plain(text)));

  bool _areIn(String text) {
    // Numbers have gaps, dashes, dots and stars in them, and a day or a number of the payment after them.
    for (final match in _digits.allMatches(text)) {
      final digits = match[0]!.replaceAll(_notDigits, '');
      if (_ends.any(digits.contains) || _partsOf(digits).any(_parts.contains)) return true;
      if (_short.contains(digits)) return true;
    }
    final said = wordsOfName(text).toSet();
    if (_words.any(said.containsAll)) return true;
    final joined = wordsOfName(text).join();
    return _joined.any(joined.contains);
  }

  static bool _isLong(String word, int least) =>
      word.length >= least || word.length > 1 && word.codeUnits.any((unit) => unit > 0x2e80);

  static final _notDigits = RegExp(r'\D'), _number = RegExp(r'^\d+$');
  static final _ending = RegExp(r'\D+\d{1,3}\D*$');
  static final _digits = RegExp(r'\d(?:[^\p{L}\d]*\d)*', unicode: true);
}
