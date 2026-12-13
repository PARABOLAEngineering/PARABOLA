import 'package:flutter/widgets.dart';

/// The OS text scaler times the in-app text size, so a large phone font
/// stays large when the app adds its own setting.
class ScaledTextScaler extends TextScaler {
  final TextScaler base;
  final double factor;
  const ScaledTextScaler(this.base, this.factor);

  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is ScaledTextScaler && other.base == base && other.factor == factor;

  @override
  int get hashCode => Object.hash(base, factor);
}

/// Enlarges every element (icons, buttons, spacing, text) like the OS
/// "display size" setting: the app lays out for a screen [scale] times
/// smaller and is drawn [scale] times larger, so layouts reflow instead of
/// overflowing and touches still land where they're drawn.
class DisplayScale extends StatelessWidget {
  /// Narrowest logical width the app's layouts are built and tested for.
  static const double minLogicalWidth = 280;

  final double scale;
  final Widget child;
  const DisplayScale({super.key, required this.scale, required this.child});

  /// [requested], limited so the screen never gets narrower than
  /// [minLogicalWidth] (on a 360 dp phone that's about 129%).
  static double effectiveScale(double requested, double screenWidth) =>
      requested.clamp(1.0, (screenWidth / minLogicalWidth).clamp(1.0, double.infinity));

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final scale = effectiveScale(this.scale, mq.size.width);
    if ((scale - 1.0).abs() < 0.01) return child;
    final size = mq.size / scale;
    return MediaQuery(
      data: mq.copyWith(
        size: size,
        devicePixelRatio: mq.devicePixelRatio * scale,
        padding: mq.padding / scale,
        viewPadding: mq.viewPadding / scale,
        viewInsets: mq.viewInsets / scale,
        systemGestureInsets: mq.systemGestureInsets / scale,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox(width: size.width, height: size.height, child: child),
      ),
    );
  }
}
