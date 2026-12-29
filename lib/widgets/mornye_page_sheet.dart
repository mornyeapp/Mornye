import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoDynamicColor, kCupertinoModalBarrierColor;
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

/// The page sheet's fill: the elevated grouped background, a step above the
/// black page in dark mode so the sheet reads as a layer.
Color mornyePageSheetColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff1c1c1e)
    : const Color(0xfff2f2f7);

/// Marks the pages of a [showMornyePageSheet] sheet, so their headers and
/// grouped surfaces take the sheet's form.
class MornyePageSheetScope extends InheritedWidget {
  const MornyePageSheetScope({
    super.key,
    required this.close,
    required this.newScrollController,
    required super.child,
  });

  /// Dismisses the whole sheet.
  final VoidCallback close;

  /// A controller for another list whose top moves the sheet, such as the
  /// first page of a [MornyePageSheetPane]. The caller disposes of it.
  final ScrollController Function() newScrollController;

  static MornyePageSheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyePageSheetScope>();

  @override
  bool updateShouldNotify(MornyePageSheetScope oldWidget) => false;
}

/// One of the two panes a wide sheet shows side by side: the [list] on the
/// leading side, and the open page with its own navigator. The sheet's Close
/// button, a [MornyePageSheetClose], lies over both, so their headers leave
/// it out.
class MornyePageSheetPane extends InheritedWidget {
  const MornyePageSheetPane({
    super.key,
    required this.list,
    required super.child,
  });

  final bool list;

  static MornyePageSheetPane? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyePageSheetPane>();

  @override
  bool updateShouldNotify(MornyePageSheetPane oldWidget) =>
      oldWidget.list != list;
}

/// The Close button of a sheet with panes, in its top trailing corner. It
/// stays put while the pages under it come and go.
class MornyePageSheetClose extends StatelessWidget {
  const MornyePageSheetClose({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(
      top: MornyePageSheetHeader._top,
      end: MornyePageSheetHeader._edge,
    ),
    child: _SheetGlassButton(
      icon: Icons.close,
      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      onPressed:
          MornyePageSheetScope.maybeOf(context)?.close ??
          () => Navigator.maybePop(context),
    ),
  );
}

/// Presents [builder]'s page as a page sheet, the iOS 27 convention for an
/// account or settings sheet: it rises over the current page (tab bar
/// included) to just under the status bar, and pages pushed from it open
/// inside it. A drag down at the top of the first page, the Close button,
/// or Back on the first page dismisses it.
Future<T?> showMornyePageSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  ValueChanged<Animation<double>>? onSlide,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = _PageSheetRoute<T>(
    builder: builder,
    barrierColor: CupertinoDynamicColor.resolve(
      kCupertinoModalBarrierColor,
      context,
    ),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    reducedMotion: MediaQuery.disableAnimationsOf(context),
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
  );
  final popped = navigator.push(route);
  if (onSlide == null) return popped;
  // Keep the backdrop attached through the exit. The pop result alone
  // arrives when the sheet is still covering most of the shell.
  onSlide(route._slide);
  return route.reducedMotion ? popped : route.completed;
}

