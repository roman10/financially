import 'package:ledger/ledger.dart';

import 'command.dart';

/// Lets people name an account by its last part, such as `food` for `Expenses:Food`.
class AccountNames {
  AccountNames(Ledger ledger)
    : _all = accountNames(ledger.entries)
          .difference({expensesToReview, incomeToReview, inTransit, openingBalances});
  final Set<String> _all;

  // What Beancount takes, except that people can also have it with other first words.
  static final _isWhole = RegExp(
    r'^(Assets|Liabilities|Equity|Income|Expenses)'
    r'(:[A-Z0-9\u0080-\uffff][A-Za-z0-9\u0080-\uffff-]*)+$',
  );

  bool isNew(String account) => !_all.contains(account);

  /// What money was for, or where it came from. It can also be new, if it is written [inFull].
  String category(String text, {required String inFull}) =>
      _find(text, _all, 'category', inFull: inFull);

  /// Where money is.
  String own(String text) =>
      _find(text, _all.where(_holdsMoney), 'account', inFull: 'Assets:Cash', isRight: _holdsMoney);

  static bool _holdsMoney(String account) =>
      account.startsWith('Assets:') || account.startsWith('Liabilities:');

  static String _find(
    String text,
    Iterable<String> all,
    String what, {
    required String inFull,
    bool Function(String)? isRight,
  }) {
    final wanted = text.trim().toLowerCase();
    final exact = all.where((name) => name.toLowerCase() == wanted);
    final found = exact.isNotEmpty
        ? exact.toList()
        : [...all.where((name) => name.toLowerCase().endsWith(':$wanted'))];
    if (wanted.isNotEmpty && found.length == 1) return found.single;
    if (wanted.isNotEmpty && found.length > 1) {
      throw Stop('“$text” can be ${found.join(' or ')}, so write one of them in full.');
    }
    if (_isWhole.hasMatch(text) && (isRight?.call(text) ?? true)) return text;
    if (text.contains(':')) {
      throw Stop(
        '“$text” can’t be the name of ${what == 'account' ? 'an account' : 'a category'}. '
        'Write it like $inFull.',
      );
    }
    final near = wanted.isEmpty
        ? const <String>[]
        : (all.where((name) => name.toLowerCase().contains(wanted)).toList()..sort());
    throw Stop(
      'There is no $what called “$text” yet'
      '${near.isEmpty ? '' : ', but there is ${near.take(3).join(', ')}'}. '
      'To start one, write it in full, such as $inFull.',
    );
  }
}
