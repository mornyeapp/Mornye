import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/physics.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_liquid_backdrop.dart';
import 'package:mornye/widgets/repainting_shader_mask.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';

Future<ui.FragmentProgram>? _selectionMaskProgram;
ui.FragmentProgram? _loadedSelectionMaskProgram;
const _heldWidthGrowth = 0.28;
const _heldHeightGrowth = 0.34;
// The glass package's note for a native rim band: thickness 32 at 1.24.
const _heldLensDepth = 0.34;
const _heldLensIndex = 1.24;
const _heldLensFringe = 0.25;
const _pillRadius = 32.0;

/// How near its slot, in slots, a lens carried there is set down.
const _landingDistance = 0.18;

/// Lets a host test, which has no shader filters, run the held lens.
@visibleForTesting
bool? debugSelectionLensSupported;

/// Selection that lifts over the fixed-size foreground while held.
/// Its optional lens refracts both the bar's backdrop and its icons.
class MornyeSelectionPill extends StatefulWidget {
  const MornyeSelectionPill({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    required this.itemBuilder,
    this.padding = const EdgeInsets.all(4),
    this.liquidInteraction = false,
    this.refractSelection = true,
    this.contrastBlocked,
    this.selectionColor,
    this.restingFill,
    this.maskItemForeground = true,
    this.interactionBuilder,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final Widget Function(BuildContext context, int index, bool selected)
  itemBuilder;
  final EdgeInsets padding;
  final bool liquidInteraction;

  /// When false the moving pill keeps its fill and the same lift spring.
  final bool refractSelection;

  /// The parent's glass contrast policy, including an explicit user override.
  /// Standalone controls respect the system contrast request by default.
  final bool? contrastBlocked;

  /// Recolors the foreground under the moving pill instead of switching an
  /// entire item at a tab boundary. Builders receive `selected: false` in this
  /// mode so the unmasked foreground retains its normal color.
  final Color? selectionColor;

  /// The pill at rest. Null keeps the faint fill of a segmented control.
  final Color? restingFill;
  final bool maskItemForeground;

  /// Lets the bar animate its glass behind the fixed-size foreground using the
  /// same press/release animation as the selection lens.
  final Widget Function(BuildContext context, double progress, Widget child)?
  interactionBuilder;

  @override
  State<MornyeSelectionPill> createState() => _MornyeSelectionPillState();
}

class _MornyeSelectionPillState extends State<MornyeSelectionPill>
    with TickerProviderStateMixin {
  int? _dragIndex;
  bool _dragCancelled = false;
  bool _pressed = false;
  int? _pressedIndex;
  bool _dragging = false;
  int? _activePointer;
  final _foregroundKey = GlobalKey();

  /// How far the held lens has swollen, on the fast spring.
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
  );

  /// Where the pill stands, as a directional alignment. A drag places it
  /// under the finger; otherwise the snappy spring carries it to its slot,
  /// starting from the finger's velocity on release and from its own
  /// velocity when a new selection interrupts it.
  late final AnimationController _slide = AnimationController.unbounded(
    vsync: this,
    value: _slotAlignment(widget.selectedIndex),
  );
  // Keep the spring's velocity past the ends, but leave the slots and
  // foreground masks alone while the painted position is pinned there.
  late final _alignment = ValueNotifier(_slide.value.clamp(-1.0, 1.0));
  late final _position = Animation<double>.fromValueListenable(_alignment);
  late final Listenable _visualChanges = Listenable.merge([_alignment, _press]);

  /// The slot the pill is moving to, or null after a drag placed it.
  double? _slideTarget;

  /// The finger's velocity, in alignment units a second, for the next move.
  double? _releaseVelocity;
  bool _slideShown = false;

  /// False while the pill is on its way to another slot. The lens stays
  /// lifted for the trip, so a new selection carries glass, not a flat pill.
  bool _landed = true;
  bool _lifted = false;
  bool _lensEnabled = false;
  ui.FragmentProgram? _maskProgram;
  Widget? _items;
  int? _itemsSelected;

  @override
  void initState() {
    super.initState();
    _slideTarget = _slide.value;
    _slide.addListener(_slideMoved);
    _slideShown =
        widget.selectedIndex >= 0 &&
        widget.selectedIndex < widget.labels.length;
    if (widget.selectionColor != null) unawaited(_loadMaskProgram());
  }

  double _slotAlignment(int index) {
    final count = widget.labels.length;
    return count <= 1 ? 0 : -1 + 2 * index / (count - 1);
  }

  void _animatePress(double target) {
    _press.animateWith(
      SpringSimulation(
        MornyeMotion.fastSpring,
        _press.value,
        target,
        _press.velocity,
        // Retire the lens when its visibility rounds to zero. Scale the
        // velocity threshold with the spring's pace, like the slide below.
        tolerance: Tolerance(
          distance: 0.5 / 255,
          velocity: 0.05 / MotionPace.timeScale,
        ),
        snapToEnd: true,
      ),
    );
  }

  /// Lifts or sets down the lens: up under a finger and while the pill
  /// moves to another slot.
  void _syncLift() {
    if (!_lensEnabled) {
      // A hidden lens has no lowering animation, even mid-press.
      _lifted = false;
      if (_press.isAnimating || _press.value != 0) _press.value = 0;
      return;
    }
    final lifted = _pressed || _dragging || !_landed;
    if (lifted == _lifted) return;
    _lifted = lifted;
    _animatePress(lifted ? 1 : 0);
  }

  void _slideMoved() {
    _alignment.value = _slide.value.clamp(-1.0, 1.0);
    final target = _slideTarget;
    final count = widget.labels.length;
    if (!_landed && target != null) {
      final slots = count <= 1
          ? 0.0
          : (_slide.value - target).abs() * (count - 1) / 2;
      if (slots <= _landingDistance) _landed = true;
    }
    _syncLift();
  }

  /// Sends the pill to [selected]'s slot unless a drag holds it. Runs during
  /// build, after the parent has applied a new selection, so a released pill
  /// never heads for the old slot first.
  void _followSelection(int selected, int count) {
    if (_dragging) return;
    final shown = selected >= 0 && selected < count;
    final target = _slotAlignment(selected);
    final velocity = _releaseVelocity;
    _releaseVelocity = null;
    if (!shown || !_slideShown || MediaQuery.disableAnimationsOf(context)) {
      _slideShown = shown;
      _slideTarget = target;
      _landed = true;
      if (_slide.isAnimating || _slide.value != target) _slide.value = target;
      return;
    }
    if (target == _slideTarget && velocity == null) return;
    _slideTarget = target;
    _landed = false;
    _slide.animateWith(
      SpringSimulation(
        MornyeMotion.carrySpring,
        _slide.value,
        target,
        velocity ?? _slide.velocity,
        // Alignment spans two units. This tolerance is at most 0.07 pt
        // on a 560 pt bar, including between interior slots.
        tolerance: Tolerance(
          distance: 0.00025,
          velocity: 0.01 / MotionPace.timeScale,
        ),
        snapToEnd: true,
      ),
    );
  }

  /// The slot stays the same size. A slide moves its painted contents while
  /// the separate press spring changes their shape and glass settings.
  Widget _movingSlot(int count, Animation<Offset> position, Widget child) {
    return Positioned.fill(
      child: IgnorePointer(
        child: FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1 / count,
          heightFactor: 1,
          child: RepaintingSlideTransition(position: position, child: child),
        ),
      ),
    );
  }

