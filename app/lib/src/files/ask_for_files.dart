import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import '../shell/window.dart';
import 'take_files.dart';

/// What the app shows before it has any files.
class AskForFiles extends StatelessWidget {
  const AskForFiles({super.key});

  @override
  Widget build(BuildContext context) => switch (App.of(context).switcher) {
    null => _build(context, ''),
    final switcher => ListenableBuilder(
      listenable: switcher,
      builder: (context, _) => _build(context, switcher.isMany ? switcher.current.name : ''),
    ),
  };

  /// [name] is the one of the ledger, if there are several.
  Widget _build(BuildContext context, String name) => BelowWindowButtons(
    child: EmptyState(
      isPlaceToDrop: true,
      picture: Image.asset(
        Theme.of(context).brightness == Brightness.dark
            ? 'assets/mascot-dark.png'
            : 'assets/mascot.png',
        height: 104,
        filterQuality: FilterQuality.medium,
      ),
      title: name.isEmpty ? 'Drop your statements here' : 'Drop $name’s statements here',
      text: 'A whole folder is fine, in any order. CSV, Excel, PDF, a ZIP of those, or a Beancount file.',
      action: Column(
        spacing: 14,
        children: [
          Button(
            DesktopWindow.choosesBoth ? 'Choose files or folders' : 'Choose files',
            autofocus: true,
            onPressed: () => unawaited(chooseFiles(App.of(context))),
          ),
          if (!DesktopWindow.choosesBoth)
            Button(
              'Choose folders',
              isQuiet: true,
              onPressed: () => unawaited(chooseFolders(App.of(context))),
            ),
          if (App.of(context).sharing case final sharing?)
            TextLink(
              'Get your ledger from your phone',
              sign: Glyph.forward,
              onPressed: () => unawaited(sharing.getLedger()),
            ),
          if (App.of(context).sharing case final sharing?)
            ListenableBuilder(
              listenable: sharing,
              // Devices isn't in the sidebar yet, and that is where the phone sends people.
              builder: (context, _) => sharing.devices?.isEmpty ?? false
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: Text(
                        'Want it on your phone too? Add something here first, then pair the phone '
                        'in Devices.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.tones.ink2),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
        ],
      ),
      note: 'Everything is read on this ${ThisDevice.name}. Nothing is uploaded.',
    ),
  );
}
