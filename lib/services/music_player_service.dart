import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        ValueListenable,
        ValueNotifier,
        compute,
        defaultTargetPlatform,
        setEquals,
        visibleForTesting;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:mornye/services/playback_notification.dart';
import 'package:audio_session/audio_session.dart'
    show
        AudioDevice,
        AudioSession,
        AudioSessionConfiguration,
        AudioInterruptionType;
import 'package:mornye/services/listening_statistics.dart' show ListeningTrack;
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/services/app_icon_service.dart' show AppIconService;
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/sqlite_helpers.dart' show normalizeLookupText;
import 'package:mornye/services/stream_gateway.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_normalization.dart';
import 'package:mornye/services/playback_automation.dart';
import 'package:mornye/services/playback_session_writer.dart';
import 'package:mornye/services/content_uri_playback_cache.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/services/direct_usb_handover.dart';
import 'package:mornye/services/file_access_check.dart';
import 'package:mornye/services/avplayer_formats.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/cast_playback_deck.dart'
    show CastSongRefused, CastUnsupportedMedia;
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/media3_playback_deck.dart'
    show AndroidMixer, Media3EngineDeck, Media3PlaybackDeck;
import 'package:mornye/services/media_kit_playback_deck.dart'
    show MediaKitFileException, MediaKitPlaybackDeck;
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/network_playback_cache.dart';
import 'package:mornye/services/network_storage_service.dart'
    show subsonicSongIdFromPath;
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/queue_dedup.dart';
import 'package:mornye/services/sleep_fade.dart';
import 'package:mornye/services/switching_playback_deck.dart';
import 'package:mornye/services/windows_media_playback_deck.dart'
    show WindowsMediaPlaybackDeck;
import 'package:mornye/services/automix_analysis.dart';
import 'package:mornye/services/automix_phase_lock.dart';
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_history.dart';
import 'package:mornye/services/autoplay_signal.dart';
import 'package:mornye/services/automix_analyzer.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/automix_effect_renderer.dart';
import 'package:mornye/services/automix_status.dart';
import 'package:mornye/services/music_haptics.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/playback_artwork.dart';
import 'package:mornye/utils/user_facing_error.dart';
import 'package:mornye/utils/windows_path_identity.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:mornye/services/usb_output.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/file_access.dart'
    show fileExists, isCueVirtualPath;
import 'package:mornye/services/playback_clip.dart';
import 'package:mornye/services/song_gain_store.dart';
import 'package:mornye/services/song_tempo_store.dart';

export 'autoplay_signal.dart';
export 'music_player_runtime.dart';
export 'playable_media.dart';
export 'playback_metadata.dart';
export 'playback_session_restore.dart';
export 'song_tempo_store.dart' show SongTempo;

part 'music_player_automix.dart';
part 'music_player_autoplay.dart';
part 'music_player_covers.dart';
part 'music_player_cast.dart';
part 'music_player_formats.dart';
part 'music_player_failures.dart';
part 'music_player_gapless.dart';
part 'music_player_prefetch.dart';
part 'music_player_previous_queue.dart';

final _log = AppLogger('MusicPlayer');

/// Counts each time Next was asked for on the last song with nothing to
/// follow it, so the button can answer.
final queueEndReached = ValueNotifier<int>(0);

/// The list containing a known song and its position in that list. A
/// missing list leaves just the song playing. [cancelled] lets a loader
/// release its database read when Stop or a new selection takes over.
typedef PlaybackQueueLoader =
    Future<({List<PlayableMedia> items, int index})?> Function(
      Future<void> cancelled,
    );

void _rememberSourceFormat(
  PlaybackDeck deck,
  String path,
  PlayableMedia media,
) {
  final engine = deck is ClipPlaybackDeck ? deck.inner : deck;
  if (engine is Media3EngineDeck) {
    engine.rememberSourceFormat(
      path,
      media.format ?? fileExtension(media.source),
      episode: media.kind == MediaKind.episode,
    );
  }
}

/// Muted artwork shares the music session. Recover its Now Playing ownership
/// after video initialization, including failed or abandoned initialization.
Future<void> restoreMusicAudioSessionAfterVideo() async =>
    musicPlayerRuntime.handler?.restoreIosNowPlaying();

/// Gain and rate the player applies to the current track.
class PlaybackProcessing {
  const PlaybackProcessing({
    required this.normalizationGain,
    required this.direct,
    required this.autoMixRate,
    this.gain = 1,
    this.equalizerActive = false,
    this.normalizationBypassed = false,
    this.castDevice,
  });

  /// Linear volume from ReplayGain normalization; 1 when none applies.
  final double normalizationGain;

  /// Linear volume of the listener's gain, on top of [normalizationGain].
  final double gain;

  /// A verified native path that bypasses the system mixer. Direct USB
  /// may still attenuate PCM when software volume is enabled.
  final bool direct;

  /// AutoMix tempo matching; 1 outside a transition.
  final double autoMixRate;
  final bool equalizerActive;
  final bool normalizationBypassed;
  final String? castDevice;
}

/// Refreshes gain tags after a successful file update, including SAF copies.
void refreshPlaybackNormalization(String source) {
  AutomaticPreamp.instance.noteEdit(source);
  final handler = musicPlayerRuntime.handler;
  if (handler != null) unawaited(handler.onReplayGainChanged(source));
}

Future<void> notifyPlaybackSourceRelocated(
  String previous,
  String replacement,
) async {
  await musicPlayerRuntime.handler?.onSourceRelocated(previous, replacement);
  await AppStateDatabase.instance.relocatePlaybackSource(previous, replacement);
}

List<int> buildShuffledQueueOrder({
  required int mediaCount,
  required int currentIndex,
  required Random random,
}) {
  final rest = [
    for (var i = 0; i < mediaCount; i++)
      if (i != currentIndex) i,
  ]..shuffle(random);
  return [
    if (currentIndex >= 0 && currentIndex < mediaCount) currentIndex,
    ...rest,
  ];
}

/// Returns a safe source-start position for restored playback. A completed
/// snapshot starts over instead of immediately completing again on resume.
Duration normalizedPlaybackResumePosition(
  Duration position, {
  Duration? duration,
}) {
  if (position <= Duration.zero) return Duration.zero;
  if (duration != null && duration > Duration.zero && position >= duration) {
    return Duration.zero;
  }
  return position;
}

/// What the sleep timer waits for.
enum SleepTimerMode {
  off,

  /// A fixed time ([MusicPlayerHandler.sleepTimerEndsAt]).
  timed,

  /// The end of the song, episode or audiobook file playing.
  endOfItem,

  /// The end of the chapter that played when it was set, or of the item
  /// when it has no chapters.
  endOfChapter,
}

/// Whether [source] is an http or https address.
bool _isHttpSource(String source) =>
    const {'http', 'https'}.contains(Uri.tryParse(source)?.scheme);

/// Whether [media] opens through the stream gateway: a station, or an
/// episode streamed from its address rather than a download.
bool _opensThroughGateway(PlayableMedia media) =>
    media.kind.isLive ||
    (media.kind == MediaKind.episode && _isHttpSource(media.source));

class MusicPlayerHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler, WidgetsBindingObserver {
  final MusicPlayerRuntime _runtime;
  PlaybackDependencies get _dependencies => _runtime.dependencies;
  AppSettings get _settings => _runtime.settings;
  late PlaybackDeck _currentDeck;
  PlaybackDeck get _player => _currentDeck;

  // A prepared gapless or mix deck must not take over the picker until it
  // actually becomes the playing deck. Cast has no local AVPlayer.
  set _player(PlaybackDeck value) {
    _currentDeck = value;
    if (_dependencies.isMacOS) _runtime.refreshAirPlayPlayer(this);
  }

  String? get airPlayPlayerId => switch (_activeDeck) {
    AudioplayersPlaybackDeck(:final playerId) => playerId,
    _ => null,
  };

  late final _MusicCast _cast;
  late final _MusicAutoMix _autoMix;
  late final _MusicGapless _gapless = _MusicGapless(this);
  late final _MusicPrefetch _prefetch = _MusicPrefetch(this);
  late final _MusicFormats _formats = _MusicFormats(this);
  late final _MusicFailures _failures = _MusicFailures(this);
  late final _AndroidBackgroundPlayback _backgroundPlayback =
      _AndroidBackgroundPlayback(this);
  late final CueClipResolver _cue = CueClipResolver(
    _dependencies.parseCueSheet,
  );
  late final _MusicCovers _covers = _MusicCovers(this);
  late final _MusicAutoplay _autoplay;
  late final _previousQueue = _PreviousQueue(this);
  late final MusicHaptics _haptics;
  bool _completing = false;
  double _normalizationVolume = 1;
  final _playerSubscriptions =
      <PlaybackDeck, List<StreamSubscription<dynamic>>>{};
  AudioSession? _audioSession;
  late final PlaybackAutomation _playbackAutomation;
  StreamSubscription<double>? _automationVolumeSubscription;
  StreamSubscription<Set<AudioDevice>>? _automationDevicesSubscription;
  bool _headphoneMonitoringRequested = false;
  int _headphoneMonitoringRevision = 0;
  // The connected outputs learning reads its output kind from.
  StreamSubscription<Set<AudioDevice>>? _outputDevicesSubscription;
  Set<AudioDevice>? _outputDevices;
  bool _outputMonitoringRequested = false;
  int _outputMonitoringRevision = 0;
  bool _exclusiveHeld = false;
  final List<PlayableMedia> _media = [];
  final List<MediaItem> _queueItems = [];
  late final ContentUriPlaybackCache _sourceCache;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  int _index = -1;
  int _playRequestGeneration = 0;
  int _queueGeneration = 0;
  // True when commands can use the loaded list, false when it was replaced.
  Completer<bool>? _pendingQueue;
  PlaybackQueueLoader? _deferredQueue;
  int _playbackInstance = 0;
  final _metadataChanges = <String, Object>{};
  String? _activeResolvedPath;
  bool _disposed = false;
  Future<void>? _disposeFuture;
  bool _initialized = false;
  bool _sourceReady = false;

  /// The source was loaded paused ([startPaused]) where it was asked to be
  /// and has not played since. Decks may still report it stopped (they
  /// never started it), so play resumes it rather than loading it again
  /// from the start.
  bool _heldPaused = false;
  Object? _playbackError;

  /// Reloads of the current song after Android's media server died, and
  /// whether the next [_playIndex] is one of them.
  int _serverDiedReloads = 0;
  bool _reloadingAfterServerDied = false;
  Future<void>? _activePlayOperation;
  Future<void> _sourceChangeTail = Future<void>.value();
  int _seekRequest = 0;
  Completer<void>? _pendingStreamSeek;
  PlaybackDeck? _interruptedStreamDeck;
  Future<void>? _usbRelease;
  Timer? _sleepTimer;
  Timer? _listeningTimer;
  final _sleepTimerEnd = ValueNotifier<DateTime?>(null);
  final _sleepFade = SleepFade();
  bool _sleepAtEndOfSong = false;
  final _sleepMode = ValueNotifier<SleepTimerMode>(SleepTimerMode.off);
  final _pausedBySleepTimer = ValueNotifier<bool>(false);

  /// The item and position the end-of-chapter sleep timer pauses at.
  ({String id, Duration at})? _sleepChapterEnd;

  /// Stations and streamed episodes the gateway opened, by media id.
  final _openStreams = <String>{};
  StreamGateway? _watchedGateway;

  /// Reconnects of a dropped station in a row, the wait before the next,
  /// and when the current connection started, on [_positionClock].
  int _liveRetries = 0;
  Timer? _liveRetryTimer;
  bool _reconnectingLive = false;
  Duration? _liveStartedAt;
  Duration? _livePausedAt;
  static const _liveRetryDelays = [1, 2, 4, 8, 15, 15];

  /// A connection that held this long counts as a successful start.
  static const _liveSteady = Duration(seconds: 10);

  /// A pause longer than this reloads a station on play, so it plays what
  /// is on air now rather than its stale buffer.
  static const _liveStalePause = Duration(seconds: 5);
  final _currentChapters = ValueNotifier<List<MediaChapter>>(const []);
  int _chapterGeneration = 0;
  final _collectionSpeed = ValueNotifier<double?>(null);
  final _songTempo = ValueNotifier<SongTempo?>(null);
  final _ownGain = ValueNotifier<double?>(null);

  /// The gain heard while its slider is held, in dB.
  double? _gainPreview;
  String? _speedCollection;
  int _speedGeneration = 0;
  Future<void> _progressWrite = Future<void>.value();

  bool _shuffle = false;
  List<MediaItem>? _originalQueueOrder;
  int _shuffleRequestGeneration = 0;
  AudioServiceRepeatMode _repeatMode = AudioServiceRepeatMode.none;
  final Random _random = Random();
  final List<int> _playHistory = [];

  bool _pausedByInterruption = false;
  bool _interruptionActive = false;
  bool _androidFocusSuspended = false;
  int _usbFocusCheck = 0;
  int _usbNoisyCheck = 0;
  int _callWait = 0;
  int _deniedFocusRetries = 0;
  bool _userPaused = false;
  // Position awaiting a successful restore or decoder recovery.
  Duration? _pendingRestorePosition;

  /// The song being deleted was playing, so the one after it plays too.
  bool _playsAfterDeletion = false;
  bool _restoringSession = false;
  int _switchingGeneration = 0;
  Duration _lastBroadcastPosition = Duration.zero;
  DateTime? _lastPositionBroadcastAt;
  DateTime? _lastPeriodicPersistAt;

  /// When the engine read the last published position, and when the last
  /// tick asked it for one, on a clock that wall-clock changes cannot move.
  final Stopwatch _positionClock = autoMixStopwatch()..start();
  Duration? _lastPositionReadAt;
  Duration? _positionQueriedAt;

  /// No engine position has arrived since a forced broadcast.
  bool _positionCheckDue = false;
  bool _hapticsConfiguredActive = false;
  PlaybackState? _lastHapticsPlaybackState;
  late final PlaybackSessionWriter _sessionWriter;
  int get _sessionQueueRevision => _sessionWriter.queueRevision;
  static const Duration _positionBroadcastInterval = Duration(
    milliseconds: 500,
  );
  static const Duration _positionPersistInterval = Duration(seconds: 10);

  /// How early a tick may ask the engine: the answer arrives a platform
  /// round trip later, which can carry it past an interval.
  static const Duration _positionQueryAllowance = Duration(milliseconds: 50);

  DateTime? get sleepTimerEndsAt => _sleepTimerEnd.value;

  /// When a [SleepTimerMode.timed] timer pauses playback; null otherwise.
  ValueListenable<DateTime?> get sleepTimerEnd => _sleepTimerEnd;

  /// Whether the sleep timer is what paused playback, until something plays
  /// again or another timer is set.
  ValueListenable<bool> get pausedBySleepTimer => _pausedBySleepTimer;

  /// Whether playback pauses when the current song ends.
  bool get sleepAtEndOfSong => _sleepAtEndOfSong;

  /// What the sleep timer waits for now.
  ValueListenable<SleepTimerMode> get sleepTimerMode => _sleepMode;

  /// Whether the current item has an end to sleep at: false for a station.
  bool get canSleepAtItemEnd => !_currentKind.isLive;

  /// The chapters of the current item, in order; empty for most items.
  ValueListenable<List<MediaChapter>> get currentChapters => _currentChapters;

  /// The speed the current show or book keeps for itself; null while it
  /// follows the app's speed, or the item is no episode or book file.
  /// [playbackSpeed] holds the speed in effect.
  ValueListenable<double?> get collectionSpeed => _collectionSpeed;

  /// The speed and pitch the current song keeps for itself; null while it
  /// follows the settings, or the item is no song.
  ValueListenable<SongTempo?> get songTempo => _songTempo;

  /// The gain in dB the current song, show or book keeps for itself; null
  /// while it follows the setting.
  ValueListenable<double?> get ownGain => _ownGain;

  /// The current queue item, or null.
  PlayableMedia? get _current =>
      _index >= 0 && _index < _media.length ? _media[_index] : null;

  /// The queue item playing or paused now, or null.
  PlayableMedia? get currentMedia => _current;

  MediaKind get _currentKind => _current?.kind ?? MediaKind.song;
  bool get isDisposed => _disposed;
  int get playbackRequestGeneration => _playRequestGeneration;

  /// The songs autoplay suggested lately, which a backup carries.
  AutoplayHistory get autoplayHistory => _autoplay.history;

  /// Counts the queues that replaced the whole queue, so one tells which
  /// queue plays. Reordering or adding songs keeps it.
  int get queueGeneration => _queueGeneration;

  /// Reconcile only the playback fields affected by the new settings snapshot.
  void applySettings(AppSettings previous) {
    final settings = _settings;
    if (settings.usbBitPerfect) watchUsbOutput();
    final outputChanged =
        previous.usbBitPerfect != settings.usbBitPerfect ||
        _sawSongsUnchanged != _songsUnchanged;
    _sawSongsUnchanged = _songsUnchanged;
    if (previous.autoplayPersonalization != settings.autoplayPersonalization ||
        previous.playerMode != settings.playerMode) {
      _configurePersonalization();
    }
    if (previous.playbackNormalizationAutomatic !=
        settings.playbackNormalizationAutomatic) {
      if (_current case final media?) _startGains[media] = null;
    }
    if (!previous.playbackNormalization && settings.playbackNormalization) {
      // Tags may have changed in another app while normalization was off.
      final source = _current?.source;
      if (source != null) _normalizationCache.invalidate(source);
    }
    if (previous.playbackNormalization != settings.playbackNormalization ||
        (settings.playbackNormalization && outputChanged) ||
        previous.playbackNormalizationPreamp !=
            settings.playbackNormalizationPreamp ||
        previous.playbackNormalizationMode !=
            settings.playbackNormalizationMode ||
        previous.playbackNormalizationAutomatic !=
            settings.playbackNormalizationAutomatic ||
        previous.playbackNormalizationBoost !=
            settings.playbackNormalizationBoost ||
        previous.playbackGain != settings.playbackGain) {
      reapplyNormalization();
    }
    // A prepared or queued next song must not keep the engine it was
    // prepared on; it prepares again on the new one.
    final engineChanged =
        previous.media3Engine != settings.media3Engine ||
        previous.windowsDolbyEngine != settings.windowsDolbyEngine;
    if (previous.autoMix != settings.autoMix ||
        previous.autoMixOptions != settings.autoMixOptions ||
        outputChanged ||
        previous.exclusiveOutput != settings.exclusiveOutput ||
        engineChanged) {
      unawaited(_autoMix.cancel());
    } else if (previous.autoMixAlbumsStraight !=
            settings.autoMixAlbumsStraight &&
        !_autoMix.crossfading) {
      // A mix under way finishes; the next boundary follows the new choice.
      unawaited(_autoMix.cancel());
    }
    if (previous.gaplessPlayback != settings.gaplessPlayback ||
        previous.autoMix != settings.autoMix ||
        previous.autoMixAlbumsStraight != settings.autoMixAlbumsStraight ||
        outputChanged ||
        previous.exclusiveOutput != settings.exclusiveOutput ||
        engineChanged) {
      unawaited(_gapless.cancel());
    }
    if (previous.playbackSpeed != settings.playbackSpeed ||
        previous.playbackKeepPitch != settings.playbackKeepPitch ||
        previous.playbackPitch != settings.playbackPitch) {
      _dropMismatchedTransitions();
    }
    final wasDirect = previous.usbBitPerfect && previous.usbDirect;
    final direct = settings.usbBitPerfect && settings.usbDirect;
    if (direct && !wasDirect) {
      unawaited(AudioplayersPlaybackDeck.forgetUsbPermissionDenial());
    } else if (wasDirect &&
        !direct &&
        _dependencies.isAndroid &&
        directUsbHandover.holds &&
        _usbRelease == null) {
      _usbRelease = _releaseDirectUsb();
    }
    if ((previous.playerMode == 'internal') !=
            (settings.playerMode == 'internal') ||
        previous.pauseOnMute != settings.pauseOnMute ||
        previous.headphoneResume != settings.headphoneResume ||
        outputChanged) {
      _refreshPlaybackAutomation();
    }
    if (previous.musicHaptics != settings.musicHaptics ||
        previous.musicHapticsSensitivity != settings.musicHapticsSensitivity ||
        previous.musicHapticsStrength != settings.musicHapticsStrength ||
        previous.playerMode != settings.playerMode) {
      _updateHaptics();
    }
    if (previous.autoplay != settings.autoplay ||
        previous.autoplayPersonalization != settings.autoplayPersonalization ||
        previous.autoplayRandomness != settings.autoplayRandomness ||
        previous.localLibraryEnabled != settings.localLibraryEnabled) {
      _autoplay.updateMode();
    }
  }

  // The DAC can return to a higher volume or Android can route to the
  // speaker. Keep the queue paused until Play opens the new output.
  Future<void> _releaseDirectUsb() async {
    final generation = ++_playRequestGeneration;
    final player = _player;
    _switchingGeneration = generation;
    _userPaused = true;
    _pausedByInterruption = false;
    _playbackAutomation.cancelPendingActions();
    final position = _currentPositionForPersist();
    _sourceReady = false;
    // The native worker reads position, drains playback and restores gain
    // in order. endSession also cancels an outstanding permission prompt.
    final release = AudioplayersPlaybackDeck.endUsbSession();
    try {
      await _serializeSourceChange(() async {
        await release;
        final at = await position;
        if (_disposed || !identical(player, _player)) return;
        await player.stop();
        safPlayerLyrics.release(player);
        if (_disposed || generation != _playRequestGeneration) return;
        _pendingRestorePosition = at;
        _broadcastState(playerState: PlaybackDeckState.paused);
        _broadcastPosition(at, force: true);
        await _persistSession(position: at);
      });
    } catch (error, stack) {
      if (generation == _playRequestGeneration) {
        _reportPlaybackError(player, error, stack);
      }
    } finally {
      if (_switchingGeneration == generation) _switchingGeneration = 0;
      _usbRelease = null;
    }
  }

