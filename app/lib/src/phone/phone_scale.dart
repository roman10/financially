import 'package:flutter/widgets.dart';

/// Makes all text a little larger, because the app's sizes are those of a Mac, and a phone's are
/// larger. It comes on top of the size that the person chose for the phone.
class PhoneScale extends StatelessWidget {
  const PhoneScale({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: _Larger(MediaQuery.textScalerOf(context))),
    child: child,
  );
}

class _Larger extends TextScaler {
  const _Larger(this._chosen);
  final TextScaler _chosen;

  static const _by = 1.2;

  @override
  double scale(double fontSize) => _chosen.scale(fontSize * _by);

  // Flutter still asks for it in a few places.
  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => _chosen.textScaleFactor * _by;

  @override
  bool operator ==(Object other) => other is _Larger && other._chosen == _chosen;
  @override
  int get hashCode => _chosen.hashCode;
}
