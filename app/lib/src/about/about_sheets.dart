import 'package:material_ui/material_ui.dart';

import '../parts/sheet.dart';
import 'help_text.dart';
import 'licences.dart';
import 'privacy.dart';

/// What the menus of a computer show about the app itself. A phone has `AboutPage` for it.

Future<void> showPrivacy(NavigatorState navigator) =>
    _show(navigator, 'Privacy', (_) => const PrivacyText());

Future<void> showLicences(NavigatorState navigator) => _show(
  navigator,
  'Licences',
  (_) => LicenceList(
    onOpen: (licences) => _show(navigator, licences.name, (_) => LicenceText(licences)),
  ),
);

Future<void> showHelp(NavigatorState navigator) => showSheet<void>(
  navigator,
  (_) => const Sheet(title: 'Help', actions: [_close], children: [HelpText()]),
);

const _close = CancelButton(label: 'Close', autofocus: true);

/// Something long, which scrolls by itself so that the button stays in sight.
Future<void> _show(NavigatorState navigator, String title, WidgetBuilder builder) =>
    showSheet<void>(
      navigator,
      (context) => Sheet(
        title: title,
        width: 640,
        actions: const [_close],
        children: [
          SizedBox(
            height: (MediaQuery.sizeOf(context).height - 230).clamp(160, 560),
            child: builder(context),
          ),
        ],
      ),
    );
