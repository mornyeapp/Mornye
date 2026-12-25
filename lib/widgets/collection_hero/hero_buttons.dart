import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show mix;
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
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
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Turns the soft disc into a rounder square, slowly spinning.
  final bool playing;

  @override
  State<HeroMainButton> createState() => _HeroMainButtonState();
}

class _HeroMainButtonState extends State<HeroMainButton>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: 0.62,
  );

  late final _shape = AnimationController.unbounded(
    vsync: this,
    value: widget.playing ? 1 : 0,
  );
  final _turn = DecorativePhase(const Duration(seconds: 18));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTurn();
  }

  @override
  void didUpdateWidget(HeroMainButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    final to = widget.playing ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shape.value = to;
    } else {
      _shape.animateWith(
        SpringSimulation(
          MotionPace.spring(_spring),
          _shape.value,
          to,
          _shape.velocity,
          snapToEnd: true,
        ),
      );
    }
    _syncTurn();
  }

  void _syncTurn() {
    final turns =
        widget.playing &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    turns ? _turn.start() : _turn.stop();
  }

  @override
  void dispose() {
    _shape.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final ink = enabled
        ? scheme.onPrimary
        : scheme.onSurface.withValues(alpha: 0.38);
    return Tooltip(
      message: widget.label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: ExpressivePressable.tracking(
          enabled: enabled,
          pressedScale: 0.92,
          child: CustomPaint(
            painter: _DiscPainter(
              shape: _shape,
              turn: _turn,
              scroll: HeroScope.maybeOf(context)?.scroll,
              color: enabled ? scheme.primary : scheme.surfaceContainerHighest,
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
                    child: GlyphSwap(
                      value: widget.icon,
                      child: AppIcon(
                        widget.icon,
                        size: constraints.biggest.shortestSide * 0.38,
                        color: ink,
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

class _DiscPainter extends CustomPainter {
  _DiscPainter({
    required this.shape,
    required this.turn,
    required this.scroll,
    required this.color,
  }) : super(repaint: Listenable.merge([shape, turn, scroll]));

  final Animation<double> shape;
  final DecorativePhase turn;
  final HeroScroll? scroll;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final along = shape.value;
    final Path path;
    if (along == 0) {
      path = SoftShape.cookie9.path;
    } else if (along == 1) {
      path = SoftShape.cookie4.path;
    } else {
      final from = SoftShape.cookie9.radii;
      final to = SoftShape.cookie4.radii;
      path = softPath([
        for (var i = 0; i < from.length; i++) mix(from[i], to[i], along),
      ]);
    }
    canvas.drawPath(
      placePath(
        path,
        size.width / 2,
        size.height / 2,
        size.shortestSide / 2 * 1.02,
        turn.value * math.pi * 2 + (scroll?.roll ?? 0),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_DiscPainter oldDelegate) =>
      color != oldDelegate.color ||
      shape != oldDelegate.shape ||
      scroll != oldDelegate.scroll;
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
    final ink = iconColor ?? scheme.onSurface;
    final glyph = AppIcon(
      icon,
      size: 24,
      // A toggle's outgoing glyph keeps its own colour while it fades.
      color: selected == null
          ? null
          : onPressed == null
          ? scheme.onSurface.withValues(alpha: 0.38)
          : ink,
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
      backgroundColor: scheme.surfaceContainerHigh,
    );
  }
}

/// The row of a collection's other actions, at the end of its details.
class HeroActionRow extends StatelessWidget {
  const HeroActionRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: children);
}
