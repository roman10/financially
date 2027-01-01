import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../about/help_text.dart';
import '../about/licences.dart';
import '../about/privacy.dart';
import '../screen.dart';
import 'phone_page.dart';
import 'phone_scale.dart';

/// Opens [page] over everything, also before there is a ledger. It needs no [App].
void _open(BuildContext context, Widget page) => unawaited(
  Navigator.of(context, rootNavigator: true).push(
    // It is above the frame, so it needs the size of the phone's text itself.
    MaterialPageRoute<void>(builder: (_) => PhoneScale(child: page)),
  ),
);

EdgeInsets _around(BuildContext context, [double beside = phoneEdge]) =>
    EdgeInsets.fromLTRB(beside, 10, beside, MediaQuery.paddingOf(context).bottom + 28);

void openAbout(BuildContext context) => _open(context, const AboutPage());

void openPrivacy(BuildContext context) => _open(
  context,
  Builder(
    builder: (context) => PhonePage(
      title: 'Privacy',
      hasFade: false,
      child: PrivacyText(padding: _around(context)),
    ),
  ),
);

void _openLicences(BuildContext context) => _open(
  context,
  Builder(
    builder: (context) => PhonePage(
      title: 'Licences',
      hasFade: false,
      child: LicenceList(
        padding: _around(context, 10),
        onOpen: (licences) => _open(
          context,
          Builder(
            builder: (context) => PhonePage(
              title: licences.name,
              hasFade: false,
              child: LicenceText(licences, padding: _around(context)),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Where to get help, the privacy policy and the licences.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => PhonePage(
    title: 'About Pursefolk',
    hasFade: false,
    child: ListView(
      primary: false,
      padding: _around(context),
      children: [
        const HelpText(),
        const SizedBox(height: 18),
        for (final (label, open) in [('Privacy', openPrivacy), ('Licences', _openLicences)])
          Align(
            alignment: Alignment.centerLeft,
            child: TextLink(
              label,
              sign: Glyph.forward,
              isAlone: true,
              onPressed: () => open(context),
            ),
          ),
      ],
    ),
  );
}
