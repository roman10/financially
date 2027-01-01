/// What the MCP server is given so that it finds the app and is let in: one word that a person copies into
/// the settings of an AI app. Whoever has it can ask for what that agent may see.
class ConnectionCode {
  const ConnectionCode({required this.port, required this.id, required this.key});
  final int port;

  /// Of the agent, and its secret. The secret itself is never sent, see `AgentHost`.
  final String id, key;

  /// The variable that it is in. Unlike an argument, other people on the computer can't see that.
  static const variable = 'PURSEFOLK_CONNECTION';

  String get text => 'pf1.$port.$id.$key';

  static ConnectionCode? tryParse(String text) {
    final match = _pattern.firstMatch(text.trim());
    if (match == null) return null;
    final port = int.parse(match[1]!);
    return port == 0 || port > 65535
        ? null
        : ConnectionCode(port: port, id: match[2]!, key: match[3]!);
  }

  static final _pattern = RegExp(r'^pf1\.(\d{1,5})\.([0-9a-z]{26})\.([0-9A-Za-z_-]{43})$');
}
