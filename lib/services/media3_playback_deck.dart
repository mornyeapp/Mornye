import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/audio_route_info.dart';
import 'package:mornye/services/channel_playback_deck.dart';
import 'package:mornye/services/dolby_audio_file.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/streaming/stream_relay.dart';
import 'package:mornye/services/switching_playback_deck.dart';
import 'package:mornye/services/usb_output.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('Media3Deck');

/// A failure the media3 player reported after its source loaded.
class Media3PlaybackException implements Exception {
  const Media3PlaybackException(
    this.message, {
    this.errorCode,
    this.prepared = false,
  });

  final String message;

  /// The platform's error code name, such as `ERROR_CODE_DECODING_FAILED`.
  final String? errorCode;

  /// Whether the source had loaded before it failed.
  final bool prepared;

  @override
  String toString() =>
      'Media3PlaybackException: $message'
      '${errorCode == null ? '' : ' ($errorCode)'}';
}

/// Whether media3 may fetch [source]. ExoPlayer reads streams inside the
/// app, so the app's network security config applies: cleartext `http` only
/// to `localhost` and `127.0.0.1` (`network_security_config.xml`), which the
/// app's own loopback servers use. MediaPlayer fetches in the media server,
/// so audioplayers still plays `http` from other hosts, such as a NAS.
bool media3CanFetch(String source) {
  final uri = Uri.tryParse(source);
  if (uri == null || uri.scheme.toLowerCase() != 'http') return true;
  final host = uri.host.toLowerCase();
  return host == '127.0.0.1' ||
      host == 'localhost' ||
      host.endsWith('.localhost');
}

PlaybackDeckState? _eventState(Object? state) => switch (state) {
  'playing' => PlaybackDeckState.playing,
  'paused' => PlaybackDeckState.paused,
  'stopped' => PlaybackDeckState.stopped,
  'completed' => PlaybackDeckState.completed,
  _ => null,
};

