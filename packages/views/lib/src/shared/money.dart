import 'dart:async';

import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart' show isCurrency;

/// How people write a currency besides its code.
const currencySymbols = {
  'SGD': r'S$',
  'USD': r'US$',
  'AUD': r'A$',
  'NZD': r'NZ$',
  'CAD': r'C$',
  'HKD': r'HK$',
  'TWD': r'NT$',
  'EUR': '€',
  'GBP': '£',
  'JPY': '¥',
  'CNY': 'CN¥',
  'KRW': '₩',
  'INR': '₹',
  'THB': '฿',
  'VND': '₫',
  'PHP': '₱',
  'MYR': 'RM',
  'IDR': 'Rp',
};
const _withoutCents = {'JPY', 'KRW', 'VND', 'IDR'};

/// Whether people pay parts of one in this [currency].
bool hasCents(String currency) => !_withoutCents.contains(currency);

/// `+8.4%`, `−1,250.0%` or `0.0%`, for 0.084 and so on.
String percent(double rate) {
  final [units, tenth] = (rate.abs() * 100).toStringAsFixed(1).split('.');
  final sign = units == '0' && tenth == '0'
      ? ''
      : rate.isNegative
      ? '−'
      : '+';
  return '$sign${Money._grouped(units)}.$tenth%';
}

/// An amount in a currency, or units of an investment, as people write it.
///
/// Digits after the point are never dropped, except in [whole].
final class Money {
  const Money(this.amount, this.currency, {this.called});
  final Decimal amount;
  final String currency;

  /// What people call the units, if [currency] is a code for an investment such as `SGXZ74`.
  final String? called;

  /// Whether amounts are written as `S$••••`, because somebody could be looking on.
  ///
  /// It is on in every isolate that works out what a screen says. Whatever isn't for reading is
  /// written with [exactly] or [exactNumber]: what goes into the ledger or into a text field, what a
  /// person types, and what is searched for or compared. A [LedgerChange] always is.
  static bool get isHidden => _isHidden && Zone.current[_exactly] == null;
  static set isHidden(bool isHidden) => _isHidden = isHidden;
  static bool _isHidden = false;
  static const _exactly = #exactly;

  /// Does [work] with every digit, also in what it waits for, whatever [isHidden] says elsewhere.
  static T exactly<T>(T Function() work) => runZoned(work, zoneValues: const {_exactly: true});

  /// As many dots for every amount, because their number would say how large it is.
  static const dots = '••••';

  /// `S$1,234.50`, `−US$20.00`, `CHF 12.00`, `100 SGX-Z74`, `100 Singtel`.
  String get text => _written(_digits, _minus);

  /// [text] with a plus if it is above zero, for money that came in.
  String get signed => _written(_digits, _sign);

  /// `1,234.50`, where a column or the text around it says which currency it is.
  String get number => '$_minus$_digits';

  /// [number], also while amounts are hidden, for a text field or a search.
  String get exactNumber => exactly(() => number);

  /// `+1,234.50`
  String get signedNumber => '$_sign$_digits';

  /// `S$1,235`
  String get whole => _written(isHidden ? dots : _grouped('${amount.abs().withScale(0)}'), _minus);

  /// `1,235`, where the text around it says which currency it is.
  String get wholeNumber {
    final rounded = amount.withScale(0);
    if (isHidden) return '${rounded.isNegative ? '−' : ''}$dots';
    return '${rounded.isNegative ? '−' : ''}${_grouped('${rounded.abs()}')}';
  }

  /// Its three parts, for figures that show them in different sizes: `−S$`, `1,234`, `.50`.
  (String symbol, String units, String cents) get parts {
    final point = _digits.indexOf('.');
    final (units, cents) = point < 0
        ? (_digits, '')
        : (_digits.substring(0, point), _digits.substring(point));
    return ('$_minus${currencySymbols[currency] ?? currency}', units, cents);
  }

  Money get negated => Money(-amount, currency, called: called);

  String get _minus => amount.isNegative ? '−' : '';
  String get _sign => amount.sign > 0 ? '+' : _minus;

  /// Whether it is an amount of money, not units of something.
  bool get isMoney => called == null && isCurrency(currency);

  String _written(String digits, String sign) => switch (currencySymbols[currency]) {
    _ when !isMoney => '$sign$digits\u00a0${called ?? currency}',
    final symbol? => '$sign$symbol$digits',
    null => '$sign$currency\u00a0$digits',
  };

  String get _digits {
    if (isHidden) return dots;
    final trimmed = amount.abs().trimmed;
    final least = isMoney && hasCents(currency) ? 2 : 0;
    return _grouped('${trimmed.scale < least ? trimmed.withScale(least) : trimmed}');
  }

  static final _thousands = RegExp(r'(?<=\d)(?=(\d{3})+$)');
  static String _grouped(String digits) {
    final [units, ...cents] = digits.split('.');
    return [units.replaceAll(_thousands, ','), ...cents].join('.');
  }

  @override
  bool operator ==(Object other) =>
      other is Money && other.currency == currency && other.amount == amount;
  @override
  int get hashCode => Object.hash(currency, amount);

  /// The same as [text].
  @override
  String toString() => text;
}

/// [text] with dots for its amounts while [Money.isHidden], for what was written with all digits: the
/// message or the name of a change, and what a bank or a person wrote. Days, counts and percentages
/// stay.
String hideAmountsIn(String text) => Money.isHidden
    ? text.replaceAllMapped(_amounts, (match) => '${match[1] ?? ''}${Money.dots}')
    : text;

/// After a currency, before a unit, or as banks write amounts: with cents, or commas between thousands.
/// A code only counts as [Money] writes it, because “DBS 3 Dec” has no amount.
final _amounts = () {
  final symbols = (currencySymbols.values.toList()..sort((a, b) => b.length - a.length))
      .map(RegExp.escape)
      .join('|');
  const number = r'\d(?:[\d,]*\d)?(?:\.\d+)?';
  return RegExp(
    '((?<![A-Za-z])(?:$symbols|\\\$|[A-Z]{3}\u00a0))$number'
    '|(?<![\\d.,])$number(?=\u00a0\\S)'
    '|(?<![\\d.,])(?:\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?|\\d+\\.\\d{2,})(?![\\d,]*\\.?\\d|\\s?%)',
  );
}();
