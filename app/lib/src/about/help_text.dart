import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'contact.dart';
import 'copy_address.dart';

/// Where to ask for help, and what not to write there.
class HelpText extends StatelessWidget {
  const HelpText({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Questions and problems go to GitHub. Anybody can read what you write there, so leave out '
        'names, account numbers and bank files.',
        style: TextStyle(color: context.tones.ink2),
      ),
      const SizedBox(height: 10),
      const CopyAddress(contactAddress),
    ],
  );
}
