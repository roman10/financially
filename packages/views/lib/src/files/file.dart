import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/history.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import '../transactions/sides.dart';
import 'held.dart';
import 'source.dart';

/// A row that was read from a file.
class FileRow {
  const FileRow({
    required this.id,
    required this.line,
    required this.endLine,
    required this.places,
    required this.day,
    required this.title,
    required this.purpose,
    required this.isUnsorted,
    required this.money,
    required this.isOwed,
    required this.entryId,
  });

  /// Two rows can stand on one line, such as a payment and its fee.
  final String id;

  /// Its lines in the file, counted from 1, through all pages of a PDF.
  final int line, endLine;

  /// Where it stands on the pages of a PDF.
  final List<PagePlace> places;
  final Day day;

  /// Who it was with, or what the bank wrote.
  final String title;

  /// The categories it was for, or that it moved money between accounts.
  final String purpose;

  /// Whether nobody has said yet what it was for.
  final bool isUnsorted;

  /// Below zero if it went out. Null if the file doesn't say, for a Beancount entry of many amounts.
  final Money? money;

  /// Whether the file is about money owed, and shows what adds to it without a sign.
  final bool isOwed;

  /// The transaction it stands for. Null if that was deleted, or isn't one.
  final String? entryId;

  /// As the bank writes it: a purchase on a card is `84.30`, and money back is `31.90 CR`.
  String get amount => switch (money) {
    null => '',
    final money when !isOwed || !money.isMoney => money.isMoney ? money.number : money.text,
    final money when money.amount.sign > 0 => '${money.number} CR',
    final money => money.negated.number,
  };
}

/// The rows of one account in a file, and how they add up. Amounts are what the account held, or if
/// it [isOwed], what was owed.
class FilePart {
  const FilePart({
    required this.account,
    required this.title,
    required this.rows,
    required this.state,
    required this.proof,
    required this.isOwed,
    required this.isCard,
    required this.opening,
    required this.more,
    required this.less,
    required this.closing,
    required this.missing,
    required this.missingLine,
  });

  /// In the ledger. Null if the file isn't there yet, and for a Beancount file, which can be about
  /// any.
  final String? account;
  final String title;
  final List<FileRow> rows;
  final FileState state;

  /// What the file alone proves. With [FileState.proven], the files around it can do the rest.
  final Proof proof;
  final bool isOwed, isCard;

  /// The bank's balances before and after the rows, as far as the file gives them.
  final Money? opening, closing;

  /// What added to the balance and what took from it. Null if there is no money in the file.
  final Money? more, less;

  /// What the rows lead to.
  Money? get reached => switch ((opening, more, less)) {
    (Money(:final amount, :final currency), final more?, final less?) => Money(
      amount + more.amount - less.amount,
      currency,
    ),
    _ => null,
  };

  /// How far that is from [closing], whichever is more.
  Money? get off => switch ((reached, closing)) {
    (final reached?, final closing?) => Money(
      (closing.amount - reached.amount).abs(),
      closing.currency,
    ),
    _ => null,
  };

  /// What the rows would need to have more, or below zero, less, to lead to [closing].
  final Money? missing;

  /// A line of the file with exactly the [missing] amount that no row was read from.
  final MissingLine? missingLine;
}

/// The page is null if the file isn't a PDF.
typedef MissingLine = ({int line, int? page});

/// Something in the file that a person may want to know, or has to look at.
typedef FileNote = ({int? line, String message, bool isUnread});

/// A file with everything read from it.
class FileShown {
  const FileShown({
    required this.id,
    required this.title,
    required this.name,
    required this.kind,
    required this.month,
    required this.state,
    required this.parts,
    required this.elsewhere,
    required this.notes,
    required this.source,
    required this.imported,
    this.canShare = false,
  });
  final String id;
  final String title;

  /// What the file was called.
  final String name;
  final String kind;
  final Month? month;
  final FileState state;

  /// One for each account. A Beancount file is one part.
  final List<FilePart> parts;

  /// How many of its rows are in another file too.
  final int elsewhere;
  final List<FileNote> notes;
  final FileSource source;

  /// What brought it, for taking it back. Other files can have come with it.
  final Past? imported;

  /// Whether the format that read it is the person's own, and can be given to others, see
  /// [ShareFormatQuery].
  final bool canShare;

  Iterable<FileRow> get rows => parts.expand((part) => part.rows);
}

/// A file with its rows and what it looks like. Null if it isn't in the ledger.
class FileQuery extends LedgerQuery<FileShown?> {
  const FileQuery(this.fileId);
  final String fileId;
  @override
  Object? get given => fileId;

