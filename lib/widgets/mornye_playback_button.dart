import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryMouseButton, kTouchSlop;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';

/// A press highlight is settled once it is within a hundredth of its end.
const _pressTolerance = Tolerance(distance: 0.01, velocity: 0.5);

/// The capsule's dark disc darkens over 230 ms while held, as measured.
const _discIn = Duration(milliseconds: 230);

/// How long a [MornyePlaybackButton.pressDim] glyph stays grey from a press.
const _dimTime = Duration(milliseconds: 500);

/// A swapped glyph grows back on this spring, fitted to the reference app.
final _replaceSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 480),
  bounce: 0.38,
);

/// The old glyph shrinks away in 100 ms.
const _replaceOut = Duration(milliseconds: 100);

/// A released skip stretches up to 7.9% taller and settles in 370 ms.
const _skipStretch = 0.079;
const _skipStretchTime = Duration(milliseconds: 370);

/// The press response and advancing skip glyphs used by Mornye's transport.
class MornyePlaybackButton extends StatefulWidget {
  const MornyePlaybackButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
    this.iconSize = 40,
    this.padding = const EdgeInsets.all(8),
    this.loading = false,
    this.pointerPress = false,
    this.pressDiameter = 32,
    this.pressOffset = Offset.zero,
    this.offsetGlyph,
    this.glyphOffset = Offset.zero,
    this.animateSwap = true,
    this.pressDim = 0,
    this.pressCompletes = false,
    this.pressRelease,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;
  final double iconSize;
  final EdgeInsetsGeometry padding;
  final bool loading;

  /// The desktop capsule's press: a dark disc fades in under the glyph,
  /// which shrinks to 90%, and a new glyph grows in with a bounce. The
  /// button shows no tooltip, as the reference app's capsule; [tooltip]
  /// still names it to screen readers.
  final bool pointerPress;

  /// Diameter of the [pointerPress] disc, centered on the button.
  final double pressDiameter;

  /// How far the [pointerPress] disc's center sits from the button's.
  final Offset pressOffset;

  /// A [pointerPress] glyph drawn [glyphOffset] off center, which it keeps
  /// through a swap; null offsets every glyph.
  final IconData? offsetGlyph;

  final Offset glyphOffset;

  /// False swaps a [pointerPress] glyph at once, for a level such as volume.
  final bool animateSwap;

  /// How far a [pointerPress] glyph fades from a press, from 0 to 1.
  final double pressDim;

  /// A quick click still darkens the [pointerPress] disc fully before it
  /// leaves.
  final bool pressCompletes;

  /// How long a [pointerPress] disc takes to leave; null leaves sooner the
  /// lighter it is.
  final Duration? pressRelease;

  @override
  State<MornyePlaybackButton> createState() => _MornyePlaybackButtonState();
}

