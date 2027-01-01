/// What a bank wrote about a payment, read for who was paid.
///
/// Banks put words of their own around a name, and there can be several forms for one payee. What
/// isn't in a form that is known here stays as it is. This is only for showing and comparing rows:
/// nothing of it is saved, and what the bank wrote stays what counts.
class BankText {
  const BankText._(
    this.name, {
    this.place,
    this.typed,
    this.paidIn,
    this.fee,
    this.isShop = false,
    this.cutAt,
    this.isPlain = false,
  });

  factory BankText.read(String text) {
    if (_known.length > 50000) _known.clear();
    return _known[text] ??= _read(text.replaceAll(_gap, ' ').trim());
  }

  /// All rows are read again after each change, and this is much quicker.
  static final _known = <String, BankText>{};

  /// Who was paid or who paid, as the bank wrote it. All of the text if that isn't known.
  final String name;

  /// Where the shop is, if the bank wrote that apart from its name.
  final String? place;

  /// What a person typed for the payment, such as “lunch”. Not the references of machines.
  final String? typed;

  /// The currency that a card was charged in, if the text says so.
  final String? paidIn;

  /// What kind of fee this is, whatever [name] it was for. Null if it isn't one.
  final String? fee;

  /// Whether a business was paid for certain, and not a person.
  final bool isShop;

  /// The length at which the bank cuts names off in this form, if it does.
  final int? cutAt;

  /// Whether the text has no known form.
  final bool isPlain;

  /// Whether there can be more of [name] than the bank had room for. It can end in a space.
  bool get isCut => cutAt != null && name.length >= cutAt! - 1;

  /// The service that took the money, as the bank wrote it, if that is all that is known of who was
  /// paid. Each payment can then be for another shop.
  String? get service {
    if (fee != null || typed != null) return null;
    final runs = [
      for (final match in _run.allMatches(name.replaceAll(_companyAlone, '')))
        if (match[0]! case final run when run.contains(_letter) && !_isReference(run)) run,
    ];
    final said = runs.where((run) => !_aroundService.contains(run.toLowerCase()));
    return said.every((run) => _services.contains(run.toLowerCase())) ? said.firstOrNull : null;
  }

  /// Whether [name] has any word that isn't one of the bank's own, such as `FUNDS TRANSFER`.
  bool get isNamed =>
      Payees.wordsOf(name.replaceAll(_companyAlone, '')).any((word) => !_general.contains(word));

  /// [name], with where it is.
  String get title => place == null ? name : '$name, $place';

  static BankText _read(String text) {
    if (text.length < 8) return BankText._(text, isPlain: true);
    final start = text.substring(0, 3).toUpperCase();
    if (start == 'FEE' || start == 'WIS') {
      if (_feeFor.firstMatch(text)?[1] case final what?) return _fee(what);
    }
    if (start == 'CAR') {
      if (_card.firstMatch(text) case final card?) return _atShop(card);
    }
    for (final (form, :cutAt, :isShop) in _forms[start] ?? const <_Form>[]) {
      if (form.firstMatch(text) case final found?) {
        final groups = found.groupNames;
        String? group(String name) => groups.contains(name) ? found.namedGroup(name) : null;
        final all = [?group('first'), ?group('name')].join(' ');
        final (name, after) = _withoutTail(all.replaceFirst(_service, ''));
        if (!name.contains(_letter)) continue;
        return BankText._(
          name,
          typed: _typedIn([?group('typed'), ?after, ?group('more')].join(' ')),
          isShop: isShop || _company.hasMatch(name),
          cutAt: cutAt,
        );
      }
    }
    var name = text;
    if (_direct.hasMatch(text)) {
      name = text.replaceAll(_aroundDirect, ' ').replaceAll(_gap, ' ').trim();
    } else {
      name = text.replaceFirst(_cardEnding, '').replaceFirst(_reference, '');
      name = name.replaceFirst(name.length < text.length ? _hereAlone : _here, '');
      name = name.replaceFirst(_service, '');
    }
    (name, _) = _withoutTail(name, isPlain: true);
    return BankText._(name.contains(_word) ? name : text, isPlain: true);
  }

