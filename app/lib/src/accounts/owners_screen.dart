import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'owners_list.dart';

/// Where a person says whose each account is.
class OwnersScreen extends StatelessWidget {
  const OwnersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final places = App.of(context).places;
    return Column(
      children: [
        TopBar(
          'Whose accounts',
          hasEye: false,
          children: [
            Button(
              'Done',
              isQuiet: true,
              onPressed: () =>
                  places.canGoBack ? places.back() : places.replace(const AccountsPlace()),
            ),
          ],
        ),
        const Expanded(child: OwnersList(padding: EdgeInsets.fromLTRB(28, 22, 28, 80))),
      ],
    );
  }
}
