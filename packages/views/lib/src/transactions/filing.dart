import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/message.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import 'payee.dart';
import 'sides.dart';

/// Says what transactions were for.
class FileUnder extends LedgerChange<Message> {
  /// [account] is a category, or an own account that the money moved to or came from.
  const FileUnder(this.entryIds, String this.account) : category = '', isIncome = false;

  /// For a category as a person writes it, which may be new.
  const FileUnder.named(this.entryIds, this.category, {required this.isIncome}) : account = null;

  final List<String> entryIds;
  final String? account;
  final String category;
  final bool isIncome;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger, :names) = now;
    final to = account ?? names.accountFor(category, isIncome: isIncome);
    if (to == null) throw ArgumentError('Write a name with letters in it.');
    final side = Sides.of(now)[entryIds.first], isOne = entryIds.length == 1;
    final what = switch (side) {
      final side? when isOne && now.titleOf(side.entry).isNotEmpty => now.titleOf(side.entry),
      _ => counted(entryIds.length, 'transaction'),
    };
    // Nobody thinks of what the owner lent as a transfer.
    final isFiled = isCategory(to) || to == loanFromOwner;
    final name = names.of(to), others = isOne && isFiled ? _likeIt(now) : const <String>[];
    final cameIn = side?.own.firstOrNull?.number.isNegative == false;
    final batch = ledger.categorise(
      {for (final id in entryIds) id: to},
      label: isFiled
          ? 'Filed $what under $name'
          : 'Made $what a transfer ${cameIn ? 'from' : 'to'} $name',
    );
    return Message(
      switch (isFiled) {
        true when isOne => 'Filed under $name',
        true => '${counted(entryIds.length, 'transaction')} filed under $name',
        false => 'Now a transfer ${cameIn ? 'from' : 'to'} $name',
      },
      undo: batch?.id,
      also: batch == null || others.isEmpty
          ? null
          : ('Same for ${counted(others.length, 'other')}', FileUnder(others, to)),
    );
  }

  /// Those with the same payee that were for the same until now.
  List<String> _likeIt(LedgerNow now) {
    final sides = Sides.of(now), side = sides[entryIds.single];
    if (side == null) return const [];
    final before = _soleOf(side);
    if (textOf(side.entry).isEmpty || before == null) return const [];
    final payee = payeeIn(now, side.entry);
    return [
      for (final other in sides.all)
        if (!identical(other, side) &&
            !other.isMove &&
            !other.isTrade &&
            _soleOf(other) == before &&
            payeeIn(now, other.entry) == payee)
          other.entry.id!,
    ];
  }

  static String? _soleOf(Side side) =>
      side.purposes.length == 1 ? side.purposes.single.account : null;
}

/// Deletes something that a person entered.
class DeleteTyped extends LedgerChange<Message> {
  const DeleteTyped(this.entryId);
  final String entryId;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final ledger = now.ledger, entry = ledger.entry(entryId);
    if (entry is! Transaction) throw ArgumentError('This isn’t in the ledger any more.');
    final title = now.titleOf(entry), what = title.isEmpty ? 'a transaction' : title;
    final batch = ledger.delete('Deleted $what', [entryId]);
    ledger.settle();
    return Message(title.isEmpty ? 'Deleted' : '$title deleted', undo: batch?.id);
  }
}
