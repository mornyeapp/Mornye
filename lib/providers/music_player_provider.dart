import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_row_mapper.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_media_identity.dart';
import 'package:mornye/services/library_mixes.dart' show LibraryMixKind;
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/utils/artist_utils.dart';

export 'package:mornye/services/playable_media.dart'
    show playableFromHistory, playableFromLocal;

final musicPlayerRuntimeProvider = Provider<MusicPlayerRuntime>(
  (ref) => musicPlayerRuntime,
);

/// The device that plays in this one's place, or null while this one plays.
/// The app root overrides it with Mornye Link's paired desktop.
final activeRemotePlaybackProvider = Provider<RemotePlayback?>((ref) => null);

/// The device songs picked here go to: [activeRemotePlaybackProvider], or
/// one chosen to take them before it plays in this one's place. The app
/// root overrides it with Mornye Link's chosen phone.
final pickRemotePlaybackProvider = Provider<RemotePlayback?>(
  (ref) => ref.watch(activeRemotePlaybackProvider),
);

/// Whether this device sounds too while [activeRemotePlaybackProvider]
/// plays, so its volume controls set its own volume. The app root overrides
/// it with Mornye Link's Play together.
final soundsBesideRemoteProvider = Provider<bool>((ref) => false);

/// Whether the sleep timer is offered: it stops this device's own player,
/// so not while a paired device plays in its place.
final sleepTimerAvailableProvider = Provider<bool>(
  (ref) =>
      ref.watch(activeRemotePlaybackProvider) == null ||
      ref.watch(soundsBesideRemoteProvider),
);

/// External apps own playback on this device. A remote Mornye player keeps
/// its controls while this device is only controlling it.
final playerUiEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(settingsProvider.select((s) => s.playerMode == 'internal')) ||
      ref.watch(activeRemotePlaybackProvider) != null,
);

/// The active remote device's volume, 0 to 1; no value while this device
/// plays.
final activeRemoteVolumeProvider = StreamProvider<double>(
  (ref) =>
      ref.watch(activeRemotePlaybackProvider)?.volumes ?? const Stream.empty(),
);

/// The song file on its way to the active remote device, or null.
final activeRemoteTransferProvider = StreamProvider<RemoteTransfer?>(
  (ref) =>
      ref.watch(activeRemotePlaybackProvider)?.transfers ?? Stream.value(null),
);

/// What the player screens show: the active remote device's track, else the
/// local player's.
final currentMediaItemProvider =
    StreamNotifierProvider<CurrentMediaItemNotifier, MediaItem?>(
      CurrentMediaItemNotifier.new,
    );

class CurrentMediaItemNotifier extends StreamNotifier<MediaItem?> {
  @override
  Stream<MediaItem?> build() {
    if (!ref.watch(playerUiEnabledProvider)) return Stream.value(null);
    return ref.watch(activeRemotePlaybackProvider)?.mediaItems ??
        ref.watch(musicPlayerRuntimeProvider).mediaItemEvents();
  }

  @override
  bool updateShouldNotify(
    AsyncValue<MediaItem?> previous,
    AsyncValue<MediaItem?> next,
  ) {
    // MediaItem equality compares IDs only. A new snapshot of the same track
    // can carry its late duration, artwork or metadata and must reach the UI.
    if (previous is AsyncData<MediaItem?> && next is AsyncData<MediaItem?>) {
      return !identical(previous.value, next.value);
    }
    return super.updateShouldNotify(previous, next);
  }
}

/// The local player's track, also while a remote device plays in its place:
/// what this device's media notification shows.
final localMediaItemProvider =
    StreamNotifierProvider<LocalMediaItemNotifier, MediaItem?>(
      LocalMediaItemNotifier.new,
    );

class LocalMediaItemNotifier extends CurrentMediaItemNotifier {
  @override
  Stream<MediaItem?> build() =>
      ref.watch(musicPlayerRuntimeProvider).mediaItemEvents();
}

