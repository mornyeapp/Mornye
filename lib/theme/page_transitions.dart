import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/player_underlay.dart' show PageRecede;
import 'package:mornye/widgets/repainting_scale_transition.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

// Every map avoids Flutter's Android default,
// PredictiveBackPageTransitionsBuilder: its gesture detector mis-routes the
// predictive-back gesture to a nested Navigator instead of the topmost route
// (flutter#152323), which pops the page behind a root modal, sheet or dialog
// instead of closing the modal first. The builders used here register no back
// gesture observer; [PageBackSwipe] is the one observer, and it asks the
// navigators in the order a back press does.

/// The material route the app pushes its pages on: its transition waits out
/// the page's slow first frames instead of leaping in.
class SteadyPageRoute<T> extends MaterialPageRoute<T> with SteadyStartRoute<T> {
  SteadyPageRoute({
    required super.builder,
    super.settings,
    super.requestFocus,
    super.fullscreenDialog,
  });

  @override
  bool get smoothFrameGaps => !isAndroidTv && !navigator!.context.isMornye;

  // Heroes follow the route's actual clock even when the page builder
  // shows the final frame. Read the preference again for an ordinary pop.
  bool get _instant {
    final owner = navigator;
    return owner != null &&
        owner.mounted &&
        !owner.userGestureInProgress &&
        MaterialMotionScope.reduced(owner.context);
  }

  @override
  Duration get transitionDuration =>
      _instant ? Duration.zero : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _instant ? Duration.zero : super.reverseTransitionDuration;

  @override
  void changedExternalState() {
    super.changedExternalState();
    final clock = controller;
    if (clock == null || !clock.isAnimating || !_instant) return;
    settleRouteAfterBuild(clock, () => _instant);
  }

  // A page pushed over the shell recedes under a sheet as the shell does.
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = super.buildPage(context, animation, secondaryAnimation);
    if (tvRoom(context)) return TvPageFrame(child: page);
    return PageRecede(
      fill: Theme.of(context).scaffoldBackgroundColor,
      child: page,
    );
  }
}

/// Flies covers between the pages of one navigator. Material's own path grows
/// a picture's width before its height, which stretches a square cover.
HeroController coverHeroController() => HeroController(
  createRectTween: (begin, end) =>
      MaterialRectCenterArcTween(begin: begin, end: end),
);

/// On low-end Android phones, drawing a scaled card, player or tab directly avoids
/// the extra full-screen render target needed to filter it as a picture.
class PageScalePolicy extends InheritedWidget {
  const PageScalePolicy({
    super.key,
    required this.lowEnd,
    required super.child,
  });

  final bool lowEnd;

  static bool _lowEndOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageScalePolicy>()?.lowEnd ==
          true ||
      MaterialMotionScope.of(context, MotionArea.pages) ==
          MaterialMotionTier.low;

  /// Scale live content directly when a full-screen filter is too costly.
  static FilterQuality? filterFor(BuildContext context) =>
      _lowEndOf(context) ? null : FilterQuality.low;

  @override
  bool updateShouldNotify(PageScalePolicy oldWidget) =>
      lowEnd != oldWidget.lowEnd;
}

/// A scale that moves its child as a picture. Text at a new size every frame
/// is drawn again glyph by glyph, which costs the raster thread its frames.
/// At rest, a scale of one, the child is drawn as itself.
class PictureScaleTransition extends RepaintingScaleTransition {
  const PictureScaleTransition({
    super.key,
    required super.scale,
    super.filterQuality = FilterQuality.low,
    super.child,
  });
}

/// The two halves of a Material tab switch share the shell's flat background.
/// Fading that color over the live page gives the same mix as fading the page
/// over the color, without blending a second full-size layer.
class MaterialTabTransition extends StatelessWidget {
  const MaterialTabTransition({
    super.key,
    required this.opacity,
    required this.scale,
    required this.child,
  });

