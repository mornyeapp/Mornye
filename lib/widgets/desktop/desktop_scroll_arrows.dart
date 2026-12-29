import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';

/// Builds a horizontal list that scrolls with [controller].
typedef DesktopScrollArrowsBuilder =
    Widget Function(BuildContext context, ScrollController controller);

/// Back and forward buttons over a horizontal list on desktop, shown while
/// the pointer is over it and more content lies in that direction.
///
/// A mouse wheel only scrolls vertically and mouse drags do not scroll, so
/// without them a mouse user cannot reach the rest of a shelf. Phones and
/// tablets get the list unchanged.
class DesktopScrollArrows extends StatefulWidget {
  const DesktopScrollArrows({
    super.key,
    required this.builder,
    this.pageOf,
    this.edge = 8,
    this.centerAt,
    this.initialOffset = 0,
  });

  /// Where the list stands when it is first shown.
  final double initialOffset;

  final DesktopScrollArrowsBuilder builder;

  /// How far a press scrolls a list this wide; null for most of its width.
  final double Function(double viewport)? pageOf;

  /// Space between a Material button and the edge of this widget.
  final double edge;

  /// Where the Material buttons center, from the top; null for the middle.
  final double? centerAt;

  @override
  State<DesktopScrollArrows> createState() => _DesktopScrollArrowsState();
}

