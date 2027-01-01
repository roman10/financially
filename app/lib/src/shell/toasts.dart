import 'package:flutter/foundation.dart';
import 'package:views/views.dart';

/// A short message at the bottom of the window.
class Toast {
  const Toast(this.text, {this.actions = const [], this.stays = false});
  final String text;

  /// What can be done about it.
  final List<(String label, VoidCallback act)> actions;

  /// Whether it waits until the person has seen it.
  final bool stays;
}

/// For whoever repairs the app. Never in a release, because it can have amounts and names in it.
void logDetails(LedgerTrouble trouble) {
  if (!kDebugMode) return;
  if (trouble.details case final details?) debugPrint(details);
}

/// Says one thing at a time. Changes to the ledger do it by themselves, see `LedgerModel.change`.
class Toasts extends ChangeNotifier {
  Toast? _shown;

  Toast? get shown => _shown;

  void show(String text, [List<(String, VoidCallback)> actions = const []]) =>
      _set(Toast(text, actions: actions));

  /// Something that didn't work.
  void trouble(LedgerTrouble trouble) {
    logDetails(trouble);
    _set(Toast(trouble.message, actions: [('OK', () {})], stays: true));
  }

  void dismiss() => _set(null);

  void _set(Toast? toast) {
    _shown = toast;
    notifyListeners();
  }
}
