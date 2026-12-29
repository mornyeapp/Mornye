import 'package:flutter/foundation.dart' show listEquals;
import 'package:mornye/models/download_item.dart';
import 'package:mornye/utils/path_match_keys.dart';
import 'package:mornye/utils/string_utils.dart';

/// Another transfer published the same origin while this one was fetching.
class OfflineCopyAlreadySaved implements Exception {
  const OfflineCopyAlreadySaved();
}

class DownloadHistoryItem {
  final String id;
  final String trackName;
  final String artistName;
  final String albumName;
  final String? albumArtist;
  final String? coverUrl;
  final String filePath;

  /// Stable network source of an independently saved offline copy.
  final String? originFilePath;

  /// Whether the latest Library scan still contains the original file.
  final bool originAvailable;
  final String? storageMode;
  final String? downloadTreeUri;
  final String? safRelativeDir;
  final String? safFileName;
  final bool safRepaired;
  final String service;
  final DateTime downloadedAt;
  final String? isrc;
  final String? spotifyId;
  final int? trackNumber;
  final int? totalTracks;
  final int? discNumber;
  final int? totalDiscs;
  final int? duration;
  final String? releaseDate;
  final String? quality;
  final int? bitDepth;
  final int? sampleRate;
  final int? bitrate;
  final String? format;
  final String? genre;
  final String? composer;
  final String? label;
  final String? copyright;
  final bool explicit;
  final bool hasLyrics;
  final int lyricsMetadataScanVersion;
  final bool hasReplayGain;

  /// 0 until the finished file's tags were read; only then is a false
  /// [hasReplayGain] a confirmed absence.
  final int replayGainMetadataScanVersion;

  /// File copies retain their scanned Library identity for playlists/likes.
  /// The legacy spotifyId column also stores foreign ids from other sources.
  bool get _offlineLibraryFile =>
      originFilePath != null &&
      const {'Network offline', 'Mornye Link'}.contains(service);
  String get collectionTrackId => _offlineLibraryFile ? spotifyId ?? id : id;
  String get collectionTrackSource => _offlineLibraryFile ? 'local' : service;

