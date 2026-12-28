import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';
import 'package:mornye/models/animation_choice.dart';

export 'package:mornye/models/animation_choice.dart';

/// How fast a phone's processor is, next to its memory: a slow one is also
/// sold with 8 or 12 GB, and a fast one with 6.
enum PhoneChip {
  slow,

  /// In between, or not readable: memory decides alone.
  ordinary,
  fast;

  /// From the top speed of each core in kHz, null where it cannot be read.
  /// [modern] is false when the cores predate ARMv8.2: those are slow even at
  /// 2.8 GHz.
  factory PhoneChip.of(List<int?> cores, {required bool? modern}) {
    if (modern == false) return slow;
    final known = cores.nonNulls.toList();
    final top = known.fold(0, math.max);
    if (top >= 2720000) return modern == true ? fast : ordinary;
    // An unread core may be the fastest one.
    if (known.isEmpty || known.length < cores.length) return ordinary;
    if (top < 2300000) return slow;
    // Two large cores beside six small ones reach 2.4 GHz on cheap phones.
    final pair =
        known.where((speed) => speed == top).length == 2 &&
        known.toSet().length == 2;
    return pair && top < 2450000 ? slow : ordinary;
  }
}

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
  /// [chip] limits a slow phone with much memory and lets a fast 6 GB one in.
  static MaterialMotionTier android({
    required bool lowEnd,
    required int ramMiB,
    required int processors,
    required int sdk,
    PhoneChip chip = PhoneChip.ordinary,
  }) {
    if (lowEnd || ramMiB > 0 && ramMiB <= 3072 || processors <= 4) {
      return low;
    }
    final enough = chip == PhoneChip.fast ? 5000 : 6000;
    if (chip == PhoneChip.slow ||
        ramMiB < enough ||
        processors < 6 ||
        sdk < 29) {
      return mid;
    }
    if (ramMiB >= 10000 && processors >= 8 && sdk >= 33) return flagship;
    return high;
  }

  static MaterialMotionTier ios({
    required int ramMiB,
    required int processors,
  }) {
    if (ramMiB <= 0) return mid;
    if (ramMiB <= 3072 || processors <= 4) return low;
    if (ramMiB < 3500 || processors < 6) return mid;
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
    this.choice = AnimationChoice.automatic,
    this.off = const {},
    required super.child,
  });

  /// What the device can afford.
  final MaterialMotionTier tier;
  final AnimationChoice choice;

  /// The areas without animations under [AnimationChoice.custom].
  final Set<MotionArea> off;

  static MaterialMotionScope? _maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MaterialMotionScope>();

  /// The budget of [area], by default the [MotionRegion] around [context].
  /// Use [allows] for an optional animation.
  static MaterialMotionTier of(BuildContext context, [MotionArea? area]) {
    final scope = _maybeOf(context);
    return switch (scope?.choice) {
      null || AnimationChoice.all => MaterialMotionTier.flagship,
      AnimationChoice.automatic => scope!.tier,
      AnimationChoice.custom =>
        scope!.off.contains(area ?? MotionRegion._of(context))
            ? MaterialMotionTier.low
            : MaterialMotionTier.flagship,
    };
  }

  /// The device's own budget, whatever the listener chose. It bounds memory,
  /// such as the size of a picture taken for a transition.
  static MaterialMotionTier deviceOf(BuildContext context) =>
      _maybeOf(context)?.tier ?? MaterialMotionTier.flagship;

  /// iOS can request reduced motion without setting disableAnimations.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ||
      MediaQuery.maybeReduceMotionOf(context) == true;

  /// Running clocks must also follow TickerMode and surface visibility.
  static bool allows(
    BuildContext context,
    MaterialMotionTier minimum, [
    MotionArea? area,
  ]) => of(context, area).atLeast(minimum) && !reduced(context);

  @override
  bool updateShouldNotify(MaterialMotionScope oldWidget) =>
      tier != oldWidget.tier ||
      choice != oldWidget.choice ||
      !setEquals(off, oldWidget.off);
}

/// Names the [area] of everything below, such as each control of the player.
class MotionRegion extends InheritedWidget {
  const MotionRegion({super.key, required this.area, required super.child});

  final MotionArea area;

  static MotionArea _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionRegion>()?.area ??
      MotionArea.details;

  @override
  bool updateShouldNotify(MotionRegion oldWidget) => area != oldWidget.area;
}
