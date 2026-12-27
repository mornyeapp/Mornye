import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/cached_cover_image.dart' show coverImageProvider;
import 'package:mornye/widgets/player_artwork.dart';

/// Repaints without a rebuild.
class PaintFrame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// The outlines of the artists on the listening statistics: every artist
/// keeps one of its own while the page is open.
class ArtistOutlines {
  static const _all = [
    SoftShape.cookie9,
    SoftShape.sun,
    SoftShape.flower,
    SoftShape.cookie6,
    SoftShape.burst,
    SoftShape.puff,
    SoftShape.cookie4,
    SoftShape.clover,
    SoftShape.hexagon,
    SoftShape.cookie7,
    SoftShape.circle,
    SoftShape.cookie12,
  ];

  final _given = <String, SoftShape>{};

  SoftShape of(String artist) =>
      _given[artist] ??= _all[_given.length % _all.length];
}

/// The cover of the song heard longest, riding on the chosen bars. Its place
/// and lean come from [placed], which moves the painted cover without
/// painting it again; its [outline] is drawn anew only while it morphs.
class RidingCover extends StatelessWidget {
  const RidingCover({
    super.key,
    required this.artwork,
    required this.radius,
    required this.surface,
    required this.outline,
    required this.outlineFrame,
    required this.riding,
    required this.placed,
  });

  static const double _ring = 3.5;

  /// The side of the box a cover of [radius] is drawn in, its middle at
  /// the cover's.
  static double boxOf(double radius) => (radius + _ring) * 2 + 8;

  static int _cacheWidth(BuildContext context, double radius) =>
      (radius * 2.2 * MediaQuery.devicePixelRatioOf(context)).ceil();

  /// Readies [covers] at the size they ride in, so none comes on empty.
  static void warm(
    BuildContext context,
    Iterable<String?> covers,
    double radius,
  ) {
    final cacheWidth = _cacheWidth(context, radius);
    for (final cover in covers.toSet()) {
      final image = coverImageProvider(cover, cacheWidth: cacheWidth);
      if (image == null) continue;
      unawaited(precacheImage(image, context, onError: (_, _) {}));
    }
  }

  final String? artwork;
  final double radius;

  /// The page's colour, as a ring around the cover.
  final Color surface;
  final SoftOutline outline;
  final Listenable outlineFrame;

  /// False while there is nothing to paint.
  final ValueListenable<bool> riding;
  final FlowDelegate placed;

  @override
  Widget build(BuildContext context) {
    final cacheWidth = _cacheWidth(context, radius);
    final cover = ClipPath(
      clipper: _OutlineClipper(outline, outlineFrame, radius),
      child: SizedBox.square(
        dimension: boxOf(radius),
        child: RepaintBoundary(
          child: PlayerArtwork(
            artUri: artwork,
            colorScheme: Theme.of(context).colorScheme,
            cacheWidth: cacheWidth,
            iconSize: 20,
            crossfade: AppMotion.effectsFast(
              context,
              const AppMotionSpec(Duration.zero, Curves.linear),
            ),
          ),
        ),
      ),
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: ValueListenableBuilder(
            valueListenable: riding,
            builder: (context, riding, child) =>
                riding ? child! : const SizedBox.shrink(),
            child: Flow(
              clipBehavior: Clip.none,
              delegate: placed,
              children: [
                CustomPaint(
                  painter: _RingPainter(outline, outlineFrame, surface, radius),
                  child: Center(child: cover),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OutlineClipper extends CustomClipper<Path> {
  _OutlineClipper(this.outline, Listenable frame, this.radius)
    : super(reclip: frame);

  final SoftOutline outline;
  final double radius;

  @override
  Path getClip(Size size) =>
      placePath(outline.path, size.width / 2, size.height / 2, radius);

  @override
  bool shouldReclip(_OutlineClipper old) =>
      old.outline != outline || old.radius != radius;
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.outline, Listenable frame, this.color, this.radius)
    : super(repaint: frame);

  final SoftOutline outline;
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(
      outline.path,
      size.width / 2,
      size.height / 2,
      radius + RidingCover._ring,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.outline != outline || old.radius != radius;
}
