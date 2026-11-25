import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/utils/file_access.dart'
    show cueTrackNumber, stripCueTrackSuffix;
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('PlaybackClip');

/// A part of an audio file that plays as one song: from [start] to [end], or
/// to the end of the file when [end] is null.
@immutable
class PlaybackClip {
  const PlaybackClip({this.start = Duration.zero, this.end});

  final Duration start;
  final Duration? end;

  /// How far apart two clips may be and still join without a gap.
  static const _join = Duration(milliseconds: 1);

  /// The clip's length in a file of [fileDuration]; null while neither the
  /// clip's end nor the file's length is known.
  Duration? lengthIn(Duration? fileDuration) {
    final stop = end ?? fileDuration;
    if (stop == null) return null;
    final length = stop - start;
    return length.isNegative ? Duration.zero : length;
  }

  /// Song time at the file position [file], within the clip.
  Duration songPosition(Duration file, {Duration? fileDuration}) {
    final position = file - start;
    if (position.isNegative) return Duration.zero;
    final length = lengthIn(fileDuration);
    return length != null && position > length ? length : position;
  }

  /// File position of the song time [song], within the clip.
  Duration filePosition(Duration song) {
    final position = start + (song.isNegative ? Duration.zero : song);
    final stop = end;
    return stop != null && position > stop ? stop : position;
  }

  /// Whether [next] starts where this clip ends, so the file plays on into it.
  bool runsInto(PlaybackClip next) {
    final stop = end;
    return stop != null && (next.start - stop).abs() <= _join;
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackClip && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'PlaybackClip($start, $end)';
}

/// A CUE sheet track as the audio file it plays from: a path or, for an
/// Android document, the audio file's `content://` URI.
@immutable
class CuePlayback {
  const CuePlayback({required this.audioSource, required this.clip});

  final String audioSource;
  final PlaybackClip clip;

  @override
  bool operator ==(Object other) =>
      other is CuePlayback &&
      other.audioSource == audioSource &&
      other.clip == clip;

  @override
  int get hashCode => Object.hash(audioSource, clip);
}

/// Reads a CUE sheet the way `PlatformBridge.parseCueSheet` returns it.
typedef CueSheetParser = Future<Map<String, dynamic>> Function(String cuePath);

typedef _CueSheet = ({
  String audio,
  List<({int number, Duration start})> tracks,
});

/// Finds the audio file and clip of CUE virtual paths (`<sheet>#trackNN`).
/// A track plays from its INDEX 01 to the next track's INDEX 01, so a pregap
/// plays at the end of the track before it and neighbouring clips touch.
class CueClipResolver {
  CueClipResolver(
    this._parse, {
    DateTime Function() now = DateTime.now,
    this.lifetime = const Duration(minutes: 10),
  }) : _now = now;

  /// How long a sheet read stays in use; an edited sheet counts afterwards.
  final Duration lifetime;
  final CueSheetParser _parse;
  final DateTime Function() _now;
  // Insertion ordered: the first key is the sheet read longest ago.
  final _sheets = <String, ({DateTime read, Future<_CueSheet?> sheet})>{};

  static const _sheetLimit = 8;

  /// [source]'s audio file and clip; null for a path that is not a CUE track
  /// or a sheet that cannot be read or has no such track.
  Future<CuePlayback?> resolve(String source) async {
    final number = cueTrackNumber(source);
    if (number == null) return null;
    final sheet = await _sheet(stripCueTrackSuffix(source));
    if (sheet == null) return null;
    final tracks = sheet.tracks;
    final index = tracks.indexWhere((track) => track.number == number);
    if (index < 0) return null;
    final start = tracks[index].start;
    final end = index + 1 < tracks.length ? tracks[index + 1].start : null;
    // A sheet whose next track starts first would play the album's rest.
    if (end != null && end <= start) return null;
    return CuePlayback(
      audioSource: sheet.audio,
      clip: PlaybackClip(start: start, end: end),
    );
  }