  Future<void> _loadMaskProgram() async {
    try {
      final program =
          _loadedSelectionMaskProgram ??
          await (_selectionMaskProgram ??= ui.FragmentProgram.fromAsset(
            'assets/shaders/mornye_selection_mask.frag',
          ));
      _loadedSelectionMaskProgram = program;
      if (mounted) setState(() => _maskProgram = program);
    } catch (error) {
      debugPrint('Mornye selection mask unavailable: $error');
    }
  }

  @override
  void dispose() {
    _alignment.dispose();
    _press.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _items = null;
  }

  @override
  void didUpdateWidget(MornyeSelectionPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _items = null;
    if (oldWidget.selectionColor == null && widget.selectionColor != null) {
      unawaited(_loadMaskProgram());
    }
    if (oldWidget.labels.length != widget.labels.length ||
        oldWidget.selectedIndex != widget.selectedIndex) {
      _dragIndex = null;
      _dragging = false;
      _pressedIndex = null;
    }
  }

  void _preview(double x, double width) {
    if (width <= 0 || widget.labels.isEmpty) return;
    final visual = (x / width * widget.labels.length).floor().clamp(
      0,
      widget.labels.length - 1,
    );
    final logical = Directionality.of(context) == TextDirection.rtl
        ? widget.labels.length - 1 - visual
        : visual;
    final halfItem = width / widget.labels.length / 2;
    final position = width <= halfItem * 2
        ? 0.0
        : ((x.clamp(halfItem, width - halfItem) - halfItem) /
                      (width - 2 * halfItem)) *
                  2 -
              1;
    final alignment = Directionality.of(context) == TextDirection.rtl
        ? -position
        : position;
    // A masked row already paints the selection at the finger. Only an
    // item builder that receives the preview selection needs a new row.
    final needsRebuild =
        !_dragging || (widget.selectionColor == null && _dragIndex != logical);
    // The lens ticks as it slides onto another item.
    if (logical != (_dragIndex ?? widget.selectedIndex)) {
      unawaited(HapticFeedback.selectionClick());
    }
    _dragIndex = logical;
    _dragging = true;
    _slideTarget = null;
    _slide.value = alignment;
    if (needsRebuild) setState(() {});
  }

