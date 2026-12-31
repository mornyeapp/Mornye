import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/services/artist_snapshot_store.dart';
import 'package:mornye/services/connectivity_monitor.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart'
    show ExtensionArtistScreen, ExtensionAlbumScreen;
import 'package:mornye/screens/tv/tv_collection.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/sqlite_helpers.dart' show libraryAlbumKey;
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/album_track_metadata.dart'
    show catalogAlbumResults, metadataSearchKey;
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/album_related_shelves.dart'
    show libraryAlbumPage;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart' show tvRoom;
import 'package:mornye/widgets/tv_focus_traversal.dart';
import 'package:mornye/widgets/tv_navigation.dart';

final _log = AppLogger('ClickableMetadata');

Route<dynamic>? _topRoute(NavigatorState navigator) {
  Route<dynamic>? top;
  // Read the top route without popping anything or subscribing a whole tab.
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// A lookup may outlive the tap, including when a menu uses the root
/// navigator's context. One tap owns the next source sheet or detail page.
class MetadataNavigation {
  MetadataNavigation._(this._context, this._target, this._root, this._tab)
    : _page = _topRoute(_root),
      _tabPage = _tab == null
          ? null
          : ShellNavigationService.visibleTabPage(_tab);

  static final _pending = Expando<MetadataNavigation>('metadata navigation');
  final BuildContext _context;
  final Object _target;
  final NavigatorState _root;
  final Route<dynamic>? _page;
  final NavigatorState? _tab;
  final Route<dynamic>? _tabPage;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _loading;
  Completer<Null>? _interrupted;

  bool get active =>
      _context.mounted &&
      _pending[_root] == this &&
      _page?.isCurrent != false &&
      _tab == ShellNavigationService.activeTabNavigator() &&
      _tabPage?.isCurrent != false;

  static Future<void> run(
    BuildContext context,
    Future<void> Function(MetadataNavigation) open, {
    required Object target,
  }) async {
    final root = Navigator.of(context, rootNavigator: true);
    final previous = _pending[root];
    if (previous != null && previous._target == target && previous.active) {
      return;
    }
    previous?._stopWaiting();
    final tap = MetadataNavigation._(
      context,
      target,
      root,
      ShellNavigationService.activeTabNavigator(),
    );
    _pending[root] = tap;
    try {
      await open(tap);
    } finally {
      if (_pending[root] == tap) _pending[root] = null;
      tap._stopWaiting();
    }
  }

  /// Let the caller release a temporary Library subscription in its finally
  /// block, even when the provider itself has not finished scanning.
  Future<T?> waitFor<T>(Future<T> read) {
    final interrupted = _interrupted ??= Completer<Null>();
    return Future.any<T?>([read, interrupted.future]);
  }

  void _stopWaiting() {
    _interrupted?.complete();
    _interrupted = null;
    _hideLoading();
  }

  void _showLoading(String message) {
    final notice = _loading = _showLoadingSnackBar(_context, message);
    notice.closed.then((_) {
      if (_loading == notice) _loading = null;
    });
  }

  void _hideLoading() {
    final notice = _loading;
    _loading = null;
    if (notice != null && _context.mounted) closeAppSnackBar(_context, notice);
  }
}

class _MetadataSearchResult {
  final String providerId;
  final List<Map<String, dynamic>> items;

  const _MetadataSearchResult({required this.providerId, required this.items});
}

Future<_MetadataSearchResult?> _searchMetadataProviders(
  BuildContext context,
  MetadataNavigation tap,
  String query, {
  required String filter,
  String? albumArtist,
  int limit = 5,
  String? sourceProviderId,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final state = container.read(extensionProvider);
  final providerIds = _lookupProviders(context, sourceProviderId);
  final byId = {
    for (final extension in state.extensions) extension.id: extension,
  };
  final withArtist = albumArtist?.isNotEmpty == true;
  final queries = [if (withArtist) '$query $albumArtist', query];
  final title = filter == 'album' ? metadataSearchKey(query) : '';

  for (final providerId in providerIds) {
    try {
      // Each catalog declares its own filter IDs, even for the same kind.
      final filterId =
          byId[providerId]?.searchBehavior?.filterIdForKind(filter) ?? filter;
      for (final term in queries) {
        if (!tap.active) return null;
        final results = await PlatformBridge.customSearchWithExtension(
          providerId,
          term,
          options: {'filter': filterId, 'limit': limit},
        );
        if (!tap.active) return null;
        final items = filter == 'album'
            ? catalogAlbumResults(
                    results,
                    artist: albumArtist,
                    requireArtist: withArtist && term == query,
                  )
                  .where((item) {
                    final name = metadataSearchKey(item['name']);
                    return title.isEmpty || _nameMatchScore(title, name) >= 0.5;
                  })
                  .toList(growable: false)
            : results;
        if (items.isNotEmpty) {
          return _MetadataSearchResult(providerId: providerId, items: items);
        }
      }
    } catch (e) {
      _log.w(
        'Metadata lookup failed for provider "$providerId", filter=$filter: $e',
      );
    }
  }

  return null;
}

/// [metadataLookupOrder] for the extensions installed now.
List<String> _lookupProviders(BuildContext context, String? sourceProviderId) {
  final container = ProviderScope.containerOf(context, listen: false);
  return metadataLookupOrder(
    extensionState: container.read(extensionProvider),
    allMetadataProviders: container
        .read(extensionProvider.notifier)
        .getAllMetadataProviders(),
    sourceProviderId: sourceProviderId,
    searchProvider: container.read(settingsProvider).searchProvider,
  );
}

/// The extensions a lookup by name asks, in order: the item's own provider,
/// then the Metadata Priority list from the top, then the search provider
/// and every other extension that can search.
List<String> metadataLookupOrder({
  required ExtensionState extensionState,
  required List<String> allMetadataProviders,
  String? sourceProviderId,
  String? searchProvider,
}) {
  final candidates = <String>[];

  void addProvider(String? providerId) {
    final normalized = providerId?.trim();
    if (normalized == null ||
        normalized.isEmpty ||
        candidates.contains(normalized) ||
        !_canSearchMetadataProvider(normalized, extensionState)) {
      return;
    }
    candidates.add(normalized);
  }

  addProvider(sourceProviderId);
  for (final providerId in extensionState.metadataProviderPriority) {
    addProvider(providerId);
  }
  addProvider(searchProvider);
  for (final providerId in allMetadataProviders) {
    addProvider(providerId);
  }

  final searchExtensions = extensionState.extensions
      .where((ext) => ext.enabled && ext.hasCustomSearch)
      .toList(growable: false);
  for (final extension in searchExtensions.where(
    (ext) => ext.searchBehavior?.primary == true,
  )) {
    addProvider(extension.id);
  }
  for (final extension in searchExtensions.where(
    (ext) => ext.searchBehavior?.primary != true,
  )) {
    addProvider(extension.id);
  }

  return candidates;
}

bool _canSearchMetadataProvider(
  String providerId,
  ExtensionState extensionState,
) {
  return extensionState.extensions.any(
    (ext) => ext.enabled && ext.hasCustomSearch && ext.id == providerId,
  );
}

Future<void> navigateToArtistCredits(
  BuildContext context, {
  required String artistNames,
  String? artistIds,
  String? extensionId,
}) async {
  final artists = _buildArtistTapTargets(artistNames, artistIds);
  if (artists.isEmpty) {
    _showUnavailable(context, context.l10n.trackArtist);
    return;
  }
  if (artists.length == 1) {
    await navigateToArtist(
      context,
      artistName: artists.single.name,
      artistId: artists.single.artistId,
      extensionId: extensionId,
    );
    return;
  }
  await MetadataNavigation.run(context, (tap) async {
    final selected = await showAppBottomSheet<_ArtistTapTarget>(
      context: context,
      useRootNavigator: true,
      title: context.l10n.mornyeGoToArtist,
      maxHeightFactor: 0.6,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          AppSheetOptions(
            children: [
              for (final artist in artists)
                AppSheetOption(
                  leading: const Icon(Icons.person_outline),
                  title: Text(artist.name),
                  onTap: () => Navigator.pop(context, artist),
                ),
            ],
          ),
        ],
      ),
    );
    if (!context.mounted || !tap.active || selected == null) return;
    await navigateToArtist(
      context,
      artistName: selected.name,
      artistId: selected.artistId,
      extensionId: extensionId,
    );
  }, target: (artistNames, artistIds, extensionId));
}

