import 'package:flutter/widgets.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/theme/app_motion.dart';

/// An artist's page that grows out of their round picture in a list. The page
/// draws the way itself from [ArtistFlight]: its picture travels, its ground
/// comes up behind it and its contents follow. Back, and a back swipe, run the
/// same way in reverse.
class MornyeArtistRoute<T> extends MornyeZoomPageRoute<T> {
  MornyeArtistRoute({required super.builder, required this.picture})
    : super(cardBounds: picture);

  /// The round picture's bounds in the page below, whose room this page
  /// fills; null once it is out of sight.
  final ValueGetter<Rect?> picture;

  /// How much smaller the page below gets while this one is open.
  static const double sink = 0.06;

  /// From 0 at the picture to 1 for the open page. [animation] says 1 for a
  /// pushed page's first frame, which is laid out unseen for its heroes.
  Animation<double> get progress => controller!.view;

  @override
  SpringDescription get spring => MornyeMotion.slowSpring;

  @override
  Duration get transitionDuration => MornyeMotion.slow.duration;

  /// Where the way back started. A page let go of mid-swipe goes on from the
  /// pose the finger left it in, which counts from the open page.
  double get _closedFrom => releasedAt != null ? 1 : poppedAt ?? 1;

  @override
  Widget buildCardTransition({
    required TextDirection direction,
    required double roundest,
    required double scrim,
    required bool cropToCard,
    required Widget child,
  }) => ArtistFlight(
    progress: progress,
    picture: picture,
    closedFrom: () => _closedFrom,
    child: child,
  );
}

/// How far an artist's page has come out of the picture it opens from.
class ArtistFlight extends InheritedWidget {
  const ArtistFlight({
    super.key,
    required this.progress,
    required this.picture,
    required this.closedFrom,
    required super.child,
  });

  /// From 0 at the picture to 1 for the open page.
  final Animation<double> progress;
  final ValueGetter<Rect?> picture;
  final ValueGetter<double> closedFrom;

  static ArtistFlight? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArtistFlight>();

  double get t => progress.value.clamp(0.0, 1.0);

  /// The picture's bounds as they are now, on a page below that has sunk.
  Rect? pictureIn(Size size) {
    final rect = picture();
    if (rect == null) return null;
    final scale = 1 - MornyeArtistRoute.sink * t;
    final center = size.center(Offset.zero);
    return Rect.fromCenter(
      center: center + (rect.center - center) * scale,
      width: rect.width * scale,
      height: rect.height * scale,
    );
  }

  /// The contents come once the ground under them hides the list, and those
  /// of a closing page leave first, within a third of the way.
  double get contents {
    if (progress.status == AnimationStatus.completed) return 1;
    if (progress.status == AnimationStatus.forward) {
      return ((t - 0.4) / 0.35).clamp(0.0, 1.0);
    }
    final from = closedFrom();
    if (from <= 0) return 0;
    return ((t - 0.65 * from) / (0.35 * from)).clamp(0.0, 1.0);
  }

  @override
  bool updateShouldNotify(ArtistFlight oldWidget) =>
      progress != oldWidget.progress;
}
