import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../theme/sizes.dart';
import 'panel.dart';
import 'panel_divider.dart';

/// A list, and all about what is chosen in it at the right. The person can drag the line between them,
/// which counts for every screen that has one.
///
/// The width is in here, below [list] and [detail], so that a drag lays them out again without building
/// them or asking the ledger again.
class ResizableSplit extends StatefulWidget {
  const ResizableSplit({required this.list, required this.detail, super.key});
  final Widget list, detail;

  @override
  State<ResizableSplit> createState() => _ResizableSplitState();
}

class _ResizableSplitState extends State<ResizableSplit> {
  late final _layout = App.of(context).layout!;

  /// What the pointer asks for while it drags the line, which can be more or less than there can be.
  double? _dragged;

  /// The width without a choice, and the most that this window has room for.
  double _automatic = 0, _most = 0;

  double _fit(double width) => width.clamp(Sizes.leastDetail, _most);
  double get _settled => _fit(_layout.detailWidth ?? _automatic);

  void _onDropped(double width) {
    setState(() => _dragged = null);
    _choose(width);
  }

  void _choose(double width) {
    // Pushing against the end of a narrow window is no choice.
    if (_fit(width) != _settled) _layout.detailWidth = _fit(width);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _layout,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        _automatic = box.maxWidth < 1000 ? 320 : 372;
        _most = (box.maxWidth - 1 - Sizes.leastBesideDetail).floorToDouble().clamp(
          Sizes.leastDetail,
          Sizes.mostDetail,
        );
        final width = switch (_dragged) {
          final dragged? => _fit(dragged),
          null => _settled,
        };
        // The line is as high as both, so by its place it would come before everything for Tab.
        return FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: InTabOrder(1, child: widget.list)),
                  const Rule.upright(),
                  SizedBox(
                    width: width,
                    child: InTabOrder(3, child: widget.detail),
                  ),
                ],
              ),
              Positioned(
                right: width + 1 - PanelDivider.afterLine,
                top: 0,
                bottom: 0,
                width: PanelDivider.width,
                child: InTabOrder(
                  2,
                  child: PanelDivider(
                    panel: 'right panel',
                    isAtRight: true,
                    panelWidth: width,
                    least: Sizes.leastDetail,
                    most: _most,
                    onDragged: (width) => setState(() => _dragged = width),
                    onDropped: _onDropped,
                    onMoved: _choose,
                    onReset: () => _layout.detailWidth = null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