/// A dismissed session stays available on Home without restoring the player.
/// With the scanned Library switched off, a session on one of its songs is
/// not offered.
final playbackResumeProvider = FutureProvider<PlaybackResumePreview?>((
  ref,
) async {
  if (!ref.watch(settingsProvider.select((s) => s.playerMode == 'internal'))) {
    return null;
  }
  final localLibraryEnabled = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  final hasCurrent = ref.watch(
    currentMediaItemProvider.select((state) => state.value != null),
  );
  if (hasCurrent || ref.watch(activeRemotePlaybackProvider) != null) {
    return null;
  }
  final runtime = ref.watch(musicPlayerRuntimeProvider);
  ref.onDispose(
    runtime.dependencies.sourceDeletionEvents.subscribe((_) async {
      ref.invalidateSelf();
    }),
  );
  final preview = await loadPlaybackResumePreview(runtime);
  // The music card offers songs only; stations, episodes and audiobook
  // files are continued from their own pages.
  if (preview != null && !preview.media.kind.isSong) return null;
  // As the app opens, a queue left open since then goes back into the player
  // first. Offered before that, this one would only flash by.
  if (preview != null &&
      await runtime.dependencies.sessionDatabase.hasPlaybackSession()) {
    await runtime.restoreSettled;
    if (runtime.handler?.mediaItem.value != null) return null;
  }
  return resumePreviewForLibrary(
    preview,
    localLibraryEnabled: localLibraryEnabled,
    libraryItem: (media) => _libraryItemForMedia(
      ref,
      id: media.id,
      source: media.source,
      title: media.title,
      artist: media.artist,
    ),
  );
});

/// Answers once Home can tell whether a dismissed session leads it. A queue
/// that goes back into the player leaves none, so its restore is not waited
/// for.
final playbackResumeKnownProvider = FutureProvider<bool>((ref) async {
  final runtime = ref.watch(musicPlayerRuntimeProvider);
  if (!await runtime.dependencies.sessionDatabase.hasPlaybackSession()) {
    await ref.watch(playbackResumeProvider.future);
  }
  return true;
});

/// [libraryItemForMedia] with the download History the app has loaded.
Future<UnifiedLibraryItem?> _libraryItemForMedia(
  Ref ref, {
  required String id,
  required String source,
  required String title,
  required String artist,
}) => libraryItemForMedia(
  id: id,
  source: source,
  title: title,
  artist: artist,
  historyByPath: ref.read(downloadHistoryProvider.notifier).getByFilePathAsync,
  library: ref.watch(musicPlayerRuntimeProvider).dependencies.libraryDatabase,
);

/// Use the Library's identity for favorites, including restored queues and
/// playback started from a file path rather than a Library row ID.
final playerCollectionTrackProvider = FutureProvider.autoDispose
    .family<Track, MediaItem>((ref, item) async {
      final covers = ref
          .watch(musicPlayerRuntimeProvider)
          .dependencies
          .coverStore;
      final match = await _libraryItemForMedia(
        ref,
        id: item.id,
        source: item.extras?['source']?.toString() ?? '',
        title: item.title,
        artist: item.artist ?? '',
      );
      return collectionTrackForMedia(item, match, covers: covers);
    });

final playbackStateProvider = StreamProvider<PlaybackState>((ref) {
  if (!ref.watch(playerUiEnabledProvider)) return Stream.value(PlaybackState());
  return ref.watch(activeRemotePlaybackProvider)?.playbackStates ??
      ref.watch(musicPlayerRuntimeProvider).playbackStateEvents();
});

/// Small derived providers keep position ticks from rebuilding widgets that
/// only care about transport state (and vice versa).
final playbackPositionProvider = Provider<Duration>((ref) {
  return ref.watch(
    playbackStateProvider.select(
      (state) => state.value?.position ?? Duration.zero,
    ),
  );
});

final playbackPlayingProvider = Provider<bool>((ref) {
  return ref.watch(
    playbackStateProvider.select((state) => state.value?.playing ?? false),
  );
});

final playbackLoadingProvider = Provider<bool>((ref) {
  return ref.watch(
    playbackStateProvider.select((state) {
      final processingState = state.value?.processingState;
      return processingState == AudioProcessingState.loading ||
          processingState == AudioProcessingState.buffering;
    }),
  );
});

// A playing stream waiting for data still accepts Pause. Its lyrics and
// progress clock keep using playbackLoadingProvider until audio resumes.
bool _playPauseBlocked(PlaybackState? state) =>
    state?.processingState == AudioProcessingState.loading ||
    (state?.processingState == AudioProcessingState.buffering &&
        state?.playing != true);

