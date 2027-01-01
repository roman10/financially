import 'package:importer/importer.dart';
import 'package:ledger/ledger.dart';
import 'package:path/path.dart' as p;
import 'package:prices/prices.dart' show isCurrency;

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'import.dart';
import 'table_file.dart';

/// Files with one layout that no format fits, but that can be read if a person says that what the app
/// makes of them is right. One answer is for all of them, and for every file like them after that.
/// Nothing of them is saved yet, see [KeepFormat].
///
/// It is asked even if every row adds up. Those of a card add up as well as if it was money that the
/// person has, and only they know which bank it is.
class LayoutAsked {
  const LayoutAsked({
    required this.files,
    required this.from,
    required this.labels,
    required this.days,
    required this.arePositive,
    required this.payment,
  });

  /// Each has a table.
  final List<FileLeft> files;
  List<TableFile> get tables => [for (final file in files) file.table!];
  List<String> get names => [for (final file in files) p.basename(file.name)];

  /// The one of [files] that [labels] are about. The others can have more lines above their table.
  final int from;

  /// What the files suggest. The bank is empty if nothing says it, and so is the way the days are
  /// written if there are several.
  final Labels labels;

  /// The ways to read the days, if no file says which it is. Empty if one does.
  final List<DayGuess> days;

  /// See [LabelGuess.arePositive].
  final bool arePositive;

  /// The row that a person is asked about, because no balance tells which way money went. Null if
  /// something does.
  final ({int file, int line})? payment;

  /// What the app would call it, as a question.
  String get question {
    final isOne = files.length == 1, bank = labels.bank;
    if (bank.isEmpty) {
      return isOne
          ? 'Which bank is this from?'
          : 'Which bank are these ${files.length} files from?';
    }
    return isOne ? 'Is this from $bank?' : 'Are these ${files.length} files from $bank?';
  }

  /// The files of [left] that are like each other, and which the app can read. The rest stays as it is.
  static Future<({List<LayoutAsked> asked, List<FileLeft> left})> among(
    List<FileLeft> left,
    LedgerNow now,
  ) async {
    final alike = <Object, List<_Guessed>>{};
    for (final file in left) {
      final table = file.table;
      if (table == null || !file.isUnknown || !file.isLikeStatement) continue;
      final lines = tableToLabel(table.bytes)!, guess = guessLabels(lines);
      (alike[layoutOf(lines, guess)] ??= []).add((file: file, lines: lines, guess: guess));
      // Other questions are answered meanwhile.
      await Future<void>.delayed(Duration.zero);
    }
    final formats = alike.isEmpty ? const <Format>[] : now.formats();
    final asked = <LayoutAsked>[];
    for (final files in alike.values) {
      if (_ask(files, now, formats) case final ask?) asked.add(ask);
      await Future<void>.delayed(Duration.zero);
    }
    final isAsked = {for (final LayoutAsked(:files) in asked) ...files};
    return (asked: asked, left: [...left.where((file) => !isAsked.contains(file))]);
  }

