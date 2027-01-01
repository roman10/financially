import '../decimal.dart';
import '../model.dart';
import 'problem_codes.dart';

/// How a sale picks the lots it takes from.
enum BookingMethod {
  strict('STRICT'),
  strictWithSize('STRICT_WITH_SIZE'),
  fifo('FIFO'),
  lifo('LIFO'),
  hifo('HIFO'),
  none('NONE'),
  average('AVERAGE');

  const BookingMethod(this.name);
  final String name;

  static BookingMethod? named(String name) => values.where((m) => m.name == name).firstOrNull;
}

/// The settings that change how a ledger is worked out.
class Rules {
  Rules(Iterable<Setting> settings, List<Problem> problems) {
    for (final setting in settings) {
      switch (setting) {
        case Option():
          if (!_apply(setting)) {
            problems.add(
              Problem(
                BookProblem.optionInvalid,
                'The option "${setting.name}" can\'t be set to "${setting.value}", so it was ignored.',
              ),
            );
          }
        case Plugin(:final module):
          problems.add(
            Problem(
              BookProblem.pluginIgnored,
              'The plugin "$module" can\'t run here, so results may differ from Beancount.',
            ),
          );
        case RawSetting(:final text):
          problems.add(
            Problem(
              BookProblem.settingIgnored,
              'This line isn\'t understood and has no effect: $text',
            ),
          );
      }
    }
  }

  BookingMethod method = BookingMethod.strict;
  Decimal toleranceMultiplier = Decimal.parse('0.5');
  bool toleranceFromCost = false;

  /// Beancount's "raw" processing mode, where pads add nothing and balances aren't checked.
  bool raw = false;

  /// By currency, with `*` for any other.
  final Map<String, Decimal> defaultTolerances = {};

  final Map<String, String> _accountTypes = {
    'name_assets': 'Assets',
    'name_liabilities': 'Liabilities',
    'name_equity': 'Equity',
    'name_income': 'Income',
    'name_expenses': 'Expenses',
  };
  late final Set<String> accountTypes = _accountTypes.values.toSet();

  static final _accountType = RegExp(r'^\p{Lu}[\p{L}\p{Nd}-]*$', unicode: true);

  /// False if the value makes no sense.
  bool _apply(Option option) {
    final Option(:name, :value) = option;
    switch (name) {
      case 'booking_method':
        final named = BookingMethod.named(value);
        if (named == null) return false;
        method = named;
      case 'inferred_tolerance_multiplier':
        final number = Decimal.tryParse(value);
        if (number == null) return false;
        toleranceMultiplier = number;
      case 'infer_tolerance_from_cost':
        toleranceFromCost = const {'1', 'true', 'on'}.contains(value.toLowerCase());
      case 'plugin_processing_mode':
        if (value != 'raw' && value != 'default') return false;
        raw = value == 'raw';
      case 'inferred_tolerance_default':
        final split = value.lastIndexOf(':');
        final number = split < 0 ? null : Decimal.tryParse(value.substring(split + 1).trim());
        if (number == null) return false;
        defaultTolerances[value.substring(0, split)] = number;
      case _ when _accountTypes.containsKey(name):
        if (!_accountType.hasMatch(value)) return false;
        _accountTypes[name] = value;
    }
    return true;
  }
}
