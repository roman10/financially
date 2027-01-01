import 'dart:convert';
import 'dart:math';

import 'package:ledger/ledger.dart';

import '../files/held.dart';
import '../ledger/now.dart';
import '../overview/lent.dart' show workedOutKey;
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/elsewhere.dart';
import '../shared/history.dart' show labelInWords;
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import 'choices.dart';
import 'payee.dart';
import 'sides.dart';
import 'split.dart';

/// All about one transaction, or about both sides of a transfer.
class TransactionDetail {
  const TransactionDetail({
    required this.entryId,
    required this.title,
    required this.amount,
    required this.where,
    this.note,
    this.question,
    required this.heading,
    required this.parts,
    this.filed,
    this.split,
    this.match,
    this.more = const [],
    required this.sources,
    this.typed,
    this.canDelete = false,
    this.byAgent,
    required this.postings,
    required this.beancount,
  });

  final String entryId, title;

  /// `S$132.75`, without a sign, because [heading] says which way it went.
  final String amount;

  /// “27 Nov 2026, UOB card •••• 4417”
  final String where;

  /// What is still to come or unclear about it.
  final String? note;

  /// The question in Review that has to be answered first.
  final ReviewPlace? question;

  /// “Spent on”, above [parts].
  final String heading;
  final List<(String name, String amount)> parts;

  /// What can be changed about it. Null if nothing can, for example if it is split.
  final Filed? filed;

  /// The categories that its money is split between, or can be. Null if it can't.
  final MoneySplit? split;

  /// Which of [parts] that is.
  int get changeable => parts.indexWhere((part) => part.$1 == filed?.name);

  /// What it was matched with, which the person can take apart.
  final TransactionMatch? match;

  /// What else there is to see: the same payee, category or account.
  final List<MoreLike> more;
  final List<TransactionSource> sources;

  /// If a person entered it: “Typed by hand, 23 Dec”, and how much. If an
  /// agent did, “Added by Claude Desktop, 23 Dec”. Also what the app worked out, such
  /// as the interest on a loan.
  final ({String title, String amount})? typed;
  final bool canDelete;

  /// What an agent changed about it, if that still counts.
  final ByAgent? byAgent;

  /// For the Ledger view.
  final List<PostingLine> postings;
  final String beancount;
}

/// What a transaction is filed under, and what else it could be.
class Filed {
  const Filed({
    required this.entryId,
    required this.account,
    required this.name,
    required this.isIncome,
    required this.isUnsorted,
    required this.categories,
    required this.accounts,
  });
  final String entryId, account;

  /// As one of the [TransactionDetail.parts] has it, so an own account is “To Cash”.
  final String name;

  /// Whether money came in, so that a new category is one for income.
  final bool isIncome;
  final bool isUnsorted;

  /// The likeliest first.
  final List<Category> categories;

  /// Own accounts that the money may have moved to or come from.
  final List<Category> accounts;
}

/// “Groceries in August”, and what shows them.
typedef MoreLike = ({String name, TransactionFilter filter});

typedef TransactionMatch = ({String entryId, String otherId, bool isTransfer});

/// A line of a file that shows a transaction.
typedef TransactionSource = ({
  String title,
  String fileName,
  FilesPlace place,
  String text,
  String amount,
});

/// What an agent did, such as “Filed Kite Cafe under Eating out”, and what takes that back.
typedef ByAgent = ({String agent, String what, String batchId});

typedef PostingLine = ({String account, String? debit, String? credit});

/// Null if the transaction isn't there any more.
class TransactionDetailQuery extends LedgerQuery<TransactionDetail?> {
  const TransactionDetailQuery(this.entryId, {required this.today});
  final String entryId;
  final Day today;
  @override
  Object? get given => (entryId, today);

  @override
  TransactionDetail? answer(LedgerNow now) => switch (Sides.of(now)[entryId]) {
    null => null,
    final side => _Reader(now, side.isFirst ? side : side.partner!, today).detail,
  };
}

class _Reader {
  _Reader(this.now, this.side, this.today);
  final LedgerNow now;
  final Side side;
  final Day today;

