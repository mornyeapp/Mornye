import 'dart:async' show scheduleMicrotask;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/physics.dart'
    show Simulation, SpringSimulation, Tolerance;
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/services/app_orientation.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart'
    show PageScalePolicy, canFinishBackSwipe;
import 'package:mornye/widgets/player_drag_region.dart';

/// Hero tag shared by the mini player artwork and the full player artwork so
/// the cover visually expands when the player opens.
const kNowPlayingArtworkHeroTag = 'now-playing-artwork';

/// The floating card a Material phone's player grows out of and shrinks
/// back into: its corner, its fill and its cover's corner.
typedef MiniPlayerCard = ({double radius, Color fill, double coverRadius});

/// How far a flying player cover is from the mini player's end (0) to the
/// player's own (1), for a cover that rounds or scales itself as it flies.
class PlayerCoverFlight extends InheritedWidget {
  const PlayerCoverFlight({
    super.key,
    required this.toPlayer,
    required super.child,
  });

  final double toPlayer;

  /// The shuttle keeps the same cover for its whole flight. Only the part
  /// changing size inside it needs to follow [toPlayerOf] frame by frame.
  static bool active(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlayerCoverFlight>() != null;

  /// Null outside a flight.
  static double? toPlayerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerCoverFlight>()?.toPlayer;

  @override
  bool updateShouldNotify(PlayerCoverFlight oldWidget) =>
      toPlayer != oldWidget.toPlayer;
}

/// The Material cover flight, in step with the player's surface: its Heroes
/// fly on the route's own time and the route says how far the surface is.
class PlayerCoverRectTween extends RectTween {
  PlayerCoverRectTween._(
    this._route, {
    required bool landing,
    super.begin,
    super.end,
  }) : _landing = landing;

  final NowPlayingRoute _route;

  /// Onto the mini player, rather than out of it.
  final bool _landing;

  // A Tween skips lerp at either end; the route decides there too.
  @override
  Rect? transform(double t) => lerp(t);

  @override
  Rect? lerp(double t) => _landing
      ? _route._landingRect(begin, end, t)
      : _route._openingRect(begin, end, t);
}

/// Slide-up route for the full player. Supports live drag-to-dismiss: the
/// page follows the finger (via [startDrag]/[updateDrag]/[endDrag]) and
/// settles open or pops based on release position and velocity. Either way
/// a spring finishes the move from the finger's velocity.
///
/// With [morph], the player instead grows out of the mini player's bounds
/// and shrinks back into them on close, and Android's predictive back
/// previews that shrink.
class NowPlayingRoute extends PageRoute<void> with SteadyStartRoute<void> {
  NowPlayingRoute({
    required this.child,
    this.miniPlayerGeometry,
    this.morph,
    this.initialOpenProgress = 0,
    this.initialOpenVelocity = 0,
    this.miniPlayerHeader,
    this.openingCover,
    this.dragPage,
    this.miniPlayerCard,
    this.miniPlayerTitle,
  }) : super(
         fullscreenDialog: true,
         settings: const RouteSettings(name: fullPlayerRouteName),
       );

  final Widget child;

  /// The footer, the artwork and the route all drive the same player.
  final verticalDrags = PlayerDragGroup();

  /// Read at dismissal so rotation and collapsing navigation cannot leave a
  /// stale destination from when the player was opened.
  final ({Rect surface, Rect artwork})? Function()? miniPlayerGeometry;

  /// The mini player's title line, which a phone player's title is carried
  /// from and back to.
  final MiniPlayerTitle? Function()? miniPlayerTitle;

  /// The Material opening motion. A zero duration (reduced motion) opens
  /// and closes at once. Null keeps the slide up and, for Mornye, the
  /// shrink on close.
  final AppMotionSpec? morph;

  /// Starting progress when handed off from an interactive upward drag on the
  /// mini player (0 opens normally from rest; > 0 continues on a spring from
  /// that linear progress without a jump).
  final double initialOpenProgress;

  /// Finger release velocity in controller units per second for an
  /// [initialOpenProgress] handoff.
  final double initialOpenVelocity;

  /// Collapsed Material mini player content that rides the growing surface's
  /// top edge while fading out during the first frames (and back in on close).
  final WidgetBuilder? miniPlayerHeader;

  // The header follows its own dependencies. Moving it or fading its
  // buttons does not rebuild the artwork, title and controls.
  late final _header = Builder(builder: miniPlayerHeader!);

  /// The Mornye cover that rises out of the mini player's onto the page's
  /// own as the player grows, once the page's resting cover is known.
  final WidgetBuilder? openingCover;
  // The flight changes the clip and bounds, not the image. Let the cover
  // follow its own dependencies just like the handover header.
  late final _risingCover = Builder(builder: openingCover!);

  /// The page a Mornye drag up drew, where no cover rises: it fades over
  /// the player's own once let go, so the cover never leaves the screen.
  final Widget? dragPage;
  bool get _fadesDragPage =>
      dragPage != null &&
      (_fromPreview && _openFrom != null || _dismissHandoff != null);

  /// The Material phone's floating card: the surface starts and ends in its
  /// corner and fill, and the flying cover lands in its cover's corner. Asked
  /// each time, as the player may close into a song's row instead.
  final MiniPlayerCard Function()? miniPlayerCard;

  /// Where [openingCover] lands, while it rises.
  Rect? _openCoverTo;

  /// The shadow under the Mornye player's square cover, which the rising
  /// cover takes on as it goes.
  static const coverShadow = BoxShadow(
    color: Color(0x40000000),
    blurRadius: 28,
    offset: Offset(0, 16),
  );

  bool get _coverRises =>
      _openCoverTo != null &&
      _openFrom != null &&
      (_openLinear || controller?.status == AnimationStatus.forward) &&
      (controller?.value ?? 1) < 1;

  /// How far a full predictive back swipe shrinks the player toward the
  /// mini player before the person lets go.
  static const _backGesturePreview = 0.25;

  /// The growing surface is solid once a fifth of the way open, and the
  /// player's content shows from a quarter of the way.
  static const _solidBy = 0.2;
  static const _contentFrom = 0.25;

  /// The furthest a drag on the mini player may open the player before it
  /// is let go.
  static const maxHandoffProgress = 0.95;

  /// Points per second of a let-go finger that carry the player on, open or
  /// shut, however short the drag was.
  static const flickSpeed = 300.0;

  /// How much of the bar's copy still shows on a surface [open] this far.
  /// The drag preview and the route that takes it over share it.
  static double handoverBarOpacity(double open) =>
      (1 - open / _contentFrom).clamp(0.0, 1.0);

  /// A phone's copy of the mini player's buttons, and the card's fill over
  /// the page, at [open]: whole near the bar, gone by the hand-over.
  static double partsCopyOpacity(double open) =>
      ((playerMorphHandOver - open) / 0.14).clamp(0.0, 1.0);

  /// How much of a floating card's fill a surface [open] this far still
  /// wears over the player's page: all of it until the surface is solid,
  /// none once the content is well in. The drag preview shares it.
  static double cardFill(double open) =>
      (1 - (open - _solidBy) / _cardFillSpan).clamp(0.0, 1.0);

  static const _cardFillSpan = 0.2;

  /// Where the Mornye player last drew its square cover at rest, and on what
  /// size of page: a drag up the mini player carries its cover there.
  static ({Size size, Rect bounds})? _restingCover;

  /// The player's resting cover on a page of [size], when it is known.
  static Rect? restingCoverFor(Size size) =>
      _restingCover?.size == size ? _restingCover!.bounds : null;

  @visibleForTesting
  static set debugRestingCover(({Size size, Rect bounds})? value) =>
      _restingCover = value;

  void _noteRestingCover() {
    final size = _overlaySize;
    final cover = readArtwork?.call();
    if (size == null ||
        cover == null ||
        cover.fullBleed ||
        !(controller?.isCompleted ?? false) ||
        // The lyrics and queue pages' small cover is not where it opens.
        cover.bounds.width < size.width / 2) {
      return;
    }
    _restingCover = (size: size, bounds: cover.bounds);
  }

  /// The cover flight of a player that grows out of the mini player, for
  /// the player's own Hero. Null keeps the default flight.
  static CreateRectTween? coverFlightOf(BuildContext context) {
    final route = routeOf(context);
    if (route is! NowPlayingRoute || route.morph == null) return null;
    return (begin, end) =>
        PlayerCoverRectTween._(route, landing: false, begin: begin, end: end);
  }

  /// The mini player's half of the Material cover flight: onto it from the
  /// player that is shrinking into it, else on the usual Material arc.
  static Tween<Rect?> landingFlight(Rect? begin, Rect? end) {
    final route = _shrinking;
    return route == null
        ? MaterialRectArcTween(begin: begin, end: end)
        : PlayerCoverRectTween._(route, landing: true, begin: begin, end: end);
  }