  const DownloadHistoryItem({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    this.albumArtist,
    this.coverUrl,
    required this.filePath,
    this.originFilePath,
    this.originAvailable = false,
    this.storageMode,
    this.downloadTreeUri,
    this.safRelativeDir,
    this.safFileName,
    this.safRepaired = false,
    required this.service,
    required this.downloadedAt,
    this.isrc,
    this.spotifyId,
    this.trackNumber,
    this.totalTracks,
    this.discNumber,
    this.totalDiscs,
    this.duration,
    this.releaseDate,
    this.quality,
    this.bitDepth,
    this.sampleRate,
    this.bitrate,
    this.format,
    this.genre,
    this.composer,
    this.label,
    this.copyright,
    this.explicit = false,
    this.hasLyrics = false,
    this.lyricsMetadataScanVersion = 0,
    this.hasReplayGain = false,
    this.replayGainMetadataScanVersion = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'trackName': trackName,
    'artistName': artistName,
    'albumName': albumName,
    'albumArtist': albumArtist,
    'coverUrl': coverUrl,
    'filePath': filePath,
    'originFilePath': originFilePath,
    'storageMode': storageMode,
    'downloadTreeUri': downloadTreeUri,
    'safRelativeDir': safRelativeDir,
    'safFileName': safFileName,
    'safRepaired': safRepaired,
    'service': service,
    'downloadedAt': downloadedAt.toUtc().toIso8601String(),
    'isrc': isrc,
    'spotifyId': spotifyId,
    'trackNumber': trackNumber,
    'totalTracks': totalTracks,
    'discNumber': discNumber,
    'totalDiscs': totalDiscs,
    'duration': duration,
    'releaseDate': releaseDate,
    'quality': quality,
    'bitDepth': bitDepth,
    'sampleRate': sampleRate,
    'bitrate': bitrate,
    'format': format,
    'genre': genre,
    'composer': composer,
    'label': label,
    'copyright': copyright,
    'explicit': explicit,
    'hasLyrics': hasLyrics,
    'lyricsMetadataScanVersion': lyricsMetadataScanVersion,
    'hasReplayGain': hasReplayGain,
    'replayGainMetadataScanVersion': replayGainMetadataScanVersion,
  };

  factory DownloadHistoryItem.fromJson(Map<String, dynamic> json) =>
      DownloadHistoryItem(
        id: json['id'] as String,
        trackName: composeUnicode(json['trackName'] as String),
        artistName: json['artistName'] as String,
        albumName: composeUnicode(json['albumName'] as String),
        albumArtist: normalizeOptionalString(json['albumArtist'] as String?),
        coverUrl: normalizeCoverReference(json['coverUrl']?.toString()),
        filePath: json['filePath'] as String,
        originFilePath: json['originFilePath'] as String?,
        originAvailable:
            json['originAvailable'] == true || json['originAvailable'] == 1,
        storageMode: json['storageMode'] as String?,
        downloadTreeUri: json['downloadTreeUri'] as String?,
        safRelativeDir: json['safRelativeDir'] as String?,
        safFileName: json['safFileName'] as String?,
        safRepaired: json['safRepaired'] == true,
        service: json['service'] as String,
        downloadedAt: DateTime.parse(json['downloadedAt'] as String).toLocal(),
        isrc: json['isrc'] as String?,
        spotifyId: json['spotifyId'] as String?,
        trackNumber: json['trackNumber'] as int?,
        totalTracks: json['totalTracks'] as int?,
        discNumber: json['discNumber'] as int?,
        totalDiscs: json['totalDiscs'] as int?,
        duration: json['duration'] as int?,
        releaseDate: json['releaseDate'] as String?,
        quality: json['quality'] as String?,
        bitDepth: json['bitDepth'] as int?,
        sampleRate: json['sampleRate'] as int?,
        bitrate: (json['bitrate'] as num?)?.toInt(),
        format: json['format'] as String?,
        genre: json['genre'] as String?,
        composer: json['composer'] as String?,
        label: json['label'] as String?,
        copyright: json['copyright'] as String?,
        explicit: parseExplicitFlag(json['explicit']) == true,
        hasLyrics: json['hasLyrics'] == true || json['hasLyrics'] == 1,
        lyricsMetadataScanVersion:
            (json['lyricsMetadataScanVersion'] as num?)?.toInt() ?? 0,
        hasReplayGain:
            json['hasReplayGain'] == true || json['hasReplayGain'] == 1,
        replayGainMetadataScanVersion:
            (json['replayGainMetadataScanVersion'] as num?)?.toInt() ?? 0,
      );

  /// Empties [fields], which [copyWith] cannot: it keeps what it gets as null.
  DownloadHistoryItem without(Iterable<String> fields) =>
      DownloadHistoryItem.fromJson({
        ...toJson(),
        for (final field in fields) field: null,
      }).copyWith(originAvailable: originAvailable);

  DownloadHistoryItem copyWith({
    String? trackName,
    String? artistName,
    String? albumName,
    String? albumArtist,
    String? coverUrl,
    String? filePath,
    String? originFilePath,
    bool? originAvailable,
    String? storageMode,
    String? downloadTreeUri,
    String? safRelativeDir,
    String? safFileName,
    bool? safRepaired,
    String? isrc,
    String? spotifyId,
    int? trackNumber,
    int? totalTracks,
    int? discNumber,
    int? totalDiscs,
    int? duration,
    String? releaseDate,
    String? quality,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    String? format,
    String? genre,
    String? composer,
    String? label,
    String? copyright,
    bool? explicit,
    bool? hasLyrics,
    int? lyricsMetadataScanVersion,
    bool? hasReplayGain,
    int? replayGainMetadataScanVersion,
  }) {
    return DownloadHistoryItem(
      id: id,
      trackName: trackName ?? this.trackName,
      artistName: artistName ?? this.artistName,
      albumName: albumName ?? this.albumName,
      albumArtist: albumArtist ?? this.albumArtist,
      coverUrl: normalizeCoverReference(coverUrl ?? this.coverUrl),
      filePath: filePath ?? this.filePath,
      originFilePath: originFilePath ?? this.originFilePath,
      originAvailable: originAvailable ?? this.originAvailable,
      storageMode: storageMode ?? this.storageMode,
      downloadTreeUri: downloadTreeUri ?? this.downloadTreeUri,
      safRelativeDir: safRelativeDir ?? this.safRelativeDir,
      safFileName: safFileName ?? this.safFileName,
      safRepaired: safRepaired ?? this.safRepaired,
      service: service,
      downloadedAt: downloadedAt,
      isrc: isrc ?? this.isrc,
      spotifyId: spotifyId ?? this.spotifyId,
      trackNumber: trackNumber ?? this.trackNumber,
      totalTracks: totalTracks ?? this.totalTracks,
      discNumber: discNumber ?? this.discNumber,
      totalDiscs: totalDiscs ?? this.totalDiscs,
      duration: duration ?? this.duration,
      releaseDate: releaseDate ?? this.releaseDate,
      quality: quality ?? this.quality,
      bitDepth: bitDepth ?? this.bitDepth,
      sampleRate: sampleRate ?? this.sampleRate,
      bitrate: bitrate ?? this.bitrate,
      format: format ?? this.format,
      genre: genre ?? this.genre,
      composer: composer ?? this.composer,
      label: label ?? this.label,
      copyright: copyright ?? this.copyright,
      explicit: explicit ?? this.explicit,
      hasLyrics: hasLyrics ?? this.hasLyrics,
      lyricsMetadataScanVersion:
          lyricsMetadataScanVersion ?? this.lyricsMetadataScanVersion,
      hasReplayGain: hasReplayGain ?? this.hasReplayGain,
      replayGainMetadataScanVersion:
          replayGainMetadataScanVersion ?? this.replayGainMetadataScanVersion,
    );
  }
}

enum _HistoryKey {
  id,
  file,
  catalog,
  isrc,
  song;

