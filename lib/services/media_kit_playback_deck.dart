import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:media_kit/media_kit.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/services/media_kit_audio_filters.dart';
import 'package:mornye/services/media_kit_song_parts.dart';
import 'package:mornye/services/music_playback_deck.dart'
    show UsbDsdUnavailable;
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('MediaKitDeck');

typedef MpvLogError = ({String prefix, String text});

/// mpv's own values for what [mpvOutputOptions] can change.
const _mpvOutputDefaults = {
  'audio-format': 'no',
  'audio-samplerate': '0',
  'audio-buffer': '0.2',
  'audio-resample-filter-size': '16',
  'wasapi-exclusive-buffer': 'default',
  'alsa-buffer-time': '100000',
};

/// The mpv options that [tuning] sets by hand, in mpv's own units.
Map<String, String> mpvOutputOptions(OutputTuning tuning) => {
  if (tuning.computerFormat != OutputSampleFormat.auto)
    'audio-format': tuning.computerFormat == OutputSampleFormat.float32
        ? 'float'
        : 's${tuning.computerFormat.bits}',
  if (tuning.computerRate > 0) 'audio-samplerate': '${tuning.computerRate}',
  if (tuning.computerBufferMs > 0)
    'audio-buffer': '${tuning.computerBufferMs / 1000}',
  if (tuning.computerFilterTaps > 0)
    'audio-resample-filter-size': '${tuning.computerFilterTaps}',
  if (tuning.computerDeviceBufferMs > 0)
    ...switch (defaultTargetPlatform) {
      TargetPlatform.windows => {
        'wasapi-exclusive-buffer': '${tuning.computerDeviceBufferMs * 1000}',
      },
      TargetPlatform.linux => {
        'alsa-buffer-time': '${tuning.computerDeviceBufferMs * 1000}',
      },
      _ => const {},
    },
};

/// A line mpv's audio output wrote below the error level. A [warning] is a
/// fault such as an underrun; the rest describe the device as it opens.
typedef MpvOutputNote = ({String prefix, String text, bool warning});

/// The libmpv operations [MediaKitPlaybackDeck] uses. [MediaKitEngine] is the
/// media_kit implementation; host tests substitute a fake.
abstract interface class MpvEngine {
  Stream<bool> get completed;
  Stream<Duration> get duration;
  Stream<int> get sampleRate;
  Stream<MpvLogError> get errors;
  Stream<MpvOutputNote> get outputNotes;
  Duration get position;

  /// Loads [source] paused, with mpv [options] for this file alone.
  Future<void> open(String source, {Map<String, String> options});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> stop();

  /// mpv's `volume` property, 0 to 100 on a cubic curve.
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);

  /// Returns the mpv error code: negative on failure.
  Future<int> setProperty(String name, String value);
  Future<String> getProperty(String name);

  /// Runs an mpv input command, such as `ao-reload`.
  Future<void> command(List<String> args);

  /// Runs commands in one go: the output opens once for all of them.
  /// Returns the mpv error code.
  Future<int> commands(List<List<String>> commands);
  Future<void> dispose();
}

/// Optional native playlist support. The hook runs before decoding the next
/// file, so its normalization does not change the previous file's queued tail.
abstract interface class MpvPlaylistEngine implements MpvEngine {
  Future<void> appendNext(String source, Future<void> Function() onStarting);
  Future<void> clearNext();
}

class MediaKitEngine implements MpvEngine, MpvPlaylistEngine {
  MediaKitEngine()
    : _player = NativePlayer(
        // Verbose, for the audio output's own account of the device it
        // opened (see [outputNotes]); mpv writes little else at this level
        // while a song plays.
        configuration: const PlayerConfiguration(
          title: 'Mornye',
          logLevel: MPVLogLevel.v,
        ),
      ) {
    _player.onLoadHooks.add(_onLoad);
    _configured = Future.wait([
      // Names the PulseAudio and PipeWire stream. The app applies ReplayGain
      // itself, so mpv's stays at its default (off).
      setProperty('audio-client-name', 'Mornye'),
      // media_kit caches streams on disk, which fails where the cache folder
      // is not writable and reports a load error. Memory is enough for audio.
      setProperty('cache-on-disk', 'no'),
      // Mornye reads sidecar lyrics itself. A failed mpv subtitle autoload
      // must not turn an otherwise playable song into a source error.
      setProperty('sub-auto', 'no'),
      // Music playback needs scheduling headroom rather than the shortest
      // device period, which can underrun on otherwise working endpoints.
      if (defaultTargetPlatform == TargetPlatform.windows)
        setProperty('wasapi-exclusive-buffer', 'default'),
      // Until a successor is queued, EOF must wait for the output to drain.
      setProperty('gapless-audio', 'no'),
      // Room for an equalizer preamp of +12 dB applied through the volume
      // when the libmpv build has no volume filter.
      setProperty('volume-max', '200'),
    ]);
  }

  final NativePlayer _player;
  late final Future<void> _configured;
  ({int index, Future<void> Function() start})? _next;
  Future<void> _playlistWrite = Future.value();
  int _playlistGeneration = 0;

  /// mpv cannot go back to choosing the format itself once the option is
  /// set, so it is set for each file alone, as the file loads.
  String _fileFormat = 'no';

  /// The options of the file that opens next.
  Map<String, String> _fileOptions = const {};