/// Android: one media3 ExoPlayer in the app's own plugin
/// (`com.zarz.mornye/media3_player`), always through the platform mixer with
/// offload off. Gapless queues the next song on this same player.
///
/// The native player is created on first use. Each source owns a token, so
/// a reply or event for an earlier one cannot affect the next song.
class Media3PlaybackDeck extends ChannelPlaybackDeck
    implements QueuedPlaybackDeck, SongPartsDeck {
  Media3PlaybackDeck({required super.playerId})
    : super(channel: _channel, log: _log) {
    playbackEqualizer.addListener(_equalizerChanged);
    playbackMixGainChanges.addListener(_outputVolumeChanged);
    playbackSkipSilence.addListener(_skipSilenceChanged);
    playbackSpatialAudio.addListener(_spatialAudioChanged);
    playbackOutputTuning.addListener(_outputTuningChanged);
    playbackSpeed.addListener(_parametersChanged);
    playbackPitch.addListener(_parametersChanged);
    playbackSongLevels.addListener(_songPartsChanged);
    playbackSongLevelsArmed.addListener(_songPartsChanged);
    playbackSongPartsModel.addListener(_songPartsChanged);
  }

  static const _channel = MethodChannel('com.zarz.mornye/media3_player');

  /// False once the native player turned out to be missing from this build.
  static bool _missing = false;

  @visibleForTesting
  static bool? debugAvailableOverride;

  @visibleForTesting
  static void debugResetAvailability() => _missing = false;

  /// False when this build has no native media3 player; decks then stay on
  /// audioplayers.
  static bool get isAvailable => debugAvailableOverride ?? !_missing;

  double _gain = 1;
  ({double volume, double output, void Function() onStarted})? _next;
  bool _equalizerSent = false;
  int _equalizerRevision = 0;
  bool _equalizerFailed = false;

  /// The native player starts with silence skipping off; only a change from
  /// that is sent.
  bool _skipSilenceSent = false;

  /// The native player starts with spatialization allowed (auto); only a
  /// change from that is sent.
  bool _spatialAudioSent = true;

  /// The native player starts with its own format and buffer; only a change
  /// from that is sent.
  ({int bits, int bufferMs}) _outputSent = (bits: 0, bufferMs: 0);

  /// The rate [setPlaybackRate] gave, before [playbackSpeed].
  double _rate = 1;

  /// The native player starts at normal speed and pitch; only a change from
  /// that is sent.
  ({double speed, double pitch})? _parametersSent = (speed: 1, pitch: 1);
  Timer? _equalizerTimer;
  Future<void> _equalizerWrite = Future.value();

  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.full;

  @override
  bool get canQueueNextSource => sourceReady;

  /// The transport keeps its last state during buffering and output
  /// suppression. Check the actual renderer before recovering a stalled song.
  Future<bool> isOutputPlaying() async {
    if (!sourceReady || state != PlaybackDeckState.playing) return false;
    final token = sourceToken;
    final playing = await invoke<bool>('isPlaying', const {}, token);
    return playing == true &&
        token == sourceToken &&
        state == PlaybackDeckState.playing;
  }

  @override
  void onCreateFailure(Object error) {
    if (error is MissingPluginException) _missing = true;
  }

  @override
  Future<void> onCreated() async {
    if (playbackEqualizer.value.enabled || _boostWanted > 0) {
      _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
    }
    // Before the first source, so its decoder starts in the mode silence
    // skipping needs.
    if (playbackSkipSilence.value) await _sendSkipSilence();
    // Before the first source, so its output never opens spatialized.
    if (!playbackSpatialAudio.value) await _sendSpatialAudio();
    // Before the first source, whose output takes the format and buffer.
    await _sendOutputTuning();
    // Before the first source, whose parts are then looked for at once.
    await _sendSongParts();
    await _sendParameters();
  }

  ({double speed, double pitch}) get _parameters {
    final speed = _rate * playbackSpeed.value;
    return (speed: speed, pitch: playbackPitch.value.factorAt(speed));
  }

  void _whenCreated(Future<void> Function() apply) {
    final created = creation;
    if (disposed || created == null) return;
    unawaited(
      created.then((_) async {
        if (!disposed) await apply();
      }, onError: (Object _) {}),
    );
  }

  void _parametersChanged() => _whenCreated(_sendParameters);

  /// ExoPlayer applies them at once, keeps them for queued songs, and does
  /// not start a paused player.
  Future<void> _sendParameters() async {
    final parameters = _parameters;
    if (parameters == _parametersSent) return;
    _parametersSent = parameters;
    try {
      await _channel.invokeMethod<void>('setPlaybackParameters', {
        'playerId': playerId,
        'speed': parameters.speed,
        'pitch': parameters.pitch,
      });
    } on PlatformException catch (error) {
      _parametersSent = null;
      _log.w('Speed and pitch unavailable: ${error.code}');
    } on MissingPluginException {
      // An older native player: normal speed and pitch stay.
    }
  }

  void _spatialAudioChanged() => _whenCreated(_sendSpatialAudio);

  /// Applies live: the native side reopens its output at the current
  /// position with the new spatialization behavior.
  Future<void> _sendSpatialAudio() async {
    final enabled = playbackSpatialAudio.value;
    if (enabled == _spatialAudioSent) return;
    _spatialAudioSent = enabled;
    try {
      await _channel.invokeMethod<void>('setSpatialAudio', {
        'playerId': playerId,
        'enabled': enabled,
      });
    } on PlatformException catch (error) {
      _log.w('Spatial audio setting unavailable: ${error.code}');
    } on MissingPluginException {
      // An older native player: the platform default (auto) stays.
    }
  }

  void _outputTuningChanged() => _whenCreated(_sendOutputTuning);

  /// The native side takes it from the next song on.
  Future<void> _sendOutputTuning() async {
    final tuning = playbackOutputTuning.value;
    final output = (
      bits: tuning.trackFormat.bits,
      bufferMs: tuning.trackBufferMs,
    );
    if (output == _outputSent) return;
    _outputSent = output;
    try {
      await _channel.invokeMethod<void>('setOutput', {
        'playerId': playerId,
        'bits': output.bits,
        'bufferMs': output.bufferMs,
      });
    } on PlatformException catch (error) {
      _log.w('Output format unavailable: ${error.code}');
    } on MissingPluginException {
      // An older native player: its own format and buffer stay.
    }
  }

  void _skipSilenceChanged() => _whenCreated(_sendSkipSilence);

  /// Applies live. The native side decodes to 16-bit while it is on, which
  /// a song already decoding to float adopts from its next decoder start.
  Future<void> _sendSkipSilence() async {
    final enabled = playbackSkipSilence.value;
    if (enabled == _skipSilenceSent) return;
    _skipSilenceSent = enabled;
    try {
      await _channel.invokeMethod<void>('setSkipSilence', {
        'playerId': playerId,
        'enabled': enabled,
      });
    } on PlatformException catch (error) {
      _log.w('Skip silence unavailable: ${error.code}');
    } on MissingPluginException {
      // An older native player: silence plays as before.
    }
  }

  /// The order last sent; the native player starts with the whole song and
  /// keeps an order for later sources.
  SongPartsOrder _songPartsSent = (
    levels: SongLevels.whole,
    armed: false,
    model: null,
  );
  bool _songPartsWriting = false;

  /// False once the native player refused an order.
  bool _songPartsTaken = true;

  @override
  bool get takesSongsApart => true;

  void _songPartsChanged() => _whenCreated(_sendSongParts);

  /// A slider moves faster than the player answers: only the latest levels
  /// are sent once it has.
  Future<void> _sendSongParts() async {
    if (_songPartsWriting) return;
    _songPartsWriting = true;
    try {
      while (!disposed) {
        final order = currentSongPartsOrder();
        if (order == _songPartsSent) return;
        // A model alone changes nothing that plays.
        if (order.levels == SongLevels.whole &&
            !order.armed &&
            _songPartsSent.levels == SongLevels.whole &&
            !_songPartsSent.armed) {
          return;
        }
        _songPartsSent = order;
        await _channel
            .invokeMethod<void>('setSongParts', {
              'playerId': playerId,
              ...songPartsArguments(order),
            })
            .timeout(const Duration(seconds: 5));
        _songPartsTaken = true;
      }
    } catch (error) {
      _songPartsTaken = false;
      _log.w('Song parts unavailable: $error');
    } finally {
      _songPartsWriting = false;
    }
  }

  @override
  Future<SongPartsReading> readSongParts() async {
    if (creation == null) return SongPartsReading.off;
    const unavailable = SongPartsReading(SongPartsState.unavailable);
    if (!_songPartsTaken) return unavailable;
    try {
      return SongPartsReading.fromReply(
        await _channel.invokeMapMethod('getSongParts', {'playerId': playerId}),
      );
    } catch (_) {
      return unavailable;
    }
  }

  @override
  void handlePlayerEvent(Map<Object?, Object?> event) {
    switch (event['event']) {
      case 'state':
        final state = _eventState(event['state']);
        if (state != null) updateState(state);
      case 'transition':
        final next = _next;
        _next = null;
        if (next == null) {
          _log.w('A queued song started that is no longer expected');
          return;
        }
        _gain = next.volume;
        advanceSource();
        if (playbackMixGain != next.output) _outputVolumeChanged();
        if (_boostWanted != _boostAsked) _equalizerChanged();
        next.onStarted();
      case 'trace':
        // Native diagnostics carry code locations and no source details.
        final message = 'Engine: ${event['message']}';
        if (event['level'] == 'error') {
          _log.e(message);
        } else {
          _log.i(message);
        }
      case 'completed':
        _next = null;
        completePlayback();
      case 'equalizerError':
        // The session effect may only be created after setEqualizer replied.
        // Serialize its failure with slider changes and normalization writes.
        final revision = event['revision'];
        _equalizerWrite = _equalizerWrite.then((_) async {
          if (disposed || revision != _equalizerRevision) return;
          await _equalizerUnavailable();
        });
      case 'error':
        _next = null;
        failPlayback(
          Media3PlaybackException(
            event['message'] as String? ?? 'Android could not play this audio.',
            errorCode: event['errorCode'] as String?,
            prepared: event['prepared'] == true,
          ),
        );
    }
  }

  double get _volume => _playerVolume(_gain);

  /// The player's own volume for [gain]: what is left below the raise the
  /// equalizer stage carries.
  double _playerVolume(double gain) =>
      ((gain / math.pow(10, _boostDb / 20)).clamp(0.0, 1.0) * playbackMixGain)
          .clamp(0.0, 1.0);

  /// The raise above full volume [setVolume] asks for, in dB.
  double get _boostWanted => _boostRefused ? 0 : normalizationBoostDb(_gain);

  /// The raise last sent, and the one the equalizer stage carries.
  double _boostAsked = 0;
  double _boostDb = 0;
  double get maximumAppliedGain => math.pow(10, _boostDb / 20).toDouble();
  bool get canRaiseVolume => !_boostRefused;
  bool _boostRefused = false;

  Future<void> _setBoost(double db) async {
    if (db == _boostDb) return;
    _boostDb = db;
    if (!disposed && creation != null) {
      await invoke<void>('setVolume', {'volume': _volume});
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    _gain = volume;
    // Until the equalizer takes a new raise the song stays at or below what
    // is asked.
    if (_boostWanted != _boostAsked) _equalizerChanged();
    await invoke<void>('setVolume', {'volume': _volume});
  }

  void _outputVolumeChanged() {
    if (disposed || creation == null) return;
    unawaited(
      invoke<void>('setVolume', {
        'volume': _volume,
      }).catchError((Object error) => _log.w('Output volume: $error')),
    );
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    if (rate <= 0) return;
    _rate = rate;
    await configureOutput();
    if (disposed) return;
    await _sendParameters();
  }

  void _resetBoost() {
    // A refused raise is tried again once per song.
    _boostRefused = false;
    if (_equalizerFailed || _boostWanted != _boostAsked) {
      // The next source can prepare faster than the slider debounce.
      _equalizerTimer?.cancel();
      _equalizerTimer = null;
      _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
    }
  }

  @override
  Future<void> loadSource(
    String uri, {
    required bool isLocal,
    bool requiresDsd = false,
    bool compatibility = false,
  }) async {
    // ExoPlayer has no DSD decoder; the USB output on audioplayers plays it.
    if (requiresDsd) {
      await stop();
      throw UsbDsdUnavailable();
    }
    final ready = await prepareSource(
      uri,
      isLocal: isLocal,
      beforeLoad: _resetBoost,
      options: compatibility ? const {'compatibility': true} : null,
    );
    // The song must not start before the equalizer applies to it.
    if (ready) await _equalizerWrite;
  }

  @override
  Future<void> stopPlayer() async {
    if (_next == null) return super.stopPlayer();
    _next = null;
    // Stop rewinds without clearing the playlist. Send both commands in
    // order before another stop or queue request can take their place.
    await Future.wait([super.stopPlayer(), invoke<void>('clearNext')]);
  }

  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    if (!canQueueNextSource) return false;
    final token = sourceToken;
    final output = playbackMixGain;
    final next = _next = (volume: volume, output: output, onStarted: onStarted);
    var queued = false;
    try {
      queued =
          await invoke<bool>('queueNext', {
            'uri': source,
            'isLocal': !const {
              'http',
              'https',
            }.contains(Uri.tryParse(source)?.scheme),
            // At the raise playing now; the next one follows the transition.
            'volume': _playerVolume(volume),
          }, token) ??
          false;
    } on PlatformException catch (error) {
      _log.w('Next song not queued: ${error.code}');
    }
    final current = token == sourceToken && identical(_next, next);
    if (queued && current) return true;
    if (identical(_next, next)) _next = null;
    return false;
  }

  @override
  Future<void> clearNextSource() async {
    _next = null;
    if (disposed || creation == null) return;
    try {
      await invoke<void>('clearNext');
    } on PlatformException catch (error) {
      _log.w('Could not clear the next song: ${error.code}');
    }
  }

  void _equalizerChanged() {
    _equalizerTimer ??= Timer(const Duration(milliseconds: 32), () {
      _equalizerTimer = null;
      _equalizerWrite = _equalizerWrite.then((_) => _syncEqualizer());
    });
  }

  Future<void> _syncEqualizer() async {
    if (disposed) return;
    final settings = playbackEqualizer.value;
    final asked = _boostWanted;
    final boosted = boostEqualizer(settings, asked);
    _equalizerFailed = false;
    if (!boosted.settings.enabled && !_equalizerSent) {
      _boostAsked = asked;
      reportEqualizerError(playerId, null);
      await _setBoost(0);
      return;
    }
    // Creating the player sends the preset before the first decoded buffer.
    if (creation == null) return;
    _boostAsked = asked;
    final revision = ++_equalizerRevision;
    try {
      // A higher raise lowers the player first and a lower one waits for the
      // equalizer, so the song never plays louder than asked.
      if (boosted.boostDb > _boostDb) await _setBoost(boosted.boostDb);
      await invoke<void>('setEqualizer', {
        'revision': revision,
        'configuration': {
          ...boosted.settings.toNative(),
          // Kept out of the filters' integer PCM, ahead of the limiter.
          if (boosted.boostDb > 0) 'boostGain': boosted.boostDb,
        },
      }).timeout(const Duration(seconds: 3));
      if (disposed) return;
      _equalizerSent = true;
      reportAppliedEqualizer(playerId, settings);
      reportEqualizerError(playerId, null);
      await _setBoost(boosted.boostDb);
    } catch (error) {
      await _equalizerUnavailable(error);
    }
  }

  Future<void> _equalizerUnavailable([Object? error]) async {
    if (disposed) return;
    final enabled = playbackEqualizer.value.enabled;
    _equalizerFailed = enabled;
    if (_boostAsked > 0 && !enabled) _boostRefused = true;
    reportAppliedEqualizer(playerId, null);
    if (enabled) {
      reportEqualizerError(
        playerId,
        'Equalizer is unavailable on this output${error == null ? '.' : ': $error'}',
      );
    }
    try {
      await _setBoost(0);
    } catch (error) {
      _log.w('Output volume: $error');
    }
  }

  @override
  Future<void> dispose() async {
    if (disposed) return;
    playbackEqualizer.removeListener(_equalizerChanged);
    reportAppliedEqualizer(playerId, null);
    playbackMixGainChanges.removeListener(_outputVolumeChanged);
    playbackSkipSilence.removeListener(_skipSilenceChanged);
    playbackSpatialAudio.removeListener(_spatialAudioChanged);
    playbackOutputTuning.removeListener(_outputTuningChanged);
    playbackSpeed.removeListener(_parametersChanged);
    playbackPitch.removeListener(_parametersChanged);
    playbackSongLevels.removeListener(_songPartsChanged);
    playbackSongLevelsArmed.removeListener(_songPartsChanged);
    playbackSongPartsModel.removeListener(_songPartsChanged);
    _equalizerTimer?.cancel();
    reportEqualizerError(playerId, null);
    _next = null;
    await super.dispose();
  }
}