/// Opens the artist's page. Of an artist with songs in the Library it first
/// asks whether to open those or the online page, before anything is looked
/// up; [askFirst] is off for a link that names the online page.
///
/// Without a connection, or when no catalog knows the artist, the page saved
/// earlier opens, else the Library's own page of that artist unless
/// [libraryFallback] is off (the caller is that page, which never asks).
Future<void> navigateToArtist(
  BuildContext context, {
  required String artistName,
  String? artistId,
  String? coverUrl,
  String? extensionId,
  bool libraryFallback = true,
  bool askFirst = true,
}) => MetadataNavigation.run(context, (tap) async {
  if (artistName.trim().isEmpty) {
    _showUnavailable(context, context.l10n.trackArtist);
    return;
  }

  final offline = await _deviceOffline();
  if (!context.mounted || !tap.active) return;

  final normalizedArtistId = _normalizeArtistId(artistId);
  final hasOnlinePage = normalizedArtistId != null && extensionId != null;

  if (askFirst && libraryFallback) {
    final online =
        !offline &&
        (hasOnlinePage || _lookupProviders(context, extensionId).isNotEmpty);
    // With neither a catalog nor a saved page there is nothing to choose.
    if (online || await _savedArtistPage(artistName, tap) != null) {
      if (!context.mounted || !tap.active) return;
      // A Library busy with a scan must not leave the tap without an answer.
      final library =
          await _libraryArtist(
            ProviderScope.containerOf(context, listen: false),
            artistName,
            tap,
          ).timeout(
            const Duration(seconds: 1),
            onTimeout: () {
              tap._stopWaiting();
              return null;
            },
          );
      if (!context.mounted || !tap.active) return;
      if (library != null) {
        final source = await _askSource(
          context,
          title: library.name,
          songs: library.songs,
          onlineHint: online
              ? context.l10n.artistOnlineHint
              : context.l10n.artistOnlineSavedHint,
        );
        if (!context.mounted || !tap.active || source == null) return;
        if (source == _Source.library) {
          _pushLibraryArtist(context, library.name);
          return;
        }
        // The Library was just passed over: say so when online has nothing.
        libraryFallback = false;
      }
    }
    if (!context.mounted || !tap.active) return;
  }

  // No lookup can answer without a network: skip its wait and its error.
  if (offline) {
    await _openArtistWithoutCatalog(context, tap, artistName, libraryFallback);
    return;
  }

  // An ID opens directly only with the provider it belongs to. Without one
  // (the player, the Library), the lookup follows the Metadata Priority.
  if (hasOnlinePage) {
    _pushArtistScreen(
      context,
      artistId: normalizedArtistId,
      artistName: artistName,
      coverUrl: coverUrl,
      extensionId: extensionId,
    );
    return;
  }

  tap._showLoading(context.l10n.clickableLookingUpArtist);
  try {
    final searchResult = await _searchMetadataProviders(
      context,
      tap,
      artistName,
      filter: 'artist',
      limit: 20,
      sourceProviderId: extensionId,
    );
    if (!context.mounted || !tap.active) return;
    tap._hideLoading();

    final artistList = searchResult?.items ?? const <Map<String, dynamic>>[];
    // The result carrying the known ID wins over a namesake.
    final bestMatch = artistList.isEmpty
        ? null
        : artistList
                  .where(
                    (item) =>
                        normalizedArtistId != null &&
                        item['id']?.toString() == normalizedArtistId,
                  )
                  .firstOrNull ??
              _pickBestResultByName(artistList, artistName);
    final resolvedId = bestMatch?['id'] as String? ?? '';
    if (bestMatch == null || resolvedId.isEmpty) {
      await _openArtistWithoutCatalog(
        context,
        tap,
        artistName,
        libraryFallback,
      );
      return;
    }

    final resolvedName = bestMatch['name'] as String? ?? artistName;
    final resolvedImage = bestMatch['images'] as String?;
    final resolvedProviderId = _resolveResultProviderId(
      bestMatch,
      searchResult?.providerId,
    );

    _pushArtistScreen(
      context,
      artistId: resolvedId,
      artistName: resolvedName,
      coverUrl: resolvedImage ?? coverUrl,
      extensionId: resolvedProviderId,
    );
  } catch (e) {
    _log.e('Failed to look up artist "$artistName": $e', e);
    if (!context.mounted || !tap.active) return;
    tap._hideLoading();
    await _openArtistWithoutCatalog(context, tap, artistName, libraryFallback);
  }
}, target: (artistName, artistId, extensionId, libraryFallback, askFirst));

