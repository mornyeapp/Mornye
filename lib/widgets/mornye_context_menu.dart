import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/player_underlay.dart';

/// Bounds of the tapped control or row: its top left on screen, its size in
/// layout pixels.
Rect? mornyeMenuAnchor(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  if (box.size.height > MediaQuery.sizeOf(context).height * 0.65) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// A control with no shape of its own, such as bare icon glyphs, that a menu
/// opens from. The menu's glass presses it back as it returns, and it springs
/// to rest. Put it above the context given to [showMornyeContextMenu].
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

/// [plainControl] is for a control with no shape of its own, such as the
/// player's bare More glyph: the glass then grows from nothing and returns to
/// nothing, where it otherwise starts and ends as a round drop the size of a
/// toolbar button. A [MornyeMenuReturn] above [context] is pushed as the
/// glass returns.
///
/// [preview] is for a held item, usually a [MornyeMenuPreview]: it is shown
/// where the item is, moved only as far as the pair needs to fit, and the
/// menu opens under it.
Future<T?> showMornyeContextMenu<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Rect? anchor,
  Offset? origin,
  bool preferAbove = false,
  bool plainControl = false,
  double maxWidth = mornyeMenuWidth,
  Widget? preview,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final control = plainControl
      ? context.findAncestorStateOfType<MornyeMenuReturnState>()
      : null;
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
  return navigator.push<T>(
    _MenuRoute<T>(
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
        // A short window has no room for both; the menu matters more.
        final previewed =
            preview != null && MediaQuery.sizeOf(context).height >= 520;
        if (previewed) {
          return Semantics(
            scopesRoute: true,
            namesRoute: true,
            label: MaterialLocalizations.of(context).popupMenuLabel,
            explicitChildNodes: true,
            child: CustomMultiChildLayout(
              delegate: _PreviewedMenuLayout(
                anchor: target,
                maxWidth: maxWidth,
                padding: insets,
              ),
              children: [
                LayoutId(
                  id: _MenuSlot.preview,
                  child: _PreviewArrival(
                    animation: animation,
                    child: themes.wrap(preview),
                  ),
                ),
                LayoutId(
                  id: _MenuSlot.menu,
                  child: _MenuFlight(
                    animation: animation,
                    anchor: null,
                    growFrom: Alignment.topCenter,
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
              dropSize: plainControl ? 0 : _toolbarDropSize,
              onReturn: control?.push,
              child: themes.wrap(Builder(builder: builder)),
            ),
          ),
        );
      },
    ),
  );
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
  });

  final Animation<double> animation;

  /// Center of the control the menu pours out of, in global coordinates.
  final Offset? anchor;

  /// Where on its own box the glass grows from when there is no [anchor].
  final Alignment growFrom;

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
/// subtle Liquid Glass spring overshoot. The panel really changes size, so its
/// lens, rim and corners stay true on every frame, while the rows wait in place
/// and fade up inside.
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
    final closeCurve = MornyeMotion.fast.curve;
    final fadeCurve = MornyeMotion.effectsFast.curve;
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
          width =
              _closingWidth *
              (1 - closeCurve.transform((closing * 1.15).clamp(0.0, 1.0)));
          height = _closingHeight * (1 - closeCurve.transform(closing));
          fade = 1 - const Interval(0, 0.45).transform(closing);
        } else {
          final progress = animation.value;
          width = _pour(progress, _widthDelay);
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
        return IgnorePointer(
          ignoring:
              animation.value < _pressableFrom ||
              animation.status == AnimationStatus.reverse,
          // With no drop the glass ends as nothing: laid out, not painted.
          child: Offstage(
            offstage: dropSize == 0 && shortest < 1,
            child: _MenuFrame(
              geometry: _geometry,
              anchor: widget.flight.anchor,
              growFrom: widget.flight.growFrom,
              width: width,
              height: height,
              dropSize: dropSize,
              child: widget.glass(
                radius,
                _MenuContent(
                  geometry: _geometry,
                  width: width,
                  height: height,
                  dropSize: dropSize,
                  child: Opacity(opacity: fade, child: content),
                ),
              ),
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

enum _MenuSlot { preview, menu }

/// Places a held item's preview where the item is and its menu under it,
/// moving the pair only as far as it needs to fit on screen.
class _PreviewedMenuLayout extends MultiChildLayoutDelegate {
  _PreviewedMenuLayout({
    required this.anchor,
    required this.padding,
    required this.maxWidth,
  });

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
      _MenuSlot.preview,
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
    positionChild(_MenuSlot.preview, Offset(x, y));
    positionChild(_MenuSlot.menu, Offset(menuX, y + preview.height + _gap));
  }

  @override
  bool shouldRelayout(_PreviewedMenuLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      padding != oldDelegate.padding ||
      maxWidth != oldDelegate.maxWidth;
}

/// Lifts the preview into place as the menu opens and fades it on the way
/// out.
class _PreviewArrival extends StatelessWidget {
  const _PreviewArrival({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: RepaintBoundary(child: child),
    builder: (context, child) {
      final progress = animation.value.clamp(0.0, 1.0);
      final closing = animation.status == AnimationStatus.reverse;
      return Opacity(
        opacity: closing
            ? Curves.easeIn.transform(progress)
            : const Interval(0, 0.3, curve: Curves.easeOut).transform(progress),
        child: Transform.scale(
          scale: closing
              ? 1
              : lerpDouble(
                  0.9,
                  1,
                  MornyeMotion.glassMorph.curve.transform(progress),
                )!,
          child: child,
        ),
      );
    },
  );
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
    return Theme(
      data: theme,
      child: Semantics(
        button: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: scheme.surfaceContainer,
              shape: const MornyeSquircleBorder(28),
              shadows: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 28,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ClipPath(
                    clipper: const ShapeBorderClipper(
                      shape: MornyeSquircleBorder(14),
                    ),
                    child: SizedBox.square(dimension: coverSize, child: cover),
                  ),
                  const SizedBox(width: 16),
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The material and rows stay mounted while the route moves the menu.
class _MenuSurface extends StatelessWidget {
  const _MenuSurface({required this.clear, required this.child});

  /// See [MornyeContextMenu.clearGlass].
  final bool clear;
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
            tintColor: theme.extension<MornyeTheme>()?.chromeSurface != null
                ? null
                : dark
                ? const Color(0xff414141)
                : Colors.white,
            tintOpacity: dark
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

class MornyeMenuAction {
  const MornyeMenuAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.subtitle,
    this.selected = false,
    this.destructive = false,
    this.disclosure = false,
  });

  /// Null for a text-only row.
  final IconData? icon;
  final String label;
  final String? subtitle;
  final VoidCallback? onPressed;
  final bool selected;
  final bool destructive;

  /// Marks a row that leads to more choices with a trailing chevron.
  final bool disclosure;
}

/// One frosted popover, with compact shortcuts and separated action groups.
class MornyeContextMenu extends StatelessWidget {
  const MornyeContextMenu({
    super.key,
    this.quickActions = const [],
    required this.groups,
    this.inheritSurface = false,
    this.clearGlass = false,
    this.dense = false,
  });

  final List<MornyeMenuAction> quickActions;
  final List<List<MornyeMenuAction>> groups;
  final bool inheritSurface;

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
    final actions = Padding(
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
            for (final action in visibleGroups[i]) _action(theme, action),
          ],
        ],
      ),
    );
    return Theme(
      data: theme,
      child: _MenuSurface(
        clear: clearGlass,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Let the entire menu scroll when pinning the shortcuts would
            // leave too little room for a row in landscape or large text.
            if (constraints.maxHeight < 360 ||
                MediaQuery.textScalerOf(context).scale(17) > 28) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [?shortcuts, actions],
                ),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?shortcuts,
                Flexible(child: SingleChildScrollView(child: actions)),
              ],
            );
          },
        ),
      ),
    );
  }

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
    final icon = action.icon == null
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
      selected: action.selected,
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