/// A one-song retry through Android's mixer. The compatibility path asks
/// media3 for 16-bit output and the bundled decoder where available.
enum AndroidMixer { mediaPlayer, compatibility }

class _MixerFile extends DeckSource {
  const _MixerFile(super.location, this.mixer) : super.file();

  final AndroidMixer mixer;

  @override
  Future<void> loadOn(PlaybackDeck deck) {
    if (mixer == AndroidMixer.compatibility && deck is Media3PlaybackDeck) {
      return deck.loadSource(location, isLocal: true, compatibility: true);
    }
    return super.loadOn(deck);
  }
}

/// Android's music deck: audioplayers, or media3 while
/// [playbackMedia3Engine] is on. ALAC and Dolby audio also take media3 for
/// its bundled decoder. Streamed Opus uses its seekable Ogg extractor.
/// Podcast episodes take it because it keeps the Wi-Fi awake and never hands
/// the sound to the audio chip in long steps, as the platform player may.
/// Live stations take media3 either way: the
/// platform player never finishes preparing a live AAC stream, whose bitrate
/// it cannot tell. Sources for the native USB and AAudio
/// outputs ([DeckSource.needsNativeOutput]) stay on audioplayers, which hosts
/// them, as do streams media3 may not fetch ([media3CanFetch]), and so does
/// everything when this build has no media3 player.
///
/// Each source picks its engine as it loads, so turning the setting on or
/// off applies from the next song; the song playing keeps its engine. It
/// cannot reopen elsewhere safely: a SAF song plays from a descriptor lease
/// that closes once it loaded, and Android may give that descriptor number
/// to another file.
///
/// Only media3 can take a song apart. While the mixer needs that, songs play
/// there, and the one playing moves over with [openAgain]'s help. Once it no
/// longer does, the next song returns to its own engine.
class Media3EngineDeck extends SwitchingPlaybackDeck implements SongPartsDeck {
  Media3EngineDeck({
    required PlaybackDeck audioplayers,
    required PlaybackDeck Function() createMedia3,
  }) : super(primary: audioplayers, createAlternate: createMedia3) {
    _partsWanted = _needsParts;
    playbackSongLevels.addListener(_partsChanged);
    playbackSongLevelsArmed.addListener(_partsChanged);
    playbackSongPartsModel.addListener(_partsChanged);
  }