  final Animation<double> opacity;
  final Animation<double> scale;
  final Widget child;

  /// Where an arriving destination's [scale] starts.
  static const double enterScale = 0.92;

  /// How far an arriving page's edges travel in all at most: a large
  /// phone's, so a wide pane grows by as many dp, not by its width.
  static const double _enterReach = 36;

  // Keep the zero-alpha paint and semantics cut-off of FadeTransition.
  static final _visible = CurveTween(curve: const Threshold(0.5 / 255));

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final zoom = MaterialMotionScope.of(
      context,
      MotionArea.pages,
    ).atLeast(MaterialMotionTier.mid);
    final veiled = background.a == 1;
    final direct = veiled && PageScalePolicy._lowEndOf(context);
    return FadeTransition(
      opacity: veiled ? opacity.drive(_visible) : opacity,
      child: CustomPaint(
        foregroundPainter: veiled ? _TabFadePainter(opacity, background) : null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final travel = constraints.maxWidth * (1 - enterScale);
            // The same way in, over at most [_enterReach].
            final reach =
                travel.isFinite && travel > _enterReach && !isAndroidTv
                ? _enterReach / travel
                : 1.0;
            return PictureScaleTransition(
              scale: !zoom
                  ? kAlwaysCompleteAnimation
                  : reach == 1
                  ? scale
                  : scale.drive(Tween<double>(begin: 1 - reach, end: 1)),
              filterQuality: direct ? null : FilterQuality.low,
              child: child,
            );
          },
        ),
      ),
    );
  }
}

class _TabFadePainter extends CustomPainter {
  _TabFadePainter(this.opacity, this.color) : super(repaint: opacity);

  final Animation<double> opacity;
  final Color color;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = 1 - opacity.value;
    if (alpha <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      _paint..color = color.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_TabFadePainter old) =>
      old.opacity != opacity || old.color != color;
}

/// Material page transitions: Android phones push a solid page and pop it as
/// a card, and the desktops share one light builder.
const PageTransitionsTheme materialPageTransitionsTheme = PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    TargetPlatform.android: ReducedMotionPageTransitionsBuilder(
      MaterialPhonePageTransitionsBuilder(),
    ),
    TargetPlatform.iOS: ReducedMotionPageTransitionsBuilder(
      CupertinoPageTransitionsBuilder(),
    ),
    TargetPlatform.macOS: ReducedMotionPageTransitionsBuilder(
      DesktopPageTransitionsBuilder(),
    ),
    TargetPlatform.windows: ReducedMotionPageTransitionsBuilder(
      DesktopPageTransitionsBuilder(),
    ),
    TargetPlatform.linux: ReducedMotionPageTransitionsBuilder(
      DesktopPageTransitionsBuilder(),
    ),
  },
);

/// Mornye pushes the iOS way on phones and tablets, and changes pages the
/// way a native desktop app does on a computer.
const PageTransitionsTheme mornyePageTransitionsTheme = PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    TargetPlatform.android: ReducedMotionPageTransitionsBuilder(
      CupertinoPageTransitionsBuilder(),
    ),
    TargetPlatform.iOS: ReducedMotionPageTransitionsBuilder(
      CupertinoPageTransitionsBuilder(),
    ),
    TargetPlatform.macOS: ReducedMotionPageTransitionsBuilder(
      MornyeDesktopPageTransitionsBuilder(),
    ),
    TargetPlatform.windows: ReducedMotionPageTransitionsBuilder(
      MornyeDesktopPageTransitionsBuilder(),
    ),
    TargetPlatform.linux: ReducedMotionPageTransitionsBuilder(
      MornyeDesktopPageTransitionsBuilder(),
    ),
  },
);

