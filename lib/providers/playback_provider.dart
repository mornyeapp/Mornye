import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/download_file_recovery.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/track_file_resolver.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('PlaybackProvider');

class PlaybackState {
  const PlaybackState();
}

class PlaybackController extends Notifier<PlaybackState> {
  PlaybackController({
    LibraryDatabase? library,
    HistoryDatabase? history,
    Future<void> Function(String)? openExternal,
  }) : _library = library ?? LibraryDatabase.instance,
       _history = history ?? HistoryDatabase.instance,
       _openExternal = openExternal ?? openFile;

  final LibraryDatabase _library;
  final HistoryDatabase _history;
  final Future<void> Function(String) _openExternal;
  Completer<void>? _queueRequest;

  void _cancelQueueRequest() {
    _queueRequest?.complete();
    _queueRequest = null;
  }

  @override
  PlaybackState build() {
    ref.onDispose(_cancelQueueRequest);
    return const PlaybackState();
  }

  Future<bool> _useInternalPlayer() async {
    final mode = ref.read(settingsProvider).playerMode;
    if (mode != 'internal') {
      return false;
    }
    return await ref.read(musicPlayerControllerProvider).ensureInitialized() !=
        null;
  }

  Future<void> playLocalPath({
    required String path,
    required String title,
    required String artist,
    String album = '',
    String? genre,
    String coverUrl = '',
    Duration? duration,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    String? format,
    bool? explicit,
  }) async {
    _cancelQueueRequest();
    if (await _useInternalPlayer()) {
      _log.d('Playing "$title" in the internal player: $path');
      await ref
          .read(musicPlayerControllerProvider)
          .playSingle(
            PlayableMedia(
              id: path,
              source: path,
              title: title,
              artist: artist,
              album: album,
              genre: genre,
              artUri: normalizeArtUri(coverUrl),
              duration: duration,
              bitDepth: bitDepth,
              sampleRate: sampleRate,
              bitrate: bitrate,
              format: format,
              explicit: explicit ?? false,
            ),
          );
      return;
    }

    _log.d('Opening external player for "$title" by $artist: $path');
    await _openPath(path);
  }

  /// Plays a local-library album/list starting at [startItem], queuing the rest
  /// so playback continues to the next track automatically. Honors player mode.
  Future<void> playLocalLibraryQueue(
    List<LocalLibraryItem> items, {
    required LocalLibraryItem startItem,
  }) => _playQueue(
    items,
    (i) => i.id == startItem.id,
    (i) => i.filePath,
    playableFromLocal,
  );

  /// Plays a downloaded-history album/list starting at [startItem], queuing the
  /// rest. Honors player mode.
  Future<void> playHistoryQueue(
    List<DownloadHistoryItem> items, {
    required DownloadHistoryItem startItem,
  }) => _playQueue(
    items,
    (i) => i.id == startItem.id,
    (i) => i.filePath,
    playableFromHistory,
  );

  Future<void> _playQueue<T>(
    List<T> items,
    bool Function(T item) isStart,
    String Function(T item) path,
    PlayableMedia Function(T item) toMedia,
  ) async {
    // Only the built-in player plays CUE tracks.
    final internal = await _useInternalPlayer();
    final playable = items
        .where(
          (i) =>
              path(i).trim().isNotEmpty &&
              (internal || !isCueVirtualPath(path(i))),
        )
        .toList();
    if (playable.isEmpty) return;
    var startIndex = playable.indexWhere(isStart);
    if (startIndex < 0) startIndex = 0;
    await playMediaQueue(
      playable.map(toMedia),
      startIndex: startIndex,
      externalPath: path(playable[startIndex]),
    );
  }

  /// The selected song is already known. Its neighbours can be read after
  /// playback starts, even if the listener has since left the search screen.
  Future<void> playLibrarySong(
    UnifiedLibraryItem item, {
    required LibrarySongListRequest? list,
    List<UnifiedLibraryItem> fallback = const [],
  }) {
    final song = playableFromLibrary(item);
    if (song.source.trim().isEmpty) return Future.value();
    if (list == null || ref.read(settingsProvider).playerMode != 'internal') {
      return playMediaQueue([song], startIndex: 0, externalPath: song.source);
    }
    return playWithQueue(song, (cancelled) async {
      if (!ref.mounted) return null;
      var active = true;
      unawaited(cancelled.then((_) => active = false));
      final placed = await placeInLibrarySongList(
        ref,
        item,
        list,
        cancelled: cancelled,
      ).catchError((Object _) => null);
      if (!active || !ref.mounted) return null;
      final selectedId = placed?.item.id ?? item.id;
      final items = <PlayableMedia>[];
      var index = -1;
      final songs = placed?.songs;
      final length = songs?.length ?? fallback.length;
      for (var i = 0; i < length; i++) {
        // A failed read leaves the display rows to convert on this isolate.
        if (songs == null && i > 0 && i % 512 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (!active || !ref.mounted) return null;
        }
        final entry = songs?[i] ?? libraryPlaybackSong(fallback[i]);
        if (index < 0 && entry.id == selectedId) {
          index = items.length;
          items.add(song);
        } else if (entry.media.source.trim().isNotEmpty) {
          items.add(entry.media);
        }
      }
      return index < 0 ? null : (items: items, index: index);
    });
  }