  final _codecHints = <String, String>{};
  final _softwareDecoderSources = Expando<bool>();

  /// Where the podcast episodes about to load are, and those that loaded.
  final _episodeHints = <String>{};
  final _episodeSources = Expando<bool>();

  /// The songs media3 did not open for their parts.
  final _refusedParts = Expando<bool>();
  bool _partsWanted = false;
  bool _moving = false;

  /// Opens the song playing once more for media3: calls `open` with a fresh
  /// path to it, or with null when the path it plays from still leads there.
  /// Not calling it keeps the song where it is. The handler sets this: it
  /// owns the file leases and what it prepared for the next song.
  Future<void> Function(Future<void> Function(String? path) open)? openAgain;

  static bool get _needsParts =>
      playbackSongPartsModel.value != null &&
      (playbackSongLevelsArmed.value ||
          playbackSongLevels.value != SongLevels.whole);

  /// Whether media3 could play [source] through the ordinary output.
  bool _canTakeApart(DeckSource? source) =>
      Media3PlaybackDeck.isAvailable &&
      (source == null ||
          !source.requiresDsd && media3CanFetch(source.location));

  /// Whether [source] goes to media3 for its parts.
  bool _takesForParts(DeckSource source) =>
      _needsParts &&
      !source.needsNativeOutput &&
      _refusedParts[source] != true &&
      _canTakeApart(source);