  MusicPlayerHandler({
    MusicPlayerRuntime? runtime,
    AutoMixAnalyzer? autoMixAnalyzer,
    AutoMixEffectRenderer? autoMixEffectRenderer,
    AutoplayLibraryLoader? autoplayLibraryLoader,
    AutoplayHistory? autoplayHistory,
    MusicHapticsAnalyzer? hapticsAnalyzer,
    HapticPulse? hapticPulse,
    CastOutput? castOutput,
  }) : _runtime = runtime ?? musicPlayerRuntime {
    _haptics = MusicHaptics(
      state: () => playbackState.value,
      analyzer: hapticsAnalyzer,
      pulse: hapticPulse,
    );
    _sourceCache = ContentUriPlaybackCache(
      copy: PlatformBridge.copyContentUriToTemp,
      isDisposed: () => _disposed,
      isPinned: (path) =>
          path == _activeResolvedPath ||
          _autoMix.pinnedPaths.contains(path) ||
          _gapless.pinnedPaths.contains(path),
      onResolveError: (error) =>
          _log.e('Failed to resolve content URI for playback: $error'),
      onDeleteError: (error) =>
          _log.w('Failed to delete SAF playback temp file: $error'),
    );
    _sessionWriter = PlaybackSessionWriter(
      database: _dependencies.sessionDatabase,
      onError: (error) =>
          _log.w('Failed to update persisted playback session: $error'),
    );
    _player = _createDeck('music-player');
    _cast = _MusicCast(
      this,
      castOutput ??
          (Platform.isAndroid || Platform.isIOS || isDesktopPlatform
              ? CastOutput.instance
              : null),
    );
    _normalizationCache = PlaybackNormalizationCache(
      readMetadata: _dependencies.readMetadata,
      onReadError: (error) =>
          _log.w('Failed to read gain tags for normalization: $error'),
      playedLoudness: (path) => playbackPlayedLoudness(path),
    );
    _playbackAutomation = PlaybackAutomation(
      isPlaying: () =>
          _player.state == PlaybackDeckState.playing ||
          playbackState.value.playing,
      canResume: () =>
          !_disposed &&
          !_interruptionActive &&
          _index >= 0 &&
          _index < _media.length,
      pause: _pausePlayback,
      play: play,
      onError: (error) => _log.w('Automatic playback failed: $error'),
      onMutedPause: _runtime.notifyMutedPlayback,
      usbHandover: () => directUsbHandover.active,
      log: _log.i,
    );
    _autoMix = _MusicAutoMix(
      this,
      autoMixAnalyzer ?? AutoMixAnalyzer(),
      autoMixEffectRenderer ?? AutoMixEffectRenderer(),
    );
    _autoplay = _MusicAutoplay(
      this,
      autoplayLibraryLoader ?? (seed) => loadAutoplayLibrary(seed, _runtime),
      autoplayHistory ?? AutoplayHistory(),
    );
    try {
      _init();
      _runtime.attach(this);
    } catch (_) {
      unawaited(dispose());
      rethrow;
    }
  }

  /// A music deck that can play a CUE track's part of its audio file.
  PlaybackDeck _createDeck(String playerId) {
    final deck = _dependencies.createDeck(playerId);
    if (_dependencies.isMacOS && deck is SwitchingPlaybackDeck) {
      deck.onActiveDeckChanged = () => _runtime.refreshAirPlayPlayer(this);
    }
    final player = ClipPlaybackDeck(deck);
    if (deck is Media3EngineDeck) {
      deck
        ..openAgain = ((open) => _openForParts(player, open))
        ..onActiveDeckChanged = _publishTempoSupport;
    }
    return player;
  }

  /// Lets [player] open the song it plays a second time, on the engine that
  /// can take it apart. A song prepared to follow on the old engine goes,
  /// and is prepared again for the new one.
  Future<void> _openForParts(
    PlaybackDeck player,
    Future<void> Function(String? path) open,
  ) async {
    final generation = _playRequestGeneration;
    final media = _current;
    bool current() =>
        !_disposed &&
        !_cast.active &&
        media != null &&
        identical(player, _player) &&
        _sourceReady &&
        generation == _playRequestGeneration;
    if (!current()) return;
    if (!_autoMix.crossfading) {
      await _cancelTransitions();
      if (!current()) return;
    }
    var audio = media!;
    if (isCueVirtualPath(audio.source)) {
      final cue = await _cue.resolve(audio.source);
      if (cue == null || !current()) return;
      audio = _cueAudio(audio, cue);
    }
    final read = Object();
    final lease = await _openPlaybackLease(audio, read);
    try {
      if (current()) await open(lease?.path);
    } finally {
      if (lease != null) {
        safPlayerLyrics.release(read);
        await PlatformBridge.closeContentUriPlaybackLease(lease.token);
      }
    }
  }

  /// Whether the current song is a CUE sheet track.
  bool get _playsCueTrack =>
      _index >= 0 &&
      _index < _media.length &&
      isCueVirtualPath(_media[_index].source);

  /// [media], a CUE track, as the audio file [cue] plays it from.
  static PlayableMedia _cueAudio(PlayableMedia media, CuePlayback cue) {
    final format = media.format;
    return PlayableMedia.fromJson({
      ...media.toJson(),
      'source': cue.audioSource,
      'format': format != null && format.startsWith('cue+')
          ? format.substring(4)
          : format,
    })!;
  }

  MediaItem _toMediaItem(PlayableMedia media, {String? resolvedSource}) {
    final item = media.toMediaItem(
      resolvedSource: resolvedSource,
      unknownTitle: _runtime.unknownTitle,
      unknownArtist: _runtime.unknownArtist,
      covers: _dependencies.coverStore,
      playbackInstance: _playbackInstance,
    );
    // A station has no length, whatever its entry says.
    return media.kind.isLive && item.duration != null
        ? item.copyWith(duration: null)
        : item;
  }

  void _init() {
    if (_initialized) return;
    _initialized = true;
    TrackArtworkFolder.instance.addListener(_covers.refreshTrackArtwork);
    _configurePersonalization();
    void recordListening() {
      // Stations, episodes and audiobook files are no listening statistics
      // and teach learning nothing.
      final playing = mediaItem.value;
      final item = mediaKindOf(playing).isSong ? playing : null;
      final state = playbackState.value;
      _runtime.personalization.updatePlayback(
        source: item?.extras?['source'] as String?,
        duration: item?.duration,
        playing:
            state.playing &&
            state.processingState == AudioProcessingState.ready,
      );
      _dependencies.recorder.update(
        item == null
            ? null
            : ListeningTrack(
                key: item.extras?['source']?.toString() ?? item.id,
                title: item.title,
                artist: item.artist ?? '',
                album: item.album ?? '',
                // A reference that outlasts this run, never a loopback URL
                // or a temporary file.
                artwork: _covers.reference(item),
                displayedArtwork: _covers.original(item).artUri,
              ),
        playing:
            state.playing &&
            state.processingState == AudioProcessingState.ready,
        ended:
            state.processingState == AudioProcessingState.completed ||
            state.processingState == AudioProcessingState.idle,
      );
      _scheduleListeningFlushes();
    }

    _subscriptions.add(mediaItem.listen((_) => recordListening()));
    _subscriptions.add(
      playbackState
          .map(
            (state) => (
              state.playing &&
                  state.processingState == AudioProcessingState.ready,
              state.processingState == AudioProcessingState.completed ||
                  state.processingState == AudioProcessingState.idle,
            ),
          )
          .distinct()
          .listen((_) => recordListening()),
    );
    _subscriptions.add(
      playbackState.map((state) => state.playing).distinct().listen((playing) {
        if (playing) unawaited(_playbackAutomation.playbackStarted());
      }),
    );
    _subscriptions.add(mediaItem.listen((_) => _updateHaptics()));
    _subscriptions.add(
      playbackState.listen((state) {
        final previous = _lastHapticsPlaybackState;
        _lastHapticsPlaybackState = state;
        if (!_settings.musicHaptics && !_hapticsConfiguredActive) return;
        if (previous != null &&
            previous.playing == state.playing &&
            previous.processingState == state.processingState &&
            previous.speed == state.speed &&
            previous.queueIndex == state.queueIndex &&
            (!state.playing
                ? previous.updatePosition == state.updatePosition
                : (state.position - previous.position).abs() <=
                      const Duration(milliseconds: 60))) {
          return;
        }
        _updateHaptics();
      }),
    );
    _subscriptions.add(
      _dependencies.coverStore.changes.listen(_covers.changed),
    );
    unawaited(_player.configureOutput());
    unawaited(_configureAudioSession());
    _refreshPlaybackAutomation();
    playbackSpeed.addListener(_tempoChanged);
    playbackTempoSupportRevision.addListener(_tempoChanged);
    _dependencies.songTempoStore.addListener(_songTemposChanged);
    unawaited(_dependencies.songTempoStore.load());
    _dependencies.songGainStore.addListener(_ownGainsChanged);
    unawaited(_dependencies.songGainStore.load());
    usbAudioStatus.addListener(refreshPlaybackOutput);
    usbOutput.addListener(_usbOutputChanged);
    if (_settings.usbBitPerfect) watchUsbOutput();
    playbackExclusiveStatus.addListener(refreshPlaybackOutput);
    _watchGateway(_dependencies.streamGateway);
    playbackPlayedLoudnessChanges.addListener(_playedLoudnessChanged);
    _dependencies.automaticPreamp.addListener(_automaticPreampChanged);

    _listenToPlayer(_player);
    if (_dependencies.isAndroid) {
      usbHardwareVolume.addListener(_updateAndroidVolume);
    }
    _updateAndroidVolume();
    _cast.initialize();
    if (_dependencies.isIOS || _dependencies.isAndroid) {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      // A media button can start playback after the activity was hidden.
      final state = binding.lifecycleState;
      if (_dependencies.isAndroid && state != null) {
        _backgroundPlayback.lifecycle(state);
      }
    }
  }

