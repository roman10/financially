import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../safety/allow.dart';
import '../screen.dart';
import '../shell/save_key.dart';
import 'report_pdf.dart';

enum _Format {
  excel('Excel workbook…', kind: 'Excel', ending: 'xlsx'),
  pdf('PDF to print or send…', kind: 'PDF', ending: 'pdf');

  const _Format(this.title, {required this.kind, required this.ending});
  final String title, kind, ending;
}

/// Saves the report on the screen as a file: the same months, person and year before.
class ReportExport extends StatefulWidget {
  const ReportExport(this.report, {required this.kind, required this.isCompared, super.key});
  final Report report;
  final ReportKind kind;
  final bool isCompared;

  @override
  State<ReportExport> createState() => _ReportExportState();
}

class _ReportExportState extends State<ReportExport> {
  final _menu = MenuController(), _button = FocusNode(debugLabel: 'Export');
  bool _isBusy = false;

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  Future<void> _save(_Format format) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final App(:ledger, :today, :toasts, :switcher) = App.of(context);
    final ReportExport(:kind, :isCompared) = widget;
    final Report(:span, :back, :whose) = widget.report;
    try {
      if (!await mayGiveAway(
        context,
        reason: 'save a report as a file',
        risk: 'Nothing encrypts the file, so whoever has it can read it.',
        action: 'Save the file',
        switcher: switcher,
      )) {
        return;
      }
      // Asked again, because that on the screen can have its amounts hidden.
      final report = await ledger.ask(
        ReportToSaveQuery(ReportQuery(span: span, back: back, whose: whose, today: today)),
      );
      if (report == null) return;
      final paper = ReportPaper(
        report,
        kind,
        ledger: switcher?.current.name ?? '',
        today: today,
        isCompared: isCompared,
      );
      final bytes = switch (format) {
        _Format.excel => paper.workbook,
        _Format.pdf => await pdfOf(paper),
      };
      final isSaved = await saveBytes(
        bytes,
        name: '${paper.fileName}.${format.ending}',
        what: 'The report',
        kind: format.kind,
      );
      if (isSaved) toasts.show('${paper.title} saved. The file isn’t encrypted');
    } on LedgerTrouble catch (trouble) {
      toasts.trouble(trouble);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Semantics(
      container: true,
      child: MenuAnchor(
        controller: _menu,
        childFocusNode: _button,
        alignmentOffset: const Offset(0, 4),
        style: menuStyle(tones),
        menuChildren: [
          for (final format in _Format.values)
            MenuItemButton(
              onPressed: () => unawaited(_save(format)),
              style: menuItemStyle(tones, width: 190),
              child: Text(format.title),
            ),
        ],
        builder: (context, menu, _) => Pressable(
          focusNode: _button,
          onPressed: _isBusy ? null : () => menu.isOpen ? menu.close() : menu.open(),
          label: 'Export this report',
          radius: Sizes.buttonRadius,
          builder: (context, state) => Opacity(
            opacity: state.isEnabled ? 1 : 0.38,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: state.isHovered || menu.isOpen ? tones.sunk : null,
                border: Border.all(color: tones.line2),
                borderRadius: BorderRadius.circular(Sizes.buttonRadius),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 9, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Text('Export', style: Type.label.copyWith(color: tones.ink)),
                    GlyphIcon(Glyph.down, size: 14, color: tones.ink3),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
