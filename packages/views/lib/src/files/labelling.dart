import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;

import '../ledger/link.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import 'file.dart';
import 'held.dart';
import 'import.dart';
import 'new_layout.dart';
import 'source.dart';
import 'table_file.dart';

/// A file that no format fits, as a table whose columns a person can label.
class FileToLabel {
  const FileToLabel({
    required this.name,
    required this.currency,
    required this.table,
    required this.guess,
    this.bank = '',
    this.changed,
  });

  /// What the file is called.
  final String name;

  /// The currency that most accounts in the ledger are in, to start from.
  final String currency;

  /// Its lines, as a file that was read is shown.
  final TableSource table;

  /// What its contents suggest about its columns.
  final LabelGuess guess;

  /// What the file suggests that the bank is called. Empty if nothing does.
  final String bank;

  /// Set if it looks like a file of a kind that the app knows, whose columns the bank has changed.
  final ChangedLayout? changed;
}

/// A file that no format fits. It isn't in the ledger: nothing about it is saved before a person says
/// to keep the format.
class FileToLabelQuery extends LedgerQuery<FileToLabel> {
  const FileToLabelQuery(this.file);
  final TableFile file;

  @override
  Object? get given => file;

  @override
  FileToLabel answer(LedgerNow now) {
    final table = tableToLabel(file.bytes)!, guess = guessLabels(table), formats = now.formats();
    return FileToLabel(
      name: p.basename(file.name),
      currency: now.usualCurrency,
      table: tableFrom(table),
      guess: guess,
      bank:
          bankFor(table, guess, file.name, known: {for (final format in formats) format.bank}) ??
          '',
      changed: changedLayout(table, guess, formats),
    );
  }
}

/// [table] as the lines of a file that was read, so that the same view shows it.
TableSource tableFrom(LabelTable table) => TableSource(
  lines: [
    for (final Row(:line, :endLine, :cells) in table.lines)
      (
        line: line,
        endLine: endLine,
        cells: [for (var i = 0; i < table.width; i++) i < cells.length ? cells[i] : ''],
      ),
  ],
  // The person says which line has the names, so the view is told that each time.
  header: null,
  numbers: const {},
);

/// [labels] with the names that the line a person chose gives the columns. What a column is called
/// comes from the file and not from the person, so it follows the line they chose.
Labels namedFrom(Labels labels, LabelTable table) =>
    labels.changed(names: namesOn(table, labels.header));

/// What a person's labels make of a file: the transactions that come out of it, and whether they
/// add up to the bank's own balance. Nothing of it is saved.
class LabelPreview {
  const LabelPreview({required this.needs, this.file, this.unread = const []});

  /// What the labels still need before the file can be read, in plain sentences.
  final List<String> needs;

  /// The file as it would be once it is imported. Null while something is in [needs].
  final FileShown? file;

  /// The lines that couldn't be read and could be left out, the first of each kind.
  final List<LineLeft> unread;
}

/// A line that couldn't be read. [text] is what the bank wrote on it, and [pattern] fits every line
/// that starts with the same words, see [Labels.skip].
typedef LineLeft = ({int line, String text, String pattern});

/// Reads a file with a format made from a person's labels, without keeping either.
class LabelPreviewQuery extends LedgerQuery<LabelPreview> {
  const LabelPreviewQuery(this.file, this.labels, {this.isExact = false});
  final TableFile file;
  final Labels labels;

  /// Whether the person wants to see the amounts of this file, though others are hidden.
  @override
  final bool isExact;

  @override
  Object? get given => (file, labels, isExact);

  @override
  LabelPreview answer(LedgerNow now) {
    final formats = now.formats(), table = tableToLabel(file.bytes)!;
    final named = namedFrom(labels, table);
    final Labelled(:read, :needs) = readLabelled(
      p.basename(file.name),
      file.bytes,
      named,
      id: idForOwnFormat(named, taken: {for (final format in formats) format.id}),
      others: formats,
    );
    if (read == null) return LabelPreview(needs: needs);
    final shown = shownFromStatements(read, tableFrom(table));
    return LabelPreview(needs: const [], file: shown, unread: _unread(shown, table));
  }
}

List<LineLeft> _unread(FileShown shown, LabelTable table) {
  final wrong = {
    for (final note in shown.notes)
      if (note.isUnread) note.line,
  };
  final kinds = <String, LineLeft>{};
  for (final row in table.lines) {
    if (!wrong.contains(row.line)) continue;
    if (patternForLine(row, separator: table.separator) case final pattern?) {
      kinds[pattern] ??= (
        line: row.line,
        text: row.cells.where((cell) => cell.isNotEmpty).join(' '),
        pattern: pattern,
      );
    }
  }
  return [...kinds.values];
}