  static BankText _fee(String what) {
    if (_card.firstMatch(what) case final card?) {
      return BankText._('Fee for ${_atShop(card).title}', fee: 'Card payment fee');
    }
    if (_cardNumber.hasMatch(what)) {
      return BankText._('Fee for ${what.replaceFirst(_cardNumber, '')}', fee: 'Card payment fee');
    }
    return _changed.hasMatch(what)
        ? BankText._('Fee for ${what.replaceFirst(_changed, '')}', fee: 'Fee for changing money')
        : BankText._('Fee for $what', fee: 'Fee');
  }

  /// `Sampleshop TOKYO Sampleshop TOKYO`
  static BankText _atShop(RegExpMatch card) {
    var words = card[2]!.split(' ');
    final half = words.length ~/ 2;
    if (words.length.isEven && words.take(half).join(' ') == words.skip(half).join(' ')) {
      words = words.sublist(0, half);
    }
    // Some have a telephone number or a code where others have the place.
    while (words.length > 1 && words.last.contains(_digit)) {
      words.removeLast();
    }
    // The place is in capitals, and mostly the name isn't. If both are, nothing tells them apart.
    var end = words.lastIndexWhere((word) => word.contains(_smallLetter)) + 1;
    if (end == 0) end = words.length;
    // A short number belongs to the name, and a long one is a code before the place.
    while (end < words.length && _shortNumber.hasMatch(words[end])) {
      end++;
    }
    final place = words.skip(end).skipWhile((word) => word.contains(_digit)).map(_capital);
    return BankText._(
      words.take(end).join(' ').replaceFirst(_service, ''),
      place: place.isEmpty ? null : place.join(' '),
      paidIn: card[1],
      isShop: true,
    );
  }

  /// `NEW-TOWN` is New-Town.
  static String _capital(String word) =>
      word.toLowerCase().replaceAllMapped(_wordStart, (match) => match[0]!.toUpperCase());

  /// Takes references from the end of a name, and what comes after the form of a company.
  static (String, String?) _withoutTail(String name, {bool isPlain = false}) {
    if (!isPlain) {
      final end = _endOfCompany.firstMatch(name)?.end;
      if (end != null && end < name.length) {
        return (name.substring(0, end).trim(), name.substring(end));
      }
    }
    final words = name.split(' ');
    while (words.length > 1 && _isReference(words.last)) {
      words.removeLast();
    }
    // `Grab* A-1B2C3D4E5F`, sometimes without the space.
    final [...before, last] = words;
    final star = last.indexOf('*');
    final named = star > 0 && _isReference(last.substring(star)) ? last.substring(0, star) : last;
    // `sampleshop0123456789`
    if (before.isEmpty && _isReference(named)) {
      return (_nameBefore.stringMatch(named) ?? named, null);
    }
    return ([...before, named].join(' ').replaceFirst(_after, ''), null);
  }

  static String? _typedIn(String text) {
    final words = [
      for (final word in text.split(' '))
        if (word.isNotEmpty && !_isReference(word)) word,
    ];
    final typed = words.join(' ').replaceAll(_edges, '');
    return typed.contains(_word) && !_byDefault.hasMatch(typed) ? typed : null;
  }

  /// Whether a machine wrote it. A person types `T2` or `JAN24`.
  static bool _isReference(String word) {
    final digits = _digit.allMatches(word).length;
    return digits > 5 ||
        digits > 2 && word.length > 7 ||
        word.length > 11 && (digits > 0 || _mixed.allMatches(word).length > 1);
  }
}

