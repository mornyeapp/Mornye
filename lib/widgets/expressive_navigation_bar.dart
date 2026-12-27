import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/navigation_pill.dart';
import 'package:mornye/widgets/page_ground.dart';

/// The fill of the phone's floating chrome: `surfaceContainerHigh`, frosted
/// over a blur of the page, opaque without the blur.
class FloatingChromeSurface extends StatelessWidget {
  const FloatingChromeSurface({
    super.key,
    required this.borderRadius,
    required this.blur,
    required this.child,
    this.clipper,
  });

  final BorderRadius borderRadius;
  final bool blur;
  final Widget child;
  final CustomClipper<RRect>? clipper;

  /// How much of the fill covers the blurred page: the page's colours still
  /// come through the shapes.
  static const double frostedOpacity = 0.56;

  /// The blur of the page behind the fill.
  static const double blurSigma = 24;

  static final _filter = ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma);

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHigh;
    final content = ColoredBox(
      color: blur ? fill.withValues(alpha: frostedOpacity) : fill,
      child: child,
    );
    return ClipRRect(
      borderRadius: borderRadius,
      clipper: clipper,
      child: blur
          ? BackdropFilter.grouped(filter: _filter, child: content)
          : content,
    );
  }
}

/// The phone's bottom chrome: the shapes in [child] float over the page,
/// which fades into its colour under them so they stay legible. The faded
/// page between the shapes takes no taps.
class FloatingChrome extends StatelessWidget {
  const FloatingChrome({
    super.key,
    this.blur = false,
    this.clearance,
    this.clearedHeight,
    required this.child,
  });

  /// Whether the shapes frost the page behind them.
  final bool blur;

  /// Tells when [clearedHeight] changes: the height at the top that a hidden
  /// shape leaves to the page, which shows and takes taps there.
  final Listenable? clearance;
  final double Function()? clearedHeight;

  /// The gap under the lowest shape, above the system gesture area.
  static const double bottomMargin = 8;

  /// The side margin of every shape.
  static const double sideMargin = 12;

  /// The width of a computer's shapes: the player at rest and a message.
  static const double computerWidth = 460;

  /// The gap between two shapes, and above the first one.
  static const double gap = 8;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final chrome = MetaData(
      behavior: HitTestBehavior.opaque,
      child: PageGroundBuilder(
        surface: Theme.of(context).colorScheme.surface,
        builder: (context, ground, child) => CustomPaint(
          painter: _ChromeScrimPainter(
            clearance: clearance,
            clearedHeight: clearedHeight,
            color: ground,
            // Solid from the top shape's middle down, so no page shows
            // between the shapes.
            fadeHeight: gap + FloatingNavigationBar.height / 2,
            // Frosted shapes need the page behind them, so it only dims
            // there and turns solid under the last shape.
            solidTail: blur
                ? MediaQuery.paddingOf(context).bottom + bottomMargin
                : null,
          ),
          child: child,
        ),
        child: BackdropGroup(
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: bottomMargin),
              child: child,
            ),
          ),
        ),
      ),
    );
    final cleared = clearedHeight;
    return cleared == null
        ? chrome
        : _ClearedHitTest(cleared: cleared, child: chrome);
  }
}

/// Fades the page into its colour under the shapes of a small computer
/// window, which stand apart instead of sharing a [FloatingChrome].
class FloatingChromeFade extends StatelessWidget {
  const FloatingChromeFade({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: PageGroundBuilder(
      surface: Theme.of(context).colorScheme.surface,
      builder: (context, ground, _) => CustomPaint(
        size: Size.infinite,
        painter: _ChromeScrimPainter(
          color: ground,
          fadeHeight: FloatingChrome.gap + FloatingNavigationBar.height / 2,
        ),
      ),
    ),
  );
}

/// Lets taps through to the page above the shapes still showing.
class _ClearedHitTest extends SingleChildRenderObjectWidget {
  const _ClearedHitTest({required this.cleared, super.child});

  final double Function() cleared;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderClearedHitTest(cleared);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderClearedHitTest renderObject,
  ) => renderObject.cleared = cleared;
}

class _RenderClearedHitTest extends RenderProxyBox {
  _RenderClearedHitTest(this.cleared);

  double Function() cleared;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      position.dy >= cleared() && super.hitTest(result, position: position);
}

