import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';

/// Bounds of the tapped control or row: its top left on screen, its size in
/// layout pixels.
Rect? mornyeMenuAnchor(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  if (box.size.height > MediaQuery.sizeOf(context).height * 0.65) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// A control with no round shape of its own that a menu opens from: a bare
/// icon glyph, or a button sharing one glass capsule with others. The
/// menu's glass presses it back as it returns, and it springs to rest. Put
/// it above the context given to [showMornyeContextMenu].
class MornyeMenuReturn extends StatefulWidget {
  const MornyeMenuReturn({super.key, required this.child});

  final Widget child;

  @override
  State<MornyeMenuReturn> createState() => MornyeMenuReturnState();
}

class MornyeMenuReturnState extends State<MornyeMenuReturn>
    with SingleTickerProviderStateMixin {
  /// How small the control gets under the returning glass.
  static const pressedScale = 0.78;

  late final _controller = AnimationController(vsync: this);
  late final _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: pressedScale,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 28,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: pressedScale,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 72,
    ),
  ]).animate(_controller);

  /// Presses the control in and lets it spring back.
  void push() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _controller
      ..duration = MotionPace.duration(const Duration(milliseconds: 420))
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// The glass grows from nothing and returns to nothing. [roundControl] is
/// for a round glass toolbar button standing alone: the glass then starts
/// and ends as a round drop of that button's size. A [MornyeMenuReturn]
/// above [context] is never round, and is pushed as the glass returns.
///
/// [preview] is for a held item, usually a [MornyeMenuPreview]: a card lifts
/// from the item to a place where the pair fits, and the menu opens under
/// it. A caller that can hide the item gives [onLift], told true before the
/// card leaves it and false as the card lands back on it; the card is then
/// the item itself, moving, and not a copy fading in over it.
///
/// On desktop the menu opens as a [CompactMenu] under [anchor] instead, with
/// no glass, motion or preview.
Future<T?> showMornyeContextMenu<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Rect? anchor,
  Offset? origin,
  bool preferAbove = false,
  bool roundControl = false,
  double maxWidth = mornyeMenuWidth,
  Widget? preview,
  ValueChanged<bool>? onLift,
}) {
  if (isDesktopPlatform) {
    return showCompactMenu<T>(
      context: context,
      anchor: anchor ?? mornyeMenuAnchor(context),
      preferAbove: preferAbove,
      builder: builder,
    );
  }
  // A short window has no room for both; the menu matters more.
  final held = MediaQuery.sizeOf(context).height >= 520 ? preview : null;
  _PreviewLift? flight;
  final navigator = Navigator.of(context, rootNavigator: true);
  final control = context.findAncestorStateOfType<MornyeMenuReturnState>();
  final plain = !roundControl || control != null;
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final screenAnchor = anchor ?? mornyeMenuAnchor(context);
  // Interface size scales the overlay, so screen points must be mapped in.
  final overlay = navigator.overlay?.context.findRenderObject();
  final target = screenAnchor == null || overlay is! RenderBox
      ? screenAnchor
      : overlay.globalToLocal(screenAnchor.topLeft) & screenAnchor.size;
  final flightOrigin =
      origin ??
      (target == null || overlay is! RenderBox
          ? target?.center
          : overlay.localToGlobal(target.center));
  final reduce = MediaQuery.disableAnimationsOf(context);
  final route = _MenuRoute<T>(
    barrierColor: Colors.black.withValues(alpha: 0.12),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: reduce
        ? Duration.zero
        : MornyeMotion.glassMorph.duration,
    closeDuration: reduce
        ? Duration.zero
        : MotionPace.duration(const Duration(milliseconds: 240)),
    // Opacity layers isolate a BackdropFilter from the underlying artwork.
    transitionBuilder: (_, _, _, child) => child,
    pageBuilder: (context, animation, _) {
      final padding = MediaQuery.paddingOf(context);
      final viewInsets = MediaQuery.viewInsetsOf(context);
      final insets = padding.copyWith(
        bottom: math.max(padding.bottom, viewInsets.bottom),
      );
      if (held != null) {
        final lift = flight ??= _PreviewLift(animation, onLift);
        return Semantics(
          scopesRoute: true,
          namesRoute: true,
          label: MaterialLocalizations.of(context).popupMenuLabel,
          explicitChildNodes: true,
          child: CustomMultiChildLayout(
            delegate: _PreviewedMenuLayout(
              lift: lift,
              anchor: target,
              maxWidth: maxWidth,
              padding: insets,
            ),
            children: [
              // Sizes the pair; the card that is seen flies to it.
              LayoutId(
                id: _MenuSlot.measure,
                child: Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: themes.wrap(held),
                ),
              ),
              LayoutId(
                id: _MenuSlot.preview,
                child: _PreviewCard(
                  lift: lift,
                  width: math.min(
                    MornyeMenuPreview.width,
                    math.max(
                      0.0,
                      MediaQuery.sizeOf(context).width -
                          insets.horizontal -
                          _PreviewedMenuLayout._margin * 2,
                    ),
                  ),
                  child: themes.wrap(held),
                ),
              ),
              LayoutId(
                id: _MenuSlot.menu,
                child: _MenuFlight(
                  animation: animation,
                  anchor: null,
                  growFrom: Alignment.topCenter,
                  unrolls: true,
                  dropSize: 0,
                  onReturn: null,
                  child: themes.wrap(Builder(builder: builder)),
                ),
              ),
            ],
          ),
        );
      }
      return Semantics(
        scopesRoute: true,
        namesRoute: true,
        label: MaterialLocalizations.of(context).popupMenuLabel,
        explicitChildNodes: true,
        child: CustomSingleChildLayout(
          delegate: _MenuLayout(
            anchor: target,
            preferAbove: preferAbove,
            maxWidth: maxWidth,
            textDirection: Directionality.of(context),
            padding: insets,
          ),
          child: _MenuFlight(
            animation: animation,
            anchor: flightOrigin,
            dropSize: plain ? 0 : _toolbarDropSize,
            onReturn: control?.push,
            child: themes.wrap(Builder(builder: builder)),
          ),
        ),
      );
    },
  );
  if (held != null && onLift != null) {
    // Hidden in the frame the card first stands in its place.
    onLift(true);
    route.completed.whenComplete(() => onLift(false));
  }
  return navigator.push<T>(route);
}