  /// Both ways the Material cover flight shows the player's own cover, at
  /// its resolution and crop, never the mini player's small one enlarged.
  static Widget coverShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    final push = direction == HeroFlightDirection.push;
    final player = push ? toHeroContext : fromHeroContext;
    final hero = player.widget as Hero;
    final cover = hero.child;
    final card = player
        .getInheritedWidgetOfExactType<_NowPlayingRouteScope>()
        ?.route
        .miniPlayerCard
        ?.call();
    final playerSize = _sizeOf(player);
    final miniSize = _sizeOf(push ? fromHeroContext : toHeroContext);
    if (card == null || playerSize == null || miniSize == null) return cover;
    final shuttle = _CardCoverShuttle(
      playerSize: playerSize,
      miniSize: miniSize,
      radius: card.coverRadius,
      child: cover,
    );
    final route = maybeOf(player);
    if (!push || route == null) return shuttle;
    return FadeTransition(
      opacity: animation.drive(
        _FlightOpacity(route, lands: hero.placeholderBuilder == landingCover),
      ),
      child: shuttle,
    );
  }

  /// What a page shows in place of its cover while that flies. The flying
  /// one lies over the page's bar, so it gives way to the page's own, under
  /// the bar, as soon as it is as good as there.
  static Widget landingCover(BuildContext context, Size size, Widget child) {
    final route = routeOf(context);
    final animation = route?.animation;
    return SizedBox.fromSize(
      size: size,
      child: route is! NowPlayingRoute || animation == null
          ? null
          : AnimatedBuilder(
              animation: animation,
              child: TickerMode(enabled: false, child: child),
              builder: (context, child) => route._landed(animation.value) > 0
                  ? child!
                  : const SizedBox.shrink(),
            ),
    );
  }

  /// How far the flying cover has given way at [value] of the opening.
  double _landed(double value) =>
      morph == null ||
          _dismissTarget != null ||
          controller?.status != AnimationStatus.forward
      ? 0
      : ((_openingGeometry(value) - 0.98) / 0.018).clamp(0.0, 1.0);

  /// How much of the flying cover shows at [value] of the opening. A drag
  /// preview has let the bar's cover go, so it comes back with the content.
  double _carried(double value) {
    if (_dismissHandoff case final handoff?) {
      return handoff.cover + (1 - handoff.cover) * _dismissProgress;
    }
    if (!_fromPreview) return 1;
    // Pulling back past the handoff restores the bar's copy, whose cover
    // slot is filled by this Hero until it lands.
    final left = handoverBarOpacity(
      _openValue(value).clamp(0.0, _previewStart),
    );
    return left + (1 - left) * (_previewTime(value) / 0.25).clamp(0.0, 1.0);
  }

