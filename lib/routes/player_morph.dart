import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Whether the player on this screen grows out of the mini player part by
/// part: a Material phone held upright, with room for its cover.
bool playerMorphsParts(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return materialPhoneLayout(context) &&
      !playerLandscape(size) &&
      !materialPlayerShort(context);
}

/// Whether the player route holding [context] grows out of the mini player
/// part by part, so its cover must not fly as a Hero.
bool playerGrowsByParts(BuildContext context) =>
    _growsFromCard(context) &&
    context.getInheritedWidgetOfExactType<PlayerMovesWhole>() == null;

bool _growsFromCard(BuildContext context) =>
    playerMorphsParts(context) &&
    (NowPlayingRoute.maybeOf(context)?.morphsParts(context) ?? false);

/// Under a [PlayerMorphRole.page] part no other part moves on its own.
class PlayerMovesWhole extends InheritedWidget {
  const PlayerMovesWhole({super.key, required super.child});

  @override
  bool updateShouldNotify(PlayerMovesWhole oldWidget) => false;
}

/// The Hero tag of the player's cover. Growing part by part, it matches no
/// mini player cover, so none flies over the page.
Object playerCoverHeroTag(BuildContext context) =>
    _growsFromCard(context) ? _coverInPlace : kNowPlayingArtworkHeroTag;

const _coverInPlace = 'now-playing-artwork-in-place';

/// What a part of the phone player does while the player grows out of the
/// mini player, and the reverse as it shrinks back.
enum PlayerMorphRole {
  /// From the mini player's cover slot to its own place and size, evenly as
  /// the surface grows.
  cover,

  /// The title with the lines under it: from beside the cover, at the mini
  /// player's size, to under it at their own.
  title,

  /// The title's own lines, inside [title]: the first stays whole, and the
  /// second, which the mini player lacks, fades in.
  titleLines,

  /// The artist, inside [title]: from the mini player's artist line to its
  /// own place under the title.
  artist,

  /// Seek bar, controls and footer: just under the title as it is drawn,
  /// fading as they pass under the surface's bottom edge.
  band,

  /// The top bar: on the surface's top edge, fading in over the second
  /// half.
  topBar,

  /// A page whose parts may stand anywhere, as one people put together: all
  /// of it on the surface's top edge, in as the mini player's copy goes.
  page,
}

/// The mini player's artist line: its font size, as drawn, and how far its
/// baseline is below the title's.
typedef MiniPlayerArtist = ({double fontSize, double gap});

/// The mini player's title line: where it is, its font size, as drawn, and
/// how far below its top its first baseline is. [artist] is null while the
/// line under it says something else than the page's.
typedef MiniPlayerTitle = ({
  Rect bounds,
  double fontSize,
  double baseline,
  MiniPlayerArtist? artist,
});

/// How far open the mini player's copy hands its cover and title over to
/// the page's own: a cut, once the copy's title wears the page's letters.
const playerMorphHandOver = 0.18;

/// The [mini] title style on its way to the page's: its weight, spacing and
/// axes come in as [fading] goes to 0, in steps so few frames lay out text.
TextStyle playerMorphTitleStyle(
  TextTheme theme,
  TextStyle mini,
  double fading,
) {
  final page = theme.headlineSmall;
  final share = ((1 - fading) * 6).round() / 6;
  if (page == null || share == 0) return mini;
  final axes = page.fontVariations;
  final lands = mini.copyWith(
    fontWeight: FontWeight.bold,
    letterSpacing:
        (page.letterSpacing ?? 0) *
        (mini.fontSize ?? 16) /
        (page.fontSize ?? 24),
    fontVariations: axes,
  );
  // An axis the mini player leaves alone starts at 0, not halfway.
  final leaves = mini.fontVariations != null || axes == null
      ? mini
      : mini.copyWith(
          fontVariations: [for (final v in axes) FontVariation(v.axis, 0)],
        );
  return TextStyle.lerp(leaves, lands, share)!;
}