/// Fraction of the opening flight that width trails height, so the drop
/// elongates vertically before spreading to the menu's width.
const double _widthDelay = 0.08;

/// A dialog route that closes faster than it opens and freezes the underlying
/// Mornye shell into a single texture while pouring open or closed.
class _MenuRoute<T> extends RawDialogRoute<T> with OverlayUnderlayRoute<T> {
  _MenuRoute({
    required super.pageBuilder,
    required super.barrierColor,
    required super.barrierLabel,
    required super.transitionBuilder,
    required super.transitionDuration,
    required Duration closeDuration,
  }) : _closeDuration = closeDuration;

  final Duration _closeDuration;

  @override
  Duration get reverseTransitionDuration => _closeDuration;
}

/// How far along the opening rows start taking presses.
const double _pressableFrom = 0.38;

/// A menu's width unless its caller sets one: the system's own, so a menu
/// reads as a small panel over the page and not as a sheet.
const double mornyeMenuWidth = 250;

/// The drop a menu pours out of: the size of a round toolbar button.
const double _toolbarDropSize = 44;

/// How far into the closing the glass reaches its control.
const double _returnsAt = 0.5;

/// The route's progress, which the menu's glass follows.
class _MenuFlight extends InheritedWidget {
  const _MenuFlight({
    required this.animation,
    required this.anchor,
    required this.dropSize,
    required this.onReturn,
    required super.child,
    this.growFrom = Alignment.center,
    this.unrolls = false,
  });

  final Animation<double> animation;

  /// Center of the control the menu pours out of, in global coordinates.
  final Offset? anchor;

  /// Where on its own box the glass grows from when there is no [anchor].
  final Alignment growFrom;

  /// Whether the glass is its full width from the start and only runs
  /// down, as a menu under a held item's card does.
  final bool unrolls;

  /// Side of the round drop the glass starts and ends as; zero for none.
  final double dropSize;

  /// Called once as the closing glass reaches its control.
  final VoidCallback? onReturn;

  static _MenuFlight? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MenuFlight>();

  @override
  bool updateShouldNotify(_MenuFlight oldWidget) =>
      animation != oldWidget.animation ||
      anchor != oldWidget.anchor ||
      growFrom != oldWidget.growFrom ||
      unrolls != oldWidget.unrolls ||
      dropSize != oldWidget.dropSize;
}

/// One axis of the Liquid Glass opening on [MornyeMotion.glassMorph],
/// delayed by [delay] (a fraction of the flight).
double _pour(double progress, double delay) {
  final t = delay <= 0
      ? progress.clamp(0.0, 1.0)
      : ((progress - delay) / (1 - delay)).clamp(0.0, 1.0);
  return MornyeMotion.glassMorph.curve.transform(t);
}

/// Sizes shared by the two render objects of a morphing menu.
class _MenuGeometry {
  /// What the menu's content asks for, and so the glass at rest.
  BoxConstraints constraints = const BoxConstraints();
  Size resting = Size.zero;

  /// Top left of the glass inside the resting box, changing with the morph.
  Offset position = Offset.zero;
}

/// Pours the glass out of its control like water: a drop at the control runs
/// down into a tall oval, then spreads to the menu's width and settles with a
/// subtle Liquid Glass spring overshoot. The panel changes size with its rim
/// and corners while the rows wait in place and fade up inside.
class _LiquidMenuGlass extends StatefulWidget {
  const _LiquidMenuGlass({
    required this.flight,
    required this.glass,
    required this.child,
  });

  final _MenuFlight flight;
  final Widget Function(double radius, Widget child) glass;
  final Widget child;

