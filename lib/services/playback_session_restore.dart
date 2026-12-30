import 'dart:io';

import 'package:audio_service/audio_service.dart' show AudioServiceRepeatMode;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/file_access.dart' as files;
import 'package:mornye/utils/ios_container_paths.dart';
import 'package:mornye/utils/playback_artwork.dart';

final _log = AppLogger('MusicPlayer');

typedef PlaybackResumePreview = ({PlayableMedia media, Duration position});

Future<PlaybackResumePreview?> loadPlaybackResumePreview(
  MusicPlayerRuntime runtime,
) async {
  try {
    final preview = await runtime.dependencies.sessionDatabase
        .getPlaybackResumePreview();
    if (preview == null || preview['media'] is! Map) return null;
    final documents = runtime.dependencies.isIOS
        ? (await getApplicationDocumentsDirectory()).path
        : null;
    var saved = PlayableMedia.fromJson(
      Map<String, dynamic>.from(preview['media'] as Map),
      iosDocumentsPath: documents,
    );
    if (saved == null) return null;
    if (!saved.isNetwork && !await files.fileExists(saved.source)) {
      final replacement = documents != null
          ? await relocatedIosFile(saved.source, documents)
          : runtime.dependencies.isAndroid
          ? await runtime.dependencies.recoverMovedDownload(
              saved.source,
              saved.id,
              runtime.settings,
            )
          : null;
      if (replacement == null) return null;
      saved = PlayableMedia.fromJson({
        ...saved.toJson(),
        'source': replacement,
      })!;
    }
    // As on restore, a loopback URL or a temporary cover file of earlier
    // versions does not show.
    final artwork = durableCoverReference(saved.artUri);
    final media = artwork == saved.artUri
        ? saved
        : PlayableMedia.fromJson({...saved.toJson(), 'artUri': artwork})!;
    // Its item then shows a stored network cover from the start.
    if (media.coverReference != null || CoverStore.fetches(media.source)) {
      await runtime.dependencies.coverStore.warmUp();
    }
    return (
      media: media,
      position: Duration(
        milliseconds: (preview['positionMs'] as num?)?.toInt() ?? 0,
      ),
    );
  } catch (error) {
    _log.w('Failed to load playback resume preview: $error');
    return null;
  }
}

/// [preview], or null when its song belongs to the scanned Library while
/// that Library is switched off: Home then offers nothing from it, such as
/// a song on a NAS. [libraryItem] finds the song's Library record; a
/// download and a song the Library does not know stay.
Future<PlaybackResumePreview?> resumePreviewForLibrary(
  PlaybackResumePreview? preview, {
  required bool localLibraryEnabled,
  required Future<UnifiedLibraryItem?> Function(PlayableMedia media)
  libraryItem,
}) async {
  if (preview == null || localLibraryEnabled) return preview;
  final item = await libraryItem(preview.media);
  return item?.source == LibraryItemSource.local ? null : preview;
}

/// Resolve a saved queue in bounded groups, retaining its original order even
/// when later file checks finish first. File existence is shared across tracks
/// with the same artwork for this restore only, with a bounded LRU cache.
Future<
  ({
    List<PlayableMedia> items,
    List<int> keptOriginalIndices,
    bool artworkRelocated,
    bool sourceRelocated,
  })
