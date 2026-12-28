import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        PipelineOwner,
        RenderAbstractViewport,
        RenderProxyBox;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart';
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/repainting_shader_mask.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';

/// Wraps a child in a staggered fade-in + slide-up animation.
///
/// [index] controls the stagger delay (each item delayed by [staggerDelay]).
/// Set [animate] to false to skip the animation. Only the list's first
/// reveal animates: a lazy list builds rows again as they scroll into view,
/// and those appear at once, so no row replays it or animates while others
/// do not.
class StaggeredListItem extends StatelessWidget {
  static const int _maxAnimatedItems = 10;

  /// The Material reveal: a screenful of rows, the last of which start
  /// together, so the whole reveal ends within half a second. A tablet or
  /// a window shows more rows at once.
  static const int _phoneAnimatedItems = 12;
  static const int _wideAnimatedItems = 24;
  static const int _phoneStaggerSteps = 5;
  static const _phoneStaggerDelay = Duration(milliseconds: 30);
  static const _staggerDelay = Duration(milliseconds: 40);

  final int index;
  final Widget child;
  final Duration duration;

  /// Null for the app's own stagger.
  final Duration? staggerDelay;
  final bool animate;

  const StaggeredListItem({
    super.key,
    required this.index,
    required this.child,
    this.duration = const Duration(milliseconds: 250),
    this.staggerDelay,
    this.animate = true,
  });

  static bool _hasScrolled(ScrollableState? scrollable) {
    final position = scrollable?.position;
    return position != null &&
        position.hasContentDimensions &&
        position.pixels > position.minScrollExtent;
  }

  @override
  Widget build(BuildContext context) {
    // A Material list that keeps the app's stagger gets the shorter reveal.
    final refreshed = staggerDelay == null && materialRefreshedLayout(context);
    final rows = !refreshed
        ? _maxAnimatedItems
        : materialPhoneLayout(context)
        ? _phoneAnimatedItems
        : _wideAnimatedItems;
    if (!animate ||
        index >= rows ||
        context.isMornye ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    // The entering page or its loading fade already brings the list in.
    // Do not spin up another controller for every row on a small device.
    final tier = refreshed
        ? MaterialMotionScope.of(context)
        : MaterialMotionTier.flagship;
    if (tier == MaterialMotionTier.low) return child;
    final compact = tier == MaterialMotionTier.mid;
    // A shelf scrolls sideways inside a page that builds its shelves lazily
    // while it scrolls down, so a moved page skips the reveal as well.
    final scrolled =
        _hasScrolled(Scrollable.maybeOf(context)) ||
        _hasScrolled(Scrollable.maybeOf(context, axis: Axis.vertical));
    if (scrolled) {
      return child;
    }
    final cappedIndex = index.clamp(
      0,
      compact
          ? 3
          : refreshed
          ? _phoneStaggerSteps
          : _maxAnimatedItems - 1,
    );
    final step =
        staggerDelay ?? (refreshed ? _phoneStaggerDelay : _staggerDelay);
    final delay = MotionPace.duration(step) * cappedIndex;
    // Expressive: each item springs up after its own delay and may
    // overshoot slightly, while its opacity follows the effects spring.
    // Material rows arrive on their own, so they rise without the overshoot.
    final fade = AppMotion.effectsFast(
      context,
      AppMotionSpec(duration, Curves.easeOutCubic),
    );
    final rise = compact
        ? fade
        : refreshed
        ? AppMotion.materialPage
        : AppMotion.spatial(
            context,
            AppMotionSpec(duration, Curves.easeOutCubic),
          );
    final distance = compact
        ? 8.0
        : materialExpressiveEnabled(context)
        ? 16.0
        : 12.0;
    final span = rise.duration > fade.duration ? rise.duration : fade.duration;
    final total = span + delay;
    final lead = loadedFadeFirstFrame(context);
    if (span == Duration.zero || total <= lead) return child;
    double progress(double time, AppMotionSpec spec) {
      final elapsed = time * span.inMicroseconds;
      final t = (elapsed / spec.duration.inMicroseconds).clamp(0.0, 1.0);
      return spec.curve.transform(t);
    }

    return _RowReveal(
      // A Material row kept while one before it closes up only moves a
      // place: it must not reveal itself again.
      key: refreshed ? null : ValueKey('stagger_$index'),
      start: (lead - delay).inMicroseconds / span.inMicroseconds,
      duration: total - lead,
      offset: Animatable<double>.fromCallback(
        (time) => distance * (1 - progress(time, rise)),
      ),
      opacity: Animatable<double>.fromCallback(
        (time) => progress(time, fade).clamp(0.0, 1.0),
      ),
      child: child,
    );
  }
}

/// One clock for both springs. A negative start is the row's wait before
/// revealing. Only a new row takes that wait, so reordering a moving row
/// cannot hide it or start a second animation.
class _RowReveal extends StatefulWidget {
  const _RowReveal({
    super.key,
    required this.start,
    required this.duration,
    required this.offset,
    required this.opacity,
    required this.child,
  });

  final double start;
  final Duration duration;
  final Animatable<double> offset;
  final Animatable<double> opacity;
  final Widget child;

  @override
  State<_RowReveal> createState() => _RowRevealState();
}

class _RowRevealState extends State<_RowReveal>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController.unbounded(
    // The first batch of covers may hold up layout. Keep the rows in step
    // with the page and its loading fade when the next frame is late.
    vsync: SteadyStartTicks(this),
    value: widget.start,
    animationBehavior: AnimationBehavior.normal,
  )..animateTo(1, duration: widget.duration);

  @override
  void initState() {
    super.initState();
    // Restoring a card's scroll cache mounts more rows after the zoom.
    // Only new rows need a check. Late data can still be on screen.
    if (context.getInheritedWidgetOfExactType<CardEntrance>()?.opening ==
        false) {
      WidgetsBinding.instance.addPostFrameCallback(_settleCachedRow);
    }
  }

  void _settleCachedRow(Duration _) {
    if (!mounted || !_time.isAnimating) return;
    final row = context.findRenderObject();
    if (row is! RenderBox || !row.attached || !row.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(row);
    if (viewport == null) return;
    // Measure the row itself, before its child's animated offset.
    final top = row.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (top >= viewport.paintBounds.bottom) _time.value = 1;
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _RowRise(
    offset: _time.drive(widget.offset),
    // Move the opacity layer so the contents only need to paint once.
    child: FadeTransition(
      opacity: _time.drive(widget.opacity),
      child: widget.child,
    ),
  );
}

/// A slide in logical pixels, independent of the height of the row.
class _RowRise extends SingleChildRenderObjectWidget {
  const _RowRise({required this.offset, required super.child});

  final Animation<double> offset;

  @override
  _RenderRowRise createRenderObject(BuildContext context) =>
      _RenderRowRise(offset);

  @override
  void updateRenderObject(BuildContext context, _RenderRowRise renderObject) {
    renderObject.offset = offset;
  }
}

class _RenderRowRise extends RenderProxyBox {
  _RenderRowRise(this._offset);

  Animation<double> _offset;
  Offset _shift = Offset.zero;

  set offset(Animation<double> value) {
    if (attached) _offset.removeListener(_move);
    _offset = value;
    if (attached) _offset.addListener(_move);
    _move();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _offset.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _offset.removeListener(_move);
    super.detach();
  }

  void _move() {
    final dy = _offset.value;
    if (_shift.dy == dy) return;
    _shift = Offset(0, dy);
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset + _shift);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(0, _shift.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, local) =>
            super.hitTestChildren(result, position: local),
      );
}

/// Creates a platform-aware material route.
///
/// This intentionally defers route transitions to Flutter's material route and
/// theme so Android predictive back and platform-default animations remain
/// intact.
Route<T> slidePageRoute<T>({required Widget page}) {
  return SteadyPageRoute<T>(builder: (context) => page);
}

/// A shimmer effect widget that can wrap skeleton placeholders. Its sweep
/// advances on a [DecorativePhase], at most 30 times a second, like the
/// other continuous decorations.
class ShimmerLoading extends StatefulWidget {
  final Widget child;

  /// The surface the placeholders sit on; defaults to the page surface. Pass
  /// a card or group color so the placeholders keep their contrast on it.
  final Color? surface;