  @override
  bool get takesSongsApart =>
      !isDirect && !needsSourceReload && _canTakeApart(currentSource);

  @override
  Future<SongPartsReading> readSongParts() async {
    if (!takesSongsApart || !_needsParts) return SongPartsReading.off;
    if (activeDeck case final SongPartsDeck deck when deck.takesSongsApart) {
      return deck.readSongParts();
    }
    final source = currentSource;
    return SongPartsReading(
      source != null && (source is _MixerFile || _refusedParts[source] == true)
          ? SongPartsState.unavailable
          : SongPartsState.preparing,
    );
  }

  void _partsChanged() {
    final wanted = _needsParts;
    if (wanted == _partsWanted) return;
    _partsWanted = wanted;
    if (wanted) unawaited(_moveForParts());
  }

  /// Hands the song playing over to media3 if its parts are asked for and
  /// it plays elsewhere.
  Future<void> _moveForParts() async {
    final source = currentSource;
    if (_moving ||
        !_needsParts ||
        source == null ||
        source is _MixerFile ||
        _refusedParts[source] == true ||
        !playsOnPrimary ||
        !takesSongsApart ||
        (state != PlaybackDeckState.playing &&
            state != PlaybackDeckState.paused)) {
      return;
    }
    _moving = true;
    try {
      Future<void> open(String? path) async {
        if (!identical(currentSource, source) || !_needsParts) return;
        if (path == null && source.location.startsWith('/proc/self/fd/')) {
          return;
        }
        final again = source.network
            ? source
            : DeckSource.file(path ?? source.location);
        final moved = await takeOver(again);
        if (moved == false) _refusedParts[source] = true;
      }

      final reopen = openAgain;
      await (reopen == null ? open(null) : reopen(open));
    } catch (error) {
      _log.w('$switchName: $error');
    } finally {
      _moving = false;
    }
  }