>
prepareRestoredPlaybackMedia(
  List<Object?> rawMedia, {
  String? iosDocumentsPath,
  required Future<String?> Function(PlayableMedia) loadLibraryCoverPath,
  Future<bool> Function(String)? fileExists,
  Future<String?> Function(PlayableMedia)? recoverSource,
}) async {
  const batchSize = 8;
  final checks = <String, Future<bool>>{};
  Future<bool> exists(String path) {
    final pending =
        checks.remove(path) ?? (fileExists?.call(path) ?? File(path).exists());
    checks[path] = pending;
    if (checks.length > 256) checks.remove(checks.keys.first);
    return pending;
  }

  Future<(PlayableMedia, int, bool, bool)?> resolve(int index) async {
    final entry = rawMedia[index];
    if (entry is! Map) return null;
    var media = PlayableMedia.fromJson(
      Map<String, dynamic>.from(entry),
      iosDocumentsPath: iosDocumentsPath,
    );
    if (media == null) return null;
    var sourceRelocated = false;
    if (!media.isContentUri &&
        !media.isNetwork &&
        !await exists(media.source)) {
      String? replacement;
      try {
        replacement = await recoverSource?.call(media);
      } catch (error) {
        // Keep an inconclusive entry for retry instead of failing the whole
        // restore or silently removing a song on an unavailable volume.
        _log.w(
          'Keeping a saved download while its folder is unavailable: $error',
        );
        return (media, index, false, false);
      }
      if (replacement == null) return null;
      media = PlayableMedia.fromJson({
        ...media.toJson(),
        'source': replacement,
      })!;
      sourceRelocated = true;
    }
    // Sessions of earlier versions can hold a loopback URL or a temporary
    // cover file, which the next save then leaves out.
    final recoveredMedia = media;
    final artwork = durableCoverReference(
      await resolveRestoredArtworkUri(
        media.artUri,
        fileExists: exists,
        loadLibraryCoverPath: () => loadLibraryCoverPath(recoveredMedia),
      ),
    );
    return (
      artwork == media.artUri
          ? media
          : PlayableMedia.fromJson({...media.toJson(), 'artUri': artwork})!,
      index,
      artwork != entry['artUri'],
      sourceRelocated,
    );
  }

  final items = <PlayableMedia>[];
  final keptOriginalIndices = <int>[];
  var artworkRelocated = false;
  var sourceRelocated = false;
  for (var start = 0; start < rawMedia.length; start += batchSize) {
    final end = (start + batchSize).clamp(0, rawMedia.length);
    final batch = await Future.wait([
      for (var index = start; index < end; index++) resolve(index),
    ]);
    for (final result in batch) {
      if (result == null) continue;
      items.add(result.$1);
      keptOriginalIndices.add(result.$2);
      artworkRelocated |= result.$3;
      sourceRelocated |= result.$4;
    }
    // Cached covers and remote tracks can otherwise complete entirely through
    // microtasks and starve rendering while a very large queue is restored.
    if (end % 64 == 0) await Future<void>.delayed(Duration.zero);
  }
  return (
    items: items,
    keptOriginalIndices: keptOriginalIndices,
    artworkRelocated: artworkRelocated,
    sourceRelocated: sourceRelocated,
  );
}

/// The songs of a stored [session] that can still play, with the index and
/// position they start at; null when none is left.
Future<
  ({
    List<PlayableMedia> items,
    int index,
    Duration position,
    List<int> originalOrder,
    bool changed,
  })?
