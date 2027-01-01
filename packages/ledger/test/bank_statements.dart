/// Invented bank files for tests.
library;

import 'dart:convert';

import 'package:ledger/ledger.dart';

Decimal d(String number) => Decimal.parse(number);

/// [line] is set by [statement] if it is left out.
StatementRow row(
  String day,
  String? amount,
  String text, {
  int line = 0,
  String? purchased,
  String? reference,
  AmountValue? foreign,
  Trade? trade,
  bool isOwnMoney = false,
}) => StatementRow(
  line: line,
  day: Day.parse(day),
  purchased: purchased == null ? null : Day.parse(purchased),
  amount: amount == null ? null : d(amount),
  text: text,
  reference: reference,
  foreign: foreign,
  trade: trade,
  isOwnMoney: isOwnMoney,
);

Trade trade(String quantity, String commodity, [String? price, bool isPaidHere = false]) => Trade(
  commodity: commodity,
  quantity: d(quantity),
  price: price == null ? null : d(price),
  isPaidHere: isPaidHere,
);

StatedBalance held(String day, String amount) => StatedBalance(Day.parse(day), d(amount));

Statement statement(
  List<StatementRow> rows, {
  String bank = 'Kestrel',
  String number = '700001234',
  String ledgerAccount = 'Assets:Kestrel',
  String currency = 'SGD',
  List<StatedBalance> stated = const [],
  String? undated,
  Proof? proof,
  Decimal? missing,
  StatedHoldings? holdings,
  List<StatedSplit> splits = const [],
  bool isLoan = false,
}) => Statement(
  account: BankAccount(bank: bank, number: number, ledgerAccount: ledgerAccount),
  currency: currency,
  rows: [
    for (final (i, r) in rows.indexed)
      StatementRow(
        line: r.line == 0 ? i + 2 : r.line,
        day: r.day,
        purchased: r.purchased,
        amount: r.amount,
        text: r.text,
        reference: r.reference,
        foreign: r.foreign,
        trade: r.trade,
        isOwnMoney: r.isOwnMoney,
      ),
  ],
  stated: stated,
  undated: undated == null ? null : d(undated),
  proof: proof ?? (stated.isEmpty ? Proof.noBalance : Proof.unproven),
  missing: missing,
  holdings: holdings,
  splits: splits,
  isLoan: isLoan,
);

/// What an account held in investments at the end of [day].
StatedHoldings holding(
  String day,
  List<(String units, String commodity, String worth, String? name)> all, {
  bool isComplete = true,
}) => StatedHoldings(Day.parse(day), [
  for (final (units, commodity, worth, name) in all)
    StatedHolding(commodity: commodity, units: d(units), worth: d(worth), name: name),
], isComplete: isComplete);

/// Files with another [name] have other bytes, unless [bytes] says otherwise.
StatementFile file(
  String name,
  List<Statement> statements, {
  String? bytes,
  List<Problem> problems = const [],
}) => StatementFile(
  name: name,
  bytes: utf8.encode(bytes ?? 'The contents of $name'),
  format: 'sg.kestrel.account',
  statements: statements,
  problems: problems,
);

/// Gives each of two ledgers what only the other has.
void exchange(Ledger a, Ledger b) {
  b.receive(a.changes.since(b.changes.known));
  a.receive(b.changes.since(a.changes.known));
}

/// Everything saved about entries and files, apart from the ids of imports.
Map<String, Object?> saved(Ledger ledger) => {
  ...savedFiles(ledger),
  for (final Item(:id, :fields) in ledger.changes.all('entry')) 'entry $id': fields,
};

Map<String, Object?> savedFiles(Ledger ledger) => {
  for (final kind in ['file', 'statement', 'record', 'stated-split', 'evidence'])
    for (final Item(:id, :fields) in ledger.changes.all(kind))
      fields.containsKey('statements') ? '$kind ${fields['file']}' : '$kind $id': fields,
};

Transaction edited(
  Transaction t, {
  String? flag,
  String? narration,
  List<Posting>? postings,
  List<String>? tags,
  List<String>? links,
}) => Transaction(
  Head(t.day, id: t.id, meta: t.head.meta, tags: tags ?? t.head.tags, links: links ?? t.head.links),
  flag: flag ?? t.flag,
  payee: t.payee,
  narration: narration ?? t.narration,
  postings: postings ?? t.postings,
);
