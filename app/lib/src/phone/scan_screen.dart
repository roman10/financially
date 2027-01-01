import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../safety/device_check.dart';
import '../screen.dart';
import 'phone_page.dart';
import 'phone_sync.dart';
import 'trouble.dart';

/// The camera, which calls [onCode] with what a QR code says, and [onRefused] if the person doesn't
/// let the app use it.
typedef Scanner = Widget Function({
  required ValueChanged<String> onCode,
  required VoidCallback onRefused,
});

/// The button for [fix], if there is one.
(String label, VoidCallback act)? fixFor(
  Fix? fix, {
  required VoidCallback onScan,
  required VoidCallback onAllow,
  required VoidCallback onSettings,
}) => switch (fix) {
  Fix.scan => ('Scan the code', onScan),
  Fix.allow => ('Allow', onAllow),
  Fix.settings => ('Open Settings', onSettings),
  Fix.newCode || null => null,
};

/// The only thing that the app ever asks for: the code on the Mac. Everything else comes with it.
class ScanScreen extends StatefulWidget {
  const ScanScreen({
    required this.sync,
    required this.openSettings,
    required this.scanner,
    this.note,
    this.ledger,
    this.onPaired,
    this.onCancel,
    super.key,
  });
  final PhoneSync sync;
  final Future<void> Function() openSettings;
  final Scanner scanner;

  /// Why it has to be scanned, if that isn't clear.
  final String? note;

  /// What the ledger of [sync] is called, if there are others.
  final String? ledger;
  final VoidCallback? onPaired;

  /// Null if there is nothing to go back to.
  final VoidCallback? onCancel;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  /// The code that is tried, or that didn't work. The camera goes on seeing it.
  String? _tried;
  Trouble? _trouble;
  bool _isPairing = false, _isRefused = false;

  /// The question whether an empty Mac gets this phone's ledger, while it is asked.
  ({String? mac, Completer<bool> answer})? _question;

  Future<bool> _ask(String? macName) {
    if (!mounted) return Future.value(false);
    final answer = Completer<bool>();
    setState(() => _question = (mac: macName, answer: answer));
    return answer.future;
  }

  /// Whoever has the phone in their hand could put its ledger on a computer of their own. A phone without
  /// a passcode can't tell, and then the yes that it just got has to do.
  Future<bool> _mayMove(String? macName) async {
    final safety = Safety.of(context);
    if (!await _ask(macName)) return false;
    return await safety.ask('put your ledger on this computer') != Checked.no;
  }

  void _answer(bool isYes) {
    final question = _question;
    setState(() => _question = null);
    question?.answer.complete(isYes);
  }

  @override
  void dispose() {
    _question?.answer.complete(false);
    super.dispose();
  }

  Future<void> _pair(String text) async {
    if (_isPairing || text == _tried) return;
    setState(() {
      _tried = text;
      _isPairing = true;
      _trouble = null;
    });
    final trouble = await widget.sync.pair(text, mayMove: _mayMove);
    if (!mounted) return;
    setState(() {
      _isPairing = false;
      _trouble = trouble;
    });
    if (trouble == null) widget.onPaired?.call();
  }

  void _again() {
    final tried = _tried;
    _tried = null;
    if (tried != null) unawaited(_pair(tried));
  }