/// Where the shell's floating chrome sits across the window, so a message
/// can line up with it. Above every shell but the TV's, in both styles.
class FloatingChromeFrame extends InheritedWidget {
  const FloatingChromeFrame({
    super.key,
    this.start = 0,
    this.end = 0,
    this.maxWidth,
    required super.child,
  });

  /// From the window's leading edge to the pane the shapes float over, as
  /// past a landscape tablet's rail.
  final double start;

  /// From that pane to the window's trailing edge, as past a computer's
  /// lyrics.
  final double end;

  /// The widest the shapes grow, side margins included, centred in the
  /// pane; null where they span it, as on a phone or in the Mornye style.
  final double? maxWidth;

  static FloatingChromeFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FloatingChromeFrame>();

  @override
  bool updateShouldNotify(FloatingChromeFrame oldWidget) =>
      start != oldWidget.start ||
      end != oldWidget.end ||
      maxWidth != oldWidget.maxWidth;
}

/// Fades the page into [color] over the top [fadeHeight] of the chrome,
/// solid from there through the gesture area. With a [solidTail] the page
/// only dims down to that last stretch, which alone turns solid.
class _ChromeScrimPainter extends CustomPainter {
  const _ChromeScrimPainter({
    required this.color,
    required this.fadeHeight,
    this.solidTail,
    Listenable? clearance,
    this.clearedHeight,
  }) : super(repaint: clearance);

  /// Where the fade starts from the top, asked at each paint.
  final double Function()? clearedHeight;

  final Color color;
  final double fadeHeight;
  final double? solidTail;

  static const _stops = [0.0, 0.25, 0.5, 0.75, 1.0];

  /// How far the page has dimmed where the frosted shapes end.
  static const _frostedDim = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final top = clearedHeight?.call() ?? 0;
    final height = size.height - top;
    if (size.isEmpty || height <= 0) return;
    final rect = Rect.fromLTWH(0, top, size.width, height);
    if (solidTail case final tail?) {
      final foot = (1 - tail / height).clamp(0.0, 1.0);
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: color.a * _frostedDim),
            color,
          ],
          stops: [0, foot, 1],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
      return;
    }
    final fraction = (fadeHeight / height).clamp(0.0, 1.0);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          for (final stop in _stops)
            color.withValues(alpha: color.a * Curves.easeInOut.transform(stop)),
          color,
        ],
        stops: [for (final stop in _stops) stop * fraction, 1],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_ChromeScrimPainter oldDelegate) =>
      color != oldDelegate.color ||
      fadeHeight != oldDelegate.fadeHeight ||
      solidTail != oldDelegate.solidTail;
}

/// The chosen destination's pill and its content, for the bar, the tablet
/// rail and the computer sidebar; light takes the dim fixed secondary.
({Color fill, Color content}) navigationPillColors(ColorScheme scheme) =>
    scheme.brightness == Brightness.light
    ? (fill: scheme.secondaryFixedDim, content: scheme.onSecondaryFixed)
    : (fill: scheme.secondaryContainer, content: scheme.onSecondaryContainer);

/// The phone's floating navigation bar: a stadium whose selected
/// destination sits in the [navigationPillColors] pill with its filled icon
/// and label. The others show their icon only; each keeps a tooltip and a
/// semantics label.
class FloatingNavigationBar extends StatefulWidget {
  const FloatingNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.blur,
    this.opens = false,
  });

  static const double height = 64;

  static const _inset = 8.0;
  static const _iconSize = 24.0;
  static const _labelGap = 8.0;
  static const _pillPadding = 16.0;

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool blur;

  /// Whether a new bar opens out of its pill, as after a tablet turned.
  final bool opens;

  static TextStyle _labelStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w600);

  /// The width of a bar whose icons stand [slot] apart, with room for its
  /// longest label.
  static double widthFor(
    BuildContext context,
    List<NavigationDestination> destinations, {
    required double slot,
  }) {
    final style = _labelStyle(context);
    var widest = 0.0;
    for (final destination in destinations) {
      final width = navigationLabelWidth(
        destination.label,
        style: style,
        scaler: MediaQuery.textScalerOf(context),
        direction: Directionality.of(context),
      );
      widest = math.max(widest, width);
    }
    final pill = _iconSize + 2 * _pillPadding + _labelGap + widest;
    return 2 * _inset + (destinations.length - 1) * slot + pill;
  }

  @override
  State<FloatingNavigationBar> createState() => _FloatingNavigationBarState();
}