  /// A remote player receives its queue in one command. Here the selected
  /// song can start on its own while the ordered list is still loading.
  Future<void> playWithQueue(
    PlayableMedia song,
    PlaybackQueueLoader load,
  ) async {
    _cancelQueueRequest();
    final request = _queueRequest = Completer<void>();
    try {
      final player = ref.read(musicPlayerControllerProvider);
      final handler = await player.ensureInitialized();
      if (!ref.mounted || request.isCompleted) return;
      if (handler == null) return await _openPath(song.source);
      if (player.pickTarget case final remote?) {
        final queue = await load(request.future);
        if (!ref.mounted ||
            request.isCompleted ||
            player.pickTarget != remote) {
          return;
        }
        return await remote.playAll(
          queue?.items ?? [song],
          initialIndex: queue?.index ?? 0,
        );
      }
      await handler.playWithQueue(song, load);
    } finally {
      if (identical(_queueRequest, request)) _queueRequest = null;
    }
  }

  /// Plays a prebuilt media queue starting at [startIndex]. Honors player mode
  /// ([externalPath] is opened externally when the built-in player is off).
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async {
    _cancelQueueRequest();
    if (await _useInternalPlayer()) {
      final items = queue.toList(growable: false);
      if (items.isEmpty) return;
      final i = startIndex.clamp(0, items.length - 1);
      await ref
          .read(musicPlayerControllerProvider)
          .playAll(items, initialIndex: i);
    } else {
      await _openPath(externalPath);
    }
  }

  Future<void> _openPath(String path) async {
    // Another app would play the sheet's whole audio file.
    if (isCueVirtualPath(path)) {
      throw Exception(cueVirtualTrackRequiresSplitMessage);
    }
    final recovered = Platform.isAndroid
        ? await DownloadFileRecovery.instance.recover(
            path,
            settings: ref.read(settingsProvider),
          )
        : null;
    await _openExternal(recovered ?? path);
  }

  /// [startPath] is a file already found for the start track; it plays even
  /// if the batch lookup misses that track.
  Future<void> playTrackList(
    List<Track> tracks, {
    int startIndex = 0,
    String? startPath,
  }) async {
    if (tracks.isEmpty) return;
    _cancelQueueRequest();

    final safeStart = startIndex.clamp(0, tracks.length - 1);
    if (ref.read(settingsProvider).playerMode != 'internal') {
      var skippedCueVirtualTrack = false;
      // External playback opens one file. Resolve only candidates actually
      // visited, preserving the original forward/wrap fallback order.
      for (var offset = 0; offset < tracks.length; offset++) {
        final index = (safeStart + offset) % tracks.length;
        final path =
            (await resolveTrackFilePaths([tracks[index]])).single ??
            (offset == 0 ? startPath : null);
        if (path == null) continue;
        if (isCueVirtualPath(path)) {
          skippedCueVirtualTrack = true;
          continue;
        }
        await _openExternal(path);
        return;
      }
      throw Exception(
        skippedCueVirtualTrack
            ? cueVirtualTrackRequiresSplitMessage
            : 'No local audio file is available to open. Download the track first.',
      );
    }
    final resolvedPaths = [...await resolveTrackFilePaths(tracks)];
    if (startPath != null) resolvedPaths[safeStart] ??= startPath;

    if (await _useInternalPlayer()) {
      final queue = <PlayableMedia>[];
      int? initialIndex;
      for (var index = 0; index < tracks.length; index++) {
        final track = tracks[index];
        final resolvedPath = resolvedPaths[index];
        if (resolvedPath == null) continue;
        // Keep the playlist's original order so Previous can reach earlier
        // tracks and reaching its end still respects the player's repeat mode.
        if (index >= safeStart) initialIndex ??= queue.length;
        queue.add(playableFromTrack(track, resolvedPath));
      }

      if (queue.isNotEmpty) {
        _log.d('Playing ${queue.length} tracks in the internal player');
        await ref
            .read(musicPlayerControllerProvider)
            .playAll(queue, initialIndex: initialIndex ?? 0);
        return;
      }
      throw Exception(
        'No local audio file is available to play. Download the track first.',
      );
    }

    var skippedCueVirtualTrack = false;
    for (var offset = 0; offset < tracks.length; offset++) {
      final index = (safeStart + offset) % tracks.length;
      final track = tracks[index];
      final resolvedPath = resolvedPaths[index];
      if (resolvedPath == null) {
        continue;
      }
      if (isCueVirtualPath(resolvedPath)) {
        skippedCueVirtualTrack = true;
        continue;
      }

      _log.d(
        'Opening first available external track for list playback: '
        '"${track.name}" by ${track.artistName} -> $resolvedPath',
      );
      await _openExternal(resolvedPath);
      return;
    }

    if (skippedCueVirtualTrack) {
      throw Exception(cueVirtualTrackRequiresSplitMessage);
    }

    throw Exception(
      'No local audio file is available to open. Download the track first.',
    );
  }

  /// Public wrapper so non-playback features (e.g. M3U export) reuse the
  /// same library+history file resolution.
  Future<List<String?>> resolveTrackFilePaths(List<Track> tracks) =>
      _resolveTrackPaths(tracks);

  Future<List<String?>> _resolveTrackPaths(List<Track> tracks) async {
    if (tracks.isEmpty) return const [];
    final recovery = DownloadFileRecovery(history: _history);
    final (:paths, :missingHistoryIds) = await resolveTrackFiles(
      tracks,
      library: _library,
      history: _history,
      includeLocal: ref.read(settingsProvider).localLibraryEnabled,
      recoverDownload: (source, id) => recovery.recover(
        source,
        historyId: id,
        settings: ref.read(settingsProvider),
        knownMissing: true,
      ),
    );
    final historyNotifier = ref.read(downloadHistoryProvider.notifier);
    await historyNotifier.removeManyFromHistory(missingHistoryIds);
    return paths;
  }
}

final playbackProvider = NotifierProvider<PlaybackController, PlaybackState>(
  PlaybackController.new,
);
