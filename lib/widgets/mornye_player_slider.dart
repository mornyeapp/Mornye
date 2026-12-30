import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, computeHitSlop, kLongPressTimeout, kTouchSlop;
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/motion/repaint_on_change.dart';

/// How a finger holds a [MornyePlayerSlider]: [held] runs from 0 at rest to
/// 1, and [pull] is how far the track is stretched past an end, in pixels,
/// negative to the left.
typedef MornyeSliderTouch = ({double held, double pull});

/// A continuous player track with no thumb in either gesture state, or with
/// a pill [knob]. Under a finger the plain track swells and brightens, and
/// stretches like rubber when it is pulled past an end.
class MornyePlayerSlider extends StatefulWidget {
  static const horizontalInset = 8.0;
  static const restingTouch = (held: 0.0, pull: 0.0);

  const MornyePlayerSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.max = 1,
    this.activeColor = Colors.white,
    this.inactiveColor = const Color(0x2EFFFFFF),
    this.onChangeStart,
    this.onChangeEnd,
    this.onChangeCancel,
    this.label,
    this.trackHeight = 6,
    this.height = 44,
    this.inset = horizontalInset,
    this.knob,
    this.knobColor = Colors.white,
    this.touch,
  });

  /// A pill drawn at the value, as on a desktop volume slider. Its center
  /// travels half its width inside the track's ends.
  final Size? knob;
  final Color knobColor;

  /// The track thickness; the desktop capsule uses a hairline.
  final double trackHeight;

  /// The touch band around the track.
  final double height;

  /// Horizontal padding before and after the track.
  final double inset;

  /// Told how the finger holds the track, for what stands beside it.
  final ValueNotifier<MornyeSliderTouch>? touch;

  final double value;
  final double max;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  /// Given, a drag on a phone or tablet moves the value from where it is
  /// instead of to the finger. A quick tap still jumps there, and a finger
  /// that rested or was taken by the page calls this, not [onChangeEnd].
  final VoidCallback? onChangeCancel;
  final String? label;

  @override
  State<MornyePlayerSlider> createState() => _MornyePlayerSliderState();
}