/// Whether the device has no network at all. Unknown counts as online.
Future<bool> _deviceOffline() async {
  try {
    final results = await ConnectivityMonitor.instance.check();
    return results.isNotEmpty &&
        results.every((result) => result == ConnectivityResult.none);
  } on Object {
    return false;
  }
}

/// An artist of the Library, with how many songs credit them.
typedef _LibraryArtist = ({String name, int songs});

/// The name the Library knows the artist of [credit] by: the whole credit,
/// else the first of its names with songs. Null when the Library has none.
Future<_LibraryArtist?> _libraryArtist(
  ProviderContainer container,
  String credit,
  MetadataNavigation tap,
) async {
  for (final name in _creditNames(credit)) {
    if (!tap.active) return null;
    // Held while it loads: nothing else listens to this provider here.
    final songs = container.listen(
      libraryArtistSongsProvider(name).future,
      (_, _) {},
    );
    try {
      final items = await tap.waitFor(songs.read());
      if (items == null) return null;
      if (items.isNotEmpty) return (name: name, songs: items.length);
    } on Object catch (error) {
      _log.w('Could not read the Library artist: ${error.runtimeType}');
    } finally {
      songs.close();
    }
  }
  return null;
}

enum _Source { library, online }

/// Asks whether to open the songs the Library has or the online page, which
/// is the copy saved earlier when it cannot be reached now. Null when the
/// question is closed.
Future<_Source?> _askSource(
  BuildContext context, {
  required String title,
  required int songs,
  required String onlineHint,
}) => showAppBottomSheet<_Source>(
  context: context,
  useRootNavigator: true,
  title: title,
  maxHeightFactor: 0.6,
  builder: (context) {
    final l10n = context.l10n;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        AppSheetOptions(
          children: [
            AppSheetOption(
              leading: const Icon(Icons.library_music_outlined),
              title: Text(l10n.artistInYourLibrary),
              subtitle: Text(l10n.tracksCount(songs)),
              onTap: () => Navigator.pop(context, _Source.library),
            ),
            AppSheetOption(
              leading: const Icon(Icons.public),
              title: Text(l10n.artistOnline),
              subtitle: Text(onlineHint),
              onTap: () => Navigator.pop(context, _Source.online),
            ),
          ],
        ),
      ],
    );
  },
);

