import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/album_track_order.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/recent_music.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/audiobooks/audiobook_database.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/audiobooks/audiobook_names.dart';
import 'package:mornye/services/audiobooks/audiobook_progress.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/listening_statistics.dart' show ListeningTrack;
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/radio/radio_database.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:mornye/services/spoken_playables.dart';
import 'package:mornye/services/track_file_resolver.dart';
import 'package:mornye/utils/artist_utils.dart' show splitArtistNames;
import 'package:mornye/utils/file_access.dart' show fileExists;
import 'package:mornye/utils/library_artist_name.dart' show libraryArtistKey;
import 'package:mornye/utils/spoken_time_left.dart';
import 'package:path/path.dart' as p;

part 'media_library_browser_spoken.dart';

/// The songs a media browser item plays, the one to start at, and whether
/// playing it turns shuffle on.
typedef BrowserQueue = ({List<PlayableMedia> items, int index, bool shuffle});

/// The app's cover files as media browsers such as Android Auto load them.
/// A car runs in another process and cannot open the app's files, so it
/// reads them through the Android cover provider, which serves the image
/// files directly in its [folders] as
/// `content://<authority>/<folder name>/<file name>`.
class BrowserCoverProvider {
  const BrowserCoverProvider({
    required this.authority,
    required this.folders,
    this.aliases = const {},
  });

  final String authority;

  /// The folders the provider serves, by the name their URIs start with.
  final Map<String, String> folders;

  /// The other paths the system gives a folder, by the folder's name.
  /// Android reaches one app's files as both `/data/user/0/<package>` and
  /// `/data/data/<package>`, and stored cover paths use either.
  final Map<String, List<String>> aliases;

  static const _channel = MethodChannel('com.zarz.mornye/covers');

  /// This app's cover provider, or null where there is none or it could
  /// not be reached.
  static Future<BrowserCoverProvider?> load() async {
    if (!Platform.isAndroid) return null;
    try {
      final info = await _channel.invokeMapMethod<String, Object?>('provider');
      final authority = info?['authority'];
      final folders = info?['folders'];
      final aliases = info?['aliases'];
      if (authority is! String || folders is! Map) return null;
      return BrowserCoverProvider(
        authority: authority,
        folders: {
          for (final MapEntry(:key, :value) in folders.entries)
            if (key is String && value is String) key: value,
        },
        aliases: {
          if (aliases is Map)
            for (final MapEntry(:key, :value) in aliases.entries)
              if (key is String && value is List)
                key: value.whereType<String>().toList(),
        },
      );
    } on Object {
      return null;
    }
  }

  /// The URI of the cover file [reference] names (an absolute path or a
  /// `file://` URI), the same for every form of one path. Null unless the
  /// file is directly in one of the [folders], as the provider serves
  /// nothing else.
  Uri? uriFor(String? reference) {
    final path = _localPath(reference);
    if (path == null) return null;
    final normalized = p.normalize(path);
    final name = p.basename(normalized);
    if (name.isEmpty || name.startsWith('.')) return null;
    final parent = p.dirname(normalized);
    for (final MapEntry(key: folder, value: directory) in folders.entries) {
      if (p.equals(parent, directory) ||
          (aliases[folder]?.any((alias) => p.equals(parent, alias)) ?? false)) {
        return Uri(
          scheme: 'content',
          host: authority,
          pathSegments: [folder, name],
        );
      }
    }
    return null;
  }

  static String? _localPath(String? reference) {
    if (reference == null || reference.isEmpty) return null;
    if (p.isAbsolute(reference)) return reference;
    final uri = Uri.tryParse(reference);
    if (uri == null || !uri.isScheme('file')) return null;
    try {
      return uri.toFilePath();
    } on UnsupportedError {
      return null;
    }
  }
}

/// One of Home's mixes as a media browser shows and plays it. The [id] stays
/// the same while the mix gathers the same thing.
typedef BrowserMix = ({String id, String title, List<PlayableMedia> songs});

/// The Library as media browsers such as Android Auto show it: tabs for
/// songs, albums, artists and playlists, a search, and the queue each item
/// plays. With something for Home, or radio, podcasts or audiobooks to
/// show, those get the tabs and the Library becomes one. Item ids are
/// `mornye-browse:` URIs, apart from the queue's own ids.
class MediaLibraryBrowser {
  MediaLibraryBrowser({
    required this.library,
    required this.history,
    required this.collections,
    required this.includeLocal,
    required this.strings,
    bool Function()? showsSpoken,
    this.recent,
    RadioDatabase? radio,
    PodcastDatabase? podcasts,
    AudiobookDatabase? audiobooks,
    MediaProgressStore? progress,
    CoverStore? covers,
    Future<BrowserCoverProvider?> Function() coverProvider =
        BrowserCoverProvider.load,
  }) : showsSpoken = showsSpoken ?? (() => false),
       _coverStore = covers,
       _loadCoverProvider = coverProvider {
    _spoken = _SpokenBrowser(
      this,
      radio: radio ?? RadioDatabase.instance,
      podcasts: podcasts ?? PodcastDatabase.instance,
      audiobooks: audiobooks ?? AudiobookDatabase.instance,
      progress: progress ?? MediaProgressStore.instance,
    );
  }