  @override
  State<_LiquidMenuGlass> createState() => _LiquidMenuGlassState();
}

class _LiquidMenuGlassState extends State<_LiquidMenuGlass> {
  static const double _restingRadius = 28;

  final _geometry = _MenuGeometry();
  double? _closingFrom;
  double _closingWidth = 1;
  double _closingHeight = 1;
  bool _returned = false;

  @override
  void initState() {
    super.initState();
    widget.flight.animation
      ..addStatusListener(_onStatus)
      ..addListener(_onTick);
  }

  @override
  void didUpdateWidget(_LiquidMenuGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    final animation = widget.flight.animation;
    if (animation == oldWidget.flight.animation) return;
    oldWidget.flight.animation
      ..removeStatusListener(_onStatus)
      ..removeListener(_onTick);
    animation
      ..addStatusListener(_onStatus)
      ..addListener(_onTick);
  }

  @override
  void dispose() {
    widget.flight.animation
      ..removeStatusListener(_onStatus)
      ..removeListener(_onTick);
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.reverse) return;
    // Closes from wherever the opening had reached.
    final progress = widget.flight.animation.value;
    _closingFrom = progress;
    _closingHeight = _pour(progress, 0);
    _closingWidth = _pour(progress, _widthDelay);
  }

  /// Tells the control once that the closing glass has reached it. A tick is
  /// outside the build, so the control may start its own motion from here.
  void _onTick() {
    final from = _closingFrom;
    if (_returned || from == null || from <= 0) return;
    if (1 - widget.flight.animation.value / from < _returnsAt) return;
    _returned = true;
    widget.flight.onReturn?.call();
  }

  @override
  Widget build(BuildContext context) {
    final animation = widget.flight.animation;
    final dropSize = widget.flight.dropSize;
    final unrolls = widget.flight.unrolls;
    final closeCurve = MornyeMotion.fast.curve;
    final fadeCurve = MornyeMotion.effectsFast.curve;
    final lightGlassWhileMoving =
        defaultTargetPlatform == TargetPlatform.android &&
        Theme.of(context).brightness == Brightness.light;
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: widget.child),
      builder: (context, content) {
        final from = _closingFrom;
        final double width;
        final double height;
        final double fade;
        if (from != null && from > 0) {
          final closing = 1 - (animation.value / from).clamp(0.0, 1.0);
          // Drawn back into the control on Apple's fast spring, width first.
          width = unrolls
              ? 1
              : _closingWidth *
                    (1 -
                        closeCurve.transform((closing * 1.15).clamp(0.0, 1.0)));
          height = _closingHeight * (1 - closeCurve.transform(closing));
          fade = 1 - const Interval(0, 0.45).transform(closing);
        } else {
          final progress = animation.value;
          width = unrolls ? 1 : _pour(progress, _widthDelay);
          height = _pour(progress, 0);
          fade = Interval(0.14, 0.46, curve: fadeCurve).transform(progress);
        }
        final resting = _geometry.resting;
        final shortest = math.min(
          lerpDouble(dropSize, resting.width, width)!,
          lerpDouble(dropSize, resting.height, height)!,
        );
        // A drop is round; the corners tighten as it spreads.
        final radius = math.min(
          shortest / 2,
          lerpDouble(
            shortest / 2,
            _restingRadius,
            Curves.easeInCubic.transform(width.clamp(0.0, 1.0)),
          )!,
        );
        final surface = widget.glass(
          radius,
          _MenuContent(
            geometry: _geometry,
            width: width,
            height: height,
            dropSize: dropSize,
            // The rows keep their full width. Reveal them when that width
            // fits inside the glass, so a label never starts halfway across.
            child: Opacity(
              opacity:
                  fade * const Interval(0.94, 1).transform(width.clamp(0, 1)),
              child: content,
            ),
          ),
        );
        return IgnorePointer(
          ignoring:
              animation.value < _pressableFrom ||
              animation.status == AnimationStatus.reverse,
          // With no drop the glass ends as nothing: laid out, not painted.
          // It keeps its size: a menu placed by its height must not move
          // once the glass shows. Before the first layout there is no size
          // to go by, and with reduced motion no later frame, so the
          // progress decides.
          child: Visibility(
            visible:
                dropSize != 0 ||
                (resting.isEmpty ? math.min(width, height) > 0 : shortest >= 1),
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: _MenuFrame(
              geometry: _geometry,
              anchor: widget.flight.anchor,
              growFrom: widget.flight.growFrom,
              width: width,
              height: height,
              dropSize: dropSize,
              child: lightGlassWhileMoving
                  ? MornyeMovingGlass(
                      moving: animation.status.isAnimating,
                      child: surface,
                    )
                  : surface,
            ),
          ),
        );
      },
    );
  }
}

/// Takes the menu's resting space and places the glass inside it.
class _MenuFrame extends SingleChildRenderObjectWidget {
  const _MenuFrame({
    required this.geometry,
    required this.anchor,
    required this.growFrom,
    required this.width,
    required this.height,
    required this.dropSize,
    required super.child,
  });

