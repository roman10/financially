/// Where the price of something can be fetched, as Beancount's own tools write it: the metadata
/// `price: "USD:twelvedata/ACME"` says that the source `twelvedata` calls it `ACME` and has its price
/// in US dollars.
class PriceRef {
  const PriceRef({required this.currency, required this.source, required this.symbol});
  final String currency;

  /// The id of a source, which may be one that this app doesn't have.
  final String source;

  /// What the source calls it.
  final String symbol;

  /// All that [text] names, the one to try first at the front. What can't be read is left out.
  ///
  /// `USD:a/ACME,b/ACM SGD:c/ACME` names three.
  static List<PriceRef> parse(String text) => [
    for (final group in text.trim().split(RegExp(r'\s+')))
      if (_group.firstMatch(group) case final match?)
        for (final one in match[2]!.split(','))
          if (_one.firstMatch(one) case final named?)
            PriceRef(currency: match[1]!, source: named[1]!, symbol: named[2]!),
  ];

  static final _group = RegExp(r'^([A-Z][A-Z0-9._-]*):(.+)$');
  static final _one = RegExp(r'^([\w.-]+)/(\S+)$');

  @override
  bool operator ==(Object other) => other is PriceRef && '$other' == '$this';
  @override
  int get hashCode => '$this'.hashCode;
  @override
  String toString() => '$currency:$source/$symbol';
}
