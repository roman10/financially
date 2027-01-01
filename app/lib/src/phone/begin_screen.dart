import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'about_page.dart';
import 'phone_backup.dart';
import 'phone_page.dart';
import 'phone_sync.dart';
import 'scan_screen.dart';

/// The first thing on a new phone: whether its ledger begins here, or comes from a computer or a
/// backup.
class BeginScreen extends StatefulWidget {
  const BeginScreen({
    required this.sync,
    required this.openSettings,
    required this.scanner,
    this.note,
    this.scanNote,
    super.key,
  });
  final PhoneSync sync;
  final Future<void> Function() openSettings;
  final Scanner scanner;

  /// What the person has to know before they choose, if this isn't simply a new phone.
  final String? note;

  /// The same over the camera.
  final String? scanNote;

  @override
  State<BeginScreen> createState() => _BeginScreenState();
}

class _BeginScreenState extends State<BeginScreen> {
  bool _isScanning = false, _isRestoring = false;

  /// Why the last backup wasn't restored.
  String? _trouble;

  Future<void> _restore() async {
    if (_isRestoring) return;
    setState(() {
      _isRestoring = true;
      _trouble = null;
    });
    final trouble = await restoreBackup(context);
    // This is gone if it worked.
    if (!mounted) return;
    setState(() {
      _isRestoring = false;
      _trouble = trouble;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // The way back of an Android phone leads from the camera to the choice.
    canPop: !_isScanning,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _isScanning = false);
    },
    child: _isScanning
        ? ScanScreen(
            sync: widget.sync,
            openSettings: widget.openSettings,
            scanner: widget.scanner,
            note: widget.scanNote,
            onCancel: () => setState(() => _isScanning = false),
          )
        : _choice(context),
  );

  Widget _choice(BuildContext context) {
    final quiet = type(14, color: context.tones.ink2);
    return ColoredBox(
      color: context.tones.paper,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: phoneEdge, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: Image.asset(
                    Theme.of(context).brightness == Brightness.dark
                        ? 'assets/mascot-dark.png'
                        : 'assets/mascot.png',
                    height: 104,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
                const SizedBox(height: 18),
                Semantics(header: true, child: Text('Where is your ledger?', style: Type.question)),
                if (widget.note case final note?) ...[
                  const SizedBox(height: 8),
                  Text(note, style: quiet),
                ],
                const SizedBox(height: 22),
                Button(
                  'Start a new one on this phone',
                  onPressed: () => unawaited(widget.sync.beginHere()),
                ),
                const SizedBox(height: 8),
                Text(
                  'It is only on this phone then, and lost if the phone is, unless you save a backup. '
                  'You can also put it on your computer at any time.',
                  style: quiet,
                ),
                const SizedBox(height: 22),
                Button(
                  'Get it from my computer',
                  isQuiet: true,
                  onPressed: () => setState(() => _isScanning = true),
                ),
                const SizedBox(height: 8),
                Text(
                  'If you have Pursefolk there already. The two stay the same over your own Wi-Fi.',
                  style: quiet,
                ),
                const SizedBox(height: 22),
                Button(
                  'Restore a backup',
                  isQuiet: true,
                  onPressed: _isRestoring ? null : () => unawaited(_restore()),
                ),
                const SizedBox(height: 8),
                Text(
                  'If you saved one from Pursefolk on a phone. You need its password.',
                  style: quiet,
                ),
                if (_trouble case final trouble?) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: Text(trouble, style: type(14, color: context.tones.gap)),
                  ),
                ],
                const SizedBox(height: 18),
                Center(
                  child: TextLink('Privacy', isAlone: true, onPressed: () => openPrivacy(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
