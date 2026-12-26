import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/mornye_zoom_route.dart' show MornyeZoomSource;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

/// One album of an [AlbumCarousel].
class CarouselAlbum {
  const CarouselAlbum({
    required this.id,
    required this.title,
    required this.cover,
    required this.onOpen,
    this.details = '',
    this.onMenu,
  });

  final String id;
  final String title;

  /// The line under the title, such as "2024 · 11 songs".
  final String details;
  final Widget Function(BuildContext context, double size) cover;
  final VoidCallback onOpen;

  /// Opens the album's menu, at a pointer's position where there is one.
  final ValueChanged<Offset?>? onMenu;
}

/// An artist's albums, one in front as its square cover and the others in
/// soft shapes beside it. A drag or a tap on one brings it to the front; a
/// tap on the one in front opens it.
class AlbumCarousel extends StatefulWidget {
  const AlbumCarousel({
    super.key,
    required this.albums,
    this.enabled = true,
    this.onFront,
  });

  final List<CarouselAlbum> albums;

  /// Another album came to the front, by its index.
  final ValueChanged<int>? onFront;

  /// False while the page selects songs.
  final bool enabled;

  /// The sizes on a screen 412 wide: the cover in front, one beside it, how
  /// far apart they are, and the box they are in.
  static const largeSide = 184.0;
  static const smallSide = 112.0;
  static const sideStep = 156.0;
  static const middle = 98.0;
  static const height = 200.0;

  /// What those sizes are multiplied by. A wide phone gets a little more,
  /// never a giant.
  static double unitFor(double width) => math.min(width / 412, 1.15);

  @override
  State<AlbumCarousel> createState() => _AlbumCarouselState();
}

const _large = AlbumCarousel.largeSide;
const _small = AlbumCarousel.smallSide;
const _first = AlbumCarousel.sideStep;
const _next = 96.0;
const _middle = AlbumCarousel.middle;
const _height = AlbumCarousel.height;

/// How many covers are built on each side of the one in front.
const _reach = 3;

/// The soft shapes of the albums that wait, in turn.
const albumShapes = [
  SoftShape.cookie9,
  SoftShape.clover,
  SoftShape.cookie6,
  SoftShape.cookie4,
];

class _Place extends ChangeNotifier {
  double _value = 0;

  /// Which album is in front; between two of them on the way.
  double get value => _value;
  set value(double to) {
    if (to == _value) return;
    _value = to;
    notifyListeners();
  }
}

