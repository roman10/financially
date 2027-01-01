/// What a person can allow an agent, each by itself.
///
/// The names are kept in ledgers, so never change them.
enum AgentAccess {
  totals('Totals', 'Balances, net worth, investments and spending by category'),
  unsorted('Unsorted transactions', 'Days, payees and amounts of what nobody has filed yet'),
  transactions('All transactions', 'Days, payees and amounts, also of what is filed'),
  files('Bank files', 'The rows of your files, as your bank wrote them'),
  suggest('Suggest categories', 'Review asks you, and nothing is filed until you accept'),
  changes('File transactions', 'What isn’t sorted yet, without asking. You can undo it'),
  entries('Add entries', 'Such as cash you spent. You can undo it'),
  whileLocked('While Pursefolk is locked', 'Otherwise agents get nothing until you unlock it'),
  export(
    'Export the whole ledger',
    'All your entries as text. Pursefolk asks you first, and a yes counts for 10 minutes',
  );

  const AgentAccess(this.title, this.about);
  final String title, about;

  /// Whether it says what can be asked for. [whileLocked] only says when.
  bool get isForTools => this != whileLocked;

  /// Those that show single transactions. What sorts them is of no use without one of these.
  static const showTransactions = {unsorted, transactions};
  static const sortTransactions = {suggest, changes};

  /// [access] with one [more], and with what that is of no use without.
  static Set<AgentAccess> turningOn(Set<AgentAccess> access, AgentAccess more) => {
    ...access,
    more,
    if (sortTransactions.contains(more) && !access.any(showTransactions.contains)) unsorted,
  };
}