  /// Writes listening time every 10 s from the start of playback until a
  /// flush finds the recorder idle, so a failed write, this timer's or
  /// another caller's, is retried within 10 s.
  void _scheduleListeningFlushes() {
    if (_disposed || _dependencies.recorder.idle) return;
    _listeningTimer ??= Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(_flushListening());
    });
  }

  Future<void> _flushListening() async {
    final recorder = _dependencies.recorder;
    await recorder.flush();
    if (_disposed || !recorder.idle) return;
    _listeningTimer?.cancel();
    _listeningTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_dependencies.isAndroid) {
      _backgroundPlayback.lifecycle(state);
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_runtime.personalization.flush());
      unawaited(_runtime.taste.flush());
      unawaited(_runtime.ranker.flush());
      unawaited(_autoplay.history.flush());
    }
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(restoreIosNowPlaying());
    }
  }

  /// Haptics follow only decodable local files; streams have no full copy.
  void _updateHaptics() {
    if (_disposed) return;
    if (!_settings.musicHaptics && !_hapticsConfiguredActive) return;
    final extras = mediaItem.value?.extras;
    final source = extras?['source']?.toString() ?? '';
    final resolved = extras?['resolvedSource']?.toString().trim() ?? '';
    final document = source.startsWith('content://');
    // Use a stable document identity for both direct playback and AutoMix.
    // Haptics opens its own SAF input; the player's descriptor is short-lived.
    final path = document ? source : (resolved.isNotEmpty ? resolved : source);
    // Desktop has no vibration motor. A CUE track has no file of its own.
    final local =
        !isDesktopPlatform &&
        mediaKindOf(mediaItem.value).isSong &&
        path.isNotEmpty &&
        !isCueVirtualPath(path) &&
        (document || !path.contains('://')) &&
        _settings.musicHaptics &&
        _settings.playerMode == 'internal';
    _hapticsConfiguredActive = local;
    _haptics.configure(
      sensitivity: _settings.musicHapticsSensitivity,
      strength: _settings.musicHapticsStrength,
    );
    _haptics.update(local ? path : null);
  }

  void _configurePersonalization() {
    final enabled =
        _settings.autoplayPersonalization && _settings.playerMode == 'internal';
    _runtime.personalization.setEnabled(enabled);
    if (enabled &&
        _index >= 0 &&
        _index < _media.length &&
        _media[_index].kind.isSong) {
      _runtime.personalization.begin(_learningTrack(_media[_index]));
      final state = playbackState.value;
      _runtime.personalization.updatePlayback(
        source: mediaItem.value?.extras?['source'] as String?,
        duration: mediaItem.value?.duration,
        playing:
            state.playing &&
            state.processingState == AudioProcessingState.ready,
      );
    }
    _refreshOutputMonitoring();
  }

  /// Reads the connected outputs while learning is on. audio_session lists
  /// them on Android and iOS; elsewhere only the player's own state counts.
  void _refreshOutputMonitoring() {
    final session = _audioSession;
    final watch =
        !_disposed && session != null && _runtime.personalization.enabled;
    if (watch && !_outputMonitoringRequested) {
      _outputMonitoringRequested = true;
      unawaited(_startOutputMonitoring(session, ++_outputMonitoringRevision));
    } else if (!watch && _outputMonitoringRequested) {
      _outputMonitoringRequested = false;
      _outputMonitoringRevision++;
      _outputDevices = null;
      final subscription = _outputDevicesSubscription;
      _outputDevicesSubscription = null;
      if (subscription != null) unawaited(subscription.cancel());
    }
    refreshPlaybackOutput();
  }

  Future<void> _startOutputMonitoring(
    AudioSession session,
    int revision,
  ) async {
    void changed(Set<AudioDevice> devices) {
      if (_disposed || revision != _outputMonitoringRevision) return;
      _outputDevices = devices;
      refreshPlaybackOutput();
    }

    try {
      changed(await session.getDevices());
      if (_disposed || revision != _outputMonitoringRevision) return;
      _outputDevicesSubscription = session.devicesChangedEventStream
          .asyncMap((_) => session.getDevices())
          .listen(
            changed,
            onError: (Object error) =>
                _log.w('Could not read the audio output: $error'),
          );
    } catch (error) {
      _log.w('Could not read the audio output: $error');
    }
  }

  /// Songs leave the app unchanged: AutoMix, gapless joins and
  /// normalization rest. Not while the DAC they are meant for is away.
  bool get _songsUnchanged => songsLeaveUnchanged(_settings, usbOutput.value);
  late bool _sawSongsUnchanged = _songsUnchanged;

  /// The DAC came or went.
  void _usbOutputChanged() {
    if (_disposed || _songsUnchanged == _sawSongsUnchanged) return;
    _sawSongsUnchanged = _songsUnchanged;
    unawaited(_autoMix.cancel());
    unawaited(_gapless.cancel());
    _refreshPlaybackAutomation();
    // A song that plays on as a DAC comes keeps its level: without its
    // normalization and gain it would jump. The next one leaves unchanged.
    if (!_songsUnchanged) reapplyNormalization();
  }

  /// Tells learning the kind of output music plays on now. Only the kind,
  /// never a device's name or address.
  void refreshPlaybackOutput() {
    if (_disposed) return;
    final usb = usbAudioStatus.value;
    final exclusive = isDesktopPlatform && _settings.exclusiveOutput;
    // Each new song reports pending before it opens the device again.
    _exclusiveHeld = switch (playbackExclusiveStatus.value) {
      _ when !exclusive => false,
      ExclusiveOutputStatus.active => true,
      ExclusiveOutputStatus.unavailable => false,
      ExclusiveOutputStatus.pending => _exclusiveHeld,
    };
    _runtime.personalization.output = playbackOutputKind(
      devices: _outputDevices,
      dac:
          _exclusiveHeld ||
          (_settings.usbBitPerfect &&
              usb.driver == 'usb_direct' &&
              usb.reason == 'active'),
      elsewhere: _cast.active || _runtime.playsElsewhere,
    );
  }

  /// Recover system controls without reloading, seeking or restarting audio.
  /// Never reclaim audio focus for a paused/interrupted/stopped player.
  Future<void> restoreIosNowPlaying() async {
    final generation = _playRequestGeneration;
    bool canRestore() =>
        _dependencies.isIOS &&
        !_disposed &&
        generation == _playRequestGeneration &&
        !_interruptionActive &&
        !_userPaused &&
        playbackState.value.playing &&
        playbackState.value.processingState == AudioProcessingState.ready &&
        mediaItem.value != null;
    if (!canRestore()) return;
    try {
      final session = _audioSession ?? await _dependencies.audioSession();
      if (!canRestore()) return;
      await session.configure(const AudioSessionConfiguration.music());
      if (!canRestore()) return;
      if (!await session.setActive(true) || !canRestore()) return;
      await AudioService.refreshNowPlayingInfo();
    } catch (error) {
      _log.w('Could not restore iOS playback controls: $error');
    }
  }

  void _listenToPlayer(PlaybackDeck player) {
    // Position updates must continue with the display asleep. UI progress is
    // interpolated between updates; querying native playback every frame is
    // unnecessary and would stop preparing AutoMix when there are no frames.
    player.startPositionUpdates(
      const Duration(milliseconds: 200),
      wanted: () => _wantsPosition(player),
    );
    _playerSubscriptions[player] = [
      player.onPlayerStateChanged.listen(
        (state) {
          if (!identical(player, _player)) return;
          if (_cast.active &&
              state == PlaybackDeckState.playing &&
              _sourceReady &&
              _switchingGeneration == 0) {
            // Playing from the TV's controls also releases a prior app pause.
            _userPaused = false;
          }
          if (state == PlaybackDeckState.paused && player.needsSourceReload) {
            _userPaused = true;
            _pausedByInterruption = false;
            _playbackAutomation.cancelPendingActions();
          }
          // Keep the foreground service and wake lock through the internal
          // pause. User pauses and route loss still reach the media session.
          if (state == PlaybackDeckState.paused &&
              _dependencies.isAndroid &&
              !_userPaused &&
              _backgroundPlayback.restarting) {
            return;
          }
          if (_switchingGeneration != 0 &&
              (state == PlaybackDeckState.stopped ||
                  state == PlaybackDeckState.completed ||
                  state == PlaybackDeckState.disposed)) {
            return;
          }
          if (state == PlaybackDeckState.completed) {
            // Only _onComplete knows whether the queue has ended. Reporting
            // a deck's end here tells Android Auto the session paused and
            // releases the service wake lock even during a gapless handoff.
            if (_userPaused || _interruptionActive) {
              _broadcastState(playerState: PlaybackDeckState.paused);
            } else if (_currentKind.isLive && !_shouldIgnoreComplete) {
              // A station that ends dropped its connection and reconnects.
              _broadcastState(
                playerState: PlaybackDeckState.playing,
                loading: true,
              );
            }
            return;
          }
          _broadcastState(playerState: state);
        },
        onError: (Object error, StackTrace stackTrace) {
          // Preparation errors are handled by _loadIndex, including the SAF
          // fallback. Runtime failures must not look like successful completion.
          if (_sourceReady || _switchingGeneration == 0) {
            unawaited(_failures.onRuntimeError(player, error, stackTrace));
          }
        },
      ),
      player.onPositionChanged.listen((position) {
        if (identical(player, _player)) _handlePositionChanged(position);
      }),
      player.onDurationChanged.listen((duration) {
        if (!identical(player, _player) || !_sourceReady) return;
        final current = mediaItem.value;
        // An engine may report a length for a station's stream; it has none.
        if (mediaKindOf(current).isLive) return;
        // The same duration again would rebuild every player surface.
        if (current != null &&
            duration > Duration.zero &&
            current.duration != duration) {
          mediaItem.add(current.copyWith(duration: duration));
        }
      }),
      player.onPlayerComplete.listen((_) {
        if (identical(player, _player)) unawaited(_handlePlayerComplete());
      }),
    ];
  }

  void _reportPlaybackError(
    PlaybackDeck player,
    Object error,
    StackTrace stackTrace,
  ) {
    if (_disposed || !identical(player, _player) || _playbackError != null) {
      return;
    }
    if (_reloadAfterServerDied(error)) return;
    if (_reconnectLive(error)) return;
    _sourceReady = false;
    _playbackError = error is MediaKitFileException
        ? noPlayableAudioMessage
        : error;
    _userPaused = true;
    _pausedByInterruption = false;
    _playbackAutomation.cancelPendingActions();
    _log.e('Playback failed for ${mediaItem.value?.title}', error, stackTrace);
    _broadcastState(playerState: PlaybackDeckState.stopped);
    final generation = _playRequestGeneration;
    unawaited(
      _serializeSourceChange(() async {
        if (_disposed || generation != _playRequestGeneration) return;
        await _cancelTransitions();
        if (_disposed || generation != _playRequestGeneration) return;
        await player.stop();
        safPlayerLyrics.release(player);
      }).catchError((Object error) {
        _log.w('Could not stop failed playback: $error');
      }),
    );
  }

  static const _serverDiedReloadLimit = 2;
  static const _serverDiedReloadDelay = Duration(milliseconds: 500);

  /// Android restarts its media server shortly after it dies, which fails
  /// the playing song on every MediaPlayer. Plays the song again from where
  /// it was, as pressing Play once or twice does, before reporting it.
  bool _reloadAfterServerDied(Object error) {
    if (!'$error'.contains('MEDIA_ERROR_SERVER_DIED') ||
        _index < 0 ||
        _index >= _media.length) {
      return false;
    }
    final position = playbackState.value.position;
    if (_userPaused) {
      // A paused song stays silent; Play loads it again from there.
      _sourceReady = false;
      _pendingRestorePosition = position;
      return true;
    }
    if (_serverDiedReloads >= _serverDiedReloadLimit) return false;
    _serverDiedReloads++;
    final generation = _playRequestGeneration;
    final index = _index;
    _log.w('The media server died; reloading ${mediaItem.value?.title}');
    unawaited(
      Future<void>.delayed(_serverDiedReloadDelay, () {
        if (_disposed || generation != _playRequestGeneration) return null;
        _reloadingAfterServerDied = true;
        return _playIndex(index, recordHistory: false, startPosition: position);
      }),
    );
    return true;
  }

  /// A station that failed or ended lost its connection: it connects again
  /// after a growing wait ([_liveRetryDelays]) instead of giving way to the
  /// next item. False once the tries ran out, for the failure to be
  /// reported. A connection that held [_liveSteady] starts the count over.
  bool _reconnectLive([Object? error]) {
    final media = _current;
    if (_disposed || media == null || !media.kind.isLive || _userPaused) {
      return false;
    }
    if (error is CastUnsupportedMedia || error is UsbOutputUnavailable) {
      return false;
    }
    // One drop can report both a completion and an error.
    if (_liveRetryTimer != null) return true;
    final started = _liveStartedAt;
    _liveStartedAt = null;
    if (started != null && _positionClock.elapsed - started >= _liveSteady) {
      _liveRetries = 0;
    }
    if (_liveRetries >= _liveRetryDelays.length) return false;
    final delay = Duration(seconds: _liveRetryDelays[_liveRetries++]);
    _log.w('Station connection lost; connecting again in ${delay.inSeconds} s');
    _sourceReady = false;
    _broadcastState(playerState: PlaybackDeckState.playing, loading: true);
    final generation = _playRequestGeneration;
    final index = _index;
    _liveRetryTimer = Timer(delay, () {
      _liveRetryTimer = null;
      if (_disposed ||
          generation != _playRequestGeneration ||
          index != _index ||
          _userPaused) {
        return;
      }
      _reconnectingLive = true;
      unawaited(_playIndex(index, recordHistory: false));
    });
    return true;
  }

  Future<void> _cancelPreparation() {
    _interruptStreamSeek();
    _formats.cancelPreparation();
    return _player.cancelPreparation();
  }

  /// Drops a prepared AutoMix or gapless transition.
  Future<void> _cancelTransitions() async {
    await _autoMix.cancel();
    await _gapless.cancel();
  }

  Future<void> _disposeDeck(PlaybackDeck player) async {
    if (identical(player, _interruptedStreamDeck)) {
      _interruptedStreamDeck = null;
    }
    final subscriptions = _playerSubscriptions.remove(player);
    if (subscriptions == null) return;
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    await player.dispose();
    safPlayerLyrics.release(player);
  }

  /// Configures the OS audio session and reacts to interruptions (e.g. another
  /// app like PowerAmp taking audio focus, or headphones unplugged) so playback
  /// pauses and the UI/notification reflect the real state instead of staying
  /// stuck on "playing".
  Future<void> _configureAudioSession() async {
    // audio_session models mobile audio focus; desktop has no equivalent.
    if (isDesktopPlatform) return;
    try {
      final session = await _dependencies.audioSession();
      _audioSession = session;
      await session.configure(const AudioSessionConfiguration.music());
      if (_disposed) return;
      _refreshPlaybackAutomation();

      _subscriptions.add(
        session.interruptionEventStream.listen((event) {
          if (_cast.active) return;
          _log.d(
            'Audio interruption ${event.begin ? 'began' : 'ended'} '
            'type=${event.type} player=${_player.state} '
            'playing=${playbackState.value.playing}',
          );
          if (event.begin) {
            if (event.type == AudioInterruptionType.duck) {
              return;
            }
            // Some calls in other apps take focus for good and never give it
            // back, so only their end can resume the music.
            final permanent = event.type == AudioInterruptionType.unknown;
            if (_holdsUsbDac) {
              unawaited(_keepPlayingOnUsbDac(permanent: permanent));
              return;
            }

            _interruptionActive = true;
            _androidFocusSuspended = _dependencies.isAndroid && !permanent;
            _pausedByInterruption =
                _player.state == PlaybackDeckState.playing ||
                playbackState.value.playing;
            unawaited(
              _pauseForFocusLoss(reason: 'audio interruption').then((_) {
                if (permanent) return _resumeAfterCall();
              }),
            );
          } else {
            if (event.type == AudioInterruptionType.duck) {
              return;
            }

            _interruptionActive = false;
            _androidFocusSuspended = false;
            if (_pausedByInterruption &&
                event.type == AudioInterruptionType.pause &&
                !_playbackAutomation.blocksPlayback) {
              unawaited(_resumeAfterInterruption());
            } else {
              _pausedByInterruption = false;
            }
          }
        }),
      );

      _subscriptions.add(
        session.becomingNoisyEventStream.listen((_) {
          if (_cast.active) return;
          // Direct USB took the DAC from Android, which some phones report
          // as an unplug. A DAC that really left stops its own output.
          if (_holdsUsbDac) {
            _log.i('Becoming noisy ignored: Direct USB holds the DAC');
            return;
          }
          // Headphones unplugged / output route lost.
          final wasPlaying =
              _player.state == PlaybackDeckState.playing ||
              playbackState.value.playing;
          // The same report can arrive while a song load takes the DAC.
          if (directUsbHandover.holds) {
            unawaited(_noisyWhileUsbOpens(wasPlaying: wasPlaying));
            return;
          }
          _pausedByInterruption = false;
          unawaited(
            _pauseForFocusLoss(reason: 'becoming noisy', noisy: wasPlaying),
          );
        }),
      );
    } catch (e) {
      _log.w('Failed to configure audio session: $e');
    }
  }

  void _refreshPlaybackAutomation() {
    if (_disposed) return;
    // Both follow mobile system volume and audio_session routes, which
    // desktop does not use.
    final pauseOnMute =
        !_cast.active &&
        !isDesktopPlatform &&
        _settings.playerMode == 'internal' &&
        _settings.pauseOnMute &&
        !_songsUnchanged;
    // Android and iOS, Android TV included: TVs pair Bluetooth or USB
    // headphones too.
    final headphoneResume =
        !_cast.active &&
            !isDesktopPlatform &&
            _settings.playerMode == 'internal'
        ? _settings.headphoneResume
        : 'off';
    final playOnHeadphonesConnected = headphoneResume == 'always';
    final resumeAfterNoisyPause = headphoneResume == 'after_disconnect';
    final watchDevices = playOnHeadphonesConnected || resumeAfterNoisyPause;
    unawaited(
      _playbackAutomation.configure(
        pauseOnMute: pauseOnMute,
        playOnHeadphonesConnected: playOnHeadphonesConnected,
        resumeAfterNoisyPause: resumeAfterNoisyPause,
      ),
    );
    if (pauseOnMute && _automationVolumeSubscription == null) {
      _automationVolumeSubscription = _dependencies.volumeChanges.listen(
        (volume) => unawaited(_playbackAutomation.volumeChanged(volume)),
        onError: (Object error) =>
            _log.w('Could not monitor media volume: $error'),
      );
    } else if (!pauseOnMute) {
      final subscription = _automationVolumeSubscription;
      _automationVolumeSubscription = null;
      if (subscription != null) unawaited(subscription.cancel());
    }
    final session = _audioSession;
    if (watchDevices && session != null && !_headphoneMonitoringRequested) {
      _headphoneMonitoringRequested = true;
      unawaited(
        _startHeadphoneMonitoring(session, ++_headphoneMonitoringRevision),
      );
    } else if (!watchDevices) {
      _headphoneMonitoringRequested = false;
      _headphoneMonitoringRevision++;
      final subscription = _automationDevicesSubscription;
      _automationDevicesSubscription = null;
      if (subscription != null) unawaited(subscription.cancel());
    }
    _refreshOutputMonitoring();
  }

  Future<void> _startHeadphoneMonitoring(
    AudioSession session,
    int revision,
  ) async {
    try {
      // Query a fresh baseline. devicesStream can replay an old inventory
      // after monitoring was disabled, which would look like a new connection.
      final devices = await session.getDevices();
      if (_disposed || revision != _headphoneMonitoringRevision) return;
      unawaited(_playbackAutomation.devicesChanged(devices));
      _automationDevicesSubscription = session.devicesChangedEventStream
          .asyncMap((_) => session.getDevices())
          .listen(
            (devices) => unawaited(_playbackAutomation.devicesChanged(devices)),
            onError: (Object error) =>
                _log.w('Could not monitor headphone connections: $error'),
          );
    } catch (error) {
      _log.w('Could not monitor headphone connections: $error');
    }
  }

  bool get _shouldIgnoreComplete =>
      _switchingGeneration != 0 ||
      _failures.checking ||
      _interruptionActive ||
      _userPaused ||
      _playbackError != null;

  /// Direct USB playing on a DAC that Android's mixer no longer reaches.
  /// Another app cannot sound through it, so its focus does not pause.
  bool get _holdsUsbDac =>
      _player.isDirect &&
      _player.state == PlaybackDeckState.playing &&
      usbAudioStatus.value.driver == 'usb_direct' &&
      usbAudioStatus.value.reason == 'active';

  /// An unplug report while a Direct USB load takes the DAC counts only if
  /// the load ends without Direct USB holding it (the DAC really left).
  Future<void> _noisyWhileUsbOpens({required bool wasPlaying}) async {
    final generation = _playRequestGeneration;
    final check = ++_usbNoisyCheck;
    _log.i('Becoming noisy deferred: Direct USB is taking the DAC');
    // Two minutes covers the minute a load can wait for USB access.
    for (var tick = 0; tick < 1200; tick++) {
      if (!directUsbHandover.holds) break;
      if (_player.isDirect) {
        _log.i('Becoming noisy ignored: Direct USB took the DAC');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (_disposed ||
          check != _usbNoisyCheck ||
          generation != _playRequestGeneration) {
        return;
      }
    }
    if (directUsbHandover.holds) return;
    _pausedByInterruption = false;
    await _pauseForFocusLoss(reason: 'becoming noisy', noisy: wasPlaying);
  }

  /// Keeps playing through a lost focus, unless a call takes it. A call can
  /// set its mode just after taking focus, so it is asked again a second on.
  Future<void> _keepPlayingOnUsbDac({required bool permanent}) async {
    final check = ++_usbFocusCheck;
    _log.i('Audio interruption ignored: Direct USB holds the DAC');
    for (final wait in const [Duration.zero, Duration(seconds: 1)]) {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (_disposed || check != _usbFocusCheck || !_holdsUsbDac) return;
      if (!await _dependencies.callActive()) continue;
      if (_disposed || check != _usbFocusCheck || !_holdsUsbDac) return;
      _interruptionActive = true;
      _pausedByInterruption = true;
      await _pauseForFocusLoss(reason: 'a call');
      if (permanent) _playWhenCallEnds(_playRequestGeneration);
      return;
    }
  }

  /// Resumes music a call paused for good once the call ends. A call can
  /// set its mode just after taking focus, so it is asked again a second on.
  Future<void> _resumeAfterCall() async {
    if (!_dependencies.isAndroid || !_pausedByInterruption) return;
    final generation = _playRequestGeneration;
    for (final wait in const [Duration.zero, Duration(seconds: 1)]) {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (_disposed || generation != _playRequestGeneration) return;
      if (!await _dependencies.callActive()) continue;
      if (_disposed || generation != _playRequestGeneration) return;
      _playWhenCallEnds(generation);
      return;
    }
  }

  /// Focus can come back while the phone is still leaving call mode, and a
  /// player resumed into that switch can stall, so it waits for the end.
  Future<void> _resumeAfterInterruption() async {
    final generation = _playRequestGeneration;
    if (_dependencies.isAndroid && await _dependencies.callActive()) {
      if (!_disposed && generation == _playRequestGeneration) {
        _playWhenCallEnds(generation);
      }
      return;
    }
    if (_disposed || generation != _playRequestGeneration) return;
    if (!_pausedByInterruption) return;
    await play();
  }

  /// Plays once no call is active, unless anything paused, skipped or
  /// played meanwhile.
  void _playWhenCallEnds(int generation) {
    final wait = ++_callWait;
    _log.i('Playback waits for the call to end');
    unawaited(() async {
      // A call lasting longer than this is left to the listener.
      for (var second = 0; second < 4 * 3600; second++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        bool stale() =>
            _disposed ||
            wait != _callWait ||
            generation != _playRequestGeneration ||
            !_pausedByInterruption;
        if (stale()) return;
        if (await _dependencies.callActive()) continue;
        if (stale()) return;
        _log.i('Call ended; resuming playback');
        await play();
        return;
      }
    }());
  }

  Future<void> _pauseForFocusLoss({
    required String reason,
    bool noisy = false,
  }) async {
    _log.i('Pausing internal player because of $reason');
    _playbackAutomation.cancelPendingActions();
    // Only a route-loss pause of playing music may resume on reconnect.
    if (noisy) _playbackAutomation.noisyPause();
    try {
      await _pausePlayback();
    } catch (e) {
      _log.w('Failed to pause after audio focus loss: $e');
      if (!_disposed) _broadcastState(playerState: PlaybackDeckState.paused);
    }
  }

  void setSleepTimer(Duration duration) {
    if (duration <= Duration.zero) return;
    _sleepTimer?.cancel();
    _sleepAtEndOfSong = false;
    _sleepChapterEnd = null;
    _pausedBySleepTimer.value = false;
    _sleepMode.value = SleepTimerMode.timed;
    _sleepTimerEnd.value = DateTime.now().add(duration);
    _sleepFade.follow(duration);
    _sleepTimer = Timer(duration, () {
      _sleepTimer = null;
      _sleepTimerEnd.value = null;
      if (_disposed) return;
      _sleepMode.value = SleepTimerMode.off;
      _log.i('Sleep timer elapsed; pausing playback');
      unawaited(_pauseForSleep());
    });
  }

  /// Moves the end of a timer that is running by [more].
  void extendSleepTimer(Duration more) {
    final end = _sleepTimerEnd.value;
    if (end == null) return;
    setSleepTimer(end.difference(DateTime.now()) + more);
  }

  /// Pauses because the sleep timer ended, then returns the volume it took,
  /// unless another timer was set meanwhile.
  Future<void> _pauseForSleep() async {
    _pausedBySleepTimer.value = playbackState.value.playing;
    try {
      await pause();
    } catch (error) {
      _pausedBySleepTimer.value = false;
      _log.w('Failed to pause for the sleep timer: $error');
    } finally {
      if (_sleepMode.value == SleepTimerMode.off) _sleepFade.reset();
    }
  }

  /// Pauses once the song playing ends, whichever song that is after skips.
  /// The next song loads paused, so Play continues the queue. Gapless and
  /// AutoMix stand down meanwhile, so no next song is ever audible: a mix
  /// would start up to a minute before the end and cut the song short. A
  /// crossfade already under way finishes, and the song it brought in is
  /// the one that ends the session.
  void setSleepTimerEndOfSong() {
    cancelSleepTimer();
    _sleepAtEndOfSong = true;
    _sleepMode.value = SleepTimerMode.endOfItem;
    unawaited(_gapless.cancel());
    if (!_autoMix.crossfading) unawaited(_autoMix.cancel());
  }

  /// Pauses where the chapter playing now ends. An item without chapters,
  /// or in its last chapter, pauses at its end as [setSleepTimerEndOfSong].
  /// Moving to another item meanwhile cancels it.
  void setSleepTimerEndOfChapter() {
    final media = _current;
    final chapters = _currentChapters.value;
    final position = playbackState.value.position;
    final end = media == null || !media.kind.isSpoken
        ? null
        : MediaChapters.endOf(
            chapters,
            MediaChapters.indexAt(chapters, position),
          );
    final duration = mediaItem.value?.duration;
    setSleepTimerEndOfSong();
    _sleepMode.value = SleepTimerMode.endOfChapter;
    // A chapter that ends with the file waits for the file's own end.
    if (media == null ||
        end == null ||
        end <= position ||
        (duration != null && end >= duration - const Duration(seconds: 1))) {
      return;
    }
    _sleepAtEndOfSong = false;
    _sleepChapterEnd = (id: media.id, at: end);
  }

  /// Pauses once [position] of the current item crosses the end-of-chapter
  /// sleep point; another item cancels it.
  void _checkChapterSleep(Duration position) {
    final end = _sleepChapterEnd;
    if (end == null) return;
    if (_current?.id != end.id) {
      _sleepChapterEnd = null;
      _sleepMode.value = SleepTimerMode.off;
      return;
    }
    if (position < end.at) return;
    _sleepChapterEnd = null;
    _sleepMode.value = SleepTimerMode.off;
    _log.i('Chapter ended with the sleep timer; pausing');
    unawaited(_pauseForSleep());
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEnd.value = null;
    _sleepAtEndOfSong = false;
    _sleepChapterEnd = null;
    _pausedBySleepTimer.value = false;
    _sleepFade.release();
    _sleepMode.value = SleepTimerMode.off;
  }

  Future<bool> _activateAudioSession(int generation) async {
    if (_cast.active) return true;
    if (isDesktopPlatform) return true;
    try {
      // Android 15+ rejects background focus requests without an active
      // foreground service. Publishing Dart state alone does not await it.
      if (_dependencies.isAndroid) {
        await _dependencies.synchronizePlaybackState();
      }
      if (generation != _playRequestGeneration || _disposed) return false;
      final session = _audioSession ?? await _dependencies.audioSession();
      _audioSession = session;
      // Other media plugins can change the process-wide iOS category/options
      // after initialization. Mixing makes us ineligible for Now Playing.
      if (_dependencies.isIOS) {
        await session.configure(const AudioSessionConfiguration.music());
      }
      if (generation != _playRequestGeneration || _disposed) return false;
      // During a transient loss audio_session still holds the old request.
      // An explicit Play before focus returns must ask Android again.
      if (_androidFocusSuspended) {
        await session.setActive(false);
        _androidFocusSuspended = false;
        if (generation != _playRequestGeneration || _disposed) return false;
      }
      final granted = await session.setActive(true);
      if (!granted) {
        _log.w('Audio focus request was not granted');
        // audio_session keeps a refused request and reports every later one
        // as granted without asking; dropping it makes the next one ask.
        if (_dependencies.isAndroid) await session.setActive(false);
      }
      return granted;
    } catch (e) {
      _log.w('Failed to activate audio session: $e');
      return false;
    }
  }

  // Required on some Android builds because audio_session manages focus.
  Future<void> _claimHardwareMediaButtons() async {
    if (!_dependencies.isAndroid) return;
    try {
      await AudioService.androidForceEnableMediaButtons();
    } catch (e) {
      _log.w('Failed to claim Android media-button routing: $e');
    }
  }

  bool get _waitingForSeekAudio {
    final player = _player;
    return player is ClipPlaybackDeck && player.waitingForSeekAudio;
  }

  AudioProcessingState _mapProcessingState(PlaybackDeckState state) {
    switch (state) {
      case PlaybackDeckState.playing:
        return _waitingForSeekAudio
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready;
      case PlaybackDeckState.paused:
        return AudioProcessingState.ready;
      case PlaybackDeckState.completed:
        return AudioProcessingState.completed;
      case PlaybackDeckState.stopped:
      case PlaybackDeckState.disposed:
        return AudioProcessingState.idle;
    }
  }

  /// The rate the media session reports, so the lock screen, the system
  /// progress and every position extrapolated from the state move at the
  /// real rate: AutoMix's relative rate times [playbackSpeed], where the
  /// output applies it.
  double get _sessionSpeed =>
      _autoMix.rate *
      (_player.tempoSupport == PlaybackTempoSupport.none
          ? 1
          : playbackSpeed.value);

  /// The deck that can take the song playing apart, if there is one: the
  /// engine itself, or the deck that would move the song to such an engine.
  SongPartsDeck? get _songPartsDeck {
    final player = _player;
    final deck = player is ClipPlaybackDeck ? player.inner : player;
    if (deck is SongPartsDeck) return deck;
    return switch (_activeDeck) {
      final SongPartsDeck engine => engine,
      _ => null,
    };
  }

  /// How far the deck playing now is with taking its song apart.
  Future<SongPartsReading> readSongParts() async =>
      await _songPartsDeck?.readSongParts() ?? SongPartsReading.off;

  /// Publishes [playbackTempoSupport], [playbackGainSupport] and
  /// [playbackTakesSongsApart] for the deck playing now.
  void _publishTempoSupport() {
    if (_disposed) return;
    final current = musicPlayerRuntime.handler;
    if (current != null && !identical(current, this)) return;
    playbackTempoSupport.value = _player.tempoSupport;
    playbackTakesSongsApart.value =
        !_cast.active && (_songPartsDeck?.takesSongsApart ?? false);
    playbackGainSupport.value = _cast.active || !_gainApplies
        ? PlaybackGainSupport.none
        : switch (_activeDeck) {
            final AudioplayersPlaybackDeck deck => deck.canRaiseVolume,
            final Media3PlaybackDeck deck => deck.canRaiseVolume,
            WindowsMediaPlaybackDeck() => false,
            _ => true,
          }
        ? PlaybackGainSupport.full
        : PlaybackGainSupport.lowerOnly;
  }

  /// A new speed, or a deck that now applies it differently: the session
  /// reports the new rate from the position reached at the old one.
  void _tempoChanged() {
    if (_disposed) return;
    _publishTempoSupport();
    final state = playbackState.value;
    final speed = _sessionSpeed;
    if (state.speed == speed) return;
    playbackState.add(
      state.copyWith(updatePosition: state.position, speed: speed),
    );
  }

  void _broadcastState({PlaybackDeckState? playerState, bool? loading}) {
    final state = playerState ?? _player.state;
    final failed = _playbackError != null;
    final playing = !failed && state == PlaybackDeckState.playing;
    if (playing && !_userPaused) _pausedBySleepTimer.value = false;
    _publishTempoSupport();

    playbackState.add(
      playbackState.value.copyWith(
        controls: _runtime.notification.controls(
          playing: playing,
          item: mediaItem.value,
          shuffle: _shuffle,
        ),
        systemActions: _systemActions(mediaKindOf(mediaItem.value)),
        androidCompactActionIndices: _runtime.notification.compactIndices(
          mediaItem.value,
        ),
        processingState: failed
            ? AudioProcessingState.error
            : (loading == true)
            ? AudioProcessingState.loading
            : _mapProcessingState(state),
        errorCode: failed ? 1 : null,
        // The system can show this text too.
        errorMessage: failed ? userFacingErrorMessage(_playbackError) : null,
        playing: playing,
        queueIndex: _index >= 0 ? _index : null,
        speed: _sessionSpeed,
        shuffleMode: _shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: _repeatMode,
      ),
    );
  }

  void refreshNotificationControls() {
    if (_disposed) return;
    final state = playbackState.value;
    playbackState.add(
      state.copyWith(
        // copyWith creates a fresh updateTime; keep the extrapolated position
        // so changing a star or theme cannot pull the scrubber backwards.
        updatePosition: state.position,
        controls: _runtime.notification.controls(
          playing: state.playing,
          item: mediaItem.value,
          shuffle: _shuffle,
        ),
        androidCompactActionIndices: _runtime.notification.compactIndices(
          mediaItem.value,
        ),
      ),
    );
  }

  /// What the system media session may ask of [kind]: a station cannot
  /// seek; an episode or audiobook file also skips by seconds.
  static Set<MediaAction> _systemActions(MediaKind kind) => switch (kind) {
    MediaKind.song => const {
      MediaAction.seek,
      MediaAction.seekForward,
      MediaAction.seekBackward,
      MediaAction.skipToPrevious,
      MediaAction.skipToNext,
    },
    MediaKind.radio => const {
      MediaAction.skipToPrevious,
      MediaAction.skipToNext,
    },
    MediaKind.episode || MediaKind.book => const {
      MediaAction.seek,
      MediaAction.seekForward,
      MediaAction.seekBackward,
      MediaAction.skipToPrevious,
      MediaAction.skipToNext,
      MediaAction.fastForward,
      MediaAction.rewind,
    },
  };

  bool _savingNotificationFavorite = false;
  bool _changingNotificationShuffle = false;

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == PlaybackNotification.favoriteAction) {
      final item = mediaItem.value;
      if (item == null || _savingNotificationFavorite) return;
      _savingNotificationFavorite = true;
      try {
        final loved = await _runtime.toggleFavorite(item);
        final current = mediaItem.value;
        if (!_disposed &&
            loved != null &&
            current?.id == item.id &&
            current?.extras?['source'] == item.extras?['source']) {
          // Widget/provider rebuilds may wait for a frame while the app is
          // backgrounded. Publish the persisted result directly to the OS.
          _runtime.updateFavorite(item, loved);
        }
      } catch (error) {
        _log.w('Notification favorite failed: $error');
      } finally {
        _savingNotificationFavorite = false;
      }
    } else if (name == PlaybackNotification.shuffleAction) {
      if (mediaItem.value == null || _changingNotificationShuffle) return;
      _changingNotificationShuffle = true;
      try {
        await setShuffleMode(
          _shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all,
        );
      } catch (error) {
        _log.w('Notification shuffle failed: $error');
      } finally {
        _changingNotificationShuffle = false;
      }
    } else {
      return super.customAction(name, extras);
    }
  }

  void _broadcastPosition(
    Duration position, {
    bool force = false,
    Duration? readAt,
    AudioProcessingState? processingState,
  }) {
    final now = DateTime.now();
    final lastAt = _lastPositionBroadcastAt;
    final elapsed = lastAt == null ? null : now.difference(lastAt);
    final moved = (position - _lastBroadcastPosition).abs();
    if (!force &&
        elapsed != null &&
        elapsed < _positionBroadcastInterval &&
        moved < _positionBroadcastInterval) {
      return;
    }
    _lastPositionBroadcastAt = now;
    _lastPositionReadAt = readAt ?? _positionClock.elapsed;
    _lastBroadcastPosition = position;
    if (force) _positionCheckDue = true;
    final state = playbackState.value;
    playbackState.add(
      state.copyWith(
        updatePosition: position,
        processingState: processingState ?? state.processingState,
        speed: _sessionSpeed,
      ),
    );
  }

  /// Whether a position tick of [player] can change anything. The handler
  /// ignores other decks and songs still switching. The gate above passes
  /// a position [_positionBroadcastInterval] after the engine read the last
  /// one (which arrived a round trip later), and the session is saved every
  /// [_positionPersistInterval]. After a forced broadcast the next tick
  /// still reads the engine, which may be far from the published position.
  /// AutoMix, gapless playback and Autoplay get every tick they act on.
  bool _wantsPosition(PlaybackDeck player) {
    if (!identical(player, _player) ||
        !_sourceReady ||
        _switchingGeneration != 0) {
      return false;
    }
    final now = _positionClock.elapsed;
    final readAt = _lastPositionReadAt;
    final persistedAt = _lastPeriodicPersistAt;
    if (!_positionCheckDue &&
        readAt != null &&
        now - readAt < _positionBroadcastInterval - _positionQueryAllowance &&
        persistedAt != null &&
        DateTime.now().difference(persistedAt) <
            _positionPersistInterval - _positionQueryAllowance) {
      final estimate = _lastBroadcastPosition + (now - readAt) * _sessionSpeed;
      final chapterSleep = _sleepChapterEnd?.at;
      if ((chapterSleep == null ||
              chapterSleep - estimate > _positionBroadcastInterval) &&
          !_autoMix.wantsPosition(estimate) &&
          !_gapless.wantsPosition(estimate) &&
          !_autoplay.wouldFill) {
        return false;
      }
    }
    _positionQueriedAt = now;
    return true;
  }

  void _handlePositionChanged(Duration position) {
    if (!_sourceReady || _switchingGeneration != 0) return;
    if (_dependencies.isAndroid) _backgroundPlayback.observe(position);
    final readAt = _positionQueriedAt;
    _positionQueriedAt = null;
    _positionCheckDue = false;
    // A Link seek holds the clock until the deck reports real progress.
    // Publish the first sample even if it only moved a few milliseconds.
    final resumed =
        playbackState.value.processingState == AudioProcessingState.buffering;
    _broadcastPosition(
      position,
      readAt: readAt,
      force: resumed,
      processingState: resumed ? AudioProcessingState.ready : null,
    );
    _autoMix.onPosition(position);
    _prefetch.onPosition(position);
    _gapless.onPosition(position);
    unawaited(_autoplay.fill());
    _checkChapterSleep(position);
    if (_restoringSession ||
        _player.state != PlaybackDeckState.playing ||
        _media.isEmpty ||
        _index < 0 ||
        _index >= _media.length) {
      return;
    }

    final now = DateTime.now();
    final lastPersistAt = _lastPeriodicPersistAt;
    if (lastPersistAt != null &&
        now.difference(lastPersistAt) < _positionPersistInterval) {
      return;
    }
    _lastPeriodicPersistAt = now;
    unawaited(_persistSession(position: position));
    _saveProgress(_media[_index], position);
  }

  /// Records how far the episode or audiobook file [media] got, at
  /// [position] of [duration] (the published length when null). Songs and
  /// stations keep no progress. A zero position says nothing new unless
  /// the listener [chose] it, as by seeking to the start.
  void _saveProgress(
    PlayableMedia? media,
    Duration position, {
    Duration? duration,
    bool finished = false,
    bool chose = false,
  }) {
    if (media == null || !media.kind.isSpoken) return;
    if (!finished && !chose && position <= Duration.zero) return;
    final item = mediaItem.value;
    final length =
        duration ??
        (item?.id == media.id ? item?.duration : null) ??
        media.duration;
    final store = _dependencies.progressStore;
    final collection = media.collectionId ?? '';
    _progressWrite = _progressWrite.then((_) async {
      try {
        if (finished && (length == null || length <= Duration.zero)) {
          await store.setFinished(
            mediaId: media.id,
            kind: media.kind,
            collectionId: collection,
            finished: true,
          );
          return;
        }
        await store.save(
          mediaId: media.id,
          kind: media.kind,
          collectionId: collection,
          position: finished ? length! : position,
          duration: length,
        );
      } catch (error) {
        _log.w('Could not save the listening position: $error');
      }
    });
  }

  /// Where the episode or audiobook file [media] picks up: its stored
  /// position, a little earlier after a break when the setting asks.
  Future<Duration> _storedResume(PlayableMedia media) async {
    try {
      await _progressWrite;
      final progress = await _dependencies.progressStore.read(media.id);
      return progress?.resumeAt(
            DateTime.now(),
            rewind: _settings.resumeRewind,
          ) ??
          Duration.zero;
    } catch (error) {
      _log.w('Could not read the listening position: $error');
      return Duration.zero;
    }
  }

  late final PlaybackNormalizationCache _normalizationCache;
  int _normalizationGeneration = 0;

  /// A batch can finish other songs while the playing song's gain is being
  /// read. Only invalidate the volume request or transition using this file.
  Future<void> onReplayGainChanged(String source) async {
    _normalizationCache.invalidate(source);
    if (_settings.playbackNormalization) {
      if (_current?.source == source) _normalizationGeneration++;
      if (_gapless._next?.source == source) await _gapless.cancel();
      if (_autoMix._next?.source == source && !_autoMix.crossfading) {
        await _autoMix.cancel();
      }
    }
    await _retireTaggedCopies(source);
    if (!_disposed &&
        _settings.playbackNormalization &&
        _current?.source == source) {
      reapplyNormalization();
    }
  }

  /// Retires the playback copies made before [source]'s tags changed, so the
  /// next play and metadata probe read the edited file. A copy a deck plays,
  /// or is about to open, stays on disk until the deck lets go of it.
  Future<void> _retireTaggedCopies(String source) async {
    await _sourceCache.invalidate(source, waitForPending: true);
    // A FLAC copy carries the tags it was made with.
    await _formats.invalidate(source);
  }

  Future<double> _normalizationVolumeFor(
    PlayableMedia media,
    String path, {
    required bool playing,
    String? cacheKey,
    String? displayName,
  }) async {
    if (!_settings.playbackNormalization ||
        _songsUnchanged ||
        _player.isDirect) {
      return 1.0;
    }
    final automatic = _settings.playbackNormalizationAutomatic;
    final album = _settings.playbackNormalizationMode == 'album';
    final gains = automatic
        ? await _libraryGainsFor(media, playing: playing)
        : null;
    final library = album ? gains?.album : gains?.track;
    final preamp = library?.preampDb ?? _settings.playbackNormalizationPreamp;
    // Speech is quieter than most songs, so it follows the pre-amp only.
    final untagged = media.kind.isSong ? library?.untaggedGainDb ?? 0.0 : 0.0;
    if (const {
          'network',
          'http',
          'https',
        }.contains(Uri.tryParse(path)?.scheme) ||
        // A network song keeps its loudness whether or not it is cached.
        _prefetch.owns(path)) {
      return PlaybackNormalizationCache.untaggedVolume(preamp + untagged);
    }
    return _normalizationCache.volumeFor(
      path,
      cacheKey: cacheKey,
      displayName: displayName,
      preampDb: preamp,
      untaggedGainDb: untagged,
      preferAlbumGain: album,
      boost: _settings.playbackNormalizationBoost && !automatic,
    );
  }

  /// The Library's gains each song started with.
  final _startGains = Expando<({LibraryGains? gains})>();

  /// The gains that decide the automatic pre-amp for [media]. A song
  /// [playing] keeps those it started with: a quieter song that comes into
  /// the Library meanwhile counts from the next one on.
  Future<LibraryGains?> _libraryGainsFor(
    PlayableMedia media, {
    required bool playing,
  }) async {
    if (playing) {
      if (_startGains[media]?.gains case final kept?) return kept;
    }
    final preamp = _dependencies.automaticPreamp;
    await preamp.load();
    final gains = preamp.value.gains;
    _startGains[media] = (gains: gains);
    return gains;
  }

  /// The Library was read for the first time since the automatic pre-amp was
  /// turned on, while a song played without it.
  void _automaticPreampChanged() {
    final media = _current;
    if (_disposed ||
        media == null ||
        !_settings.playbackNormalizationAutomatic ||
        _dependencies.automaticPreamp.value.gains == null) {
      return;
    }
    final started = _startGains[media];
    if (started != null && started.gains == null) reapplyNormalization();
  }

  bool get _gainApplies => !_songsUnchanged && !_player.isDirect;

  double? _ownGainOf(PlayableMedia media) =>
      switch (SongGainStore.keyFor(media)) {
        final key? => _dependencies.songGainStore.valueFor(key),
        null => null,
      };

  /// The gain [media] plays at, in dB: the one its slider tries, its own,
  /// else the setting.
  double _gainFor(PlayableMedia media) =>
      (identical(media, _current) ? _gainPreview : null) ??
      _ownGainOf(media) ??
      _settings.playbackGain;

  /// The volume the song [media] starts at from [path], or goes on at while
  /// [playing]: normalization, then the listener's gain. Each deck holds it
  /// to what it can raise.
  Future<double> _volumeFor(
    PlayableMedia media,
    String path, {
    bool playing = false,
    String? cacheKey,
    String? displayName,
  }) async {
    final normalized = await _normalizationVolumeFor(
      media,
      path,
      playing: playing,
      cacheKey: cacheKey,
      displayName: displayName,
    );
    return _gainApplies
        ? normalized * volumeOfGain(_gainFor(media))
        : normalized;
  }

  /// Keeps [db] for the current song, show or book; null returns it to the
  /// setting. Nothing happens for a station.
  Future<void> setOwnGain(double? db) async {
    final media = _current;
    final key = media == null ? null : SongGainStore.keyFor(media);
    if (key == null) return;
    final store = _dependencies.songGainStore;
    await (db == null
        ? store.remove(key)
        : store.save(key, playbackGainFromJson(db)));
  }

  /// Plays the current item at [db] without keeping it; null ends that.
  void previewGain(double? db) {
    if (_gainPreview == db) return;
    _gainPreview = db;
    _applyVolume();
  }

  /// A gain was kept, forgotten or loaded: the current item takes its own.
  void _ownGainsChanged() {
    final media = _current;
    if (_disposed || media == null) return;
    final own = _ownGainOf(media);
    if (own == _ownGain.value) return;
    _ownGain.value = own;
    reapplyNormalization();
  }

  /// What the active output path applies to the playing track, for the
  /// audio information sheet.
  PlaybackProcessing get processing {
    final player = _activeDeck;
    final applied = switch (player) {
      AudioplayersPlaybackDeck() => min(
        _normalizationVolume,
        player.maximumAppliedGain,
      ),
      Media3PlaybackDeck() => min(
        _normalizationVolume,
        player.maximumAppliedGain,
      ),
      WindowsMediaPlaybackDeck() => min(_normalizationVolume, 1.0),
      _ => _normalizationVolume,
    };
    // Where the output cannot raise the song as asked, the gain falls short.
    final current = _current;
    final asked = current == null || !_gainApplies
        ? 1.0
        : volumeOfGain(_gainFor(current));
    final normalization = min(
      _normalizationVolume / asked,
      applied / min(asked, 1.0),
    );
    return PlaybackProcessing(
      normalizationGain: normalization,
      gain: normalization > 0 ? applied / normalization : 1,
      direct: _player.isDirect,
      autoMixRate: _autoMix.rate,
      equalizerActive:
          _sourceReady &&
          switch (player) {
            AudioplayersPlaybackDeck() => player.appliesEqualizer,
            Media3PlaybackDeck() => equalizerApplied(player.playerId),
            MediaKitPlaybackDeck() => equalizerApplied(player.playerId),
            _ => false,
          },
      castDevice: _cast.active ? _cast.output?.deviceName ?? '' : null,
      normalizationBypassed:
          _cast.active ||
          _player.isDirect ||
          _songsUnchanged ||
          _current?.isNetwork == true,
    );
  }

  PlaybackDeck get _activeDeck => _engineFor(_player);

  static PlaybackDeck _engineFor(PlaybackDeck player) => switch (player) {
    ClipPlaybackDeck(inner: SwitchingPlaybackDeck(:final activeDeck)) =>
      activeDeck,
    ClipPlaybackDeck(:final inner) => inner,
    SwitchingPlaybackDeck(:final activeDeck) => activeDeck,
    final deck => deck,
  };

  Future<void> refreshOutputStatus() async {
    final player = _activeDeck;
    if (player is AudioplayersPlaybackDeck) await player.refreshNativeStatus();
  }

  /// The playing song now plays at another loudness, such as a Dolby song
  /// Windows just measured, or every song may after a Dolby loudness change:
  /// normalization applies again.
  void _playedLoudnessChanged() {
    if (_disposed || !_settings.playbackNormalization) return;
    if (_index < 0 || _index >= _media.length) return;
    final path = playbackPlayedLoudnessChanges.path;
    if (path != null && _media[_index].source != path) return;
    reapplyNormalization();
  }

  /// Re-applies normalization and gain to the playing track when a setting
  /// flips; a prepared song prepares again at its new volume.
  void reapplyNormalization() => _applyVolume(cancelTransitions: true);

  void _applyVolume({bool cancelTransitions = false}) {
    final index = _index;
    final generation = _playRequestGeneration;
    final normalizationGeneration = ++_normalizationGeneration;
    if (index < 0 || index >= _media.length) return;
    bool current() =>
        !_disposed &&
        _index == index &&
        index < _media.length &&
        generation == _playRequestGeneration &&
        normalizationGeneration == _normalizationGeneration;
    unawaited(() async {
      if (cancelTransitions) await _cancelTransitions();
      if (!current()) return;
      final item = _media[index];
      var media = item;
      if (isCueVirtualPath(media.source)) {
        final cue = await _cue.resolve(media.source);
        if (cue == null) return;
        media = _cueAudio(media, cue);
      }
      // The decoder may still hold a copy from before the edit. The native
      // metadata reader opens the original document on a cache miss.
      final volume = await _volumeFor(item, media.source, playing: true);
      if (!current()) return;
      try {
        await _player.setVolume(volume);
        if (current()) _normalizationVolume = volume;
      } catch (e) {
        _log.w('Failed to apply the song volume: $e');
      }
    }());
  }

  Future<String?> _resolveSource(PlayableMedia media) async {
    // A CUE track resolves through its audio file ([_cueAudio]).
    if (isCueVirtualPath(media.source) ||
        _dependencies.sourceDeletionEvents.isDeleting(media.source)) {
      return null;
    }
    if (media.source.startsWith('network://')) {
      try {
        final copy = await _dependencies.offlineCopy(media.source);
        if (copy != null) {
          final resolved = copy.startsWith('content://')
              ? await _resolveContentCopy(copy)
              : copy;
          if (resolved != null) return resolved;
        }
      } catch (_) {
        // An unavailable local copy leaves the server source usable.
      }
      // A whole prefetched copy opens as a local file on every engine; a
      // song still downloading streams from the server instead.
      if (await _prefetch.lookup(media.source) case final cached?) {
        return cached;
      }
      try {
        return await _dependencies.resolveNetworkSource(media.source);
      } catch (_) {
        _log.w('Network source is unavailable');
        return null;
      }
    }
    if (media.originSource case final origin?) {
      if (!await fileExists(media.source)) {
        if (await _prefetch.lookup(origin) case final cached?) return cached;
        try {
          return await _dependencies.resolveNetworkSource(origin);
        } catch (_) {
          return null;
        }
      }
    }
    if (!media.isContentUri || !_dependencies.isAndroid) {
      if (_runtime.arrivingFile(media.source) case final arriving?) {
        return arriving.url;
      }
      // A song a paired phone sent whose received copy is gone: the phone
      // sends it again, else it is unavailable.
      try {
        final recovered = await _dependencies.recoverMissingFile(media.source);
        if (recovered != null) return recovered;
        if (!media.isContentUri) return media.source;
      } catch (error) {
        _log.w('Song file is gone and could not be fetched again: $error');
        return null;
      }
    }
    final resolved = await _resolveContentCopy(media.source);
    if (resolved == null && media.originSource != null) {
      try {
        return await _dependencies.resolveNetworkSource(media.originSource!);
      } catch (_) {}
    }
    return resolved;
  }

  Future<String?> _resolveContentCopy(String source) async {
    final read = Object();
    await safPlayerLyrics.hold(read, source);
    try {
      return await _sourceCache.resolve(source);
    } finally {
      safPlayerLyrics.release(read);
    }
  }

  Future<void> _cleanupPendingResolvedPaths() => _sourceCache.releaseUnpinned();

  void _markSessionQueueChanged() => _sessionWriter.queueChanged();

  PlaybackSessionQueue _sessionQueue() {
    final media = List.of(_media);
    final original = _originalQueueOrder;
    if (original == null) return (media: media, originalIndices: null);
    final ranks = Map<MediaItem, int>.identity();
    for (var i = 0; i < original.length; i++) {
      ranks[original[i]] = i;
    }
    return (
      media: media,
      originalIndices: [
        for (var i = 0; i < _media.length; i++) ranks[_queueItems[i]] ?? i,
      ],
    );
  }

  void _applyQueueOrder(List<MediaItem> order) {
    final current = _index >= 0 && _index < _queueItems.length
        ? _queueItems[_index]
        : null;
    final media = Map<MediaItem, PlayableMedia>.identity();
    for (var i = 0; i < _media.length; i++) {
      media[_queueItems[i]] = _media[i];
    }
    _queueItems
      ..clear()
      ..addAll(order);
    _media
      ..clear()
      ..addAll(order.map((item) => media[item]!));
    _index = current == null
        ? -1
        : order.indexWhere((item) => identical(item, current));
    _playHistory.clear();
    if (_index >= 0) _playHistory.add(_index);
  }

  /// Shuffles the queue so that [first] (the current song by default) opens
  /// it. Autoplay additions keep their order after the chosen songs, and
  /// songs queued ahead of the list theirs after the current one.
  void _shuffleQueue([int? first]) {
    _originalQueueOrder ??= List.of(_queueItems);
    final start = first ?? _index;
    final rest = first == null && start >= 0 && _settings.queuePlaysFirst
        ? _queuedAheadEnd
        : start + 1;
    bool waits(int i) => i > start && i < rest;
    final manual = [
      for (var i = 0; i < _media.length; i++)
        if (i == start || !_media[i].autoplay && !waits(i)) i,
    ];
    // A queued song shuffled among the others is one of the list again.
    for (final i in manual) {
      if (i != start) _media[i] = _media[i].markQueuedAhead(false);
    }
    final order = buildShuffledQueueOrder(
      mediaCount: manual.length,
      currentIndex: manual.indexOf(start),
      random: _random,
    );
    _applyQueueOrder([
      if (start >= 0) _queueItems[start],
      for (var i = start + 1; i < rest; i++) _queueItems[i],
      for (final index in order)
        if (manual[index] != start) _queueItems[manual[index]],
      for (var i = 0; i < _media.length; i++)
        if (i != start && _media[i].autoplay) _queueItems[i],
    ]);
  }

  /// The queue index that opens the next repeat-all pass. In shuffle mode it
  /// is a random queued song, not an Autoplay addition, other than the one
  /// that just finished.
  int _repeatPassStart() {
    if (!_shuffle || !_currentKind.isSong) return 0;
    final candidates = [
      for (var i = 0; i < _media.length; i++)
        if (i != _index && !_media[i].autoplay) i,
    ];
    if (candidates.isEmpty) return 0;
    return candidates[_random.nextInt(candidates.length)];
  }

  /// Returns to the start for repeat all and gives the index to play. In
  /// shuffle mode each pass plays in a new order that opens with [start],
  /// so the queue does not loop through the same order again.
  int _beginRepeatPass(int start) {
    if (!_shuffle ||
        !_currentKind.isSong ||
        start < 0 ||
        start >= _media.length) {
      return 0;
    }
    _shuffleQueue(start);
    _markSessionQueueChanged();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    return 0;
  }

  /// Puts new [items] in the order before shuffling too: behind [after], or
  /// behind every chosen song.
  void _rememberEnqueued(List<MediaItem> items, {MediaItem? after}) {
    final original = _originalQueueOrder;
    if (original == null) return;
    if (after != null) {
      final at = original.indexWhere((item) => identical(item, after));
      if (at >= 0) return original.insertAll(at + 1, items);
    }
    final current = _queueItems[_index];
    final at = original.indexWhere((item) => identical(item, current));
    final firstAutoplay = original.indexWhere(
      (item) => item.extras?['autoplay'] == true && !identical(item, current),
      max(0, at + 1),
    );
    original.insertAll(
      firstAutoplay >= 0 ? firstAutoplay : original.length,
      items,
    );
  }

  /// Persists the queue only when it changed. Periodic position updates write
  /// fixed-size scalar columns, avoiding full queue JSON serialization every
  /// ten seconds for large playback sessions.
  Future<void> _persistSession({Duration? position}) {
    if (_restoringSession) return Future<void>.value();
    if (_media.isEmpty || _index < 0 || _index >= _media.length) {
      return _sessionWriter.clear();
    }
    return _sessionWriter.persist(
      queue: _sessionQueue,
      index: _index,
      // A station resumes live, never at a position.
      position: _media[_index].kind.isLive
          ? Duration.zero
          : position ?? Duration.zero,
      shuffle: _shuffle,
      repeatMode: _repeatMode.name,
    );
  }

  Future<Duration> _currentPositionForPersist() async {
    // During restore/source preparation the engine may report a stale zero (or
    // the previous source). The broadcast position already represents the
    // intended start point for the current queue item.
    if (!_sourceReady) return playbackState.value.position;
    try {
      final position = await _player.getCurrentPosition();
      if (position != null) return position;
    } catch (_) {}
    return playbackState.value.position;
  }

  /// Flushes the live engine position and every older queued session write.
  /// Called when the app leaves the foreground so a normal restart resumes at
  /// the latest audible point rather than the beginning of the track.
  Future<void> persistCurrentSession() async {
    if (_media.isEmpty || _index < 0 || _index >= _media.length) return;
    final position = await _currentPositionForPersist();
    _lastPeriodicPersistAt = DateTime.now();
    _saveProgress(_current, position);
    await _persistSession(position: position);
  }

  /// The queue's songs in the order before shuffling, from each song's stored
  /// place in it; the play order when [ranks] do not fit the queue.
  List<MediaItem> _orderFromRanks(List<int>? ranks) {
    final order = [for (var i = 0; i < _queueItems.length; i++) i];
    if (ranks?.length == order.length) {
      order.sort((a, b) => ranks![a].compareTo(ranks[b]));
    }
    return order.map((i) => _queueItems[i]).toList();
  }

  /// Restores a persisted session paused: queue and current track become
  /// visible (mini player included) without loading any source; the first
  /// play() prepares the source directly at the saved position.
  Future<void> restoreSession({
    required List<PlayableMedia> items,
    required int index,
    required Duration position,
    required bool shuffle,
    List<int>? originalOrder,
    bool queueNeedsRewrite = false,
    bool replaceStoppedQueue = false,
    AudioServiceRepeatMode repeatMode = AudioServiceRepeatMode.none,
  }) async {
    if (items.isEmpty) return;
    // Network songs show their stored covers from the first item.
    if (items.any(
      (item) => item.coverReference != null || CoverStore.fetches(item.source),
    )) {
      await _dependencies.coverStore.warmUp();
      if (_disposed) return;
    }
    // A station comes back live; an episode or audiobook file where its own
    // progress stands, which the first play reads again.
    final restored = items[index.clamp(0, items.length - 1)];
    if (restored.kind.isLive) {
      position = Duration.zero;
    } else if (restored.kind.isSpoken) {
      position = await _storedResume(restored);
      if (_disposed) return;
    }
    // Never clobber a session the user already started this launch.
    if (_index >= 0 || (_media.isNotEmpty && !replaceStoppedQueue)) return;
    _restoringSession = true;
    _queueGeneration++;
    try {
      _media
        ..clear()
        ..addAll(items);
      _queueItems
        ..clear()
        ..addAll(items.map(_toMediaItem));
      _index = index.clamp(0, items.length - 1);
      _shuffle = shuffle;
      _originalQueueOrder = shuffle ? _orderFromRanks(originalOrder) : null;
      // Resuming loads the source without recording a play. Keep the current
      // queue entry as the way back from the first skip or manual jump.
      _playHistory.clear();
      if (_shuffle && _currentKind.isSong) _playHistory.add(_index);
      _repeatMode = repeatMode;
      _pendingRestorePosition = position > Duration.zero ? position : null;
      _sourceReady = false;
      _lastPeriodicPersistAt = null;
      _sessionWriter.queueRestored(needsRewrite: queueNeedsRewrite);
      queue.add(List<MediaItem>.unmodifiable(_queueItems));
      _covers.publish(_toMediaItem(_media[_index]));
      _covers.fetchFor(_media[_index]);
      _becameCurrent(_media[_index]);
      if (position > Duration.zero) {
        playbackState.add(
          playbackState.value.copyWith(updatePosition: position),
        );
      }
      _broadcastState(playerState: PlaybackDeckState.paused);
    } finally {
      _restoringSession = false;
    }
    if (queueNeedsRewrite) {
      await _persistSession(position: position);
    }
    _autoplay.updateMode();
  }

  /// Shows the restored song's cover from its file when the saved session
  /// kept none, as playing it would. The desktop backend reads files only
  /// once extensions are ready, which may be after the restore.
  Future<void> recoverRestoredArtwork() async {
    if (_index < 0 || _index >= _media.length) return;
    final media = _media[_index];
    if (media.isNetwork) return;
    await _recoverEmbeddedArtwork(media, _playRequestGeneration);
  }

  /// Follows [media] becoming the current item: its chapters, the speed it
  /// plays at, and no stream of another item left open.
  void _becameCurrent(PlayableMedia media) {
    _releaseStreams(keep: media.id);
    final chapters = ++_chapterGeneration;
    if (_currentChapters.value.isNotEmpty) _currentChapters.value = const [];
    if (!media.kind.isSong) {
      unawaited(
        _dependencies.chapters.of(media).then((found) {
          if (_disposed ||
              chapters != _chapterGeneration ||
              _current?.id != media.id) {
            return;
          }
          _currentChapters.value = found;
        }),
      );
    }
    _applyItemSpeed(media);
    _gainPreview = null;
    _ownGain.value = _ownGainOf(media);
  }

  /// A song plays at its own speed and pitch when it keeps them, else the
  /// app's; a station plays at 1, and an episode or book file at its
  /// show's or book's own speed when it keeps one.
  void _applyItemSpeed(PlayableMedia media) {
    _runtime.naturalPitch = !media.kind.isSong;
    final own = _ownTempo(media);
    _songTempo.value = own;
    _runtime.songTempo = own;
    final collection = media.kind.isSpoken ? media.collectionId : null;
    if (collection != null && collection == _speedCollection) return;
    _speedCollection = collection;
    final generation = ++_speedGeneration;
    _collectionSpeed.value = null;
    _runtime.itemSpeed = media.kind.isLive ? 1 : null;
    if (collection == null) return;
    unawaited(() async {
      double? speed;
      try {
        speed = await _dependencies.progressStore.speedFor(collection);
      } catch (error) {
        _log.w('Could not read the speed of this show or book: $error');
      }
      if (_disposed || generation != _speedGeneration) return;
      _collectionSpeed.value = speed;
      _runtime.itemSpeed = speed;
    }());
  }

  /// Plays the current show or book at [speed] from now on, and keeps it
  /// for its other items; null returns it to the app's speed. Nothing
  /// happens for a song or a station.
  Future<void> setCollectionSpeed(double? speed) async {
    final media = _current;
    final collection = media?.collectionId;
    if (media == null || !media.kind.isSpoken || collection == null) return;
    _speedGeneration++;
    _speedCollection = collection;
    _collectionSpeed.value = speed;
    _runtime.itemSpeed = speed;
    await _dependencies.progressStore.setSpeed(collection, speed);
  }

  /// The tempo [media] keeps for itself; null for any item but a song.
  SongTempo? _ownTempo(PlayableMedia media) => media.kind.isSong
      ? _dependencies.songTempoStore.tempoFor(SongTempoStore.keyFor(media))
      : null;

  /// Whether songs [a] and [b] play at the same speed and pitch, so one
  /// can follow the other on a prepared deck.
  bool _sameTempo(PlayableMedia a, PlayableMedia b) =>
      !a.kind.isSong ||
      !b.kind.isSong ||
      _runtime.songTempoFor(_ownTempo(a)) ==
          _runtime.songTempoFor(_ownTempo(b));

  /// Plays the current song at [tempo] from now on, and whenever it plays
  /// again; null returns it to the app's speed and pitch. Nothing happens
  /// for a station, an episode or a book file.
  Future<void> setSongTempo(SongTempo? tempo) async {
    final media = _current;
    if (media == null || !media.kind.isSong) return;
    final store = _dependencies.songTempoStore;
    final key = SongTempoStore.keyFor(media);
    if (tempo == null) {
      await store.remove(key);
    } else {
      await store.save(key, tempo);
    }
  }

  /// A song's own tempo changed or finished loading: the current song takes
  /// it, and a next song prepared at another tempo prepares again.
  void _songTemposChanged() {
    if (_disposed) return;
    final media = _current;
    if (media != null && media.kind.isSong) {
      final own = _ownTempo(media);
      _songTempo.value = own;
      _runtime.songTempo = own;
    }
    _dropMismatchedTransitions();
  }

  /// Drops a prepared AutoMix or gapless song whose tempo no longer matches
  /// the current song's: every deck plays at one speed and pitch, so it
  /// takes the ordinary transition and starts at its own.
  void _dropMismatchedTransitions() {
    final current = _current;
    if (current == null) return;
    final mixed = _autoMix._next;
    if (mixed != null &&
        !_autoMix._starting &&
        !_autoMix.crossfading &&
        !_sameTempo(current, mixed)) {
      unawaited(_autoMix.cancel());
    }
    final gapless = _gapless._next;
    if (gapless != null && !_sameTempo(current, gapless)) {
      unawaited(_gapless.cancel());
    }
  }

  /// Ends the gateway streams of every item but [keep].
  void _releaseStreams({String? keep}) {
    final gateway = _dependencies.streamGateway;
    for (final id in _openStreams.toList()) {
      if (id == keep) continue;
      _openStreams.remove(id);
      unawaited(
        gateway.close(id).catchError((Object error) {
          _log.w('Could not close a stream: $error');
        }),
      );
    }
  }

  /// The address the engine opens for [media], from the stream gateway; a
  /// stream it opened before for the same item is opened afresh.
  Future<String?> _openStream(PlayableMedia media) async {
    final gateway = _dependencies.streamGateway;
    _watchGateway(gateway);
    try {
      if (_openStreams.remove(media.id)) await gateway.close(media.id);
      final url = await gateway.open(media);
      _openStreams.add(media.id);
      return url;
    } catch (error) {
      _log.w('The stream could not be opened: $error');
      return null;
    }
  }

  void _watchGateway(StreamGateway gateway) {
    if (identical(gateway, _watchedGateway)) return;
    _watchedGateway?.live.removeListener(_liveInfoChanged);
    _watchedGateway = gateway;
    gateway.live.addListener(_liveInfoChanged);
  }

  /// Shows what a station has on air as the item's artist line, which lock
  /// screens show under the station's name, and as `extras['liveTitle']`.
  /// The queue keeps the station's own entry, so the title is never saved.
  void _liveInfoChanged() {
    final media = _current;
    final item = mediaItem.value;
    final info = _watchedGateway?.live.value;
    if (_disposed ||
        media == null ||
        !media.kind.isLive ||
        item == null ||
        item.id != media.id) {
      return;
    }
    final title = info?.mediaId == media.id ? info?.title?.trim() : null;
    final onAir = title == null || title.isEmpty ? null : title;
    if (item.extras?['liveTitle'] == onAir) return;
    final extras = {...?item.extras}..remove('liveTitle');
    if (onAir != null) extras['liveTitle'] = onAir;
    mediaItem.add(
      item.copyWith(
        artist: onAir ?? _toMediaItem(media).artist,
        extras: extras,
      ),
    );
  }

  bool _isCurrentPlayRequest(int generation, PlayableMedia media) {
    return !_disposed &&
        !_dependencies.sourceDeletionEvents.isDeleting(media.source) &&
        generation == _playRequestGeneration &&
        _index >= 0 &&
        _index < _media.length &&
        _media[_index].id == media.id &&
        _media[_index].source == media.source;
  }

  /// Replaces the queue and starts [initialIndex] at [initialPosition]; with
  /// [startPaused] the song loads there without a sound, as for a device
  /// that must start at an agreed instant. Without [initialPosition] an
  /// episode or audiobook file resumes from its stored progress and a song
  /// starts at zero; a given position, zero included, is used as is. With
  /// [linked] the queue comes from a linked device and is never kept as this
  /// device's previous queue.
  Future<void> setQueueAndPlay(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
    bool? shuffle,
    bool startPaused = false,
    bool linked = false,
  }) async {
    if (items.isEmpty) return;
    _replaceQueue(items, initialIndex, shuffle, linked: linked);
    _previousQueue.settle();
    await _playIndex(
      _index,
      startPosition: initialPosition ?? Duration.zero,
      resumeStored: initialPosition == null,
      startPaused: startPaused,
    );
  }

  /// Whether something played over a queue that can be gone back to, now and
  /// at each change.
  Stream<bool> get previousQueueAvailable => Stream<bool>.multi((listener) {
    final available = _previousQueue.available;
    void report() => listener.add(available.value ?? false);
    available.addListener(report);
    listener.onCancel = () => available.removeListener(report);
    report();
    unawaited(_previousQueue.look());
  });

  /// The stored previous queue. A list still loading takes the place of the
  /// queue it replaces first.
  Future<Map<String, dynamic>?> storedPreviousQueue() async {
    if (_pendingQueue != null) await _ensureQueue();
    return _sessionWriter.previous();
  }

  void forgetPreviousQueue() => _previousQueue.swap(null);

  /// Plays a stored queue from where it stood and keeps the queue playing
  /// now for the way back.
  Future<void> swapQueue({
    required List<PlayableMedia> items,
    required int index,
    required Duration position,
    required bool shuffle,
    List<int>? originalOrder,
  }) async {
    if (_disposed || items.isEmpty) return;
    final current = _previousQueue.snapshot(single: true);
    _replaceQueue(items, index, shuffle);
    if (shuffle) {
      _originalQueueOrder = _orderFromRanks(originalOrder);
      _markSessionQueueChanged();
    }
    _previousQueue.swap(current);
    await _playIndex(_index, startPosition: position, resumeStored: false);
  }

  void _replaceQueue(
    List<PlayableMedia> items,
    int initialIndex,
    bool? shuffle, {
    bool linked = false,
  }) {
    _previousQueue.leave(linked: linked);
    _cancelPendingQueue();
    _autoplay.reset();
    _playRequestGeneration++;
    _queueGeneration++;
    _media
      ..clear()
      ..addAll(items);
    _queueItems
      ..clear()
      ..addAll(items.map(_toMediaItem));
    _originalQueueOrder = null;
    _index = initialIndex.clamp(0, items.length - 1);
    // An explicit mode accompanies a queue already in play order, as when
    // playback moves between devices. Adopt it without shuffling a second time.
    if (shuffle != null) _shuffle = shuffle;
    // The mode is kept for songs; episodes and book files play in order.
    if (_shuffle && shuffle == null && _currentKind.isSong) {
      _shuffleQueue();
    }
    _markSessionQueueChanged();
    _playHistory.clear();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
  }

  /// Start the chosen song immediately. Next, Previous and queue edits wait
  /// for its neighbours, but a new selection or Stop supersedes them all.
  Future<void> playWithQueue(
    PlayableMedia song,
    PlaybackQueueLoader load,
  ) async {
    _replaceQueue([song], 0, null);
    final pending = _pendingQueue = Completer<bool>();
    _deferredQueue = load;
    try {
      await _playIndex(0);
    } finally {
      // Give audio preparation first use of SQLite and the platform channel.
      // A skip or a missing file can already have requested the list.
      if (identical(_pendingQueue, pending)) unawaited(_ensureQueue());
    }
  }

  void _cancelPendingQueue() {
    _deferredQueue = null;
    _pendingQueue?.complete(false);
    _pendingQueue = null;
  }

  Future<bool> _ensureQueue() {
    final pending = _pendingQueue!;
    final load = _deferredQueue;
    if (load != null) {
      _deferredQueue = null;
      unawaited(_loadQueue(load, pending));
    }
    return pending.future;
  }

  Future<void> _loadQueue(
    PlaybackQueueLoader load,
    Completer<bool> pending,
  ) async {
    try {
      final result = await load(pending.future);
      if (pending.isCompleted ||
          result == null ||
          result.items.length <= 1 ||
          result.index < 0 ||
          result.index >= result.items.length ||
          _index != 0 ||
          _media.length != 1) {
        return;
      }
      // Preserve the playing entry, including any relocated file, cover or
      // metadata resolved while the database was reading the list.
      final index = result.index;
      final items = result.items;
      final entries = List<MediaItem>.filled(items.length, _queueItems.single);
      for (var i = 0; i < items.length; i++) {
        if (i != 0 && i % 512 == 0) {
          // Let frames and new transport commands run between batches.
          await Future<void>.delayed(Duration.zero);
          if (pending.isCompleted) return;
        }
        if (i != index) entries[i] = _toMediaItem(items[i]);
      }
      entries[index] = _queueItems.single;
      final current = _media.single;
      _media
        ..clear()
        ..addAll(items);
      _media[index] = current;
      _queueItems
        ..clear()
        ..addAll(entries);
      _index = index;
      _originalQueueOrder = null;
      if (_shuffle) {
        final started = _playHistory.isNotEmpty;
        _shuffleQueue();
        // A slow source will record its first play when it actually loads.
        if (!started) _playHistory.clear();
      } else if (_playHistory.isNotEmpty) {
        _playHistory
          ..clear()
          ..add(_index);
      }
      _markSessionQueueChanged();
      queue.add(List<MediaItem>.unmodifiable(_queueItems));
      final state = playbackState.value;
      final position = state.position;
      if (state.queueIndex != _index) {
        playbackState.add(
          state.copyWith(queueIndex: _index, updatePosition: position),
        );
      }
      if (_sourceReady) unawaited(_persistSession(position: position));
      _covers.fetchAhead();
    } catch (error) {
      _log.w('Could not load the rest of the queue: $error');
    } finally {
      if (!pending.isCompleted) {
        _pendingQueue = null;
        _previousQueue.settle();
        pending.complete(true);
        unawaited(_autoplay.fill());
      }
    }
  }

  /// Loads queue entry [index] at [position] without starting it, so a
  /// following play starts it at once (Mornye Link Play together).
  Future<void> prepareQueueItem(
    int index, {
    Duration position = Duration.zero,
  }) => _playIndex(
    index,
    recordHistory: false,
    startPaused: true,
    startPosition: position,
  );

  Future<void> enqueue(PlayableMedia item, {bool playNext = false}) =>
      enqueueAll([item], playNext: playNext);

  /// The index behind the songs queued ahead of the list, which follow the
  /// current one.
  int get _queuedAheadEnd {
    var at = _index + 1;
    while (at < _media.length && _media[at].queuedAhead) {
      at++;
    }
    return at;
  }

  /// Adds [items] in their order: right after the current song when
  /// [playNext], else behind the list, or with `queuePlaysFirst` behind the
  /// songs queued before them. [atEnd] always means behind the list, as for
  /// the rest of a list another device sends in parts.
  Future<void> enqueueAll(
    List<PlayableMedia> items, {
    bool playNext = false,
    bool atEnd = false,
  }) async {
    if (items.isEmpty) return;
    if (_pendingQueue != null && !await _ensureQueue()) return;
    if (_media.isEmpty || _index < 0) {
      await setQueueAndPlay(
        _settings.queueNoDuplicates
            ? planQueueWithoutDuplicates(
                queue: const [],
                current: -1,
                incoming: items,
              ).insert
            : items,
      );
      return;
    }
    final added = _withoutQueuedDuplicates(items);
    if (added.isNotEmpty) {
      final ahead = _settings.queuePlaysFirst && !atEnd;
      final at = playNext
          ? (_index + 1).clamp(0, _media.length)
          : ahead
          ? _queuedAheadEnd
          : _autoplay.manualInsertIndex;
      final media = [for (final item in added) item.markQueuedAhead(ahead)];
      final queued = [for (final item in media) _toMediaItem(item)];
      final before = playNext || ahead ? _queueItems[at - 1] : null;
      _media.insertAll(at, media);
      _queueItems.insertAll(at, queued);
      final delta = media.length;
      for (var i = 0; i < _playHistory.length; i++) {
        if (_playHistory[i] >= at) _playHistory[i] += delta;
      }
      _rememberEnqueued(queued, after: before);
    }
    _markSessionQueueChanged();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    unawaited(_persistSession(position: playbackState.value.position));
  }

  /// Puts [items] before every entry of the queue, as the songs before the
  /// picked one of a Play another device sent in parts. What plays stays.
  Future<void> prependAll(List<PlayableMedia> items) async {
    if (items.isEmpty) return;
    if (_pendingQueue != null && !await _ensureQueue()) return;
    if (_disposed || _media.isEmpty || _index < 0) return;
    final queued = [for (final item in items) _toMediaItem(item)];
    _media.insertAll(0, items);
    _queueItems.insertAll(0, queued);
    _originalQueueOrder?.insertAll(0, queued);
    final delta = items.length;
    _index += delta;
    for (var i = 0; i < _playHistory.length; i++) {
      _playHistory[i] += delta;
    }
    _markSessionQueueChanged();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    unawaited(_persistSession(position: playbackState.value.position));
  }

  /// Queues a copy of [item], a queue entry found by identity, right after
  /// the current song, leaving the entry where it is (unless
  /// `queueNoDuplicates` moves it, as any Play next does). False when [item]
  /// left the queue or is the current song.
  Future<bool> playQueuedItemNext(MediaItem item) async {
    final at = _queueItems.indexWhere((entry) => identical(entry, item));
    if (_disposed || at < 0 || at == _index) return false;
    await enqueue(_media[at].chosenByListener, playNext: true);
    return true;
  }

  /// Moves one entry. With [chosen], a song Autoplay added counts as the
  /// listener's own from then on.
  void moveQueueItem(int oldIndex, int newIndex, {bool chosen = false}) {
    if (oldIndex < 0 ||
        oldIndex >= _media.length ||
        newIndex < 0 ||
        newIndex >= _media.length ||
        oldIndex == newIndex) {
      return;
    }
    var media = _media.removeAt(oldIndex);
    var qi = _queueItems.removeAt(oldIndex);
    if (chosen && media.autoplay) {
      media = media.chosenByListener;
      final entry = _toMediaItem(media);
      final original = _originalQueueOrder;
      final at = original?.indexWhere((item) => identical(item, qi)) ?? -1;
      if (at >= 0) original![at] = entry;
      qi = entry;
    }
    _media.insert(newIndex, media);
    _queueItems.insert(newIndex, qi);
    _markSessionQueueChanged();

    if (_index == oldIndex) {
      _index = newIndex;
    } else {
      if (oldIndex < _index && newIndex >= _index) {
        _index--;
      } else if (oldIndex > _index && newIndex <= _index) {
        _index++;
      }
    }

    _markMoved(newIndex);
    _playHistory.clear();

    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    unawaited(_persistSession(position: playbackState.value.position));
  }

  /// Counts the entry dropped at [at] among the songs queued ahead of the
  /// list when it stands with them or right after the current song.
  void _markMoved(int at) {
    final media = _media[at];
    final first = _index + 1;
    final joins =
        _settings.queuePlaysFirst &&
        !media.autoplay &&
        at >= first &&
        _media.getRange(first, at).every((item) => item.queuedAhead) &&
        (at == first ||
            media.queuedAhead ||
            at + 1 < _media.length && _media[at + 1].queuedAhead);
    _media[at] = media.markQueuedAhead(joins);
  }

  /// Removes one queued occurrence, including when the same song is queued
  /// twice. The current source is protected if playback advances mid-gesture.
  void removeQueuedItem(MediaItem item) {
    final at = _queueItems.indexWhere((entry) => identical(entry, item));
    if (_disposed || at < 0 || at == _index) return;
    _autoplay.dismiss(_media[at]);
    _removeQueuedAt(at);
    _markSessionQueueChanged();
    unawaited(_cancelTransitions());
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    unawaited(_persistSession(position: playbackState.value.position));
  }

  /// Removes [items] in one queue change, as Up Next's Clear does. The
  /// current source stays.
  void removeQueuedItems(Iterable<MediaItem> items) {
    if (_disposed) return;
    final drop = Set<MediaItem>.identity()..addAll(items);
    if (_index >= 0 && _index < _queueItems.length) {
      drop.remove(_queueItems[_index]);
    }
    final index = _compactQueue(drop, dismiss: true);
    if (index == null) return;
    _index = index;
    _markSessionQueueChanged();
    unawaited(_cancelTransitions());
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    unawaited(_persistSession(position: playbackState.value.position));
  }

  /// Call before [removeQueuedItems] takes [items] away: the result puts back
  /// those that are gone, in their old places, also once playback moved on,
  /// songs were added or shuffle changed. Another queue ends it.
  void Function() undoRemovalOf(Iterable<MediaItem> items) {
    final generation = _queueGeneration;
    final removed = Set<MediaItem>.identity()..addAll(items);
    final order = List.of(_queueItems);
    final original = List.of(_originalQueueOrder ?? order);
    final media = Map<MediaItem, PlayableMedia>.identity();
    for (var i = 0; i < order.length; i++) {
      media[order[i]] = _media[i];
    }
    return () {
      if (_disposed || generation != _queueGeneration || _index < 0) return;
      _putBack(removed, order: order, original: original, media: media);
    };
  }

  void _putBack(
    Set<MediaItem> removed, {
    required List<MediaItem> order,
    required List<MediaItem> original,
    required Map<MediaItem, PlayableMedia> media,
  }) {
    final now = Set<MediaItem>.identity()..addAll(_queueItems);
    if (removed.every(now.contains)) return;
    // A cover or tag read since then swapped an entry for a new one.
    final joined = Set<MediaItem>.identity()
      ..addAll(_queueItems)
      ..removeAll(order);
    for (var i = 0; i < order.length; i++) {
      final item = order[i];
      if (now.contains(item) || removed.contains(item)) continue;
      final renewed = joined.where((entry) => entry.id == item.id).firstOrNull;
      if (renewed == null) continue;
      joined.remove(renewed);
      order[i] = renewed;
      original[original.indexWhere((entry) => identical(entry, item))] =
          renewed;
    }
    // Autoplay's additions that have not played yet go behind them again.
    final suggested = Set<MediaItem>.identity();
    for (var i = 0; i < _queueItems.length; i++) {
      media[_queueItems[i]] = _media[i];
      if (i > _index && _media[i].autoplay) suggested.add(_queueItems[i]);
    }

    /// [before] as far as it is in the queue again, with each song that
    /// joined since after the one it follows in [current].
    List<MediaItem> merge(List<MediaItem> before, List<MediaItem> current) {
      final known = Set<MediaItem>.identity()..addAll(before);
      final first = <MediaItem>[];
      final last = <MediaItem>[];
      final after = Map<MediaItem, List<MediaItem>>.identity();
      var follows = first;
      for (final item in current) {
        if (known.contains(item)) {
          follows = after[item] = [];
        } else {
          (suggested.contains(item) ? last : follows).add(item);
        }
      }
      return [
        ...first,
        for (final item in before)
          if (now.contains(item) || removed.contains(item)) ...[
            item,
            ...?after[item],
          ],
        ...last,
      ];
    }

    final current = _queueItems[_index];
    final played = [for (final i in _playHistory) _queueItems[i]];
    final shuffledOrder = _originalQueueOrder;
    final merged = merge(shuffledOrder == null ? original : order, _queueItems);
    if (shuffledOrder != null) {
      _originalQueueOrder = merge(original, shuffledOrder);
    }
    for (final item in removed) {
      if (media[item] case final song?) _autoplay.allow(song);
    }
    final places = Map<MediaItem, int>.identity();
    for (var i = 0; i < merged.length; i++) {
      places[merged[i]] = i;
    }
    _queueItems
      ..clear()
      ..addAll(merged);
    _media
      ..clear()
      ..addAll([for (final item in merged) media[item]!]);
    _index = places[current]!;
    _playHistory
      ..clear()
      ..addAll([for (final item in played) places[item]!]);
    _markSessionQueueChanged();
    unawaited(_cancelTransitions());
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    unawaited(_persistSession(position: playbackState.value.position));
  }

  /// Remove a batch by entry identity, shifting each survivor at most once.
  /// Translate the history and filter the saved shuffle order once too.
  /// Returns the current song's new slot (its successor's if deleted).
  int? _compactQueue(Set<MediaItem> drop, {bool dismiss = false}) {
    if (drop.isEmpty) return null;
    final indices = List<int>.filled(_media.length, -1);
    var next = _index;
    var kept = 0;
    for (var i = 0; i < _media.length; i++) {
      final entry = _queueItems[i];
      if (drop.contains(entry)) {
        if (dismiss) _autoplay.dismiss(_media[i]);
        if (i < _index) next--;
        continue;
      }
      if (kept != i) {
        _media[kept] = _media[i];
        _queueItems[kept] = entry;
      }
      indices[i] = kept++;
    }
    if (kept == _media.length) return null;
    _media.length = kept;
    _queueItems.length = kept;
    _originalQueueOrder?.removeWhere(drop.contains);
    final history = [
      for (final i in _playHistory)
        if (indices[i] >= 0) indices[i],
    ];
    _playHistory
      ..clear()
      ..addAll(history);
    return next;
  }

  /// Drops the entry at [at], never the current one, from the queue, its
  /// shuffle order and the play history.
  void _removeQueuedAt(int at) {
    final item = _queueItems.removeAt(at);
    _media.removeAt(at);
    _originalQueueOrder?.removeWhere((entry) => identical(entry, item));
    if (at < _index) _index--;
    final history = [
      for (final index in _playHistory)
        if (index != at) index > at ? index - 1 : index,
    ];
    _playHistory
      ..clear()
      ..addAll(history);
  }

  /// With `queueNoDuplicates` on, [items] each once, with the upcoming
  /// entries of the same songs removed so the insert moves them
  /// ([planQueueWithoutDuplicates]). Unchanged otherwise.
  List<PlayableMedia> _withoutQueuedDuplicates(List<PlayableMedia> items) {
    if (!_settings.queueNoDuplicates) return items;
    final plan = planQueueWithoutDuplicates(
      queue: _media,
      current: _index,
      incoming: items,
    );
    if (plan.remove.length == 1) {
      _removeQueuedAt(plan.remove.single);
    } else if (plan.remove.isNotEmpty) {
      // Deduplication only removes upcoming entries, so the index stays put.
      _compactQueue(
        Set<MediaItem>.identity()
          ..addAll(plan.remove.map((i) => _queueItems[i])),
      );
    }
    return plan.insert;
  }

  Future<void> _playIndex(
    int index, {
    bool recordHistory = true,
    bool userSkip = false,
    bool startPaused = false,
    Duration startPosition = Duration.zero,
    bool resumeStored = true,
    AndroidMixer? androidMixer,
  }) async {
    if (_disposed || index < 0 || index >= _media.length) return;
    if (_dependencies.sourceDeletionEvents.isDeleting(_media[index].source)) {
      return;
    }
    if (_reloadingAfterServerDied) {
      _reloadingAfterServerDied = false;
    } else {
      _serverDiedReloads = 0;
    }
    if (_reconnectingLive) {
      _reconnectingLive = false;
    } else {
      _liveRetries = 0;
    }
    _liveRetryTimer?.cancel();
    _liveRetryTimer = null;
    _livePausedAt = null;
    // The episode or audiobook file left keeps where it got to; one that
    // just completed saved its end already.
    final leaving = _current;
    if (!_completing && leaving != null && mediaItem.value?.id == leaving.id) {
      _saveProgress(leaving, playbackState.value.position);
    }
    if (androidMixer == null) {
      _runtime.personalization.finish(
        skipped:
            userSkip &&
            mediaItem.value?.extras?['source'] != _media[index].source,
      );
    }
    _playbackAutomation.cancelPendingActions();
    // A normal track change supersedes a pending restore. A restored start
    // keeps it until the source is actually ready so a transient failure can
    // be retried from the same position.
    if (startPosition <= Duration.zero) {
      _pendingRestorePosition = null;
    }
    final generation = ++_playRequestGeneration;
    _sourceReady = false;
    _heldPaused = false;
    _playsAfterDeletion = false;
    _playbackError = null;
    // Advance the requested index synchronously so consecutive Next taps do
    // not all target the same song while AutoMix/source preparation awaits.
    _index = index;
    unawaited(_autoplay.fill());
    final media = _media[index];
    _switchingGeneration = generation;
    await _cancelPreparation();
    await _serializeSourceChange(() async {
      final read = Object();
      try {
        if (!_isCurrentPlayRequest(generation, media)) return;
        await _cancelTransitions();
        if (!_isCurrentPlayRequest(generation, media)) return;
        // Retire the audible source before publishing another song's title.
        await _player.stop();
        safPlayerLyrics.release(_player);
        if (!_isCurrentPlayRequest(generation, media)) return;
        // A late native seek must never reach a replacement song. Only
        // retire the player when we had to abandon its acknowledgement.
        if (identical(_player, _interruptedStreamDeck)) {
          await _disposeDeck(_player);
          if (_disposed) return;
          _player = _createDeck('music-player-stream-$generation');
          _listenToPlayer(_player);
          if (!_isCurrentPlayRequest(generation, media)) return;
        }
        await _loadIndex(
          generation,
          media,
          read: read,
          recordHistory: recordHistory,
          startPaused: startPaused,
          startPosition: startPosition,
          resumeStored: resumeStored,
          androidMixer: androidMixer,
        );
      } finally {
        safPlayerLyrics.release(read);
        if (_switchingGeneration == generation) _switchingGeneration = 0;
      }
    });
  }

  Future<void> _serializeSourceChange(Future<void> Function() action) {
    final operation = _sourceChangeTail.then((_) => action());
    // A failed operation must not poison later transport requests.
    _sourceChangeTail = operation.catchError((Object _) {});
    return operation;
  }

  static bool _requiresDsd(PlayableMedia media) =>
      media.bitDepth == 1 ||
      const ['dsf', 'dff'].contains(media.format?.toLowerCase()) ||
      media.source.toLowerCase().endsWith('.dsf') ||
      media.source.toLowerCase().endsWith('.dff');

  Future<void> _setNetworkSource(PlaybackDeck player, String url) {
    final file = _runtime.arrivingStream(url);
    if (file != null &&
        _dependencies.isMacOS &&
        player is ClipPlaybackDeck &&
        _engineFor(player) is AudioplayersPlaybackDeck &&
        const {'flac', 'mp3', 'aac'}.contains(fileExtension(file.path))) {
      // AVPlayer starts a phone stream without indexing its unwritten end.
      // Its approximate time can be seconds away from the decoded samples.
      // Never hold the transport lock while waiting on the phone.
      return player.setNetworkSource(
        url,
        arriving: true,
        onFileReady: (open) async {
          await file.done;
          await _serializeSourceChange(() async {
            if (_disposed || !_sourceReady || !identical(player, _player)) {
              return;
            }
            await open(file.path);
          });
        },
      );
    }
    return player.setNetworkSource(url, arriving: file != null);
  }

  /// Starts [path] and returns what plays: [path], or a FLAC copy when
  /// the local engine cannot open it. A CUE track passes its [audio] file
  /// and [clip].
  Future<({String path, Duration start})> _startResolvedSource(
    String path,
    int generation,
    PlayableMedia media,
    Duration? position, {
    bool startPaused = false,
    PlayableMedia? audio,
    PlaybackClip? clip,
    AndroidMixer? androidMixer,
  }) async {
    final file = audio ?? media;
    if (androidMixer == null) _rememberSourceFormat(_player, path, file);
    if (_player case final ClipPlaybackDeck deck) deck.clip = clip;
    // AudioPlayer.play combines prepare/seek/resume without a cancellation
    // boundary. A late prepare from an old request could resume the wrong
    // source. Serialize preparation and recheck before making it audible.
    // Link may resolve a network song to its completed local copy.
    // A file still arriving resolves to its HTTP stream instead.
    var opening = true;
    try {
      final streams = const {
        'http',
        'https',
      }.contains(Uri.tryParse(path)?.scheme);
      if (androidMixer == null &&
          _settings.usbBitPerfect &&
          _dependencies.isAndroid) {
        // Only whole files can use the Direct USB transport.
        final scheme = Uri.tryParse(media.source)?.scheme ?? '';
        final kind = scheme.isEmpty ? 'file' : scheme;
        final format = file.bitDepth != null && file.sampleRate != null
            ? ', ${file.bitDepth}-bit ${file.sampleRate} Hz in library'
            : '';
        _log.i(
          streams
              ? 'USB output not used: this song streams ($kind source$format)'
              : 'USB output requested ($kind source$format)',
        );
      }
      if (streams) {
        await _setNetworkSource(_player, path);
      } else if (_player case final ClipPlaybackDeck deck
          when androidMixer != null &&
              deck.inner is Media3EngineDeck &&
              !_requiresDsd(file)) {
        final engine = deck.inner as Media3EngineDeck;
        _log.i(
          'Retrying local audio through the Android mixer (${androidMixer.name})',
        );
        await deck.loadSource(() => engine.retryFile(path, androidMixer));
      } else {
        await _player.setFileSource(
          path,
          preferBitPerfect: _settings.usbBitPerfect,
          directUsb: _settings.usbDirect,
          allowFixedVolume: _settings.usbAllowFixedVolume,
          dapExclusive: _settings.dapExclusive,
          allowDop: _settings.usbDsdOverPcm,
          usbMaxSampleRate: _settings.usbMaxSampleRate,
          usbDitherHighPass: _settings.usbDitherHighPass,
          requiresDsd: _requiresDsd(file),
        );
      }
      if (_dependencies.isAndroid &&
          _settings.usbBitPerfect &&
          _settings.usbDirect &&
          !_player.isDirect &&
          _isCurrentPlayRequest(generation, media)) {
        try {
          await UsbVolumeProfile.checkMixerFallback();
        } on UsbOutputUnavailable {
          if (_isCurrentPlayRequest(generation, media)) {
            usbAudioStatus.value = const UsbAudioStatus(
              reason: 'software_volume_failed',
            );
          }
          rethrow;
        }
      }
      opening = false;
      var start = position ?? Duration.zero;
      if (_isCurrentPlayRequest(generation, media) &&
          position != null &&
          !await _seekPlayer(position, path)) {
        // Keep the source playable, but only actual position ticks can
        // confirm how far a player with no seek acknowledgement got.
        start = Duration.zero;
      }
      if (!_isCurrentPlayRequest(generation, media)) {
        return (path: path, start: start);
      }
      if (!startPaused) await _player.resume();
      if (!_isCurrentPlayRequest(generation, media)) {
        await _player.pause();
      } else if (androidMixer != null &&
          _settings.usbBitPerfect &&
          _settings.dapExclusive &&
          usbAudioStatus.value.reason == 'idle') {
        // Closing AAudio cleared its status. The mixer is now handling
        // this song, even though the output preference stays on Hi-Res.
        usbAudioStatus.value = const UsbAudioStatus(reason: 'unsupported');
      }
      return (path: path, start: start);
    } catch (error) {
      if (!_isCurrentPlayRequest(generation, media)) rethrow;
      final mixer = _failures.androidFallback(file, path, error);
      if (mixer != null) {
        return _startResolvedSource(
          path,
          generation,
          media,
          position,
          startPaused: startPaused,
          audio: audio,
          clip: clip,
          androidMixer: mixer,
        );
      }
      if (!opening) rethrow;
      final copy = await _formats.afterFailure(file, path, error, generation);
      if (copy == null || !_isCurrentPlayRequest(generation, media)) rethrow;
      return _startResolvedSource(
        copy,
        generation,
        media,
        position,
        startPaused: startPaused,
        audio: audio,
        clip: clip,
      );
    }
  }

  /// The USB output plays whole files only. With it on and its output
  /// connected, a network song without a copy downloads before it starts
  /// instead of streaming through Android's mixer.
  Future<void> _fetchWholeForUsb(PlayableMedia media, int generation) async {
    if (!_settings.usbBitPerfect || !_dependencies.isAndroid) return;
    // A saved copy that is gone would stream from the server it came from.
    final origin = media.originSource;
    final source = media.source.startsWith('network://')
        ? media.source
        : origin != null &&
              origin.startsWith('network://') &&
              !media.isContentUri &&
              !await fileExists(media.source)
        ? origin
        : null;
    if (source == null || !_isCurrentPlayRequest(generation, media)) return;
    if (!await AudioplayersPlaybackDeck.bitPerfectOutputPresent(
      directUsb: _settings.usbDirect,
      dapExclusive: _settings.dapExclusive,
    )) {
      _log.i('USB output: no connected output before network playback');
      return;
    }
    if (!_isCurrentPlayRequest(generation, media)) return;
    final watch = Stopwatch()..start();
    final whole = await _prefetch.whole(
      source,
      () => _isCurrentPlayRequest(generation, media),
    );
    if (!_isCurrentPlayRequest(generation, media)) return;
    final waited = watch.elapsedMilliseconds;
    if (!whole) {
      _log.w('USB output: no whole copy of this network song ($waited ms)');
    } else if (waited >= 500) {
      _log.i('USB output: fetched this network song whole ($waited ms)');
    }
  }

  Future<void> _loadIndex(
    int generation,
    PlayableMedia media, {
    required Object read,
    required bool recordHistory,
    required Duration startPosition,
    bool startPaused = false,
    bool resumeStored = true,
    AndroidMixer? androidMixer,
  }) async {
    await _cast.applyOutput();
    if (!_isCurrentPlayRequest(generation, media)) return;
    if (media.source.startsWith('network://')) {
      try {
        final copy = await _dependencies.offlineCopy(media.source);
        if (!_isCurrentPlayRequest(generation, media)) return;
        if (copy != null) {
          _relocateQueuedSource(media.source, copy, origin: media.source);
          media = _media[_index];
        }
      } catch (_) {
        // Keep the original source when a local lookup is unavailable.
      }
    }
    if (!_isCurrentPlayRequest(generation, media)) return;
    // A station starts live; an episode or audiobook file asked to start
    // from nowhere in particular picks up where it stopped.
    var requestedStart = startPosition;
    if (media.kind.isLive) {
      requestedStart = Duration.zero;
    } else if (media.kind.isSpoken &&
        resumeStored &&
        requestedStart <= Duration.zero) {
      requestedStart = await _storedResume(media);
      if (!_isCurrentPlayRequest(generation, media)) return;
    }
    if (androidMixer == null) {
      _pausedByInterruption = false;
      _interruptionActive = false;
    }
    _userPaused = startPaused;

    if (recordHistory) _recordPlayHistory(_index);

    var effectiveStartPosition = normalizedPlaybackResumePosition(
      requestedStart,
      duration: media.duration,
    );
    if (androidMixer == null) {
      if (media.kind.isSong) {
        _runtime.personalization.begin(_learningTrack(media));
      } else {
        // Nothing learns from a station, an episode or an audiobook file.
        _runtime.personalization.finish();
      }
      _playbackInstance++;
      _covers.publish(_toMediaItem(media));
      _becameCurrent(media);
    }
    _lastBroadcastPosition = Duration.zero;
    _lastPositionBroadcastAt = null;
    _broadcastPosition(effectiveStartPosition, force: true);
    // Claim the playing state up front (while the app is still in the
    // foreground window) so audio_service can start its foreground service
    // before the async source resolve below.
    _broadcastState(
      playerState: startPaused
          ? PlaybackDeckState.paused
          : PlaybackDeckState.playing,
      loading: true,
    );
    // A CUE track plays its part of the sheet's audio file.
    CuePlayback? cue;
    var audio = media;
    if (isCueVirtualPath(media.source)) {
      if (_cast.active) {
        if (_pendingQueue != null) {
          if (!await _ensureQueue() ||
              !_isCurrentPlayRequest(generation, media)) {
            return;
          }
        }
        _refuseCastCueTrack(media, generation, startPaused: startPaused);
        return;
      }
      cue = await _cue.resolve(media.source);
      if (!_isCurrentPlayRequest(generation, media)) return;
      if (cue == null) {
        if (await _failures.skipMissing(
          media,
          media.source,
          generation,
          startPaused: startPaused,
        )) {
          return;
        }
        if (!_isCurrentPlayRequest(generation, media)) return;
        _reportPlaybackError(
          _player,
          StateError('Audio file is unavailable'),
          StackTrace.current,
        );
        return;
      }
      audio = _cueAudio(media, cue);
    }
    // Android opens SAF files through a short-lived file-descriptor lease.
    // MediaPlayer duplicates that descriptor, so the original can be closed
    // immediately after play() without retaining a full-file cache copy.
    // A document that opens has not moved, so only one that does not is
    // looked for as a moved download.
    var playbackLease = await _openPlaybackLease(audio, read);
    if (!_isCurrentPlayRequest(generation, media)) {
      if (playbackLease != null) {
        await PlatformBridge.closeContentUriPlaybackLease(playbackLease.token);
      }
      return;
    }
    if (_dependencies.isAndroid &&
        !media.isNetwork &&
        cue == null &&
        playbackLease == null) {
      final requested = media.source;
      try {
        final recovered = await _dependencies.recoverMovedDownload(
          media.source,
          media.id,
          _settings,
        );
        if (!_isCurrentPlayRequest(generation, media)) return;
        if (recovered != null && recovered != media.source) {
          _relocateQueuedSource(media.source, recovered);
          media = _media[_index];
          _covers.publish(_toMediaItem(media));
        }
      } catch (error) {
        _log.w('Could not resolve a moved download: $error');
      }
      if (!_isCurrentPlayRequest(generation, media)) return;
      if (media.source != requested) {
        playbackLease = await _openPlaybackLease(media, read);
      }
      audio = media;
    }
    final streamed = _opensThroughGateway(media);
    if (!media.isNetwork && !streamed) {
      unawaited(_recoverEmbeddedArtwork(media, generation));
    }
    _covers
      ..fetchFor(media)
      ..fetchAhead();

    if (playbackLease == null && !streamed) {
      await _fetchWholeForUsb(media, generation);
      if (!_isCurrentPlayRequest(generation, media)) return;
    }
    var resolved =
        playbackLease?.path ??
        (streamed ? await _openStream(media) : await _formats.resolve(audio));
    var usingLocalSafCopy = audio.isContentUri && playbackLease == null;
    if (!_isCurrentPlayRequest(generation, media)) {
      if (playbackLease != null) {
        await PlatformBridge.closeContentUriPlaybackLease(playbackLease.token);
      }
      return;
    }
    if (resolved == null) {
      if (await _failures.skipMissing(
        media,
        resolved,
        generation,
        startPaused: startPaused,
      )) {
        return;
      }
      if (!_isCurrentPlayRequest(generation, media)) return;
      _reportPlaybackError(
        _player,
        StateError('Audio file is unavailable'),
        StackTrace.current,
      );
      return;
    }

    try {
      await _runtime.exclusiveAudioHook?.call();
    } catch (_) {}
    if (!_isCurrentPlayRequest(generation, media)) {
      if (playbackLease != null) {
        await PlatformBridge.closeContentUriPlaybackLease(playbackLease.token);
      }
      return;
    }

    _switchingGeneration = generation;
    var openingSource = false;
    try {
      // Set before play() so the track never starts at the wrong loudness;
      // always set (1.0 when disabled/untagged) so a previous track's
      // attenuation can't leak into the next one.
      var normalizationVolume = await _volumeFor(
        media,
        resolved,
        cacheKey: audio.isContentUri ? audio.source : null,
        displayName: playbackLease?.displayName,
      );
      if (!_isCurrentPlayRequest(generation, media)) return;
      await _player.configureOutput();
      if (!_isCurrentPlayRequest(generation, media)) return;
      final focusGranted =
          startPaused || await _activateAudioSession(generation);
      if (!_isCurrentPlayRequest(generation, media)) return;
      if (!focusGranted) {
        _sourceReady = false;
        _pendingRestorePosition = effectiveStartPosition;
        await _player.pause();
        if (_isCurrentPlayRequest(generation, media)) {
          _broadcastState(playerState: PlaybackDeckState.paused);
        }
        return;
      }
      if (!startPaused) {
        await _claimHardwareMediaButtons();
        if (!_isCurrentPlayRequest(generation, media)) return;
      }
      await _player.stop();
      _sourceReady = false;
      if (!_isCurrentPlayRequest(generation, media)) return;
      await _player.setVolume(normalizationVolume);
      _normalizationVolume = normalizationVolume;
      if (!_isCurrentPlayRequest(generation, media)) return;
      final startAt = effectiveStartPosition > Duration.zero
          ? effectiveStartPosition
          : null;
      if (playbackLease != null) safPlayerLyrics.transfer(read, _player);
      try {
        openingSource = true;
        final opened = await _startResolvedSource(
          resolved,
          generation,
          media,
          startAt,
          startPaused: startPaused,
          audio: cue == null ? null : audio,
          clip: cue?.clip,
          androidMixer: androidMixer,
        );
        resolved = opened.path;
        effectiveStartPosition = opened.start;
        if (playbackLease != null) {
          await PlatformBridge.closeContentUriPlaybackLease(
            playbackLease.token,
          );
          playbackLease = null;
        }
      } catch (directError) {
        // A headset can disappear between preparation and the first
        // samples. Copying a document and retrying would play on speaker.
        if (_dependencies.isAndroid &&
            _player.needsSourceReload &&
            directError is! UsbOutputUnavailable &&
            _isCurrentPlayRequest(generation, media)) {
          _userPaused = true;
          _broadcastState(playerState: PlaybackDeckState.paused);
          return;
        }
        if (directError is UsbOutputUnavailable ||
            playbackLease == null ||
            !_isCurrentPlayRequest(generation, media)) {
          rethrow;
        }
        // A SAF copy changes how the file is read. Keep the mixer that
        // already took over, so a decoder failure cannot restart the chain.
        final mixer = switch (_player) {
          ClipPlaybackDeck(inner: Media3EngineDeck(:final currentMixer)) =>
            currentMixer,
          _ => null,
        };
        await PlatformBridge.closeContentUriPlaybackLease(playbackLease.token);
        playbackLease = null;
        _log.w(
          'Direct SAF playback unavailable; using bounded local fallback: '
          '$directError',
        );
        final fallback = await _resolveSource(audio);
        if (fallback == null || !_isCurrentPlayRequest(generation, media)) {
          rethrow;
        }
        resolved = fallback;
        usingLocalSafCopy = true;
        normalizationVolume = await _volumeFor(
          media,
          fallback,
          cacheKey: audio.source,
        );
        if (!_isCurrentPlayRequest(generation, media)) return;
        await _player.setVolume(normalizationVolume);
        if (!_isCurrentPlayRequest(generation, media)) return;
        _normalizationVolume = normalizationVolume;
        final opened = await _startResolvedSource(
          fallback,
          generation,
          media,
          startAt,
          startPaused: startPaused,
          audio: cue == null ? null : audio,
          clip: cue?.clip,
          androidMixer: mixer,
        );
        resolved = opened.path;
        effectiveStartPosition = opened.start;
        safPlayerLyrics.release(_player);
      }
      openingSource = false;
      if (!_isCurrentPlayRequest(generation, media)) return;
      _sourceReady = true;
      _heldPaused = startPaused;
      if (media.kind.isLive) _liveStartedAt = _positionClock.elapsed;
      if (media.source.startsWith('network://') && !streamed) {
        unawaited(_loadNetworkMetadata(media, generation));
      }
      _pendingRestorePosition = null;
      _activeResolvedPath = usingLocalSafCopy || _formats.owns(resolved)
          ? resolved
          : null;
      _failures.started(media, resolved);
      await _cleanupPendingResolvedPaths();
      if (!_isCurrentPlayRequest(generation, media)) return;
      // Plain file paths were already published before loading. Re-publishing
      // them with an identical resolved path made Now Playing clear and probe
      // the same metadata twice on every Next. SAF needs this second event so
      // the UI can inspect its temporary local copy.
      if (usingLocalSafCopy) {
        _covers.publish(_toMediaItem(_media[_index], resolvedSource: resolved));
      }
      _broadcastPosition(effectiveStartPosition, force: true);
      // A source held paused is ready to play, whatever the deck reports.
      _broadcastState(
        playerState: startPaused ? PlaybackDeckState.paused : null,
      );
      _lastPeriodicPersistAt = DateTime.now();
      unawaited(_persistSession(position: effectiveStartPosition));
      // What a station already announced shows at once.
      _liveInfoChanged();
      // Some files do not emit onDurationChanged reliably (stuck at 0:00);
      // poll the engine for the real duration as a fallback.
      unawaited(_ensureDurationKnown(media, generation));
      if (cue != null) unawaited(_publishClipLength(media, generation));
    } catch (e, stackTrace) {
      if (!_isCurrentPlayRequest(generation, media)) return;
      if (await _failures.skipMissing(
        media,
        resolved,
        generation,
        startPaused: startPaused,
        sourceFailed: openingSource && e is! UsbOutputUnavailable,
      )) {
        return;
      }
      if (!_isCurrentPlayRequest(generation, media)) return;
      if (await _formats.skipUnplayable(
        media,
        resolved,
        generation,
        startPaused: startPaused,
      )) {
        return;
      }
      if (!_isCurrentPlayRequest(generation, media)) return;
      if (_cast.skipRefused(media, e, generation, startPaused: startPaused)) {
        return;
      }
      _reportPlaybackError(_player, e, stackTrace);
    } finally {
      if (playbackLease != null) {
        await PlatformBridge.closeContentUriPlaybackLease(playbackLease.token);
      }
      if (_switchingGeneration == generation) {
        _switchingGeneration = 0;
      }
    }
  }

  Future<ContentUriPlaybackLease?> _openPlaybackLease(
    PlayableMedia media,
    Object owner,
  ) async {
    if (!_dependencies.isAndroid || !media.isContentUri || _cast.active) {
      return null;
    }
    await safPlayerLyrics.hold(owner, media.source);
    ContentUriPlaybackLease? lease;
    try {
      lease = await _dependencies.openPlaybackLease(media.source);
      return lease;
    } catch (e) {
      _log.w('Failed to open direct SAF playback lease: $e');
      return null;
    } finally {
      if (lease == null) safPlayerLyrics.release(owner);
    }
  }

  Future<void> _recoverEmbeddedArtwork(
    PlayableMedia media,
    int generation,
  ) async {
    if (_runtime.arrivingFile(media.source) case final arriving?) {
      try {
        await arriving.done;
      } on Object {
        return;
      }
      if (!_isCurrentPlayRequest(generation, media)) return;
    }
    final artwork = await resolveEmbeddedArtworkUri(
      media.source,
      media.artUri,
      extract: (source) =>
          DownloadedEmbeddedCoverResolver.resolveOrExtract(source),
    );
    if (artwork == null || !_isCurrentPlayRequest(generation, media)) return;
    final current = mediaItem.value;
    if (current == null) return;
    final updated = _covers
        .original(current)
        .copyWith(artUri: Uri.parse(artwork));
    _covers.publish(updated);
    _media[_index] = PlayableMedia.fromJson({
      ..._media[_index].toJson(),
      'artUri': artwork,
    })!;
    final old = _queueItems[_index];
    _queueItems[_index] = updated;
    final original = _originalQueueOrder;
    if (original != null) {
      final i = original.indexWhere((item) => identical(item, old));
      if (i >= 0) original[i] = updated;
    }
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    unawaited(_persistSession(position: playbackState.value.position));
  }

  Future<void> _loadNetworkMetadata(PlayableMedia media, int generation) async {
    try {
      final metadata = await _dependencies.readNetworkMetadata(media.source);
      if (!_isCurrentPlayRequest(generation, media)) return;
      final cover = await _covers.readTagCover(
        media,
        metadata['cover_path'] as String?,
      );
      if (!_isCurrentPlayRequest(generation, media)) return;
      final current = mediaItem.value;
      if (current == null) return;
      String text(String key, String fallback) {
        final value = metadata[key]?.toString().trim() ?? '';
        return value.isEmpty ? fallback : value;
      }

      final originalItem = _covers.original(current);
      final updated = originalItem.copyWith(
        title: text('title', current.title),
        artist: text('artist', current.artist ?? ''),
        album: text('album', current.album ?? ''),
        artUri: cover ?? originalItem.artUri,
        extras: {
          ...?originalItem.extras,
          for (final key in ['bit_depth', 'sample_rate', 'bitrate', 'format'])
            if (metadata[key] != null) key: metadata[key],
        },
      );
      _covers.publish(updated);
      if (updated.title != current.title ||
          updated.album != current.album ||
          updated.artist != current.artist) {
        _covers.refreshTrackArtwork();
      }
      _media[_index] = PlayableMedia.fromJson({
        ...media.toJson(),
        'title': updated.title,
        'artist': updated.artist,
        'album': updated.album,
        'bitDepth': metadata['bit_depth'] ?? media.bitDepth,
        'sampleRate': metadata['sample_rate'] ?? media.sampleRate,
        'bitrate': metadata['bitrate'] ?? media.bitrate,
        'format': metadata['format'] ?? media.format,
      })!;
      // Keep the saved shuffle order paired with the updated queue entry.
      final old = _queueItems[_index];
      _queueItems[_index] = updated;
      final original = _originalQueueOrder;
      if (original != null) {
        final i = original.indexWhere((item) => identical(item, old));
        if (i >= 0) original[i] = updated;
      }
      queue.add(List<MediaItem>.unmodifiable(_queueItems));
      unawaited(_persistSession(position: playbackState.value.position));
    } catch (_) {
      _log.w('Network tags unavailable; keeping playback metadata');
    }
  }

  /// A local file can differ from its catalog entry. The engine may have
  /// reported its length during preparation, before source events were safe.
  Future<void> _ensureDurationKnown(PlayableMedia media, int generation) async {
    if (media.kind.isLive) return;
    final verifyFile =
        media.kind.isSong &&
        !media.isNetwork &&
        !isCueVirtualPath(media.source);
    for (var attempt = 0; attempt < 15; attempt++) {
      if (!_isCurrentPlayRequest(generation, media)) return;
      final current = mediaItem.value;
      final existing = current?.duration;
      if (existing != null &&
          existing > Duration.zero &&
          (!verifyFile || existing != media.duration)) {
        return;
      }

      try {
        final d = await _player.getDuration();
        if (!_isCurrentPlayRequest(generation, media)) return;
        if (d != null && d > Duration.zero) {
          final item = mediaItem.value;
          if (item != null && item.duration != d) {
            mediaItem.add(item.copyWith(duration: d));
          }
          return;
        }
      } catch (_) {
        // Duration probing is best-effort; retry until the bounded loop ends.
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  /// Shows a CUE track's length from its sheet, which the Library rounds
  /// down and measures to the next track's pregap.
  Future<void> _publishClipLength(PlayableMedia media, int generation) async {
    try {
      final length = await _player.getDuration();
      if (!_isCurrentPlayRequest(generation, media)) return;
      final item = mediaItem.value;
      if (item != null &&
          length != null &&
          length > Duration.zero &&
          item.duration != length) {
        mediaItem.add(item.copyWith(duration: length));
      }
    } catch (_) {
      // The Library's length stays; positions still end at the clip's end.
    }
  }

  /// A receiver plays the whole file it is sent, so a CUE track cannot be
  /// cast. Reports it as a format this output cannot play.
  void _refuseCastCueTrack(
    PlayableMedia media,
    int generation, {
    required bool startPaused,
  }) {
    final skip = _failures.canSkip(generation, startPaused: startPaused);
    _runtime.notifyUnplayableSong('CUE', skipped: skip);
    _log.w('A CUE track cannot be cast: ${media.title}');
    if (skip) {
      _failures.playNext();
      return;
    }
    _reportPlaybackError(
      _player,
      StateError('A CUE track cannot be cast'),
      StackTrace.current,
    );
  }

  void _recordPlayHistory(int index) {
    // Autoplay's history of offered songs holds songs only.
    if (_media[index].kind.isSong) _autoplay.remember(_media[index]);
    _playHistory.add(index);
    if (_playHistory.length > 200) _playHistory.removeAt(0);
  }

  Future<void> _onComplete() async {
    if (_pendingQueue != null) {
      final generation = _playRequestGeneration;
      if (!await _ensureQueue() ||
          generation != _playRequestGeneration ||
          _shouldIgnoreComplete) {
        return;
      }
    }
    // The end-of-song sleep timer: whatever plays next loads paused.
    final sleep = _sleepAtEndOfSong;
    if (sleep) {
      _sleepAtEndOfSong = false;
      _sleepMode.value = SleepTimerMode.off;
      _pausedBySleepTimer.value = true;
      _log.i('Song ended with the end-of-song sleep timer; pausing');
    }
    if (_repeatMode == AudioServiceRepeatMode.one &&
        _index >= 0 &&
        _index < _media.length) {
      await _playIndex(_index, recordHistory: false, startPaused: sleep);
      return;
    }
    if (_index == _media.length - 1 &&
        _repeatMode == AudioServiceRepeatMode.none) {
      final generation = _playRequestGeneration;
      await _autoplay.fill();
      if (_disposed ||
          generation != _playRequestGeneration ||
          _shouldIgnoreComplete) {
        return;
      }
    }
    if (_index >= 0 && _index < _media.length - 1) {
      await _playIndex(_index + 1, startPaused: sleep);
    } else if (_repeatMode == AudioServiceRepeatMode.all && _media.isNotEmpty) {
      await _playIndex(
        _beginRepeatPass(_repeatPassStart()),
        startPaused: sleep,
      );
    } else {
      if (safPlayerLyrics.release(_player)) _sourceReady = false;
      _broadcastState(playerState: PlaybackDeckState.completed);
    }
  }

  Future<void> _handlePlayerComplete() async {
    if (_completing) return;
    if (_shouldIgnoreComplete) {
      // A natively chained next song must not keep playing unseen.
      unawaited(_gapless.cancel());
      if (_userPaused || _interruptionActive) {
        _broadcastState(playerState: PlaybackDeckState.paused);
      }
      return;
    }

    // A station never ends: its connection dropped.
    if (_currentKind.isLive) {
      if (!_reconnectLive()) {
        _reportPlaybackError(
          _player,
          StateError('The station stopped sending'),
          StackTrace.current,
        );
      }
      return;
    }

    _completing = true;
    final generation = _playRequestGeneration;
    try {
      _runtime.personalization.finish();
      // An episode or audiobook file heard to its end counts as finished.
      _saveProgress(_current, Duration.zero, finished: true);
      if (await _gapless.handoff()) return;
      await _progressWrite;
      // A media button or a loss of audio focus can take over while the
      // outgoing track finishes. Its completion must not undo that request.
      if (_disposed ||
          generation != _playRequestGeneration ||
          _shouldIgnoreComplete) {
        return;
      }
      await _onComplete();
    } finally {
      _completing = false;
    }
  }

  @override
  Future<void> play() => _play();

  Future<void> _play({bool spoken = false}) async {
    if (_sourceReady) _interruptStreamSeek();
    _playbackAutomation.manualPlaybackRequested();
    final activeOperation = _activePlayOperation;
    if (activeOperation != null) {
      await activeOperation;
      return;
    }

    final operation = _playInternal(spoken: spoken);
    _activePlayOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_activePlayOperation, operation)) {
        _activePlayOperation = null;
      }
    }
  }

  Future<void> _playInternal({required bool spoken}) async {
    final release = _usbRelease;
    if (release != null) {
      final generation = _playRequestGeneration;
      await release;
      if (_disposed || generation != _playRequestGeneration) return;
    }
    final afterInterruption = _pausedByInterruption;
    _pausedByInterruption = false;
    _interruptionActive = false;
    _userPaused = false;
    if (_media.isEmpty) {
      // Play from a car, a headset button or the system with nothing queued:
      // the saved session comes back first, else the Library plays shuffled
      // when the setting allows it. A spoken request always does.
      await _runtime.restoreSession();
      if (_disposed) return;
      if (_media.isEmpty) {
        if (spoken || _settings.shuffleLibraryWhenEmpty) {
          await _playBrowserQueue(await _runtime.browser.queueForSearch(''));
        }
        return;
      }
    }
    final pausedAt = _livePausedAt;
    _livePausedAt = null;
    if (_currentKind.isLive &&
        _sourceReady &&
        pausedAt != null &&
        _positionClock.elapsed - pausedAt > _liveStalePause) {
      await _playIndex(_index, recordHistory: false);
      return;
    }
    if (_player.needsSourceReload) {
      final generation = _playRequestGeneration;
      final index = _index;
      final position =
          await _player.getCurrentPosition() ?? playbackState.value.position;
      if (generation != _playRequestGeneration || _disposed) return;
      await _playIndex(index, recordHistory: false, startPosition: position);
      return;
    }
    if ((!_sourceReady ||
            (_player.state == PlaybackDeckState.stopped && !_heldPaused) ||
            _player.state == PlaybackDeckState.completed) &&
        _index >= 0 &&
        _index < _media.length) {
      await _playIndex(
        _index,
        recordHistory: false,
        startPosition: _pendingRestorePosition ?? Duration.zero,
      );
      return;
    }
    final generation = _playRequestGeneration;
    Future<void>? recovery;
    await _serializeSourceChange(() async {
      if (generation != _playRequestGeneration || _disposed) return;
      if (_dependencies.isAndroid) {
        _broadcastState(playerState: PlaybackDeckState.playing, loading: true);
      }
      final focusGranted = await _activateAudioSession(generation);
      if (generation != _playRequestGeneration || _disposed) return;
      if (!focusGranted) {
        await _player.pause();
        if (generation == _playRequestGeneration && !_disposed) {
          _broadcastState(playerState: PlaybackDeckState.paused);
          // The phone app can hold focus a moment after the call ends.
          if (afterInterruption &&
              _dependencies.isAndroid &&
              _deniedFocusRetries < 3) {
            _deniedFocusRetries++;
            _pausedByInterruption = true;
            _playWhenCallEnds(generation);
          }
        }
        return;
      }
      _deniedFocusRetries = 0;
      await _claimHardwareMediaButtons();
      if (generation != _playRequestGeneration || _disposed) return;
      try {
        await _player.resume();
      } catch (error, stackTrace) {
        if (generation != _playRequestGeneration || _disposed) return;
        if (_player.needsSourceReload) {
          _broadcastState(playerState: PlaybackDeckState.paused);
        } else if (_player case ClipPlaybackDeck(
          inner: final Media3EngineDeck engine,
        ) when engine.fallbackFor(error) != null) {
          // The same error can also arrive on the state stream. Share its
          // guard and let the new load run outside this transport lock.
          recovery = _failures.onRuntimeError(_player, error, stackTrace);
        } else {
          _reportPlaybackError(_player, error, stackTrace);
        }
        return;
      }
      if (generation != _playRequestGeneration || _disposed) {
        await _player.pause();
        return;
      }
      _heldPaused = false;
      _broadcastState(playerState: PlaybackDeckState.playing);
      if (afterInterruption && _dependencies.isAndroid) {
        unawaited(_reloadIfStalled(generation));
      }
    });
    await recovery;
  }

  /// Some phones resume the player after a call without it moving, while a
  /// fresh load plays, as a skip does. The song reloads where it stood.
  Future<void> _reloadIfStalled(int generation) async {
    final player = _player;
    final start = await player.getCurrentPosition();
    await Future<void>.delayed(const Duration(seconds: 2));
    bool stale() =>
        _disposed ||
        generation != _playRequestGeneration ||
        !identical(player, _player) ||
        player.state != PlaybackDeckState.playing;
    if (start == null || stale()) return;
    final now = await player.getCurrentPosition();
    // The listener can rewind during the check, including from the lock screen.
    if (now != start || stale()) return;
    _log.w('Playback did not move after a call, reloading the song');
    await _playIndex(_index, recordHistory: false, startPosition: start);
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    _log.i('Media button: ${button.name}');
    switch (button) {
      case MediaButton.media:
        if (playbackState.value.playing) {
          await pause();
        } else {
          await play();
        }
        break;
      case MediaButton.next:
        await skipToNext();
        break;
      case MediaButton.previous:
        await skipToPrevious();
        break;
    }
  }

  @override
  Future<void> pause() async {
    _playbackAutomation.cancelPendingActions();
    _pausedByInterruption = false;
    await _pausePlayback();
  }

  Future<void> _pausePlayback() async {
    _runtime.personalization.updatePlayback(
      source: mediaItem.value?.extras?['source'] as String?,
      playing: false,
    );
    unawaited(_runtime.personalization.flush());
    unawaited(_runtime.taste.flush());
    unawaited(_runtime.ranker.flush());
    unawaited(_autoplay.history.flush());
    final generation = ++_playRequestGeneration;
    if (_switchingGeneration != 0) {
      _log.i('Song load cancelled by a pause: ${mediaItem.value?.title}');
    }
    _switchingGeneration = 0;
    _userPaused = true;
    _playsAfterDeletion = false;
    if (_currentKind.isLive) _livePausedAt = _positionClock.elapsed;
    await _cancelPreparation();
    await _cancelTransitions();
    await _serializeSourceChange(() async {
      if (generation != _playRequestGeneration || _disposed) return;
      await _player.pause();
      if (generation != _playRequestGeneration || _disposed) return;
      _broadcastState(playerState: PlaybackDeckState.paused);
      final position = await _currentPositionForPersist();
      _saveProgress(_current, position);
      await _persistSession(position: position);
    });
  }

  /// Jumps forward by the skip setting in an episode or audiobook file. A
  /// song keeps the system's interval; a station cannot skip.
  @override
  Future<void> fastForward() {
    final kind = _currentKind;
    if (kind.isLive) return Future.value();
    if (kind.isSong) return super.fastForward();
    return _skipBy(Duration(seconds: _settings.skipForwardSeconds));
  }

  /// Jumps back by the skip setting in an episode or audiobook file.
  @override
  Future<void> rewind() {
    final kind = _currentKind;
    if (kind.isLive) return Future.value();
    if (kind.isSong) return super.rewind();
    return _skipBy(-Duration(seconds: _settings.skipBackSeconds));
  }

  @override
  Future<void> seekForward(bool begin) async {
    if (!_currentKind.isLive) await super.seekForward(begin);
  }

  @override
  Future<void> seekBackward(bool begin) async {
    if (!_currentKind.isLive) await super.seekBackward(begin);
  }

  Future<void> _skipBy(Duration offset) {
    var target = playbackState.value.position + offset;
    if (target < Duration.zero) target = Duration.zero;
    final duration = mediaItem.value?.duration;
    if (duration != null && duration > Duration.zero && target > duration) {
      target = duration;
    }
    return seek(target);
  }

  /// Moves to chapter [index] of the current item.
  Future<void> skipToChapter(int index) async {
    final chapters = _currentChapters.value;
    if (index < 0 || index >= chapters.length || _currentKind.isLive) return;
    await seek(chapters[index].start);
  }

  void _interruptStreamSeek() {
    final pending = _pendingStreamSeek;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  bool _canInterruptSeek(String? path) =>
      _dependencies.isAndroid &&
      !_cast.active &&
      !_player.isDirect &&
      !_waitingForSeekAudio &&
      path != null &&
      _isHttpSource(path);

  /// Android can accept a network seek without ever acknowledging it. Let
  /// newer controls release the transport queue immediately. Never let a
  /// late response publish the requested position for a different song.
  Future<bool> _seekPlayer(Duration position, String? path) async {
    final player = _player;
    final seek = player.seek(position);
    if (!_canInterruptSeek(path)) {
      await seek;
      return true;
    }
    final interrupted = _pendingStreamSeek = Completer<void>();
    try {
      await Future.any([
        seek,
        interrupted.future,
      ]).timeout(const Duration(seconds: 3));
      if (!interrupted.isCompleted) return true;
    } on TimeoutException {
      _log.w('Streaming seek was not acknowledged');
    } finally {
      if (identical(_pendingStreamSeek, interrupted)) _pendingStreamSeek = null;
    }
    _interruptedStreamDeck = player;
    return false;
  }

  @override
  Future<void> seek(Duration position) async {
    // A station plays live; there is nowhere to seek to.
    if (_currentKind.isLive) return;
    final request = ++_seekRequest;
    _interruptStreamSeek();
    if (_dependencies.isAndroid) _backgroundPlayback.reset();
    final generation = _playRequestGeneration;
    if (_player case ClipPlaybackDeck(
      reopensForSeek: true,
    ) when position > Duration.zero) {
      // Replacing the AVPlayer item also clears its native next-item link.
      await _cancelTransitions();
    } else {
      await _autoMix.cancel();
    }
    await _serializeSourceChange(() async {
      if (generation != _playRequestGeneration || _disposed) return;
      if (!_sourceReady) {
        // Restored sessions have no engine source yet. Retain the requested
        // position, including zero, for the first play instead of the old save.
        _pendingRestorePosition = position;
        _broadcastPosition(position, force: true);
        _saveProgress(_current, position, chose: true);
        await _persistSession(position: position);
        return;
      }
      final current = _current;
      final path = current == null ? null : _failures.pathFor(current);
      if (request != _seekRequest && _canInterruptSeek(path)) return;
      final seek = _seekPlayer(position, path);
      final waiting = _waitingForSeekAudio;
      if (waiting) {
        // Keep the scrubber where it was released without advancing synced
        // lyrics through audio that the phone has not sent yet.
        final previous = playbackState.value;
        _broadcastPosition(
          position,
          force: true,
          processingState: _mapProcessingState(_player.state),
        );
        try {
          await seek;
        } catch (_) {
          if (generation == _playRequestGeneration && !_disposed) {
            _broadcastPosition(
              previous.position,
              force: true,
              processingState: _mapProcessingState(_player.state),
            );
          }
          rethrow;
        }
      } else if (!await seek) {
        return;
      }
      if (generation != _playRequestGeneration || _disposed) return;
      if (!waiting) _broadcastPosition(position, force: true);
      _saveProgress(_current, position, chose: true);
    }).onError<HiResPlaybackFailure>((error, stackTrace) async {
      if (generation != _playRequestGeneration || _disposed) return;
      // Seek flushed the previous audio. Retry at the requested position,
      // outside the transport lock that opens the next source.
      _broadcastPosition(position, force: true);
      await _failures.onRuntimeError(_player, error, stackTrace);
    });
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final generation = ++_shuffleRequestGeneration;
    final enabled = shuffleMode == AudioServiceShuffleMode.all;
    await _cancelTransitions();
    if (generation != _shuffleRequestGeneration ||
        _disposed ||
        enabled == _shuffle) {
      return;
    }
    _shuffle = enabled;
    if (enabled) {
      _shuffleQueue();
    } else {
      final original = _originalQueueOrder;
      if (original != null) _applyQueueOrder(List.of(original));
      _originalQueueOrder = null;
    }
    _markSessionQueueChanged();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
    _broadcastState();
    if (_media.isNotEmpty && _index >= 0) {
      unawaited(_persistSession(position: playbackState.value.position));
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await _cancelTransitions();
    // Group repeat has no meaning for a flat queue; treat it as all.
    _repeatMode = repeatMode == AudioServiceRepeatMode.group
        ? AudioServiceRepeatMode.all
        : repeatMode;
    _autoplay.updateMode();
    _broadcastState();
    if (_media.isNotEmpty && _index >= 0) {
      unawaited(_persistSession(position: playbackState.value.position));
    }
  }

  /// Android cleared the app from recent apps. Playback goes on behind the
  /// notification unless the person chose to stop it; the queue then stays
  /// for Home's Resume, as after a dismissed notification.
  @override
  Future<void> onTaskRemoved() async {
    // A new launcher icon removes the old entry's task, not the person.
    if (AppIconService.taskRemovalFromIconChange()) return;
    if (_settings.stopWhenClearedFromRecents) await stop();
  }

  /// The system stops without arguments, as when the playback notification
  /// or media card is dismissed: the queue then stays for Home's Resume.
  @override
  Future<void> stop({bool keepResume = true}) async {
    _cancelPendingQueue();
    _previousQueue.settle();
    _runtime.personalization.finish();
    unawaited(_runtime.personalization.flush());
    unawaited(_runtime.taste.flush());
    unawaited(_runtime.ranker.flush());
    unawaited(_autoplay.history.flush());
    _playbackAutomation.cancelPendingActions();
    _autoplay.reset();
    _prefetch.stop();
    cancelSleepTimer();
    final generation = ++_playRequestGeneration;
    _switchingGeneration = 0;
    _userPaused = true;
    await _cancelPreparation();
    await _cancelTransitions();
    await _serializeSourceChange(
      () => _stopSession(generation, keepResume: keepResume),
    );
  }

  Future<void> _stopSession(int generation, {bool keepResume = false}) async {
    if (generation != _playRequestGeneration || _disposed) return;
    Map<String, dynamic>? resumeMedia;
    if (keepResume && _index >= 0 && _index < _media.length) {
      final position = await _currentPositionForPersist();
      if (generation != _playRequestGeneration || _disposed) return;
      _saveProgress(_current, position);
      await _persistSession(position: position);
      if (generation != _playRequestGeneration || _disposed) return;
      resumeMedia = _media[_index].toJson();
    } else if (_currentKind.isSpoken) {
      final position = await _currentPositionForPersist();
      if (generation != _playRequestGeneration || _disposed) return;
      _saveProgress(_current, position);
    }
    if (_dependencies.isAndroid &&
        _settings.usbBitPerfect &&
        _settings.usbDirect) {
      await AudioplayersPlaybackDeck.endUsbSession();
    }
    await _player.stop();
    safPlayerLyrics.release(_player);
    if (generation != _playRequestGeneration || _disposed) return;
    _sourceReady = false;
    _playbackError = null;
    _activeResolvedPath = null;
    await _cleanupPendingResolvedPaths();
    if (generation != _playRequestGeneration || _disposed) return;
    _index = -1;
    _pausedByInterruption = false;
    _interruptionActive = false;
    _userPaused = false;
    _playHistory.clear();
    _pendingRestorePosition = null;
    _releaseStreams();
    _chapterGeneration++;
    _currentChapters.value = const [];
    _speedGeneration++;
    _speedCollection = null;
    _collectionSpeed.value = null;
    _songTempo.value = null;
    _ownGain.value = null;
    _gainPreview = null;
    _runtime.itemSpeed = null;
    _runtime.songTempo = null;
    _runtime.naturalPitch = false;
    await _sessionWriter.clear(resumeMedia: resumeMedia);
    if (generation != _playRequestGeneration || _disposed) return;
    // A stopped session has no current item; this also hides the mini player.
    mediaItem.add(null);
    _broadcastState(playerState: PlaybackDeckState.stopped);
    await super.stop();
  }

  /// The chapter playing in a spoken current item with chapters, else
  /// null: Next and Previous then move by chapter inside the file.
  ({List<MediaChapter> chapters, int index})? get _chapterNavigation {
    final chapters = _currentChapters.value;
    if (!_currentKind.isSpoken || chapters.isEmpty) return null;
    return (
      chapters: chapters,
      index: MediaChapters.indexAt(chapters, playbackState.value.position),
    );
  }

  @override
  Future<void> skipToNext() async {
    if (_pendingQueue != null && !await _ensureQueue()) return;
    if (_chapterNavigation case (
      :final chapters,
      :final index,
    ) when index + 1 < chapters.length) {
      await seek(chapters[index + 1].start);
      return;
    }
    if (_index >= 0 && _index == _media.length - 1) {
      final generation = _playRequestGeneration;
      await _autoplay.fill();
      if (_disposed || generation != _playRequestGeneration) return;
    }
    if (_index < _media.length - 1) {
      await _playIndex(_index + 1, userSkip: true);
    } else if (_repeatMode == AudioServiceRepeatMode.all &&
        _currentKind.isSong) {
      // As the song's own end does.
      await _playIndex(_beginRepeatPass(_repeatPassStart()), userSkip: true);
    } else if (_index >= 0) {
      queueEndReached.value++;
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_pendingQueue != null && !await _ensureQueue()) return;
    await _cancelTransitions();
    final position = playbackState.value.position;
    if (_chapterNavigation case (:final chapters, :final index)) {
      // Back to the start of this chapter, or within its first seconds to
      // the one before; the first chapter's start leaves the file.
      if (index >= 0 &&
          position - chapters[index].start > const Duration(seconds: 3)) {
        await seek(chapters[index].start);
        return;
      }
      if (index > 0) {
        await seek(chapters[index - 1].start);
        return;
      }
      if (index == 0) return _previousItem();
    }
    // A station has no start to go back to: Previous is the item before.
    if (_currentKind.isLive) return _previousItem();
    if (position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      _runtime.personalization.replayed();
      return;
    }
    if ((_shuffle && _currentKind.isSong) || _index > 0) {
      await _previousItem();
      _runtime.personalization.replayed();
    }
  }

  /// The item before the current one, in play order under shuffle, without
  /// first going back to the start of this one.
  Future<void> _previousItem() async {
    if (_shuffle && _currentKind.isSong) {
      // Prefer actual visits, including jumps and the last repeat pass.
      // A restored or transferred queue already has its play order, but
      // no older visit history. Walk the rows shown in Played from there.
      while (_playHistory.length > 1 && _playHistory.last == _index) {
        _playHistory.removeLast();
      }
      if (_playHistory.isEmpty || _playHistory.last == _index) {
        if (_index <= 0) return seek(Duration.zero);
        _playHistory
          ..clear()
          ..add(_index - 1);
      }
      await _playIndex(_playHistory.last, recordHistory: false, userSkip: true);
      return;
    }
    if (_index > 0) await _playIndex(_index - 1, userSkip: true);
  }

  @override
  Future<void> skipToQueueItem(int index) => _playIndex(index, userSkip: true);

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    // Media resumption asks for the song to resume, which a cold start has
    // only once the saved session is back.
    if (parentMediaId == AudioService.recentRootId) {
      await _runtime.restoreSession();
      final item = mediaItem.value;
      return item == null ? const [] : [item];
    }
    return _runtime.browser.children(parentMediaId, options);
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) => _runtime.browser.search(query);

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    final index = _media.indexWhere((m) => m.id == mediaId);
    if (index < 0) return null;
    return _queueItems[index];
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    if (MediaLibraryBrowser.isBrowserId(mediaId)) {
      await playBrowserItem(mediaId);
      return;
    }
    final index = _media.indexWhere((m) => m.id == mediaId);
    if (index >= 0) await _playIndex(index);
  }

  /// Plays a [MediaLibraryBrowser] item; false when it holds no songs.
  Future<bool> playBrowserItem(String id) async {
    final queue = await _runtime.browser.queueFor(id);
    await _playBrowserQueue(queue);
    return queue != null;
  }

  /// Goes on with a song from another device; false when it is not here.
  Future<bool> continueSong(
    String title,
    String artist,
    Duration position,
  ) async {
    final song = await _runtime.browser.songNamed(title, artist);
    if (song == null) return false;
    await setQueueAndPlay([song], initialPosition: position);
    return true;
  }

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) =>
      playSpoken(query, extras);

  /// Plays a spoken request; false when it finds no music. Without words it
  /// resumes the queue, or shuffles the Library when there is none, whatever
  /// the setting says.
  Future<bool> playSpoken(String query, [Map<String, dynamic>? extras]) async {
    if (query.trim().isEmpty) {
      await _play(spoken: true);
      return _media.isNotEmpty;
    }
    final queue = await _runtime.browser.queueForSearch(query, extras);
    await _playBrowserQueue(queue);
    return queue != null;
  }

  Future<void> _playBrowserQueue(BrowserQueue? queue) async {
    if (queue == null || _disposed) return;
    if (queue.shuffle) await setShuffleMode(AudioServiceShuffleMode.all);
    await setQueueAndPlay(queue.items, initialIndex: queue.index);
  }

  @override
  Future<void> playMediaItem(MediaItem mediaItem) =>
      playFromMediaId(mediaItem.id);

  void _relocateQueuedSource(
    String previous,
    String replacement, {
    String? origin,
  }) {
    _normalizationCache.invalidate(previous);
    unawaited(_sourceCache.invalidate(previous));
    for (var i = 0; i < _media.length; i++) {
      final media = _media[i];
      if (media.source != previous) continue;
      _media[i] = PlayableMedia.fromJson({
        ...media.toJson(),
        'source': replacement,
        'originSource': ?origin,
      })!;
      final old = _queueItems[i];
      final next = old.copyWith(
        extras: {
          ...?old.extras,
          'source': replacement,
          'resolvedSource': null,
          'originSource': ?origin,
        },
      );
      _queueItems[i] = next;
      final original = _originalQueueOrder?.indexWhere(
        (item) => identical(item, old),
      );
      if (original != null && original >= 0) {
        _originalQueueOrder![original] = next;
      }
    }
    _markSessionQueueChanged();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));
  }

  /// Updates queued and persisted sources without restarting the decoder.
  Future<void> onSourceRelocated(String previous, String replacement) async {
    if (_disposed || !_media.any((item) => item.source == previous)) return;
    _relocateQueuedSource(previous, replacement);
    if (_index >= 0 && _index < _queueItems.length) {
      _covers.publish(_queueItems[_index]);
      _covers.refreshTrackArtwork();
    }
    await _persistSession(position: playbackState.value.position);
  }

  /// Refreshes every occurrence without reopening the decoder or seeking.
  Future<void> onSourceMetadataChanged(String source) async {
    // An edited network file must not play from its copy before the edit.
    await _prefetch.invalidate(source);
    // Nor a document from its copy: coming back to the song would read the
    // old tags, lyrics too, from that copy again.
    await _retireTaggedCopies(source);
    if (_disposed || !_media.any((item) => item.source == source)) return;
    final token = Object();
    _metadataChanges[source] = token;
    try {
      final metadata = source.startsWith('network://')
          ? await _dependencies.readNetworkMetadata(source)
          : await _dependencies.readMetadata(source);
      if (metadata['error'] != null) return;
      final cover = metadata['cover_path'] as String?;
      String? artwork;
      Uri? networkCover;
      if (source.startsWith('network://')) {
        final media = _media.where((item) => item.source == source).firstOrNull;
        // The song left the queue, or a newer change reads its tags again.
        if (media == null ||
            _disposed ||
            !identical(_metadataChanges[source], token)) {
          return;
        }
        // The store keeps a network song's covers, which its items show.
        networkCover = await _covers.readTagCover(media, cover);
        _covers.invalidate(media.coverReference);
      } else if (cover != null && cover.isNotEmpty) {
        artwork = normalizeArtUri(cover);
      }
      if (_disposed || !identical(_metadataChanges[source], token)) return;
      var changed = false;
      for (var i = 0; i < _media.length; i++) {
        final previous = _media[i];
        if (previous.source != source) continue;
        final duration = readPositiveInt(metadata['duration']);
        final updated = PlayableMedia.fromJson({
          ...previous.toJson(),
          for (final field in const ['title', 'artist', 'album', 'genre'])
            if (metadata[field] != null) field: metadata[field].toString(),
          if (duration != null) 'durationMs': duration * 1000,
          'artUri': ?(artwork ?? previous.artUri),
          'bitDepth': metadata['bit_depth'] ?? previous.bitDepth,
          'sampleRate': metadata['sample_rate'] ?? previous.sampleRate,
          'bitrate': metadata['bitrate'] ?? previous.bitrate,
          'format': metadata['format'] ?? previous.format,
          'explicit': metadata['explicit'] ?? previous.explicit,
        })!;
        final facts = _toMediaItem(updated);
        MediaItem replace(MediaItem item) => item.copyWith(
          title: facts.title,
          artist: facts.artist,
          album: facts.album,
          duration: facts.duration ?? item.duration,
          artUri:
              networkCover ?? (artwork == null ? item.artUri : facts.artUri),
          extras: {
            ...?item.extras,
            ...?facts.extras,
            'explicit': updated.explicit,
            // The resolved path names a copy made before this edit, so
            // metadata probes read the document itself until playback
            // resolves a fresh copy.
            if (previous.isContentUri) 'resolvedSource': null,
          },
        );
        final old = _queueItems[i];
        final next = replace(old);
        _media[i] = updated;
        _queueItems[i] = next;
        final originalIndex = _originalQueueOrder?.indexWhere(
          (item) => identical(item, old),
        );
        if (originalIndex != null && originalIndex >= 0) {
          _originalQueueOrder![originalIndex] = next;
        }
        final current = mediaItem.value;
        if (i == _index && current != null) {
          _covers.publish(replace(_covers.original(current)));
          _covers.refreshTrackArtwork();
        }
        changed = true;
      }
      if (changed) {
        _markSessionQueueChanged();
        queue.add(List.unmodifiable(_queueItems));
        await _persistSession(position: playbackState.value.position);
      }
    } finally {
      if (identical(_metadataChanges[source], token)) {
        _metadataChanges.remove(source);
      }
    }
  }

  /// Release native file handles before unlinking a local song. Stop alone can
  /// retain the source in AVPlayer/MediaPlayer, so retire the owning deck.
  /// Keep the queue until deletion succeeds; a failed delete remains resumable.
  Future<void> prepareSourceDeletion(String source) async {
    if (_disposed ||
        _cast.active ||
        !_media.any((item) => item.source == source)) {
      return;
    }
    final isCurrent =
        _index >= 0 &&
        _index < _media.length &&
        _media[_index].source == source;
    final generation = isCurrent
        ? ++_playRequestGeneration
        : _playRequestGeneration;
    if (isCurrent) {
      _playsAfterDeletion = playbackState.value.playing;
      _sourceReady = false;
      _userPaused = true;
      _pendingRestorePosition = playbackState.value.position;
      _playbackAutomation.cancelPendingActions();
      await _cancelPreparation();
    }
    await _serializeSourceChange(() async {
      if (_disposed || generation != _playRequestGeneration) return;
      await _cancelTransitions();
      if (!isCurrent || _disposed || generation != _playRequestGeneration) {
        return;
      }
      try {
        await _disposeDeck(_player);
      } finally {
        if (!_disposed) {
          _player = _createDeck('music-player-delete-$generation');
          _listenToPlayer(_player);
          _activeResolvedPath = null;
          _broadcastState(playerState: PlaybackDeckState.paused);
        }
      }
      await _cleanupPendingResolvedPaths();
    });
  }

  /// Called when a file is deleted from disk. Removes it from the queue and, if
  /// it is the track currently playing, stops or advances so a deleted song can
  /// no longer be played.
  Future<void> onSourceDeleted(String source) async {
    final target = source.trim();
    if (_disposed || target.isEmpty) return;
    await _prefetch.invalidate(target);
    if (target.startsWith('network://')) {
      try {
        if (await _dependencies.offlineCopy(target) != null) return;
      } catch (_) {}
    }

    final hadPendingResolution = await _sourceCache.invalidate(target);

    final removed = _pruneQueuedSource(target);
    if (removed == null) return;

    Future<void>? reaction;
    if (_media.isEmpty) {
      reaction = stop(keepResume: false);
    } else if (removed.wasCurrent) {
      // A failed delete leaves the player paused. A later notification from
      // another device must not reuse that attempt's playback state.
      final wasPlaying =
          playbackState.value.playing ||
          (_playsAfterDeletion &&
              _dependencies.sourceDeletionEvents.isDeleting(target));
      reaction = _playIndex(
        removed.nextIndex.clamp(0, _media.length - 1),
        startPaused: !wasPlaying,
      );
    } else {
      _index = removed.nextIndex.clamp(0, _media.length - 1);
      _broadcastState();
      unawaited(_persistSession(position: playbackState.value.position));
    }
    if (!hadPendingResolution) {
      await reaction;
    } else {
      // Queue invalidation must not wait behind an unavailable SAF provider.
      unawaited(
        reaction?.catchError((Object error) {
          _log.w('Could not update playback after source deletion: $error');
        }),
      );
    }
  }

  ({bool wasCurrent, int nextIndex})? _pruneQueuedSource(String target) {
    final wasCurrent =
        _index >= 0 &&
        _index < _media.length &&
        _media[_index].source == target;

    final drop = Set<MediaItem>.identity();
    for (var i = 0; i < _media.length; i++) {
      if (_media[i].source == target) drop.add(_queueItems[i]);
    }
    final nextIndex = _compactQueue(drop);
    if (nextIndex == null) return null;
    _markSessionQueueChanged();
    queue.add(List<MediaItem>.unmodifiable(_queueItems));

    return (wasCurrent: wasCurrent, nextIndex: nextIndex);
  }

  Future<void> dispose() => _disposeFuture ??= _dispose();

  void _updateAndroidVolume() {
    if (_disposed) return;
    final cast = _cast.active ? _cast.output : null;
    final usb = _dependencies.isAndroid && cast == null
        ? usbHardwareVolume.value
        : null;
    final level = cast != null && cast.hasVolume ? cast.volume : usb?.fraction;
    final maxVolume = usb?.intervals ?? 100;
    final info = level == null
        ? LocalAndroidPlaybackInfo()
        : RemoteAndroidPlaybackInfo(
            volumeControlType: usb?.available == false
                ? AndroidVolumeControlType.fixed
                : AndroidVolumeControlType.absolute,
            maxVolume: maxVolume,
            volume: (level.clamp(0.0, 1.0) * maxVolume).round(),
          );
    if (androidPlaybackInfo.valueOrNull != info) androidPlaybackInfo.add(info);
  }

  @override
  Future<void> androidSetRemoteVolume(int volumeIndex) async {
    if (_disposed) return;
    if (_cast.active) return _cast.setVolume(volumeIndex);
    if (_dependencies.isAndroid) {
      await setUsbHardwareVolume(
        volumeIndex / (usbHardwareVolume.value?.intervals ?? 100),
      );
    }
  }

  @override
  Future<void> androidAdjustRemoteVolume(
    AndroidVolumeDirection direction,
  ) async {
    if (_disposed) return;
    if (_cast.active) return _cast.adjustVolume(direction);
    if (_dependencies.isAndroid) await adjustUsbHardwareVolume(direction.index);
  }

  Future<void> _dispose() async {
    _interruptStreamSeek();
    _cancelPendingQueue();
    TrackArtworkFolder.instance.removeListener(_covers.refreshTrackArtwork);
    _autoplay.reset();
    _prefetch.stop();
    _disposed = true;
    playbackSpeed.removeListener(_tempoChanged);
    playbackTempoSupportRevision.removeListener(_tempoChanged);
    _dependencies.songTempoStore.removeListener(_songTemposChanged);
    _dependencies.songGainStore.removeListener(_ownGainsChanged);
    usbAudioStatus.removeListener(refreshPlaybackOutput);
    usbOutput.removeListener(_usbOutputChanged);
    if (_dependencies.isAndroid) {
      usbHardwareVolume.removeListener(_updateAndroidVolume);
    }
    playbackExclusiveStatus.removeListener(refreshPlaybackOutput);
    _watchedGateway?.live.removeListener(_liveInfoChanged);
    _watchedGateway = null;
    _liveRetryTimer?.cancel();
    _liveRetryTimer = null;
    _releaseStreams();
    _runtime.itemSpeed = null;
    _runtime.songTempo = null;
    _runtime.naturalPitch = false;
    playbackPlayedLoudnessChanges.removeListener(_playedLoudnessChanged);
    _dependencies.automaticPreamp.removeListener(_automaticPreampChanged);
    await _autoplay.history.flush();
    await _cast.dispose();
    _runtime.personalization.finish();
    await _runtime.personalization.flush();
    if (_dependencies.isIOS || _dependencies.isAndroid) {
      WidgetsBinding.instance.removeObserver(this);
    }
    if (identical(musicPlayerRuntime.handler, this)) {
      autoMixStatus.value = AutoMixStatus.idle;
      autoMixPreparing.value = false;
    }
    _runtime.detach(this);
    cancelSleepTimer();
    _sleepFade.reset();
    _listeningTimer?.cancel();
    _dependencies.recorder.update(null, playing: false, ended: true);
    await _dependencies.recorder.flush();
    _playRequestGeneration++;
    _headphoneMonitoringRevision++;
    await _automationVolumeSubscription?.cancel();
    await _automationDevicesSubscription?.cancel();
    _outputMonitoringRevision++;
    await _outputDevicesSubscription?.cancel();
    await _playbackAutomation.dispose();
    await _cancelPreparation();
    await _sourceChangeTail;
    await _progressWrite;
    await _autoMix.dispose();
    await _gapless.dispose();
    _haptics.dispose();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    _sourceReady = false;
    for (final player in _playerSubscriptions.keys.toList()) {
      await _disposeDeck(player);
    }
    _activeResolvedPath = null;
    await _sourceCache.dispose();
    await _formats.dispose();
  }
}

Future<MusicPlayerHandler> initMusicPlayer() => musicPlayerRuntime.initialize();

/// Restores the last persisted playback session (if any) into a freshly
/// initialized handler, paused. Entries whose plain file paths no longer
/// exist are dropped; content URIs are kept and fail gracefully at play time.
Future<void> restorePersistedPlaybackSession() =>
    musicPlayerRuntime.restoreSession();
