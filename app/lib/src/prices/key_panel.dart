import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:prices/sources.dart' show KeyedSource, keyedSources;

import '../screen.dart';

/// Where a person gives the keys that they got for prices of shares.
class KeyPanel extends StatelessWidget {
  const KeyPanel({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Semantics(header: true, child: Text('Prices of shares', style: Type.heading)),
      Text(
        'Statements often have them, and you can type them. They can also be fetched, with a key '
        'of your own.',
        style: TextStyle(color: context.tones.ink2),
      ),
      for (final source in keyedSources) _KeyRow(source),
    ],
  );
}

class _KeyRow extends StatefulWidget {
  const _KeyRow(this.source);
  final KeyedSource source;

  @override
  State<_KeyRow> createState() => _KeyRowState();
}

class _KeyRowState extends State<_KeyRow> {
  final _key = TextEditingController();
  bool _isOpen = false;

  void _open(bool isOpen) => setState(() {
    _isOpen = isOpen;
    // It is a secret, so it doesn't stay on the screen.
    _key.clear();
  });

  Future<void> _save(String key) async {
    final isDone = await App.of(context).prices.setKey(widget.source, key);
    if (mounted && isDone) _open(false);
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final KeyedSource(:id, :name, :site, :about) = widget.source;
    final prices = App.of(context).prices, small = Type.small.copyWith(color: context.tones.ink3);
    return ListenableBuilder(
      listenable: prices,
      builder: (context, _) {
        final hasKey = prices.hasKey(id);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(name, style: Type.strong),
            Text(
              hasKey
                  ? 'Your key is in ${ThisDevice.secrets}. Open a share and say what its ticker is '
                        'to fetch its price.'
                  : '$about Get a key at $site.',
              style: small,
            ),
            if (_isOpen)
              SmallForm(
                asks: 'Your key for $name. It stays in ${ThisDevice.secrets}.',
                onDone: () => unawaited(_save(_key.text)),
                onCancel: () => _open(false),
                children: [Input(label: 'Key', controller: _key, isSecret: true, autofocus: true)],
              )
            else
              Wrap(
                spacing: 8,
                children: [
                  Button(
                    hasKey ? 'Change key' : 'Add a key',
                    isQuiet: true,
                    onPressed: () => _open(true),
                  ),
                  if (hasKey)
                    Button('Remove', isQuiet: true, onPressed: () => unawaited(_save(''))),
                ],
              ),
          ],
        );
      },
    );
  }
}