void _pushLibraryArtist(BuildContext context, String artist) =>
    pushViaPreferredNavigator(
      context,
      (context) => LibraryArtistScreen(artist: artist),
      television: (_) =>
          TvCollectionPage(collection: TvArtistCollection.named(artist)),
    );

/// Opens the Library's page of the artist, or says that the Library has none.
Future<void> openLibraryArtist(BuildContext context, String artistName) =>
    MetadataNavigation.run(context, (tap) async {
      final artist = await _libraryArtist(
        ProviderScope.containerOf(context, listen: false),
        artistName,
        tap,
      );
      if (!context.mounted || !tap.active) return;
      if (artist == null) {
        _showUnavailable(context, context.l10n.trackArtist);
        return;
      }
      _pushLibraryArtist(context, artist.name);
    }, target: artistName);

/// The whole credit first, then each of the names it lists.
Set<String> _creditNames(String credit) =>
    {credit.trim(), ...splitArtistNames(credit)}..remove('');

Future<ArtistSnapshot?> _savedArtistPage(
  String credit,
  MetadataNavigation tap,
) async {
  for (final name in _creditNames(credit)) {
    if (!tap.active) return null;
    final saved = await ArtistSnapshotStore.instance.read(name);
    if (saved != null) return saved;
  }
  return null;
}

/// Without a catalog answer: the page saved earlier, else the Library's
/// page of the artist, which needs nothing but the songs on the device.
Future<void> _openArtistWithoutCatalog(
  BuildContext context,
  MetadataNavigation tap,
  String artistName,
  bool libraryFallback,
) async {
  final saved = await _savedArtistPage(artistName, tap);
  if (!context.mounted || !tap.active) return;
  if (saved == null) {
    final artist = libraryFallback
        ? await _libraryArtist(
            ProviderScope.containerOf(context, listen: false),
            artistName,
            tap,
          )
        : null;
    if (!context.mounted || !tap.active) return;
    if (artist == null) {
      _showUnavailable(context, context.l10n.trackArtist);
      return;
    }
    _pushLibraryArtist(context, artist.name);
    return;
  }
  pushViaPreferredNavigator(
    context,
    (context) => ArtistScreen(
      artistId: saved.artistId,
      artistName: saved.artistName,
      coverUrl: saved.coverUrl,
      albums: saved.albums,
      releases: saved.releases,
      topTracks: saved.topTracks,
      headerImageUrl: saved.headerImageUrl,
      headerLogoUrl: saved.headerLogoUrl,
      monthlyListeners: saved.monthlyListeners,
      extensionId: saved.extensionId,
      savedCopy: true,
    ),
  );
}

Future<LibraryBrowseEntry?> _libraryAlbum(
  BuildContext context,
  String album,
  String artist,
) async {
  try {
    final lookup = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(libraryAlbumLookupProvider);
    return await lookup(
      libraryAlbumKey(album, artist, null),
    ).timeout(const Duration(seconds: 1), onTimeout: () => null);
  } on Object catch (error) {
    _log.w('Could not read the Library album: ${error.runtimeType}');
    return null;
  }
}