/// What a phone's copy of the mini player shows over a growing player: its
/// cover and lines while [held], its buttons faded to [fading].
class PlayerMorphCopy extends InheritedWidget {
  const PlayerMorphCopy({
    super.key,
    required this.held,
    required this.fading,
    this.whole = false,
    required super.child,
  });

  final bool held;
  final double fading;

  /// Over a page without places for them the cover and lines fade as well.
  final bool whole;

  /// How much of the cover and lines shows.
  double get lines => whole
      ? fading
      : held
      ? 1
      : 0;

  static PlayerMorphCopy? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerMorphCopy>();

  @override
  bool updateShouldNotify(PlayerMorphCopy oldWidget) =>
      held != oldWidget.held ||
      fading != oldWidget.fading ||
      whole != oldWidget.whole;
}

/// Whether [route]'s page comes and goes in one piece
/// ([PlayerMorphRole.page]).
bool playerMovesWhole(NowPlayingRoute route) =>
    playerMorphParts(route).any((part) => part.role == PlayerMorphRole.page);

/// The mini player as a growing player starts from: its card, its cover's
/// slot and corner, and its title line.
typedef PlayerMorphOrigin = ({
  Rect card,
  Rect cover,
  double coverRadius,
  MiniPlayerTitle? title,
});

/// One frame of a phone player growing out of the mini player or shrinking
/// back into it. Rects are in the page's own coordinates.
class PlayerMorphFrame {
  PlayerMorphFrame({
    required this.open,
    required this.window,
    required this.from,
    required Set<RenderPlayerMorphPart> parts,
    this.shift = 0,
    this.handedOver = true,
    this.closing = false,
  }) : _parts = parts;

  /// Whether the player is shrinking back into the mini player.
  final bool closing;

  /// How far open, from the mini player (0) to the open page (1).
  final double open;

  /// Whether the page's cover and title show. Until then the mini player's
  /// copy shows its own in their places.
  final bool handedOver;

  /// The surface: the part of the page on screen.
  final Rect window;

  final PlayerMorphOrigin from;

  /// How far below its place the whole page is drawn, as a page dragged
  /// down and then let go shrinks.
  final double shift;

  final Set<RenderPlayerMorphPart> _parts;

  /// How far the opening spring has carried the surface past the top edge.
  /// The parts go with it; the page behind them stays, so no gap opens.
  double get _lift => math.min(0, window.top);

  /// How far the page's parts have come from the mini player's places to
  /// their own: none until the hand-over, then evenly with the surface.
  late final double grown =
      ((open - playerMorphHandOver) / (1 - playerMorphHandOver)).clamp(
        0.0,
        1.0,
      );

  /// How far the mini player's places have ridden with the surface's top
  /// edge: with it until the hand-over, where the page's parts leave them.
  late final Offset _ride = () {
    final ride = window.topLeft - from.card.topLeft;
    return open <= playerMorphHandOver
        ? ride
        : ride * (playerMorphHandOver / open);
  }();

  ({RenderPlayerMorphPart part, Rect place})? _partOf(PlayerMorphRole role) {
    for (final part in _parts) {
      if (part.role != role) continue;
      final place = part._place(shift);
      if (place != null) return (part: part, place: place);
    }
    return null;
  }

  late final Rect? _cover = _partOf(PlayerMorphRole.cover)?.place;

  late final _titlePart = _partOf(PlayerMorphRole.title);

  Rect? get _title => _titlePart?.place;

  /// Where a growing cover's square bottom edge stays: clear of the title,
  /// which may sit on its faded foot, until it lands.
  double _floor(Rect cover) {
    final title = _title;
    if (title == null || title.top >= cover.bottom) return cover.bottom;
    return math.min(cover.bottom, title.top) - _coverLift;
  }

  /// The cover's box, from the mini player's slot to its own [place] in step
  /// with the surface; onto its faded foot only as it lands.
  ({Rect box, double floor}) _coverBox(Rect place) {
    final start = from.cover.shift(_ride);
    final floor = _floor(place);
    final edge = lerpDouble(start.bottom, floor, grown)!;
    return (
      box: Rect.fromLTRB(
        lerpDouble(start.left, place.left, grown)!,
        lerpDouble(start.top, place.top, grown)!,
        lerpDouble(start.right, place.right, grown)!,
        lerpDouble(edge, place.bottom, math.pow(grown, 3).toDouble())!,
      ),
      floor: edge,
    );
  }

