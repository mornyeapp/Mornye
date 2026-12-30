import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/song_mixer/mixer_scene.dart';

/// What stands in sliders that lie: a mark and a name at the start of each,
/// in one size for all of them. Lengths run from the quiet end.
class MixerRows {
  factory MixerRows({
    /// How thick a slider is, and how long.
    required Size slider,

    /// Empty for sliders without names.
    Map<MixerTrack, String> labels = const {},
    TextStyle style = const TextStyle(),
    TextScaler scaler = TextScaler.noScaling,
  }) {
    final mark = (slider.height / 2).clamp(14.0, 28.0);
    final start = mark + 5;
    final names = start + mark / 2 + _air;
    var size = math.min(
      scaler.scale((slider.height * 0.31).clamp(12.0, 17.0)),
      slider.height / 2,
    );
    Map<MixerTrack, double> measure() => {
      for (final MapEntry(:key, :value) in labels.entries)
        key: _widthOf(value, style.copyWith(fontSize: size)),
    };
    var widths = measure();
    // The longest name leaves its slider room to run.
    final room = slider.width * 0.7 - names;
    final widest = widths.values.fold(1.0, math.max);
    if (widest > room) {
      size *= room / widest;
      widths = size < 9 ? const {} : measure();
    }
    return MixerRows._(
      length: slider.width,
      mark: mark,
      start: start,
      nameStyle: style.copyWith(fontSize: size, height: 1.2),
      widths: widths,
    );
  }

  const MixerRows._({
    required this.length,
    required this.mark,
    required this.start,
    required this.nameStyle,
    required Map<MixerTrack, double> widths,
  }) : _widths = widths;

  final double length;
  final double mark;

  /// The mark's middle.
  final double start;
  final TextStyle nameStyle;
  final Map<MixerTrack, double> _widths;

  static const _air = 9.0;

  /// Between the handle and what waits behind it.
  static const _step = 13.0;

  bool get named => _widths.isNotEmpty;

  /// From the mark's middle to its name.
  double get toName => mark / 2 + _air;

  double _item(MixerTrack track) => mark + (named ? _air + _widths[track]! : 0);

  /// Where the mark and the name of [track] end.
  double reachOf(MixerTrack track) => start - mark / 2 + _item(track);

  /// A handle nearer than this leaves them no room.
  double limitOf(MixerTrack track) => reachOf(track) + 12;

  /// The mark's middle once it has gone over a handle at [handle].
  double overOf(MixerTrack track, double handle, double gap) =>
      math.min(handle, limitOf(track)) + gap + _step + mark / 2;

  /// Whether the name finds room there too. Else the mark goes alone.
  bool bringsName(MixerTrack track) =>
      limitOf(track) + 6 + _step + _item(track) + 12 <= length;

  static double _widthOf(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