  Future<void> _allow() async {
    final trouble = await widget.sync.allowNetwork();
    if (!mounted) return;
    setState(() => _trouble = trouble);
    if (trouble == null) _again();
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, quiet = type(14, color: tones.ink2);
    if (_question case (:final mac, answer: _)?) {
      return _MoveQuestion(
        mac,
        ledger: widget.ledger,
        files: widget.sync.bankFiles,
        onAnswer: _answer,
      );
    }
    return ColoredBox(
      color: tones.paper,
      child: SafeArea(
        child: LayoutBuilder(
          // Not a list, which would switch the camera off when it scrolls out of sight.
          builder: (context, space) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: space.maxHeight),
              // So that the camera can have what the rest leaves of the screen.
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(phoneEdge, 24, phoneEdge, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Scan the code on your computer', style: Type.question),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.note ??
                            'Your ledger begins in Pursefolk on your computer. Add your bank files '
                                'there, then open Devices and choose “Pair a phone”.',
                        style: quiet,
                      ),
                      const SizedBox(height: 20),
                      Flexible(child: _finder(tones, space.maxWidth - 2 * phoneEdge)),
                      const SizedBox(height: 18),
                      Semantics(liveRegion: true, child: _said(quiet)),
                      if (widget.onCancel case final onCancel?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Center(child: TextLink('Not now', onPressed: onCancel)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The square with the camera. It gets smaller on a small phone when there is something to say, so
  /// that the buttons below it are in sight.
  Widget _finder(Tones tones, double width) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: _leastFinder, maxHeight: min(width, 420)),
    // Its children don't count when the height that everything needs is worked out.
    child: Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ColoredBox(color: tones.sunk, child: _camera()),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// Smaller than this, it is hard to aim at a code. The screen scrolls instead.
  static const _leastFinder = 180.0;

  Widget _camera() {
    if (_isPairing) {
      return Center(child: CircularProgressIndicator(color: context.tones.lead));
    }
    if (!_isRefused) {
      return Semantics(
        label: 'Camera',
        child: widget.scanner(
          onCode: (text) => unawaited(_pair(text)),
          onRefused: () {
            if (mounted) setState(() => _isRefused = true);
          },
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 14,
          children: [
            const Text(
              'Pursefolk may not use the camera, so it can’t see the code. Allow it in Settings.',
              textAlign: TextAlign.center,
            ),
            Button('Open Settings', onPressed: () => unawaited(widget.openSettings())),
            TextLink('Try the camera again', onPressed: () => setState(() => _isRefused = false)),
          ],
        ),
      ),
    );
  }

  Widget _said(TextStyle quiet) {
    if (_isPairing) {
      return Text('Pairing with your computer…', textAlign: TextAlign.center, style: quiet);
    }
    final trouble = _trouble;
    if (trouble == null) return const SizedBox.shrink();
    final fix = fixFor(
      trouble.fix,
      onScan: _again,
      onAllow: () => unawaited(_allow()),
      onSettings: () => unawaited(widget.openSettings()),
    );
    return Column(
      spacing: 14,
      children: [
        Text(
          trouble.text,
          textAlign: TextAlign.center,
          style: type(14, color: context.tones.gap),
        ),
        if (trouble.fix == Fix.newCode) Text(usedCode, textAlign: TextAlign.center, style: quiet),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            if (fix case (final label, final act)) Button(label, onPressed: act),
            // Only another code helps against these, and the camera is looking for one.
            if (trouble.fix != Fix.newCode &&
                !const {otherCodeTrouble, oldCodeTrouble, declinedTrouble}.contains(trouble))
              Button('Try again', isQuiet: true, onPressed: _again),
          ],
        ),
      ],
    );
  }
}

/// Asked once, because whoever has that Mac can then read everything.
class _MoveQuestion extends StatelessWidget {
  const _MoveQuestion(
    this.mac, {
    required this.ledger,
    required this.files,
    required this.onAnswer,
  });

  /// What the Mac calls itself. Null if it doesn't say.
  ///
  /// Never put it into a sentence: it can be a sentence itself, and would then read as if the app said
  /// it.
  final String? mac;

  /// What this phone calls the ledger, if there are others.
  final String? ledger;
  final FilesHere? files;
  final ValueChanged<bool> onAnswer;

  static const _nameLabel = 'It calls itself';

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, quiet = type(14, color: tones.ink2);
    final missing = files?.missing.length ?? 0;
    return ColoredBox(
      color: tones.paper,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(phoneEdge, 24, phoneEdge, 24),
          children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: Text('Put ${ledger ?? 'your ledger'} on this computer?', style: Type.question),
            ),
            const SizedBox(height: 10),
            Text(
              'The computer whose code you scanned is empty. '
              '${ledger == null ? 'Your whole ledger' : 'All of it'} goes there, and from then on '
              '${ledger == null ? 'this phone' : 'it'} syncs with that computer. '
              'Only say yes if it is yours.',
              style: quiet,
            ),
            const SizedBox(height: 16),
            if (mac case final mac?)
              Semantics(
                container: true,
                label: _nameLabel,
                value: mac,
                excludeSemantics: true,
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(_nameLabel, style: Type.small.copyWith(color: tones.ink2)),
                      Text(mac, style: Type.name),
                    ],
                  ),
                ),
              )
            else
              Text('It doesn’t say what it is called.', style: quiet),
            if (missing > 0) ...[
              const SizedBox(height: 10),
              Text(
                '${counted(missing, 'bank file isn’t', 'bank files aren’t')} on this phone, so the '
                'computer won’t get ${missing == 1 ? 'it' : 'them'} from here. What was read from '
                '${missing == 1 ? 'it' : 'them'} comes along.',
                style: quiet,
              ),
            ],
            const SizedBox(height: 22),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                Button('Put it there', onPressed: () => onAnswer(true)),
                Button('Not now', isQuiet: true, onPressed: () => onAnswer(false)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
