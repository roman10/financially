import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:prices/sources.dart';

import '../screen.dart';

/// Shows what flats of the HDB like this one were sold for, to help a person say what theirs is
/// worth. It changes no price by itself.
class FlatForm extends StatefulWidget {
  const FlatForm(this.asset, {required this.flats, required this.onChosen, super.key});
  final AssetShown asset;
  final ValueGuide<HdbFlat> flats;

  /// Gets an amount that they chose, as text.
  final ValueChanged<String> onChosen;

  @override
  State<FlatForm> createState() => _FlatFormState();
}

class _FlatFormState extends State<FlatForm> {
  late final _known = HdbFlat.tryParse(widget.asset.flat ?? '');
  late final _town = TextEditingController(text: _written(_known?.town));
  late final _type = TextEditingController(text: _written(_known?.type));
  late final _size = TextEditingController(text: _known?.size?.toString());
  bool _isLooking = false;
  ValueRange? _range;
  String? _said;

  static String? _written(String? name) =>
      name?.toLowerCase().replaceAllMapped(RegExp(r'\b[a-z]'), (match) => match[0]!.toUpperCase());

  Future<void> _look() async {
    if (_isLooking) return;
    final app = App.of(context);
    final HdbFlat flat;
    try {
      flat = HdbFlat.typed(town: _town.text, type: _type.text, size: _size.text);
    } on FormatException catch (e) {
      app.toasts.trouble(LedgerTrouble(e.message));
      return;
    }
    setState(() {
      _isLooking = true;
      _range = _said = null;
    });
    ValueRange? range;
    String? said;
    try {
      range = await widget.flats.rangeFor(flat);
      if (range == null) said = 'Too few flats like it were sold lately to say.';
    } on SourceException catch (e) {
      said = '${widget.flats.name} ${e.message}';
    } catch (error, stack) {
      // Only a mistake in the app leads here, and the button has to work again after one too.
      logDetails(LedgerTrouble.bug(error, stack));
      said = '${widget.flats.name} ${Web.unreadable.message}';
    }
    if (!mounted) return;
    setState(() {
      _isLooking = false;
      _range = range;
      _said = said;
    });
    // So that nobody has to type it again next year.
    if (range != null && '$flat' != widget.asset.flat) {
      await app.ledger.change(SetFlat(widget.asset.code, '$flat', today: app.today));
    }
  }

  @override
  void dispose() {
    for (final field in [_town, _type, _size]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.tones.ink2);
    Widget field(String label, TextEditingController text) => Expanded(
      child: Input(label: label, controller: text, onSubmitted: (_) => unawaited(_look())),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            'If it is an HDB flat, see what others like it were sold for. That asks data.gov.sg, '
            'and only for the town and the type.',
            style: muted,
          ),
          Row(
            spacing: 8,
            children: [field('Town', _town), field('Rooms', _type), field('Square metres', _size)],
          ),
          Button(
            _isLooking ? 'Looking…' : 'Look it up',
            isQuiet: true,
            onPressed: _isLooking ? null : () => unawaited(_look()),
          ),
          if (_said case final said?) Text(said, style: muted),
          if (_range case final range?) ..._answer(range, muted),
        ],
      ),
    );
  }

  Iterable<Widget> _answer(ValueRange range, TextStyle muted) sync* {
    final ValueRange(:low, :middle, :high, :currency, :sales, :since) = range;
    // Anybody can look these up.
    String money(Decimal amount) => Money.exactly(() => Money(amount, currency).whole);
    yield Text(
      'Half of the ${counted(sales, 'flat')} sold since ${Month.of(Day.parse('$since-01')).full} '
      'went for ${money(low)} to ${money(high)}.',
      style: Type.strong,
    );
    if (currency != widget.asset.currency) return;
    yield Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final amount in [low, middle, high])
          Button(
            'Use ${money(amount)}',
            isQuiet: true,
            onPressed: () => widget.onChosen(Money(amount, currency).exactNumber),
          ),
      ],
    );
  }
}
