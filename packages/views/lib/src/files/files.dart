import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'held.dart';

/// A file in the list.
class FileInList {
  const FileInList({
    required this.id,
    required this.title,
    required this.kind,
    required this.state,
    required this.month,
    required this.days,
    required this.missing,
    required this.unread,
  });
  final String id;

  /// The accounts it is about, such as “UOB card •••• 4417”, or its own name if there are none.
  final String title;

  /// `CSV`, `PDF`, `Excel`, or `Beancount`.
  final String kind;
  final FileState state;

  /// Null if it has no days, such as a Beancount file.
  final Month? month;
  final (Day first, Day last)? days;

  /// What is missing, if the file is about one account.
  final Money? missing;

  /// How many of its lines couldn't be read.
  final int unread;

  /// `13 Nov to 11 Dec`
  String? period(Day today) => switch (days) {
    null => null,
    (final first, final last) when first == last => first.near(today),
    (final first, final last) =>
      '${first.start.year == last.start.year ? first.short : first.near(today)} to '
          '${last.near(today)}',
  };

  /// Under its [title]: what is wrong with it, or else its kind and days.
  String detail(Day today) => switch (this) {
    FileInList(state: FileState.missing, :final missing?) => '${missing.text} missing',
    FileInList(state: FileState.missing) => 'Doesn’t add up',
    FileInList(state: FileState.unread) => '${counted(unread, 'line')} not read',
    _ => [kind, ?period(today)].join(', '),
  };

  /// All of it for VoiceOver, which can't see the sign of its [state].
  String said(Day today) => [
    title,
    kind,
    ?period(today),
    switch (state) {
      FileState.proven => 'proven',
      FileState.unproven => 'not proven',
      FileState.unread || FileState.missing => detail(today),
    },
  ].join(', ');
}

/// The files that were read, newest first.
class FilesQuery extends LedgerQuery<List<FileInList>> {
  const FilesQuery();

  @override
  List<FileInList> answer(LedgerNow now) =>
      [
        for (final file in HeldFiles.of(now).byId.values)
          FileInList(
            id: file.id,
            title: file.title,
            kind: file.kind,
            state: file.state,
            month: file.month,
            days: file.days,
            missing: switch ([...file.parts.where((part) => part.state == FileState.missing)]) {
              [HeldPart(:final missing?, :final currency)] => Money(missing.abs(), currency),
              _ => null,
            },
            unread: file.unreadLines,
          ),
      ]..sort((a, b) {
        final byMonth = (b.month ?? '').compareTo(a.month ?? '');
        if (byMonth != 0) return byMonth;
        final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
      });
}
