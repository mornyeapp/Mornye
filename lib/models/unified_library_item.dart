import 'package:mornye/models/library_collections.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/string_utils.dart';

enum LibraryItemSource {
  downloaded,
  local;

  /// Scanned and downloaded rows can share the same database ID.
  String qualifyId(String id) => switch (this) {
    downloaded => 'dl_$id',
    local => 'local_$id',
  };
}

/// The metadata pages reachable from one immutable Songs snapshot. Scrolling
/// and playback need neither index. Opening details needs only one source.
class LibraryMetadataNavigation {
  LibraryMetadataNavigation(this._items, this.pinned);

  final Iterable<UnifiedLibraryItem> _items;
  final List<DownloadHistoryItem> pinned;

  late final downloaded = _index((row) => row.historyItem, pinned);
  late final local = _index<LocalLibraryItem>((row) => row.localItem);

  ({List<T> items, Map<String, int> positions}) _index<T>(
    T? Function(UnifiedLibraryItem) read, [
    List<T> leading = const [],
  ]) {
    final items = [...leading];
    final positions = <String, int>{};
    for (final row in _items) {
      if (read(row) case final item?) {
        positions[row.id] = items.length;
        items.add(item);
      }
    }
    return (items: items, positions: positions);
  }
}

/// A library track backed by either a download-history record or a
/// local-library scan record, unified for shared list and batch handling.
class UnifiedLibraryItem {
  final String id;
  final String trackName;
  final String artistName;
  final String albumName;
  final String? coverUrl;
  final String? localCoverPath;
  final String filePath;
  final String? quality;
  final DateTime addedAt;

  /// When the file last changed, where that is known.
  final DateTime? modifiedAt;
  final LibraryItemSource source;

  final DownloadHistoryItem? historyItem;
  final LocalLibraryItem? localItem;

  UnifiedLibraryItem({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    this.coverUrl,
    this.localCoverPath,
    required this.filePath,
    this.quality,
    required this.addedAt,
    this.modifiedAt,
    required this.source,
    this.historyItem,
    this.localItem,
  });

  factory UnifiedLibraryItem.fromDownloadHistory(
    DownloadHistoryItem item, {
    DateTime? modifiedAt,
  }) {
    return UnifiedLibraryItem(
      id: LibraryItemSource.downloaded.qualifyId(item.id),
      trackName: item.trackName,
      artistName: item.artistName,
      albumName: item.albumName,
      coverUrl: item.coverUrl,
      filePath: item.filePath,
      quality:
          buildDisplayAudioQuality(
            bitDepth: item.bitDepth,
            sampleRate: item.sampleRate,
            bitrateKbps: item.bitrate,
            format: item.format,
          ) ??
          item.quality,
      addedAt: item.downloadedAt,
      modifiedAt: modifiedAt,
      source: LibraryItemSource.downloaded,
      historyItem: item,
    );
  }

  factory UnifiedLibraryItem.fromLocalLibrary(LocalLibraryItem item) {
    return UnifiedLibraryItem(
      id: LibraryItemSource.local.qualifyId(item.id),
      trackName: item.trackName,
      artistName: item.artistName,
      albumName: item.albumName,
      coverUrl: null,
      localCoverPath: item.coverPath,
      filePath: item.filePath,
      quality: buildDisplayAudioQuality(
        bitDepth: item.bitDepth,
        sampleRate: item.sampleRate,
        bitrateKbps: item.bitrate,
        format: item.format,
      ),
      addedAt: item.addedDate,
      modifiedAt: item.modifiedDate,
      source: LibraryItemSource.local,
      localItem: item,
    );
  }

  /// Queue pages already contain typed JSON maps. Read them in place so
  /// paging through the Library does not copy every track's metadata.
  static UnifiedLibraryItem? fromQueueRow(Map<String, dynamic> row) {
    final json = row['item'] as Map<String, dynamic>;
    return switch (row['source']) {
      'local' => UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem.fromJson(json),
      ),
      'downloaded' => UnifiedLibraryItem.fromDownloadHistory(
        DownloadHistoryItem.fromJson(json),
        modifiedAt: switch (row['modifiedAt']) {
          final num time => DateTime.fromMillisecondsSinceEpoch(time.toInt()),
          _ => null,
        },
      ),
      _ => null,
    };
  }

  String? qualityForMode(String mode) {
    final label = _qualityForMode(mode);
    return label == null ? null : spacedAudioUnits(label);
  }

  String? _qualityForMode(String mode) {
    final history = historyItem;
    if (history != null) {
      return buildLibraryAudioQualityLabel(
        mode: mode,
        format: history.format,
        filePath: history.filePath,
        fileName: history.safFileName,
        bitrateKbps: history.bitrate,
        bitDepth: history.bitDepth,
        sampleRate: history.sampleRate,
        storedQuality: history.quality ?? quality,
      );
    }

    final local = localItem;
    if (local != null) {
      return buildLibraryAudioQualityLabel(
        mode: mode,
        format: local.format,
        filePath: local.filePath,
        bitrateKbps: local.bitrate,
        bitDepth: local.bitDepth,
        sampleRate: local.sampleRate,
        storedQuality: quality,
      );
    }

    return quality;
  }

  /// Returns the collection key used to match this item against playlist
  /// entries: prefer ISRC, fall back to source:id.
  String get collectionKey {
    if (historyItem != null) {
      return libraryTrackCollectionKey(
        id: historyItem!.collectionTrackId,
        source: historyItem!.collectionTrackSource,
        isrc: historyItem!.isrc,
      );
    }
    if (localItem != null) {
      return libraryTrackCollectionKey(
        id: localItem!.id,
        source: 'local',
        isrc: localItem!.isrc,
      );
    }
    return libraryTrackCollectionKey(id: id);
  }

  Track toTrack() {
    if (historyItem != null) {
      final h = historyItem!;
      return Track(
        id: h.collectionTrackId,
        name: h.trackName,
        artistName: h.artistName,
        albumName: h.albumName,
        albumArtist: h.albumArtist,
        coverUrl: h.coverUrl,
        isrc: h.isrc,
        duration: h.duration ?? 0,
        trackNumber: h.trackNumber,
        discNumber: h.discNumber,
        releaseDate: h.releaseDate,
        source: h.collectionTrackSource,
      );
    }
    if (localItem != null) {
      final l = localItem!;
      return Track(
        id: l.id,
        name: l.trackName,
        artistName: l.artistName,
        albumName: l.albumName,
        albumArtist: l.albumArtist,
        coverUrl: l.coverPath,
        isrc: l.isrc,
        duration: l.duration ?? 0,
        trackNumber: l.trackNumber,
        discNumber: l.discNumber,
        releaseDate: l.releaseDate,
        source: 'local',
      );
    }
    return Track(
      id: id,
      name: trackName,
      artistName: artistName,
      albumName: albumName,
      coverUrl: coverUrl,
      duration: 0,
    );
  }
}