class _FloatingNavigationBarState extends State<FloatingNavigationBar>
    with TickerProviderStateMixin {
  static const _inset = FloatingNavigationBar._inset;
  static const _pillHeight = 48.0;
  static const _iconSize = FloatingNavigationBar._iconSize;
  static const _labelGap = FloatingNavigationBar._labelGap;
  static const _pillPadding = FloatingNavigationBar._pillPadding;
  static const _minSlot = 48.0;

  /// Its edges are fractions of the row.
  late final _pill = NavigationPillMotion(
    this,
    count: widget.destinations.length,
    selected: widget.selectedIndex,
  );

  /// Null once the bar stands open.
  AnimationController? _opening;

  // Label widths are measured once per text, style and scale.
  List<String> _measuredLabels = const [];
  TextStyle? _measuredStyle;
  TextScaler? _measuredScaler;
  TextDirection? _measuredDirection;
  List<double> _labelWidths = const [];
  List<_FloatingDestination> _buttons = const [];

  @override
  void initState() {
    super.initState();
    if (widget.opens) _opening = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _pill.settle();
    final opening = _opening;
    if (opening == null) return;
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _opening = null;
      opening.dispose();
      return;
    }
    if (opening.isAnimating || opening.isCompleted) return;
    final motion = AppMotion.surface(context);
    opening
        .animateTo(1, duration: motion.duration, curve: motion.curve)
        .whenComplete(() {
          if (!mounted || _opening != opening) return;
          setState(() => _opening = null);
          opening.dispose();
        });
  }

  @override
  void didUpdateWidget(FloatingNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.destinations.length != widget.destinations.length) {
      _pill.reset(
        count: widget.destinations.length,
        selected: widget.selectedIndex,
      );
    } else if (oldWidget.selectedIndex != widget.selectedIndex) {
      _pill.move(
        context,
        previous: oldWidget.selectedIndex,
        selected: widget.selectedIndex,
      );
    }
  }

  @override
  void dispose() {
    _opening?.dispose();
    _pill.dispose();
    super.dispose();
  }

  List<double> _measure(BuildContext context, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final labels = [
      for (final destination in widget.destinations) destination.label,
    ];
    if (listEquals(labels, _measuredLabels) &&
        style == _measuredStyle &&
        scaler == _measuredScaler &&
        direction == _measuredDirection) {
      return _labelWidths;
    }
    _measuredLabels = labels;
    _measuredStyle = style;
    _measuredScaler = scaler;
    _measuredDirection = direction;
    return _labelWidths = [
      for (final label in labels)
        navigationLabelWidth(
          label,
          style: style,
          scaler: scaler,
          direction: direction,
        ),
    ];
  }

  /// The bar around its pill alone, where it opens from.
  Rect _pillEnd(Size size) {
    final (start, end) = _pill.pill ?? (0, 1);
    final row = size.width - 2 * _inset;
    final (left, right) = Directionality.of(context) == TextDirection.rtl
        ? (1 - end, 1 - start)
        : (start, end);
    return Rect.fromLTRB(left * row, 0, right * row + 2 * _inset, size.height);
  }

  @override
  Widget build(BuildContext context) {
    final opening = _opening;
    // Animate the surface's own clip. Removing a wrapper at the end would
    // unmount the destination under a finger that is still down.
    return FloatingChromeSurface(
      borderRadius: BorderRadius.circular(FloatingNavigationBar.height / 2),
      clipper: opening == null
          ? null
          : NavigationBarOpening(
              opening: opening,
              radius: FloatingNavigationBar.height / 2,
              pill: _pillEnd,
              bar: (size) => Offset.zero & size,
            ),
      blur: widget.blur,
      child: SizedBox(
        height: FloatingNavigationBar.height,
        // The moving pill need not repaint the fill or the mini player
        // sharing the shell's outer repaint boundary.
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _buildRow(context, constraints.maxWidth),
          ),
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, double width) {
    final scheme = Theme.of(context).colorScheme;
    final count = widget.destinations.length;
    final row = math.max(0.0, width - 2 * _inset);
    if (count == 0 || row == 0) return const SizedBox.expand();
    final style = FloatingNavigationBar._labelStyle(context);
    final labels = _measure(context, style);
    final minSlot = math.min(_minSlot, row / count);
    final widest = row - (count - 1) * minSlot;
    const bare = _iconSize + 2 * _pillPadding;
    // A label shows whole or not at all: a chosen pill too narrow for its
    // label keeps its icon alone, never a cut word.
    final room = [
      for (final label in labels)
        label <= widest - bare - _labelGap ? label : 0.0,
    ];
    final pills = [
      for (final labelRoom in room)
        math.min(widest, bare + (labelRoom > 0 ? _labelGap + labelRoom : 0)),
    ];
    final selected = widget.selectedIndex.clamp(0, count - 1);
    final rest = count > 1 ? (row - pills[selected]) / (count - 1) : 0.0;
    final settledLeft = selected * rest;
    _pill.rest = (settledLeft / row, (settledLeft + pills[selected]) / row);
    final weights = _pill.weights(selected);
    final chosen = navigationPillColors(scheme);
    // A tab change moves every slot, but the buttons outside the move
    // can keep their gestures, focus and semantics untouched.
    _FloatingDestination button(int i) {
      final previous = _buttons.elementAtOrNull(i);
      if (previous != null &&
          previous.destination == widget.destinations[i] &&
          previous.selected == (i == selected) &&
          previous.progress == weights[i] &&
          previous.labelRoom == room[i] &&
          previous.labelStyle == style &&
          previous.restColor == scheme.onSurfaceVariant &&
          previous.chosenColor == chosen.content) {
        return previous;
      }
      return _FloatingDestination(
        destination: widget.destinations[i],
        selected: i == selected,
        progress: weights[i],
        labelRoom: room[i],
        labelStyle: style,
        restColor: scheme.onSurfaceVariant,
        chosenColor: chosen.content,
        onTap: () => widget.onDestinationSelected(i),
      );
    }

    _buttons = [for (var i = 0; i < count; i++) button(i)];
    return CustomMultiChildLayout(
      delegate: _FloatingBarLayout(
        motion: _pill.motion,
        pill: () => _pill.pill!,
        rtl: Directionality.of(context) == TextDirection.rtl,
        widths: pills,
        weights: weights,
      ),
      children: [
        LayoutId(
          id: _FloatingBarLayout.indicator,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: chosen.fill,
            ),
          ),
        ),
        for (var i = 0; i < count; i++) LayoutId(id: i, child: _buttons[i]),
      ],
    );
  }
}