final playbackControlsLoadingProvider = Provider<bool>((ref) {
  return ref.watch(
    playbackStateProvider.select((state) => _playPauseBlocked(state.value)),
  );
});

typedef MediaPlaybackUi = ({bool isCurrent, bool isPlaying, bool isLoading});

const MediaPlaybackUi _notCurrent = (
  isCurrent: false,
  isPlaying: false,
  isLoading: false,
);

/// The transport state of a row once it is known to be current. Only the
/// current row follows play and loading.
MediaPlaybackUi _currentPlaybackUi(Ref ref) => (
  isCurrent: true,
  isPlaying: ref.watch(playbackPlayingProvider),
  isLoading: ref.watch(playbackLoadingProvider),
);

/// What a list row plays: its media [id] (a download or Library row id) and
/// the [path] of its file, either of which may be empty.
typedef PlaybackRowKey = ({String id, String path});

String _cleanMediaPath(String path) =>
    path.startsWith('EXISTS:') ? path.substring(7) : path;

String _mediaSource(MediaItem item) =>
    _cleanMediaPath(item.extras?['source']?.toString() ?? '');

/// Whether [item] plays the row [row].
///
/// Every queued item carries its file in `extras['source']`, but its id
/// depends on where the queue started: a download or Library row id, or the
/// path itself when a playlist or a single file started it. So when both
/// sides know a path only the paths are compared, and an id that another
/// source happens to share never marks the row. Rows without a path fall
/// back to the media id.
bool mediaItemPlaysRow(MediaItem? item, PlaybackRowKey row) {
  if (item == null) return false;
  final source = _mediaSource(item);
  final path = _cleanMediaPath(row.path);
  if (source.isNotEmpty && path.isNotEmpty) return source == path;
  return (row.id.isNotEmpty && item.id == row.id) ||
      (path.isNotEmpty && item.id == path);
}

/// Whether any row plays the current item, for a collection's Play button.
/// Like [mediaItemPlaysRow], a shared id cannot override two different files.
/// Index each immutable song list once, only when something is playing.
class PlaybackRowIndex<T> {
  PlaybackRowIndex(this._key);

  final PlaybackRowKey Function(T) _key;
  List<T>? _source;
  final _paths = <String>{};
  final _idsWithPath = <String>{};
  final _idsWithoutPath = <String>{};

  bool contains(List<T> tracks, MediaItem? item) {
    if (!identical(tracks, _source)) {
      _paths.clear();
      _idsWithPath.clear();
      _idsWithoutPath.clear();
      _source = null;
      if (item == null) return false;
      for (final track in tracks) {
        final row = _key(track);
        final path = _cleanMediaPath(row.path);
        if (path.isNotEmpty) _paths.add(path);
        if (row.id.isNotEmpty) {
          (path.isEmpty ? _idsWithoutPath : _idsWithPath).add(row.id);
        }
      }
      _source = tracks;
    }
    if (item == null) return false;
    if (_idsWithoutPath.contains(item.id)) return true;
    final source = _mediaSource(item);
    if (source.isNotEmpty) return _paths.contains(source);
    return _paths.contains(item.id) || _idsWithPath.contains(item.id);
  }
}

/// Transport state for one list row. Non-current Library cells only watch
/// whether the current item plays them; the active cell additionally follows
/// play/loading so a transport toggle does not rebuild the entire Library
/// grid. Release each cell's subscription when it scrolls out of the Library.
final mediaItemPlaybackUiProvider = Provider.autoDispose
    .family<MediaPlaybackUi, PlaybackRowKey>((ref, row) {
      final isCurrent = ref.watch(
        currentMediaItemProvider.select(
          (state) => mediaItemPlaysRow(state.value, row),
        ),
      );
      return isCurrent ? _currentPlaybackUi(ref) : _notCurrent;
    });

/// A catalog track row (an online album, a playlist, a Library folder) by
/// the values its downloaded file can be matched on: its catalog [id], its
/// normalized [isrc] and its title and artist [matchKey].
typedef CatalogTrackKey = ({String id, String isrc, String matchKey});

