import '../investments/events/company_event.dart';
import '../investments/events/event.dart';
import '../investments/events/said.dart';
import '../investments/events/split.dart';
import '../model.dart';
import 'file_splits.dart';

/// What happened to investments besides trades, by what people and files say, by the ids of the
/// transactions for it.
///
/// [ledger] has what people wrote themselves. Of an event whose transaction [isLeftOut], theirs
/// counts, or nothing does.
Map<String, InvestmentEvent> happenings(
  SaidEvents said,
  FileSplits files,
  List<Entry> ledger, {
  required bool Function(String id) isLeftOut,
}) => {
  ...said.counting,
  for (final split in files.untold)
    if (!ledger.any((entry) => _isWritten(split, entry))) split.id: split,
}..removeWhere((id, _) => isLeftOut(id));

/// Whether a person has already written [split] as a transaction of their own, or if it came with a
/// Beancount file.
bool _isWritten(Split split, Entry entry) {
  if (entry is! Transaction || entry.id == split.id) return false;
  if (!CompanyEvent.isNear(entry.day, split.day)) return false;
  final came = <String>{}, left = <String>{};
  for (final Posting(:account, :number, :currency, :cost) in entry.postings) {
    if (currency != split.commodity || cost == null || number == null) continue;
    (number.isNegative ? left : came).add(account);
  }
  return came.any(left.contains);
}