  @override
  FileShown? answer(LedgerNow now) {
    final all = HeldFiles.of(now), file = all.byId[fileId];
    if (file == null) return null;
    final bytes = now.ledger.fileBytes(fileId), password = now.ledger.filePassword(fileId);
    final rows = all.rows[fileId] ?? const <HeldRow>[];
    // A file that a format of the person's own read is shown with that format.
    final format = now.formats().where((format) => format.id == file.format).firstOrNull;
    final look = bytes == null || file.isBeancount
        ? null
        : lookAt(file.name, bytes, format, password: password);
    final byPart = <String?, List<HeldRow>>{};
    for (final row in rows) {
      (byPart[row.record?.fields['statement'] as String?] ??= []).add(row);
    }
    final problems = look?.read?.problems;
    final parts = [
      if (file.isBeancount) _entries(all, now.names, rows),
      for (final part in file.parts) _part(all, now.names, part, byPart[part.id] ?? const [], look),
    ];
    final notes = <FileNote>[
      if (problems != null)
        for (final Problem(:line, :message, :code) in problems)
          (
            line: line ?? _lineInPdf(message, look!),
            message: message,
            isUnread: code == StatementFile.unreadRow,
          )
      else
        for (final (:line, :message, :code) in file.problems)
          (line: line, message: message, isUnread: code == StatementFile.unreadRow),
    ];
    return FileShown(
      id: fileId,
      title: file.title,
      name: file.fileName,
      kind: file.kind,
      month: file.month,
      state: file.state,
      parts: parts,
      elsewhere: rows.where((row) => all.isElsewhere(entryIn(row.evidence.fields)!)).length,
      notes: notes,
      imported: _importOf(now, fileId),
      canShare:
          format != null &&
          bytes != null &&
          password == null &&
          LedgerNow.isOwn(format) &&
          canShare(format),
      source: sourceFrom(
        bytes,
        look,
        isText: file.isBeancount,
        password: password,
        toShow: {
          for (final note in notes) ?note.line,
          for (final part in parts) ?part.missingLine?.line,
        },
      ),
    );
  }

  static FilePart _part(
    HeldFiles all,
    Names names,
    HeldPart part,
    List<HeldRow> held,
    FileLook? look,
  ) {
    final HeldPart(:account, :currency, :fields, :missing) = part;
    final isOwed = account.startsWith('Liabilities:');
    final number = fields['number'], where = fields['ledgerAccount'];
    // The balances aren't saved, but they are in the file.
    final again = look?.read?.statements
        .where(
          (statement) =>
              statement.currency == currency &&
              statement.account.number == number &&
              statement.account.ledgerAccount == where,
        )
        .firstOrNull;
    var more = Decimal.zero, less = Decimal.zero, hasMoney = false;
    // What a trade cost isn't part of the bank's balance if the money came from another account.
    final counted = again?.closing == null ? held : held.where((held) => !_isPaidElsewhere(held));
    for (final HeldRow(:record) in counted) {
      if (record!.fields['amount'] case final String text) {
        final amount = isOwed ? -Decimal.parse(text) : Decimal.parse(text);
        amount.isNegative ? less -= amount : more += amount;
        hasMoney = true;
      }
    }
    Money? shown(Decimal? amount) =>
        amount == null ? null : Money(isOwed ? -amount : amount, currency);
    return FilePart(
      account: account,
      title: part.title,
      rows: [
        for (final row in held)
          _row(all, names, row, account: account, currency: currency, isOwed: isOwed),
      ],
      state: part.state,
      proof: part.proof,
      isOwed: isOwed,
      isCard: isOwed && '$where'.split(':').contains('Card'),
      opening: shown(again?.opening),
      more: hasMoney ? Money(more, currency) : null,
      less: hasMoney ? Money(less, currency) : null,
      closing: shown(again?.closing),
      missing: part.state == FileState.missing ? shown(missing) : null,
      missingLine: part.state == FileState.missing && missing != null && look != null
          ? _lineWith(missing.abs(), look, held)
          : null,
    );
  }

  static bool _isPaidElsewhere(HeldRow row) => switch (row.record!.fields['trade']) {
    {'isPaidHere': true} || null => false,
    _ => true,
  };

  static final _spaces = RegExp(r'\s+');

  /// What is said about a line of a PDF starts with its page and its words.
  static int? _lineInPdf(String message, FileLook look) {
    for (final Row(:line, :places) in look.lines) {
      if (places.isEmpty) return null;
      final words = places.map((place) => place.text).join(' ').replaceAll(_spaces, ' ').trim();
      if (message.startsWith('On page ${places.first.page}, “$words”')) return line;
    }
    return null;
  }

