import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'alike.dart';
import 'asked.dart';
import 'seen.dart';

/// How many changes there are in [ledger]. More after each.
int revisionOf(Ledger ledger) => ledger.changes.known.values.fold(0, (sum, seq) => sum + seq);

/// What an answer says once it is in the ledger.
class Answered extends Message {
  Answered(super.text, Ledger ledger, {super.undo, super.also}) : revision = revisionOf(ledger);

  /// Of the ledger with the answer in it, so that the screen can tell whether what it gets next
  /// knows of it.
  final int revision;
}

/// The entries that [question] is about, with those that it could be the same as.
Set<String> _idsIn(Question question) => {
  question.about.entry.id!,
  if (question case WhichEntry(:final candidates))
    for (final other in candidates) other.entry.id!,
};

/// Whether it is still asked if two entries are the same.
bool _isAsked(LedgerNow now, String entryId, String otherId) =>
    now.ledger.questions.any((question) => _idsIn(question).containsAll([entryId, otherId]));

/// What an answer says if its question went away before it got here. A sync can bring an answer from
/// another device, or a file that settles it, while the question is still on the screen. That
/// counts, because the person hasn't seen it.
const _settled = 'That was settled already';

/// What a person says that the money in some rows was for.
class FiledAs {
  const FiledAs(
    this.entryIds,
    this.purpose, {
    required this.title,
    required this.key,
    this.elsewhere = 0,
    this.isMoneyBack = false,
  });

  FiledAs.of(AskedFor asked, Purpose purpose, {bool isMoneyBack = false})
    : this(
        asked.entryIds.toList(),
        purpose,
        // It becomes a part of what the change is called.
        title: Money.exactly(() => asked.title),
        key: asked.key,
        elsewhere: asked.elsewhere,
        isMoneyBack: isMoneyBack,
      );

  /// All that [asked] is about, each under what is proposed or what the person changed it to.
  static List<FiledAs> allOf(AskedAll asked) {
    // A new category for money both out and in is one for spending, like those that are there.
    final spent = {
      for (final AskedFor(:isOut, :changedTo) in asked.parts)
        if (isOut && changedTo != null && changedTo.isNew) changedTo,
    };
    return [
      for (final part in asked.parts)
        FiledAs.of(part, part.purpose!, isMoneyBack: !part.isOut && spent.contains(part.purpose)),
    ];
  }

  final List<String> entryIds;
  final Purpose purpose;
  final String title;
  final AlikeKey key;

  /// How many rows of other months are like these.
  final int elsewhere;

  /// Whether a new category is one for spending although the money came in.
  final bool isMoneyBack;

  String accountIn(LedgerNow now) =>
      purpose.account ??
      now.names.accountFor(purpose.name, isIncome: !key.isOut && !isMoneyBack) ??
      (throw ArgumentError('“${purpose.name}” can’t be a category. Use letters in its name.'));
}

/// Files rows under what they were for. Several answers make one change, because the ledger takes
/// longer to settle than a person to answer.
///
/// Only what is still asked is filed.
class FileAnswers extends LedgerChange<Answered> {
  const FileAnswers(this.answers);
  final List<FiledAs> answers;

  @override
  Answered make(LedgerNow now, void Function(Object) tell) {
    final asked = {for (final question in now.ledger.questions) ..._idsIn(question)};
    final accounts = <String, String>{}, names = <String>{}, settled = <String>{};
    for (final answer in answers) {
      final ids = answer.entryIds.where(asked.contains).toList();
      settled.addAll(answer.entryIds.where((id) => !asked.contains(id)));
      if (ids.isEmpty) continue;
      names.add(answer.purpose.name);
      final account = answer.accountIn(now);
      for (final id in ids) {
        accounts[id] = account;
      }
    }
    if (accounts.isEmpty) return Answered(_settled, now.ledger);
    final count = accounts.length;
    final where = names.length == 1 ? ' under ${names.single}' : '';
    final one = answers.singleOrNull;
    final batch = now.ledger.categorise(
      accounts,
      label: one != null && count == 1
          ? 'Filed ${one.title}$where'
          : 'Filed ${counted(count, 'transaction')}$where',
    );
    final left = switch (settled.length) {
      0 => '',
      1 => ', 1 was settled already',
      final many => ', $many were settled already',
    };
    return Answered(
      '${count == 1 ? 'Filed' : '${counted(count, 'transaction')} filed'}$where$left',
      now.ledger,
      undo: batch?.id,
      also: one == null || one.elsewhere == 0
          ? null
          : ('Same for ${one.elsewhere} in other months', FileAllAlike(one.key, one.purpose)),
    );
  }
}

/// Files everything that is still asked about rows like some, in all months.
class FileAllAlike extends LedgerChange<Answered> {
  const FileAllAlike(this.key, this.purpose);
  final AlikeKey key;
  final Purpose purpose;

  @override
  Answered make(LedgerNow now, void Function(Object) tell) {
    final ids = [for (final question in allAlike(now, key)) question.about.entry.id!];
    if (ids.isEmpty) return Answered('They are filed already', now.ledger);
    return FileAnswers([FiledAs(ids, purpose, title: '', key: key)]).make(now, tell);
  }
}

/// Says that two entries are about the same money.
class SaySameMoney extends LedgerChange<Answered> {
  const SaySameMoney(this.entryId, this.otherId, {required this.kind});
  final String entryId, otherId;
  final MatchKind kind;

  @override
  Answered make(LedgerNow now, void Function(Object) tell) {
    if (!_isAsked(now, entryId, otherId)) return Answered(_settled, now.ledger);
    final batch = now.ledger.sayTheSame(entryId, otherId);
    return Answered(
      kind == MatchKind.transfer ? 'Matched as one transfer' : 'Merged into one',
      now.ledger,
      undo: batch?.id,
    );
  }
}

/// Says that an entry isn't about the same money as any of [otherIds].
class SayOtherMoney extends LedgerChange<Answered> {
  const SayOtherMoney(this.entryId, this.otherIds, {required this.kind});
  final String entryId;
  final List<String> otherIds;
  final MatchKind kind;

  @override
  Answered make(LedgerNow now, void Function(Object) tell) {
    final asked = [
      for (final id in otherIds)
        if (_isAsked(now, entryId, id)) id,
    ];
    if (asked.isEmpty) return Answered(_settled, now.ledger);
    final batch = now.ledger.sayNotTheSame(entryId, asked);
    return Answered(
      kind == MatchKind.transfer ? 'Left unmatched' : 'Kept as two',
      now.ledger,
      undo: batch?.id,
    );
  }
}

/// Takes a transfer apart, or what a person entered and the bank's row for it. It lasts when more
/// files come.
class Separate extends LedgerChange<Answered> {
  const Separate(this.entryId, this.otherId);
  final String entryId, otherId;

  @override
  Answered make(LedgerNow now, void Function(Object) tell) {
    final batch = now.ledger.sayNotTheSame(entryId, [otherId]);
    return Answered('Separated', now.ledger, undo: batch?.id);
  }
}
