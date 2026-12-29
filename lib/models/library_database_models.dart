import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/string_utils.dart';

// v4 records ReplayGain availability; older rows rescan once.
const libraryAudioMetadataScanVersion = 4;
const libraryLyricsMetadataScanVersion = 3;

/// Tags a file can lack: the reader's key and the stored field's name.
const optionalTagFields = {
  'album_artist': 'albumArtist',
  'isrc': 'isrc',
  'track_number': 'trackNumber',
  'total_tracks': 'totalTracks',
  'disc_number': 'discNumber',
  'total_discs': 'totalDiscs',
  'date': 'releaseDate',
  'genre': 'genre',
  'composer': 'composer',
  'label': 'label',
  'copyright': 'copyright',
};

typedef LibraryFilePathRow = ({String id, String sourceId, String filePath});

int libraryIncrementalSnapshotModTime({
  required int storedModTime,
  required int storedScanVersion,
}) {
  return storedScanVersion >= libraryAudioMetadataScanVersion
      ? storedModTime
      : -1;
}

class LocalLibraryItem {
  static const legacySourceId = 'legacy';

  final String id;
  final String sourceId;
  final String trackName;
  final String artistName;
  final String albumName;
  final String? albumArtist;
  final String filePath;
  final String? coverPath;
  final DateTime scannedAt;
  final int? fileModTime;

  /// When the file came into the Library, in milliseconds. A scan leaves it
  /// out and [stampLibraryAddedDates] settles it.
  final int? addedAt;
  final String? networkFileVersion;
  final String? isrc;
  final int? trackNumber;
  final int? totalTracks;
  final int? discNumber;
  final int? totalDiscs;
  final int? duration;
  final String? releaseDate;
  final int? bitDepth;
  final int? sampleRate;
  final int? bitrate; // average kbps for both lossless and lossy audio
  final String? genre;
  final String? composer;
  final String? label;
  final String? copyright;
  final bool explicit;
  final bool hasLyrics;
  final bool hasReplayGain;
  final String? format; // flac, alac, eac3, ac3, ac4, mp3, opus, m4a