/// Shows [builder]'s transition, or none when the OS asks for reduced
/// motion. Flutter routes never read `MediaQuery.disableAnimations`.
///
/// Under reduced motion the pushed page is drawn at rest from the first
/// frame and a popped page leaves at once. The wrapped transition stays in
/// the tree at rest, so a back swipe that the finger drives still works and
/// still moves with the finger.
class ReducedMotionPageTransitionsBuilder extends PageTransitionsBuilder {
  const ReducedMotionPageTransitionsBuilder(this.builder);

  final PageTransitionsBuilder builder;

  // Read at every push and pop, so a changed Animation speed applies from
  // the next page.
  @override
  Duration get transitionDuration =>
      MotionPace.duration(builder.transitionDuration);

  @override
  Duration get reverseTransitionDuration =>
      MotionPace.duration(builder.reverseTransitionDuration);

  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    final delegated = builder.delegatedTransition;
    if (delegated == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) {
      if (_reduced(context, Navigator.maybeOf(context))) return child;
      return delegated(
        context,
        animation,
        secondaryAnimation,
        allowSnapshotting,
        child,
      );
    };
  }

  static bool _reduced(BuildContext context, NavigatorState? navigator) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true &&
      !(navigator?.userGestureInProgress ?? false);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = _reduced(context, route.navigator);
    // The Offstage is always present, so switching in and out of a gesture
    // keeps the wrapped transition's state (and its drag recognizer).
    return Offstage(
      offstage: reduced && animation.status == AnimationStatus.reverse,
      child: builder.buildTransitions<T>(
        route,
        context,
        reduced ? kAlwaysCompleteAnimation : animation,
        reduced ? kAlwaysDismissedAnimation : secondaryAnimation,
        child,
      ),
    );
  }
}

/// Mornye's desktop page change, as a native music library app makes it: a
/// pushed page shows on the next frame, and a popped one fades out over the
/// page below in 250 ms. There is no edge back-drag, which a mouse press
/// would start; desktops go back with the toolbar button, Esc and Back.
class MornyeDesktopPageTransitionsBuilder extends PageTransitionsBuilder {
  const MornyeDesktopPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 250);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    // Flipped: the pop runs the animation backward, quick at first.
    opacity: animation.drive(CurveTween(curve: Curves.ease.flipped)),
    child: child,
  );
}

/// The opacity of the arriving phone page: it follows the page's own way in,
/// so the page is faint while it moves fastest and solid before it lands.
class _ArrivingFade extends Curve {
  const _ArrivingFade();

  @override
  double transformInternal(double t) {
    final way = MaterialPhonePageTransitionsBuilder.drawIn.transform(t);
    final opacity = way / MaterialPhonePageTransitionsBuilder._solidAt;
    return opacity < 1 ? opacity : 1;
  }
}

/// The Material phone push. The page it covers moves aside and fades to the
/// page colour within the first sixth of the push; the new page comes from a
/// third of the width away and fades in just behind it, so no two pages are
/// read through each other and its last few dp uncover only the page colour.
///
/// Going back, the page leaves as a card: it draws in, rounds its corners and
/// takes an outline first, then slides off over the page below, which is
/// already back in place and clears from the page colour as it is uncovered.
class MaterialPhonePageTransitionsBuilder extends PageTransitionsBuilder {
  const MaterialPhonePageTransitionsBuilder();

  static const Duration _duration = Duration(milliseconds: 350);

  /// Where the arriving page starts and how far the covered page moves, as
  /// fractions of the width, no further than on a large phone.
  static const double _enterShift = 1 / 3;
  static const double _coveredShift = 0.25;
  static const double _enterReach = 160;
  static const double _coveredReach = 120;

  /// The leaving card at the moment it slides away.
  static const double _cardScale = 0.88;
  static const double _cardInset = 32;
  static const double _cardRadius = 28;

  static const double _scrim = 0.32;

  /// Normal pages and pages opened from cards follow the same back gesture.
  static const Curve drawIn = MotionCubic(Easing.standard);
  static const Curve slideOff = MotionCubic(Curves.easeInCubic);
  static const _dragTime = MotionCubic(Easing.standard, inverse: true);

