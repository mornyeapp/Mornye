import 'package:material_ui/material_ui.dart';

/// A continuous player track with no thumb in either gesture state, or with
/// a pill [knob].
class MornyePlayerSlider extends StatelessWidget {
  static const horizontalInset = 8.0;

  const MornyePlayerSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.max = 1,
    this.activeColor = Colors.white,
    this.inactiveColor = const Color(0x2EFFFFFF),
    this.onChangeStart,
    this.onChangeEnd,
    this.label,
    this.trackHeight = 6,
    this.height = 44,
    this.inset = horizontalInset,
    this.knob,
    this.knobColor = Colors.white,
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

  final double value;
  final double max;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final String? label;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: trackHeight,
        trackGap: 0,
        trackShape: knob == null
            ? const RoundedRectSliderTrackShape()
            : MornyeKnobTrack(knob!.width / 2),
        thumbShape: knob == null
            ? SliderComponentShape.noThumb
            : MornyePillThumb(knob!, knobColor),
        overlayShape: SliderComponentShape.noOverlay,
        showValueIndicator: label == null
            ? ShowValueIndicator.never
            : ShowValueIndicator.onDrag,
      ),
      child: Slider(
        label: label,
        padding: EdgeInsets.symmetric(horizontal: knob == null ? inset : 0),
        value: value,
        max: max,
        activeColor: activeColor,
        inactiveColor: inactiveColor,
        onChanged: onChanged,
        onChangeStart: onChangeStart,
        onChangeEnd: onChangeEnd,
      ),
    ),
  );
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
