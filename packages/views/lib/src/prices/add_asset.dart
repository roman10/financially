import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/typed.dart';
import '../shared/words.dart';

/// Adds something that no bank file is about, such as a home or a coin, with what it's worth.
///
/// It becomes units of its own in an account of its own: `1 BEDOK-FLAT` in `Assets:Property`. So it
/// can have a price, like everything else that isn't money.
class AddAsset extends LedgerChange<Message> {
  const AddAsset({
    required this.name,
    required this.kind,
    required this.units,
    required this.worth,
    required this.day,
    required this.currency,
    required this.today,
  });

  /// What a person calls it. For a share, its ticker.
  final String name;
  final AssetKind kind;

  /// How many, and what one of them is worth on [day], as the person writes them.
  final String units, worth, day;
  final String currency;
  final Day today;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final called = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (called.isEmpty) throw const FormatException('Give it a name.');
    final number = amountFrom(units), price = amountFrom(worth), on = dayFrom(day);
    if (number.sign <= 0 || price.sign <= 0) {
      throw const FormatException('Type numbers above zero.');
    }
    if (on.compareTo(today) > 0) throw FormatException('${on.full} hasn’t come yet.');

    final code = _codeFor(called, now), account = _accountFor(code, now);
    final entry = Transaction(
      Head(on),
      flag: '*',
      narration: 'Added $called',
      postings: [
        Posting(account, number: number, currency: code),
        // Nobody asked what it cost, so that isn't made up either.
        Posting(openingBalances, number: -number, currency: code),
      ],
    );
    final batch = now.ledger.enter(
      'Added $called',
      entry,
      also: [
        Open(Head(on, meta: {nameKey: TextValue(called)}), account),
        now.prices.assets.entryWith(code, {
          Asset.nameKey: called,
          Asset.kindKey: kind.name,
        }, day: on),
        Price(Head(on), code, price, currency),
      ],
    );
    final worthNow = Money(number * price, currency).text;
    return Message('$called added, worth $worthNow', undo: batch.id);
  }

  /// `Bedok flat` is BEDOK-FLAT, and the second one is BEDOK-FLAT-2.
  String _codeFor(String name, LedgerNow now) {
    final words = RegExp('[A-Z0-9]+').allMatches(name.toUpperCase()).map((match) => match[0]!);
    var code = words.join('-');
    if (!code.startsWith(RegExp('[A-Z]'))) code = '${kind.name.toUpperCase()}-$code';
    if (code.length > _longest) code = code.substring(0, _longest);
    code = code.replaceFirst(RegExp(r'-+$'), '');
    if (code.length < 2) code = '${kind.name.toUpperCase()}-$code';
    final used = {
      for (final asset in now.prices.assets.said) asset.code,
      for (final BookedTransaction(:postings) in now.ledger.book.transactions)
        for (final BookedPosting(:currency) in postings) currency,
    };
    if (!used.contains(code) && !isCurrency(code)) return code;
    if (kind.isTraded) {
      throw FormatException(
        used.contains(code)
            ? 'The ledger has $code already.'
            : '$code is a currency. Add the exchange, as in “$code NYSE”.',
      );
    }
    for (var count = 2; ; count++) {
      if (!used.contains('$code-$count')) return '$code-$count';
    }
  }

  /// Beancount has at most 24 letters, and some are for telling two apart.
  static const _longest = 20;

  String _accountFor(String code, LedgerNow now) {
    final part = [for (final word in code.split('-')) capital(word.toLowerCase())].join('-');
    final account = 'Assets:${kind.account}:$part';
    final used = {for (final open in now.ledger.entries.whereType<Open>()) open.account};
    var free = account;
    for (var count = 2; used.contains(free); count++) {
      free = '$account-$count';
    }
    return free;
  }
}
