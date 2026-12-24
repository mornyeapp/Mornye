import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart'
    show downloadQueueProvider;
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/system_search_index.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/cached_cover_image.dart'
    show coverFilePath, isHttpCoverUrl;
import 'package:path_provider/path_provider.dart';

const _pageSize = 250;

/// Raised when an entry is described in another way, so every one is sent
/// again.
const _format = 1;

typedef SystemSearchPlaylist = ({String id, String name, String? cover});

/// The Library's songs, then its albums, artists and playlists, in pages.
/// Albums are those the Albums page lists, so a single is found as its song.
Stream<List<SystemSearchEntry>> readSystemSearchEntries({
  required LibraryDatabase library,
  required List<SystemSearchPlaylist> playlists,
  required bool includeLocal,
  required AppLocalizations strings,
  required String? Function(String? cover) coverFile,
}) async* {
  SystemSearchEntry entry(
    LibrarySearchHit hit, {
    required String subtitle,
    String album = '',
    int seconds = 0,
  }) => (
    id: MediaLibraryBrowser.searchId(hit),
    song: hit.kind == LibrarySearchKind.songs,
    title: hit.title,
    subtitle: subtitle,
    artist: hit.artist,
    album: album,
    seconds: seconds,
    cover: isHttpCoverUrl(hit.cover) ? hit.cover : coverFile(hit.cover),
  );
  String line(List<String> parts) =>
      parts.where((part) => part.isNotEmpty).join(' · ');

  for (final source in ['downloaded', if (includeLocal) 'local']) {
    String? after;
    while (true) {
      final rows = await library.getSystemSearchSongs(
        source: source,
        afterId: after,
        limit: _pageSize,
      );
      if (rows.isEmpty) break;
      yield [
        for (final row in rows)
          if (row['track_name'] case final String title when title.isNotEmpty)
            entry(
              LibrarySearchHit(
                kind: LibrarySearchKind.songs,
                id: row['id']! as String,
                source: source,
                title: title,
                artist: row['artist_name'] as String? ?? '',
                cover: row['cover'] as String?,
              ),
              subtitle: line([
                row['artist_name'] as String? ?? '',
                row['album_name'] as String? ?? '',
              ]),
              album: row['album_name'] as String? ?? '',
              seconds: (row['duration'] as num?)?.toInt() ?? 0,
            ),
      ];
      if (rows.length < _pageSize) break;
      after = rows.last['id']! as String;
    }
  }

  String? cover(Map<String, Object?> row) =>
      row['cover_path'] as String? ?? row['cover_url'] as String?;

  for (var offset = 0; ; offset += _pageSize) {
    final page = await library.getQueueAlbumPageResult(
      QueueLibraryDbQuery(
        offset: offset,
        limit: _pageSize,
        sortMode: 'a-z',
        includeLocal: includeLocal,
      ),
    );
    yield [
      for (final row in page.rows)
        if (row['album_name'] case final String title when title.isNotEmpty)
          entry(
            LibrarySearchHit(
              kind: LibrarySearchKind.albums,
              id: row['album_key'] as String? ?? '',
              source: row['queue_source'] as String? ?? '',
              title: title,
              artist: row['artist_name'] as String? ?? '',
              cover: cover(row),
            ),
            subtitle: line([
              strings.trackAlbum,
              row['artist_name'] as String? ?? '',
            ]),
            album: title,
          ),
    ];
    if (page.rows.length < _pageSize) break;
  }

  for (var offset = 0; ; offset += _pageSize) {
    final rows = await library.getQueueArtistPage(
      QueueLibraryDbQuery(
        offset: offset,
        limit: _pageSize,
        includeLocal: includeLocal,
        // Album artists: the names of every guest would crowd the search.
        artistGrouping: LibraryArtistGrouping.album,
      ),
    );
    yield [
      for (final row in rows)
        if (row['artist_name'] case final String name when name.isNotEmpty)
          entry(
            LibrarySearchHit(
              kind: LibrarySearchKind.artists,
              id: name,
              title: name,
              cover: cover(row),
            ),
            subtitle: strings.trackArtist,
          ),
    ];
    if (rows.length < _pageSize) break;
  }

  yield [
    for (final playlist in playlists)
      if (playlist.name.isNotEmpty)
        entry(
          LibrarySearchHit(
            kind: LibrarySearchKind.playlists,
            id: playlist.id,
            title: playlist.name,
            cover: playlist.cover,
          ),
          subtitle: strings.collectionPlaylist,
        ),
  ];
}