  // Several parts use the title's position in the same frame. Resolve each
  // bend once, including the small steps of a finger turning the drag back.
  static const _ease = MotionCubic(Curves.easeInOut);

  double _step(double from, double to) => _ease.transform(
    ((grown - from * _tuckBy) / ((to - from) * _tuckBy)).clamp(0.0, 1.0),
  );

  late final _down = _step(0, .6);
  late final _across = _step(.3, 1);

  /// Where the title [part] at [place] is drawn, and how large: beside the
  /// cover as in the mini player, then under it as it grows.
  ({double left, double top, double scale}) _titleSpot(
    RenderPlayerMorphPart part,
    Rect place,
  ) {
    final own = part._fontSize > 0 ? part._fontSize : place.height;
    final mini =
        from.title ??
        (
          bounds: Rect.fromLTWH(
            from.cover.right + 12,
            from.cover.top + 2,
            0,
            0,
          ),
          fontSize: own * 0.67,
          baseline: (part._baseline ?? own) * 0.67,
          artist: null,
        );
    final small = (mini.fontSize / own).clamp(0.2, 1.0);
    final scale = lerpDouble(small, 1, grown)!;
    final width = place.width * scale;
    // Its first line sits on the mini player's baseline.
    final baseline = part._baseline;
    final lineUp = baseline == null ? 0.0 : mini.baseline - baseline * small;
    final start = mini.bounds.shift(_ride);
    final rtl = part._textDirection == TextDirection.rtl;
    final edge = rtl
        ? lerpDouble(start.right, place.right, grown)!
        : lerpDouble(start.left, place.left, grown)!;
    final coverPlace = _cover;
    if (coverPlace == null) {
      return (
        left: rtl ? edge - width : edge,
        top: lerpDouble(start.top + lineUp, place.top, grown)!,
        scale: scale,
      );
    }
    final slot = from.cover.shift(_ride);
    final cover = _coverBox(coverPlace);
    // From beside the cover to under it over the first part of the way:
    // down past its edge first, then across under it.
    final beside = cover.box.top + start.top + lineUp - slot.top;
    final gap = place.top - _floor(coverPlace);
    final below = cover.floor + lerpDouble(_coverLift, gap, grown)!;
    final aside = rtl
        ? cover.box.left - (slot.left - start.right)
        : cover.box.right + (start.left - slot.right);
    final side = lerpDouble(aside, edge, _across)!;
    return (
      left: rtl ? side - width : side,
      top: lerpDouble(beside, below, _down)!,
      scale: scale,
    );
  }

  /// How far the artist has come from the mini player's line to its own:
  /// early, to clear the place a title's second line fades in at.
  late final double _artistStep = _ease.transform(
    (grown / 0.4).clamp(0.0, 1.0),
  );

  /// How much a title's second line shows, once the artist has cleared it.
  late final double _secondLine = from.title?.artist == null
      ? ((open - playerMorphHandOver) / 0.14).clamp(0.0, 1.0)
      : ((grown - 0.24) / 0.14).clamp(0.0, 1.0);

  /// How far below its place the band is drawn: just under the title as it
  /// is drawn, else just under the mini player's row.
  late final double _bandDrop = () {
    final part = _titlePart?.part;
    final place = _title;
    if (part != null && place != null) {
      final spot = _titleSpot(part, place);
      return spot.top + place.height * spot.scale - place.bottom;
    }
    double? top;
    for (final part in _parts) {
      if (part.role != PlayerMorphRole.band) continue;
      final place = part._place(shift);
      if (place == null) continue;
      top = top == null ? place.top : math.min(top, place.top);
    }
    return top == null
        ? 0.0
        : math.max(0.0, window.top + from.card.height - top);
  }();
}

