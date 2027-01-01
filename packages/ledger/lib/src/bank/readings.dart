import '../statement.dart';
import 'held.dart';
import 'unnumbered.dart';

/// How the bank files held were read, to tell which of them a newer version reads in another way.
class HeldReadings {
  HeldReadings(this._held) {
    for (final HeldStatement(:fileId, :statement) in _held.statements) {
      (_statements[fileId] ??= []).add(statement);
    }
  }
  final BankFiles _held;
  final _statements = <String, List<Statement>>{};

  /// The files that something was read from.
  Iterable<String> get fileIds => _statements.keys;

  /// Whether [file] should take the place of what is held of the file [fileId]: it says something
  /// else now, and isn't worse. It is worse if it has fewer accounts, no rows any more, more
  /// rows that couldn't be read, or rows that don't add up any more.
  bool isBetter(StatementFile file, {required String fileId}) {
    final before = _statements[fileId];
    if (before == null) return false;
    final label = before
        .map((statement) => statement.account)
        .where((account) => account.number.isEmpty)
        .firstOrNull
        ?.label;
    final now = label == null ? file : labelled(file, label);
    if (_held.isReadAs(now, fileId: fileId)) return false;
    int wrong(List<Statement> of) => of.where((one) => one.proof == Proof.doesNotAddUp).length;
    final unread = now.problems.where((one) => one.code == StatementFile.unreadRow).length;
    bool hasRows(List<Statement> of) => of.any((one) => one.rows.isNotEmpty);
    return now.statements.length >= before.length &&
        (hasRows(now.statements) || !hasRows(before)) &&
        wrong(now.statements) <= wrong(before) &&
        unread <= _held.unreadIn(fileId);
  }
}