CatalogTrackKey catalogTrackKey(Track track) => (
  id: track.id.trim(),
  isrc: HistoryDatabase.normalizeIsrc(track.isrc),
  matchKey: HistoryDatabase.matchKeyFor(track.name, track.artistName),
);

/// The records behind the current media item, for marking catalog rows,
/// which carry no media id or file path of their own.
@immutable
class CurrentTrackIdentity {
  const CurrentTrackIdentity({
    this.recordIds = const {},
    this.catalogIds = const {},
    this.isrc = '',
    this.matchKey = '',
  });

  factory CurrentTrackIdentity.of({
    required String mediaId,
    UnifiedLibraryItem? record,
  }) {
    final history = record?.historyItem;
    final local = record?.localItem;
    return CurrentTrackIdentity(
      recordIds: {mediaId, ?history?.id, ?local?.id},
      catalogIds: {
        for (final id in HistoryDatabase.spotifyLookupCandidates(
          history?.spotifyId,
        ))
          HistoryRowMapper.normalizeSpotifyId(id),
      },
      isrc: HistoryDatabase.normalizeIsrc(history?.isrc ?? local?.isrc),
      matchKey: record == null
          ? ''
          : HistoryDatabase.matchKeyFor(record.trackName, record.artistName),
    );
  }

  /// Ids that name this one file: the media id and its download and Library
  /// rows. Library playlists store these for downloaded and local tracks.
  final Set<String> recordIds;

  /// The catalog ids the file was downloaded as, normalized.
  final Set<String> catalogIds;
  final String isrc;
  final String matchKey;

  /// Whether [row] is this track. A record id is exact. Otherwise two ISRCs
  /// decide, and without one on both sides the catalog id must match along
  /// with the title and artist: providers number their catalogs
  /// independently, so an id alone can name another song. A title and artist
  /// alone never match.
  bool matches(CatalogTrackKey row) {
    if (row.id.isNotEmpty && recordIds.contains(row.id)) return true;
    if (isrc.isNotEmpty && row.isrc.isNotEmpty) return isrc == row.isrc;
    return row.id.isNotEmpty &&
        catalogIds.contains(HistoryRowMapper.normalizeSpotifyId(row.id)) &&
        matchKey.isNotEmpty &&
        matchKey == row.matchKey;
  }

  @override
  bool operator ==(Object other) =>
      other is CurrentTrackIdentity &&
      setEquals(other.recordIds, recordIds) &&
      setEquals(other.catalogIds, catalogIds) &&
      other.isrc == isrc &&
      other.matchKey == matchKey;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(recordIds),
    Object.hashAllUnordered(catalogIds),
    isrc,
    matchKey,
  );
}

/// The identity of the current media item, resolved once per track change.
final currentTrackIdentityProvider =
    FutureProvider.autoDispose<CurrentTrackIdentity?>((ref) async {
      final current = ref.watch(
        currentMediaItemProvider.select((state) {
          final item = state.value;
          if (item == null) return null;
          return (
            id: item.id,
            source: item.extras?['source']?.toString() ?? '',
            title: item.title,
            artist: item.artist ?? '',
          );
        }),
      );
      if (current == null) return null;
      final record = await _libraryItemForMedia(
        ref,
        id: current.id,
        source: current.source,
        title: current.title,
        artist: current.artist,
      );
      return CurrentTrackIdentity.of(mediaId: current.id, record: record);
    });

/// Transport state for one catalog track row. Rows stay unmarked while the
/// current item's identity resolves, so a track change never marks the row
/// of the previous track.
final catalogTrackPlaybackUiProvider = Provider.autoDispose
    .family<MediaPlaybackUi, CatalogTrackKey>((ref, row) {
      final isCurrent = ref.watch(
        currentTrackIdentityProvider.select(
          (state) => !state.isLoading && (state.value?.matches(row) ?? false),
        ),
      );
      return isCurrent ? _currentPlaybackUi(ref) : _notCurrent;
    });

final playQueueProvider = StreamProvider<List<MediaItem>>((ref) {
  if (!ref.watch(playerUiEnabledProvider)) return Stream.value(const []);
  return ref.watch(activeRemotePlaybackProvider)?.queues ??
      ref.watch(musicPlayerRuntimeProvider).queueEvents();
});