  final LibraryDatabase library;
  final HistoryDatabase history;
  final LibraryCollectionsDatabase collections;

  /// Whether scanned songs belong to the Library, as on the Library tab.
  final bool Function() includeLocal;
  final AppLocalizations Function() strings;

  /// Whether radio, podcasts and audiobooks show, as the app's Radio
  /// destination does.
  final bool Function() showsSpoken;

  /// The music played last, the latest first, for Home.
  final Future<List<RecentMusic>> Function(int limit)? recent;

  /// The mixes the app keeps for its own Home. The app sets it, with or
  /// without its screens open.
  Future<List<BrowserMix>> Function()? mixes;

  /// Notes a station a browser item starts, as the Radio page does. The app
  /// shell sets it; without one the station goes into the recent stations
  /// directly.
  Future<void> Function(RadioStation station)? onStation;

  /// Notes an episode a browser item starts, as the podcast pages do. The
  /// app shell sets it; without one the episode loses its New mark directly.
  Future<void> Function(PodcastEpisode episode)? onEpisode;

  late final _SpokenBrowser _spoken;

  final CoverStore? _coverStore;
  final Future<BrowserCoverProvider?> Function() _loadCoverProvider;
  Future<void>? _coverProviderLoad;
  BrowserCoverProvider? _coverProvider;

  CoverStore get _covers => _coverStore ?? CoverStore.instance;

  static const _scheme = 'mornye-browse';

  /// The most items one list shows. Cars cut long lists short while driving,
  /// and a search reaches the rest.
  static const listLimit = 500;
  static const _itemsPerFolder = 50;

  /// The most items Home's Continue listening shows, so the mixes stay near.
  static const _homeContinueLimit = 10;

  /// The albums the Library shows above its lists, so the lists stay near.
  static const _recentAlbumsLimit = 6;

  static const homeId = '$_scheme:home';
  static const songsId = '$_scheme:songs';
  static const albumsId = '$_scheme:albums';
  static const artistsId = '$_scheme:artists';
  static const playlistsId = '$_scheme:playlists';
  static const shuffleId = '$_scheme:shuffle';

  /// Every loved song from the first, for a request outside the browser.
  static const playLovedId = '$_scheme:play-loved';
  static const lovedId = '$_scheme:loved';
  static const libraryId = '$_scheme:library';
  static const radioId = '$_scheme:radio';
  static const podcastsId = '$_scheme:podcasts';
  static const audiobooksId = '$_scheme:audiobooks';

  /// Extras for [AudioServiceConfig.androidBrowsableRootExtras]: searchable,
  /// with items in lists unless a folder asks for a grid.
  static const rootExtras = <String, dynamic>{
    'android.media.browse.SEARCH_SUPPORTED': true,
    AndroidContentStyle.supportedKey: true,
    AndroidContentStyle.browsableHintKey: AndroidContentStyle.listItemHintValue,
    AndroidContentStyle.playableHintKey: AndroidContentStyle.listItemHintValue,
  };

  static const _gridChildren = <String, dynamic>{
    AndroidContentStyle.browsableHintKey: AndroidContentStyle.gridItemHintValue,
  };
  static const _listChildren = <String, dynamic>{
    AndroidContentStyle.browsableHintKey: AndroidContentStyle.listItemHintValue,
  };
  static const _gridPlayable = <String, dynamic>{
    AndroidContentStyle.playableHintKey: AndroidContentStyle.gridItemHintValue,
  };
  static const _groupTitleKey =
      'android.media.browse.CONTENT_STYLE_GROUP_TITLE_HINT';

  // Keys of androidx.media.utils.MediaConstants and MediaDescriptionCompat.
  static const _singleItemKey =
      'android.media.browse.CONTENT_STYLE_SINGLE_ITEM_HINT';
  static const _explicitKey = 'android.media.IS_EXPLICIT';
  static const _downloadKey = 'android.media.extra.DOWNLOAD_STATUS';
  static const _downloaded = 2;

  /// The white icon of a tab, a drawable `notification_keep.xml` keeps.
  /// Debug builds install under their own package name.
  static Uri _tabIcon(String name) => Uri.parse(
    'android.resource://com.zarz.mornye${kDebugMode ? '.debug' : ''}'
    '/drawable/ic_browse_$name',
  );

  static bool isBrowserId(String id) => id.startsWith('$_scheme:');

  static String _id(String path, Map<String, String> query) => Uri(
    scheme: _scheme,
    path: path,
    queryParameters: query.isEmpty ? null : query,
  ).toString();

  /// The id of one song, album, artist or playlist for a search outside the
  /// app. It holds what [found] and [queueFor] need, and the title to search
  /// for once the item is gone.
  static String searchId(LibrarySearchHit hit) => switch (hit.kind) {
    LibrarySearchKind.songs => _id('song', {
      'source': hit.source,
      'id': hit.id,
      'name': hit.title,
    }),
    LibrarySearchKind.albums => _id('album', {
      'source': hit.source,
      'key': hit.id,
      'name': hit.title,
      'artist': hit.artist,
    }),
    LibrarySearchKind.artists => _id('artist', {'name': hit.title}),
    LibrarySearchKind.playlists => _id('playlist', {
      'id': hit.id,
      'name': hit.title,
    }),
  };

