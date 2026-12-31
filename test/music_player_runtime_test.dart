import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_history.dart';
import 'package:mornye/services/autoplay_ranker.dart';
import 'package:mornye/services/autoplay_taste.dart';
import 'package:mornye/services/background_favorites.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/cast_playback_deck.dart' show CastSongRefused;
import 'package:mornye/services/exclusive_output_deck.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_mixes.dart' show LibraryMixKind;
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/link/desktop/link_arriving_files.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/direct_usb_handover.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/media3_playback_deck.dart'
    show Media3EngineDeck, Media3PlaybackException;
import 'package:mornye/services/music_playback_deck.dart'
    show
        AudioplayersPlaybackDeck,
        HiResPlaybackFailure,
        UsbAudioStatus,
        UsbVolumeState,
        usbAudioStatus,
        usbHardwareVolume;
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/network_metadata_service.dart';
import 'package:mornye/services/network_playback_cache.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_normalization.dart' show volumeOfGain;
import 'package:mornye/services/playback_notification.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:mornye/services/usb_output.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'support/animated_cover.dart';
import 'support/async_utils.dart' show until;
import 'support/fake_mpv_engine.dart';
import 'support/fixed_settings.dart';
import 'support/link_fakes.dart';
import 'support/playback_library_rows.dart';
import 'support/subsonic_fixture.dart';
import 'support/virtual_time.dart';

/// A NAS download of a three-byte song, held until [release] completes.
class _NasTransfer implements NetworkPlaybackTransfer {
  _NasTransfer(this.release, {this.failure});

  final Future<void>? release;
  final Object? failure;

  @override
  Future<String?> identity(String source) async => 'v1';

  @override
  Future<void> download(
    String source,
    File output, {
    required void Function() checkpoint,
    required void Function(int received, int? total) progress,
  }) async {
    await release;
    if (failure case final error?) throw error;
    await output.writeAsBytes([1, 2, 3]);
    progress(3, 3);
  }

  @override
  void close() {}
}

class _LoopbackHttp extends HttpOverrides {}

class _Deck implements PlaybackDeck {
  @override
  PlaybackDeckState state = PlaybackDeckState.stopped;
  final volumes = <double>[];
  Map<String, bool>? outputOptions;
  final sources = <String>[];
  Duration position = Duration.zero;
  int disposals = 0;
  bool failStop = false;
  Future<void> Function()? beforeDispose;

  @override
  bool isDirect = false;
  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.full;
  @override
  bool get needsSourceReload => false;
  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => const Stream.empty();
  @override
  Stream<Duration> get onPositionChanged => const Stream.empty();
  @override
  Stream<Duration> get onDurationChanged => const Stream.empty();
  @override
  Stream<void> get onPlayerComplete => const Stream.empty();
  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {}
  @override
  Future<void> configureOutput() async {}
  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> cancelPreparation() async {}
  @override
  Future<void> stop() async {
    if (failStop) throw StateError('Transport failed');
    state = PlaybackDeckState.stopped;
  }

  @override
  Future<void> pause() async => state = PlaybackDeckState.paused;
  @override
  Future<void> resume() async => state = PlaybackDeckState.playing;
  @override
  Future<void> seek(Duration value) async => position = value;
  @override
  Future<Duration?> getDuration() async => const Duration(seconds: 60);
  @override
  Future<Duration?> getCurrentPosition() async => position;
  @override
  Future<void> dispose() async {
    await beforeDispose?.call();
    disposals++;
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
    sources.add(path);
    outputOptions = {
      'bitPerfect': preferBitPerfect,
      'direct': directUsb,
      'dop': allowDop,
      'fixedVolume': allowFixedVolume,
      'exclusive': dapExclusive,
    };
  }

  @override
  Future<void> setNetworkSource(String url, {bool arriving = false}) async =>
      sources.add('${arriving ? 'arriving' : 'stream'} $url');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DarwinDeck extends _AlbumDeck implements AudioplayersPlaybackDeck {
  _DarwinDeck(this.playerId);

  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.full;

  @override
  final String playerId;

  @override
  double get maximumAppliedGain => 1;

  @override
  bool get canRaiseVolume => false;

  @override
  bool get appliesEqualizer => false;

  @override
  bool get takesSongsApart => false;

  @override
  Future<void> refreshNativeStatus() async {}
}

class _IndexingDeck extends _DarwinDeck {
  _IndexingDeck() : super('phone');

  Completer<void>? indexing;
  final played = <String>[];

  @override
  Future<void> seek(Duration value) async {
    if (indexing case final barrier?) await barrier.future;
    await super.seek(value);
  }

  @override
  Future<void> resume() {
    played.add(sources.last);
    return super.resume();
  }
}

class _UsbDeck extends _Deck {
  final _states = StreamController<PlaybackDeckState>.broadcast();

  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => _states.stream;

  @override
  Future<void> stop() async {
    await super.stop();
    position = Duration.zero;
    if (!isDirect) return;
    isDirect = false;
    directUsbHandover.release(this);
    _states.add(state);
  }

  @override
  Future<void> dispose() => _states.close();
}

class _CastDeck extends _Deck {
  @override
  PlaybackTempoSupport get tempoSupport => PlaybackTempoSupport.none;

  final states = StreamController<PlaybackDeckState>.broadcast(sync: true);
  final completions = StreamController<void>.broadcast(sync: true);

  @override
  Stream<PlaybackDeckState> get onPlayerStateChanged => states.stream;
  @override
  Stream<void> get onPlayerComplete => completions.stream;

  void remotePlay() {
    state = PlaybackDeckState.playing;
    states.add(state);
  }

  void complete() {
    state = PlaybackDeckState.completed;
    states.add(state);
    completions.add(null);
  }

  @override
  Future<void> dispose() async {
    await states.close();
    await completions.close();
    await super.dispose();
  }
}

class _AlbumDeck extends _CastDeck {
  final positions = StreamController<Duration>.broadcast();

  @override
  Stream<Duration> get onPositionChanged => positions.stream;
  @override
  Future<bool> setNextDeck(PlaybackDeck? next) async => false;

  @override
  Future<void> dispose() async {
    await positions.close();
    await super.dispose();
  }
}

class _AndroidDeck extends _AlbumDeck {
  Object? openError;
  Object? resumeError;
  Object? seekError;
  int plays = 0;

  @override
  bool get needsSourceReload => switch (resumeError) {
    PlatformException(details: 'route_changed') => true,
    _ => false,
  };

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
    await super.setFileSource(
      path,
      preferBitPerfect: preferBitPerfect,
      dapExclusive: dapExclusive,
      directUsb: directUsb,
      allowDop: allowDop,
      requiresDsd: requiresDsd,
      allowFixedVolume: allowFixedVolume,
      usbMaxSampleRate: usbMaxSampleRate,
      usbDitherHighPass: usbDitherHighPass,
    );
    if (openError case final error?) throw error;
  }

  @override
  Future<void> seek(Duration value) async {
    if (seekError case final error?) {
      seekError = null;
      throw error;
    }
    await super.seek(value);
  }

  @override
  Future<void> resume() async {
    if (resumeError case final error?) throw error;
    plays++;
    await super.resume();
  }
}

class _BackgroundDeck extends _AndroidDeck {
  Future<void> Function()? duringPause;

  @override
  Future<void> pause() async {
    await super.pause();
    states.add(state);
    await duringPause?.call();
  }

  @override
  Future<void> resume() async {
    await super.resume();
    states.add(state);
  }
}

/// A receiver that refuses to load the sources in [refused].
class _RefusingCastDeck extends _CastDeck {
  _RefusingCastDeck(this.refused);

  final Set<String> refused;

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
    sources.add(path);
    if (refused.contains(path)) {
      throw CastSongRefused('FLAC', StateError('TV could not load the song'));
    }
  }

  /// The receiver reports that it could not play the loaded song.
  void fail() {
    state = PlaybackDeckState.paused;
    states.add(state);
    states.addError(CastSongRefused('FLAC', StateError('TV failed')));
  }
}

class _QueuedDeck extends _TickingDeck implements QueuedPlaybackDeck {
  final completions = StreamController<void>.broadcast();
  void Function()? onStart;
  String? nextSource;
  double? nextVolume;
  bool failQueue = false;
  int queued = 0;

  @override
  bool get canQueueNextSource => true;
  @override
  Stream<void> get onPlayerComplete => completions.stream;
  @override
  Future<bool> queueNextSource(
    String source, {
    required double volume,
    required void Function() onStarted,
  }) async {
    queued++;
    if (failQueue) throw StateError('Native playlist unavailable');
    nextSource = source;
    nextVolume = volume;
    onStart = onStarted;
    return true;
  }

  @override
  Future<void> clearNextSource() async {
    nextSource = null;
    nextVolume = null;
    onStart = null;
  }

  void advance() {
    nextSource = null;
    volumes.add(nextVolume!);
    position = Duration.zero;
    onStart?.call();
  }

  @override
  Future<void> dispose() async {
    await completions.close();
    await super.dispose();
  }
}

class _DelayedSeekDeck extends _Deck {
  final seekStarted = Completer<void>();
  final seekBarrier = Completer<void>();
  final seekSources = <String>[];
  final requests = <Duration>[];

  @override
  Future<void> seek(Duration value) async {
    requests.add(value);
    if (seekStarted.isCompleted) return super.seek(value);
    seekStarted.complete();
    await seekBarrier.future;
    seekSources.add(sources.last);
    await super.seek(value);
  }
}

/// Delivers positions only when a test sends them, and keeps the tick filter
/// the handler passes.
class _TickingDeck extends _Deck {
  final positionEvents = StreamController<Duration>.broadcast();
  Duration? interval;
  bool Function()? wanted;

  @override
  Stream<Duration> get onPositionChanged => positionEvents.stream;

  @override
  void startPositionUpdates(Duration interval, {bool Function()? wanted}) {
    this.interval = interval;
    this.wanted = wanted;
  }

  @override
  Future<void> dispose() async {
    await positionEvents.close();
    await super.dispose();
  }
}

class _PhoneDeck extends _TickingDeck {
  Future<void> Function()? beforeSeek;

  @override
  Future<void> seek(Duration value) async {
    await beforeSeek?.call();
    await super.seek(value);
  }
}

/// Reports the durations a test sends.
class _DurationDeck extends _Deck {
  final durationEvents = StreamController<Duration>.broadcast();

  @override
  Stream<Duration> get onDurationChanged => durationEvents.stream;

  @override
  Future<void> dispose() async {
    await durationEvents.close();
    await super.dispose();
  }
}

class _HandoffDeck extends _TickingDeck {
  final preparing = Completer<void>();
  final prepared = Completer<void>();
  final resumedPositions = <Duration>[];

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
    await super.setFileSource(path);
    preparing.complete();
    await prepared.future;
  }

  @override
  Future<void> resume() async {
    resumedPositions.add(position);
    await super.resume();
  }
}

class _FakeRemote extends Fake implements RemotePlayback {}

class _Session implements AudioSession {
  int configurations = 0;
  final activations = <bool>[];
  bool focusGranted = true;
  Object? activationError;
  Completer<void>? configureBarrier;
  final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();
  final devicesChanged = StreamController<AudioDevicesChangedEvent>.broadcast();
  Set<AudioDevice> devices = {};

  Future<void> dispose() async {
    await interruptions.close();
    await noisy.close();
    await devicesChanged.close();
  }

  /// Changes the outputs and notifies, as a plug or a Bluetooth link does.
  void route(Set<AudioDevice> next) {
    devices = next;
    devicesChanged.add(AudioDevicesChangedEvent());
  }

  @override
  Future<Set<AudioDevice>> getDevices({
    bool includeInputs = true,
    bool includeOutputs = true,
  }) async => devices;

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      devicesChanged.stream;

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {
    configurations++;
    await configureBarrier?.future;
  }

  @override
  Future<bool> setActive(
    bool active, {
    AVAudioSessionSetActiveOptions? avAudioSessionSetActiveOptions,
    AndroidAudioFocusGainType? androidAudioFocusGainType,
    AndroidAudioAttributes? androidAudioAttributes,
    bool? androidWillPauseWhenDucked,
    AudioSessionConfiguration fallbackConfiguration =
        const AudioSessionConfiguration.music(),
  }) async {
    activations.add(active);
    if (activationError case final error?) throw error;
    return !active || focusGranted;
  }

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptions.stream;
  @override
  Stream<void> get becomingNoisyEventStream => noisy.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SessionStore implements AppStateDatabase {
  int clears = 0;
  int? persistedPositionMs;

  @override
  Future<Map<String, dynamic>?> getPlaybackSession() async => null;
  @override
  Future<bool> hasPlaybackSession() async => await getPlaybackSession() != null;
  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    persistedPositionMs = positionMs;
  }

  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    persistedPositionMs = positionMs;
    return true;
  }

  @override
  Future<void> clearPlaybackSession() async => clears++;

  @override
  Future<void> archivePlaybackSession(Map<String, dynamic> media) async =>
      clears++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PositionLog extends _SessionStore {
  final positions = <int>[];

  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    positions.add(positionMs);
    await super.savePlaybackSession(
      mediaJson: mediaJson,
      index: index,
      positionMs: positionMs,
      shuffle: shuffle,
      repeatMode: repeatMode,
    );
  }

  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) {
    positions.add(positionMs);
    return super.updatePlaybackSessionState(
      index: index,
      positionMs: positionMs,
      shuffle: shuffle,
      repeatMode: repeatMode,
    );
  }
}

class _ResumeSessionStore extends _SessionStore {
  Map<String, dynamic>? active;
  Map<String, dynamic>? archived;
  Map<String, dynamic>? preview;
  Future<void> Function()? beforeResumeLoad;
  int resumeReads = 0;

  @override
  Future<Map<String, dynamic>?> getPlaybackSession() async => active;

  @override
  Future<void> savePlaybackSession({
    required Uint8List mediaJson,
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    await super.savePlaybackSession(
      mediaJson: mediaJson,
      index: index,
      positionMs: positionMs,
      shuffle: shuffle,
      repeatMode: repeatMode,
    );
    active = {
      'version': 2,
      'media': jsonDecode(utf8.decode(mediaJson)),
      'index': index,
      'positionMs': positionMs,
      'shuffle': shuffle,
      'repeat': repeatMode,
    };
  }

  @override
  Future<bool> updatePlaybackSessionState({
    required int index,
    required int positionMs,
    required bool shuffle,
    required String repeatMode,
  }) async {
    if (active == null) return false;
    active = {
      ...active!,
      'index': index,
      'positionMs': positionMs,
      'shuffle': shuffle,
      'repeat': repeatMode,
    };
    return super.updatePlaybackSessionState(
      index: index,
      positionMs: positionMs,
      shuffle: shuffle,
      repeatMode: repeatMode,
    );
  }

  @override
  Future<void> archivePlaybackSession(Map<String, dynamic> media) async {
    archived = active;
    preview = {'media': media, 'positionMs': active?['positionMs']};
    active = null;
    clears++;
  }

  @override
  Future<Map<String, dynamic>?> getPlaybackResumePreview() async => preview;

  @override
  Future<Map<String, dynamic>?> getPlaybackResumeSession() async {
    resumeReads++;
    await beforeResumeLoad?.call();
    return archived;
  }

  @override
  Future<void> clearPlaybackResume() async {
    archived = preview = null;
  }
}

class _DeletionHandler extends MusicPlayerHandler {
  _DeletionHandler(MusicPlayerRuntime runtime) : super(runtime: runtime);

  final deletedSources = <String>[];

  @override
  Future<void> onSourceDeleted(String source) async =>
      deletedSources.add(source);
}

class _Recorder extends ListeningRecorder {
  _Recorder({required super.write, required super.elapsed, required super.now});

  int updates = 0;
  int flushes = 0;
  ListeningTrack? latestTrack;

  @override
  Future<void> flush() {
    flushes++;
    return super.flush();
  }

  @override
  void update(
    ListeningTrack? track, {
    required bool playing,
    bool ended = false,
  }) {
    updates++;
    latestTrack = track;
    super.update(track, playing: playing, ended: ended);
  }
}

class _QueueLibrary with PlaybackLibraryRows {
  _QueueLibrary(this.songs);

  @override
  final List<Map<String, dynamic>> songs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One scanned album and the songs a search finds, as a media browser such
/// as Android Auto reads them.
class _BrowsedLibrary with PlaybackLibraryRows {
  static Map<String, dynamic> song(String id, int number) => {
    'id': id,
    'trackName': 'Song $id',
    'artistName': 'Artist',
    'albumName': 'Album',
    'filePath': '/album/$id.flac',
    'scannedAt': '2026-01-01T00:00:00.000Z',
    'trackNumber': number,
  };

  final album = [song('c', 3), song('a', 1), song('b', 2)];

  @override
  List<Map<String, dynamic>> get songs => [
    for (final row in album) {'source': 'local', 'item': row},
  ];

  @override
  Future<QueueLibraryDbPage> getQueueAlbumPageResult(
    QueueLibraryDbQuery request,
  ) async => const QueueLibraryDbPage(
    rows: [
      {
        'queue_source': 'local',
        'album_key': 'album',
        'album_name': 'Album',
        'artist_name': 'Artist',
      },
    ],
    nextCursor: null,
  );

  @override
  Future<List<Map<String, dynamic>>> getQueueLocalAlbumTracksByKey(
    String albumKey,
  ) async => albumKey == 'album' ? album : const [];

  @override
  Future<List<LibrarySearchHit>> searchLibrary({
    required String query,
    required LibrarySearchKind kind,
    required bool includeLocal,
    String? source,
    String? sourceId,
    int limit = 40,
    int offset = 0,
    bool typosOnly = false,
    bool Function()? isCancelled,
  }) async => kind == LibrarySearchKind.songs && query == 'song b'
      ? const [
          LibrarySearchHit(
            kind: LibrarySearchKind.songs,
            id: 'b',
            title: 'Song b',
            source: 'local',
          ),
        ]
      : const [];