  /// Read as a flight starts, while both covers are still laid out.
  static Size? _sizeOf(BuildContext context) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : null;
  }

  /// The player whose surface is shrinking into the mini player.
  static NowPlayingRoute? _shrinking;

  /// The player route whose page holds [context]. Unlike [ModalRoute.of], it
  /// does not rebuild [context] when a sheet or menu opens over the player.
  static NowPlayingRoute? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_NowPlayingRouteScope>()
      ?.route;

  /// Whether this player grows out of a floating mini player part by part
  /// ([PlayerMorphPart]), as on a phone held upright.
  bool morphsParts(BuildContext context) =>
      morph != null &&
      miniPlayerGeometry != null &&
      miniPlayerCard != null &&
      playerMorphsParts(context);

  /// [maybeOf], or else the [ModalRoute] of [context], such as the embedded
  /// desktop player's.
  static ModalRoute<Object?>? routeOf(BuildContext context) =>
      maybeOf(context) ?? ModalRoute.of(context);

  /// True while a player route is on its way open or closed, a held drag
  /// included. The page under it is drawn as one picture meanwhile.
  static final ValueNotifier<bool> moving = ValueNotifier(false);

  /// True while a closing player flies its cover onto the mini player, which
  /// hides its own until that cover lands.
  static final ValueNotifier<bool> coverLanding = ValueNotifier(false);

  /// How far, in points, a player dragged shut has carried the mini player
  /// past its resting place. The bar draws itself that much lower.
  static final ValueNotifier<double> landingDip = ValueNotifier(0);

  /// How far open a phone player growing out of its mini player is drawn,
  /// so the page behind recedes in step; 0 for every other player.
  static final ValueNotifier<double> growth = ValueNotifier(0);

  /// The mini player's bounds while the player grows out of them.
  ({Rect surface, Rect artwork})? _openFrom;
  MiniPlayerTitle? _openTitle;
  Size? _openSize;

  /// Where a phone player's parts are this frame, while it grows or shrinks.
  PlayerMorphFrame? get morphFrame => _morphFrame;
  PlayerMorphFrame? _morphFrame;
  _PlayerBackGesture? _backGesture;
  bool _backGestureActive = false;
  ({Rect bounds, Widget child, bool fullBleed})? Function()? readArtwork;

  /// How much of its own cover the page shows while the route's copy is on
  /// its way to the mini player. A card cover is the copy from the start. A
  /// full bleed cover stays until the page starts to fade ([_coverSwap]):
  /// the copy is narrower at once and would bare the page beside it.
  double get pageArtworkOpacity => switch (_dismissArtwork?.fullBleed) {
    // The route's copy is rising onto it.
    null when _coverRises => 0,
    null => 1,
    false => 0,
    true => 1 - _coverSwap.transform(_dismissProgress),
  };

  /// How far the surface has closed onto the mini player.
  double get _dismissProgress =>
      (1 - (animation?.value ?? 1) / _dismissStartValue).clamp(0.0, 1.0);
  ({Rect surface, Rect artwork})? _dismissTarget;
  ({Rect bounds, Widget child, bool fullBleed})? _dismissArtwork;
  Rect? _dismissStart;

  /// How far below its place a page dragged down was when let go: a phone
  /// player's parts carry it as they shrink.
  double _dismissShift = 0;
  Size? _dismissSize;
  double _dismissStartValue = 1;

  /// How far down the surface's top edge travels to the mini player.
  double _dismissTravel = 0;

  /// A drag closed the player, which then lands with a bounce.
  bool _draggedShut = false;
  _SurfaceSimulation? _landing;
  _SurfaceSimulation? _opening;

  /// The surface and the Hero can be past the top at dismissal. Only the
  /// page's contents, corners and opacity stop at fully open.
  double _dismissGeometry = 1;
  double get _dismissOpen => _dismissGeometry.clamp(0.0, 1.0);

  /// How much of the preview the player had taken over when closed early.
  ({double content, double cover})? _dismissHandoff;

  /// The corner the surface had when its dismissal began.
  double _dismissRadius = 0;

  bool _interactiveTransition = false;
  bool _openLinear = false;
  double _openFromProgress = 0;
  double _previewStart = 0;
  int _dragGeneration = 0;

  /// A finger holds a player growing out of the mini player, or a phone
  /// player that also shrinks part by part when dragged from rest.
  bool _morphDrag = false;
  bool _draggingParts = false;
  bool _draggingHero = false;
  double _morphTravel = 1;

  // The surface can pass the top before the route clock reaches its end.
  // Keep that clock in flight and limit further travel to the caught edge.
  ({double edge, double scale})? _overshoot;

  /// The page, which a phone's drag preview shows before this route is
  /// pushed and hands over by this key once the route shows.
  final _pageKey = GlobalKey(debugLabel: 'NowPlayingRoute page');
  bool _pageLent = false;

  /// Whether a phone's page shows its own cover and title instead of the
  /// mini player copy's ([playerMorphHandOver]).
  bool _handedOver = false;

  /// Hands over at [open], and back a little below it, so a finger held
  /// there does not flicker between the two.
  bool _handOver(double open) => _handedOver = _handedOver
      ? open > playerMorphHandOver - 0.01
      : open >= playerMorphHandOver;

  /// Where the drag preview was let go, which the opening carries on from.
  double? _dragProgress;
  double _dragVelocity = 0;

  /// How far open the drag preview draws the player: the finger's value,
  /// then this route's opening once pushed.
  ProxyAnimation? _previewOpen;

  /// Whether the preview shows; one built ahead ([dragPreview]) waits.
  final _previewShown = ValueNotifier(true);

  /// Where the preview grows from.
  ({Rect surface, Rect artwork})? _previewFrom;
  PlayerMorphOrigin? _previewOrigin;

  /// Whether the preview draws a tapped opening, on the route's own curve.
  bool _previewTapped = false;

  /// Takes the drag preview away as this route shows the page itself.
  VoidCallback? _previewDone;

  double _openValue(double t) =>
      _openFromProgress + ((_overshoot?.scale ?? 1) - _openFromProgress) * t;

  bool get _fromPreview => _openLinear && _previewStart > 0;

  /// Catching a growing player gives the controller the whole distance to
  /// the bar. Its fades still start where the preview handed it over.
  double _previewTime(double t) => _openFromProgress > 0 || _previewStart == 0
      ? t
      : ((t - _previewStart) / (1 - _previewStart)).clamp(0.0, 1.0);

  double _handoffShown(double t) =>
      _dismissHandoff?.content ??
      (_fromPreview ? (_previewTime(t) / 0.5).clamp(0.0, 1.0) : 1);

  static final _slideCurveTween = CurveTween(
    curve: Easing.emphasizedDecelerate,
  );
  static final _slidePositionTween = Tween<Offset>(
    begin: const Offset(0, 1),
    end: Offset.zero,
  );
  Animation<double>? _cachedSlideSource;
  Animation<double>? _cachedCurvedSlide;
  Animation<Offset>? _cachedDirectSlidePosition;
  Animation<Offset>? _cachedCurvedSlidePosition;
  Animation<Offset>? _cachedHandoffSlidePosition;
  double _cachedHandoffFrom = -1;

  void _ensureSlideAnimations(Animation<double> animation) {
    if (!identical(_cachedSlideSource, animation)) {
      _cachedSlideSource = animation;
      final curved = animation.drive(_slideCurveTween);
      _cachedCurvedSlide = curved;
      _cachedDirectSlidePosition = animation.drive(_slidePositionTween);
      _cachedCurvedSlidePosition = curved.drive(_slidePositionTween);
      _cachedHandoffFrom = -1;
    }
    if (_openFromProgress > 0 && _cachedHandoffFrom != _openFromProgress) {
      _cachedHandoffFrom = _openFromProgress;
      _cachedHandoffSlidePosition = animation.drive(
        Tween<Offset>(
          begin: Offset(0, 1 - _openFromProgress),
          end: Offset.zero,
        ),
      );
    }
  }

  /// The finger's speed when the last drag was let go, in controller units
  /// a second (positive opens). The spring that finishes the move starts
  /// from it, once.
  double _releaseVelocity = 0;

  double _takeReleaseVelocity() {
    final velocity = _releaseVelocity;
    _releaseVelocity = 0;
    return velocity;
  }

  // The player paints an opaque surface over the whole screen, including the
  // status bar and bottom safe area. Once settled, the framework therefore
  // keeps the pages below offstage: their glass, marquees and tickers stop
  // compositing. Every drag or dismissal moves the animation off `completed`,
  // which makes this route translucent again before the page is exposed.
  @override
  bool get opaque => true;

  /// Overlay size when the pages below were last laid out, recorded while this
  /// route hides them. A rotation while hidden leaves their geometry stale.
  Size? _coveredOverlaySize;

  Size? get _overlaySize {
    final box = navigator?.overlay?.context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : null;
  }

  @override
  void install() {
    // The player ends editing. Clear the saved search focus too, so closing
    // the route cannot reopen the IME and shrink Home behind the bottom bar.
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context?.findAncestorStateOfType<EditableTextState>() != null) {
      focus?.unfocus();
    }
    super.install();
    animation!.addStatusListener((status) {
      _coveredOverlaySize = status.isCompleted ? _overlaySize : null;
    });
    // The controller, not [animation]: the Hero controller's measuring frame
    // shows the route offstage, where [animation] reads as completed.
    controller!.addStatusListener((status) {
      if (status.isCompleted) {
        _opening = null;
        _previewStart = 0;
        _contentStart = _contentFrom;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _noteRestingCover(),
        );
        if (_openCoverTo != null) {
          _openCoverTo = null;
          coverLanding.value = false;
        }
        // Only a handoff ends here. A drag on the open page also reaches
        // this value, under the finger, and keeps following it.
        if (!_morphDrag) {
          _openFrom = null;
          if (_openLinear) _interactiveTransition = false;
          _openLinear = false;
          _openFromProgress = 0;
        }
      }
      moving.value = status.isAnimating;
      // A finger can reach the card and turn back before letting go.
      // Keep the same linear mapping until the drag ends.
      if (status.isDismissed && !_morphDrag) {
        _openLinear = false;
        _openFromProgress = 0;
        coverLanding.value = false;
        _endLanding();
        _endShrink();
      }
    });
    controller!.addListener(_followLanding);
    if (morph != null) {
      WidgetsBinding.instance.addObserver(
        _backGesture = _PlayerBackGesture(this),
      );
    }
  }

  @override
  TickerFuture didPush() {
    // Reduced motion opens every style at once, without the slide.
    if (_reduceMotion) controller!.duration = Duration.zero;
    if (morph case final morph? when morph.duration > Duration.zero) {
      final from = miniPlayerGeometry?.call();
      if (from != null && !from.surface.isEmpty) {
        _openFrom = from;
        _openTitle = miniPlayerTitle?.call();
        _openSize = _overlaySize;
        if (openingCover != null && _openSize != null) {
          _openCoverTo = restingCoverFor(_openSize!);
          // The bar's own cover is the one on its way.
          if (_openCoverTo != null) coverLanding.value = true;
        }
      }
    }
    final handoff = _dragProgress ?? initialOpenProgress;
    if (handoff > 0 && !_reduceMotion) {
      _openFromProgress = handoff.clamp(0.0, maxHandoffProgress);
      _previewStart = _openFromProgress;
      _openLinear = true;
      _interactiveTransition = true;
      // Remap finger velocity into the controller's [0, 1] space so Hero still
      // sees initial animation.value == 0 on push while motion is identical.
      _releaseVelocity =
          (_dragProgress != null ? _dragVelocity : initialOpenVelocity) /
          (1 - _openFromProgress);
      if (miniPlayerCard != null && _openFromProgress > _contentFrom) {
        _contentStart = _openFromProgress;
      }
    }
    // A page grown under a finger stays in the drag preview, which follows
    // this opening to its end: moved over mid-motion, it would build again.
    if (_pageLent) {
      if (_openLinear) {
        _previewOpen?.parent = controller!.drive(
          Tween<double>(begin: _openFromProgress, end: 1),
        );
        controller!.addStatusListener(_lendingEnds);
      } else if (_openFrom case final from? when !_reduceMotion) {
        _previewTapped = true;
        _previewFrom = from;
        _previewOrigin = _morphOrigin(from, _openTitle, 0);
        _previewOpen?.parent = controller!.drive(
          CurveTween(curve: morph!.curve),
        );
        controller!.addStatusListener(_lendingEnds);
        // The Hero controller measures the route offstage for one frame.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _previewShown.value = true,
        );
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => _endLending());
      }
    }
    return super.didPush();
  }

  void _lendingEnds(AnimationStatus status) {
    if (status != AnimationStatus.forward) _endLending();
  }

  /// Takes the page back from the drag preview, which leaves in the same
  /// frame.
  void _endLending() {
    if (!_pageLent) return;
    controller?.removeStatusListener(_lendingEnds);
    final done = _previewDone;
    _previewDone = null;
    takePageFromPreview();
    done?.call();
  }

  @override
  void dispose() {
    _backGesture?.detach();
    if (_backGestureActive) {
      _backGestureActive = false;
      final owner = navigator;
      scheduleMicrotask(() {
        if (owner != null && owner.mounted) owner.didStopUserGesture();
      });
    }
    // A route removed while it moves never reports that it stopped.
    moving.value = false;
    coverLanding.value = false;
    if (_morphFrame != null) growth.value = 0;
    // The bar rebuilds for this, which a tree being taken down forbids.
    if (_landing != null) scheduleMicrotask(_endLanding);
    _endShrink();
    super.dispose();
  }

  void _endShrink() {
    if (identical(_shrinking, this)) _shrinking = null;
  }

  /// Lowers the mini player by as far as the closing spring has passed it.
  void _followLanding() {
    final landing = _landing;
    if (landing == null) return;
    final dip = -landing.position / _dismissStartValue * _dismissTravel;
    landingDip.value = dip > 0 ? dip : 0;
  }

  void _endLanding() {
    if (_landing == null) return;
    _landing = null;
    landingDip.value = 0;
  }

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      morph?.duration ?? MotionPace.duration(const Duration(milliseconds: 400));

  @override
  Duration get reverseTransitionDuration => morph?.duration == Duration.zero
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 300));

  /// Moves Material's full-screen slide at the stiffness of the entrance,
  /// critically damped: about 430ms.
  static final _exitSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: Springs.expressiveDefaultSpatial.stiffness,
    ratio: 1,
  );

  /// Settled once within a fraction of a pixel per screen, as [SpringCurve]
  /// judges the app's other springs.
  static const _exitTolerance = Tolerance(distance: 0.002, velocity: 0.02);

  /// Finer, as the mini player itself rides the end of a landing.
  static const _landingTolerance = Tolerance(distance: 0.0005, velocity: 0.005);

  /// Full-screen slides run directly on a spring simulation in both styles
  /// (Mornye's slow spring or Material's critically damped full-screen spring),
  /// so the controller's value is the page's position. A Mornye player that
  /// is not growing out of the bar slides that way too.
  bool get _usesSpringSlide =>
      morph == null ||
      (_openFrom == null && (navigator?.context.isMornye ?? false));

  SpringDescription _slideSpring(BuildContext? context) =>
      context != null && context.isMornye
      ? MornyeMotion.slowSpring
      : MotionPace.spring(_exitSpring);

  /// Where the page sits for a controller [value].
  double _slideAt(double value) => _openLinear
      ? _openValue(value)
      : _interactiveTransition || _usesSpringSlide
      ? value
      : Easing.emphasizedDecelerate.transform(value);

  SpringSimulation _spring(
    SpringDescription spring,
    double end,
    double velocity, {
    double? from,
  }) => SpringSimulation(
    spring,
    from ?? controller!.value,
    end,
    velocity,
    // An interrupted overshoot can itself be only a pixel or two.
    tolerance: from != null && from > 1 ? _landingTolerance : _exitTolerance,
    snapToEnd: true,
  );

  /// Full-screen slides (Mornye, or Material opened without a mini player)
  /// open and close on the style's critically damped full-screen spring, and
  /// the Material shrink on [AppMotion.shrinkSpring]. Each starts from
  /// wherever the page is and from the finger's velocity, so a released drag
  /// or back gesture carries on without a seam.
  @override
  Simulation? createSimulation({required bool forward}) {
    final velocity = _takeReleaseVelocity();
    if (_reduceMotion) return null;
    final context = navigator?.context;
    final spring = _slideSpring(context);
    if (forward) {
      if (_openLinear && morph != null) {
        final opening = _spring(
          context != null && context.isMornye
              ? MornyeMotion.standardSpring
              : AppMotion.growSpring,
          1,
          velocity,
        );
        if (context != null && !context.isMornye && _openFrom != null) {
          return _opening = _SurfaceSimulation(opening);
        }
        return opening;
      }
      return _usesSpringSlide ? _spring(spring, 1, velocity) : null;
    }
    if (context != null && context.isMornye) {
      // A player dragged shut lands on the mini player with its weight.
      if (_draggedShut && _dismissTarget != null) {
        return _landing = _SurfaceSimulation(
          SpringSimulation(
            MornyeMotion.landingSpring,
            controller!.value,
            0,
            velocity,
            tolerance: _landingTolerance,
            snapToEnd: true,
          ),
        );
      }
      return _spring(spring, 0, velocity);
    }
    final shrinks =
        _dismissTarget != null &&
        (morph?.duration ?? Duration.zero) > Duration.zero;
    if (!shrinks && !_interactiveTransition && !_usesSpringSlide) return null;
    return _spring(shrinks ? AppMotion.shrinkSpring : spring, 0, velocity);
  }

  double _openingGeometry(double value) =>
      _openLinear ? _openValue(_pastEnd(value)) : morph!.curve.transform(value);

  /// The controller's [value], or where the opening spring is once past it.
  double _pastEnd(double value) {
    final position = _opening?.position;
    return value == 1 && position != null && position > 1 ? position : value;
  }

  Rect _openRect(Size size, double open) =>
      Rect.lerp(_openFrom!.surface, Offset.zero & size, open)!;

  // A touch that began before the player closed still ends afterwards.
  // Driving a popped route would put the page back on screen for good.
  void startDrag() {
    if (!isActive) return;
    _endLending();
    _dragGeneration++;
    _releaseVelocity = 0;
    _draggedShut = false;
    // Read the drawn fraction before clearing a cancelled back gesture
    // still settling open. Without its target the page reads as fully open.
    final morphDrag = _startMorphDrag();
    if (isCurrent && _dismissTarget != null) _clearDismiss();
    if (morphDrag) return;
    _overshoot = null;
    if (_openFrom != null) {
      // A resize can leave the growing surface's bounds stale.
      _openFrom = null;
      if (_openCoverTo != null) {
        _openCoverTo = null;
        coverLanding.value = false;
      }
      _openLinear = false;
      _openFromProgress = 0;
      controller?.value = 1;
    }
    controller?.stop();
    // The page stays where it is drawn while the drag takes over.
    if (controller case final controller?) {
      controller.value = _slideAt(controller.value);
    }
    _openLinear = false;
    _openFromProgress = 0;
    _interactiveTransition = true;
    changedInternalState();
  }

  /// The same frames as the opening, driven back. Once at rest, only a
  /// player that moves part by part follows this path instead of sliding.
  bool _startMorphDrag() {
    final context = subtreeContext;
    final controller = this.controller;
    final size = _overlaySize;
    if (context == null ||
        controller == null ||
        size == null ||
        _reduceMotion) {
      return false;
    }
    final parts = morphsParts(context);
    if (!parts && (_openFrom == null || _openSize != size)) return false;
    final from = _openFrom ?? _dismissTarget ?? miniPlayerGeometry?.call();
    if (from == null || from.surface.isEmpty) return false;
    final open =
        _openFrom != null && _openSize == size && _dismissTarget == null
        ? _openingGeometry(controller.value)
        : _openFraction(controller.value);
    controller.stop();
    _opening = null;
    if (_openFrom == null) {
      _openFrom = from;
      _openTitle = miniPlayerTitle?.call();
      _openSize = size;
    }
    _openLinear = true;
    _openFromProgress = 0;
    _interactiveTransition = true;
    _morphDrag = true;
    _draggingParts = parts;
    _draggingHero = !parts && !context.isMornye;
    _morphTravel = from.surface.top < 1 ? 1 : from.surface.top;
    // Setting 1 completes the Hero even though its spring was caught.
    if (open > 1) {
      _overshoot = (edge: open, scale: open / controller.value);
    } else {
      _overshoot = null;
      controller.value = _heldValue(open);
    }
    changedInternalState();
    return true;
  }

  // At either endpoint Flutter retires a flying Hero and leaves one of
  // the covers hidden. The finger can still turn back until it lets go.
  double _heldValue(double value) => _morphDrag && _draggingHero
      ? value.clamp(precisionErrorTolerance, 1 - precisionErrorTolerance)
      : value;

  void updateDrag(DragUpdateDetails details, double pageHeight) {
    final controller = this.controller;
    if (!isActive || controller == null) return;
    final travel = _morphDrag ? _morphTravel : pageHeight;
    final delta = (details.primaryDelta ?? 0) / travel;
    if (_overshoot case final held?) {
      final open = controller.value * held.scale - delta;
      if (open <= 1) {
        _overshoot = null;
        controller.value = _heldValue(open);
      } else if (open < held.edge ||
          controller.value * held.scale < held.edge) {
        controller.value = _heldValue(open.clamp(1.0, held.edge) / held.scale);
      }
    } else {
      controller.value = _heldValue(controller.value - delta);
    }
  }

  void endDrag(DragEndDetails details, double pageHeight) {
    if (!isActive) return;
    final travel = _morphDrag ? _morphTravel : pageHeight;
    // A flick shuts a phone player as readily as one opens the mini player.
    final flick = _morphDrag && _draggingParts
        ? flickSpeed / travel
        : pageHeight / travel;
    _morphDrag = false;
    final velocity = (details.primaryVelocity ?? 0) / travel;
    final value = (controller?.value ?? 1.0) * (_overshoot?.scale ?? 1);
    // The finger moves down, the controller toward zero.
    _releaseVelocity = -velocity;
    // Only the player itself is popped, never a route above or below it.
    if (canFinishBackSwipe(this) &&
        (velocity > flick || (velocity >= 0 && value < 0.7))) {
      _draggedShut = true;
      _releaseVelocity /= _overshoot?.scale ?? 1;
      navigator?.pop();
    } else {
      _settleOpen();
    }
  }

  void cancelDrag() {
    _morphDrag = false;
    if (!isActive) return;
    _releaseVelocity = 0;
    _settleOpen();
  }

  /// Returns the page to open on the style's page spring, from the finger's
  /// velocity: Material's standard spatial spring, which stops at the top,
  /// or Mornye's standard spring. Reduced motion puts it back at once.
  void _settleOpen() {
    final generation = _dragGeneration;
    final velocity = _takeReleaseVelocity();
    final controller = this.controller;
    if (controller == null) return;
    final from = controller.value * (_overshoot?.scale ?? 1);
    _overshoot = null;
    void settled() {
      if (generation != _dragGeneration || !isCurrent) return;
      _interactiveTransition = false;
      changedInternalState();
    }

    if (_reduceMotion) {
      controller.value = 1;
      settled();
      return;
    }
    // Keep the same linear position mapping until settling finishes. Switching
    // to the entrance curve on release jumps away from the finger's position.
    final spring = (navigator?.context.isMornye ?? false)
        ? MornyeMotion.standardSpring
        : AppMotion.returnSpring;
    final returning = _spring(spring, 1, velocity, from: from);
    final simulation = from > 1
        ? (_opening = _SurfaceSimulation(returning))
        : returning;
    controller.animateWith(simulation).whenCompleteOrCancel(settled);
  }

  @override
  bool didPop(void result) {
    _endLending();
    // A committed back gesture already shrinks toward the mini player.
    if (_dismissTarget == null) _captureDismiss();
    // A handoff closed with no shrink goes on from where the page is drawn.
    if (_openLinear && _dismissTarget == null) {
      controller!.value = _openValue(controller!.value);
    }
    _openLinear = false;
    _openFromProgress = 0;
    _overshoot = null;
    if (_reduceMotion) controller!.reverseDuration = Duration.zero;
    _poppedAt = controller!.value;
    return super.didPop(result);
  }

  /// Where the route was when it was popped, from a finger or settled.
  double? _poppedAt;

  /// How far open the growing surface is for a controller [value]: its own
  /// progress while it opens or shrinks, fully open otherwise.
  double _openFraction(double value) {
    if (_dismissTarget != null) {
      return (_dismissOpen * value / _dismissStartValue).clamp(0.0, 1.0);
    }
    if (_openFrom != null &&
        (_openLinear || controller?.status == AnimationStatus.forward)) {
      return (_openLinear ? _openValue(value) : morph!.curve.transform(value))
          .clamp(0.0, 1.0);
    }
    return 1;
  }

  double _solid(double open) => (open / _solidBy).clamp(0.0, 1.0);

  /// Where the content starts to show. After a drag up the floating card's
  /// preview carried none, so it comes in from where the drag let go.
  double _contentStart = _contentFrom;

  double _contentShown(double value) =>
      ((_openFraction(value) - _contentStart) / (1 - _contentStart)).clamp(
        0.0,
        1.0,
      );

  /// The player's own content over the route's animation. A player that
  /// grows out of the mini player shows it by how far open the surface is,
  /// both ways; a sliding one runs [fade] and holds it from the pop.
  Animation<double> contentOpacity(Animatable<double> fade) => animation!.drive(
    morph == null ? _HeldAfterPop(this, fade) : _SurfaceContent(this),
  );

  /// The Mornye player's content, which shows throughout except after a
  /// drag up: its preview carried only the cover, and the rest fades in.
  late final Animation<double> handoffContentOpacity = animation!.drive(
    _HandoffContent(this),
  );

  /// How far a closing player has come onto the mini player, and zero until
  /// it closes: a landing cover turns into the bar's own picture on it.
  late final Animation<double> landingProgress = animation!.drive(
    _Landing(this),
  );

  bool get _reduceMotion {
    final context = navigator?.context;
    return context != null && MaterialMotionScope.reduced(context);
  }

  bool _captureDismiss() {
    final context = subtreeContext;
    if (context == null ||
        !(context.isMornye || morph != null) ||
        MaterialMotionScope.reduced(context) ||
        (controller?.value ?? 0) <= 0) {
      return false;
    }
    final coveredSize = _coveredOverlaySize;
    final target = coveredSize == null || coveredSize == _overlaySize
        ? miniPlayerGeometry?.call()
        : null;
    if (target == null || target.surface.isEmpty) return false;
    final size = MediaQuery.sizeOf(context);
    _dismissStartValue = controller!.value;
    final growing = _openFrom != null && _openSize == size;
    _dismissGeometry = growing
        ? _openingGeometry(_dismissStartValue)
        : _openFraction(_dismissStartValue);
    final opening = growing ? _openRect(size, _dismissGeometry) : null;
    _dismissHandoff = opening != null && _fromPreview
        ? (
            content: _handoffShown(_dismissStartValue),
            cover: _carried(_dismissStartValue),
          )
        : null;
    // A cover still rising lands from where it is.
    final risen = _coverRises
        ? Rect.lerp(_openFrom!.artwork, _openCoverTo, _dismissOpen)
        : null;
    _openCoverTo = null;
    _openFrom = null;
    if (opening != null) {
      _dismissStart = opening;
      _dismissShift = 0;
    } else {
      final position = _slideAt(_dismissStartValue);
      _dismissStart = Rect.fromLTWH(
        0,
        size.height * (1 - position),
        size.width,
        size.height,
      );
      _dismissShift = _dismissStart!.top;
    }
    _dismissRadius = opening != null
        ? _openRadius(_dismissOpen)
        : _pageRadius(context, _dismissStart!.top);
    _dismissSize = size;
    _dismissTravel = target.surface.top - _dismissStart!.top;
    _dismissTarget = target;
    _dismissArtwork = switch (readArtwork?.call()) {
      final art? when risen != null => (
        bounds: risen,
        child: art.child,
        fullBleed: art.fullBleed,
      ),
      final art => art,
    };
    coverLanding.value = _dismissArtwork != null;
    _shrinking = this;
    return true;
  }

  /// The opening cover flight at [value]: as far as the surface is open, and
  /// back with it when the player closes before the flight has ended.
  Rect? _openingRect(Rect? from, Rect? to, double value) => Rect.lerp(
    from,
    to,
    _dismissTarget != null
        ? _dismissGeometry * value / _dismissStartValue
        : _openingGeometry(value),
  );

  /// The landing cover flight at [time] (0 as closing starts): from where the
  /// page drew the cover then, a drag included, as far as the surface went.
  Rect? _landingRect(Rect? from, Rect? to, double time) {
    final start = _dismissStart;
    final size = _dismissSize;
    if (from == null || start == null || size == null) {
      return Rect.lerp(from, to, time);
    }
    final scale = start.width / size.width;
    final drawn = Rect.fromLTWH(
      start.left + from.left * scale,
      start.top + from.top * scale,
      from.width * scale,
      from.height * scale,
    );
    final progress = (1 - (1 - time) / _dismissStartValue).clamp(0.0, 1.0);
    return Rect.lerp(drawn, to, progress);
  }

  bool _startBackGesture(PredictiveBackEvent event) {
    if (event.isButtonEvent ||
        _backGestureActive ||
        !canFinishBackSwipe(this) ||
        !(controller?.isCompleted ?? false) ||
        !_captureDismiss()) {
      return false;
    }
    _dragGeneration++;
    _backGestureActive = true;
    _interactiveTransition = true;
    navigator?.didStartUserGesture();
    _updateBackGesture(event);
    changedInternalState();
    return true;
  }

  void _updateBackGesture(PredictiveBackEvent event) {
    if (!_backGestureActive || !isCurrent) return;
    controller?.value = 1 - _backGesturePreview * event.progress;
  }

  void _commitBackGesture() {
    if (!_backGestureActive) return;
    if (!canFinishBackSwipe(this)) {
      _cancelBackGesture();
      return;
    }
    _backGestureActive = false;
    // The cover's Hero has flown since the gesture began, so popping inside
    // it carries that flight on to the mini player.
    final navigator = this.navigator;
    navigator?.pop();
    navigator?.didStopUserGesture();
  }

  void _clearDismiss() {
    _dismissTarget = null;
    _dismissHandoff = null;
    _dismissStart = null;
    _dismissSize = null;
    _dismissArtwork = null;
    coverLanding.value = false;
    _endShrink();
  }

  void _cancelBackGesture() {
    if (!_backGestureActive) return;
    _backGestureActive = false;
    navigator?.didStopUserGesture();
    if (!isActive) return;
    final generation = _dragGeneration;
    void finish() {
      if (generation != _dragGeneration || !isActive) return;
      _clearDismiss();
      _interactiveTransition = false;
      changedInternalState();
    }

    if (_reduceMotion || !isCurrent) {
      controller?.value = 1;
      finish();
      return;
    }
    // A phone player returns as a drag let go short of the mini player does.
    final context = subtreeContext;
    final spring = context != null && morphsParts(context)
        ? AppMotion.returnSpring
        : _slideSpring(context);
    controller?.animateWith(_spring(spring, 1, 0)).whenCompleteOrCancel(finish);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _NowPlayingRouteScope(
      route: this,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A finger can catch a page let go after a drag up anywhere, and
          // keeps hold of it here while the page comes over.
          _RouteDragRegion(
            route: this,
            child: _pageLent && _openLinear
                ? const AbsorbPointer(child: SizedBox.expand())
                : const IgnorePointer(child: SizedBox.expand()),
          ),
          if (!_pageLent) _page,
        ],
      ),
    );
  }

  /// The drag region goes along, so a finger that catches the page while it
  /// is lent keeps hold of it.
  Widget get _page => KeyedSubtree(
    key: _pageKey,
    child: _RouteDragRegion(route: this, child: child),
  );

  /// A phone player growing out of the mini player under a finger, [open]
  /// this far, before this route is pushed: the page and parts the opening
  /// shows. Once pushed ([continueFromDrag]) it follows the route's opening,
  /// and the route takes the same page over as that ends. Null where the
  /// player does not grow part by part.
  ///
  /// With [ahead] it is built and laid out but not shown, until [showPreview]
  /// or a tapped opening.
  Widget? dragPreview(
    BuildContext context,
    Animation<double> open, {
    bool ahead = false,
  }) {
    if (!showPreview(context, shown: !ahead)) return null;
    _pageLent = true;
    final followed = _previewOpen = ProxyAnimation(open);
    return AnimatedBuilder(
      animation: Listenable.merge([followed, _previewShown]),
      // Built once: the finger only moves and repaints it.
      child: _NowPlayingRouteScope(route: this, child: _page),
      builder: (context, page) {
        final shown = _previewShown.value;
        final from = _previewFrom!;
        final value = shown ? followed.value.clamp(0.0, 1.0) : 0.0;
        final size = MediaQuery.sizeOf(context);
        final bounds = Rect.lerp(
          from.surface,
          Offset.zero & size,
          _previewTapped && shown
              ? _openingGeometry(controller!.value)
              : value == 1 && _openLinear
              ? _openValue(_pastEnd(1))
              : value,
        )!;
        final handedOver = _handOver(value);
        if (shown) {
          _showMorphFrame(
            PlayerMorphFrame(
              open: value,
              window: bounds,
              from: _previewOrigin!,
              parts: playerMorphParts(this),
              handedOver: handedOver,
            ),
          );
        }
        final layers = Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _PlayerScrim(
                this,
                0.32 * value,
                bounds,
                _openRadius(value),
              ),
            ),
            _surface(
              context: context,
              bounds: bounds,
              size: size,
              radius: _openRadius(value),
              opacity: 1,
              cardFill: partsCopyOpacity(value),
              pageOrigin: Offset(-bounds.left, -bounds.top),
              child: page!,
            ),
            ?_partsHandover(bounds, from.surface, value),
          ],
        );
        return Offstage(
          offstage: !shown,
          // After a tap the page takes touches, as in the route.
          child: IgnorePointer(ignoring: !_previewTapped, child: layers),
        );
      },
    );
  }

  /// Measures the mini player for the preview and shows it there if [shown].
  /// False where the player does not grow part by part.
  bool showPreview(BuildContext context, {bool shown = true}) {
    final from = miniPlayerGeometry?.call();
    if (from == null || from.surface.isEmpty || !morphsParts(context)) {
      return false;
    }
    _previewFrom = from;
    _previewOrigin = _morphOrigin(from, miniPlayerTitle?.call(), 0);
    _previewShown.value = shown;
    return true;
  }

  /// Opens from where the drag preview was let go: [progress] of the way,
  /// moving at [velocity] (progress a second). Set before the push. [onDone]
  /// takes the preview away once the route shows the page.
  void continueFromDrag({
    required double progress,
    required double velocity,
    VoidCallback? onDone,
  }) {
    _dragProgress = progress;
    _dragVelocity = velocity;
    _previewDone = onDone;
  }

  /// Takes the page over from the drag preview, which leaves in the same
  /// frame.
  void takePageFromPreview() {
    if (!_pageLent) return;
    _pageLent = false;
    // Builds the page again, where changedInternalState would not.
    changedExternalState();
  }

  /// Repaints the parts for [frame], and once more when it ends.
  void _showMorphFrame(PlayerMorphFrame? frame) {
    if (frame != null || _morphFrame != null) {
      for (final part in playerMorphParts(this)) {
        part.markNeedsPaint();
      }
    }
    _morphFrame = frame;
    growth.value = frame?.open.clamp(0.0, 1.0) ?? 0;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The drag preview draws this opening until the route takes the page.
    if (_pageLent) return child;
    var target = _dismissTarget;
    final size = MediaQuery.sizeOf(context);
    // The Material mini player is a square bar, which its surface keeps.
    // Material dims the page behind while the player covers it.
    final scrim = context.isMornye ? 0.0 : 0.32;
    // Every state builds the same layers, idle ones at rest values: a new
    // parent would move the page by its GlobalKey and rebuild all of it.
    double? scrimOpacity;
    Rect? bounds;
    var radius = 0.0;
    var surfaceOpacity = 1.0;
    Animation<Offset> position = const AlwaysStoppedAnimation(Offset.zero);
    Animation<double> fade = kAlwaysCompleteAnimation;
    var cornerRadius = 0.0;
    final card = context.isMornye ? null : miniPlayerCard?.call();
    // The floating card's fill over the page, while the surface is near it.
    var cardFillOpacity = 0.0;
    // A phone's page stays in place, unscaled, behind a surface that shows
    // it; its parts move on their own ([PlayerMorphPart]).
    final parts = morphsParts(context);
    PlayerMorphFrame? frame;
    var shift = 0.0;
    Widget? cover;
    Widget? handover;
    // Restoring portrait can resize the window during dismissal. Geometry
    // captured in landscape no longer points at the mini player in that case.
    if (target != null && _dismissSize == size) {
      // The page below still takes touches, and a scroll there can move the
      // mini player: the landing follows it.
      final live = miniPlayerGeometry?.call();
      if (live != null && !live.surface.isEmpty) {
        target = _dismissTarget = live;
      }
      // The shrink runs on a spring simulation in both styles.
      final progress = _dismissProgress;
      if (scrim > 0) scrimOpacity = scrim * (1 - progress);
      bounds = Rect.lerp(_dismissStart, target.surface, progress)!;
      // A growing surface keeps its corner when the finger lets it go.
      if (card != null) {
        radius = _dismissRadius + (card.radius - _dismissRadius) * progress;
      } else if (context.isMornye && _dismissOpen < 1) {
        radius = _capsuleRadius * (1 - _dismissOpen * (1 - progress));
      } else {
        radius = _pageRadius(context, bounds.top);
      }
      // Solid for most of the way, so the page below is never read through
      // it; it fades as it closes onto the mini player.
      if (context.isMornye) {
        final from = _dismissHandoff == null ? _solid(_dismissOpen) : 1.0;
        surfaceOpacity = from * (1 - _pageFade.transform(progress));
      } else {
        // A preview caught near the bar is already solid. Fade its
        // remaining header with it onto the real bar beneath.
        surfaceOpacity = _dismissHandoff != null && _dismissOpen < _solidBy
            ? 1 - progress
            : _solid(_dismissOpen * (1 - progress));
        if (_dismissHandoff != null &&
            !parts &&
            miniPlayerHeader != null &&
            _dismissOpen < _contentFrom) {
          handover = _handoverBar(
            bounds: bounds,
            height: target.surface.height,
            opacity: handoverBarOpacity(_dismissOpen) * surfaceOpacity,
          );
        }
      }
      if (parts) {
        final open = (_dismissOpen * (1 - progress)).clamp(0.0, 1.0);
        // As dim as on the way open, from wherever a finger let it go.
        if (scrim > 0) scrimOpacity = scrim * open;
        shift = _dismissShift * (1 - progress);
        frame = PlayerMorphFrame(
          open: open,
          window: bounds.translate(0, -shift),
          from: _morphOrigin(target, miniPlayerTitle?.call(), shift),
          parts: playerMorphParts(this),
          shift: shift,
          handedOver: _handOver(open),
          closing: true,
        );
        // Solid to the end: the page's own parts shrink into the mini
        // player's places, where its copy takes over.
        surfaceOpacity = 1;
        if (card != null) cardFillOpacity = partsCopyOpacity(open);
        handover = _partsHandover(bounds, target.surface, open);
      } else if (card != null) {
        cardFillOpacity = cardFill(_dismissOpen * (1 - progress));
      }
      if (_dismissArtwork case final artwork?) {
        cover = _dismissCover(artwork, target.artwork, progress);
      }
    } else if (_openFrom != null &&
        _openSize == size &&
        (_openLinear || animation.status == AnimationStatus.forward)) {
      // A rotation while opening leaves the mini player's bounds stale.
      // The spatial spring may pass its end; only the surface follows it.
      final open =
          (_openLinear
                  ? _openValue(animation.value)
                  : morph!.curve.transform(animation.value))
              .clamp(0.0, 1.0);
      if (scrim > 0) scrimOpacity = scrim * open;
      bounds = _openRect(size, _openingGeometry(animation.value));
      // Mornye's capsule rounds off into the full page, and so does the
      // floating card, whose fill gives way to the page.
      if (context.isMornye) {
        radius = _capsuleRadius * (1 - open);
      } else if (card != null) {
        radius = _openRadius(open);
        cardFillOpacity = !parts ? cardFill(open) : partsCopyOpacity(open);
      }
      // The mini player hands over in the surface's first frames. After a
      // drag the surface is already solid, as the preview drew it, and only
      // then carries the bar's copy: over a see-through surface the real bar
      // would show a second time under it.
      surfaceOpacity = _fromPreview ? 1 : _solid(open);
      if (parts) {
        frame = PlayerMorphFrame(
          open: open,
          window: bounds,
          from: _morphOrigin(_openFrom!, _openTitle, 0),
          parts: playerMorphParts(this),
          handedOver: _handOver(open),
          // A downward drag and its return spring share one fade path.
          // Only a handoff from the bar starts at a positive fraction.
          closing: _openLinear && _openFromProgress == 0,
        );
        // A phone's page is there from the first frame, under a copy of the
        // mini player that rides its top edge and hands over to its parts.
        surfaceOpacity = 1;
        handover = _partsHandover(bounds, _openFrom!.surface, open);
      } else if (_fromPreview && miniPlayerHeader != null) {
        final headerOpacity = handoverBarOpacity(open);
        if (headerOpacity > 0) {
          handover = _handoverBar(
            bounds: bounds,
            height: _openFrom!.surface.height,
            opacity: headerOpacity,
          );
        }
      }
      if (_coverRises) {
        final corner = BorderRadius.circular(6 + 6 * open);
        cover = Positioned.fromRect(
          rect: Rect.lerp(_openFrom!.artwork, _openCoverTo, open)!,
          // A finger can catch the page through this copy of its artwork.
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corner,
                boxShadow: [BoxShadow.lerp(null, coverShadow, open)!],
              ),
              child: ClipRRect(
                key: const ValueKey('player-rising-cover'),
                borderRadius: corner,
                child: _risingCover,
              ),
            ),
          ),
        );
      }
    } else {
      final reversing = animation.status == AnimationStatus.reverse;
      // Mornye's full-bleed artwork travels with its panel. Material keeps
      // the independent cover flight back to the mini-player on button/back
      // pop.
      final inPlacePop =
          reversing && !_interactiveTransition && !context.isMornye;
      _ensureSlideAnimations(animation);
      final directSlide = _interactiveTransition || _usesSpringSlide;
      final handoffSlide = _openLinear && _openFromProgress > 0 && !reversing;
      final slideValue = handoffSlide
          ? _openValue(animation.value)
          : (directSlide ? animation : _cachedCurvedSlide!).value;
      if (!inPlacePop) {
        position = handoffSlide
            ? _cachedHandoffSlidePosition!
            : directSlide
            ? _cachedDirectSlidePosition!
            : _cachedCurvedSlidePosition!;
      }
      if (inPlacePop) fade = animation;
      cornerRadius = inPlacePop
          ? 0
          : _pageRadius(context, size.height * (1 - slideValue));
    }
    // A drag can reverse the opening before the two pages have traded
    // places. The remainder of the preview leaves with the same surface.
    if (bounds != null && _fadesDragPage) {
      final opacity = (1 - _handoffShown(animation.value)) * surfaceOpacity;
      if (opacity > 0) {
        handover = Positioned.fromRect(
          rect: bounds,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                key: const ValueKey('player-drag-page'),
                opacity: opacity,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: growingPage(
                    context: context,
                    size: size,
                    width: bounds.width,
                    child: dragPage!,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    _showMorphFrame(frame);
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: scrimOpacity == null
              ? const SizedBox.shrink()
              : frame != null && bounds != null
              ? CustomPaint(
                  painter: _PlayerScrim(this, scrimOpacity, bounds, radius),
                )
              : ColoredBox(color: Colors.black.withValues(alpha: scrimOpacity)),
        ),
        _surface(
          context: context,
          bounds: bounds,
          size: size,
          radius: radius,
          opacity: surfaceOpacity,
          cardFill: cardFillOpacity,
          pageOrigin: frame == null || bounds == null
              ? null
              : Offset(-bounds.left, shift - bounds.top),
          child: SlideTransition(
            position: position,
            child: FadeTransition(
              opacity: fade,
              // A page dragged down rounds its top corners as it leaves.
              child: context.isMornye || card != null
                  ? ClipRRect(
                      key: const ValueKey('player-slide-corners'),
                      clipBehavior: cornerRadius > 0
                          ? Clip.antiAlias
                          : Clip.none,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(cornerRadius),
                      ),
                      child: child,
                    )
                  : child,
            ),
          ),
        ),
        ?handover,
        ?cover,
      ],
    );
  }

  /// A phone's copy of the mini player [card], on the surface's top edge at
  /// [open]: its buttons fade out, and its cover and lines give way to the
  /// page's own at the hand-over.
  Widget? _partsHandover(Rect bounds, Rect card, double open) {
    final fading = partsCopyOpacity(open);
    if ((_handedOver && fading <= 0) || miniPlayerHeader == null) return null;
    return _handoverBar(
      bounds: bounds,
      height: card.height,
      opacity: 1,
      width: card.width,
      copy: (held: !_handedOver, fading: fading),
    );
  }

  /// Collapsed Material mini player content riding the moving surface's top
  /// edge while handing over to the full player.
  Widget _handoverBar({
    required Rect bounds,
    required double height,
    required double opacity,
    double? width,
    ({bool held, double fading})? copy,
  }) {
    return Positioned(
      left: bounds.left,
      top: bounds.top,
      width: width ?? bounds.width,
      height: height,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Opacity(
            key: const ValueKey('player-mini-handover'),
            opacity: opacity,
            child: copy == null
                ? _header
                : PlayerMorphCopy(
                    held: copy.held,
                    fading: copy.fading,
                    whole: playerMovesWhole(this),
                    child: _header,
                  ),
          ),
        ),
      ),
    );
  }

  /// The captured cover on its way from [cover]'s bounds onto [artwork].
  Widget _dismissCover(
    ({Rect bounds, Widget child, bool fullBleed}) cover,
    Rect artwork,
    double progress,
  ) => Positioned.fromRect(
    rect: Rect.lerp(cover.bounds, artwork, progress)!,
    child: ClipRRect(
      key: const ValueKey('player-minimize-artwork'),
      borderRadius: BorderRadius.circular(
        cover.fullBleed ? 6 * progress : 12 - 6 * progress,
      ),
      child: cover.fullBleed
          // Takes over from the page's own cover ([pageArtworkOpacity]).
          ? Opacity(
              opacity: _coverSwap.transform(progress),
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.58, 1],
                  colors: [
                    Colors.white,
                    Colors.white,
                    Colors.white.withValues(alpha: progress),
                  ],
                ).createShader(bounds),
                child: cover.child,
              ),
            )
          : cover.child,
    ),
  );

  /// How far a closing Mornye page has faded out by a given progress.
  static const _pageFade = Interval(0.3, 1);

  /// Where a full bleed cover gives way to the copy that lands: as the page
  /// starts to fade, and quickly, so the two are not read as two covers.
  static const _coverSwap = Interval(0.3, 0.5);

  /// The Mornye mini player's corner, which the page keeps while it moves.
  static const _capsuleRadius = 32.0;

  /// Scale from the top left so the drag preview grows just as the player
  /// does after the handoff, including on small GPUs.
  static Widget growingPage({
    required BuildContext context,
    required Size size,
    required double width,
    required Widget child,
  }) => OverflowBox(
    alignment: Alignment.topLeft,
    minWidth: size.width,
    maxWidth: size.width,
    minHeight: size.height,
    maxHeight: size.height,
    child: Transform.scale(
      scale: width / size.width,
      alignment: Alignment.topLeft,
      filterQuality: width == size.width
          ? null
          : PageScalePolicy.filterFor(context),
      child: child,
    ),
  );

  /// The corner of a page whose top edge is [top] below the screen's: square
  /// at rest, round within the corner's own length of leaving.
  double _pageRadius(BuildContext context, double top) => context.isMornye
      ? top.clamp(0.0, _capsuleRadius)
      : top.clamp(0.0, miniPlayerCard?.call().radius ?? 0);

  /// The corner of a surface [open] this far out of the floating card.
  double _openRadius(double open) =>
      (miniPlayerCard?.call().radius ?? 0) * (1 - open.clamp(0.0, 1.0));

  /// Where a phone player's parts start from and land on, with the page
  /// [shift]ed down by that much.
  PlayerMorphOrigin _morphOrigin(
    ({Rect surface, Rect artwork}) mini,
    MiniPlayerTitle? title,
    double shift,
  ) => (
    card: mini.surface.translate(0, -shift),
    cover: mini.artwork.translate(0, -shift),
    coverRadius: miniPlayerCard?.call().coverRadius ?? 12,
    title: title == null
        ? null
        : (
            bounds: title.bounds.translate(0, -shift),
            fontSize: title.fontSize,
            baseline: title.baseline,
            artist: title.artist,
          ),
  );

  /// The full-size page at [bounds], scaled to their width and clipped to
  /// their height, so its layout never changes while the surface moves.
  /// Without [bounds] it fills the route unclipped and unscaled. With
  /// [pageOrigin] it stays at that offset from [bounds], unscaled.
  Widget _surface({
    required BuildContext context,
    required Rect? bounds,
    required Size size,
    required double radius,
    required double opacity,
    required double cardFill,
    required Widget child,
    Offset? pageOrigin,
  }) {
    // Always there for a floating card, so the page keeps its parent.
    final card = miniPlayerCard?.call();
    final page = card == null
        ? child
        : DecoratedBox(
            key: const ValueKey('player-card-fill'),
            position: DecorationPosition.foreground,
            decoration: cardFill == 0
                ? const BoxDecoration()
                : BoxDecoration(
                    color: card.fill.withValues(alpha: card.fill.a * cardFill),
                  ),
            child: child,
          );
    final surface = ClipRRect(
      key: const ValueKey('player-surface'),
      clipBehavior: bounds == null
          ? Clip.none
          : radius == 0
          ? Clip.hardEdge
          : Clip.antiAlias,
      borderRadius: BorderRadius.circular(radius),
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: bounds == null ? null : size.width,
        maxWidth: bounds == null ? null : size.width,
        minHeight: bounds == null ? null : size.height,
        maxHeight: bounds == null ? null : size.height,
        // Outside the scale, so the fade joins the picture's own layer
        // instead of taking a second full-screen pass.
        child: Opacity(
          opacity: opacity,
          child: pageOrigin != null
              ? Transform.translate(offset: pageOrigin, child: page)
              : Transform.scale(
                  scale: bounds == null ? 1 : bounds.width / size.width,
                  alignment: Alignment.topLeft,
                  // Use the same scaling path as the drag preview.
                  filterQuality: bounds == null || bounds.width == size.width
                      ? null
                      : PageScalePolicy.filterFor(context),
                  child: page,
                ),
        ),
      ),
    );
    return bounds == null
        ? Positioned.fill(child: surface)
        : Positioned.fromRect(rect: bounds, child: surface);
  }
}

