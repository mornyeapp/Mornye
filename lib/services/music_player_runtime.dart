import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/models/recent_music.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/alsa_output_devices.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/services/exclusive_output_deck.dart';
import 'package:mornye/services/file_access_check.dart';
import 'package:mornye/services/ffmpeg_support.dart' show FFmpegExecution;
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_ranker.dart';
import 'package:mornye/services/autoplay_taste.dart';
import 'package:mornye/services/background_favorites.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/services/cast_playback_deck.dart';
import 'package:mornye/services/discord_presence_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/download_file_recovery.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/lastfm/lastfm_service.dart';
import 'package:mornye/services/listenbrainz/listenbrainz_service.dart';
import 'package:mornye/services/lock_player_service.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/media3_playback_deck.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/windows_media_playback_deck.dart';
import 'package:mornye/services/windows_dolby_loudness.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/media_session_art_cache.dart';
import 'package:mornye/services/media_session_desktop.dart';
import 'package:mornye/services/media_session_filter.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/network_metadata_service.dart';
import 'package:mornye/services/network_playback_cache.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/pcm_analysis.dart' show startPcmWindow;
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_notification.dart';
import 'package:mornye/services/playback_output_volume.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/services/player_widget_service.dart';
import 'package:mornye/services/remote_media_session.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/services/scrobbling/scrobbler.dart';
import 'package:mornye/services/song_analysis.dart';
import 'package:mornye/services/song_gain_store.dart';
import 'package:mornye/services/song_tempo_store.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/services/stream_gateway.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:mornye/services/system_volume_service.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/file_access.dart' show fileExists;

final _log = AppLogger('MusicPlayerRuntime');

/// The handler the system media session talks to, and the player it shows
/// unless a remote device plays in its place.
({SwitchAudioHandler session, MusicPlayerHandler local})? _systemSession;

/// A song the player could not play because of its [format]; [skipped]
/// when the next song plays in its place.
typedef UnplayableSong = ({String format, bool skipped});

/// The process services used by a player. Tests can replace effects without
/// changing the queue, transport, interruption or automation algorithms.
class PlaybackDependencies {
  const PlaybackDependencies({
    this.createDeck = _createDeck,
    this.createCastDeck = _createCastDeck,
    this.createPreviewDeck = _createPreviewDeck,
    this.audioSession = _getAudioSession,
    this.readMetadata = PlatformBridge.readFileMetadata,
    this.readNetworkMetadata = _readNetworkMetadata,
    this.resolveNetworkSource = _resolveNetworkSource,
    this.offlineCopy = _offlineCopy,
    this.networkCache = _networkCache,
    this.networkSourceReachable = _networkSourceReachable,
    this.recoverMissingFile = _recoverMissingFile,
    this.fileAccess = checkFileAccess,
    this.recoverMovedDownload = _recoverMovedDownload,
    this.openPlaybackLease = PlatformBridge.openContentUriPlaybackLease,
    this.parseCueSheet = PlatformBridge.parseCueSheet,
    this.initializeHandler = _initializeAudioHandler,
    this.synchronizePlaybackState = _synchronizePlaybackState,
    this.createPersonalization = AutoplayPersonalization.new,
    this.createTaste = AutoplayTaste.new,
    this.createRanker = AutoplayRanker.new,
    this.createSuggestionOutcomes = SuggestionOutcomes.new,
    this.createSongAnalysis = _createSongAnalysis,
    this.convertAudio = _convertAudio,
    this.createFileDecoder = _createFileDecoder,
    this.callActive = AudioplayersPlaybackDeck.callActive,
    this.playbackCopies,
    StreamGateway? streamGateway,
    MediaProgressStore? progressStore,
    SongTempoStore? songTempoStore,
    SongGainStore? songGainStore,
    AutomaticPreamp? automaticPreamp,
    MediaChapters? chapters,
    AppStateDatabase? sessionDatabase,
    LibraryDatabase? libraryDatabase,
    HistoryDatabase? historyDatabase,
    LibraryCollectionsDatabase? collectionsDatabase,
    ListeningRecorder? recorder,
    CoverStore? coverStore,
    SourceDeletionEvents? sourceDeletionEvents,
    SourceMetadataEvents? sourceMetadataEvents,
    Stream<double>? volumeChanges,
    bool? isIOS,
    bool? isAndroid,
    bool? isMacOS,
    this.notificationChannel = const MethodChannel(
      'com.zarz.mornye/playback_notification',
    ),
  }) : _streamGateway = streamGateway,
       _progressStore = progressStore,
       _songTempoStore = songTempoStore,
       _songGainStore = songGainStore,
       _automaticPreamp = automaticPreamp,
       _chapters = chapters,
       _sessionDatabase = sessionDatabase,
       _libraryDatabase = libraryDatabase,
       _historyDatabase = historyDatabase,
       _collectionsDatabase = collectionsDatabase,
       _recorder = recorder,
       _coverStore = coverStore,
       _sourceDeletionEvents = sourceDeletionEvents,
       _sourceMetadataEvents = sourceMetadataEvents,
       _volumeChanges = volumeChanges,
       _isIOS = isIOS,
       _isAndroid = isAndroid,
       _isMacOS = isMacOS;

  final PlaybackDeck Function(String playerId) createDeck;
  final PlaybackDeck Function(CastOutput output, MediaItem? Function() metadata)
  createCastDeck;