/// Song actions offer the Library copy. Direct links to a catalog release
/// keep opening that exact release without looking in the Library.
Future<void> navigateToAlbum(
  BuildContext context, {
  required String albumName,
  String? albumId,
  String? artistName,
  String? coverUrl,
  int? previewCacheWidth,
  String? extensionId,
  bool askFirst = false,
}) => MetadataNavigation.run(context, (tap) async {
  // A song can supply just the ID. Let the album page resolve its title.
  final hasAlbumId = albumId != null && !_isUnknownResourceId(albumId);
  if (!hasAlbumId && albumName.trim().isEmpty) {
    _showUnavailable(context, context.l10n.trackAlbum);
    return;
  }
  // Taken before the lookup, so an album card still zooms open after it.
  final card = takeTappedCard();

  final artist = artistName?.trim() ?? '';
  if (askFirst && albumName.trim().isNotEmpty && artist.isNotEmpty) {
    final library = await _libraryAlbum(context, albumName, artist);
    if (!context.mounted || !tap.active) return;
    if (library != null) {
      final online =
          (hasAlbumId || _lookupProviders(context, extensionId).isNotEmpty) &&
          !await _deviceOffline();
      if (!context.mounted || !tap.active) return;
      final source = online
          ? await _askSource(
              context,
              title: library.name,
              songs: library.trackCount,
              onlineHint: library.artist,
            )
          : _Source.library;
      if (!context.mounted || !tap.active || source == null) return;
      if (source == _Source.library) {
        pushViaPreferredNavigator(
          context,
          (_) => libraryAlbumPage(library),
          card: card,
          television: (_) =>
              TvCollectionPage(collection: TvAlbumCollection(library)),
        );
        return;
      }
    }
  }

  if (hasAlbumId) {
    _pushAlbumScreen(
      context,
      albumId: albumId,
      albumName: albumName,
      coverUrl: coverUrl,
      previewCacheWidth: previewCacheWidth,
      extensionId: extensionId,
      card: card,
    );
    return;
  }

  tap._showLoading(context.l10n.clickableLookingUpAlbum);
  try {
    final searchResult = await _searchMetadataProviders(
      context,
      tap,
      albumName,
      filter: 'album',
      albumArtist: artist,
      limit: 20,
      sourceProviderId: extensionId,
    );
    if (!context.mounted || !tap.active) return;
    tap._hideLoading();

    final albumList = searchResult?.items ?? const <Map<String, dynamic>>[];
    if (albumList.isEmpty) {
      _showUnavailable(context, context.l10n.trackAlbum);
      return;
    }

    final bestMatch = _pickBestResultByName(albumList, albumName);
    if (bestMatch == null) {
      _showUnavailable(context, context.l10n.trackAlbum);
      return;
    }

    final resolvedId = bestMatch['id'] as String? ?? '';
    final resolvedName = bestMatch['name'] as String? ?? albumName;
    final resolvedImage = bestMatch['images'] as String?;
    final resolvedProviderId = _resolveResultProviderId(
      bestMatch,
      searchResult?.providerId,
    );

    if (resolvedId.isEmpty) {
      _showUnavailable(context, context.l10n.trackAlbum);
      return;
    }

    if (!context.mounted) return;
    _pushAlbumScreen(
      context,
      albumId: resolvedId,
      albumName: resolvedName,
      coverUrl: resolvedImage ?? coverUrl,
      previewCacheWidth: resolvedImage == null || resolvedImage == coverUrl
          ? previewCacheWidth
          : null,
      extensionId: resolvedProviderId,
      card: card,
    );
  } catch (e) {
    _log.e('Failed to look up album "$albumName": $e', e);
    if (!context.mounted || !tap.active) return;
    tap._hideLoading();
    _showUnavailable(context, context.l10n.trackAlbum);
  }
}, target: (albumName, albumId, artistName, extensionId, askFirst));