/// Prefers the reported queue index while it still names the current item.
final currentQueueIndexProvider = Provider<int>((ref) {
  final queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
  final id = ref.watch(currentMediaItemProvider.select((s) => s.value?.id));
  final index = ref.watch(
    playbackStateProvider.select((state) => state.value?.queueIndex),
  );
  return index != null &&
          index >= 0 &&
          index < queue.length &&
          queue[index].id == id
      ? index
      : queue.indexWhere((item) => item.id == id);
});

/// The song after the current one in the queue.
final nextQueueItemProvider = Provider<MediaItem?>((ref) {
  final queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
  final index = ref.watch(currentQueueIndexProvider);
  if (index < 0 || index + 1 >= queue.length) return null;
  return queue[index + 1];
});

/// The cover of the song after the current one in the queue.
final nextQueueArtUriProvider = Provider<String?>(
  (ref) => ref.watch(nextQueueItemProvider)?.artUri?.toString(),
);

/// Counts each time songs are put in the queue by hand (Play next, Add to
/// queue), not by Autoplay, so the mini player can show it took them.
final queueAddedByHand = ValueNotifier<int>(0);

/// Drives the player the screens show: the local one, or [remote] while
/// another device plays in its place.
class MusicPlayerController {
  MusicPlayerController({
    MusicPlayerRuntime? runtime,
    RemotePlayback? Function()? remote,
    RemotePlayback? Function()? picks,
  }) : _runtime = runtime ?? musicPlayerRuntime,
       _remote = remote,
       _picks = picks ?? remote;

  final MusicPlayerRuntime _runtime;
  final RemotePlayback? Function()? _remote;
  final RemotePlayback? Function()? _picks;

  /// The device playing in this one's place at the moment, or null. Read on
  /// each call, so a button built before a switch drives the new device.
  RemotePlayback? get remote => _remote?.call();

  /// Where songs picked here go: [remote], or a device chosen to take them
  /// that does not play in this one's place yet.
  RemotePlayback? get pickTarget => _picks?.call();

  MusicPlayerHandler? get _handler => _runtime.handler;

  DateTime? get sleepTimerEndsAt => _handler?.sleepTimerEndsAt;

  bool get sleepAtEndOfSong => _handler?.sleepAtEndOfSong ?? false;

  /// What the sleep timer waits for; off without a player.
  SleepTimerMode get sleepTimerMode =>
      _handler?.sleepTimerMode.value ?? SleepTimerMode.off;

  /// Whether "end of song" means anything for the current item: false for
  /// a station.
  bool get canSleepAtItemEnd => _handler?.canSleepAtItemEnd ?? true;

  Future<MusicPlayerHandler?> ensureInitialized() async {
    try {
      return await _runtime.initialize();
    } catch (_) {
      return null;
    }
  }