/// Tells which texts of banks are about the same payee.
///
/// It is better to find two where there is one than one where there are two. So the place of a shop
/// counts, and so does what was typed for a person, who can be paid for many things.
class Payees {
  /// [texts] are all that there are, because a name that a bank cut off is only the start of another
  /// one if there is just one that it can be.
  Payees(Iterable<BankText> texts) {
    final cut = <BankText>[], shops = <String, BankText>{};
    for (final text in texts) {
      if (text.cutAt == null) continue;
      cut.add(text);
      if (text.isShop) shops[_squashed(text.name)] = text;
    }
    // Those that start alike are next to each other.
    final sorted = shops.keys.toList()..sort();
    for (final text in cut) {
      final start = _squashed(text.name);
      if (_whole.containsKey(start)) continue;
      var i = lowerBoundOf(sorted, start), longest = start;
      if (i < sorted.length && sorted[i] == start) i++;
      for (; i < sorted.length && sorted[i].startsWith(start); i++) {
        // Two that go on differently, so it could be either.
        if (!sorted[i].startsWith(longest)) {
          longest = start;
          break;
        }
        longest = sorted[i];
      }
      if (longest == start) continue;
      final whole = shops[longest]!;
      // `SAMPLE FOOD C` can only be cut off, wherever the bank cuts the other one.
      if (text.isCut ||
          whole.name.length == text.name.length + 2 && whole.name[text.name.length] == ' ') {
        _whole[start] = whole;
      }
    }
  }

  /// By the squashed start of a name, the text with more of it.
  final _whole = <String, BankText>{};

  /// What [read], which is of [text], has in common with others for the same payee, whatever the
  /// amount, the currency, the reference and the form.
  String likeness(BankText read, String text) {
    if (read.fee case final fee?) return fee;
    final BankText(:name, :place, :isShop) = _whole[_squashed(read.name)] ?? read;
    final words = read.isPlain
        ? wordsOf(name.replaceAll(_companyAlone, '')).toList()
        : [..._runsOf(name.replaceFirst(_company, '')), if (place != null) ..._runsOf(place)];
    bool isLast(String word) => read.isCut && word == words.last;
    // Nothing says who it was, so all that the bank wrote has to be the same, apart from numbers.
    if (words.every((word) => _isOf(_general, word, isLast: isLast(word)))) {
      return _letters.allMatches(text.toLowerCase()).map((match) => match[0]!).join(' ');
    }
    // Only who took the money is known, so each reference can be another shop.
    if (words.every(
      (word) => _services.contains(word) || _isOf(_general, word, isLast: isLast(word)),
    )) {
      return text.toLowerCase();
    }
    // Some banks put the parts of a text in another order each time. A short one can be a name, and
    // two people can have the same words in theirs.
    if (read.isPlain && words.length > 3) words.sort();
    return [
      // A bank may put a space into the middle of a long name, or leave one out.
      words.join(_isShort(words) || read.isPlain ? ' ' : ''),
      if (!isShop) ?read.typed?.toLowerCase(),
    ].join(', ');
  }

  static bool _isShort(List<String> words) => words.fold(0, (sum, word) => sum + word.length) < 10;

  /// The last word may be cut off.
  static bool _isOf(Set<String> words, String word, {required bool isLast}) =>
      words.contains(word) ||
      isLast && word.length > 1 && words.any((known) => known.startsWith(word));

  static String _squashed(String name) => _runsOf(name).join();

  /// The words of a name with the numbers in it, such as that of a stall. A name can also be only
  /// something like `STALL0123`.
  static List<String> _runsOf(String name) {
    final runs = [for (final match in _run.allMatches(name.toLowerCase())) match[0]!];
    final words = runs.where((run) => !BankText._isReference(run)).toList();
    return words.isEmpty ? runs : words;
  }

