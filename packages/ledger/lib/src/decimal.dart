/// An exact decimal that remembers how many digits it was written with, so `100.00` stays `100.00`.
///
/// Results are rounded half-even to 28 significant digits, though whole digits are never dropped.
/// Equality is numeric: `1.0 == 1.00`.
class Decimal implements Comparable<Decimal> {
  Decimal(this.unscaled, [this.scale = 0]) : assert(scale >= 0);

  /// The digits without the decimal point: 12.50 has unscaled 1250 and scale 2.
  final BigInt unscaled;

  /// Digits after the decimal point.
  final int scale;

  static final zero = Decimal(BigInt.zero);
  static final one = Decimal(BigInt.one);
  static const precision = 28;

  static final _pattern = RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?$');

  static Decimal? tryParse(String text) {
    final m = _pattern.firstMatch(text.replaceAll(',', ''));
    if (m == null) return null;
    final whole = m[2]!, fraction = m[3] ?? '';
    if (whole.isEmpty && fraction.isEmpty) return null;
    final digits = BigInt.parse('$whole$fraction');
    return Decimal(m[1] == '-' ? -digits : digits, fraction.length);
  }

  static Decimal parse(String text) =>
      tryParse(text) ?? (throw FormatException('Not a decimal number', text));

  static BigInt _pow10(int n) => BigInt.from(10).pow(n);

  static BigInt _divideHalfEven(BigInt a, BigInt b) {
    final negative = a.isNegative != b.isNegative;
    final x = a.abs(), y = b.abs();
    var q = x ~/ y;
    final twice = (x - q * y) * BigInt.two;
    if (twice > y || (twice == y && q.isOdd)) q += BigInt.one;
    return negative ? -q : q;
  }

  static int _digits(BigInt n) => n == BigInt.zero ? 1 : n.abs().toString().length;

  static Decimal _fit(BigInt unscaled, int scale) {
    var u = unscaled, s = scale;
    while (_digits(u) > precision && s > 0) {
      final drop = _digits(u) - precision;
      final by = drop < s ? drop : s;
      u = _divideHalfEven(u, _pow10(by));
      s -= by;
    }
    return Decimal(u, s);
  }

  BigInt _at(int newScale) => unscaled * _pow10(newScale - scale);

  Decimal operator +(Decimal o) {
    final s = scale > o.scale ? scale : o.scale;
    return _fit(_at(s) + o._at(s), s);
  }

  Decimal operator -(Decimal o) => this + -o;
  Decimal operator -() => Decimal(-unscaled, scale);
  Decimal operator *(Decimal o) => _fit(unscaled * o.unscaled, scale + o.scale);

  /// Divides to 28 significant digits. An exact result keeps no needless trailing zeros.
  Decimal operator /(Decimal o) {
    if (o.isZero) throw UnsupportedError('Division by zero');
    final ideal = scale - o.scale;
    if (isZero) return Decimal(BigInt.zero, ideal > 0 ? ideal : 0);
    // Enough extra digits that the quotient has at least `precision` of them.
    final gap = precision + 1 - (_digits(unscaled) - _digits(o.unscaled));
    final extra = gap > 0 ? gap : 0;
    final numerator = unscaled * _pow10(extra);
    var s = ideal + extra;
    var q = numerator ~/ o.unscaled;
    if (q * o.unscaled != numerator) {
      // Round once, from the exact remainder.
      final drop = _digits(q) - precision;
      final by = drop > 0 ? drop : 0;
      q = _divideHalfEven(numerator, o.unscaled * _pow10(by));
      s -= by;
    } else {
      final ten = BigInt.from(10), floor = ideal > 0 ? ideal : 0;
      while (s > floor && q.remainder(ten) == BigInt.zero) {
        q ~/= ten;
        s--;
      }
    }
    return s < 0 ? _fit(q * _pow10(-s), 0) : _fit(q, s);
  }

  /// Rounds half-even to [newScale] digits after the point, or pads with zeros.
  Decimal withScale(int newScale) => newScale >= scale
      ? Decimal(_at(newScale), newScale)
      : Decimal(_divideHalfEven(unscaled, _pow10(scale - newScale)), newScale);

  Decimal abs() => unscaled.isNegative ? -this : this;
  bool get isZero => unscaled == BigInt.zero;
  bool get isNegative => unscaled.isNegative;
  int get sign => unscaled.sign;

  @override
  int compareTo(Decimal o) {
    final s = scale > o.scale ? scale : o.scale;
    return _at(s).compareTo(o._at(s));
  }

  bool operator <(Decimal o) => compareTo(o) < 0;
  bool operator <=(Decimal o) => compareTo(o) <= 0;
  bool operator >(Decimal o) => compareTo(o) > 0;
  bool operator >=(Decimal o) => compareTo(o) >= 0;

  @override
  bool operator ==(Object other) => other is Decimal && compareTo(other) == 0;

  /// Without zeros at the end of the fraction, so numbers that are equal are written the same way.
  Decimal get trimmed {
    var u = unscaled, s = scale;
    final ten = BigInt.from(10);
    while (s > 0 && u.remainder(ten) == BigInt.zero) {
      u ~/= ten;
      s--;
    }
    return Decimal(u, s);
  }

  @override
  int get hashCode {
    final Decimal(:unscaled, :scale) = trimmed;
    return Object.hash(unscaled, scale);
  }

  /// Plain digits, never an exponent.
  @override
  String toString() {
    if (scale == 0) return unscaled.toString();
    final digits = unscaled.abs().toString().padLeft(scale + 1, '0');
    final split = digits.length - scale;
    return '${unscaled.isNegative ? '-' : ''}${digits.substring(0, split)}.${digits.substring(split)}';
  }
}