  Ledger get ledger => now.ledger;
  Names get names => now.names;
  late final both = [side, ?side.partner];

  TransactionDetail get detail {
    final sources = both.expand(_sourcesOf).toList(), typed = _typedMatch;
    final isInterest = ledger.isLoanInterest(side.entry.id!);
    final isTyped = sources.isEmpty && typed == null && !isInterest;
    return TransactionDetail(
      entryId: side.entry.id!,
      title: hideAmountsIn(now.titleOf(side.entry)),
      amount: _amount,
      where: _where,
      note: isTyped ? _waiting : null,
      question: _question,
      heading: _heading,
      parts: _parts,
      filed: _filed,
      split: side.partner == null ? splitOf(now, side.entry) : null,
      match: switch ((side.partner, typed)) {
        (final partner?, _) => (
          entryId: side.entry.id!,
          otherId: partner.entry.id!,
          isTransfer: true,
        ),
        (_, TypedMatch(:final typed, :final row)) => (
          entryId: typed,
          otherId: row,
          isTransfer: false,
        ),
        _ => null,
      },
      more: _more,
      sources: sources,
      typed: switch (typed?.typed ?? (isTyped || isInterest ? side.entry.id : null)) {
        final id? => (
          title: isInterest || side.entry.head.meta.containsKey(workedOutKey)
              ? 'Worked out from what the bank says you owe'
              : ledger.isStated(id)
              ? 'Added because a file tells of it'
              : _typedOn(id),
          amount: listed([
            for (final MapEntry(:key, :value) in totalsOf(side.money).entries)
              _written(value.abs(), key),
          ]),
        ),
        null => null,
      },
      canDelete: isTyped || _isOnlyInBeancount,
      byAgent: _byAgent,
      postings: [for (final Side(:entry) in both) ...entry.postings.map(_posting)],
      beancount: [for (final Side(:entry) in both) compactBeancount(entry)].join('\n\n'),
    );
  }

  // ---- What it was

  String get _amount {
    final totals = totalsOf(side.money);
    if (totals.isEmpty) return Money(Decimal.zero, now.mainCurrency).text;
    return listed([
      for (final MapEntry(:key, :value) in totals.entries) Money(value.abs(), key).text,
    ]);
  }

  String get _where {
    final Transaction(:day, :id) = side.entry;
    final record = ledger.evidenceFor(id!).map(_recordOf).nonNulls.firstOrNull;
    final arrived = side.partner?.entry.day;
    return [
      day.full,
      if (record?['purchased'] case final String bought) 'bought on ${Day.parse(bought).near(day)}',
      if (arrived != null && arrived != day)
        '${side.isTrade && !side.isFrom ? 'paid' : 'arrived'} on ${arrived.near(day)}',
      if (!side.isMove) ...(side.isTrade ? side.tradeAccounts : side.ownAccounts).map(names.of),
      if (record?['foreign'] case {'number': final Object number, 'currency': final String currency}
          when side.partner == null)
        'for ${Money(Decimal.parse('$number').abs(), currency).text}',
    ].join(', ');
  }

  String get _heading {
    if (side.isMove) return 'Moved';
    if (side.isTrade) return dealtIn(side.entry);
    if (side.unitsPaidIn(ledger) != null) return 'For an investment';
    if (side.purposes.isEmpty) return 'On its way';
    final isIncome = side.purposes.every(
      (put) => isWithin(put.account, 'Income') || !isWithin(put.account, 'Expenses'),
    );
    final cameIn = side.money.first.number.sign > 0;
    return switch ((cameIn, isIncome)) {
      (true, true) => 'Received as',
      (true, false) => 'Money back on',
      (false, false) => 'Spent on',
      (false, true) => 'Filed under',
    };
  }

