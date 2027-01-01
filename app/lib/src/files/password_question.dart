import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The password that a person types for files that are locked, and whether it was wrong.
class PasswordTyped extends ChangeNotifier {
  PasswordTyped() {
    text.addListener(_onTyped);
  }
  final text = TextEditingController();
  String _tried = '';
  bool _isTrying = false, _isDisposed = false;

  /// Whether what is there now was tried and opens nothing.
  bool get isWrong => _tried.isNotEmpty && _tried == text.text;
  bool get canTry => text.text.isNotEmpty && !_isTrying && !isWrong;

  void _onTyped() => notifyListeners();

  /// Tries it with [open], which gives false if it was wrong.
  Future<void> tryWith(Future<bool> Function(String password) open) async {
    if (!canTry) return;
    final password = text.text;
    _isTrying = true;
    notifyListeners();
    final isRight = await open(password);
    if (_isDisposed) return;
    _isTrying = false;
    _tried = isRight ? '' : password;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    text.dispose();
    super.dispose();
  }
}

/// Where the password is typed, with what is wrong about it.
class PasswordField extends StatefulWidget {
  const PasswordField(this.typed, {required this.onSubmitted, this.autofocus = false, super.key});
  final PasswordTyped typed;
  final VoidCallback onSubmitted;
  final bool autofocus;

  /// Why it is asked, and what becomes of it.
  static const about =
      'Your bank says what it is, often where you download the file. Pursefolk keeps it in your '
      'encrypted ledger, and opens the next files by itself.';

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  final _focus = FocusNode();
  bool _isShown = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.typed,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Input(
          label: 'Password',
          controller: widget.typed.text,
          focusNode: _focus,
          autofocus: widget.autofocus,
          isSecret: !_isShown,
          corrects: false,
          onSubmitted: (_) {
            widget.onSubmitted();
            // It is easier to put right than to type again.
            _focus.requestFocus();
          },
        ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  widget.typed.isWrong ? 'That password doesn’t open it.' : '',
                  style: TextStyle(color: context.tones.gap),
                ),
              ),
            ),
            TextLink(
              _isShown ? 'Hide password' : 'Show password',
              onPressed: () => setState(() => _isShown = !_isShown),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Asks for the password of files, on the page about an import on the Mac.
class PasswordQuestion extends StatefulWidget {
  const PasswordQuestion(this.files, {this.hasTitle = true, super.key});
  final List<LockedFile> files;

  /// False if the page is only about this and has it as its own title.
  final bool hasTitle;

  @override
  State<PasswordQuestion> createState() => _PasswordQuestionState();
}

class _PasswordQuestionState extends State<PasswordQuestion> {
  final _typed = PasswordTyped();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _open() {
    final imports = App.of(context).imports;
    unawaited(_typed.tryWith((password) => imports.unlock(widget.files, password)));
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 640),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.hasTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              header: true,
              child: Text(needPassword(widget.files.length), style: Type.heading),
            ),
          ),
        Text(
          listedUpTo(3, [for (final file in widget.files) file.name]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Type.name,
        ),
        Text(PasswordField.about, style: TextStyle(color: context.tones.ink2)),
        const SizedBox(height: 10),
        SizedBox(
          width: 320,
          child: PasswordField(_typed, onSubmitted: _open, autofocus: !widget.hasTitle),
        ),
        const SizedBox(height: 10),
        ListenableBuilder(
          listenable: _typed,
          builder: (context, _) => Button('Open', onPressed: _typed.canTry ? _open : null),
        ),
      ],
    ),
  );
}