  @override
  Future<Map<String, dynamic>?> getById(String id) async {
    for (final row in album) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> findByTrackAndArtist(
    String trackName,
    String artistName,
  ) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoHistory implements HistoryDatabase {
  @override
  Future<Map<String, dynamic>?> findByFilePath(String filePath) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Loved collection by track key.
class _Loved implements LibraryCollectionsDatabase {
  final keys = <String>{};

  @override
  Future<Set<String>> lovedKeysOf(Track track) async => {
    if (keys.contains(trackCollectionKey(track))) trackCollectionKey(track),
  };

  @override
  Future<void> upsertLovedEntry({
    required String trackKey,
    required String trackJson,
    required String addedAt,
  }) async => keys.add(trackKey);

  @override
  Future<void> deleteLovedTracks(List<String> trackKeys) async =>
      keys.removeAll(trackKeys);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// With Local Library on, the Resume card reads neither History nor Library.
final _localLibraryOn = settingsProvider.overrideWith(
  () => FixedSettingsNotifier(const AppSettings(localLibraryEnabled: true)),
);

MusicPlayerRuntime _runtime({
  AppSettings settings = const AppSettings(pauseOnMute: false),
  Future<MusicPlayerHandler> Function(MusicPlayerHandler Function())?
  initialize,
  List<_Deck>? decks,
  PlaybackDeck Function(String)? createDeck,
  PlaybackDeck Function(CastOutput, MediaItem? Function())? createCastDeck,
  Stream<double> volumeChanges = const Stream.empty(),
  SourceDeletionEvents? sourceDeletionEvents,
  SourceMetadataEvents? sourceMetadataEvents,
  Future<Map<String, dynamic>> Function(String, {String? displayName})?
  readMetadata,
  ListeningRecorder? recorder,
  AutoplayPersonalization Function()? createPersonalization,
  AutoplayTaste Function()? createTaste,
  AutoplayRanker Function()? createRanker,
  SuggestionOutcomes Function()? createSuggestionOutcomes,
  bool isIOS = false,
  bool isAndroid = false,
  bool? isMacOS,
  void Function()? onMediaButtonClaim,
  Future<void> Function()? synchronizePlaybackState,
  _Session? session,
  AppStateDatabase? sessionDatabase,
  LibraryDatabase? libraryDatabase,
  HistoryDatabase? historyDatabase,
  LibraryCollectionsDatabase? collectionsDatabase,
  Future<String?> Function(String)? recoverMissingFile,
  Future<String?> Function(String, String, AppSettings)? recoverMovedDownload,
  Future<ContentUriPlaybackLease?> Function(String)? openPlaybackLease,
  Future<String> Function(String)? resolveNetworkSource,
  Future<String?> Function(String)? offlineCopy,
  NetworkPlaybackCache? networkCache,
  Future<Map<String, dynamic>> Function(String)? readNetworkMetadata,
  CoverStore? coverStore,
  Future<bool> Function()? callActive,
  AutomaticPreamp? automaticPreamp,
}) {
  if (isAndroid) {
    const channel = MethodChannel(
      'com.ryanheise.audio_service.handler.methods',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'androidForceEnableMediaButtons') {
        onMediaButtonClaim?.call();
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
  final audioSession = session ?? _Session();
  addTearDown(audioSession.dispose);
  final runtime = MusicPlayerRuntime(
    settings: settings,
    dependencies: PlaybackDependencies(
      createPersonalization:
          createPersonalization ?? AutoplayPersonalization.new,
      createTaste: createTaste ?? AutoplayTaste.new,
      createRanker: createRanker ?? AutoplayRanker.new,
      createSuggestionOutcomes:
          createSuggestionOutcomes ?? SuggestionOutcomes.new,
      createDeck:
          createDeck ??
          (_) {
            final deck = _Deck();
            decks?.add(deck);
            return deck;
          },
      createCastDeck: createCastDeck ?? (_, _) => _Deck(),
      audioSession: () async => audioSession,
      initializeHandler: initialize ?? (builder) async => builder(),
      synchronizePlaybackState: synchronizePlaybackState ?? () async {},
      readMetadata:
          readMetadata ??
          (_, {displayName}) async => {'replaygain_track_gain': '-6 dB'},
      recoverMissingFile: recoverMissingFile ?? (_) async => null,
      recoverMovedDownload: recoverMovedDownload ?? (_, _, _) async => null,
      openPlaybackLease: openPlaybackLease ?? (_) async => null,
      resolveNetworkSource:
          resolveNetworkSource ?? NetworkStorageService.instance.resolve,
      offlineCopy: offlineCopy ?? (_) async => null,
      networkCache: () => networkCache,
      readNetworkMetadata:
          readNetworkMetadata ?? NetworkMetadataService.instance.read,
      coverStore: coverStore,
      callActive: callActive ?? () async => false,
      automaticPreamp: automaticPreamp,
      sessionDatabase: sessionDatabase ?? _SessionStore(),
      libraryDatabase: libraryDatabase,
      historyDatabase: historyDatabase,
      collectionsDatabase: collectionsDatabase,
      recorder:
          recorder ??
          ListeningRecorder(
            write: (_) async {},
            elapsed: () => Duration.zero,
            now: () => DateTime(2026),
          ),
      volumeChanges: volumeChanges,
      sourceDeletionEvents: sourceDeletionEvents ?? SourceDeletionEvents(),
      sourceMetadataEvents: sourceMetadataEvents ?? SourceMetadataEvents(),
      isAndroid: isAndroid,
      isIOS: isIOS,
      isMacOS: isMacOS,
    ),
  );
  addTearDown(runtime.dispose);
  return runtime;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

const _item = MediaItem(id: 'one', title: 'One');
const _track = PlayableMedia(
  id: 'one',
  source: '/one.flac',
  title: 'One',
  artist: 'Artist',
  duration: Duration(seconds: 60),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A focused playback test can initialize preferences before any queue test.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Library search queue starts on demand if Next interrupts preparation',
    () async {
      final preparing = Completer<void>();
      final release = Completer<void>();
      final decks = <_Deck>[];
      final handler = await _runtime(
        isAndroid: true,
        decks: decks,
        recoverMovedDownload: (source, _, _) async {
          if (source == _track.source) {
            preparing.complete();
            await release.future;
          }
          return null;
        },
      ).initialize();
      const next = PlayableMedia(
        id: 'next',
        source: '/two.flac',
        title: 'Next',
        artist: 'Artist',
      );
      var reads = 0;
      final playing = handler.playWithQueue(_track, (_) async {
        reads++;
        return (items: [_track, next], index: 0);
      });
      await preparing.future;
      expect(reads, 0);
      final skip = handler.skipToNext();
      await _settle();
      expect(reads, 1);
      release.complete();
      await Future.wait([playing, skip]);
      expect(decks.first.sources, [next.source]);
      expect(handler.mediaItem.value?.id, next.id);
      expect(reads, 1);
    },
  );

  group('Library search queue', () {
    PlayableMedia song(String id) =>
        PlayableMedia(id: id, source: '/$id.flac', title: id, artist: 'Artist');

    final songs = [
      for (final id in ['a', 'b', 'c', 'd']) song(id),
    ];
    late Completer<void> ready;
    late Future<void> cancelled;
    late _CastDeck deck;
    late MusicPlayerHandler handler;

    setUp(() async {
      ready = Completer<void>();
      deck = _CastDeck();
      var first = true;
      handler = await _runtime(
        createDeck: (_) {
          if (!first) return _Deck();
          first = false;
          return deck;
        },
      ).initialize();
      await handler.playWithQueue(songs[1], (signal) async {
        cancelled = signal;
        await ready.future;
        return (items: songs, index: 1);
      });
    });

    test(
      'starts before the list and keeps the source, pause and seek',
      () async {
        expect(deck.sources, ['/b.flac']);
        expect(deck.state, PlaybackDeckState.playing);
        final current = handler.queue.value.single;
        await handler.pause();
        await handler.seek(const Duration(seconds: 12));
        ready.complete();
        await _settle();

        expect(handler.queue.value.map((item) => item.id), [
          'a',
          'b',
          'c',
          'd',
        ]);
        expect(handler.queue.value[1], same(current));
        expect(handler.playbackState.value.queueIndex, 1);
        expect(handler.playbackState.value.playing, isFalse);
        expect(
          handler.playbackState.value.position,
          const Duration(seconds: 12),
        );
        expect(deck.sources, ['/b.flac']);
      },
    );

    for (final next in [true, false]) {
      test(
        'an early ${next ? 'Next' : 'Previous'} waits for its neighbour',
        () async {
          final skip = next ? handler.skipToNext() : handler.skipToPrevious();
          await _settle();
          expect(deck.sources, ['/b.flac']);
          ready.complete();
          await skip;
          expect(deck.sources, ['/b.flac', next ? '/c.flac' : '/a.flac']);
        },
      );
    }

    test('finishing the song before the list advances once', () async {
      deck.complete();
      await _settle();
      ready.complete();
      await _settle();
      expect(deck.sources, ['/b.flac', '/c.flac']);
    });

    test('Play next survives the list arriving', () async {
      final added = handler.enqueue(song('next'), playNext: true);
      ready.complete();
      await added;
      expect(handler.queue.value.map((item) => item.id), [
        'a',
        'b',
        'next',
        'c',
        'd',
      ]);
      await handler.skipToNext();
      expect(deck.sources, ['/b.flac', '/next.flac']);
    });

    test(
      'shuffle keeps the first song and restores the original order',
      () async {
        await handler.setShuffleMode(AudioServiceShuffleMode.all);
        ready.complete();
        await _settle();
        expect(handler.queue.value.first.id, 'b');
        expect(handler.queue.value.length, 4);
        expect(handler.playbackState.value.queueIndex, 0);
        await handler.setShuffleMode(AudioServiceShuffleMode.none);
        expect(handler.queue.value.map((item) => item.id), [
          'a',
          'b',
          'c',
          'd',
        ]);
        expect(handler.playbackState.value.queueIndex, 1);
        expect(deck.sources, ['/b.flac']);
      },
    );

    test(
      'a new selection cancels an early skip and ignores a late list',
      () async {
        final skip = handler.skipToNext();
        await handler.setQueueAndPlay([song('x'), song('y')]);
        await skip;
        await cancelled;
        ready.complete();
        await _settle();
        expect(deck.sources, ['/b.flac', '/x.flac']);
        expect(handler.queue.value.map((item) => item.id), ['x', 'y']);
      },
    );

    test('Stop does not wait for or restore a late list', () async {
      await handler.stop(keepResume: false);
      await cancelled;
      final stopped = handler.queue.value;
      ready.complete();
      await _settle();
      expect(handler.queue.value, same(stopped));
      expect(handler.playbackState.value.queueIndex, isNull);
      expect(handler.mediaItem.value, isNull);
      expect(deck.sources, ['/b.flac']);
    });

    test('a failed load leaves the song playing and releases edits', () async {
      final added = handler.enqueue(song('new'));
      ready.completeError(StateError('list unavailable'));
      await added;
      expect(handler.queue.value.map((item) => item.id), ['b', 'new']);
      expect(deck.state, PlaybackDeckState.playing);
      expect(deck.sources, ['/b.flac']);
    });
  });

  test(
    'a ReplayGain edit replaces the gain of a gapless song already queued',
    () async {
      final deck = _QueuedDeck();
      var gain = '-6 dB';
      final player = await _runtime(
        settings: const AppSettings(
          playbackNormalization: true,
          autoMix: false,
          gaplessPlayback: true,
        ),
        createDeck: (_) => deck,
        readMetadata: (_, {displayName}) async => {
          'replaygain_track_gain': gain,
        },
      ).initialize();
      const next = PlayableMedia(
        id: 'two',
        source: '/two.flac',
        title: 'Two',
        artist: 'Artist',
      );
      await player.setQueueAndPlay([_track, next]);
      Future<void> prepare(int seconds) async {
        deck.positionEvents.add(Duration(seconds: seconds));
        for (var i = 0; i < 30 && deck.nextSource == null; i++) {
          await _settle();
        }
        expect(deck.nextSource, next.source);
      }

      await prepare(45);
      expect(deck.nextVolume, closeTo(0.501, 0.001));
      gain = '-12 dB';
      await player.onReplayGainChanged(next.source);
      expect(deck.nextSource, isNull);
      await prepare(46);
      expect(deck.nextVolume, closeTo(0.251, 0.001));
      expect(deck.volumes.last, closeTo(0.501, 0.001));
      deck.advance();
      await _settle();
      expect(player.processing.normalizationGain, closeTo(0.251, 0.001));
    },
  );

  test('exclusive gapless advances metadata on one continuous deck', () async {
    final deck = _QueuedDeck();
    var created = 0;
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        exclusiveOutput: true,
        gaplessPlayback: true,
        autoMix: true,
        playbackNormalization: true,
      ),
      createDeck: (_) {
        created++;
        return deck;
      },
      readMetadata: (path, {displayName}) async => {
        'replaygain_track_gain': path == '/two.flac' ? '-12 dB' : '-6 dB',
      },
    );
    playbackExclusiveOutput.value = true;
    addTearDown(() => playbackExclusiveOutput.value = false);
    final player = await runtime.initialize();
    await player.setQueueAndPlay([
      _track,
      const PlayableMedia(
        id: 'two',
        source: '/two.flac',
        title: 'Two',
        artist: 'Artist',
        duration: Duration(seconds: 60),
      ),
      const PlayableMedia(
        id: 'three',
        source: '/three.flac',
        title: 'Three',
        artist: 'Artist',
        duration: Duration(seconds: 60),
      ),
    ]);
    deck.positionEvents.add(const Duration(seconds: 45));
    for (var i = 0; i < 30 && deck.nextSource == null; i++) {
      await _settle();
    }
    expect(deck.nextSource, '/two.flac');
    deck.advance();
    await _settle();
    expect(player.mediaItem.value!.id, 'two');
    expect(player.playbackState.value.queueIndex, 1);
    expect(player.processing.normalizationGain, closeTo(0.251189, 0.000001));
    expect(deck.sources, ['/one.flac']);
    expect(deck.disposals, 0);
    expect(created, 1);
    deck.positionEvents.add(const Duration(seconds: 45));
    for (var i = 0; i < 30 && deck.nextSource == null; i++) {
      await _settle();
    }
    expect(deck.nextSource, '/three.flac');
    await player.setRepeatMode(AudioServiceRepeatMode.one);
    await _settle();
    expect(deck.nextSource, isNull);
    expect(created, 1);
  });

  test('the media3 engine setting reaches the decks on Android only', () {
    addTearDown(() => playbackMedia3Engine.value = false);
    final android = _runtime(isAndroid: true);
    android.configure(android.settings.copyWith(media3Engine: true));
    expect(playbackMedia3Engine.value, isTrue);
    android.configure(android.settings.copyWith(media3Engine: false));
    expect(playbackMedia3Engine.value, isFalse);

    final other = _runtime();
    other.configure(other.settings.copyWith(media3Engine: true));
    expect(playbackMedia3Engine.value, isFalse);
  });

  group('Android mixer recovery', () {
    late _AndroidDeck primary;
    late List<_AndroidDeck> alternates;
    late PlayableMedia song;
    final unsupported = PlatformException(
      code: 'AndroidAudioError',
      message: 'Android could not play this audio.',
      details: 'MEDIA_ERROR_UNKNOWN {what:1}, MEDIA_ERROR_UNSUPPORTED',
    );
    const decoder = Media3PlaybackException(
      'Android could not play this audio.',
      errorCode: 'ERROR_CODE_DECODING_FAILED',
      prepared: true,
    );

    setUp(() async {
      primary = _AndroidDeck();
      alternates = [];
      final folder = await Directory.systemTemp.createTemp('android-mixer-');
      addTearDown(() => folder.delete(recursive: true));
      final file = await File('${folder.path}/local.flac').create();
      song = PlayableMedia(
        id: 'local',
        source: file.path,
        title: 'Local',
        artist: 'Artist',
        format: 'FLAC',
        sampleRate: 44100,
        bitDepth: 16,
        duration: const Duration(minutes: 4, seconds: 35),
      );
      addTearDown(() => playbackMedia3Engine.value = false);
    });

    MusicPlayerRuntime runtime({
      bool media3 = false,
      bool hiRes = false,
      Future<String?> Function(String, String, AppSettings)? recover,
      Future<ContentUriPlaybackLease?> Function(String)? openLease,
    }) {
      final settings = AppSettings(
        media3Engine: media3,
        pauseOnMute: false,
        usbBitPerfect: hiRes,
        dapExclusive: hiRes,
      );
      return _runtime(
        isAndroid: true,
        settings: settings,
        recoverMovedDownload: recover,
        openPlaybackLease: openLease,
        createDeck: (_) => Media3EngineDeck(
          audioplayers: primary,
          createMedia3: () {
            final deck = _AndroidDeck();
            alternates.add(deck);
            return deck;
          },
        ),
      )..configure(settings);
    }

    test('the mixer moves a document to media3 through a new lease', () async {
      addTearDown(() {
        playbackSongLevelsArmed.value = false;
        playbackSongPartsModel.value = null;
      });
      const uri = 'content://music/document/42';
      var opens = 0;
      final handler = await runtime(
        openLease: (source) async {
          expect(source, uri);
          return ContentUriPlaybackLease(
            path: '/proc/self/fd/${++opens + 6}',
            token: 'lease-$opens',
            displayName: 'Song.flac',
          );
        },
      ).initialize();
      await handler.setQueueAndPlay([
        PlayableMedia.fromJson({...song.toJson(), 'source': uri})!,
      ]);
      expect((await handler.readSongParts()).state, SongPartsState.off);
      await handler.seek(const Duration(seconds: 20));
      await handler.pause();

      playbackSongPartsModel.value = '/model';
      playbackSongLevelsArmed.value = true;
      expect((await handler.readSongParts()).state, SongPartsState.preparing);
      await until(
        () => alternates.isNotEmpty && alternates.single.volumes.length > 1,
      );
      expect(primary.sources, ['/proc/self/fd/7']);
      expect(alternates.single.sources, ['/proc/self/fd/8']);
      expect(alternates.single.position, const Duration(seconds: 20));
      expect(alternates.single.volumes, [0, 1]);
      expect(handler.playbackState.value.playing, isFalse);
      expect(playbackTakesSongsApart.value, isTrue);
      await handler.play();
      expect(alternates.single.plays, 1);
      expect(primary.plays, 1);
    });

    test('a rejected mixer after Hi-Res falls back for one song', () async {
      final app = runtime(hiRes: true);
      final handler = await app.initialize();
      primary.openError = unsupported;
      await handler.setQueueAndPlay([song, _track]);
      expect(primary.outputOptions!['exclusive'], isTrue);
      expect(alternates, hasLength(1));
      expect(alternates.single.sources, [song.source]);
      expect(alternates.single.outputOptions!['bitPerfect'], isFalse);
      expect(alternates.single.plays, 1);
      expect(handler.playbackState.value.errorMessage, isNull);
      expect(app.settings.dapExclusive, isTrue);
      expect(playbackMedia3Engine.value, isFalse);
      primary.openError = null;
      await handler.skipToNext();
      expect(primary.sources, [song.source, _track.source]);
      expect(primary.outputOptions!['exclusive'], isTrue);
      expect(primary.plays, 1);
    });

    test(
      'a late decoder failure resumes at 0:56 without a retry loop',
      () async {
        final handler = await runtime(media3: true).initialize();
        await handler.setQueueAndPlay([song]);
        await handler.seek(const Duration(seconds: 56));
        alternates.single.states
          ..addError(decoder)
          ..addError(decoder);
        await until(() => primary.plays == 1);
        expect(primary.sources, [song.source]);
        expect(primary.position.inMilliseconds, closeTo(56000, 300));
        expect(handler.playbackState.value.queueIndex, 0);
        expect(handler.playbackState.value.errorMessage, isNull);
        expect(playbackMedia3Engine.value, isTrue);

        primary.states.addError(unsupported);
        await until(() => alternates.length == 2 && alternates.last.plays == 1);
        alternates.last.states.addError(decoder);
        await until(() => handler.playbackState.value.errorMessage != null);
        expect(primary.plays, 1);
        expect(alternates, hasLength(2));
        expect(handler.mediaItem.value?.id, song.id);
      },
    );

    test('an error on first resume also switches engines', () async {
      primary.resumeError = unsupported;
      final handler = await runtime().initialize();
      await handler.setQueueAndPlay([song]);
      expect(alternates.single.plays, 1);
      expect(handler.playbackState.value.errorMessage, isNull);
    });

    test('a failed AAudio seek reopens at the requested position', () async {
      final handler = await runtime(hiRes: true).initialize();
      await handler.setQueueAndPlay([song]);
      primary.seekError = const HiResPlaybackFailure();
      await handler.seek(const Duration(seconds: 56));
      expect(primary.plays, 2);
      expect(primary.position.inMilliseconds, closeTo(56000, 300));
      expect(primary.outputOptions!['bitPerfect'], isFalse);
      expect(handler.playbackState.value.errorMessage, isNull);
    });

    test(
      'an AAudio decode failure reopens the document with a new lease',
      () async {
        var opens = 0;
        const uri = 'content://music/document/42';
        final handler = await runtime(
          hiRes: true,
          openLease: (source) async {
            expect(source, uri);
            opens++;
            return ContentUriPlaybackLease(
              path: '/proc/self/fd/${opens + 6}',
              token: 'lease-$opens',
              displayName: 'Song.flac',
            );
          },
        ).initialize();
        await handler.setQueueAndPlay([
          PlayableMedia.fromJson({...song.toJson(), 'source': uri})!,
        ]);
        primary.isDirect = true;
        await handler.seek(const Duration(seconds: 20));
        primary.states.addError(const HiResPlaybackFailure());
        await until(() => primary.plays == 2);
        expect(primary.sources, ['/proc/self/fd/7', '/proc/self/fd/8']);
        expect(primary.position.inMilliseconds, closeTo(20000, 300));
        expect(primary.outputOptions!['bitPerfect'], isFalse);
        expect(primary.outputOptions!['exclusive'], isFalse);
        expect(alternates, isEmpty);
        expect(handler.playbackState.value.errorMessage, isNull);
      },
    );

    test('a removed headset never sends a document to the speaker', () async {
      var opens = 0;
      final handler = await runtime(
        hiRes: true,
        openLease: (_) async => ContentUriPlaybackLease(
          path: '/proc/self/fd/7',
          token: 'lease-${++opens}',
          displayName: 'Song.flac',
        ),
      ).initialize();
      primary.resumeError = PlatformException(
        code: 'aaudio_exclusive',
        details: 'route_changed',
      );
      await handler.setQueueAndPlay([
        PlayableMedia.fromJson({
          ...song.toJson(),
          'source': 'content://music/document/42',
        })!,
      ]);
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.errorMessage, isNull);
      expect(handler.queue.value, hasLength(1));
      expect(primary.plays, 0);
      expect(opens, 1);
      expect(alternates, isEmpty);
      primary.resumeError = null;
      await handler.play();
      expect(primary.plays, 1);
      expect(opens, 2);
    });

    Future<(MusicPlayerHandler, Completer<String?>)> pendingRecovery() async {
      final pending = Completer<void>();
      final release = Completer<String?>();
      var opens = 0;
      final handler = await runtime(
        recover: (path, _, _) async {
          if (path == song.source && ++opens == 2) {
            pending.complete();
            return release.future;
          }
          return null;
        },
      ).initialize();
      await handler.setQueueAndPlay([song, _track]);
      await handler.seek(const Duration(seconds: 56));
      primary.states.addError(unsupported);
      await pending.future.timeout(const Duration(seconds: 5));
      return (handler, release);
    }

    test('Next supersedes a pending recovery before it can play', () async {
      final (handler, release) = await pendingRecovery();
      final next = handler.skipToNext();
      release.complete(null);
      await next;
      expect(handler.mediaItem.value?.id, _track.id);
      expect(primary.sources, [song.source, _track.source]);
      expect(alternates, isEmpty);
    });

    test('Pause during recovery preserves the playhead until Play', () async {
      final (handler, release) = await pendingRecovery();
      final paused = handler.pause();
      release.complete(null);
      await paused;
      expect(handler.playbackState.value.playing, isFalse);
      expect(primary.plays, 1);
      expect(alternates, isEmpty);
      primary.position = Duration.zero;
      await handler.play();
      expect(primary.position.inMilliseconds, closeTo(56000, 300));
    });

    test('a decoder failure during Play after a pause can recover', () async {
      final handler = await runtime().initialize();
      await handler.setQueueAndPlay([song]);
      await handler.pause();
      primary.resumeError = unsupported;
      await handler.play();
      await until(() => alternates.isNotEmpty && alternates.single.plays == 1);
      expect(handler.playbackState.value.errorMessage, isNull);
    });

    test('a paused song recovers without becoming audible', () async {
      final handler = await runtime().initialize();
      await handler.setQueueAndPlay([song]);
      await handler.seek(const Duration(seconds: 17));
      await handler.pause();
      primary.states.addError(unsupported);
      await until(
        () =>
            alternates.isNotEmpty && alternates.single.position > Duration.zero,
      );
      expect(alternates.single.plays, 0);
      expect(handler.playbackState.value.playing, isFalse);
      await handler.play();
      expect(alternates.single.plays, 1);
    });

    test('lost file permission does not switch engines', () async {
      final handler = await runtime(media3: true).initialize();
      await handler.setQueueAndPlay([song]);
      alternates.single.states.addError(
        const Media3PlaybackException(
          'Access denied',
          errorCode: 'ERROR_CODE_IO_NO_PERMISSION',
        ),
      );
      await until(() => handler.playbackState.value.errorMessage != null);
      expect(primary.sources, isEmpty);
      expect(alternates, hasLength(1));
    });
  });

  test(
    'NAS codec and container reach the player behind an opaque URL',
    () async {
      const proxy = 'http://127.0.0.1:1/stream/123';
      final primary = _Deck();
      final media3 = _Deck();
      final handler = await _runtime(
        isAndroid: true,
        settings: const AppSettings(media3Engine: false, pauseOnMute: false),
        createDeck: (_) =>
            Media3EngineDeck(audioplayers: primary, createMedia3: () => media3),
        resolveNetworkSource: (_) async => proxy,
      ).initialize();
      for (final codec in ['alac', null, 'aac']) {
        await handler.setQueueAndPlay([
          PlayableMedia(
            id: 'track-$codec',
            source: 'network://nas/track-$codec.m4a',
            title: 'Song',
            artist: 'Artist',
            format: codec,
          ),
        ]);
      }
      expect(media3.sources, ['stream $proxy', 'stream $proxy']);
      expect(primary.sources, ['stream $proxy']);
    },
  );

  test('skip silence needs Android, the media3 engine and no AutoMix', () {
    addTearDown(() {
      playbackMedia3Engine.value = false;
      playbackSkipSilence.value = false;
    });
    final android = _runtime(isAndroid: true);
    final on = android.settings.copyWith(
      media3Engine: true,
      skipSilence: true,
      autoMix: false,
    );
    android.configure(on);
    expect(playbackSkipSilence.value, isTrue);
    android.configure(on.copyWith(autoMix: true));
    expect(playbackSkipSilence.value, isFalse);
    android.configure(on.copyWith(media3Engine: false));
    expect(playbackSkipSilence.value, isFalse);
    android.configure(on.copyWith(skipSilence: false));
    expect(playbackSkipSilence.value, isFalse);

    final other = _runtime();
    other.configure(on);
    expect(playbackSkipSilence.value, isFalse);
  });

  test('spatial audio follows the setting for the decks', () {
    addTearDown(() => playbackSpatialAudio.value = true);
    final runtime = _runtime(isAndroid: true);
    runtime.configure(runtime.settings.copyWith(spatialAudio: false));
    expect(playbackSpatialAudio.value, isFalse);
    runtime.configure(runtime.settings.copyWith(spatialAudio: true));
    expect(playbackSpatialAudio.value, isTrue);
  });

  test('changing the engine drops a song queued on the old one', () async {
    final deck = _QueuedDeck();
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        gaplessPlayback: true,
        autoMix: false,
        media3Engine: true,
      ),
      createDeck: (_) => deck,
    );
    final player = await runtime.initialize();
    await player.setQueueAndPlay([
      _track,
      const PlayableMedia(
        id: 'two',
        source: '/two.flac',
        title: 'Two',
        artist: 'Artist',
        duration: Duration(seconds: 60),
      ),
    ]);
    deck.positionEvents.add(const Duration(seconds: 45));
    for (var i = 0; i < 30 && deck.nextSource == null; i++) {
      await _settle();
    }
    expect(deck.nextSource, '/two.flac');

    runtime.configure(runtime.settings.copyWith(media3Engine: false));
    await _settle();
    expect(deck.nextSource, isNull);
    // The next position prepares it again, on the engine now chosen.
    deck.positionEvents.add(const Duration(seconds: 46));
    for (var i = 0; i < 30 && deck.nextSource == null; i++) {
      await _settle();
    }
    expect(deck.nextSource, '/two.flac');
    expect(deck.queued, 2);
  });

  group('timed sleep timer', () {
    Future<(MusicPlayerHandler, _QueuedDeck)> start() async {
      final deck = _QueuedDeck();
      final player = await _runtime(
        settings: const AppSettings(pauseOnMute: false, autoMix: false),
        createDeck: (_) => deck,
      ).initialize();
      await player.setQueueAndPlay([_track]);
      return (player, deck);
    }

    Future<void> elapse(MusicPlayerHandler player) async {
      for (var i = 0; i < 100 && player.sleepTimerEndsAt != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await _settle();
      await _settle();
    }

    test(
      'softens, pauses, and gives the volume back for the next play',
      () async {
        final (player, deck) = await start();
        final gains = <double>[];
        void record() => gains.add(playbackSleepGain.value);
        playbackSleepGain.addListener(record);
        addTearDown(() => playbackSleepGain.removeListener(record));

        player.setSleepTimer(const Duration(milliseconds: 600));
        expect(player.sleepTimerEnd.value, isNotNull);
        await elapse(player);
        expect(gains.where((gain) => gain < 1), isNotEmpty);
        expect(deck.state, PlaybackDeckState.paused);
        expect(player.playbackState.value.playing, isFalse);
        expect(player.pausedBySleepTimer.value, isTrue);
        expect(player.sleepTimerMode.value, SleepTimerMode.off);
        expect(playbackSleepGain.value, 1);

        await player.play();
        await _settle();
        expect(player.playbackState.value.playing, isTrue);
        expect(player.pausedBySleepTimer.value, isFalse);
      },
    );

    test('a song paused by hand before it is not called its doing', () async {
      final (player, _) = await start();
      player.setSleepTimer(const Duration(milliseconds: 60));
      await player.pause();
      await elapse(player);
      expect(player.pausedBySleepTimer.value, isFalse);
      expect(playbackSleepGain.value, 1);
    });

    test('can be moved while it runs, and only then', () async {
      final (player, _) = await start();
      player.extendSleepTimer(const Duration(minutes: 10));
      expect(player.sleepTimerMode.value, SleepTimerMode.off);

      player.setSleepTimer(const Duration(minutes: 5));
      player.extendSleepTimer(const Duration(minutes: 10));
      final left = player.sleepTimerEndsAt!.difference(DateTime.now());
      expect(left.inSeconds, inInclusiveRange(14 * 60 + 50, 15 * 60));
      player.cancelSleepTimer();
      expect(player.sleepTimerEnd.value, isNull);
    });
  });

  group('end-of-song sleep timer', () {
    const two = PlayableMedia(
      id: 'two',
      source: '/two.flac',
      title: 'Two',
      artist: 'Artist',
      duration: Duration(seconds: 60),
    );
    const three = PlayableMedia(
      id: 'three',
      source: '/three.flac',
      title: 'Three',
      artist: 'Artist',
      duration: Duration(seconds: 60),
    );

    Future<(MusicPlayerHandler, _QueuedDeck)> start() async {
      final deck = _QueuedDeck();
      final runtime = _runtime(
        settings: const AppSettings(
          pauseOnMute: false,
          gaplessPlayback: true,
          autoMix: false,
        ),
        createDeck: (_) => deck,
      );
      final player = await runtime.initialize();
      await player.setQueueAndPlay([_track, two, three]);
      return (player, deck);
    }

    Future<void> finish(MusicPlayerHandler player, _QueuedDeck deck) async {
      final index = player.playbackState.value.queueIndex;
      deck.state = PlaybackDeckState.completed;
      deck.completions.add(null);
      for (
        var i = 0;
        i < 30 && player.playbackState.value.queueIndex == index;
        i++
      ) {
        await _settle();
      }
      await _settle();
    }

    test('drops a queued next song and loads the next one paused', () async {
      final (player, deck) = await start();
      deck.positionEvents.add(const Duration(seconds: 45));
      for (var i = 0; i < 30 && deck.nextSource == null; i++) {
        await _settle();
      }
      expect(deck.nextSource, '/two.flac');

      player.setSleepTimerEndOfSong();
      await _settle();
      expect(player.sleepAtEndOfSong, isTrue);
      expect(player.sleepTimerEndsAt, isNull);
      expect(deck.nextSource, isNull);
      // Gapless stays off for the rest of the song.
      deck.positionEvents.add(const Duration(seconds: 50));
      for (var i = 0; i < 5; i++) {
        await _settle();
      }
      expect(deck.nextSource, isNull);

      await finish(player, deck);
      expect(player.playbackState.value.queueIndex, 1);
      expect(player.mediaItem.value!.id, 'two');
      expect(player.playbackState.value.playing, isFalse);
      expect(deck.state, isNot(PlaybackDeckState.playing));
      expect(deck.sources.last, '/two.flac');
      expect(player.sleepAtEndOfSong, isFalse);
      expect(player.pausedBySleepTimer.value, isTrue);
      await player.play();
      await _settle();
      expect(player.pausedBySleepTimer.value, isFalse);
    });

    test('a skip moves the stop to the end of the new song', () async {
      final (player, deck) = await start();
      player.setSleepTimerEndOfSong();
      await player.skipToNext();
      await _settle();
      expect(player.mediaItem.value!.id, 'two');
      expect(player.playbackState.value.playing, isTrue);
      expect(player.sleepAtEndOfSong, isTrue);

      await finish(player, deck);
      expect(player.mediaItem.value!.id, 'three');
      expect(player.playbackState.value.playing, isFalse);
      expect(player.sleepAtEndOfSong, isFalse);
    });

    test('replaces the minute timer and is cancelled like it', () async {
      final (player, deck) = await start();
      player.setSleepTimer(const Duration(minutes: 15));
      player.setSleepTimerEndOfSong();
      expect(player.sleepTimerEndsAt, isNull);
      expect(player.sleepAtEndOfSong, isTrue);
      player.setSleepTimer(const Duration(minutes: 15));
      expect(player.sleepAtEndOfSong, isFalse);
      expect(player.sleepTimerEndsAt, isNotNull);

      player.setSleepTimerEndOfSong();
      player.cancelSleepTimer();
      expect(player.sleepAtEndOfSong, isFalse);
      expect(player.sleepTimerEndsAt, isNull);
      // Cancelled: the queue plays on.
      await finish(player, deck);
      expect(player.mediaItem.value!.id, 'two');
      expect(player.playbackState.value.playing, isTrue);
    });
  });

  for (final failure in [false, true]) {
    test(
      'exclusive gapless handles cancellation and queue failure ($failure)',
      () async {
        final deck = _QueuedDeck()..failQueue = failure;
        final runtime = _runtime(
          settings: const AppSettings(
            pauseOnMute: false,
            exclusiveOutput: true,
          ),
          createDeck: (_) => deck,
        );
        playbackExclusiveOutput.value = true;
        addTearDown(() => playbackExclusiveOutput.value = false);
        final player = await runtime.initialize();
        await player.setQueueAndPlay([
          _track,
          const PlayableMedia(
            id: 'two',
            source: '/two.flac',
            title: 'Two',
            artist: 'Artist',
            duration: Duration(seconds: 60),
          ),
        ]);
        deck.positionEvents.add(const Duration(seconds: 45));
        for (var i = 0; i < 30 && deck.queued == 0; i++) {
          await _settle();
        }
        expect(deck.queued, 1);
        if (failure) {
          await _settle();
          deck.state = PlaybackDeckState.completed;
          deck.completions.add(null);
          for (var i = 0; i < 30 && player.mediaItem.value!.id != 'two'; i++) {
            await _settle();
          }
          expect(player.mediaItem.value!.id, 'two');
          expect(deck.sources, ['/one.flac', '/two.flac']);
        } else {
          final stale = deck.onStart!;
          await player.stop();
          stale();
          await _settle();
          expect(player.mediaItem.value, isNull);
          expect(deck.nextSource, isNull);
          expect(deck.state, PlaybackDeckState.stopped);
        }
      },
    );
  }

  test(
    'macOS AirPlay changes player only when a gapless track starts',
    () async {
      final decks = <_DarwinDeck>[];
      final runtime = _runtime(
        isMacOS: true,
        settings: const AppSettings(gaplessPlayback: true, autoMix: false),
        createDeck: (id) {
          final deck = _DarwinDeck(id);
          decks.add(deck);
          return deck;
        },
      );
      final player = await runtime.initialize();
      await player.setQueueAndPlay([
        _track,
        const PlayableMedia(
          id: 'two',
          source: '/two.flac',
          title: 'Two',
          artist: 'Artist',
        ),
      ]);
      final first = decks.single;
      first.positions.add(const Duration(seconds: 45));
      for (var i = 0; i < 30 && decks.length < 2; i++) {
        await _settle();
      }
      expect(decks, hasLength(2));
      await _settle();
      expect(decks.last.sources, ['/two.flac']);
      expect(runtime.airPlayPlayerId.value, first.playerId);
      first.complete();
      for (var i = 0; i < 30 && player.mediaItem.value?.id != 'two'; i++) {
        await _settle();
      }
      expect(player.mediaItem.value?.id, 'two');
      expect(runtime.airPlayPlayerId.value, decks.last.playerId);
      expect(runtime.airPlayPlayerId.value, isNot(first.playerId));
    },
  );

  test(
    'macOS AirPlay follows the actual deck across exclusive output changes',
    () async {
      var available = false;
      late ExclusiveOutputDeck output;
      final runtime = _runtime(
        isMacOS: true,
        createDeck: (id) => output = ExclusiveOutputDeck(
          shared: _DarwinDeck(id),
          createExclusive: _Deck.new,
          exclusiveAvailable: () => available,
        ),
      );
      final previous = playbackExclusiveOutput.value;
      final previousStatus = playbackExclusiveStatus.value;
      addTearDown(() {
        playbackExclusiveOutput.value = previous;
        playbackExclusiveStatus.value = previousStatus;
      });
      await runtime.initialize();
      expect(runtime.airPlayPlayerId.value, 'music-player');
      playbackExclusiveOutput.value = true;
      await output.configureOutput();
      expect(runtime.airPlayPlayerId.value, 'music-player');
      available = true;
      await output.configureOutput();
      expect(runtime.airPlayPlayerId.value, isNull);
      playbackExclusiveOutput.value = false;
      await output.configureOutput();
      expect(runtime.airPlayPlayerId.value, 'music-player');
      await runtime.dispose();
      expect(runtime.airPlayPlayerId.value, isNull);
    },
  );

  test(
    'Cast handoff keeps position, controls and queue, and disconnect returns paused',
    () async {
      const channel = MethodChannel('runtime-cast-test');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'state' ? {'connected': false} : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final events = StreamController<Object?>.broadcast(sync: true);
      final output = CastOutput(channel: channel, events: events.stream);
      final local = <_Deck>[];
      final tv = <_CastDeck>[];
      final runtime = _runtime(
        isMacOS: true,
        createDeck: (id) {
          final deck = _DarwinDeck(id);
          local.add(deck);
          return deck;
        },
        createCastDeck: (_, _) {
          final deck = _CastDeck();
          tv.add(deck);
          return deck;
        },
      );
      final handler = MusicPlayerHandler(runtime: runtime, castOutput: output);
      expect(runtime.airPlayPlayerId.value, 'music-player');
      await output.initialize();
      await handler.setQueueAndPlay([
        _track,
        const PlayableMedia(
          id: 'two',
          source: '/two.flac',
          title: 'Two',
          artist: 'Artist',
        ),
      ]);
      await handler.seek(const Duration(seconds: 12));
      addTearDown(() {
        playbackSpeed.value = 1;
        playbackTempoSupport.value = PlaybackTempoSupport.full;
      });
      playbackSpeed.value = 1.5;
      expect(handler.playbackState.value.speed, 1.5);
      events.add({
        'connected': true,
        'deviceId': 'tv',
        'host': '192.0.2.10',
        'volume': 0.4,
      });
      await handler.play();
      // The receiver plays at normal speed, whatever the setting.
      expect(runtime.airPlayPlayerId.value, isNull);
      expect(handler.playbackState.value.speed, 1);
      expect(playbackTempoSupport.value, PlaybackTempoSupport.none);
      expect(local.single.disposals, 1);
      expect(tv.single.sources, [_track.source]);
      expect(tv.single.position.inSeconds, 12);
      expect(handler.playbackState.value.playing, isTrue);
      await handler.pause();
      expect(tv.single.state, PlaybackDeckState.paused);
      tv.single.remotePlay();
      expect(handler.playbackState.value.playing, isTrue);
      tv.single.complete();
      for (var i = 0; i < 20; i++) {
        await _settle();
      }
      expect(tv.single.sources.last, '/two.flac');
      expect(handler.queue.value, hasLength(2));
      events.add({'connected': false});
      for (var i = 0; i < 20; i++) {
        await _settle();
      }
      expect(local, hasLength(2));
      expect(runtime.airPlayPlayerId.value, 'music-player');
      expect(local.last.sources.last, '/two.flac');
      expect(local.last.state, isNot(PlaybackDeckState.playing));
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.speed, 1.5);
      expect(playbackTempoSupport.value, PlaybackTempoSupport.full);
      await runtime.dispose();
      output.dispose();
      await events.close();
    },
  );

  test('a paused song stays paused when moved to the TV', () async {
    const channel = MethodChannel('paused-cast-test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'state' ? {'connected': false} : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final events = StreamController<Object?>.broadcast(sync: true);
    final output = CastOutput(channel: channel, events: events.stream);
    final tv = _Deck();
    final runtime = _runtime(createCastDeck: (_, _) => tv);
    final handler = MusicPlayerHandler(runtime: runtime, castOutput: output);
    await output.initialize();
    await handler.setQueueAndPlay([_track]);
    await handler.pause();
    events.add({'connected': true, 'deviceId': 'tv', 'host': '192.0.2.10'});
    for (var i = 0; i < 20; i++) {
      await _settle();
    }
    expect(tv.sources, [_track.source]);
    expect(tv.state, isNot(PlaybackDeckState.playing));
    expect(handler.playbackState.value.playing, isFalse);
    await runtime.dispose();
    output.dispose();
    await events.close();
  });

  group('songs a cast device refuses', () {
    late Directory directory;
    late List<PlayableMedia> songs;
    late StreamController<Object?> events;
    late CastOutput output;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('cast-refused-');
      songs = [
        for (final name in ['a', 'b', 'c'])
          PlayableMedia(
            id: name,
            source: (await File(
              p.join(directory.path, '$name.flac'),
            ).writeAsBytes([1, 2, 3])).path,
            title: name,
            artist: 'Artist',
          ),
      ];
      const channel = MethodChannel('refused-cast-test');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'state' ? {'connected': false} : null,
      );
      events = StreamController<Object?>.broadcast(sync: true);
      output = CastOutput(channel: channel, events: events.stream);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        output.dispose();
        await events.close();
        await directory.delete(recursive: true);
      });
      await output.initialize();
    });

    Future<void> settle() async {
      for (var i = 0; i < 30; i++) {
        await _settle();
      }
    }

    test('a refused load plays the next song instead', () async {
      final tv = _RefusingCastDeck({songs[0].source});
      final runtime = _runtime(createCastDeck: (_, _) => tv);
      final handler = MusicPlayerHandler(runtime: runtime, castOutput: output);
      final notices = <UnplayableSong>[];
      final subscription = runtime.unplayableSongs.listen(notices.add);
      await handler.setQueueAndPlay(songs);
      events.add({'connected': true, 'deviceId': 'tv', 'host': '192.0.2.10'});
      await settle();
      expect(tv.sources, [songs[0].source, songs[1].source]);
      expect(notices, [(format: 'FLAC', skipped: true)]);
      expect(handler.playbackState.value.queueIndex, 1);
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
      await subscription.cancel();
      await runtime.dispose();
    });

    test('a song the receiver fails at play gives way to the next', () async {
      final tv = _RefusingCastDeck({});
      final runtime = _runtime(createCastDeck: (_, _) => tv);
      final handler = MusicPlayerHandler(runtime: runtime, castOutput: output);
      await handler.setQueueAndPlay(songs);
      events.add({'connected': true, 'deviceId': 'tv', 'host': '192.0.2.10'});
      await settle();
      tv.remotePlay();
      tv.fail();
      await settle();
      expect(tv.sources.last, songs[1].source);
      expect(handler.playbackState.value.queueIndex, 1);
      expect(handler.playbackState.value.playing, isTrue);
      // Every song failing at play stops after one pass, not forever.
      await handler.setRepeatMode(AudioServiceRepeatMode.all);
      for (var i = 0; i < 6; i++) {
        tv.remotePlay();
        tv.fail();
        await settle();
      }
      expect(tv.sources, hasLength(3));
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.error,
      );
      await runtime.dispose();
    });