  String? read(DownloadHistoryItem item) => switch (this) {
    id => item.id,
    file => item.filePath,
    catalog => item.spotifyId,
    isrc => item.isrc,
    song => DownloadHistoryState.trackArtistKey(
      item.trackName,
      item.artistName,
    ),
  };
}

typedef _HistoryIndex = Map<String, DownloadHistoryItem>;

/// State copies share this snapshot, including indexes first read after the
/// copy. Build oldest to newest so the first item wins each duplicate key.
class _HistoryLookup {
  _HistoryLookup(List<DownloadHistoryItem> source)
    : items = List.unmodifiable(source);

  final List<DownloadHistoryItem> items;
  final _indexes = <_HistoryKey, _HistoryIndex>{};
  _HistoryIndex? _paths;

  DownloadHistoryItem? find(_HistoryKey field, String key) {
    if (key.isEmpty) return null;
    final index = _indexes[field] ??= {
      for (final item in items.reversed)
        if (field.read(item) case final value? when value.isNotEmpty)
          value: item,
    };
    return index[key];
  }

  DownloadHistoryItem? byPath(String path) {
    final keys = buildPathMatchKeys(path);
    if (keys.isEmpty) return null;
    final index = _paths ??= {
      for (final item in items.reversed)
        for (final key in buildPathMatchKeys(item.filePath)) key: item,
    };
    for (final key in keys) {
      if (index[key] case final item?) return item;
    }
    return null;
  }

  DownloadHistoryItem? completion(DownloadItem item, {required bool exact}) {
    final path = item.filePath?.trim() ?? '';
    return (exact ? find(_HistoryKey.file, path) : byPath(path)) ??
        find(_HistoryKey.id, item.id) ??
        find(_HistoryKey.catalog, item.track.id.trim()) ??
        find(_HistoryKey.isrc, item.track.isrc?.trim() ?? '');
  }

