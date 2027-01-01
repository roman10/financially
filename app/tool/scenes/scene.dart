import '../../test/sharing_support.dart';
import '../../test/support.dart';

/// Something to make a picture of.
class Scene {
  const Scene(this.name, this.place, {this.act, this.ledger = 'demo', this.sharing});

  /// Of the file.
  final String name;
  final Place place;

  /// What to do before the picture is made, such as typing something.
  final Future<void> Function(WidgetTester tester, App app)? act;

  /// `demo` or `empty`.
  final String ledger;

  /// Null for a ledger that isn't shared.
  final Sharing? sharing;
}

/// One with AI apps, in a demo of its own.
class AgentScene extends Scene {
  AgentScene(String name, {this.asks, this.isTaken = false, super.act})
    : super(name, const AgentsPlace(), sharing: PretendedSharing());

  /// What they do before [act].
  final Future<void> Function(WidgetTester tester, App app, Ledger ledger, PretendedAgents host)?
  asks;

  /// Whether another program has the port.
  final bool isTaken;
}