  /// The words of a text in small letters, without numbers and references. A word that is stuck to
  /// a number counts, as in `LONDON123456`.
  static Iterable<String> wordsOf(String text) sync* {
    for (final token in text.toLowerCase().split(' ')) {
      final runs = [for (final match in _run.allMatches(token)) match[0]!];
      // `A-1b2-9c4d-e5F`
      if (runs.where((run) => run.contains(_digit) && run.contains(_letter)).length > 1) continue;
      for (final run in runs) {
        if (!run.contains(_digit)) {
          yield run;
          continue;
        }
        final parts = [for (final part in _part.allMatches(run)) part[0]!];
        // A short one can be the code of an investment.
        if (BankText._isReference(run)) {
          if (parts.length > 3) continue;
          parts.removeWhere((part) => part.length < 3 || _swift.hasMatch(part));
        }
        yield* parts.where((part) => !part.startsWith(_digit));
      }
    }
  }
}

/// The first place in [sorted] of something that isn't before [wanted].
int lowerBoundOf(List<String> sorted, String wanted) {
  var from = 0, to = sorted.length;
  while (from < to) {
    final middle = (from + to) ~/ 2;
    sorted[middle].compareTo(wanted) < 0 ? from = middle + 1 : to = middle;
  }
  return from;
}

// ---- What banks here write

typedef _Form = (RegExp, {int? cutAt, bool isShop});

_Form _form(String pattern, {int? cutAt, bool isShop = false}) =>
    (RegExp('^$pattern\$', caseSensitive: false), cutAt: cutAt, isShop: isShop);

/// The forms by their first three letters, because trying each on every row takes long. `typed` and
/// `more` are what a person typed or a reference, and `first` belongs before `name`.
final _forms = {
  'FAS': _payments,
  'FUN': _payments,
  'INW': [_form(r'Inward Debit-FAST (?:\w+ )?COLL \w*\d\w* (?<name>.+)')],
  'ICT': [
    _form(
      r'ICT (?:OTHR (?<typed>.+?) )?(?:Incoming )?PayNow (?:Transfer|Ref)(?: \d+)? (?:To|From): '
      r'(?<name>.+?)(?: OTHR(?: (?<more>.+))?)?',
    ),
  ],
  'NET': [
    _form(r'NETS QR (?:\d+ )?NETS QR PURCHASE (?<name>.*[a-z].*)', isShop: true),
    _form(r'NETS QR (?:REV )?(?<name>.*[a-z].*?) NETS QR PURCHASE(?: \d+)?', isShop: true),
    _form(r'NETS Debit-Consumer (?<name>.+?)(?: \w+ x+\d{4})?', isShop: true),
  ],
  'POS': [
    _form(r'POS PURCHASE NETS (?:(?<name>.+?) )??xx-\d{4}(?: (?<first>.+))?', isShop: true),
    ..._atTill,
  ],
  'POI': _atTill,
  'DEB': [
    _form(r'DEBIT PURCHASE (?:[\d/]+ )?xx-\d{4} (?<name>.+?)(?: [\d/]+)?', isShop: true),
    _form('Debit Card Transaction $_onCard', isShop: true),
  ],
  'MST': [_form('MST $_onCard', isShop: true)],
  'CDP': [_form(r'CDP .*?\bCDP-(?<name>.+?)(?: (?:A-\w+-|CDP\b|GX\d).*)?', isShop: true)],
};

/// Such as `SAMPLESHOP SI NG 02JAN`, then the number of the card in four groups, and `0123456`.
const _onCard =
    r'(?<name>.+?)(?: SI(?:NG|NGA|NGAPORE?)?)?(?: ?(?:NG|GP|SGP?))? \d\d[a-z]{3} '
    r'\d{4}-\d{4}-\d{4}-\d{4}(?: .*)?';

/// Bank and account number, such as `DBSS 012345`.
const _to = r'[A-Z]{4} \d{6,}';
const _pay = '(?:FAST|FUND) (?:PAYMENT|TRANSFER)';