  /// The search and catalog preview player.
  final PlaybackDeck Function(String playerId) createPreviewDeck;
  final Future<AudioSession> Function() audioSession;
  final Future<Map<String, dynamic>> Function(String, {String? displayName})
  readMetadata;
  final Future<Map<String, dynamic>> Function(String) readNetworkMetadata;
  final Future<String> Function(String) resolveNetworkSource;
  final Future<String?> Function(String) offlineCopy;

  /// The local copies of network songs around the one playing; null plays
  /// every network song from its server.
  final NetworkPlaybackCache? Function() networkCache;

  /// Whether a `network://` Library song can play now, as autoplay asks
  /// before queueing it.
  final Future<bool> Function(String) networkSourceReachable;

  /// What plays in place of a local song file that is gone but can be
  /// fetched again, such as a song a paired phone sent that the received
  /// folder pruned: a path, or a URL streaming it as it arrives. Null for
  /// any other path; throws when it cannot be fetched.
  final Future<String?> Function(String) recoverMissingFile;
  final Future<FileAccessCheck> Function(String) fileAccess;
  final Future<String?> Function(
    String source,
    String historyId,
    AppSettings settings,
  )
  recoverMovedDownload;

  /// Opens an Android document for the song starting to play.
  final Future<ContentUriPlaybackLease?> Function(String uri) openPlaybackLease;

  /// Reads a CUE sheet and finds its audio file, for CUE tracks that play.
  final Future<Map<String, dynamic>> Function(String cuePath) parseCueSheet;
  final Future<MusicPlayerHandler> Function(MusicPlayerHandler Function())
  initializeHandler;
  final Future<void> Function() synchronizePlaybackState;
  final MethodChannel notificationChannel;
  final AutoplayPersonalization Function() createPersonalization;
  final AutoplayTaste Function() createTaste;
  final AutoplayRanker Function() createRanker;

  /// The log of how Home's mixes and recommendations go.
  final SuggestionOutcomes Function() createSuggestionOutcomes;

  /// Analysis of how the Library's songs sound, reading songs from it.
  final SongAnalysis Function(LibraryDatabase library) createSongAnalysis;

  /// Runs FFmpeg with these arguments; true when it succeeded. Makes the
  /// FLAC copies AVPlayer plays in place of formats it cannot open.
  final Future<bool> Function(List<String> arguments) convertAudio;

  /// A separate cancellable FFmpeg session for each Windows player.
  final AudioAnalysisJobs<bool> Function() createFileDecoder;

  /// Whether the phone rings or a call is under way.
  final Future<bool> Function() callActive;

  /// Where those copies go, emptied before the first; a folder in the
  /// system temporary directory when null.
  final Directory? playbackCopies;
  final StreamGateway? _streamGateway;
  final MediaProgressStore? _progressStore;
  final SongTempoStore? _songTempoStore;
  final SongGainStore? _songGainStore;
  final AutomaticPreamp? _automaticPreamp;
  final MediaChapters? _chapters;

  /// The gateway the app installed for stations and streamed episodes.
  static StreamGateway appStreamGateway = DirectStreamGateway();

  /// Opens stations and streamed episodes for the engines.
  StreamGateway get streamGateway => _streamGateway ?? appStreamGateway;

  /// Where episodes and audiobook files keep their positions.
  MediaProgressStore get progressStore =>
      _progressStore ?? MediaProgressStore.instance;

  /// The songs that keep their own speed and pitch.
  SongTempoStore get songTempoStore =>
      _songTempoStore ?? SongTempoStore.instance;

  /// The songs, shows and books that keep their own gain.
  SongGainStore get songGainStore => _songGainStore ?? SongGainStore.instance;

  /// The pre-amp the Library's quietest song decides.
  AutomaticPreamp get automaticPreamp =>
      _automaticPreamp ?? AutomaticPreamp.instance;
  MediaChapters get chapters => _chapters ?? MediaChapters.instance;
  final AppStateDatabase? _sessionDatabase;
  final LibraryDatabase? _libraryDatabase;
  final HistoryDatabase? _historyDatabase;
  final LibraryCollectionsDatabase? _collectionsDatabase;
  final ListeningRecorder? _recorder;
  final CoverStore? _coverStore;
  final SourceDeletionEvents? _sourceDeletionEvents;
  final SourceMetadataEvents? _sourceMetadataEvents;
  final Stream<double>? _volumeChanges;
  final bool? _isIOS, _isAndroid, _isMacOS;

  AppStateDatabase get sessionDatabase =>
      _sessionDatabase ?? AppStateDatabase.instance;
  LibraryDatabase get libraryDatabase =>
      _libraryDatabase ?? LibraryDatabase.instance;
  HistoryDatabase get historyDatabase =>
      _historyDatabase ?? HistoryDatabase.instance;
  LibraryCollectionsDatabase get collectionsDatabase =>
      _collectionsDatabase ?? LibraryCollectionsDatabase.instance;
  ListeningRecorder get recorder => _recorder ?? listeningRecorder;
  CoverStore get coverStore => _coverStore ?? CoverStore.instance;
  SourceDeletionEvents get sourceDeletionEvents =>
      _sourceDeletionEvents ?? SourceDeletionEvents.instance;
  SourceMetadataEvents get sourceMetadataEvents =>
      _sourceMetadataEvents ?? SourceMetadataEvents.instance;
  Stream<double> get volumeChanges =>
      _volumeChanges ?? SystemVolumeService.instance.changes;
  bool get isIOS => _isIOS ?? Platform.isIOS;
  bool get isAndroid => _isAndroid ?? Platform.isAndroid;

