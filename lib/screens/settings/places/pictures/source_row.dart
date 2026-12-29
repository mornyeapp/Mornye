import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';

/// The first few of the person's sources in their order, each a shape with
/// its first letter. The one asked first is the largest.
class SourceRow {
  SourceRow(this.kit, this.id);

  final PictureCanvas kit;
  final String id;

  static const _most = 3;
  static const _shapes = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.flower,
    SoftShape.puff,
    SoftShape.cookie4,
  ];
  static const _sizes = [1.0, .74, .58];

  static int shown(List<PictureSource> sources) =>
      math.min(_most, sources.length);

  /// Where the shape at [index] of [count] stands, as a share of the width.
  static double placeOf(int index, int count) => switch (count) {
    1 => .5,
    2 => index == 0 ? .34 : .7,
    _ => const [.25, .56, .8][index],
  };

  static double sizeOf(int index) => _sizes[index];

  void paint(
    List<PictureSource> sources,
    Rect room,
    double y,
    double radius, {
    double Function(int index)? bump,
  }) {
    final scheme = kit.scheme;
    final count = shown(sources);
    for (var i = 0; i < count; i++) {
      final source = sources[i];
      final x =
          room.left +
          room.width *
              kit.spring(
                (id, 'x', source.id),
                placeOf(i, count),
                stiffness: 150,
                damping: .72,
              );
      final size =
          radius *
          kit.spring(
            (id, 'size', source.id),
            _sizes[i],
            stiffness: 150,
            damping: .72,
          );
      final first = clamped(kit.flag((id, 'first', source.id), i == 0));
      kit
        ..shape(
          _shapeOf(sources, source),
          x,
          y,
          size * (1 + (bump?.call(i) ?? 0) * .12),
          Color.lerp(scheme.surface, scheme.primary, first)!,
          kit.now * .12 * (i.isOdd ? -1 : 1),
        )
        ..text(
          source.letter,
          x,
          y + size * .3,
          size * .86,
          740,
          Color.lerp(scheme.onSurface, scheme.onPrimary, first)!,
          centered: true,
        );
    }
  }

  /// A source keeps its shape when the order changes.
  SoftShape _shapeOf(List<PictureSource> sources, PictureSource source) {
    var place = 0;
    for (final other in sources) {
      if (other.id.compareTo(source.id) < 0) place++;
    }
    return _shapes[place % _shapes.length];
  }
}