  const ShimmerLoading({super.key, required this.child, this.surface})
    : _boxesOnly = false;

  // Only for a flat run of SkeletonBox children in one paint coordinate space.
  const ShimmerLoading._boxes({
    required this.child,
    required Color this.surface,
  }) : _boxesOnly = true;

  final bool _boxesOnly;

  @override
  State<ShimmerLoading> createState() => _ShimmerLoadingState();
}

class _ShimmerLoadingState extends State<ShimmerLoading>
    with WidgetsBindingObserver {
  final _phase = DecorativePhase(const Duration(milliseconds: 1200));
  // Keep the inherited paint stable when TickerMode pauses or resumes the
  // sweep. A new Paint would invalidate every box in the run.
  late final _ink = Paint();
  bool _shimmer = false;
  bool _motionAllowed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shimmer = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    _motionAllowed = _shimmer && TickerMode.valuesOf(context).enabled;
    _syncPhase();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncPhase();
  }

  void _syncPhase() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (_motionAllowed && resumed) {
      _phase.start();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content() => widget.surface == null
        ? widget.child
        : _SkeletonSurface(color: widget.surface!, child: widget.child);
    if (!_shimmer) return content();
    final surface = widget.surface ?? Theme.of(context).colorScheme.surface;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final baseColor = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.08), surface)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.10), surface);
    final highlightColor = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.14), surface)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.01), surface);

    Shader shader(Rect bounds) {
      final phase = _phase.value;
      return LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [baseColor, highlightColor, baseColor],
        stops: [
          (phase - 0.3).clamp(0.0, 1.0),
          phase,
          (phase + 0.3).clamp(0.0, 1.0),
        ],
      ).createShader(bounds);
    }

    if (widget._boxesOnly && surface.a == 1) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: _BoxSweep(_phase, shader, _ink),
          child: _SkeletonSurface(
            color: surface,
            ink: _ink,
            child: widget.child,
          ),
        ),
      );
    }

    // Outer RepaintBoundary keeps 30Hz shimmer ticks from dirtying enclosing
    // grids/lists; inner RepaintBoundary keeps the static skeleton cached.
    return RepaintBoundary(
      child: RepaintingShaderMask(
        repaint: _phase,
        blendMode: BlendMode.srcATop,
        shaderCallback: shader,
        // The mask moves every frame; the skeleton beneath it does not.
        child: RepaintBoundary(child: content()),
      ),
    );
  }
}

/// The boundary gives the run its own origin. Set the gradient once before
/// the boxes paint at their laid-out offsets, without masking the whole list.
class _BoxSweep extends CustomPainter {
  _BoxSweep(Listenable phase, this.shader, this.ink) : super(repaint: phase);

  final ShaderCallback shader;
  final Paint ink;

  @override
  void paint(Canvas canvas, Size size) {
    ink.shader = shader(Offset.zero & size);
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_BoxSweep oldDelegate) => true;
}

class _SweepBox extends Decoration {
  _SweepBox(this.ink, double radius) : radius = Radius.circular(radius);

  final Paint ink;
  final Radius radius;

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      RRect.fromRectAndRadius(Offset.zero & size, radius).contains(position);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _SweepBoxPainter(ink, radius);
}

class _SweepBoxPainter extends BoxPainter {
  _SweepBoxPainter(this.ink, this.radius);

  final Paint ink;
  final Radius radius;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), ink);
  }
}

/// The surface a [ShimmerLoading] declared, so still placeholders (reduced
/// motion) keep their contrast on a card or group as well.
class _SkeletonSurface extends InheritedWidget {
  const _SkeletonSurface({required this.color, this.ink, required super.child});

  final Color color;
  final Paint? ink;

  static _SkeletonSurface? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkeletonSurface>();

  @override
  bool updateShouldNotify(_SkeletonSurface oldWidget) =>
      color != oldWidget.color || ink != oldWidget.ink;
}

/// A skeleton placeholder box used inside [ShimmerLoading].
class SkeletonBox extends StatelessWidget {
  final double width;
  final double height;
  final double borderRadius;

  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8,
  });

  static Color colorFor(BuildContext context) =>
      _colorOn(context, _SkeletonSurface.maybeOf(context));

  static Color _colorOn(BuildContext context, _SkeletonSurface? group) {
    final theme = Theme.of(context);
    final surface = group?.color ?? theme.colorScheme.surface;
    final isDark = theme.brightness == Brightness.dark;
    return isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.08), surface)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.06), surface);
  }

  @override
  Widget build(BuildContext context) {
    final group = _SkeletonSurface.maybeOf(context);
    final ink = group?.ink;
    return Container(
      width: width,
      height: height,
      decoration: ink == null
          ? BoxDecoration(
              color: _colorOn(context, group),
              borderRadius: BorderRadius.circular(borderRadius),
            )
          : _SweepBox(ink, borderRadius),
    );
  }
}

/// Track list skeleton – mimics a list of track items while loading.
class TrackListSkeleton extends StatelessWidget {
  final int itemCount;

  /// Mornye only; Material loading screens show the real header.
  final bool showCoverHeader;

  /// The Material rows start below a collection header, as on a playlist
  /// page. A list under its own section title passes false.
  final bool underHeader;

  const TrackListSkeleton({
    super.key,
    this.itemCount = 8,
    this.showCoverHeader = false,
    this.underHeader = true,
  });

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) {
      return _DesktopTrackListSkeleton(itemCount: itemCount, showArtwork: true);
    }
    if (context.isMornye) {
      return _MornyeTrackSkeletonRun(
        itemCount: itemCount,
        numbered: false,
        showCoverHeader: showCoverHeader,
      );
    }
    // The loaded rows' compact cover, on a phone too.
    return _MaterialTrackSkeletonRun(
      itemCount: itemCount,
      underHeader: underHeader,
      leading: const SkeletonBox(width: 48, height: 48, borderRadius: 8),
    );
  }
}

/// The Material song rows of a list that is loading: a connected run, inset
/// like the loaded list and, [underHeader], set off from a collection header.
class _MaterialTrackSkeletonRun extends StatelessWidget {
  const _MaterialTrackSkeletonRun({
    required this.itemCount,
    required this.leading,
    required this.underHeader,
  });

