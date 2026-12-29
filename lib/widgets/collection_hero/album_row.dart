import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/mornye_zoom_route.dart' show MornyeZoomSource;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart' show PageColumn;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// An artist's albums above their songs: turned by hand on a phone, side by
/// side where the page has the room.
class ArtistAlbumStrip extends StatelessWidget {
  const ArtistAlbumStrip({
    super.key,
    required this.albums,
    this.enabled = true,
    this.onFront,
  });

  final List<CarouselAlbum> albums;
  final bool enabled;
  final ValueChanged<int>? onFront;

  @override
  Widget build(BuildContext context) {
    if (materialPhoneLayout(context)) {
      return AlbumCarousel(albums: albums, enabled: enabled, onFront: onFront);
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: PageColumn.marginOf(context)),
      child: AlbumRow(albums: albums, enabled: enabled, onFront: onFront),
    );
  }
}

/// An artist's albums side by side on a wide page: soft shapes that wait, and
/// the one in turn opens to its whole cover, with its name under it.
///
/// The pointer or the focus puts an album in turn and a click opens it; on a
/// touch screen the first tap puts it in turn and the next one opens it.
class AlbumRow extends StatefulWidget {
  const AlbumRow({
    super.key,
    required this.albums,
    this.enabled = true,
    this.onFront,
  });

  final List<CarouselAlbum> albums;

  /// False while the page selects songs.
  final bool enabled;

  /// Another album came in turn, by its index.
  final ValueChanged<int>? onFront;

  /// The room the two lines of a caption take under the covers.
  static double captionHeight(BuildContext context) =>
      12 + MediaQuery.textScalerOf(context).scale(52);

  static const _smallest = 84.0;
  static const _largest = 128.0;

  static double get _gap => isDesktopPlatform ? 12 : 14;

  /// The side of the album in turn on a row [width] wide.
  static double sideFor(double width) => math.min(212, width * 0.3);

  @override
  State<AlbumRow> createState() => _AlbumRowState();
}

/// How the row stands: which album is in turn, and how far it has scrolled.
class _RowState extends ChangeNotifier {
  // Moving the whole strip does not change any album's outline.
  final turn = ValueNotifier<double>(0);
  double get place => turn.value;
  set place(double value) => turn.value = value;

  double slide = 0;
  double width = 0;
  int count = 0;

  double get big => AlbumRow.sideFor(width);

  double get small => count < 2
      ? big
      : ((width - big - AlbumRow._gap * (count - 1)) / (count - 1)).clamp(
          AlbumRow._smallest,
          math.min(AlbumRow._largest, math.max(AlbumRow._smallest, big)),
        );

  double get step => small + AlbumRow._gap;

  /// How far the row scrolls, zero where every album fits.
  double get most => math.max(0, big + step * math.max(0, count - 1) - width);

  double sideOf(int index) =>
      mix(big, small, smooth(math.min(1, (index - place).abs())));

  /// The leading edge of [index], before the row is scrolled. Only the two
  /// albums around [place] differ in size, and their sizes add up.
  double startOf(int index) {
    var start = index * step;
    final low = place.floor();
    for (var near = low; near <= low + 1; near++) {
      if (near >= 0 && near < index) start += sideOf(near) - small;
    }
    return start;
  }

  void changed() => notifyListeners();

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }
}

