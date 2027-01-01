import 'package:agents/agents.dart';

const agentId = '01jd8x5y7e3k9m2n4p6q8r0stv';
const agentKey = 'invented-key-0123456789-abcdefghijklmnopqrs';

/// A [AgentHost] that stands for the app, with one invented agent. Nothing in it is real.
class FakeApp {
  FakeApp._();
  static Future<FakeApp> start({int port = 0, Duration? patience}) async {
    final app = FakeApp._();
    app.host = await AgentHost.start(
      port: port,
      keyOf: (id) => app.keys[id],
      answer: (id, tool, arguments) {
        app.asked.add((id, tool, arguments));
        return app.answer(tool, arguments);
      },
      patience: patience ?? const Duration(seconds: 5),
    );
    return app;
  }

  late final AgentHost host;
  final keys = {agentId: agentKey};
  final asked = <(String, AgentTool, Map<String, Object?>)>[];
  Future<AgentReply> Function(AgentTool tool, Map<String, Object?> arguments) answer = (
    tool,
    arguments,
  ) async => (text: '{"tool":"${tool.id}","total":"12.50"}', isError: false);

  ConnectionCode get code => ConnectionCode(port: host.port, id: agentId, key: agentKey);
}