  List<(String, String)> get _parts {
    String of(Put put) => _written(put.number.abs(), put.currency);
    if (side.isMove) {
      final own = [for (final some in both) ...some.own];
      return [
        for (final put in own)
          ('${put.number.isNegative ? 'From' : 'To'} ${names.of(put.account)}', of(put)),
        for (final some in both)
          for (final put in some.purposes) (names.of(put.account), of(put)),
      ];
    }
    if (side.isExchange) {
      final code = side.entry.postings.firstWhere((posting) => posting.isUnits).currency!;
      final (:left, :came) = exchangedIn(side.entry);
      return [
        for (final MapEntry(key: account, value: units) in left.entries)
          ('Left ${names.of(account)}', names.amount(units, code).text),
        for (final MapEntry(key: account, value: units) in came.entries)
          ('Came to ${names.of(account)}', names.amount(units, code).text),
      ];
    }
    if (side.isTrade) {
      final worth = totalsOf(side.units), paid = totalsOf(side.money);
      return [
        for (final (i, posting) in side.entry.postings.where((posting) => posting.isUnits).indexed)
          if (posting case Posting(:final number?, :final currency?) when i < side.units.length)
            (names.amount(number.abs(), currency).text, of(side.units[i])),
        for (final (:account, :currency, :number) in side.purposes)
          // A loss is a gain below zero.
          (names.of(account), _written(isWithin(account, 'Income') ? -number : number, currency)),
        if (side.entry.givenAs case Posting(:final account, :final number?, :final currency?)
            when isToReview(account))
          (names.of(account), _written(number.abs(), currency)),
        if (side.purposes.isEmpty)
          for (final MapEntry(key: currency, value: all) in worth.entries)
            if (paid[currency] case final sum? when sum.abs() != all.abs())
              ('Costs', _written((sum.abs() - all.abs()).abs(), currency)),
      ];
    }
    if (side.unitsPaidIn(ledger) case Posting(:final number?, :final currency?)) {
      return [(names.amount(number, currency).text, of(side.onItsWay.single))];
    }
    return [
      for (final put in [...side.purposes, ...side.onItsWay]) (names.of(put.account), of(put)),
    ];
  }

  String _written(Decimal amount, String currency) {
    final money = names.amount(amount, currency);
    return currency == now.mainCurrency ? money.number : money.text;
  }

  // ---- What else there is

  List<MoreLike> get _more {
    final Side(:entry, :purposes, :isMove, :isTrade) = side;
    final category = isMove || isTrade
        ? null
        : {for (final put in purposes) put.account}.where(isCategory).singleOrNull;
    final month = entry.day.month;
    return [
      if (alikeTo(now, entry.id!).length > 1)
        (name: 'Others like this', filter: TransactionFilter(payeeOf: entry.id)),
      if (category != null)
        (
          name: '${names.of(category)} in ${month.near(today)}',
          filter: TransactionFilter(category: category, period: month.only),
        ),
      for (final account in {for (final some in both) ...some.ownAccounts})
        (name: 'Everything in ${names.of(account)}', filter: TransactionFilter(account: account)),
    ];
  }

  // ---- What can be changed

