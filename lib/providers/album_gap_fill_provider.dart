import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/album_track_metadata.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';

/// Finds the songs every incomplete Library album misses. Null when no
/// extension can look albums up. [onProgress] hears each album done.
typedef AlbumGapFinder =
    Future<AlbumGapFill?> Function({
      required void Function(int done, int total) onProgress,
      required bool Function() cancelled,
    });

final _log = AppLogger('AlbumGapFill');

/// The catalogs asked per album, so one no catalog knows costs few requests.
const _catalogsPerAlbum = 3;

const LibraryBrowseRequest _everyIncompleteAlbum = (
  artists: false,
  artist: null,
  search: '',
  sort: 'a-z',
  limit: 100000,
  completeness: incompleteAlbumFilter,
  source: null,
);

final albumGapFinderProvider = Provider<AlbumGapFinder>(
  (ref) => _finder(ref, () => _loadAlbumGaps(ref)),
);

/// The same search for one album.
final oneAlbumGapFinderProvider = Provider.autoDispose
    .family<AlbumGapFinder, AlbumGap>(
      (ref, album) => _finder(ref, () async => [album]),
    );

/// An album of the Library by its `album_key`, with the names to show.
typedef LibraryAlbumId = ({String key, String name, String artist});

/// The album when its tags say that songs are missing, else null.
final libraryAlbumGapProvider = FutureProvider.autoDispose
    .family<AlbumGap?, LibraryAlbumId>((ref, album) async {
      final includeLocal = ref.watch(
        settingsProvider.select((s) => s.localLibraryEnabled),
      );
      ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
      if (includeLocal) {
        ref.watch(localLibraryProvider.select((s) => s.loadedIndexVersion));
      }
      try {
        final completeness = await LibraryDatabase.instance
            .getAlbumCompleteness(album.key, includeLocal: includeLocal);
        if (completeness?.status != 'incomplete') return null;
        return await _albumGap(
          album,
          expected: completeness!.expected,
          includeLocal: includeLocal,
        );
      } catch (error) {
        _log.w('Could not check an album for missing songs: $error');
        return null;
      }
    });

AlbumGapFinder _finder(Ref ref, Future<List<AlbumGap>> Function() load) =>
    ({required onProgress, required cancelled}) async {
      final state = ref.read(extensionProvider);
      final catalogs = metadataLookupOrder(
        extensionState: state,
        allMetadataProviders: ref
            .read(extensionProvider.notifier)
            .getAllMetadataProviders(),
        searchProvider: ref.read(settingsProvider).searchProvider,
      ).take(_catalogsPerAlbum).toList(growable: false);
      if (catalogs.isEmpty) return null;
      final filters = {
        for (final extension in state.extensions)
          if (catalogs.contains(extension.id))
            extension.id: extension.searchBehavior?.filterIdForKind('album'),
      };
      final albums = await load();
      onProgress(0, albums.length);
      return findMissingAlbumSongs(
        albums,
        cancelled: cancelled,
        onProgress: (done) => onProgress(done, albums.length),
        lookUp: (album) => lookUpAlbumGap(
          album,
          providers: catalogs,
          cancelled: cancelled,
          search: (providerId, query) =>
              PlatformBridge.customSearchWithExtension(
                providerId,
                query,
                options: {
                  'filter': filters[providerId] ?? 'album',
                  'limit': 20,
                },
              ),
          songs: _catalogAlbumSongs,
        ),
      );
    };

/// Both the downloads and the scanned songs of [album] hold places.
Future<AlbumGap> _albumGap(
  LibraryAlbumId album, {
  required int? expected,
  required bool includeLocal,
}) async => AlbumGap.fromRows(
  name: album.name,
  artist: album.artist,
  expected: expected,
  rows: [
    ...await HistoryDatabase.instance.getAlbumSlotRows(album.key),
    if (includeLocal)
      ...await LibraryDatabase.instance.getAlbumSlotRows(album.key),
  ],
);

/// Every incomplete album once.
Future<List<AlbumGap>> _loadAlbumGaps(Ref ref) async {
  final includeLocal = ref.read(settingsProvider).localLibraryEnabled;
  final page = await ref.read(libraryBrowsePageLoaderProvider)((
    browse: _everyIncompleteAlbum,
    offset: 0,
    cursor: null,
    includeLocal: includeLocal,
  ));
  final seen = <String>{};
  final albums = <AlbumGap>[];
  for (final entry in page.entries) {
    if (!seen.add(entry.key)) continue;
    albums.add(
      await _albumGap(
        (key: entry.key, name: entry.name, artist: entry.artist),
        expected: entry.completeness?.expected,
        includeLocal: includeLocal,
      ),
    );
  }
  return albums;
}

/// The songs of a found catalog album, as its page lists and downloads them.
Future<List<Track>> _catalogAlbumSongs(
  String providerId,
  Map<String, dynamic> album,
) async {
  // As on the catalog page, the extension owns the entire resource ID.
  final id =
      normalizeOptionalString(album['id']?.toString()) ??
      normalizeOptionalString(album['spotify_id']?.toString());
  if (id == null) return const [];
  final metadata = await PlatformBridge.getProviderMetadata(
    providerId,
    'album',
    id,
  );
  final info = metadata['album_info'] as Map<String, dynamic>? ?? metadata;
  final songs =
      (metadata['track_list'] ?? metadata['tracks']) as List<dynamic>? ??
      const [];
  final name =
      normalizeOptionalString(info['name']?.toString()) ??
      '${album['name'] ?? ''}';
  final cover =
      normalizeCoverReference(
        (info['cover_url'] ?? info['images'])?.toString(),
      ) ??
      normalizeCoverReference(album['images']?.toString());
  final total = readPositiveInt(info['total_tracks']) ?? songs.length;
  if (total > songs.length) return const [];
  final artistId = (info['artist_id'] ?? info['artistId'])?.toString();
  final type = normalizeOptionalString(info['album_type']?.toString());
  return songs
      .map((song) {
        final data = albumTrackMetadata(
          song as Map<String, dynamic>,
          albumName: name,
          albumId: id,
          coverUrl: cover,
          totalTracks: total,
        );
        // Keep the native track ID and its catalog together in the queue.
        if (normalizeOptionalString(data['album_id']?.toString()) == null) {
          data['album_id'] = id;
        }
        data['artist_id'] ??= data['artistId'] ?? artistId;
        data['album_type'] =
            normalizeOptionalString(data['album_type']?.toString()) ?? type;
        return Track.fromBackendMap(data, source: providerId);
      })
      .toList(growable: false);
}