    test('the last refused song stops with an error, never idle, so the '
        'session keeps its foreground service', () async {
      final tv = _RefusingCastDeck({songs[2].source});
      final runtime = _runtime(createCastDeck: (_, _) => tv);
      final handler = MusicPlayerHandler(runtime: runtime, castOutput: output);
      final states = <AudioProcessingState>[];
      final subscription = handler.playbackState.listen(
        (state) => states.add(state.processingState),
      );
      await handler.setQueueAndPlay(songs, initialIndex: 2);
      states.clear();
      events.add({'connected': true, 'deviceId': 'tv', 'host': '192.0.2.10'});
      await settle();
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.error,
      );
      expect(handler.playbackState.value.playing, isFalse);
      expect(states, isNot(contains(AudioProcessingState.idle)));
      await subscription.cancel();
      await runtime.dispose();
    });
  });

  test('Android volume buttons and slider use the active DAC range', () async {
    const channel = MethodChannel('com.zarz.mornye/usb_pcm');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final levels = <double>[];
    final reply = Completer<void>();
    const dac = {'available': true, 'minDb': -80.0, 'maxDb': 0.0, 'token': 72};
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'volume');
      final args = call.arguments as Map;
      expect(args['token'], dac['token']);
      final db = args['db'] as double;
      levels.add(db);
      await reply.future;
      // The hardware supports 4 dB steps and rounds down.
      return {...dac, 'currentDb': (db / 4).floor() * 4.0};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(() => usbHardwareVolume.value = null);
    final handler = await _runtime(isAndroid: true).initialize();
    expect(handler.androidPlaybackInfo.value, isA<LocalAndroidPlaybackInfo>());
    usbHardwareVolume.value = UsbVolumeState({...dac, 'currentDb': -40.0});
    RemoteAndroidPlaybackInfo info() =>
        handler.androidPlaybackInfo.value as RemoteAndroidPlaybackInfo;
    expect(info().volumeControlType, AndroidVolumeControlType.absolute);
    expect(info().volume, 50);
    expect(info().maxVolume, 100);
    final keys = [
      for (final direction in [
        AndroidVolumeDirection.raise,
        AndroidVolumeDirection.raise,
        AndroidVolumeDirection.lower,
        AndroidVolumeDirection.same,
      ])
        handler.androidAdjustRemoteVolume(direction),
    ];
    reply.complete();
    await Future.wait(keys);
    expect(levels, [-38, -36, -38]);
    expect(info().volume, 50);
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
    expect(info().volume, 55);
    await handler.androidSetRemoteVolume(120);
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
    await handler.androidSetRemoteVolume(-1);
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.lower);
    expect(levels, [-38, -36, -38, -36, 0, -80]);
    expect(info().volume, 0);

    usbHardwareVolume.value = UsbVolumeState({'available': false, 'token': 73});
    expect(info().volumeControlType, AndroidVolumeControlType.fixed);
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
    await handler.androidSetRemoteVolume(80);
    usbHardwareVolume.value = null;
    expect(handler.androidPlaybackInfo.value, isA<LocalAndroidPlaybackInfo>());
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.lower);
    expect(levels, hasLength(6));
    usbHardwareVolume.value = UsbVolumeState({
      ...dac,
      'stepDb': 4,
      'currentDb': -40.0,
    });
    expect(info().maxVolume, 20);
    expect(info().volume, 10);
    await handler.androidSetRemoteVolume(11);
    expect(levels.last, -36.0);
  });

  test(
    'Android volume buttons use half-dB software steps on Direct USB',
    () async {
      const channel = MethodChannel('com.zarz.mornye/usb_pcm');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const dac = {
        'token': 82,
        'deviceId': 42,
        'available': true,
        'software': true,
        'minDb': -96.0,
        'maxDb': 0.0,
        'stepDb': 0.5,
      };
      final levels = <double>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'volume');
        final args = call.arguments as Map;
        expect(args['token'], dac['token']);
        expect(args['software'], isTrue);
        levels.add(args['db'] as double);
        return {...dac, 'currentDb': levels.last};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => usbHardwareVolume.value = null);
      final handler = await _runtime(isAndroid: true).initialize();
      usbHardwareVolume.value = UsbVolumeState({...dac, 'currentDb': -48.0});
      RemoteAndroidPlaybackInfo info() =>
          handler.androidPlaybackInfo.value as RemoteAndroidPlaybackInfo;
      expect(info().maxVolume, 192);
      expect(info().volume, 96);
      await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
      expect(info().volume, 97);
      await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.lower);
      await handler.androidSetRemoteVolume(193);
      await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
      await handler.androidSetRemoteVolume(0);
      await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.lower);
      expect(levels, [-47.5, -48, 0, -96]);
      expect(info().volume, 0);
      expect(usbHardwareVolume.value?.dbLabel(levels.last), '−∞ dB');
    },
  );

  test('a receiver without a volume level gets no remote volume', () async {
    const channel = MethodChannel('volume-cast-test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'state' ? {'connected': false} : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final events = StreamController<Object?>.broadcast(sync: true);
    final output = CastOutput(channel: channel, events: events.stream);
    final runtime = _runtime(
      isAndroid: true,
      createCastDeck: (_, _) => _Deck(),
    );
    final handler = MusicPlayerHandler(runtime: runtime, castOutput: output);
    await output.initialize();
    await handler.setQueueAndPlay([_track]);
    await handler.pause();
    addTearDown(() => usbHardwareVolume.value = null);
    usbHardwareVolume.value = UsbVolumeState({
      'available': true,
      'minDb': -80,
      'maxDb': 0,
      'currentDb': -60,
      'token': 84,
    });
    expect(
      (handler.androidPlaybackInfo.value as RemoteAndroidPlaybackInfo).volume,
      25,
    );
    events.add({
      'connected': true,
      'deviceId': 'dlna:uuid-1',
      'host': '192.0.2.40',
      'kind': 'dlna',
    });
    for (var i = 0; i < 20; i++) {
      await _settle();
    }
    expect(
      handler.androidPlaybackInfo.value,
      isNot(isA<RemoteAndroidPlaybackInfo>()),
    );
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
    expect(calls, isNot(contains('volume')));

    events.add({
      'connected': true,
      'deviceId': 'dlna:uuid-1',
      'host': '192.0.2.40',
      'kind': 'dlna',
      'volume': 0.3,
    });
    final info = handler.androidPlaybackInfo.value;
    expect(info, isA<RemoteAndroidPlaybackInfo>());
    expect((info as RemoteAndroidPlaybackInfo).volume, 30);
    await handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
    expect(calls, contains('volume'));
    events.add({'connected': false});
    await handler.androidPlaybackInfo.firstWhere(
      (info) => info is RemoteAndroidPlaybackInfo && info.volume == 25,
    );
    await runtime.dispose();
    output.dispose();
    await events.close();
  });

  test(
    'playback instances survive pause and seek but change for repeated songs',
    () async {
      final handler = await _runtime().initialize();
      await handler.setQueueAndPlay([_track, _track]);
      final first = handler.mediaItem.value!.extras!['playbackInstance'];
      await handler.pause();
      await handler.play();
      await handler.seek(Duration.zero);
      expect(handler.mediaItem.value!.extras!['playbackInstance'], first);
      await handler.skipToQueueItem(1);
      expect(handler.mediaItem.value!.id, _track.id);
      expect(
        handler.mediaItem.value!.extras!['playbackInstance'],
        isNot(first),
      );
    },
  );

  test(
    'Android updates every queued copy before playing a moved download',
    () async {
      final decks = <_Deck>[];
      final store = _ResumeSessionStore();
      final runtime = _runtime(
        isAndroid: true,
        decks: decks,
        sessionDatabase: store,
        recoverMovedDownload: (source, id, settings) async =>
            source == _track.source ? '/new-folder/song.flac' : null,
      );
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track, _track]);
      expect(decks.single.sources, ['/new-folder/song.flac']);
      expect(
        handler.mediaItem.value?.extras?['source'],
        '/new-folder/song.flac',
      );
      expect(handler.queue.value.map((item) => item.extras?['source']), [
        '/new-folder/song.flac',
        '/new-folder/song.flac',
      ]);
      await handler.skipToQueueItem(1);
      expect(decks.single.sources.last, '/new-folder/song.flac');
      expect(handler.playbackState.value.errorMessage, isNull);
      await handler.pause();
      await _settle();
      expect(
        (store.active!['media'] as List).map((item) => (item as Map)['source']),
        ['/new-folder/song.flac', '/new-folder/song.flac'],
      );
    },
  );

  test(
    'SAF ReplayGain uses the document when the playback handle cannot read tags',
    () async {
      const source = 'content://music/document/42';
      final decks = <_Deck>[];
      final reads = <String>[];
      var opens = 0;
      const settings = AppSettings(playbackNormalization: true);
      final runtime = _runtime(
        isAndroid: true,
        settings: settings,
        decks: decks,
        openPlaybackLease: (_) async {
          opens++;
          return const ContentUriPlaybackLease(
            path: '/proc/self/fd/7',
            token: 'lease',
            displayName: 'Song.flac',
          );
        },
        readMetadata: (path, {displayName}) async {
          reads.add(path);
          if (path != source) return {'error': 'descriptor read failed'};
          return {
            'replaygain_track_gain': '-6 dB',
            'replaygain_album_gain': '-12 dB',
          };
        },
      );
      final player = await runtime.initialize();
      await player.setQueueAndPlay([
        PlayableMedia.fromJson({..._track.toJson(), 'source': source})!,
      ]);
      expect(decks.single.volumes.last, closeTo(0.501, 0.001));
      runtime.configure(settings.copyWith(playbackNormalizationMode: 'album'));
      await _settle();
      expect(decks.single.volumes.last, closeTo(0.251, 0.001));
      runtime.configure(settings.copyWith(playbackNormalization: false));
      await _settle();
      expect(decks.single.volumes.last, 1);
      expect(opens, 1);
      expect(decks.single.sources, ['/proc/self/fd/7']);
      expect(reads.where((path) => path == source), hasLength(1));
    },
  );

  test(
    'batch ReplayGain edits leave the active SAF volume update intact',
    () async {
      const source = 'content://music/document/42';
      final decks = <_Deck>[];
      final tags = Completer<Map<String, dynamic>>();
      final runtime = _runtime(
        isAndroid: true,
        settings: const AppSettings(playbackNormalization: true),
        decks: decks,
        openPlaybackLease: (_) async => const ContentUriPlaybackLease(
          path: '/proc/self/fd/7',
          token: 'lease',
          displayName: 'Song.flac',
        ),
        readMetadata: (path, {displayName}) async {
          if (path == source) return tags.future;
          return {'format': 'flac', 'replaygain_track_gain': ''};
        },
      );
      final player = await runtime.initialize();
      await player.setQueueAndPlay([
        PlayableMedia.fromJson({..._track.toJson(), 'source': source})!,
      ]);
      expect(decks.single.volumes.last, 1);
      await player.onReplayGainChanged(source);
      await _settle();
      await player.onReplayGainChanged('content://music/document/43');
      tags.complete({'replaygain_track_gain': '-6 dB'});
      await _settle();
      expect(decks.single.volumes.last, closeTo(0.501, 0.001));
      expect(decks.single.sources, ['/proc/self/fd/7']);
      runtime.configure(runtime.settings.copyWith(usbBitPerfect: true));
      await _settle();
      expect(decks.single.volumes.last, 1);
      // Without the DAC songs play the ordinary way, at one loudness.
      addTearDown(() => usbOutput.value = null);
      usbOutput.value = const UsbOutput(connected: false);
      await _settle();
      expect(decks.single.volumes.last, closeTo(0.501, 0.001));
      // The song that plays as it comes back does not jump in level.
      usbOutput.value = const UsbOutput(connected: true);
      await _settle();
      expect(decks.single.volumes.last, closeTo(0.501, 0.001));
      runtime.configure(runtime.settings.copyWith(usbBitPerfect: false));
      await _settle();
      expect(decks.single.volumes.last, closeTo(0.501, 0.001));
      runtime.configure(
        runtime.settings.copyWith(playbackNormalization: false),
      );
      await player.onReplayGainChanged(source);
      await _settle();
      expect(decks.single.volumes.last, 1);
    },
  );

  group('automatic pre-amp', () {
    const on = AppSettings(
      playbackNormalization: true,
      playbackNormalizationAutomatic: true,
    );
    LibraryGains library(double highest, {double album = 3}) => (
      track: LibraryGain(songs: 9, highest: highest, typical: -8),
      album: LibraryGain(songs: 9, highest: album, typical: -9),
    );
    PlayableMedia song(String id, {String? source, MediaKind? kind}) =>
        PlayableMedia(
          id: id,
          source: source ?? '/$id.flac',
          title: id,
          artist: 'Artist',
          kind: kind ?? MediaKind.song,
        );
    // The song named "plain" has no gain tags, every other one -6 dB.
    Future<Map<String, dynamic>> read(
      String path, {
      String? displayName,
    }) async => {
      'format': 'flac',
      'replaygain_track_gain': path.contains('plain') ? '' : '-6 dB',
    };
    Matcher level(double db) => closeTo(volumeOfGain(db), 1e-6);

    test('turns every song down, tagged or not', () async {
      final decks = <_Deck>[];
      final preamp = AutomaticPreamp();
      await preamp.save(library(6));
      final runtime = _runtime(
        settings: on.copyWith(playbackNormalizationBoost: true),
        decks: decks,
        readMetadata: read,
        resolveNetworkSource: (_) async => 'http://127.0.0.1:1/stream/1',
        automaticPreamp: preamp,
      );
      final player = await runtime.initialize();
      Future<double> play(PlayableMedia media) async {
        await player.setQueueAndPlay([media]);
        return decks.first.volumes.last;
      }

      expect(await play(song('one')), level(-12));
      expect(await play(song('plain')), level(-14));
      expect(
        await play(song('nas', source: 'network://nas/one.flac')),
        level(-14),
      );
      // Speech is quieter than most songs.
      expect(await play(song('plain', kind: MediaKind.episode)), level(-6));
      runtime.configure(on.copyWith(playbackNormalizationMode: 'album'));
      expect(await play(song('one')), level(-9));
    });

    test('keeps the level of the song that plays', () async {
      final decks = <_Deck>[];
      final preamp = AutomaticPreamp();
      await preamp.save(library(6));
      final player = await _runtime(
        settings: on,
        decks: decks,
        readMetadata: read,
        automaticPreamp: preamp,
      ).initialize();
      await player.setQueueAndPlay([song('one'), song('two')]);
      expect(decks.first.volumes.last, level(-12));

      await preamp.save(library(10));
      player.reapplyNormalization();
      await _settle();
      expect(decks.first.volumes.last, level(-12));
      await player.skipToNext();
      expect(decks.first.volumes.last, level(-16));
    });

    test('reaches the playing song once the Library was read', () async {
      final decks = <_Deck>[];
      final preamp = AutomaticPreamp();
      final runtime = _runtime(
        settings: on.copyWith(
          playbackNormalizationAutomatic: false,
          playbackNormalizationPreamp: -2,
        ),
        decks: decks,
        readMetadata: read,
        automaticPreamp: preamp,
      );
      final player = await runtime.initialize();
      await player.setQueueAndPlay([song('one')]);
      expect(decks.first.volumes.last, level(-8));

      runtime.configure(
        runtime.settings.copyWith(playbackNormalizationAutomatic: true),
      );
      await _settle();
      preamp.showReading(0, 9);
      expect(decks.first.volumes.last, level(-8));
      await preamp.save(library(6));
      await _settle();
      expect(decks.first.volumes.last, level(-12));

      runtime.configure(
        runtime.settings.copyWith(playbackNormalizationAutomatic: false),
      );
      await _settle();
      expect(decks.first.volumes.last, level(-8));
    });
  });

  test(
    'an Android document that opens is not looked for as a moved download',
    () async {
      final decks = <_Deck>[];
      final recoveries = <String>[];
      final opened = <String>[];
      const song = 'content://tree/a/document/song';
      final handler = await _runtime(
        isAndroid: true,
        decks: decks,
        recoverMovedDownload: (source, id, settings) async {
          recoveries.add(source);
          return null;
        },
        openPlaybackLease: (uri) async {
          opened.add(uri);
          return const ContentUriPlaybackLease(
            path: '/proc/self/fd/7',
            token: 'lease',
          );
        },
      ).initialize();
      await handler.setQueueAndPlay([
        PlayableMedia.fromJson({..._track.toJson(), 'source': song})!,
      ]);
      expect(opened, [song]);
      expect(recoveries, isEmpty);
      expect(decks.single.sources, ['/proc/self/fd/7']);
      expect(handler.playbackState.value.errorMessage, isNull);
    },
  );

  test(
    'an Android document that cannot be opened plays from where it moved',
    () async {
      final decks = <_Deck>[];
      final recoveries = <String>[];
      final opened = <String>[];
      const song = 'content://tree/a/document/old';
      const moved = 'content://tree/a/document/new';
      final handler = await _runtime(
        isAndroid: true,
        decks: decks,
        recoverMovedDownload: (source, id, settings) async {
          recoveries.add(source);
          return source == song ? moved : null;
        },
        openPlaybackLease: (uri) async {
          opened.add(uri);
          if (uri != moved) throw StateError('missing');
          return const ContentUriPlaybackLease(
            path: '/proc/self/fd/8',
            token: 'lease',
          );
        },
      ).initialize();
      await handler.setQueueAndPlay([
        PlayableMedia.fromJson({..._track.toJson(), 'source': song})!,
      ]);
      expect(recoveries, [song]);
      expect(opened, [song, moved]);
      expect(decks.single.sources, ['/proc/self/fd/8']);
      expect(handler.mediaItem.value?.extras?['source'], moved);
      expect(handler.playbackState.value.errorMessage, isNull);
    },
  );

  test(
    'saved lyrics leave direct SAF playback and its gapless repeat intact',
    () async {
      SharedPreferences.setMockInitialValues({});
      const source = 'content://music/document/playing.flac';
      const lyrics = '[00:01.00]Found online';
      final edits = <String>[];
      final deck = _QueuedDeck();
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'editFileMetadata') {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final tags =
              jsonDecode(args['metadata_json'] as String)
                  as Map<String, dynamic>;
          expect(tags['lyrics'], lyrics);
          edits.add(args['file_path'] as String);
          return {'success': true, 'method': 'native'};
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final player = await _runtime(
        isAndroid: true,
        settings: const AppSettings(gaplessPlayback: true, autoMix: false),
        createDeck: (_) => deck,
        openPlaybackLease: (_) async => const ContentUriPlaybackLease(
          path: '/proc/self/fd/7',
          token: 'lease',
        ),
      ).initialize();
      final song = PlayableMedia.fromJson({
        ..._track.toJson(),
        'id': 'document',
        'source': source,
      })!;
      await player.setQueueAndPlay([song, song, _track]);
      final metadata = PlayerMetadataController(
        parseLyrics: (raw) async => LyricsParser.parse(raw),
      );
      addTearDown(metadata.dispose);
      await metadata.load(player.mediaItem.value);
      await metadata.saveEditedLyrics(
        lyrics,
        edit: metadata.beginLyricsEdit()!,
      );
      expect(metadata.rawLyrics, lyrics);
      expect(player.playbackState.value.queueIndex, 0);
      expect(deck.state, PlaybackDeckState.playing);
      expect(edits, isEmpty);
      await metadata.load(null);
      await metadata.load(player.mediaItem.value);
      await _settle();
      expect(metadata.rawLyrics, lyrics);
      await player.pause();
      await player.play();
      expect(edits, isEmpty);

      deck.positionEvents.add(const Duration(seconds: 45));
      for (var i = 0; i < 30 && deck.nextSource == null; i++) {
        await _settle();
      }
      expect(deck.nextSource, '/proc/self/fd/7');
      deck.advance();
      await _settle();
      expect(player.playbackState.value.queueIndex, 1);
      expect(edits, isEmpty);
      await player.skipToQueueItem(2);
      await _settle();
      expect(player.playbackState.value.queueIndex, 2);
      expect(edits, [source]);
    },
  );

  test(
    'a late moved-file lookup cannot replace the newly selected song',
    () async {
      final pending = Completer<String?>();
      final decks = <_Deck>[];
      final handler = await _runtime(
        isAndroid: true,
        decks: decks,
        recoverMovedDownload: (source, id, settings) async =>
            source == _track.source ? pending.future : null,
      ).initialize();
      final first = handler.setQueueAndPlay([_track]);
      await _settle();
      final second = handler.setQueueAndPlay([
        PlayableMedia.fromJson({
          ..._track.toJson(),
          'id': 'next',
          'source': '/next.flac',
        })!,
      ]);
      pending.complete('/new-folder/song.flac');
      await Future.wait([first, second]);
      expect(handler.mediaItem.value?.id, 'next');
      expect(decks.single.sources, ['/next.flac']);
    },
  );

  test(
    'changed tags update queued copies without restarting playback',
    () async {
      final events = SourceMetadataEvents();
      final decks = <_Deck>[];
      var title = 'Old title';
      final runtime = _runtime(
        decks: decks,
        sourceMetadataEvents: events,
        readMetadata: (_, {displayName}) async => {
          'title': title,
          'artist': 'Edited artist',
          'album': 'Edited album',
        },
      );
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track, _track]);
      await handler.seek(const Duration(seconds: 34));
      await handler.pause();
      final sources = List.of(decks.first.sources);
      final position = decks.first.position;
      title = 'Edited title';
      await events.publish(_track.source);
      expect(handler.mediaItem.value!.title, title);
      expect(handler.queue.value.map((item) => item.title), [title, title]);
      expect(handler.mediaItem.value!.artist, 'Edited artist');
      expect(decks.first.sources, sources);
      expect(decks.first.position, position);
      expect(handler.playbackState.value.playing, isFalse);
      expect(RuntimeLinkPlayerPort(runtime).snapshot().current!.title, title);
      await runtime.dispose();
      await events.publish(_track.source);
    },
  );

  test(
    'relocated sources update every queue occurrence without restarting',
    () async {
      final decks = <_Deck>[];
      final store = _ResumeSessionStore();
      final handler = await _runtime(
        decks: decks,
        sessionDatabase: store,
      ).initialize();
      await handler.setQueueAndPlay([_track, _track]);
      await handler.seek(const Duration(seconds: 34));
      final sources = List.of(decks.first.sources);
      await handler.onSourceRelocated(_track.source, '/organized/song.flac');
      expect(handler.queue.value.map((item) => item.extras?['source']), [
        '/organized/song.flac',
        '/organized/song.flac',
      ]);
      expect(
        handler.mediaItem.value?.extras?['source'],
        '/organized/song.flac',
      );
      expect(decks.first.sources, sources);
      expect(decks.first.position, const Duration(seconds: 34));
      expect(jsonEncode(store.active), contains('/organized/song.flac'));
      expect(jsonEncode(store.active), isNot(contains(_track.source)));
    },
  );

  test(
    'an older metadata read cannot overwrite a newer successful edit',
    () async {
      final old = Completer<Map<String, dynamic>>();
      var reads = 0;
      final handler = await _runtime(
        settings: const AppSettings(
          playbackNormalization: false,
          pauseOnMute: false,
        ),
        readMetadata: (_, {displayName}) {
          reads++;
          return reads == 1
              ? old.future
              : Future.value({'title': 'Newest title'});
        },
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      await handler.onSourceMetadataChanged('/unrelated.flac');
      expect(reads, 0);
      final pending = handler.onSourceMetadataChanged(_track.source);
      await handler.onSourceMetadataChanged(_track.source);
      expect(handler.mediaItem.value!.title, 'Newest title');
      old.complete({'title': 'Stale title'});
      await pending;
      expect(handler.mediaItem.value!.title, 'Newest title');
      expect(handler.queue.value.single.title, 'Newest title');
    },
  );

  test('the local player publishes Android stream volume handling', () async {
    final handler = await _runtime().initialize();
    expect(handler.androidPlaybackInfo.value, isA<LocalAndroidPlaybackInfo>());
  });

  test(
    'Link adopts repeat before either player has been initialized',
    () async {
      final desktop = _runtime();
      await RuntimeLinkPlayerPort(desktop).setRepeat(LinkRepeatMode.one);
      expect(
        desktop.handler!.playbackState.value.repeatMode,
        AudioServiceRepeatMode.one,
      );
      final phone = _runtime();
      await LinkMusicPhonePlayer(
        runtime: phone,
        controller: MusicPlayerController(runtime: phone),
        writeVolume: (_) async {},
      ).setRepeat(LinkRepeatMode.all);
      expect(
        phone.handler!.playbackState.value.repeatMode,
        AudioServiceRepeatMode.all,
      );
    },
  );

  test('Shuffle turns on before the player has been initialized', () async {
    final runtime = _runtime();
    await MusicPlayerController(runtime: runtime).setShuffle(true);
    expect(
      runtime.handler!.playbackState.value.shuffleMode,
      AudioServiceShuffleMode.all,
    );
  });

  for (final desktop in [false, true]) {
    test('Link handoff starts at its position on desktop=$desktop', () async {
      final deck = _HandoffDeck();
      final runtime = _runtime(createDeck: (_) => deck);
      final handler = await runtime.initialize();
      const target = Duration(seconds: 42);
      final positions = <Duration>[];
      final subscription = handler.playbackState.listen((state) {
        if (handler.mediaItem.value?.id == _track.id) {
          positions.add(state.updatePosition);
        }
      });
      addTearDown(subscription.cancel);
      final playing = desktop
          ? RuntimeLinkPlayerPort(
              runtime,
            ).playQueue([_track], index: 0, position: target, playing: true)
          : LinkMusicPhonePlayer(
              runtime: runtime,
              controller: MusicPlayerController(runtime: runtime),
              writeVolume: (_) async {},
            ).playQueue([_track], index: 0, position: target, playing: true);
      try {
        await deck.preparing.future;
        deck.positionEvents.add(Duration.zero);
        await _settle();
        expect(handler.playbackState.value.updatePosition, target);
        expect(positions, isNotEmpty);
        expect(positions, everyElement(target));
      } finally {
        deck.prepared.complete();
        await playing;
      }
      expect(deck.resumedPositions, [target]);
      expect(positions, everyElement(target));
    });
  }

  test(
    'a handed-off shuffled queue keeps its order and current song',
    () async {
      final handler = await _runtime().initialize();
      final media = [
        for (var i = 0; i < 12; i++)
          PlayableMedia(
            id: '$i',
            source: '/$i.flac',
            title: 'Song $i',
            artist: 'Artist',
          ),
      ];
      await handler.setQueueAndPlay(media, initialIndex: 4, shuffle: true);
      expect(
        handler.queue.value.map((item) => item.id),
        media.map((item) => item.id),
      );
      expect(handler.mediaItem.value?.id, '4');
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      await handler.setQueueAndPlay(media, initialIndex: 2, shuffle: false);
      expect(
        handler.queue.value.map((item) => item.id),
        media.map((item) => item.id),
      );
      expect(handler.mediaItem.value?.id, '2');
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.none,
      );
    },
  );

  test('dismissing a paused player ends the saved session and permits new '
      'playback', () async {
    final store = _SessionStore();
    final decks = <_Deck>[];
    final runtime = _runtime(sessionDatabase: store, decks: decks);
    final controller = MusicPlayerController(runtime: runtime);
    final handler = await runtime.initialize();
    await controller.playSingle(_track);
    await handler.pause();

    await controller.dismiss();

    expect(decks.single.state, PlaybackDeckState.stopped);
    expect(handler.mediaItem.value, isNull);
    expect(handler.playbackState.value.playing, isFalse);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
    expect(store.clears, 1);
    expect(handler.queue.value.map((item) => item.id), ['one']);

    await controller.playSingle(_track);
    expect(handler.mediaItem.value?.id, 'one');
    expect(handler.playbackState.value.playing, isTrue);
  });

  test(
    'Home resumes a dismissed queue at its position after a fresh runtime',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'resume-runtime-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final tracks = [
        for (var i = 0; i < 3; i++)
          PlayableMedia(
            id: '$i',
            source: (await File(
              '${directory.path}/$i.flac',
            ).writeAsString('audio')).path,
            title: 'Track $i',
            artist: 'Artist',
            artUri: 'https://example.com/cover.jpg',
            duration: const Duration(minutes: 3),
          ),
      ];
      final store = _ResumeSessionStore();
      final decks = <_Deck>[];
      final runtime = _runtime(sessionDatabase: store, decks: decks);
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay(tracks, initialIndex: 1, shuffle: true);
      await handler.setRepeatMode(AudioServiceRepeatMode.all);
      decks.single.position = const Duration(seconds: 23);
      await handler.pause();
      final order = handler.queue.value.map((item) => item.id).toList();
      await MusicPlayerController(runtime: runtime).dismiss();
      expect(handler.mediaItem.value, isNull);
      expect(store.active, isNull);
      expect(store.archived?['positionMs'], 23000);

      final resumedDecks = <_Deck>[];
      final fresh = _runtime(sessionDatabase: store, decks: resumedDecks);
      await fresh.restoreSession();
      expect(fresh.handler, isNull);
      final container = ProviderContainer(
        overrides: [
          musicPlayerRuntimeProvider.overrideWithValue(fresh),
          _localLibraryOn,
        ],
      );
      addTearDown(container.dispose);
      final preview = await container.read(playbackResumeProvider.future);
      expect(preview?.media.id, '1');
      expect(preview?.position, const Duration(seconds: 23));
      expect(fresh.handler, isNull);

      expect(
        await MusicPlayerController(runtime: fresh).resumeSavedSession(),
        isTrue,
      );
      expect(fresh.handler!.queue.value.map((item) => item.id), order);
      expect(fresh.handler!.mediaItem.value?.id, '1');
      expect(resumedDecks.single.position, const Duration(seconds: 23));
      expect(fresh.handler!.playbackState.value.playing, isTrue);
      expect(
        fresh.handler!.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      expect(
        fresh.handler!.playbackState.value.repeatMode,
        AudioServiceRepeatMode.all,
      );
    },
  );

  test('Home offers no dismissed queue while the open one goes back into the '
      'player', () async {
    final directory = await Directory.systemTemp.createTemp('resume-flash-');
    addTearDown(() => directory.delete(recursive: true));
    final media = [
      for (final id in ['dismissed', 'open'])
        PlayableMedia(
          id: id,
          source: (await File(
            '${directory.path}/$id.flac',
          ).writeAsString('audio')).path,
          title: id,
          artist: 'Artist',
        ).toJson(),
    ];
    final store = _ResumeSessionStore()
      ..preview = {'media': media.first, 'positionMs': 23000}
      ..active = {
        'version': 2,
        'media': [media.last],
        'index': 0,
        'positionMs': 5000,
        'shuffle': false,
        'repeat': 'none',
      };
    final runtime = _runtime(sessionDatabase: store, decks: []);
    final container = ProviderContainer(
      overrides: [
        musicPlayerRuntimeProvider.overrideWithValue(runtime),
        _localLibraryOn,
      ],
    );
    addTearDown(container.dispose);
    final offered = <String?>[];
    container.listen(playbackResumeProvider, (_, state) {
      offered.add(state.value?.media.id);
    }, fireImmediately: true);
    // Home knows at once that no session leads it, restored or not.
    await container.read(playbackResumeKnownProvider.future);
    await pumpEventQueue();
    await runtime.restoreSession();
    await pumpEventQueue();
    expect(runtime.handler?.mediaItem.value?.id, 'open');
    expect(offered, everyElement(isNull));

    // Dismissed in turn, it is offered at once.
    await MusicPlayerController(runtime: runtime).dismiss();
    await pumpEventQueue();
    expect(
      (await container.read(playbackResumeProvider.future))?.media.id,
      'open',
    );
  });

  test(
    'switching to external stops playback and keeps the saved session',
    () async {
      final store = _ResumeSessionStore();
      final decks = <_Deck>[];
      final runtime = _runtime(sessionDatabase: store, decks: decks);
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      decks.single.position = const Duration(seconds: 23);
      final stopped = handler.mediaItem.firstWhere((item) => item == null);
      runtime.configure(runtime.settings.copyWith(playerMode: 'external'));
      await stopped;
      expect(decks.single.state, PlaybackDeckState.stopped);
      expect(store.archived?['positionMs'], 23000);
      expect(handler.playbackState.value.playing, isFalse);
      expect(
        await MusicPlayerController(runtime: runtime).resumeSavedSession(),
        isFalse,
      );
      expect(store.resumeReads, 0);
    },
  );

  for (final dismissed in [false, true]) {
    test('a ${dismissed ? 'dismissed notification' : 'stop from the system'} '
        'keeps the queue for Home to resume', () async {
      final store = _ResumeSessionStore();
      final decks = <_Deck>[];
      final runtime = _runtime(sessionDatabase: store, decks: decks);
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      decks.single.position = const Duration(seconds: 23);
      await handler.pause();

      // Both arrive from the system session without arguments.
      await (dismissed ? handler.onNotificationDeleted() : handler.stop());

      expect(decks.single.state, PlaybackDeckState.stopped);
      expect(handler.mediaItem.value, isNull);
      expect(store.active, isNull);
      expect(store.archived?['positionMs'], 23000);
      expect(store.preview?['media'], containsPair('id', _track.id));
    });
  }

  for (final paused in [false, true]) {
    test('clearing the app from recent apps stops a '
        '${paused ? 'paused' : 'playing'} song only when chosen', () async {
      final store = _ResumeSessionStore();
      final decks = <_Deck>[];
      final runtime = _runtime(sessionDatabase: store, decks: decks);
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      decks.single.position = const Duration(seconds: 23);
      if (paused) await handler.pause();

      await handler.onTaskRemoved();
      expect(handler.mediaItem.value?.id, _track.id);
      expect(handler.playbackState.value.playing, !paused);
      expect(
        decks.single.state,
        paused ? PlaybackDeckState.paused : PlaybackDeckState.playing,
      );

      runtime.configure(
        runtime.settings.copyWith(stopWhenClearedFromRecents: true),
      );
      await handler.onTaskRemoved();
      expect(decks.single.state, PlaybackDeckState.stopped);
      expect(handler.mediaItem.value, isNull);
      expect(handler.playbackState.value.playing, isFalse);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      // The queue stays for Home's Resume.
      expect(store.archived?['positionMs'], 23000);
      expect(store.preview?['media'], containsPair('id', _track.id));
    });
  }

  test('a new launcher icon closing the task does not stop the song', () async {
    final decks = <_Deck>[];
    final runtime = _runtime(
      settings: const AppSettings(stopWhenClearedFromRecents: true),
      decks: decks,
    );
    final handler = await runtime.initialize();
    await handler.setQueueAndPlay([_track]);
    addTearDown(AppIconService.debugReset);
    AppIconService();
    const channel = MethodChannel('com.zarz.mornye/app_icon');
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('taskRemovalAhead')),
          (_) {},
        );

    await handler.onTaskRemoved();
    expect(decks.single.state, PlaybackDeckState.playing);
    expect(handler.playbackState.value.playing, isTrue);
  });

  test(
    'external startup does not initialize the internal player or restore a session',
    () async {
      final store = _ResumeSessionStore();
      final runtime = _runtime(
        settings: const AppSettings(playerMode: 'external'),
        sessionDatabase: store,
      );
      await runtime.restoreSession();
      await runtime.recoverRestoredArtwork();
      expect(runtime.handler, isNull);
      expect(store.clears, 0);
      expect(store.resumeReads, 0);
    },
  );

  test('a repeated Resume request cannot replace newer playback', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final store = _ResumeSessionStore()
      ..archived = {
        'media': [
          const PlayableMedia(
            id: 'saved',
            source: 'network://fixture/saved.flac',
            title: 'Saved',
            artist: 'Artist',
            artUri: 'https://example.com/cover.jpg',
          ).toJson(),
        ],
        'index': 0,
        'positionMs': 23000,
      }
      ..beforeResumeLoad = () {
        entered.complete();
        return release.future;
      };
    final runtime = _runtime(sessionDatabase: store);
    final controller = MusicPlayerController(runtime: runtime);
    final pending = controller.resumeSavedSession();
    expect(identical(pending, controller.resumeSavedSession()), isTrue);
    await entered.future;
    await controller.playSingle(_track);
    release.complete();
    expect(await pending, isFalse);
    expect(store.resumeReads, 1);
    expect(runtime.handler!.mediaItem.value?.id, _track.id);
    expect(runtime.handler!.playbackState.value.playing, isTrue);
  });

  test(
    'a removed saved file leaves Home without a stale Resume card',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'resume-missing-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = _ResumeSessionStore()
        ..preview = {
          'media': PlayableMedia(
            id: 'missing',
            source: '${directory.path}/missing.flac',
            title: 'Missing',
            artist: 'Artist',
          ).toJson(),
          'positionMs': 23000,
        };
      final runtime = _runtime(sessionDatabase: store);
      expect(await loadPlaybackResumePreview(runtime), isNull);
      expect(runtime.handler, isNull);
    },
  );

  test(
    'deleting a saved source refreshes an already loaded Resume card',
    () async {
      final directory = await Directory.systemTemp.createTemp('resume-delete-');
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/saved.flac',
      ).writeAsString('audio');
      final events = SourceDeletionEvents();
      final store = _ResumeSessionStore()
        ..preview = {
          'media': PlayableMedia(
            id: 'saved',
            source: file.path,
            title: 'Saved',
            artist: 'Artist',
          ).toJson(),
          'positionMs': 23000,
        };
      final runtime = _runtime(
        sessionDatabase: store,
        sourceDeletionEvents: events,
      );
      final container = ProviderContainer(
        overrides: [
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
          _localLibraryOn,
        ],
      );
      addTearDown(container.dispose);
      expect(await container.read(playbackResumeProvider.future), isNotNull);
      expect(await deleteFile(file.path, deletionEvents: events), isTrue);
      expect(await container.read(playbackResumeProvider.future), isNull);
      expect(runtime.handler, isNull);
    },
  );

  for (final state in [
    PlaybackState(playing: true, processingState: AudioProcessingState.ready),
    PlaybackState(processingState: AudioProcessingState.loading),
    PlaybackState(processingState: AudioProcessingState.buffering),
  ]) {
    test('dismiss ignores playing=${state.playing}, '
        'processing=${state.processingState.name}', () async {
      final store = _SessionStore();
      final runtime = _runtime(sessionDatabase: store);
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      handler.playbackState.add(state);

      await MusicPlayerController(runtime: runtime).dismiss();

      expect(handler.mediaItem.value?.id, 'one');
      expect(handler.playbackState.value, state);
      expect(store.clears, 0);
    });
  }

  group('Android network seek', () {
    const stream = PlayableMedia(
      id: 'remote',
      source: 'network://fixture/subsonic/song/example.opus',
      title: 'Stream',
      artist: 'Artist',
    );
    const proxy = 'http://127.0.0.1:1234/raw.opus';
    const target = Duration(seconds: 41);

    for (final command in ['pause', 'next', 'stop']) {
      test('$command interrupts an unacknowledged seek', () async {
        final deck = _DelayedSeekDeck();
        final nextDeck = _Deck();
        var first = true;
        final handler = await _runtime(
          createDeck: (_) {
            if (!first) return nextDeck;
            first = false;
            return deck;
          },
          isAndroid: true,
          resolveNetworkSource: (_) async => proxy,
        ).initialize();
        await handler.setQueueAndPlay([stream, _track]);
        expect(deck.state, PlaybackDeckState.playing);
        final pending = handler.seek(target);
        await deck.seekStarted.future;
        final transport = switch (command) {
          'pause' => handler.pause(),
          'next' => handler.skipToNext(),
          _ => handler.stop(),
        };
        try {
          await Future.wait([
            pending,
            transport,
          ]).timeout(const Duration(seconds: 1));
          expect(deck.seekBarrier.isCompleted, isFalse);
          if (command == 'pause') {
            expect(deck.state, PlaybackDeckState.paused);
            expect(handler.playbackState.value.playing, isFalse);
          } else if (command == 'next') {
            expect(handler.mediaItem.value?.id, _track.id);
            expect(handler.playbackState.value.playing, isTrue);
          } else {
            expect(handler.mediaItem.value, isNull);
          }
        } finally {
          deck.seekBarrier.complete();
          await Future.wait([pending, transport]);
          await _settle();
        }
        expect(deck.seekSources, ['stream $proxy']);
        if (command == 'next') {
          expect(nextDeck.sources, [_track.source]);
          expect(nextDeck.position, Duration.zero);
          expect(handler.playbackState.value.updatePosition, Duration.zero);
        }
      });
    }

    test('play while paused does not wait for an earlier seek', () async {
      final deck = _DelayedSeekDeck();
      final handler = await _runtime(
        createDeck: (_) => deck,
        isAndroid: true,
        resolveNetworkSource: (_) async => proxy,
      ).initialize();
      await handler.setQueueAndPlay([stream]);
      await handler.pause();
      final pending = handler.seek(target);
      await deck.seekStarted.future;
      try {
        await handler.play().timeout(const Duration(seconds: 1));
        expect(deck.state, PlaybackDeckState.playing);
      } finally {
        deck.seekBarrier.complete();
        await pending;
      }
    });

    test(
      'only the latest scrub is sent after a stalled network seek',
      () async {
        final deck = _DelayedSeekDeck();
        final handler = await _runtime(
          createDeck: (_) => deck,
          isAndroid: true,
          resolveNetworkSource: (_) async => proxy,
        ).initialize();
        await handler.setQueueAndPlay([stream]);
        final first = handler.seek(target);
        await deck.seekStarted.future;
        const latest = Duration(seconds: 9);
        try {
          await Future.wait([
            first,
            handler.seek(const Duration(seconds: 33)),
            handler.seek(latest),
          ]).timeout(const Duration(seconds: 1));
          expect(deck.requests, [target, latest]);
          expect(deck.position, latest);
        } finally {
          deck.seekBarrier.completeError(TimeoutException('late'));
          await _settle();
        }
        expect(handler.playbackState.value.updatePosition, latest);
      },
    );

    for (final restoring in [false, true]) {
      test(
        'missing acknowledgement never commits a false position (restore: $restoring)',
        () async {
          final deck = _DelayedSeekDeck();
          final handler = await _runtime(
            createDeck: (_) => deck,
            isAndroid: true,
            resolveNetworkSource: (_) async => proxy,
          ).initialize();
          if (restoring) {
            await handler.restoreSession(
              items: [stream],
              index: 0,
              position: target,
              shuffle: false,
            );
          } else {
            await handler.setQueueAndPlay([stream]);
          }
          final time = VirtualTime();
          try {
            await time.run(
              () => restoring ? handler.play() : handler.seek(target),
            );
            expect(time.now, lessThan(const Duration(seconds: 5)));
            expect(deck.requests, [target]);
            expect(deck.state, PlaybackDeckState.playing);
            expect(handler.playbackState.value.updatePosition, Duration.zero);
          } finally {
            deck.seekBarrier.completeError(TimeoutException('late'));
            await _settle();
          }
          await handler.pause();
          expect(deck.state, PlaybackDeckState.paused);
        },
      );
    }

    test(
      'an Opus stream chooses a range-capable player, then returns to the default',
      () async {
        final primary = _Deck();
        final media3 = _Deck();
        final handler = await _runtime(
          isAndroid: true,
          settings: const AppSettings(media3Engine: false, pauseOnMute: false),
          createDeck: (_) => Media3EngineDeck(
            audioplayers: primary,
            createMedia3: () => media3,
          ),
          resolveNetworkSource: (_) async => proxy,
        ).initialize();
        await handler.setQueueAndPlay([stream, _track]);
        await handler.seek(target);
        expect(media3.sources, ['stream $proxy']);
        expect(media3.position, target);
        await handler.pause();
        expect(media3.state, PlaybackDeckState.paused);
        await handler.play();
        await handler.skipToNext();
        expect(primary.sources, [_track.source]);
        expect(primary.state, PlaybackDeckState.playing);
      },
    );
  });

  test('a pending seek cannot move the next song', () async {
    final deck = _DelayedSeekDeck();
    final runtime = _runtime(createDeck: (_) => deck);
    final handler = await runtime.initialize();
    const nextTrack = PlayableMedia(
      id: 'two',
      source: '/two.flac',
      title: 'Two',
      artist: 'Artist',
    );
    await handler.setQueueAndPlay([_track, nextTrack]);
    final seek = handler.seek(const Duration(seconds: 12));
    await deck.seekStarted.future;
    final next = handler.skipToNext();
    try {
      await _settle();
      expect(deck.sources, ['/one.flac']);
    } finally {
      deck.seekBarrier.complete();
      await Future.wait([seek, next]);
    }
    expect(deck.seekSources, ['/one.flac']);
    expect(handler.mediaItem.value?.id, 'two');
    expect(handler.playbackState.value.updatePosition, Duration.zero);
  });

  for (final personalized in [false, true]) {
    test(
      'Autoplay rotates suggestions across restart (personalized: $personalized)',
      () async {
        String? stored;
        final candidates = [
          for (var i = 0; i < 12; i++)
            PlayableMedia(
              id: 'candidate-$i',
              source: '/candidate-$i.flac',
              title: 'Candidate $i',
              artist: 'Artist $i',
              genre: i < 6 ? 'Pop' : 'Rock',
            ),
        ];
        final model = AutoplayPreferenceModel();
        for (var i = 0; i < 40; i++) {
          model.learn(
            const AutoplayLearningTrack(
              source: '/candidate-0.flac',
              title: 'Candidate 0',
              artist: 'Artist 0',
              genre: 'Pop',
            ),
            at: DateTime(2026),
            reward: 1,
          );
        }
        Future<(MusicPlayerRuntime, MusicPlayerHandler)> open() async {
          final learning = AutoplayPersonalization(
            load: () async => model.encode(),
            save: (_) async {},
          );
          final runtime = _runtime(
            settings: AppSettings(
              pauseOnMute: false,
              autoplay: true,
              autoplayPersonalization: personalized,
            ),
            createPersonalization: () => learning,
          );
          final handler = MusicPlayerHandler(
            runtime: runtime,
            autoplayLibraryLoader: (_) async => candidates,
            autoplayHistory: AutoplayHistory(
              read: () async => stored,
              write: (value) async => stored = value,
            ),
          );
          await learning.ensureLoaded();
          await handler.setQueueAndPlay([_track]);
          await handler.queue
              .firstWhere((queue) => queue.length == 7)
              .timeout(const Duration(seconds: 5));
          return (runtime, handler);
        }

        final (firstRuntime, firstHandler) = await open();
        final first = firstHandler.queue.value
            .skip(1)
            .map((item) => item.id)
            .toSet();
        await firstRuntime.dispose();
        expect(stored, isNotNull);
        final (_, secondHandler) = await open();
        final second = secondHandler.queue.value
            .skip(1)
            .map((item) => item.id)
            .toSet();
        expect(second, hasLength(6));
        expect(second.intersection(first), isEmpty);
      },
    );
  }

  test(
    'trained personalized ranking runs through the real autoplay worker',
    () async {
      final model = AutoplayPreferenceModel();
      const preferred = AutoplayLearningTrack(
        source: '/jazz.flac',
        title: 'Jazz',
        artist: 'Jazz Artist',
        genre: 'Jazz',
        duration: Duration(seconds: 60),
      );
      const avoided = AutoplayLearningTrack(
        source: '/rock.flac',
        title: 'Rock',
        artist: 'Rock Artist',
        genre: 'Rock',
        duration: Duration(seconds: 60),
      );
      const seed = AutoplayLearningTrack(
        source: '/one.flac',
        title: 'One',
        artist: 'Artist',
      );
      for (var i = 0; i < 80; i++) {
        model.learn(preferred, previous: seed, at: DateTime.now(), reward: 1);
        model.learn(avoided, previous: seed, at: DateTime.now(), reward: 0);
      }
      final learning = AutoplayPersonalization(
        load: () async => model.encode(),
        save: (_) async {},
      );
      final runtime = _runtime(
        settings: const AppSettings(
          pauseOnMute: false,
          autoplay: true,
          autoplayPersonalization: true,
        ),
        createPersonalization: () => learning,
      );
      var includeFresh = false;
      final handler = MusicPlayerHandler(
        runtime: runtime,
        autoplayLibraryLoader: (_) async => [
          const PlayableMedia(
            id: 'rock',
            source: '/rock.flac',
            title: 'Rock',
            artist: 'Rock Artist',
            genre: 'Rock',
            duration: Duration(seconds: 60),
          ),
          const PlayableMedia(
            id: 'jazz',
            source: '/jazz.flac',
            title: 'Jazz',
            artist: 'Jazz Artist',
            genre: 'Jazz',
            duration: Duration(seconds: 60),
          ),
          if (includeFresh)
            for (var i = 0; i < 6; i++)
              PlayableMedia(
                id: 'fresh-$i',
                source: '/fresh-$i.flac',
                title: 'Fresh $i',
                artist: 'Fresh artist $i',
                genre: 'Rock',
              ),
        ],
      );
      await learning.ensureLoaded();
      await handler.setQueueAndPlay([_track]);
      await handler.queue
          .firstWhere((queue) => queue.length == 3)
          .timeout(const Duration(seconds: 5));
      expect(handler.queue.value.map((item) => item.id), [
        'one',
        'jazz',
        'rock',
      ]);
      expect(handler.playbackState.value.playing, isTrue);
      includeFresh = true;
      await handler.setQueueAndPlay([_track]);
      await handler.queue
          .firstWhere((queue) => queue.length == 7)
          .timeout(const Duration(seconds: 5));
      expect(handler.queue.value.skip(1).map((item) => item.id).toSet(), {
        for (var i = 0; i < 6; i++) 'fresh-$i',
      });
      includeFresh = false;
      await resetAutoplayLearning(runtime: runtime);
      expect(learning.observations, 0);
      await handler.queue
          .firstWhere((queue) => queue.length == 3)
          .timeout(const Duration(seconds: 5));
      expect(handler.queue.value.first.id, 'one');
      runtime.configure(
        runtime.settings.copyWith(autoplayPersonalization: false),
      );
      await handler.queue
          .firstWhere((queue) => queue.length == 3)
          .timeout(const Duration(seconds: 5));
      expect(handler.queue.value.first.id, 'one');
      expect(handler.playbackState.value.playing, isTrue);
    },
  );

  test('songs played together rank through the real autoplay worker', () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('autoplay-taste-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await AutoplayTaste.openWithFactory(
      databaseFactoryFfi,
      '${directory.path}/taste.db',
    );
    addTearDown(db.close);
    final taste = AutoplayTaste(
      open: () async => db,
      train: (plays) async => trainAutoplayTaste(plays),
    );
    // Night artists play together, and Day artists, never with each other.
    for (var session = 0; session < 16; session++) {
      final group = session.isEven ? 'Night' : 'Day';
      for (var i = 0; i < 8; i++) {
        taste.record(
          AutoplayFeedback(
            kind: AutoplayFeedbackKind.listened,
            track: AutoplayLearningTrack(
              source: '/$group/$i.flac',
              title: 'Song ${i % 4}',
              artist: '$group ${1 + i % 3}',
            ),
            previous: null,
            at: DateTime(
              2026,
            ).add(Duration(hours: 3 * session, minutes: 4 * i)),
            reward: 1,
          ),
        );
      }
    }
    await taste.train();
    expect(taste.model?.positives, 128);
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        autoplay: true,
        autoplayPersonalization: true,
      ),
      createPersonalization: () =>
          AutoplayPersonalization(load: () async => null, save: (_) async {}),
      createTaste: () => taste,
    );
    final handler = MusicPlayerHandler(
      runtime: runtime,
      autoplayLibraryLoader: (_) async => [
        const PlayableMedia(
          id: 'day',
          source: '/day.flac',
          title: 'Song 2',
          artist: 'Day 2',
        ),
        const PlayableMedia(
          id: 'night',
          source: '/night.flac',
          title: 'Song 2',
          artist: 'Night 3',
        ),
      ],
    );
    await handler.setQueueAndPlay([
      const PlayableMedia(
        id: 'one',
        source: '/one.flac',
        title: 'Song 0',
        artist: 'Night 1',
      ),
    ]);
    await handler.queue
        .firstWhere((queue) => queue.length == 3)
        .timeout(const Duration(seconds: 5));
    expect(handler.queue.value.map((item) => item.id), ['one', 'night', 'day']);
    await resetAutoplayLearning(runtime: runtime);
    expect(await taste.readLog(), isEmpty);
    expect(taste.model, isNull);
  });

  test('how the listener takes autoplay picks teaches the ranker', () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('autoplay-rank-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await AutoplayRanker.openWithFactory(
      databaseFactoryFfi,
      '${directory.path}/ranker.db',
    );
    addTearDown(db.close);
    final ranker = AutoplayRanker(
      open: () async => db,
      train: (outcomes) async => trainAutoplayRanker(outcomes),
    );
    var elapsed = Duration.zero;
    final learning = AutoplayPersonalization(
      load: () async => null,
      save: (_) async {},
      elapsed: () => elapsed,
      now: () => DateTime(2026),
    );
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        autoplay: true,
        autoplayPersonalization: true,
      ),
      createPersonalization: () => learning,
      createRanker: () => ranker,
    );
    final handler = MusicPlayerHandler(
      runtime: runtime,
      autoplayLibraryLoader: (_) async => [
        for (final id in ['two', 'three'])
          PlayableMedia(
            id: id,
            source: '/$id.flac',
            title: id,
            artist: 'Artist $id',
            duration: const Duration(seconds: 60),
          ),
      ],
    );
    await learning.ensureLoaded();
    await handler.setQueueAndPlay([_track]);
    await handler.queue
        .firstWhere((queue) => queue.length == 3)
        .timeout(const Duration(seconds: 5));
    await _settle();
    // The song the listener chose says nothing about autoplay's ranking.
    elapsed += const Duration(seconds: 40);
    await handler.skipToNext();
    await _settle();
    expect(await ranker.readOutcomes(), isEmpty);
    // Skipping the first pick within seconds.
    elapsed += const Duration(seconds: 5);
    await handler.skipToNext();
    await _settle();
    final outcomes = await ranker.readOutcomes();
    expect(outcomes, hasLength(1));
    expect(outcomes.single.reward, 0);
    // A new artist, before learning has a preference model.
    expect(outcomes.single.parts, {'novelty': 1});

    await resetAutoplayLearning(runtime: runtime);
    expect(await ranker.readOutcomes(), isEmpty);
  });

  test('a mix counts its songs while the queue it started plays', () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('suggestions-');
    addTearDown(() => directory.delete(recursive: true));
    final db = await SuggestionOutcomes.openWithFactory(
      databaseFactoryFfi,
      '${directory.path}/suggestions.db',
    );
    addTearDown(db.close);
    final outcomes = SuggestionOutcomes(open: () async => db);
    var elapsed = Duration.zero;
    final learning = AutoplayPersonalization(
      load: () async => null,
      save: (_) async {},
      elapsed: () => elapsed,
    );
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        autoplayPersonalization: true,
      ),
      createPersonalization: () => learning,
      createSuggestionOutcomes: () => outcomes,
    );
    final handler = await runtime.initialize();
    await learning.ensureLoaded();
    PlayableMedia song(String id) => PlayableMedia(
      id: id,
      source: '/$id.flac',
      title: id,
      artist: 'Artist $id',
      duration: const Duration(seconds: 60),
    );
    await MusicPlayerController(
      runtime: runtime,
    ).playMix(LibraryMixKind.genre, [_track, song('two'), song('three')]);
    await _settle();
    final mixQueue = handler.queueGeneration;
    // Shuffling reorders the mix's queue; it stays the same queue.
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    expect(handler.queueGeneration, mixQueue);
    elapsed += const Duration(seconds: 40);
    await handler.skipToNext();
    await _settle();
    elapsed += const Duration(seconds: 5);
    await handler.skipToNext();
    await _settle();
    // The third song plays on, but another queue replaces the mix.
    elapsed += const Duration(seconds: 40);
    await handler.setQueueAndPlay([song('four')]);
    await _settle();
    expect(handler.queueGeneration, mixQueue + 1);
    expect(
      [
        for (final outcome in await outcomes.readMixOutcomes())
          (outcome.kind, outcome.played),
      ],
      [(LibraryMixKind.genre, true), (LibraryMixKind.genre, false)],
    );

    await resetAutoplayLearning(runtime: runtime);
    expect(await outcomes.readMixOutcomes(), isEmpty);
  });

  test(
    'player learns explicit skips, excludes pauses and obeys live opt-out',
    () async {
      var elapsed = Duration.zero;
      final learning = AutoplayPersonalization(
        load: () async => null,
        save: (_) async {},
        elapsed: () => elapsed,
        now: () => DateTime(2026),
      );
      final runtime = _runtime(
        settings: const AppSettings(
          pauseOnMute: false,
          autoplayPersonalization: true,
        ),
        createPersonalization: () => learning,
      );
      final handler = await runtime.initialize();
      await learning.ensureLoaded();
      const second = PlayableMedia(
        id: 'two',
        source: '/two.flac',
        title: 'Two',
        artist: 'Other',
        duration: Duration(seconds: 60),
      );
      await handler.setQueueAndPlay([_track, second]);
      await _settle();
      elapsed += const Duration(seconds: 10);
      await handler.pause();
      elapsed += const Duration(hours: 1);
      await handler.play();
      await _settle();
      await handler.skipToNext();
      await _settle();
      expect(learning.observations, 1);
      expect(
        learning.adjustment(
          const AutoplayLearningTrack(
            source: '/one.flac',
            title: 'One',
            artist: 'Artist',
            duration: Duration(seconds: 60),
          ),
          const AutoplayLearningTrack(
            source: '/two.flac',
            title: 'Two',
            artist: 'Other',
          ),
          DateTime(2026),
        ),
        lessThan(0),
      );
      elapsed += const Duration(seconds: 10);
      await handler.skipToQueueItem(
        1,
      ); // Restarting is not rejecting this song.
      await _settle();
      expect(learning.observations, 1);
      runtime.configure(
        runtime.settings.copyWith(autoplayPersonalization: false),
      );
      elapsed += const Duration(seconds: 50);
      await handler.skipToQueueItem(0);
      expect(learning.observations, 1);
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.mediaItem.value?.id, 'one');
    },
  );

  test(
    'initializing and restoring a paused session does not request audio focus',
    () async {
      final session = _Session();
      final decks = <_Deck>[];
      final handler = await _runtime(
        session: session,
        decks: decks,
        isAndroid: true,
      ).initialize();
      await handler.restoreSession(
        items: [_track],
        index: 0,
        position: const Duration(seconds: 12),
        shuffle: false,
      );
      await _settle();
      expect(session.activations, isEmpty);
      expect(handler.playbackState.value.playing, isFalse);
      expect(decks.single.state, PlaybackDeckState.stopped);
    },
  );

  for (final target in [Duration.zero, const Duration(seconds: 7)]) {
    test('seek after restore replaces the saved start with $target', () async {
      final decks = <_Deck>[];
      final store = _SessionStore();
      final handler = await _runtime(
        decks: decks,
        sessionDatabase: store,
      ).initialize();
      await handler.restoreSession(
        items: [_track],
        index: 0,
        position: const Duration(seconds: 30),
        shuffle: false,
      );

      await handler.seek(target);
      expect(handler.playbackState.value.updatePosition, target);
      expect(decks.single.sources, isEmpty);
      expect(decks.single.position, Duration.zero);
      expect(handler.playbackState.value.playing, isFalse);
      expect(store.persistedPositionMs, target.inMilliseconds);

      await handler.play();
      expect(decks.single.position, target);
      expect(handler.playbackState.value.playing, isTrue);
    });
  }

  test(
    'denied audio focus leaves a new source paused and allows retry',
    () async {
      final session = _Session()..focusGranted = false;
      final decks = <_Deck>[];
      final handler = await _runtime(
        session: session,
        decks: decks,
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      expect(decks.single.state, isNot(PlaybackDeckState.playing));
      expect(handler.playbackState.value.playing, isFalse);

      session.focusGranted = true;
      await handler.play();
      expect(decks.single.state, PlaybackDeckState.playing);
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.mediaItem.value?.id, _track.id);
    },
  );

  test(
    'queued network song prefers its offline original and retains its origin',
    () async {
      final temp = await Directory.systemTemp.createTemp('player-offline-');
      addTearDown(() => temp.delete(recursive: true));
      final local = await File(
        '${temp.path}/song.flac',
      ).writeAsBytes([1, 2, 3]);
      final decks = <_Deck>[];
      var remoteRequests = 0;
      final handler = await _runtime(
        decks: decks,
        offlineCopy: (_) async => local.path,
        resolveNetworkSource: (_) async {
          remoteRequests++;
          throw const SocketException('Offline');
        },
      ).initialize();
      await handler.setQueueAndPlay([
        const PlayableMedia(
          id: 'nas-song',
          source: 'network://nas/a.flac',
          title: 'NAS song',
          artist: 'Artist',
        ),
      ]);
      expect(decks.single.sources, [local.path]);
      expect(remoteRequests, 0);
      expect(handler.mediaItem.value!.extras!['source'], local.path);
      expect(
        handler.mediaItem.value!.extras!['originSource'],
        'network://nas/a.flac',
      );
      await handler.onSourceDeleted('network://nas/a.flac');
      expect(handler.queue.value, hasLength(1));
      expect(handler.playbackState.value.playing, isTrue);
    },
  );

  test(
    'missing offline file falls back to its server without requiring a rescan',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'player-offline-missing-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final decks = <_Deck>[];
      final requests = <String>[];
      final handler = await _runtime(
        decks: decks,
        resolveNetworkSource: (source) async {
          requests.add(source);
          return 'http://127.0.0.1:1/original';
        },
      ).initialize();
      await handler.setQueueAndPlay([
        PlayableMedia(
          id: 'saved-song',
          source: '${temp.path}/gone.flac',
          originSource: 'network://nas/a.flac',
          title: 'NAS song',
          artist: 'Artist',
        ),
      ]);
      expect(requests, ['network://nas/a.flac']);
      expect(decks.single.sources, ['stream http://127.0.0.1:1/original']);
      expect(handler.playbackState.value.playing, isTrue);
    },
  );

  test(
    'unavailable NAS tracks skip once per queue pass and stay queued',
    () async {
      const first = PlayableMedia(
        id: 'nas-a',
        source: 'network://nas/a.flac',
        title: 'A',
        artist: '',
      );
      const second = PlayableMedia(
        id: 'nas-b',
        source: 'network://nas/b.flac',
        title: 'B',
        artist: '',
      );
      final requests = <String>[];
      final handler = await _runtime(
        resolveNetworkSource: (source) async {
          requests.add(source);
          throw const SocketException('Offline');
        },
      ).initialize();
      await handler.setQueueAndPlay([first, _track]);
      await handler.playbackState
          .firstWhere(
            (s) =>
                s.queueIndex == 1 &&
                s.processingState == AudioProcessingState.ready,
          )
          .timeout(const Duration(seconds: 5));
      expect(handler.queue.value.map((m) => m.id), [first.id, _track.id]);
      requests.clear();
      await handler.setRepeatMode(AudioServiceRepeatMode.all);
      await handler.setQueueAndPlay([first, second]);
      await handler.playbackState
          .firstWhere((s) => s.processingState == AudioProcessingState.error)
          .timeout(const Duration(seconds: 5));
      expect(requests, [first.source, second.source]);
      expect(handler.queue.value, hasLength(2));
    },
  );

  group('prefetched network copies', () {
    const source = 'network://nas/Album/song.flac';
    const song = PlayableMedia(
      id: 'nas-song',
      source: source,
      title: 'NAS song',
      artist: 'Artist',
    );

    test('a capped queue plays the next song without another stream', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await SubsonicFixture.start();
        addTearDown(server.close);
        final storage = NetworkStorageService(
          read: () async => null,
          write: (_) async {},
          ensureAccess: (_) async {},
          mobileData: () async => false,
        );
        addTearDown(storage.dispose);
        await storage.save(server.connection().copyWith(streamWifiKbps: 128));
        final root = await Directory.systemTemp.createTemp('queue-prefetch-');
        final cache = NetworkPlaybackCache(
          storage: storage,
          directory: () async => root,
        );
        addTearDown(() async {
          cache.want([]);
          await cache.flush();
          await root.delete(recursive: true);
        });
        final deck = _AlbumDeck();
        final handler = await _runtime(
          createDeck: (_) => deck,
          networkCache: cache,
          resolveNetworkSource: (source) =>
              storage.resolve(source, playback: true),
          readNetworkMetadata: (_) async => {},
        ).initialize();
        final songs = [
          for (final id in ['first', 'second', 'third', 'fourth'])
            PlayableMedia(
              id: id,
              source: NetworkStorageService.source(
                'fixture',
                subsonicSongPath(id, 'flac'),
              ),
              title: id,
              artist: 'Artist',
              duration: const Duration(seconds: 60),
            ),
        ];
        await handler.setQueueAndPlay(songs);
        final http = HttpClient();
        addTearDown(() => http.close(force: true));
        final first = Uri.parse(
          deck.sources.single.substring('stream '.length),
        );
        await (await (await http.getUrl(first)).close()).drain<void>();
        deck.positions.add(const Duration(seconds: 3));
        final audio = server.requests.where(
          (uri) => uri.path.contains('stream') || uri.path.contains('download'),
        );
        await until(() => audio.length >= 3);
        const wait = Duration(seconds: 3);
        expect(await cache.ready(songs[2].source, wait), isTrue);
        expect(await cache.ready(songs.first.source, wait), isFalse);
        await handler.skipToNext();
        expect(cache.owns(deck.sources.last), isTrue);
        expect(handler.mediaItem.value?.id, 'second');
        expect(audio.map((uri) => uri.queryParameters['id']), [
          'first',
          'second',
          'third',
        ]);
        for (final request in audio) {
          expect(request.path, endsWith('/stream.view'));
          expect(request.queryParameters['maxBitRate'], '128');
        }
      }, _LoopbackHttp());
    });

    test(
      'a NAS stream that fails after opening advances to the local song',
      () async {
        final deck = _CastDeck();
        final handler = await _runtime(
          createDeck: (_) => deck,
          resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
          readNetworkMetadata: (_) async => {},
        ).initialize();
        await handler.setQueueAndPlay([song, _track]);
        deck.states.addError(
          const SocketException('NAS disconnected'),
          StackTrace.current,
        );
        await handler.playbackState
            .firstWhere(
              (s) =>
                  s.queueIndex == 1 &&
                  s.processingState == AudioProcessingState.ready,
            )
            .timeout(const Duration(seconds: 5));
        expect(handler.queue.value.map((m) => m.id), [song.id, _track.id]);
        expect(deck.sources.last, _track.source);
      },
    );

    Future<NetworkPlaybackCache> networkCache({
      Future<void>? release,
      NetworkPlaybackTransfer Function()? transfer,
    }) async {
      final root = await Directory.systemTemp.createTemp('player-prefetch-');
      final cache = NetworkPlaybackCache(
        directory: () async => root,
        transfer: transfer ?? () => _NasTransfer(release),
        connectionRemovals: SourceDeletionEvents(),
      );
      addTearDown(() async {
        await cache.flush();
        try {
          await root.delete(recursive: true);
        } on FileSystemException {
          // Removed with the system temporary folder later.
        }
      });
      return cache;
    }

    test('a whole copy plays as a local file', () async {
      final cache = await networkCache();
      cache.want([source]);
      expect(await cache.ready(source, const Duration(seconds: 5)), isTrue);
      final decks = <_Deck>[];
      var remoteRequests = 0;
      final handler = await _runtime(
        decks: decks,
        networkCache: cache,
        resolveNetworkSource: (_) async {
          remoteRequests++;
          return 'http://127.0.0.1:1/song.flac';
        },
      ).initialize();

      await handler.setQueueAndPlay([song]);

      final path = decks.single.sources.single;
      expect(cache.owns(path), isTrue);
      expect(await File(path).readAsBytes(), [1, 2, 3]);
      expect(remoteRequests, 0);
      // The queue keeps the server song; only this playback opens the copy.
      expect(handler.mediaItem.value!.extras!['source'], source);
    });

    test('a song still downloading streams from its server', () async {
      final cache = await networkCache(release: Completer<void>().future);
      cache.want([source]);
      final decks = <_Deck>[];
      final handler = await _runtime(
        decks: decks,
        networkCache: cache,
        resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
      ).initialize();

      await handler.setQueueAndPlay([song]);

      expect(decks.single.sources, ['stream http://127.0.0.1:1/song.flac']);
      cache.want([]);
    });

    group('with the USB output on', () {
      const usb = MethodChannel('com.zarz.mornye/usb_pcm');
      const settings = AppSettings(pauseOnMute: false, usbBitPerfect: true);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      void outputPresent(bool present) {
        messenger.setMockMethodCallHandler(
          usb,
          (call) async => call.method == 'outputPresent' ? present : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(usb, null));
      }

      for (final prefetch in [true, false]) {
        test('24-bit 44.1 kHz NAS playback recovers a dropped read '
            '(prefetch: $prefetch) before opening Direct USB', () async {
          outputPresent(true);
          var attempts = 0;
          final cache = await networkCache(
            transfer: () => _NasTransfer(
              null,
              failure: ++attempts == 1
                  ? const SocketException('Disconnected')
                  : null,
            ),
          );
          if (prefetch) {
            cache.want([source]);
            expect(
              await cache.ready(source, const Duration(seconds: 5)),
              isFalse,
            );
            expect(attempts, 1);
          }
          final decks = <_Deck>[];
          final handler = await _runtime(
            settings: settings.copyWith(usbDirect: true),
            isAndroid: true,
            decks: decks,
            networkCache: cache,
            resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
          ).initialize();

          await handler.setQueueAndPlay([
            const PlayableMedia(
              id: 'nas-flac',
              source: source,
              title: 'NAS song',
              artist: 'Artist',
              format: 'FLAC',
              bitDepth: 24,
              sampleRate: 44100,
            ),
          ]);

          expect(attempts, 2);
          expect(cache.owns(decks.single.sources.single), isTrue);
          expect(decks.single.outputOptions?['bitPerfect'], isTrue);
          expect(decks.single.outputOptions?['direct'], isTrue);
        });
      }

      test('a local 24-bit 44.1 kHz track requests Direct USB after a '
          'network fallback', () async {
        outputPresent(true);
        final temp = await Directory.systemTemp.createTemp('player-local-');
        addTearDown(() => temp.delete(recursive: true));
        final local = await File('${temp.path}/track.flac').writeAsBytes([4]);
        var attempts = 0;
        final cache = await networkCache(
          transfer: () {
            attempts++;
            return _NasTransfer(null, failure: TimeoutException('Read'));
          },
        );
        final decks = <_Deck>[];
        final handler = await _runtime(
          settings: settings.copyWith(usbDirect: true),
          isAndroid: true,
          decks: decks,
          networkCache: cache,
          resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
        ).initialize();

        await handler.setQueueAndPlay([
          song,
          PlayableMedia(
            id: 'local-flac',
            source: local.path,
            title: 'Local song',
            artist: 'Artist',
            format: 'FLAC',
            bitDepth: 24,
            sampleRate: 44100,
          ),
        ]);
        expect(attempts, 2);
        expect(decks.single.sources, ['stream http://127.0.0.1:1/song.flac']);

        await handler.skipToNext();
        expect(decks.single.sources.last, local.path);
        expect(decks.single.outputOptions?['bitPerfect'], isTrue);
        expect(decks.single.outputOptions?['direct'], isTrue);
      });

      test('a song still downloading waits for its whole copy', () async {
        outputPresent(true);
        final release = Completer<void>();
        final cache = await networkCache(release: release.future);
        final decks = <_Deck>[];
        final handler = await _runtime(
          settings: settings,
          isAndroid: true,
          decks: decks,
          networkCache: cache,
          resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
        ).initialize();

        final playing = handler.setQueueAndPlay([song]);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(decks.single.sources, isEmpty);
        release.complete();
        await playing;

        expect(cache.owns(decks.single.sources.single), isTrue);
      });

      test('a song whose download fails streams', () async {
        outputPresent(true);
        final release = Completer<void>();
        final cache = await networkCache(release: release.future);
        final decks = <_Deck>[];
        final handler = await _runtime(
          settings: settings,
          isAndroid: true,
          decks: decks,
          networkCache: cache,
          resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
        ).initialize();

        final playing = handler.setQueueAndPlay([song]);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        release.completeError(StateError('server gone'));
        await playing;

        expect(decks.single.sources, ['stream http://127.0.0.1:1/song.flac']);
      });

      test('a saved copy that is gone plays from a fetched copy', () async {
        outputPresent(true);
        final cache = await networkCache();
        final temp = await Directory.systemTemp.createTemp('player-gone-');
        addTearDown(() => temp.delete(recursive: true));
        final decks = <_Deck>[];
        var remoteRequests = 0;
        final handler = await _runtime(
          settings: settings,
          isAndroid: true,
          decks: decks,
          networkCache: cache,
          resolveNetworkSource: (_) async {
            remoteRequests++;
            return 'http://127.0.0.1:1/song.flac';
          },
        ).initialize();

        await handler.setQueueAndPlay([
          PlayableMedia(
            id: 'saved-song',
            source: '${temp.path}/gone.flac',
            originSource: source,
            title: 'NAS song',
            artist: 'Artist',
          ),
        ]);

        expect(cache.owns(decks.single.sources.single), isTrue);
        expect(remoteRequests, 0);
      });

      test('a newer song does not wait for the one before it', () async {
        outputPresent(true);
        final cache = await networkCache(release: Completer<void>().future);
        final temp = await Directory.systemTemp.createTemp('player-local-');
        addTearDown(() => temp.delete(recursive: true));
        final local = await File('${temp.path}/local.flac').writeAsBytes([4]);
        final decks = <_Deck>[];
        final handler = await _runtime(
          settings: settings,
          isAndroid: true,
          decks: decks,
          networkCache: cache,
          resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
        ).initialize();

        unawaited(handler.setQueueAndPlay([song]));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await handler
            .setQueueAndPlay([
              PlayableMedia(
                id: 'local-song',
                source: local.path,
                title: 'Local song',
                artist: 'Artist',
              ),
            ])
            .timeout(const Duration(seconds: 5));

        expect(decks.single.sources, [local.path]);
        cache.want([]);
      });

      test('without a connected output the song streams at once', () async {
        outputPresent(false);
        final cache = await networkCache(release: Completer<void>().future);
        final decks = <_Deck>[];
        final handler = await _runtime(
          settings: settings,
          isAndroid: true,
          decks: decks,
          networkCache: cache,
          resolveNetworkSource: (_) async => 'http://127.0.0.1:1/song.flac',
        ).initialize();

        await handler
            .setQueueAndPlay([song])
            .timeout(const Duration(seconds: 5));

        expect(decks.single.sources, ['stream http://127.0.0.1:1/song.flac']);
        cache.want([]);
      });

      for (final direct in [true, false]) {
        test('stopping hands a Direct USB DAC back: $direct', () async {
          final calls = <String>[];
          messenger.setMockMethodCallHandler(usb, (call) async {
            calls.add(call.method);
            return call.method == 'outputPresent' ? false : null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(usb, null));
          final temp = await Directory.systemTemp.createTemp('player-usb-');
          addTearDown(() => temp.delete(recursive: true));
          final local = await File('${temp.path}/local.flac').writeAsBytes([4]);
          final handler = await _runtime(
            settings: AppSettings(
              pauseOnMute: false,
              usbBitPerfect: true,
              usbDirect: direct,
            ),
            isAndroid: true,
          ).initialize();
          await handler.setQueueAndPlay([
            PlayableMedia(
              id: 'local-song',
              source: local.path,
              title: 'Local song',
              artist: 'Artist',
            ),
          ]);
          // A song change lets go of the DAC without touching its level.
          expect(calls, isNot(contains('endSession')));

          await handler.stop();

          expect(
            calls.where((call) => call == 'endSession'),
            hasLength(direct ? 1 : 0),
          );
        });
      }
    });

    test('a saved offline copy plays before a prefetched one', () async {
      final cache = await networkCache();
      cache.want([source]);
      expect(await cache.ready(source, const Duration(seconds: 5)), isTrue);
      final temp = await Directory.systemTemp.createTemp('player-offline-');
      addTearDown(() => temp.delete(recursive: true));
      final local = await File('${temp.path}/song.flac').writeAsBytes([4]);
      final decks = <_Deck>[];
      final handler = await _runtime(
        decks: decks,
        networkCache: cache,
        offlineCopy: (_) async => local.path,
      ).initialize();

      await handler.setQueueAndPlay([song]);

      expect(decks.single.sources, [local.path]);
    });

    test('an edited song no longer plays from its old copy', () async {
      final cache = await networkCache();
      cache.want([source]);
      expect(await cache.ready(source, const Duration(seconds: 5)), isTrue);
      cache.want([]);
      final events = SourceMetadataEvents();
      final handler = await _runtime(
        networkCache: cache,
        sourceMetadataEvents: events,
        readNetworkMetadata: (_) async => {'error': 'unavailable'},
      ).initialize();
      await handler.setQueueAndPlay([song]);

      await events.publish(source);

      expect(await cache.lookup(source), isNull);
    });
  });

  for (final resolved in [
    '/received/Phone song.flac',
    'http://127.0.0.1:1/song.flac',
    'https://example.invalid/song.flac',
  ]) {
    test('a phone song opens its resolved source: $resolved', () async {
      final decks = <_Deck>[];
      final handler = await _runtime(
        decks: decks,
        resolveNetworkSource: (_) async => resolved,
      ).initialize();
      await handler.setQueueAndPlay([
        const PlayableMedia(
          id: 'phone-song',
          source: 'network://example-phone/song.flac',
          title: 'Phone song',
          artist: 'Artist',
        ),
      ]);
      final isStream = resolved.startsWith('http');
      expect(decks.single.sources, [isStream ? 'stream $resolved' : resolved]);
      expect(handler.playbackState.value.playing, isTrue);
    });
  }

  group('Link stream seek', () {
    const phone = PlayableMedia(
      id: 'phone-song',
      source: 'network://example-phone/one.flac',
      title: 'Phone song',
      artist: 'Artist',
      duration: Duration(seconds: 60),
    );
    const url = 'http://127.0.0.1:1/one.flac';
    const target = Duration(seconds: 34);
    late _PhoneDeck deck;
    late MusicPlayerHandler handler;
    late MusicPlayerController controller;
    late Completer<void> arrived;

    setUp(() async {
      deck = _PhoneDeck();
      arrived = Completer<void>();
      var created = 0;
      final runtime = _runtime(
        isMacOS: false,
        createDeck: (_) => created++ == 0 ? deck : _Deck(),
        resolveNetworkSource: (_) async => url,
      );
      runtime.streamWhileArriving(
        '/received/one.flac',
        url: url,
        done: arrived.future,
      );
      controller = MusicPlayerController(runtime: runtime);
      handler = await runtime.initialize();
      await handler.setQueueAndPlay([phone]);
      expect(deck.sources, ['arriving $url']);
    });

    tearDown(() => arrived.complete());

    Future<void> report(Duration position) async {
      deck.position = position;
      deck.positionEvents.add(position);
      await _settle();
    }

    test('the lyric clock waits for progress, not a seek echo', () async {
      await handler.seek(target);
      await report(target);
      await report(Duration.zero);
      await report(target);
      final waiting = handler.playbackState.value;
      expect(waiting.playing, isTrue);
      expect(waiting.processingState, AudioProcessingState.buffering);
      expect(waiting.position, target);
      expect(deck.wanted!(), isTrue);

      const actual = Duration(seconds: 34, milliseconds: 90);
      await report(actual);
      final playing = handler.playbackState.value;
      expect(playing.processingState, AudioProcessingState.ready);
      expect(playing.updatePosition, actual);
    });

    test('a pending decoder seek ignores ticks until it returns', () async {
      final started = Completer<void>();
      final finish = Completer<void>();
      deck.beforeSeek = () {
        started.complete();
        return finish.future;
      };
      final seek = handler.seek(target);
      await started.future;
      await report(const Duration(seconds: 35));
      await report(const Duration(seconds: 36));
      expect(handler.playbackState.value.position, target);
      finish.complete();
      await seek;
      await report(const Duration(seconds: 33));
      await report(const Duration(milliseconds: 33200));
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(milliseconds: 33200),
      );
    });

    test('a refused seek returns to the previous position', () async {
      await report(const Duration(seconds: 8));
      deck.beforeSeek = () async => throw StateError('Cannot seek');
      await expectLater(handler.seek(target), throwsStateError);
      final state = handler.playbackState.value;
      expect(state.processingState, AudioProcessingState.ready);
      expect(state.position.inSeconds, 8);
    });

    test(
      'a millisecond-rounded echo after a stale tick is still waiting',
      () async {
        final precise = target + const Duration(microseconds: 350);
        await report(const Duration(seconds: 33));
        await handler.seek(precise);
        await report(const Duration(milliseconds: 33200));
        await report(target);
        expect(handler.playbackState.value.position, precise);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.buffering,
        );
        await report(const Duration(milliseconds: 34073));
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.ready,
        );
      },
    );

    test('a short rewind ignores a cached pre-seek position', () async {
      const old = Duration(milliseconds: 34500);
      await report(old);
      await handler.seek(target);
      await report(old);
      await report(old);
      expect(handler.playbackState.value.position, target);
      await report(const Duration(milliseconds: 34100));
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
    });

    test(
      'a rewind replaces a pending seek and ignores its late tick',
      () async {
        const rewind = Duration(seconds: 4);
        await handler.seek(target);
        await handler.seek(rewind);
        await report(target);
        await report(rewind);
        expect(handler.playbackState.value.position, rewind);
        await report(const Duration(milliseconds: 4200));
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.ready,
        );
        expect(
          handler.playbackState.value.updatePosition,
          const Duration(milliseconds: 4200),
        );
      },
    );

    test(
      'pause, resume and switching to a local file keep their clocks',
      () async {
        await handler.seek(target);
        await controller.togglePlayPause(true);
        expect(handler.playbackState.value.playing, isFalse);
        expect(handler.playbackState.value.position, target);
        await controller.togglePlayPause(false);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.buffering,
        );
        await handler.setQueueAndPlay([_track]);
        await handler.seek(const Duration(seconds: 9));
        final local = handler.playbackState.value;
        expect(local.processingState, AudioProcessingState.ready);
        expect(local.updatePosition, const Duration(seconds: 9));
      },
    );
  });

  test('Link stream seek also waits after a native gapless handoff', () async {
    const url = 'http://127.0.0.1:1/next.flac';
    const phone = PlayableMedia(
      id: 'phone-song',
      source: '/received/next.flac',
      title: 'From a phone',
      artist: 'Artist',
      duration: Duration(seconds: 60),
    );
    final transfer = Completer<void>();
    addTearDown(() => transfer.complete());
    final deck = _QueuedDeck();
    final runtime = _runtime(
      settings: const AppSettings(autoMix: false, gaplessPlayback: true),
      createDeck: (_) => deck,
      isMacOS: false,
    );
    runtime.streamWhileArriving(phone.source, url: url, done: transfer.future);
    final handler = await runtime.initialize();
    await handler.setQueueAndPlay([_track, phone]);
    deck.positionEvents.add(const Duration(seconds: 45));
    await until(() => deck.nextSource == url);
    deck.advance();
    await until(() => handler.mediaItem.value?.id == phone.id);
    const target = Duration(seconds: 36);
    await handler.seek(target);
    deck.positionEvents.add(target);
    await _settle();
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.buffering,
    );
    deck.positionEvents.add(const Duration(milliseconds: 36100));
    await until(
      () =>
          handler.playbackState.value.processingState ==
          AudioProcessingState.ready,
    );
    expect(handler.playbackState.value.updatePosition.inMilliseconds, 36100);
  });

  group('Link precise seek on macOS', () {
    const url = 'http://127.0.0.1:1/song.flac';
    const path = '/received/song.flac';
    const phone = PlayableMedia(
      id: 'phone-song',
      source: 'network://example-phone/song.flac',
      title: 'Phone song',
      artist: 'Artist',
    );
    const target = Duration(seconds: 47);
    late _IndexingDeck deck;
    late MusicPlayerHandler handler;
    late Completer<void> transfer;

    setUp(() async {
      deck = _IndexingDeck();
      transfer = Completer<void>();
      final runtime = _runtime(
        createDeck: (_) => ExclusiveOutputDeck(
          shared: deck,
          createExclusive: () => _Deck(),
          exclusiveAvailable: () => false,
        ),
        isMacOS: true,
        resolveNetworkSource: (_) async => url,
      );
      runtime.streamWhileArriving(path, url: url, done: transfer.future);
      handler = await runtime.initialize();
      await handler.setQueueAndPlay([phone]);
      expect(deck.sources, ['arriving $url']);
    });

    tearDown(() {
      if (!transfer.isCompleted) transfer.complete();
    });

    test(
      'opens the indexed file only once, at the latest requested time',
      () async {
        await handler.seek(const Duration(seconds: 20));
        await handler.seek(target);
        expect(deck.state, PlaybackDeckState.paused);
        expect(deck.position, Duration.zero);
        expect(handler.playbackState.value.position, target);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.buffering,
        );
        transfer.complete();
        await until(
          () =>
              deck.position == target &&
              deck.state == PlaybackDeckState.playing,
        );
        expect(deck.sources, ['arriving $url', path]);
        deck.positions.add(const Duration(milliseconds: 47200));
        await _settle();
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.ready,
        );
        await handler.seek(const Duration(seconds: 12));
        expect(deck.position, const Duration(seconds: 12));
        expect(deck.sources, hasLength(2));
      },
    );

    test(
      'a pause during transfer survives the change to local playback',
      () async {
        await handler.seek(target);
        await handler.pause();
        expect(handler.playbackState.value.playing, isFalse);
        transfer.complete();
        await until(() => deck.position == target);
        expect(deck.sources.last, path);
        expect(deck.state, isNot(PlaybackDeckState.playing));
        expect(handler.playbackState.value.playing, isFalse);
        await handler.play();
        expect(deck.state, PlaybackDeckState.playing);
        expect(deck.sources, hasLength(2));
      },
    );

    test(
      'a transfer that ended before the first seek still uses its local file',
      () async {
        transfer.complete();
        await _settle();
        expect(deck.sources, ['arriving $url']);
        await handler.seek(target);
        await _settle();
        expect(deck.sources.last, path);
        expect(deck.position, target);
      },
    );

    test('a late file cannot take over the next song', () async {
      await handler.seek(target);
      await handler.setQueueAndPlay([_track]);
      transfer.complete();
      await _settle();
      expect(deck.sources, ['arriving $url', _track.source]);
      expect(handler.mediaItem.value?.id, _track.id);
    });

    test('a pause while indexing prevents a burst of the new audio', () async {
      final indexing = deck.indexing = Completer<void>();
      await handler.seek(target);
      transfer.complete();
      await until(() => deck.sources.last == path);
      final paused = handler.pause();
      await _settle();
      indexing.complete();
      await paused;
      expect(deck.played, ['arriving $url']);
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.position, target);
    });

    test(
      'a broken transfer releases buffering and accepts a new song',
      () async {
        await handler.seek(target);
        transfer.completeError(const LinkUploadBrokeOff('unavailable'));
        await until(
          () =>
              handler.playbackState.value.processingState !=
              AudioProcessingState.buffering,
        );
        expect(handler.playbackState.value.playing, isFalse);
        expect(deck.sources, ['arriving $url']);
        await handler.setQueueAndPlay([_track]);
        expect(deck.sources.last, _track.source);
        expect(handler.playbackState.value.playing, isTrue);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.ready,
        );
      },
    );
  });

  test(
    'Link stream seek waits on a real HTTP range from an arriving file',
    () async {
      final dir = await Directory.systemTemp.createTemp('link_seek_');
      addTearDown(() => dir.delete(recursive: true));
      const name = '0123456789abcdef0123456789abcdef.flac';
      final part = File('${dir.path}/.$name.1a2b3c.part');
      await part.writeAsBytes(List.filled(400, 0));
      final engine = FakeMpvEngine();
      final deck = MediaKitPlaybackDeck(playerId: 'phone', engine: engine);
      late final LinkArrival arrival;
      final runtime = _runtime(
        createDeck: (_) => deck,
        isMacOS: false,
        resolveNetworkSource: (_) async => arrival.url,
      );
      final files = LinkArrivingFiles(
        register: runtime.streamWhileArriving,
        poll: const Duration(milliseconds: 5),
      );
      addTearDown(files.close);
      arrival = (await files.expect(dir.path, name, 1000))!;
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([
        const PlayableMedia(
          id: 'phone-song',
          source: 'network://example-phone/$name',
          title: 'Phone song',
          artist: 'Artist',
          duration: Duration(seconds: 90),
        ),
      ]);
      expect(engine.calls, contains(equals(['open', arrival.url])));

      const target = Duration(seconds: 54);
      await handler.seek(target);
      final http = HttpOverrides.runWithHttpOverrides(
        HttpClient.new,
        _LoopbackHttp(),
      );
      addTearDown(() => http.close(force: true));
      final request = await http.getUrl(Uri.parse(arrival.url));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=900-');
      final pending = request.close();
      // Wait for two real position polls after the engine echoed the target.
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(handler.playbackState.value.position, target);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.buffering,
      );
      await part.writeAsBytes(List.filled(600, 1), mode: FileMode.append);
      await part.rename(arrival.path);
      final response = await pending;
      expect(response.statusCode, HttpStatus.partialContent);
      expect(
        await response.expand((chunk) => chunk).toList(),
        List.filled(100, 1),
      );
      await arrival.done;
      expect(handler.playbackState.value.position, target);
      engine.position = const Duration(milliseconds: 54100);
      await until(
        () =>
            handler.playbackState.value.processingState ==
            AudioProcessingState.ready,
      );
      expect(handler.playbackState.value.updatePosition, engine.position);
    },
  );

  test('a file still arriving plays from its stream until whole', () async {
    final decks = <_Deck>[];
    final runtime = _runtime(decks: decks);
    final handler = await runtime.initialize();
    final arrived = Completer<void>();
    runtime.streamWhileArriving(
      '/one.flac',
      url: 'http://127.0.0.1:1/one.flac',
      done: arrived.future,
    );
    await handler.setQueueAndPlay([_track]);
    // Marked, so AVPlayer starts it without reading to its unwritten end.
    expect(decks.single.sources, ['arriving http://127.0.0.1:1/one.flac']);

    arrived.complete();
    await _settle();
    expect(runtime.arrivingFile('/one.flac'), isNull);
    await handler.skipToQueueItem(0);
    expect(decks.single.sources.last, '/one.flac');
  });

  test(
    'a received file that is gone plays as the phone sends it again',
    () async {
      final decks = <_Deck>[];
      final arrived = Completer<void>();
      late final MusicPlayerRuntime runtime;
      runtime = _runtime(
        decks: decks,
        recoverMissingFile: (path) async {
          // Fetching it again streams it as a phone song arriving does.
          runtime.streamWhileArriving(
            path,
            url: 'http://127.0.0.1:1/one.flac',
            done: arrived.future,
          );
          return 'http://127.0.0.1:1/one.flac';
        },
      );
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      expect(decks.single.sources, ['arriving http://127.0.0.1:1/one.flac']);
      expect(handler.playbackState.value.playing, isTrue);
      arrived.complete();
    },
  );

  test('a gone file no phone can send fails as unavailable', () async {
    final decks = <_Deck>[];
    final runtime = _runtime(
      decks: decks,
      recoverMissingFile: (_) async =>
          throw const LinkException('unavailable', 'No phone is connected'),
    );
    final handler = await runtime.initialize();
    await handler.setQueueAndPlay([_track]);
    expect(decks.single.sources, isEmpty);
    expect(
      handler.playbackState.value.errorMessage,
      contains('Audio file is unavailable'),
    );
  });

  test('learning follows the kind of output music plays on', () async {
    // ignore: experimental_member_use
    AudioDevice output(String id, AudioDeviceType type) =>
        // ignore: experimental_member_use
        AudioDevice(
          id: id,
          name: id,
          isInput: false,
          isOutput: true,
          type: type,
        );
    // ignore: experimental_member_use
    final speaker = output('speaker', AudioDeviceType.builtInSpeaker);
    // ignore: experimental_member_use
    final headset = output('headset', AudioDeviceType.bluetoothA2dp);
    final session = _Session()..devices = {speaker, headset};
    final learning = AutoplayPersonalization(
      load: () async => null,
      save: (_) async {},
    );
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        autoplayPersonalization: true,
      ),
      session: session,
      createPersonalization: () => learning,
    );
    await runtime.initialize();
    await _settle();
    expect(learning.output, AutoplayOutput.bluetooth);
    session.route({speaker});
    await _settle();
    await _settle();
    expect(learning.output, AutoplayOutput.speaker);
    // A remote device playing in this one's place.
    await runtime.showRemote(_FakeRemote());
    expect(learning.output, AutoplayOutput.remote);
    runtime.soundsBesideRemote = true;
    expect(learning.output, AutoplayOutput.speaker);
    runtime.soundsBesideRemote = false;
    await runtime.showRemote(null);
    expect(learning.output, AutoplayOutput.speaker);
    // Learning off: the outputs are no longer read.
    runtime.configure(
      const AppSettings(pauseOnMute: false, autoplayPersonalization: false),
    );
    await _settle();
    expect(learning.output, AutoplayOutput.unknown);
  });

  group('resume when headphones reconnect', () {
    // ignore: experimental_member_use
    final car = AudioDevice(
      id: 'car',
      name: 'Car',
      isInput: false,
      isOutput: true,
      // ignore: experimental_member_use
      type: AudioDeviceType.bluetoothA2dp,
    );

    Future<(MusicPlayerHandler, _Session, List<_Deck>)> start({
      String mode = 'after_disconnect',
    }) async {
      final session = _Session()..devices = {car};
      final decks = <_Deck>[];
      final handler = await _runtime(
        settings: AppSettings(pauseOnMute: false, headphoneResume: mode),
        session: session,
        decks: decks,
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      await _settle();
      return (handler, session, decks);
    }

    Future<void> unplug(_Session session) async {
      session.noisy.add(null);
      session.route({});
      await _settle();
      await _settle();
    }

    test('a route-loss pause resumes when the output returns', () async {
      final (handler, session, decks) = await start();
      await unplug(session);
      expect(decks.single.state, PlaybackDeckState.paused);
      session.route({car});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.playing);
      expect(handler.playbackState.value.playing, isTrue);
    });

    test('a pause after the unplug keeps it paused', () async {
      final (handler, session, decks) = await start();
      await unplug(session);
      await handler.pause();
      session.route({car});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.paused);
    });

    test('a song paused before the unplug stays paused', () async {
      final (handler, session, decks) = await start();
      await handler.pause();
      await unplug(session);
      session.route({car});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.paused);
    });

    test('off: the output returning leaves it paused', () async {
      final (_, session, decks) = await start(mode: 'off');
      await unplug(session);
      session.route({car});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.paused);
    });

    test('Always still resumes a song the user paused', () async {
      final (handler, session, decks) = await start(mode: 'always');
      await handler.pause();
      session.route({});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.paused);
      session.route({car});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.playing);
    });

    test('Always pauses on disconnect and resumes on connect', () async {
      final (_, session, decks) = await start(mode: 'always');
      session.route({});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.paused);
      session.route({car});
      await _settle();
      await _settle();
      expect(decks.single.state, PlaybackDeckState.playing);
    });

    group('Android TV behaves like a phone', () {
      setUp(() => debugAndroidTvOverride = true);
      tearDown(() => debugAndroidTvOverride = null);

      test('Reconnect resumes a route-loss pause', () async {
        final (_, session, decks) = await start();
        await unplug(session);
        expect(decks.single.state, PlaybackDeckState.paused);
        session.route({car});
        await _settle();
        await _settle();
        expect(decks.single.state, PlaybackDeckState.playing);
      });

      test('Reconnect leaves a user pause paused', () async {
        final (handler, session, decks) = await start();
        await handler.pause();
        await unplug(session);
        session.route({car});
        await _settle();
        await _settle();
        expect(decks.single.state, PlaybackDeckState.paused);
      });

      test('Always resumes a song the user paused', () async {
        final (handler, session, decks) = await start(mode: 'always');
        await handler.pause();
        session.route({});
        await _settle();
        session.route({car});
        await _settle();
        await _settle();
        expect(decks.single.state, PlaybackDeckState.playing);
      });

      test('Off leaves it paused', () async {
        final (_, session, decks) = await start(mode: 'off');
        await unplug(session);
        session.route({car});
        await _settle();
        await _settle();
        expect(decks.single.state, PlaybackDeckState.paused);
      });
    });
  });

  group('a DAC that Direct USB takes and hands back', () {
    // Android gives the DAC a new id each time it returns.
    // ignore: experimental_member_use
    AudioDevice dac(String id) => AudioDevice(
      id: id,
      name: 'DAC',
      isInput: false,
      isOutput: true,
      // ignore: experimental_member_use
      type: AudioDeviceType.usbAudio,
    );
    final owner = Object();
    tearDown(directUsbHandover.reset);

    Future<(MusicPlayerHandler, _Session, _Deck)> start(String mode) async {
      final session = _Session()..devices = {dac('dac-1')};
      final decks = <_Deck>[];
      final handler = await _runtime(
        settings: AppSettings(pauseOnMute: false, headphoneResume: mode),
        session: session,
        decks: decks,
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      await _settle();
      return (handler, session, decks.single);
    }

    Future<void> route(_Session session, Set<AudioDevice> devices) async {
      session.route(devices);
      await _settle();
      await _settle();
    }

    test('Always: taking it plays on, and a pause stays paused when it '
        'comes back', () async {
      final (handler, session, deck) = await start('always');
      directUsbHandover.claim(owner);
      await route(session, {});
      expect(deck.state, PlaybackDeckState.playing);
      await handler.pause();
      directUsbHandover.release(owner);
      await route(session, {dac('dac-2')});
      expect(deck.state, PlaybackDeckState.paused);
      expect(handler.playbackState.value.playing, isFalse);
    });

    test('Always: a real unplug still pauses', () async {
      final (handler, session, deck) = await start('always');
      await route(session, {});
      expect(deck.state, PlaybackDeckState.paused);
      expect(handler.playbackState.value.playing, isFalse);
    });

    test('Reconnect: an unplug report while it is taken is ignored, so '
        'nothing resumes later', () async {
      await VirtualTime().run(() async {
        final (handler, session, deck) = await start('after_disconnect');
        directUsbHandover.claim(owner);
        session.noisy.add(null);
        await route(session, {});
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(deck.state, PlaybackDeckState.playing);
        // The load opens its Direct USB output.
        deck.isDirect = true;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(deck.state, PlaybackDeckState.playing);
        expect(handler.playbackState.value.playing, isTrue);
        await handler.pause();
        directUsbHandover.release(owner);
        await route(session, {dac('dac-2')});
        expect(deck.state, PlaybackDeckState.paused);
      });
    });

    test('an unplug report while it is taken pauses when the load ends '
        'without Direct USB', () async {
      await VirtualTime().run(() async {
        final (handler, session, deck) = await start('after_disconnect');
        directUsbHandover.claim(owner);
        session.noisy.add(null);
        await _settle();
        // The DAC really left: the load gives up on Direct USB.
        directUsbHandover.release(owner);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(deck.state, PlaybackDeckState.paused);
        expect(handler.playbackState.value.playing, isFalse);
      });
    });

    test('an unplug report pauses when Direct USB holds nothing', () async {
      final (handler, session, deck) = await start('after_disconnect');
      session.noisy.add(null);
      await route(session, {});
      expect(deck.state, PlaybackDeckState.paused);
      expect(handler.playbackState.value.playing, isFalse);
    });
  });

  group('Android background playback', () {
    const cut = Duration(seconds: 12);
    late VirtualTime time;
    late _BackgroundDeck deck;
    late _Session session;
    late MusicPlayerHandler handler;
    Future<bool> Function()? callCheck;

    setUp(() async {
      time = VirtualTime();
      final clock = autoMixStopwatch;
      autoMixStopwatch = time.stopwatch;
      addTearDown(() => autoMixStopwatch = clock);
      deck = _BackgroundDeck();
      session = _Session();
      callCheck = null;
      handler = await _runtime(
        isAndroid: true,
        session: session,
        createDeck: (_) => deck,
        callActive: () => callCheck?.call() ?? Future.value(false),
        resolveNetworkSource: (_) async => 'http://127.0.0.1:1/track.flac',
        readNetworkMetadata: (_) async => {},
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      await _settle();
      session.activations.clear();
    });

    Future<void> tick(Duration position, {int count = 1}) async {
      for (var i = 0; i < count; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        deck.position = position;
        deck.positions.add(position);
        await _settle();
      }
    }

    test('a frozen local track recovers in place with the screen off', () {
      return time.run(() async {
        final states = <bool>[];
        final sub = handler.playbackState.listen((s) => states.add(s.playing));
        addTearDown(sub.cancel);
        handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
        handler.didChangeAppLifecycleState(AppLifecycleState.hidden);
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tick(cut, count: 6);
        expect(deck.plays, 2);
        expect(deck.position, cut);
        expect(deck.sources, [_track.source]);
        expect(session.activations, isEmpty);
        expect(states, everyElement(isTrue));
        await tick(const Duration(seconds: 13));
        expect(handler.playbackState.value.updatePosition.inSeconds, 13);
      });
    });

    test('a quick notification switch still checks a frozen player', () {
      return time.run(() async {
        handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
        handler.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tick(cut, count: 6);
        expect(deck.plays, 2);
      });
    });

    test('monitoring ends after a normal return to the foreground', () {
      return time.run(() async {
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        handler.didChangeAppLifecycleState(AppLifecycleState.resumed);
        for (var second = 0; second < 10; second++) {
          await tick(Duration(seconds: second));
        }
        await tick(cut, count: 6);
        expect(deck.plays, 1);
      });
    });

    test(
      'progress, foreground playback and a backward seek are left alone',
      () {
        return time.run(() async {
          await tick(cut, count: 7);
          handler.didChangeAppLifecycleState(AppLifecycleState.paused);
          for (var second = 13; second < 22; second++) {
            await tick(Duration(seconds: second));
          }
          await tick(const Duration(seconds: 21), count: 2);
          await handler.seek(cut);
          await tick(cut, count: 2);
          await tick(const Duration(seconds: 13));
          expect(deck.plays, 1);
          expect(handler.playbackState.value.playing, isTrue);
        });
      },
    );

    test('a manual pause wins even while recovery is pausing the deck', () {
      return time.run(() async {
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        final release = Completer<void>();
        deck.duringPause = () => release.future;
        await tick(cut, count: 6);
        expect(deck.state, PlaybackDeckState.paused);
        final pause = handler.pause();
        release.complete();
        await pause;
        expect(deck.plays, 1);
        expect(handler.playbackState.value.playing, isFalse);
      });
    });

    test('a genuine loss of audio focus stays paused', () {
      return time.run(() async {
        handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
        await tick(cut, count: 3);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await tick(cut, count: 7);
        expect(deck.plays, 1);
        expect(handler.playbackState.value.playing, isFalse);
      });
    });

    test('an unplug during a pending check cancels recovery', () {
      return time.run(() async {
        final check = Completer<bool>();
        callCheck = () => check.future;
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tick(cut, count: 6);
        session.noisy.add(null);
        await _settle();
        check.complete(false);
        await _settle();
        expect(deck.plays, 1);
        expect(handler.playbackState.value.playing, isFalse);
      });
    });

    test('the engine can move before its next position event', () {
      return time.run(() async {
        final check = Completer<bool>();
        callCheck = () => check.future;
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tick(cut, count: 6);
        deck.position = const Duration(seconds: 13);
        check.complete(false);
        await _settle();
        expect(deck.plays, 1);
        expect(handler.playbackState.value.playing, isTrue);
      });
    });

    test('a call without a focus event never gets an automatic restart', () {
      return time.run(() async {
        callCheck = () async => true;
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tick(cut, count: 7);
        expect(deck.plays, 1);
        expect(handler.playbackState.value.playing, isFalse);
        expect(handler.playbackState.value.position, cut);
      });
    });

    test('a buffering network song never gets a forced restart', () {
      return time.run(() async {
        await handler.setQueueAndPlay([
          const PlayableMedia(
            id: 'remote',
            source: 'network://example/track.flac',
            title: 'Remote',
            artist: 'Artist',
          ),
        ]);
        expect(deck.sources.last, 'stream http://127.0.0.1:1/track.flac');
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tick(cut, count: 15);
        expect(deck.plays, 2);
        expect(handler.playbackState.value.playing, isTrue);
      });
    });

    test('direct output and the end of a track never trigger a restart', () {
      return time.run(() async {
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        deck.isDirect = true;
        await tick(cut, count: 8);
        deck.isDirect = false;
        await tick(const Duration(milliseconds: 59990), count: 8);
        expect(deck.plays, 1);
      });
    });

    test('a persistent stall cannot loop or leave the clock running', () {
      return time.run(() async {
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await tick(cut, count: 6);
        const drained = Duration(milliseconds: 12010);
        await tick(drained, count: 17);
        expect(deck.plays, 2);
        expect(handler.playbackState.value.playing, isFalse);
        expect(handler.playbackState.value.position, drained);
        expect(deck.sources, [_track.source]);
      });
    });
  });

  test('Android claims media buttons only after gaining focus', () async {
    final session = _Session()..focusGranted = false;
    final claims = <List<bool>>[];
    final handler = await _runtime(
      session: session,
      isAndroid: true,
      onMediaButtonClaim: () => claims.add([...session.activations]),
    ).initialize();

    await handler.setQueueAndPlay([_track], startPaused: true);
    await handler.setQueueAndPlay([_track]);
    expect(claims, isEmpty);
    expect(handler.playbackState.value.playing, isFalse);

    session.focusGranted = true;
    session.activations.clear();
    await handler.play();
    await handler.pause();
    await handler.play();
    expect(claims, [
      [true],
      [true, true],
    ]);
  });

  test('Android Play during a transient loss asks for fresh focus', () async {
    final session = _Session();
    final handler = await _runtime(
      session: session,
      isAndroid: true,
    ).initialize();
    await handler.setQueueAndPlay([_track]);
    await handler.pause();
    session.interruptions.add(
      AudioInterruptionEvent(true, AudioInterruptionType.pause),
    );
    await _settle();
    session.activations.clear();
    await handler.click();
    expect(session.activations, [false, true]);
    expect(handler.playbackState.value.playing, isTrue);
    await handler.pause();
    session.activations.clear();
    await handler.play();
    expect(session.activations, [true]);
  });

  test('denied or failed audio focus cannot resume a paused source', () async {
    final session = _Session();
    final decks = <_Deck>[];
    final handler = await _runtime(session: session, decks: decks).initialize();
    await handler.setQueueAndPlay([_track]);
    await handler.pause();
    session.focusGranted = false;
    await handler.play();
    expect(decks.single.state, PlaybackDeckState.paused);
    expect(handler.playbackState.value.playing, isFalse);

    session.activationError = PlatformException(code: 'focus-unavailable');
    await handler.play();
    expect(decks.single.state, PlaybackDeckState.paused);
    expect(handler.playbackState.value.playing, isFalse);

    session.activationError = null;
    session.focusGranted = true;
    await handler.play();
    expect(decks.single.state, PlaybackDeckState.playing);
    expect(handler.playbackState.value.playing, isTrue);
  });

  test(
    'Android awaits foreground service acknowledgement before resuming',
    () async {
      final session = _Session();
      final decks = <_Deck>[];
      Completer<void>? promotion;
      final handler = await _runtime(
        session: session,
        decks: decks,
        isAndroid: true,
        synchronizePlaybackState: () async => promotion?.future,
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      await handler.pause();
      session.activations.clear();
      promotion = Completer<void>();
      final resume = handler.play();
      await _settle();
      expect(session.activations, isEmpty);
      expect(decks.single.state, PlaybackDeckState.paused);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.loading,
      );
      promotion.complete();
      await resume;
      expect(session.activations, [true]);
      expect(decks.single.state, PlaybackDeckState.playing);

      session.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await _settle();
      expect(decks.single.state, PlaybackDeckState.paused);
      session.activations.clear();
      promotion = Completer<void>();
      session.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await _settle();
      expect(session.activations, isEmpty);
      expect(decks.single.state, PlaybackDeckState.paused);
      promotion.complete();
      await _settle();
      expect(session.activations, [true]);
      expect(decks.single.state, PlaybackDeckState.playing);
    },
  );

  group('Direct USB handback', () {
    const settings = AppSettings(
      pauseOnMute: false,
      usbBitPerfect: true,
      usbDirect: true,
    );
    const usb = MethodChannel('com.zarz.mornye/usb_pcm');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(usb, (call) async {
        calls.add(call.method);
        return null;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(usb, null);
      directUsbHandover.reset();
    });

    test(
      'a mixer fallback cannot bypass the software volume of a DAC',
      () async {
        addTearDown(() => usbAudioStatus.value = const UsbAudioStatus());
        messenger.setMockMethodCallHandler(usb, (call) async {
          calls.add(call.method);
          if (call.method == 'volumeProfile') {
            return {'deviceId': 13, 'access': false, 'software': true};
          }
          return null;
        });
        final deck = _Deck();
        final handler = await _runtime(
          settings: settings.copyWith(usbAllowFixedVolume: true),
          isAndroid: true,
          createDeck: (_) => deck,
        ).initialize();
        final folder = await Directory.systemTemp.createTemp('usb-fallback-');
        addTearDown(() => folder.delete(recursive: true));
        final local = await File('${folder.path}/track.flac').writeAsBytes([4]);
        for (final item in [
          PlayableMedia(
            id: 'file',
            source: local.path,
            title: 'Song',
            artist: 'Artist',
          ),
          const PlayableMedia(
            id: 'station',
            source: 'https://example.invalid/live',
            title: 'Station',
            artist: 'Radio',
            kind: MediaKind.radio,
          ),
        ]) {
          calls.clear();
          await handler.setQueueAndPlay([item]);
          expect(calls.where((call) => call == 'volumeProfile'), hasLength(1));
          expect(usbAudioStatus.value.reason, 'software_volume_failed');
          expect(deck.state, isNot(PlaybackDeckState.playing));
          expect(
            handler.playbackState.value.errorMessage,
            contains('software_volume_failed'),
          );
        }
      },
    );

    for (final paused in [false, true]) {
      test('clearing a ${paused ? 'paused' : 'playing'} task waits for '
          'the DAC before stopping the deck', () async {
        final deck = _UsbDeck();
        final handler = await _runtime(
          settings: settings.copyWith(stopWhenClearedFromRecents: true),
          isAndroid: true,
          createDeck: (_) => deck,
        ).initialize();
        await handler.setQueueAndPlay([_track]);
        deck.isDirect = true;
        directUsbHandover.claim(deck);
        if (paused) await handler.pause();

        final requested = Completer<void>();
        final released = Completer<void>();
        messenger.setMockMethodCallHandler(usb, (call) async {
          calls.add(call.method);
          if (call.method == 'endSession') {
            requested.complete();
            await released.future;
          }
          return null;
        });
        final removed = handler.onTaskRemoved();
        try {
          await requested.future.timeout(const Duration(seconds: 2));
          expect(directUsbHandover.holds, isTrue);
          expect(
            deck.state,
            paused ? PlaybackDeckState.paused : PlaybackDeckState.playing,
          );
        } finally {
          released.complete();
        }
        await removed;
        expect(calls.where((call) => call == 'endSession'), hasLength(1));
        expect(directUsbHandover.holds, isFalse);
        expect(deck.state, PlaybackDeckState.stopped);
      });
    }

    test('immediate resume reopens the song at its paused position', () async {
      final deck = _UsbDeck();
      final runtime = _runtime(
        settings: settings,
        isAndroid: true,
        createDeck: (_) => deck,
      );
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      expect(deck.outputOptions?['direct'], isTrue);
      deck.isDirect = true;
      directUsbHandover.claim(deck);
      await handler.pause();
      deck.position = const Duration(seconds: 17);
      final ended = Completer<void>();
      messenger.setMockMethodCallHandler(usb, (call) async {
        calls.add(call.method);
        if (call.method == 'endSession') await ended.future;
        return null;
      });
      runtime.configure(settings.copyWith(usbDirect: false));
      final resume = handler.play();
      await _settle();
      expect(deck.sources, hasLength(1));
      expect(deck.state, PlaybackDeckState.paused);
      ended.complete();
      await resume;

      expect(calls.where((call) => call == 'endSession'), hasLength(1));
      expect(directUsbHandover.holds, isFalse);
      expect(deck.sources, hasLength(2));
      expect(deck.outputOptions?['direct'], isFalse);
      expect(deck.outputOptions?['bitPerfect'], isTrue);
      expect(deck.position, const Duration(seconds: 17));
      expect(deck.state, PlaybackDeckState.playing);
      await handler.stop();
    });

    test(
      'screen lock keeps playing, disabling bit-perfect waits for Play',
      () async {
        final deck = _UsbDeck();
        final runtime = _runtime(
          settings: settings,
          isAndroid: true,
          createDeck: (_) => deck,
        );
        final handler = await runtime.initialize();
        await handler.setQueueAndPlay([_track]);
        deck.isDirect = true;
        directUsbHandover.claim(deck);
        handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
        handler.didChangeAppLifecycleState(AppLifecycleState.hidden);
        handler.didChangeAppLifecycleState(AppLifecycleState.paused);
        await _settle();
        expect(deck.state, PlaybackDeckState.playing);
        expect(calls, isNot(contains('endSession')));

        handler.didChangeAppLifecycleState(AppLifecycleState.resumed);
        final states = <AudioProcessingState>[];
        final subscription = handler.playbackState.listen(
          (state) => states.add(state.processingState),
        );
        runtime.configure(settings.copyWith(usbBitPerfect: false));
        await _settle();
        await subscription.cancel();
        expect(states, isNot(contains(AudioProcessingState.idle)));
        expect(calls, contains('endSession'));
        expect(handler.playbackState.value.playing, isFalse);
        expect(deck.sources, hasLength(1));
        await handler.play();
        expect(deck.outputOptions?['bitPerfect'], isFalse);
        expect(deck.state, PlaybackDeckState.playing);
        await handler.stop();
      },
    );

    test('leaves a song already playing through Android alone', () async {
      final decks = <_Deck>[];
      final runtime = _runtime(
        settings: settings,
        isAndroid: true,
        decks: decks,
      );
      final handler = await runtime.initialize();
      await handler.setQueueAndPlay([_track]);
      runtime.configure(settings.copyWith(usbDirect: false));
      await _settle();
      expect(decks.single.state, PlaybackDeckState.playing);
      expect(calls, isNot(contains('endSession')));
      await handler.stop();
    });
  });

  group('another app taking focus while Direct USB plays', () {
    const active = UsbAudioStatus(reason: 'active', driver: 'usb_direct');
    tearDown(() => usbAudioStatus.value = const UsbAudioStatus());

    Future<(MusicPlayerHandler, _Deck)> playing(
      _Session session,
      Future<bool> Function() callActive,
    ) async {
      final decks = <_Deck>[];
      final handler = await _runtime(
        session: session,
        decks: decks,
        callActive: callActive,
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      decks.single.isDirect = true;
      usbAudioStatus.value = active;
      return (handler, decks.single);
    }

    test('keeps playing, and a paused song still pauses', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        var asked = 0;
        final (handler, deck) = await playing(session, () async {
          asked++;
          return false;
        });
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(deck.state, PlaybackDeckState.playing);
        expect(handler.playbackState.value.playing, isTrue);
        expect(asked, 2);

        usbAudioStatus.value = const UsbAudioStatus(reason: 'unsupported');
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await _settle();
        expect(deck.state, PlaybackDeckState.paused);
      });
    });

    test('an unplug report keeps playing while Direct USB holds the DAC, '
        'and pauses any other output', () async {
      final session = _Session();
      final (handler, deck) = await playing(session, () async => false);
      // Taking the DAC from Android can itself raise the report.
      session.noisy.add(null);
      await _settle();
      expect(deck.state, PlaybackDeckState.playing);
      expect(handler.playbackState.value.playing, isTrue);

      usbAudioStatus.value = const UsbAudioStatus(reason: 'unsupported');
      session.noisy.add(null);
      await _settle();
      expect(deck.state, PlaybackDeckState.paused);
      expect(handler.playbackState.value.playing, isFalse);
    });

    test('a call that starts a second later pauses and resumes', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        var asked = 0;
        final (handler, deck) = await playing(session, () async => ++asked > 1);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await _settle();
        expect(deck.state, PlaybackDeckState.playing);
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(deck.state, PlaybackDeckState.paused);
        expect(handler.playbackState.value.playing, isFalse);

        session.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await _settle();
        expect(deck.state, PlaybackDeckState.playing);
      });
    });
  });

  group('calls on Android', () {
    Future<(MusicPlayerHandler, List<_Deck>)> playing(
      _Session session,
      Future<bool> Function() callActive,
    ) async {
      final decks = <_Deck>[];
      final handler = await _runtime(
        session: session,
        decks: decks,
        isAndroid: true,
        callActive: callActive,
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      return (handler, decks);
    }

    test('a call that keeps focus resumes the music once it ends', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        var inCall = true;
        final (handler, decks) = await playing(session, () async => inCall);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        await Future<void>.delayed(const Duration(seconds: 5));
        expect(decks.single.state, PlaybackDeckState.paused);
        expect(handler.playbackState.value.playing, isFalse);

        inCall = false;
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(decks.single.state, PlaybackDeckState.playing);
        expect(handler.playbackState.value.playing, isTrue);
      });
    });

    test('focus lost for good without a call stays paused', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        final (handler, decks) = await playing(session, () async => false);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        await Future<void>.delayed(const Duration(seconds: 5));
        expect(decks.single.state, PlaybackDeckState.paused);
        expect(handler.playbackState.value.playing, isFalse);
      });
    });

    test('a pause during the call keeps the music paused after it', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        var inCall = true;
        final (handler, decks) = await playing(session, () async => inCall);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        await handler.pause();
        inCall = false;
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(decks.single.state, PlaybackDeckState.paused);
      });
    });

    test('focus back while still in call mode waits for its end', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        var inCall = true;
        final (handler, decks) = await playing(session, () async => inCall);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await _settle();
        session.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(decks.single.state, PlaybackDeckState.paused);

        inCall = false;
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(decks.single.state, PlaybackDeckState.playing);
        expect(handler.playbackState.value.playing, isTrue);
      });
    });

    test('a refused resume drops the request and tries again', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        var inCall = true;
        final (handler, decks) = await playing(session, () async => inCall);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        session.activations.clear();
        session.focusGranted = false;
        inCall = false;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        // Each refused request is dropped before the next one asks.
        expect(session.activations.take(2), [true, false]);
        expect(session.activations.last, isFalse);
        expect(decks.single.state, PlaybackDeckState.paused);

        session.focusGranted = true;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(session.activations.last, isTrue);
        expect(decks.single.state, PlaybackDeckState.playing);
        expect(handler.playbackState.value.playing, isTrue);
      });
    });

    test('a resume that does not move reloads the song in place', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        final (_, decks) = await playing(session, () async => false);
        final deck = decks.last;
        deck.position = const Duration(seconds: 23);
        final loads = deck.sources.length;
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await _settle();
        session.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(decks.expand((deck) => deck.sources), hasLength(loads + 1));
        expect(decks.last.position, const Duration(seconds: 23));
        expect(decks.last.state, PlaybackDeckState.playing);
      });
    });

    test('rewinding after audio focus returns does not reload the song', () {
      return VirtualTime().run(() async {
        final session = _Session();
        final (handler, decks) = await playing(session, () async => false);
        final deck = decks.single;
        deck.position = const Duration(seconds: 23);
        handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await _settle();
        session.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await _settle();
        await handler.seek(const Duration(seconds: 3));
        deck.position = const Duration(seconds: 4);
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(deck.sources, [_track.source]);
        expect(deck.state, PlaybackDeckState.playing);
      });
    });

    test('a resume that moves is left alone', () async {
      final time = VirtualTime();
      await time.run(() async {
        final session = _Session();
        final (_, decks) = await playing(session, () async => false);
        final deck = decks.single;
        final loads = deck.sources.length;
        session.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await _settle();
        session.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await _settle();
        deck.position = const Duration(seconds: 1);
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(decks, hasLength(1));
        expect(deck.sources, hasLength(loads));
        expect(deck.state, PlaybackDeckState.playing);
      });
    });
  });

  test('pause cancels a resume awaiting foreground promotion', () async {
    final session = _Session();
    final decks = <_Deck>[];
    Completer<void>? promotion;
    final handler = await _runtime(
      session: session,
      decks: decks,
      isAndroid: true,
      synchronizePlaybackState: () async => promotion?.future,
    ).initialize();
    await handler.setQueueAndPlay([_track]);
    await handler.pause();
    session.activations.clear();
    promotion = Completer<void>();
    final resume = handler.play();
    await _settle();
    final pause = handler.pause();
    promotion.complete();
    await Future.wait([resume, pause]);
    expect(session.activations, isEmpty);
    expect(decks.single.state, PlaybackDeckState.paused);
    expect(handler.playbackState.value.playing, isFalse);
  });

  test(
    'foreground promotion failure prevents audio focus and playback',
    () async {
      final session = _Session();
      final decks = <_Deck>[];
      final handler = await _runtime(
        session: session,
        decks: decks,
        isAndroid: true,
        synchronizePlaybackState: () async =>
            throw PlatformException(code: 'foreground-denied'),
      ).initialize();
      await handler.setQueueAndPlay([_track]);
      expect(session.activations, isEmpty);
      expect(decks.single.state, isNot(PlaybackDeckState.playing));
      expect(handler.playbackState.value.playing, isFalse);
    },
  );

  test(
    'iOS restores controls across unlock/background without changing track',
    () async {
      const channel = MethodChannel(
        'com.ryanheise.audio_service.client.methods',
      );
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => calls.add(call));
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final session = _Session();
      final runtime = _runtime(isIOS: true, session: session);
      final handler = await runtime.initialize();
      await _settle();
      handler.mediaItem.add(_item);
      final state = PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 17),
      );
      handler.playbackState.add(state);
      final configurations = session.configurations;
      for (final lifecycle in [
        AppLifecycleState.inactive,
        AppLifecycleState.paused,
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.paused,
      ]) {
        handler.didChangeAppLifecycleState(lifecycle);
        await _settle();
      }
      expect(session.configurations, configurations + 5);
      expect(session.activations, List.filled(5, true));
      expect(
        calls.map((call) => call.method),
        List.filled(5, 'refreshNowPlayingInfo'),
      );
      expect(handler.mediaItem.value, same(_item));
      expect(handler.playbackState.value, same(state));
    },
  );

  test(
    'iOS does not reclaim controls when paused, stopped or interrupted',
    () async {
      final session = _Session();
      final runtime = _runtime(isIOS: true, session: session);
      final handler = await runtime.initialize();
      await _settle();
      final configurations = session.configurations;
      await handler.restoreIosNowPlaying();
      handler.mediaItem.add(_item);
      handler.playbackState.add(
        PlaybackState(processingState: AudioProcessingState.ready),
      );
      await handler.restoreIosNowPlaying();
      handler.playbackState.add(PlaybackState(playing: true));
      await handler.restoreIosNowPlaying();
      expect(session.configurations, configurations);
      expect(session.activations, isEmpty);

      handler.playbackState.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
        ),
      );
      session.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await _settle();
      await handler.restoreIosNowPlaying();
      expect(session.activations, isEmpty);
      await handler.dispose();
      await handler.restoreIosNowPlaying();
      expect(session.activations, isEmpty);
    },
  );

  test(
    'iOS recovery cannot activate audio after a pause during configuration',
    () async {
      final session = _Session();
      final handler = await _runtime(
        isIOS: true,
        session: session,
      ).initialize();
      await _settle();
      handler.mediaItem.add(_item);
      handler.playbackState.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
        ),
      );
      session.configureBarrier = Completer<void>();
      final restore = handler.restoreIosNowPlaying();
      await _settle();
      await handler.pause();
      session.configureBarrier!.complete();
      await restore;
      expect(session.activations, isEmpty);
      expect(handler.playbackState.value.playing, isFalse);
    },
  );

  test(
    'muted start pauses and warns; explicit resume survives source reload',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'muted-playback-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/song.flac',
      ).writeAsString('audio');
      final volume = StreamController<double>.broadcast();
      addTearDown(volume.close);
      final runtime = _runtime(
        settings: const AppSettings(playerMode: 'internal', pauseOnMute: true),
        volumeChanges: volume.stream,
      );
      var warnings = 0;
      final notices = runtime.mutedPlaybackEvents.listen((_) => warnings++);
      addTearDown(notices.cancel);
      final handler = await runtime.initialize();
      volume.add(0);
      await _settle();
      await handler.setQueueAndPlay([
        PlayableMedia(
          id: 'muted',
          source: file.path,
          title: 'Muted',
          artist: '',
        ),
      ]);
      await _settle();
      await _settle();
      expect(handler.mediaItem.value?.id, 'muted');
      expect(handler.playbackState.value.playing, isFalse);
      expect(warnings, 1);

      await handler.play();
      await _settle();
      expect(handler.playbackState.value.playing, isTrue);
      volume.add(0);
      await _settle();
      expect(handler.playbackState.value.playing, isTrue);
      expect(warnings, 1);

      volume.add(0.5);
      await _settle();
      volume.add(0);
      await _settle();
      await _settle();
      expect(handler.playbackState.value.playing, isFalse);
      expect(warnings, 2);
      await handler.pause();
      volume.add(0.5);
      await _settle();
      expect(handler.playbackState.value.playing, isFalse);
    },
  );

  test(
    'position ticks skip listening updates while flushes retain time',
    () async {
      var elapsed = Duration.zero;
      final writes = <ListeningDelta>[];
      final recorder = _Recorder(
        write: (batch) async => writes.addAll(batch),
        elapsed: () => elapsed,
        now: () => DateTime(2026, 10, 1, 23, 59, 50).add(elapsed),
      );
      final handler = await _runtime(recorder: recorder).initialize();
      handler.mediaItem.add(_item);
      handler.playbackState.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
        ),
      );
      await _settle();
      final updates = recorder.updates;
      for (var tick = 1; tick <= 1200; tick++) {
        elapsed = Duration(milliseconds: tick * 500);
        handler.playbackState.add(
          handler.playbackState.value.copyWith(updatePosition: elapsed),
        );
        if (tick % 20 == 0) await recorder.flush();
      }
      await _settle();
      expect(recorder.updates, updates);
      expect(
        writes.fold<int>(0, (sum, delta) => sum + delta.milliseconds),
        600000,
      );
      expect(writes.fold<int>(0, (sum, delta) => sum + delta.plays), 1);
      expect(writes.first.day, '2026-10-01');
      expect(writes.first.milliseconds, 10000);
      expect(
        writes.skip(1).every((delta) => delta.day == '2026-10-02'),
        isTrue,
      );
    },
  );

  test(
    'listening transitions retain buffering, repeat and metadata semantics',
    () async {
      var elapsed = Duration.zero;
      final writes = <ListeningDelta>[];
      final recorder = _Recorder(
        write: (batch) async => writes.addAll(batch),
        elapsed: () => elapsed,
        now: () => DateTime(2026, 10, 1, 23, 59, 50).add(elapsed),
      );
      final handler = await _runtime(recorder: recorder).initialize();
      Future<void> state(bool playing, AudioProcessingState processing) async {
        handler.playbackState.add(
          handler.playbackState.value.copyWith(
            playing: playing,
            processingState: processing,
          ),
        );
        await _settle();
      }

      handler.mediaItem.add(_item);
      await state(true, AudioProcessingState.ready);
      elapsed += const Duration(seconds: 5);
      final beforeSeek = recorder.updates;
      handler.playbackState.add(
        handler.playbackState.value.copyWith(
          updatePosition: const Duration(minutes: 10),
        ),
      );
      await _settle();
      expect(recorder.updates, beforeSeek);
      await recorder.flush();
      await state(true, AudioProcessingState.buffering);
      elapsed += const Duration(seconds: 20);
      await state(false, AudioProcessingState.ready);
      await state(true, AudioProcessingState.ready);
      elapsed += const Duration(seconds: 25);
      await state(false, AudioProcessingState.ready);
      elapsed += const Duration(seconds: 10);
      await state(true, AudioProcessingState.ready);
      elapsed += const Duration(seconds: 10);
      await state(false, AudioProcessingState.ready);
      await state(false, AudioProcessingState.completed);
      await state(true, AudioProcessingState.ready);
      elapsed += const Duration(seconds: 35);
      await recorder.flush();
      final beforeMetadata = recorder.updates;
      handler.mediaItem.add(_item.copyWith(title: 'Revised', artist: 'Guest'));
      await _settle();
      expect(recorder.updates, beforeMetadata + 1);
      expect(recorder.latestTrack?.title, 'Revised');
      expect(recorder.latestTrack?.artist, 'Guest');
      recorder.setEnabled(false);
      elapsed += const Duration(seconds: 25);
      await recorder.flush();
      recorder.setEnabled(true);
      elapsed += const Duration(seconds: 5);
      await recorder.flush();
      handler.mediaItem.add(const MediaItem(id: 'two', title: 'Two'));
      await _settle();
      elapsed += const Duration(seconds: 10);
      await recorder.flush();
      final one = writes.where((delta) => delta.track.key == 'one').toList();
      expect(one.fold<int>(0, (sum, delta) => sum + delta.milliseconds), 80000);
      expect(one.fold<int>(0, (sum, delta) => sum + delta.plays), 2);
      expect(one.first.day, '2026-10-01');
      expect(one.first.milliseconds, 5000);
      expect(one.skip(1).every((delta) => delta.day == '2026-10-02'), isTrue);
      expect(writes.last.track.key, 'two');
      expect(writes.last.milliseconds, 10000);
      expect(writes.last.plays, 0);
    },
  );

  test('listening flushes run only while there is time to write', () async {
    final time = VirtualTime();
    final writes = <int>[];
    var failNext = false;
    final recorder = _Recorder(
      write: (batch) async {
        if (failNext) {
          failNext = false;
          throw StateError('database is locked');
        }
        writes.add(batch.fold(0, (sum, delta) => sum + delta.milliseconds));
      },
      elapsed: () => time.now,
      now: () => DateTime(2026, 10, 1, 12).add(time.now),
    );
    await time.run(() async {
      final handler = await _runtime(recorder: recorder).initialize();
      Future<void> wait(int seconds) =>
          Future<void>.delayed(Duration(seconds: seconds));
      Future<void> playing(bool value) async {
        handler.playbackState.add(
          handler.playbackState.value.copyWith(
            playing: value,
            processingState: AudioProcessingState.ready,
          ),
        );
        await _settle();
      }

      int written() => writes.fold(0, (sum, value) => sum + value);
      // The real time the test itself takes is played time as well.
      Matcher about(int seconds) => closeTo(seconds * 1000, 2000);

      handler.mediaItem.add(_item);
      await _settle();
      await wait(60);
      expect(recorder.flushes, 0);

      await playing(true);
      await wait(35);
      expect(writes, hasLength(3));
      await playing(false);
      // The next tick writes the last five seconds, then the timer stops.
      await wait(30);
      expect(written(), about(35));
      expect(writes, hasLength(4));
      final flushes = recorder.flushes;
      await wait(60);
      expect(recorder.flushes, flushes);

      // A failed write keeps the timer until a retry lands.
      await playing(true);
      await wait(5);
      failNext = true;
      await playing(false);
      await wait(10);
      expect(writes, hasLength(4));
      await wait(10);
      expect(writes, hasLength(5));
      expect(written(), about(40));
      final retried = recorder.flushes;
      await wait(60);
      expect(recorder.flushes, retried);
      await handler.dispose();
      expect(written(), about(40));
    });
  });

  test('a failed write by another caller is retried within 10 s', () async {
    final time = VirtualTime();
    final writes = <int>[];
    Completer<void>? hold;
    var calls = 0;
    final recorder = _Recorder(
      write: (batch) async {
        final call = ++calls;
        await hold?.future;
        if (call == 2) throw StateError('database is locked');
        writes.add(batch.fold(0, (sum, delta) => sum + delta.milliseconds));
      },
      elapsed: () => time.now,
      now: () => DateTime(2026, 10, 1, 12).add(time.now),
    );
    await time.run(() async {
      final handler = await _runtime(recorder: recorder).initialize();
      Future<void> wait(int seconds) =>
          Future<void>.delayed(Duration(seconds: seconds));
      Future<void> playing(bool value) async {
        handler.playbackState.add(
          handler.playbackState.value.copyWith(
            playing: value,
            processingState: AudioProcessingState.ready,
          ),
        );
        await _settle();
      }

      handler.mediaItem.add(_item);
      await playing(true);
      // The timer's write is still in flight when playback pauses and
      // another caller takes the last seconds; then that write fails.
      hold = Completer<void>();
      await wait(13);
      expect(calls, 1);
      await playing(false);
      unawaited(recorder.flush());
      final pending = hold!;
      hold = null;
      pending.complete();
      await wait(1);
      expect(writes, hasLength(1));
      expect(calls, 2);
      await wait(10);
      expect(writes, hasLength(2));
      expect(writes.last, closeTo(3000, 2000));
      await handler.dispose();
      expect(writes, hasLength(2));
    });
  });

  /// Plays [_track] on a [_TickingDeck] and sends [ticks] engine ticks on
  /// its interval, each reading the time played. [deliver] decides whether
  /// a tick reaches the handler. Returns the ticks the handler asked for,
  /// those it took longer than a quick platform reply to handle, those
  /// whose position it published or saved, and the time the ticks took.
  Future<
    ({
      Set<int> asked,
      Set<int> slow,
      List<int> published,
      Set<int> saved,
      Duration elapsed,
    })
  >
  tickPlayback(int ticks, {required bool Function(bool wanted) deliver}) async {
    final deck = _TickingDeck();
    final store = _PositionLog();
    var created = 0;
    final handler = await _runtime(
      createDeck: (_) => created++ == 0 ? deck : _Deck(),
      sessionDatabase: store,
    ).initialize();
    await handler.setQueueAndPlay([_track]);
    await _settle();
    final interval = deck.interval!;
    expect(interval, const Duration(milliseconds: 200));
    var tick = 0;
    final published = <int>[];
    var last = handler.playbackState.value.updatePosition;
    final subscription = handler.playbackState.listen((state) {
      if (state.updatePosition == last) return;
      last = state.updatePosition;
      published.add(tick);
    });
    final asked = <int>{};
    final slow = <int>{};
    final readAt = <int, int>{};
    final clock = Stopwatch()..start();
    for (tick = 1; tick <= ticks; tick++) {
      await Future<void>.delayed(interval);
      final askedAt = clock.elapsed;
      final wanted = deck.wanted?.call() ?? true;
      if (wanted) asked.add(tick);
      if (!deliver(wanted)) continue;
      deck.position = askedAt;
      readAt[deck.position.inMilliseconds] = tick;
      deck.positionEvents.add(deck.position);
      await _settle();
      if (clock.elapsed - askedAt > const Duration(milliseconds: 40)) {
        slow.add(tick);
      }
    }
    final elapsed = clock.elapsed;
    await subscription.cancel();
    return (
      asked: asked,
      slow: slow,
      published: published,
      saved: {for (final ms in store.positions) ?readAt[ms]},
      elapsed: elapsed,
    );
  }

  /// The most queries [elapsed] of ticks may make: the first tick, one per
  /// save, and per publish (at least 450 ms apart) one more when a late
  /// tick left the first ask just short of the gate, so at most one per
  /// 300 ms. Querying every 200 ms tick exceeds it; a loaded machine that
  /// spaces ticks further apart raises it.
  int queryBudget(Duration elapsed) =>
      elapsed.inMilliseconds ~/ 300 + elapsed.inSeconds ~/ 10 + 2;

  test(
    'position ticks ask the engine only for positions the player uses',
    () async {
      // Every tick reaches the handler, as it did when each one read the
      // engine; none of those the handler declines may be published or
      // saved. A reply slower than the query allowance is the one case
      // where a declined tick could have passed the gate.
      const ticks = 55;
      final run = await tickPlayback(ticks, deliver: (_) => true);
      expect(run.published.length, greaterThanOrEqualTo(ticks ~/ 3 - 1));
      expect(run.saved, isNotEmpty);
      final missed = {
        ...run.published,
        ...run.saved,
      }.difference(run.asked).difference(run.slow);
      expect(missed, isEmpty);
      expect(run.asked.length, lessThanOrEqualTo(queryBudget(run.elapsed)));
    },
  );

  test('a deck that skips declined ticks queries once per position', () async {
    final run = await tickPlayback(30, deliver: (wanted) => wanted);
    expect(run.published.length, greaterThanOrEqualTo(8));
    expect(run.asked.length, lessThanOrEqualTo(queryBudget(run.elapsed)));
  });

  test(
    'deletion subscriptions follow handler ownership and scoped overrides',
    () async {
      final events = SourceDeletionEvents();
      late MusicPlayerRuntime first;
      late MusicPlayerRuntime second;
      first = _runtime(
        sourceDeletionEvents: events,
        initialize: (_) async => _DeletionHandler(first),
      );
      second = _runtime(
        sourceDeletionEvents: events,
        initialize: (_) async => _DeletionHandler(second),
      );
      late MusicPlayerRuntime isolated;
      isolated = _runtime(initialize: (_) async => _DeletionHandler(isolated));
      final firstHandler = await first.initialize() as _DeletionHandler;
      final secondHandler = await second.initialize() as _DeletionHandler;
      final isolatedHandler = await isolated.initialize() as _DeletionHandler;
      first.attach(firstHandler); // Reattaching must not subscribe twice.
      await events.publish('/one.flac');
      expect(firstHandler.deletedSources, ['/one.flac']);
      expect(secondHandler.deletedSources, ['/one.flac']);
      expect(isolatedHandler.deletedSources, isEmpty);
      await firstHandler.dispose();
      final replacement = await first.initialize() as _DeletionHandler;
      await events.publish('/two.flac');
      expect(firstHandler.deletedSources, ['/one.flac']);
      expect(replacement.deletedSources, ['/two.flac']);
      expect(secondHandler.deletedSources, ['/one.flac', '/two.flac']);
      await first.dispose();
      await second.dispose();
      await events.publish('/three.flac');
      expect(replacement.deletedSources, ['/two.flac']);
      expect(secondHandler.deletedSources, ['/one.flac', '/two.flac']);
    },
  );

  test(
    'storage deletion removes duplicates and advances every attached player',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'queued-deletion-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/one.flac',
      ).writeAsString('audio');
      final events = SourceDeletionEvents();
      final runtimes = [
        _runtime(sourceDeletionEvents: events),
        _runtime(sourceDeletionEvents: events),
      ];
      final removed = PlayableMedia(
        id: 'removed',
        source: file.path,
        title: 'Removed',
        artist: '',
      );
      for (final runtime in runtimes) {
        await (await runtime.initialize()).setQueueAndPlay([
          removed,
          removed,
          _track,
        ]);
      }
      expect(await deleteFile(file.path, deletionEvents: events), isTrue);
      for (final runtime in runtimes) {
        expect(runtime.handler!.queue.value.map((item) => item.id), ['one']);
        expect(runtime.handler!.mediaItem.value?.id, 'one');
        expect(runtime.handler!.playbackState.value.queueIndex, 0);
      }
    },
  );

  for (final hasSuccessor in [false, true]) {
    test('local deletion releases the decoder first ($hasSuccessor)', () async {
      final directory = await Directory.systemTemp.createTemp('open-deletion-');
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/song.flac',
      ).writeAsString('audio');
      final events = SourceDeletionEvents();
      final decks = <_Deck>[];
      final handler = await _runtime(
        decks: decks,
        sourceDeletionEvents: events,
      ).initialize();
      await handler.setQueueAndPlay([
        PlayableMedia(
          id: 'removed',
          source: file.path,
          title: 'Removed',
          artist: '',
        ),
        if (hasSuccessor) _track,
      ]);
      final playing = decks.single;
      var releasedBeforeDelete = false;
      playing.beforeDispose = () async {
        releasedBeforeDelete = await file.exists();
      };

      expect(await deleteFile(file.path, deletionEvents: events), isTrue);
      expect(releasedBeforeDelete, isTrue);
      expect(playing.disposals, 1);
      expect(handler.mediaItem.value?.id, hasSuccessor ? 'one' : null);
      expect(
        handler.queue.value.map((item) => item.id),
        hasSuccessor ? ['one'] : isEmpty,
      );
    });
  }

  for (final paused in [false, true]) {
    test('the song after a deleted one keeps playback '
        '${paused ? 'paused' : 'playing'}', () async {
      final events = SourceDeletionEvents();
      final handler = await _runtime(sourceDeletionEvents: events).initialize();
      const next = PlayableMedia(
        id: 'next',
        source: '/next.flac',
        title: 'Next',
        artist: '',
      );
      const last = PlayableMedia(
        id: 'last',
        source: '/last.flac',
        title: 'Last',
        artist: '',
      );
      await handler.setQueueAndPlay([_track, next, last]);
      if (paused) await handler.pause();

      expect(await events.delete(_track.source, () async => true), isTrue);
      expect(handler.mediaItem.value?.id, 'next');
      expect(handler.playbackState.value.playing, !paused);

      expect(await events.delete(next.source, () async => true), isTrue);
      expect(handler.mediaItem.value?.id, 'last');
      expect(handler.playbackState.value.playing, !paused);

      await handler.play();
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.mediaItem.value?.id, 'last');
    });
  }

  test('failed decoder release keeps the current song resumable', () async {
    final directory = await Directory.systemTemp.createTemp('held-deletion-');
    addTearDown(() => directory.delete(recursive: true));
    final file = await File(
      '${directory.path}/song.flac',
    ).writeAsString('audio');
    final events = SourceDeletionEvents();
    final decks = <_Deck>[];
    final handler = await _runtime(
      decks: decks,
      sourceDeletionEvents: events,
    ).initialize();
    await handler.setQueueAndPlay([
      PlayableMedia(id: 'held', source: file.path, title: 'Held', artist: ''),
    ]);
    decks.single.beforeDispose = () async => throw StateError('Release failed');
    expect(await deleteFile(file.path, deletionEvents: events), isFalse);
    expect(await file.exists(), isTrue);
    expect(handler.queue.value.single.id, 'held');
    expect(handler.mediaItem.value?.id, 'held');
    expect(handler.playbackState.value.playing, isFalse);
    await handler.play();
    expect(decks.last.sources, [file.path]);
    expect(handler.playbackState.value.playing, isTrue);
  });

  test(
    'a rejected storage deletion retains the queue and resume position',
    () async {
      final events = SourceDeletionEvents();
      final handler = await _runtime(sourceDeletionEvents: events).initialize();
      await handler.setQueueAndPlay([_track]);
      await handler.seek(const Duration(seconds: 12));
      expect(await events.delete(_track.source, () async => false), isFalse);
      expect(handler.queue.value.single.id, 'one');
      expect(handler.playbackState.value.playing, isFalse);
      await handler.play();
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.playbackState.value.position.inSeconds, 12);
    },
  );

  for (final retry in [true, false]) {
    test(
      'a rejected deletion stays paused on later removal (retry: $retry)',
      () async {
        final events = SourceDeletionEvents();
        final handler = await _runtime(
          sourceDeletionEvents: events,
        ).initialize();
        const next = PlayableMedia(
          id: 'next',
          source: '/next.flac',
          title: 'Next',
          artist: '',
        );
        await handler.setQueueAndPlay([_track, next]);
        expect(await events.delete(_track.source, () async => false), isFalse);
        expect(handler.playbackState.value.playing, isFalse);

        if (retry) {
          expect(await events.delete(_track.source, () async => true), isTrue);
        } else {
          await events.publish(_track.source);
        }
        expect(handler.mediaItem.value?.id, 'next');
        expect(handler.playbackState.value.playing, isFalse);
      },
    );
  }

  test(
    'Play cannot reopen the current file while deletion releases it',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pending-release-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/song.flac',
      ).writeAsString('audio');
      final events = SourceDeletionEvents();
      final decks = <_Deck>[];
      final handler = await _runtime(
        decks: decks,
        sourceDeletionEvents: events,
      ).initialize();
      await handler.setQueueAndPlay([
        PlayableMedia(id: 'held', source: file.path, title: 'Held', artist: ''),
      ]);
      final entered = Completer<void>();
      final release = Completer<void>();
      decks.single.beforeDispose = () async {
        entered.complete();
        await release.future;
      };
      final deletion = deleteFile(file.path, deletionEvents: events);
      await entered.future;
      try {
        await handler.play();
        expect(await file.exists(), isTrue);
        expect(decks.single.sources, [file.path]);
      } finally {
        release.complete();
      }
      expect(await deletion, isTrue);
      expect(handler.mediaItem.value, isNull);
      expect(decks.last.sources, isEmpty);
    },
  );

  test(
    'deleting a duplicate current source selects its immediate successor',
    () async {
      final events = SourceDeletionEvents();
      final handler = await _runtime(sourceDeletionEvents: events).initialize();
      const next = PlayableMedia(
        id: 'next',
        source: '/next.flac',
        title: 'Next',
        artist: '',
      );
      const last = PlayableMedia(
        id: 'last',
        source: '/last.flac',
        title: 'Last',
        artist: '',
      );
      await handler.setQueueAndPlay([
        _track,
        _track,
        next,
        last,
      ], initialIndex: 1);
      await events.publish(_track.source);
      expect(handler.mediaItem.value?.id, 'next');
      expect(handler.playbackState.value.queueIndex, 0);
    },
  );

  test(
    'SAF deletion releases cached playback copies before returning',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'cached-deletion-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final cached = await File(
        '${directory.path}/copy.flac',
      ).writeAsString('audio');
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'safCopyToTemp' => cached.path,
          'safDelete' => true,
          _ => null,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final events = SourceDeletionEvents();
      final runtime = _runtime(sourceDeletionEvents: events);
      final handler = await runtime.initialize();
      const source = 'content://test.provider/document/song.flac';
      const removed = PlayableMedia(
        id: 'removed',
        source: source,
        title: 'Removed',
        artist: '',
        artUri: 'https://example.com/cover.jpg',
      );
      await handler.setQueueAndPlay([removed, _track]);
      expect(await cached.exists(), isTrue);
      expect(await deleteFile(source, deletionEvents: events), isTrue);
      expect(await cached.exists(), isFalse);
      expect(handler.queue.value.map((item) => item.id), ['one']);
      expect(handler.mediaItem.value?.id, 'one');
    },
  );

  test(
    'lyrics synced for a SAF song stay synced after leaving the song',
    () async {
      final directory = await Directory.systemTemp.createTemp('saf-lyrics-');
      addTearDown(() => directory.delete(recursive: true));
      const source = 'content://test.provider/document/song.mp3';
      const plain = 'First line\nSecond line';
      const synced = '[00:01.00]First line\n[00:04.00]Second line';
      // The document's lyrics tag. A playback copy keeps the tag the
      // document had when it was copied, as a real copy keeps its tags.
      var document = plain;
      final copyTags = <String, String>{};
      final copies = <File>[];
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'safCopyToTemp') return null;
        final copy = File('${directory.path}/copy-${copies.length}.mp3');
        await copy.writeAsString('audio');
        copies.add(copy);
        copyTags[copy.path] = document;
        return copy.path;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<Map<String, dynamic>> tags(String path) async => {
        'title': 'Song',
        'lyrics': path == source ? document : copyTags[path] ?? '',
      };
      final events = SourceMetadataEvents();
      final handler = await _runtime(
        sourceMetadataEvents: events,
        readMetadata: (path, {displayName}) => tags(path),
      ).initialize();
      final metadata = PlayerMetadataController(
        readMetadata: tags,
        parseLyrics: (raw) async => LyricsParser.parse(raw),
        metadataEvents: events,
        saveOnlineLyrics: (target, raw) async {
          document = raw;
          // The tag writer announces every lyrics change it makes.
          await events.publish(target);
        },
      );
      addTearDown(metadata.dispose);
      final shown = handler.mediaItem.listen(
        (item) =>
            unawaited(metadata.load(item, inspectUnresolvedContentUri: true)),
      );
      addTearDown(shown.cancel);
      Future<void> idle() async {
        for (var i = 0; i < 100 && (i < 3 || metadata.loading); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(metadata.loading, isFalse);
      }

      const song = PlayableMedia(
        id: 'song',
        source: source,
        title: 'Song',
        artist: 'Artist',
      );
      await handler.setQueueAndPlay([song, _track]);
      await idle();
      expect(
        handler.mediaItem.value?.extras?['resolvedSource'],
        copies[0].path,
      );
      expect(metadata.rawLyrics, plain);

      final edit = metadata.beginLyricsEdit()!;
      await metadata.saveEditedLyrics(synced, edit: edit);
      await idle();
      expect(document, synced);
      expect(metadata.lyrics.synced, isTrue);
      // The song keeps playing from its copy, which stays on disk, while
      // probes read the edited document instead of that copy.
      expect(await copies[0].exists(), isTrue);
      expect(handler.mediaItem.value?.extras?['resolvedSource'], isNull);

      await handler.skipToNext();
      await idle();
      expect(handler.mediaItem.value?.id, _track.id);
      // No deck holds the retired copy any longer.
      expect(await copies[0].exists(), isFalse);

      await handler.skipToQueueItem(0);
      await idle();
      expect(handler.mediaItem.value?.id, 'song');
      expect(copies, hasLength(2));
      expect(
        handler.mediaItem.value?.extras?['resolvedSource'],
        copies[1].path,
      );
      expect(metadata.rawLyrics, synced);
      expect(metadata.lyrics.synced, isTrue);
    },
  );

  test('failed player stop cannot undo a confirmed storage deletion', () async {
    final directory = await Directory.systemTemp.createTemp('failed-reaction-');
    addTearDown(() => directory.delete(recursive: true));
    final file = await File(
      '${directory.path}/song.flac',
    ).writeAsString('audio');
    final events = SourceDeletionEvents();
    final decks = <_Deck>[];
    final runtime = _runtime(decks: decks, sourceDeletionEvents: events);
    final handler = await runtime.initialize();
    await handler.setQueueAndPlay([
      PlayableMedia(
        id: 'removed',
        source: file.path,
        title: 'Removed',
        artist: '',
      ),
    ]);
    decks.single.failStop = true;
    expect(await deleteFile(file.path, deletionEvents: events), isTrue);
    expect(await file.exists(), isFalse);
    expect(handler.queue.value, isEmpty);
  });

  test(
    'deletion retires a pending SAF copy without blocking a later copy',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pending-deletion-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final stale = await File(
        '${directory.path}/stale.flac',
      ).writeAsString('old');
      final replacement = await File(
        '${directory.path}/new.flac',
      ).writeAsString('new');
      final copying = Completer<void>();
      final release = Completer<String>();
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var copies = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'safDelete') return true;
        if (call.method != 'safCopyToTemp') return null;
        if (++copies > 1) return replacement.path;
        copying.complete();
        return release.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final events = SourceDeletionEvents();
      final handler = await _runtime(sourceDeletionEvents: events).initialize();
      const source = 'content://test.provider/document/pending.flac';
      const removed = PlayableMedia(
        id: 'removed',
        source: source,
        title: 'Removed',
        artist: '',
        artUri: 'https://example.com/cover.jpg',
      );
      final playing = handler.setQueueAndPlay([removed]);
      await copying.future;
      try {
        expect(
          await deleteFile(
            source,
            deletionEvents: events,
          ).timeout(const Duration(seconds: 1)),
          isTrue,
        );
        expect(handler.queue.value, isEmpty);
      } finally {
        release.complete(stale.path);
      }
      final restarted = handler.setQueueAndPlay([removed]);
      await playing;
      await restarted;
      expect(copies, 2);
      expect(await stale.exists(), isFalse);
      expect(await replacement.exists(), isTrue);
      expect(handler.mediaItem.value?.id, 'removed');
      expect(handler.playbackState.value.playing, isTrue);
    },
  );

  test(
    'player metadata follows playback after restoring the last session',
    () async {
      final runtime = _runtime();
      final container = ProviderContainer(
        overrides: [musicPlayerRuntimeProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);
      final titles = <String?>[];
      final subscription = container.listen(currentMediaItemProvider, (
        _,
        next,
      ) {
        if (next.hasValue) titles.add(next.value?.title);
      });
      addTearDown(subscription.close);
      await container.read(currentMediaItemProvider.future);
      final handler = await runtime.initialize();
      const second = PlayableMedia(
        id: 'two',
        source: '/two.flac',
        title: 'Two',
        artist: 'Other',
        duration: Duration(seconds: 60),
      );
      await handler.restoreSession(
        items: [_track, second],
        index: 0,
        position: const Duration(seconds: 15),
        shuffle: false,
      );
      await container.pump();
      expect(titles.last, 'One');
      final controller = container.read(musicPlayerControllerProvider);
      await controller.next();
      await container.pump();
      expect(handler.playbackState.value.playing, isTrue);
      expect(titles.last, 'Two');

      await controller.playSingle(_track);
      await container.pump();
      expect(handler.playbackState.value.playing, isTrue);
      expect(titles.last, 'One');
      expect(
        container.read(currentMediaItemProvider).value?.extras?['source'],
        _track.source,
      );
    },
  );

  test(
    'Library shuffle queues downloads and scanned songs in Library order',
    () async {
      const added = '2026-01-01T00:00:00.000Z';
      Map<String, dynamic> row(int i) => {
        'source': i.isEven ? 'downloaded' : 'local',
        'item': {
          'id': 'song-$i',
          'trackName': 'Song $i',
          'artistName': 'Artist',
          'albumName': 'Album',
          // One scanned row has no file to play.
          'filePath': i == 1 ? '' : '/song-$i.flac',
          if (i.isEven) ...{'service': 'extension', 'downloadedAt': added},
          if (i.isOdd) 'scannedAt': added,
        },
      };
      // A full queue reaches beyond the browser's display limit.
      final library = _QueueLibrary([for (var i = 0; i < 1001; i++) row(i)]);
      final runtime = _runtime(
        settings: const AppSettings(
          pauseOnMute: false,
          localLibraryEnabled: true,
        ),
        libraryDatabase: library,
      );
      final container = ProviderContainer(
        overrides: [musicPlayerRuntimeProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);
      final controller = container.read(musicPlayerControllerProvider);

      expect(await controller.shuffleLibrary(), isTrue);
      expect(library.playbackRequests.single.includeLocal, isTrue);
      final handler = runtime.handler!;
      final libraryOrder = [
        for (var i = 0; i < 1001; i++)
          if (i != 1) 'song-$i',
      ];
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      expect(handler.queue.value.first.id, handler.mediaItem.value?.id);
      expect(
        handler.queue.value.map((item) => item.id).toSet(),
        libraryOrder.toSet(),
      );

      await controller.setShuffle(false);
      expect(handler.queue.value.map((item) => item.id), libraryOrder);
    },
  );

  test('shuffling an artist plays only the songs that credit them', () async {
    final added = DateTime(2026).toIso8601String();
    Map<String, Object?> row(String id, String artist) => {
      'source': 'downloaded',
      'item': {
        'id': id,
        'trackName': id,
        'artistName': artist,
        'albumName': 'Album',
        'filePath': '/$id.flac',
        'service': 'extension',
        'downloadedAt': added,
      },
    };
    final runtime = _runtime(
      settings: const AppSettings(pauseOnMute: false),
      libraryDatabase: _QueueLibrary([
        row('solo', 'First Artist'),
        row('duet', 'Second Artist, first artist'),
        row('other', 'Second Artist'),
      ]),
    );
    final container = ProviderContainer(
      overrides: [musicPlayerRuntimeProvider.overrideWithValue(runtime)],
    );
    addTearDown(container.dispose);
    final controller = container.read(musicPlayerControllerProvider);

    expect(await controller.shuffleLibrary(artist: 'Missing Artist'), isFalse);
    expect(await controller.shuffleLibrary(artist: 'First Artist'), isTrue);
    expect(runtime.handler!.queue.value.map((item) => item.id).toSet(), {
      'solo',
      'duet',
    });
  });

  group('Android Auto album playback', () {
    late _AlbumDeck deck;
    late _Deck incoming;
    late _Session session;
    late MusicPlayerHandler handler;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      deck = _AlbumDeck();
      incoming = _Deck();
      session = _Session();
      final runtime = _runtime(
        isAndroid: true,
        session: session,
        libraryDatabase: _BrowsedLibrary(),
        historyDatabase: _NoHistory(),
        createDeck: (id) => id == 'music-player' ? deck : incoming,
      );
      handler = await runtime.initialize();
      final album = (await handler.getChildren(
        MediaLibraryBrowser.albumsId,
      )).single;
      final songs = await handler.getChildren(album.id);
      await handler.playFromMediaId(songs.first.id);
    });

    test('the session ends only when the last song finishes', () async {
      final states = <PlaybackState>[];
      final subscription = handler.playbackState.listen(states.add);
      addTearDown(subscription.cancel);
      for (final next in ['b', 'c']) {
        deck.complete();
        await _settle();
        expect(handler.mediaItem.value?.id, next);
        expect(deck.state, PlaybackDeckState.playing);
      }
      expect(states.map((s) => s.playing), everyElement(isTrue));
      deck.complete();
      await _settle();
      expect(handler.mediaItem.value?.id, 'c');
      expect(states.last.processingState, AudioProcessingState.completed);
      expect(states.last.playing, isFalse);
    });

    Future<void> prepareNext() async {
      deck.positions.add(const Duration(seconds: 55));
      await _settle();
      expect(incoming.sources, ['/album/b.flac']);
    }

    for (final prepared in [false, true]) {
      test('Pause at song end wins (prepared: $prepared)', () async {
        if (prepared) await prepareNext();
        deck.complete();
        await handler.pause();
        await _settle();
        expect(handler.playbackState.value.playing, isFalse);
        expect(deck.state, PlaybackDeckState.paused);
        expect(deck.sources, ['/album/a.flac']);
        if (prepared) expect(incoming.disposals, 1);
      });

      test('Next at song end advances once (prepared: $prepared)', () async {
        if (prepared) await prepareNext();
        deck.complete();
        await handler.skipToNext();
        await _settle();
        expect(handler.mediaItem.value?.id, 'b');
        expect(deck.sources, ['/album/a.flac', '/album/b.flac']);
        if (prepared) expect(incoming.disposals, 1);
      });
    }

    test('losing audio focus at the track boundary still pauses', () async {
      deck.complete();
      session.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.unknown),
      );
      await _settle();
      expect(handler.playbackState.value.playing, isFalse);
      expect(deck.state, PlaybackDeckState.paused);
      expect(deck.sources, ['/album/a.flac']);
    });
  });

  test('a media browser plays the album a song was chosen from', () async {
    final runtime = _runtime(
      libraryDatabase: _BrowsedLibrary(),
      historyDatabase: _NoHistory(),
    );
    final handler = await runtime.initialize();

    final album = (await handler.getChildren(
      MediaLibraryBrowser.albumsId,
    )).single;
    final songs = await handler.getChildren(album.id);
    expect(
      [for (final song in songs) song.title],
      ['Song a', 'Song b', 'Song c'],
    );
    await handler.playFromMediaId(songs[1].id);

    expect(handler.queue.value.map((item) => item.id), ['a', 'b', 'c']);
    expect(handler.mediaItem.value?.id, 'b');
    expect(
      handler.playbackState.value.shuffleMode,
      AudioServiceShuffleMode.none,
    );
    // Media resumption offers the song that plays.
    expect(
      (await handler.getChildren(
        AudioService.recentRootId,
      )).map((item) => item.id),
      ['b'],
    );
    // Queue items still play by their own ids.
    await handler.playFromMediaId('c');
    expect(handler.mediaItem.value?.id, 'c');
  });

  test(
    'a spoken request plays what it names and resumes without words',
    () async {
      final runtime = _runtime(
        libraryDatabase: _BrowsedLibrary(),
        historyDatabase: _NoHistory(),
      );
      final handler = await runtime.initialize();

      expect(await handler.playSpoken('song b'), isTrue);
      expect(handler.queue.value.map((item) => item.id), ['b']);
      expect(handler.playbackState.value.playing, isTrue);

      await handler.pause();
      await handler.playFromSearch('');
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.queue.value.map((item) => item.id), ['b']);
    },
  );

  test('play with nothing queued shuffles the Library', () async {
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        localLibraryEnabled: true,
      ),
      libraryDatabase: _BrowsedLibrary(),
      historyDatabase: _NoHistory(),
    );
    final handler = await runtime.initialize();
    expect(handler.queue.value, isEmpty);

    // What a car or a headset button sends.
    await handler.play();

    expect(handler.queue.value.map((item) => item.id).toSet(), {'a', 'b', 'c'});
    expect(handler.playbackState.value.playing, isTrue);
    expect(
      handler.playbackState.value.shuffleMode,
      AudioServiceShuffleMode.all,
    );
  });

  test('play with nothing queued and an empty Library stays silent', () async {
    final runtime = _runtime(
      libraryDatabase: _BrowsedLibrary()..album.clear(),
      historyDatabase: _NoHistory(),
    );
    final handler = await runtime.initialize();

    await handler.play();

    expect(handler.queue.value, isEmpty);
    expect(handler.playbackState.value.playing, isFalse);
  });

  test('play with nothing queued stays silent with the shuffle off', () async {
    final runtime = _runtime(
      settings: const AppSettings(
        pauseOnMute: false,
        localLibraryEnabled: true,
        shuffleLibraryWhenEmpty: false,
      ),
      libraryDatabase: _BrowsedLibrary(),
      historyDatabase: _NoHistory(),
    );
    final handler = await runtime.initialize();

    // A car that sends play as it connects.
    await handler.play();

    expect(handler.queue.value, isEmpty);
    expect(handler.playbackState.value.playing, isFalse);
  });

  test(
    'a spoken request without words shuffles with the shuffle off',
    () async {
      final runtime = _runtime(
        settings: const AppSettings(
          pauseOnMute: false,
          localLibraryEnabled: true,
          shuffleLibraryWhenEmpty: false,
        ),
        libraryDatabase: _BrowsedLibrary(),
        historyDatabase: _NoHistory(),
      );
      final handler = await runtime.initialize();

      await handler.playFromSearch('');

      expect(handler.queue.value.map((item) => item.id).toSet(), {
        'a',
        'b',
        'c',
      });
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
    },
  );

  test('the star loves songs until the app shell takes it over', () async {
    final loved = _Loved();
    final runtime = _runtime(
      libraryDatabase: _BrowsedLibrary(),
      historyDatabase: _NoHistory(),
      collectionsDatabase: loved,
    );
    String keyFor(String id) => trackCollectionKey(
      UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem.fromJson(_BrowsedLibrary.song(id, 1)),
      ).toTrack(),
    );
    final dependencies = runtime.dependencies;
    runtime.configureBackgroundNotification(
      presentation: const PlaybackNotification(),
      favorites: BackgroundFavorites(
        library: dependencies.libraryDatabase,
        history: dependencies.historyDatabase,
        collections: loved,
      ),
    );
    final handler = await runtime.initialize();
    final album = (await handler.getChildren(
      MediaLibraryBrowser.albumsId,
    )).single;
    await handler.playFromMediaId(
      (await handler.getChildren(album.id)).first.id,
    );

    await handler.customAction(PlaybackNotification.favoriteAction);
    expect(loved.keys, {keyFor('a')});
    expect(runtime.notification.mediaId, 'a');
    expect(runtime.notification.loved, isTrue);

    // A song loved earlier shows a filled star when it starts.
    loved.keys.add(keyFor('b'));
    await handler.skipToNext();
    await pumpEventQueue();
    expect(runtime.notification.mediaId, 'b');
    expect(runtime.notification.loved, isTrue);

    final shellToggles = <String>[];
    runtime.configureNotification(
      presentation: const PlaybackNotification(),
      toggleFavorite: (item) async {
        shellToggles.add(item.id);
        return false;
      },
    );
    await handler.customAction(PlaybackNotification.favoriteAction);
    expect(shellToggles, ['b']);
    expect(loved.keys, contains(keyFor('b')));
    await handler.skipToNext();
    await pumpEventQueue();
    // The background binding no longer follows the playing song.
    expect(runtime.notification.mediaId, 'b');
    expect(runtime.notification.loved, isFalse);
  });

  test(
    'pre-init events have empty values and cancellation never waits for init',
    () async {
      var calls = 0;
      final runtime = _runtime(
        initialize: (builder) async {
          calls++;
          return builder();
        },
      );
      final items = <MediaItem?>[];
      final queues = <List<MediaItem>>[];
      final states = <PlaybackState>[];
      final itemEvents = runtime.mediaItemEvents().listen(items.add);
      final queueEvents = runtime.queueEvents().listen(queues.add);
      final stateEvents = runtime.playbackStateEvents().listen(states.add);
      await _settle();

      expect(items, [null]);
      expect(queues, [isEmpty]);
      expect(states, isEmpty);
      await Future.wait([
        itemEvents.cancel(),
        queueEvents.cancel(),
        stateEvents.cancel(),
      ]).timeout(const Duration(seconds: 1));
      expect(calls, 0);
      await runtime.initialize();
      await _settle();
      expect(items, [null]);
      expect(queues, [isEmpty]);
      expect(states, isEmpty);
    },
  );

  test(
    'pending init is deduplicated and uses the latest live configuration',
    () async {
      final ready = Completer<MusicPlayerHandler>();
      final volume = StreamController<double>.broadcast();
      addTearDown(volume.close);
      var calls = 0;
      late MusicPlayerHandler created;
      final runtime = _runtime(
        volumeChanges: volume.stream,
        initialize: (builder) {
          calls++;
          created = builder();
          return ready.future;
        },
      );
      final items = <MediaItem?>[];
      final events = runtime.mediaItemEvents().listen(items.add);
      addTearDown(events.cancel);
      runtime.configure(runtime.settings.copyWith(autoMix: true));
      final first = runtime.initialize();
      expect(runtime.initialize(), same(first));
      await _settle();
      expect(calls, 1);
      expect(runtime.handler, isNull);
      expect(volume.hasListener, isFalse);
      runtime.configure(runtime.settings.copyWith(pauseOnMute: true));
      created.mediaItem.add(_item);
      await _settle();
      expect(volume.hasListener, isTrue);
      expect(items, [null]);
      ready.complete(created);
      expect(await first, same(created));
      expect(await runtime.initialize(), same(created));
      await _settle();
      expect(items, [null, _item]);
      expect(calls, 1);
      expect(runtime.settings.autoMix, isTrue);
      await runtime.dispose();
      expect(volume.hasListener, isFalse);
    },
  );

  test('failed initialization releases its handler and can retry', () async {
    var calls = 0;
    final decks = <_Deck>[];
    final runtime = _runtime(
      decks: decks,
      initialize: (builder) async {
        final handler = builder();
        if (++calls == 1) throw StateError('Initialization failed');
        return handler;
      },
    );
    await expectLater(runtime.initialize(), throwsStateError);
    expect(
      LogBuffer().entries.any(
        (entry) =>
            entry.tag == 'MusicPlayerRuntime' &&
            entry.level == 'ERROR' &&
            entry.message == 'Failed to initialize playback' &&
            entry.error?.contains('Initialization failed') == true,
      ),
      isTrue,
    );
    expect(runtime.handler, isNull);
    expect(decks.single.disposals, 1);
    final retried = await runtime.initialize();
    expect(runtime.handler, same(retried));
    expect(calls, 2);
    await runtime.dispose();
    expect(decks.map((deck) => deck.disposals), [1, 1]);
  });

  test(
    'deck construction failure leaves no partial handler and can retry',
    () async {
      var calls = 0;
      final deck = _Deck();
      final runtime = _runtime(
        createDeck: (_) {
          if (++calls == 1) throw StateError('Deck creation failed');
          return deck;
        },
      );
      await expectLater(runtime.initialize(), throwsStateError);
      expect(runtime.handler, isNull);
      final handler = await runtime.initialize();
      expect(runtime.handler, same(handler));
      expect(calls, 2);
      await runtime.dispose();
      expect(deck.disposals, 1);
    },
  );

  test('an initializer returning a disposed handler can retry', () async {
    var calls = 0;
    final runtime = _runtime(
      initialize: (builder) async {
        final handler = builder();
        if (++calls == 1) await handler.dispose();
        return handler;
      },
    );
    await expectLater(runtime.initialize(), throwsStateError);
    final handler = await runtime.initialize();
    expect(runtime.handler, same(handler));
    expect(handler.isDisposed, isFalse);
    expect(calls, 2);
  });

  test(
    'runtime disposal retires a pending handler and closes its events',
    () async {
      final ready = Completer<MusicPlayerHandler>();
      final decks = <_Deck>[];
      late MusicPlayerHandler created;
      final runtime = _runtime(
        decks: decks,
        initialize: (builder) {
          created = builder();
          return ready.future;
        },
      );
      final closed = Completer<void>();
      final events = runtime.mediaItemEvents().listen(
        (_) {},
        onDone: closed.complete,
      );
      addTearDown(events.cancel);
      final pending = runtime.initialize();
      final failed = expectLater(pending, throwsStateError);
      await _settle();
      final disposed = runtime.dispose();
      expect(runtime.dispose(), same(disposed));
      expect(created.isDisposed, isTrue);
      expect(runtime.handler, isNull);
      ready.complete(created);
      await failed;
      await disposed;
      await closed.future.timeout(const Duration(seconds: 1));
      expect(decks.single.disposals, 1);
      await expectLater(runtime.initialize(), throwsStateError);
    },
  );

  test(
    'a delayed builder cannot create playback resources after disposal',
    () async {
      final build = Completer<void>();
      final decks = <_Deck>[];
      final runtime = _runtime(
        decks: decks,
        initialize: (builder) async {
          await build.future;
          return builder();
        },
      );
      final failed = expectLater(runtime.initialize(), throwsStateError);
      await _settle();
      final disposed = runtime.dispose();
      build.complete();
      await failed;
      await disposed;
      expect(runtime.handler, isNull);
      expect(decks, isEmpty);
    },
  );

  test(
    'event subscribers follow a replacement and ignore the retired handler',
    () async {
      final runtime = _runtime();
      final items = <MediaItem?>[];
      final queues = <List<MediaItem>>[];
      final itemEvents = runtime.mediaItemEvents().listen(items.add);
      final queueEvents = runtime.queueEvents().listen(queues.add);
      addTearDown(itemEvents.cancel);
      addTearDown(queueEvents.cancel);
      final first = await runtime.initialize();
      first.mediaItem.add(_item);
      first.queue.add([_item]);
      await _settle();
      expect(items.last, _item);
      expect(queues.last, [_item]);
      await first.dispose();
      await _settle();
      expect(items.last, isNull);
      expect(queues.last, isEmpty);
      first.mediaItem.add(const MediaItem(id: 'stale', title: 'Stale'));
      first.queue.add([_item]);
      final second = await runtime.initialize();
      const replacement = MediaItem(id: 'two', title: 'Two');
      second.mediaItem.add(replacement);
      second.queue.add([replacement]);
      await _settle();
      expect(items.last, replacement);
      expect(queues.last, [replacement]);
      expect(items.whereType<MediaItem>().map((item) => item.id), [
        'one',
        'two',
      ]);
    },
  );

  test(
    'provider scopes isolate transport settings and notification favorites',
    () async {
      final firstDecks = <_Deck>[];
      final secondDecks = <_Deck>[];
      final first = _runtime(
        decks: firstDecks,
        settings: const AppSettings(
          pauseOnMute: false,
          playbackNormalization: true,
        ),
      );
      final second = _runtime(
        decks: secondDecks,
        settings: const AppSettings(
          pauseOnMute: false,
          usbBitPerfect: true,
          usbDirect: true,
          usbDsdOverPcm: true,
          usbAllowFixedVolume: true,
          dapExclusive: true,
        ),
      );
      final containers = [
        for (final runtime in [first, second])
          ProviderContainer(
            overrides: [musicPlayerRuntimeProvider.overrideWithValue(runtime)],
          ),
      ];
      for (final container in containers) {
        addTearDown(container.dispose);
        await container.read(musicPlayerControllerProvider).playSingle(_track);
      }
      expect(firstDecks.single.state, PlaybackDeckState.playing);
      expect(secondDecks.single.state, PlaybackDeckState.playing);
      expect(firstDecks.single.volumes.last, closeTo(0.501, 0.001));
      expect(secondDecks.single.volumes.last, 1);
      expect(firstDecks.single.outputOptions!.values, everyElement(isFalse));
      expect(secondDecks.single.outputOptions!.values, everyElement(isTrue));
      final toggled = <String>[];
      first.configureNotification(
        presentation: const PlaybackNotification(mornye: true),
        toggleFavorite: (item) async {
          toggled.add('first:${item.id}');
          return true;
        },
      );
      second.configureNotification(
        presentation: const PlaybackNotification(mornye: true),
        toggleFavorite: (item) async {
          toggled.add('second:${item.id}');
          return false;
        },
      );
      await first.handler!.customAction(PlaybackNotification.favoriteAction);
      expect(first.notification.loved, isTrue);
      expect(second.notification.loved, isFalse);
      await second.handler!.customAction(PlaybackNotification.favoriteAction);
      expect(toggled, ['first:one', 'second:one']);
      expect(
        first.handler!.playbackState.value.controls.first.label,
        'Remove from favorites',
      );
      expect(
        second.handler!.playbackState.value.controls.first.label,
        'Favorite',
      );
      // A pre-amp change reaches the playing track without a restart.
      first.configure(first.settings.copyWith(playbackNormalizationPreamp: -6));
      await _settle();
      expect(firstDecks.single.volumes.last, closeTo(0.251, 0.001));
      first.configure(first.settings.copyWith(playbackNormalization: false));
      await _settle();
      expect(firstDecks.single.volumes.last, 1);
      expect(second.settings.usbBitPerfect, isTrue);
      expect(secondDecks.single.volumes, [1]);
    },
  );

  group('network covers', () {
    const cover = 'network://nas/Album/cover.jpg';
    const song = PlayableMedia(
      id: 'nas-song',
      source: 'network://nas/Album/01.flac',
      title: 'Song',
      artist: 'Artist',
      networkArtworkSource: cover,
    );
    late Directory directory;
    late List<String> fetched;
    late CoverStore covers;
    var version = 0;
    var tokens = 0;

    CoverStore store() => CoverStore(
      directory: () async => directory,
      fetch: (ref, output) async {
        fetched.add(ref);
        await output.writeAsBytes([
          0xFF,
          0xD8,
          0xFF,
          version,
          ...ref.codeUnits,
        ]);
      },
    );

    // Each audio resolve hands out a new loopback URL, as the proxy does.
    Future<String> resolve(String _) async => 'http://127.0.0.1:1/${++tokens}';

    Future<MediaItem> shown(
      MusicPlayerHandler handler,
      bool Function(MediaItem item) test,
    ) => handler.mediaItem
        .firstWhere((item) => item != null && test(item))
        .timeout(const Duration(seconds: 5))
        .then((item) => item!);

    Future<void> until(bool Function() condition) async {
      for (var i = 0; i < 500 && !condition(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(condition(), isTrue);
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('player-covers-');
      fetched = [];
      version = 0;
      tokens = 0;
      covers = store();
      addTearDown(() async {
        await covers.dispose();
        await directory.delete(recursive: true);
      });
    });

    test('a shared cover follows repeated songs through shuffle', () async {
      final handler = await _runtime(
        coverStore: covers,
        resolveNetworkSource: resolve,
        readNetworkMetadata: (_) async => {},
      ).initialize();
      await covers.file(cover);
      await handler.setQueueAndPlay([song, _track, song, song]);
      await handler.setShuffleMode(AudioServiceShuffleMode.all);
      final unrelated = handler.queue.value.singleWhere(
        (row) => row.id == _track.id,
      );
      final file = File(p.join(directory.path, 'new.jpg'));
      await file.writeAsBytes([0xff, 0xd8, 0xff, 7]);
      final path = await covers.adopt(cover, file.path);
      expect(path, isNotNull);
      await until(() => handler.queue.value.first.artUri?.toFilePath() == path);
      expect(handler.mediaItem.value?.artUri?.toFilePath(), path);
      await handler.setShuffleMode(AudioServiceShuffleMode.none);
      final queue = handler.queue.value;
      expect(queue[1], same(unrelated));
      for (final index in [0, 2, 3]) {
        expect(queue[index].artUri?.toFilePath(), path);
      }
      expect(queue[2], isNot(same(queue[3])));
      handler.removeQueuedItem(queue[2]);
      expect(handler.queue.value.last, same(queue[3]));
    });

    test(
      'track artwork overrides the notification while the original NAS cover stays available',
      () async {
        SharedPreferences.setMockInitialValues({});
        const paths = MethodChannel('plugins.flutter.io/path_provider');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
        addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
        final pictures = await Directory('${directory.path}/pictures').create();
        await File(
          '${pictures.path}/01.gif',
        ).writeAsBytes(base64Decode(animatedCoverGif));
        final artwork = TrackArtworkFolder.instance;
        await artwork.select((
          path: pictures.path,
          name: 'Covers',
          bookmark: '',
        ));
        addTearDown(() => artwork.select(null));
        final original = Uri.file((await covers.file(cover))!);
        final handler = await _runtime(
          coverStore: covers,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        await handler.setQueueAndPlay([song]);
        final item = await shown(
          handler,
          (item) => item.extras?['trackArtwork'] == true,
        );
        expect(item.artUri!.path, endsWith('.png'));
        expect(item.extras!['trackArtworkAnimation'], endsWith('.gif'));
        expect(handler.queue.value.single.artUri, original);
        await File('${pictures.path}/01.gif').delete();
        await artwork.refresh();
        expect(handler.mediaItem.value!.artUri, original);
      },
    );

    test(
      'a stored cover shows from the first item, the same every play',
      () async {
        final stored = Uri.file((await covers.file(cover))!);
        fetched.clear();
        final handler = await _runtime(
          coverStore: covers,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        final covered = <Uri?>[];
        final subscription = handler.mediaItem.listen((item) {
          if (item != null) covered.add(item.artUri);
        });
        addTearDown(subscription.cancel);

        await handler.setQueueAndPlay([song]);
        await _settle();
        await handler.setQueueAndPlay([song]);
        await _settle();
        expect(covered, isNotEmpty);
        expect(covered, everyElement(stored));
        expect(handler.queue.value.single.artUri, stored);
        expect(handler.mediaItem.value!.extras!['artworkRef'], cover);
        // Only the audio is resolved; the stored cover is not fetched again.
        expect(tokens, 2);
        expect(fetched, isEmpty);
      },
    );

    test(
      'scanned Library covers survive shuffled skips and restored order',
      () async {
        final songs = [
          for (var i = 0; i < 4; i++)
            playableFromLocal(
              LocalLibraryItem(
                id: 'scanned-$i',
                trackName: 'Song $i',
                artistName: 'Artist',
                albumName: 'Album',
                filePath: 'network://nas/Album/$i.flac',
                coverPath: 'network://nas/Album/$i.jpg',
                scannedAt: DateTime(2026),
              ),
            ),
        ];
        for (final media in songs) {
          await covers.file(media.coverReference!);
        }
        final handler = await _runtime(
          coverStore: covers,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        await handler.setQueueAndPlay(songs, shuffle: true);
        for (var i = 0; i < songs.length; i++) {
          await handler.skipToQueueItem(i);
          final item = handler.mediaItem.value!;
          final reference = item.extras!['artworkRef'] as String;
          expect(item.artUri!.toFilePath(), covers.indexedFile(reference));
          expect(handler.queue.value[i].artUri, item.artUri);
        }
        await handler.setShuffleMode(AudioServiceShuffleMode.none);
        expect(
          handler.queue.value.map((item) => item.id),
          songs.map((s) => s.id),
        );
        for (final item in handler.queue.value) {
          expect(
            item.artUri!.toFilePath(),
            covers.indexedFile(item.extras!['artworkRef'] as String),
          );
        }
      },
    );

    test(
      'a cover not stored yet shows once fetched, with the next three ahead',
      () async {
        final songs = [
          for (var i = 0; i < 6; i++)
            PlayableMedia(
              id: 'nas-$i',
              source: 'network://nas/Album/0$i.flac',
              title: 'Song $i',
              artist: 'Artist',
              networkArtworkSource: 'network://nas/Album/$i.jpg',
            ),
        ];
        final handler = await _runtime(
          coverStore: covers,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        await handler.setQueueAndPlay(songs);
        final item = await shown(handler, (item) => item.artUri != null);
        expect(
          item.artUri!.toFilePath(),
          covers.indexedFile(songs.first.networkArtworkSource),
        );
        await until(
          () =>
              handler.queue.value.where((row) => row.artUri != null).length ==
              4,
        );
        expect(
          fetched,
          unorderedEquals([
            for (final song in songs.take(4)) song.networkArtworkSource,
          ]),
        );
        final queue = handler.queue.value;
        for (final (i, row) in queue.indexed) {
          expect(row.extras!['artworkRef'], songs[i].networkArtworkSource);
          expect(
            row.artUri?.toFilePath(),
            i < 4 ? covers.indexedFile(songs[i].networkArtworkSource) : isNull,
          );
        }

        // A skip shows the cover fetched ahead at once.
        await handler.skipToNext();
        expect(handler.mediaItem.value!.artUri, queue[1].artUri);
        await until(() => fetched.length == 5);
        expect(fetched.last, songs[4].networkArtworkSource);
      },
    );

    test(
      'a changed cover of the playing song replaces it, others wait',
      () async {
        final events = SourceMetadataEvents();
        final songs = [
          for (var i = 0; i < 6; i++)
            PlayableMedia(
              id: 'nas-$i',
              source: 'network://nas/Album/0$i.flac',
              title: 'Song $i',
              artist: 'Artist',
              networkArtworkSource: 'network://nas/Album/$i.jpg',
            ),
        ];
        final handler = await _runtime(
          coverStore: covers,
          sourceMetadataEvents: events,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        await handler.setQueueAndPlay(songs);
        final before = await shown(handler, (item) => item.artUri != null);
        await until(() => fetched.length == 4);

        // As a library job reports every song it changed: queued songs past
        // the fetched ones, and songs not queued, fetch nothing.
        version = 1;
        for (final song in songs.skip(4)) {
          await events.publish(song.source);
        }
        await events.publish('network://nas/Album/elsewhere.flac');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(fetched, hasLength(4));

        await events.publish(songs.first.source);
        final after = await shown(
          handler,
          (item) => item.artUri != before.artUri,
        );
        expect(
          after.artUri!.toFilePath(),
          covers.indexedFile(songs.first.networkArtworkSource),
        );
        expect(handler.queue.value.first.artUri, after.artUri);
        expect(fetched, hasLength(5));
      },
    );

    test(
      'a network:// artwork shows as its stored file, never as itself',
      () async {
        // As Home plays a song listening statistics kept.
        const recorded = PlayableMedia(
          id: 'nas-recorded',
          source: 'network://nas/Album/03.flac',
          title: 'Three',
          artist: 'Artist',
          artUri: cover,
        );
        expect(recorded.coverReference, cover);
        final handler = await _runtime(
          coverStore: covers,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        final covered = <Uri?>[];
        final subscription = handler.mediaItem.listen((item) {
          if (item != null) covered.add(item.artUri);
        });
        addTearDown(subscription.cancel);
        await handler.setQueueAndPlay([recorded]);
        final item = await shown(handler, (item) => item.artUri != null);
        expect(item.artUri!.toFilePath(), covers.indexedFile(cover));
        expect(item.extras!['artworkRef'], cover);
        expect(fetched, [cover]);
        expect(covered.whereType<Uri>(), everyElement(item.artUri));
        expect(handler.queue.value.single.artUri, item.artUri);
      },
    );

    test(
      'listening keeps the cover reference, never a loopback or temporary file',
      () async {
        final recorder = _Recorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: () => DateTime(2026),
        );
        final handler = await _runtime(
          coverStore: covers,
          recorder: recorder,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {},
        ).initialize();
        await handler.setQueueAndPlay([song]);
        await shown(handler, (item) => item.artUri != null);
        await _settle();
        expect(recorder.latestTrack?.artwork, cover);
        expect(
          recorder.latestTrack?.displayedArtwork?.toFilePath(),
          covers.indexedFile(cover),
        );

        for (final artwork in [
          Uri.parse('http://127.0.0.1:41234/2f6d1c'),
          Uri.file(p.join(directory.path, 'network_metadata', 'a.image')),
          Uri.file(p.join(Directory.systemTemp.path, 'a.jpg')),
        ]) {
          handler.mediaItem.add(
            MediaItem(id: 'other', title: 'Other', artUri: artwork),
          );
          await _settle();
          expect(recorder.latestTrack?.artwork, isNull, reason: '$artwork');
        }
        handler.mediaItem.add(
          MediaItem(
            id: 'web',
            title: 'Web',
            artUri: Uri.parse('https://example.test/cover.jpg'),
          ),
        );
        await _settle();
        expect(recorder.latestTrack?.artwork, 'https://example.test/cover.jpg');
      },
    );

    test(
      'a tag cover read to a temporary file is stored before the session keeps it',
      () async {
        final temporary = await Directory.systemTemp.createTemp('nas-tags-');
        addTearDown(() => temporary.delete(recursive: true));
        final tagCover =
            File(p.join(temporary.path, 'network_metadata', 'tags.image'))
              ..createSync(recursive: true)
              ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 1]);
        var title = 'Tagged';
        final events = SourceMetadataEvents();
        final session = _ResumeSessionStore();
        final recorder = _Recorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: () => DateTime(2026),
        );
        final handler = await _runtime(
          coverStore: covers,
          recorder: recorder,
          sessionDatabase: session,
          sourceMetadataEvents: events,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {
            'title': title,
            'cover_path': tagCover.path,
          },
        ).initialize();
        const tagged = PlayableMedia(
          id: 'nas-tagged',
          source: 'network://nas/Album/02.flac',
          title: 'Two',
          artist: 'Artist',
        );
        final reference = CoverStore.songCoverReference(tagged.source);
        await handler.setQueueAndPlay([tagged]);
        final first = await shown(handler, (item) => item.title == 'Tagged');
        expect(first.artUri!.toFilePath(), covers.indexedFile(reference));
        await _settle();
        // Statistics keep the tag cover's reference, not a store file.
        expect(recorder.latestTrack?.artwork, reference);

        // A tag edit stores the new cover. The session keeps neither file:
        // the store finds the song's tag cover by its source.
        tagCover.writeAsBytesSync([0xFF, 0xD8, 0xFF, 2]);
        title = 'Retagged';
        await events.publish(tagged.source);
        final edited = await shown(handler, (item) => item.title == title);
        final path = edited.artUri!.toFilePath();
        expect(path, isNot(first.artUri!.toFilePath()));
        expect(path, covers.indexedFile(reference));
        expect(p.isWithin(directory.path, path), isTrue);
        expect(handler.queue.value.single.artUri, edited.artUri);
        await until(
          () =>
              ((session.active?['media'] as List?)?.single as Map?)?['title'] ==
              title,
        );
        final saved = (session.active!['media'] as List).single as Map;
        expect(saved.containsKey('artUri'), isFalse);
        expect('${session.active}', isNot(contains(temporary.path)));
        await tagCover.delete();
        expect(File(path).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 2]);

        final restarted = store();
        addTearDown(restarted.dispose);
        final restored = await _runtime(
          coverStore: restarted,
          resolveNetworkSource: resolve,
        ).initialize();
        await restored.restoreSession(
          items: [PlayableMedia.fromJson(Map<String, dynamic>.from(saved))!],
          index: 0,
          position: Duration.zero,
          shuffle: false,
        );
        expect(restored.mediaItem.value!.artUri, edited.artUri);
      },
    );

    test(
      'a known tag cover wins over the folder cover on every later play',
      () async {
        final stored = Uri.file((await covers.file(cover))!);
        fetched.clear();
        final temporary = await Directory.systemTemp.createTemp('nas-tags-');
        addTearDown(() => temporary.delete(recursive: true));
        final tagCover =
            File(p.join(temporary.path, 'network_metadata', 'tags.image'))
              ..createSync(recursive: true)
              ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 7]);
        final recorder = _Recorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: () => DateTime(2026),
        );
        final handler = await _runtime(
          coverStore: covers,
          recorder: recorder,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {'cover_path': tagCover.path},
        ).initialize();
        final tags = CoverStore.songCoverReference(song.source);
        final first = <Uri?>[];
        final firstPlay = handler.mediaItem.listen((item) {
          if (item != null) first.add(item.artUri);
        });

        // The folder cover shows only until the tags are read.
        await handler.setQueueAndPlay([song]);
        final tagged = await shown(
          handler,
          (item) => item.artUri != null && item.artUri != stored,
        );
        await firstPlay.cancel();
        expect(first.first, stored);
        expect(
          first.skipWhile((uri) => uri == stored),
          everyElement(tagged.artUri),
        );
        expect(tagged.artUri!.toFilePath(), covers.indexedFile(tags));
        expect(tagged.extras!['artworkRef'], cover);
        expect(handler.queue.value.single.artUri, tagged.artUri);
        await _settle();
        expect(recorder.latestTrack?.artwork, tags);

        // A changed folder cover does not replace it.
        version = 1;
        covers.invalidate(cover);
        await covers.file(cover);
        await until(() => covers.indexedFile(cover) != stored.toFilePath());
        await _settle();
        expect(handler.mediaItem.value!.artUri, tagged.artUri);
        expect(handler.queue.value.single.artUri, tagged.artUri);

        // A later play shows it from its first item, and fetches no folder.
        final covered = <Uri?>[];
        final subscription = handler.mediaItem.listen((item) {
          if (item != null) covered.add(item.artUri);
        });
        addTearDown(subscription.cancel);
        final fetches = fetched.length;
        await handler.setQueueAndPlay([song]);
        await _settle();
        expect(covered, everyElement(tagged.artUri));
        expect(fetched, hasLength(fetches));
      },
    );

    test('a tag read without a cover keeps the stored one', () async {
      // A Subsonic song played from the Library: its cover comes with its
      // tags, and a failed cover request leaves it out of them.
      final temporary = await Directory.systemTemp.createTemp('nas-tags-');
      addTearDown(() => temporary.delete(recursive: true));
      final thumbnail = File(p.join(temporary.path, 'thumbnail.jpg'))
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 3]);
      final served =
          File(p.join(temporary.path, 'network_metadata', 'subsonic.image'))
            ..createSync(recursive: true)
            ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 4]);
      final library = PlayableMedia(
        id: 'library-s1',
        source: NetworkStorageService.source(
          'nas',
          subsonicSongPath('s1', 'flac'),
        ),
        title: 'One',
        artist: 'Artist',
        artUri: thumbnail.path,
      );
      var tags = <String, dynamic>{'cover_path': served.path};
      final events = SourceMetadataEvents();
      final handler = await _runtime(
        coverStore: covers,
        sourceMetadataEvents: events,
        resolveNetworkSource: resolve,
        readNetworkMetadata: (_) async => tags,
      ).initialize();
      final reference = CoverStore.songCoverReference(library.source);
      await handler.setQueueAndPlay([library]);
      final adopted = await shown(
        handler,
        (item) => item.artUri?.toFilePath() == covers.indexedFile(reference),
      );

      tags = {};
      await events.publish(library.source);
      await handler.setQueueAndPlay([library]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(covers.indexedFile(reference), adopted.artUri!.toFilePath());
      expect(File(adopted.artUri!.toFilePath()).existsSync(), isTrue);
      expect(handler.mediaItem.value!.artUri, adopted.artUri);
      expect(handler.queue.value.single.artUri, adopted.artUri);
    });

    test('an older or orphaned tag read changes nothing', () async {
      final temporary = await Directory.systemTemp.createTemp('nas-tags-');
      addTearDown(() => temporary.delete(recursive: true));
      File tagCover(int version) =>
          File(p.join(temporary.path, 'network_metadata', '$version.image'))
            ..createSync(recursive: true)
            ..writeAsBytesSync([0xFF, 0xD8, 0xFF, version]);
      final first = tagCover(1);
      final second = tagCover(2);
      final reads = <Completer<Map<String, dynamic>>>[];
      var held = false;
      final handler = await _runtime(
        coverStore: covers,
        resolveNetworkSource: resolve,
        readNetworkMetadata: (_) {
          if (!held) return Future.value({});
          final read = Completer<Map<String, dynamic>>();
          reads.add(read);
          return read.future;
        },
      ).initialize();
      await handler.setQueueAndPlay([song]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      held = true;
      final reference = CoverStore.songCoverReference(song.source);

      // The newer change's read answers first.
      final older = handler.onSourceMetadataChanged(song.source);
      final newer = handler.onSourceMetadataChanged(song.source);
      await until(() => reads.length == 2);
      reads[1].complete({'cover_path': second.path});
      await newer;
      final kept = covers.indexedFile(reference);
      expect(File(kept!).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 2]);
      reads[0].complete({'cover_path': first.path});
      await older;
      expect(covers.indexedFile(reference), kept);

      // The song leaves the queue during the read.
      final orphaned = handler.onSourceMetadataChanged(song.source);
      await until(() => reads.length == 3);
      held = false;
      await handler.setQueueAndPlay([
        const PlayableMedia(
          id: 'nas-next',
          source: 'network://nas/Album/05.flac',
          title: 'Five',
          artist: 'Artist',
        ),
      ]);
      reads[2].complete({'cover_path': first.path});
      await expectLater(orphaned, completes);
      expect(covers.indexedFile(reference), kept);
    });

    test('a tag read for a queued song updates the queue once', () async {
      const other = PlayableMedia(
        id: 'nas-other',
        source: 'network://nas/Album/02.flac',
        title: 'Two',
        artist: 'Artist',
        networkArtworkSource: 'network://nas/Album/02.jpg',
      );
      final temporary = await Directory.systemTemp.createTemp('nas-tags-');
      addTearDown(() => temporary.delete(recursive: true));
      final tagCover =
          File(p.join(temporary.path, 'network_metadata', 'tags.image'))
            ..createSync(recursive: true)
            ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 7]);
      final events = SourceMetadataEvents();
      final handler = await _runtime(
        coverStore: covers,
        sourceMetadataEvents: events,
        resolveNetworkSource: resolve,
        readNetworkMetadata: (source) async =>
            source == other.source ? {'cover_path': tagCover.path} : {},
      ).initialize();
      await handler.setQueueAndPlay([song, other]);
      await until(
        () => handler.queue.value.every((item) => item.artUri != null),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final queues = <List<MediaItem>>[];
      final subscription = handler.queue.skip(1).listen(queues.add);
      addTearDown(subscription.cancel);

      // As a library job reports a song whose tags it read.
      await events.publish(other.source);
      await until(() => queues.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(queues, hasLength(1));
      expect(
        queues.single.last.artUri!.toFilePath(),
        covers.indexedFile(CoverStore.songCoverReference(other.source)),
      );
    });

    test(
      "a desktop song played on the phone shows the desktop's new cover",
      () async {
        // A desktop song as Link resolves it, with the server's cover.
        final source = linkDesktopSongSource(linkTestServer, 's0');
        final reference = linkDesktopCoverSource(linkTestServer, 's0');
        final desktopSong = PlayableMedia(
          id: 'desktop-s0',
          source: source,
          title: 'Song s0',
          artist: 'Artist',
          networkArtworkSource: reference,
        );
        // Its tags come with that same cover, read to a temporary file.
        final temporary = await Directory.systemTemp.createTemp('link-tags-');
        addTearDown(() => temporary.delete(recursive: true));
        final served =
            File(p.join(temporary.path, 'network_metadata', 'subsonic.image'))
              ..createSync(recursive: true)
              ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0]);
        final recorder = _Recorder(
          write: (_) async {},
          elapsed: () => Duration.zero,
          now: () => DateTime(2026),
        );
        final handler = await _runtime(
          coverStore: covers,
          recorder: recorder,
          resolveNetworkSource: resolve,
          readNetworkMetadata: (_) async => {
            'title': 'Played',
            'cover_path': served.path,
          },
        ).initialize();
        await handler.setQueueAndPlay([desktopSong]);
        await until(
          () =>
              handler.mediaItem.value?.title == 'Played' &&
              handler.mediaItem.value?.artUri ==
                  Uri.file(covers.indexedFile(reference) ?? ''),
        );
        // Stored once, under the reference the desktop keeps fresh.
        expect(covers.songCover(source), isNull);
        await _settle();
        expect(recorder.latestTrack?.artwork, reference);

        // The phone's remote view of the desktop playing it.
        final client = FakeLinkClient(
          onGet: (_, _) => null,
          onPost: (_, _) => {'resolved': 1, 'missing': <int>[]},
        );
        final container = ProviderContainer(
          overrides: [linkPhoneClientProvider.overrideWithValue(client)],
        );
        addTearDown(container.dispose);
        final lookup = FakeLibraryLookup();
        final playback = LinkRemotePlayback(
          name: 'Studio PC',
          remote: container.read(linkDesktopRemoteProvider.notifier),
          handoff: LinkHandoff(
            client: client,
            player: FakePhonePlayer(),
            refs: LinkTrackRefCache(lookup: lookup, server: client.server),
            resolver: LinkTrackResolver(lookup: lookup, server: client.server),
          ),
          covers: covers,
          extractArtwork: (_) async => null,
          tick: const Duration(milliseconds: 10),
        );
        addTearDown(playback.dispose);
        container.listen(linkDesktopRemoteProvider, (_, next) {
          playback.update(next);
        });
        // The remote's first state request answers before the push.
        await Future<void>.delayed(Duration.zero);
        final track = TrackRef(
          title: 'Song s0',
          artist: 'Artist',
          durationMs: 200000,
          songId: 's0',
          serverId: linkTestServer.serverId,
        );
        client.push({
          'type': LinkMessageTypes.playerState,
          'state': LinkPlayerState(
            track: track,
            playing: true,
            durationMs: 200000,
            updatedMs: 1,
            queue: [track],
            index: 0,
          ).toJson(),
        });
        final before = await playback.mediaItems
            .firstWhere((item) => item?.artUri != null)
            .timeout(const Duration(seconds: 5));
        expect(before!.artUri, handler.mediaItem.value!.artUri);

        // The desktop changes the cover.
        version = 1;
        playback.refreshCover(reference);
        final after = await playback.mediaItems
            .firstWhere((item) => item?.artUri != before.artUri)
            .timeout(const Duration(seconds: 5));
        expect(after!.artUri!.toFilePath(), covers.indexedFile(reference));
        expect(File(after.artUri!.toFilePath()).readAsBytesSync()[3], 1);
        await until(() => handler.mediaItem.value!.artUri == after.artUri);
      },
    );

    test(
      'a restored session shows its stored cover from the first item',
      () async {
        final stored = Uri.file((await covers.file(cover))!);
        final restarted = store();
        addTearDown(restarted.dispose);
        final handler = await _runtime(
          coverStore: restarted,
          resolveNetworkSource: resolve,
        ).initialize();
        final covered = <Uri?>[];
        final subscription = handler.mediaItem.listen((item) {
          if (item != null) covered.add(item.artUri);
        });
        addTearDown(subscription.cancel);
        await handler.restoreSession(
          items: [song],
          index: 0,
          position: Duration.zero,
          shuffle: false,
        );
        await _settle();
        expect(covered, isNotEmpty);
        expect(covered, everyElement(stored));
        expect(handler.queue.value.single.artUri, stored);
      },
    );

    test('the Home resume item shows the stored cover', () async {
      final stored = Uri.file((await covers.file(cover))!);
      final restarted = store();
      addTearDown(restarted.dispose);
      final runtime = _runtime(
        coverStore: restarted,
        sessionDatabase: _ResumeSessionStore()
          ..preview = {'media': song.toJson(), 'positionMs': 23000},
      );
      final preview = (await loadPlaybackResumePreview(runtime))!;
      final item = preview.media.toMediaItem(covers: restarted);
      expect(item.artUri, stored);
      expect(item.extras!['artworkRef'], cover);
      expect(runtime.handler, isNull);
    });

    test(
      'the Home resume item drops a loopback cover of earlier versions',
      () async {
        final runtime = _runtime(
          coverStore: covers,
          sessionDatabase: _ResumeSessionStore()
            ..preview = {
              'media': {
                ...const PlayableMedia(
                  id: 'nas-old',
                  source: 'network://nas/Album/04.flac',
                  title: 'Four',
                  artist: 'Artist',
                ).toJson(),
                'artUri': 'http://127.0.0.1:41234/2f6d1c',
              },
              'positionMs': 23000,
            },
        );
        final preview = (await loadPlaybackResumePreview(runtime))!;
        expect(preview.media.artUri, isNull);
        expect(preview.media.toMediaItem(covers: covers).artUri, isNull);
      },
    );
  });

  test(
    'a local file replaces a stale catalog duration after preparation',
    () async {
      final handler = await _runtime().initialize();
      await handler.setQueueAndPlay([
        const PlayableMedia(
          id: 'one',
          source: '/one.flac',
          title: 'One',
          artist: 'Artist',
          duration: Duration(seconds: 98),
        ),
      ]);
      await _settle();
      expect(handler.mediaItem.value?.duration, const Duration(seconds: 60));
    },
  );

  test('a duration the song already has publishes nothing again', () async {
    final deck = _DurationDeck();
    var created = 0;
    final handler = await _runtime(
      createDeck: (_) => created++ == 0 ? deck : _Deck(),
    ).initialize();
    await handler.setQueueAndPlay([_track]);
    await _settle();
    final published = <Duration?>[];
    final subscription = handler.mediaItem
        .skip(1)
        .listen((item) => published.add(item?.duration));
    addTearDown(subscription.cancel);
    deck.durationEvents.add(const Duration(seconds: 60));
    deck.durationEvents.add(const Duration(seconds: 60));
    await _settle();
    expect(published, isEmpty);
    deck.durationEvents.add(const Duration(seconds: 61));
    await _settle();
    expect(published, [const Duration(seconds: 61)]);
  });
}