/// How far into its growth the title has gone from beside the cover to
/// under it.
const _tuckBy = 0.25;

/// How far a growing cover's square edge stays above a title on its faded
/// foot until it lands, and the gap under a cover still small.
const _coverLift = 12.0;

/// How a part is drawn in one frame: moved and scaled by [transform], in
/// its own coordinates, clipped to [clip] and faded to [opacity]. Below
/// [split], in its own coordinates, it is faded further to [rest].
class _Look {
  const _Look(
    this.transform, {
    this.clip,
    this.opacity = 1,
    this.split,
    this.rest = 1,
  });

  final Matrix4 transform;
  final RRect? clip;
  final double opacity;
  final double? split;
  final double rest;

  _Look lifted(double by) => by == 0
      ? this
      : _Look(
          Matrix4.translationValues(0, by, 0)..multiply(transform),
          clip: clip?.shift(Offset(0, by)),
          opacity: opacity,
          split: split,
          rest: rest,
        );
}

/// A part of the phone player that moves on its own while the player grows
/// out of the mini player ([PlayerMorphRole]). Elsewhere, and once open, it
/// draws its child as it is. It only paints: nothing is built or laid out
/// again on a frame of the motion.
class PlayerMorphPart extends SingleChildRenderObjectWidget {
  const PlayerMorphPart({
    super.key,
    required this.role,
    this.fontSize = 0,
    super.child,
  });

  final PlayerMorphRole role;

  /// The title's or the artist's font size, as drawn: the mini player's
  /// lines are drawn with this part's text scaled to their size.
  final double fontSize;

  NowPlayingRoute? _routeOf(BuildContext context) =>
      playerGrowsByParts(context) ? NowPlayingRoute.maybeOf(context) : null;

  /// The root overlay, in whose units the route lays its frames out: a
  /// scaled interface draws them larger or smaller in the window.
  RenderBox? _pageOf(BuildContext context) {
    final box = Navigator.maybeOf(
      context,
      rootNavigator: true,
    )?.overlay?.context.findRenderObject();
    return box is RenderBox ? box : null;
  }

  @override
  RenderPlayerMorphPart createRenderObject(BuildContext context) =>
      RenderPlayerMorphPart(
        role: role,
        fontSize: fontSize,
        route: _routeOf(context),
        page: _pageOf(context),
        textDirection: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPlayerMorphPart renderObject,
  ) {
    renderObject
      ..role = role
      ..fontSize = fontSize
      ..route = _routeOf(context)
      ..page = _pageOf(context)
      ..textDirection = Directionality.of(context);
  }
}

/// The parts drawn in each player route, which it repaints as it moves.
final _partsOf = Expando<Set<RenderPlayerMorphPart>>('player morph parts');

Set<RenderPlayerMorphPart> playerMorphParts(NowPlayingRoute route) =>
    _partsOf[route] ??= <RenderPlayerMorphPart>{};

class RenderPlayerMorphPart extends RenderProxyBox {
  RenderPlayerMorphPart({
    required PlayerMorphRole role,
    required double fontSize,
    required NowPlayingRoute? route,
    required RenderBox? page,
    required TextDirection textDirection,
  }) : _role = role,
       _fontSize = fontSize,
       _route = route,
       _page = page,
       _textDirection = textDirection;

  PlayerMorphRole get role => _role;
  PlayerMorphRole _role;
  set role(PlayerMorphRole value) {
    if (value == _role) return;
    _role = value;
    markNeedsPaint();
  }

  double _fontSize;
  set fontSize(double value) {
    if (value == _fontSize) return;
    _fontSize = value;
    markNeedsPaint();
  }

  /// The box the route's frames are laid out in, where this part's place is
  /// measured: the window's pixels differ under a scaled interface.
  RenderBox? _page;
  set page(RenderBox? value) {
    if (value == _page) return;
    _page = value;
    markNeedsPaint();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsPaint();
  }