  /// Plays [items] from [initialIndex]. Without [initialPosition] an episode
  /// or audiobook file resumes from its stored progress; a given position,
  /// zero included, is where it starts.
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async {
    // A remote device sends on songs only and plays a station, episode or
    // audiobook file picked first on this device.
    if (pickTarget case final remote?) {
      await remote.playAll(items, initialIndex: initialIndex);
      // The remote cannot take a start; seek wherever the item now plays.
      if (initialPosition != null) await remote.seek(initialPosition);
      return;
    }
    final handler = await ensureInitialized();
    await handler?.setQueueAndPlay(
      items,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  /// Plays [items], a mix of [kind], like [playAll]. While that queue plays
  /// here, how each of its songs goes counts for the mix.
  Future<void> playMix(
    LibraryMixKind kind,
    List<PlayableMedia> items, {
    int initialIndex = 0,
  }) async {
    if (pickTarget case final remote?) {
      return remote.playAll(items, initialIndex: initialIndex);
    }
    final handler = await ensureInitialized();
    if (handler == null || items.isEmpty) return;
    final since = DateTime.now();
    // The queue is replaced before the first await, so its count is known.
    final playing = handler.setQueueAndPlay(items, initialIndex: initialIndex);
    _runtime.suggestionOutcomes.followMix(
      kind,
      [for (final item in items) item.source],
      queue: handler.queueGeneration,
      since: since,
    );
    await playing;
  }

  Future<void> playSingle(PlayableMedia item) => playAll([item]);

  Future<({LocalLibraryItem item, List<LocalLibraryItem> tracks})?>
  localAlbumFor(String mediaId) async {
    final database = _runtime.dependencies.libraryDatabase;
    final row = await database.getById(mediaId);
    if (row == null) return null;
    final item = LocalLibraryItem.fromJson(row);
    final rows = await database.getQueueLocalAlbumTracksByKey(item.albumKey);
    final tracks = rows.map(LocalLibraryItem.fromJson).toList(growable: false);
    return tracks.isEmpty ? null : (item: item, tracks: tracks);
  }

  /// Plays every Library song, downloads and enabled scanned sources alike,
  /// from a random one with shuffle on. The queue keeps the Library order
  /// underneath, so turning shuffle off returns to that order. With [artist],
  /// plays only the songs that credit that artist. Returns false when there
  /// is nothing to play.
  Future<bool> shuffleLibrary({String? artist}) async {
    var media = await _runtime.browser.librarySongs();
    if (artist != null) {
      final name = artist.trim().toLowerCase();
      media = [
        for (final song in media)
          if (splitArtistNames(
            song.artist,
          ).any((credited) => credited.toLowerCase() == name))
            song,
      ];
    }
    if (media.isEmpty) return false;
    if (pickTarget case final remote?) {
      await remote.setShuffle(true);
      await remote.playAll(media, initialIndex: Random().nextInt(media.length));
      return true;
    }
    final handler = await _runtime.initialize();
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.setQueueAndPlay(
      media,
      initialIndex: Random().nextInt(media.length),
    );
    return true;
  }

  Future<void> seek(Duration position) async =>
      remote?.seek(position) ?? _handler?.seek(position);

  /// Takes this device's loaded item, when it is one of [ids], to its end or
  /// back to its start, so the position it saves next keeps a mark made by
  /// hand. With [pause] a queue that plays stops there instead of moving on.
  Future<void> followMark(
    Set<String> ids, {
    required bool finished,
    bool pause = false,
  }) async {
    final handler = _handler;
    final item = handler?.mediaItem.value;
    if (handler == null || item == null || !ids.contains(item.id)) return;
    if (!finished) return handler.seek(Duration.zero);
    final duration = item.duration;
    if (duration == null || duration <= Duration.zero) return;
    if (pause && handler.playbackState.value.playing) {
      await handler.pause();
      // The queue may have moved on while the engine paused.
      if (handler.mediaItem.value?.id != item.id) return;
    }
    await handler.seek(duration);
  }

  Future<void> next() async => remote?.next() ?? _handler?.skipToNext();
  Future<void> previous() async =>
      remote?.previous() ?? _handler?.skipToPrevious();

  /// Stop local playback without losing the queue saved for Resume.
  Future<void> stopForResume() async {
    if (remote == null) await _handler?.stop(keepResume: true);
  }

  /// Pauses this device's own player, also while its song still loads. A
  /// song on another device plays on.
  Future<void> pauseHere() async {
    if (remote != null) return;
    final handler = _handler;
    if (handler == null || !handler.playbackState.value.playing) return;
    await handler.pause();
  }

  /// Hides a paused player, retaining its queue and position for Home's Resume.
  Future<void> dismiss() async {
    if (remote != null) return;
    final handler = _handler;
    if (handler == null) return;
    final state = handler.playbackState.value;
    if (state.playing ||
        state.processingState == AudioProcessingState.loading ||
        state.processingState == AudioProcessingState.buffering) {
      return;
    }
    await handler.stop(keepResume: true);
  }

  /// Ends playback and empties the queue, as when the songs run out. A
  /// remote device keeps playing.
  Future<void> endPlayback() async {
    if (remote != null) return;
    await _handler?.stop(keepResume: false);
  }

  Future<bool>? _resumeFuture;

  Future<bool> resumeSavedSession() {
    final pending = _resumeFuture;
    if (pending != null) return pending;
    return _resumeFuture = _resumeSavedSession().whenComplete(() {
      _resumeFuture = null;
    });
  }

  Future<bool> _resumeSavedSession() async {
    if (remote != null || _runtime.settings.playerMode != 'internal') {
      return false;
    }
    final handler = await ensureInitialized();
    if (handler == null) return false;
    final generation = handler.playbackRequestGeneration;
    if (handler.mediaItem.value == null) {
      final restored = await restorePlaybackSession(
        _runtime,
        fromResume: true,
        expectedPlaybackGeneration: generation,
      );
      if (!restored ||
          handler.isDisposed ||
          handler.playbackRequestGeneration != generation) {
        return false;
      }
    }
    await handler.play();
    return true;
  }

  void setSleepTimer(Duration duration) => _handler?.setSleepTimer(duration);

  void setSleepTimerEndOfSong() => _handler?.setSleepTimerEndOfSong();

  void setSleepTimerEndOfChapter() => _handler?.setSleepTimerEndOfChapter();

  /// Skips forward or back by the spoken-item skip settings; a song keeps
  /// the system interval and a station does nothing. Local player only.
  Future<void> skipForward() async {
    if (remote == null) await _handler?.fastForward();
  }

  Future<void> skipBack() async {
    if (remote == null) await _handler?.rewind();
  }

  Future<void> skipToChapter(int index) async {
    if (remote == null) await _handler?.skipToChapter(index);
  }

  /// Plays the current show or book at [speed] and keeps it for that show
  /// or book; null returns it to the app's speed.
  Future<void> setCollectionSpeed(double? speed) async =>
      _handler?.setCollectionSpeed(speed);

  /// Plays the current song at [tempo] and keeps it for that song; null
  /// returns it to the app's speed and pitch.
  Future<void> setSongTempo(SongTempo? tempo) async {
    if (remote == null) await _handler?.setSongTempo(tempo);
  }

  /// Plays the current song at [db] more or less and keeps it for that song,
  /// or its whole show or book; null returns it to the app's gain.
  Future<void> setOwnGain(double? db) async {
    if (remote == null) await _handler?.setOwnGain(db);
  }

  /// Plays at [db] while its slider is held, saving nothing; null ends it.
  void previewGain(double? db) {
    if (remote == null) _handler?.previewGain(db);
  }

  void cancelSleepTimer() => _handler?.cancelSleepTimer();

  /// Moves the end of a timed sleep timer by [more].
  void extendSleepTimer(Duration more) => _handler?.extendSleepTimer(more);

  Future<void> togglePlayPause(bool isPlaying) async {
    if (remote case final remote?) {
      return isPlaying ? remote.pause() : remote.play();
    }
    final handler = _handler;
    if (handler == null) return;
    if (_playPauseBlocked(handler.playbackState.value)) return;
    if (isPlaying) {
      await handler.pause();
    } else {
      await handler.play();
    }
  }

  Future<void> setShuffle(bool enabled) async {
    if (remote case final remote?) return remote.setShuffle(enabled);
    // A Shuffle button can be the first thing that starts the player. A
    // player that has not started has no shuffle to turn off.
    final handler = enabled ? await ensureInitialized() : _handler;
    await handler?.setShuffleMode(
      enabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
  }

  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async =>
      remote?.setRepeatMode(mode) ?? _handler?.setRepeatMode(mode);

  Future<void> playNext(PlayableMedia item) async {
    if (pickTarget case final remote?) {
      await remote.enqueue([item], playNext: true);
    } else {
      await (await ensureInitialized())?.enqueue(item, playNext: true);
    }
    queueAddedByHand.value++;
  }

  Future<void> addToQueue(PlayableMedia item) async {
    if (pickTarget case final remote?) {
      await remote.enqueue([item]);
    } else {
      await (await ensureInitialized())?.enqueue(item);
    }
    queueAddedByHand.value++;
  }

  Future<void> enqueueLibraryItems(
    List<UnifiedLibraryItem> items, {
    bool playNext = false,
  }) async {
    final media = [
      for (final item in items)
        if (item.localItem != null)
          playableFromLocal(item.localItem!)
        else if (item.historyItem != null)
          playableFromHistory(item.historyItem!),
    ];
    await enqueueMedia(media, playNext: playNext);
  }

  Future<void> enqueueMedia(
    List<PlayableMedia> media, {
    bool playNext = false,
  }) async {
    if (media.isEmpty) return;
    if (pickTarget case final remote?) {
      await remote.enqueue(media, playNext: playNext);
    } else {
      await (await ensureInitialized())?.enqueueAll(media, playNext: playNext);
    }
    queueAddedByHand.value++;
  }

  Future<void> playNextHistory(DownloadHistoryItem item) async =>
      playNext(playableFromHistory(item));

  Future<void> addToQueueHistory(DownloadHistoryItem item) async =>
      addToQueue(playableFromHistory(item));

  Future<void> playNextLocal(LocalLibraryItem item) async =>
      playNext(playableFromLocal(item));

  Future<void> addToQueueLocal(LocalLibraryItem item) async =>
      addToQueue(playableFromLocal(item));

  Future<void> jumpTo(int index) async =>
      remote?.jumpTo(index) ?? _handler?.skipToQueueItem(index);

  /// Queues a copy of [item], an entry of the local queue other than the
  /// current one, right after the current song. False when nothing was
  /// queued: the entry left the queue, or another device plays.
  Future<bool> playQueuedItemNext(MediaItem item) async {
    if (remote != null) return false;
    return await _handler?.playQueuedItemNext(item) ?? false;
  }

  /// With [chosen], a song Autoplay added counts as the listener's own from
  /// then on.
  void moveQueueItem(int oldIndex, int newIndex, {bool chosen = false}) {
    if (remote case final remote?) {
      unawaited(remote.moveQueueItem(oldIndex, newIndex));
    } else {
      _handler?.moveQueueItem(oldIndex, newIndex, chosen: chosen);
    }
  }

  void removeQueuedItem(MediaItem item) {
    if (remote case final remote?) {
      unawaited(remote.removeQueueItem(item));
    } else {
      _handler?.removeQueuedItem(item);
    }
  }

  /// [removeQueuedItem], with a way to put [item] back; null while another
  /// device plays.
  void Function()? takeQueuedItem(MediaItem item) {
    final undo = remote == null ? _handler?.undoRemovalOf([item]) : null;
    removeQueuedItem(item);
    return undo;
  }

  /// Removes [items], such as every song after the current one, at once.
  void removeQueuedItems(List<MediaItem> items) {
    if (remote case final RemoteQueueEditing remote) {
      unawaited(remote.removeQueueItems(items));
    } else if (remote case final remote?) {
      // One at a time and last first: each removal shifts the rows after it.
      unawaited(() async {
        for (final item in items.reversed) {
          await remote.removeQueueItem(item);
        }
      }());
    } else {
      _handler?.removeQueuedItems(items);
    }
  }

  /// Removes every song after the current one. [shown] are those the queue
  /// lists, all of them for this device's own player; another device that
  /// lists part of its queue clears the rest too when it can. The result
  /// puts the songs back; null while another device plays.
  void Function()? clearUpcoming(List<MediaItem> shown) {
    if (remote case final RemoteQueueEditing remote) {
      unawaited(remote.clearUpcoming());
      return null;
    }
    final undo = remote == null ? _handler?.undoRemovalOf(shown) : null;
    removeQueuedItems(shown);
    return undo;
  }

  /// Goes back to the queue that something else played over; the queue
  /// playing now takes its place. False when its songs are gone.
  Future<bool> previousQueue() async =>
      remote == null && await playPreviousQueue(_runtime);
}

/// Whether [MusicPlayerController.previousQueue] has a queue to go back to:
/// only for this device's own player.
final previousQueueAvailableProvider = StreamProvider<bool>((ref) {
  if (ref.watch(activeRemotePlaybackProvider) != null) {
    return Stream.value(false);
  }
  return ref.watch(musicPlayerRuntimeProvider).previousQueueEvents();
});

/// Whether the queue shown takes reorders and removals: this device's own
/// always, another device's while it says so.
final queueEditableProvider = StreamProvider<bool>((ref) {
  final remote = ref.watch(activeRemotePlaybackProvider);
  return remote is RemoteQueueEditing
      ? (remote as RemoteQueueEditing).queueEditable
      : Stream.value(true);
});

/// The controller the player screens use: it follows the active remote
/// device. Features that drive this device's own player build a
/// [MusicPlayerController] without one.
final musicPlayerControllerProvider = Provider<MusicPlayerController>(
  (ref) => MusicPlayerController(
    runtime: ref.watch(musicPlayerRuntimeProvider),
    remote: () => ref.read(activeRemotePlaybackProvider),
    picks: () => ref.read(pickRemotePlaybackProvider),
  ),
);
