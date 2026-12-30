import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/song_mixer/mixer_marks.dart';
import 'package:mornye/widgets/song_mixer/mixer_painter.dart';
import 'package:mornye/widgets/song_mixer/mixer_rows.dart';
import 'package:mornye/widgets/song_mixer/mixer_scene.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

/// The mixer at work on a made up song, for the pages that explain it.
class MixerPicture extends StatefulWidget {
  const MixerPicture({
    super.key,
    required this.split,
    required this.upright,
    this.height = 156,
  });

  /// Whether the music has a slider for each of its parts.
  final bool split;

  /// Whether the sliders stand, as Settings has them.
  final bool upright;
  final double height;

  @override
  State<MixerPicture> createState() => _MixerPictureState();
}

class _MixerPictureState extends State<MixerPicture>
    with SingleTickerProviderStateMixin {
  final _scene = MixerScene();
  final _sound = _MadeUpSong();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _scene.settle(split: widget.split);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scene.still = MediaQuery.disableAnimationsOf(context);
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scene.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    // Thirty steps a second are plenty for a picture.
    if (elapsed - _last < const Duration(milliseconds: 30) &&
        _last > Duration.zero) {
      return;
    }
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _sound.time += seconds;
    _scene
      ..split = widget.split
      ..step(
        seconds,
        playing: true,
        state: SongPartsState.ready,
        levels: _sound.levels(split: widget.split, still: _scene.still),
      );
    if (_scene.still) _ticker.stop();
  }

  @override
  void didUpdateWidget(MixerPicture old) {
    super.didUpdateWidget(old);
    if (!_ticker.isActive && old.split != widget.split) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    _scene.rtl = Directionality.of(context) == TextDirection.rtl;
    final upright = widget.upright;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final box = constraints.biggest;
              _scene
                ..box = box
                ..rows = upright
                    ? null
                    : MixerRows(slider: Size(box.width, (box.height - 24) / 4));
              return CustomPaint(
                painter: MixerPainter(
                  scene: _scene,
                  sound: _sound,
                  style: MixerStyle.of(context, Theme.of(context).colorScheme),
                  marks: MixerMarks(context),
                  scaler: TextScaler.noScaling,
                  radius: upright ? 20 : 14,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A steady beat with a voice over it, and somebody at the sliders.
class _MadeUpSong implements SongPartsSound {
  double time = 0;

  static const _beat = 0.56;

  SongLevels levels({required bool split, required bool still}) {
    if (still) return SongLevels.whole;
    // One slider after the other makes way and comes back.
    final at = time % 14;
    double dip(double from, double to, double low) =>
        at > from && at < to ? low : 1;
    final music = dip(8, 10.5, 0.55);
    return SongLevels(
      vocals: dip(2.5, 5.5, 0.3),
      drums: split ? dip(6.5, 9.5, 0.5) : music,
      bass: split ? dip(8.5, 11, 0.72) : music,
      other: split ? 1 : music,
    );
  }

  @override
  double beat([double ago = 0]) {
    final at = (time - ago) % _beat;
    final strong = ((time - ago) / _beat).floor().isEven ? 1.0 : 0.7;
    return strong * math.exp(-at * 9);
  }

  @override
  double loudness(SongPart part, [double ago = 0]) {
    final at = time - ago;
    return switch (part) {
      SongPart.vocals =>
        (0.5 + 0.35 * math.sin(at * 2.3) + 0.15 * math.sin(at * 5.1)).clamp(
          0.0,
          1.0,
        ),
      SongPart.drums => beat(ago),
      SongPart.bass => 0.25 + 0.6 * math.exp(-(at % (_beat * 2)) * 2.2),
      SongPart.other => 0.55 + 0.25 * math.sin(at * 1.4),
    };
  }
}