  NowPlayingRoute? _route;
  set route(NowPlayingRoute? value) {
    if (value == _route) return;
    if (attached) _leave();
    _route = value;
    if (attached) _join();
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  void _join() {
    if (_route case final route?) playerMorphParts(route).add(this);
  }

  void _leave() {
    if (_route case final route?) playerMorphParts(route).remove(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _join();
    // Moved out of the drag preview, where the frame's end cannot reach it.
    if (_look != null) markNeedsPaint();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    _clipLayer.layer = null;
    _opacityLayer.layer = null;
    _maskLayer.layer = null;
    super.dispose();
  }

  // A part that can move keeps its own layers, so the clips around it do
  // not flatten it into their canvas mid-motion.
  @override
  bool get alwaysNeedsCompositing => _route != null && child != null;

  final _transformLayer = LayerHandle<TransformLayer>();
  final _clipLayer = LayerHandle<ClipRRectLayer>();
  final _opacityLayer = LayerHandle<OpacityLayer>();
  final _maskLayer = LayerHandle<ShaderMaskLayer>();

  /// How this part was last drawn, for hit tests and transforms.
  _Look? _look;

  /// How much of this part the last frame showed, above its [_Look.split].
  @visibleForTesting
  double get shown => _look?.opacity ?? 1;

  /// How much of it the last frame showed below its [_Look.split].
  @visibleForTesting
  double get rest => _look?.rest ?? 1;

  /// A title's first baseline in its own coordinates, read as it paints.
  double? _baseline;

  /// From this part's own coordinates to the page's.
  Matrix4? _toPage(double shift) {
    if (!attached || !hasSize) return null;
    final page = _page;
    final transform = getTransformTo(
      page != null && page.attached ? page : null,
    );
    if (shift == 0) return transform;
    return Matrix4.translationValues(0, -shift, 0)..multiply(transform);
  }

  /// Where this part is drawn in the page, without its own motion.
  Rect? _place(double shift) {
    final toPage = _toPage(shift);
    if (toPage == null) return null;
    return MatrixUtils.transformRect(toPage, Offset.zero & size);
  }

  /// The title part around this one, whose motion the lines inside it share.
  RenderPlayerMorphPart? get _block {
    for (var node = parent; node != null; node = node.parent) {
      if (node is RenderPlayerMorphPart) {
        return node.role == PlayerMorphRole.title ? node : null;
      }
    }
    return null;
  }

  /// The first line of text under this part: its baseline in [target].
  double? _firstBaseline(RenderObject target) {
    RenderParagraph? line;
    void visit(RenderObject node) {
      if (line != null) return;
      if (node is RenderParagraph) {
        line = node;
      } else {
        node.visitChildren(visit);
      }
    }

    visitChildren(visit);
    final text = line;
    if (text == null || !text.hasSize) return null;
    final baseline = text.getDryBaseline(
      text.constraints,
      TextBaseline.alphabetic,
    );
    if (baseline == null) return null;
    return MatrixUtils.transformPoint(
      text.getTransformTo(target),
      Offset(0, baseline),
    ).dy;
  }

  /// The title's lines, in the block's motion: the second one fades in.
  _Look? _linesLook(PlayerMorphFrame frame) {
    final self = child;
    if (self == null) return null;
    final baseline = _firstBaseline(self);
    return _Look(
      Matrix4.identity(),
      split: baseline == null ? null : baseline + _fontSize * 0.3,
      rest: frame._secondLine,
    );
  }

  /// The artist, from the mini player's line to its own under the title. It
  /// is drawn inside the moving title block, so only the difference is here.
  _Look? _artistLook(PlayerMorphFrame frame) {
    final block = _block;
    final within = block?.child;
    final self = child;
    final mini = frame.from.title?.artist;
    if (block == null || within == null || self == null) return null;
    final place = block._place(frame.shift);
    final title = block._firstBaseline(within);
    final own = _firstBaseline(self);
    if (mini == null || place == null || title == null || own == null) {
      // Nothing to come from: it fades in once the copy has gone.
      return _Look(Matrix4.identity(), opacity: frame._secondLine);
    }
    final spot = frame._titleSpot(block, place).scale;
    final top = getTransformTo(within).getTranslation().y;
    final small = _fontSize > 0 ? mini.fontSize / _fontSize : 1.0;
    final scale = lerpDouble(small, 1, frame.grown)! / spot;
    final gap = lerpDouble(
      mini.gap / spot,
      top + own - title,
      frame._artistStep,
    )!;
    final edge = _textDirection == TextDirection.rtl ? size.width : 0.0;
    return _Look(
      Matrix4.translationValues(
        edge * (1 - scale),
        title + gap - top - own * scale,
        0,
      )..scaleByDouble(scale, scale, 1, 1),
    );
  }

  _Look? _lookIn(PlayerMorphFrame frame) {
    if (_role == PlayerMorphRole.titleLines) return _linesLook(frame);
    if (_role == PlayerMorphRole.artist) return _artistLook(frame);
    final toPage = _toPage(frame.shift);
    if (toPage == null) return null;
    final origin = MatrixUtils.getAsTranslation(toPage);
    final place = origin == null
        ? MatrixUtils.transformRect(toPage, Offset.zero & size)
        : origin & size;
    if (place.isEmpty) return null;
    // Worked out in page units from the place's top left corner.
    final look = switch (_role) {
      PlayerMorphRole.cover => _coverLook(frame, place),
      PlayerMorphRole.title => _titleLook(frame, place),
      PlayerMorphRole.band => _bandLook(frame, place),
      PlayerMorphRole.topBar => _Look(
        Matrix4.translationValues(0, math.max(0, frame.window.top), 0),
        opacity: ((frame.open - 0.5) / 0.4).clamp(0.0, 1.0),
      ),
      PlayerMorphRole.page => _Look(
        Matrix4.translationValues(0, math.max(0, frame.window.top), 0),
        opacity: ((frame.open - 0.06) / playerMorphHandOver).clamp(0.0, 1.0),
      ),
      PlayerMorphRole.titleLines ||
      PlayerMorphRole.artist => _Look(Matrix4.identity()),
    }.lifted(frame._lift);
    // With only a translation, page and part already share the same units.
    if (origin != null) return look;
    // Then in this part's own units, as a cover drawn smaller while paused.
    final toPlace = Matrix4.translationValues(-place.left, -place.top, 0)
      ..multiply(toPage);
    final fromPlace = Matrix4.tryInvert(toPlace);
    if (fromPlace == null) return null;
    final clip = look.clip;
    return _Look(
      fromPlace.clone()
        ..multiply(look.transform)
        ..multiply(toPlace),
      clip: clip == null
          ? null
          : RRect.fromRectAndRadius(
              MatrixUtils.transformRect(fromPlace, clip.outerRect),
              Radius.circular(clip.tlRadiusX / toPlace.getMaxScaleOnAxis()),
            ),
      opacity: look.opacity,
      split: look.split,
      rest: look.rest,
    );
  }

  _Look _coverLook(PlayerMorphFrame frame, Rect place) {
    final shown = frame._coverBox(place).box;
    final grown = frame.grown;
    // The page's own cover fills the shown box, from its top: a cover across
    // the page keeps its crop, and its faded foot stays below the box.
    final scale = math.max(
      shown.width / place.width,
      shown.height / place.height,
    );
    final left = shown.center.dx - place.width * scale / 2;
    final transform = Matrix4.translationValues(
      left - place.left,
      shown.top - place.top,
      0,
    )..scaleByDouble(scale, scale, 1, 1);
    final radius = frame.from.coverRadius * (1 - grown);
    return _Look(
      transform,
      clip: RRect.fromRectAndRadius(
        shown.shift(-place.topLeft),
        Radius.circular(radius),
      ),
      opacity: frame.handedOver ? 1 : 0,
    );
  }

  _Look _titleLook(PlayerMorphFrame frame, Rect place) {
    final spot = frame._titleSpot(this, place);
    return _Look(
      Matrix4.translationValues(spot.left - place.left, spot.top - place.top, 0)
        ..scaleByDouble(spot.scale, spot.scale, 1, 1),
      opacity: frame.handedOver ? 1 : 0,
    );
  }

  /// Under the title, and folding away as it slides under the surface's
  /// bottom edge: the lowest part first.
  _Look _bandLook(PlayerMorphFrame frame, Rect place) {
    final drop = frame._bandDrop;
    final top = place.top + drop;
    final inside = (frame.window.bottom - top) / place.height;
    if (!frame.closing) {
      return _Look(
        Matrix4.translationValues(0, drop, 0),
        opacity: inside.clamp(0.0, 1.0),
      );
    }
    // Shrinking, a row is gone before the edge reaches its foot, so no
    // control is seen cut; over its height, or the room it had under it.
    final room = (_page?.size.height ?? frame.window.bottom) - place.bottom;
    final clear = frame.window.bottom - (top + place.height);
    // Without a bottom inset the footer rests on the edge. Fit it below
    // its own top clip as the controls close the gap in MaterialPlayerLayout.
    const footerGap = 8.0;
    if (room.abs() < 0.01 && clear > -footerGap) {
      final scale = ((frame.window.bottom - place.top) / place.height).clamp(
        0.0,
        1.0,
      );
      return _Look(
        Matrix4.translationValues(place.width * (1 - scale) / 2, 0, 0)
          ..scaleByDouble(scale, scale, 1, 1),
        opacity: (1 + clear / footerGap).clamp(0.0, 1.0),
      );
    }
    final span = math.max(1.0, math.min(place.height, room));
    return _Look(
      Matrix4.translationValues(0, drop, 0),
      opacity: (clear / span).clamp(0.0, 1.0),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final frame = _route?.morphFrame;
    if (frame != null && _role == PlayerMorphRole.title) {
      _baseline = child?.getDistanceToBaseline(
        TextBaseline.alphabetic,
        onlyReal: true,
      );
    }
    final look = frame == null || child == null ? null : _lookIn(frame);
    _look = look;
    if (look == null || look.opacity <= 0) {
      _transformLayer.layer = null;
      _clipLayer.layer = null;
      _opacityLayer.layer = null;
      _maskLayer.layer = null;
      if (look == null) super.paint(context, offset);
      return;
    }

    void masked(PaintingContext context, Offset offset) {
      final split = look.split;
      if (split == null || look.rest >= 1) {
        _maskLayer.layer = null;
        super.paint(context, offset);
        return;
      }
      // Wide of the box, for any ink drawn past it.
      final bounds = (offset & size).inflate(size.height);
      final edge = (split + size.height) / bounds.height;
      final layer = _maskLayer.layer ??= ShaderMaskLayer();
      layer
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [edge, edge],
          colors: [
            Colors.white,
            Colors.white.withValues(alpha: look.rest),
          ],
        ).createShader(Offset.zero & bounds.size)
        ..maskRect = bounds
        ..blendMode = BlendMode.dstIn;
      context.pushLayer(layer, super.paint, offset, childPaintBounds: bounds);
    }

    void moved(PaintingContext context, Offset offset) {
      _transformLayer.layer = context.pushTransform(
        needsCompositing,
        offset,
        look.transform,
        masked,
        oldLayer: _transformLayer.layer,
      );
    }

    void clipped(PaintingContext context, Offset offset) {
      final clip = look.clip;
      if (clip == null) {
        _clipLayer.layer = null;
        moved(context, offset);
        return;
      }
      _clipLayer.layer = context.pushClipRRect(
        needsCompositing,
        offset,
        clip.outerRect,
        clip,
        moved,
        oldLayer: _clipLayer.layer,
      );
    }

    if (look.opacity >= 1) {
      _opacityLayer.layer = null;
      clipped(context, offset);
    } else {
      _opacityLayer.layer = context.pushOpacity(
        offset,
        (look.opacity * 255).round(),
        clipped,
        oldLayer: _opacityLayer.layer,
      );
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_look case final look?) transform.multiply(look.transform);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final look = _look;
    if (look == null) {
      return super.hitTestChildren(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: look.transform,
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }
}