class _MornyePlayerSliderState extends State<MornyePlayerSlider>
    with TickerProviderStateMixin {
  /// The farthest an end follows the finger.
  static const _maxPull = 24.0;

  late final _hold = AnimationController.unbounded(vsync: this)
    ..addListener(_report);
  late final _pull = AnimationController.unbounded(vsync: this)
    ..addListener(_report);
  late final _motion = Listenable.merge([_hold, _pull]);

  int? _pointer;
  Offset _down = Offset.zero;

  /// Since when the pointer is down, and where on the track it is.
  Duration _downAt = Duration.zero;
  double _x = 0;

  /// A mouse on a tablet moves the value without the finger's motion.
  bool _finger = false;

  /// Whether the slider took the finger, not a drag of the page around it.
  bool _sliding = false;
  bool _atEnd = false;

  /// How far the pointer is from the value a drag moves from its place.
  double _grip = 0;
  double _from = 0;
  bool _moved = false;

  /// Whether the pointer went too far for a tap, and whether it was one.
  bool _strayed = false;
  bool _tapped = false;

  /// Pointer sliders keep their measured look and take no finger's motion.
  bool get _answersTouch => !isDesktopPlatform && widget.knob == null;

  bool get _slidesFromValue => _answersTouch && widget.onChangeCancel != null;

  bool _isEnd(double value) => value <= 0 || value >= widget.max;

  double get _length => context.size!.width - 2 * widget.inset;

  double _mirrored(double share) =>
      Directionality.of(context) == TextDirection.rtl ? 1 - share : share;

  double _placeOf(double value) =>
      widget.inset + _length * _mirrored(value / widget.max);

  double _valueAt(double x) =>
      _mirrored(((x - widget.inset) / _length).clamp(0, 1)) * widget.max;

  void _report() =>
      widget.touch?.value = (held: _hold.value, pull: _pull.value);

  void _spring(
    AnimationController controller,
    SpringDescription spring,
    double target,
  ) => unawaited(
    controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        controller.velocity,
        snapToEnd: true,
      ),
    ),
  );

  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _down = event.position;
    _downAt = event.timeStamp;
    _x = event.localPosition.dx;
    _grip = 0;
    _strayed = false;
    _tapped = false;
    _sliding = false;
    _atEnd = _isEnd(widget.value);
    _finger =
        event.kind != PointerDeviceKind.mouse &&
        event.kind != PointerDeviceKind.trackpad;
    if (_finger) _spring(_hold, MornyeMotion.glassPressSpring, 1);
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _x = event.localPosition.dx;
    final moved = event.position - _down;
    // The slider takes a drag past this distance, and counts from there.
    if (!_strayed &&
        moved.dx.abs() >
            computeHitSlop(event.kind, MediaQuery.gestureSettingsOf(context))) {
      _strayed = true;
      if (_sliding && _slidesFromValue) _grip = _x - _placeOf(_from);
    }
    if (!_sliding) {
      if (moved.dy.abs() > math.max(kTouchSlop, moved.dx.abs())) _release();
      return;
    }
    if (!_finger || MediaQuery.disableAnimationsOf(context)) return;
    final along = _x - _grip - widget.inset;
    final past = along - along.clamp(0, _length);
    // Rubber: half the finger's way at first, never past [_maxPull].
    final pulled = _maxPull * (1 - 1 / (past.abs() * 0.5 / _maxPull + 1));
    final next = past.isNegative ? -pulled : pulled;
    if (_pull.isAnimating || next != _pull.value) _pull.value = next;
  }

  void _pointerGone(PointerEvent event) {
    if (event.pointer != _pointer) return;
    // Slider also ends an accepted drag on PointerCancel. Discard its
    // preview just as we would a touch taken by the page.
    if (event is PointerCancelEvent) _moved = false;
    _tapped =
        event is PointerUpEvent &&
        !_strayed &&
        event.timeStamp - _downAt < kLongPressTimeout;
    _release();
  }

  void _release() {
    if (_pointer == null) return;
    _pointer = null;
    _sliding = false;
    if (!_finger) return;
    _spring(_hold, MornyeMotion.snappySpring, 0);
    if (_pull.value != 0) _spring(_pull, MornyeMotion.landingSpring, 0);
  }

  void _changeStart(double value) {
    _sliding = true;
    _from = value;
    _moved = false;
    if (_slidesFromValue) _grip = _x - _placeOf(value);
    widget.onChangeStart?.call(value);
  }

  void _changed(double value) {
    final end = _isEnd(value);
    if (end && !_atEnd && _finger && _pointer != null) {
      unawaited(HapticFeedback.lightImpact());
    }
    _atEnd = end;
    if (value != _from) _moved = true;
    // The slider's own slop may have kept part of the way.
    if (_slidesFromValue && !end) _grip = _x - _placeOf(value);
    widget.onChanged(value);
  }

  void _changeEnd(double value) {
    _release();
    var chosen = value;
    if (_slidesFromValue) {
      if (_tapped) {
        _tapped = false;
        chosen = _valueAt(_x);
        widget.onChanged(chosen);
      } else if (!_moved) {
        widget.onChangeCancel!();
        return;
      }
    }
    widget.onChangeEnd?.call(chosen);
  }

  @override
  void dispose() {
    _hold.dispose();
    _pull.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_answersTouch) {
      final knob = widget.knob;
      return _slider(
        context,
        shape: knob == null
            ? const RoundedRectSliderTrackShape()
            : MornyeKnobTrack(knob.width / 2),
        active: widget.activeColor,
      );
    }
    final shape = _HeldTrack(
      hold: _hold,
      stretch: _pull,
      still: MediaQuery.disableAnimationsOf(context),
      active: widget.activeColor,
      widen: math.min(widget.inset, MornyePlayerSlider.horizontalInset),
    );
    return Listener(
      onPointerDown: _pointerDown,
      onPointerMove: _pointerMove,
      onPointerUp: _pointerGone,
      onPointerCancel: _pointerGone,
      child: RepaintOnChange(
        repaint: _motion,
        // With a value bubble the framework also uses the active color
        // outside the track. Only that case needs the spring in build.
        child: widget.label == null
            ? _slider(context, shape: shape, active: widget.activeColor)
            : AnimatedBuilder(
                animation: _hold,
                builder: (context, _) =>
                    _slider(context, shape: shape, active: shape.fill),
              ),
      ),
    );
  }

  Widget _slider(
    BuildContext context, {
    required SliderTrackShape shape,
    required Color active,
  }) {
    final knob = widget.knob;
    return SizedBox(
      height: widget.height,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: widget.trackHeight,
          trackGap: 0,
          trackShape: shape,
          thumbShape: knob == null
              ? SliderComponentShape.noThumb
              : MornyePillThumb(knob, widget.knobColor),
          overlayShape: SliderComponentShape.noOverlay,
          showValueIndicator: widget.label == null
              ? ShowValueIndicator.never
              : ShowValueIndicator.onDrag,
        ),
        child: Slider(
          label: widget.label,
          padding: EdgeInsets.symmetric(
            horizontal: knob == null ? widget.inset : 0,
          ),
          value: widget.value,
          max: widget.max,
          activeColor: active,
          inactiveColor: widget.inactiveColor,
          onChanged: _changed,
          onChangeStart: _changeStart,
          onChangeEnd: _changeEnd,
          allowedInteraction: _slidesFromValue
              ? SliderInteraction.slideOnly
              : null,
        ),
      ),
    );
  }
}