  /// The pill's velocity for a horizontal finger [velocity] in pixels a
  /// second across a bar [width] wide: [_preview] spreads the travel between
  /// the first and last slot centers over two alignment units.
  double _alignmentVelocity(double velocity, double width) {
    final travel = width * (1 - 1 / widget.labels.length);
    if (travel <= 0) return 0;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return velocity * 2 / travel * (rtl ? -1 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.labels.length;
    if (count == 0) return const SizedBox.shrink();
    final selected = _dragIndex ?? _pressedIndex ?? widget.selectedIndex;
    _followSelection(selected, count);
    final scheme = Theme.of(context).colorScheme;
    final lensEnabled =
        widget.liquidInteraction &&
        (debugSelectionLensSupported ??
            ui.ImageFilter.isShaderFilterSupported) &&
        !MediaQuery.disableAnimationsOf(context) &&
        !(widget.contrastBlocked ?? MediaQuery.highContrastOf(context));
    _lensEnabled = lensEnabled;
    _syncLift();
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final position = _position.drive(
      Animatable<Offset>.fromCallback(
        (value) => Offset(direction * (value + 1) * (count - 1) / 2, 0),
      ),
    );
    final outlines = MornyeTheme.glassOutlinesOf(context);
    final isDark = scheme.brightness == Brightness.dark;
    final resting =
        widget.restingFill ??
        scheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.08);
    BoxDecoration fillAt(double opacity) {
      // A fully lifted lens travels without a fill or shadow.
      if (opacity == 0) return const BoxDecoration();
      return BoxDecoration(
        color: resting.withValues(alpha: resting.a * opacity),
        borderRadius: BorderRadius.circular(_pillRadius),
        border: outlines
            ? Border.all(
                color: scheme.onSurface.withValues(alpha: 0.05 * opacity),
                width: 0.5,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08 * opacity),
            blurRadius: 1,
            offset: const Offset(0, 0.5),
          ),
        ],
      );
    }

    final content = Listener(
      // An accepted drag can end with a PointerCancelEvent. Do not navigate
      // when the OS interrupts the gesture (e.g. opening system controls).
      onPointerDown: (event) {
        if (_activePointer != null) return;
        _activePointer = event.pointer;
        _dragCancelled = false;
        if (!lensEnabled || _pressed) return;
        final box = context.findRenderObject()! as RenderBox;
        final width = box.size.width - widget.padding.horizontal;
        if (width <= 0) return;
        final visual =
            ((event.localPosition.dx - widget.padding.left) / width * count)
                .floor()
                .clamp(0, count - 1);
        setState(() {
          _pressed = true;
          _pressedIndex = Directionality.of(context) == TextDirection.rtl
              ? count - visual - 1
              : visual;
        });
        _syncLift();
      },
      onPointerUp: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        setState(() {
          _pressed = false;
          _pressedIndex = null;
          _dragging = false;
        });
        _syncLift();
      },
      onPointerCancel: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        setState(() {
          _dragCancelled = true;
          _pressed = false;
          _pressedIndex = null;
          _dragging = false;
        });
        _syncLift();
      },
      child: Padding(
        padding: widget.padding,
        child: LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (event) =>
                _preview(event.localPosition.dx, constraints.maxWidth),
            onHorizontalDragUpdate: (event) =>
                _preview(event.localPosition.dx, constraints.maxWidth),
            onHorizontalDragEnd: (details) {
              final index = _dragIndex;
              setState(() {
                _dragIndex = null;
                _dragging = false;
                // The pill leaves the finger at the finger's speed.
                _releaseVelocity = _alignmentVelocity(
                  details.velocity.pixelsPerSecond.dx,
                  constraints.maxWidth,
                );
              });
              if (index != null && !_dragCancelled) widget.onChanged(index);
            },
            onHorizontalDragCancel: () => setState(() {
              _dragIndex = null;
              _dragging = false;
            }),
            child: Stack(
              fit: StackFit.passthrough,
              clipBehavior: Clip.none,
              children: [
                if (selected >= 0 && selected < count)
                  _movingSlot(
                    count,
                    position,
                    AnimatedBuilder(
                      animation: _press,
                      child: widget.refractSelection
                          ? null
                          : DecoratedBox(decoration: fillAt(1)),
                      builder: (context, fill) {
                        final pressProgress = lensEnabled
                            ? _press.value.clamp(0.0, 1.0)
                            : 0.0;
                        // Keep the fading fill on the same outline as the glass.
                        return Transform.scale(
                          scaleX: 1 + _heldWidthGrowth * pressProgress,
                          scaleY: 1 + _heldHeightGrowth * pressProgress,
                          child:
                              fill ??
                              DecoratedBox(
                                decoration: fillAt(1 - pressProgress),
                              ),
                        );
                      },
                    ),
                  ),
                _foreground(
                  selected,
                  count,
                  lensEnabled,
                  _buildItems(selected),
                ),
                // The lens must sample the foreground as well as the page.
                // Below the icons it would look like a rim on a flat backdrop.
                if (lensEnabled &&
                    widget.refractSelection &&
                    selected >= 0 &&
                    selected < count)
                  _interactionLens(count, position),
              ],
            ),
          ),
        ),
      ),
    );
    final interactionBuilder = widget.interactionBuilder;
    if (interactionBuilder == null) return content;
    return AnimatedBuilder(
      animation: _press,
      child: content,
      builder: (context, child) => interactionBuilder(
        context,
        lensEnabled ? _press.value.clamp(0.0, 1.0) : 0.0,
        child!,
      ),
    );
  }

  Widget _buildItems(int selected) {
    // Masked foreground keeps the same icons and labels during a press or
    // drag. Only its shader scope and the lens depend on that animation.
    final itemSelection = widget.selectionColor == null ? selected : null;
    if (_itemsSelected != itemSelection) _items = null;
    _itemsSelected = itemSelection;
    return _items ??= Row(
      key: _foregroundKey,
      children: [
        for (var index = 0; index < widget.labels.length; index++)
          Expanded(
            child: Semantics(
              button: true,
              selected: index == widget.selectedIndex,
              label: widget.labels[index],
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(_pillRadius),
                  // The moving pill supplies press feedback. An ink highlight
                  // would leave a colored patch where the drag started.
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: widget.selectionColor == null
                      ? null
                      : Colors.transparent,
                  onTap: () => widget.onChanged(index),
                  child: ExcludeSemantics(
                    child: _item(context, index, selected),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _item(BuildContext context, int index, int selected) {
    final child = widget.itemBuilder(
      context,
      index,
      widget.selectionColor == null && index == selected,
    );
    return widget.maskItemForeground
        ? MornyeSelectionForeground(child: child)
        : child;
  }

  Widget _foreground(int selected, int count, bool lensEnabled, Widget child) {
    final color = widget.selectionColor;
    if (color == null) return child;
    return _SelectionForegroundScope(
      rowKey: _foregroundKey,
      repaint: _visualChanges,
      rtl: Directionality.of(context) == TextDirection.rtl,
      lensEnabled: lensEnabled,
      readAlignment: () => _alignment.value,
      readPress: () => _press.value,
      count: count,
      program: _maskProgram,
      color: selected >= 0 && selected < count
          ? color
          : color.withValues(alpha: 0),
      child: child,
    );
  }

  Widget _interactionLens(int count, Animation<Offset> position) => _movingSlot(
    count,
    position,
    AnimatedBuilder(
      animation: _press,
      builder: (context, _) {
        final progress = _press.value.clamp(0.0, 1.0);
        if (progress <= 0) return const SizedBox.shrink();
        return Transform.scale(
          scaleX: 1 + _heldWidthGrowth * progress,
          scaleY: 1 + _heldHeightGrowth * progress,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_pillRadius),
            // The held lens lies over its bar's glass and reads it.
            child: GlassBackdropGroup(
              enabled: false,
              child: MornyeLiquidBackdrop(
                borderRadius: BorderRadius.circular(_pillRadius),
                interaction: true,
                progress: progress,
                // A deep bend with colour at its fold, as held glass has.
                refractionDepth: _heldLensDepth,
                refractiveIndex: _heldLensIndex,
                chromaticAberration: _heldLensFringe,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Paint only icons and labels with the sliding selection color. Badge fills
/// and counters can remain outside this widget and retain their own contrast.
class MornyeSelectionForeground extends StatefulWidget {
  const MornyeSelectionForeground({super.key, required this.child});

  final Widget child;

  @override
  State<MornyeSelectionForeground> createState() =>
      _MornyeSelectionForegroundState();
}

class _MornyeSelectionForegroundState extends State<MornyeSelectionForeground> {
  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_SelectionForegroundScope>();
    if (scope == null) return widget.child;
    if (_program != scope.program) {
      _shader?.dispose();
      _program = scope.program;
      _shader = _program?.fragmentShader();
    }
    late Rect local;
    late double width;
    late double rowHeight;
    return RepaintingShaderMask(
      blendMode: BlendMode.srcATop,
      repaint: scope.repaint,
      maskIntersects: (box, bounds) {
        // A transparent srcATop source leaves the foreground unchanged.
        if (scope.color.a == 0) return false;
        final row =
            scope.rowKey.currentContext?.findRenderObject() as RenderBox?;
        if (row == null || !row.hasSize) return false;
        width = row.size.width / scope.count;
        rowHeight = row.size.height;
        final alignment = scope.rtl
            ? -scope.readAlignment()
            : scope.readAlignment();
        final pressProgress = scope.lensEnabled
            ? scope.readPress().clamp(0.0, 1.0)
            : 0.0;
        final scaleX = 1 + _heldWidthGrowth * pressProgress;
        final scaleY = 1 + _heldHeightGrowth * pressProgress;
        final left = (alignment + 1) * (row.size.width - width) / 2;
        final lens = Rect.fromCenter(
          center: Offset(left + width / 2, rowHeight / 2),
          width: width * scaleX,
          height: rowHeight * scaleY,
        );
        // Most labels and icons only move by an offset. Invert a matrix
        // only for transformed foregrounds such as a scaled badge icon.
        final toRow = box.getTransformTo(row);
        final offset = MatrixUtils.getAsTranslation(toRow);
        if (offset != null) {
          local = lens.shift(-offset);
        } else {
          if (toRow.invert() == 0) return false;
          local = MatrixUtils.transformRect(toRow, lens);
        }
        // Keep generous AA room, including inverse foreground scaling.
        final padX = 2 * math.max(1.0, local.width / width);
        final padY = 2 * math.max(1.0, local.height / rowHeight);
        return bounds.right >= local.left - padX &&
            bounds.left <= local.right + padX &&
            // The gradient fallback is vertically unbounded.
            (_shader == null ||
                (bounds.bottom >= local.top - padY &&
                    bounds.top <= local.bottom + padY));
      },
      shaderCallback: (bounds) {
        // Use the same rounded, expanding bounds as the glass, including the
        // inverse scale of each icon. A one-tab rectangular mask cuts through
        // the foreground before it reaches the held lens's curved edge.
        final shader = _shader;
        if (shader != null) {
          shader
            ..setFloat(0, local.left)
            ..setFloat(1, local.top)
            ..setFloat(2, local.width)
            ..setFloat(3, local.height)
            ..setFloat(4, local.width / width)
            ..setFloat(5, local.height / rowHeight)
            ..setFloat(6, math.min(_pillRadius, math.min(width, rowHeight) / 2))
            ..setFloat(7, scope.color.r)
            ..setFloat(8, scope.color.g)
            ..setFloat(9, scope.color.b)
            ..setFloat(10, scope.color.a);
          return shader;
        }
        return ui.Gradient.linear(
          Offset(local.left, 0),
          Offset(local.right, 0),
          [scope.color, scope.color],
          null,
          TileMode.decal,
        );
      },
      child: widget.child,
    );
  }
}

class _SelectionForegroundScope extends InheritedWidget {
  const _SelectionForegroundScope({
    required this.rowKey,
    required this.repaint,
    required this.rtl,
    required this.lensEnabled,
    required this.readAlignment,
    required this.readPress,
    required this.count,
    required this.program,
    required this.color,
    required super.child,
  });

  final GlobalKey rowKey;
  final Listenable repaint;
  final bool rtl;
  final bool lensEnabled;
  final double Function() readAlignment;
  final double Function() readPress;
  final int count;
  final ui.FragmentProgram? program;
  final Color color;

  @override
  bool updateShouldNotify(_SelectionForegroundScope oldWidget) =>
      repaint != oldWidget.repaint ||
      rtl != oldWidget.rtl ||
      lensEnabled != oldWidget.lensEnabled ||
      count != oldWidget.count ||
      program != oldWidget.program ||
      color != oldWidget.color ||
      rowKey != oldWidget.rowKey;
}
