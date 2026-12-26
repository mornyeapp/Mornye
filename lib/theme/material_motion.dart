import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// How much decorative motion refreshed Material surfaces can afford.
/// The order matters. Input, playback and the final layout are independent
/// of this budget.
enum MaterialMotionTier {
  low,
  mid,
  high,
  flagship;

  bool atLeast(MaterialMotionTier minimum) => index >= minimum.index;

  /// Cap both area and longest side of a temporary transition image. A
  /// panoramic window can fit the area budget and still exceed a texture.
  /// The caller decides whether to take a snapshot at all.
  double snapshotRatio(Size size, double devicePixelRatio) {
    final dpr = devicePixelRatio.isFinite && devicePixelRatio > 0
        ? math.min(3.0, devicePixelRatio)
        : 1.0;
    if (size.isEmpty || !size.isFinite) return dpr;
    final pixels = switch (this) {
      low => 1280 * 720,
      mid => 1600 * 900,
      high => 2400 * 1080,
      flagship => 3840 * 2160,
    };
    final side = this == flagship ? 8192 : 4096;
    return math.min(
      math.min(dpr, side / size.longestSide),
      math.sqrt(pixels / (size.width * size.height)),
    );
  }

  /// Initial ceilings, not model lists. Use physical memory in MiB (the OS
  /// reports less than the advertised capacity), never current free memory
  /// or the display's refresh rate. A fast panel also needs faster frames.
  static MaterialMotionTier android({
    required bool lowEnd,
    required int ramMiB,
    required int processors,
    required int sdk,
  }) {
    if (lowEnd || ramMiB > 0 && ramMiB <= 3072 || processors <= 4) {
      return low;
    }
    if (ramMiB < 6000 || processors < 6 || sdk < 29) return mid;
    if (ramMiB >= 10000 && processors >= 8 && sdk >= 33) return flagship;
    return high;
  }

  static MaterialMotionTier ios({
    required int ramMiB,
    required int processors,
  }) {
    if (ramMiB <= 0) return mid;
    if (ramMiB <= 3072 || processors <= 4) return low;
    if (ramMiB < 5000 || processors < 6) return mid;
    return ramMiB >= 7500 ? flagship : high;
  }

  static MaterialMotionTier desktop(int processors) => switch (processors) {
    <= 2 => low,
    <= 4 => mid,
    <= 6 => high,
    _ => flagship,
  };
}

/// Shared above the navigators so a sheet and the page behind it agree.
/// Isolated previews that have no device profile keep the full design.
class MaterialMotionScope extends InheritedWidget {
  const MaterialMotionScope({
    super.key,
    required this.tier,
    required super.child,
  });

  final MaterialMotionTier tier;

  /// Only the device budget. Use [allows] for an optional animation.
  static MaterialMotionTier of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MaterialMotionScope>()?.tier ??
      MaterialMotionTier.flagship;

  /// iOS can request reduced motion without setting disableAnimations.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ||
      MediaQuery.maybeReduceMotionOf(context) == true;

  /// Running clocks must also follow TickerMode and surface visibility.
  static bool allows(BuildContext context, MaterialMotionTier minimum) =>
      of(context).atLeast(minimum) && !reduced(context);

  @override
  bool updateShouldNotify(MaterialMotionScope oldWidget) =>
      tier != oldWidget.tier;
}