  /// The macOS app, which plays through AVPlayer like iOS.
  bool get isMacOS => _isMacOS ?? (isDesktopPlatform && Platform.isMacOS);

  // Each deck needs a fresh native id while its predecessor is being released.
  static int _media3Decks = 0;
  static int _windowsMediaDecks = 0;

  // Windows and Linux play through libmpv. Without the library they fall
  // back to audioplayers, which has no equalizer there. Windows moves Dolby
  // songs (E-AC-3, AC-4) to its own media engine, which keeps Dolby Atmos.
  // macOS plays through AVPlayer and moves to libmpv for exclusive output
  // (hog mode). Android moves ordinary sources to media3 while its beta
  // engine is on.
  static PlaybackDeck _createDeck(String playerId) => _deckFor(playerId);

  /// A preview plays the whole song, whatever the mixer says.
  static PlaybackDeck _deckFor(String playerId, {bool preview = false}) {
    if (!kMornyeMobileBuild &&
        playbackEngine == PlaybackEngine.mediaKit &&
        MediaKitPlaybackDeck.isAvailable) {
      final mpv = MediaKitPlaybackDeck(
        playerId: playerId,
        songPartsAvailable: !preview,
      );
      if (defaultTargetPlatform != TargetPlatform.windows) return mpv;
      // Both engines follow the default output; a change tells libmpv to
      // try exclusive mode on the new device.
      watchWindowsOutputDevice();
      watchWindowsDolbyLoudness();
      return WindowsDolbyEngineDeck(
        mpv: mpv,
        createWindowsMedia: () => WindowsMediaPlaybackDeck(
          playerId: '$playerId-dolby-${_windowsMediaDecks++}',
          beforeOutput: () => mpv.outputClosed(),
        ),
      );
    }
    final shared = AudioplayersPlaybackDeck(
      playerId: playerId,
      songPartsAvailable: preview ? false : null,
    );
    if (!isDesktopPlatform && defaultTargetPlatform == TargetPlatform.android) {
      return Media3EngineDeck(
        audioplayers: shared,
        createMedia3: () =>
            Media3PlaybackDeck(playerId: '$playerId-media3-${_media3Decks++}'),
      );
    }
    if (!isDesktopPlatform || defaultTargetPlatform != TargetPlatform.macOS) {
      return shared;
    }
    return ExclusiveOutputDeck(
      shared: shared,
      createExclusive: () => MediaKitPlaybackDeck(playerId: playerId),
      exclusiveAvailable: () => MediaKitPlaybackDeck.isAvailable,
    );
  }

  static PlaybackDeck _createCastDeck(
    CastOutput output,
    MediaItem? Function() metadata,
  ) => CastPlaybackDeck(output: output, metadata: metadata);

  // Previews follow the in-app volume on desktop. Mobile previews keep
  // playing without the equalizer, and on Android through audioplayers
  // whichever engine the music player uses: they are short streamed clips,
  // and a second media3 player would only add one more output to manage.
  static PlaybackDeck _createPreviewDeck(String playerId) => isDesktopPlatform
      ? _deckFor(playerId, preview: true)
      : AudioplayersPlaybackDeck(
          playerId: playerId,
          equalizerAvailable: false,
          songPartsAvailable: false,
        );
  static Future<AudioSession> _getAudioSession() => AudioSession.instance;
  static Future<bool> _convertAudio(List<String> arguments) async =>
      (await FFmpegExecution.arguments(arguments)).success;
  static AudioAnalysisJobs<bool> _createFileDecoder() => AudioAnalysisJobs(
    start: (args) => startPcmWindow(args, const Duration(seconds: 30)),
    cancel: FFmpegExecution.cancel,
  );
  static SongAnalysis _createSongAnalysis(LibraryDatabase library) =>
      SongAnalysis(library: library);
  static Future<Map<String, dynamic>> _readNetworkMetadata(String source) =>
      NetworkMetadataService.instance.read(source);
  static Future<String> _resolveNetworkSource(String source) =>
      NetworkStorageService.instance.resolve(source, playback: true);
  static Future<String?> _offlineCopy(String source) async {
    final row = await HistoryDatabase.instance.findOfflineCopy(source);
    final path = row?['filePath'] as String?;
    return path != null && await fileExists(path) ? path : null;
  }

  static NetworkPlaybackCache? _networkCache() => NetworkPlaybackCache.instance;

  static Future<bool> _networkSourceReachable(String source) =>
      NetworkStorageService.instance.reachable(source);
  static Future<String?> _recoverMissingFile(String path) async {
    final sources = NetworkStorageService.instance.virtualSources;
    return sources is NetworkLocalCopies ? sources.recover(path) : null;
  }

  static Future<String?> _recoverMovedDownload(
    String source,
    String historyId,
    AppSettings settings,
  ) => DownloadFileRecovery.instance.recover(
    source,
    historyId: historyId,
    settings: settings,
  );

  static Future<void> _synchronizePlaybackState() async {
    // The session's switch takes each state from the player a microtask
    // later; let the one just published reach it first.
    await Future<void>.delayed(Duration.zero);
    await AudioService.synchronizePlaybackState();
  }

  /// The skip intervals of spoken items, from the settings the runtime had
  /// when it started the system session.
  static ({Duration forward, Duration back}) _skipIntervals = (
    forward: const Duration(seconds: 30),
    back: const Duration(seconds: 15),
  );