>
_prepareStoredQueue(
  MusicPlayerRuntime runtime,
  Map<String, dynamic> session,
) async {
  final rawMedia = session['media'];
  if (rawMedia is! List) return null;
  final iosDocumentsPath = runtime.dependencies.isIOS
      ? (await getApplicationDocumentsDirectory()).path
      : null;
  final prepared = await prepareRestoredPlaybackMedia(
    rawMedia,
    iosDocumentsPath: iosDocumentsPath,
    recoverSource: runtime.dependencies.isAndroid
        ? (media) => runtime.dependencies.recoverMovedDownload(
            media.source,
            media.id,
            runtime.settings,
          )
        : iosDocumentsPath != null
        ? (media) => relocatedIosFile(media.source, iosDocumentsPath)
        : null,
    loadLibraryCoverPath: (media) async {
      final database = runtime.dependencies.libraryDatabase;
      final row = await database.getById(media.id);
      if (row != null) return row['coverPath'] as String?;
      final matches = await database.findByTrackAndArtist(
        media.title,
        media.artist,
      );
      for (final row in matches) {
        if (row['filePath'] == media.source) {
          return row['coverPath'] as String?;
        }
      }
      return null;
    },
  );
  final (:items, :keptOriginalIndices, :artworkRelocated, :sourceRelocated) =
      prepared;
  if (items.isEmpty) return null;

  // Remap the saved index onto the surviving list; if the current track
  // itself was dropped, land on the nearest earlier survivor at 0:00.
  final savedIndex = (session['index'] as num?)?.toInt() ?? 0;
  var index = 0;
  for (var i = 0; i < keptOriginalIndices.length; i++) {
    if (keptOriginalIndices[i] <= savedIndex) index = i;
  }
  return (
    items: items,
    index: index,
    position: keptOriginalIndices[index] != savedIndex
        ? Duration.zero
        : Duration(milliseconds: (session['positionMs'] as num?)?.toInt() ?? 0),
    originalOrder: [
      for (final i in keptOriginalIndices)
        ((rawMedia[i] as Map)['queueOriginalIndex'] as num?)?.toInt() ?? i,
    ],
    changed:
        items.length != rawMedia.length || artworkRelocated || sourceRelocated,
  );
}

/// Plays the queue that something else last played over, from where it
/// stood, and keeps the queue playing now in its place. False when none of
/// its songs can be found any more, which also drops it.
Future<bool> playPreviousQueue(MusicPlayerRuntime runtime) async {
  final handler = runtime.handler;
  if (handler == null || runtime.settings.playerMode != 'internal') {
    return false;
  }
  try {
    final session = await handler.storedPreviousQueue();
    final generation = handler.queueGeneration;
    final stored = session == null
        ? null
        : await _prepareStoredQueue(runtime, session);
    if (stored == null) {
      handler.forgetPreviousQueue();
      return false;
    }
    // Something else started meanwhile: the later choice stays.
    if (handler.isDisposed || handler.queueGeneration != generation) {
      return true;
    }
    await handler.swapQueue(
      items: stored.items,
      index: stored.index,
      position: stored.position,
      shuffle: session!['shuffle'] == true,
      originalOrder: stored.originalOrder,
    );
    return true;
  } catch (error) {
    _log.w('Failed to go back to the previous queue: $error');
    return false;
  }
}

Future<bool> restorePlaybackSession(
  MusicPlayerRuntime runtime, {
  bool fromResume = false,
  int? expectedPlaybackGeneration,
}) async {
  if (runtime.settings.playerMode != 'internal') return false;
  try {
    final database = runtime.dependencies.sessionDatabase;
    final session = fromResume
        ? await database.getPlaybackResumeSession()
        : await database.getPlaybackSession();
    if (session == null) return false;

    final stored = await _prepareStoredQueue(runtime, session);
    if (stored == null) {
      await (fromResume
          ? database.clearPlaybackResume()
          : database.clearPlaybackSession());
      return false;
    }

    if (runtime.settings.playerMode != 'internal') return false;
    final handler = await runtime.initialize();
    if (runtime.settings.playerMode != 'internal' ||
        expectedPlaybackGeneration != null &&
            handler.playbackRequestGeneration != expectedPlaybackGeneration) {
      return false;
    }
    await handler.restoreSession(
      items: stored.items,
      index: stored.index,
      position: stored.position,
      shuffle: session['shuffle'] == true,
      originalOrder: stored.originalOrder,
      queueNeedsRewrite: stored.changed,
      replaceStoppedQueue: fromResume,
      repeatMode: AudioServiceRepeatMode.values.firstWhere(
        (mode) => mode.name == session['repeat'],
        orElse: () => AudioServiceRepeatMode.none,
      ),
    );
    _log.i(
      'Restored playback session: ${stored.items.length} track(s), paused at '
      '${stored.position.inSeconds}s',
    );
    return handler.mediaItem.value != null;
  } catch (e) {
    _log.w('Failed to restore playback session: $e');
    return false;
  }
}
