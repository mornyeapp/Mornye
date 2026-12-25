import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_tone.dart';

/// What the one button of a sleeve does now.
enum SleeveAction {
  get(Icons.download_outlined),
  waiting(Icons.schedule),
  loading(Icons.close),
  retry(Icons.refresh),
  play(Icons.play_arrow),
  pause(Icons.pause),
  open(Icons.arrow_forward);

  const SleeveAction(this.icon);

  final IconData icon;

  /// Whether the song is on its way, and a press calls it off.
  bool get busy => this == waiting || this == loading;
}

const double sleeveRoundButton = 48;
const double sleeveWideButton = 56;

/// The button of a closed sleeve.
class SleeveRoundButton extends StatelessWidget {
  const SleeveRoundButton({
    super.key,
    required this.tone,
    required this.action,
    required this.label,
    required this.onPressed,
    this.progress = 0,
    this.strong = false,
    this.quiet = false,
    this.working = false,
    this.size = sleeveRoundButton,
  });

  final SleeveTone tone;
  final SleeveAction action;

  /// What a press does, for the tooltip and a screen reader.
  final String label;
  final VoidCallback? onPressed;
  final double progress;

  /// In the sleeve's strongest colour, as while a stroke takes the sleeve.
  final bool strong;

  /// At rest whatever [action] is, beside a stronger button.
  final bool quiet;

  /// Whether what it asked for has not started yet.
  final bool working;
  final double size;