  Future<_CueSheet?> _sheet(String cuePath) {
    final cached = _sheets.remove(cuePath);
    if (cached != null && _now().difference(cached.read) < lifetime) {
      _sheets[cuePath] = cached;
      return cached.sheet;
    }
    final sheet = _read(cuePath);
    _sheets[cuePath] = (read: _now(), sheet: sheet);
    while (_sheets.length > _sheetLimit) {
      _sheets.remove(_sheets.keys.first);
    }
    // A failed read is tried again next time.
    unawaited(
      sheet.then((value) {
        if (value == null && identical(_sheets[cuePath]?.sheet, sheet)) {
          _sheets.remove(cuePath);
        }
      }),
    );
    return sheet;
  }

  Future<_CueSheet?> _read(String cuePath) async {
    try {
      final json = await _parse(cuePath);
      final audio = json['audio_path']?.toString() ?? '';
      if (json['error'] != null || audio.isEmpty) return null;
      final tracks = [
        for (final track in json['tracks'] as List? ?? const [])
          if (track is Map &&
              track['number'] is num &&
              track['start_sec'] is num &&
              (track['start_sec'] as num) >= 0)
            (
              number: (track['number'] as num).toInt(),
              start: Duration(
                microseconds: ((track['start_sec'] as num) * 1e6).round(),
              ),
            ),
      ];
      return tracks.isEmpty ? null : (audio: audio, tracks: tracks);
    } catch (error) {
      _log.w('Could not read the CUE sheet: $error');
      return null;
    }
  }
}

/// Plays a [PlaybackClip] of each source on [inner], the same way on every
/// engine: it seeks to the clip's start after loading, reports positions,
/// durations and seeks in song time, and ends the song at the clip's end by
/// pausing the engine and reporting completion. Without a clip it passes
/// everything through unchanged.
class ClipPlaybackDeck implements QueuedPlaybackDeck {
  ClipPlaybackDeck(this.inner) {
    _subscriptions.addAll([
      inner.onPlayerStateChanged.listen(
        _stateChanged,
        onError: _states.addError,
      ),
      inner.onDurationChanged.listen(
        _durationChanged,
        onError: _durations.addError,
      ),
      inner.onPositionChanged.listen(
        _positionChanged,
        onError: _positions.addError,
      ),
      inner.onPlayerComplete.listen(_completed, onError: _completions.addError),
    ]);
  }

  /// A clip counts as ended this close to its end.
  static const _endTolerance = Duration(milliseconds: 15);

  /// Within this of the end a timer, not the next tick, ends the clip.
  static const _timerWindow = Duration(milliseconds: 1500);

  /// Within this of the end every position tick is read.
  static const _watchWindow = Duration(milliseconds: 2500);

  static const _minimumWait = Duration(milliseconds: 50);

  final PlaybackDeck inner;

  /// The part of each source loaded from now on that plays; null plays the
  /// whole source.
  PlaybackClip? clip;

  PlaybackClip? _active;
  ({PlaybackClip clip, void Function() onStarted})? _queued;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _states = StreamController<PlaybackDeckState>.broadcast(sync: true);
  final _durations = StreamController<Duration>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _completions = StreamController<void>.broadcast(sync: true);
  final _readClock = Stopwatch();
  Duration? _lastFilePosition;
  Duration? _fileDuration;
  Timer? _endTimer;
  bool Function()? _wanted;
  double _rate = 1;
  bool _ended = false;
  bool _disposed = false;
  int _revision = 0;
  int _loadRevision = 0;
  int _queueRevision = 0;

  /// The clip the loaded source plays; null when it plays whole.
  PlaybackClip? get activeClip => _active;

  @override
  PlaybackDeckState get state =>
      _ended ? PlaybackDeckState.completed : inner.state;
  @override
  bool get isDirect => inner.isDirect;
  @override
  PlaybackTempoSupport get tempoSupport => inner.tempoSupport;
  @override
  bool get needsSourceReload => inner.needsSourceReload;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;
  @override
  Stream<Duration> get onDurationChanged => _durations.stream;
  @override
  Stream<Duration> get onPositionChanged => _positions.stream;
  @override
  Stream<void> get onPlayerComplete => _completions.stream;