  @override
  Future<void> resume() async {
    await super.resume();
    unawaited(_moveForParts());
  }

  @override
  Future<void> dispose() {
    playbackSongLevels.removeListener(_partsChanged);
    playbackSongLevelsArmed.removeListener(_partsChanged);
    playbackSongPartsModel.removeListener(_partsChanged);
    openAgain = null;
    return super.dispose();
  }

  /// The channels of a Dolby song that has more than the direct outputs take.
  final _surroundSources = Expando<int>();

  AndroidMixer? get currentMixer => switch (currentSource) {
    _MixerFile(:final mixer) => mixer,
    _ => null,
  };

  /// The handler owns the file lease. Only it may reopen a failed source,
  /// and it always supplies a fresh path for a document.
  Future<void> retryFile(String path, AndroidMixer mixer) =>
      loadSource(_MixerFile(path, mixer));

  /// A failed media3 song may try MediaPlayer, then the compatibility
  /// decoder. A failed MediaPlayer song starts at the last step. Never
  /// retry a compatibility load, a disconnection or a file access error.
  AndroidMixer? fallbackFor(Object error) {
    final source = currentSource;
    if (source == null ||
        source.network ||
        source.requiresDsd ||
        currentMixer == AndroidMixer.compatibility) {
      return null;
    }
    if (error is HiResPlaybackFailure) {
      return source.preferBitPerfect &&
              source.dapExclusive &&
              !source.directUsb &&
              !needsSourceReload
          ? AndroidMixer.mediaPlayer
          : null;
    }
    if (isDirect || needsSourceReload) return null;
    if (error is PlatformException && error.code == 'AndroidAudioError') {
      final details = error.details;
      if (details is! String ||
          !details.startsWith('MEDIA_ERROR_UNKNOWN {what:') ||
          !Media3PlaybackDeck.isAvailable) {
        return null;
      }
      final reason = details.split(', ').last;
      return reason == 'MEDIA_ERROR_MALFORMED' ||
              reason == 'MEDIA_ERROR_UNSUPPORTED' ||
              reason == 'MEDIA_ERROR_SYSTEM' ||
              reason.startsWith('MEDIA_ERROR_UNKNOWN {extra:')
          ? AndroidMixer.compatibility
          : null;
    }
    if (currentMixer != null) return null;
    return _cannotPlay(error) ? AndroidMixer.mediaPlayer : null;
  }

