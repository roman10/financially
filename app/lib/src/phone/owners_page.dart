import 'package:flutter/widgets.dart';

import '../accounts/owners_list.dart';
import 'phone_page.dart';

/// Where a person says whose each account is.
class OwnersPage extends StatelessWidget {
  const OwnersPage({super.key});

  @override
  Widget build(BuildContext context) => PhonePage(
    title: 'Whose accounts',
    child: OwnersList(padding: EdgeInsets.fromLTRB(phoneEdge, 10, phoneEdge, pageEnd(context))),
  );
}