  Filed? get _filed {
    final asIncome = side.entry.givenAs?.account;
    final unpaid = asIncome == null && side.isTrade && side.partner == null
        ? side.entry.postings.map((p) => p.account).where(isToReview).toSet().singleOrNull
        : null;
    if (asIncome ?? unpaid case final account?) {
      final about = isToReview(account) ? ledger.movementOf(side.entry.id!) : null;
      if (asIncome == null && about == null) return null;
      return Filed(
        entryId: side.entry.id!,
        account: account,
        name: names.of(account),
        isIncome: asIncome != null,
        // Mostly they were bought, and then there is nothing to say.
        isUnsorted: false,
        categories: [
          if (asIncome != null)
            for (final category in categoriesFor(now, isIncome: true))
              if (isWithin(category.account, 'Income')) category,
        ],
        // The one that paid, or that got the money.
        accounts: [
          if (about != null)
            for (final own in ownAccounts(ledger))
              if (own != about.account) (account: own, name: names.of(own)),
        ],
      );
    }
    for (final Side(:entry) in both) {
      final about = ledger.movementOf(entry.id!);
      if (about == null) continue;
      final others = about.others, unsorted = others.where(isToReview);
      final account = unsorted.length == 1
          ? unsorted.single
          : others.length == 1 && others.single != inTransit
          ? others.single
          : null;
      if (account == null) continue;
      final isIncome = !about.amount.isNegative;
      final usual = isIncome ? putInByOwner : paidToOwner;
      final categories = [
        for (final category in categoriesFor(
          now,
          isIncome: isIncome,
          withRefunds: true,
          withOwners: true,
        )) ...[
          category,
          // Beside the other money of the owner, so that nobody has to look for it among accounts.
          if (names.isCompany && category.account == usual)
            (account: loanFromOwner, name: names.of(loanFromOwner)),
        ],
      ];
      final offered = {for (final category in categories) category.account};
      final likely = _likely(entry.id!);
      return Filed(
        entryId: entry.id!,
        account: account,
        name: switch (names.of(account)) {
          final name
              when !side.isMove ||
                  !side.ownAccounts.contains(account) ||
                  account == loanFromOwner =>
            name,
          final name => '${isIncome ? 'From' : 'To'} $name',
        },
        isIncome: isIncome,
        isUnsorted: isToReview(account),
        categories: [
          for (final category in categories)
            if (category.account == likely) category,
          for (final category in categories)
            if (category.account != likely) category,
        ],
        accounts: [
          for (final own in ownAccounts(ledger))
            if (own != about.account && !offered.contains(own)) (account: own, name: names.of(own)),
          ...Banks.of(now).waiting,
        ],
      );
    }
    return null;
  }

  Question? _questionAbout(String id) => ledger.questions
      .where(
        (question) =>
            question.about.entry.id == id ||
            question is WhichEntry && question.candidates.any((other) => other.entry.id == id),
      )
      .firstOrNull;

  String? _likely(String id) => switch (_questionAbout(id)) {
    WhatFor(suggestion: Suggestion(:final account)) => account,
    _ => null,
  };

  ReviewPlace? get _question {
    for (final Side(:entry) in both) {
      if (_questionAbout(entry.id!) case WhichEntry(:final about)) {
        return ReviewPlace(month: about.entry.day.month, entryId: about.entry.id);
      }
    }
    return null;
  }

  // ---- Where it came from

  /// Whether it came with a Beancount file and no bank shows it, so that it is a person's to delete.
  bool get _isOnlyInBeancount =>
      side.partner == null &&
      _typedMatch == null &&
      !ledger.isLoanInterest(side.entry.id!) &&
      ledger.evidenceFor(side.entry.id!).every((evidence) => _recordOf(evidence) == null);

  TypedMatch? get _typedMatch {
    final ids = {for (final some in both) some.entry.id};
    return ledger.typedMatches.where((match) => ids.contains(match.row)).firstOrNull;
  }

  /// What a transaction that a person entered waits for.
  String? get _waiting {
    if (_question != null || side.isExchange) return null;
    BankAccountState? loan;
    for (final state in ledger.bankAccounts) {
      final BankAccountState(:name, :last, :isLoan) = state;
      if (!side.ownAccounts.contains(name)) continue;
      if (isLoan) {
        loan = state;
        continue;
      }
      return last != null && side.entry.day.compareTo(last) <= 0
          ? 'No file from ${names.of(name)} shows it.'
          : 'It will be matched when a file from ${names.of(name)} shows it.';
    }
    return loan == null
        ? null
        : 'No file shows it. Those of ${names.of(loan.name)} only say what is owed.';
  }

  String _typedOn(String id) {
    final batch = ledger.changes.history('entry', id).firstOrNull;
    // The first 15 digits of a stamp are milliseconds.
    final at = batch == null || batch.stamp.length < 15
        ? null
        : int.tryParse(batch.stamp.substring(0, 15));
    final how = switch (batch?.agent) {
      null => 'Typed by hand',
      final agent => 'Added by $agent',
    };
    if (at == null) return how;
    final DateTime(:year, :month, :day) = DateTime.fromMillisecondsSinceEpoch(at);
    return '$how, ${Day(year, month, day).near(today)}';
  }