  static final Animatable<double> _move = CurveTween(curve: drawIn);

  /// How much of its way in the arriving page has made when it is solid.
  static const double _solidAt = 0.75;

  static final Animatable<double> _solid = CurveTween(
    curve: const _ArrivingFade(),
  );

  /// Where in a push the covered page has faded to the page colour, and
  /// where the arriving page starts and ends fading in. TV keeps [_solid].
  static const double _hiddenAt = 0.16;
  static const double _arriveFrom = 0.08;
  static const double _arrivedAt = 0.34;

  static final Animatable<double> _hide = CurveTween(
    curve: const Interval(0, _hiddenAt),
  );

  static final Animatable<double> _arrive = CurveTween(
    curve: const Interval(_arriveFrom, _arrivedAt),
  );

  /// Going back, the page below starts this far faded to the page colour,
  /// enough to stay apart from the card above, and clears as the card
  /// slides off it.
  static const double _revealVeil = 0.6;

  static final Animatable<double> _reveal = Tween<double>(
    begin: _revealVeil,
    end: 0,
  ).chain(CurveTween(curve: slideOff));

  static final Animatable<double> _uncover = Tween<double>(
    begin: 1,
    end: 0,
  ).chain(_move);

  /// How far a full back swipe draws the page in as a card.
  static const double _backPreview = 0.8;

  static final Expando<bool> _pages = Expando<bool>();

  /// Whether [route] moves by this builder, so a back swipe can seek its pop.
  static bool moves(Route<dynamic> route) => _pages[route] ?? false;

  /// The value of a page's animation for a back swipe at [progress]: the
  /// card draws in evenly under the finger.
  static double backSwipeValue(double progress) =>
      1 - _dragTime.transform(_backPreview * progress.clamp(0, 1));

  @override
  Duration get transitionDuration => _duration;

  @override
  Duration get reverseTransitionDuration => _duration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    _pages[route] = true;
    return _PhonePageTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

/// A phone page between the page it covers and the page that covers it.
///
/// Which way each animation plays is read from the end it left and held
/// until it rests: a back swipe seeks the pop while the animation still
/// reports forward, and a cancelled one returns the way it came.
class _PhonePageTransition extends StatefulWidget {
  const _PhonePageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_PhonePageTransition> createState() => _PhonePageTransitionState();
}

// Navigator supplies a fresh focus and pointer wrapper on every tick.
// Deliver it to the leaf without rebuilding the transitions around it.
class _RouteContent extends InheritedWidget {
  const _RouteContent({required this.page, required super.child});

  final Widget page;

  static Widget read(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RouteContent>()!.page;

  @override
  bool updateShouldNotify(_RouteContent oldWidget) =>
      !identical(page, oldWidget.page);
}

class _PhonePageTransitionState extends State<_PhonePageTransition> {
  final ProxyAnimation _enter = ProxyAnimation();
  final ProxyAnimation _leave = ProxyAnimation();
  final ProxyAnimation _covered = ProxyAnimation();
  final _shade = ValueNotifier<double>(0);
  final ProxyAnimation _landing = ProxyAnimation();
  late final Listenable _cardTicks = Listenable.merge([_leave, _landing]);
  late final Animation<double> _opacity = isAndroidTv
      ? MaterialPhonePageTransitionsBuilder._solid.animate(_enter)
      : MaterialPhonePageTransitionsBuilder._arrive.animate(_enter);
  late final Widget _surface = Builder(builder: _buildSurface);

  late AnimationStatus _pageStatus = widget.animation.status;
  late AnimationStatus _coverStatus = widget.secondaryAnimation.status;
  late bool _leaving = _pageStatus == AnimationStatus.reverse;
  late bool _uncovering = _coverStatus == AnimationStatus.reverse;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_pageChanged);
    widget.secondaryAnimation.addStatusListener(_coverChanged);
    _covered.addListener(_updateShade);
    _connect();
  }

