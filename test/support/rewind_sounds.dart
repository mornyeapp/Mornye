import 'dart:async';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_ranker.dart';
import 'package:mornye/services/autoplay_taste.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/network_playback_cache.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/services/suggestion_outcomes.dart';

/// A music player without sound, and what a Rewind plays beside it.
class RewindSounds {
  final voices = <RewindDeck>[];
  final players = <RewindDeck>[];
  final session = RewindSession();
  final tags = <String, Map<String, dynamic>>{};

  /// Files no player can open.
  final broken = <String>{};
  final offline = <String, String>{};
  final recovered = <String, String>{};
  final remote = <String, String>{};
  final held = <String, String>{};
  final requests = <String>[];
  Future<void>? resolving;
  Future<void>? openingStream;
  NetworkPlaybackCache? cache;
  Future<void> Function(String)? beforePlay;
  bool seekable = true;

  /// The files of the Rewind that are heard now.
  List<String> get playing => [
    for (final deck in voices)
      if (deck.sounds) deck.files.last,
  ];

  MusicPlayerRuntime runtime() {
    addTearDown(session.close);
    final runtime = MusicPlayerRuntime(
      settings: const AppSettings(pauseOnMute: false, gaplessPlayback: false),
      dependencies: PlaybackDependencies(
        createPersonalization: AutoplayPersonalization.new,
        createTaste: AutoplayTaste.new,
        createRanker: AutoplayRanker.new,
        createSuggestionOutcomes: SuggestionOutcomes.new,
        createDeck: (id) {
          final deck = RewindDeck(id);
          players.add(deck);
          return deck;
        },
        createCastDeck: (_, _) => RewindDeck('cast'),
        createPreviewDeck: (id) {
          final deck = RewindDeck(id, broken: broken)
            ..openingStream = openingStream
            ..beforePlay = beforePlay
            ..seekable = seekable;
          voices.add(deck);
          return deck;
        },
        audioSession: () async => session,
        initializeHandler: (builder) async => builder(),
        synchronizePlaybackState: () async {},
        readMetadata: (path, {displayName}) async => tags[path] ?? {},
        recoverMissingFile: (path) async => recovered[path],
        recoverMovedDownload: (_, _, _) async => null,
        openPlaybackLease: (_) async => null,
        offlineCopy: (source) async => offline[source],
        networkCache: () => cache,
        networkSourceReachable: (source) async => remote.containsKey(source),
        resolveNetworkSource: (source) async {
          requests.add(source);
          await resolving;
          return held[source] ??
              remote[source] ??
              (throw StateError('Disconnected'));
        },
        callActive: () async => false,
        sessionDatabase: _Sessions(),
        recorder: ListeningRecorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: () => DateTime(2026),
        ),
        sourceDeletionEvents: SourceDeletionEvents(),
        sourceMetadataEvents: SourceMetadataEvents(),
        isAndroid: false,
        isIOS: false,
      ),
    );
    addTearDown(runtime.dispose);
    return runtime;
  }
}

class RewindDeck implements PlaybackDeck {
  RewindDeck(this.id, {this.broken = const {}});

  final String id;
  final Set<String> broken;
  final files = <String>[];
  final seeks = <Duration>[];
  final volumes = <double>[];
  Future<void>? openingStream;
  int cancellations = 0;
  Future<void> Function(String)? beforePlay;
  bool seekable = true;
  bool disposed = false;
  final _states = StreamController<PlaybackDeckState>.broadcast();
  final _durations = StreamController<Duration>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  final _completions = StreamController<void>.broadcast();

  bool get sounds =>
      state == PlaybackDeckState.playing && (volumes.lastOrNull ?? 1) > 0;

  void finish() {
    state = PlaybackDeckState.completed;
    _completions.add(null);
  }

  void failStream() {
    state = PlaybackDeckState.stopped;
    _states.addError(StateError('Stream stopped'));
  }

  @override
  PlaybackDeckState state = PlaybackDeckState.stopped;
  @override
  bool get isDirect => false;
  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.full;
  @override
  bool get needsSourceReload => false;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;
  @override
  Stream<Duration> get onDurationChanged => _durations.stream;
  @override
  Stream<Duration> get onPositionChanged => _positions.stream;
  @override
  Stream<void> get onPlayerComplete => _completions.stream;
  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {}
  @override
  Future<void> configureOutput() async {}
  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async {
    files.add(url);
    if (openingStream case final ready?) await ready;
  }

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
  }) async {
    if (broken.contains(path)) throw StateError('Cannot be decoded');
    files.add(path);
  }

  void _set(PlaybackDeckState next) {
    state = next;
    if (!_states.isClosed) _states.add(next);
  }

  @override
  Future<void> cancelPreparation() async {
    cancellations++;
  }

  @override
  Future<void> resume() async {
    if (beforePlay != null) await beforePlay!(files.last);
    _set(PlaybackDeckState.playing);
  }

  @override
  Future<void> pause() async => _set(PlaybackDeckState.paused);
  @override
  Future<void> seek(Duration position) async {
    if (!seekable) throw StateError('Stream cannot seek');
    seeks.add(position);
  }

  @override
  Future<void> stop() async => _set(PlaybackDeckState.stopped);
  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;
  @override
  Future<Duration?> getCurrentPosition() async => Duration.zero;
  @override
  Future<Duration?> getDuration() async => const Duration(seconds: 200);
  @override
  Future<void> dispose() async {
    disposed = true;
    state = PlaybackDeckState.disposed;
    await _states.close();
    await _durations.close();
    await _positions.close();
    await _completions.close();
  }
}

class RewindSession implements AudioSession {
  final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();
  final devicesChanged = StreamController<AudioDevicesChangedEvent>.broadcast();

  Future<void> close() async {
    await interruptions.close();
    await noisy.close();
    await devicesChanged.close();
  }

  @override
  Future<Set<AudioDevice>> getDevices({
    bool includeInputs = true,
    bool includeOutputs = true,
  }) async => {};
  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      devicesChanged.stream;
  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {}
  @override
  Future<bool> setActive(
    bool active, {
    AVAudioSessionSetActiveOptions? avAudioSessionSetActiveOptions,
    AndroidAudioFocusGainType? androidAudioFocusGainType,
    AndroidAudioAttributes? androidAudioAttributes,
    bool? androidWillPauseWhenDucked,
    AudioSessionConfiguration fallbackConfiguration =
        const AudioSessionConfiguration.music(),
  }) async => true;
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptions.stream;
  @override
  Stream<void> get becomingNoisyEventStream => noisy.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sessions implements AppStateDatabase {
  @override
  Future<Map<String, dynamic>?> getPlaybackSession() async => null;
  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {}
  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async => true;
  @override
  Future<void> clearPlaybackSession() async {}
  @override
  Future<void> archivePlaybackSession(Map<String, dynamic> media) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
