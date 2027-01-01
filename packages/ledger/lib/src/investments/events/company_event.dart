import '../../day.dart';
import '../../ids.dart';
import 'event.dart';

/// Something that a company did with all its shares, so that it is one for everybody who has some,
/// in every account. It happens at the start of its day.
abstract class CompanyEvent extends InvestmentEvent {
  const CompanyEvent();

  /// What people call it, such as `split`.
  String get called;

  /// What tells it from others of its [type] on its [day].
  List<String> get about => [commodity];

  /// The same for one event on every device, whoever says it. It sorts before everything else on its
  /// day, because that is in the new units.
  String get id => IdMaker.of([type, ...about, day.iso]);

  /// Whether nothing but the day can differ between this and [other], which is [about] the same.
  bool isLike(covariant CompanyEvent other) => true;

  /// Files and people can differ in the day, because such a thing takes a weekend.
  static const _daysApart = 7;
  static bool isNear(Day a, Day b) => a.start.difference(b.start).inDays.abs() <= _daysApart;

  /// Whether both are one event.
  bool isSameAs(CompanyEvent other) =>
      type == other.type &&
      about.join(' ') == other.about.join(' ') &&
      isLike(other) &&
      isNear(day, other.day);
}