  static LayoutAsked? _ask(List<_Guessed> files, LedgerNow now, List<Format> formats) {
    final known = {for (final format in formats) format.bank};
    // Every way that fits all of the files. One with a day after the 12th settles it for the others.
    final all = [
      for (final (file: _, lines: _, :guess) in files)
        {for (final DayGuess(:pattern) in guess.days) pattern},
    ].reduce((a, b) => a.intersection(b));
    if (all.isEmpty) return null;
    // Money of two accounts would end up in one, or units would be taken for money.
    if (files.any((of) => of.guess.isSeveral || isLikeTrades(of.guess))) return null;

    _Read? best;
    // Some of them can say more than others, such as what stands behind an amount below zero.
    final tried = <Labels>{};
    final bank = [
      for (final (:file, :lines, :guess) in files) ?bankFor(lines, guess, file.name, known: known),
    ].firstOrNull;
    final isOwed = files.any((of) => isLikeCard(of.lines, of.guess, of.file.name));
    // Only some of them may have a line that isn't a row, or a text that goes on below one.
    final skip = {for (final of in files) ...of.guess.skip}.toList();
    final carriesOn = files.any((of) => of.guess.carriesOn);
    for (final (i, (file: _, :lines, :guess)) in files.indexed) {
      final changed = changedLayout(lines, guess, formats);
      final said =
          changed?.labels ??
          guess.labels(
            bank: bank ?? '',
            isOwed: isOwed,
            currency: _currencyOf(guess) ?? now.usualCurrency,
          );
      final labels = said.changed(
        day: all.first,
        skip: {...said.skip, ...skip}.toList(),
        carriesOn: said.carriesOn || carriesOn,
      );
      final same = labels.header == null ? labels : labels.changed(header: 1);
      if (tried.length >= _most || !tried.add(same)) continue;
      for (final way in [labels, ?labels.turned]) {
        final read = _Read.of([for (final file in files) file.file.table!], way, from: i);
        if (read.isBetterThan(best)) best = read;
        // Only a balance can say that the other way round is better.
        if (read.adding == read.read || read.none) break;
      }
    }
    if (best == null || best.none) return null;
    // The words on its columns are wrong then, and only a person can put them right.
    if (best.adding == 0 && best.isWrong) return null;

    final from = best.from, guess = files[from].guess;
    final asked = [
      for (final (i, (:file, lines: _, guess: _)) in files.indexed)
        if (best.files[i] != null) file,
    ];
    if (!asked.contains(files[from].file)) return null;
    final days = [...guess.days.where((day) => all.contains(day.pattern))];
    final labels = best.labels;
    return LayoutAsked(
      files: asked,
      from: asked.indexOf(files[from].file),
      labels: days.length > 1 ? labels.changed(day: '') : labels,
      days: days.length > 1 ? days : const [],
      arePositive: guess.arePositive,
      payment: best.adding > 0 || labels.turned == null
          ? null
          : _paymentIn([...best.files.nonNulls]),
    );
  }

  /// How many of the files with one layout, but with different guesses, are tried.
  static const _most = 4;

  /// The largest payment, because a person remembers that best. Money that came in only if there is none.
  static ({int file, int line})? _paymentIn(List<StatementFile> files) {
    ({int file, int line})? found;
    Decimal? most;
    var isSpent = false;
    for (final (i, file) in files.indexed) {
      for (final StatementRow(:amount, :line) in _rowsOf(file)) {
        if (amount == null || amount.sign == 0) continue;
        final isIt = amount.isNegative;
        if (isSpent && !isIt) continue;
        if (isSpent == isIt && most != null && amount.abs().compareTo(most) <= 0) continue;
        (found, most, isSpent) = ((file: i, line: line), amount.abs(), isIt);
      }
    }
    return found;
  }

  /// The currency that the lines above the table say. Three capital letters can also be a bank.
  static String? _currencyOf(LabelGuess guess) => [
    for (final fact in guess.currencies) fact.value,
    ?guess.currency,
  ].where(isCurrency).firstOrNull;
}

typedef _Guessed = ({FileLeft file, LabelTable lines, LabelGuess guess});

/// The same for all files that one format can be for.
Object layoutOf(LabelTable table, LabelGuess guess) => (
  guess.header == null
      ? '${table.width}'
      : [for (final name in guess.names) name.toLowerCase()].join('\u0000'),
  table.separator,
);

Iterable<StatementRow> _rowsOf(StatementFile file) => file.statements.expand((of) => of.rows);
int _unreadIn(StatementFile file) =>
    file.problems.where((problem) => problem.code == StatementFile.unreadRow).length;

/// Files read with one set of labels.
class _Read {
  _Read(this.labels, this.files, {this.from = 0});

  factory _Read.of(List<TableFile> tables, Labels labels, {int from = 0}) {
    // Which bank it is changes nothing that is read, and can be missing still.
    final named = labels.changed(bank: 'Bank');
    return _Read(labels, [
      for (final TableFile(:name, :bytes) in tables)
        switch (readLabelled(p.basename(name), bytes, named, id: 'own.asked').read) {
          final read? when _isRead(read) => read,
          _ => null,
        },
    ], from: from);
  }

  /// Whether nearly all of it could be read. A short file can end with one line that isn't a row.
  static bool _isRead(StatementFile file) {
    final rows = _rowsOf(file).length, unread = _unreadIn(file);
    return rows > 0 && (unread * 10 <= rows || unread == 1 && rows >= 3);
  }

  final Labels labels;

  /// Null for one that they don't fit.
  final List<StatementFile?> files;
  final int from;