  static Future<MusicPlayerHandler> _initializeAudioHandler(
    MusicPlayerHandler Function() builder,
  ) async {
    // MPRIS on Linux and SMTC on Windows; other OSes keep the plugin and
    // send it only the states their sessions cannot advance themselves.
    installDesktopMediaSession();
    // Under the filter, so lyrics replace the title for the system alone.
    installLockScreenLyrics();
    installMediaSessionFilter();
    // Lyrics timing follows the output music plays on (Android and iOS).
    LyricsOutputWatcher.instance.start();
    late final MusicPlayerHandler handler;
    final skips = _skipIntervals;
    final session = await AudioService.init(
      // The switch lets a remote device take over the system session.
      builder: () => SwitchAudioHandler(handler = builder()),
      cacheManager: mediaSessionArtCache(),
      config: AudioServiceConfig(
        // iOS labels its skip buttons with these once, at start; a later
        // change of the settings jumps by the new amount under the old label.
        fastForwardInterval: skips.forward,
        rewindInterval: skips.back,
        androidNotificationChannelId: 'com.zarz.mornye.playback',
        androidNotificationChannelName: 'Playback',
        // The notification mark omits the adaptive launcher's safe-zone padding.
        androidNotificationIcon: 'drawable/ic_notification_mornye',
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
        // Keep background resume eligible for audio focus. The Android fork
        // releases the CPU wake lock on pause and demotes the service on stop.
        androidStopForegroundOnPause: false,
        androidBrowsableRootExtras: MediaLibraryBrowser.rootExtras,
      ),
    );
    _systemSession = (session: session, local: handler);
    return handler;
  }
}

/// Owns a player lifetime and its latest immutable settings. Configuration is
/// available before lazy initialization and remains live while it is pending.
class MusicPlayerRuntime {
  MusicPlayerRuntime({
    AppSettings settings = const AppSettings(),
    this.dependencies = const PlaybackDependencies(),
  }) : _settings = settings;

  final PlaybackDependencies dependencies;
  LastfmService? _lastfm, _librefm;
  ListenBrainzService? _listenBrainz;
  LastfmService get lastfm => _lastfm ??= LastfmService();
  LastfmService get librefm => _librefm ??= LastfmService.librefm();
  ListenBrainzService get listenBrainz =>
      _listenBrainz ??= ListenBrainzService();
  List<Scrobbler?> get _createdScrobblers => [_lastfm, _librefm, _listenBrainz];
  AutoplayPersonalization? _personalization;
  // What learning observes also teaches [taste] what plays together and
  // [ranker] how much each part of a score counts, and tells
  // [suggestionOutcomes] how a mix's songs go.
  AutoplayPersonalization get personalization =>
      _personalization ??= (dependencies.createPersonalization()
        ..feedback.listen(taste.record)
        ..feedback.listen(ranker.record)
        ..feedback.listen(
          (feedback) => suggestionOutcomes.recordPlay(
            feedback,
            queue: _handler?.queueGeneration,
          ),
        ));
  AutoplayTaste? _taste;
  AutoplayTaste get taste => _taste ??= dependencies.createTaste();
  AutoplayRanker? _ranker;
  AutoplayRanker get ranker => _ranker ??= dependencies.createRanker();
  SuggestionOutcomes? _suggestionOutcomes;
  SuggestionOutcomes get suggestionOutcomes =>
      _suggestionOutcomes ??= (dependencies.createSuggestionOutcomes()
        ..enabled = _learns(_settings));

  /// Whether learning is on, as the player configures it, before the
  /// player has started too.
  static bool _learns(AppSettings settings) =>
      settings.autoplayPersonalization && settings.playerMode == 'internal';
  SongAnalysis? _songAnalysis;

  /// How the Library's songs sound, analyzed in the background for Autoplay.
  SongAnalysis get songAnalysis =>
      _songAnalysis ??= dependencies.createSongAnalysis(
        dependencies.libraryDatabase,
      )..configure(_settings);
  AppSettings _settings;
  MusicPlayerHandler? _handler;
  final _airPlayPlayerId = ValueNotifier<String?>(null);

  /// The local music player only. A preview or an effects player may also
  /// be playing through the Darwin plugin at the same time.
  ValueListenable<String?> get airPlayPlayerId => _airPlayPlayerId;

  void refreshAirPlayPlayer(MusicPlayerHandler owner) {
    if (!_disposed && identical(owner, _handler)) {
      _airPlayPlayerId.value = owner.airPlayPlayerId;
    }
  }

  void Function()? _unsubscribeSourceDeletion;
  void Function()? _unsubscribeSourceMetadata;
  Future<MusicPlayerHandler>? _initFuture;
  Future<void>? _restoreFuture;
  final _restoreSettled = Completer<void>();
  final _handlers = StreamController<MusicPlayerHandler?>.broadcast(sync: true);
  final _mutedPlaybackEvents = StreamController<void>.broadcast();
  final _unplayableSongs = StreamController<UnplayableSong>.broadcast();
  final _missingSongs = StreamController<String>.broadcast();
  bool _initializing = false;
  bool _disposed = false;
  Future<void>? _disposeFuture;
  String _unknownTitle = 'Unknown title', _unknownArtist = 'Unknown artist';
  PlaybackNotification _notification = const PlaybackNotification();
  Future<bool> Function(MediaItem)? _toggleFavorite;
  StreamSubscription<MediaItem?>? _backgroundFavorites;
  Future<void> Function()? exclusiveAudioHook;
  RemotePlayback? _remote;
  RemoteMediaSession? _remoteSession;
  bool _soundsBesideRemote = false;
  final _arriving = <String, ({String url, Future<void> done})>{};
  bool _coversPrepared = false;
  static const _coverTrimDelay = Duration(minutes: 2);