class _PageSheetRoute<T> extends PopupRoute<T>
    with SteadyStartRoute<T>, OverlayUnderlayRoute<T> {
  _PageSheetRoute({
    required this.builder,
    required this.barrierColor,
    required this.barrierLabel,
    required this.reducedMotion,
    required this.capturedThemes,
  });

  /// How far a full predictive back swipe lowers the sheet before release.
  static const double _backGesturePreview = 0.25;

  final WidgetBuilder builder;
  final bool reducedMotion;
  final CapturedThemes capturedThemes;

  /// Reported by [_PageSheetState] so predictive back previews sheet dismissal
  /// only when the inner navigator is on its first page.
  bool Function()? _canPopInner;
  _PageSheetBackGesture? _backGesture;
  bool _backGestureActive = false;

  @override
  final Color barrierColor;

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : MornyeMotion.slow.duration;

  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : MornyeMotion.fast.duration;

  /// True while a finger, and the settle after it, places the sheet.
  bool _followsFinger = false;
  late final CurvedAnimation _eased = CurvedAnimation(
    parent: animation!,
    curve: MornyeMotion.slow.curve,
    reverseCurve: MornyeMotion.fastLeaving,
  );

  @override
  void install() {
    super.install();
    WidgetsBinding.instance.addObserver(
      _backGesture = _PageSheetBackGesture(this),
    );
  }

  double get _height => subtreeContext?.size?.height ?? 0;

  late final _slide = animation!.drive(
    Animatable<double>.fromCallback(
      (value) => 1 - (_followsFinger ? value : _eased.value),
    ),
  );

  @override
  Rect Function(Size) barrierTintBounds(BuildContext context) {
    return MornyeSheetBackdropClipper(context, _slide).getClip;
  }

  /// Moves the sheet down by [delta] pixels and returns what is left over
  /// once it is fully open again, for the list to scroll.
  double _dragBy(double delta) {
    final controller = this.controller!;
    final height = _height;
    if (height <= 0 || !isCurrent) return delta;
    _followsFinger = true;
    setOverlayMotion(true);
    final next = controller.value - delta / height;
    if (next >= 1) {
      controller.value = 1;
      _followsFinger = false;
      setOverlayMotion(false);
      return (1 - next) * height;
    }
    controller.value = math.max(next, 0);
    return 0;
  }

  /// Ends a drag that moved the sheet, at [velocity] pixels a second
  /// downwards: it closes on a quick flick or past a third of the way.
  void _release(double velocity) {
    if (!_followsFinger) return;
    final controller = this.controller!;
    final height = _height;
    final offset = (1 - controller.value) * height;
    final unitVelocity = height > 0 ? -velocity / height : 0.0;
    final dismiss =
        isCurrent &&
        (velocity > 700 || (velocity > -300 && offset > height / 3));
    if (dismiss) {
      navigator!.pop();
      if (!reducedMotion) {
        controller.animateBackWith(
          SpringSimulation(
            MornyeMotion.fastSpring,
            controller.value,
            0,
            unitVelocity,
          ),
        );
      }
      return;
    }
    if (reducedMotion || controller.value >= 1) {
      controller.value = 1;
      _followsFinger = false;
      setOverlayMotion(false);
      return;
    }
    controller
        .animateWith(
          SpringSimulation(
            MornyeMotion.standardSpring,
            controller.value,
            1,
            unitVelocity,
          ),
        )
        // A new drag or a pop cancels the settle and keeps the finger mode.
        .then((_) {
          if (!isActive) return;
          controller.value = 1;
          _followsFinger = false;
          setOverlayMotion(false);
        });
  }

  bool _startBackGesture(PredictiveBackEvent event) {
    if (event.isButtonEvent ||
        !isCurrent ||
        reducedMotion ||
        (_canPopInner?.call() ?? false) ||
        popDisposition != RoutePopDisposition.pop ||
        !(controller?.isCompleted ?? false)) {
      return false;
    }
    _backGestureActive = true;
    _followsFinger = true;
    setOverlayMotion(true);
    navigator?.didStartUserGesture();
    _updateBackGesture(event);
    return true;
  }

  void _updateBackGesture(PredictiveBackEvent event) {
    if (!_backGestureActive || !isCurrent) return;
    controller?.value = (1 - _backGesturePreview * event.progress).clamp(
      0.0,
      1.0,
    );
  }

  void _commitBackGesture() {
    if (!_backGestureActive) return;
    _backGestureActive = false;
    final nav = navigator;
    if (isCurrent) {
      nav?.pop();
      if (!reducedMotion && controller != null) {
        controller!.animateBackWith(
          SpringSimulation(MornyeMotion.fastSpring, controller!.value, 0, 0),
        );
      }
    } else if (isActive) {
      controller?.value = 1;
      _followsFinger = false;
      setOverlayMotion(false);
    }
    nav?.didStopUserGesture();
  }

  void _cancelBackGesture() {
    if (!_backGestureActive) return;
    _backGestureActive = false;
    navigator?.didStopUserGesture();
    if (!isActive || controller == null) return;
    if (reducedMotion) {
      controller!.value = 1;
      _followsFinger = false;
      setOverlayMotion(false);
      return;
    }
    controller!
        .animateWith(
          SpringSimulation(
            MornyeMotion.standardSpring,
            controller!.value,
            1,
            0,
          ),
        )
        .then((_) {
          if (!isActive) return;
          controller!.value = 1;
          _followsFinger = false;
          setOverlayMotion(false);
        });
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => capturedThemes.wrap(_PageSheet(route: this));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      FractionalTranslation(translation: Offset(0, _slide.value), child: child);

  @override
  void dispose() {
    if (_backGesture case final observer?) {
      WidgetsBinding.instance.removeObserver(observer);
    }
    _canPopInner = null;
    _eased.dispose();
    super.dispose();
  }
}

/// Feeds Android predictive back to the root page of a [showMornyePageSheet]
/// so a back swipe lowers the sheet smoothly under the finger.
class _PageSheetBackGesture with WidgetsBindingObserver {
  _PageSheetBackGesture(this.route);

  final _PageSheetRoute<Object?> route;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) =>
      route._startBackGesture(backEvent);

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      route._updateBackGesture(backEvent);

  @override
  void handleCommitBackGesture() => route._commitBackGesture();

  @override
  void handleCancelBackGesture() => route._cancelBackGesture();
}

