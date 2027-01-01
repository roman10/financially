import 'package:agents/agents.dart';

/// Why an agent doesn't get something, thrown where that is found out.
class Refused implements Exception {
  const Refused(this.why, {this._tell, this.needed});

  /// For the record, which the person reads.
  final String why;

  /// What the agent hears, which it passes on. It never says anything about what the agent can't see:
  /// not that there is an account, a file or a transaction, and not a word that it sent itself.
  String get tell => _tell ?? why;
  final String? _tell;

  /// What the person has to allow for that. Null if nothing would do.
  final AgentAccess? needed;
}