  late final int read = files.nonNulls.length;
  bool get none => read == 0;
  int _countOf(Proof proof) =>
      files.nonNulls.where((file) => file.statements.every((of) => of.proof == proof)).length;

  /// How many of the files add up.
  late final int adding = _countOf(Proof.addsUp);
  late final bool isWrong = files.nonNulls.any(
    (file) => file.statements.any((of) => of.proof == Proof.doesNotAddUp),
  );
  late final int unread = files.nonNulls.fold(0, (sum, file) => sum + _unreadIn(file));

  bool isBetterThan(_Read? other) {
    if (other == null) return true;
    if (read != other.read) return read > other.read;
    if (adding != other.adding) return adding > other.adding;
    if (isWrong != other.isWrong) return !isWrong;
    return unread < other.unread;
  }
}

/// What a person says about a [LayoutAsked], but for the name of the bank, which changes nothing that is
/// shown.
typedef LayoutAnswer = ({
  /// Null if a column holds it.
  String? currency,
  bool isOwed,

  /// How the days are written.
  String day,

  /// Whether they spent the money of [LayoutAsked.payment]. Null before they say so.
  bool? isSpent,
});

/// A row of the files in plain words, for a person to recognise. [amount] is as they read it.
typedef LayoutExample = ({String text, String amount});

/// What the app makes of the files of a [LayoutAsked] with an answer.
class LayoutShown {
  const LayoutShown({
    required this.said,
    required this.labels,
    required this.found,
    required this.examples,
    required this.payment,
    this.paymentText,
    required this.isProven,
    required this.isWrong,
  });

  /// What it is about.
  final LayoutAnswer said;

  /// To keep, once they have the name of the bank.
  final Labels labels;

  /// How much was read and whether it adds up, in plain sentences.
  final String found;
  final List<LayoutExample> examples;

  /// What a person is asked about [LayoutAsked.payment]. Null if there is no need to.
  final String? payment;

  /// What the file calls that payment, in a sentence, if [payment] doesn't say it.
  final String? paymentText;

  /// Whether all of the files add up to what the bank says.
  final bool isProven;

  /// Whether it doesn't add up with this answer, though the bank gives a balance.
  final bool isWrong;
}

/// Reads the files of a [LayoutAsked] with an answer, without keeping anything.
class LayoutShownQuery extends LedgerQuery<LayoutShown> {
  const LayoutShownQuery(this.asked, this.said, {required this.today, this.isExact = false});
  final LayoutAsked asked;
  final LayoutAnswer said;
  final Day today;

  /// Whether the person wants to see the amounts of this question, though others are hidden.
  @override
  final bool isExact;

  @override
  Object get given => (asked, said, today, isExact);

  /// Before a person changes anything.
  static LayoutAnswer firstAnswer(LayoutAsked asked) => (
    currency: asked.labels.currency,
    isOwed: asked.labels.isOwed,
    day: asked.labels.day,
    isSpent: null,
  );

  @override
  LayoutShown answer(LedgerNow now) {
    final LayoutAsked(:labels, :tables, :days, :arePositive, :payment) = asked;
    final (:currency, :isOwed, :day, :isSpent) = said;
    final as = labels.changed(
      currency: currency,
      isOwed: isOwed,
      owedIsPositive: isOwed == labels.isOwed ? null : isOwed && arePositive,
      day: day.isEmpty ? days.first.pattern : day,
    );
    var read = _Read.of(tables, as);
    if (as.turned case final turned?) {
      final row = payment == null ? null : _rowAt(read, payment);
      if (row != null && isSpent != null) {
        if (row.amount!.isNegative != isSpent) read = _Read.of(tables, turned);
      } else if (read.adding == 0 && read.isWrong) {
        if (_Read.of(tables, turned) case final other when other.adding > 0) read = other;
      }
    }
    final asks = payment == null ? null : _rowAt(read, payment);
    final knowsDay = day.isNotEmpty;
    return LayoutShown(
      said: said,
      labels: day.isEmpty ? read.labels.changed(day: '') : read.labels,
      found: _found(read, knowsDay: knowsDay),
      // Until then they would say something that the app doesn't know.
      examples: payment != null && isSpent == null ? const [] : _examples(read, knowsDay: knowsDay),
      payment: asks == null ? null : _payment(asks, read, knowsDay: knowsDay),
      paymentText: asks == null || isOwed || _textOf(asks).isEmpty
          ? null
          : 'The file calls it “${_textOf(asks)}”.',
      isProven: read.adding == read.files.length,
      isWrong: read.adding == 0 && read.isWrong,
    );
  }