  /// The Library that media browsers such as Android Auto show.
  late final browser = MediaLibraryBrowser(
    library: dependencies.libraryDatabase,
    history: dependencies.historyDatabase,
    collections: dependencies.collectionsDatabase,
    includeLocal: () => _settings.localLibraryEnabled,
    strings: () => appLocalizationsFor(_settings.locale),
    showsSpoken: () => _settings.showsRadioTab,
    recent: _recentlyPlayed,
    covers: dependencies.coverStore,
  );

  /// What was played in the last four weeks, as Home's Recently Played reads
  /// it; nothing while the listening record is off.
  Future<List<RecentMusic>> _recentlyPlayed(int limit) async {
    if (!_settings.listeningStatisticsEnabled) return const [];
    await dependencies.recorder.flush();
    final now = DateTime.now();
    final played = await ListeningStatisticsStore.instance.loadReplayableTracks(
      DateTime(now.year, now.month, now.day - 27),
      DateTime(now.year, now.month, now.day + 1),
      limit: limit * 6,
      latestFirst: true,
    );
    return browser.recentOf([
      for (final total in played) total.track,
    ], limit: limit);
  }

  AppSettings get settings => _settings;
  MusicPlayerHandler? get handler => _initializing ? null : _handler;
  String get unknownTitle => _unknownTitle;
  String get unknownArtist => _unknownArtist;
  PlaybackNotification get notification => _notification;

  // Transient feedback is never replayed when a screen or app shell reopens.
  Stream<void> get mutedPlaybackEvents => _mutedPlaybackEvents.stream;

  void notifyMutedPlayback() {
    if (!_disposed) _mutedPlaybackEvents.add(null);
  }

  /// Songs whose format this device cannot play, as they fail.
  Stream<UnplayableSong> get unplayableSongs => _unplayableSongs.stream;

  void notifyUnplayableSong(String format, {required bool skipped}) {
    if (!_disposed) _unplayableSongs.add((format: format, skipped: skipped));
  }

  /// Titles of songs taken out of the queue because their file is gone.
  Stream<String> get missingSongs => _missingSongs.stream;

  void notifyMissingSong(String title) {
    if (!_disposed) _missingSongs.add(title);
  }

  /// Feeds the exclusive output setting to the decks.
  void _configureExclusiveOutput(AppSettings settings) {
    final exclusive = settings.exclusiveOutput && isDesktopPlatform;
    if (!exclusive) {
      playbackExclusiveStatus.value = ExclusiveOutputStatus.pending;
    } else if (!playbackExclusiveOutput.value) {
      // Stop a playing preview before its deck would reopen the output too.
      unawaited(exclusiveAudioHook?.call());
    }
    if (exclusive && defaultTargetPlatform == TargetPlatform.linux) {
      final device = settings.exclusiveOutputDevice;
      if (device.isNotEmpty) {
        playbackExclusiveDevice.value = device;
      } else {
        // No choice yet: the first card, as ALSA's own default.
        unawaited(
          listAlsaOutputDevices().then((devices) {
            if (devices.isNotEmpty && _settings.exclusiveOutputDevice.isEmpty) {
              playbackExclusiveDevice.value = devices.first.id;
            }
          }),
        );
      }
    }
    playbackExclusiveOutput.value = exclusive;
  }

  double? _itemSpeed;

  /// The speed the current item plays at in place of the `playbackSpeed`
  /// setting: a show's or book's own, 1 for a station; null follows the
  /// setting. Only the handler sets it, as each item becomes current. This
  /// runtime is the one writer of [playbackSpeed] apart from live previews
  /// of the tempo sheet and Play together.
  double? get itemSpeed => _itemSpeed;
  set itemSpeed(double? speed) {
    // Songs after songs leave the speed alone, as Play together sets it.
    if (speed == _itemSpeed) return;
    _itemSpeed = speed;
    playbackSpeed.value = _speedFor(_settings);
  }

  SongTempo? _songTempo;

  /// The speed and pitch the current song keeps for itself in place of the
  /// settings; null follows them. Only the handler sets it.
  SongTempo? get songTempo => _songTempo;
  set songTempo(SongTempo? tempo) {
    if (tempo == _songTempo) return;
    _songTempo = tempo;
    // Play together sets the speed itself to keep devices in step.
    if (_override != null) return;
    playbackSpeed.value = _speedFor(_settings);
    playbackPitch.value = _pitchFor(_settings);
  }

  /// The song's own tempo, which gives way to Play together.
  SongTempo? get _appliedSongTempo => _override == null ? _songTempo : null;

  /// What a song keeping [own] plays at: [own], else the settings.
  SongTempo songTempoFor(SongTempo? own) =>
      (_override == null ? own : null) ?? SongTempo.of(_settings);

  double _speedFor(AppSettings settings) =>
      _itemSpeed ?? _appliedSongTempo?.speed ?? settings.playbackSpeed;

  bool _naturalPitch = false;

  /// True while a station, episode or book plays: voices keep their own
  /// pitch whatever the song pitch settings say. Only the handler sets it.
  bool get naturalPitch => _naturalPitch;
  set naturalPitch(bool natural) {
    if (natural == _naturalPitch) return;
    _naturalPitch = natural;
    playbackPitch.value = _pitchFor(_settings);
  }

