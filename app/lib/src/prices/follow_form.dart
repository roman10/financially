import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:prices/sources.dart' show KeyedSource;

import '../screen.dart';

/// Asks what a source calls a share, so that its price is fetched there. Nothing is asked for before
/// a person says so, because the wrong share would have a price too.
class FollowForm extends StatefulWidget {
  const FollowForm(this.asset, {required this.source, super.key});
  final AssetShown asset;
  final KeyedSource source;

  @override
  State<FollowForm> createState() => _FollowFormState();
}

class _FollowFormState extends State<FollowForm> {
  late final _symbol = TextEditingController(text: _follows ?? _guess(widget.asset.code));
  late final _currency = TextEditingController(text: widget.asset.currency);

  String? get _follows => switch (widget.asset.follows) {
    final ref? when ref.source == widget.source.id => ref.symbol,
    _ => null,
  };

  /// Files from Singapore call it SGX-ABC.
  static String _guess(String code) => code.startsWith('SGX-') ? '${code.substring(4)}:SGX' : code;

  Future<void> _save(String symbol) async {
    final app = App.of(context);
    await app.ledger.change(
      FollowPrice(
        widget.asset.code,
        source: widget.source.id,
        symbol: symbol,
        currency: _currency.text,
        today: app.today,
      ),
    );
  }

  @override
  void dispose() {
    _symbol.dispose();
    _currency.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          _follows == null
              ? 'Or fetch its price from ${widget.source.name}. It gets the ticker, and never how '
                    'many you have.'
              : 'Its price is fetched from ${widget.source.name} each day.',
          style: TextStyle(color: context.tones.ink2),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              flex: 2,
              child: Input(
                label: 'Ticker',
                hint: 'Ticker, such as ACME or ABC:SGX',
                controller: _symbol,
                onSubmitted: (symbol) => unawaited(_save(symbol)),
              ),
            ),
            Expanded(
              child: Input(
                label: 'Currency',
                controller: _currency,
                onSubmitted: (_) => unawaited(_save(_symbol.text)),
              ),
            ),
            Button(
              _follows == null ? 'Fetch' : 'Change',
              isQuiet: true,
              onPressed: () => unawaited(_save(_symbol.text)),
            ),
            if (_follows != null)
              Button('Stop', isQuiet: true, onPressed: () => unawaited(_save(''))),
          ],
        ),
      ],
    ),
  );
}
