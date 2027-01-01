import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'use_picker.dart';

/// What the screen shows while no AI app is connected: what one can help with, and what it would see.
class UseStart extends StatefulWidget {
  const UseStart({required this.onContinue, this.autofocus = false, super.key});
  final ValueChanged<ChosenUses> onContinue;
  final bool autofocus;

  @override
  State<UseStart> createState() => _UseStartState();
}

class _UseStartState extends State<UseStart> {
  ChosenUses _chosen = noUses;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('What would you like help with?', style: Type.question),
              ),
              const SizedBox(height: 8),
              Text(
                'Connect an AI app that you use already, such as Claude Desktop. This is off, so no AI '
                'app gets anything now. Choose one or more, and it only gets what those need. You can '
                'add more later.',
                style: type(14, color: tones.ink2),
              ),
              const SizedBox(height: 18),
              UsePicker(
                _chosen,
                autofocus: widget.autofocus,
                onChanged: (chosen) => setState(() => _chosen = chosen),
              ),
              const SizedBox(height: 16),
              Text(
                'It runs on this ${ThisDevice.name}, but the company behind it usually sees each answer. '
                'With an app that runs models here, such as LM Studio or Jan, answers can stay on this '
                '${ThisDevice.name}. Everything an app asks for is written down here, and you can '
                'disconnect it at any time.',
                style: TextStyle(color: tones.ink2),
              ),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerLeft,
                child: Button(
                  'Continue',
                  onPressed: _chosen.uses.isEmpty ? null : () => widget.onContinue(_chosen),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
