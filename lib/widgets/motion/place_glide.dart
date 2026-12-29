import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// Where the song is on its line, 0 to 1. It follows playback as reported,
/// and glides when the song jumps: a restart, the next song, a tapped lyric.
/// A seek by the finger on the line itself is already there ([held]).
class PlaceGlide extends ChangeNotifier {
  PlaceGlide(TickerProvider vsync) {
    _clock = AnimationController(vsync: vsync)
      ..addListener(() {
        if (!_starting) notifyListeners();
      });
  }

  late final AnimationController _clock;
  Curve _curve = Curves.linear;
  // A glide starts while its line builds, when nobody may be told.
  bool _starting = false;

  double _place = 0;
  // How far the shown place was from the song's when it jumped.
  double _lead = 0;

  String? _media;
  Duration _position = Duration.zero;
  Duration _seen = Duration.zero;
  Duration _quietUntil = Duration.zero;
  bool _live = false;
  bool _held = false;

  double get value => _clock.isAnimating
      ? (_place + _lead * (1 - _curve.transform(_clock.value))).clamp(0.0, 1.0)
      : _place;

  /// While a finger has the line, and until its seek is reported, the place
  /// is taken as it comes.
  set held(bool held) {
    if (_held && !held) _quietUntil = _now + const Duration(seconds: 1);
    _held = held;
    if (held) _clock.stop();
  }

  static Duration get _now =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Takes the song's new place. It tells nobody, as the caller draws
  /// [value] next.
  void follow(
    BuildContext context, {
    required String? media,
    required Duration position,
    required Duration duration,
  }) {
    final now = _now;
    final live = TickerMode.valuesOf(context).enabled;
    final shown = value;
    final moved = position - _position;
    final jumped =
        _media != media ||
        moved < const Duration(milliseconds: -700) ||
        // Faster than any playback speed since the last report.
        moved > (now - _seen) * 4 + const Duration(milliseconds: 1200);
    final glides =
        jumped &&
        live &&
        _live &&
        _media != null &&
        media != null &&
        !_held &&
        now >= _quietUntil;
    _media = media;
    _position = position;
    _seen = now;
    _live = live;
    _place = duration > Duration.zero
        ? (position.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0)
        : 0;
    // A line can be hidden or motion reduced between position reports.
    // Discard the old offset before the line is shown again.
    if (!glides && !_clock.isAnimating) return;
    if (!live || MaterialMotionScope.reduced(context) || context.isMornye) {
      _clock.stop();
      return;
    }
    if (!jumped) return;
    _clock.stop();
    if (!glides || (shown - _place).abs() < 0.004) return;
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) return;
    _lead = shown - _place;
    _curve = motion.curve;
    _starting = true;
    _clock
      ..duration = motion.duration
      ..value = 0
      ..forward();
    _starting = false;
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }
}