  final int itemCount;
  final Widget leading;
  final bool underHeader;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final plain = materialPhoneLayout(context);
    final fill = settingsGroupColor(context);
    // The horizontal sweep is identical on each fixed-height phone row.
    // Share one gradient above the fills, bounded to ten loading rows.
    final share = plain && itemCount > 1 && itemCount <= 10;
    Widget placeholders(int index) =>
        _MaterialTrackSkeleton(index: index, leading: leading);
    Widget row(int index) {
      final first = index == 0;
      final last = index == itemCount - 1;
      return Container(
        margin: EdgeInsets.fromLTRB(
          tokens.gapLg,
          first ? tokens.gapXs : 1,
          tokens.gapLg,
          last ? tokens.gapXs : 1,
        ),
        padding: EdgeInsets.all(tokens.gapMd),
        height: plain ? tokens.minTouchTarget + 2 * tokens.gapMd : null,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: connectedRowRadius(context, first: first, last: last),
        ),
        child: share
            ? null
            : ShimmerLoading(surface: fill, child: placeholders(index)),
      );
    }

    final rows = Column(children: [for (var i = 0; i < itemCount; i++) row(i)]);
    final horizontal = tokens.gapLg + tokens.gapMd;
    final vertical = tokens.gapXs + tokens.gapMd;
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context))
          .copyWith(
            top: underHeader && !PageColumn.placed(context)
                ? collectionRunTopGap(context)
                : 0,
          ),
      child: !share
          ? rows
          : Stack(
              children: [
                rows,
                Positioned.fill(
                  left: horizontal,
                  right: horizontal,
                  top: vertical,
                  bottom: vertical,
                  child: ShimmerLoading._boxes(
                    surface: fill,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var i = 0; i < itemCount; i++)
                          SizedBox(
                            height: tokens.minTouchTarget,
                            child: placeholders(i),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// The placeholders inside one Material track row.
class _MaterialTrackSkeleton extends StatelessWidget {
  const _MaterialTrackSkeleton({required this.index, required this.leading});

  final int index;
  final Widget leading;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final plain = materialPhoneLayout(context);
    // A tablet row is as tall as its loaded row's 48dp play target.
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: !plain && materialWideLayout(context) ? 48 : 0,
      ),
      child: Row(
        children: [
          leading,
          SizedBox(width: tokens.gapMd),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 0.45 + (index % 3) * 0.1,
                  child: const SkeletonBox(
                    width: double.infinity,
                    height: 16,
                    borderRadius: 4,
                  ),
                ),
                const SizedBox(height: 8),
                if (plain)
                  SkeletonBox(
                    width: 80 + (index % 2) * 40,
                    height: 13,
                    borderRadius: 4,
                  )
                else
                  Row(
                    children: [
                      Flexible(
                        child: SkeletonBox(
                          width: 80 + (index % 2) * 24,
                          height: 13,
                          borderRadius: 4,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const SkeletonBox(width: 38, height: 13, borderRadius: 6),
                    ],
                  ),
              ],
            ),
          ),
          SizedBox(width: tokens.gapSm),
          // Preview and options icon buttons: 24dp glyphs in 48dp targets.
          const SizedBox(
            width: 48,
            child: Center(
              child: SkeletonBox(width: 24, height: 24, borderRadius: 12),
            ),
          ),
          const SizedBox(
            width: 48,
            child: Center(
              child: SkeletonBox(width: 6, height: 20, borderRadius: 3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Album track list skeleton – mimics the album screen track list layout
/// (track number + title + artist + trailing icon, no cover art thumbnail).
class AlbumTrackListSkeleton extends StatelessWidget {
  final int itemCount;
  final bool showQuality;
  final bool showArtistLine;
  final bool showDuration;

  /// Mornye only; Material loading screens show the real header.
  final bool showCoverHeader;

  const AlbumTrackListSkeleton({
    super.key,
    this.itemCount = 10,
    this.showCoverHeader = false,
    this.showQuality = false,
    this.showArtistLine = false,
    this.showDuration = true,
  });

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) {
      return _DesktopTrackListSkeleton(
        itemCount: itemCount,
        albumLayout: context.isMornye,
        showArtistLine: showArtistLine,
        showQuality: showQuality,
        showDuration: showDuration,
      );
    }
    if (context.isMornye) {
      return _MornyeTrackSkeletonRun(
        itemCount: itemCount,
        numbered: true,
        showCoverHeader: showCoverHeader,
      );
    }
    return _MaterialTrackSkeletonRun(
      itemCount: itemCount,
      underHeader: true,
      leading: const SizedBox(
        width: 32,
        child: Center(
          child: SkeletonBox(width: 16, height: 14, borderRadius: 4),
        ),
      ),
    );
  }
}

/// Uses the loaded desktop table's columns and row density. The collection
/// header is already visible above these rows, including in the Mornye style.
class _DesktopTrackListSkeleton extends StatelessWidget {
  const _DesktopTrackListSkeleton({
    required this.itemCount,
    this.showArtwork = false,
    this.albumLayout = false,
    this.showArtistLine = false,
    this.showQuality = false,
    this.showDuration = true,
  });

  final int itemCount;
  final bool showArtwork;
  final bool albumLayout;
  final bool showArtistLine;
  final bool showQuality;
  final bool showDuration;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scaler = MediaQuery.textScalerOf(context);
    final textTheme = Theme.of(context).textTheme;
    final lineHeight =
        scaler.scale(textTheme.bodyMedium?.fontSize ?? 14) *
        (textTheme.bodyMedium?.height ?? 1.4);
    // Album rows set their titles at 13 pt; text lines lay out at whole
    // points.
    final albumLineHeight =
        (scaler.scale(13) * (textTheme.bodyMedium?.height ?? 1.4))
            .roundToDouble();
    final artistLineHeight =
        (scaler.scale(textTheme.bodySmall?.fontSize ?? 12) *
                (textTheme.bodySmall?.height ?? 1.4))
            .roundToDouble();
    final columns = [
      TrackTableColumn.number,
      TrackTableColumn.title,
      TrackTableColumn.artist,
      if (showArtwork) TrackTableColumn.album,
      if (showQuality) TrackTableColumn.quality,
      if (showDuration) TrackTableColumn.duration,
    ];

    Widget bar(double fraction, {bool end = false}) => Align(
      alignment: end
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: fraction,
        child: SkeletonBox(
          width: double.infinity,
          height: scaler.scale(12),
          borderRadius: 4,
        ),
      ),
    );

    Widget cell(TrackTableColumn column, int index, {bool header = false}) {
      final key = ValueKey(
        'track-table-skeleton-${header ? 'header' : index}-${column.name}',
      );
      if (!header && column == TrackTableColumn.title && showArtwork) {
        return Row(
          key: key,
          children: [
            const SkeletonBox(width: 32, height: 32, borderRadius: 4),
            const SizedBox(width: 10),
            Expanded(child: bar(0.6 + (index % 3) * 0.1)),
          ],
        );
      }
      return KeyedSubtree(
        key: key,
        child: bar(
          column == TrackTableColumn.number ? 0.25 : 0.55 + (index % 3) * 0.1,
          end: TrackTableLayout.alignEnd(column),
        ),
      );
    }

    Widget rowBody(int index) => SizedBox(
      height: lineHeight > TrackTableLayout.rowMinHeightFor(context)
          ? lineHeight
          : TrackTableLayout.rowMinHeightFor(context),
      child: Row(
        children: TrackTableLayout.layout(
          columns: columns,
          hasTrailing: true,
          cell: (column) => cell(column, index),
        ),
      ),
    );

    Widget row(int index) {
      if (albumLayout) {
        return Padding(
          key: ValueKey('track-table-skeleton-row-$index'),
          padding: const EdgeInsetsDirectional.only(
            start: TrackTableLayout.albumListInset,
            end:
                TrackTableLayout.albumListInset +
                TrackTableLayout.albumSeparatorEnd,
          ),
          child: Row(
            children: [
              SizedBox(
                width: TrackTableLayout.albumNumber,
                child: bar(0.4, end: true),
              ),
              const SizedBox(
                width:
                    TrackTableLayout.albumTitleGap -
                    TrackTableLayout.albumSeparatorLead,
              ),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: TrackTableLayout.albumRowHeight,
                  ),
                  // Drawn over the row, as the loaded separator takes no
                  // height of its own.
                  foregroundDecoration: index == itemCount - 1
                      ? null
                      : BoxDecoration(
                          border: Border(
                            bottom: albumSeparatorSide(
                              Theme.of(context).colorScheme,
                            ),
                          ),
                        ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: TrackTableLayout.albumSeparatorLead,
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(height: albumLineHeight, child: bar(0.6)),
                            if (showArtistLine)
                              SizedBox(
                                height: artistLineHeight,
                                child: bar(0.4),
                              ),
                          ],
                        ),
                      ),
                      if (showDuration) ...[
                        const SizedBox(width: 12),
                        SizedBox(
                          width: scaler.scale(32),
                          child: bar(1, end: true),
                        ),
                      ],
                      const SizedBox(
                        width:
                            8 +
                            TrackTableLayout.albumMore +
                            TrackTableLayout.albumMoreEnd -
                            TrackTableLayout.albumSeparatorEnd,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return Padding(
        key: ValueKey('track-table-skeleton-row-$index'),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.gapXs * 2,
          vertical: 1,
        ),
        child: rowBody(index),
      );
    }

    final header = SizedBox(
      height: TrackTableLayout.headerHeightFor(context),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: tokens.gapSm),
        child: Row(
          children: TrackTableLayout.layout(
            columns: columns,
            hasTrailing: true,
            cell: (column) => cell(column, 0, header: true),
          ),
        ),
      ),
    );
    final rows = [for (var index = 0; index < itemCount; index++) row(index)];
    if (!context.isMornye && !albumLayout) {
      // A Material table's rows sit on the loaded table's surfaces, inset
      // in the pane; the surfaces themselves do not shimmer.
      final fill = settingsGroupColor(context);
      Widget filled(Widget child, BorderRadius radius) => DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: radius),
        child: ShimmerLoading(surface: fill, child: child),
      );
      final boxed =
          TrackTableLayout.materialRowSurface == TrackTableRowSurface.boxed;
      return ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal:
                wideListInset(context) + TrackTableLayout.materialMargin,
          ),
          child: Column(
            children: [
              ShimmerLoading(child: header),
              if (boxed)
                for (var index = 0; index < itemCount; index++)
                  Padding(
                    key: ValueKey('track-table-skeleton-row-$index'),
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.gapXs,
                      vertical: 1,
                    ),
                    child: filled(
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: tokens.gapXs),
                        child: rowBody(index),
                      ),
                      connectedRowRadius(
                        context,
                        first: index == 0,
                        last: index == itemCount - 1,
                      ),
                    ),
                  )
              else
                filled(
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: tokens.gapXs),
                    child: Column(children: rows),
                  ),
                  BorderRadius.circular(tokens.radiusCard),
                ),
            ],
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: ShimmerLoading(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
            child: Column(children: [if (!albumLayout) header, ...rows]),
          ),
        ),
      ),
    );
  }
}