  final _MenuGeometry geometry;
  final Offset? anchor;
  final Alignment growFrom;
  final double width;
  final double height;
  final double dropSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMenuFrame(
    geometry,
    anchor: anchor,
    growFrom: growFrom,
    widthProgress: width,
    heightProgress: height,
    dropSize: dropSize,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderMenuFrame renderObject) {
    if (renderObject.anchor == anchor &&
        renderObject.growFrom == growFrom &&
        renderObject.widthProgress == width &&
        renderObject.heightProgress == height &&
        renderObject.dropSize == dropSize) {
      return;
    }
    renderObject
      ..anchor = anchor
      ..growFrom = growFrom
      ..widthProgress = width
      ..heightProgress = height
      ..dropSize = dropSize
      ..markNeedsPaint();
  }
}

class _RenderMenuFrame extends RenderProxyBox {
  _RenderMenuFrame(
    this.geometry, {
    required this.anchor,
    required this.growFrom,
    required this.widthProgress,
    required this.heightProgress,
    required this.dropSize,
  });

  final _MenuGeometry geometry;
  Offset? anchor;
  Alignment growFrom;
  double widthProgress;
  double heightProgress;
  double dropSize;

  @override
  void performLayout() {
    geometry.constraints = constraints;
    final content = child!;
    // Unbounded: the glass takes its size from [_RenderMenuContent].
    content.layout(const BoxConstraints(), parentUsesSize: true);
    size = constraints.constrain(Size.copy(geometry.resting));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final origin = anchor == null
        ? growFrom.alongSize(size)
        : globalToLocal(anchor!);
    final drop = origin - Offset(dropSize, dropSize) / 2;
    geometry.position = Offset(
      drop.dx * (1 - widthProgress),
      drop.dy * (1 - heightProgress),
    );
    context.paintChild(child!, offset + geometry.position);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(
      geometry.position.dx,
      geometry.position.dy,
      0,
      1,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: geometry.position,
        position: position,
        hitTest: (result, transformed) =>
            child!.hitTest(result, position: transformed),
      );
}

/// Lays the rows out at their resting size inside the morphing glass, and
/// holds them still on screen as the glass moves around them.
class _MenuContent extends SingleChildRenderObjectWidget {
  const _MenuContent({
    required this.geometry,
    required this.width,
    required this.height,
    required this.dropSize,
    required super.child,
  });

  final _MenuGeometry geometry;
  final double width;
  final double height;
  final double dropSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMenuContent(
    geometry,
    widthProgress: width,
    heightProgress: height,
    dropSize: dropSize,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMenuContent renderObject,
  ) {
    if (renderObject.widthProgress == width &&
        renderObject.heightProgress == height &&
        renderObject.dropSize == dropSize) {
      return;
    }
    renderObject
      ..widthProgress = width
      ..heightProgress = height
      ..dropSize = dropSize
      ..markNeedsLayout();
  }
}

class _RenderMenuContent extends RenderProxyBox {
  _RenderMenuContent(
    this.geometry, {
    required this.widthProgress,
    required this.heightProgress,
    required this.dropSize,
  });

  final _MenuGeometry geometry;
  double widthProgress;
  double heightProgress;
  double dropSize;

