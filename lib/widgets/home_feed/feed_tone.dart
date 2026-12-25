import 'dart:math' as math;

import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart'
    show CoverPalette, CoverSourceColorBuilder;

/// The colours a picture goes on in where it ends: its own, and words that
/// read on it.
@immutable
class FeedTone {
  const FeedTone({
    required this.fill,
    required this.ink,
    required this.button,
    required this.onButton,
  });

  /// Until the colour of a picture is known.
  factory FeedTone.neutral(ColorScheme scheme) => FeedTone(
    fill: scheme.surfaceContainerHighest,
    ink: scheme.onSurface,
    button: scheme.primary,
    onButton: scheme.onPrimary,
  );

  factory FeedTone.of(Color picture) =>
      _tones[picture.toARGB32()] ??= _derive(picture);

  static final _tones = _BoundedTones();
  static const _strongest = 52.0;

  static FeedTone _derive(Color picture) {
    final source = Hct.fromInt(picture.toARGB32());
    // A page of large areas at full strength would shout.
    final chroma = math.min(source.chroma, _strongest);
    final gray = source.chroma < 6;
    Color tone(double tone, double chroma) => Color(
      Hct.from(
        source.hue,
        gray ? math.min(source.chroma, chroma) : chroma,
        tone,
      ).toInt(),
    );
    // Neither light nor dark words read well on a middle tone.
    final light = source.tone >= 54;
    final fill = tone(
      light ? math.max(source.tone, 70) : math.min(source.tone, 40),
      chroma,
    );
    return light
        ? FeedTone(
            fill: fill,
            ink: tone(10, 16),
            button: tone(28, 40),
            onButton: tone(99, 4),
          )
        : FeedTone(
            fill: fill,
            ink: tone(98, 6),
            button: tone(88, 28),
            onButton: tone(16, 32),
          );
  }

  final Color fill;

  /// Words on [fill].
  final Color ink;
  final Color button;
  final Color onButton;

  /// Quieter words on [fill].
  Color get quiet => ink.withValues(alpha: 0.86);

  static FeedTone lerp(FeedTone a, FeedTone b, double t) => FeedTone(
    fill: Color.lerp(a.fill, b.fill, t)!,
    ink: Color.lerp(a.ink, b.ink, t)!,
    button: Color.lerp(a.button, b.button, t)!,
    onButton: Color.lerp(a.onButton, b.onButton, t)!,
  );

  @override
  bool operator ==(Object other) =>
      other is FeedTone &&
      fill == other.fill &&
      ink == other.ink &&
      button == other.button &&
      onButton == other.onButton;

  @override
  int get hashCode => Object.hash(fill, ink, button, onButton);
}

/// The last tones derived; each takes a few searches in HCT.
class _BoundedTones {
  static const _most = 256;
  final _byColor = <int, FeedTone>{};

  FeedTone? operator [](int color) => _byColor[color];

  void operator []=(int color, FeedTone tone) {
    if (_byColor.length >= _most) _byColor.remove(_byColor.keys.first);
    _byColor[color] = tone;
  }
}

class _FeedToneTween extends Tween<FeedTone> {
  _FeedToneTween({super.end});

  @override
  FeedTone lerp(double t) => FeedTone.lerp(begin!, end!, t);
}

/// The picture of [item] that the page shows whole.
String? feedCoverOf(ExploreItem item) {
  final cover = item.coverUrl;
  return cover == null || cover.isEmpty ? item.featuredCoverUrl : cover;
}

/// Builds with the tone of [item]: the colour its service gives, else the one
/// read from its cover.
class FeedToneBuilder extends StatelessWidget {
  const FeedToneBuilder({super.key, required this.item, required this.builder});

  final ExploreItem item;
  final Widget Function(BuildContext context, FeedTone tone) builder;

  @override
  Widget build(BuildContext context) {
    if (item.color case final color?) {
      return builder(context, FeedTone.of(Color(color)));
    }
    return CoverSourceColorBuilder(
      imageSource: feedCoverOf(item),
      builder: (context, color) {
        final tone = color == null
            ? FeedTone.neutral(Theme.of(context).colorScheme)
            : FeedTone.of(color);
        return TweenAnimationBuilder<FeedTone>(
          tween: _FeedToneTween(end: tone),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : MotionPace.duration(const Duration(milliseconds: 240)),
          builder: (context, tone, _) => builder(context, tone),
        );
      },
    );
  }
}

/// [color] fading out over a picture, with soft ends.
LinearGradient feedFade(
  Color color, {
  required AlignmentGeometry begin,
  required AlignmentGeometry end,
  double from = 0,
  double to = 1,
}) => LinearGradient(
  begin: begin,
  end: end,
  colors: [
    for (final alpha in const [0.0, 0.07, 0.26, 0.5, 0.74, 0.93, 1.0])
      color.withValues(alpha: alpha * color.a),
  ],
  stops: [for (var i = 0; i <= 6; i++) from + (to - from) * i / 6],
);

/// The tone of [item] as far as it is known now.
FeedTone feedToneNow(BuildContext context, ExploreItem item) {
  if (item.color case final color?) return FeedTone.of(Color(color));
  final cover = feedCoverOf(item);
  final color = cover == null ? null : CoverPalette.peekSourceColor(cover);
  return color == null
      ? FeedTone.neutral(Theme.of(context).colorScheme)
      : FeedTone.of(color);
}