/// Move the pill and the hit boxes during layout. Their gestures, tooltips
/// and semantics stay mounted without rebuilding the row on each tick.
class _FloatingBarLayout extends MultiChildLayoutDelegate {
  _FloatingBarLayout({
    required Animation<double> motion,
    required this.pill,
    required this.rtl,
    required this.widths,
    required this.weights,
  }) : super(relayout: motion);

  static const indicator = -1;
  final (double, double) Function() pill;
  final bool rtl;
  final List<double> widths;
  final List<Animation<double>> weights;

  @override
  void performLayout(Size size) {
    const inset = _FloatingNavigationBarState._inset;
    const height = _FloatingNavigationBarState._pillHeight;
    final row = size.width - 2 * inset;
    double place(double left, double extent) =>
        inset + (rtl ? row - left - extent : left);
    final (start, end) = pill();
    final width = math.max(0.0, (end - start) * row);
    layoutChild(
      indicator,
      BoxConstraints.tightFor(width: width, height: height),
    );
    positionChild(
      indicator,
      Offset(place(start * row, width), (size.height - height) / 2),
    );

    // A destination takes its pill's width by its weight; the others share
    // what is left.
    final count = widths.length;
    var taken = 0.0;
    for (var i = 0; i < count; i++) {
      taken += weights[i].value * widths[i];
    }
    final rest = count > 1 ? (row - taken) / (count - 1) : 0.0;
    var left = 0.0;
    for (var i = 0; i < count; i++) {
      final weight = weights[i].value;
      final slot = weight * widths[i] + (1 - weight) * rest;
      layoutChild(i, BoxConstraints.tightFor(width: slot, height: size.height));
      positionChild(i, Offset(place(left, slot), 0));
      left += slot;
    }
  }

  @override
  bool shouldRelayout(_FloatingBarLayout oldDelegate) =>
      rtl != oldDelegate.rtl ||
      widths != oldDelegate.widths ||
      weights != oldDelegate.weights;
}

class _FloatingDestination extends StatelessWidget {
  const _FloatingDestination({
    required this.destination,
    required this.selected,
    required this.progress,
    required this.labelRoom,
    required this.labelStyle,
    required this.restColor,
    required this.chosenColor,
    required this.onTap,
  });

  final NavigationDestination destination;
  final bool selected;