  const LocalLibraryItem({
    required this.id,
    this.sourceId = legacySourceId,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    this.albumArtist,
    required this.filePath,
    this.coverPath,
    required this.scannedAt,
    this.fileModTime,
    this.addedAt,
    this.networkFileVersion,
    this.isrc,
    this.trackNumber,
    this.totalTracks,
    this.discNumber,
    this.totalDiscs,
    this.duration,
    this.releaseDate,
    this.bitDepth,
    this.sampleRate,
    this.bitrate,
    this.genre,
    this.composer,
    this.label,
    this.copyright,
    this.explicit = false,
    this.hasLyrics = false,
    this.hasReplayGain = false,
    this.format,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourceId': sourceId,
    'trackName': trackName,
    'artistName': artistName,
    'albumName': albumName,
    'albumArtist': albumArtist,
    'filePath': filePath,
    'coverPath': coverPath,
    'scannedAt': scannedAt.toIso8601String(),
    'fileModTime': fileModTime,
    'addedAt': addedAt,
    'networkFileVersion': networkFileVersion,
    'isrc': isrc,
    'trackNumber': trackNumber,
    'totalTracks': totalTracks,
    'discNumber': discNumber,
    'totalDiscs': totalDiscs,
    'duration': duration,
    'releaseDate': releaseDate,
    'bitDepth': bitDepth,
    'sampleRate': sampleRate,
    'bitrate': bitrate,
    'genre': genre,
    'composer': composer,
    'label': label,
    'copyright': copyright,
    'explicit': explicit,
    'hasLyrics': hasLyrics,
    'hasReplayGain': hasReplayGain,
    'format': format,
  };

  factory LocalLibraryItem.fromJson(Map<String, dynamic> json) =>
      LocalLibraryItem(
        id: json['id'] as String,
        sourceId: json['sourceId'] as String? ?? legacySourceId,
        trackName: composeUnicode(json['trackName'] as String),
        artistName: json['artistName'] as String,
        albumName: composeUnicode(json['albumName'] as String),
        albumArtist: json['albumArtist'] as String?,
        filePath: json['filePath'] as String,
        coverPath: json['coverPath'] as String?,
        scannedAt: DateTime.parse(json['scannedAt'] as String),
        fileModTime: (json['fileModTime'] as num?)?.toInt(),
        addedAt: (json['addedAt'] as num?)?.toInt(),
        networkFileVersion: json['networkFileVersion'] as String?,
        isrc: json['isrc'] as String?,
        trackNumber: (json['trackNumber'] as num?)?.toInt(),
        totalTracks: (json['totalTracks'] as num?)?.toInt(),
        discNumber: (json['discNumber'] as num?)?.toInt(),
        totalDiscs: (json['totalDiscs'] as num?)?.toInt(),
        duration: (json['duration'] as num?)?.toInt(),
        releaseDate: json['releaseDate'] as String?,
        bitDepth: (json['bitDepth'] as num?)?.toInt(),
        sampleRate: (json['sampleRate'] as num?)?.toInt(),
        bitrate: (json['bitrate'] as num?)?.toInt(),
        genre: json['genre'] as String?,
        composer: json['composer'] as String?,
        label: json['label'] as String?,
        copyright: json['copyright'] as String?,
        explicit: json['explicit'] == true || json['explicit'] == 1,
        hasLyrics: json['hasLyrics'] == true || json['hasLyrics'] == 1,
        // Scan results carry the raw replaygain_* tags; stored rows the flag.
        hasReplayGain: metadataHasReplayGain(json),
        format: json['format'] as String?,
      );

  LocalLibraryItem withAudioMetadata({
    int? duration,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    bool? explicit,
    bool? hasLyrics,
    bool? hasReplayGain,
    String? format,
  }) {
    return LocalLibraryItem(
      id: id,
      sourceId: sourceId,
      trackName: trackName,
      artistName: artistName,
      albumName: albumName,
      albumArtist: albumArtist,
      filePath: filePath,
      coverPath: coverPath,
      scannedAt: scannedAt,
      fileModTime: fileModTime,
      addedAt: addedAt,
      networkFileVersion: networkFileVersion,
      isrc: isrc,
      trackNumber: trackNumber,
      totalTracks: totalTracks,
      discNumber: discNumber,
      totalDiscs: totalDiscs,
      duration: duration ?? this.duration,
      releaseDate: releaseDate,
      bitDepth: bitDepth ?? this.bitDepth,
      sampleRate: sampleRate ?? this.sampleRate,
      bitrate: bitrate ?? this.bitrate,
      genre: genre,
      composer: composer,
      label: label,
      copyright: copyright,
      explicit: explicit ?? this.explicit,
      hasLyrics: hasLyrics ?? this.hasLyrics,
      hasReplayGain: hasReplayGain ?? this.hasReplayGain,
      format: format ?? this.format,
    );
  }

  /// This song with the tags just read back from its edited file. The file
  /// time stays old, so the next scan still picks up a changed cover.
  LocalLibraryItem withFileTags(
    Map<String, dynamic> tags, {
    required String fileName,
  }) {
    String? text(String key) =>
        normalizeOptionalString(tags[key]?.toString().trim());
    return LocalLibraryItem.fromJson({
      ...toJson(),
      'trackName':
          text('title') ?? fileName.replaceFirst(RegExp(r'\.[^.]+$'), ''),
      'artistName': text('artist') ?? 'Unknown Artist',
      'albumName': text('album') ?? 'Unknown Album',
      for (final MapEntry(key: tag, value: field) in optionalTagFields.entries)
        field:
            const {
              'trackNumber',
              'totalTracks',
              'discNumber',
              'totalDiscs',
            }.contains(field)
            ? readPositiveInt(tags[tag])
            : text(tag),
    });
  }

  String get albumKey =>
      sqlite.libraryAlbumKey(albumName, albumArtist, artistName);

  DateTime? get modifiedDate => switch (fileModTime) {
    final int time when time > 0 => DateTime.fromMillisecondsSinceEpoch(time),
    _ => null,
  };

  DateTime get addedDate => switch (addedAt) {
    final int time when time > 0 => DateTime.fromMillisecondsSinceEpoch(time),
    _ => modifiedDate ?? scannedAt,
  };
}

/// Songs shown in the Library for a scan folder, grouped by how they got
/// there. A download shadowing a scanned file counts only as a download.
typedef LibraryFolderCounts = ({int scanned, int downloaded});

class LocalLibrarySource {
  final String id;
  final String path;
  final String displayName;
  final String? bookmark;
  final String? volumeId;
  final bool isRemovable;
  final bool enabled;
  final bool available;

  /// Rows owned by the scanner, including those kept while offline.
  final int trackCount;
  final DateTime? lastScannedAt;
  final DateTime? lastSeenAt;
  final String? lastScanError;

  const LocalLibrarySource({
    required this.id,
    required this.path,
    required this.displayName,
    this.bookmark,
    this.volumeId,
    this.isRemovable = false,
    this.enabled = true,
    this.available = true,
    this.trackCount = 0,
    this.lastScannedAt,
    this.lastSeenAt,
    this.lastScanError,
  });

  bool get isIndexed => lastScannedAt != null || trackCount > 0;

  LocalLibrarySource copyWith({
    bool? enabled,
    bool? available,
    int? trackCount,
    DateTime? lastScannedAt,
    DateTime? lastSeenAt,
    String? lastScanError,
    bool clearLastScanError = false,
  }) {
    return LocalLibrarySource(
      id: id,
      path: path,
      displayName: displayName,
      bookmark: bookmark,
      volumeId: volumeId,
      isRemovable: isRemovable,
      enabled: enabled ?? this.enabled,
      available: available ?? this.available,
      trackCount: trackCount ?? this.trackCount,
      lastScannedAt: lastScannedAt ?? this.lastScannedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      lastScanError: clearLastScanError
          ? null
          : lastScanError ?? this.lastScanError,
    );
  }
}

enum LocalLibrarySortMode { album, title, artist, latest, quality }

class LocalLibraryLookupIndex {
  final Set<String> isrcs;
  final Set<String> matchKeys;

