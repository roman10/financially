import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../ledger/ledgers.dart';
import '../parts/sheet.dart';
import '../safety/allow.dart';
import '../screen.dart';
import 'phone_ledgers.dart';

/// The phones of this Mac, and the code that lets one more in.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  late final Sharing? _sharing = App.of(context).sharing;

  @override
  void dispose() {
    // Nobody can see the code any more, so nobody should be able to use it. The window listens too,
    // and can't be told while it is being changed.
    if (_sharing case final sharing?) scheduleMicrotask(sharing.hideCode);
    super.dispose();
  }

  /// With only one ledger there is nothing to ask.
  Future<void> _pair(Sharing sharing) async {
    final switcher = App.of(context).switcher;
    if (switcher == null || !switcher.isMany) {
      if (await _mayShowCode() && mounted) await sharing.showCode();
      return;
    }
    final ledgers = await askPhoneLedgers(
      context,
      title: 'Which ledgers for this phone?',
      text: 'Whoever has the phone can read them. You can change this later.',
      action: 'Show the code',
      given: {switcher.current.id},
    );
    if (ledgers == null || !mounted || !await _mayShowCode() || !mounted) return;
    await sharing.showCode(ledgers);
  }

  Future<bool> _mayShowCode() => mayGiveAway(
    context,
    reason: 'show a code for a phone',
    risk: 'Whoever scans the code can read your ledger from then on.',
    action: 'Show the code',
    switcher: App.of(context).switcher,
  );

  /// The person can have gone away since the last one.
  Future<void> _showNewCode(Sharing sharing) async {
    if (await _mayShowCode() && mounted) await sharing.showNewCode();
  }

  @override
  Widget build(BuildContext context) {
    final sharing = _sharing;
    if (sharing == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sharing,
      builder: (context, _) {
        final devices = sharing.devices ?? const [];
        final isMany = App.of(context).switcher?.isMany ?? false;
        return Column(
          children: [
            TopBar(
              'Devices',
              hasEye: false,
              children: [
                if (devices.isNotEmpty && !sharing.isPairing)
                  Button('Pair a phone', isQuiet: true, onPressed: () => unawaited(_pair(sharing))),
              ],
            ),
            if (sharing.trouble case final trouble?)
              Padding(
                padding: const EdgeInsets.fromLTRB(Sizes.edge, 16, Sizes.edge, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: Panel(child: Semantics(liveRegion: true, child: Text(trouble))),
                ),
              ),
            if (sharing.notJoined case final name? when !sharing.isPairing)
              Padding(
                padding: const EdgeInsets.fromLTRB(Sizes.edge, 16, Sizes.edge, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text('$name wasn’t paired. The phone says why.'),
                        ),
                        Button(
                          'Show a new code',
                          // Without a phone the screen has another button to pair one.
                          isQuiet: devices.isEmpty,
                          onPressed: () => unawaited(_showNewCode(sharing)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (sharing.keepsOldKey && !sharing.isPairing)
              Padding(
                padding: const EdgeInsets.fromLTRB(Sizes.edge, 16, Sizes.edge, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: const Text(
                            'A phone that may not have this ledger any more still has its old key, '
                            'because the last sync didn’t get everything. Open Pursefolk on your '
                            'other phones, and it is replaced by itself. If that doesn’t help, '
                            'replace it now. Only changes that none of them has are lost.',
                          ),
                        ),
                        TextLink(
                          'Replace the key now',
                          onPressed: () => unawaited(sharing.replaceKey()),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              child: sharing.isPairing
                  ? PairingCode(
                      sharing,
                      title: 'Scan this with your phone',
                      text:
                          'Open Pursefolk on the phone and scan the code. Both need to be on the '
                          'same Wi-Fi.',
                      warning:
                          'This code gives a phone '
                          '${isMany ? 'all of the ledgers that you chose' : 'your whole ledger'}, '
                          'so nobody else should see it.',
                      waiting: 'Getting your ledger ready…',
                      onNewCode: () => unawaited(_showNewCode(sharing)),
                      onCancel: sharing.hideCode,
                    )
                  : devices.isNotEmpty
                  ? _DeviceList(sharing, devices)
                  : sharing.devices == null && sharing.trouble == null
                  ? const SizedBox.shrink()
                  : EmptyState(
                      title: 'Have your ledger on your phone too',
                      text:
                          'What you add on one shows up on the other. It goes over your own Wi-Fi, '
                          'and nobody else can read it.',
                      action: Button(
                        'Pair a phone',
                        autofocus: true,
                        onPressed: () => unawaited(_pair(sharing)),
                      ),
                      note: 'They sync while Pursefolk is open on this ${ThisDevice.name}.',
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// The code that lets a phone in, or that it has run out.
class PairingCode extends StatelessWidget {
  const PairingCode(
    this.sharing, {
    required this.title,
    required this.text,
    required this.warning,
    required this.waiting,
    required this.onNewCode,
    required this.onCancel,
    this.ranOut = 'It is only shown for a few minutes, so that nobody else can use it.',
    super.key,
  });
  final Sharing sharing;
  final String title, text;

  /// Why nobody else should see the code.
  final String warning;

  /// What to say until the code is there.
  final String waiting;

  /// What to say once there is no code any more.
  final String ranOut;
  final VoidCallback onNewCode, onCancel;

  static const _size = 260.0;

  @override
  Widget build(BuildContext context) => sharing.hasCodeRunOut
      ? _runOut()
      : !sharing.isOnNetwork
      ? _offline()
      : _show(context);

  Widget _offline() => Semantics(
    liveRegion: true,
    child: EmptyState(
      title: 'This ${ThisDevice.name} isn’t on a network',
      text: 'Join the Wi-Fi that your phone uses. The code then shows by itself.',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Button('Try again', autofocus: true, onPressed: onNewCode),
          Button('Cancel', isQuiet: true, onPressed: onCancel),
        ],
      ),
    ),
  );

  Widget _runOut() => Semantics(
    liveRegion: true,
    child: EmptyState(
      title: 'The code has run out',
      text: ranOut,
      action: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Button('Show a new code', autofocus: true, onPressed: onNewCode),
          Button('Cancel', isQuiet: true, onPressed: onCancel),
        ],
      ),
    ),
  );

  Widget _show(BuildContext context) => EmptyState(
    title: title,
    text: text,
    action: Column(
      spacing: 18,
      children: [
        SizedBox.square(
          dimension: _size,
          child: switch (sharing.code) {
            final code? => QrPicture(code, label: 'Code to scan with your phone'),
            null => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [
                CircularProgressIndicator(color: context.tones.lead),
                Text(
                  waiting,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.tones.ink2),
                ),
              ],
            ),
          },
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Text(warning, textAlign: TextAlign.center),
        ),
        if (ThisDevice.hasSilentFirewall && sharing.code != null)
          if (sharing.port case final port?)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Text(
                'If the phone can’t connect, let TCP port $port through the firewall of this '
                '${ThisDevice.name}.',
                textAlign: TextAlign.center,
                style: Type.small.copyWith(color: context.tones.ink2),
              ),
            ),
        Button('Cancel', isQuiet: true, autofocus: true, onPressed: onCancel),
      ],
    ),
  );
}

class _DeviceList extends StatelessWidget {
  const _DeviceList(this.sharing, this.devices);
  final Sharing sharing;
  final List<PairedDevice> devices;

  Future<void> _change(BuildContext context, PairedDevice device) async {
    final ledgers = await askPhoneLedgers(
      context,
      title: 'Ledgers on ${device.name}',
      text: 'One that you take away stays on the phone as it is, but gets nothing new.',
      action: 'Save',
      given: {...device.ledgers, ...sharing.promisedTo(device.id)},
    );
    if (ledgers == null || !context.mounted) return;
    final isMore = !{...device.ledgers, ...sharing.promisedTo(device.id)}.containsAll(ledgers);
    if (isMore &&
        !await mayGiveAway(
          context,
          reason: 'put another ledger on a phone',
          risk: 'Whoever has the phone can read what you put on it.',
          action: 'Put it there',
          switcher: App.of(context).switcher,
        )) {
      return;
    }
    await sharing.give(device.id, ledgers);
  }

  Future<void> _rename(BuildContext context, PairedDevice device) async {
    final switcher = App.of(context).switcher;
    final asking = showSheet<String>(Navigator.of(context), (_) => _Rename(device.name));
    final name = await (switcher?.whileSheet(asking) ?? asking);
    if (name != null) await sharing.rename(device.id, name);
  }

  /// It can't be undone from here, because only the phone can scan a code.
  Future<void> _remove(BuildContext context, PairedDevice device) async {
    final switcher = App.of(context).switcher;
    final asking = showSheet<bool>(
      Navigator.of(context),
      (context) => Sheet(
        title: 'Remove ${device.name}?',
        text:
            'It keeps what it has, but gets nothing new. To come back, it has to scan a code on '
            'this ${ThisDevice.name} again.',
        actions: [
          const CancelButton(autofocus: true),
          Button('Remove', onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    );
    final isSure = await (switcher?.whileSheet(asking) ?? asking);
    if (isSure ?? false) await sharing.remove(device.id);
  }

  @override
  Widget build(BuildContext context) {
    final ink2 = context.tones.ink2, app = App.of(context), today = app.today;
    final switcher = app.switcher, isMany = switcher?.isMany ?? false;
    return ListView(
      padding: const EdgeInsets.all(Sizes.edge),
      children: [
        if (sharing.joined case final joined?)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text('${joined.name} is paired.', style: Type.question),
            ),
          ),
        for (final device in devices) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              spacing: 14,
              children: [
                GlyphIcon(Glyph.phone, color: ink2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(device.name, style: Type.name),
                      if (isMany)
                        Text(switch ([
                          for (final ledger in switcher!.ledgers)
                            if (device.ledgers.contains(ledger.id)) ledger.title,
                        ]) {
                          [] => 'Gets no ledger',
                          final titles => 'Gets ${listed(titles)}',
                        }),
                      if ([
                            for (final ledger in switcher?.ledgers ?? const <NamedLedger>[])
                              if (sharing.promisedTo(device.id).contains(ledger.id)) ledger.title,
                          ]
                          case final titles when titles.isNotEmpty)
                        Text(
                          titles.length == 1
                              ? 'Gets ${titles.single} once there is something in it'
                              : 'Gets ${listed(titles)} once there is something in them',
                        ),
                      Text(
                        lastSyncInWords(device.lastSync, today),
                        style: Type.small.copyWith(color: ink2),
                      ),
                      if (device.pairedAt case final at?)
                        Text(pairedInWords(at, today), style: Type.small.copyWith(color: ink2)),
                    ],
                  ),
                ),
                if (isMany)
                  TextLink(
                    'Choose ledgers…',
                    label: 'Choose ledgers for ${device.name}…',
                    onPressed: () => unawaited(_change(context, device)),
                  ),
                TextLink(
                  'Rename…',
                  label: 'Rename ${device.name}…',
                  onPressed: () => unawaited(_rename(context, device)),
                ),
                TextLink(
                  'Remove…',
                  label: 'Remove ${device.name}…',
                  onPressed: () => unawaited(_remove(context, device)),
                ),
              ],
            ),
          ),
          const Rule(),
        ],
        if (sharing.filesToCome case final count when count > 0)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              '${counted(count, 'bank file isn’t', 'bank files aren’t')} on this '
              '${ThisDevice.name} yet. They come while Pursefolk is open on a phone that has them. '
              'If none has, drop them here again.',
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            'They sync while Pursefolk is open on this ${ThisDevice.name}. A phone that you remove '
            'keeps what it has, but gets nothing new.',
            style: Type.small.copyWith(color: ink2),
          ),
        ),
      ],
    );
  }
}