class _MornyePlaybackButtonState extends State<MornyePlaybackButton>
    with TickerProviderStateMixin {
  final _states = WidgetStatesController();

  /// The press highlight: the touch highlight comes in on the fast effects
  /// spring and leaves on the slower one, as a touch highlight lingers; the
  /// capsule's disc fades on measured timings. Each starts from the
  /// highlight on screen.
  late final _press = AnimationController(vsync: this);

  /// One advance of the skip glyph, on the fast spring.
  late final _skip = AnimationController(
    vsync: this,
    duration: MornyeMotion.fast.duration,
  );

  /// A skip pressed during an advance runs one more once it ends, so the
  /// glyph never jumps back to its start.
  bool _skipAgain = false;

  /// The share of [pressDim] the glyph shows now.
  double _dim = 0;
  Timer? _dimTimer;

  /// A capsule press dragged off the button: its click is cancelled, but the
  /// reference app still acts on the release.
  Offset? _pressAt;
  bool _draggedOff = false;

  /// The capsule skip's stretch after a release.
  late final _stretch = AnimationController(
    vsync: this,
    duration: MotionPace.duration(_skipStretchTime),
  );

  late final _replaceCurve = SpringCurve.of(MotionPace.spring(_replaceSpring));

  bool get _isSkip =>
      widget.icon == CupertinoIcons.forward_fill ||
      widget.icon == CupertinoIcons.backward_fill;

  @override
  void initState() {
    super.initState();
    _states.addListener(_updatePress);
    _press.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          !_states.value.contains(WidgetState.pressed)) {
        _pressOut();
      }
    });
    _skip.addStatusListener((status) {
      if (status == AnimationStatus.completed && _skipAgain) {
        _skipAgain = false;
        // The glyph ends where it starts, so the next advance is seamless.
        _skip.forward(from: 0);
      }
    });
  }

  void _pressIn() {
    if (_press.isCompleted ||
        (_press.isAnimating && _press.status == AnimationStatus.forward)) {
      return;
    }
    if (widget.pointerPress) {
      _press.animateTo(
        1,
        duration: MotionPace.duration(_discIn),
        curve: Curves.decelerate,
      );
      return;
    }
    _press.animateWith(
      SpringSimulation(
        MornyeMotion.effectsFastSpring,
        _press.value,
        1,
        0,
        tolerance: _pressTolerance,
        snapToEnd: true,
      ),
    );
  }

  void _pressOut() {
    if (widget.pointerPress) {
      // The status listener leaves once the darkening disc is full.
      if (widget.pressCompletes &&
          _press.isAnimating &&
          _press.status == AnimationStatus.forward) {
        return;
      }
      // A lighter disc leaves sooner: 220 ms from full, 150 from a third.
      final ms = 120 + 100 * _press.value;
      _press.animateBack(
        0,
        duration: MotionPace.duration(
          widget.pressRelease ?? Duration(milliseconds: ms.round()),
        ),
      );
      return;
    }
    _press.animateBackWith(
      SpringSimulation(
        MornyeMotion.effectsSpring,
        _press.value,
        0,
        0,
        tolerance: _pressTolerance,
        snapToEnd: true,
      ),
    );
  }

  void _advanceSkip() {
    if (_skip.isAnimating) {
      _skipAgain = true;
    } else {
      _skip.forward(from: 0);
    }
  }

  void _updatePress() {
    final pressed = _states.value.contains(WidgetState.pressed);
    if (widget.pointerPress && widget.pressDim > 0) _updateDim(pressed);
    if (pressed) {
      _pressIn();
    } else if (_press.isCompleted ||
        (widget.pointerPress && _press.value > 0)) {
      _pressOut();
    }
    // A quick touch tap still finishes its fade-in before fading back out;
    // the capsule's disc leaves from wherever it is.
  }

  /// Measured on the reference's speaker: the glyph greys at once for half
  /// a second from the press, then nearly clears while still held.
  void _updateDim(bool pressed) {
    if (pressed && _dim < 1) {
      _dimTimer?.cancel();
      _dimTimer = Timer(MotionPace.duration(_dimTime), () {
        if (!mounted) return;
        final held = _states.value.contains(WidgetState.pressed);
        setState(() => _dim = held ? 0.25 : 0);
      });
      setState(() => _dim = 1);
    } else if (!pressed && !(_dimTimer?.isActive ?? false) && _dim > 0) {
      setState(() => _dim = 0);
    }
  }

  void _pointerPressed(bool reduceMotion) {
    if (_isSkip) {
      // A released skip drops its disc and press at once, then stretches.
      _press.value = 0;
      if (!reduceMotion) _stretch.forward(from: 0);
    } else if (_press.value == 0) {
      // A key press has no pointer press to show, so it flashes the disc.
      _pressIn();
    }
  }

  @override
  void dispose() {
    _dimTimer?.cancel();
    _states.removeListener(_updatePress);
    _states.dispose();
    _press.dispose();
    _skip.dispose();
    _stretch.dispose();
    super.dispose();
  }

  /// The skip's stretch: up to its peak in the first fifth, then down.
  double get _stretchAmount {
    if (!_stretch.isAnimating) return 0;
    final t = _stretch.value;
    return t < 0.18 ? 0.78 + 0.22 * t / 0.18 : 1 - (t - 0.18) / 0.82;
  }

  /// The capsule's glyph: shrinks while held, and a new glyph grows in from
  /// nothing on a bouncy spring after the old one shrinks away.
  Widget _pointerGlyph(bool reduceMotion) {
    final icon = Icon(widget.icon);
    final current = widget.loading
        ? const Center(child: AppLoadingIndicator(size: 32, strokeWidth: 3))
        : KeyedSubtree(
            key: ValueKey(widget.icon),
            child:
                widget.glyphOffset != Offset.zero &&
                    (widget.offsetGlyph == null ||
                        widget.icon == widget.offsetGlyph)
                ? Transform.translate(offset: widget.glyphOffset, child: icon)
                : icon,
          );
    final crossfade = MornyeMotion.effects;
    final glyph = SizedBox.square(
      dimension: widget.iconSize,
      child: !widget.animateSwap
          ? current
          : reduceMotion
          ? AnimatedSwitcher(
              duration: crossfade.duration,
              switchInCurve: crossfade.curve,
              switchOutCurve: crossfade.leaving,
              child: current,
            )
          : AnimatedSwitcher(
              duration: _replaceCurve.duration,
              reverseDuration: MotionPace.duration(_replaceOut),
              transitionBuilder: (child, animation) => AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, child) {
                  final leaving = animation.status == AnimationStatus.reverse;
                  final scale = leaving
                      ? animation.value
                      : _replaceCurve.transform(animation.value);
                  return Opacity(
                    opacity: scale.clamp(0.0, 1.0),
                    child: Transform.scale(scale: scale, child: child),
                  );
                },
              ),
              child: current,
            ),
    );
    if (reduceMotion) return glyph;
    return AnimatedBuilder(
      animation: Listenable.merge([_press, _stretch]),
      child: glyph,
      builder: (context, child) {
        final scale = 1 - 0.1 * _press.value;
        final stretch = 1 + _skipStretch * _stretchAmount;
        final transformed = Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(scale, scale * stretch, 1),
          child: child,
        );
        if (widget.pressDim == 0) return transformed;
        return Opacity(opacity: 1 - widget.pressDim * _dim, child: transformed);
      },
    );
  }

  Widget _skipGlyph(bool reduceMotion) => AnimatedBuilder(
    animation: _skip,
    builder: (context, _) {
      if (!_skip.isAnimating || reduceMotion) return Icon(widget.icon);
      final progress = MornyeMotion.fast.curve.transform(_skip.value);
      final size = widget.iconSize;
      Widget triangle(double position, double scale) => Positioned(
        left: size * (position - 0.26),
        top: 0,
        width: size * 0.52,
        height: size,
        child: Transform.scale(
          scale: scale,
          child: const FittedBox(
            fit: BoxFit.fill,
            child: Icon(CupertinoIcons.play_fill),
          ),
        ),
      );
      return Transform.flip(
        flipX: widget.icon == CupertinoIcons.backward_fill,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            triangle(0.25, progress),
            triangle(0.25 + progress * 0.5, 1),
            triangle(0.75, 1 - progress),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final pointerPress = widget.pointerPress;
    // The glyph's press scale is a small control moving, on the fast
    // spring; its dim and the loading crossfade are fades, which Reduce
    // Motion keeps.
    final scale = reduceMotion
        ? const AppMotionSpec(Duration.zero, Curves.linear)
        : MornyeMotion.fast;
    final dim = MornyeMotion.effectsFast;
    final crossfade = MornyeMotion.effects;
    final enabled = widget.onPressed != null && !widget.loading;
    final button = IconButton(
      statesController: _states,
      tooltip: pointerPress ? null : widget.tooltip,
      color: widget.color,
      iconSize: widget.iconSize,
      padding: widget.padding,
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(CircleBorder()),
        splashFactory: NoSplash.splashFactory,
        // The capsule's buttons show nothing under the pointer alone.
        overlayColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.focused) ||
                  (states.contains(WidgetState.hovered) && !pointerPress)
              ? widget.color.withValues(alpha: 0.08)
              : Colors.transparent;
        }),
      ),
      onPressed: enabled
          ? () {
              if (pointerPress) {
                _pointerPressed(reduceMotion);
              } else {
                _pressIn();
                if (_isSkip && !reduceMotion) _advanceSkip();
              }
              widget.onPressed!();
            }
          : null,
      icon: pointerPress
          ? _pointerGlyph(reduceMotion)
          : ValueListenableBuilder<Set<WidgetState>>(
              valueListenable: _states,
              builder: (context, states, _) {
                final pressed = states.contains(WidgetState.pressed);
                return AnimatedScale(
                  scale: !pressed || reduceMotion ? 1 : 0.95,
                  duration: scale.duration,
                  curve: scale.curve,
                  child: AnimatedOpacity(
                    opacity: pressed ? 0.72 : 1,
                    duration: dim.duration,
                    curve: dim.curve,
                    child: SizedBox.square(
                      dimension: widget.iconSize,
                      child: AnimatedSwitcher(
                        duration: crossfade.duration,
                        switchInCurve: crossfade.curve,
                        switchOutCurve: crossfade.leaving,
                        child: widget.loading
                            ? const Center(
                                child: AppLoadingIndicator(
                                  size: 32,
                                  strokeWidth: 3,
                                ),
                              )
                            : KeyedSubtree(
                                key: ValueKey(widget.icon),
                                child: _isSkip
                                    ? _skipGlyph(reduceMotion)
                                    : Icon(widget.icon),
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
    final pressed = AnimatedBuilder(
      animation: _press,
      child: pointerPress && enabled
          ? Listener(
              onPointerDown: (event) {
                final primary =
                    event.kind == PointerDeviceKind.mouse &&
                    event.buttons == kPrimaryMouseButton;
                _pressAt = primary ? event.position : null;
                _draggedOff = false;
              },
              onPointerMove: (event) {
                final start = _pressAt;
                // Past the click's slop the button's tap is cancelled.
                if (start != null &&
                    (event.position - start).distance > kTouchSlop) {
                  _draggedOff = true;
                }
              },
              onPointerUp: (_) {
                if (_draggedOff) {
                  _pointerPressed(reduceMotion);
                  widget.onPressed!();
                }
                _pressAt = null;
                _draggedOff = false;
              },
              onPointerCancel: (_) {
                _pressAt = null;
                _draggedOff = false;
              },
              child: button,
            )
          : button,
      builder: (context, child) {
        if (!pointerPress) {
          return DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.14 * _press.value),
            ),
            child: child,
          );
        }
        // A dark disc of a fixed size, 49% black on the dark capsule. The
        // light one's shade is a guess: it was never measured.
        final dark = Theme.of(context).brightness == Brightness.dark;
        final shade = (dark ? 0.49 : 0.1) * _press.value;
        final diameter = widget.pressDiameter;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              // Tight, so a disc smaller than the button keeps its size.
              child: OverflowBox(
                minWidth: diameter,
                maxWidth: diameter,
                minHeight: diameter,
                maxHeight: diameter,
                child: Transform.translate(
                  offset: widget.pressOffset,
                  child: SizedBox.square(
                    key: const ValueKey('mornye-playback-press-disc'),
                    dimension: diameter,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: shade),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            child!,
          ],
        );
      },
    );
    if (!pointerPress) return pressed;
    return MergeSemantics(
      child: Semantics(label: widget.tooltip, child: pressed),
    );
  }
}