  /// The newest change by an agent, of either side or of what was typed for it.
  ByAgent? get _byAgent {
    final all = [
      for (final id in {for (final some in both) some.entry.id!, ?_typedMatch?.typed})
        ?_lastByAgent(id),
    ];
    if (all.isEmpty) return null;
    final Batch(:id, :agent, :label) = all.reduce((a, b) => b.stamp.compareTo(a.stamp) > 0 ? b : a);
    return (agent: agent!, what: labelInWords(label, () => names), batchId: id);
  }

  /// Null if a person has changed the entry since. What was taken back doesn't count, on either side,
  /// and neither does what the app worked out.
  Batch? _lastByAgent(String entryId) {
    final undone = <String>{};
    for (final batch in ledger.changes.history('entry', entryId, withChanges: false).reversed) {
      if (undone.contains(batch.id) || batch.actor == Actor.app) continue;
      if (batch.undoes case final undoes?) {
        undone.add(undoes);
      } else {
        return batch.actor == Actor.agent ? batch : null;
      }
    }
    return null;
  }

  Map<String, Object?>? _recordOf(Evidence evidence) =>
      ledger.changes.get('record', evidence.id)?.fields;

  Iterable<TransactionSource> _sourcesOf(Side some) sync* {
    for (final evidence in ledger.evidenceFor(some.entry.id!)) {
      final Evidence(:fileId, :fileName, :place) = evidence;
      final line = switch (place['line']) {
        final int line => line,
        _ => null,
      };
      final page = switch (place['inPdf']) {
        [{'page': final int page}, ...] => page,
        _ => null,
      };
      final record = _recordOf(evidence);
      final statement = record == null ? null : _statementOf(record);
      final month = HeldFiles.of(now).byId[fileId]?.onlyMonth;
      yield (
        title: [
          if (statement == null)
            fileName
          else
            some.ownAccounts.map(names.of).firstOrNull ?? fileName,
          ?month?.near(today),
          if (page != null) 'page $page' else if (month == null && line != null) 'line $line',
        ].join(', '),
        fileName: fileName,
        place: FilesPlace(fileId: fileId, line: line),
        text: record == null
            ? _linesOf(fileId, line, place['endLine'])
            : '${Day.parse('${record['day']}').short} ${record['text']}',
        amount: switch (record) {
          {'amount': final Object amount} => Money(
            Decimal.parse('$amount').abs(),
            '${statement?['currency']}',
          ).number,
          _ => '',
        },
      );
    }
  }

  Map<String, Object?>? _statementOf(Map<String, Object?> record) =>
      ledger.changes.get('statement', '${record['statement']}')?.fields;

  String _linesOf(String fileId, int? line, Object? endLine) {
    final bytes = line == null ? null : ledger.fileBytes(fileId);
    if (bytes == null) return '';
    final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
    final last = min(endLine is int ? endLine : line!, line! + 5);
    return [for (final text in lines.take(last).skip(line - 1)) text.trimRight()].join('\n');
  }

  PostingLine _posting(Posting posting) {
    final Posting(:account, :number, :currency) = posting;
    if (number == null || currency == null) {
      return (account: names.of(account), debit: null, credit: null);
    }
    final amount = _written(number.abs(), currency);
    return (
      account: names.of(account),
      debit: number.isNegative ? null : amount,
      credit: number.isNegative ? amount : null,
    );
  }
}

final _postingLine = RegExp(r'^(  (?:\S )?[A-Z][^\s":]*:[^\s"]+) {2,}(\S+)(.*)$');

/// An entry as in an exported file, but with amounts close to the accounts, so that it fits where
/// there is little room.
String compactBeancount(Entry entry) {
  final lines = printEntry(entry).split('\n');
  final matches = [for (final line in lines) _postingLine.firstMatch(line)];
  final end = matches.nonNulls.fold(0, (most, m) => max(most, m[1]!.length + 2 + m[2]!.length));
  return [
    for (final (i, line) in lines.indexed)
      if (matches[i] case final match?)
        '${match[1]!}${match[2]!.padLeft(end - match[1]!.length)}${match[3]!}'
      else
        line,
  ].join('\n');
}