/// Keeps the Library in the device's own search while the app runs: a look
/// some time after the start, which reads the songs only if they changed
/// since, then after each scan, run of downloads or edit has settled.
class SystemSearchSync {
  SystemSearchSync(
    this._ref, {
    required AppLocalizations Function() strings,
    SystemSearchIndex? index,
    LibraryDatabase? library,
    CoverStore? covers,
    Future<String> Function()? supportPath,
    this.startDelay = const Duration(seconds: 15),
    this.settle = const Duration(seconds: 20),
  }) : _strings = strings,
       _index =
           index ??
           SystemSearchIndex(
             storedCover: (url) async =>
                 (await CoverCacheManager.stored(url))?.file.path,
           ),
       _library = library ?? LibraryDatabase.instance,
       _covers = covers ?? CoverStore.instance,
       _supportPath =
           supportPath ??
           (() async => (await getApplicationSupportDirectory()).path) {
    _timer = Timer(startDelay, () => unawaited(_start()));
  }

  static final _log = AppLogger('SystemSearch');

  final WidgetRef _ref;
  final AppLocalizations Function() _strings;
  final SystemSearchIndex _index;
  final LibraryDatabase _library;
  final CoverStore _covers;
  final Future<String> Function() _supportPath;
  final Duration startDelay;

  /// How long the Library has to stay unchanged before it is read.
  final Duration settle;

  final _subscriptions = <ProviderSubscription<Object?>>[];
  Timer? _timer;
  bool _running = false;
  bool _disposed = false;

  Future<void> _start() async {
    if (!await _index.start(onReindex: _schedule) || _disposed) return;
    // The defaults have the Library off, which would empty the index.
    try {
      await _ref.read(settingsProvider.notifier).ensureLoaded();
    } catch (_) {
      return;
    }
    if (_disposed) return;
    // The first number of each is its load at startup, not a change.
    void revision(Object? before, Object? _) => _schedule(changed: before != 0);
    _subscriptions.addAll([
      _ref.listenManual(
        downloadHistoryProvider.select((state) => state.loadedIndexVersion),
        revision,
      ),
      _ref.listenManual(localLibraryIndexRevisionProvider, revision),
      _ref.listenManual(
        settingsProvider.select((s) => s.localLibraryEnabled),
        (_, _) => _schedule(),
      ),
      _ref.listenManual(
        libraryCollectionsProvider.select(
          (state) => (state.isLoaded, _playlistStamp(_playlists(state))),
        ),
        (_, _) => _schedule(),
      ),
    ]);
    _schedule();
  }

  void _schedule({bool changed = false}) {
    if (_disposed) return;
    if (changed) unawaited(_index.markChanged().catchError(_failed));
    _timer?.cancel();
    _timer = Timer(settle, () => unawaited(_run()));
  }

  void _failed(Object error) =>
      _log.w('Could not note a change: ${error.runtimeType}');

  static List<SystemSearchPlaylist> _playlists(LibraryCollectionsState state) =>
      [
        for (final playlist in state.playlists)
          (
            id: playlist.id,
            name: playlist.name,
            cover: playlist.coverImagePath ?? playlist.firstSongCover,
          ),
      ];

  static String _playlistStamp(List<SystemSearchPlaylist> playlists) =>
      systemSearchFingerprint((
        id: '',
        song: false,
        title: [
          for (final (:id, :name, :cover) in playlists) '$id\n$name\n$cover',
        ].join('\n'),
        subtitle: '',
        artist: '',
        album: '',
        seconds: playlists.length,
        cover: null,
      ));

  Future<void> _run() async {
    if (_disposed) return;
    final includeLocal = _ref.read(settingsProvider).localLibraryEnabled;
    final collections = _ref.read(libraryCollectionsProvider);
    // A scan ends with a change of its own, and a run of downloads would
    // have the whole Library read for each song; the rest is a matter of
    // moments.
    final queue = _ref.read(downloadQueueProvider);
    if (_running ||
        !collections.isLoaded ||
        queue.isProcessing && !queue.isPaused ||
        includeLocal && _ref.read(localLibraryProvider).isScanning) {
      _schedule();
      return;
    }
    _running = true;
    try {
      final strings = _strings();
      final playlists = _playlists(collections);
      await _covers.warmUp();
      // iOS may move the app's files, and with them every cover, on update.
      final stamp = [
        _format,
        strings.localeName,
        includeLocal,
        await _library.getSongsStamp(includeLocal: includeLocal),
        _playlistStamp(playlists),
        await _supportPath(),
      ].join('|');
      await _index.update(
        stamp: stamp,
        read: () => readSystemSearchEntries(
          library: _library,
          playlists: playlists,
          includeLocal: includeLocal,
          strings: strings,
          coverFile: (cover) => CoverStore.fetches(cover)
              ? _covers.indexedFile(cover)
              : coverFilePath(cover),
        ),
      );
    } catch (error) {
      _log.w('Could not read the Library for the search: ${error.runtimeType}');
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final subscription in _subscriptions) {
      subscription.close();
    }
  }
}