  /// Whether media3 opened the source but could not decode or output it.
  static bool _cannotPlay(Object error) {
    final code = switch (error) {
      Media3PlaybackException(:final errorCode) => errorCode,
      PlatformException(
        code: 'source_error',
        details: {'errorCode': final String code},
      ) =>
        code,
      _ => null,
    };
    return switch (code) {
      'ERROR_CODE_DECODER_INIT_FAILED' ||
      'ERROR_CODE_DECODER_QUERY_FAILED' ||
      'ERROR_CODE_DECODING_FAILED' ||
      'ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES' ||
      'ERROR_CODE_DECODING_FORMAT_UNSUPPORTED' ||
      'ERROR_CODE_PARSING_CONTAINER_MALFORMED' ||
      'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED' ||
      'ERROR_CODE_AUDIO_TRACK_INIT_FAILED' ||
      'ERROR_CODE_AUDIO_TRACK_WRITE_FAILED' => true,
      _ => false,
    };
  }

  /// A stream gateway URL and an Android file descriptor can both lose the
  /// extension of the song. Use the library codec when it is known.
  /// [episode] tells that a podcast episode is about to load from there.
  void rememberSourceFormat(
    String location,
    String? codec, {
    bool episode = false,
  }) {
    if (episode) {
      if (_episodeHints.length >= 128) _episodeHints.clear();
      _episodeHints.add(location);
    } else {
      _episodeHints.remove(location);
    }
    final format =
        mp4AudioContainerExtensions.contains(codec?.trim().toLowerCase())
        ? 'm4a'
        : normalizeAudioFormatValue(codec);
    if (format != null) {
      if (_codecHints.length >= 128) _codecHints.clear();
      _codecHints[location] = format;
    } else {
      _codecHints.remove(location);
    }
  }

  @override
  Future<void> inspectSource(DeckSource source) async {
    // A descriptor number can be reused for a different song on its next load.
    final format = _codecHints.remove(source.location);
    final episode = _episodeHints.remove(source.location);
    if (source is _MixerFile) return;
    if (episode && !source.arriving) _episodeSources[source] = true;
    if (source.preferBitPerfect && await _isDolby(source.location, format)) {
      final channels = await readAudioChannels(source.location) ?? 0;
      if (channels > 2) _surroundSources[source] = channels;
    }
    if (const {'ac3', 'eac3', 'ac4', 'alac'}.contains(format)) {
      _softwareDecoderSources[source] = true;
      return;
    }
    if (playbackMedia3Engine.value || source.needsNativeOutput) return;
    // MediaPlayer may treat a progressive Ogg Opus file as live before
    // buffering its end. Media3 indexes it through HTTP byte ranges. A
    // file still arriving from a paired phone has its own seek protocol.
    if (source.network &&
        !source.arriving &&
        (format == 'opus' || fileExtension(source.location) == 'opus')) {
      _softwareDecoderSources[source] = true;
      return;
    }
    _softwareDecoderSources[source] = source.network
        ? (format == 'm4a' ||
              media3StreamFormat(source.location, unknownCodec: format == null))
        : await isMedia3AudioFile(source.location);
  }