  /// Null if there are several, or none.
  static MissingLine? _lineWith(Decimal amount, FileLook look, List<HeldRow> held) {
    final written = RegExp.escape(Money(amount, 'SGD').exactNumber).replaceAll(',', ',?');
    final wanted = RegExp('(?<![\\d.,])$written(?![\\d,]|\\.\\d)');
    final read = {
      for (final row in held)
        if (_place(row) case (:final line, :final endLine, places: _))
          for (var i = line; i <= endLine; i++) i,
    };
    final fits = look.lines.where(
      (line) => !read.contains(line.line) && line.cells.any(wanted.hasMatch),
    );
    return switch ([...fits.take(2)]) {
      [final only] => (line: only.line, page: only.places.firstOrNull?.page),
      _ => null,
    };
  }

  static FileRow _row(
    HeldFiles all,
    Names names,
    HeldRow row, {
    required String account,
    required String currency,
    required bool isOwed,
  }) {
    final Item(:id, :fields) = row.record!;
    final (:line, :endLine, :places) = _place(row);
    final entry = all.entries[entryIn(row.evidence.fields)];
    final title = entry == null ? '' : textOf(entry);
    return FileRow(
      id: id,
      line: line,
      endLine: endLine,
      places: places,
      day: Day.parse(fields['day'] as String),
      title: hideAmountsIn(title.isEmpty ? fields['text'] as String : title),
      purpose: entry == null ? 'Deleted' : _purpose(names, entry, account),
      isUnsorted: entry != null && _isUnsorted(entry),
      money: switch (fields) {
        {'trade': {'commodity': final String commodity, 'quantity': final String quantity}} =>
          names.amount(Decimal.parse(quantity), commodity),
        {'amount': final String amount} => Money(Decimal.parse(amount), currency),
        _ => null,
      },
      isOwed: isOwed,
      entryId: entry?.id,
    );
  }

  /// A Beancount file has no records, only the entries it brought.
  static FilePart _entries(HeldFiles all, Names names, List<HeldRow> held) => FilePart(
    account: null,
    title: '',
    rows: [
      for (final row in held)
        if (all.entries[entryIn(row.evidence.fields)] case final entry?)
          _entry(all, names, row, entry),
    ],
    state: FileState.unproven,
    proof: Proof.noBalance,
    isOwed: false,
    isCard: false,
    opening: null,
    more: null,
    less: null,
    closing: null,
    missing: null,
    missingLine: null,
  );

  static FileRow _entry(HeldFiles all, Names names, HeldRow row, Transaction entry) {
    final (:line, :endLine, :places) = _place(row);
    final own = all.booked[entry.id]
        ?.where(
          (posting) =>
              !isWithin(posting.account, 'Expenses') &&
              !isWithin(posting.account, 'Income') &&
              !isOwnersMoney(posting.account),
        )
        .firstOrNull;
    return FileRow(
      id: row.evidence.id,
      line: line,
      endLine: endLine,
      places: places,
      day: entry.day,
      title: hideAmountsIn(textOf(entry)),
      purpose: _purpose(names, entry, own?.account),
      isUnsorted: _isUnsorted(entry),
      money: own == null ? null : names.amount(own.number, own.currency),
      isOwed: false,
      entryId: entry.id,
    );
  }

  /// A trade has nothing to sort, also if the file doesn't say which account its money was in.
  static bool _isUnsorted(Transaction entry) =>
      !entry.isTrade && entry.postings.any((posting) => isToReview(posting.account));

  /// What the other side of a row says it was for.
  static String _purpose(Names names, Transaction entry, String? account) => entry.isTrade
      ? dealtIn(entry)
      : {
          for (final posting in entry.postings)
            if (posting.account != account)
              posting.account == inTransit ? 'Transfer' : names.of(posting.account),
        }.join(', ');

  static ({int line, int endLine, List<PagePlace> places}) _place(HeldRow row) {
    final place = row.evidence.fields['place'] as Map<String, Object?>, line = place['line'] as int;
    return (
      line: line,
      endLine: place['endLine'] as int? ?? line,
      places: [
        for (final piece in (place['inPdf'] ?? const []) as List<Object?>)
          if (piece case {
            'page': final int page,
            'box': [final num left, final num top, final num right, final num bottom],
            'text': final String text,
          })
            PagePlace(
              page: page,
              left: left.toDouble(),
              top: top.toDouble(),
              right: right.toDouble(),
              bottom: bottom.toDouble(),
              text: text,
            ),
      ],
    );
  }
}

/// The import that brought [fileId], which can be taken back with `TakeBack`. Null if the file isn't
/// there any more.
Past? _importOf(LedgerNow now, String fileId) {
  final batches = now.ledger.changes.history('file', fileId, withChanges: false);
  final undone = {for (final batch in batches) ?batch.undoes};
  return switch (batches.where((of) => of.undoes == null && !undone.contains(of.id)).lastOrNull) {
    final batch? => (batchId: batch.id, label: labelInWords(batch.label, () => now.names)),
    null => null,
  };
}
