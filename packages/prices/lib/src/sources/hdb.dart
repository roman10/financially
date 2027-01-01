import 'dart:convert';

import 'package:ledger/ledger.dart' show Decimal;

import 'value_guide.dart';
import 'web.dart';

/// Which flat it is, as far as that says what it's worth.
class HdbFlat {
  const HdbFlat({required this.town, required this.type, this.size});

  /// One of [towns].
  final String town;

  /// One of [types].
  final String type;

  /// In square metres. Null if a person doesn't say.
  final int? size;

  /// As the ledger keeps it. Null if it isn't one.
  static HdbFlat? tryParse(String text) => switch (text.split(', ')) {
    [final town, final type, ...final rest]
        when towns.contains(town) && types.contains(type) && rest.length < 2 =>
      HdbFlat(town: town, type: type, size: int.tryParse(rest.firstOrNull ?? '')),
    _ => null,
  };

  /// As a person writes it, such as `Bedok`, `4` or `4-room`, and `92`. Throws a [FormatException]
  /// that says what is wrong.
  factory HdbFlat.typed({required String town, required String type, String size = ''}) {
    String plain(String text) => text.trim().toUpperCase().replaceAll(RegExp(r'[\s-]+'), ' ');
    final wanted = plain(town);
    final fitting = [
      if (wanted.isNotEmpty)
        for (final one in towns)
          if (one == wanted || one.startsWith(wanted) || one.split('/').contains(wanted)) one,
    ];
    if (fitting.length != 1) {
      throw const FormatException('Type the town as the HDB calls it, such as Bedok or Toa Payoh.');
    }
    final kind = plain(type), kinds = types.where((one) => plain(one).startsWith(kind));
    if (kind.isEmpty || kinds.length != 1) {
      throw const FormatException('Type how many rooms it has, such as 4, or Executive.');
    }
    final area = size.trim().isEmpty ? null : int.tryParse(size.trim());
    if (size.trim().isNotEmpty && (area == null || area < 20 || area > 400)) {
      throw const FormatException('Type its size in square metres, such as 92.');
    }
    return HdbFlat(town: fitting.single, type: kinds.single, size: area);
  }

  static const towns = [
    ...['ANG MO KIO', 'BEDOK', 'BISHAN', 'BUKIT BATOK', 'BUKIT MERAH', 'BUKIT PANJANG'],
    ...['BUKIT TIMAH', 'CENTRAL AREA', 'CHOA CHU KANG', 'CLEMENTI', 'GEYLANG', 'HOUGANG'],
    ...['JURONG EAST', 'JURONG WEST', 'KALLANG/WHAMPOA', 'MARINE PARADE', 'PASIR RIS', 'PUNGGOL'],
    ...['QUEENSTOWN', 'SEMBAWANG', 'SENGKANG', 'SERANGOON', 'TAMPINES', 'TOA PAYOH', 'WOODLANDS'],
    'YISHUN',
  ];
  static const types = [
    ...['1 ROOM', '2 ROOM', '3 ROOM', '4 ROOM', '5 ROOM', 'EXECUTIVE', 'MULTI-GENERATION'],
  ];

  @override
  String toString() => [town, type, ?size].join(', ');
}

/// What flats of the HDB were resold for, from the open data of Singapore's government. It is free
/// and needs no key.
class HdbSales implements ValueGuide<HdbFlat> {
  const HdbSales(this._web);
  final Web _web;

  @override
  String get name => 'HDB resale prices on data.gov.sg';

  /// All sales registered since 2017.
  static const _dataset = 'd_8b84c4ee58e3cfc0ece0d773c8ca6abc';

  /// Prices change too much over more months, and fewer sales say nothing.
  static const _months = 6, _fewest = 5;

  /// How many sales it is asked for.
  static const _most = 1000;

  @override
  Future<ValueRange?> rangeFor(HdbFlat flat) async {
    final answer = await _web.json(
      Uri.https('data.gov.sg', '/api/action/datastore_search', {
        'resource_id': _dataset,
        'filters': jsonEncode({'town': flat.town, 'flat_type': flat.type}),
        'sort': 'month desc',
        'limit': '$_most',
      }),
    );
    if (answer case {'success': true, 'result': {'records': final List<Object?> records}}) {
      return _rangeOf(records, flat);
    }
    throw Web.unreadable;
  }

  ValueRange? _rangeOf(List<Object?> records, HdbFlat flat) {
    final sales = <(String month, Decimal price)>[];
    for (final record in records.take(_most)) {
      if (record
          case {
            'month': final String month,
            // The source can't be trusted to have looked for them.
            'town': final String town,
            'flat_type': final String type,
            'resale_price': final price,
            'floor_area_sqm': final area,
          }
          when town == flat.town && type == flat.type && _month.hasMatch(month)) {
        final paid = priceFrom(price), size = priceFrom(area);
        if (paid == null || size == null) continue;
        // What each square metre cost says more, if the size is known.
        sales.add((month, flat.size == null ? paid : paid / size * Decimal.parse('${flat.size}')));
      }
    }
    if (sales.isEmpty) return null;
    final newest = sales.map((sale) => sale.$1).reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    final [year, month] = [for (final part in newest.split('-')) int.parse(part)];
    final since = DateTime.utc(year, month - _months + 1).toIso8601String().substring(0, 7);
    final prices = [
      for (final (month, price) in sales)
        if (month.compareTo(since) >= 0) price,
    ]..sort();
    if (prices.length < _fewest) return null;
    Decimal at(int quarter) => _inThousands(prices[(prices.length - 1) * quarter ~/ 4]);
    return ValueRange(
      low: at(1),
      middle: at(2),
      high: at(3),
      currency: 'SGD',
      sales: prices.length,
      since: since,
    );
  }

  static final _month = RegExp(r'^[12]\d{3}-(0[1-9]|1[0-2])$');
  static final _thousand = Decimal.parse('1000');
  static Decimal _inThousands(Decimal price) => (price / _thousand).withScale(0) * _thousand;
}