/// A phone player moving in parts has a solid surface throughout the move.
/// Tint only what it exposes, leaving room for its rounded, softened edge.
class _PlayerScrim extends CustomPainter {
  const _PlayerScrim(this.route, this.opacity, this.surface, this.radius);

  final NowPlayingRoute route;
  final double opacity;
  final Rect surface;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final screen = Offset.zero & size;
    final inside = surface.deflate(radius + 1).intersect(screen);
    final tint = Paint()
      ..color = Colors.black.withValues(alpha: opacity)
      ..isAntiAlias = false;
    // A remote player can disconnect mid-drag, leaving an empty page.
    // Check after layout, when the visible parts have joined the route.
    if (inside.isEmpty || playerMorphParts(route).isEmpty) {
      canvas.drawRect(screen, tint);
      return;
    }
    // Adjacent strips meet without blending a shared edge twice.
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, inside.top), tint);
    canvas.drawRect(
      Rect.fromLTRB(0, inside.bottom, size.width, size.height),
      tint,
    );
    canvas.drawRect(
      Rect.fromLTRB(0, inside.top, inside.left, inside.bottom),
      tint,
    );
    canvas.drawRect(
      Rect.fromLTRB(inside.right, inside.top, size.width, inside.bottom),
      tint,
    );
  }

  @override
  bool shouldRepaint(_PlayerScrim oldDelegate) =>
      route != oldDelegate.route ||
      opacity != oldDelegate.opacity ||
      surface != oldDelegate.surface ||
      radius != oldDelegate.radius;
}

