import 'dart:math' as math;

import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_ui/material_ui.dart';

/// The colours of one sleeve, all from the hue of its cover.
@immutable
class SleeveTone {
  const SleeveTone({
    required this.fill,
    required this.ink,
    required this.quiet,
    required this.strong,
    required this.onStrong,
  });

  /// The tone of a cover whose colour is [source], or the page's own neutral
  /// one until that is known. Every [second] sleeve is a step lighter, so two
  /// covers of one colour stay apart.
  factory SleeveTone.of(
    ColorScheme scheme,
    Color? source, {
    bool second = false,
  }) {
    if (source == null) {
      return SleeveTone(
        fill: second ? scheme.surfaceContainerHighest : scheme.surfaceContainer,
        ink: scheme.onSurface,
        quiet: scheme.surfaceContainerLowest,
        strong: scheme.primary,
        onStrong: scheme.onPrimary,
      );
    }
    final hct = Hct.fromInt(source.toARGB32());
    // A gray cover stays gray; the average of any other is duller than the
    // cover looks.
    final vivid = hct.chroma < 6 ? hct.chroma : math.max(26, hct.chroma * 1.5);
    Color tone(double tone, double chroma) => Color(
      Hct.from(hct.hue, math.min(vivid.toDouble(), chroma), tone).toInt(),
    );
    return scheme.brightness == Brightness.dark
        ? SleeveTone(
            fill: tone(second ? 37 : 33, 42),
            ink: tone(96, 8),
            quiet: tone(17, 26),
            strong: tone(87, 30),
            onStrong: tone(17, 34),
          )
        : SleeveTone(
            fill: tone(second ? 86 : 81, 36),
            ink: tone(13, 24),
            quiet: tone(95, 14),
            strong: tone(35, 48),
            onStrong: tone(99, 4),
          );
  }

  /// The sleeve.
  final Color fill;

  /// Words on [fill] and on [quiet].
  final Color ink;

  /// A button at rest.
  final Color quiet;

  /// The one button that matters, and the words on it.
  final Color strong;
  final Color onStrong;

  static SleeveTone lerp(SleeveTone a, SleeveTone b, double t) => SleeveTone(
    fill: Color.lerp(a.fill, b.fill, t)!,
    ink: Color.lerp(a.ink, b.ink, t)!,
    quiet: Color.lerp(a.quiet, b.quiet, t)!,
    strong: Color.lerp(a.strong, b.strong, t)!,
    onStrong: Color.lerp(a.onStrong, b.onStrong, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is SleeveTone &&
      fill == other.fill &&
      ink == other.ink &&
      quiet == other.quiet &&
      strong == other.strong &&
      onStrong == other.onStrong;

  @override
  int get hashCode => Object.hash(fill, ink, quiet, strong, onStrong);
}

class SleeveToneTween extends Tween<SleeveTone> {
  SleeveToneTween({super.begin, super.end});

  @override
  SleeveTone lerp(double t) => SleeveTone.lerp(begin!, end!, t);
}
