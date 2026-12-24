import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPressTimeout, kTouchSlop;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_slider.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/slider_hold.dart';

/// Settings slider with the Material 3 Expressive track and handle.
/// Mornye draws its iOS slider ([MornyeSlider]), or the small form slider in
/// the desktop Settings pane; Material under reduced motion keeps [Slider].
///
/// In the refreshed Material look the track thickens while a finger holds
/// it, a [SliderHoldScope] above hears the hold, and a drag across
/// [detent] plays one tick.
class AppSlider extends StatefulWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.semanticFormatterCallback,
    this.trackThickness,
    this.thumbLength,
    this.centered = false,
    this.vertical = false,
    this.semanticLabel,
    this.valueIndicatorBelow = false,
    this.detent,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final SemanticFormatterCallback? semanticFormatterCallback;

  /// Expressive track height; a secondary control can sit thinner than the
  /// default extra-small track.
  final double? trackThickness;

  /// Expressive handle height; shorten it together with a thinner track so
  /// the handle stays in proportion.
  final double? thumbLength;

  /// Grows the active track from the middle of the range, for bipolar values
  /// such as gain or balance.
  final bool centered;

  /// Lays the slider out bottom (min) to top (max).
  final bool vertical;

  /// What the slider adjusts, read before its value; [label] only names the
  /// value bubble.
  final String? semanticLabel;

  /// Material expressive, horizontal only: the value bubble opens under the
  /// handle, for a slider at the window's top edge with no room above it.
  final bool valueIndicatorBelow;

  /// The value a drag ticks on as it reaches or crosses it, such as normal
  /// speed; a [centered] slider ticks on the middle of its range by default.
  final double? detent;

  /// How much a held track thickens: half its thickness, 4 to 8 dp, and
  /// never so far that the handle stops showing past it.
  static double heldThickness(double rest, double handle) => math.max(
    rest,
    math.min(rest + (rest * 0.5).clamp(4.0, 8.0), handle - 12),
  );

  @override
  State<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends State<AppSlider>
    with SingleTickerProviderStateMixin {
  late final _hold = AnimationController.unbounded(vsync: this);
  int? _pointer;
  Offset _down = Offset.zero;
  bool _dragged = false;
  bool _held = false;
  double? _last;
  Timer? _pressTimer;
  bool _live = false;
  ValueNotifier<bool>? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _live = materialRefreshedLayout(context);
    if (!_live) _setHeld(false);
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    _hold.dispose();
    super.dispose();
  }

  void _setHeld(bool held) {
    if (held == _held) return;
    _held = held;
    _scope?.value = held;
    springHold(_hold, held, still: MediaQuery.disableAnimationsOf(context));
  }

  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null || !_live || widget.onChanged == null) return;
    _pointer = event.pointer;
    _down = event.position;
    _dragged = false;
    _last = null;
    // A finger resting on the track holds it once the slider takes the
    // press, as it does after the press timeout.
    _pressTimer = Timer(kPressTimeout, () {
      if (_pointer != null && !_dragged) _setHeld(true);
    });
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer || _dragged) return;
    _dragged = (event.position - _down).distance > kTouchSlop;
  }

  void _pointerUp(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _pressTimer?.cancel();
    _setHeld(false);
  }

  void _changed(double value) {
    if (_pointer != null) {
      _setHeld(true);
      if (_dragged) _tickAtDetent(value);
      _last = value;
    }
    widget.onChanged!(value);
  }

  void _changeEnded(double value) {
    // A scroll that takes the finger ends the slider's press early.
    _pressTimer?.cancel();
    _setHeld(false);
    widget.onChangeEnd?.call(value);
  }

  /// One tick as a drag reaches the detent or jumps across it.
  void _tickAtDetent(double value) {
    final detent =
        widget.detent ??
        (widget.centered ? (widget.min + widget.max) / 2 : null);
    if (detent == null) return;
    final near = (widget.max - widget.min) * 1e-6;
    int side(double v) =>
        (v - detent).abs() <= near ? 0 : (v > detent ? 1 : -1);
    final from = side(_last ?? widget.value);
    final to = side(value);
    if (from != to && (to == 0 || from != 0)) HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    _scope = SliderHoldScope.writerOf(context);
    final slider = _buildSlider(context);
    if (widget.semanticLabel == null) return slider;
    return MergeSemantics(
      child: Semantics(label: widget.semanticLabel, child: slider),
    );
  }

  Widget _buildSlider(BuildContext context) {
    final value = widget.value;
    final onChanged = widget.onChanged;
    final onChangeEnd = widget.onChangeEnd;
    final min = widget.min;
    final max = widget.max;
    final divisions = widget.divisions;
    final label = widget.label;
    final semanticFormatterCallback = widget.semanticFormatterCallback;
    final centered = widget.centered;
    final vertical = widget.vertical;
    // A computer's Settings takes the thin slider with the small knob.
    if (!vertical &&
        (MornyeSettingsForm.of(context) ||
            MornyeSettingsTheme.desktopList(context))) {
      return SettingsFormSlider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        centered: centered,
        semanticFormatterCallback: semanticFormatterCallback,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }
    if (context.isMornye) {
      return MornyeSlider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        centered: centered,
        vertical: vertical,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }
    final enabled = onChanged != null;
    final live = _live && enabled;
    final changed = live ? _changed : onChanged;
    final ended = live ? _changeEnded : onChangeEnd;
    Widget listened(Widget slider) => !live
        ? slider
        : Listener(
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerUp,
            child: slider,
          );
    if (!materialExpressiveEnabled(context)) {
      // Reduced motion keeps the standard slider; its value label still
      // shows the hold, without motion.
      final slider = Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        onChangeStart: live ? (_) => _setHeld(true) : null,
        onChanged: changed,
        onChangeEnd: ended,
      );
      return listened(
        vertical ? RotatedBox(quarterTurns: 3, child: slider) : slider,
      );
    }
    final trackThickness = widget.trackThickness;
    final thumbLength = widget.thumbLength;
    Widget expressive({double? thickness, double? corner}) =>
        switch ((vertical, centered)) {
          (true, true) => M3ESlider.verticalCentered(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: label,
            semanticFormatterCallback: semanticFormatterCallback,
            trackThickness: thickness ?? trackThickness,
            cornerRadius: corner,
            thumbLength: thumbLength,
            enabled: enabled,
            onChanged: changed,
            onChangeEnd: ended,
          ),
          (true, false) => M3ESlider.vertical(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: label,
            semanticFormatterCallback: semanticFormatterCallback,
            trackThickness: thickness ?? trackThickness,
            cornerRadius: corner,
            thumbLength: thumbLength,
            enabled: enabled,
            onChanged: changed,
            onChangeEnd: ended,
          ),
          (false, true) => M3ESlider.centered(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: label,
            semanticFormatterCallback: semanticFormatterCallback,
            trackThickness: thickness ?? trackThickness,
            cornerRadius: corner,
            thumbLength: thumbLength,
            enabled: enabled,
            onChanged: changed,
            onChangeEnd: ended,
          ),
          (false, false) => M3ESlider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: label,
            semanticFormatterCallback: semanticFormatterCallback,
            trackThickness: thickness ?? trackThickness,
            cornerRadius: corner,
            thumbLength: thumbLength,
            enabled: enabled,
            onChanged: changed,
            onChangeEnd: ended,
          ),
        };
    Widget placed(BuildContext context, Widget slider) =>
        widget.valueIndicatorBelow && !vertical
        ? _bubbleBelow(context, slider)
        : slider;
    final Widget slider;
    if (!live) {
      slider = MaterialExpressiveScope(
        child: widget.valueIndicatorBelow && !vertical
            ? Builder(builder: (context) => placed(context, expressive()))
            : expressive(),
      );
    } else {
      // Held, the track thickens inside the slider's fixed height and its
      // ends stay as round as at rest.
      slider = listened(
        MaterialExpressiveScope(
          child: Builder(
            builder: (context) => AnimatedBuilder(
              animation: _hold,
              builder: (context, _) {
                final hold = _hold.value;
                if (hold <= 0) return placed(context, expressive());
                final theme = M3ETheme.of(context).sliderTheme;
                final rest = trackThickness ?? theme.trackHeight;
                final held = AppSlider.heldThickness(
                  rest,
                  thumbLength ?? theme.handleHeight,
                );
                final thickness = rest + (held - rest) * hold;
                return placed(
                  context,
                  expressive(
                    thickness: thickness,
                    corner: theme.trackCornerRadius * thickness / rest,
                  ),
                );
              },
            ),
          ),
        ),
      );
    }
    // The expressive slider lays out 44 dp across; stretch it to the 48 dp
    // touch target the standard Slider already has.
    return vertical
        ? ConstrainedBox(
            constraints: const BoxConstraints(minWidth: _touchTarget),
            child: slider,
          )
        : SizedBox(height: _touchTarget, child: slider);
  }

  static const double _touchTarget = 48;

  /// The expressive slider places its bubble from the middle of its own
  /// height, not the stretched one; this mirrors it about the handle.
  Widget _bubbleBelow(BuildContext context, Widget slider) {
    final data = M3ETheme.of(context);
    final theme = data.sliderTheme;
    final handle = widget.thumbLength ?? theme.handleHeight;
    final height = math.max(theme.height, handle);
    return M3ETheme(
      data: data.copyWith(
        sliderTheme: theme.copyWith(
          valueIndicatorBottomSpace:
              _touchTarget -
              theme.valueIndicatorHeight -
              handle -
              height -
              theme.valueIndicatorBottomSpace,
        ),
      ),
      child: slider,
    );
  }
}
