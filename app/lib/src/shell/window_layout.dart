import 'dart:async';

import 'package:flutter/foundation.dart';

import '../theme/sizes.dart';

/// How the person arranged the window. It is about this Mac and not about money, so it isn't in the
/// ledger, which goes to other devices and has a history.
class WindowLayout extends ChangeNotifier {
  /// Without [keep], it is forgotten when the app closes.
  WindowLayout({Map<Object?, Object?> kept = const {}, this.keep})
    : _detailWidth = _widthIn(kept, _detailWidthKey, Sizes.leastDetail, Sizes.mostDetail),
      _sidebarWidth = _widthIn(kept, _sidebarWidthKey, Sizes.leastSidebar, Sizes.mostSidebar),
      _isSidebarHidden = kept[_isSidebarHiddenKey] == true;

  /// As it was [kept] the last time. If that can't be read, everything is as if nothing was chosen,
  /// because that is no reason to keep somebody from their ledger, or to make them wait.
  static Future<WindowLayout> load(
    Future<Map<Object?, Object?>?> Function() kept, {
    required Future<void> Function(Map<String, Object>) keep,
  }) async {
    Map<Object?, Object?>? found;
    try {
      found = await kept().timeout(const Duration(seconds: 1));
    } catch (_) {}
    return WindowLayout(kept: found ?? const {}, keep: keep);
  }

  final Future<void> Function(Map<String, Object>)? keep;

  static const _detailWidthKey = 'detailWidth';
  static const _sidebarWidthKey = 'sidebarWidth', _isSidebarHiddenKey = 'isSidebarHidden';

  /// How wide the person made the panel at the right, on every screen that has one. Null if it is as
  /// wide as suits the window. A narrow window can have less room than this.
  double? get detailWidth => _detailWidth;
  double? _detailWidth;
  set detailWidth(double? width) {
    if (width == _detailWidth) return;
    _detailWidth = width;
    _onChange();
  }

  /// How wide the person made the sidebar. Null if it is as wide as usual. It is kept while the sidebar
  /// is hidden, and a narrow window can have less room than this.
  double? get sidebarWidth => _sidebarWidth;
  double? _sidebarWidth;
  set sidebarWidth(double? width) {
    final chosen = width == Sizes.sidebar ? null : width;
    if (chosen == _sidebarWidth) return;
    _sidebarWidth = chosen;
    _onChange();
  }

  bool get hasWidths => _detailWidth != null || _sidebarWidth != null;

  /// Makes both as wide as they are without a choice.
  void resetWidths() {
    if (!hasWidths) return;
    _detailWidth = _sidebarWidth = null;
    _onChange();
  }

  static double? _widthIn(Map<Object?, Object?> kept, String key, double least, double most) =>
      switch (kept[key]) {
        final num width when width >= least && width <= most => width.toDouble(),
        _ => null,
      };

  bool get isSidebarHidden => _isSidebarHidden;
  bool _isSidebarHidden;
  set isSidebarHidden(bool isHidden) {
    if (isHidden == _isSidebarHidden) return;
    _isSidebarHidden = isHidden;
    _onChange();
  }

  void _onChange() {
    notifyListeners();
    // If it can't be kept, it is still right until the app closes.
    keep?.call({
      _detailWidthKey: ?_detailWidth,
      _sidebarWidthKey: ?_sidebarWidth,
      if (_isSidebarHidden) _isSidebarHiddenKey: true,
    }).ignore();
  }
}