class _DesktopScrollArrowsState extends State<DesktopScrollArrows> {
  late final _controller = ScrollController(
    initialScrollOffset: widget.initialOffset,
  );
  // Hovering shows the arrows alone; the list and its cards keep their build.
  final _hovered = ValueNotifier<bool>(false);
  final _edges = ValueNotifier<(bool, bool)>((false, false));

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncEdges);
  }

  void _syncEdges() {
    final position = _controller.hasClients ? _controller.position : null;
    final ready = position != null && position.hasContentDimensions;
    final next = ready
        ? (position.extentBefore > 0, position.extentAfter > 0)
        : (false, false);
    if (_edges.value != next) _edges.value = next;
  }

  @override
  void dispose() {
    _controller.removeListener(_syncEdges);
    _edges.dispose();
    _hovered.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final page =
        widget.pageOf?.call(position.viewportDimension) ??
        position.viewportDimension * 0.8;
    final target = (position.pixels + direction * page).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpTo(target);
    } else {
      // Most of a viewport: a spring that stops at the target rather than
      // running the row past it.
      final motion = AppMotion.surface(context);
      _controller.animateTo(
        target,
        duration: motion.duration,
        curve: motion.curve,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.builder(context, _controller);
    if (!isDesktopPlatform) return list;
    return MouseRegion(
      onEnter: (_) {
        _syncEdges();
        _hovered.value = true;
      },
      onExit: (_) => _hovered.value = false,
      child: Stack(
        // A button at the edge keeps its shadow.
        clipBehavior: Clip.none,
        children: [
          list,
          // A zero-size child paints and hits nothing, as no child did.
          ValueListenableBuilder<bool>(
            valueListenable: _hovered,
            builder: (context, hovered, _) {
              // Mornye fades on its effects springs and leaves faster.
              if (context.isMornye) {
                return _ArrowsFade(
                  hovered: hovered,
                  enter: MornyeMotion.effects,
                  exit: MornyeMotion.effectsFast,
                  child: _arrows(context),
                );
              }
              // Material fades on the effects spring and leaves faster.
              return _ArrowsFade(
                hovered: hovered,
                enter: AppMotion.effectsFast(
                  context,
                  const AppMotionSpec(
                    Duration(milliseconds: 150),
                    Curves.easeOut,
                  ),
                ),
                exit: AppMotionSpec(
                  MotionPace.duration(const Duration(milliseconds: 100)),
                  Curves.easeOut,
                ),
                child: _arrows(context),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _arrows(BuildContext context) {
    _syncEdges();
    return ValueListenableBuilder<(bool, bool)>(
      valueListenable: _edges,
      builder: (context, edges, _) {
        final (hasBack, hasForward) = edges;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (hasBack) _arrow(context, forward: false),
            if (hasForward) _arrow(context, forward: true),
          ],
        );
      },
    );
  }

  /// How far Mornye's glass inspector reaches over this shelf, so the forward
  /// paddle stays beside it instead of beneath it. It measures the shelf
  /// itself, laid out already when the paddles are first built.
  double _glassCover() {
    if (desktopInspectorPanel.value == null) return 0;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return 0;
    final windowWidth = MediaQuery.sizeOf(context).width;
    if (!desktopInspectorOverlays(windowWidth)) return 0;
    // The shelf's edges in the layout's units, as the window width above.
    double edgeX(double x) =>
        AdaptiveUiScale.fromWindow(context, box.localToGlobal(Offset(x, 0))).dx;
    if (Directionality.of(context) == TextDirection.rtl) {
      final shelfStart = edgeX(0);
      return math.max(0, mornyeGlassInspectorWidth - shelfStart);
    }
    final shelfEnd = edgeX(box.size.width);
    return math.max(0, shelfEnd - (windowWidth - mornyeGlassInspectorWidth));
  }

  Widget _arrow(BuildContext context, {required bool forward}) {
    final l10n = context.l10n;
    final mornye = context.isMornye;
    final colorScheme = Theme.of(context).colorScheme;
    if (mornye) {
      // A tall glass paddle stays close to the edge of the shelf.
      return PositionedDirectional(
        start: forward ? null : 6,
        end: forward ? 6 + _glassCover() : null,
        top: 0,
        bottom: 0,
        child: Center(
          child: Tooltip(
            message: forward
                ? l10n.desktopScrollForward
                : l10n.desktopScrollBack,
            child: SizedBox(
              width: 28,
              height: 52,
              child: MornyeGlassPress(
                radius: 14,
                child: MornyeGlassPanel(
                  radius: 14,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => _page(forward ? 1 : -1),
                      splashFactory: NoSplash.splashFactory,
                      hoverColor: colorScheme.onSurface.withValues(alpha: 0.06),
                      highlightColor: colorScheme.onSurface.withValues(
                        alpha: 0.12,
                      ),
                      child: Center(
                        child: CustomPaint(
                          size: const Size(7.4, 28),
                          painter: _PaddleChevronPainter(
                            color: colorScheme.onSurface,
                            right:
                                forward ==
                                (Directionality.of(context) ==
                                    TextDirection.ltr),
                          ),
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
    final centerAt = widget.centerAt;
    return PositionedDirectional(
      start: forward ? null : widget.edge,
      end: forward ? widget.edge : null,
      top: 0,
      bottom: centerAt == null ? 0 : null,
      height: centerAt == null ? null : 2 * centerAt,
      child: Center(
        child: Tooltip(
          message: forward ? l10n.desktopScrollForward : l10n.desktopScrollBack,
          child: Material(
            color: colorScheme.secondaryContainer,
            shape: const CircleBorder(),
            elevation: 2,
            shadowColor: colorScheme.shadow.withValues(alpha: 0x61 / 0xFF),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _page(forward ? 1 : -1),
              child: SizedBox.square(
                dimension: 40,
                // The icons mirror themselves in right-to-left layouts.
                child: Icon(
                  forward ? Icons.chevron_right : Icons.chevron_left,
                  size: 24,
                  color: colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades the arrows in and out with the pointer, building them only while
/// they show so a shelf at rest stays free of scroll listeners.
class _ArrowsFade extends StatefulWidget {
  const _ArrowsFade({
    required this.hovered,
    required this.child,
    required this.enter,
    required this.exit,
  });

  final bool hovered;
  final Widget child;
  final AppMotionSpec enter;
  final AppMotionSpec exit;

  @override
  State<_ArrowsFade> createState() => _ArrowsFadeState();
}

class _ArrowsFadeState extends State<_ArrowsFade> {
  late bool _shown = widget.hovered;

  @override
  void didUpdateWidget(_ArrowsFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hovered) _shown = true;
  }

  @override
  Widget build(BuildContext context) {
    // Reduced motion shows and hides at once. A zero-length fade would end
    // during this build and set state inside it.
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown = widget.hovered;
      return widget.hovered ? widget.child : const SizedBox.shrink();
    }
    if (!_shown) return const SizedBox.shrink();
    final motion = widget.hovered ? widget.enter : widget.exit;
    return IgnorePointer(
      ignoring: !widget.hovered,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.hovered ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        onEnd: () {
          if (!widget.hovered) setState(() => _shown = false);
        },
        builder: (context, opacity, child) =>
            Opacity(opacity: opacity, child: child),
        child: widget.child,
      ),
    );
  }
}

/// The paddle's chevron as measured on the reference app: a 2.7pt round
/// stroke spanning most of the paddle's height.
class _PaddleChevronPainter extends CustomPainter {
  const _PaddleChevronPainter({required this.color, required this.right});

  final Color color;
  final bool right;

  static const _stroke = 2.7;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = _stroke / 2;
    final tip = right ? size.width - inset : inset;
    final ends = right ? inset : size.width - inset;
    final path = Path()
      ..moveTo(ends, inset)
      ..lineTo(tip, size.height / 2)
      ..lineTo(ends, size.height - inset);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PaddleChevronPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.right != right;
}