  @override
  void performLayout() {
    final content = child!;
    content.layout(geometry.constraints, parentUsesSize: true);
    final resting = content.size;
    geometry.resting = resting;
    size = Size(
      math.max(lerpDouble(dropSize, resting.width, widthProgress)!, 0),
      math.max(lerpDouble(dropSize, resting.height, heightProgress)!, 0),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    context.paintChild(child!, offset - geometry.position);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(
      -geometry.position.dx,
      -geometry.position.dy,
      0,
      1,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: -geometry.position,
        position: position,
        hitTest: (result, transformed) =>
            child!.hitTest(result, position: transformed),
      );
}

class _MenuLayout extends SingleChildLayoutDelegate {
  const _MenuLayout({
    required this.anchor,
    required this.padding,
    required this.preferAbove,
    required this.maxWidth,
    required this.textDirection,
  });

  final Rect? anchor;
  final EdgeInsets padding;
  final bool preferAbove;
  final double maxWidth;
  final TextDirection textDirection;
  static const double _margin = 16;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(
      maxWidth,
      math.max(0.0, constraints.maxWidth - padding.horizontal - _margin * 2),
    );
    var height = math.max(
      0.0,
      constraints.maxHeight - padding.vertical - _margin * 2,
    );
    final above = (anchor?.top ?? 0) - padding.top - _margin - 8;
    if (preferAbove && above >= 160) height = math.min(height, above);
    return BoxConstraints(minWidth: width, maxWidth: width, maxHeight: height);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = padding.left + _margin;
    final top = padding.top + _margin;
    final right = math.max(
      left,
      size.width - padding.right - _margin - childSize.width,
    );
    final bottom = math.max(
      top,
      size.height - padding.bottom - _margin - childSize.height,
    );
    final x = anchor == null
        ? (size.width - childSize.width) / 2
        : textDirection == TextDirection.rtl
        ? anchor!.left
        : anchor!.right - childSize.width;
    var y = size.height * 0.18;
    if (anchor != null) {
      final above = anchor!.top - childSize.height - 8;
      final below = anchor!.bottom + 8;
      if (preferAbove) {
        y = above >= top
            ? above
            : below <= bottom
            ? below
            : top;
      } else {
        y = below <= bottom
            ? below
            : above >= top
            ? above
            : bottom;
      }
    }
    return Offset(x.clamp(left, right), y.clamp(top, bottom));
  }

  @override
  bool shouldRelayout(_MenuLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      padding != oldDelegate.padding ||
      maxWidth != oldDelegate.maxWidth ||
      preferAbove != oldDelegate.preferAbove ||
      textDirection != oldDelegate.textDirection;
}

enum _MenuSlot { measure, preview, menu }

/// How far a held item's card has lifted: zero on the item, one in its
/// place over the menu. A close goes back from wherever the opening had
/// reached.
class _PreviewLift {
  _PreviewLift(this.animation, this.onLift) {
    animation
      ..addStatusListener(_onStatus)
      ..addListener(_onTick);
  }

  final Animation<double> animation;

  /// See [showMornyeContextMenu]; null while the item stays on screen.
  final ValueChanged<bool>? onLift;

  /// How much of the way back is left when the item shows again under the
  /// landing card.
  static const double _landsAt = 0.12;

  double? _closingFrom;
  double _closingLift = 1;
  bool _landed = false;

  static double _opening(double progress) =>
      MornyeMotion.glassMorph.curve.transform(progress.clamp(0.0, 1.0));

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.reverse) return;
    _closingFrom = animation.value;
    _closingLift = _opening(animation.value);
  }

  void _onTick() {
    final from = _closingFrom;
    if (_landed || from == null) return;
    if (from > 0 && animation.value / from > _landsAt) return;
    _landed = true;
    onLift?.call(false);
  }

  /// What is left of a closing, from one down to zero; null while opening.
  double? get _left {
    final from = _closingFrom;
    if (from == null) return null;
    return from <= 0 ? 0 : (animation.value / from).clamp(0.0, 1.0);
  }

  double get value {
    final left = _left;
    return left == null
        ? _opening(animation.value)
        : _closingLift * Curves.easeInOutCubic.transform(left);
  }

  /// A card over an item that stays on screen fades in and out; one that
  /// stands for a hidden item is solid all the way.
  double get opacity {
    if (onLift != null) return 1;
    final left = _left;
    return left == null
        ? const Interval(
            0,
            0.3,
            curve: Curves.easeOut,
          ).transform(animation.value.clamp(0.0, 1.0))
        : Curves.easeIn.transform(left);
  }

  /// The card between [anchor], the held item, and [resting]. A bar or a
  /// row lifts in its own shape; anything taller starts as a smaller card
  /// on the item.
  Rect rect(Rect? anchor, Rect resting) {
    final start = anchor != null && anchor.height <= resting.height
        ? anchor
        : Rect.fromCenter(
            center: (anchor ?? resting).center,
            width: resting.width * 0.86,
            height: resting.height * 0.86,
          );
    final at = Rect.lerp(start, resting, value)!;
    return Rect.fromLTWH(
      at.left,
      at.top,
      math.max(1.0, at.width),
      math.max(1.0, at.height),
    );
  }
}

/// Places a held item's preview where the item is and its menu under it,
/// moving the pair only as far as it needs to fit on screen.
class _PreviewedMenuLayout extends MultiChildLayoutDelegate {
  _PreviewedMenuLayout({
    required this.lift,
    required this.anchor,
    required this.padding,
    required this.maxWidth,
  }) : super(relayout: lift.animation);

  final _PreviewLift lift;
  final Rect? anchor;
  final EdgeInsets padding;
  final double maxWidth;
  static const double _margin = 16;
  static const double _gap = 10;

