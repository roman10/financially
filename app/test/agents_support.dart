import 'package:ledger/ledger.dart' show WhatFor;

import 'support.dart';

/// Connects an agent to [ledger] at noon of the demo's day, and gives its id. It may do what is in
/// [access], or only what a new one may. With [AgentAccess.export] it sees all accounts and years,
/// because it gets nothing of that otherwise.
String connectIn(Ledger ledger, [String name = 'Claude Desktop', Set<AgentAccess>? access]) {
  final at = DateTime(2030, 12, 16, 12);
  T make<T>(LedgerChange<T> change) => change.make(LedgerNow(ledger), (_) {}) as T;
  final agent = make(ConnectAgent(name, at: at)).agent;
  if (access != null) {
    final more = agent.having(
      access: access,
      monthsBack: access.contains(AgentAccess.export) ? (null,) : null,
    );
    make(ChangeAgent(more, at: at));
  }
  return agent.id;
}

/// The entries that Review asks about without being sure, the newest first.
List<String> unsureIn(LedgerNow now) => [
  for (final question in now.ledger.questions.reversed)
    if (question case WhatFor(:final about, :final suggestion)
        when !(suggestion?.isSure ?? false) && about.amount.isNegative)
      about.entry.id!,
];
