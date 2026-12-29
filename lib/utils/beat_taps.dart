/// Turns taps along with a song into its tempo.
class BeatTaps {
  /// Taps before there is a tempo; fewer say too little.
  static const needed = 4;

  /// A longer pause starts over.
  static const _pause = Duration(milliseconds: 2500);
  static const _remembered = 12;

  final _taps = <Duration>[];

  int get count => _taps.length;

  /// Adds a tap at [time] and returns the beats a minute of the latest
  /// taps, or null before there are [needed].
  double? add(Duration time) {
    if (_taps.isNotEmpty && time - _taps.last > _pause) _taps.clear();
    _taps.add(time);
    if (_taps.length > _remembered) _taps.removeAt(0);
    final span = _taps.last - _taps.first;
    if (_taps.length < needed || span <= Duration.zero) return null;
    return (_taps.length - 1) *
        Duration.microsecondsPerMinute /
        span.inMicroseconds;
  }

  void clear() => _taps.clear();
}

/// A corrected tempo of [bpm] in whole beats a minute. Fingers and halves
/// are a little off: one near [measured], its half or its double takes
/// that exact tempo.
int settledBpm(double bpm, {int? measured}) {
  if (measured != null) {
    for (final share in const [1.0, 2.0, 0.5]) {
      final exact = measured * share;
      if ((bpm / exact - 1).abs() <= 0.04) return exact.round();
    }
  }
  return bpm.round();
}