/// The player's cover flying to or from a floating card's cover slot. A
/// square cover is drawn at its own size and scaled, so its corner shrinks
/// with it, and is clipped to at least the slot's corner; a cover across the
/// page keeps its crop and rounds into the slot's corner on the way.
class _CardCoverShuttle extends StatelessWidget {
  const _CardCoverShuttle({
    required this.playerSize,
    required this.miniSize,
    required this.radius,
    required this.child,
  });

  final Size playerSize;
  final Size miniSize;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const key = ValueKey('player-cover-flight');
    final span = playerSize.width - miniSize.width;
    final square = (playerSize.width - playerSize.height).abs() < 1;
    // A square slot keeps its corner and the same full-size artwork while
    // the Hero changes its bounds. Only a full-bleed clip changes shape.
    final slot = square
        ? ClipRRect(
            key: key,
            borderRadius: BorderRadius.circular(radius),
            child: FittedBox(
              fit: BoxFit.fill,
              child: SizedBox.fromSize(size: playerSize, child: child),
            ),
          )
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.biggest.width;
        final toPlayer = span.abs() < 1
            ? 1.0
            : ((width - miniSize.width) / span).clamp(0.0, 1.0);
        return PlayerCoverFlight(
          toPlayer: toPlayer,
          child:
              slot ??
              ClipRRect(
                key: key,
                borderRadius: BorderRadius.circular(radius * (1 - toPlayer)),
                child: child,
              ),
        );
      },
    );
  }
}