/// Opens the album for a track, enriching sparse search results first when
/// they do not include album identity. This keeps collection actions generic:
/// any metadata extension can supply the missing track fields through search.
Future<void> navigateToTrackAlbum(BuildContext context, Track track) async {
  final albumName = normalizeOptionalString(track.albumName) ?? '';
  final albumId = track.albumId?.trim();
  final hasAlbumId = albumId != null && !_isUnknownResourceId(albumId);

  if (albumName.isNotEmpty || hasAlbumId) {
    await navigateToAlbum(
      context,
      albumName: albumName,
      albumId: hasAlbumId ? albumId : null,
      askFirst: true,
      artistName: _preferredAlbumArtist(track),
      coverUrl: _albumCover(track),
      extensionId: track.source,
    );
    return;
  }

  await MetadataNavigation.run(context, (tap) async {
    final query = [
      track.name.trim(),
      track.artistName.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    if (query.isEmpty) {
      _showUnavailable(context, context.l10n.trackAlbum);
      return;
    }

    tap._showLoading(context.l10n.clickableLookingUpAlbum);
    try {
      final searchResult = await _searchMetadataProviders(
        context,
        tap,
        query,
        filter: 'track',
        limit: 20,
        sourceProviderId: track.source,
      );
      if (!context.mounted || !tap.active) return;
      tap._hideLoading();

      final matches = searchResult?.items ?? const <Map<String, dynamic>>[];
      final bestMatch = _pickBestResultByName(matches, track.name);
      if (bestMatch == null) {
        _showUnavailable(context, context.l10n.trackAlbum);
        return;
      }

      final providerId = _resolveResultProviderId(
        bestMatch,
        searchResult?.providerId,
      );
      final resolvedTrack = Track.fromBackendMap(bestMatch, source: providerId);
      final resolvedAlbumName =
          normalizeOptionalString(resolvedTrack.albumName) ?? '';
      final resolvedAlbumId = resolvedTrack.albumId?.trim();
      final hasResolvedAlbumId =
          resolvedAlbumId != null && !_isUnknownResourceId(resolvedAlbumId);
      if (resolvedAlbumName.isEmpty && !hasResolvedAlbumId) {
        _showUnavailable(context, context.l10n.trackAlbum);
        return;
      }

      await navigateToAlbum(
        context,
        albumName: resolvedAlbumName,
        albumId: hasResolvedAlbumId ? resolvedAlbumId : null,
        askFirst: true,
        artistName: _preferredAlbumArtist(resolvedTrack),
        coverUrl: resolvedTrack.coverUrl ?? _albumCover(track),
        extensionId: providerId,
      );
    } catch (e) {
      _log.e('Failed to resolve album for track "${track.name}": $e', e);
      if (!context.mounted || !tap.active) return;
      tap._hideLoading();
      _showUnavailable(context, context.l10n.trackAlbum);
    }
  }, target: (track.id, track.name, track.artistName, track.source));
}

/// The cover [track] lends its album page: album pages and recents load
/// covers over http only, so a store path or `network://` reference (a
/// collection song of a network connection) would only fail there.
String? _albumCover(Track track) => normalizeRemoteHttpUrl(track.coverUrl);

String _preferredAlbumArtist(Track track) {
  final albumArtist = (track.albumArtist ?? '').trim();
  return albumArtist.isNotEmpty ? albumArtist : track.artistName;
}

void _pushArtistScreen(
  BuildContext context, {
  required String artistId,
  required String artistName,
  String? coverUrl,
  String? extensionId,
}) {
  final isExtension = extensionId != null;
  final resolvedProviderId = extensionId;

  pushViaPreferredNavigator(
    context,
    (context) => isExtension && resolvedProviderId != null
        ? ExtensionArtistScreen(
            extensionId: resolvedProviderId,
            artistId: artistId,
            artistName: artistName,
            coverUrl: coverUrl,
          )
        : ArtistScreen(
            artistId: artistId,
            artistName: artistName,
            coverUrl: coverUrl,
            extensionId: resolvedProviderId,
          ),
  );
}

void _pushAlbumScreen(
  BuildContext context, {
  required String albumId,
  required String albumName,
  String? coverUrl,
  int? previewCacheWidth,
  String? extensionId,
  TappedCard? card,
}) {
  final isExtension = extensionId != null;
  final resolvedExtensionId = extensionId;

  pushViaPreferredNavigator(
    context,
    (context) => isExtension && resolvedExtensionId != null
        ? ExtensionAlbumScreen(
            extensionId: resolvedExtensionId,
            albumId: albumId,
            albumName: albumName,
            coverUrl: coverUrl,
            previewCacheWidth: previewCacheWidth,
          )
        : AlbumScreen(
            albumId: albumId,
            albumName: albumName,
            coverUrl: coverUrl,
            extensionId: resolvedExtensionId,
            tracks: const [],
          ),
    page: DetailPage.album(albumId, providerId: extensionId),
    card: card,
  );
}

/// The catalog page a route shows, so a link to the page already on top
/// keeps it instead of stacking a copy. A page without a provider matches
/// the same id from any provider.
class DetailPage {
  const DetailPage.album(this.id, {this.providerId}) : kind = 'album';

  final String kind;
  final String id;
  final String? providerId;

  bool matches(DetailPage other) =>
      kind == other.kind &&
      id == other.id &&
      (providerId == null ||
          other.providerId == null ||
          providerId == other.providerId);

  static final _routes = Expando<DetailPage>('detail page');

  static void mark(BuildContext context, DetailPage page) {
    final route = ModalRoute.of(context);
    if (route != null) _routes[route] = page;
  }

  static bool _isOnTop(NavigatorState navigator, DetailPage page) {
    final top = _topRoute(navigator);
    final shown = top == null ? null : _routes[top];
    return shown != null && shown.matches(page);
  }
}

/// Pushes detail pages into the active tab navigator when invoked from a root
/// modal such as Now Playing. Everything over the tabs is dismissed first,
/// also Settings under a page of its own, so the album is immediately visible
/// instead of being hidden behind it. A [page] that
/// is already on top is not pushed again. A [card] that was tapped in the
/// same navigator opens the page with a zoom out of it. [television] takes
/// the place of [builder] in the television's Material interface.
void pushViaPreferredNavigator(
  BuildContext context,
  WidgetBuilder builder, {
  DetailPage? page,
  TappedCard? card,
  WidgetBuilder? television,
}) {
  final onTv = television != null && tvRoom(context);
  final currentNavigator = Navigator.of(context);
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final activeTabNavigator = ShellNavigationService.activeTabNavigator();

  void push(NavigatorState navigator) {
    if (page != null && DetailPage._isOnTop(navigator, page)) return;
    navigator.push(
      onTv
          ? TvPageRoute<void>(builder: television)
          : card == null
          ? SteadyPageRoute<void>(builder: builder)
          : cardPageRoute<void>(navigator, builder, card: card),
    );
  }

  final shouldRouteToTabNavigator =
      identical(currentNavigator, rootNavigator) && activeTabNavigator != null;

  if (!shouldRouteToTabNavigator) {
    // A television's Settings opens its pages beside the list, which is no
    // room for one of these.
    push(onTv ? activeTabNavigator ?? currentNavigator : currentNavigator);
    return;
  }

  final currentRoute = ModalRoute.of(context);
  final shouldPopCurrentRoute =
      currentRoute != null && currentRoute.isFirst == false;

  if (shouldPopCurrentRoute && currentNavigator.canPop()) {
    currentNavigator.popUntil((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!activeTabNavigator.mounted) return;
      push(activeTabNavigator);
    });
    return;
  }

  push(activeTabNavigator);
}