final _payments = [
  for (final (by, isShop) in const [
    // A mobile number can be a person's or a shop's.
    (r'via PayNow-(?:UEN|QR)(?: Code)?', true),
    (r'via PayNow-\w+', false),
  ]) ...[
    _form('$_pay OTHR ?- ?(?<typed>.*) to (?<name>.+?) ?$by', cutAt: 16, isShop: isShop),
    _form('$_pay OTHR ?- ?(?<typed>.*?) ?$by to (?<name>.+)', cutAt: 16, isShop: isShop),
    _form('$_pay $by to (?<name>.+?)(?: ?OTHR ?-(?<typed>.*))?', cutAt: 16, isShop: isShop),
    _form('$_pay to (?<name>.+?) ?$by(?: ?OTHR ?-(?<typed>.*))?', cutAt: 16, isShop: isShop),
  ],
  _form('$_pay (?:(?<typed>.+?) )?OTHR (?<name>.+?) ?$_to(?: (?<more>.+))?', cutAt: 14),
  _form('$_pay (?:(?<typed>.+?) )?$_to ?OTHR (?<name>.+)', cutAt: 14),
  _form('$_pay \\w*\\d\\w* to (?<name>.+?) OTHR ?-(?<typed>.*)', cutAt: 16),
  _form(r'FAST TRANSFER (?:\w*\d\w* )?OTHR (?<name>.+)', cutAt: 14),
  _form(r'FAST TRANSFER \w*\d\w* (?<name>.+) OTHR', cutAt: 14),
  _form(
    r'FAST Payment / Receipt (?:PAYNOW TRANSFER|INCOMING PAYNOW REF)(?: \d+)? (?:TO|FROM): '
    r'(?<name>.+?)(?: PAYNOW TRANSFER| OTHR)?(?: OTHER)?',
  ),
  _form(r'Funds Trf - FAST \w*\d\w* (?<name>.+?) OTHR(?: (?<typed>.+))?'),
];

final _atTill = [
  _form(
    r'(?:POS|Point-of-Sale Transaction) NETS QR PAYMENT (?:\w*\d\w* )?TO: (?<name>.+)',
    isShop: true,
  ),
  _form(
    r'(?:POS|Point-of-Sale Transaction) \d{8}[ ,](?<name>.+?)'
    r'(?: NETS)?(?: CONTACTLESS)?(?: \d{10,})?',
    isShop: true,
  ),
];

final _feeFor = RegExp('^(?:Fee|Wise Charges) for: (.+)\$', caseSensitive: false);
final _cardNumber = RegExp(r'^CARD-\d+ (?=\S)');
final _changed = RegExp('^Converted ', caseSensitive: false);
final _card = RegExp(r'^Card transaction of (?:[\d.,]+ )?([A-Z]{3}) issued by (.+)$');

/// Direct debits and credits, with the parts of them that aren't a name: purposes, which are codes
/// of four letters, and references. A purpose can be stuck to a name that was cut off.
final _direct = RegExp(
  r'^(?:IBG|GIRO|Inward [CD]R - GIRO|Payments / Collections via GIRO|MEPS RECEIPTS)\b',
);
final _aroundDirect = RegExp(
  r'^(?:IBG|MEPS RECEIPTS|Inward [CD]R -|Payments / Collections via)|\b(?:GIRO|Collection|ITX)\b|'
  r'\bOTHER$|\bvia PayNow:|\bS\$|(?:COLL|OTHR|PADD|RINP|SALA|TAXS)(?=[\s-]|$)|(?<=\s)-(?=\s|$)|'
  r'(?<=[\s-])TT-\w+[\d.]+|IM\d{15}|(?<=[\s-])(?=[\w-]*\d)[\w-]{7,}(?=\s|$)',
);

/// The reference or the number of a card, after what it bought.
final _reference = RegExp(r' (?:Ref No\b.*|X{4}-X{4}-X{4}-\d{4})$', caseSensitive: false);
final _cardEnding = RegExp(r'^-\d{4} ');