/// The opaque sheet hides the shell below its rounded corners. Keep the
/// visible strip live, including video, without drawing the hidden glass bar.
class MornyeSheetBackdropClipper extends CustomClipper<Rect> {
  MornyeSheetBackdropClipper(BuildContext context, this._slide)
    : _height =
          MediaQuery.paddingOf(context).top +
          _PageSheetState._topGap +
          _PageSheetState._radius,
      super(reclip: _slide);

  final double _height;
  final Animation<double> _slide;

  @override
  Rect getClip(Size size) {
    final offset = _slide.value;
    // An overshooting spring can briefly uncover the bottom edge too.
    if (offset < 0) return Offset.zero & size;
    final height = _height + offset * size.height;
    return Rect.fromLTWH(0, 0, size.width, math.min(size.height, height));
  }

  @override
  bool shouldReclip(MornyeSheetBackdropClipper oldClipper) =>
      oldClipper._height != _height || oldClipper._slide != _slide;
}

class _PageSheet extends StatefulWidget {
  const _PageSheet({required this.route});

  final _PageSheetRoute<Object?> route;

  @override
  State<_PageSheet> createState() => _PageSheetState();
}

class _PageSheetState extends State<_PageSheet> {
  /// The strip of the page behind that shows under the status bar.
  static const double _topGap = 10;
  static const double _radius = 38;

  static final _themes = Expando<ThemeData>();

  final _navigatorKey = GlobalKey<NavigatorState>();
  late final _scroll = _SheetScrollController(widget.route);

  @override
  void initState() {
    super.initState();
    widget.route._canPopInner = () =>
        _navigatorKey.currentState?.canPop() ?? false;
  }