/// Asks what a phone is called on this Mac. Many say no more of themselves than “iPhone”.
class _Rename extends StatefulWidget {
  const _Rename(this.name);
  final String name;

  @override
  State<_Rename> createState() => _RenameState();
}

class _RenameState extends State<_Rename> {
  late final _name = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  // An unchanged one isn't a name that the person gave it.
  void _save() => Navigator.of(context).pop(_name.text == widget.name ? null : _name.text);

  @override
  Widget build(BuildContext context) => Sheet(
    title: 'Rename ${widget.name}',
    text:
        'Only this ${ThisDevice.name} calls it that. Leave it empty for the name that the phone '
        'gives itself.',
    actions: [
      const CancelButton(),
      Button('Save', hint: 'return', onPressed: _save),
    ],
    children: [
      Input(
        label: 'Name',
        hint: '',
        controller: _name,
        autofocus: true,
        corrects: false,
        onSubmitted: (_) => _save(),
      ),
    ],
  );
}

/// Such as “Paired 3 Mar”.
String pairedInWords(DateTime at, Day today) {
  final day = Day(at.year, at.month, at.day);
  return day == today ? 'Paired today' : 'Paired ${day.near(today)}';
}

/// Such as “Synced today at 14:05”.
String lastSyncInWords(DateTime? at, Day today) {
  if (at == null) return 'Not synced yet';
  final day = Day(at.year, at.month, at.day);
  final time = '${at.hour}:${'${at.minute}'.padLeft(2, '0')}';
  return day == today ? 'Synced today at $time' : 'Synced ${day.near(today)} at $time';
}

/// A QR code, black on white in the dark too, because phones need that. What it says is a secret, so
/// VoiceOver only hears the [label].
class QrPicture extends StatefulWidget {
  const QrPicture(this.text, {required this.label, super.key});
  final String text, label;

  @override
  State<QrPicture> createState() => _QrPictureState();
}

class _QrPictureState extends State<QrPicture> {
  late QrImage _image = _make();

  QrImage _make() => QrImage(
    QrCode(
      payload: QrPayload.fromString(widget.text),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    ),
  );

  @override
  void didUpdateWidget(QrPicture old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _image = _make();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.label,
    excludeSemantics: true,
    child: CustomPaint(size: Size.infinite, painter: _QrPainter(_image)),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.image);
  final QrImage image;

  /// The empty edge that phones need to find the code, in squares.
  static const _edge = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount, square = size.shortestSide / (count + 2 * _edge);
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
    final dark = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!image.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH((column + _edge) * square, (row + _edge) * square, square, square),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.image, image);
}