  PlaybackPitch _pitchFor(AppSettings settings) {
    if (_naturalPitch) return PlaybackPitch.none;
    final own = _appliedSongTempo;
    return PlaybackPitch(
      semitones: own?.pitch ?? settings.playbackPitch,
      followsRate: !(own?.keepPitch ?? settings.playbackKeepPitch),
    );
  }

  /// The settings [configure] was given last, before [_override].
  AppSettings? _requested;
  AppSettings Function(AppSettings settings)? _override;

  /// Plays with [override] applied to every settings snapshot until it is
  /// cleared with null, without saving anything: a crash or restart forgets
  /// it. Mornye Link Play together switches off what cannot stay in step.
  void overrideSettings(AppSettings Function(AppSettings settings)? override) {
    _override = override;
    configure(_requested ?? _settings);
  }

  void configure(AppSettings requested) {
    _requested = requested;
    final settings = _override?.call(requested) ?? requested;
    final previous = _settings;
    _settings = settings;
    playbackOutputTuning.value = settings.outputTuning;
    _configureExclusiveOutput(settings);
    // The decks read it as each song loads.
    playbackMedia3Engine.value =
        settings.media3Engine && dependencies.isAndroid;
    // AutoMix times its fades and beat matching on the clock, which silence
    // skipping would outrun.
    playbackSkipSilence.value =
        settings.skipSilence &&
        settings.media3Engine &&
        !settings.autoMix &&
        dependencies.isAndroid;
    playbackSpatialAudio.value = settings.spatialAudio;
    // Windows decks read it as each song loads.
    playbackWindowsDolbyEngine.value = settings.windowsDolbyEngine;
    playbackWindowsDolbyLoudness.value = settings.windowsDolbyLoudness;
    playbackSpeed.value = _speedFor(settings);
    playbackPitch.value = _pitchFor(settings);
    configureLockScreenLyrics(
      enabled: settings.lockScreenLyrics,
      preference: settings.lockScreenLyricsPreference,
      readerScripts: lyricsReaderScriptsFor(settings),
      keepTitle: settings.lockScreenLyricsKeepTitle,
      // iOS already shows the line wherever Mornye is in the background.
      inNotification:
          settings.lockScreenLyricsInNotification && dependencies.isAndroid,
      inWidget: settings.lockScreenLyricsInWidget,
    );
    LockPlayerService.instance.configure(settings);
    _songAnalysis?.configure(settings);
    _suggestionOutcomes?.enabled = _learns(settings);
    _handler?.applySettings(previous);
    if (previous.playerMode == 'internal' &&
        settings.playerMode != 'internal') {
      _restoreFuture = null;
      final handler = _handler;
      if (handler != null) {
        unawaited(
          handler.stop(keepResume: true).catchError((
            Object error,
            StackTrace stack,
          ) {
            _log.e('Failed to stop the internal player', error, stack);
          }),
        );
      }
    }
  }

  /// Starts analyzing Library songs in the background, and the song playing
  /// soon after it starts.
  void startSongAnalysis() {
    if (_disposed) return;
    // Stations, episodes and audiobook files are never analyzed.
    songAnalysis.start(
      mediaItemEvents().map((item) => mediaKindOf(item).isSong ? item : null),
    );
  }

  /// Reads which network covers are stored, so songs show theirs from the
  /// start, then trims the stored covers once, a while later.
  void prepareCovers() {
    if (_coversPrepared || _disposed) return;
    _coversPrepared = true;
    final covers = dependencies.coverStore;
    unawaited(
      () async {
        await covers.warmUp();
        await Future<void>.delayed(_coverTrimDelay);
        if (!_disposed) await covers.trim();
      }().catchError((Object error) {
        _log.w('Could not trim stored covers: $error');
      }),
    );
  }

  void updateStrings({
    required String unknownTitle,
    required String unknownArtist,
  }) {
    _unknownTitle = unknownTitle;
    _unknownArtist = unknownArtist;
  }

  /// Media controls for playback that started while the app shell is closed,
  /// such as from a car. Its star loves songs through [favorites] and shows
  /// whether the current song is loved, until the shell configures them.
  void configureBackgroundNotification({
    required PlaybackNotification presentation,
    required BackgroundFavorites favorites,
  }) {
    if (_toggleFavorite != null || _disposed) return;
    _notification = presentation;
    _toggleFavorite = favorites.toggle;
    _handler?.refreshNotificationControls();
    ({String id, Object? source})? shown;
    _backgroundFavorites = mediaItemEvents().listen((item) async {
      final current = item == null
          ? null
          : (id: item.id, source: item.extras?['source']);
      if (item == null || current == shown) return;
      shown = current;
      try {
        final loved = await favorites.isLoved(item);
        if (_backgroundFavorites != null && shown == current) {
          updateFavorite(item, loved);
        }
      } catch (error) {
        _log.w('Could not read whether the song is loved: $error');
      }
    });
  }

  void configureNotification({
    required PlaybackNotification presentation,
    required Future<bool> Function(MediaItem) toggleFavorite,
  }) {
    unawaited(_backgroundFavorites?.cancel());
    _backgroundFavorites = null;
    _notification = presentation;
    _toggleFavorite = toggleFavorite;
    _handler?.refreshNotificationControls();
    if (dependencies.isIOS) {
      dependencies.notificationChannel.setMethodCallHandler((call) async {
        if (call.method == 'favorite') {
          await _handler?.customAction(PlaybackNotification.favoriteAction);
        }
      });
      unawaited(_publishNotificationFavorite());
    }
  }