  void _close() {
    if (widget.route.isCurrent) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    widget.route._canPopInner = null;
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final theme = Theme.of(context);
    final color = mornyePageSheetColor(context);
    final sheetTheme = _themes[theme] ??= theme.copyWith(
      scaffoldBackgroundColor: color,
      colorScheme: theme.colorScheme.copyWith(surface: color),
      appBarTheme: theme.appBarTheme.copyWith(backgroundColor: color),
    );
    return Padding(
      padding: EdgeInsets.only(top: media.padding.top + _topGap),
      child: ClipRSuperellipse(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(_radius),
        ),
        child: ColoredBox(
          color: color,
          child: LayoutBuilder(
            builder: (context, constraints) => MediaQuery(
              // Pages lay out in the sheet, below the status bar.
              data: media
                  .removePadding(removeTop: true)
                  .removeViewPadding(removeTop: true)
                  .copyWith(size: constraints.biggest),
              child: Theme(
                data: sheetTheme,
                child: MornyePageSheetScope(
                  close: _close,
                  newScrollController: () =>
                      _SheetScrollController(widget.route),
                  child: HeroControllerScope.none(
                    child: NavigatorPopHandler<Object?>(
                      onPopWithResult: (_) =>
                          _navigatorKey.currentState?.maybePop(),
                      child: Navigator(
                        key: _navigatorKey,
                        onGenerateInitialRoutes: (_, _) => [
                          SteadyPageRoute<void>(
                            builder: (context) => PrimaryScrollController(
                              controller: _scroll,
                              child: widget.route.builder(context),
                            ),
                          ),
                        ],
                      ),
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

/// The first page's list: a drag down at its top moves the sheet instead.
class _SheetScrollController extends ScrollController {
  _SheetScrollController(this.sheet);

  final _PageSheetRoute<Object?> sheet;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SheetScrollPosition(
    sheet: sheet,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    debugLabel: debugLabel,
  );
}

class _SheetScrollPosition extends ScrollPositionWithSingleContext {
  _SheetScrollPosition({
    required this.sheet,
    required super.physics,
    required super.context,
    super.oldPosition,
    super.initialPixels,
    super.keepScrollOffset,
    super.debugLabel,
  });

  final _PageSheetRoute<Object?> sheet;
  bool _movesSheet = false;

  @override
  void applyUserOffset(double delta) {
    if (axis == Axis.vertical &&
        (_movesSheet || (delta > 0 && pixels <= minScrollExtent))) {
      final rest = sheet._dragBy(delta);
      _movesSheet = sheet._followsFinger;
      if (rest != 0) super.applyUserOffset(rest);
      return;
    }
    super.applyUserOffset(delta);
  }

  @override
  void goBallistic(double velocity) {
    if (_movesSheet) {
      _movesSheet = false;
      sheet._release(-velocity);
      super.goBallistic(0);
      return;
    }
    super.goBallistic(velocity);
  }

  @override
  void dispose() {
    if (_movesSheet) sheet._release(0);
    super.dispose();
  }
}

/// The fixed header of a page in a [showMornyePageSheet] sheet. The first
/// page shows its title at the leading edge and a round glass Close button;
/// a pushed page shows a round glass Back button and its title centered.
class MornyePageSheetHeader extends StatelessWidget {
  const MornyePageSheetHeader({
    super.key,
    required this.title,
    this.actions,
    this.alignToContent = true,
  });

  final String title;
  final List<Widget>? actions;

  /// Lines the header up with content centered by [wideListInset].
  final bool alignToContent;

  static const double _button = 44;
  static const double _top = 16;
  static const double _bottom = 12;
  static const double _edge = 16;

  @override
  Widget build(BuildContext context) {
    final scope = MornyePageSheetScope.maybeOf(context);
    final pane = MornyePageSheetPane.maybeOf(context);
    final first = ModalRoute.of(context)?.isFirst ?? true;
    // A page beside its list is named like a pushed one, with no way back.
    final root = first && (pane?.list ?? true);
    final textTheme = Theme.of(context).textTheme;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final titleStyle = root
        ? textTheme.titleLarge?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
            color: onSurface,
          )
        : textTheme.titleMedium?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: onSurface,
          );
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(titleStyle?.fontSize ?? 17) *
        math.max(1.35, titleStyle?.height ?? 0);
    final rowHeight = math.max(_button, lineHeight);
    final inset = alignToContent ? wideListInset(context) : 0.0;
    final text = Semantics(
      header: true,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: titleStyle,
      ),
    );
    final trailing = [...?actions];
    final Widget row;
    if (root) {
      row = Row(
        children: [
          const SizedBox(width: 4),
          Expanded(child: text),
          ...trailing,
          if (pane == null) ...[
            const SizedBox(width: 12),
            _SheetGlassButton(
              icon: Icons.close,
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: scope?.close ?? () => Navigator.maybePop(context),
            ),
          ],
        ],
      );
    } else {
      // The sheet's Close button lies over the end of this row.
      if (pane != null && inset < _button + 12) {
        trailing.add(SizedBox(width: _button + 12 - inset));
      }
      // A title too long for one line, as a computer's name can make it,
      // takes two in the same row while they still read apart.
      final twoLineHeight =
          rowHeight /
          2 /
          MediaQuery.textScalerOf(context).scale(titleStyle?.fontSize ?? 17);
      row = NavigationToolbar(
        leading: first
            ? null
            : _SheetGlassButton(
                icon: Icons.arrow_back,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
              ),
        middle: twoLineHeight < 1.15
            ? text
            : LayoutBuilder(
                builder: (context, constraints) {
                  final painter = TextPainter(
                    text: TextSpan(
                      text: title,
                      style: DefaultTextStyle.of(
                        context,
                      ).style.merge(titleStyle),
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    locale: Localizations.maybeLocaleOf(context),
                    maxLines: 1,
                  )..layout(maxWidth: constraints.maxWidth);
                  final cut = painter.didExceedMaxLines;
                  painter.dispose();
                  if (!cut) return text;
                  return Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      textWidthBasis: TextWidthBasis.longestLine,
                      style: titleStyle?.copyWith(height: twoLineHeight),
                    ),
                  );
                },
              ),
        trailing: trailing.isEmpty
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: trailing),
        middleSpacing: 12,
      );
    }
    final color = Theme.of(context).scaffoldBackgroundColor;
    return SliverPersistentHeader(
      pinned: true,
      delegate: _SheetHeaderDelegate(
        extent: _top + rowHeight + _bottom,
        color: color,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            _edge + inset,
            _top,
            _edge + inset,
            _bottom,
          ),
          child: SizedBox(height: rowHeight, child: row),
        ),
      ),
    );
  }
}

class _SheetHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _SheetHeaderDelegate({
    required this.extent,
    required this.color,
    required this.child,
  });

  final double extent;
  final Color color;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => BarBlurBuilder(
    // The scroll edge effect: content softens as it passes under the
    // controls, or fades out without blur, and nothing at rest is covered.
    builder: (context, blur) => Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        if (blur)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: MornyePageSheetHeader._bottom,
            child: TopBarFrost(color: color),
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 1 - MornyePageSheetHeader._bottom / extent, 1],
                colors: [color, color, color.withValues(alpha: 0)],
              ),
            ),
          ),
        child,
      ],
    ),
  );

  @override
  bool shouldRebuild(_SheetHeaderDelegate oldDelegate) =>
      oldDelegate.extent != extent ||
      oldDelegate.color != color ||
      oldDelegate.child != child;
}

/// A 44 pt round glass control of the functional layer, as the Mornye
/// collection headers draw theirs.
class _SheetGlassButton extends ConsumerWidget {
  const _SheetGlassButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  static const double _size = MornyePageSheetHeader._button;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A style switch made inside the sheet keeps a working control.
    if (!context.isMornye) {
      return HeaderCircleButton(
        icon: icon,
        tooltip: tooltip,
        onPressed: onPressed,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return SizedBox.square(
      dimension: _size,
      child: MornyeGlassPress(
        radius: _size / 2,
        child: MornyeGlass.navigation(
          radius: _size / 2,
          tintColor: dark ? Colors.black : Colors.white,
          tintOpacity: dark ? 0.45 : 0.55,
          blurEnabled: ref.watch(mornyeBlurEnabledProvider),
          child: IconButton(
            onPressed: onPressed,
            tooltip: tooltip,
            icon: AppIcon(mornyeIconFor(icon), size: 22),
            style: IconButton.styleFrom(
              minimumSize: const Size.square(_size),
              maximumSize: const Size.square(_size),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