/// One capsule filled up to the value with a straight edge. [hold] swells it
/// into the space around it and [stretch] pulls it past an end. Both only
/// paint, so a finger's place on the track keeps its meaning.
class _HeldTrack extends SliderTrackShape with BaseSliderTrackShape {
  const _HeldTrack({
    required this.hold,
    required this.stretch,
    required this.still,
    required this.active,
    required this.widen,
  });

  final Animation<double> hold;
  final Animation<double> stretch;
  final bool still;
  final Color active;

  Color get fill =>
      Color.lerp(active, active.withValues(alpha: 1), hold.value.clamp(0, 1))!;

  /// How much longer the held track is at either end.
  final double widen;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final rest = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    if (rest.isEmpty) return;
    final held = still ? 0.0 : hold.value;
    final pull = still ? 0.0 : stretch.value;
    // The pulled end follows whole, the other a quarter, and the capsule
    // thins as it lengthens.
    final height =
        (rest.height + 1) * (1 + 0.85 * held) * (1 - pull.abs() / 130);
    final track = Rect.fromLTRB(
      rest.left - widen * held + (pull < 0 ? pull : pull / 4),
      rest.center.dy - height / 2,
      rest.right + widen * held + (pull > 0 ? pull : pull / 4),
      rest.center.dy + height / 2,
    );
    final value = (thumbCenter.dx - rest.left) / rest.width;
    final edge = track.left + track.width * value;
    final ltr = textDirection == TextDirection.ltr;
    final before = Rect.fromLTRB(track.left, track.top, edge, track.bottom);
    final after = Rect.fromLTRB(edge, track.top, track.right, track.bottom);
    context.canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(track, Radius.circular(height / 2)))
      ..drawRect(ltr ? before : after, Paint()..color = fill)
      ..drawRect(
        ltr ? after : before,
        Paint()..color = sliderTheme.inactiveTrackColor!,
      )
      ..restore();
  }
}

/// A track that maps values [reach] inside its painted ends, so a knob of
/// twice [reach] stays on it at both ends.
class MornyeKnobTrack extends SliderTrackShape {
  const MornyeKnobTrack(this.reach) : centered = false, _desktop = false;

  /// The thinner settings track also paints the theme's disabled colours.
  const MornyeKnobTrack.desktop(this.reach, {required this.centered})
    : _desktop = true;

  final double reach;
  final bool centered;
  final bool _desktop;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight ?? (_desktop ? 4.0 : 6.0);
    return Rect.fromLTWH(
      offset.dx + reach,
      offset.dy + (parentBox.size.height - height) / 2,
      (parentBox.size.width - 2 * reach).clamp(0.0, double.infinity),
      height,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final mapped = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final track = Rect.fromLTRB(
      mapped.left - reach,
      mapped.top,
      mapped.right + reach,
      mapped.bottom,
    );
    final radius = Radius.circular(track.height / 2);
    final canvas = context.canvas;
    final disabled = _desktop && !isEnabled;
    final inactive = disabled
        ? sliderTheme.disabledInactiveTrackColor
        : sliderTheme.inactiveTrackColor;
    final active = disabled
        ? sliderTheme.disabledActiveTrackColor
        : sliderTheme.activeTrackColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, radius),
      Paint()..color = inactive ?? Colors.white24,
    );
    final start = centered
        ? mapped.center.dx
        : textDirection == TextDirection.rtl
        ? track.right
        : track.left;
    final from = start < thumbCenter.dx ? start : thumbCenter.dx;
    final to = start < thumbCenter.dx ? thumbCenter.dx : start;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(from, track.top, to, track.bottom),
        radius,
      ),
      Paint()..color = active ?? Colors.white,
    );
  }
}

/// A [size] pill in [color] with a faint shadow under it.
class MornyePillThumb extends SliderComponentShape {
  const MornyePillThumb(this.size, Color this.color);

  /// Settings use a tighter shadow and a white knob that dims to grey.
  const MornyePillThumb.desktop(this.size) : color = null;

  final Size size;
  final Color? color;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => size;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: size.width, height: size.height),
      Radius.circular(size.height / 2),
    );
    final canvas = context.canvas;
    final desktop = color == null;
    canvas.drawRRect(
      pill.shift(const Offset(0, 0.5)),
      Paint()
        ..color = desktop ? const Color(0x40000000) : const Color(0x33000000)
        ..maskFilter = desktop
            ? const MaskFilter.blur(BlurStyle.normal, 1)
            : const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawRRect(
      pill,
      Paint()
        ..color =
            color ??
            Color.lerp(
              const Color(0xff9a9a9a),
              Colors.white,
              enableAnimation.value,
            )!,
    );
  }
}