  Future<bool> _isDolby(String location, String? format) async =>
      const {'ac3', 'eac3', 'ac4'}.contains(format) ||
      (format == null || format == 'm4a') &&
          await isDolbyAudioFile(location, includeAc3: true);

  /// The direct outputs never see a surround song, so its reason is told
  /// here. Any other song on media3 clears what the one before was refused for.
  @override
  Future<void> loadSource(DeckSource source) async {
    await _loadRefusable(source);
    if (source is _MixerFile ||
        !identical(currentSource, source) ||
        !wantsAlternate(source)) {
      return;
    }
    if (_surroundSources[source] case final channels?) {
      final usb = source.directUsb || !source.dapExclusive;
      usbAudioStatus.value = usb && usbOutput.value?.connected == false
          ? const UsbAudioStatus(reason: 'no_usb')
          : UsbAudioStatus(
              reason: 'channels_unsupported',
              channels: channels,
              lossy: true,
            );
    } else if (usbAudioStatus.value.isRefused) {
      usbAudioStatus.value = const UsbAudioStatus();
    }
  }

  /// A song only its parts brought to media3 plays on audioplayers when
  /// media3 cannot open it, and so does a streamed episode it cannot play.
  Future<void> _loadRefusable(DeckSource source) async {
    final load = super.loadSource(source);
    final revision = loadRevision;
    try {
      await load;
    } catch (error) {
      if (playsOnPrimary || revision != loadRevision) rethrow;
      if (source.network &&
          _episodeSources[source] == true &&
          _cannotPlay(error)) {
        _episodeSources[source] = null;
        if (wantsAlternate(source)) rethrow;
        _log.w('$switchName could not play an episode: $error');
      } else {
        if (!_takesForParts(source) || _wantsMedia3(source)) rethrow;
        _log.w('$switchName could not take a song apart: $error');
        _refusedParts[source] = true;
      }
      await super.loadSource(source);
    }
  }

  @override
  String get switchName => 'media3 engine';

  @override
  bool get reloadsOnChange => false;

  @override
  bool get routesEachSource => true;

  @override
  bool wantsAlternate(DeckSource? source) {
    if (source is _MixerFile) {
      return source.mixer == AndroidMixer.compatibility &&
          Media3PlaybackDeck.isAvailable;
    }
    return _wantsMedia3(source) || (source != null && _takesForParts(source));
  }

  /// Whether [source] belongs on media3, its parts aside.
  bool _wantsMedia3(DeckSource? source) {
    // Media3 hands surround to the spatializer; no direct output takes it.
    final surround = source != null && _surroundSources[source] != null;
    return (playbackMedia3Engine.value ||
            surround ||
            (source != null &&
                ((_softwareDecoderSources[source] ?? false) ||
                    (_episodeSources[source] ?? false) ||
                    StreamRelay.isLiveAddress(source.location)))) &&
        Media3PlaybackDeck.isAvailable &&
        (surround || !(source?.needsNativeOutput ?? false)) &&
        (source == null || media3CanFetch(source.location));
  }

  // A native queue reuses the decoder configuration of the playing song.
  // The following song must use the listener's original output settings.
  @override
  bool get canQueueNextSource =>
      currentMixer == null && super.canQueueNextSource;

  /// Only media3 queues. A song it may not fetch is left to the ordinary
  /// handoff, which opens it on audioplayers.
  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    if (currentMixer != null || !media3CanFetch(source)) return false;
    final next = DeckSource.queued(source);
    await inspectSource(next);
    if (!wantsAlternate(next)) return false;
    return super.queueNextSource(source, volume: volume, onStarted: onStarted);
  }

  @override
  bool alternateUnavailable(Object error) =>
      currentMixer == null && error is MissingPluginException;
}
