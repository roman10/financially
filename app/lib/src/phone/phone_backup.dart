import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/take_files.dart';
import '../parts/sheet.dart';
import '../safety/allow.dart';
import '../screen.dart';
import 'phone_device.dart';
import 'phone_scale.dart';

/// Lets the person save all of the ledger on screen in a file, sealed with a password that they choose.
Future<void> saveBackup(BuildContext context) async {
  final App(:phones, :toasts) = App.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final may = await mayGiveAway(
    context,
    reason: 'save a backup of your ledger',
    risk: 'A backup has your whole ledger in it.',
    action: 'Save a backup',
  );
  if (!may || !navigator.mounted) return;
  await _askPassword(
    navigator,
    _PasswordSheet(
      title: 'Choose a password for the backup',
      text:
          'Whoever has the file and this password can read your whole ledger. Use at least '
          '$shortestBackupPassword characters, such as a few words that don’t belong together. If you '
          'forget it, nobody can open the backup, and nobody can reset it.',
      action: 'Save a backup',
      busy: 'Making the backup…',
      isNew: true,
      use: (password) async {
        final isSaved = await phones!.saveBackup(password);
        toasts.show(isSaved ? 'Backup saved' : 'Cancelled, so no backup was saved');
      },
    ),
  );
}

/// Lets the person choose a backup, and puts the ledger in it on this phone, which has none yet. It says
/// why that can't be done, or null.
Future<String?> restoreBackup(BuildContext context) async {
  final App(:phones, :toasts) = App.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final TakenFiles files;
  try {
    files = await PhoneDevice.chooseBackup();
  } catch (e, stack) {
    final trouble = LedgerTrouble.from(e, stack);
    logDetails(trouble);
    return trouble.message;
  }
  try {
    final path = files.paths.firstOrNull;
    if (path == null) {
      return files.failed == 0
          ? null
          : 'This file couldn’t be read. Check that it is on this phone, and that there is enough '
                'free space.';
    }
    BackupWork.check(path);
    if (!navigator.mounted) return null;
    await _askPassword(
      navigator,
      _PasswordSheet(
        title: 'What is the password of this backup?',
        text: 'It is the one that you chose when you saved it.',
        action: 'Restore',
        busy: 'Opening the backup…',
        use: (password) async {
          await phones!.restoreBackup(path, password);
          toasts.show('Your ledger is back');
        },
      ),
    );
    return null;
  } on LedgerTrouble catch (trouble) {
    return trouble.message;
  } finally {
    files.deleteCopies();
  }
}

/// It is above the frame, so it needs the size of the phone's text itself, and room for the keyboard.
Future<void> _askPassword(NavigatorState navigator, Widget sheet) => showSheet<void>(
  navigator,
  (context) => PhoneScale(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(child: sheet),
    ),
  ),
  closesBeside: false,
);

/// Asks for a password, and stays until [use] is done with it. What [use] throws can be put right here.
class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet({
    required this.title,
    required this.text,
    required this.action,
    required this.busy,
    required this.use,
    this.isNew = false,
  });
  final String title, text, action, busy;
  final Future<void> Function(String password) use;

  /// Whether it is only being chosen, so that it has to be typed twice.
  final bool isNew;

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _password = TextEditingController(), _again = TextEditingController();
  final _second = FocusNode();
  bool _isShown = false, _isBusy = false;
  String? _trouble;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    _second.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    if (_isBusy) return;
    final password = _password.text;
    final wrong = !widget.isNew
        ? password.isEmpty
              ? 'Type the password.'
              : null
        : password.runes.length < shortestBackupPassword
        ? 'The password needs at least $shortestBackupPassword characters.'
        : password != _again.text
        ? 'The two passwords aren’t the same.'
        : null;
    if (wrong != null) return setState(() => _trouble = wrong);
    FocusScope.of(context).unfocus();
    final route = ModalRoute.of(context)!, navigator = Navigator.of(context);
    setState(() {
      _isBusy = true;
      _trouble = null;
    });
    try {
      await widget.use(password);
      // A file that another app shared may have closed it meanwhile.
      if (route.isActive) navigator.removeRoute(route);
    } on LedgerTrouble catch (trouble) {
      logDetails(trouble);
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _trouble = trouble.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_isBusy,
    child: Sheet(
      title: widget.title,
      text: widget.text,
      trouble: _trouble,
      actions: _isBusy
          ? const []
          : [const CancelButton(), Button(widget.action, onPressed: () => unawaited(_use()))],
      children: _isBusy
          ? [
              Semantics(
                liveRegion: true,
                child: Row(
                  spacing: 14,
                  children: [
                    ExcludeSemantics(child: CircularProgressIndicator(color: context.tones.lead)),
                    Expanded(child: Text(widget.busy)),
                  ],
                ),
              ),
            ]
          : [
              Input(
                label: 'Password',
                controller: _password,
                autofocus: true,
                isSecret: !_isShown,
                corrects: false,
                onSubmitted: (_) => widget.isNew ? _second.requestFocus() : unawaited(_use()),
              ),
              if (widget.isNew) ...[
                const SizedBox(height: 10),
                Input(
                  label: 'The same password again',
                  controller: _again,
                  focusNode: _second,
                  isSecret: !_isShown,
                  corrects: false,
                  onSubmitted: (_) => unawaited(_use()),
                ),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: TextLink(
                  _isShown ? 'Hide password' : 'Show password',
                  onPressed: () => setState(() => _isShown = !_isShown),
                ),
              ),
            ],
    ),
  );
}