/// Mirrors Mornye's collection header: full-width square artwork and a
/// compact primary action between two circular controls. Material loading
/// screens show the real [AlbumDetailHeader] instead.
class _CollectionHeaderSkeleton extends StatelessWidget {
  const _CollectionHeaderSkeleton({required this.showSubtitle});

  final bool showSubtitle;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final coverSize = constraints.maxWidth.clamp(0.0, 440.0);
        return Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: coverSize,
                  height: coverSize,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.48, 1],
                        colors: [
                          SkeletonBox.colorFor(context),
                          SkeletonBox.colorFor(context),
                          SkeletonBox.colorFor(context).withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                (coverSize - 20).clamp(0.0, double.infinity),
                20,
                28,
              ),
              child: Column(
                children: [
                  const FractionallySizedBox(
                    widthFactor: 0.75,
                    child: SkeletonBox(
                      width: double.infinity,
                      height: 28,
                      borderRadius: 6,
                    ),
                  ),
                  if (showSubtitle) ...[
                    const SizedBox(height: 5),
                    const FractionallySizedBox(
                      widthFactor: 0.5,
                      child: SkeletonBox(
                        width: double.infinity,
                        height: 24,
                        borderRadius: 5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  const SkeletonBox(width: 140, height: 16, borderRadius: 4),
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 16,
                      children: [
                        SkeletonBox(width: 44, height: 44, borderRadius: 22),
                        Flexible(
                          child: SkeletonBox(
                            width: 172,
                            height: 50,
                            borderRadius: 25,
                          ),
                        ),
                        SkeletonBox(width: 44, height: 44, borderRadius: 22),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Placeholders for the Material collection header's unloaded rows: artist,
/// meta and the action group (two circular buttons around the wide primary
/// action), sized like the real [AlbumDetailHeader] content.
class CollectionHeaderSkeletonRows {
  const CollectionHeaderSkeletonRows._();

  /// Reserve one line of the expanded title so its arrival leaves the
  /// cover at the same height.
  static Widget title(BuildContext context) {
    // A Material phone or tablet sets the real title in headlineSmall.
    final headline = isDesktopPlatform || context.isMornye
        ? null
        : Theme.of(context).textTheme.headlineSmall;
    final fontSize = isDesktopPlatform
        ? (context.isMornye ? 26.0 : 28.0)
        : (context.isMornye ? 22.0 : headline?.fontSize ?? 24.0);
    final size = MediaQuery.textScalerOf(context).scale(fontSize);
    return SizedBox(
      height: (size * (headline?.height ?? 1.2)).roundToDouble(),
      child: Align(
        widthFactor: 1,
        alignment: isDesktopPlatform
            ? AlignmentDirectional.centerStart
            : Alignment.center,
        child: ShimmerLoading(
          child: SkeletonBox(
            key: const ValueKey('collection-title-skeleton'),
            width: 210,
            height: size,
            borderRadius: 6,
          ),
        ),
      ),
    );
  }

  static Widget subtitle(BuildContext context) => ShimmerLoading(
    child: SkeletonBox(
      width: 140,
      height: MediaQuery.textScalerOf(
        context,
      ).scale(isDesktopPlatform ? 24 : 18),
      borderRadius: 4,
    ),
  );

  static Widget meta() => const ShimmerLoading(
    child: Wrap(
      spacing: 10,
      runSpacing: 6,
      children: [
        SkeletonBox(width: 40, height: 14, borderRadius: 6),
        SkeletonBox(width: 76, height: 14, borderRadius: 6),
        SkeletonBox(width: 84, height: 14, borderRadius: 6),
      ],
    ),
  );

  /// The wide header of an artist: Download in the corner, the heart beside
  /// the details.
  static Widget artistActions(BuildContext context) =>
      HeroScope.placeOf(context) == HeroPlace.row
      ? const ShimmerLoading(
          child: SkeletonBox(
            width: HeroRowButton.width,
            height: HeroRowButton.height,
            borderRadius: HeroRowButton.height / 2,
          ),
        )
      : actions(context);

  static Widget actions(BuildContext context) {
    if (isDesktopPlatform && HeroScope.placeOf(context) == null) {
      final target = context.isMornye ? 36.0 : 40.0;
      return ShimmerLoading(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.isMornye ? 10 : 8,
          children: [
            if (context.isMornye)
              SkeletonBox(
                width: target,
                height: target,
                borderRadius: target / 2,
              ),
            SkeletonBox(
              width: context.isMornye ? 130 : 112,
              height: context.isMornye ? 36 : 40,
              borderRadius: 20,
            ),
            SkeletonBox(
              width: target,
              height: target,
              borderRadius: target / 2,
            ),
            if (!context.isMornye)
              SkeletonBox(
                width: target,
                height: target,
                borderRadius: target / 2,
              ),
          ],
        ),
      );
    }
    switch (HeroScope.placeOf(context)) {
      case HeroPlace.corner:
        // Already the button it becomes, asleep.
        return const ExcludeSemantics(
          child: HeroMainButton(
            icon: Icons.download_rounded,
            label: '',
            onPressed: null,
          ),
        );
      case HeroPlace.row:
        const pill = SkeletonBox(
          width: HeroRowButton.width,
          height: HeroRowButton.height,
          borderRadius: HeroRowButton.height / 2,
        );
        return const ShimmerLoading(
          child: HeroActionRow(children: [pill, pill]),
        );
      case _:
        break;
    }
    final target = context.tokens.minTouchTarget;
    return ShimmerLoading(
      child: Row(
        spacing: 12,
        children: [
          SkeletonBox(width: target, height: target, borderRadius: target / 2),
          Expanded(
            child: SkeletonBox(
              width: double.infinity,
              height: target,
              borderRadius: target / 2,
            ),
          ),
          SkeletonBox(width: target, height: target, borderRadius: target / 2),
        ],
      ),
    );
  }
}

/// Mirrors the larger primary action and two smaller artist header actions.
class ArtistHeaderActionsSkeleton extends StatelessWidget {
  const ArtistHeaderActionsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    spacing: 24,
    children: [
      SkeletonBox(width: 50, height: 50, borderRadius: 25),
      SkeletonBox(width: 74, height: 74, borderRadius: 37),
      SkeletonBox(width: 50, height: 50, borderRadius: 25),
    ],
  );
}

/// Artist screen skeleton shown below the SliverAppBar header while the
/// discography loads: optional cover placeholder, "Popular" section, and the
/// horizontal album sections.
class ArtistScreenSkeleton extends StatelessWidget {
  static const int _popularCount = 5;

  final int albumCount;
  final bool showCoverHeader;
  final bool showPopularSection;

  const ArtistScreenSkeleton({
    super.key,
    this.albumCount = 5,
    this.showCoverHeader = true,
    this.showPopularSection = true,
  });

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      return ShimmerLoading(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showCoverHeader && !isDesktopPlatform)
                LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, 0.48, 1],
                              colors: [
                                SkeletonBox.colorFor(context),
                                SkeletonBox.colorFor(context),
                                SkeletonBox.colorFor(
                                  context,
                                ).withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          (constraints.maxWidth * 0.76).clamp(240.0, 340.0) + 4,
                          24,
                          32,
                        ),
                        child: const Column(
                          children: [
                            Center(child: SkeletonBox(width: 220, height: 36)),
                            SizedBox(height: 16),
                            ArtistHeaderActionsSkeleton(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    spacing: 14,
                    children: [
                      SkeletonBox(width: 76, height: 76, borderRadius: 5),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            SkeletonBox(width: 38, height: 12, borderRadius: 4),
                            FractionallySizedBox(
                              widthFactor: 0.9,
                              child: SkeletonBox(
                                width: double.infinity,
                                height: 18,
                                borderRadius: 4,
                              ),
                            ),
                            SkeletonBox(width: 62, height: 12, borderRadius: 4),
                          ],
                        ),
                      ),
                      SkeletonBox(width: 10, height: 14, borderRadius: 4),
                    ],
                  ),
                ),
              ),
              if (showPopularSection) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 24, 20, 12),
                  child: SkeletonBox(width: 110, height: 24, borderRadius: 4),
                ),
                for (var index = 0; index < _popularCount; index++)
                  _MornyeTrackSkeleton(numbered: false, index: index),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 12),
                child: SkeletonBox(width: 120, height: 24, borderRadius: 4),
              ),
              _ArtistAlbumShelfSkeleton(itemCount: albumCount),
              const SizedBox(height: 24),
            ],
          ),
        ),
      );
    }
    // The Popular rows carry the fill of the loaded connected list, so each
    // part shimmers by itself and the fill stays still.
    Widget title(double width, EdgeInsetsGeometry padding) => ShimmerLoading(
      child: Padding(
        padding: padding,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SkeletonBox(width: width, height: 22, borderRadius: 4),
        ),
      ),
    );
    // The large cover leads to the albums: turned by hand on a phone, side
    // by side on a wide page.
    final albumsFirst = collectionHeroLayout(context);
    final wide = wideCollection(context);
    final margin = PageColumn.marginOf(context);
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (albumsFirst) ...[
            title(110, EdgeInsets.fromLTRB(margin, 25, margin, 21)),
            ShimmerLoading(
              child: wide
                  ? Padding(
                      padding: EdgeInsets.symmetric(horizontal: margin),
                      child: const _AlbumRowSkeleton(),
                    )
                  : const _AlbumCarouselSkeleton(),
            ),
          ],
          if (showCoverHeader && !isDesktopPlatform && !albumsFirst)
            ShimmerLoading(
              child: LayoutBuilder(
                builder: (context, constraints) => SkeletonBox(
                  width: constraints.maxWidth,
                  height: constraints.maxWidth * 0.75,
                  borderRadius: 0,
                ),
              ),
            ),
          if (showPopularSection) ...[
            title(
              110,
              // A touch screen's heading sits on the page margin, as its
              // shelves'.
              EdgeInsetsDirectional.fromSTEB(
                materialPhoneLayout(context) ||
                        wide ||
                        (materialWideLayout(context) && !isDesktopPlatform)
                    ? margin
                    : connectedRunTitleInset,
                24,
                16,
                12,
              ),
            ),
            for (var index = 0; index < _popularCount; index++)
              _MaterialPopularSkeleton(index: index, count: _popularCount),
            const SizedBox(height: 16),
          ],
          if (!albumsFirst) ...[
            title(120, const EdgeInsets.fromLTRB(16, 8, 16, 12)),
            ShimmerLoading(
              child: _ArtistAlbumShelfSkeleton(itemCount: albumCount),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// The first albums of a phone's artist page, in the places they arrive at.
class _AlbumCarouselSkeleton extends StatelessWidget {
  const _AlbumCarouselSkeleton();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final unit = AlbumCarousel.unitFor(constraints.maxWidth);
      final small = AlbumCarousel.smallSide * unit;
      final large = AlbumCarousel.largeSide * unit;
      return SizedBox(
        height: AlbumCarousel.height * unit + 56,
        width: double.infinity,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            PositionedDirectional(
              start:
                  constraints.maxWidth / 2 +
                  AlbumCarousel.sideStep * unit -
                  small / 2,
              top: AlbumCarousel.middle * unit - small / 2,
              child: SkeletonBox(
                width: small,
                height: small,
                borderRadius: small / 2,
              ),
            ),
            Positioned(
              left: (constraints.maxWidth - large) / 2,
              top: AlbumCarousel.middle * unit - large / 2,
              child: SkeletonBox(
                width: large,
                height: large,
                borderRadius: 34 * unit,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: AlbumCarousel.height * unit + 10,
              child: const Column(
                spacing: 8,
                children: [
                  SkeletonBox(width: 130, height: 18, borderRadius: 4),
                  SkeletonBox(width: 90, height: 13, borderRadius: 4),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The first albums of a wide artist page: the one in turn, then the shapes
/// that wait.
class _AlbumRowSkeleton extends StatelessWidget {
  const _AlbumRowSkeleton();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final big = AlbumRow.sideFor(constraints.maxWidth);
      final small = math.min(big, 104.0);
      return SizedBox(
        height: big + AlbumRow.captionHeight(context),
        child: ClipRect(
          child: OverflowBox(
            alignment: AlignmentDirectional.topStart,
            maxWidth: double.infinity,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    SkeletonBox(width: big, height: big, borderRadius: 28),
                    const SizedBox(height: 14),
                    SkeletonBox(width: big * 0.6, height: 16, borderRadius: 4),
                  ],
                ),
                for (var index = 0; index < 5; index++)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: 14,
                      top: (big - small) / 2,
                    ),
                    child: SkeletonBox(
                      width: small,
                      height: small,
                      borderRadius: small / 2,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// One Material Popular row of the artist page: rank (not on a phone),
/// cover, two text lines and the options button on the fill of the loaded
/// connected list.
class _MaterialPopularSkeleton extends StatelessWidget {
  const _MaterialPopularSkeleton({required this.index, required this.count});

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final last = index == count - 1;
    final fill = settingsGroupColor(context);
    // A tablet's loaded rows are a phone's, without the rank.
    final tablet = materialWideLayout(context) && !isDesktopPlatform;
    final ranked = !materialPhoneLayout(context) && !tablet;
    final side = PageColumn.marginOf(context);
    return Container(
      margin: EdgeInsets.fromLTRB(side, 0, side, last ? 0 : 2),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: connectedRowRadius(
          context,
          first: index == 0,
          last: last,
        ),
      ),
      child: ShimmerLoading(
        surface: fill,
        child: Row(
          children: [
            if (ranked) ...[
              const SizedBox(
                width: 24,
                child: Center(
                  child: SkeletonBox(width: 12, height: 14, borderRadius: 4),
                ),
              ),
              const SizedBox(width: 12),
            ],
            SkeletonBox(width: 48, height: 48, borderRadius: ranked ? 4 : 8),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: 120 + (index % 4) * 30,
                    height: 14,
                    borderRadius: 4,
                  ),
                  const SizedBox(height: 8),
                  const SkeletonBox(width: 64, height: 14, borderRadius: 4),
                ],
              ),
            ),
            // The options button: a 20dp glyph in a 48dp target.
            const SizedBox(
              width: 48,
              child: Center(
                child: SkeletonBox(width: 6, height: 20, borderRadius: 3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistAlbumShelfSkeleton extends StatelessWidget {
  const _ArtistAlbumShelfSkeleton({required this.itemCount});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final tileSize = artistAlbumTileSize(context);
    final scaler = MediaQuery.textScalerOf(context);
    return SizedBox(
      height: artistAlbumSectionHeight(context),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: itemCount,
        itemBuilder: (_, index) => Container(
          width: tileSize,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: tileSize, height: tileSize, borderRadius: 8),
              const SizedBox(height: 8),
              SkeletonBox(
                width: tileSize * (0.6 + (index % 3) * 0.1),
                height: scaler.scale(14),
                borderRadius: 4,
              ),
              const SizedBox(height: 2),
              SkeletonBox(
                width: tileSize * 0.4,
                height: scaler.scale(12),
                borderRadius: 4,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MornyeTrackSkeletonRun extends StatelessWidget {
  const _MornyeTrackSkeletonRun({
    required this.itemCount,
    required this.numbered,
    required this.showCoverHeader,
  });

  final int itemCount;
  final bool numbered;
  final bool showCoverHeader;

  @override
  Widget build(BuildContext context) {
    final rows = Column(
      children: [
        if (showCoverHeader) _CollectionHeaderSkeleton(showSubtitle: numbered),
        for (var index = 0; index < itemCount; index++)
          _MornyeTrackSkeleton(
            numbered: numbered,
            index: index,
            showPreview: true,
          ),
      ],
    );
    // Keep the cover's fade and translucent rules in the mask. Bound the
    // number of rows painted on each tick as on a Material phone.
    if (showCoverHeader ||
        itemCount > 10 ||
        Divider.createBorderSide(context).color.a != 1) {
      return ShimmerLoading(child: SingleChildScrollView(child: rows));
    }
    return SingleChildScrollView(
      child: ShimmerLoading._boxes(
        surface: Theme.of(context).colorScheme.surface,
        child: rows,
      ),
    );
  }
}

class _MornyeTrackSkeleton extends StatelessWidget {
  const _MornyeTrackSkeleton({
    required this.numbered,
    required this.index,
    this.showPreview = false,
  });

  final bool numbered;
  final int index;
  final bool showPreview;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              if (numbered)
                const SizedBox(
                  width: 32,
                  child: Center(
                    child: SkeletonBox(width: 14, height: 16, borderRadius: 4),
                  ),
                )
              else
                const SkeletonBox(width: 48, height: 48, borderRadius: 4),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      widthFactor: 0.7 + (index % 3) * 0.1,
                      child: const SkeletonBox(
                        width: double.infinity,
                        height: 18,
                        borderRadius: 4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const FractionallySizedBox(
                      widthFactor: 0.5,
                      child: SkeletonBox(
                        width: double.infinity,
                        height: 14,
                        borderRadius: 4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              if (showPreview) ...[
                const SkeletonBox(width: 20, height: 20, borderRadius: 10),
                const SizedBox(width: 24),
              ],
              const SkeletonBox(width: 20, height: 6, borderRadius: 3),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: numbered ? 64 : 80,
            end: 20,
          ),
          child: _SkeletonSurface.maybeOf(context)?.ink == null
              ? const Divider(height: 1, thickness: 0.5)
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 0.25),
                  child: SkeletonBox(
                    width: double.infinity,
                    height: 0.5,
                    borderRadius: 0,
                  ),
                ),
        ),
      ],
    );
  }
}

/// The loaded search layout a [HomeSearchSkeleton] stands in for.
enum HomeSearchSkeletonLayout {
  /// Phone rows: an Artists section of avatars, then Albums.
  rows,

  /// A wide song, album or playlist filter: a grid of covers.
  coverGrid,

  /// A wide artist filter: a grid of avatars.
  artistGrid,

  /// The wide All view: a song shelf, then an artist and an album shelf.
  overview,
}

/// Home search skeleton – mimics the sectioned results (an Artists section of
/// round avatars, then an Albums section of covers). The real filter chips
/// stay visible above it, so it draws none of its own. Wide layouts mirror
/// their cover grids and shelves instead.
class HomeSearchSkeleton extends StatelessWidget {
  const HomeSearchSkeleton({
    super.key,
    this.layout = HomeSearchSkeletonLayout.rows,
  });

  final HomeSearchSkeletonLayout layout;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: switch (layout) {
        HomeSearchSkeletonLayout.rows when materialWideLayout(context) => [
          LayoutBuilder(
            builder: (context, constraints) {
              final beside =
                  constraints.maxWidth - 2 * wideListInset(context) >=
                  searchCoverLayoutMinWidth;
              final artists = _sectionSkeleton(
                context,
                70,
                2,
                round: true,
                first: true,
                wide: beside,
              );
              final songs = _sectionSkeleton(
                context,
                65,
                4,
                round: false,
                first: beside,
                wide: beside,
              );
              // A wide pane sets the collections beside the songs.
              if (!beside) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [artists, const SizedBox(height: 8), songs],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: artists),
                  Expanded(child: songs),
                ],
              );
            },
          ),
        ],
        HomeSearchSkeletonLayout.rows => [
          _sectionSkeleton(context, 70, 2, round: true, first: true),
          const SizedBox(height: 8),
          _sectionSkeleton(context, 65, 4, round: false),
        ],
        HomeSearchSkeletonLayout.coverGrid => [
          _headerSkeleton(context, 65, first: true),
          _CoverGridSkeleton(round: false),
        ],
        HomeSearchSkeletonLayout.artistGrid => [
          _headerSkeleton(context, 70, first: true),
          _CoverGridSkeleton(round: true),
        ],
        HomeSearchSkeletonLayout.overview => [
          _headerSkeleton(context, 60, first: true),
          if (context.isMornye)
            const _TopResultsSkeleton()
          else
            const _CoverShelfSkeleton(round: false),
          _headerSkeleton(context, 70),
          const _CoverShelfSkeleton(round: true),
          _headerSkeleton(context, 65),
          const _CoverShelfSkeleton(round: false),
        ],
      },
    );
  }

  /// A section title, inset like the loaded header. The [first] one holds
  /// the Sort button and its height, unless a wide pane sets the tools above
  /// the results.
  static Widget _headerSkeleton(
    BuildContext context,
    double width, {
    bool first = false,
    bool wide = false,
  }) {
    // A computer's 15 pt headings, on their edge, with no trailing action.
    if (searchMornyeDesktop(context)) {
      final edge = searchCoverEdge(context);
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(edge, 27, edge, 17),
        child: ShimmerLoading(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SkeletonBox(width: width, height: 14, borderRadius: 3),
          ),
        ),
      );
    }
    final mornye = context.isMornye;
    final inset = wideListInset(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final toolsAbove =
            wide ||
            constraints.maxWidth - 2 * inset >= searchCoverLayoutMinWidth;
        return Padding(
          padding:
              (mornye
                      ? const EdgeInsetsDirectional.fromSTEB(20, 16, 24, 10)
                      : EdgeInsetsDirectional.fromSTEB(
                          materialRefreshedLayout(context) ? 24 : 16,
                          8,
                          16,
                          8,
                        ))
                  .add(EdgeInsets.symmetric(horizontal: inset)),
          child: ShimmerLoading(
            child: SizedBox(
              height: !first
                  ? null
                  : toolsAbove
                  ? (mornye ? 28 : 42)
                  : (mornye ? 44 : 48),
              child: Row(
                children: [
                  SkeletonBox(width: width, height: 16, borderRadius: 4),
                  const Spacer(),
                  if (first && !toolsAbove)
                    const SkeletonBox(width: 50, height: 14, borderRadius: 4),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// One section: its header and a grouped list centered like the results.
  /// Only the placeholders shimmer; the group keeps the results' surface.
  static Widget _sectionSkeleton(
    BuildContext context,
    double headerWidth,
    int itemCount, {
    required bool round,
    bool first = false,
    bool wide = false,
  }) {
    final mornye = context.isMornye;
    final colorScheme = Theme.of(context).colorScheme;
    final inset = wideListInset(context);
    // A computer's result rows sit flat on the page, in columns.
    if (searchMornyeDesktop(context)) {
      final edge = searchCoverEdge(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _headerSkeleton(context, headerWidth),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: edge),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = searchDesktopRowColumns(constraints.maxWidth);
                return _DesktopRowsSkeleton(
                  columns: columns,
                  rows: (itemCount / columns).ceil(),
                );
              },
            ),
          ),
        ],
      );
    }
    if (materialRefreshedLayout(context)) {
      // Material's boxed result rows, one connected run per section.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _headerSkeleton(context, headerWidth, first: first, wide: wide),
          for (var index = 0; index < itemCount; index++)
            _BoxedRowSkeleton(index: index, count: itemCount, round: round),
        ],
      );
    }
    final rows = List.generate(itemCount, (index) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: mornye ? 12 : 16,
          vertical: context.tokens.trackRowPaddingV,
        ),
        child: Row(
          children: [
            SkeletonBox(width: 56, height: 56, borderRadius: round ? 28 : 8),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: 100 + (index % 3) * 40,
                    height: 14,
                    borderRadius: 4,
                  ),
                  const SizedBox(height: 6),
                  SkeletonBox(
                    width: 60 + (index % 2) * 25,
                    height: 12,
                    borderRadius: 4,
                  ),
                ],
              ),
            ),
            if (!mornye)
              const SkeletonBox(width: 10, height: 16, borderRadius: 4),
          ],
        ),
      );
    });
    // Material uses the result groups' own container tier; Mornye's glass
    // results keep a faint neutral wash.
    final groupColor = mornye
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.3)
        : colorScheme.surfaceContainer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _headerSkeleton(context, headerWidth, first: first),
        if (mornye)
          Container(
            margin: EdgeInsets.symmetric(horizontal: 16 + inset),
            decoration: BoxDecoration(
              color: groupColor,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: [
                for (var index = 0; index < rows.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 80, endIndent: 12),
                  ShimmerLoading(surface: groupColor, child: rows[index]),
                ],
              ],
            ),
          )
        else
          // Matches the connected result list: one surface per row.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16 + inset),
            child: Column(
              children: [
                for (var index = 0; index < rows.length; index++) ...[
                  if (index > 0) const SizedBox(height: 2),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: groupColor,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(index == 0 ? 20 : 4),
                        bottom: Radius.circular(
                          index == rows.length - 1 ? 20 : 4,
                        ),
                      ),
                    ),
                    child: ShimmerLoading(
                      surface: groupColor,
                      child: rows[index],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// One boxed result row on a Material phone, laid out as a loaded row of a
/// connected run ([ConnectedGroupRow]): a 52dp cover and two text lines.
class _BoxedRowSkeleton extends StatelessWidget {
  const _BoxedRowSkeleton({
    required this.index,
    required this.count,
    required this.round,
  });

  final int index;
  final int count;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fill = settingsGroupColor(context);
    return Container(
      margin: EdgeInsets.fromLTRB(16, index == 0 ? 4 : 2, 16, 0),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.gapMd,
        vertical: tokens.gapSm,
      ),
      height: materialRowCoverSize + 2 * tokens.gapSm,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: connectedRowRadius(
          context,
          first: index == 0,
          last: index == count - 1,
        ),
      ),
      child: ShimmerLoading(
        surface: fill,
        child: Row(
          children: [
            SkeletonBox(
              width: materialRowCoverSize,
              height: materialRowCoverSize,
              borderRadius: round
                  ? materialRowCoverSize / 2
                  : materialRowCoverRadius,
            ),
            SizedBox(width: tokens.gapMd),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: 100 + (index % 3) * 40,
                    height: 16,
                    borderRadius: 4,
                  ),
                  const SizedBox(height: 8),
                  SkeletonBox(
                    width: 60 + (index % 2) * 25,
                    height: 13,
                    borderRadius: 4,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One search result cover with its title and subtitle lines.
class _CoverCellSkeleton extends StatelessWidget {
  const _CoverCellSkeleton({
    required this.extent,
    required this.round,
    required this.index,
  });

  final double extent;
  final bool round;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: round
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        SkeletonBox(
          width: extent,
          height: extent,
          borderRadius: round ? extent / 2 : (context.isMornye ? 8 : 12),
        ),
        const SizedBox(height: 8),
        SkeletonBox(
          width: extent * (0.6 + (index % 3) * 0.1),
          height: scaler.scale(14),
          borderRadius: 4,
        ),
        const SizedBox(height: 4),
        SkeletonBox(
          width: extent * 0.4,
          height: scaler.scale(12),
          borderRadius: 4,
        ),
      ],
    );
  }
}

/// Two rows of the search result cover grid, with its columns.
class _CoverGridSkeleton extends StatelessWidget {
  const _CoverGridSkeleton({required this.round});

  final bool round;

  @override
  Widget build(BuildContext context) {
    final edge = searchCoverEdge(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: edge),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = searchCoverGridColumns(constraints.maxWidth);
          final extent = searchCoverGridExtent(constraints.maxWidth);
          final height = extent + searchCoverTextHeight(context);
          return ExcludeSemantics(
            child: ShimmerLoading(
              child: Column(
                children: [
                  for (var row = 0; row < 2; row++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: searchCoverGap),
                      child: SizedBox(
                        height: height,
                        child: Row(
                          spacing: searchCoverGap,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var column = 0; column < columns; column++)
                              _CoverCellSkeleton(
                                extent: extent,
                                round: round,
                                index: row * columns + column,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A search result shelf of covers.
class _CoverShelfSkeleton extends StatelessWidget {
  const _CoverShelfSkeleton({required this.round});

  final bool round;

  @override
  Widget build(BuildContext context) {
    final edge = searchCoverEdge(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final extent = searchShelfExtentFor(
          context,
          constraints.maxWidth,
          round: round,
        );
        return SizedBox(
          height: extent + searchCoverTextHeight(context) + 8,
          child: ExcludeSemantics(
            child: ShimmerLoading(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: edge),
                itemCount: 8,
                separatorBuilder: (_, _) =>
                    SizedBox(width: searchShelfGap(context)),
                itemBuilder: (_, index) => SizedBox(
                  width: extent,
                  child: _CoverCellSkeleton(
                    extent: extent,
                    round: round,
                    index: index,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Flat search result rows on a Mornye computer while the search loads: a
/// 34 pt cover and two lines over a rule, in [columns].
class _DesktopRowsSkeleton extends StatelessWidget {
  const _DesktopRowsSkeleton({required this.columns, required this.rows});

  final int columns;
  final int rows;

  @override
  Widget build(BuildContext context) {
    final rule = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.15);
    final height = MediaQuery.textScalerOf(
      context,
    ).scale(searchDesktopRowHeight);
    Widget row(int index) => SizedBox(
      height: height,
      child: Stack(
        children: [
          PositionedDirectional(
            start: 46,
            end: 0,
            bottom: 0,
            height: 1,
            child: ColoredBox(color: rule),
          ),
          Row(
            children: [
              const SkeletonBox(width: 34, height: 34, borderRadius: 4),
              const SizedBox(width: 12),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: 90 + (index % 3) * 30,
                    height: 11,
                    borderRadius: 3,
                  ),
                  const SizedBox(height: 5),
                  SkeletonBox(
                    width: 60 + (index % 2) * 20,
                    height: 9,
                    borderRadius: 3,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: ShimmerLoading(
        child: Column(
          children: [
            for (var r = 0; r < rows; r++)
              Row(
                spacing: searchDesktopRowGap,
                children: [
                  for (var c = 0; c < columns; c++)
                    Expanded(child: row(r * columns + c)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Mornye's mixed result preview cards while the search loads.
class _TopResultsSkeleton extends StatelessWidget {
  const _TopResultsSkeleton();

  @override
  Widget build(BuildContext context) {
    final edge = searchCoverEdge(context);
    final fill = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.08);
    // A computer's picks are flat rows, so their placeholders are too.
    if (searchMornyeDesktop(context)) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        child: LayoutBuilder(
          builder: (context, constraints) => _DesktopRowsSkeleton(
            columns: searchDesktopRowColumns(constraints.maxWidth),
            rows: 2,
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: edge),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = searchTopResultColumns(constraints.maxWidth);
          final height = MediaQuery.textScalerOf(
            context,
          ).scale(searchTopResultHeight);
          return ExcludeSemantics(
            child: Column(
              spacing: searchCoverGap,
              children: [
                for (var row = 0; row < 2; row++)
                  Row(
                    spacing: searchCoverGap,
                    children: [
                      for (var column = 0; column < columns; column++)
                        Expanded(
                          child: Container(
                            height: height,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: fill,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: AlignmentDirectional.centerStart,
                            child: const ShimmerLoading(
                              child: SkeletonBox(
                                width: 42,
                                height: 42,
                                borderRadius: 5,
                              ),
                            ),
                          ),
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

/// Crossfades when the child's runtime type changes: used to swap a loading
/// skeleton for the loaded screen without a single-frame hard cut.
class SkeletonCrossfade extends StatefulWidget {
  final Widget child;

  /// For a part of a page rather than all of it: the child keeps the width
  /// it is given and starts at the top.
  final bool part;

  const SkeletonCrossfade({super.key, required this.child, this.part = false});

  @override
  State<SkeletonCrossfade> createState() => _SkeletonCrossfadeState();
}

class _LoadingLayer {
  _LoadingLayer(
    this.child, {
    this.clock,
    Animation<double> opacity = kAlwaysCompleteAnimation,
  }) : opacity = ProxyAnimation(opacity);

  Widget child;
  final AnimationController? clock;
  final ProxyAnimation opacity;
}

class _SkeletonCrossfadeState extends State<SkeletonCrossfade>
    with TickerProviderStateMixin {
  late final _layers = [_LoadingLayer(widget.child)];

  // Heard rather than depended on: a change of tab must not build every
  // loaded shelf again.
  ValueListenable<TickerModeData>? _tickers;

  /// As [loadedFadeEnabled].
  bool get _fades =>
      _tickers!.value.enabled &&
      !MediaQuery.disableAnimationsOf(context) &&
      (!materialRefreshedLayout(context) ||
          MaterialMotionScope.of(context).atLeast(MaterialMotionTier.mid));

  void _discard(int count) {
    for (final layer in _layers.take(count)) {
      layer.clock?.dispose();
    }
    _layers.removeRange(0, count);
  }

  void _hearTickers() {
    final tickers = TickerMode.getValuesNotifier(context);
    if (identical(tickers, _tickers)) return;
    _tickers?.removeListener(_onTickers);
    _tickers = tickers..addListener(_onTickers);
  }

  /// Hidden mid-fade: what arrived stands complete in this very frame, and
  /// what it covered is taken out after it, since the tree may be building.
  void _onTickers() {
    if (_tickers!.value.enabled || _layers.length < 2) return;
    final arrived = _layers.last;
    for (final covered in _layers.take(_layers.length - 1)) {
      covered.opacity.parent = kAlwaysDismissedAnimation;
    }
    arrived.clock?.value = 1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final count = _layers.indexOf(arrived);
      if (count > 0) setState(() => _discard(count));
    });
  }

  @override
  void activate() {
    super.activate();
    _hearTickers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hearTickers();
    if (!_fades && _layers.length > 1) {
      _layers.last.clock?.value = 1;
      _discard(_layers.length - 1);
    }
  }

  @override
  void didUpdateWidget(SkeletonCrossfade oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _layers.last;
    if (Widget.canUpdate(previous.child, widget.child)) {
      previous.child = widget.child;
      return;
    }
    if (!_fades) {
      _discard(_layers.length);
      _layers.add(_LoadingLayer(widget.child));
      return;
    }

    // Use one clock for both pages. A slow first layout must not consume
    // the dissolve before the first frame with the loaded page can paint.
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 250), Curves.linear),
    );
    final clock = AnimationController(
      vsync: SteadyStartTicks(this),
      duration: fade.duration,
    );
    final opacity = clock.drive(CurveTween(curve: fade.curve));
    final layer = _LoadingLayer(widget.child, clock: clock, opacity: opacity);
    _layers.add(layer);
    clock.forward().then((_) {
      // A retry can bring another page before this one has finished.
      // Discard only the layers this arrival covered.
      if (!mounted) return;
      final covered = _layers.indexOf(layer);
      if (covered <= 0) return;
      setState(() => _discard(covered));
    });
  }

  @override
  void dispose() {
    _tickers?.removeListener(_onTickers);
    _discard(_layers.length);
    super.dispose();
  }

  // A retained page can still contain a Retry button. Only the latest
  // page owns focus, input, tickers and hero flights.
  Widget _page(_LoadingLayer layer) {
    final current = layer == _layers.last;
    return HeroMode(
      enabled: current,
      child: TickerMode(
        enabled: current,
        child: IgnorePointer(
          ignoring: !current,
          child: ExcludeSemantics(
            excluding: !current,
            child: ExcludeFocus(excluding: !current, child: layer.child),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The loading page stays whole beneath the new one: were both see-through,
    // the page behind them would show and what they share would dim.
    return Stack(
      alignment: widget.part ? Alignment.topCenter : Alignment.center,
      fit: widget.part ? StackFit.passthrough : StackFit.loose,
      children: [
        for (final layer in _layers)
          FadeTransition(
            key: ObjectKey(layer),
            opacity: layer.opacity,
            child: _page(layer),
          ),
      ],
    );
  }
}

/// A grid cell's selection [check], which comes and goes with the mode as
/// a row's check slides in beside it: in the Material style it pops in and
/// shrinks away (the glyph swap); elsewhere it is there or not, as before.
class SelectionCheckSwap extends StatelessWidget {
  const SelectionCheckSwap({
    super.key,
    required this.shown,
    required this.size,
    required this.check,
  });

  final bool shown;
  final double size;
  final Widget check;

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      return shown ? check : const SizedBox.shrink();
    }
    return GlyphSwap(
      value: shown,
      kind: GlyphSwapKind.mark,
      child: shown ? check : SizedBox.square(dimension: size),
    );
  }
}

/// An animated selection indicator that crossfades the checked/unchecked
/// state.
class AnimatedSelectionCheckbox extends StatelessWidget {
  final bool selected;
  final ColorScheme colorScheme;
  final double size;

  /// Background color when not selected. Defaults to `Colors.transparent`.
  final Color? unselectedColor;

  const AnimatedSelectionCheckbox({
    super.key,
    required this.selected,
    required this.colorScheme,
    this.size = 20,
    this.unselectedColor,
  });

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: selected
          ? colorScheme.primary
          : unselectedColor ?? Colors.transparent,
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? colorScheme.primary : colorScheme.outline,
        width: 2,
      ),
    );
    final mark = selected
        ? Icon(
            context.adaptiveIcon(Icons.check),
            key: const ValueKey('checked'),
            size: size - 6,
            color: colorScheme.onPrimary,
          )
        : SizedBox(
            key: const ValueKey('unchecked'),
            width: size - 6,
            height: size - 6,
          );
    if (materialRefreshedLayout(context) &&
        (!MaterialMotionScope.allows(context, MaterialMotionTier.mid) ||
            !TickerMode.valuesOf(context).enabled)) {
      // Selecting the whole list should not start two clocks per check.
      return Container(
        width: size,
        height: size,
        decoration: decoration,
        child: mark,
      );
    }
    final fill = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
    );
    final tick = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return AnimatedContainer(
      duration: fill.duration,
      curve: fill.curve,
      width: size,
      height: size,
      decoration: decoration,
      child: AnimatedSwitcher(
        duration: tick.duration,
        switchInCurve: tick.curve,
        switchOutCurve: tick.leaving,
        child: mark,
      ),
    );
  }
}

/// Wraps a [Badge] child and plays a brief scale-bump whenever [count] grows.
///
/// The bump is a push on a spring at rest at scale 1: it rises to about
/// 1.15 and settles back, on Material's fast spatial spring (which dips
/// slightly below 1 on the way) or on Mornye's fast spring (which does
/// not). A count that grows again mid-bump pushes from the scale and speed
/// on screen instead of starting over. Reduced motion shows the new count
/// without one.
class AnimatedBadge extends StatefulWidget {
  final int count;
  final Widget child;

  const AnimatedBadge({super.key, required this.count, required this.child});

  /// How far above 1 a bump from rest reaches.
  static const bumpHeight = 0.15;

  @override
  State<AnimatedBadge> createState() => _AnimatedBadgeState();
}

class _AnimatedBadgeState extends State<AnimatedBadge>
    with SingleTickerProviderStateMixin {
  static const _materialSpring = Springs.expressiveFastSpatial;

  /// The push of each style's spring, by Animation speed: a slower spring
  /// reaches the same height on a gentler push.
  static final _pushes = <(bool mornye, double timeScale), double>{};

  /// The speed, in scale units a second, at which a push from rest on
  /// [spring] peaks at [AnimatedBadge.bumpHeight].
  static double _pushFor(SpringDescription spring) {
    final probe = SpringSimulation(spring, 0, 0, 1);
    var peak = 0.0;
    for (var t = 0.0; t < 1; t += 1 / 1000) {
      peak = math.max(peak, probe.x(t));
    }
    return AnimatedBadge.bumpHeight / peak;
  }

  // The controller holds the scale itself; at rest it is 1.
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  int _previousCount = 0;

  @override
  void initState() {
    super.initState();
    _previousCount = widget.count;
  }

  @override
  void didUpdateWidget(AnimatedBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count > _previousCount &&
        !MediaQuery.disableAnimationsOf(context)) {
      final mornye = context.isMornye;
      final spring = mornye
          ? MornyeMotion.fastSpring
          : MotionPace.spring(_materialSpring);
      final push = _pushes[(mornye, MotionPace.timeScale)] ??= _pushFor(spring);
      // A badge already rising faster than a push keeps its speed.
      _controller.animateWith(
        SpringSimulation(
          spring,
          _controller.value,
          1,
          math.max(_controller.velocity, push),
          // Rests at exactly 1, so the badge is not left a hair off scale.
          snapToEnd: true,
        ),
      );
    }
    _previousCount = widget.count;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(scale: _controller, child: widget.child);
  }
}