  @override
  Widget build(BuildContext context) {
    final lit =
        strong ||
        !quiet && (action == SleeveAction.play || action == SleeveAction.pause);
    final ink = lit ? tone.onStrong : tone.ink;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: SizedBox.square(
          dimension: size,
          child: _ColorFollow(
            color: lit ? tone.strong : tone.quiet,
            builder: (color) => ExpressivePressable(
              color: color,
              shape: const StadiumBorder(),
              pressedShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(size * .3),
              ),
              onTap: onPressed,
              child: Center(
                child: GlyphSwap(
                  value: (action, working),
                  child: working
                      ? AppLoadingIndicator(size: size / 2, color: ink)
                      : action == SleeveAction.loading
                      ? Text(
                          '${(progress * 100).round()}',
                          maxLines: 1,
                          textScaler: TextScaler.noScaling,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: ink,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        )
                      : Icon(action.icon, size: size / 2, color: ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The button of the open sleeve, with what it does in words. It fills while
/// the song comes in, and [menu] joins its end while there is a choice.
class SleevePillButton extends StatelessWidget {
  const SleevePillButton({
    super.key,
    required this.tone,
    required this.action,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.progress = 0,
    this.menu,
  });

  final SleeveTone tone;
  final SleeveAction action;
  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final double progress;
  final SleevePillMenu? menu;

  @override
  Widget build(BuildContext context) {
    final menu = this.menu;
    final height = math.max(
      sleeveWideButton,
      MediaQuery.textScalerOf(context).scale(20) + 24,
    );
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget face(Color fill, Color ink) => ColoredBox(
      color: fill,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 24, 0),
        child: Center(
          widthFactor: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              GlyphSwap(
                value: action,
                child: Icon(action.icon, size: 22, color: ink),
              ),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style?.copyWith(color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    const round = Radius.circular(sleeveWideButton);
    const joined = Radius.circular(12);
    final button = Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: SizedBox(
        height: height,
        child: ExpressivePressable(
          color: action.busy ? tone.quiet : tone.strong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadiusDirectional.horizontal(
              start: round,
              end: menu == null ? round : joined,
            ).resolve(Directionality.of(context)),
          ),
          pressedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 148),
            child: action == SleeveAction.loading
                ? Stack(
                    fit: StackFit.passthrough,
                    children: [
                      face(tone.quiet, tone.ink),
                      Positioned.fill(
                        child: SleeveFill(
                          value: progress,
                          wave: 5,
                          child: face(tone.strong, tone.onStrong),
                        ),
                      ),
                    ],
                  )
                : action.busy
                ? face(tone.quiet, tone.ink)
                : face(tone.strong, tone.onStrong),
          ),
        ),
      ),
    );
    if (menu == null) return button;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Flexible(child: button),
        Semantics(
          button: true,
          label: menu.semanticLabel,
          excludeSemantics: true,
          onTap: menu.onPressed,
          child: SizedBox(
            height: height,
            child: ExpressivePressable(
              color: tone.strong,
              shape: RoundedRectangleBorder(
                borderRadius: const BorderRadiusDirectional.horizontal(
                  start: joined,
                  end: round,
                ).resolve(Directionality.of(context)),
              ),
              pressedShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              onTap: menu.onPressed,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 12, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (menu.label.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 88),
                        child: Text(
                          menu.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: tone.onStrong,
                              ),
                        ),
                      ),
                    Icon(Icons.expand_more, size: 20, color: tone.onStrong),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class SleevePillMenu {
  const SleevePillMenu({
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
  });

  /// The choice that stands, or empty for the arrow alone.
  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;
}

class _ColorFollow extends StatelessWidget {
  const _ColorFollow({required this.color, required this.builder});

  final Color color;
  final Widget Function(Color color) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: color),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : MotionPace.duration(const Duration(milliseconds: 180)),
    builder: (context, color, _) => builder(color!),
  );
}

/// Shows as much of [child] as [value] says, from the start of a row or from
/// the foot of a column. The edge runs in waves until all of it shows.
class SleeveFill extends StatefulWidget {
  const SleeveFill({
    super.key,
    required this.value,
    required this.child,
    this.axis = Axis.horizontal,
    this.wave = 7,
  });

  final double value;
  final Axis axis;

  /// How far the edge swings.
  final double wave;
  final Widget child;

  @override
  State<SleeveFill> createState() => _SleeveFillState();
}

class _SleeveFillState extends State<SleeveFill> with TickerProviderStateMixin {
  late final _value = AnimationController(vsync: this, value: widget.value);
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _wave.stop();
    } else if (!_wave.isAnimating) {
      unawaited(_wave.repeat());
    }
  }

  @override
  void didUpdateWidget(SleeveFill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _value.value = widget.value;
    } else {
      // Reports come a few times a second; the fill glides between them.
      unawaited(
        _value.animateTo(
          widget.value,
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  void dispose() {
    _value.dispose();
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipPath(
    clipper: _FillClipper(
      value: _value,
      phase: _wave,
      axis: widget.axis,
      swing: widget.wave,
      ltr: Directionality.of(context) == TextDirection.ltr,
    ),
    child: widget.child,
  );
}

class _FillClipper extends CustomClipper<Path> {
  _FillClipper({
    required this.value,
    required this.phase,
    required this.axis,
    required this.swing,
    required this.ltr,
  }) : super(reclip: Listenable.merge([value, phase]));

  final Animation<double> value;
  final Animation<double> phase;
  final Axis axis;
  final double swing;
  final bool ltr;

  @override
  Path getClip(Size size) {
    final path = Path();
    final v = value.value.clamp(0.0, 1.0);
    if (v <= 0) return path;
    if (v >= 1) return path..addRect(Offset.zero & size);
    final row = axis == Axis.horizontal;
    final across = row ? size.height : size.width;
    final along = (row ? size.width : size.height) * v;
    // The first and last of it have no room to swing.
    final swing = this.swing * math.min(1, math.min(v, 1 - v) * 12);
    Offset at(double t) {
      final edge =
          along +
          swing * math.sin(t / 26 * math.pi + phase.value * 2 * math.pi);
      return row
          ? Offset(ltr ? edge : size.width - edge, t)
          : Offset(t, size.height - edge);
    }

    final from = row ? Offset(ltr ? 0 : size.width, 0) : Offset(0, size.height);
    path.moveTo(from.dx, from.dy);
    for (var t = 0.0; t < across; t += 4) {
      final p = at(t);
      path.lineTo(p.dx, p.dy);
    }
    final end = at(across);
    path.lineTo(end.dx, end.dy);
    row
        ? path.lineTo(from.dx, size.height)
        : path.lineTo(size.width, size.height);
    return path..close();
  }

  @override
  bool shouldReclip(_FillClipper oldClipper) =>
      axis != oldClipper.axis || ltr != oldClipper.ltr;
}
