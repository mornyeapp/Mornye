import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';

/// The cover of [song] where this device can load it, filling its parent.
/// [side] is the side it decodes for.
class PocketSongCover extends ConsumerWidget {
  const PocketSongCover({super.key, required this.song, required this.side});

  final Track song;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final request = LocalLibraryCoverRequest.of(song);
    final stored = request.cover;
    final cover = collectionCoverIsPortable(stored)
        ? stored
        : ref
              .watch(localLibraryCoverProvider(request))
              .maybeWhen(data: (cover) => cover, orElse: () => stored);
    final pixels = pocketCoverPixels(context, side);
    Widget empty(BuildContext _) => ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: AppIcon(
          Icons.music_note,
          size: side / 3,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    if (cover == null || cover.isEmpty) return empty(context);
    return LocalOrNetworkCoverImage(
      url: cover,
      localCacheWidth: pixels,
      networkCacheWidth: pixels,
      fadeInDuration: Duration.zero,
      placeholder: empty,
    );
  }
}

/// A tone that shows on the sheet, card or panel the pockets lie on.
Color pocketTone(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return ControlSurface.maybeOf(context)?.color == colors.surfaceContainerHigh
      ? colors.surfaceContainerHighest
      : colors.surfaceContainerHigh;
}

/// The front of the pocket that makes a new playlist.
class NewPocketFront extends StatelessWidget {
  const NewPocketFront({super.key, required this.side});