  @override
  void didUpdateWidget(_PhonePageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final page = !identical(oldWidget.animation, widget.animation);
    final cover = !identical(
      oldWidget.secondaryAnimation,
      widget.secondaryAnimation,
    );
    if (!page && !cover) return;
    // Reduced motion swaps a resting animation for the live one when a
    // back swipe starts: the swap is where the live one left rest.
    if (page) {
      oldWidget.animation.removeStatusListener(_pageChanged);
      widget.animation.addStatusListener(_pageChanged);
      _leaving = _fromTop(widget.animation, _pageStatus, _leaving);
      _pageStatus = widget.animation.status;
    }
    if (cover) {
      oldWidget.secondaryAnimation.removeStatusListener(_coverChanged);
      widget.secondaryAnimation.addStatusListener(_coverChanged);
      _uncovering = _fromTop(
        widget.secondaryAnimation,
        _coverStatus,
        _uncovering,
      );
      _coverStatus = widget.secondaryAnimation.status;
    }
    _connect();
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_pageChanged);
    widget.secondaryAnimation.removeStatusListener(_coverChanged);
    _covered.removeListener(_updateShade);
    _shade.dispose();
    super.dispose();
  }

  /// Whether [animation], [held] so far, plays from its completed end. Read
  /// where it leaves rest, from the end it is nearer: a route laid out
  /// offstage for its first frame reports completed before it has moved.
  static bool _fromTop(
    Animation<double> animation,
    AnimationStatus last,
    bool held,
  ) => animation.status.isAnimating && !last.isAnimating
      ? animation.value > 0.5
      : held;

  void _pageChanged(AnimationStatus status) {
    final leaving = _fromTop(widget.animation, _pageStatus, _leaving);
    _pageStatus = status;
    if (leaving == _leaving) return;
    _leaving = leaving;
    _connect();
  }

  void _coverChanged(AnimationStatus status) {
    final uncovering = _fromTop(
      widget.secondaryAnimation,
      _coverStatus,
      _uncovering,
    );
    _coverStatus = status;
    if (uncovering == _uncovering) return;
    _uncovering = uncovering;
    _connect();
  }

  // Parents are swapped under widgets that stay, so the page keeps its state.
  void _connect() {
    final page = widget.animation;
    _enter.parent = _leaving ? kAlwaysCompleteAnimation : page;
    _leave.parent = _leaving
        ? ReverseAnimation(page)
        : kAlwaysDismissedAnimation;
    // A pushed page lands as the card a popped page leaves as, so the two
    // read as one movement both ways; TV lands as a plain page.
    _landing.parent = _leaving || isAndroidTv
        ? kAlwaysDismissedAnimation
        : ReverseAnimation(
            MaterialPhonePageTransitionsBuilder._move.animate(page),
          );
    // Each direction starts fast: the covered page is back in place while
    // the card above it is still leaving.
    final cover = widget.secondaryAnimation;
    _covered.parent = _uncovering
        ? MaterialPhonePageTransitionsBuilder._uncover.animate(
            ReverseAnimation(cover),
          )
        : MaterialPhonePageTransitionsBuilder._move.animate(cover);
    _updateShade();
  }

  // The veil stops changing early in a push. Keep moving the page for
  // Hero coordinates without updating visibility or tickers again.
  void _updateShade() {
    final progress = widget.secondaryAnimation.value;
    _shade.value = isAndroidTv
        ? _covered.value
        : _uncovering
        ? MaterialPhonePageTransitionsBuilder._reveal.transform(1 - progress)
        : MaterialPhonePageTransitionsBuilder._hide.transform(progress);
  }

  @override
  Widget build(BuildContext context) =>
      _RouteContent(page: widget.child, child: _surface);

  Widget _buildSurface(BuildContext context) {
    // On a small motion budget, keep the page full size. Scaling live text
    // can rasterize every glyph at a different size on each frame.
    final slideOnly =
        !isAndroidTv &&
        MaterialMotionScope.of(context, MotionArea.pages) ==
            MaterialMotionTier.low;
    final width = MediaQuery.sizeOf(context).width;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    double shift(double fraction, double limit) =>
        direction *
        (width > 0 && !isAndroidTv
            ? math.min(fraction, limit / width)
            : fraction);
    final enter = shift(
      MaterialPhonePageTransitionsBuilder._enterShift,
      MaterialPhonePageTransitionsBuilder._enterReach,
    );
    final covered = shift(
      MaterialPhonePageTransitionsBuilder._coveredShift,
      MaterialPhonePageTransitionsBuilder._coveredReach,
    );
    return FadeTransition(
      opacity: _opacity,
      child: RepaintingSlideTransition(
        position: Tween<Offset>(
          begin: Offset(enter, 0),
          end: Offset.zero,
        ).chain(MaterialPhonePageTransitionsBuilder._move).animate(_enter),
        child: _LeavingCard(
          ticks: slideOnly ? _leave : _cardTicks,
          progress: _leave,
          landing: _landing,
          slideOnly: slideOnly,
          child: _CoveredPage(
            shade: _shade,
            child: RepaintingSlideTransition(
              position: Tween<Offset>(
                begin: Offset.zero,
                end: Offset(-covered, 0),
              ).animate(_covered),
              child: const Builder(builder: _RouteContent.read),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether a cover's Hero flies on a back swipe as it does on a back press.
/// A Material page follows the swipe, and a Hero that sat the swipe out
/// would ride off with the page instead of going back to its row.
bool heroFollowsBackSwipe(BuildContext context) => !context.isMornye;

/// A page with a transition of its own that the system back swipe can seek.
abstract interface class SwipedBackRoute {
  /// The value of the page's animation for a back swipe at [progress].
  double backSwipeValue(double progress);
}

/// An editor or local history entry can appear after the preview starts.
/// Checking popGestureEnabled again would reject every partial animation.
bool canFinishBackSwipe(PageRoute<dynamic> page) =>
    page.isCurrent &&
    !page.willHandlePopInternally &&
    page.popDisposition == RoutePopDisposition.pop;

/// Lets a Material phone page, or a page zoomed out of a card, follow the
/// system back swipe: the swipe seeks the page's own pop, and letting go
/// finishes it or puts the page back.
///
/// One observer for the app, given the navigators a back press pops from in
/// order, so the swipe reaches the route a press would (flutter#152323).
class PageBackSwipe with WidgetsBindingObserver {
  PageBackSwipe(this._navigators);

  final Iterable<NavigatorState?> Function() _navigators;
  PageRoute<dynamic>? _page;
  final _watched = Expando<bool>();

  PageRoute<dynamic>? _target() {
    for (final navigator in _navigators()) {
      if (navigator == null) continue;
      Route<dynamic>? top;
      navigator.popUntil((route) {
        top = route;
        return true;
      });
      final route = top;
      // A first route with no objection passes the press on, as maybePop
      // does; any other answer ends the search at this navigator.
      if (route == null || route.popDisposition == RoutePopDisposition.bubble) {
        continue;
      }
      return route is PageRoute &&
              (MaterialPhonePageTransitionsBuilder.moves(route) ||
                  route is MornyeZoomPageRoute ||
                  route is SwipedBackRoute) &&
              route.popGestureEnabled
          ? route
          : null;
    }
    return null;
  }

  double _value(PageRoute<dynamic> page, double progress) => switch (page) {
    final SwipedBackRoute own => own.backSwipeValue(progress),
    MornyeZoomPageRoute() => MornyeZoomPageRoute.backSwipeValue(progress),
    _ => MaterialPhonePageTransitionsBuilder.backSwipeValue(progress),
  };

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final page = _page = backEvent.isButtonEvent ? null : _target();
    if (page == null) return false;
    page.handleStartBackGesture(progress: _value(page, backEvent.progress));
    // Removing the route can detach it from the navigator before Android
    // sends cancel or commit. Watch once per route, even after many swipes.
    // The zoom route balances its own gesture when its detector goes away.
    if (page is! MornyeZoomPageRoute && _watched[page] != true) {
      _watched[page] = true;
      final owner = page.navigator!;
      page.completed.then((_) {
        if (_page != page) return;
        _page = null;
        if (owner.mounted && owner.userGestureInProgress) {
          owner.didStopUserGesture();
        }
      });
    }
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    final page = _page;
    page?.handleUpdateBackGestureProgress(
      progress: _value(page, backEvent.progress),
    );
  }

  @override
  void handleCommitBackGesture() {
    final page = _page;
    _page = null;
    if (page == null) return;
    if (!canFinishBackSwipe(page)) {
      page.handleCancelBackGesture();
      return;
    }
    // A zooming page closes itself onto its card.
    if (page is MornyeZoomPageRoute) {
      page.handleCommitBackGesture();
      return;
    }
    // Popped inside the gesture, the page leaves from where the finger
    // left it; the framework's own commit starts over from the full page.
    final navigator = page.navigator;
    navigator?.pop();
    navigator?.didStopUserGesture();
  }

  @override
  void handleCancelBackGesture() {
    _page?.handleCancelBackGesture();
    _page = null;
  }
}

/// A page on its way out: smaller and rounder on the standard curve, and
/// off to the trailing side on a cubic one, which barely moves at first. A
/// page on its way in has the same card shape for the travel [landing] has
/// left, and fills the screen as it comes to rest.
class _LeavingCard extends AnimatedWidget {
  const _LeavingCard({
    required Listenable ticks,
    required this.progress,
    required this.landing,
    required this.slideOnly,
    required this.child,
  }) : super(listenable: ticks);

  final Animation<double> progress;
  final Animation<double> landing;
  final bool slideOnly;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final time = progress.value;
    final back = MaterialPhonePageTransitionsBuilder.drawIn.transform(time);
    final drawnIn = slideOnly
        ? 0.0
        : time > 0
        ? back
        : landing.value;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    // A wide card draws in by no more than a large phone's does.
    final width = MediaQuery.sizeOf(context).width;
    var shrink = 1 - MaterialPhonePageTransitionsBuilder._cardScale;
    if (width > 0 && !isAndroidTv) {
      shrink = math.min(
        shrink,
        MaterialPhonePageTransitionsBuilder._cardInset * 2 / width,
      );
    }
    final radius = BorderRadius.circular(
      MaterialPhonePageTransitionsBuilder._cardRadius * drawnIn,
    );
    // Outlined as it draws in, so it stays apart from the page below even
    // where both are the same black.
    final outline = Theme.of(context).colorScheme.outlineVariant;
    // The finger already maps through the inverse of the draw-in curve.
    final distance = slideOnly
        ? back
        : MaterialPhonePageTransitionsBuilder.slideOff.transform(time);
    return FractionalTranslation(
      translation: Offset(distance * direction, 0),
      child: Transform.scale(
        scale: 1 - shrink * drawnIn,
        filterQuality: drawnIn > 0 ? PageScalePolicy.filterFor(context) : null,
        // Always in the tree, so the page keeps its state when it leaves.
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: drawnIn > 0 && !isAndroidTv
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: outline.withValues(alpha: outline.a * drawnIn),
                  ),
                )
              : const BoxDecoration(),
          child: ClipRRect(
            clipBehavior: drawnIn > 0 ? Clip.antiAlias : Clip.none,
            borderRadius: radius,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The moving page fades to the app surface, or dims under a scrim on TV.
class _CoveredPage extends AnimatedWidget {
  const _CoveredPage({required this.shade, required this.child})
    : super(listenable: shade);

  final ValueNotifier<double> shade;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final amount = shade.value;
    final page = Theme.of(context).scaffoldBackgroundColor;
    final tint = isAndroidTv
        ? Colors.black.withValues(
            alpha: MaterialPhonePageTransitionsBuilder._scrim * amount,
          )
        : page.withValues(alpha: page.a * amount);
    final visible = tint.a < 1;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(color: tint),
      // The veil can be solid long before Navigator mutes the route.
      // Skip its paint and tickers together, keeping layout and Hero positions.
      child: Visibility.maintain(
        visible: visible,
        child: ColoredBox(
          color: amount > 0 ? page : Colors.transparent,
          child: TickerMode(enabled: visible, child: child),
        ),
      ),
    );
  }
}

/// The Material desktop push: the new page slides 32dp in from the trailing
/// side on the standard spatial spring (no visible page-edge overshoot) and
/// fades in on the fast effects spring, over the page it covers, which stays
/// still. A pop slides and fades the page out on M3's standard accelerate
/// curve in a shorter exit.
///
/// It uses only a [FadeTransition] and a translation: no snapshot (the Zoom
/// builder's cost), and the one opacity layer lasts as long as the fade, not
/// the whole push. The covered page keeps no layer at all, unlike fade
/// forwards, which also fades and slides it by a quarter of the pane.
class DesktopPageTransitionsBuilder extends PageTransitionsBuilder {
  const DesktopPageTransitionsBuilder();

  static const double _distance = 32;

  static final SpringCurve _slide = SpringCurve.standardDefault;
  static final SpringCurve _fade = SpringCurve.effectsFast;

  static final Duration _duration = _slide.duration > _fade.duration
      ? _slide.duration
      : _fade.duration;

  static const Duration _reverseDuration = Duration(milliseconds: 200);

  static double _fraction(Duration part) =>
      part.inMicroseconds / _duration.inMicroseconds;

  static final Animatable<double> _slideIn = Tween<double>(begin: 1, end: 0)
      .chain(
        CurveTween(
          curve: Interval(0, _fraction(_slide.duration), curve: _slide),
        ),
      );

  static final Animatable<double> _fadeIn = CurveTween(
    curve: Interval(0, _fraction(_fade.duration), curve: _fade),
  );

  static final Animatable<double> _slideOut = CurveTween(
    curve: Easing.standardAccelerate,
  );

  static final Animatable<double> _fadeOut = Tween<double>(begin: 1, end: 0)
      .chain(
        CurveTween(
          curve: const Interval(0, 0.75, curve: Easing.standardAccelerate),
        ),
      );

  @override
  Duration get transitionDuration => _duration;

  @override
  Duration get reverseTransitionDuration => _reverseDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return DualTransitionBuilder(
      animation: animation,
      forwardBuilder: (context, animation, child) => FadeTransition(
        opacity: _fadeIn.animate(animation),
        child: _PageShift(offset: _slideIn.animate(animation), child: child),
      ),
      reverseBuilder: (context, animation, child) => IgnorePointer(
        ignoring: animation.status == AnimationStatus.forward,
        child: FadeTransition(
          opacity: _fadeOut.animate(animation),
          child: _PageShift(offset: _slideOut.animate(animation), child: child),
        ),
      ),
      child: child,
    );
  }
}

/// Moves [child] toward the trailing side by [offset] times
/// [DesktopPageTransitionsBuilder._distance].
class _PageShift extends AnimatedWidget {
  const _PageShift({required Animation<double> offset, required this.child})
    : super(listenable: offset);

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final value = (listenable as Animation<double>).value;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return Transform.translate(
      offset: Offset(
        value * direction * DesktopPageTransitionsBuilder._distance,
        0,
      ),
      child: child,
    );
  }
}