/// A file that was read, as a screen shows one that is in the ledger already. Its rows have no
/// transactions yet, because nothing is saved.
FileShown shownFromStatements(StatementFile read, TableSource? table) {
  final notes = <FileNote>[
    for (final Problem(:line, :message, :code) in read.problems)
      (line: line, message: message, isUnread: code == StatementFile.unreadRow),
  ];
  final unread = notes.where((note) => note.isUnread).length;
  final parts = [for (final statement in read.statements) _part(statement, read.statements.length)];
  final ending = read.name.contains('.') ? read.name.split('.').last.toUpperCase() : '';
  final days = [
    for (final part in parts)
      for (final row in part.rows) row.day,
  ]..sort();
  return FileShown(
    id: '',
    title: [
      ...{for (final part in parts) part.title},
    ].join(' and '),
    name: p.basename(read.name),
    kind: switch (ending) {
      'CSV' => ending,
      'XLS' || 'XLSX' => 'Excel',
      _ => 'File',
    },
    month: days.lastOrNull?.month,
    state: parts.fold(
      parts.isEmpty ? FileState.unproven : FileState.proven,
      (state, part) => state.or(
        unread > 0 && part.state != FileState.proven ? part.state.or(FileState.unread) : part.state,
      ),
    ),
    parts: parts,
    elsewhere: 0,
    notes: notes,
    source: table ?? const NoSource(),
    imported: null,
  );
}

FilePart _part(Statement statement, int of) {
  final Statement(:account, :currency, :rows, :proof, :missing, :opening, :closing) = statement;
  final isOwed = account.ledgerAccount.startsWith('Liabilities:');
  var more = Decimal.zero, less = Decimal.zero, hasMoney = false;
  for (final row in rows) {
    if (row.amount case final amount?) {
      final held = isOwed ? -amount : amount;
      held.isNegative ? less -= held : more += held;
      hasMoney = true;
    }
  }
  Money? shown(Decimal? amount) =>
      amount == null ? null : Money(isOwed ? -amount : amount, currency);
  return FilePart(
    account: null,
    title: '${account.bank}${of > 1 ? ' $currency' : ''}',
    rows: [
      for (final (i, row) in rows.indexed)
        FileRow(
          id: '$i',
          line: row.line,
          endLine: row.endLine,
          places: row.places,
          day: row.day,
          title: hideAmountsIn(row.text),
          purpose: '',
          isUnsorted: true,
          money: switch (row.trade) {
            final trade? => Money(trade.quantity, trade.commodity),
            null => row.amount == null ? null : Money(row.amount!, currency),
          },
          isOwed: isOwed,
          entryId: null,
        ),
    ],
    state: switch (proof) {
      Proof.addsUp => FileState.proven,
      Proof.doesNotAddUp => FileState.missing,
      _ => FileState.unproven,
    },
    proof: proof,
    isOwed: isOwed,
    isCard: false,
    opening: shown(opening),
    more: hasMoney ? Money(more, currency) : null,
    less: hasMoney ? Money(less, currency) : null,
    closing: shown(closing),
    missing: proof == Proof.doesNotAddUp ? shown(missing) : null,
    missingLine: null,
  );
}

/// The format that a person made by labelling the columns of a file, or by saying that what the app made
/// of it is right. Every file with the same layout is read with it once it is kept, see
/// [ReadFiles.keeping].
///
/// Nothing of either is saved before that. The format is a small file of its own next to the ledger,
/// see [FormatsFolder], or only in the ledger where there is no such folder, as on a phone.
class KeepFormat {
  const KeepFormat(this.file, this.labels, {this.others = const []});

  /// The file whose columns were labelled.
  final TableFile file;
  final Labels labels;

  /// More files that wait for a format. Those with the same layout are read with this one.
  final List<TableFile> others;

  /// Those of [others] that are like [file], and those that aren't.
  ({List<TableFile> alike, List<TableFile> apart}) sorted() {
    Object layout(TableFile of) {
      final table = tableToLabel(of.bytes)!;
      return layoutOf(table, guessLabels(table));
    }

    final its = others.isEmpty ? null : layout(file);
    final alike = <TableFile>[], apart = <TableFile>[];
    for (final other in others) {
      (layout(other) == its ? alike : apart).add(other);
    }
    return (alike: alike, apart: apart);
  }

  /// Gives back the format. [Kept.id] is null if there is no folder to keep it in.
  Kept keepIn(LedgerNow now) {
    final folder = now.folder, formats = now.formats();
    final named = namedFrom(labels, tableToLabel(file.bytes)!);
    final id = idForOwnFormat(named, taken: {...?folder?.taken, for (final f in formats) f.id});
    final Labelled(:toml, :format, :needs) = readLabelled(
      p.basename(file.name),
      file.bytes,
      named,
      id: id,
      others: formats,
    );
    if (toml == null) throw LedgerTrouble(needs.join(' '));
    folder?.keep(id, toml);
    return (id: folder == null ? null : id, format: format!);
  }
}

/// A format that was just made, with its id if it is in a folder now, see [ForgetFormat].
typedef Kept = ({String? id, Format format});

/// Deletes a format that was kept for an import that the person then cancelled. Otherwise the same
/// file couldn't be labelled again, because it could be read already.
class ForgetFormat extends LedgerChange<void> {
  const ForgetFormat(this.id);
  final String id;

  @override
  void make(LedgerNow now, void Function(Object) tell) => now.folder?.forget(id);
}