  /// How far the pill has reached this destination, 0 to 1.
  final Animation<double> progress;
  final double labelRoom;
  final TextStyle labelStyle;
  final Color restColor;
  final Color chosenColor;
  final VoidCallback onTap;

  /// A small target gives more than a card for the same feel.
  static const _pressedScale = 0.9;

  double get _weight => progress.value.clamp(0.0, 1.0);

  Color _color(double weight) => Color.lerp(restColor, chosenColor, weight)!;

  Widget _content(double weight) {
    final color = _color(weight);
    final icon = selected
        ? destination.selectedIcon ?? destination.icon
        : destination.icon;
    final reveal = labelRoom * weight;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconTheme.merge(
          data: IconThemeData(
            size: _FloatingNavigationBarState._iconSize,
            color: color,
          ),
          child: KeyedSubtree(key: ValueKey(selected), child: icon),
        ),
        if (reveal > 0) ...[
          SizedBox(width: _FloatingNavigationBarState._labelGap * weight),
          // The label is laid out whole and uncovered as the pill arrives.
          SizedBox(
            width: reveal,
            child: ClipRect(
              child: OverflowBox(
                alignment: AlignmentDirectional.centerStart,
                minWidth: labelRoom,
                maxWidth: labelRoom,
                child: Opacity(
                  opacity: weight,
                  child: ExcludeSemantics(
                    child: Text(
                      destination.label,
                      style: labelStyle.copyWith(color: color),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: destination.label,
        child: Tooltip(
          message: destination.label,
          excludeFromSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical:
                    (FloatingNavigationBar.height -
                        _FloatingNavigationBarState._pillHeight) /
                    2,
              ),
              // The icon and label give under a press; the pill stays.
              child: ExpressivePressable.builder(
                pressedScale: _pressedScale,
                builder: (context, onHighlightChanged) => InkWell(
                  onTap: onTap,
                  onHighlightChanged: onHighlightChanged,
                  customBorder: const StadiumBorder(),
                  overlayColor: WidgetStateProperty.resolveWith(
                    (states) => _color(_weight).withValues(
                      alpha: states.contains(WidgetState.pressed)
                          ? 0.10
                          : states.contains(WidgetState.hovered)
                          ? 0.08
                          : states.contains(WidgetState.focused)
                          ? 0.10
                          : 0,
                    ),
                  ),
                  child: Center(
                    child: AnimatedBuilder(
                      animation: progress,
                      builder: (context, _) => _content(_weight),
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

/// Side navigation for wide layouts: the collapsed Material 3 Expressive
/// rail, with labels under the icons and a pill indicator that springs
/// between destinations. Reduced motion keeps Flutter's [NavigationRail].
class ExpressiveNavigationRail extends StatelessWidget {
  const ExpressiveNavigationRail({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.backgroundColor,
  });

  /// The collapsed Material 3 Expressive rail's width.
  static const double width = 96;

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final chosen = navigationPillColors(Theme.of(context).colorScheme);
    if (!materialExpressiveEnabled(context)) {
      // The rail needs ~300dp of height for four labeled destinations; on
      // short viewports it must scroll, not overflow.
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: NavigationRail(
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                labelType: NavigationRailLabelType.all,
                backgroundColor: backgroundColor,
                indicatorColor: chosen.fill,
                selectedIconTheme: IconThemeData(
                  size: 24,
                  color: chosen.content,
                ),
                destinations: [
                  for (final destination in destinations)
                    NavigationRailDestination(
                      icon: destination.icon,
                      selectedIcon: destination.selectedIcon,
                      label: Text(destination.label),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return MaterialExpressiveScope(
      child: Builder(
        builder: (context) {
          final expressive = M3ETheme.of(context);
          return M3EInheritedTheme(
            data: expressive.copyWith(
              navigationRailTheme: expressive.navigationRailTheme.copyWith(
                activeIndicatorColor: chosen.fill,
                activeIconAndLabel: chosen.content,
              ),
            ),
            child: M3ENavigationRail(
              type: M3ENavigationRailType.alwaysCollapse,
              selectedIndex: selectedIndex,
              onDestinationSelected: onDestinationSelected,
              background: backgroundColor,
              sections: [
                M3ENavigationRailSection(
                  destinations: [
                    for (final destination in destinations)
                      M3ENavigationRailDestination(
                        icon: destination.icon,
                        selectedIcon: destination.selectedIcon,
                        label: destination.label,
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