/// The surface and its artwork can follow the spring past the bounds of
/// the route controller. Opacity and the Navigator still use its 0..1 value.
class _SurfaceSimulation extends Simulation {
  _SurfaceSimulation(this._spring) : super(tolerance: _spring.tolerance);

  final SpringSimulation _spring;

  double position = 0;

  @override
  double x(double time) => position = _spring.x(time);

  @override
  double dx(double time) => _spring.dx(time);

  @override
  bool isDone(double time) => _spring.isDone(time);
}

class _FlightOpacity extends Animatable<double> {
  _FlightOpacity(this.route, {required this.lands});

  final NowPlayingRoute route;

  /// Whether the page shows its own cover under the flying one at the end.
  final bool lands;

  @override
  double transform(double t) =>
      route._carried(t) * (lands ? 1 - route._landed(t) : 1);
}

class _HeldAfterPop extends Animatable<double> {
  _HeldAfterPop(this.route, this.fade);

  final NowPlayingRoute route;
  final Animatable<double> fade;

  @override
  double transform(double t) => fade.transform(route._poppedAt ?? t);
}

class _HandoffContent extends Animatable<double> {
  _HandoffContent(this.route);

  final NowPlayingRoute route;

  @override
  double transform(double t) =>
      route._fadesDragPage ? 1 : route._handoffShown(t);
}