  const LocalLibraryLookupIndex({
    this.isrcs = const <String>{},
    this.matchKeys = const <String>{},
  });
}

class LocalLibraryBatchLookupRequest {
  final String? id;
  final String? isrc;
  final String trackName;
  final String artistName;
  final String? albumName;

  const LocalLibraryBatchLookupRequest({
    this.id,
    this.isrc,
    required this.trackName,
    required this.artistName,
    this.albumName,
  });
}

class IsrcDuplicateEntry {
  final String id;
  final String source; // 'downloaded' (history row) or 'local' (library row)
  final String trackName;
  final String artistName;
  final String filePath;
  final int? bitDepth;
  final int? sampleRate;
  final int? bitrate;
  final String? format;

  const IsrcDuplicateEntry({
    required this.id,
    required this.source,
    required this.trackName,
    required this.artistName,
    required this.filePath,
    this.bitDepth,
    this.sampleRate,
    this.bitrate,
    this.format,
  });
}

class IsrcDuplicateGroup {
  final String isrc;
  final List<IsrcDuplicateEntry> entries;

  const IsrcDuplicateGroup({required this.isrc, required this.entries});
}

class QueueLibraryDbQuery {
  final bool includeSingleTrackAlbums;

  /// Groups downloads and scanned tracks under their shared release key.
  /// Source-specific consumers can still request separate rows.
  final bool combineAlbumSources;

  /// The normalized release key when opening an album across both sources.
  final String? albumKey;
  final String? albumArtist;

  /// Set by the Artists browser. Other callers keep their own album filter
  /// and can still search across every credit.
  final LibraryArtistGrouping? artistGrouping;

  /// Songs whose genre tag, trimmed and case-folded, is one of these. A
  /// genre names every tag that lists it (`libraryGenreTagsFromRows`).
  final List<String>? genreTags;

  /// Songs of the album artist with this name, and songs whose artist tag
  /// holds the name as text. A tag can hold it inside another name, so the
  /// reader checks the names the tag lists (`libraryItemCreditsArtist`).
  final String? creditedArtist;
  final int limit;
  final int offset;
  final String filterMode;
  final String? searchQuery;

  /// 'downloaded', 'local' or 'on-device'; null reads every source.
  final String? source;

  /// The Library folder whose scanned songs alone are read. Downloads
  /// belong to no folder, so this goes with the 'local' [source].
  final String? sourceId;
  final String? quality;
  final String? format;
  final String? metadata;
  final String sortMode;

  /// Snapshot of collection keys for a favorite sort, bound as one SQLite
  /// parameter even when the user has thousands of favorites.
  final String favoriteKeysJson;
  final bool includeLocal;
  final bool excludeNetwork;

  /// For track pages used only to build a playback queue. Fields used by
  /// the Library's details and editing screens can be omitted.
  final bool playbackOnly;
  final QueueLibraryDbCursor? cursor;

  const QueueLibraryDbQuery({
    this.includeSingleTrackAlbums = false,
    this.combineAlbumSources = false,
    this.albumKey,
    this.albumArtist,
    this.artistGrouping,
    this.genreTags,
    this.creditedArtist,
    this.limit = 100,
    this.offset = 0,
    this.filterMode = 'all',
    this.searchQuery,
    this.source,
    this.sourceId,
    this.quality,
    this.format,
    this.metadata,
    this.sortMode = 'latest',
    this.favoriteKeysJson = '[]',
    this.includeLocal = true,
    this.excludeNetwork = false,
    this.playbackOnly = false,
    this.cursor,
  }) : assert(sourceId == null || source == 'local');
}

/// Opaque seek cursor for queue Library pagination.
///
/// Values follow the active SQL order (including its unique tie-breaker), so
/// later pages can seek from the last row instead of making SQLite discard an
/// ever-growing OFFSET prefix.
class QueueLibraryDbCursor {
  final List<Object> values;

  const QueueLibraryDbCursor(this.values);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! QueueLibraryDbCursor ||
        other.values.length != values.length) {
      return false;
    }
    for (var i = 0; i < values.length; i++) {
      if (values[i] != other.values[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(values);
}

class QueueLibraryDbPage {
  final List<Map<String, dynamic>> rows;
  final QueueLibraryDbCursor? nextCursor;

  const QueueLibraryDbPage({required this.rows, required this.nextCursor});
}

class QueueLibraryCounts {
  final int allTrackCount;
  final int albumCount;
  final int singleTrackCount;

  const QueueLibraryCounts({
    required this.allTrackCount,
    required this.albumCount,
    required this.singleTrackCount,
  });
}
