/// [text] as a person would write it, if a bank wrote it in capitals: “KITE CAFE SINGAPORE” is “Kite
/// Cafe Singapore”. A text that has small letters of its own stays as it is.
///
/// This is only for showing it. What has to stay in capitals is guessed, so [codes] says what does
/// for certain: those of the investments in the ledger.
String calm(String text, {Set<String> codes = const {}}) {
  // All titles are made again after each change, and this is much quicker.
  if (!identical(codes, _codes)) {
    if (codes.length != _codes.length || !codes.containsAll(_codes)) _known.clear();
    _codes = codes;
  }
  if (_known.length > 50000) _known.clear();
  return _known[text] ??= _isLoud(text) ? _calmed(text, codes) : text;
}

final _known = <String, String>{};
var _codes = const <String>{};

String _calmed(String text, Set<String> codes) {
  return text.replaceAllMapped(_letters, (match) {
    final word = match[0]!, before = text.substring(0, match.start);
    final after = text.substring(match.end);
    // `eBay` and `Payment`
    if (word.contains(_small)) return word;
    if (_endsInApostrophe.hasMatch(before) && word.length < 3) return word.toLowerCase();
    if (word.length == 1 || codes.contains(word) || _capitals.contains(word)) return word;
    // `3M`, `PS5` and `A12BC3400`
    final isCode = _endsInDigit.hasMatch(before) || _startsWithDigit.hasMatch(after);
    if (isCode && word.length < 4) return word;
    final small = word.toLowerCase();
    // `STREAMBOX.COM`
    if (_endsInWordAndDot.hasMatch(before) && !_companies.contains(word)) return small;
    if (before.isNotEmpty && _between.contains(small)) return small;
    if (_written[word] case final written?) return written;
    // Nobody can say it, so it is most likely short for something.
    if (word.length < 5 && !_vowel.hasMatch(word) && !_sayable.contains(word)) return word;
    if (word.length > 5 && word.startsWith('MC')) return 'Mc${word[2]}${small.substring(3)}';
    return word[0] + small.substring(1);
  });
}

/// Whether most of its words are in capitals, and more than one short one that may have to be.
bool _isLoud(String text) {
  var loud = 0, all = 0, longest = 0;
  for (final match in _letters.allMatches(text)) {
    final word = match[0]!;
    if (word.length < 2) continue;
    all++;
    if (word.contains(_small)) continue;
    loud++;
    if (word.length > longest) longest = word.length;
  }
  return longest > 3 && loud * 3 >= all * 2;
}

final _letters = RegExp(r'\p{L}[\p{L}\p{M}]*', unicode: true);
final _small = RegExp(r'\p{Ll}', unicode: true);
final _vowel = RegExp('[AEIOUYÀ-ÖØ-Þ]|[^A-ZÀ-Þ]');
final _endsInDigit = RegExp(r'\d$'), _startsWithDigit = RegExp(r'^\d');
final _endsInApostrophe = RegExp(r"\p{L}['’]$", unicode: true);
final _endsInWordAndDot = RegExp(r'\p{L}{2}\.$', unicode: true);

/// Small in the middle of a name.
const _between = {'and', 'at', 'by', 'for', 'from', 'in', 'of', 'on', 'the', 'to', 'with'};

const _written = {'PAYLAH': 'PayLah', 'PAYNOW': 'PayNow', 'PAYPAL': 'PayPal'};

const _companies = {'BHD', 'LTD', 'PTE', 'PVT', 'SDN'};

/// Without a vowel, but still words.
const _sayable = {..._companies, 'DR', 'JR', 'MR', 'MRS', 'MS', 'NG', 'ST', 'BLK', 'RD'};

/// What is mostly written like this here, though it could be a word.
const _capitals = {
  // Banks and how they move money.
  'ANZ',
  'ATM',
  'BOC',
  'CIMB',
  'CPF',
  'CPFIS',
  'DBS',
  'FAST',
  'GIRO',
  'HSBC',
  'IBG',
  'ICBC',
  'IOU', //
  'MEPS', 'NETS', 'OCBC', 'POS', 'POSB', 'QR', 'SRS', 'UOB', 'UEN',
  // Offices, schools and what everybody needs.
  'ACRA', 'BTO', 'HDB', 'ICA', 'IRAS', 'LTA', 'MCST', 'MOE', 'MOH', 'MOM', 'MRT', 'NEA', 'NTU', //
  'NTUC', 'NUH', 'NUS', 'PUB', 'SMRT', 'SMU', 'SUTD', 'TTSH', 'URA', 'YMCA',
  // Companies and shops.
  'AIA', 'AMC', 'ASOS', 'AXA', 'BHG', 'BMW', 'BYD', 'DHL', 'DKNY', 'ESSO', 'EZ', 'FWD', 'HBO', //
  'IBM', 'IKEA', 'IMM', 'JCB', 'KFC', 'KLM', 'LG', 'LVMH', 'OUE', 'SIA', 'SPC', 'UOL', 'UPS',
  'USPS', 'VTL',
  // Money, countries and numbers.
  'AUD', 'CAD', 'CNY', 'EUR', 'GBP', 'HKD', 'IDR', 'INR', 'JPY', 'KRW', 'MYR', 'NZD', 'PHP', //
  'SGD', 'THB', 'TWD', 'USD', 'VND', 'EU', 'UAE', 'UK', 'US', 'USA', 'II', 'III', 'IV', 'VII',
  'VIII',
  // Investments.
  'CDP', 'ETF', 'IPO', 'NASDAQ', 'NAV', 'NYSE', 'REIT', 'SGX',
};
