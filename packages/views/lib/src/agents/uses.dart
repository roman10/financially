import 'package:agents/agents.dart';

import 'connections.dart' show ConnectAgent;

/// What a person wants an AI app for. Each needs only some [AgentAccess], and several add up.
enum AgentUse {
  bigPicture(
    'Ask about the big picture',
    '“Where did my money go this year?”',
    'Balances and totals',
    'Nothing',
    {AgentAccess.totals},
  ),
  sort(
    'Help sort transactions',
    '“What are these payments for?”',
    'Only unsorted transactions, and category names',
    'Nothing. It suggests, you accept',
    {AgentAccess.unsorted, AgentAccess.suggest},
  ),
  details(
    'Look into the details',
    '“Which subscriptions went up?”',
    'All transactions, balances and totals',
    'Nothing',
    {AgentAccess.totals, AgentAccess.transactions},
  ),
  entries(
    'Add entries for me',
    '“I paid 4.50 in cash for lunch.”',
    'Account and category names',
    'Adds entries, which you can undo',
    {AgentAccess.entries},
  );

  const AgentUse(this.title, this.example, this.sees, this.changes, this._needs);
  final String title, example;

  /// What it sees and changes, in a few words. [AccessInWords] has all of it.
  final String sees, changes;
  final Set<AgentAccess> _needs;

  /// What [sort] changes if it may file by itself.
  static const filesDirectly = 'Files them, which you can undo';

  /// What an agent has to be allowed for all of these. If it [isDirect], it files what it sorts and doesn't
  /// only suggest it.
  static Set<AgentAccess> accessFor(Set<AgentUse> uses, {bool isDirect = false}) => {
    for (final use in uses)
      for (final access in use._needs)
        access == AgentAccess.suggest && isDirect ? AgentAccess.changes : access,
  };
}

/// What a new agent with some access sees, doesn't see, and changes, a line for each. A person reads this
/// before they connect it, so it has to be true of `AnswerAgent`.
class AccessInWords {
  AccessInWords._({required this.sees, required this.seesNot, required this.does});

  factory AccessInWords.of(Set<AgentAccess> access) {
    final hasAll = access.contains(AgentAccess.transactions);
    final hasUnsorted = access.contains(AgentAccess.unsorted);
    final hasTotals = access.contains(AgentAccess.totals);
    final hasEntries = access.contains(AgentAccess.entries);
    final suggests = access.contains(AgentAccess.suggest);
    final files = access.contains(AgentAccess.changes);
    return AccessInWords._(
      sees: [
        if (hasAll)
          hasUnsorted
              ? 'Every transaction, not only unsorted ones, with its payee and amount'
              : 'Every transaction, with its payee and amount'
        else if (hasUnsorted)
          'Unsorted transactions, with day, payee, amount and account',
        if (hasTotals) 'Balances, net worth, investments and totals by category',
        if (hasTotals || hasAll || hasEntries)
          'Names of accounts and categories'
        else
          'Names of categories',
      ],
      seesNot: [
        if (!hasAll) hasUnsorted ? 'Transactions already sorted' : 'Single transactions and payees',
        if (!hasTotals) 'Balances and totals',
        'The rows of your bank files',
        'Anything older than ${ConnectAgent.monthsBack} months',
      ],
      does: [
        if (suggests) 'It only suggests how to sort. You accept in Review',
        if (files) 'Files unsorted transactions. You can undo it',
        if (hasEntries) 'Adds entries. You can undo it',
        if (!suggests && !files && !hasEntries) 'Nothing',
      ],
    );
  }
  final List<String> sees, seesNot, does;
}