  Future<bool?> toggleFavorite(MediaItem item) async =>
      _toggleFavorite?.call(item);

  void updateFavorite(MediaItem item, bool loved) {
    _notification = _notification.withFavorite(item, loved);
    _handler?.refreshNotificationControls();
    if (dependencies.isIOS) unawaited(_publishNotificationFavorite());
  }

  Future<void> _publishNotificationFavorite() async {
    try {
      await dependencies.notificationChannel.invokeMethod<void>('update', {
        'enabled': _notification.mornye && _notification.mediaId != null,
        'loved': _notification.loved,
        'label': _notification.favoriteActionLabel,
      });
    } on MissingPluginException {
      // Tests do not install the iOS remote-command bridge.
    } on PlatformException catch (error) {
      _log.w('Could not update the system favorite action: ${error.code}');
    }
  }

  void attach(MusicPlayerHandler handler) {
    if (_disposed) throw StateError('This playback runtime was disposed');
    final existing = _handler;
    if (existing != null && !identical(existing, handler)) {
      throw StateError('This playback runtime already owns a handler');
    }
    _handler = handler;
    if (dependencies.isMacOS) refreshAirPlayPlayer(handler);
    if (!identical(existing, handler)) {
      _unsubscribeSourceDeletion = dependencies.sourceDeletionEvents.subscribe(
        handler.onSourceDeleted,
        beforeDelete: handler.prepareSourceDeletion,
      );
      _unsubscribeSourceMetadata = dependencies.sourceMetadataEvents.subscribe(
        handler.onSourceMetadataChanged,
      );
    }
    if (!_initializing && !identical(existing, handler)) _handlers.add(handler);
  }

  void detach(MusicPlayerHandler handler) {
    if (!identical(_handler, handler)) return;
    for (final scrobbler in _createdScrobblers) {
      scrobbler?.bind(null);
    }
    _unsubscribeSourceDeletion?.call();
    _unsubscribeSourceDeletion = null;
    _unsubscribeSourceMetadata?.call();
    _unsubscribeSourceMetadata = null;
    _handler = null;
    _airPlayPlayerId.value = null;
    _restoreFuture = null;
    if (!_handlers.isClosed) _handlers.add(null);
  }

  Future<MusicPlayerHandler> initialize() {
    if (_disposed) {
      return Future.error(StateError('This playback runtime was disposed'));
    }
    final pending = _initFuture;
    if (pending != null) return pending;
    final existing = _handler;
    if (existing != null) return Future.value(existing);
    return _initFuture = _initialize();
  }

  /// Decks start at the in-app volume the listener left.
  Future<void> restoreOutputVolume() async {
    if (isDesktopPlatform) {
      await PlaybackOutputVolumeStore.ensureRestored();
    } else if (dependencies.isAndroid || dependencies.isIOS) {
      await FinePlayerVolume.instance.restore();
    }
  }

  Future<MusicPlayerHandler> _initialize() async {
    _initializing = true;
    MusicPlayerHandler? created;
    try {
      // Defer even a synchronous test initializer until _initFuture is stored.
      await Future<void>.value();
      if (dependencies.isAndroid) {
        unawaited(
          safPlayerLyrics.restore().catchError((Object error) {
            _log.w('Could not restore pending lyrics: $error');
          }),
        );
      }
      await restoreOutputVolume();
      PlaybackDependencies._skipIntervals = (
        forward: Duration(seconds: _settings.skipForwardSeconds),
        back: Duration(seconds: _settings.skipBackSeconds),
      );
      final handler = await dependencies.initializeHandler(() {
        if (_disposed) throw StateError('This playback runtime was disposed');
        return created = MusicPlayerHandler(runtime: this);
      });
      if (_disposed || handler.isDisposed || !identical(_handler, handler)) {
        throw StateError(
          'Playback initialization returned an inactive handler',
        );
      }
      _initializing = false;
      _handlers.add(handler);
      if (dependencies.isAndroid || dependencies.isIOS) {
        PlayerWidgetService.instance.bind(
          handler,
          isLoved: (item) => _notification.isLoved(item),
          recent: _recentlyPlayed,
        );
      }
      LockPlayerService.instance.feed.bind(
        handler,
        isLoved: (item) => _notification.isLoved(item),
      );
      // Desktop presence goes through the Rust IPC client instead of the SDK.
      if (dependencies.isAndroid || dependencies.isIOS || isDesktopPlatform) {
        DiscordPresenceService.instance.bind(handler);
      }
      // Every service counts the same listen and keeps its own queue.
      for (final scrobbler in <Scrobbler>[lastfm, librefm, listenBrainz]) {
        scrobbler.bind(
          handler,
          unknownTitle: () => unknownTitle,
          unknownArtist: () => unknownArtist,
        );
      }
      return handler;
    } catch (error, stack) {
      _log.e('Failed to initialize playback', error, stack);
      await created?.dispose();
      rethrow;
    } finally {
      _initializing = false;
      _initFuture = null;
    }
  }

  Future<void> restoreSession() {
    if (_settings.playerMode != 'internal') {
      _settleRestore();
      return Future.value();
    }
    return _restoreFuture ??= restorePlaybackSession(
      this,
    ).then<void>((_) => _settleRestore());
  }

