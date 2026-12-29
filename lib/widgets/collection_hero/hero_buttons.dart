import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show mix;
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';

/// A collection's one main action, in the corner cut out of its cover: Play,
/// or Download where nothing can play yet. It fills its box, turns while the
/// collection plays and rolls as the page scrolls it into the bar.
class HeroMainButton extends StatefulWidget {
  const HeroMainButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.playing = false,
    this.progress,
    this.rollWith,
    this.roll,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Turns the soft disc into a rounder square, slowly spinning.
  final bool playing;

  /// From 0 to 1 while the action runs: a ring takes the icon's place on a
  /// round disc.
  final double? progress;

  /// Rolls the disc by [roll], in radians, whenever this tells a change.
  final Listenable? rollWith;
  final ValueGetter<double>? roll;

  @override
  State<HeroMainButton> createState() => _HeroMainButtonState();
}

class _HeroMainButtonState extends State<HeroMainButton>
    with TickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: 0.62,
  );

  late final _shape = AnimationController.unbounded(
    vsync: this,
    value: widget.playing ? 1 : 0,
  );

  /// How far the disc is a plain circle with its ring.
  late final _round = AnimationController.unbounded(
    vsync: this,
    value: widget.progress == null ? 0 : 1,
  );
  late final _done = AnimationController(
    vsync: this,
    value: widget.progress?.clamp(0.0, 1.0) ?? 0,
  );
  final _turn = DecorativePhase(const Duration(seconds: 18));
  bool _animate = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate =
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        TickerMode.valuesOf(context).enabled;
    if (!_animate) {
      if (_shape.isAnimating) _shape.value = widget.playing ? 1 : 0;
      if (_round.isAnimating) _round.value = widget.progress == null ? 0 : 1;
      if (_done.isAnimating) {
        _done.value = widget.progress?.clamp(0.0, 1.0) ?? 0;
      }
    }
    _syncTurn();
  }

  @override
  void didUpdateWidget(HeroMainButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final progress = widget.progress;
    final busyChanged = (oldWidget.progress == null) != (progress == null);
    if (busyChanged) {
      _moveTo(_round, progress == null ? 0 : 1);
      if (progress != null && _animate) _done.value = 0;
    }
    if (progress != null && progress != oldWidget.progress) {
      final value = progress.clamp(0.0, 1.0);
      if (_animate) {
        // Reports come in steps; the ring glides between them.
        _done.animateTo(
          value,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
        );
      } else {
        _done.value = value;
      }
    }
    if (oldWidget.playing != widget.playing) {
      _moveTo(_shape, widget.playing ? 1 : 0);
    }
    if (oldWidget.playing != widget.playing || busyChanged) _syncTurn();
  }

  void _moveTo(AnimationController controller, double to) {
    if (!_animate) {
      controller.value = to;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        MotionPace.spring(_spring),
        controller.value,
        to,
        controller.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _syncTurn() {
    final turns =
        _animate &&
        widget.playing &&
        widget.progress == null &&
        MaterialMotionScope.of(context).atLeast(MaterialMotionTier.high);
    turns ? _turn.start() : _turn.stop();
  }

  @override
  void dispose() {
    _shape.dispose();
    _round.dispose();
    _done.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = widget.progress != null;
    final enabled = widget.onPressed != null || busy;
    final tones = enabled
        ? (scheme.primary, scheme.onPrimary)
        : (
            scheme.surfaceContainerHighest,
            scheme.onSurface.withValues(alpha: 0.38),
          );
    final fade = AppMotion.effects(context, _tonesFade);
    return Tooltip(
      message: widget.label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        value: busy ? '${(widget.progress! * 100).round()}%' : null,
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: ExpressivePressable.tracking(
          enabled: widget.onPressed != null,
          pressedScale: 0.92,
          // A cover's colours can arrive once the button is there. The disc
          // and the glyph take them in step, without building what is between.
          child: TweenAnimationBuilder(
            tween: _TonesTween(tones),
            duration: fade.duration,
            curve: fade.curve,
            builder: (context, tones, child) => CustomPaint(
              painter: _DiscPainter(
                shape: _shape,
                round: _round,
                done: _done,
                turn: _turn,
                scroll: HeroScope.maybeOf(context)?.scroll,
                rollWith: widget.rollWith,
                roll: widget.roll,
                color: tones.$1,
                ink: tones.$2,
              ),
              child: child,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onPressed,
                customBorder: const CircleBorder(),
                splashFactory: NoSplash.splashFactory,
                overlayColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.focused)
                      ? scheme.onPrimary.withValues(alpha: 0.12)
                      : Colors.transparent,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) => Center(
                    child: TweenAnimationBuilder(
                      tween: _TonesTween(tones),
                      duration: fade.duration,
                      curve: fade.curve,
                      builder: (context, tones, _) => GlyphSwap(
                        value: busy ? null : widget.icon,
                        child: busy
                            ? const SizedBox.shrink()
                            : AppIcon(
                                widget.icon,
                                size: constraints.biggest.shortestSide * 0.38,
                                color: tones.$2,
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
}

/// How the buttons of a header take a cover's colours that arrive late.
const _tonesFade = AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut);

/// The disc's colour and the one of what lies on it.
class _TonesTween extends Tween<(Color, Color)> {
  _TonesTween((Color, Color) end) : super(end: end);

  @override
  (Color, Color) lerp(double t) =>
      (Color.lerp(begin!.$1, end!.$1, t)!, Color.lerp(begin!.$2, end!.$2, t)!);
}

class _DiscPainter extends CustomPainter {
  _DiscPainter({
    required this.shape,
    required this.round,
    required this.done,
    required this.turn,
    required this.scroll,
    required this.rollWith,
    required this.roll,
    required this.color,
    required this.ink,
  }) : super(
         repaint: Listenable.merge([
           shape,
           round,
           done,
           turn,
           scroll,
           rollWith,
         ]),
       );

  final Animation<double> shape;
  final Animation<double> round;
  final Animation<double> done;
  final DecorativePhase turn;
  final HeroScroll? scroll;
  final Listenable? rollWith;
  final ValueGetter<double>? roll;
  final Color color;
  final Color ink;

  static final _ring = softPath(
    List<double>.filled(SoftShape.cookie9.radii.length, .96),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final along = shape.value;
    final circle = round.value.clamp(0.0, 1.0);
    final Path path;
    if (circle == 1) {
      path = _ring;
    } else if (circle == 0 && along == 0) {
      path = SoftShape.cookie9.path;
    } else if (circle == 0 && along == 1) {
      path = SoftShape.cookie4.path;
    } else {
      final from = SoftShape.cookie9.radii;
      final to = SoftShape.cookie4.radii;
      path = softPath([
        for (var i = 0; i < from.length; i++)
          mix(mix(from[i], to[i], along), 0.96, circle),
      ]);
    }
    final middle = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawPath(
      placePath(
        path,
        middle.dx,
        middle.dy,
        radius * 1.02,
        turn.value * math.pi * 2 + (scroll?.roll ?? 0) + (roll?.call() ?? 0),
      ),
      Paint()..color = color,
    );
    if (circle == 0) return;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.11
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawCircle(
        middle,
        radius * 0.58,
        stroke..color = ink.withValues(alpha: 0.24 * circle),
      )
      ..drawArc(
        Rect.fromCircle(center: middle, radius: radius * 0.58),
        -math.pi / 2,
        math.max(0.02, done.value) * math.pi * 2,
        false,
        stroke..color = ink.withValues(alpha: circle),
      );
  }

  @override
  bool shouldRepaint(_DiscPainter oldDelegate) =>
      color != oldDelegate.color ||
      ink != oldDelegate.ink ||
      shape != oldDelegate.shape ||
      scroll != oldDelegate.scroll ||
      rollWith != oldDelegate.rollWith;
}

/// One of a collection's other actions, a pill in the row under its cover.
class HeroRowButton extends StatelessWidget {
  const HeroRowButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected,
    this.iconColor,
  });

  static const width = 60.0;
  static const height = 48.0;

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Makes it a toggle, as the heart is.
  final bool? selected;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fade = AppMotion.effects(context, _tonesFade);
    // The songs and the cover's colours can arrive once the button is there.
    return TweenAnimationBuilder(
      tween: _TonesTween(
        onPressed == null
            ? (
                scheme.onSurface.withValues(alpha: 0.12),
                scheme.onSurface.withValues(alpha: 0.38),
              )
            : (scheme.surfaceContainerHigh, iconColor ?? scheme.onSurface),
      ),
      duration: fade.duration,
      curve: fade.curve,
      builder: (context, tones, _) {
        final (fill, ink) = tones;
        final glyph = AppIcon(
          icon,
          size: 24,
          // A toggle's outgoing glyph keeps its own colour while it fades.
          color: selected == null ? null : ink,
        );
        return ExpressiveIconButton(
          icon: selected == null
              ? glyph
              : GlyphSwap(
                  value: selected,
                  kind: selected! ? GlyphSwapKind.love : GlyphSwapKind.settle,
                  child: glyph,
                ),
          tooltip: label,
          onPressed: onPressed,
          selected: selected,
          width: width,
          size: height,
          foregroundColor: ink,
          backgroundColor: fill,
          disabledForegroundColor: ink,
          disabledBackgroundColor: fill,
        );
      },
    );
  }
}

/// The row of a collection's other actions, at the end of its details. A
/// column too narrow for it narrows the buttons, then puts them on two lines.
class HeroActionRow extends StatelessWidget {
  const HeroActionRow({super.key, required this.children});

  final List<Widget> children;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final each =
          (box.maxWidth - _gap * (children.length - 1)) / children.length;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final child in children)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: each < 44 ? HeroRowButton.width : each,
              ),
              child: child,
            ),
        ],
      );
    },
  );
}
