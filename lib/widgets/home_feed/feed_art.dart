import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_stand_in.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';

IconData feedIconOf(String type) => switch (type) {
  'album' => Icons.album,
  'playlist' => Icons.queue_music,
  'artist' => Icons.person,
  'station' => Icons.radio,
  _ => Icons.music_note,
};

/// How wide the cover of an entry decodes where it is drawn this wide.
///
/// Covers stop at 512 pixels elsewhere, which is soft on a large picture. In
/// steps, so that a cover is there at once where it was already seen a little
/// smaller, and a window being resized does not decode at every size.
int feedDecodeOf(BuildContext context, double width) {
  final pixels = width * MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
  return pixels <= 192
      ? 192
      : pixels <= 384
      ? 384
      : math.min(1280, (pixels / 320).ceil() * 320);
}

/// The picture of an entry, filling a box this large.
class FeedArt extends StatelessWidget {
  const FeedArt({
    super.key,
    required this.item,
    required this.width,
    double? height,
    this.url,
    this.meanwhile,
    this.fill,
  }) : height = height ?? width;

  final ExploreItem item;
  final double width;
  final double height;

  /// Another picture than the entry's cover.
  final String? url;

  /// A picture already seen here, which stays until this one is there.
  final String? meanwhile;

  /// Behind a picture that is not there. One that is still on its way has the
  /// colour of its own by default.
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget empty([Object? _]) => ColoredBox(
      color: fill ?? scheme.surfaceContainerHighest,
      child: SizedBox(
        width: width,
        height: height,
        child: Center(
          child: AppIcon(
            feedIconOf(item.type),
            size: math.min(width, height) * 0.34,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    final source = url ?? feedCoverOf(item);
    if (source == null || source.isEmpty) return empty();
    return CachedCoverImage(
      imageUrl: source,
      width: width,
      height: height,
      memCacheWidth: feedDecodeOf(context, width),
      placeholder: (_, _) => SizedBox(
        width: width,
        height: height,
        // A copy of another size, as the section it came from has it.
        child: CoverStandIn([
          source,
          meanwhile,
        ], orElse: ColoredBox(color: fill ?? feedToneNow(context, item).fill)),
      ),
      errorWidget: (_, _, _) => empty(),
    );
  }
}

/// A cover with round corners that travels to its place on the page of its
/// whole section.
class FeedCover extends StatelessWidget {
  const FeedCover({
    super.key,
    required this.section,
    required this.item,
    required this.side,
    required this.radius,
  });

  final ExploreSection section;
  final ExploreItem item;
  final double side;
  final double radius;

  @override
  Widget build(BuildContext context) => FeedTravel(
    section: section,
    item: item,
    corners: BorderRadius.circular(radius),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FeedArt(item: item, width: side),
    ),
  );
}

/// A cover or a tile that travels to its place on the page of its whole
/// section. On the way it turns into what it is there.
class FeedTravel extends StatelessWidget {
  const FeedTravel({
    super.key,
    required this.section,
    required this.item,
    required this.corners,
    required this.child,
  });

  final ExploreSection section;
  final ExploreItem item;

  /// How [child] is cut, or null where it has a shape of its own.
  final BorderRadius? corners;
  final Widget child;

  @override
  Widget build(BuildContext context) => Hero(
    tag: feedCoverTag(section, item),
    flightShuttleBuilder: (_, animation, direction, from, to) =>
        direction == HeroFlightDirection.push
        ? _Flight(
            animation: animation,
            here: _Stop.of(from),
            there: _Stop.of(to),
          )
        : _Flight(
            animation: animation,
            here: _Stop.of(to),
            there: _Stop.of(from),
          ),
    child: child,
  );
}

/// One end of a flight: a tile as large as it stands there, in the colours of
/// its own page.
class _Stop {
  const _Stop(this.corners, this.tile);

  factory _Stop.of(BuildContext hero) {
    final travel = hero.findAncestorWidgetOfExactType<FeedTravel>()!;
    final size = (hero.findRenderObject()! as RenderBox).size;
    return _Stop(
      travel.corners,
      FittedBox(
        // A cover lies over the picture at the top of the tile it becomes.
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        child: SizedBox.fromSize(
          size: size,
          child: InheritedTheme.captureAll(
            hero,
            RepaintBoundary(child: travel.child),
          ),
        ),
      ),
    );
  }

  final BorderRadius? corners;
  final Widget tile;
}

class _Flight extends StatelessWidget {
  const _Flight({
    required this.animation,
    required this.here,
    required this.there,
  });

  final Animation<double> animation;
  final _Stop here;
  final _Stop there;

  /// The other tile comes in once it had time to decode its picture.
  static const _comes = Interval(0.3, 0.8, curve: Curves.easeInOut);

  /// And one of another outline leaves once it is there.
  static const _goes = Interval(0.8, 1, curve: Curves.easeIn);

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final along = animation.value.clamp(0.0, 1.0);
          final coming = _comes.transform(along);
          final cut = here.corners != null && there.corners != null;
          final tiles = Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                // Under a tile of the same outline it stays until covered.
                opacity: cut
                    ? (coming < 1 ? 1 : 0)
                    : 1 - _goes.transform(along),
                child: here.tile,
              ),
              Opacity(opacity: coming, child: there.tile),
            ],
          );
          return cut
              ? ClipRRect(
                  borderRadius: BorderRadius.lerp(
                    here.corners,
                    there.corners,
                    along,
                  )!,
                  child: tiles,
                )
              : tiles;
        },
      ),
    ),
  );
}

/// The shapes people stand in, one after the other.
const feedPortraits = [
  SoftShape.cookie9,
  SoftShape.clover,
  SoftShape.cookie12,
  SoftShape.puff,
  SoftShape.sun,
  SoftShape.cookie7,
  SoftShape.flower,
  SoftShape.cookie4,
  SoftShape.cookie6,
  SoftShape.burst,
];

/// Cuts a portrait to its shape, turned by [angle] while [moves] tells.
class FeedPortraitClipper extends CustomClipper<Path> {
  FeedPortraitClipper(this.shape, {this.angle, Listenable? moves})
    : super(reclip: moves);

  final SoftShape shape;
  final double Function()? angle;

  @override
  Path getClip(Size size) {
    final middle = size.width / 2;
    return placePath(shape.path, middle, middle, middle, angle?.call() ?? 0);
  }

  @override
  bool shouldReclip(FeedPortraitClipper oldClipper) =>
      shape != oldClipper.shape;
}

/// The corners of a tile in a block of [columns]: large at the block's own
/// four, small between its tiles. [above] says that the block starts higher.
BorderRadius feedBlockCorners(
  BuildContext context,
  int index, {
  required int columns,
  required int count,
  double outer = 24,
  double inner = 7,
  bool above = false,
}) {
  final column = index % columns, row = index ~/ columns;
  final first = row == 0 && !above;
  final last = row == (count - 1) ~/ columns;
  Radius at(bool corner) => Radius.circular(corner ? outer : inner);
  return BorderRadiusDirectional.only(
    topStart: at(first && column == 0),
    topEnd: at(first && (column == columns - 1 || index == count - 1)),
    bottomStart: at(last && column == 0),
    // Over a gap in the last row the tile above it ends the block.
    bottomEnd: at(
      index == count - 1 ||
          (column == columns - 1 && index + columns > count - 1),
    ),
  ).resolve(Directionality.of(context));
}
