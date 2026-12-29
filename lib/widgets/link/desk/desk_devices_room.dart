import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';

/// The room the picture of the devices has, and what stands where in it.
@immutable
class DeskDevicesRoom {
  const DeskDevicesRoom._(
    this.size,
    this.scale,
    this.tight,
    this.bare,
    this.textScale,
  );

  /// [upright] is the picture over the options instead of beside them.
  factory DeskDevicesRoom(
    Size size, {
    required bool upright,
    double textScale = 1,
  }) {
    final bare = size.height < 300;
    final labels = 110 * textScale;
    final scale = bare
        ? [
            size.width / 376,
            (size.height - names * textScale - 16) / 200,
            1.25,
          ].reduce(math.min)
        : upright
        ? math.min(
            1.0,
            math.min(size.width / 376, (size.height - labels) / 222),
          )
        : [
            size.width / 376,
            size.height / 391,
            (size.height - labels) / 222,
            1.25,
          ].reduce(math.min);
    return DeskDevicesRoom._(
      size,
      math.max(.3, scale),
      upright || bare,
      bare,
      textScale,
    );
  }

  /// The height of a device's name and state.
  static const names = 52.0;

  final Size size;
  final double scale;
  final double textScale;

  /// The other phones stand in a column at the edge: there is no room for
  /// them over the pair.
  final bool tight;

  /// Room for the pair and its names only. What stands under them elsewhere
  /// is said or done by the options too.
  final bool bare;

  /// The scale of the pair while [column] of the way beside such a column.
  double pairScale(double column) =>
      mix(scale, math.min(scale * .9, (size.width - 48) / 376), column);
  double pairX(double column) => size.width / 2 - 20 * column;

  double get _labels => 100 * textScale;

  double pairY(double alone, double scale) => bare
      ? (size.height - names * textScale) / 2
      : mix(
          math.min(size.height * .385, size.height - _labels - 124 * scale),
          size.height * .455,
          alone,
        );

  double get buttonBottom => tight ? 20 : 24 * math.min(1, scale);

  /// The middle of the [index]th phone that waits, and its radius.
  (Offset, double) waiting(int index) {
    if (!tight) return (Offset(size.width - 38 - index * 48, 38), 17);
    final rows = math.max(1, (size.height - 26) ~/ 42);
    return (
      Offset(size.width - 28 - index ~/ rows * 40, 34 + index % rows * 42),
      15,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeskDevicesRoom &&
      other.size == size &&
      other.scale == scale &&
      other.tight == tight &&
      other.textScale == textScale;

  @override
  int get hashCode => Object.hash(size, scale, tight, textScale);
}
