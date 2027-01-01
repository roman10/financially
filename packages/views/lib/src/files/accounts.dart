import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'held.dart';
import 'missing.dart';

/// A bank account that files were read for, in all of its currencies.
class AccountInFiles {
  const AccountInFiles({
    required this.title,
    required this.files,
    required this.months,
    required this.result,
    required this.needsYou,
    required this.toLookAt,
    required this.isWhole,
    this.rows = '',
  });
  final String title;
  final int files;

  /// `80 rows in S$, 20 in US$`, of the files that were asked about. Empty if they are in one currency.
  final String rows;

  /// The same months and cells as on the first screen, the newest last. With several currencies, the
  /// one that needs a look most counts.
  final List<(Month, Known)> months;

  /// `All proven`, or `11 proven, 1 gap`.
  final String result;
  final bool needsYou;

  /// The file to open: the first that needs somebody, or else the newest.
  final String toLookAt;

  /// Whether rows are missing in the files that were asked about, or why nobody can tell, in plain
  /// sentences.
  final String isWhole;
}

/// The accounts that some files are about, with everything in the ledger about them. Null if none of
/// the files is in the ledger any more, because the import was taken back.
class AccountsInFilesQuery extends LedgerQuery<List<AccountInFiles>?> {
  AccountsInFilesQuery(Iterable<String> fileIds, {required this.today})
    : _fileIds = ([...fileIds]..sort()).join(' ');
  final String _fileIds;
  final Day today;

  @override
  Object? get given => (_fileIds, today);

  @override
  List<AccountInFiles>? answer(LedgerNow now) {
    final HeldFiles(:byId) = HeldFiles.of(now);
    final wanted = {if (_fileIds.isNotEmpty) ..._fileIds.split(' ')};
    if (wanted.isNotEmpty && !wanted.any(byId.containsKey)) return null;
    final byAccount = <String, List<(HeldFile, HeldPart)>>{};
    for (final file in byId.values) {
      for (final part in file.parts) {
        (byAccount[part.account] ??= []).add((file, part));
      }
    }
    final months = monthsOfAccounts(now, today);
    return [
      for (final MapEntry(key: account, value: held) in byAccount.entries)
        if (held.any((of) => wanted.contains(of.$1.id)))
          _account(now, account, held, months[account] ?? const [], wanted),
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  AccountInFiles _account(
    LedgerNow now,
    String account,
    List<(HeldFile, HeldPart)> held,
    List<(Month, Known)> months,
    Set<String> wanted,
  ) {
    final byFile = <String, FileState>{};
    var newest = held.first.$1, hasBalances = false;
    for (final (file, part) in held) {
      if ((file.month ?? '').compareTo(newest.month ?? '') > 0) newest = file;
      final state = part.state == FileState.missing || file.unreadLines == 0
          ? part.state
          : part.state.or(file.state);
      byFile[file.id] = byFile[file.id]?.or(state) ?? state;
      hasBalances = hasBalances || part.proof != Proof.noBalance;
    }
    int count(FileState state) => byFile.values.where((of) => of == state).length;
    final proven = count(FileState.proven), missing = count(FileState.missing);
    final unread = count(FileState.unread), unproven = count(FileState.unproven);
    final without = months.where((month) => month.$2 == Known.noFile).length;
    // Each file can add up although they don't go on from each other.
    final gaps = {
      for (final (month, known) in missing + unread == 0 ? months : const <(Month, Known)>[])
        if (known == Known.gap) '$month',
    };
    final isApart = gaps.isNotEmpty;
    final result = switch ((proven, unproven, missing + unread + without + (isApart ? 1 : 0))) {
      (_, 0, 0) => 'All proven',
      (0, _, 0) => hasBalances ? 'Not proven yet' : 'No balance to check',
      _ => [
        if (proven > 0) '$proven proven',
        if (missing > 0) counted(missing, 'gap'),
        if (isApart) 'a gap between files',
        if (unread > 0) '$unread not fully read',
        if (unproven > 0) hasBalances ? '$unproven not proven yet' : 'no balance to check',
        if (without > 0) '${counted(without, 'month')} without a file',
      ].join(', '),
    };
    return AccountInFiles(
      title: now.names.of(account),
      files: byFile.length,
      months: months,
      result: result[0].toUpperCase() + result.substring(1),
      needsYou: missing + unread > 0 || isApart,
      toLookAt: held
          .map((of) => of.$1.id)
          .firstWhere((id) => byFile[id]!.needsYou, orElse: () => newest.id),
      isWhole: held.any((of) => wanted.contains(of.$1.id) && gaps.contains(of.$1.month))
          ? 'The balances of these files don’t go on from each other. One in between can be missing, '
                'or one of them is of another account.'
          : _isWhole([
              for (final of in held)
                if (wanted.contains(of.$1.id)) of,
            ]),
      rows: _rows(now, held, wanted),
    );
  }

  static String _rows(LedgerNow now, List<(HeldFile, HeldPart)> held, Set<String> wanted) {
    final parts = {
      for (final (file, part) in held)
        if (wanted.contains(file.id)) part.id: part.currency,
    };
    if ({...parts.values}.length < 2) return '';
    final counts = <String, int>{}, rows = HeldFiles.of(now).rows;
    for (final id in {for (final (file, _) in held) file.id}.where(wanted.contains)) {
      for (final row in rows[id] ?? const <HeldRow>[]) {
        if (parts[row.record?.fields['statement']] case final currency?) {
          counts[currency] = (counts[currency] ?? 0) + 1;
        }
      }
    }
    final most = counts.entries.toList()
      ..sort((a, b) => a.value == b.value ? a.key.compareTo(b.key) : b.value.compareTo(a.value));
    return [
      for (final (i, MapEntry(key: currency, value: count)) in most.indexed)
        '${i == 0 ? counted(count, 'row') : count} in ${currencySymbols[currency] ?? currency}',
    ].join(', ');
  }

  String _isWhole(List<(HeldFile, HeldPart)> held) {
    final parts = [for (final (_, part) in held) part];
    final missing = [
      for (final part in parts)
        if (part.state == FileState.missing) part,
    ];
    if (missing case [HeldPart(missing: final amount?, :final currency)]) {
      return '${Money(amount.abs(), currency).text} is missing. The bank counts it, but no row here '
          'shows it.';
    }
    if (missing.isNotEmpty) {
      return 'The rows don’t lead to the bank’s balance, so some are missing.';
    }
    final unread = {for (final (file, _) in held) file}.fold(0, (sum, of) => sum + of.unreadLines);
    final isProven = parts.every((part) => part.state == FileState.proven);
    if (unread > 0 && !isProven) {
      return '${counted(unread, 'line')} couldn’t be read, so some may be missing.';
    }
    if (!isProven) {
      return parts.every((part) => part.proof == Proof.noBalance)
          ? 'The bank gives no balance with them, so nobody can tell whether some are missing.'
          : 'The next file of this account can prove that none is missing.';
    }
    final stated = [for (final part in parts) ?part.lastStated]..sort();
    return stated.isEmpty
        ? 'The rows fit the bank’s balances before and after them, so none is missing.'
        : 'The rows lead to the bank’s balance on ${stated.last.longNear(today)}, so none is missing.';
  }
}