  /// Carry forward only the indexes in use. Published maps never change,
  /// so a missing key can keep its map without retaining the old snapshot.
  _HistoryLookup prepend(DownloadHistoryItem item) {
    final next = _HistoryLookup([item, ...items]);
    for (final MapEntry(key: field, value: index) in _indexes.entries) {
      final key = field.read(item);
      next._indexes[field] = key == null || key.isEmpty
          ? index
          : {...index, key: item};
    }
    if (_paths case final paths?) {
      final keys = buildPathMatchKeys(item.filePath);
      next._paths = keys.isEmpty
          ? paths
          : {...paths, for (final key in keys) key: item};
    }
    return next;
  }
}

class DownloadHistoryState {
  final List<DownloadHistoryItem> items;
  final int totalCount;
  final int loadedIndexVersion;
  final _HistoryLookup _lookup;

  DownloadHistoryState({
    this.items = const [],
    this.totalCount = 0,
    this.loadedIndexVersion = 0,
    List<DownloadHistoryItem>? lookupItems,
  }) : _lookup = _HistoryLookup(lookupItems ?? items);

  DownloadHistoryState._(
    this._lookup, {
    required this.items,
    required this.totalCount,
    required this.loadedIndexVersion,
  });

  DownloadHistoryItem? getById(String id) => _lookup.find(_HistoryKey.id, id);

  DownloadHistoryItem? getByFilePath(String filePath) =>
      _lookup.byPath(filePath);

  /// The key [findByTrackArtistKey] reads; '' for an empty track name.
  static String trackArtistKey(String trackName, String artistName) {
    final normalizedTrack = trackName.trim().toLowerCase();
    if (normalizedTrack.isEmpty) return '';
    final normalizedArtist = artistName.trim().toLowerCase();
    return '$normalizedTrack|$normalizedArtist';
  }

  bool isDownloaded(String spotifyId) => getBySpotifyId(spotifyId) != null;

  DownloadHistoryItem? getBySpotifyId(String spotifyId) =>
      _lookup.find(_HistoryKey.catalog, spotifyId);

  DownloadHistoryItem? getByIsrc(String isrc) =>
      _lookup.find(_HistoryKey.isrc, isrc);

  DownloadHistoryItem? findByTrackAndArtist(
    String trackName,
    String artistName,
  ) => findByTrackArtistKey(trackArtistKey(trackName, artistName));

  DownloadHistoryItem? findByTrackArtistKey(String key) =>
      _lookup.find(_HistoryKey.song, key);

  List<DownloadHistoryItem> get lookupItems => _lookup.items;

  // Metadata can add older songs to the lookup without showing them in the
  // recent list. File probes must only refresh exact paths in that list.
  late final _recent = listEquals(items, lookupItems)
      ? _lookup
      : _HistoryLookup(items);

  DownloadHistoryItem? completedDownload(
    DownloadItem item, {
    bool recentOnly = false,
  }) {
    if (!recentOnly) {
      final match = _lookup.completion(item, exact: false);
      if (match != null || identical(_recent, _lookup)) return match;
    }
    return _recent.completion(item, exact: true);
  }

  DownloadHistoryState copyWith({
    List<DownloadHistoryItem>? items,
    int? totalCount,
    int? loadedIndexVersion,
    List<DownloadHistoryItem>? lookupItems,
  }) => DownloadHistoryState._(
    lookupItems == null || identical(lookupItems, _lookup.items)
        ? _lookup
        : _HistoryLookup(lookupItems),
    items: items ?? this.items,
    totalCount: totalCount ?? this.totalCount,
    loadedIndexVersion: loadedIndexVersion ?? this.loadedIndexVersion,
  );

  /// Same lookups as `copyWith(lookupItems: [item, ...lookupItems])`: the
  /// first occurrence wins each key, so [item] only overwrites its own keys.
  DownloadHistoryState copyWithPrependedLookup(
    DownloadHistoryItem item, {
    required List<DownloadHistoryItem> items,
    required int totalCount,
  }) => DownloadHistoryState._(
    _lookup.prepend(item),
    items: items,
    totalCount: totalCount,
    loadedIndexVersion: loadedIndexVersion,
  );
}