  /// What a [searchId] names, whether or not the Library still has it.
  static LibrarySearchHit? parseSearchId(String id) {
    final uri = _parse(id);
    final kind = switch (uri?.path) {
      'song' => LibrarySearchKind.songs,
      'album' => LibrarySearchKind.albums,
      'artist' => LibrarySearchKind.artists,
      'playlist' => LibrarySearchKind.playlists,
      _ => null,
    };
    if (uri == null || kind == null) return null;
    final query = uri.queryParameters;
    final title = query['name'] ?? '';
    return LibrarySearchHit(
      kind: kind,
      id: query[kind == LibrarySearchKind.albums ? 'key' : 'id'] ?? title,
      title: title,
      artist: query['artist'] ?? '',
      source: query['source'] ?? '',
    );
  }

  static Uri? _parse(String id) {
    final uri = Uri.tryParse(id);
    return uri?.scheme == _scheme ? uri : null;
  }

  Future<List<MediaItem>> children(
    String parentId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentId == AudioService.browsableRootId) {
      // The tabs have no artwork; the lists opened from them next do.
      unawaited(_prepareCovers());
      return _tabs();
    }
    await _prepareCovers();
    final uri = _parse(parentId);
    if (uri == null) return const [];
    final query = Map.of(uri.queryParameters);
    final folderOffset = query.remove('offset');
    final offset = int.tryParse(folderOffset ?? '0');
    if (offset == null || offset < 0) return const [];
    final folderId = folderOffset == null ? parentId : _id(uri.path, query);
    final page = options?['android.media.browse.extra.PAGE'];
    final size = options?['android.media.browse.extra.PAGE_SIZE'];
    final paged = page is int && page >= 0 && size is int && size > 0;
    final hostPages = paged && folderOffset == null;
    final hostStart = hostPages ? page * size : 0;
    final songs = uri.path == 'songs';
    // Shuffle occupies the first position of a host-paged Songs list.
    // Folder offsets count actual songs so saved folder IDs keep working.
    final shuffle = songs && offset == 0 && hostStart == 0;
    final start = hostPages && hostStart > 0
        ? hostStart - (songs ? 1 : 0)
        : offset;
    final albums = uri.path == 'albums' || uri.path == 'artist';
    if ((songs || albums) && start >= listLimit) return const [];
    final requested = hostPages ? size - (shuffle ? 1 : 0) : _itemsPerFolder;
    final count = min(requested, _itemsPerFolder);
    final items = switch (uri.path) {
      'home' => await _homeItems(),
      'library' => await _libraryItems(),
      'radio' => await _spoken.stationItems(),
      'podcasts' => await _spoken.podcastItems(),
      'show' => await _spoken.episodeItems(query['id'] ?? ''),
      'audiobooks' => await _spoken.bookItems(),
      'songs' => _trackItems(
        songsId,
        await _firstLibrarySongs(min(start + count + 1, listLimit)),
      ),
      'albums' || 'artist' => await _albumItems(
        artist: uri.path == 'artist' ? query['name'] ?? '' : null,
        offset: start,
        limit: min(count + 1, listLimit - start),
      ),
      'artists' => await _artistItems(),
      'playlists' => await _playlistItems(),
      'album' => _trackItems(folderId, await _albumSongs(query)),
      'loved' => _trackItems(folderId, await _lovedSongs()),
      'playlist' => _trackItems(
        folderId,
        await _playlistSongs(query['id'] ?? ''),
      ),
      _ => const <MediaItem>[],
    };
    // Album queries already start at the requested offset in the database.
    final skip = albums ? 0 : start;
    if (skip >= items.length) return const [];
    final length = min(count, items.length - skip);
    final children = [
      if (shuffle) _shuffleItem(),
      ...await _markDownloads(items.sublist(skip, skip + length)),
      if (skip + length < items.length &&
          (!hostPages || requested > _itemsPerFolder))
        MediaItem(
          id: _id(uri.path, {...query, 'offset': '${start + length}'}),
          title: strings().librarySearchShowMore,
          playable: false,
        ),
    ];
    // A continuation folder can itself be opened by a host that requests
    // pages. Its page numbers start at zero inside this folder.
    if (!paged || hostPages) return children;
    final from = min(page * size, children.length);
    return children.sublist(from, min(from + size, children.length));
  }

  /// Home, the Library, Radio and Podcasts, each only with something in it
  /// apart from the Library: cars show at most four tabs. The Library's own
  /// lists are the tabs while it is alone.
  Future<List<MediaItem>> _tabs() async {
    final (home, spoken) = await (_hasHome(), _spoken.tabs()).wait;
    if (!home && spoken.isEmpty) return _libraryTabs(icons: true);
    final l10n = strings();
    return [
      if (home)
        MediaItem(
          id: homeId,
          title: l10n.navHome,
          artUri: _tabIcon('home'),
          playable: false,
          extras: _gridPlayable,
        ),
      MediaItem(
        id: libraryId,
        title: l10n.navLibrary,
        artUri: _tabIcon('library'),
        playable: false,
        extras: _listChildren,
      ),
      ...spoken,
    ];
  }

  /// The Library's lists. The white [icons] are for tabs only: in a list
  /// they would be artwork, white on a light screen.
  List<MediaItem> _libraryTabs({bool icons = false}) {
    final l10n = strings();
    Uri? icon(String name) => icons ? _tabIcon(name) : null;
    return [
      MediaItem(
        id: songsId,
        title: l10n.searchSongs,
        artUri: icon('songs'),
        playable: false,
      ),
      MediaItem(
        id: albumsId,
        title: l10n.searchAlbums,
        artUri: icon('albums'),
        playable: false,
        extras: _gridChildren,
      ),
      MediaItem(
        id: artistsId,
        title: l10n.searchArtists,
        artUri: icon('artists'),
        playable: false,
      ),
      MediaItem(
        id: playlistsId,
        title: l10n.searchPlaylists,
        artUri: icon('playlists'),
        playable: false,
      ),
    ];
  }

  /// The albums with the newest songs, then the Library's lists. The tab asks
  /// for a list, so only the albums name their grid, while one has a cover.
  Future<List<MediaItem>> _libraryItems() async {
    final albums = await _orNone(
      () =>
          _albumItems(offset: 0, limit: _recentAlbumsLimit, sortMode: 'latest'),
    );
    if (albums.isEmpty) return _libraryTabs();
    final l10n = strings();
    final covers = albums.any((album) => album.artUri != null);
    return [
      for (final album in albums)
        album.copyWith(
          extras: {
            ...?_group(l10n.homeRecentlyAdded),
            if (covers) _singleItemKey: AndroidContentStyle.gridItemHintValue,
          },
        ),
      for (final list in _libraryTabs())
        list.copyWith(extras: {...?list.extras, ...?_group(l10n.navLibrary)}),
    ];
  }

  // Home.

  /// What [load] finds; nothing after an error, so one part of Home never
  /// takes the others or the tabs with it.
  static Future<List<T>> _orNone<T>(Future<List<T>> Function()? load) async {
    try {
      return await load?.call() ?? const [];
    } on Object {
      return const [];
    }
  }

  Future<List<RecentMusic>> _recentMusic() =>
      _orNone(() async => await recent?.call(_homeContinueLimit) ?? const []);

  Future<List<BrowserMix>> _homeMixes() async => [
    for (final mix in await _orNone(mixes))
      if (_playable(mix.songs) case final songs when songs.isNotEmpty)
        (id: mix.id, title: mix.title, songs: songs),
  ];

  Future<bool> _hasHome() async =>
      (await _orNone(_spoken.continueItems)).isNotEmpty ||
      (await _recentMusic()).isNotEmpty ||
      (await _homeMixes()).isNotEmpty;

  /// What was playing lately, music and spoken items by turns as only the
  /// spoken ones tell when, then the mixes.
  Future<List<MediaItem>> _homeItems() async {
    final (music, spoken, mixes) = await (
      _recentMusic(),
      _orNone(_spoken.continueItems),
      _homeMixes(),
    ).wait;
    final group = strings().homeContinueListening;
    final songs = [for (final item in music) _recentItem(item, group)];
    return [
      ...[
        for (var i = 0; i < max(songs.length, spoken.length); i++) ...[
          if (i < songs.length) songs[i],
          if (i < spoken.length) spoken[i],
        ],
      ].take(_homeContinueLimit),
      ..._mixItems(mixes),
    ];
  }

  MediaItem _recentItem(RecentMusic music, String group) => MediaItem(
    id: music.id,
    title: music.title.isEmpty ? strings().unknownTitle : music.title,
    artist: music.artist.isEmpty ? null : music.artist,
    artUri: _coverOf(
      music.source,
      CoverStore.fetches(music.cover) ? music.cover : null,
      music.cover,
    ),
    extras: _group(group),
  );

  /// The mixes, each with the cover of a song no mix before it shows. They
  /// are a list while none has a cover.
  List<MediaItem> _mixItems(List<BrowserMix> mixes) {
    final l10n = strings();
    final covers = <Uri>{};
    Uri? cover(List<PlayableMedia> songs) {
      Uri? first;
      for (final song in songs) {
        final art = _songArt(song);
        if (art == null) continue;
        if (covers.add(art)) return art;
        first ??= art;
      }
      return first;
    }

    final art = [for (final mix in mixes) cover(mix.songs)];
    return [
      for (final (index, mix) in mixes.indexed)
        MediaItem(
          id: _id('mix', {'id': mix.id}),
          title: mix.title,
          artist: l10n.tracksCount(mix.songs.length),
          artUri: art[index],
          extras: {
            ...?_group(l10n.homeMixesForYou),
            if (covers.isEmpty)
              _singleItemKey: AndroidContentStyle.listItemHintValue,
          },
        ),
    ];
  }

  /// Marks the songs among [items] that the app downloaded.
  Future<List<MediaItem>> _markDownloads(List<MediaItem> items) async {
    final paths = [for (final item in items) _trackPath(item.id)];
    if (paths.nonNulls.isEmpty) return items;
    final Map<String, Object?> downloads;
    try {
      downloads = await history.findByFilePaths(paths.nonNulls);
    } on Object {
      return items;
    }
    return [
      for (final (index, item) in items.indexed)
        downloads.containsKey(paths[index])
            ? item.copyWith(
                extras: {...?item.extras, _downloadKey: _downloaded},
              )
            : item,
    ];
  }

  static String? _trackPath(String id) {
    final uri = _parse(id);
    return uri?.path == 'track' ? uri!.queryParameters['path'] : null;
  }

  MediaItem _shuffleItem() =>
      MediaItem(id: shuffleId, title: strings().nowPlayingShuffleLibrary);

  /// Finds the cover provider and reads which network covers are stored,
  /// so the items built next can show the app's cover files. Only a found
  /// provider is kept: without one, as after an error, those items show no
  /// local covers and the next browse looks again.
  Future<void> _prepareCovers() async {
    if (_coverProvider == null) {
      final load = _coverProviderLoad ??= _findCoverProvider();
      await load;
      if (identical(_coverProviderLoad, load)) _coverProviderLoad = null;
    }
    if (_coverProvider != null) await _covers.warmUp();
  }

  Future<void> _findCoverProvider() async {
    try {
      _coverProvider = await _loadCoverProvider();
    } on Object {
      _coverProvider = null;
    }
  }

  /// Artwork a car can load: a web cover as it is, and a cover file of the
  /// app's own (a `network://` cover as the file the store keeps for it)
  /// through the cover provider. Without the provider local covers are
  /// left out; the playing song keeps its artwork either way. Loopback URLs
  /// older builds stored in collections and temporary files are left out.
  Uri? _browserArt(String? art) {
    if (art == null || durableCoverReference(art) == null) return null;
    if (art.startsWith('http')) return Uri.tryParse(art);
    return _coverProvider?.uriFor(
      CoverStore.fetches(art) ? _covers.indexedFile(art) : art,
    );
  }

  /// [_browserArt] for a song: the stored cover a network song shows when
  /// it plays (see [CoverStore.songCover]), else its artwork.
  Uri? _songArt(PlayableMedia media) =>
      _coverOf(media.source, media.coverReference, media.artUri);

  /// The stored cover of the song [source], whose network cover is
  /// [reference], else [art].
  Uri? _coverOf(String source, String? reference, String? art) =>
      _coverProvider?.uriFor(_covers.songCover(source, reference)?.path) ??
      _browserArt(art);

  static Map<String, dynamic>? _group(String? title) =>
      title == null ? null : {_groupTitleKey: title};

  List<MediaItem> _trackItems(
    String parentId,
    List<PlayableMedia> songs, {
    String? group,
  }) => [
    for (final media in songs)
      MediaItem(
        id: _id('track', {'parent': parentId, 'path': media.source}),
        title: media.title.isEmpty ? strings().unknownTitle : media.title,
        artist: media.artist.isEmpty ? null : media.artist,
        album: media.album.isEmpty ? null : media.album,
        duration: media.duration,
        artUri: _songArt(media),
        extras: {...?_group(group), if (media.explicit) _explicitKey: 1},
      ),
  ];

  MediaItem _albumItem({
    required String source,
    required String name,
    required String artist,
    String? key,
    String? cover,
    String? group,
  }) => MediaItem(
    id: _id('album', {
      'source': source,
      'key': ?key,
      'name': name,
      'artist': artist,
    }),
    title: name.isEmpty ? strings().unknownTitle : name,
    artist: artist.isEmpty ? null : artist,
    artUri: _browserArt(cover),
    playable: false,
    extras: _group(group),
  );

  MediaItem _artistItem(String name, {String? cover, String? group}) =>
      MediaItem(
        id: _id('artist', {'name': name}),
        title: name,
        artUri: _browserArt(cover),
        playable: false,
        extras: {..._gridChildren, ...?_group(group)},
      );

  MediaItem _playlistItem(
    ({String id, String name, int trackCount, String? coverUrl}) playlist, {
    String? group,
  }) => MediaItem(
    id: _id('playlist', {'id': playlist.id}),
    title: playlist.name,
    artUri: _browserArt(playlist.coverUrl),
    playable: false,
    extras: _group(group),
  );

  Future<List<MediaItem>> _albumItems({
    String? artist,
    required int offset,
    required int limit,
    String sortMode = 'a-z',
  }) async {
    final page = await library.getQueueAlbumPageResult(
      QueueLibraryDbQuery(
        includeSingleTrackAlbums: true,
        albumArtist: artist,
        offset: offset,
        limit: limit,
        sortMode: sortMode,
        includeLocal: includeLocal(),
      ),
    );
    return [
      for (final row in page.rows)
        _albumItem(
          source: row['queue_source'] as String? ?? '',
          key: row['album_key'] as String?,
          name: row['album_name'] as String? ?? '',
          artist: row['artist_name'] as String? ?? '',
          cover: _rowCover(row),
        ),
    ];
  }

  /// The cover of an album or artist row: the cover file of scanned songs,
  /// else the web cover of downloaded ones.
  static String? _rowCover(Map<String, dynamic> row) =>
      row['cover_path'] as String? ?? row['cover_url'] as String?;

  Future<List<MediaItem>> _artistItems() async {
    final rows = await library.getQueueArtistPage(
      QueueLibraryDbQuery(limit: listLimit, includeLocal: includeLocal()),
    );
    return [
      for (final row in rows)
        if ((row['artist_name'] as String? ?? '').isNotEmpty)
          _artistItem(row['artist_name'] as String, cover: _rowCover(row)),
    ];
  }

  Future<List<MediaItem>> _playlistItems() async => [
    MediaItem(id: lovedId, title: strings().collectionLoved, playable: false),
    for (final playlist in await collections.loadPlaylistSummaries())
      if (playlist.trackCount > 0) _playlistItem(playlist),
  ];

  /// Songs that play in the built-in player: those with a file or a CUE
  /// sheet track.
  static List<PlayableMedia> _playable(Iterable<PlayableMedia> songs) => [
    for (final media in songs)
      if (media.source.trim().isNotEmpty) media,
  ];

  /// Every Library song in Library order, downloads and enabled scanned
  /// sources alike.
  Future<List<PlayableMedia>> librarySongs() => library.readPlaybackTracks(
    QueueLibraryDbQuery(includeLocal: includeLocal()),
    playableFromQueueRow,
  );

  /// Browsing a folder only needs a short prefix, even in a large Library.
  Future<List<PlayableMedia>> _firstLibrarySongs(int limit) async {
    final songs = <PlayableMedia>[];
    QueueLibraryDbCursor? cursor;
    for (var offset = 0; ; offset += limit) {
      final page = await library.getQueueTrackPageResult(
        QueueLibraryDbQuery(
          includeLocal: includeLocal(),
          limit: limit,
          offset: offset,
          playbackOnly: true,
          cursor: cursor,
        ),
      );
      for (final row in page.rows) {
        final item = row['item'] as Map<String, dynamic>;
        final media = switch (row['source']) {
          'local' => playableFromLocal(LocalLibraryItem.fromJson(item)),
          'downloaded' => playableFromHistory(
            DownloadHistoryItem.fromJson(item),
          ),
          _ => null,
        };
        if (media == null || media.source.trim().isEmpty) continue;
        songs.add(media);
        if (songs.length == limit) return songs;
      }
      if (page.rows.length < limit) break;
      cursor = page.nextCursor;
    }
    return songs;
  }

  Future<List<PlayableMedia>> _albumSongs(Map<String, String> album) async {
    if (album['source'] == 'local') {
      final rows = await library.getQueueLocalAlbumTracksByKey(
        album['key'] ?? '',
      );
      return _playable(
        AlbumTrackOrder(
          rows.map(LocalLibraryItem.fromJson),
          discNumber: (track) => track.discNumber,
          trackNumber: (track) => track.trackNumber,
          trackName: (track) => track.trackName,
        ).tracks.map(playableFromLocal),
      );
    }
    final rows = await history.getAlbumTracks(
      album['name'] ?? '',
      album['artist'] ?? '',
    );
    return _playable(
      AlbumTrackOrder(
        rows.map(DownloadHistoryItem.fromJson),
        discNumber: (track) => track.discNumber,
        trackNumber: (track) => track.trackNumber,
        trackName: (track) => track.trackName,
      ).tracks.map(playableFromHistory),
    );
  }

  /// An artist's albums one after another, each in album order.
  Future<List<PlayableMedia>> _artistSongs(String name) async {
    final page = await library.getQueueAlbumPageResult(
      QueueLibraryDbQuery(
        includeSingleTrackAlbums: true,
        albumArtist: name,
        limit: listLimit,
        sortMode: 'a-z',
        includeLocal: includeLocal(),
      ),
    );
    final albums = await Future.wait([
      for (final row in page.rows)
        _albumSongs({
          'source': row['queue_source'] as String? ?? '',
          'key': row['album_key'] as String? ?? '',
          'name': row['album_name'] as String? ?? '',
          'artist': row['artist_name'] as String? ?? '',
        }),
    ]);
    return [for (final songs in albums) ...songs];
  }

  Future<List<PlayableMedia>> _collectionSongs(List<Track> tracks) async {
    final (:paths, missingHistoryIds: _) = await resolveTrackFiles(
      tracks,
      library: library,
      history: history,
      includeLocal: includeLocal(),
    );
    return _playable([
      for (var i = 0; i < tracks.length; i++)
        if (paths[i] case final path?) playableFromTrack(tracks[i], path),
    ]);
  }

  Future<List<PlayableMedia>> _lovedSongs() async =>
      _collectionSongs(await collections.loadLovedTracks(limit: listLimit));

  Future<List<PlayableMedia>> _playlistSongs(String id) async =>
      _collectionSongs(
        await collections.loadPlaylistTracks(id, limit: listLimit),
      );

  /// The Library's own copy of a song played on another device.
  Future<PlayableMedia?> songNamed(String title, String artist) async {
    final name = title.trim().toLowerCase();
    if (name.isEmpty) return null;
    Set<String> credits(String artists) => {
      for (final credit in splitArtistNames(artists)) credit.toLowerCase(),
    };
    final wanted = credits(artist);
    for (final song in await _searchSongs(title.trim())) {
      if (song.title.trim().toLowerCase() != name) continue;
      if (wanted.isEmpty ||
          credits(song.artist).intersection(wanted).isNotEmpty) {
        return song;
      }
    }
    return null;
  }

  Future<List<PlayableMedia>> _searchSongs(String query) async {
    final hits = await library.searchLibrary(
      query: query,
      kind: LibrarySearchKind.songs,
      includeLocal: includeLocal(),
    );
    final songs = await Future.wait([
      for (final hit in hits)
        hit.source == 'local'
            ? library
                  .getById(hit.id)
                  .then(
                    (row) => row == null
                        ? null
                        : playableFromLocal(LocalLibraryItem.fromJson(row)),
                  )
            : history
                  .getById(hit.id)
                  .then(
                    (row) => row == null
                        ? null
                        : playableFromHistory(
                            DownloadHistoryItem.fromJson(row),
                          ),
                  ),
    ]);
    return _playable(songs.nonNulls);
  }

  Future<List<({String id, String name, int trackCount, String? coverUrl})>>
  _searchPlaylists(String query) async {
    final search = LibrarySearchQuery(query);
    return [
      for (final playlist in await collections.loadPlaylistSummaries())
        if (playlist.trackCount > 0 && search.matches(playlist.name)) playlist,
    ];
  }

  Future<List<MediaItem>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    await _prepareCovers();
    final l10n = strings();
    final (songs, albums, artists, playlists, spoken) = await (
      _searchSongs(text),
      library.searchLibrary(
        query: text,
        kind: LibrarySearchKind.albums,
        includeLocal: includeLocal(),
        limit: 20,
      ),
      library.searchLibrary(
        query: text,
        kind: LibrarySearchKind.artists,
        includeLocal: includeLocal(),
        limit: 20,
      ),
      _searchPlaylists(text),
      _spoken.search(text),
    ).wait;
    return [
      ...await _markDownloads(
        _trackItems(_id('search', {'q': text}), songs, group: l10n.searchSongs),
      ),
      for (final hit in albums)
        _albumItem(
          source: hit.source,
          key: hit.id,
          name: hit.title,
          artist: hit.artist,
          cover: hit.cover,
          group: l10n.searchAlbums,
        ),
      for (final hit in artists)
        _artistItem(hit.title, cover: hit.cover, group: l10n.searchArtists),
      for (final playlist in playlists)
        _playlistItem(playlist, group: l10n.searchPlaylists),
      ...spoken,
    ];
  }

  /// The album, artist or playlist a [searchId] names, with an album's
  /// cover; null once the Library no longer has it.
  Future<LibrarySearchHit?> found(String id) async {
    final hit = parseSearchId(id);
    switch (hit?.kind) {
      case LibrarySearchKind.albums:
        final local = hit!.source == 'local';
        if (local && !includeLocal()) return null;
        final rows = local
            ? await library.getQueueLocalAlbumTracksByKey(hit.id)
            : await history.getAlbumTracks(hit.title, hit.artist);
        if (rows.isEmpty) return null;
        return LibrarySearchHit(
          kind: hit.kind,
          id: hit.id,
          title: hit.title,
          artist: hit.artist,
          source: hit.source,
          cover: [
            for (final row in rows) ?row[local ? 'coverPath' : 'coverUrl'],
          ].whereType<String>().firstOrNull,
          trackCount: rows.length,
        );
      case LibrarySearchKind.artists:
        final key = libraryArtistKey(hit!.title);
        final artists = await library.getQueueArtistPage(
          QueueLibraryDbQuery(
            searchQuery: hit.title,
            limit: listLimit,
            includeLocal: includeLocal(),
            artistGrouping: LibraryArtistGrouping.album,
          ),
        );
        return artists.any((row) => row['artist_key'] == key) ? hit : null;
      case LibrarySearchKind.playlists:
        final playlists = await collections.loadPlaylistSummaries();
        return playlists.any((row) => row.id == hit!.id) ? hit : null;
      case LibrarySearchKind.songs || null:
        return null;
    }
  }

  /// One song by its row, or null when it is gone or cannot be played.
  Future<PlayableMedia?> _song(String source, String id) async {
    if (source == 'local') {
      if (!includeLocal()) return null;
      final row = await library.getById(id);
      if (row == null) return null;
      return _playable([
        playableFromLocal(LocalLibraryItem.fromJson(row)),
      ]).firstOrNull;
    }
    final row = await history.getById(id);
    if (row == null) return null;
    return _playable([
      playableFromHistory(DownloadHistoryItem.fromJson(row)),
    ]).firstOrNull;
  }

  /// What the songs [played] last belong to: their albums, each once, or the
  /// song itself where the Library has no other of its album. Songs outside
  /// the Library are left out.
  Future<List<RecentMusic>> recentOf(
    Iterable<ListeningTrack> played, {
    required int limit,
  }) async {
    final paths = [for (final track in played) track.key];
    if (paths.isEmpty) return const [];
    final downloads = await history.findByFilePaths(paths);
    final ids = includeLocal()
        ? await library.getPhysicalFileIdsByPath([
            for (final path in paths)
              if (!downloads.containsKey(path)) path,
          ])
        : const <String, String>{};
    final seen = <String>{};
    final wholes = <String, bool>{};
    final recent = <RecentMusic>[];
    for (final path in paths) {
      if (recent.length == limit) break;
      final download = downloads[path];
      final row = download == null
          ? await library.getById(ids[path] ?? '')
          : null;
      if (download == null && row == null) continue;
      final source = download == null ? 'local' : 'downloaded';
      final local = row == null ? null : LocalLibraryItem.fromJson(row);
      final song = local == null
          ? playableFromHistory(DownloadHistoryItem.fromJson(download!))
          : playableFromLocal(local);
      final artist = switch (song.albumArtist) {
        final String name when name.isNotEmpty => name,
        _ => song.artist,
      };
      final album = {
        'source': source,
        'key': local?.albumKey ?? '',
        'name': song.album,
        'artist': artist,
      };
      final albumId = _id('album', album);
      if (seen.contains(albumId)) continue;
      final whole =
          song.album.isNotEmpty &&
          (wholes[albumId] ??= (await _albumSongs(album)).length > 1);
      final id = whole
          ? albumId
          : _id('song', {'source': source, 'id': song.id, 'name': song.title});
      if (!seen.add(id)) continue;
      recent.add((
        id: id,
        album: whole,
        title: whole ? song.album : song.title,
        artist: whole ? artist : song.artist,
        source: song.source,
        cover: song.artUri,
      ));
    }
    return recent;
  }

  /// The queue a browser item plays: the songs of the folder a song was
  /// chosen from, starting at that song, a whole album or mix, the whole
  /// Library shuffled, or a station, episode or audiobook as the app's own
  /// pages play it.
  Future<BrowserQueue?> queueFor(String mediaId) async {
    final uri = _parse(mediaId);
    if (uri == null) return null;
    if (uri.path case 'station' || 'episode' || 'book') {
      return _spoken.queueFor(uri);
    }
    if (uri.path == 'shuffle') return _shuffled(await librarySongs());
    if (uri.path == 'play-loved') {
      final songs = await _lovedSongs();
      return songs.isEmpty ? null : (items: songs, index: 0, shuffle: false);
    }
    if (uri.path == 'song') {
      final query = uri.queryParameters;
      final song = await _song(query['source'] ?? '', query['id'] ?? '');
      return song == null ? null : (items: [song], index: 0, shuffle: false);
    }
    if (uri.path == 'mix') {
      final id = uri.queryParameters['id'];
      final mix = (await _homeMixes()).where((mix) => mix.id == id).firstOrNull;
      return mix == null ? null : (items: mix.songs, index: 0, shuffle: false);
    }
    if (uri.path == 'album') {
      final songs = await _albumSongs(uri.queryParameters);
      return songs.isEmpty ? null : (items: songs, index: 0, shuffle: false);
    }
    if (uri.path != 'track') return null;
    final parent = _parse(uri.queryParameters['parent'] ?? '');
    final path = uri.queryParameters['path'] ?? '';
    if (parent == null || path.isEmpty) return null;
    final query = parent.queryParameters;
    final songs = switch (parent.path) {
      'songs' => await librarySongs(),
      'album' => await _albumSongs(query),
      'loved' => await _lovedSongs(),
      'playlist' => await _playlistSongs(query['id'] ?? ''),
      'search' => await _searchSongs(query['q'] ?? ''),
      _ => const <PlayableMedia>[],
    };
    final index = songs.indexWhere((media) => media.source == path);
    return index < 0 ? null : (items: songs, index: index, shuffle: false);
  }

  static BrowserQueue? _shuffled(List<PlayableMedia> songs) => songs.isEmpty
      ? null
      : (items: songs, index: Random().nextInt(songs.length), shuffle: true);

  /// What a spoken request such as "play Blue on Mornye" plays: matching
  /// songs, else the first matching album, artist or playlist, else a
  /// station, audiobook or show. [extras] can name the kind asked for
  /// first. An empty request shuffles the Library.
  Future<BrowserQueue?> queueForSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final text = query.trim();
    if (text.isEmpty) return _shuffled(await librarySongs());
    Future<List<PlayableMedia>> album() async {
      final hits = await library.searchLibrary(
        query: text,
        kind: LibrarySearchKind.albums,
        includeLocal: includeLocal(),
        limit: 1,
      );
      if (hits.isEmpty) return const [];
      final hit = hits.first;
      return _albumSongs({
        'source': hit.source,
        'key': hit.id,
        'name': hit.title,
        'artist': hit.artist,
      });
    }

    Future<List<PlayableMedia>> artist() async {
      final hits = await library.searchLibrary(
        query: text,
        kind: LibrarySearchKind.artists,
        includeLocal: includeLocal(),
        limit: 1,
      );
      return hits.isEmpty ? const [] : _artistSongs(hits.first.title);
    }

    Future<List<PlayableMedia>> playlist() async {
      final matches = await _searchPlaylists(text);
      return matches.isEmpty ? const [] : _playlistSongs(matches.first.id);
    }

    final focus = extras?['android.intent.extra.focus']?.toString() ?? '';
    final order = [
      if (focus.endsWith('/album')) album,
      if (focus.endsWith('/artist')) artist,
      if (focus.endsWith('/playlist')) playlist,
      () => _searchSongs(text),
      album,
      artist,
      playlist,
    ];
    for (final find in order) {
      final songs = await find();
      if (songs.isNotEmpty) return (items: songs, index: 0, shuffle: false);
    }
    return _spoken.queueForSearch(text);
  }
}