class _AlbumCarouselState extends State<AlbumCarousel>
    with SingleTickerProviderStateMixin {
  final _place = _Place();
  final _spring = StageSpring(0, stiffness: 170, damping: 0.8);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _unit = 1;
  double _dragged = 0;
  bool _animate = true;

  /// The album in front, or the one closest to it.
  int _front = 0;

  int get _end => math.max<int>(0, widget.albums.length - 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
  }

  @override
  void didUpdateWidget(AlbumCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      // Disabling the drag removes its recognizer without an end event.
      _ticker.stop();
      _spring.jump(_front.toDouble());
      _place.value = _spring.value;
    }
    if (identical(oldWidget.albums, widget.albums)) return;
    // The same album stays in front when others come or go around it.
    final before = _front < oldWidget.albums.length
        ? oldWidget.albums[_front].id
        : null;
    final now = widget.albums.indexWhere((album) => album.id == before);
    final to = now >= 0 ? now : _front.clamp(0, _end);
    if (to == _front && _spring.target <= _end) return;
    _ticker.stop();
    _spring.jump(to.toDouble());
    _front = to;
    // Its listeners are below this widget and build after it.
    _place._value = to.toDouble();
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _spring.step(
      _animate
          ? seconds.clamp(0, 0.05) / MotionPace.timeScale
          : double.infinity,
    );
    _move(_spring.value);
    if (_spring.isResting) _ticker.stop();
  }

  void _move(double to) {
    final front = to.round().clamp(0, _end);
    if (front != _front) {
      // Felt as each album passes.
      HapticFeedback.selectionClick();
      setState(() => _front = front);
      widget.onFront?.call(front);
    }
    _place.value = to;
  }

  void _goTo(int index) {
    _spring.target = index.clamp(0, _end).toDouble();
    if (!_animate) {
      _ticker.stop();
      _spring.step(double.infinity);
      _move(_spring.value);
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  double get _direction =>
      Directionality.of(context) == TextDirection.ltr ? 1 : -1;

  void _dragStart(DragStartDetails details) {
    _ticker.stop();
    _dragged = _place.value;
  }

  void _dragUpdate(DragUpdateDetails details) {
    _dragged -= details.delta.dx * _direction / (_first * _unit);
    // Past an end it follows the finger less and less.
    final over = _dragged < 0
        ? _dragged
        : _dragged > _end
        ? _dragged - _end
        : 0.0;
    final to = _dragged - over + over * 0.35;
    _spring.jump(to);
    _move(to);
  }

  void _dragEnd(DragEndDetails details) {
    final speed = -(details.primaryVelocity ?? 0) * _direction / _unit;
    final to = (_place.value + speed / 150 * 0.16).round().clamp(0, _end);
    _spring.velocity = (speed / _first).clamp(-14, 14);
    // The spring starts from where the finger let go, not from a target.
    _spring.target = _place.value;
    _goTo(to);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final albums = widget.albums;
    if (albums.isEmpty) return const SizedBox.shrink();
    final from = math.max(0, _front - _reach);
    final to = math.min(_end, _front + _reach);
    final front = albums[_front];
    final next = widget.enabled && _front < _end;
    final previous = widget.enabled && _front > 0;
    return Semantics(
      container: true,
      button: true,
      enabled: widget.enabled,
      label: front.title,
      value: front.details,
      onTap: widget.enabled ? front.onOpen : null,
      onLongPress: widget.enabled && front.onMenu != null
          ? () => front.onMenu!(null)
          : null,
      increasedValue: next && front.details.isNotEmpty
          ? albums[_front + 1].title
          : null,
      decreasedValue: previous && front.details.isNotEmpty
          ? albums[_front - 1].title
          : null,
      onIncrease: next ? () => _goTo(_front + 1) : null,
      onDecrease: previous ? () => _goTo(_front - 1) : null,
      excludeSemantics: true,
      child: IgnorePointer(
        ignoring: !widget.enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: widget.enabled ? _dragStart : null,
          onHorizontalDragUpdate: widget.enabled ? _dragUpdate : null,
          onHorizontalDragEnd: widget.enabled ? _dragEnd : null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              _unit = AlbumCarousel.unitFor(constraints.maxWidth);
              final side = _large * _unit;
              return Column(
                children: [
                  SizedBox(
                    height: _height * _unit,
                    width: double.infinity,
                    child: Flow(
                      clipBehavior: Clip.none,
                      delegate: _CarouselFlow(
                        place: _place,
                        from: from,
                        unit: _unit,
                        direction: _direction,
                      ),
                      children: [
                        for (var index = from; index <= to; index++)
                          _CarouselCover(
                            key: ValueKey(albums[index].id),
                            enabled: widget.enabled,
                            album: albums[index],
                            index: index,
                            place: _place,
                            side: side,
                            onTap: () => index == _spring.target.round()
                                ? albums[index].onOpen()
                                : _goTo(index),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: 6 * _unit),
                  _Caption(
                    album: front,
                    index: _front,
                    place: _place,
                    still: !_animate,
                    direction: _direction,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CarouselCover extends StatelessWidget {
  const _CarouselCover({
    super.key,
    required this.enabled,
    required this.album,
    required this.index,
    required this.place,
    required this.side,
    required this.onTap,
  });

  final bool enabled;
  final CarouselAlbum album;
  final int index;
  final _Place place;
  final double side;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MornyeZoomSource(
    radius: 34,
    child: PhonePressGive(
      enabled: enabled,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        onLongPress: enabled && album.onMenu != null
            ? () => album.onMenu!(null)
            : null,
        child: ClipPath(
          clipper: _CoverClipper(index: index, place: place),
          child: SizedBox.square(
            dimension: side,
            child: Builder(builder: (context) => album.cover(context, side)),
          ),
        ),
      ),
    ),
  );
}

class _CoverClipper extends CustomClipper<Path> {
  _CoverClipper({required this.index, required this.place})
    : super(reclip: place);

  final int index;
  final _Place place;

  @override
  Path getClip(Size size) {
    final away = index - place.value;
    final far = away.abs();
    final corner = 34 * (1 - 0.4 * math.min(1.0, far)) * size.width / _large;
    return heroOutline(
      center: size.center(Offset.zero),
      half: size.width / 2,
      top: corner,
      bottom: corner,
      melt: smooth(1.25 * far),
      shape: albumShapes[index % albumShapes.length].radii,
      turn: away * 0.9,
    );
  }

  @override
  bool shouldReclip(_CoverClipper oldClipper) =>
      index != oldClipper.index || place != oldClipper.place;
}

class _CarouselFlow extends FlowDelegate {
  _CarouselFlow({
    required this.place,
    required this.from,
    required this.unit,
    required this.direction,
  }) : super(repaint: place);

  final _Place place;

  /// The album the first child shows.
  final int from;
  final double unit;
  final double direction;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(_large * unit));

  @override
  void paintChildren(FlowPaintingContext context) {
    // Paint from the outside in. The farthest remaining cover is always
    // at one end, even partway through a drag.
    var first = 0;
    var last = context.childCount - 1;
    while (first <= last) {
      final left = (from + first - place.value).abs();
      final right = (from + last - place.value).abs();
      final i = left >= right ? first++ : last--;
      final away = from + i - place.value;
      final far = away.abs();
      final opacity = (2.6 - far).clamp(0.0, 1.0);
      if (opacity <= 0) continue;
      final shift = _first * math.min(1, far) + _next * math.max(0, far - 1);
      final side =
          mix(_large, _small, smooth(far)) *
          (1 - 0.25 * math.max(0, far - 1).clamp(0, 1)) *
          unit;
      final x = context.size.width / 2 + away.sign * shift * unit * direction;
      final scale = side / (_large * unit);
      context.paintChild(
        i,
        opacity: opacity,
        transform: Matrix4.identity()
          ..translateByDouble(x - side / 2, _middle * unit - side / 2, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }
  }

  @override
  bool shouldRepaint(_CarouselFlow oldDelegate) => true;

  @override
  bool shouldRelayout(_CarouselFlow oldDelegate) => unit != oldDelegate.unit;
}

/// The name of the album in front. It goes with its cover and makes room for
/// the next one halfway.
class _Caption extends StatelessWidget {
  const _Caption({
    required this.album,
    required this.index,
    required this.place,
    required this.still,
    required this.direction,
  });

  final CarouselAlbum album;
  final int index;
  final _Place place;
  final bool still;
  final double direction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 18.5,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          if (album.details.isNotEmpty)
            Text(
              album.details,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 14.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    if (still) return text;
    return AnimatedBuilder(
      animation: place,
      builder: (context, child) {
        final away = index - place.value;
        return Opacity(
          opacity: smooth(1 - away.abs() * 2),
          child: Transform.translate(
            offset: Offset(away * 48 * direction, 0),
            child: child,
          ),
        );
      },
      child: text,
    );
  }
}