/// Every shop here has this after its name, sometimes without a space.
final _here = RegExp(r'(?<!^| of) ?SINGAPORE(?: \d{1,3} ?| )SGP?$', caseSensitive: false);
final _hereAlone = RegExp(
  r'(?<!^| of)(?: ?SINGAPORE(?: \d{1,3} ?| )SGP?| SINGAPORE)$',
  caseSensitive: false,
);

/// Who took the money for a shop, before the name of that.
final _service = RegExp(
  r'^(?:(?:PAYPAL|KRISPAY|2C2P?|SNP|GETZ|NET|SQ|KPAY|SUMUP) ?\*\s*|ShopBack )(?=\S{2})',
  caseSensitive: false,
);
const _services = {
  '2c2',
  '2c2p',
  'adyen',
  'airwallex',
  'beeconomic',
  'fave',
  'fomo',
  'fomopay',
  'grabpay', //
  'hitpay',
  'kpay',
  'liquid',
  'omise',
  'opn',
  'paypal',
  'pine',
  'qashier',
  'rapyd',
  'stripe',
  'uniweb',
};

/// What can be around the name of a service, as in `PAYNOW - SUPPORTED BY`.
const _aroundService = {..._general, 'by', 'powered', 'supported'};

/// The words of banks, which don't say who was paid.
const _general = {
  'account', 'bank', 'banking', 'bill', 'card', 'cash', 'cheque', 'chq', 'collection', 'credit', //
  'debit', 'deposit', 'fast', 'from', 'fund', 'funds', 'giro', 'ibg', 'ict', 'internet', 'inward',
  'mobile',
  'nets',
  'other',
  'othr',
  'outward',
  'pay',
  'payment',
  'payments',
  'paynow',
  'pl',
  'pos',
  'pte',
  'purchase', 'qr', 'receipt', 'receipts', 'ref', 'reference', 'refund', 'sg', 'sgp', 'singapore',
  'to', 'transaction', 'transfer', 'trf', 'via',
};

final _company = RegExp(
  r'(?<=\S )\(?(?:PTE|PRIVATE|PVT|LTD|LIMITED|LLP|SDN)\b.*$',
  caseSensitive: false,
);
final _companyAlone = RegExp(
  r'(?<=\S )\(?(?:PTE|PRIVATE|PVT|LTD|LIMITED|LLP|SDN|BHD)\b\.?\)?',
  caseSensitive: false,
);
final _endOfCompany = RegExp(r' (?:LTD\b\.?|LIMITED\b)', caseSensitive: false);

/// What banks have where a person typed nothing.
final _byDefault = RegExp(
  r'^(?:(?:PayNow )?Transfer|Othe?r|Na|Nil|None|OTHR.*)$',
  caseSensitive: false,
);

final _gap = RegExp(r'[\s\x00-\x1f\x7f-\x9f]+');
final _after = RegExp(r'[\s\-,*]+$');
final _edges = RegExp(r'^[\s\-,.]+|[\s\-,.]+$');
final _letter = RegExp(r'\p{L}', unicode: true);
final _letters = RegExp(r'\p{L}+', unicode: true);
final _smallLetter = RegExp(r'\p{Ll}', unicode: true);
final _mixed = RegExp(r'\p{Ll}\p{Lu}', unicode: true);
final _word = RegExp(r'\p{L}{2}|\p{Lo}', unicode: true);
final _shortNumber = RegExp(r'^\p{N}{1,3}$', unicode: true);
final _nameBefore = RegExp(r'^\p{L}{4,}(?=\.?\p{N})', unicode: true);
final _wordStart = RegExp(r'(?<!\p{L})\p{L}', unicode: true);

/// What banks here are called in a reference, such as `ABCDSGSG`.
final _swift = RegExp('^[a-z]{4}sgsg');
final _digit = RegExp(r'\p{N}', unicode: true);
final _run = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final _part = RegExp(r'[\p{L}\p{M}]+|\p{N}+', unicode: true);
