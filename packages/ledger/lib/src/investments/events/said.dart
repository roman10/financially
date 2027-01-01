import '../../change_store.dart';
import '../../model.dart';
import 'company_event.dart';
import 'event.dart';

/// Something that a person said and that isn't in the ledger, because it doesn't fit what that holds
/// any more, and [why]. Once it does, it is there again.
typedef LeftOutEvent = ({String id, InvestmentEvent event, String why});

/// What people said happened to investments. Each is an item of its own, with the id of the
/// transaction that is made from it.
class SaidEvents {
  static const kind = 'investment-event';

  SaidEvents(ChangeStore store, this._accounts) {
    for (final Item(:id, :fields) in store.all(kind)) {
      if (eventFrom(fields, _accounts) case final event?) all[id] = event;
    }
  }
  final AccountCodec _accounts;
  final all = <String, InvestmentEvent>{};

  /// Those that count: of one that a company did and devices were told of with different days, the first.
  Map<String, InvestmentEvent> get counting => {
    for (final MapEntry(key: id, value: event) in all.entries)
      if (!sameAs(id).any((other) => other.day.compareTo(event.day) < 0)) id: event,
  };

  /// The others that are the same as the one with this [id].
  Iterable<CompanyEvent> sameAs(String id) => switch (all[id]) {
    final CompanyEvent event => all.values.whereType<CompanyEvent>().where(
      (other) => other.day != event.day && event.isSameAs(other),
    ),
    _ => const [],
  };

  /// What has to be saved.
  final changes = <Change>[];

  void add(String id, InvestmentEvent event) {
    all[id] = event;
    changes.add(Change(kind, id, {...event.toFields(_accounts), 'deleted': null}));
  }

  static Change deleting(String id) => Change(kind, id, const {'deleted': true});
}