  /// Native queues append a source after the file's end, which a clip that
  /// ends earlier never reaches.
  @override
  bool get canQueueNextSource {
    final deck = inner;
    return _active?.end == null &&
        deck is QueuedPlaybackDeck &&
        deck.canQueueNextSource;
  }

  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    final deck = inner;
    if (!canQueueNextSource || deck is! QueuedPlaybackDeck) return false;
    final revision = ++_queueRevision;
    return deck.queueNextSource(
      source,
      volume: volume,
      onStarted: () {
        if (_disposed || revision != _queueRevision) return;
        _active = null;
        _fileDuration = null;
        _revision++;
        onStarted();
      },
    );
  }

  @override
  Future<void> clearNextSource() async {
    _queueRevision++;
    _queued = null;
    if (_disposed) return;
    if (inner case final QueuedPlaybackDeck deck) await deck.clearNextSource();
  }

  /// Plays [next] on from the end of the playing clip, as the same file
  /// continues, and calls [onStarted] the moment it begins. False when
  /// [next] does not start where the playing clip ends.
  bool queueClip(PlaybackClip next, {required void Function() onStarted}) {
    final current = _active;
    if (_disposed || _ended || current == null || !current.runsInto(next)) {
      return false;
    }
    _queued = (clip: next, onStarted: onStarted);
    return true;
  }

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    _wanted = wanted;
    inner.startPositionUpdates(interval, wanted: _positionWanted);
  }

  bool _positionWanted() => _nearEnd() || (_wanted?.call() ?? true);

  bool _nearEnd() {
    final end = _active?.end;
    if (end == null || _ended) return false;
    final last = _lastFilePosition;
    if (last == null) return true;
    final elapsed = inner.state == PlaybackDeckState.playing
        ? _readClock.elapsed
        : Duration.zero;
    final estimate = last + elapsed * _effectiveRate;
    return end - estimate <= _watchWindow;
  }

  double get _effectiveRate => math.max(0.1, _rate * playbackSpeed.value);

  @override
  Future<void> configureOutput() => inner.configureOutput();
  @override
  Future<void> setVolume(double volume) => inner.setVolume(volume);

  @override
  Future<void> setPlaybackRate(double rate) {
    _rate = rate;
    return inner.setPlaybackRate(rate);
  }

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) =>
      _load(() => inner.setNetworkSource(url, arriving: arriving));

  @override
  Future<void> setFileSource(
    String path, {
    bool preferBitPerfect = false,
    bool directUsb = false,
    bool allowDop = false,
    bool requiresDsd = false,
    bool allowFixedVolume = false,
    bool dapExclusive = false,
    int usbMaxSampleRate = 0,
    bool usbDitherHighPass = false,
  }) => _load(
    () => inner.setFileSource(
      path,
      preferBitPerfect: preferBitPerfect,
      directUsb: directUsb,
      allowDop: allowDop,
      requiresDsd: requiresDsd,
      allowFixedVolume: allowFixedVolume,
      dapExclusive: dapExclusive,
      usbMaxSampleRate: usbMaxSampleRate,
      usbDitherHighPass: usbDitherHighPass,
    ),
  );

  Future<void> _load(Future<void> Function() load) async {
    _restart();
    final revision = ++_loadRevision;
    final clip = this.clip;
    _active = clip;
    _fileDuration = null;
    _remember(clip?.start);
    await load();
    if (clip != null &&
        clip.start > Duration.zero &&
        revision == _loadRevision &&
        !_disposed) {
      await inner.seek(clip.start);
    }
  }

  /// Drops the end watch, a reported end and a queued clip.
  void _restart() {
    _revision++;
    _queueRevision++;
    _endTimer?.cancel();
    _ended = false;
    _queued = null;
  }

  void _remember(Duration? file) {
    _lastFilePosition = file;
    _readClock
      ..reset()
      ..start();
  }

  @override
  Future<void> cancelPreparation() {
    _loadRevision++;
    return inner.cancelPreparation();
  }

  @override
  Future<void> resume() async {
    if (_ended) {
      _ended = false;
      _revision++;
      final start = _active?.start;
      if (start != null) {
        _remember(start);
        await inner.seek(start);
      }
    }
    await inner.resume();
  }

  @override
  Future<void> pause() {
    _revision++;
    _endTimer?.cancel();
    return inner.pause();
  }

  @override
  Future<void> seek(Duration position) {
    _revision++;
    _endTimer?.cancel();
    _ended = false;
    final target = _active?.filePosition(position) ?? position;
    _remember(target);
    return inner.seek(target);
  }

  @override
  Future<void> stop() {
    _restart();
    return inner.stop();
  }

  /// The engines chain whole files; a clip that ends early, or a next clip
  /// that starts after the file's start, keeps the handoff on completion.
  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async {
    final startsLate =
        next is ClipPlaybackDeck &&
        (next._active?.start ?? Duration.zero) > Duration.zero;
    if (next != null && (_active?.end != null || startsLate)) {
      await inner.setNextDeck(null);
      return false;
    }
    return inner.setNextDeck(next is ClipPlaybackDeck ? next.inner : next);
  }

  @override
  Future<Duration?> getCurrentPosition() async {
    final file = await inner.getCurrentPosition();
    final clip = _active;
    if (file == null || clip == null) return file;
    if (_ended) return clip.lengthIn(_fileDuration) ?? clip.songPosition(file);
    return clip.songPosition(file, fileDuration: _fileDuration);
  }

  @override
  Future<Duration?> getDuration() async {
    final duration = await inner.getDuration();
    final clip = _active;
    if (clip == null) return duration;
    if (duration != null && duration > Duration.zero) _fileDuration = duration;
    return clip.lengthIn(_fileDuration);
  }

  void _stateChanged(PlaybackDeckState state) {
    // The pause that ended the clip; the song reads as completed.
    if (_ended && state != PlaybackDeckState.disposed) return;
    _states.add(state);
  }

  void _durationChanged(Duration duration) {
    final clip = _active;
    if (clip == null) {
      _durations.add(duration);
      return;
    }
    if (duration > Duration.zero) _fileDuration = duration;
    final length = clip.lengthIn(_fileDuration);
    if (length != null) _durations.add(length);
  }

  void _positionChanged(Duration file) {
    _remember(file);
    final clip = _active;
    if (clip == null) {
      _positions.add(file);
      return;
    }
    _positions.add(
      _ended
          ? clip.lengthIn(_fileDuration) ?? clip.songPosition(file)
          : clip.songPosition(file, fileDuration: _fileDuration),
    );
    _watchEnd(file);
  }

  void _completed(void _) {
    if (_ended) return;
    _endTimer?.cancel();
    _completions.add(null);
  }

  void _watchEnd(Duration file) {
    final end = _active?.end;
    if (end == null || _ended || _disposed) return;
    final remaining = end - file;
    final revision = _revision;
    if (remaining <= _endTolerance) {
      unawaited(_reachEnd(revision));
      return;
    }
    if (remaining > _timerWindow || inner.state != PlaybackDeckState.playing) {
      return;
    }
    final wait = remaining * (1 / _effectiveRate);
    _endTimer?.cancel();
    _endTimer = Timer(
      wait < _minimumWait ? _minimumWait : wait,
      () => unawaited(_checkEnd(revision)),
    );
  }

  Future<void> _checkEnd(int revision) async {
    if (_disposed || _ended || revision != _revision) return;
    final Duration? file;
    try {
      file = await inner.getCurrentPosition();
    } catch (error) {
      _log.w('Could not read the position at the clip end: $error');
      return;
    }
    if (file == null || revision != _revision) return;
    _remember(file);
    _watchEnd(file);
  }

  Future<void> _reachEnd(int revision) async {
    if (_disposed || _ended || revision != _revision) return;
    _endTimer?.cancel();
    final queued = _queued;
    final current = _active;
    if (queued != null && current != null && current.runsInto(queued.clip)) {
      _queued = null;
      _active = queued.clip;
      _revision++;
      queued.onStarted();
      return;
    }
    _ended = true;
    _revision++;
    try {
      await inner.pause();
    } catch (error) {
      _log.w('Could not pause at the clip end: $error');
    }
    if (_disposed || !_ended) return;
    _states.add(PlaybackDeckState.completed);
    _completions.add(null);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _endTimer?.cancel();
    _queued = null;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await inner.dispose();
    await _states.close();
    await _durations.close();
    await _positions.close();
    await _completions.close();
  }
}
