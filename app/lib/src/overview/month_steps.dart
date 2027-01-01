import 'package:material_ui/material_ui.dart';

import '../parts/steps.dart';
import '../screen.dart';

/// The month that the whole overview is about, with the ones before and after it.
class MonthSteps extends StatelessWidget {
  const MonthSteps(this.overview, {required this.today, required this.isTable, super.key});
  final Overview overview;
  final Day today;
  final bool isTable;

  /// The same for every month of a year, so that the arrows stay where they are.
  static double widthOf(BuildContext context, Month month, Day today) {
    final onPhone = isPhone(context), isThisYear = month.year == today.start.year;
    final room = onPhone ? (isThisYear ? 34 : 70) : (isThisYear ? 76 : 112);
    return MediaQuery.textScalerOf(context).scale(room.toDouble()) + (onPhone ? 96 : 58);
  }

  @override
  Widget build(BuildContext context) {
    final Overview(:month, :oldest, :newest) = overview;
    VoidCallback? to(Month month) => month.compareTo(oldest) < 0 || month.compareTo(newest) > 0
        ? null
        : () => App.of(context).places.replace(overview.placeAt(month, isTable: isTable));
    final onPhone = isPhone(context);
    final name = month.near(today);
    // A phone has the whole name right beside it, in the day of the number.
    final short = name.replaceFirst(month.name, month.short);
    return SizedBox(
      width: widthOf(context, month, today),
      child: Steps(
        of: 'month',
        onEarlier: to(month + -1),
        onLater: to(month + 1),
        child: Text(
          onPhone ? short : name,
          semanticsLabel: name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Type.name,
        ),
      ),
    );
  }
}

extension OtherMonth on Overview {
  /// The same about another month, which can be one before the period.
  OverviewPlace placeAt(Month month, {required bool isTable, Period? period, Whose? whose}) =>
      OverviewPlace(
        month: month == newest ? null : month,
        period: period ?? periodWith(month),
        isTable: isTable,
        whose: whose ?? this.whose,
      );
}