class _Landing extends Animatable<double> {
  _Landing(this.route);

  final NowPlayingRoute route;

  @override
  double transform(double t) =>
      route._dismissTarget == null ? 0 : route._dismissProgress;
}

class _SurfaceContent extends Animatable<double> {
  _SurfaceContent(this.route);

  final NowPlayingRoute route;

  @override
  double transform(double t) => route._contentShown(t);
}

/// Feeds Android's predictive back to the player route while it is the
/// current route of the root navigator. The app keeps the general
/// predictive back page transition off (flutter#152323), so only this
/// route previews its pop.
class _PlayerBackGesture with WidgetsBindingObserver {
  _PlayerBackGesture(this.route);

  NowPlayingRoute? route;

  // Unregistering mid-swipe turns a late commit into an ordinary Back
  // on the next page. Keep just the empty observer until that gesture
  // ends or a new one starts, without retaining the disposed player.
  void detach() {
    if (route?._backGestureActive != true) _remove();
    route = null;
  }

  void _remove() => WidgetsBinding.instance.removeObserver(this);

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (route == null) _remove();
    return route?._startBackGesture(backEvent) ?? false;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      route?._updateBackGesture(backEvent);

  @override
  void handleCommitBackGesture() {
    if (route == null) scheduleMicrotask(_remove);
    route?._commitBackGesture();
  }

