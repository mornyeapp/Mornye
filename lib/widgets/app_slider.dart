import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_slider.dart';
import 'package:mornye/widgets/settings_form.dart';

/// Settings slider with the Material 3 Expressive track and handle.
/// Mornye draws its iOS slider ([MornyeSlider]), or the small form slider in
/// the desktop Settings pane; Material under reduced motion keeps [Slider].
class AppSlider extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    final slider = _buildSlider(context);
    if (semanticLabel == null) return slider;
    return MergeSemantics(
      child: Semantics(label: semanticLabel, child: slider),
    );
  }

  Widget _buildSlider(BuildContext context) {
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
    if (!materialExpressiveEnabled(context)) {
      final slider = Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
      return vertical ? RotatedBox(quarterTurns: 3, child: slider) : slider;
    }
    final enabled = onChanged != null;
    final expressive = switch ((vertical, centered)) {
      (true, true) => M3ESlider.verticalCentered(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        trackThickness: trackThickness,
        thumbLength: thumbLength,
        enabled: enabled,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
      (true, false) => M3ESlider.vertical(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        trackThickness: trackThickness,
        thumbLength: thumbLength,
        enabled: enabled,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
      (false, true) => M3ESlider.centered(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        trackThickness: trackThickness,
        thumbLength: thumbLength,
        enabled: enabled,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
      (false, false) => M3ESlider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        trackThickness: trackThickness,
        thumbLength: thumbLength,
        enabled: enabled,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    };
    final slider = MaterialExpressiveScope(
      child: valueIndicatorBelow && !vertical
          ? Builder(builder: (context) => _bubbleBelow(context, expressive))
          : expressive,
    );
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
    final handle = thumbLength ?? theme.handleHeight;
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