  @override
  void performLayout(Size size) {
    final left = padding.left + _margin;
    final top = padding.top + _margin;
    final width = math.max(0.0, size.width - padding.horizontal - _margin * 2);
    final height = math.max(0.0, size.height - padding.vertical - _margin * 2);
    final previewWidth = math.min(MornyeMenuPreview.width, width);
    final preview = layoutChild(
      _MenuSlot.measure,
      BoxConstraints(
        minWidth: previewWidth,
        maxWidth: previewWidth,
        maxHeight: height,
      ),
    );
    final menuWidth = math.min(maxWidth, width);
    final menu = layoutChild(
      _MenuSlot.menu,
      BoxConstraints(
        minWidth: menuWidth,
        maxWidth: menuWidth,
        maxHeight: math.max(0.0, height - preview.height - _gap),
      ),
    );
    final pair = preview.height + _gap + menu.height;
    final held = anchor?.center ?? size.center(Offset.zero);
    final x = (held.dx - preview.width / 2)
        .clamp(left, math.max(left, left + width - preview.width))
        .toDouble();
    final wanted = anchor == null
        ? (size.height - pair) / 2
        : held.dy - preview.height / 2;
    final y = wanted.clamp(top, math.max(top, top + height - pair)).toDouble();
    final menuX = (held.dx - menu.width / 2)
        .clamp(x, math.max(x, x + preview.width - menu.width))
        .toDouble();
    final resting = Offset(x, y) & preview;
    final flying = lift.rect(anchor, resting);
    positionChild(_MenuSlot.measure, resting.topLeft);
    layoutChild(_MenuSlot.preview, BoxConstraints.tight(flying.size));
    positionChild(_MenuSlot.preview, flying.topLeft);
    // The menu rides under the card, so the two never cross.
    positionChild(_MenuSlot.menu, Offset(menuX, flying.bottom + _gap));
  }

  @override
  bool shouldRelayout(_PreviewedMenuLayout oldDelegate) =>
      lift != oldDelegate.lift ||
      anchor != oldDelegate.anchor ||
      padding != oldDelegate.padding ||
      maxWidth != oldDelegate.maxWidth;
}

/// Marks a [MornyeMenuPreview] whose card is drawn by [_PreviewCard].
class _BarePreview extends InheritedWidget {
  const _BarePreview({required this.width, required super.child});

  /// The preview's width at rest, which its lines keep all the way.
  final double width;

  static double? widthOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_BarePreview>()?.width;

  @override
  bool updateShouldNotify(_BarePreview oldWidget) => width != oldWidget.width;
}

/// The card in flight: its box really changes size between the held item
/// and its place. The preview fills the box, so a bar's height holds a
/// bar's cover and the cover grows from there; a box narrower than the
/// preview holds the whole preview made smaller.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.lift,
    required this.width,
    required this.child,
  });

  final _PreviewLift lift;

  /// The preview's width at rest.
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surface = MornyeTheme.fromContext(
      context,
    ).colorScheme.surfaceContainer;
    final content = _BarePreview(width: width, child: child);
    return LayoutBuilder(
      builder: (context, constraints) {
        // A bar's round ends open into the card's corners.
        final shape = MornyeSquircleBorder(
          math.min(MornyeMenuPreview.radius, constraints.maxHeight / 2),
        );
        final scale = width <= 0
            ? 1.0
            : math.min(1.0, constraints.maxWidth / width);
        return AnimatedBuilder(
          animation: lift.animation,
          builder: (context, child) =>
              Opacity(opacity: lift.opacity, child: child),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: surface,
              shape: shape,
              shadows: MornyeMenuPreview.shadows,
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: shape),
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox(
                  width: constraints.maxWidth / scale,
                  height: constraints.maxHeight / scale,
                  child: content,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A held item shown over its menu: its cover, its name and up to two
/// lines about it. A tap opens the item where [onTap] is given.
class MornyeMenuPreview extends StatelessWidget {
  const MornyeMenuPreview({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle,
    this.caption,
    this.onTap,
  });

  /// The card's width where the screen has room for it.
  static const double width = 340;

  /// Side of the square [cover].
  static const double coverSize = 88;

  /// The card's corners.
  static const double radius = 28;

  /// Space around the cover at rest.
  static const double _inset = 16;

  static const shadows = [
    BoxShadow(color: Color(0x33000000), blurRadius: 28, offset: Offset(0, 10)),
  ];

  final Widget cover;
  final String title;
  final String? subtitle;
  final String? caption;

  /// Closing the menu is the caller's to do.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MornyeTheme.fromContext(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final secondary = text.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 15,
    );
    Widget art(double side) => ClipPath(
      clipper: ShapeBorderClipper(
        shape: MornyeSquircleBorder(14 * side / coverSize),
      ),
      child: SizedBox.square(dimension: side, child: cover),
    );
    final lines = Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  color: scheme.onSurface,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final line in [subtitle, caption])
                if (line != null && line.trim().isNotEmpty)
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: secondary,
                  ),
            ],
          ),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 8),
          Icon(
            CupertinoIcons.chevron_forward,
            size: 17,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ],
    );
    final flying = _BarePreview.widthOf(context);
    return Theme(
      data: theme,
      child: Semantics(
        button: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: flying == null
              ? DecoratedBox(
                  decoration: ShapeDecoration(
                    color: scheme.surfaceContainer,
                    shape: const MornyeSquircleBorder(radius),
                    shadows: shadows,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(_inset),
                    child: Row(
                      children: [
                        art(coverSize),
                        const SizedBox(width: _inset),
                        Expanded(child: lines),
                      ],
                    ),
                  ),
                )
              // In a menu the flying card around it is the surface, and the
              // cover follows that card's height.
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final height = constraints.maxHeight;
                    final inset = (height * _inset / (coverSize + _inset * 2))
                        .clamp(5.0, _inset)
                        .toDouble();
                    final side = math.min(
                      coverSize,
                      math.max(0.0, height - inset * 2),
                    );
                    final room = math.max(0.0, flying - coverSize - _inset * 3);
                    return Row(
                      children: [
                        SizedBox(width: inset),
                        art(side),
                        SizedBox(width: inset),
                        // Set as at rest, so no line wraps anew in flight,
                        // and made smaller while the box is too low.
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: SizedBox(width: room, child: lines),
                            ),
                          ),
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

/// The material and rows stay mounted while the route moves the menu.
class _MenuSurface extends StatelessWidget {
  const _MenuSurface({
    required this.clear,
    required this.child,
    this.dense = false,
  });

  /// See [MornyeContextMenu.clearGlass].
  final bool clear;

  /// Without the lens, which lets the page through whatever its tint.
  final bool dense;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    Widget glass(double radius, Widget child) => clear
        // The lens's own material: the page behind gives the colour.
        ? MornyeGlassPanel(
            radius: radius,
            smoothCorners: true,
            highlightBorder: true,
            highlightIntensity: 0.4,
            tintOpacity: 0.40,
            child: child,
          )
        : MornyeGlassPanel.overlay(
            radius: radius,
            smoothCorners: true,
            highlightBorder: true,
            highlightIntensity: 0.4,
            refracts: !dense,
            tintColor:
                dense || theme.extension<MornyeTheme>()?.chromeSurface != null
                ? null
                : dark
                ? const Color(0xff414141)
                : Colors.white,
            tintOpacity: dense
                ? MornyeGlassPanel.desktopPanelTint
                : dark
                ? 0.80 -
                      0.20 * (theme.extension<MornyeTheme>()?.glassClarity ?? 0)
                : 0.80,
            child: child,
          );
    final flight = _MenuFlight.maybeOf(context);
    return flight == null
        ? glass(28, child)
        : _LiquidMenuGlass(flight: flight, glass: glass, child: child);
  }
}

/// A menu's glass around something other than rows, dense enough for small
/// gray text over a colorful page.
class MornyeMenuPanel extends StatelessWidget {
  const MornyeMenuPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: MornyeTheme.fromContext(context),
    child: _MenuSurface(clear: false, dense: true, child: child),
  );
}

