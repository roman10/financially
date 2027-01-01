import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isCurrency;

import 'money.dart';
import 'owners.dart';

/// Whose money a screen is about. What is somebody's follows from the owners of each account, so
/// nothing else has to know who there is.
///
/// It goes to where the ledger is and back, so two that say the same are equal.
sealed class Whose {
  const Whose();

  /// The part of an account that belongs to them if it has these [owners]. Null if none does.
  Share? shareOf(List<String> owners);
}

/// All the money there is, also in accounts that nobody has said the owner of.
final class Everyone extends Whose {
  const Everyone();

  @override
  Share shareOf(List<String> owners) => Share.whole;

  @override
  bool operator ==(Object other) => other is Everyone;
  @override
  int get hashCode => (Everyone).hashCode;
}

/// What belongs to one person, with their part of what they share.
final class OnePerson extends Whose {
  const OnePerson(this.name);
  final String name;

  @override
  Share? shareOf(List<String> owners) => switch (owners.indexOf(name)) {
    -1 => null,
    final at => Share(at, owners.length),
  };

  @override
  bool operator ==(Object other) => other is OnePerson && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

/// One of [count] equal parts.
class Share {
  const Share(this.at, this.count);
  final int at, count;

  static const whole = Share(0, 1);
  bool get isWhole => count == 1;

  /// “half”
  String get text => switch (count) {
    1 => 'all',
    2 => 'half',
    3 => 'a third',
    4 => 'a quarter',
    _ => 'one part of $count',
  };

  /// This part of [amount]. All parts together are exactly [amount]: a cent that can't be divided
  /// goes to the first ones, always the same.
  Decimal of(Decimal amount, String currency) {
    if (isWhole) return amount;
    final least = !isCurrency(currency)
        ? 4
        : hasCents(currency)
        ? 2
        : 0;
    final Decimal(:unscaled, :scale) = amount.scale < least ? amount.withScale(least) : amount;
    final parts = BigInt.from(count), left = unscaled.remainder(parts);
    final extra = BigInt.from(at) < left.abs() ? BigInt.from(left.sign) : BigInt.zero;
    return Decimal(unscaled ~/ parts + extra, scale);
  }

  Money ofMoney(Money money) =>
      Money(of(money.amount, money.currency), money.currency, called: money.called);
}

/// What the sum of all that [whose] has and owes is called.
String worthNameOf(Whose whose, {required bool isCompany}) {
  final name = isCompany ? 'Net assets' : 'Net worth';
  return switch (whose) {
    Everyone() => name,
    OnePerson(name: final person) => '$person’s ${name.toLowerCase()}',
  };
}

/// What belongs to [whose], account by account.
class Belongings {
  const Belongings(Owners this._owners, this.whose) : _accounts = null;

  /// All that is in these [_accounts] and nothing else, whoever owns them, for somebody who may only see
  /// those.
  const Belongings.inAccounts(Set<String> this._accounts)
    : _owners = null,
      // Anything but everyone, whose total also has what no account had to do with.
      whose = const OnePerson('');
  final Owners? _owners;
  final Set<String>? _accounts;
  final Whose whose;

  /// Null if none of it is theirs.
  Share? of(String account) => switch (_accounts) {
    null => whose.shareOf(_owners!.of(account)),
    final accounts => accounts.contains(account) ? Share.whole : null,
  };

  /// How much of [amount], which a transaction has for a category, was theirs. It belongs to the
  /// owners of the accounts that paid it or got it, which are among [own]: what the transaction did
  /// to accounts that hold money.
  Decimal partOf(
    Decimal amount,
    String currency,
    Iterable<({String account, String currency, Decimal number})> own,
  ) => whose is Everyone
      ? amount
      : divided(amount, currency, own).fold(Decimal.zero, (sum, part) => sum + part.number);

  /// The same, account by account. If several paid, each counts for as much as it paid. The account
  /// is null for what no own account had to do with, which is only in the total of everyone.
  List<({String? account, Decimal number})> divided(
    Decimal amount,
    String currency,
    Iterable<({String account, String currency, Decimal number})> own,
  ) {
    final against = own.where((put) => put.number.sign == -amount.sign);
    final paid = <String, Decimal>{}, currencies = <String>{};
    for (final (:account, :currency, :number) in against.isEmpty ? own : against) {
      paid[account] = (paid[account] ?? Decimal.zero) + number.abs();
      currencies.add(currency);
    }
    if (paid.isEmpty) return [if (whose is Everyone) (account: null, number: amount)];
    // Different currencies can't be compared here, so then each counts the same.
    if (currencies.length > 1) paid.updateAll((_, _) => Decimal.one);
    final all = paid.values.fold(Decimal.zero, (sum, number) => sum + number);
    final parts = <({String? account, Decimal number})>[];
    var until = Decimal.zero, given = Decimal.zero;
    for (final MapEntry(key: account, value: number) in paid.entries) {
      until += number;
      // Up to and with this one, so that nothing gets lost by rounding each.
      final upTo = until == all || all.isZero
          ? amount
          : (amount * until / all).withScale(amount.scale < 2 ? 2 : amount.scale);
      if (of(account) case final share?) {
        parts.add((account: account, number: share.of(upTo - given, currency)));
      }
      given = upTo;
    }
    return parts;
  }
}
