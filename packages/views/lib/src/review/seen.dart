import 'dart:math';

import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/words.dart';

/// A row of a bank, or something that a person entered, as a question shows it.
class SeenRow {
  const SeenRow({
    required this.entryId,
    required this.account,
    required this.ledgerAccount,
    required this.day,
    required this.money,
    required this.text,
    String? name,
    this.typed,
    this.fee,
    required this.isAtBank,
    this.owners = const [],
    this.proof,
    this.provenEnd = 0,
  }) : _name = name ?? text;

  /// If the bank's text for this row or for the other one has the number of an account, that is
  /// [named].
  factory SeenRow.of(Movement movement, LedgerNow now, {NamedNumber? named}) {
    final Movement(:entry, :isAtBank) = movement;
    final account = now.names.of(movement.account), owners = now.owners;
    final isNaming = named?.entryId == entry.id;
    final BankText(:title, :typed, :fee) = readOf(entry);
    final text = textOf(entry), hasPayee = onOneLine(entry.payee ?? '').isNotEmpty;
    return SeenRow(
      entryId: entry.id!,
      account: account,
      ledgerAccount: movement.account,
      day: entry.day,
      money: Money(movement.amount, movement.currency),
      text: text.isEmpty ? 'No text' : text,
      name: text.isEmpty || hasPayee ? null : title,
      typed: hasPayee ? null : typed,
      fee: fee,
      isAtBank: isAtBank,
      // It goes without saying in a ledger of one person.
      owners: owners.everyone.length > 1 ? owners.of(movement.account) : const [],
      proof: named != null && isNaming ? _placeOf(named.word, text) : null,
      provenEnd: named != null && !isNaming ? _endOf(account, named) : 0,
    );
  }

  final String entryId;

  /// Its name on screen.
  final String account;

  /// The same in the ledger, such as `Assets:Bank:1234`.
  final String ledgerAccount;

  /// Whose [account] is. Empty if nobody has said so, or if the ledger is about one person only.
  final List<String> owners;

  /// Where [text] has the number of the other account, which proves that the two belong together.
  final ({int start, int end})? proof;

  /// How many letters and digits at the end of [account] are that number, if the other text has it.
  final int provenEnd;
  final Day day;

  /// Below zero if it left [account].
  final Money money;

  /// All that is written about it, as a bank wrote it.
  final String text;

  /// Who was paid or who paid, and what a person typed for it, if [text] tells.
  String get name => hideAmountsIn(_name);
  final String _name;
  final String? typed;

  /// What kind of fee it is, if it is one.
  final String? fee;
  final bool isAtBank;

  bool get isOut => money.amount.isNegative;

  /// [account], with whose it is: “Mei’s DBS •••• 1234”.
  String get whoseAccount =>
      owners.isEmpty || owners.every(account.contains) ? account : '${listed(owners)}’s $account';

  /// Which way the money went, for the line above [account]: “Left Mei’s account”.
  String get wentWhere {
    final went = isOut ? 'Left' : 'Reached';
    return owners.isEmpty ? went : '$went ${listed(owners)}’s account';
  }

  /// Without a sign, for a sentence that says which way it went.
  Money get size => isOut ? money.negated : money;
}

/// Where [word] is in [text], which can have hyphens in it. Null if a person wrote something else there.
({int start, int end})? _placeOf(String word, String text) {
  final letters = word.split('').map(RegExp.escape).join('-*');
  // Not within a longer number, but it can come after a mask, as in `XXXX1234`.
  final whole = RegExp('(?<![A-WYZ0-9]-*)$letters(?!-*[A-Z0-9])', caseSensitive: false);
  final found = whole.firstMatch(text);
  return found == null ? null : (start: found.start, end: found.end);
}

/// How much of the end of [account] is what [named] says, if its name ends with its number.
int _endOf(String account, NamedNumber named) {
  final last = account.split(' ').last.toUpperCase();
  if (last.length < 4 || !named.number.endsWith(last)) return 0;
  return min(last.length, named.word.length);
}

/// Where to see an entry: the line of the file it came from, or among the transactions if a person
/// entered it.
class WhereSeen extends LedgerQuery<Place> {
  const WhereSeen(this.entryId);
  final String entryId;
  @override
  Object? get given => entryId;

  @override
  Place answer(LedgerNow now) => switch (now.ledger.evidenceFor(entryId).firstOrNull) {
    Evidence(:final fileId, :final place) => FilesPlace(
      fileId: fileId,
      line: place['line'] as int?,
    ),
    null => TransactionsPlace(entryId: entryId),
  };
}

/// What an account was used for, or the name of one of a person's own accounts that the money went
/// to or came from.
class Purpose {
  const Purpose(this.name, {required String this.account, this.isToAdd = false});

  /// A category that isn't there yet.
  const Purpose.made(this.name) : account = null, isToAdd = false;
  final String name;

  /// Null for a new category.
  final String? account;

  /// Whether it is an account of the person's own that isn't there yet, which they found by typing.
  final bool isToAdd;

  /// What to call it where it can be chosen.
  String get choice => isNew
      ? 'New: $name'
      : isToAdd
      ? 'My account: $name'
      : name;

  bool get isNew => account == null;
  bool get isOwnAccount => account != null && !isCategory(account!);

  @override
  bool operator ==(Object other) =>
      other is Purpose && other.account == account && (!isNew || other.name == name);
  @override
  int get hashCode => Object.hash(account, isNew ? name : null);
}

/// How far [day] is from [from], such as “the same day” or “2 days later”.
String daysFrom(Day from, Day day) => switch (day.start.difference(from.start).inDays) {
  0 => 'the same day',
  1 => 'a day later',
  -1 => 'a day earlier',
  final days when days > 0 => '$days days later',
  final days => '${-days} days earlier',
};

/// `3 November`, with the year if it isn't that of [near].
String dayNear(Day day, Day near) =>
    day.start.year == near.start.year ? day.long : '${day.long} ${day.start.year}';