class MornyeMenuAction {
  const MornyeMenuAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.subtitle,
    this.selected = false,
    this.checked,
    this.destructive = false,
    this.disclosure = false,
  });

  /// Null for a text-only row.
  final IconData? icon;
  final String label;
  final String? subtitle;
  final VoidCallback? onPressed;
  final bool selected;

  /// One of several choices, with a tick or its empty place for an icon.
  final bool? checked;
  final bool destructive;

  /// Marks a row that leads to more choices with a trailing chevron.
  final bool disclosure;
}

/// A question in a menu's place beside the control that asks it. A tap
/// outside answers no, so it has the one button.
class MornyeMenuQuestion extends StatelessWidget {
  const MornyeMenuQuestion({
    super.key,
    required this.title,
    required this.content,
    required this.confirmLabel,
    required this.onConfirm,
  });

  final String title;
  final Widget? content;
  final String confirmLabel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = MornyeTheme.fromContext(context);
    final scheme = theme.colorScheme;
    return Theme(
      data: theme,
      child: _MenuSurface(
        clear: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              if (content != null) ...[
                const SizedBox(height: 4),
                DefaultTextStyle.merge(
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  child: content!,
                ),
              ],
              const SizedBox(height: 14),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                minimumSize: const Size(44, 50),
                borderRadius: BorderRadius.circular(25),
                color: CupertinoColors.systemRed.color,
                onPressed: onConfirm,
                child: Text(
                  confirmLabel,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One frosted popover, with compact shortcuts and separated action groups.
class MornyeContextMenu extends StatelessWidget {
  const MornyeContextMenu({
    super.key,
    this.quickActions = const [],
    required this.groups,
    this.captions = const [],
    this.inheritSurface = false,
    this.clearGlass = false,
    this.dense = false,
    this.resizes = false,
  });

  final List<MornyeMenuAction> quickActions;
  final List<List<MornyeMenuAction>> groups;

  /// A name over each of [groups], null for none. Not on a computer.
  final List<String?> captions;
  final bool inheritSurface;

  /// Eases to a new height when its rows change, as when a row turns to
  /// another page.
  final bool resizes;

  /// Clear glass that takes its colour from the page behind it, for a menu
  /// over artwork. Other menus keep a neutral tint, which reads the same on
  /// every page.
  final bool clearGlass;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = inheritSurface
        ? Theme.of(context)
        : MornyeTheme.fromContext(context);
    final dark = theme.brightness == Brightness.dark;
    final visibleGroups = groups.where((group) => group.isNotEmpty).toList();
    if (CompactMenuScope.contains(context)) {
      // The desktop menu lists the shortcuts as its first group.
      return Theme(
        data: theme,
        child: CompactMenu(
          groups: [
            for (final group in [quickActions, ...visibleGroups])
              [for (final action in group) _compactItem(action)],
          ],
        ),
      );
    }
    final shortcuts = quickActions.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final action in quickActions)
                  Expanded(child: _action(theme, action, compact: true)),
              ],
            ),
          );
    final named = groups.length == captions.length
        ? [
            for (final (index, group) in groups.indexed)
              if (group.isNotEmpty) captions[index],
          ]
        : null;
    Widget actions = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < visibleGroups.length; i++) ...[
            if (i > 0 || quickActions.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: i == 0
                      ? 0
                      : dense
                      ? 4
                      : 8,
                ),
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 16,
                  endIndent: 16,
                  color: theme.colorScheme.onSurface.withValues(
                    alpha: dark ? 0.18 : 0.12,
                  ),
                ),
              ),
            if (named?[i] case final caption?)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
                  child: Semantics(
                    header: true,
                    child: Text(
                      caption,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            for (final action in visibleGroups[i]) _action(theme, action),
          ],
        ],
      ),
    );
    if (resizes && !MediaQuery.disableAnimationsOf(context)) {
      actions = AnimatedSize(
        duration: MornyeMotion.standard.duration,
        curve: MornyeMotion.standard.curve,
        alignment: Alignment.topCenter,
        child: actions,
      );
    }
    return Theme(
      data: theme,
      child: _MenuSurface(
        clear: clearGlass,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // A row that ends at the menu's edge hides that more follow.
            Widget scroll(Widget child) => ScrollEdgeFade(
              size: 36,
              fadeContent: true,
              leading: true,
              child: SingleChildScrollView(child: child),
            );
            // Let the entire menu scroll when pinning the shortcuts would
            // leave too little room for a row in landscape or large text.
            if (constraints.maxHeight < 360 ||
                MediaQuery.textScalerOf(context).scale(17) > 28) {
              return scroll(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [?shortcuts, actions],
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?shortcuts,
                Flexible(child: scroll(actions)),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The rows the reference app's desktop menus give a symbol: playing,
  /// queueing, stations and sharing. Its other rows are text only.
  static final _compactSymbols = <IconData>{
    Icons.play_arrow,
    Icons.play_arrow_rounded,
    Icons.shuffle,
    Icons.playlist_play,
    Icons.queue_music,
    Icons.radio,
    Icons.sensors,
    Icons.ios_share,
    Icons.share,
    CupertinoIcons.play,
    CupertinoIcons.play_fill,
    CupertinoIcons.shuffle,
    CupertinoIcons.share,
    CupertinoIcons.share_solid,
  };

  CompactMenuItem _compactItem(MornyeMenuAction action) => CompactMenuItem(
    icon: action.icon == null || !_compactSymbols.contains(action.icon)
        ? null
        : mornyeIconFor(action.icon!),
    label: action.label,
    subtitle: action.subtitle,
    onPressed: action.onPressed,
    checked: action.selected,
    disclosure: action.disclosure,
  );

  Widget _action(
    ThemeData theme,
    MornyeMenuAction action, {
    bool compact = false,
  }) {
    final destructiveColor = theme.brightness == Brightness.dark
        ? CupertinoColors.systemRed.darkColor
        : CupertinoColors.systemRed.highContrastColor;
    final color = action.onPressed == null
        ? theme.colorScheme.onSurfaceVariant
        : action.destructive
        ? destructiveColor
        : action.selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface;
    final icon = action.checked != null
        ? action.checked!
              ? Icon(CupertinoIcons.checkmark, size: 22, color: color)
              : const SizedBox(width: 22)
        : action.icon == null
        ? null
        : Icon(
            mornyeIconFor(action.icon!),
            size: compact ? 24 : 22,
            color: color,
          );
    final label = Text(
      action.label,
      textAlign: compact ? TextAlign.center : TextAlign.start,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: color,
        fontSize: compact
            ? 14
            : dense
            ? 16
            : 17,
        fontWeight: compact ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    return Semantics(
      selected: action.checked ?? action.selected,
      child: CupertinoButton(
        // The system's row height; the quick actions keep the larger target.
        minimumSize: compact ? const Size(48, 48) : const Size(44, 44),
        padding: compact
            ? EdgeInsets.symmetric(horizontal: 4, vertical: dense ? 6 : 10)
            : EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 8 : 11),
        onPressed: action.onPressed,
        child: compact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?icon,
                  SizedBox(height: dense ? 4 : 7),
                  label,
                ],
              )
            : Row(
                children: [
                  if (icon != null) ...[icon, SizedBox(width: dense ? 12 : 16)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label,
                        if (action.subtitle != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            action.subtitle!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 14,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.96,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (action.disclosure)
                    Icon(
                      CupertinoIcons.chevron_forward,
                      size: 15,
                      color: color,
                    ),
                ],
              ),
      ),
    );
  }
}