Future<T?> pushPage<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.push(context, SteadyPageRoute<T>(builder: builder));

ScaffoldFeatureController<SnackBar, SnackBarClosedReason> _showLoadingSnackBar(
  BuildContext context,
  String message,
) {
  return showAppSnackBar(
    context,
    content: Row(
      children: [
        const AppLoadingIndicator(size: 16, strokeWidth: 2),
        const SizedBox(width: 12),
        Text(message),
      ],
    ),
    duration: const Duration(seconds: 10),
  );
}

void _showUnavailable(BuildContext context, String type) {
  showAppSnackBar(
    context,
    content: Text(context.l10n.clickableInformationUnavailable(type)),
  );
}

class ClickableArtistName extends StatefulWidget {
  final String artistName;
  final String? artistId;
  final String? coverUrl;
  final String? extensionId;
  final TextStyle? style;
  final TextAlign? textAlign;

  const ClickableArtistName({
    super.key,
    required this.artistName,
    this.artistId,
    this.coverUrl,
    this.extensionId,
    this.style,
    this.textAlign,
  });

  @override
  State<ClickableArtistName> createState() => _ClickableArtistNameState();
}

class _ClickableArtistNameState extends State<ClickableArtistName> {
  List<_ArtistTapTarget> _artistTargets = const [];
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _rebuildArtistTargets();
  }

  @override
  void didUpdateWidget(covariant ClickableArtistName oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistName != widget.artistName ||
        oldWidget.artistId != widget.artistId ||
        oldWidget.coverUrl != widget.coverUrl ||
        oldWidget.extensionId != widget.extensionId) {
      _rebuildArtistTargets();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _rebuildArtistTargets() {
    _disposeRecognizers();
    _artistTargets = _buildArtistTapTargets(widget.artistName, widget.artistId);
    if (_artistTargets.length <= 1) return;

    for (final target in _artistTargets) {
      final recognizer = TapGestureRecognizer()
        ..onTap = () => navigateToArtist(
          context,
          artistName: target.name,
          artistId: target.artistId,
          coverUrl: widget.coverUrl,
          extensionId: _extensionIdForTarget(target),
        );
      _recognizers.add(recognizer);
    }
  }

  String? _extensionIdForTarget(_ArtistTapTarget target) {
    if (widget.extensionId == null) return null;
    if (_artistTargets.length == 1) return widget.extensionId;
    return target.artistId != null ? widget.extensionId : null;
  }

  List<InlineSpan> _buildMultiArtistSpans() {
    final spans = <InlineSpan>[];
    for (var i = 0; i < _artistTargets.length; i++) {
      final target = _artistTargets[i];
      spans.add(
        TextSpan(
          text: target.name,
          style: widget.style,
          recognizer: _recognizers[i],
        ),
      );
      if (i < _artistTargets.length - 1) {
        spans.add(TextSpan(text: ', ', style: widget.style));
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final name = _name(context);
    // A remote selects a name of its own, as in a page header. The names in
    // a row stay with the row, whose menu opens the artist.
    if (!isAndroidTv || _artistTargets.isEmpty || tvInsideItem(context)) {
      return name;
    }
    return TvFocusable(
      onPressed: () => navigateToArtistCredits(
        context,
        artistNames: widget.artistName,
        artistIds: widget.artistId,
        extensionId: widget.extensionId,
      ),
      child: name,
    );
  }

  Widget _name(BuildContext context) {
    if (_artistTargets.isEmpty) {
      return Text(
        widget.artistName,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: widget.textAlign,
      );
    }

    if (_artistTargets.length == 1) {
      final target = _artistTargets.first;
      return GestureDetector(
        onTap: () => navigateToArtist(
          context,
          artistName: target.name,
          artistId: target.artistId,
          coverUrl: widget.coverUrl,
          extensionId: _extensionIdForTarget(target),
        ),
        child: Text(
          target.name,
          style: widget.style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: widget.textAlign,
        ),
      );
    }

    return Text.rich(
      TextSpan(style: widget.style, children: _buildMultiArtistSpans()),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: widget.textAlign ?? TextAlign.start,
    );
  }
}

class _ArtistTapTarget {
  final String name;
  final String? artistId;

  const _ArtistTapTarget({required this.name, this.artistId});
}

List<_ArtistTapTarget> _buildArtistTapTargets(
  String rawArtistNames,
  String? rawArtistIds,
) {
  final parsedIds = _parseArtistIds(rawArtistIds);
  final parsedNames = splitArtistNames(
    rawArtistNames,
    creditedArtistCount: parsedIds.length,
  );
  if (parsedNames.isEmpty) return const [];

  final uniqueNames = <String>[];
  final seen = <String>{};
  for (final parsed in parsedNames) {
    final key = parsed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (key.isEmpty || !seen.add(key)) continue;
    uniqueNames.add(parsed);
  }
  if (uniqueNames.isEmpty) return const [];

  if (uniqueNames.length == 1) {
    return [
      _ArtistTapTarget(
        name: uniqueNames.first,
        artistId: _normalizeArtistId(rawArtistIds),
      ),
    ];
  }

  if (parsedIds.isEmpty || !parsedIds.any((id) => id != null)) {
    return uniqueNames
        .map((name) => _ArtistTapTarget(name: name))
        .toList(growable: false);
  }

  // Providers may return one id per artist (aligned with the names) or only
  // the primary artist's id. Map ids to names positionally, preserving empty
  // slots as null, so each tapped artist navigates by its own id when known.
  return List<_ArtistTapTarget>.generate(
    uniqueNames.length,
    (index) => _ArtistTapTarget(
      name: uniqueNames[index],
      artistId: index < parsedIds.length ? parsedIds[index] : null,
    ),
    growable: false,
  );
}

List<String?> _parseArtistIds(String? rawArtistIds) {
  final raw = rawArtistIds?.trim();
  if (raw == null || raw.isEmpty) return const [];

  return raw
      .split(RegExp(r'\s*,\s*'))
      .map(_normalizeArtistId)
      .toList(growable: false);
}

String? _normalizeArtistId(String? artistId) {
  final id = artistId?.trim();
  if (id == null || _isUnknownResourceId(id)) {
    return null;
  }
  return id;
}

bool _isUnknownResourceId(String id) {
  final normalized = id.trim().toLowerCase();
  return normalized.isEmpty ||
      normalized == 'unknown' ||
      normalized.endsWith(':unknown');
}

String? _resolveResultProviderId(
  Map<String, dynamic> result,
  String? fallbackProviderId,
) {
  final providerId = result['provider_id']?.toString().trim();
  if (providerId != null && providerId.isNotEmpty) return providerId;
  final source = result['source']?.toString().trim();
  if (source != null && source.isNotEmpty) return source;
  final fallback = fallbackProviderId?.trim();
  return fallback != null && fallback.isNotEmpty ? fallback : null;
}

/// Selects the result whose name best matches [query] instead of blindly
/// trusting the provider's first result. This prevents tapping an artist like
/// "creo" from opening a completely unrelated artist (e.g. "Tyler, the
/// Creator") just because the provider ranked it first.
Map<String, dynamic>? _pickBestResultByName(
  List<Map<String, dynamic>> results,
  String query,
) {
  if (results.isEmpty) return null;

  final normalizedQuery = metadataSearchKey(query);
  if (normalizedQuery.isEmpty) return results.first;

  Map<String, dynamic>? best;
  double bestScore = -1;
  for (final result in results) {
    final name = result['name'] as String? ?? '';
    final normalizedName = metadataSearchKey(name);
    if (normalizedName.isEmpty) continue;

    if (normalizedName == normalizedQuery) {
      return result;
    }

    final score = _nameMatchScore(normalizedQuery, normalizedName);
    if (score > bestScore) {
      bestScore = score;
      best = result;
    }
  }

  // Accept a fuzzy match only when it is reasonably close. Otherwise fall back
  // to the provider's own top result so we never crash on an empty match.
  if (best != null && bestScore >= 0.5) {
    if (bestScore < 0.85) {
      _log.w(
        'No exact match for "$query"; using closest result '
        '"${best['name']}" (score ${bestScore.toStringAsFixed(2)})',
      );
    }
    return best;
  }

  _log.w(
    'No close match for "$query" among ${results.length} results; '
    'falling back to first result "${results.first['name']}"',
  );
  return results.first;
}

/// Returns a similarity score in [0, 1] between two normalized names.
double _nameMatchScore(String query, String candidate) {
  if (query == candidate) return 1.0;

  final queryTokens = query.split(' ').where((t) => t.isNotEmpty).toSet();
  final candidateTokens = candidate
      .split(' ')
      .where((t) => t.isNotEmpty)
      .toSet();
  if (queryTokens.isEmpty || candidateTokens.isEmpty) return 0;

  final intersection = queryTokens.intersection(candidateTokens).length;
  final union = queryTokens.union(candidateTokens).length;
  final jaccard = union == 0 ? 0.0 : intersection / union;

  // Reward full substring containment of the (shorter) query in the candidate.
  double containment = 0;
  if (candidate.contains(query) || query.contains(candidate)) {
    final shorter = query.length < candidate.length ? query : candidate;
    final longer = query.length < candidate.length ? candidate : query;
    containment = longer.isEmpty ? 0 : shorter.length / longer.length;
  }

  return jaccard > containment ? jaccard : containment;
}

class ClickableAlbumName extends StatelessWidget {
  final String albumName;
  final String? albumId;
  final String? artistName;
  final String? coverUrl;
  final String? extensionId;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  const ClickableAlbumName({
    super.key,
    required this.albumName,
    this.albumId,
    this.artistName,
    this.coverUrl,
    this.extensionId,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => navigateToAlbum(
        context,
        askFirst: true,
        albumName: albumName,
        albumId: albumId,
        artistName: artistName,
        coverUrl: coverUrl,
        extensionId: extensionId,
      ),
      child: Text(
        albumName,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      ),
    );
  }
}