  Future<void> _writePlaylist(Future<void> Function() write) {
    final operation = _playlistWrite.then((_) => write());
    _playlistWrite = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _onLoad() async {
    if (_fileFormat != 'no') {
      await _set('file-local-options/audio-format', _fileFormat);
    }
    final options = _fileOptions;
    _fileOptions = const {};
    for (final MapEntry(:key, :value) in options.entries) {
      await _set('file-local-options/$key', value);
    }
    final next = _next;
    if (next == null) return;
    final generation = _playlistGeneration;
    final index = int.tryParse(await getProperty('playlist-pos'));
    if (generation != _playlistGeneration ||
        next != _next ||
        index != next.index) {
      return;
    }
    _next = null;
    await next.start();
  }

  @override
  Future<void> appendNext(String source, Future<void> Function() onStarting) {
    final generation = ++_playlistGeneration;
    return _writePlaylist(() async {
      if (generation != _playlistGeneration) return;
      await _removeNext();
      // Keep only the current entry before appending, bounding the native list.
      while ((int.tryParse(await getProperty('playlist-pos')) ?? 0) > 0) {
        await _player.remove(0);
      }
      if (generation != _playlistGeneration) return;
      _next = (index: _player.state.playlist.medias.length, start: onStarting);
      await _player.add(Media(source));
    });
  }

  @override
  Future<void> clearNext() {
    _playlistGeneration++;
    _next = null;
    return _writePlaylist(_removeNext);
  }

  Future<void> _removeNext() async {
    // media_kit's playlist stream can still describe the previous file while
    // on_load is running. Read mpv directly so cancellation keeps the new one.
    while (_player.state.playlist.medias.length >
        (int.tryParse(await getProperty('playlist-pos')) ?? 0) + 1) {
      await _player.remove(_player.state.playlist.medias.length - 1);
    }
  }

  @override
  Stream<bool> get completed => _player.stream.completed;
  @override
  Stream<Duration> get duration => _player.stream.duration;
  @override
  Stream<int> get sampleRate => _player.stream.audioParams
      .map((params) => params.sampleRate)
      .where((rate) => rate != null && rate > 0)
      .cast<int>();
  @override
  Stream<MpvLogError> get errors => _player.stream.log
      .where((log) => log.level == 'error')
      .map((log) => (prefix: log.prefix, text: log.text));

  static const _noteLevels = {'warn', 'info', 'v'};

  // The output drivers log as `ao` and `ao/NAME`. The player core reports
  // an underrun it noticed itself.
  @override
  Stream<MpvOutputNote> get outputNotes => _player.stream.log
      .where(
        (log) =>
            _noteLevels.contains(log.level) &&
            (log.prefix == 'ao' ||
                log.prefix.startsWith('ao/') ||
                (log.level == 'warn' &&
                    log.text.toLowerCase().contains('underrun'))),
      )
      .map(
        (log) =>
            (prefix: log.prefix, text: log.text, warning: log.level == 'warn'),
      );
  @override
  Duration get position => _player.state.position;

  @override
  Future<void> open(
    String source, {
    Map<String, String> options = const {},
  }) async {
    await _configured;
    _fileOptions = options;
    await _player.open(Media(source), play: false);
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> setSpeed(double speed) => _player.setRate(speed);

  @override
  Future<int> setProperty(String name, String value) async {
    if (name != 'audio-format') return _set(name, value);
    _fileFormat = value;
    // Without a file there is nothing to change yet; the next one takes it.
    if (value != 'no') await _set('file-local-options/audio-format', value);
    return 0;
  }

  Future<int> _set(String name, String value) async {
    await _player.waitForPlayerInitialization;
    if (_player.disposed) return -1;
    final nativeName = name.toNativeUtf8();
    final nativeValue = value.toNativeUtf8();
    try {
      return _player.mpv.mpv_set_property_string(
        _player.ctx,
        nativeName.cast(),
        nativeValue.cast(),
      );
    } finally {
      calloc.free(nativeName);
      calloc.free(nativeValue);
    }
  }

  @override
  Future<String> getProperty(String name) => _player.getProperty(name);

  @override
  Future<void> command(List<String> args) async {
    await _player.waitForPlayerInitialization;
    if (_player.disposed) return;
    await _player.command(args);
  }

  @override
  Future<int> commands(List<List<String>> commands) async {
    await _player.waitForPlayerInitialization;
    if (_player.disposed) return -1;
    String quoted(String arg) =>
        '"${arg.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
    final line = [
      for (final command in commands) command.map(quoted).join(' '),
    ].join('; ').toNativeUtf8();
    try {
      return _player.mpv.mpv_command_string(_player.ctx, line.cast());
    } finally {
      calloc.free(line);
    }
  }

  @override
  Future<void> dispose() async {
    _next = null;
    _playlistGeneration++;
    await _playlistWrite;
    _player.onLoadHooks.remove(_onLoad);
    await _player.dispose();
  }
}

class MediaKitSourceException implements Exception {
  const MediaKitSourceException(this.message);
  final String message;

  @override
  String toString() => 'MediaKitSourceException: $message';
}

/// Windows opened a local file but could not read its audio. The player can
/// try the bundled decoder without retrying device or network errors.
class MediaKitFileException extends MediaKitSourceException {
  const MediaKitFileException(super.message);
}

/// The Windows and Linux deck: one libmpv player through media_kit, with the
/// equalizer as an mpv audio filter chain. [playbackSpeed] and
/// [playbackPitch] apply through mpv's speed and the same chain (see
/// [MpvTempo]).
///
/// Gapless uses the native playlist on this same output, including exclusive
/// mode. AutoMix still owns separate decks while it is enabled.
class MediaKitPlaybackDeck
    implements
        PlaybackDeck,
        QueuedPlaybackDeck,
        SongPartsDeck,
        MpvSongPartsPlayer {
  /// Without [songPartsAvailable] the deck plays whole songs only.
  MediaKitPlaybackDeck({
    required this.playerId,
    MpvEngine? engine,
    bool songPartsAvailable = true,
    SongPartsServer songPartsServer = const BackendSongPartsServer(),
  }) : _engine = engine ?? debugEngineFactory?.call() ?? MediaKitEngine(),
       _songPartsAvailable =
           songPartsAvailable &&
           const {
             TargetPlatform.windows,
             TargetPlatform.linux,
           }.contains(defaultTargetPlatform) {
    _parts = MpvSongParts(this, songPartsServer);
    for (final part in _partsOrder) {
      part.addListener(_songPartsChanged);
    }
    playbackEqualizer.addListener(_equalizerChanged);
    playbackSpeed.addListener(_equalizerChanged);
    playbackPitch.addListener(_equalizerChanged);
    playbackMixGainChanges.addListener(_outputVolumeChanged);
    playbackSoftwareOutputGain.addListener(_softwareOutputGainChanged);
    playbackExclusiveOutput.addListener(_exclusiveChanged);
    playbackExclusiveDevice.addListener(_exclusiveChanged);
    playbackOutputTuning.addListener(_exclusiveChanged);
    playbackOutputDevice.addListener(_outputDeviceChanged);
    _subscriptions.addAll([
      _engine.completed.listen((done) {
        if (!done ||
            _disposed ||
            _state != PlaybackDeckState.playing ||
            _nextSource != null ||
            _failure?.error is MediaKitFileException) {
          return;
        }
        if (_waitingForAudio &&
            _pendingLoad == null &&
            _seekedTo == null &&
            _engine.position == Duration.zero) {
          _failSource(_noFrames);
          return;
        }
        _setState(PlaybackDeckState.completed);
        _completions.add(null);
      }),
      _engine.duration.listen((value) {
        if (_disposed || value <= Duration.zero) return;
        _duration = value;
        _durations.add(value);
        if (!_waitingForAudio) _finishLoad(null);
      }),
      _engine.sampleRate.listen((rate) {
        if (_disposed || rate <= 0) return;
        if (_waitingForAudio) {
          _waitingForAudio = false;
          _finishLoad(null);
        }
        if (rate == _sampleRate) return;
        _sampleRate = rate;
        // Band frequencies are limited to 45% of the rate.
        _equalizerChanged();
      }),
      _engine.errors.listen(_onError),
      _engine.outputNotes.listen(_onOutputNote),
    ]);
    _live.add(this);
    if (_songPartsAvailable && playbackSongPartsModel.value != null) {
      _equalizerWrite = _probePartsFilters();
    }
    // At once, so a source opened right away already plays at the current
    // speed and pitch.
    _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
  }

  final String playerId;
  final MpvEngine _engine;
  final bool _songPartsAvailable;
  late final MpvSongParts _parts;

  static bool? _available;

  @visibleForTesting
  static bool? debugAvailableOverride;

  /// Supplies the engine of decks created without one, in tests.
  @visibleForTesting
  static MpvEngine Function()? debugEngineFactory;

  /// True once libmpv is loaded. A missing library (for example no libmpv
  /// package on Linux) leaves the app on the audioplayers deck.
  static bool get isAvailable {
    final override = debugAvailableOverride;
    if (override != null) return override;
    return _available ??= () {
      try {
        MediaKit.ensureInitialized();
        return true;
      } catch (error) {
        _log.e('libmpv is unavailable, playing through audioplayers: $error');
        return false;
      }
    }();
  }

  static const _loadTimeout = Duration(seconds: 20);
  static const _noFrames = MediaKitFileException(
    'File ended before the first audio frame',
  );

  /// The decks not yet disposed, for [releaseOutputs].
  static final _live = <MediaKitPlaybackDeck>{};
  static AppLifecycleListener? _exitListener;

  /// Desktop startup: gives the audio device back when the app is asked to
  /// quit. Nothing else closes it: the process would end with the stream
  /// open, and an exclusive device has been reported to stay silent after
  /// that until it is plugged in again.
  static void releaseOutputsOnExit() {
    _exitListener ??= AppLifecycleListener(
      onExitRequested: () async {
        try {
          await releaseOutputs();
        } catch (error) {
          // The quit goes on whatever happens here.
          _log.w('Closing the audio output before quitting: $error');
        }
        return AppExitResponse.exit;
      },
    );
  }

  /// Stops every deck and waits, for [timeout] at most, until libmpv has
  /// closed its audio output.
  static Future<void> releaseOutputs({
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    final decks = _live.toList();
    if (decks.isEmpty) return;
    final watch = Stopwatch()..start();
    // The quit waits for this, so a stop held up behind a source that is
    // still opening does not get longer than the same limit.
    final closed = await Future.wait([
      for (final deck in decks)
        deck._releaseOutput(timeout).timeout(timeout, onTimeout: () => false),
    ]);
    _log.i(
      closed.contains(false)
          ? 'An audio output was still open ${watch.elapsedMilliseconds} ms '
                'after the quit request'
          : 'Audio output closed for quitting '
                '(${watch.elapsedMilliseconds} ms)',
    );
  }

  final _states = StreamController<PlaybackDeckState>.broadcast();
  final _durations = StreamController<Duration>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  final _completions = StreamController<void>.broadcast();
  ({String source, double volume})? _nextSource;
  int _nextRevision = 0;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  PlaybackDeckState _state = PlaybackDeckState.stopped;
  AsyncError? _failure;
  Completer<MediaKitSourceException?>? _pendingLoad;
  bool _waitingForAudio = false;
  Duration? _duration;
  Duration? _positionInterval;
  bool Function()? _positionWanted;
  Timer? _positionTimer;
  int _token = 0;
  bool _disposed = false;
  double _gain = 1;

  /// The source last opened, for reopening it when exclusive output fails.
  String? _source;

  /// Whether it is open.
  bool _loaded = false;

  /// Where the song was when [_releaseOutput] stopped the engine, which
  /// reports zero from then on. Null while the engine is in use.
  Duration? _releasedAt;

  /// Output notes already logged, each once: they repeat with every song.
  final _loggedNotes = <String>{};
  final _warningClock = Stopwatch();
  int _warningsHeld = 0;

  /// The output property as last set; null before the first set.
  ({String name, String value})? _output;

  /// The values set by hand that mpv has now; it starts with its own.
  Map<String, String> _tuning = const {};

  bool _exclusive = false;
  bool _usesEndpointGain = false;
  Future<void> _outputWrite = Future.value();

  /// Windows: the default output device that refused exclusive access
  /// (empty when its id was unknown). Songs play shared there without
  /// failing first, until another device becomes the default or the setting
  /// changes. Shared by every deck: they play to the same device.
  static String? _refusedOutput;

  @visibleForTesting
  static void debugResetRefusedOutput() => _refusedOutput = null;

  /// The reopening of a source whose exclusive output failed, while it runs.
  Future<void>? _fallback;

  /// Some drivers take an exclusive stream and never start it, and mpv
  /// reports nothing: a song that should play but has not moved for this
  /// long counts as a refusal. A laptop's speakers did so at times while
  /// Windows' spatial audio was on.
  static const _stallTimeout = Duration(seconds: 3);

  /// Tests shorten [_stallTimeout].
  @visibleForTesting
  static Duration? debugStallTimeout;

  /// Checks per [_stallTimeout]. Counting checks rather than reading a clock
  /// keeps an app that was busy for a moment from looking stalled.
  static const _stallChecks = 6;

  Timer? _stallTimer;

  /// The position at the last stall check, and the checks since it moved.
  Duration? _stallPosition;
  int _stillChecks = 0;

  /// The current source's audio has no decoder in this engine (AC-4 in
  /// libmpv): it stands still whatever the output does.
  bool _undecodable = false;

  /// From an exclusive failure until its source opens again: the rest of
  /// that failure's reports are not errors of the source.
  bool _refusing = false;

  /// Where the current source was last sought, for reopening it before the
  /// engine reports a position.
  Duration? _seekedTo;
  int? _sampleRate;

  /// The `af` value libmpv accepted last, null when unknown.
  String? _appliedSpec;

  /// The part of it for the equalizer, the speed and the pitch.
  String _chainSpec = '';

  /// The last `af` value with a semitone shift that libmpv refused.
  String? _rejectedSpec;
  double _chainGainDb = 0;

  /// The rate [setPlaybackRate] gave, before [playbackSpeed].
  double _rate = 1;

  /// mpv's `speed` and `audio-pitch-correction` as last set (its defaults
  /// until then).
  double _speed = 1;
  bool _pitchCorrection = true;

  bool _pitchFailed = false;

  /// Optional filters this process's libmpv lacks, found by probing once.
  static final _missingFilters = <String>{};
  static Future<void>? _probe;
  static Future<void>? _tempoProbe;
  static Future<void>? _partsProbe;

  @visibleForTesting
  static void debugResetMissingFilters() {
    _missingFilters.clear();
    _probe = null;
    _tempoProbe = null;
    _partsProbe = null;
  }

  Timer? _equalizerTimer;
  Future<void> _equalizerWrite = Future.value();

  @visibleForTesting
  Future<String> debugProperty(String name) => _engine.getProperty(name);

  @override
  PlaybackDeckState get state => _state;
  @override
  bool get isDirect => false;
  @override
  bool get needsSourceReload => false;
  @override
  PlaybackTempoSupport get tempoSupport =>
      _pitchFailed ? PlaybackTempoSupport.speedOnly : PlaybackTempoSupport.full;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;
  @override
  Stream<Duration> get onDurationChanged => _durations.stream;
  @override
  Stream<Duration> get onPositionChanged => _positions.stream;
  @override
  Stream<void> get onPlayerComplete => _completions.stream;

  @override
  bool get canQueueNextSource => _engine is MpvPlaylistEngine;

  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    final engine = _engine;
    if (engine is! MpvPlaylistEngine || _disposed) return false;
    final token = _token;
    final revision = ++_nextRevision;
    final next = (source: source, volume: volume);
    _nextSource = next;
    // Retain the device for matching formats. A rate or channel change may
    // reopen it rather than resampling everything to the first track's format.
    if (await _engine.setProperty('gapless-audio', 'weak') < 0) {
      _nextSource = null;
      return false;
    }
    if (_disposed || token != _token || revision != _nextRevision) return false;
    try {
      await engine.appendNext(source, () async {
        if (_disposed || token != _token || revision != _nextRevision) return;
        _nextSource = null;
        _source = source;
        // The native queue calls onStarted before it tries the decoder.
        _waitingForAudio =
            defaultTargetPlatform == TargetPlatform.windows &&
            !const {'http', 'https'}.contains(Uri.tryParse(source)?.scheme);
        _seekedTo = null;
        _undecodable = false;
        _duration = null;
        _gain = volume;
        // The on_load hook blocks event delivery. Use the synchronous native
        // property setter rather than media_kit's event-acknowledged volume API.
        await _engine.setProperty('volume', _mpvVolume.toString());
        if (_disposed || token != _token || revision != _nextRevision) return;
        await _parts.nextStarts();
        if (_disposed || token != _token || revision != _nextRevision) return;
        unawaited(
          _drainOnceStarted(token, revision).catchError(
            (Object error) => _log.w('Gapless drain setting: $error'),
          ),
        );
        onStarted();
      });
      final queued = !_disposed && token == _token && revision == _nextRevision;
      if (queued && _nextSource != null) _parts.queued(source);
      return queued;
    } catch (_) {
      if (revision == _nextRevision) await clearNextSource();
      rethrow;
    }
  }

  /// With no following entry, completion must wait for the audible tail, so
  /// `gapless-audio` goes back to `no`. mpv decides whether the queued song
  /// keeps the open device only when that song's first audio is ready, after
  /// the load hook returns: `no` set inside the hook closes and reopens the
  /// device at every song change. `seeking` reads `yes` until that decision
  /// is made, and nothing while the file still loads.
  Future<void> _drainOnceStarted(int token, int revision) async {
    final watch = Stopwatch()..start();
    var delayMs = _startPoll.inMilliseconds;
    while (watch.elapsed < _startPollTimeout) {
      if (_disposed || token != _token || revision != _nextRevision) return;
      if (await _engine.getProperty('seeking') == 'no') {
        // Equal sample rates need not produce a second event on a handoff.
        if (_waitingForAudio &&
            await _hasAudioRate() &&
            token == _token &&
            revision == _nextRevision) {
          _waitingForAudio = false;
        }
        break;
      }
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      if (delayMs < 40) delayMs = math.min(40, delayMs * 2);
    }
    // A newer queued song or source owns the setting by now.
    if (_disposed || token != _token || revision != _nextRevision) return;
    await _engine.setProperty('gapless-audio', 'no');
    _parts.opened();
  }

  static const _startPoll = Duration(milliseconds: 20);

  /// Ten seconds: a song that has not started by then loses only the
  /// retained device, not its ending.
  static const _startPollTimeout = Duration(seconds: 10);

  @override
  Future<void> clearNextSource() async {
    _nextRevision++;
    _nextSource = null;
    if (_disposed) return;
    _parts.queued(null);
    if (_engine case final MpvPlaylistEngine engine) await engine.clearNext();
    if (!_disposed) await _engine.setProperty('gapless-audio', 'no');
  }

  void _setState(PlaybackDeckState value) {
    _state = value;
    _syncPositionTimer();
    _syncStallWatch();
    _parts.playingChanged();
    if (!_disposed) _states.add(value);
  }

  bool get _mayStall =>
      !_disposed &&
      _exclusive &&
      !_undecodable &&
      _releasedAt == null &&
      _state == PlaybackDeckState.playing;

  /// Watches the position while a song should play in exclusive mode.
  void _syncStallWatch() {
    if (!_mayStall) {
      _stallTimer?.cancel();
      _stallTimer = null;
      return;
    }
    if (_stallTimer != null) return;
    final timeout = debugStallTimeout ?? _stallTimeout;
    _stallPosition = null;
    _stillChecks = 0;
    _stallTimer = Timer.periodic(
      timeout ~/ _stallChecks,
      (_) => unawaited(_checkStall()),
    );
  }

  Future<void> _checkStall() async {
    if (!_mayStall) {
      _syncStallWatch();
      return;
    }
    final position = _engine.position;
    if (position != _stallPosition ||
        _pendingLoad != null ||
        _fallback != null ||
        _parts.isWaiting) {
      // Moving, waiting for the parts of the song, or opening a source: the
      // wait starts again.
      _stallPosition = position;
      _stillChecks = 0;
      return;
    }
    if (++_stillChecks < _stallChecks) return;
    // A stream that waits for data has not stalled.
    if (await _engine.getProperty('paused-for-cache') == 'yes') {
      _stillChecks = 0;
      return;
    }
    if (!_mayStall || _fallback != null || _engine.position != position) {
      return;
    }
    _log.w('Exclusive output played nothing; the song plays shared');
    _fallback ??= _fallBackToShared()
        .catchError((Object error) => _log.w('Shared output fallback: $error'))
        .whenComplete(() => _fallback = null);
  }

  // "Option af: lavfi-x doesn't exist." and "Error parsing option af".
  static bool _isRejectedFilterValue(MpvLogError error) =>
      error.text.toLowerCase().contains('option af');

  static bool _isFilterError(MpvLogError error) =>
      _isRejectedFilterValue(error) ||
      error.prefix.contains('lavfi') ||
      error.prefix.startsWith('af') ||
      error.prefix.contains('Parsed_') ||
      error.text.toLowerCase().contains('filter');

  // Errors that stop the current source. Decoder errors are often a single
  // damaged frame and playback continues.
  static bool _isSourceError(MpvLogError error) =>
      !(error.prefix == 'cplayer' &&
          error.text.trimLeft().startsWith('Can not open external file ')) &&
      (const {'file', 'stream', 'ao', 'cplayer'}.contains(error.prefix) ||
          error.prefix.startsWith('demux') ||
          error.prefix.startsWith('stream'));

  // "Could not open/initialize audio device -> no sound.": every audio
  // driver failed, so mpv dropped the audio of the current source.
  static bool _isOutputFailure(MpvLogError error) =>
      error.prefix == 'cplayer' &&
      error.text.toLowerCase().contains('audio device');

  void _onError(MpvLogError error) {
    if (_disposed) return;
    if (_parts.isAbout(error.text)) {
      if (_isRejectedFilterValue(error)) return;
      _log.w('mpv ${error.prefix}: ${error.text}');
      _appliedSpec = null;
      _parts.failed();
      return;
    }
    if (_exclusive || _refusing) {
      // A driver that refuses exclusive access is reported before mpv tries
      // the next one; only the final failure stops the source.
      if (error.prefix == 'ao' || error.prefix.startsWith('ao/')) {
        _log.w('mpv ${error.prefix}: ${error.text}');
        return;
      }
      if (_isOutputFailure(error)) {
        if (_exclusive) {
          _log.w('Exclusive output unavailable: ${error.text}');
          _fallback ??= _fallBackToShared()
              .catchError(
                (Object error) => _log.w('Shared output fallback: $error'),
              )
              .whenComplete(() => _fallback = null);
        }
        return;
      }
    }
    if (_isFilterError(error)) {
      // A rejected `af` value is handled through the property's result,
      // including the filter probes of _probeFilters.
      if (_isRejectedFilterValue(error)) return;
      _log.w('mpv ${error.prefix}: ${error.text}');
      if (error.text.contains('mornye_tempo')) {
        // The speed a shift through scaletempo set needs that filter; play
        // the unshifted speed instead and keep this chain from returning.
        _rejectedSpec = _chainSpec;
        _setPitchFailed(true);
        final unshifted = _tempoFor(
          PlaybackPitch(followsRate: playbackPitch.value.followsRate),
        );
        _equalizerWrite = _equalizerWrite.then(
          (_) => _applyTempo(
            unshifted,
          ).catchError((Object error) => _log.w('Unshifted speed: $error')),
        );
      }
      // mpv disabled the filter; the next change sets the chain again.
      _appliedSpec = null;
      if (_mix != null) _parts.failed();
      if (playbackEqualizer.value.enabled) {
        reportEqualizerError(
          playerId,
          'Equalizer is unavailable on this output: ${error.text}',
        );
      }
      return;
    }
    if (error.prefix == 'ad' &&
        error.text.startsWith('Failed to initialize a decoder')) {
      _undecodable = true;
    }
    // FFmpeg can reject an ID3 text field while the audio still opens.
    // Apply the same source-error policy during preparation and playback.
    if (!_isSourceError(error)) {
      _log.w('mpv ${error.prefix}: ${error.text}');
      return;
    }
    final unreadable =
        _waitingForAudio &&
        error.prefix == 'cplayer' &&
        (error.text.startsWith('Failed to recognize file format') ||
            error.text.startsWith('No video or audio streams selected'));
    if (_pendingLoad != null) {
      final message = '${error.prefix}: ${error.text}';
      _finishLoad(
        unreadable
            ? MediaKitFileException(message)
            : MediaKitSourceException(message),
      );
      return;
    }
    if (_state == PlaybackDeckState.stopped) {
      _log.w('mpv ${error.prefix}: ${error.text}');
      return;
    }
    _failSource(
      unreadable
          ? MediaKitFileException(error.text)
          : MediaKitSourceException(error.text),
    );
  }

  void _failSource(MediaKitSourceException failure) {
    _waitingForAudio = false;
    _failure = AsyncError(failure, StackTrace.current);
    _states.addError(failure, _failure!.stackTrace);
  }

  void _finishLoad(MediaKitSourceException? error) {
    final pending = _pendingLoad;
    if (pending != null && !pending.isCompleted) pending.complete(error);
  }

  static const _warningInterval = Duration(seconds: 5);

  /// Keeps the output's account of itself in the log: the device period,
  /// buffer and format once each, and faults such as an underrun, which can
  /// repeat many times a second, at most once per [_warningInterval].
  void _onOutputNote(MpvOutputNote note) {
    if (_disposed) return;
    final line = 'mpv ${note.prefix}: ${note.text}';
    if (!note.warning) {
      // Not counted as logged while logging is off, so the lines are there
      // once the listener turns it on and plays the next song.
      if ((LogBuffer.loggingEnabled || kDebugMode) &&
          _loggedNotes.length < 200 &&
          _loggedNotes.add(line)) {
        _log.i(line);
      }
      return;
    }
    if (_warningClock.isRunning && _warningClock.elapsed < _warningInterval) {
      _warningsHeld++;
      return;
    }
    _log.w(_warningsHeld == 0 ? line : '$line ($_warningsHeld more before)');
    _warningsHeld = 0;
    _warningClock
      ..reset()
      ..start();
  }

  /// Stops the engine without a deck state change, which the player would
  /// save as the end of the song. `stop` returns before libmpv is idle,
  /// where it closes the output, so this waits for that. False when the
  /// output was still open after [timeout].
  Future<bool> _releaseOutput(Duration timeout) async {
    if (_disposed) return true;
    _releasedAt ??= _engine.position;
    _syncPositionTimer();
    _syncStallWatch();
    final watch = Stopwatch()..start();
    try {
      await _engine.stop();
      while ((await _engine.getProperty('current-ao')).isNotEmpty) {
        if (_disposed) return true;
        if (watch.elapsed >= timeout) return false;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return true;
    } catch (error) {
      _log.w('Closing the audio output: $error');
      return false;
    }
  }

  /// Waits until libmpv has closed its audio output after [stop], which it
  /// does once idle, so another engine can open a device this deck held in
  /// exclusive mode. False when the output was still open after [timeout].
  Future<bool> outputClosed({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final watch = Stopwatch()..start();
    try {
      while (!_disposed &&
          (await _engine.getProperty('current-ao')).isNotEmpty) {
        if (watch.elapsed >= timeout) return false;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return true;
    } catch (error) {
      _log.w('Waiting for the audio output to close: $error');
      return false;
    }
  }

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    _positionInterval = interval;
    _positionWanted = wanted;
    _positionTimer?.cancel();
    _positionTimer = null;
    _syncPositionTimer();
  }

  /// Positions are published only while playing, so the timer runs only
  /// then: an idle deck does not wake the isolate.
  void _syncPositionTimer() {
    final interval = _positionInterval;
    if (_disposed ||
        interval == null ||
        _releasedAt != null ||
        _state != PlaybackDeckState.playing) {
      _positionTimer?.cancel();
      _positionTimer = null;
      return;
    }
    // A timer rather than frames: AutoMix runs with the display asleep.
    _positionTimer ??= Timer.periodic(interval, (_) {
      if (!_disposed &&
          _state == PlaybackDeckState.playing &&
          (_positionWanted?.call() ?? true)) {
        _positions.add(_engine.position);
      }
    });
  }

  @override
  Future<void> configureOutput() => _applyExclusive();

  void _exclusiveChanged() {
    if (_disposed) return;
    // Turning the setting on again (another device on Linux, or another
    // format) tries a device that refused exclusive access again.
    _refusedOutput = null;
    unawaited(
      _applyExclusive(
        reload: true,
      ).catchError((Object error) => _log.w('Exclusive output: $error')),
    );
  }

  /// Another device became the default output: the next song tries
  /// exclusive mode there, even if the previous device refused it.
  void _outputDeviceChanged() {
    if (_disposed) return;
    final refused = _refusedOutput;
    if (refused == null || refused == playbackOutputDevice.value) return;
    _refusedOutput = null;
    if (playbackExclusiveOutput.value && !_exclusive) {
      playbackExclusiveStatus.value = ExclusiveOutputStatus.pending;
    }
  }

  /// Windows reports the default output's changes ([playbackOutputDevice]),
  /// so a refusal there is remembered per device. Elsewhere each source
  /// tries exclusive access again.
  static bool get _remembersRefusal =>
      defaultTargetPlatform == TargetPlatform.windows;

  static bool get _outputRefused {
    final refused = _refusedOutput;
    return _remembersRefusal &&
        refused != null &&
        (refused.isEmpty || refused == playbackOutputDevice.value);
  }

  /// The mpv property that selects the output: `audio-exclusive` for
  /// WASAPI, or on Linux `audio-device`, an ALSA `hw:` device that bypasses
  /// the sound server.
  static ({String name, String value}) _outputFor({required bool exclusive}) {
    if (defaultTargetPlatform == TargetPlatform.linux) {
      final device = playbackExclusiveDevice.value;
      return (
        name: 'audio-device',
        value: exclusive && device.isNotEmpty ? device : 'auto',
      );
    }
    return (name: 'audio-exclusive', value: exclusive ? 'yes' : 'no');
  }

  /// Sets the output for [playbackExclusiveOutput]: shared on a device that
  /// refused exclusive access. With [reload] a change applies at once,
  /// reopening the output of the open source. Otherwise a source that is
  /// still open keeps its output, and [_load] applies the change to the
  /// next one: the player configures the output before it stops the
  /// previous song, whose output would otherwise open again in the new
  /// mode just before it ends.
  Future<void> _applyExclusive({bool reload = false}) {
    final write = _outputWrite.then((_) => _configureOutput(reload: reload));
    _outputWrite = write.catchError((Object _) {});
    return write;
  }

  /// Writes what [playbackOutputTuning] changes while the output is
  /// exclusive, and mpv's own values otherwise: the system's mixer has a
  /// format of its own. True when something changed.
  Future<bool> _syncTuning() async {
    final wanted = _exclusive
        ? mpvOutputOptions(playbackOutputTuning.value)
        : const <String, String>{};
    final sent = _tuning;
    if (mapEquals(wanted, sent)) return false;
    _tuning = wanted;
    for (final MapEntry(key: name, value: own) in _mpvOutputDefaults.entries) {
      final value = wanted[name] ?? own;
      if (_disposed || value == (sent[name] ?? own)) continue;
      if (await _engine.setProperty(name, value) < 0) {
        _log.w('This output takes no $name of $value');
      }
    }
    return true;
  }

  Future<void> _configureOutput({required bool reload}) async {
    final fallback = _fallback;
    if (fallback != null) await fallback;
    if (_disposed) return;
    final refused =
        playbackExclusiveOutput.value &&
        (_outputRefused ||
            (_remembersRefusal && playbackSoftwareOutputGain.value == null));
    final target = _outputFor(
      exclusive: playbackExclusiveOutput.value && !refused,
    );
    if (target == _output) {
      if (refused) {
        playbackExclusiveStatus.value = ExclusiveOutputStatus.unavailable;
      }
      if (!_exclusive && _state == PlaybackDeckState.stopped) {
        await _setEndpointGainEnabled(false);
      }
      if (reload || _state == PlaybackDeckState.stopped) {
        final changed = await _syncTuning();
        if (changed && !_disposed && _state != PlaybackDeckState.stopped) {
          await _engine.command(const ['ao-reload']);
        }
      }
      return;
    }
    if (!reload && _state != PlaybackDeckState.stopped) return;
    final wasExclusive = _exclusive;
    _output = target;
    _exclusive = target != _outputFor(exclusive: false);
    _syncStallWatch();
    playbackExclusiveStatus.value = refused
        ? ExclusiveOutputStatus.unavailable
        : ExclusiveOutputStatus.pending;
    if (_exclusive) await _setEndpointGainEnabled(true);
    if (_disposed) return;
    if (await _engine.setProperty(target.name, target.value) < 0) {
      _output = null;
      _exclusive = wasExclusive;
      _syncStallWatch();
      await _setEndpointGainEnabled(wasExclusive);
      playbackExclusiveStatus.value = ExclusiveOutputStatus.unavailable;
      return;
    }
    await _syncTuning();
    if (reload && !_disposed && _state != PlaybackDeckState.stopped) {
      await _engine.command(const ['ao-reload']);
      if (_exclusive && _output == target) {
        playbackExclusiveStatus.value = ExclusiveOutputStatus.active;
      }
    }
    if (!_exclusive && _output == target) await _setEndpointGainEnabled(false);
  }

  /// The device refused exclusive access: this source plays through the
  /// system mixer. mpv drops audio whose output failed, so the source opens
  /// again where it was. On Windows the device is remembered, so the next
  /// songs play shared there at once; elsewhere the next source tries
  /// exclusive mode again.
  Future<void> _fallBackToShared() async {
    _refusing = true;
    try {
      final token = _token;
      final source = _source;
      // The engine reports zero until a source plays; a source that failed
      // as it opened restarts where it was sought, if anywhere.
      final reported = _engine.position;
      final position = reported > Duration.zero
          ? reported
          : (_seekedTo ?? Duration.zero);
      final shared = _outputFor(exclusive: false);
      _output = shared;
      _exclusive = false;
      _syncStallWatch();
      playbackExclusiveStatus.value = ExclusiveOutputStatus.unavailable;
      if (_remembersRefusal) {
        _refusedOutput = playbackOutputDevice.value;
        // mpv follows a new default output at once, so the device that
        // refused may be one whose change is not reported here yet.
        final device = await playbackOutputDeviceQuery();
        if (device != null && _refusedOutput != null) _refusedOutput = device;
        _log.i('This output refused exclusive mode; songs play shared on it');
      }
      if (await _engine.setProperty(shared.name, shared.value) < 0) {
        _output = null;
        throw const MediaKitSourceException(
          'Could not select the shared audio output',
        );
      }
      await _syncTuning();
      if (_disposed || token != _token || source == null) return;
      // A pending load completes when the reopened source reports its
      // duration.
      await clearNextSource();
      await _parts.closed();
      if (_disposed || token != _token) return;
      _refusing = false;
      await _engine.open(source);
      if (_disposed || token != _token) return;
      if (_output == shared) await _setEndpointGainEnabled(false);
      if (_disposed || token != _token) return;
      if (position > Duration.zero) await _engine.seek(position);
      if (_disposed || token != _token) return;
      // Whether the song should be heard is the deck's state now: the
      // player may have started it while it opened again. A song still
      // loading starts once the player has it.
      if (_state == PlaybackDeckState.playing) await _engine.play();
      _parts.opened();
    } finally {
      _refusing = false;
    }
  }

  // mpv's volume is cubic: 100 * cbrt(linear gain). The equalizer gain and a
  // normalization raise may add up to +12 dB, within the engine's volume-max.
  // In exclusive mode the system volume applies here where Windows would
  // apply it in software (see [playbackSoftwareOutputGain]).
  double get _mpvVolume {
    final linear =
        _gain.clamp(0.0, 4.0) *
        playbackMixGain *
        math.pow(10, _chainGainDb / 20) *
        (_usesEndpointGain
            ? (playbackSoftwareOutputGain.value ?? 0).clamp(0.0, 1.0)
            : 1);
    return 100 * math.pow(linear.clamp(0.0, 4.0), 1 / 3).toDouble();
  }

  void _softwareOutputGainChanged() {
    if (_usesEndpointGain) _outputVolumeChanged();
    final canUseExclusive =
        playbackSoftwareOutputGain.value != null && !_outputRefused;
    if (_remembersRefusal &&
        playbackExclusiveOutput.value &&
        canUseExclusive != _exclusive) {
      unawaited(
        _applyExclusive(reload: true).catchError(
          (Object error) => _log.w('Endpoint volume unavailable: $error'),
        ),
      );
    }
  }

  /// Attenuate before opening an exclusive output. Keep that attenuation
  /// until the old output has closed and Windows owns the volume again.
  Future<void> _setEndpointGainEnabled(bool enabled) async {
    if (_usesEndpointGain == enabled) return;
    _usesEndpointGain = enabled;
    if (_disposed || playbackSoftwareOutputGain.value == 1) return;
    await _engine.setVolume(_mpvVolume);
  }

  @override
  Future<void> setVolume(double volume) async {
    _gain = volume;
    await _engine.setVolume(_mpvVolume);
  }

  void _outputVolumeChanged() {
    if (_disposed) return;
    unawaited(
      _engine
          .setVolume(_mpvVolume)
          .catchError((Object error) => _log.w('Output volume: $error')),
    );
  }

  /// Applies at once, through the same serialized write as the filters: a
  /// semitone shift without `rubberband` changes the chain with the speed.
  @override
  Future<void> setPlaybackRate(double rate) {
    if (rate <= 0) return Future.value();
    _rate = rate;
    _equalizerTimer?.cancel();
    _equalizerTimer = null;
    return _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
  }

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) =>
      _load(url);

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
    path,
    requiresDsd: requiresDsd,
    waitForAudio: defaultTargetPlatform == TargetPlatform.windows,
  );

  Future<bool> _hasAudioRate() async {
    final rate = await _engine.getProperty('audio-params/samplerate');
    return (int.tryParse(rate) ?? 0) > 0;
  }

  // A copied file can have a complete header (including the duration) but
  // no audio frames. While paused, media_kit does not forward that EOF.
  // The sample-rate event normally finishes the load before the first poll.
  Future<MediaKitSourceException?> _waitForFileAudio(
    Completer<MediaKitSourceException?> load,
  ) async {
    bool waiting() => identical(_pendingLoad, load) && !load.isCompleted;
    while (waiting()) {
      await load.future.timeout(
        const Duration(milliseconds: 250),
        onTimeout: () => null,
      );
      if (!waiting()) break;
      final ended = await _engine.getProperty('eof-reached');
      if (!waiting()) break;
      final hasAudio = await _hasAudioRate();
      if (!waiting()) break;
      if (hasAudio) return null;
      if (ended == 'yes' && _fallback == null) {
        return _noFrames;
      }
    }
    if (!load.isCompleted) return null;
    return load.future;
  }

  Future<void> _load(
    String source, {
    bool requiresDsd = false,
    bool waitForAudio = false,
  }) async {
    await stop();
    // A fallback still reopening the previous source stops once it sees the
    // new token; it finishes first, so the two do not open at once.
    final fallback = _fallback;
    if (fallback != null) await fallback;
    final token = ++_token;
    final loaded = Completer<MediaKitSourceException?>();
    _pendingLoad = loaded;
    _waitingForAudio = waitForAudio;
    _failure = null;
    _duration = null;
    _releasedAt = null;
    _source = source;
    _seekedTo = null;
    _undecodable = false;
    MediaKitSourceException? error;
    try {
      // The output the player configured while the previous song played.
      await _applyExclusive();
      if (_disposed || token != _token) return;
      final options = await _parts.opening(source);
      if (_disposed || token != _token) return;
      await _engine.open(source, options: options);
      final ready = waitForAudio ? _waitForFileAudio(loaded) : loaded.future;
      error = await ready.timeout(
        _loadTimeout,
        onTimeout: () => waitForAudio && _undecodable
            ? const MediaKitFileException('Audio decoder unavailable')
            : const MediaKitSourceException('Timed out opening the source'),
      );
    } finally {
      if (identical(_pendingLoad, loaded)) {
        _pendingLoad = null;
        _waitingForAudio = false;
      }
    }
    if (_disposed || token != _token) return;
    if (error != null) {
      await _engine.stop();
      // libmpv converts DSD to PCM when its FFmpeg build has the decoder.
      if (requiresDsd) throw UsbDsdUnavailable();
      throw error;
    }
    if (_exclusive) {
      playbackExclusiveStatus.value = ExclusiveOutputStatus.active;
    }
    _loaded = true;
    _parts.opened();
  }

  @override
  Future<void> cancelPreparation() async {
    if (_pendingLoad != null) await stop();
  }

  @override
  Future<void> resume() async {
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
    await _engine.play();
    _setState(PlaybackDeckState.playing);
  }

  @override
  Future<void> pause() async {
    await _engine.pause();
    _setState(PlaybackDeckState.paused);
  }

  @override
  Future<void> seek(Duration position) async {
    _seekedTo = position;
    await _parts.seek(position, () => _engine.seek(position));
    if (!_disposed) _positions.add(position);
  }

  @override
  Future<void> stop() async {
    _token++;
    _loaded = false;
    _waitingForAudio = false;
    await clearNextSource();
    _finishLoad(null);
    await _engine.stop();
    _duration = null;
    _setState(PlaybackDeckState.stopped);
    await _parts.closed();
  }

  /// Each deck owns its own libmpv instance, which cannot hand its output to
  /// another; the next deck starts on the completion event instead.
  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;

  @override
  Future<Duration?> getCurrentPosition() async {
    final released = _releasedAt;
    if (released != null) return released;
    // Asked directly: media_kit's cached position trails a pause or seek.
    final seconds = double.tryParse(await _engine.getProperty('time-pos'));
    if (seconds == null || !seconds.isFinite) return _engine.position;
    return Duration(microseconds: (seconds * 1000000).round());
  }

  @override
  Future<Duration?> getDuration() async => _duration;

  void _equalizerChanged() {
    // Every change sets the chain again, so slider drags coalesce. Speed and
    // pitch changes take the same path, since a shift lives in the chain.
    _equalizerTimer ??= Timer(const Duration(milliseconds: 80), () {
      _equalizerTimer = null;
      _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
    });
  }

  MpvAudioFilterChain _chainFor(EqualizerSettings settings) =>
      MpvAudioFilterChain.fromEqualizer(
        settings,
        sampleRate: _sampleRate,
        unavailable: _missingFilters,
      );

  /// Learns which optional filters libmpv lacks. mpv checks `lavfi-NAME`
  /// when the property is set, before any audio flows through it, so the
  /// first deck probes once while it has no source.
  Future<void> _probeFilters() => _probe ??= () async {
    for (final name in MpvAudioFilterChain.optionalFilters) {
      if (await _engine.setProperty('af', '@mornye_probe:lavfi-$name') < 0) {
        _missingFilters.add(name);
      }
    }
    await _engine.setProperty('af', '');
    _appliedSpec = '';
    if (_missingFilters.isNotEmpty) {
      _log.i('libmpv lacks the audio filters $_missingFilters');
    }
  }();

  /// Like [_probeFilters], for the filters that mix the parts of a song.
  Future<void> _probePartsFilters() => _partsProbe ??= () async {
    for (final name in MpvPartsMix.filters) {
      if (await _engine.setProperty('af', '@mornye_probe:lavfi-$name') < 0) {
        _missingFilters.add(name);
      }
    }
    await _engine.setProperty('af', '');
    _appliedSpec = '';
    if (MpvPartsMix.filters.any(_missingFilters.contains)) {
      _log.i('libmpv cannot mix the parts of a song');
      notifyPlaybackTempoSupportChanged();
    }
  }();

  void _songPartsChanged() {
    if (_disposed || !_songPartsAvailable) return;
    _parts.orderChanged();
  }

  static final _partsOrder = <Listenable>[
    playbackSongLevels,
    playbackSongLevelsArmed,
    playbackSongPartsModel,
  ];

  @override
  bool get takesSongsApart =>
      _songPartsAvailable && !MpvPartsMix.filters.any(_missingFilters.contains);

  @override
  Future<SongPartsReading> readSongParts() async =>
      takesSongsApart ? await _parts.read() : SongPartsReading.off;

  @override
  MpvEngine get engine => _engine;
  @override
  String? get openSource => _loaded ? _source : null;
  @override
  bool get isPlaying => _state == PlaybackDeckState.playing;
  @override
  bool get ownsBuffer => !_tuning.containsKey('audio-buffer');
  @override
  Duration? get songDuration => _duration;
  @override
  Future<Duration> songPosition() async =>
      await getCurrentPosition() ?? Duration.zero;

  /// The filters of the parts, in front of the equalizer's.
  MpvPartsMix? _mix;

  String _withParts(String spec) =>
      [if (_mix case final mix?) mix.spec, if (spec.isNotEmpty) spec].join(',');

  @override
  Future<bool> setPartsMix(
    MpvPartsMix? mix, {
    List<List<String>> before = const [],
    List<List<String>> after = const [],
    bool starting = false,
  }) {
    Future<bool> write() async {
      if (_disposed) return false;
      _mix = mix;
      final spec = _withParts(_chainSpec);
      final code = starting
          ? await _engine.setProperty('af', spec)
          : await _engine.commands([
              ...before,
              ['set', 'af', spec],
              ...after,
            ]);
      _appliedSpec = code < 0 ? null : spec;
      return code >= 0;
    }

    // Nothing may hold up mpv's hook.
    if (starting) return write();
    final done = _equalizerWrite.then((_) => write());
    _equalizerWrite = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  /// Like [_probeFilters], for the filters a semitone shift prefers. Probed
  /// apart, once a shift is first asked for.
  Future<void> _probeTempoFilters() => _tempoProbe ??= () async {
    final missing = <String>{};
    for (final name in MpvTempo.optionalFilters) {
      if (await _engine.setProperty('af', '@mornye_probe:lavfi-$name') < 0) {
        missing.add(name);
      }
    }
    await _engine.setProperty('af', '');
    _appliedSpec = '';
    _missingFilters.addAll(missing);
    if (missing.isNotEmpty) {
      _log.i('libmpv lacks $missing; pitch shifts use scaletempo');
    }
  }();

  MpvTempo _tempoFor(PlaybackPitch pitch) => MpvTempo.of(
    _rate * playbackSpeed.value,
    pitch,
    unavailable: _missingFilters,
  );

  Future<void> _applyTempo(MpvTempo tempo) async {
    if (tempo.pitchCorrection != _pitchCorrection) {
      _pitchCorrection = tempo.pitchCorrection;
      await _engine.setProperty(
        'audio-pitch-correction',
        tempo.pitchCorrection ? 'yes' : 'no',
      );
    }
    if (tempo.speed != _speed) {
      _speed = tempo.speed;
      await _engine.setSpeed(tempo.speed);
    }
  }

  void _setPitchFailed(bool failed) {
    if (failed == _pitchFailed) return;
    _pitchFailed = failed;
    notifyPlaybackTempoSupportChanged();
  }

  // Features the listener turned on that this libmpv cannot apply.
  String? _missingFeatures(EqualizerSettings settings) {
    final missing = [
      if (settings.balance != 0 && _missingFilters.contains('stereotools'))
        'balance',
      if (settings.compressor && _missingFilters.contains('acompressor'))
        'compressor',
      for (final (type, name) in const [
        (EqualizerFilterType.lowShelf, 'lowshelf'),
        (EqualizerFilterType.highShelf, 'highshelf'),
      ])
        if (settings.parametric &&
            _missingFilters.contains(name) &&
            settings.filters.any(
              (filter) => filter.enabled && filter.type == type,
            ))
          type == EqualizerFilterType.lowShelf
              ? 'low shelf filter'
              : 'high shelf filter',
    ];
    if (missing.isEmpty) return null;
    return 'The ${missing.join(' and ')} is not available in this system '
        'audio library';
  }

  Future<void> _applyChainGain(MpvAudioFilterChain chain) async {
    if (chain.volumeGainDb == _chainGainDb) return;
    _chainGainDb = chain.volumeGainDb;
    await _engine.setVolume(_mpvVolume);
  }

  /// Sets the filter chain, the speed and the pitch correction for the
  /// current equalizer, [playbackSpeed] and [playbackPitch].
  Future<void> _syncEqualizer() async {
    if (_disposed) return;
    final settings = playbackEqualizer.value;
    final pitch = playbackPitch.value;
    try {
      if (settings.enabled) await _probeFilters();
      if (pitch.semitones != 0) await _probeTempoFilters();
      if (_disposed) return;
      final equalizer = _chainFor(settings);
      // The speed with the pitch following it or kept, without a shift.
      final unshifted = _tempoFor(
        PlaybackPitch(followsRate: pitch.followsRate),
      );
      var tempo = _tempoFor(pitch);
      var chain = equalizer.withTempo(tempo);
      var pitchFailed = false;
      if (pitch.semitones != 0 && chain.spec == _rejectedSpec) {
        pitchFailed = true;
        tempo = unshifted;
        chain = equalizer.withTempo(tempo);
      }
      // mpv keeps filters whose settings did not change and recreates the
      // graph, which also applies changes during playback.
      if (_withParts(chain.spec) != _appliedSpec) {
        var code = await _engine.setProperty('af', _withParts(chain.spec));
        if (_disposed) return;
        if (code < 0 && pitch.semitones != 0 && !pitchFailed) {
          // The equalizer may still work without the shift.
          _log.w('Pitch shift unavailable (mpv error $code)');
          _rejectedSpec = chain.spec;
          pitchFailed = true;
          tempo = unshifted;
          chain = equalizer.withTempo(tempo);
          code = _withParts(chain.spec) == _appliedSpec
              ? 0
              : await _engine.setProperty('af', _withParts(chain.spec));
          if (_disposed) return;
        }
        if (code < 0) {
          _appliedSpec = null;
          _chainSpec = '';
          _setPitchFailed(pitch.semitones != 0);
          // A scaletempo speed without its filter would play at the wrong
          // tempo; the unshifted speed keeps the effective speed.
          await _applyTempo(unshifted);
          reportEqualizerError(
            playerId,
            settings.enabled
                ? 'Equalizer is unavailable on this output (mpv error $code)'
                : null,
          );
          return;
        }
        _appliedSpec = _withParts(chain.spec);
        _chainSpec = chain.spec;
      }
      _setPitchFailed(pitchFailed);
      await _applyTempo(tempo);
      await _applyChainGain(chain);
      reportAppliedEqualizer(playerId, settings);
      reportEqualizerError(playerId, _missingFeatures(settings));
    } catch (error) {
      _appliedSpec = null;
      if (!_disposed && settings.enabled) {
        reportEqualizerError(
          playerId,
          'Equalizer is unavailable on this output: $error',
        );
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    playbackEqualizer.removeListener(_equalizerChanged);
    for (final part in _partsOrder) {
      part.removeListener(_songPartsChanged);
    }
    reportAppliedEqualizer(playerId, null);
    playbackSpeed.removeListener(_equalizerChanged);
    playbackPitch.removeListener(_equalizerChanged);
    playbackMixGainChanges.removeListener(_outputVolumeChanged);
    playbackSoftwareOutputGain.removeListener(_softwareOutputGainChanged);
    playbackExclusiveOutput.removeListener(_exclusiveChanged);
    playbackExclusiveDevice.removeListener(_exclusiveChanged);
    playbackOutputTuning.removeListener(_exclusiveChanged);
    playbackOutputDevice.removeListener(_outputDeviceChanged);
    _equalizerTimer?.cancel();
    _positionTimer?.cancel();
    _stallTimer?.cancel();
    reportEqualizerError(playerId, null);
    await stop();
    await _parts.dispose();
    _setState(PlaybackDeckState.disposed);
    _disposed = true;
    _live.remove(this);
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _equalizerWrite;
    await _engine.dispose();
    await _states.close();
    await _durations.close();
    await _positions.close();
    await _completions.close();
  }
}
