import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/message.dart';
import '../shared/words.dart';
import 'connections.dart';

/// What an agent suggests that a transaction was for. Nothing is filed until the person says so.
///
/// Only this device has it, like the agents themselves, so no phone shows it.
class Suggested {
  const Suggested({required this.agentId, required this.agentName, required this.account});
  final String agentId;

  /// What the person called it then. It can be disconnected by now.
  final String agentName;

  /// The category.
  final String account;

  static final _known = Expando<Map<String, Suggested>>();

  /// Each of them by the id of the entry, but for those whose category is gone.
  static Map<String, Suggested> of(LedgerNow now) => _known[now] ??= _all(now);

  static Map<String, Suggested> _all(LedgerNow now) {
    final all = now.ledger.local.all(_kind);
    if (all.isEmpty) return const {};
    final categories = {for (final (:account, name: _) in now.names.categories) account};
    return {
      for (final MapEntry(key: id, value: fields) in all.entries)
        if (fields
            case {
              'agent': final String agentId,
              'name': final String agentName,
              'account': final String account,
            }
            when categories.contains(account))
          id: Suggested(agentId: agentId, agentName: agentName, account: account),
    };
  }
}

const _kind = 'suggested';

/// Keeps what [agent] suggests for the entry with this id, in place of what was suggested for it before.
/// Those that aren't asked about any more go, so that there are never more than there are questions.
void keepSuggestion(LedgerNow now, Agent agent, String entryId, String account) {
  final LedgerNow(:ledger) = now;
  final asked = {for (final question in ledger.questions) question.about.entry.id!};
  ledger.local.put(_kind, {
    for (final id in ledger.local.all(_kind).keys)
      if (!asked.contains(id)) id: null,
    entryId: {'agent': agent.id, 'name': agent.name, 'account': account},
  });
}

/// Takes away what was suggested for some entries, which are asked about then as if nothing had been.
class IgnoreSuggestions extends LedgerChange<Message> {
  const IgnoreSuggestions(this.entryIds);
  final List<String> entryIds;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    now.ledger.local.put(_kind, {for (final id in entryIds) id: null});
    return Message('Ignored ${counted(entryIds.length, 'suggestion')}');
  }
}
