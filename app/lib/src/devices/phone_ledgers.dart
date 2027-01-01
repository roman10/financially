import 'package:material_ui/material_ui.dart';

import '../ledger/ledger_mark.dart';
import '../ledger/ledgers.dart';
import '../parts/sheet.dart';
import '../parts/switch_mark.dart';
import '../screen.dart';

/// Asks which ledgers a phone gets. Null if the person changed their mind.
Future<Set<String>?> askPhoneLedgers(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  required Set<String> given,
}) {
  final switcher = App.of(context).switcher!;
  return switcher.whileSheet(
    showSheet<Set<String>>(
      Navigator.of(context),
      (_) => _PhoneLedgers(
        ledgers: switcher.ledgers,
        title: title,
        text: text,
        action: action,
        given: given,
      ),
    ),
  );
}

class _PhoneLedgers extends StatefulWidget {
  const _PhoneLedgers({
    required this.ledgers,
    required this.title,
    required this.text,
    required this.action,
    required this.given,
  });
  final List<NamedLedger> ledgers;
  final String title, text, action;
  final Set<String> given;

  @override
  State<_PhoneLedgers> createState() => _PhoneLedgersState();
}

class _PhoneLedgersState extends State<_PhoneLedgers> {
  late final _given = {
    for (final ledger in widget.ledgers)
      if (widget.given.contains(ledger.id)) ledger.id,
  };

  @override
  Widget build(BuildContext context) => Sheet(
    title: widget.title,
    text: widget.text,
    actions: [
      const CancelButton(),
      Button(
        widget.action,
        autofocus: true,
        onPressed: _given.isEmpty ? null : () => Navigator.of(context).pop(_given),
      ),
    ],
    children: [
      for (final (i, ledger) in widget.ledgers.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
          child: Tick(
            ledger.title,
            leading: LedgerMark(ledger, size: 26),
            isOn: _given.contains(ledger.id),
            onPressed: () => setState(() {
              if (!_given.remove(ledger.id)) _given.add(ledger.id);
            }),
          ),
        ),
    ],
  );
}

/// Something that can be chosen beside others, such as a ledger for a phone.
class Tick extends StatelessWidget {
  const Tick(
    this.title, {
    required this.leading,
    required this.isOn,
    required this.onPressed,
    super.key,
  });
  final String title;
  final Widget leading;
  final bool isOn;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Pressable(
      onPressed: onPressed,
      isSelected: isOn,
      label: title,
      radius: Sizes.buttonRadius,
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: state.isHovered ? tones.sunk : null,
          border: Border.all(color: isOn ? tones.lead : tones.line2),
          borderRadius: BorderRadius.circular(Sizes.buttonRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(
            spacing: 11,
            children: [
              leading,
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.strong,
                ),
              ),
              TickMark(isOn: isOn),
            ],
          ),
        ),
      ),
    );
  }
}
