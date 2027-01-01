import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:views/views.dart';

import '../parts/this_device.dart';
import '../ledger/ledger_opener.dart';
import '../parts/buttons.dart';
import '../parts/fields.dart';
import '../theme/tones.dart';
import '../theme/type.dart';

/// Asks for the recovery key when there is a ledger that no key in the Keychain opens.
class Recovery extends StatefulWidget {
  const Recovery(this.opener, {required this.onOpen, this.name = '', super.key});
  final LedgerOpener opener;
  final ValueChanged<LedgerLink> onOpen;

  /// Of the ledger, if there are several.
  final String name;

  @override
  State<Recovery> createState() => _RecoveryState();
}

class _RecoveryState extends State<Recovery> {
  final _typed = TextEditingController();
  LedgerTrouble? _trouble;
  bool _isTrying = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _try(Future<String?> Function() read) async {
    if (_isTrying) return;
    setState(() => _isTrying = true);
    LedgerTrouble? trouble;
    try {
      final text = await read();
      if (text != null) return widget.onOpen(await widget.opener.recover(text));
    } on LedgerTrouble catch (e) {
      trouble = e;
    } on Exception {
      trouble = const LedgerTrouble('This file can’t be read. Choose the one you saved.');
    }
    if (!mounted) return;
    setState(() {
      _isTrying = false;
      _trouble = trouble;
    });
  }

  Future<void> _choose() => _try(() async {
    final file = await openFile();
    if (file == null) return null;
    // Somebody may choose something else by mistake, and it may be big.
    if (await file.length() > 100000) return '';
    return file.readAsString();
  });

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                '${widget.name.isEmpty ? 'Your ledger' : widget.name} needs its recovery key',
                style: Type.question,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '${widget.name.isEmpty ? 'Your ledger' : 'It'} is here, '
              'but ${ThisDevice.secrets} has no key that opens it. Type the recovery key you '
              'saved, or choose the file it is in. Nothing in your ledger has changed.',
              style: type(14, color: tones.ink2),
            ),
            const SizedBox(height: 22),
            Input(
              label: 'Recovery key',
              controller: _typed,
              autofocus: true,
              onSubmitted: (text) => unawaited(_try(() async => text)),
            ),
            if (_trouble case final trouble?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(trouble.message, style: TextStyle(color: tones.gap)),
                ),
              ),
            const SizedBox(height: 16),
            Row(
              spacing: 10,
              children: [
                Button(
                  'Open',
                  hint: 'return',
                  onPressed: _isTrying ? null : () => unawaited(_try(() async => _typed.text)),
                ),
                Button(
                  'Choose the file…',
                  isQuiet: true,
                  onPressed: _isTrying ? null : () => unawaited(_choose()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