  final double side;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: pocketTone(context),
    child: Center(
      child: AppIcon(
        Icons.add_rounded,
        size: math.max(16, side * .27),
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

/// The side a cover in the air is decoded for. In its pocket it keeps that
/// picture, which is there at once.
const double flyingCoverSide = 104;

/// The pixels a cover [side] wide decodes to, in steps that let pockets of
/// about one size share a picture.
int pocketCoverPixels(BuildContext context, double side) {
  final pixels = (side * MediaQuery.devicePixelRatioOf(context)).round();
  return math.max(64, ((pixels + 63) ~/ 64) * 64);
}

/// A playlist as a pocket: [front] with a dip in its upper edge, and the
/// covers of the newest songs standing out of it. It is square; the covers
/// reach [PocketMotion.peek] of 120 parts over it, more while it is open.
class PlaylistPocket extends StatefulWidget {
  const PlaylistPocket({super.key, required this.motion, required this.front});

  final PocketMotion motion;

  /// Fills the front and is cut to its shape.
  final Widget front;

  @override
  State<PlaylistPocket> createState() => _PlaylistPocketState();
}

class _PlaylistPocketState extends State<PlaylistPocket>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration _last = Duration.zero;
  bool _still = false;

  /// The covers as they were built for a pocket [_side] wide.
  final _covers = Map<PocketCard, Widget>.identity();
  double _side = 0;

  PocketMotion get _motion => widget.motion;

  @override
  void initState() {
    super.initState();
    _motion.addListener(_woken);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid) ||
        !TickerMode.valuesOf(context).enabled;
    if (_still) _ticker?.stop();
    _woken();
  }

  @override
  void didUpdateWidget(PlaylistPocket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.motion, _motion)) return;
    oldWidget.motion.removeListener(_woken);
    _motion.addListener(_woken);
    _covers.clear();
    _woken();
  }

  @override
  void dispose() {
    _motion.removeListener(_woken);
    // Out of sight nothing moves it.
    if (!_motion.resting) _motion.settle();
    _ticker?.dispose();
    super.dispose();
  }

  void _woken() {
    if (_ticker?.isActive == true || _motion.resting) return;
    if (_still) return _motion.settle();
    _last = Duration.zero;
    (_ticker ??= createTicker(_tick)).start();
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _motion.step(math.min(seconds, 0.05) / MotionPace.timeScale);
    if (_motion.resting) _ticker?.stop();
  }

  Widget _cover(PocketCard card, double unit) => _covers.putIfAbsent(card, () {
    // No larger than one in the air: little more than its edge shows.
    final side = card.flown
        ? flyingCoverSide
        : math.min(104 * unit, flyingCoverSide);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13 * unit),
        // Tells a cover from one like it behind it.
        boxShadow: [
          BoxShadow(
            color: const Color(0x38000000),
            blurRadius: 5 * unit,
            offset: Offset(0, -unit),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13 * unit),
        child: PocketSongCover(song: card.song, side: side),
      ),
    );
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = constraints.biggest.shortestSide;
      if (!side.isFinite || side <= 0) return const SizedBox.shrink();
      final unit = side / pocketUnits;
      if (side != _side) {
        _side = side;
        _covers.clear();
      }
      return AnimatedBuilder(
        animation: _motion,
        child: widget.front,
        builder: (context, front) {
          final cards = _motion.cards;
          _covers.removeWhere((card, _) => !cards.contains(card));
          final open = _motion.open.value;
          return Transform.scale(
            scale: _motion.bounce.value * _motion.press.value,
            alignment: Alignment.bottomCenter,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The last card waits at zero opacity. Resolve its artwork
                // only when it starts coming forward.
                for (final card in cards)
                  if (card.depth.value < PocketMotion.covers - 1 ||
                      !card.depth.isResting &&
                          card.depth.target <= PocketMotion.covers - 1)
                    _placed(card, open, unit),
                Positioned.fill(
                  child: Transform(
                    alignment: Alignment.bottomCenter,
                    // It leans out over its lower edge as it opens.
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 1 / (460 * unit))
                      ..rotateX(12 * open * math.pi / 180),
                    child: CustomPaint(
                      painter: cards.isEmpty ? null : _EdgeShade(open),
                      child: ClipPath(
                        clipper: PocketFrontClipper(open),
                        child: front,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  Widget _placed(PocketCard card, double open, double unit) {
    final depth = card.depth.value;
    final rest = PocketMotion.rest(depth, open);
    final scale = math.max(0.0, (rest.side + card.grow.value) / 104);
    final turn = card.turn.value + open * (depth < .5 ? 1.4 : -2.4);
    return Positioned(
      key: ObjectKey(card),
      left: 8 * unit,
      top: 0,
      width: 104 * unit,
      height: 104 * unit,
      child: Transform(
        alignment: Alignment.center,
        transform:
            Matrix4.translationValues(
                card.dx.value * unit,
                (card.dy.value - rest.over + rest.side / 2 - 52) * unit,
                0,
              )
              ..rotateZ(turn * math.pi / 180)
              ..scaleByDouble(scale, scale, 1, 1),
        child: Opacity(
          opacity: (PocketMotion.covers - 1 - depth).clamp(0.0, 1.0),
          child: _cover(card, unit),
        ),
      ),
    );
  }
}

/// The outline of a pocket's front: a rounded square whose upper edge dips,
/// deeper the further the pocket is open.
Path pocketFrontPath(Size size, double open) {
  final unit = size.width / pocketUnits;
  final dip = 7 + 15 * math.max<double>(0, open);
  const corner = 21.0;
  Offset at(double x, double y) => Offset(x * unit, y * unit);
  final path = Path()..moveTo(0, corner * unit);
  final round = Radius.circular(corner * unit);
  void curve(Offset a, Offset b, Offset end) =>
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy);
  path.arcToPoint(at(corner, 0), radius: round);
  curve(at(40 - dip * .2, 0), at(42 - dip * .3, dip), at(60, dip));
  curve(
    at(78 + dip * .3, dip),
    at(80 + dip * .2, 0),
    at(pocketUnits - corner, 0),
  );
  path
    ..arcToPoint(at(pocketUnits, corner), radius: round)
    ..lineTo(size.width, size.height - corner * unit)
    ..arcToPoint(Offset(size.width - corner * unit, size.height), radius: round)
    ..lineTo(corner * unit, size.height)
    ..arcToPoint(Offset(0, size.height - corner * unit), radius: round)
    ..close();
  return path;
}

class PocketFrontClipper extends CustomClipper<Path> {
  const PocketFrontClipper([this.open = 0]);

  final double open;

  @override
  Path getClip(Size size) => pocketFrontPath(size, open);

  @override
  bool shouldReclip(PocketFrontClipper oldClipper) => oldClipper.open != open;
}

/// A soft edge between the front and the covers behind it. A few strokes under
/// the front stand in for a blur, which would run for every pocket of a page.
class _EdgeShade extends CustomPainter {
  const _EdgeShade(this.open);

  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / pocketUnits;
    final path = pocketFrontPath(size, open);
    // Only on the nearest cover, never on the page beside it.
    final beside = (1 - PocketMotion.rest(0, 0).side / pocketUnits) / 2;
    final area = Rect.fromLTRB(0, -8 * unit, size.width, 34 * unit);
    canvas
      ..save()
      ..clipRect(area);
    // A large pocket takes more strokes, or they show as steps.
    final strokes = (3 + 2 * unit).round();
    final shade = Colors.black.withValues(
      alpha: 1 - math.pow(.72, 1 / strokes).toDouble(),
    );
    final none = shade.withValues(alpha: 0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..shader = LinearGradient(
        colors: [none, shade, shade, none],
        stops: [beside, beside + .1, .9 - beside, 1 - beside],
      ).createShader(area);
    for (var i = 1; i <= strokes; i++) {
      canvas.drawPath(path, paint..strokeWidth = 7 * unit * i / strokes);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EdgeShade oldDelegate) => oldDelegate.open != open;
}

/// The check of a pocket that holds the songs in hand, growing in with
/// [PocketMotion.check].
class PocketCheck extends StatelessWidget {
  const PocketCheck({
    super.key,
    required this.motion,
    required this.ground,
    this.size = 28,
    this.ring = 3,
  });

  final PocketMotion motion;

  /// What it lies on, drawn as a ring around it.
  final Color ground;
  final double size;
  final double ring;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: motion,
      builder: (_, child) =>
          Transform.scale(scale: math.max(0, motion.check.value), child: child),
      child: Container(
        width: size + ring * 2,
        height: size + ring * 2,
        decoration: ShapeDecoration(
          shape: CircleBorder(
            side: ring == 0
                ? BorderSide.none
                : BorderSide(color: ground, width: ring),
          ),
          color: colors.primary,
        ),
        child: Icon(
          Icons.check_rounded,
          size: size * .64,
          color: colors.onPrimary,
        ),
      ),
    );
  }
}

/// A line whose number rolls as it changes: up as [value] grows, down as it
/// falls. Only what differs moves, whatever the language.
class RollingCount extends StatefulWidget {
  const RollingCount({
    super.key,
    required this.value,
    required this.text,
    this.style,
  });

  final int value;
  final String text;
  final TextStyle? style;

  @override
  State<RollingCount> createState() => _RollingCountState();
}

class _RollingCountState extends State<RollingCount>
    with SingleTickerProviderStateMixin {
  late final _roll =
      AnimationController(
        vsync: this,
        duration: MotionPace.duration(const Duration(milliseconds: 320)),
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _old != null) {
          setState(() => _old = null);
        }
      });
  String? _old;
  bool _up = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_roll.isAnimating &&
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _old = null;
      _roll.value = 1;
    }
  }

  @override
  void didUpdateWidget(RollingCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    if (oldWidget.value == widget.value ||
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _old = null;
      _roll.value = 1;
      return;
    }
    _old = oldWidget.text;
    _up = widget.value > oldWidget.value;
    _roll.forward(from: 0);
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  Widget _line(String text) => Text(
    text,
    style: widget.style,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );

  @override
  Widget build(BuildContext context) {
    final (old, text) = (_old, widget.text);
    if (old == null) return _line(text);
    final shorter = math.min(old.length, text.length);
    var start = 0;
    while (start < shorter && old[start] == text[start]) {
      start++;
    }
    var end = 0;
    while (end < shorter - start &&
        old[old.length - 1 - end] == text[text.length - 1 - end]) {
      end++;
    }
    // Split the two labels once. Only their changing digits slide.
    final roll = _roll.drive(CurveTween(curve: Curves.easeOutCubic));
    final way = _up ? 1.0 : -1.0;
    Widget moved(String part, double from) => SlideTransition(
      position: roll.drive(
        Tween(begin: Offset(0, from), end: Offset(0, from - way)),
      ),
      child: Text(part, style: widget.style, maxLines: 1, softWrap: false),
    );
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (start > 0) _line(text.substring(0, start)),
          ClipRect(
            child: Stack(
              children: [
                moved(text.substring(start, text.length - end), way),
                Positioned(
                  left: 0,
                  top: 0,
                  child: moved(old.substring(start, old.length - end), 0),
                ),
              ],
            ),
          ),
          if (end > 0)
            Flexible(child: _line(text.substring(text.length - end))),
        ],
      ),
    );
  }
}