class _AlbumRowState extends State<AlbumRow>
    with SingleTickerProviderStateMixin {
  final _row = _RowState();
  final _place = StageSpring(0, stiffness: 190, damping: 0.8);
  final _slide = StageSpring(0, stiffness: 170, damping: 1);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _dragged = 0;
  bool _animate = true;

  int _front = 0;

  /// The albums built, which are those in view and a few around them.
  int _from = 0;
  int _to = -1;

  int get _end => math.max(0, widget.albums.length - 1);

  double get _direction =>
      Directionality.of(context) == TextDirection.ltr ? 1 : -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate =
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        TickerMode.valuesOf(context).enabled;
    if (!_animate && _ticker.isActive) _run();
  }

  @override
  void didUpdateWidget(AlbumRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.albums, widget.albums)) return;
    // The same album stays in turn when others come or go around it.
    final before = _front < oldWidget.albums.length
        ? oldWidget.albums[_front].id
        : null;
    final now = widget.albums.indexWhere((album) => album.id == before);
    final to = now >= 0 ? now : _front.clamp(0, _end);
    if (to == _front && _place.target <= _end) return;
    _place.jump(to.toDouble());
    _row.place = _place.value;
    _front = to;
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _step(seconds.clamp(0, 0.05) / MotionPace.timeScale);
    if (_place.isResting && _slide.isResting) _ticker.stop();
  }

  void _step(double seconds) {
    _place.step(seconds);
    _slide.step(seconds);
    _row
      ..place = _place.value
      ..slide = _slide.value;
    final front = _place.target.round().clamp(0, _end);
    if (front != _front || _window() != (_from, _to)) {
      setState(() => _front = front);
    }
    _row.changed();
  }

  void _run() {
    if (!_animate || _place.isResting && _slide.isResting) {
      _ticker.stop();
      _step(double.infinity);
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Puts [index] in turn, and scrolls only as far as shows it whole with a
  /// part of the next one.
  void _goTo(int index) {
    final to = index.clamp(0, _end);
    if (to == _place.target.round()) return;
    if (!isDesktopPlatform) HapticFeedback.selectionClick();
    _place.target = to.toDouble();
    final start = to * _row.step;
    final peek = _row.step / 2;
    final least = math.max<double>(0, start + _row.big + peek - _row.width);
    final furthest = math.max<double>(least, start - peek);
    _slide.target = _slide.target.clamp(least, furthest).clamp(0.0, _row.most);
    widget.onFront?.call(to);
    _run();
  }

  void _slideBy(double delta) {
    _slide.jump((_slide.value + delta).clamp(0.0, _row.most));
    _run();
  }

  (int, int) _window() {
    final first = (_row.slide / _row.step).floor() - 3;
    final last = ((_row.slide + _row.width) / _row.step).ceil() + 1;
    return (first.clamp(0, _end), last.clamp(0, _end));
  }

  void _dragStart(DragStartDetails details) => _dragged = _place.target;

  void _dragUpdate(DragUpdateDetails details) {
    final delta = details.delta.dx * _direction;
    if (isDesktopPlatform) {
      _slideBy(-delta);
      return;
    }
    _dragged = (_dragged - delta / 130).clamp(0.0, _end.toDouble());
    _goTo(_dragged.round());
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta;
    if (_row.most <= 0 || delta.dx.abs() <= delta.dy.abs()) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _slideBy(delta.dx * _direction),
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _row.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final albums = widget.albums;
    if (albums.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: !widget.enabled,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _row
            ..width = constraints.maxWidth
            ..count = albums.length;
          final most = _row.most;
          if (_slide.target > most) _slide.jump(most);
          _row.slide = _slide.value;
          final big = _row.big;
          final (from, to) = _window();
          _from = from;
          _to = to;
          final front = albums[_front.clamp(0, _end)];
          return Listener(
            onPointerSignal: _onSignal,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: widget.enabled ? _dragStart : null,
              onHorizontalDragUpdate: widget.enabled ? _dragUpdate : null,
              child: ClipRect(
                clipper: _RowClipper(clips: most > 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: big,
                      width: double.infinity,
                      child: Flow(
                        clipBehavior: Clip.none,
                        delegate: _AlbumRowFlow(
                          row: _row,
                          from: from,
                          side: big,
                          direction: _direction,
                        ),
                        children: [
                          for (var index = from; index <= to; index++)
                            _RowCover(
                              key: ValueKey(albums[index].id),
                              enabled: widget.enabled,
                              album: albums[index],
                              index: index,
                              row: _row,
                              side: big,
                              onTurn: () => _goTo(index),
                              onTap: () =>
                                  isDesktopPlatform ||
                                      index == _place.target.round()
                                  ? albums[index].onOpen()
                                  : _goTo(index),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: AlbumRow.captionHeight(context),
                      width: double.infinity,
                      child: _RowCaption(
                        album: front,
                        row: _row,
                        index: _front,
                        direction: _direction,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Keeps a row that scrolls out of the column beside it.
class _RowClipper extends CustomClipper<Rect> {
  const _RowClipper({required this.clips});

  final bool clips;

  static const _around = 12.0;

  @override
  Rect getClip(Size size) => clips
      ? Rect.fromLTRB(
          -_around,
          -_around,
          size.width + _around,
          size.height + _around,
        )
      : Rect.largest;

  @override
  bool shouldReclip(_RowClipper oldClipper) => clips != oldClipper.clips;
}

class _RowCover extends StatelessWidget {
  const _RowCover({
    super.key,
    required this.enabled,
    required this.album,
    required this.index,
    required this.row,
    required this.side,
    required this.onTurn,
    required this.onTap,
  });

  final bool enabled;
  final CarouselAlbum album;
  final int index;
  final _RowState row;
  final double side;
  final VoidCallback onTurn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final menu = enabled ? album.onMenu : null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: album.title,
      value: album.details,
      onTap: enabled ? album.onOpen : null,
      onLongPress: menu == null ? null : () => menu(null),
      excludeSemantics: true,
      child: MornyeZoomSource(
        radius: 34,
        child: PhonePressGive(
          enabled: enabled,
          child: FocusableActionDetector(
            enabled: enabled,
            mouseCursor: SystemMouseCursors.click,
            onFocusChange: (focused) {
              if (enabled && focused) onTurn();
            },
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => album.onOpen(),
              ),
            },
            child: MouseRegion(
              // Only a pointer that moves turns to another album, so a row
              // that scrolls under it does not run on by itself.
              onHover: enabled && isDesktopPlatform ? (_) => onTurn() : null,
              child: GestureDetector(
                onTap: enabled ? onTap : null,
                onLongPress: menu == null || isDesktopPlatform
                    ? null
                    : () => menu(null),
                onSecondaryTapUp: menu == null
                    ? null
                    : (details) => menu(details.globalPosition),
                child: ClipPath(
                  clipper: _RowCoverClipper(index: index, row: row),
                  child: SizedBox.square(
                    dimension: side,
                    child: Builder(
                      builder: (context) => album.cover(context, side),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RowCoverClipper extends CustomClipper<Path> {
  _RowCoverClipper({required this.index, required this.row})
    : super(reclip: row.turn);

  final int index;
  final _RowState row;

  @override
  Path getClip(Size size) {
    final away = index - row.place;
    final far = math.min(1.0, away.abs());
    final corner = 34 * (1 - 0.4 * far) * size.width / row.sideOf(index);
    return heroOutline(
      center: size.center(Offset.zero),
      half: size.width / 2,
      top: corner,
      bottom: corner,
      melt: smooth(1.2 * far),
      shape: albumShapes[index % albumShapes.length].radii,
      turn: away.clamp(-3, 3) * 0.8,
    );
  }

  @override
  bool shouldReclip(_RowCoverClipper oldClipper) =>
      index != oldClipper.index || row != oldClipper.row;
}

class _AlbumRowFlow extends FlowDelegate {
  _AlbumRowFlow({
    required this.row,
    required this.from,
    required this.side,
    required this.direction,
  }) : super(repaint: row);

  final _RowState row;

  /// The album the first child shows.
  final int from;
  final double side;
  final double direction;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(side));

  @override
  void paintChildren(FlowPaintingContext context) {
    for (var i = 0; i < context.childCount; i++) {
      final index = from + i;
      final now = row.sideOf(index);
      final start = row.startOf(index) - row.slide;
      final x = direction > 0 ? start : context.size.width - start - now;
      context.paintChild(
        i,
        transform: Matrix4.identity()
          ..translateByDouble(x, (side - now) / 2, 0, 1)
          ..scaleByDouble(now / side, now / side, 1, 1),
      );
    }
  }

  @override
  bool shouldRepaint(_AlbumRowFlow oldDelegate) => true;

  @override
  bool shouldRelayout(_AlbumRowFlow oldDelegate) => side != oldDelegate.side;
}

enum _CaptionLine { title, details }

/// Sets each line under the middle of its album, inside the row. A long title
/// at an end of the row does not take the line under it along.
class _CaptionPlace extends MultiChildLayoutDelegate {
  _CaptionPlace({
    required this.row,
    required this.index,
    required this.direction,
  }) : super(relayout: row);

  final _RowState row;
  final int index;
  final double direction;

  @override
  void performLayout(Size size) {
    final along = row.startOf(index) + row.sideOf(index) / 2 - row.slide;
    final middle = direction > 0 ? along : size.width - along;
    var top = 12.0;
    for (final line in _CaptionLine.values) {
      if (!hasChild(line)) continue;
      final box = layoutChild(line, BoxConstraints(maxWidth: size.width));
      final last = math.max(0.0, size.width - box.width);
      final start = (middle - box.width / 2).clamp(0, last).toDouble();
      positionChild(line, Offset(start, top));
      top += box.height;
    }
  }

  @override
  bool shouldRelayout(_CaptionPlace oldDelegate) =>
      index != oldDelegate.index || direction != oldDelegate.direction;
}

/// The name of the album in turn, which gives way to the next one's.
class _RowCaption extends StatelessWidget {
  const _RowCaption({
    required this.album,
    required this.row,
    required this.index,
    required this.direction,
  });

  final CarouselAlbum album;
  final _RowState row;
  final int index;
  final double direction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 160), Curves.easeOut),
    );
    return ExcludeSemantics(
      child: AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.leaving,
        child: CustomMultiChildLayout(
          key: ValueKey((album.id, 'caption')),
          delegate: _CaptionPlace(row: row, index: index, direction: direction),
          children: [
            LayoutId(
              id: _CaptionLine.title,
              child: Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (album.details.isNotEmpty)
              LayoutId(
                id: _CaptionLine.details,
                child: Text(
                  album.details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