  /// Not every payment from an account is spending, such as one to another account.
  String _payment(StatementRow row, _Read read, {required bool knowsDay}) {
    final amount = _money(row.amount!.abs(), read);
    final day = knowsDay ? ' on ${row.day.longNear(today)}' : '';
    return said.isOwed
        ? 'Did you spend $amount at ${_textOf(row)}$day?'
        : 'Did $amount leave this account or come in$day?';
  }

  static StatementRow? _rowAt(_Read read, ({int file, int line}) at) =>
      switch (read.files[at.file]) {
        final file? => _rowsOf(file).where((row) => row.line == at.line).firstOrNull,
        null => null,
      };

  String _money(Decimal amount, _Read read, [String? currency]) =>
      Money(amount, currency ?? _currenciesOf(read).first).text;

  static Set<String> _currenciesOf(_Read read) => {
    for (final file in read.files.nonNulls)
      for (final Statement(:currency) in file.statements) currency,
  };

  static String _textOf(StatementRow row) {
    final text = hideAmountsIn(onOneLine(row.text));
    return text.length <= 60 ? text : '${text.substring(0, 59).trimRight()}…';
  }

  String _found(_Read read, {required bool knowsDay}) {
    final files = read.files.length, adding = read.adding;
    final rows = [for (final file in read.files.nonNulls) ..._rowsOf(file)];
    final days = [for (final row in rows) row.day]..sort();
    final months = !knowsDay || days.isEmpty
        ? null
        : MonthRange(days.first.month, days.last.month).near(today);
    final period = switch (months) {
      null => '',
      _ when months.contains(' to ') => ' from $months',
      _ => ' in $months',
    };
    return [
      '${counted(rows.length, 'row')}$period.',
      if (read.none)
        'Nothing could be read this way.'
      else if (adding == files)
        files == 1
            ? 'They add up to the balance your bank gives.'
            : files == 2
            ? 'Both files add up.'
            : 'All $files files add up.'
      else if (adding > 0)
        '$adding of $files files add up.'
      else if (read.isWrong)
        'They don’t add up to the balance your bank gives.'
      else
        files == 1
            ? 'The file has no balance to check them against.'
            : 'The files have no balance to check them against.',
      if (read.unread > 0) '${counted(read.unread, 'line')} couldn’t be read.',
    ].join(' ');
  }

  /// The largest amount that came in and that went out, and what was there at the end.
  List<LayoutExample> _examples(_Read read, {required bool knowsDay}) {
    (StatementRow, String)? came, went;
    ({Day day, Decimal held, Statement of})? end;
    for (final file in read.files.nonNulls) {
      for (final statement in file.statements) {
        final Statement(:rows, :currency, :closing, :proof) = statement;
        for (final row in rows) {
          final amount = row.amount;
          if (amount == null || amount.sign == 0) continue;
          if (amount.isNegative) {
            if (went == null || amount < went.$1.amount!) went = (row, currency);
          } else if (came == null || amount > came.$1.amount!) {
            came = (row, currency);
          }
        }
        if (closing == null || proof != Proof.addsUp || rows.isEmpty) continue;
        final last = rows.last.day;
        if (end == null || last.compareTo(end.day) > 0) {
          end = (day: last, held: closing, of: statement);
        }
      }
    }
    final isOwed = read.labels.isOwed;
    String on(Day day, String said) => knowsDay ? '${day.near(today)}, $said' : capital(said);
    return [
      if (came case (final row, final currency))
        (
          text: on(
            row.day,
            isOwed
                ? 'this took off what you owe: ${_textOf(row)}'
                : 'you got money from ${_textOf(row)}',
          ),
          amount: Money(row.amount!, currency).signed,
        ),
      if (went case (final row, final currency))
        (
          text: on(row.day, 'you paid ${_textOf(row)}'),
          amount: Money(row.amount!, currency).signed,
        ),
      if (end case (:final day, :final held, :final of))
        (
          text: on(day, isOwed ? 'you owed' : 'the account held'),
          amount: Money(isOwed ? -held : held, of.currency).text,
        ),
    ];
  }
}
