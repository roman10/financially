import 'package:material_ui/material_ui.dart';

import '../theme/tones.dart';
import 'buttons.dart';

/// A few fields that open in a screen, under what they ask. Escape closes them.
class SmallForm extends StatelessWidget {
  const SmallForm({
    required this.asks,
    required this.children,
    required this.onDone,
    required this.onCancel,
    this.done = 'Save',
    super.key,
  });
  final String asks;
  final List<Widget> children;

  /// What the button says that does it.
  final String done;

  /// Null while it can't be done.
  final VoidCallback? onDone;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => onCancel())},
    child: Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(asks, style: TextStyle(color: context.tones.ink2)),
          ...children,
          Row(
            spacing: 8,
            children: [
              Button(done, onPressed: onDone),
              Button('Cancel', isQuiet: true, onPressed: onCancel),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Fields of a [SmallForm] beside each other, or under each other where they would be too narrow for
/// what people type: on a small phone with large text.
class FieldRow extends StatelessWidget {
  const FieldRow(this.fields, {super.key});
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final each = constraints.maxWidth / fields.length;
      return each < MediaQuery.textScalerOf(context).scale(_least)
          ? Column(spacing: 8, children: fields)
          : Row(spacing: 8, children: [for (final field in fields) Expanded(child: field)]);
    },
  );

  /// Fits `30 Nov 2030` and `1,234,567.00`.
  static const double _least = 120;
}