  /// Done once [restoreSession] has run: the queue left open is in the player
  /// again, or cannot be.
  Future<void> get restoreSettled => _restoreSettled.future;

  void _settleRestore() {
    if (!_restoreSettled.isCompleted) _restoreSettled.complete();
  }

  /// [MusicPlayerHandler.recoverRestoredArtwork] after [restoreSession].
  Future<void> recoverRestoredArtwork() async {
    await restoreSession();
    await handler?.recoverRestoredArtwork();
  }

  /// Plays the local file [path], still being written (a song a paired
  /// phone is sending), from [url] until [done] completes, so it starts
  /// before the file is whole.
  void streamWhileArriving(
    String path, {
    required String url,
    required Future<void> done,
  }) {
    final entry = (url: url, done: done);
    _arriving[path] = entry;
    unawaited(
      done.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
        if (identical(_arriving[path], entry)) _arriving.remove(path);
      }),
    );
  }

  /// The stream and completion of [path] while it is still arriving.
  ({String url, Future<void> done})? arrivingFile(String path) =>
      _arriving[path];

  /// Capture the destination at open time. A first seek may come after the
  /// transfer has finished and the registration has already been removed.
  ({String path, Future<void> done})? arrivingStream(String url) {
    for (final entry in _arriving.entries) {
      if (entry.value.url == url) {
        return (path: entry.key, done: entry.value.done);
      }
    }
    return null;
  }

  /// Hands the system media session (notification, lock screen, headset and
  /// car buttons) to [remote] while it plays in this device's place, and
  /// back to this device's player when null. A Library song picked in the
  /// car plays here and takes the session back.
  Future<void> showRemote(RemotePlayback? remote) async {
    if (identical(remote, _remote)) return;
    _remote = remote;
    _handler?.refreshPlaybackOutput();
    if (remote != null) {
      try {
        await initialize();
      } on Object {
        return;
      }
    }
    if (identical(remote, _remote) && !_disposed) _showSession(remote);
  }

  void _showSession(RemotePlayback? remote) {
    final system = _systemSession;
    if (system == null || !identical(system.local, _handler)) return;
    _remoteSession?.dispose();
    _remoteSession = null;
    system.session.inner = remote == null
        ? system.local
        : _remoteSession = RemoteMediaSession(
            remote,
            local: system.local,
            onLocal: () => _showSession(null),
            ownVolume: _soundsBesideRemote,
          );
  }

  /// Whether this device sounds too while a remote one is shown, as when
  /// the two play together: the system volume keys then stay on this device.
  set soundsBesideRemote(bool value) {
    _soundsBesideRemote = value;
    _remoteSession?.ownVolume = value;
    _handler?.refreshPlaybackOutput();
  }

  /// Whether a remote device plays in this one's place.
  bool get playsElsewhere => _remote != null && !_soundsBesideRemote;

  /// The default runtime lives for the app lifetime. Scoped runtimes close
  /// subscriptions and reject new initialization when their owner disposes.
  Future<void> dispose() => _disposeFuture ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    _toggleFavorite = null;
    unawaited(_backgroundFavorites?.cancel());
    _backgroundFavorites = null;
    exclusiveAudioHook = null;
    _remoteSession?.dispose();
    _remoteSession = null;
    await _handler?.dispose();
    await Future.wait([
      for (final scrobbler in _createdScrobblers)
        if (scrobbler != null) scrobbler.close(),
    ]);
    try {
      await _initFuture;
    } catch (_) {
      // Initialization may have failed because its pending handler was closed.
    }
    await _personalization?.dispose();
    await _taste?.dispose();
    await _ranker?.dispose();
    await _suggestionOutcomes?.dispose();
    await _songAnalysis?.dispose();
    _airPlayPlayerId.dispose();
    await _handlers.close();
    await _mutedPlaybackEvents.close();
    await _unplayableSongs.close();
    await _missingSongs.close();
  }

  Stream<T> _events<T>(
    Stream<T> Function(MusicPlayerHandler) select, {
    List<T> initial = const [],
  }) => Stream<T>.multi((listener) {
    StreamSubscription<T>? events;
    var revision = 0;
    void selectHandler(MusicPlayerHandler? handler) {
      final selectedRevision = ++revision;
      unawaited(events?.cancel());
      events = null;
      if (handler == null) {
        for (final value in initial) {
          listener.addSync(value);
        }
      } else {
        events = select(handler).listen((value) {
          if (selectedRevision == revision) listener.addSync(value);
        }, onError: listener.addErrorSync);
      }
    }

    // Register first: UI listeners can cancel immediately while initialization
    // is pending, and can follow a replacement handler after disposal.
    final ready = _handlers.stream.listen(
      selectHandler,
      onDone: listener.closeSync,
    );
    selectHandler(handler);
    listener.onCancel = () {
      revision++;
      unawaited(ready.cancel());
      unawaited(events?.cancel());
    };
  });

  Stream<MediaItem?> mediaItemEvents() =>
      _events((handler) => handler.mediaItem, initial: [null]);
  Stream<PlaybackState> playbackStateEvents() =>
      _events((handler) => handler.playbackState);
  Stream<List<MediaItem>> queueEvents() =>
      _events((handler) => handler.queue, initial: [const []]);
  Stream<bool> previousQueueEvents() =>
      _events((handler) => handler.previousQueueAvailable, initial: [false]);
}

final musicPlayerRuntime = MusicPlayerRuntime();