  @override
  void handleCancelBackGesture() {
    if (route == null) scheduleMicrotask(_remove);
    route?._cancelBackGesture();
  }
}

/// Hands the player's page its route for [NowPlayingRoute.maybeOf].
class _NowPlayingRouteScope extends InheritedWidget {
  const _NowPlayingRouteScope({required this.route, required super.child});

  final NowPlayingRoute route;

  @override
  bool updateShouldNotify(_NowPlayingRouteScope oldWidget) =>
      route != oldWidget.route;
}

/// Routes vertical drags to [NowPlayingRoute]. Scrollables inside [child]
/// still win the gesture arena, so this only fires on non-scrolling regions
/// (app bar, artwork, tab bar).
class _RouteDragRegion extends StatelessWidget {
  final NowPlayingRoute route;
  final Widget child;

  const _RouteDragRegion({required this.route, required this.child});

  @override
  Widget build(BuildContext context) {
    final pageHeight = MediaQuery.sizeOf(context).height;
    return PlayerDragRegion(
      axis: Axis.vertical,
      group: route.verticalDrags,
      onStart: (_) => route.startDrag(),
      onUpdate: (details) => route.updateDrag(details, pageHeight),
      onEnd: (details) => route.endDrag(details, pageHeight),
      onCancel: route.cancelDrag,
      child: child,
    );
  }
}
