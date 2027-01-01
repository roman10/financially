import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isOwned;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../review/seen.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import 'entry.dart';
import 'own.dart';

/// Something that a person typed before, with a line that means the same again today.
class Recent {
  const Recent({
    required this.line,
    required this.title,
    required this.about,
    required this.amount,
    required this.cameIn,
  });

  /// What [UnderstandQuery] reads as this, on the day that was asked about.
  final String line;
  final String title;

  /// What it was for and which account paid, or got the money: `Eating out · Cash`.
  final String about;

  /// With a plus if it [cameIn].
  final String amount;
  final bool cameIn;
}

/// The last few things that a person typed, the newest first and each once, to add them again. Those
/// that a bank shows by now count too, as the person has them now.
///
/// Whatever no line can say is left out, such as a payment for several things, so that nobody adds
/// something else than they see.
class RecentQuery extends LedgerQuery<List<Recent>> {
  const RecentQuery({required this.today});
  final Day today;
  @override
  Object? get given => today;

  static const _most = 5;

  /// So that a large ledger isn't searched to its start for the last one, nor many lines tried.
  static const _mostDays = 365, _mostTried = 30;

  @override
  List<Recent> answer(LedgerNow now) {
    final ledger = now.ledger, own = OwnAccounts.of(now), found = <Recent>[], tried = <Object>{};
    final typedAs = {for (final match in ledger.typedMatches) match.row: match.typed};
    final oldest = today.addDays(-_mostDays);
    for (final entry in ledger.entries.reversed) {
      if (entry.day.compareTo(oldest) < 0 || tried.length == _mostTried) break;
      if (entry is! Transaction) continue;
      // What the app itself writes down, such as what a bank lent, has no payee.
      final again = onOneLine(entry.payee ?? '').isEmpty ? null : _again(entry, now);
      if (again == null || ledger.evidenceFor(typedAs[entry.id] ?? entry.id!).isNotEmpty) continue;
      if (!tried.add(_meaning(again))) continue;
      final line = _linesFor(again, own).where((line) {
        final entry = UnderstandQuery(line, today: today).answer(now).entry;
        return entry != null && _meaning(entry) == _meaning(again);
      }).firstOrNull;
      if (line == null) continue;
      found.add(_recent(line, again, now.names));
      if (found.length == _most) break;
    }
    return found;
  }

  /// The same as [entry], but today. Null if it isn't one amount from or to an account of the person's
  /// own.
  NewEntry? _again(Transaction entry, LedgerNow now) {
    if (entry.postings case [final a, final b]) {
      final Posting(:number, :currency) = a;
      if (number == null || number.isZero) return null;
      if (currency == null || b.currency != currency) return null;
      if (b.number != -number || a.isUnits || b.isUnits) return null;
      final left = number.isNegative ? a : b, came = number.isNegative ? b : a;
      final isOut = isOwned(left.account);
      final own = isOut ? left.account : came.account, other = isOut ? came.account : left.account;
      final isOpen = other == expensesToReview || other == incomeToReview;
      return NewEntry(
        title: capital(onOneLine(entry.payee!)),
        day: today,
        money: Money(number.abs(), currency),
        account: Purpose(now.names.of(own), account: own),
        purpose: isOpen ? null : Purpose(now.names.of(other), account: other),
        isOut: isOut,
      );
    }
    return null;
  }

  /// All that has to be the same.
  static Object _meaning(NewEntry entry) {
    final NewEntry(:title, :day, :money, :account, :purpose, :isOut, :shares) = entry;
    return (title, day, money, account, purpose, isOut, shares);
  }

  /// Lines that may say it, the shortest first.
  static Iterable<String> _linesFor(NewEntry entry, OwnAccounts own) sync* {
    final NewEntry(:title, :money, :account, :purpose, :isOut) = entry;
    final name = own.wordsFor(account.account!);
    if (name == null) return;
    final isMove = purpose != null && purpose.isOwnAccount;
    final to = isMove ? own.wordsFor(purpose.account!) : null;
    if (isMove && to == null) return;
    final ends = [
      if (isMove)
        ' from $name to $to'
      else ...[
        if (account.account == cashAccount) '',
        isOut ? ' with $name' : ' into $name',
      ],
    ];
    final amounts = Money.exactly(() => [money.number, money.text.replaceAll('\u00a0', ' ')]);
    for (final end in ends) {
      for (final what in [title, if (purpose != null && !isMove) '$title for ${purpose.name}']) {
        for (final sign in ['', if (!isOut) '+']) {
          for (final amount in amounts) {
            yield '$sign$amount $what$end';
          }
        }
      }
    }
  }

  static Recent _recent(String line, NewEntry entry, Names names) {
    final NewEntry(:title, :money, :account, :purpose, :isOut) = entry;
    return Recent(
      line: line,
      title: title,
      about: purpose != null && purpose.isOwnAccount
          ? '${account.name} to ${purpose.name}'
          : '${purpose?.name ?? names.of(expensesToReview)} · ${account.name}',
      amount: isOut ? money.text : money.signed,
      cameIn: !isOut,
    );
  }
}
