import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart'
    show CarouselAlbum;
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/utils/album_track_metadata.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/artist_concert.dart';
import 'package:mornye/widgets/artist_concerts_button.dart';
import 'package:mornye/widgets/artist_featured_album_card.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/artist_album_sort.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/provider_resource_ids.dart';
import 'package:mornye/utils/ttl_cache.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/artist_snapshot_store.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/screens/extension_collection_screens.dart'
    show ExtensionAlbumScreen;
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_playback.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaRowColumns, mediaRowColumnsWidth;
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_stand_in.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/cross_extension_share_sheet.dart';
import 'package:mornye/widgets/view_queue_snackbar_action.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/downloadable_cover.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';

part 'artist_albums_page.dart';
part 'artist_screen_widgets.dart';
part 'artist_screen_discography.dart';

final _log = AppLogger('ArtistScreen');

/// The height a refreshed Material artist header rests at: [designed], but
/// ending above the floating player and bar, down to what its name and
/// actions under the bar need. Its loading stand-in rests at the same height.
double materialArtistHeaderHeight(
  BuildContext context,
  double designed, {
  bool concerts = false,
  bool listeners = false,
  bool actions = true,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  double line(double size, double height) => scaler.scale(size) * height;
  final needed =
      kToolbarHeight +
      (concerts ? 48 : 0) +
      2 * line(32, 1.25) +
      (listeners ? 4 + line(14, 1.43) : 0) +
      (actions ? 16 + context.tokens.minTouchTarget : 0) +
      16;
  return math.min(
    designed,
    math.max(needed, collectionHeaderRoom(context)).ceilToDouble(),
  );
}

class _ArtistCache {
  static final _cache = TtlCache<_CacheEntry>(
    const Duration(minutes: 10),
    maxEntries: 24,
  );

  static _CacheEntry? get(String artistId) => _cache.get(artistId);

  static void set(
    String artistId, {
    required List<ArtistAlbum> albums,
    List<ArtistAlbum>? releases,
    List<Track>? topTracks,
    List<ArtistConcert> concerts = const [],
    String? headerImageUrl,
    String? headerVideoUrl,
    String? headerLogoUrl,
    String? albumsNext,
    int? monthlyListeners,
  }) {
    _cache.set(
      artistId,
      _CacheEntry(
        albums: albums,
        releases: releases,
        topTracks: topTracks,
        concerts: concerts,
        headerImageUrl: headerImageUrl,
        headerVideoUrl: headerVideoUrl,
        headerLogoUrl: headerLogoUrl,
        albumsNext: albumsNext,
        monthlyListeners: monthlyListeners,
      ),
    );
  }
}

class _CacheEntry {
  final List<ArtistAlbum> albums;
  final List<ArtistAlbum>? releases;
  final List<Track>? topTracks;
  final List<ArtistConcert> concerts;
  final String? headerImageUrl;
  final String? headerVideoUrl;
  final String? headerLogoUrl;
  final String? albumsNext;
  final int? monthlyListeners;

  _CacheEntry({
    required this.albums,
    this.releases,
    this.topTracks,
    this.concerts = const [],
    this.headerImageUrl,
    this.headerVideoUrl,
    this.headerLogoUrl,
    this.albumsNext,
    this.monthlyListeners,
  });
}

class ArtistScreen extends ConsumerStatefulWidget implements WideContentPage {
  final String artistId;
  final String artistName;
  final String? coverUrl;
  final String? headerImageUrl;
  final String? headerVideoUrl;
  final String? headerLogoUrl;
  final String? albumsNext;
  final int? monthlyListeners;
  final List<ArtistAlbum>? albums;
  final List<ArtistAlbum>? releases;
  final List<Track>? topTracks;
  final List<ArtistConcert> concerts;
  final String? extensionId;

  /// The data above came from [ArtistSnapshotStore], not from the provider.
  final bool savedCopy;

  const ArtistScreen({
    super.key,
    required this.artistId,
    required this.artistName,
    this.coverUrl,
    this.headerImageUrl,
    this.headerVideoUrl,
    this.headerLogoUrl,
    this.albumsNext,
    this.monthlyListeners,
    this.albums,
    this.releases,
    this.topTracks,
    this.concerts = const [],
    this.extensionId,
    this.savedCopy = false,
  });

  @override
  ConsumerState<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends ConsumerState<ArtistScreen>
    with SelectionModeMixin<ArtistScreen> {
  bool _isLoadingDiscography = false;
  late final _historySnapshot = TrackHistorySnapshot(ref);
  List<ArtistAlbum>? _albums;
  List<ArtistAlbum>? _releases;
  List<Track>? _topTracks;
  List<ArtistConcert> _concerts = const [];
  String? _headerImageUrl;
  String? _headerVideoUrl;
  String? _headerLogoUrl;
  String? _albumsNext;
  bool _isLoadingMoreAlbums = false;
  Future<void>? _albumPage;
  String? _albumsPageError;
  DateTime? _albumPageRetryAfter;
  int? _monthlyListeners;
  String? _error;

  final _showTitleInAppBar = ValueNotifier(false);

  /// The page shows an [ArtistSnapshot] because the provider failed.
  bool _savedCopy = false;

  /// Bumped for a shelf's grid, which sits on its own route above this page.
  final _albumsChanged = ValueNotifier(0);
  final ScrollController _scrollController = ScrollController();
  final PageController _popularPageController = PageController();
  final SelectionOverlayController _selectionOverlay =
      SelectionOverlayController();

  /// The Popular page on show. Only its dots and arrows follow it: a swipe
  /// passes the middle while the pages move.
  final _popularPage = ValueNotifier<int>(0);

  bool _isFetchingDiscography = false;
  int _discographyFetchGeneration = 0;
  List<ArtistAlbum>? _albumBucketSource;
  List<ArtistAlbum> _albumsOnlyBucket = const [];
  List<ArtistAlbum> _singlesBucket = const [];
  List<ArtistAlbum> _compilationsBucket = const [];

  String? _recommendedDownloadService() {
    return _directMetadataProviderId();
  }

  String _effectiveMetadataProviderIdFromArtistId() {
    if (widget.extensionId != null && widget.extensionId!.isNotEmpty) {
      return widget.extensionId!;
    }
    return resolveEffectiveMetadataProvider(
      legacyProviderIdFromResourceId(widget.artistId) ?? 'spotify',
      ref.read(extensionProvider),
    );
  }

  String? _directMetadataProviderId() {
    final providerId = _effectiveMetadataProviderIdFromArtistId();
    return providerId.isEmpty ? null : providerId;
  }

  String _metadataResourceId(String providerId) {
    return stripPrefixedResourceId(widget.artistId);
  }

  @override
  void initState() {
    super.initState();
    _concerts = widget.concerts;

    _scrollController.addListener(_onScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final providerId = _effectiveMetadataProviderIdFromArtistId();
      ref
          .read(recentAccessProvider.notifier)
          .recordArtistAccess(
            id: widget.artistId,
            name: widget.artistName,
            imageUrl: widget.coverUrl,
            providerId: providerId,
          );
    });

    if (widget.extensionId != null) {
      _albums = widget.albums == null
          ? null
          : sortArtistAlbumsNewestFirst(widget.albums!);
      _releases = switch (widget.releases) {
        final releases? => sortArtistAlbumsNewestFirst(releases),
        null => null,
      };
      _savedCopy = widget.savedCopy;
      _topTracks = widget.topTracks;
      _headerImageUrl = widget.headerImageUrl;
      _headerVideoUrl = widget.headerVideoUrl;
      _headerLogoUrl = widget.headerLogoUrl;
      _albumsNext = widget.albumsNext;
      _monthlyListeners = widget.monthlyListeners;

      // An artist can have albums and no popular songs; asking again would
      // only hide the albums for a moment.
      if (_albums == null || _albums!.isEmpty) {
        _fetchDiscography();
      } else {
        _saveSnapshot();
      }
      return;
    }

    final cached = _ArtistCache.get(widget.artistId);

    if (widget.albums != null) {
      _albums = sortArtistAlbumsNewestFirst(widget.albums!);
      _releases = switch (widget.releases) {
        final releases? => sortArtistAlbumsNewestFirst(releases),
        null => null,
      };
      _savedCopy = widget.savedCopy;
      _topTracks = widget.topTracks;
      _headerImageUrl = widget.headerImageUrl;
      _headerVideoUrl = widget.headerVideoUrl;
      _headerLogoUrl = widget.headerLogoUrl;
      _albumsNext = widget.albumsNext;
      _monthlyListeners = widget.monthlyListeners;

      if (_topTracks == null || _topTracks!.isEmpty) {
        _fetchDiscography();
      } else {
        _saveSnapshot();
      }
    } else if (cached != null) {
      _albums = sortArtistAlbumsNewestFirst(cached.albums);
      _releases = cached.releases == null
          ? null
          : sortArtistAlbumsNewestFirst(cached.releases!);
      _topTracks = cached.topTracks;
      _concerts = cached.concerts;
      _headerImageUrl = cached.headerImageUrl;
      _headerVideoUrl = cached.headerVideoUrl;
      _headerLogoUrl = cached.headerLogoUrl;
      _albumsNext = cached.albumsNext;
      _monthlyListeners = cached.monthlyListeners;

      if (_topTracks == null || _topTracks!.isEmpty) {
        _fetchDiscography();
      }
    } else {
      _fetchDiscography();
    }
  }

  void _onScroll() => _showTitleInAppBar.value = _scrollController.offset > 280;

  @override
  void dispose() {
    _albumsChanged.dispose();
    _selectionOverlay.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _showTitleInAppBar.dispose();
    _popularPageController.dispose();
    _popularPage.dispose();
    super.dispose();
  }

  /// The skeleton, failure or discography, which an artist page fades
  /// between as an album page does.
  Widget _fadeDiscography(Widget sliver) => LoadedSliverFadeIn(
    key: const ValueKey('artist-discography'),
    loading: _isLoadingDiscography,
    sliver: sliver,
  );

  Future<void> _fetchDiscography() async {
    setState(() {
      _isLoadingDiscography = true;
      _error = null;
    });
    try {
      List<ArtistAlbum> albums;
      List<ArtistAlbum>? releases;
      List<Track>? topTracks;
      List<ArtistConcert> concerts = const [];
      String? headerImage;
      String? headerVideo;
      String? headerLogo;
      String? albumsNext;
      int? listeners;

      if (_directMetadataProviderId() != null) {
        final providerId = _directMetadataProviderId()!;
        final artistData = await PlatformBridge.getProviderMetadata(
          providerId,
          'artist',
          _metadataResourceId(providerId),
        );
        final albumsList = artistData['albums'] as List<dynamic>? ?? [];
        albums = albumsList
            .map((a) => _parseArtistAlbum(a as Map<String, dynamic>))
            .toList();

        final releasesList = artistData['releases'] as List<dynamic>? ?? [];
        if (releasesList.isNotEmpty) {
          releases = releasesList
              .map((a) => _parseArtistAlbum(a as Map<String, dynamic>))
              .toList();
        }

        final topTracksList = artistData['top_tracks'] as List<dynamic>? ?? [];
        if (topTracksList.isNotEmpty) {
          topTracks = topTracksList
              .map((t) => _parseTrack(t as Map<String, dynamic>))
              .toList();
        }

        final artistInfo = artistData['artist_info'] as Map<String, dynamic>?;
        concerts = ArtistConcert.parseList(
          artistInfo?['concerts'] ?? artistData['concerts'],
        );
        albumsNext =
            (artistInfo?['albums_next'] ?? artistData['albums_next'])
                as String?;
        headerImage =
            artistInfo?['images'] as String? ??
            artistInfo?['header_image'] as String? ??
            artistInfo?['cover_url'] as String? ??
            artistData['header_image'] as String? ??
            artistData['cover_url'] as String? ??
            artistData['image_url'] as String?;
        headerVideo =
            artistInfo?['header_video'] as String? ??
            artistData['header_video'] as String?;
        headerLogo = normalizeRemoteHttpUrl(
          (artistInfo?['header_logo'] ?? artistData['header_logo'])?.toString(),
        );
        listeners =
            artistInfo?['listeners'] as int? ?? artistData['listeners'] as int?;
      } else {
        final url = 'https://open.spotify.com/artist/${widget.artistId}';
        final result = await PlatformBridge.handleURLWithExtension(url);

        if (result != null && result['artist'] != null) {
          final artistData = result['artist'] as Map<String, dynamic>;
          concerts = ArtistConcert.parseList(artistData['concerts']);
          albumsNext = artistData['albums_next'] as String?;
          final albumsList = artistData['albums'] as List<dynamic>? ?? [];
          albums = albumsList
              .map((a) => _parseArtistAlbum(a as Map<String, dynamic>))
              .toList();

          final topTracksList =
              artistData['top_tracks'] as List<dynamic>? ?? [];
          if (topTracksList.isNotEmpty) {
            topTracks = topTracksList
                .map((t) => _parseTrack(t as Map<String, dynamic>))
                .toList();
          }

          headerImage = artistData['header_image'] as String?;
          headerVideo = artistData['header_video'] as String?;
          headerLogo = normalizeRemoteHttpUrl(
            artistData['header_logo']?.toString(),
          );
          listeners = artistData['listeners'] as int?;
        } else {
          throw StateError('Failed to load artist metadata from extension');
        }
      }

      albums = sortArtistAlbumsNewestFirst(albums);
      if (releases != null) {
        releases = sortArtistAlbumsNewestFirst(releases);
      }

      final finalHeaderImage =
          headerImage ?? _headerImageUrl ?? widget.headerImageUrl;
      final finalHeaderVideo =
          headerVideo ?? _headerVideoUrl ?? widget.headerVideoUrl;
      final finalHeaderLogo =
          headerLogo ?? _headerLogoUrl ?? widget.headerLogoUrl;
      final finalListeners =
          listeners ?? _monthlyListeners ?? widget.monthlyListeners;

      _ArtistCache.set(
        widget.artistId,
        albums: albums,
        releases: releases,
        topTracks: topTracks,
        headerImageUrl: finalHeaderImage,
        concerts: concerts,
        headerVideoUrl: finalHeaderVideo,
        headerLogoUrl: finalHeaderLogo,
        albumsNext: albumsNext,
        monthlyListeners: finalListeners,
      );

      if (mounted) {
        setState(() {
          _albums = albums;
          _releases = releases;
          _topTracks = topTracks;
          _concerts = concerts;
          _headerImageUrl = finalHeaderImage;
          _headerVideoUrl = finalHeaderVideo;
          _headerLogoUrl = finalHeaderLogo;
          _albumsNext = albumsNext;
          _albumsPageError = null;
          _monthlyListeners = finalListeners;
          _error = null;
          _savedCopy = false;
          _isLoadingDiscography = false;
        });
        _saveSnapshot();
      }
    } catch (e) {
      final saved = await ArtistSnapshotStore.instance.read(widget.artistName);
      if (!mounted) return;
      setState(() {
        if (saved != null && saved.artistId == widget.artistId) {
          _showSavedCopy(saved);
        } else {
          _error = context.friendlyError(e);
        }
        _isLoadingDiscography = false;
      });
    }
  }

  void _showSavedCopy(ArtistSnapshot saved) {
    _savedCopy = true;
    _albums = sortArtistAlbumsNewestFirst(saved.albums);
    _releases = saved.releases == null
        ? null
        : sortArtistAlbumsNewestFirst(saved.releases!);
    _topTracks = saved.topTracks;
    _headerImageUrl = saved.headerImageUrl ?? _headerImageUrl;
    _headerLogoUrl = saved.headerLogoUrl ?? _headerLogoUrl;
    _monthlyListeners = saved.monthlyListeners ?? _monthlyListeners;
  }

  void _saveSnapshot() {
    final albums = _albums;
    if (_savedCopy || albums == null || albums.isEmpty) return;
    unawaited(
      ArtistSnapshotStore.instance.save(
        ArtistSnapshot(
          artistId: widget.artistId,
          artistName: widget.artistName,
          extensionId: widget.extensionId,
          coverUrl: widget.coverUrl,
          albums: albums,
          releases: _releases,
          topTracks: _topTracks,
          headerImageUrl: _headerImageUrl,
          headerLogoUrl: _headerLogoUrl,
          monthlyListeners: _monthlyListeners,
        ),
      ),
    );
  }

  /// Opens a saved page's album from this device when it is there, since
  /// the provider cannot be reached.
  Future<bool> _openLibraryAlbum(ArtistAlbum album, TappedCard card) async {
    try {
      for (final artist in {widget.artistName, album.artists}) {
        final downloaded = await HistoryDatabase.instance.getAlbumTracks(
          album.name,
          artist,
        );
        if (!mounted) return true;
        if (downloaded.isNotEmpty) {
          await pushCardPage<void>(
            context,
            (_) => DownloadedAlbumScreen(
              albumName: album.name,
              artistName: artist,
              coverUrl: album.coverUrl,
            ),
            card: card,
          );
          return true;
        }
        final local = await LibraryDatabase.instance.getQueueLocalAlbumTracks(
          album.name,
          artist,
        );
        if (!mounted) return true;
        if (local.isNotEmpty) {
          await pushCardPage<void>(
            context,
            (_) => LocalAlbumScreen(
              albumName: album.name,
              artistName: artist,
              tracks: local.map(LocalLibraryItem.fromJson).toList(),
            ),
            card: card,
          );
          return true;
        }
      }
    } catch (error) {
      _log.w('Could not look up a saved album: ${error.runtimeType}');
    }
    return false;
  }

  bool _onAlbumsScroll(ScrollNotification notification) {
    final advancing = switch (notification) {
      ScrollUpdateNotification() => (notification.scrollDelta ?? 0) > 0,
      OverscrollNotification() => notification.overscroll > 0,
      _ => false,
    };
    if (advancing &&
        notification.metrics.extentAfter < 480 &&
        !isSelectionMode) {
      _requestMoreAlbums();
    }
    return false;
  }

  void _requestMoreAlbums() {
    if (_isLoadingDiscography ||
        _isLoadingMoreAlbums ||
        _albumsNext == null ||
        _albumsNext!.isEmpty ||
        _directMetadataProviderId() == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadMoreAlbums();
    });
  }

  bool get _hasMoreAlbums =>
      !_isLoadingDiscography &&
      (_albumsNext?.isNotEmpty ?? false) &&
      _directMetadataProviderId() != null;

  /// Loads the pages nobody scrolled to, for what takes every album. It ends
  /// at a page that fails, which the screen then says.
  Future<void> _loadRemainingAlbums({required bool Function() stopped}) async {
    final asked = <String>{};
    _albumPageRetryAfter = null;
    while (mounted && !stopped() && _hasMoreAlbums) {
      if (!asked.add(_albumsNext!)) return;
      await _loadMoreAlbums();
      if (_albumsPageError != null) return;
    }
  }

  Future<void> _loadMoreAlbums() =>
      _albumPage ??= _readMoreAlbums().whenComplete(() => _albumPage = null);

  Future<void> _readMoreAlbums() async {
    final next = _albumsNext;
    final provider = _directMetadataProviderId();
    if (_isLoadingMoreAlbums ||
        next == null ||
        next.isEmpty ||
        provider == null ||
        (_albumPageRetryAfter?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    setState(() {
      _isLoadingMoreAlbums = true;
      _albumsPageError = null;
    });
    _albumsChanged.value++;
    try {
      final result = await PlatformBridge.getProviderMetadata(
        provider,
        'artist',
        next,
      );
      if (!mounted) return;
      final info = result['artist_info'] as Map<String, dynamic>? ?? result;
      final page = (result['albums'] as List<dynamic>? ?? []).map(
        (value) => _parseArtistAlbum(value as Map<String, dynamic>),
      );
      final merged = {
        for (final album in _albums ?? <ArtistAlbum>[]) album.id: album,
      };
      for (final album in page) {
        merged[album.id] = album;
      }
      final following = info['albums_next'] as String?;
      setState(() {
        _albums = sortArtistAlbumsNewestFirst(merged.values);
        _albumsNext = following == next ? null : following;
      });
      _ArtistCache.set(
        widget.artistId,
        albums: _albums!,
        releases: _releases,
        topTracks: _topTracks,
        concerts: _concerts,
        headerImageUrl: _headerImageUrl,
        headerVideoUrl: _headerVideoUrl,
        headerLogoUrl: _headerLogoUrl,
        monthlyListeners: _monthlyListeners,
        albumsNext: _albumsNext,
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _albumsPageError = context.friendlyError(error);
          _albumPageRetryAfter = DateTime.now().add(const Duration(seconds: 3));
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingMoreAlbums = false);
        _albumsChanged.value++;
      }
    }
  }

  Track _parseTrack(Map<String, dynamic> data, {ArtistAlbum? album}) {
    if (album != null) {
      data = albumTrackMetadata(
        data,
        albumName: album.name,
        albumId: album.id,
        coverUrl: album.coverUrl,
        totalTracks: album.totalTracks,
      );
    }
    int durationMs = 0;
    final durationValue = data['duration_ms'];
    if (durationValue is int) {
      durationMs = durationValue;
    } else if (durationValue is double) {
      durationMs = durationValue.toInt();
    }

    final spotifyId = (data['spotify_id'] ?? '').toString();
    final nativeId = (data['id'] ?? '').toString();

    return Track(
      id: spotifyId.isNotEmpty ? spotifyId : nativeId,
      name: (data['name'] ?? '').toString(),
      artistName: (data['artists'] ?? data['artist'] ?? '').toString(),
      albumName: (data['album_name'] ?? data['album'] ?? album?.name ?? '')
          .toString(),
      albumArtist: normalizeOptionalString(data['album_artist']?.toString()),
      artistId:
          (data['artist_id'] ?? data['artistId'])?.toString() ??
          widget.artistId,
      albumId: data['album_id']?.toString() ?? album?.id,
      coverUrl: normalizeCoverReference(
        (data['cover_url'] ?? data['images'] ?? album?.coverUrl)?.toString(),
      ),
      isrc: data['isrc']?.toString(),
      duration: (durationMs / 1000).round(),
      trackNumber: data['track_number'] as int?,
      discNumber: data['disc_number'] as int?,
      totalDiscs: data['total_discs'] as int?,
      releaseDate: data['release_date']?.toString(),
      albumType:
          normalizeOptionalString(data['album_type']?.toString()) ??
          album?.albumType,
      totalTracks: data['total_tracks'] as int? ?? album?.totalTracks,
      composer: data['composer']?.toString(),
      genre: data['genre']?.toString(),
      label: data['label']?.toString(),
      copyright: data['copyright']?.toString(),
      comment: data['comment']?.toString(),
      upc: normalizeOptionalString(
        (data['upc'] ?? data['barcode'])?.toString(),
      ),
      audioQuality: data['audio_quality']?.toString(),
      audioModes: data['audio_modes']?.toString(),
      source: data['provider_id']?.toString() ?? widget.extensionId,
      previewUrl: data['preview_url']?.toString(),
      explicit: parseExplicitFlag(data['explicit']),
    );
  }

  ArtistAlbum _parseArtistAlbum(Map<String, dynamic> data) {
    final totalTracksValue = data['total_tracks'];
    final totalTracks = totalTracksValue is int
        ? totalTracksValue
        : int.tryParse(totalTracksValue?.toString() ?? '') ?? 0;

    return ArtistAlbum(
      id: data['id'] as String? ?? '',
      name: (data['name'] ?? data['title'] ?? '').toString(),
      releaseDate: (data['release_date'] ?? '').toString(),
      totalTracks: totalTracks,
      coverUrl: normalizeCoverReference(
        (data['cover_url'] ?? data['images'] ?? data['cover_art'])?.toString(),
      ),
      albumType: (data['album_type'] ?? data['type'] ?? 'album').toString(),
      artists: (data['artists'] ?? data['artist'] ?? widget.artistName)
          .toString(),
      providerId: data['provider_id']?.toString() ?? widget.extensionId,
    );
  }

  void _ensureAlbumBuckets(List<ArtistAlbum> albums) {
    if (identical(albums, _albumBucketSource)) return;
    _albumBucketSource = albums;
    _albumsOnlyBucket = albums
        .where((a) => a.albumType == 'album')
        .toList(growable: false);
    _singlesBucket = albums
        .where((a) => a.albumType == 'single' || a.albumType == 'ep')
        .toList(growable: false);
    _compilationsBucket = albums
        .where((a) => a.albumType == 'compilation')
        .toList(growable: false);
  }

  /// Reads a bucket for a page that outlives this page's next build.
  List<ArtistAlbum> Function() _bucket(List<ArtistAlbum> Function() read) =>
      () {
        _ensureAlbumBuckets(_albums ?? const []);
        return read();
      };

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      return MornyeArtistSurface(
        imageSource:
            _headerImageUrl ?? widget.headerImageUrl ?? widget.coverUrl,
        logoSource: _headerLogoUrl ?? widget.headerLogoUrl,
        child: Builder(builder: _buildPage),
      );
    }
    if (materialRefreshedLayout(context)) {
      final image = _headerImageUrl ?? widget.headerImageUrl ?? widget.coverUrl;
      return CollectionTint(
        source: image == null || image.isEmpty ? null : image,
        child: Builder(builder: _buildPage),
      );
    }
    return _buildPage(context);
  }

  Widget _buildPage(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final albums = _albums ?? [];
    _ensureAlbumBuckets(albums);
    final releases = _releases ?? const <ArtistAlbum>[];
    final albumsOnly = _albumsOnlyBucket;
    final singles = _singlesBucket;
    final compilations = _compilationsBucket;

    final hasDiscography =
        !_isLoadingDiscography && _error == null && albums.isNotEmpty;
    // A large portrait leads with the albums, as the Library's artist page.
    final albumsFirst = collectionHeroLayout(context);
    Widget albumShelf() => _ArtistShelfSliver(
      key: const ValueKey('artist-albums'),
      builder: (context, ready) => _buildAlbumSection(
        context,
        context.l10n.artistAlbums,
        albumsOnly,
        colorScheme,
        showTiles: ready,
        listing: _bucket(() => _albumsOnlyBucket),
      ),
    );

    if (isSelectionMode || _selectionOverlay.isVisible) {
      final bottomPadding = MediaQuery.paddingOf(context).bottom;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncSelectionOverlay(
          albums: _selectableAlbums,
          bottomPadding: bottomPadding,
        );
      });
    }

    return PopScope(
      canPop: !isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && isSelectionMode) {
          exitSelectionMode();
        }
      },
      child: Scaffold(
        // [CollectionTint] paints a Material page.
        backgroundColor: materialRefreshedLayout(context)
            ? Colors.transparent
            : null,
        body: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: (notification) => notification.depth == 0
                  ? _onAlbumsScroll(notification)
                  : false,
              child: CollectionScrollView(
                controller: _scrollController,
                slivers: [
                  ..._buildHeader(
                    context,
                    colorScheme,
                    albums: albums,
                    hasDiscography: hasDiscography,
                  ),
                  // The sections keep to their column beside the portrait.
                  _ArtistSections(
                    sliver: _fadeDiscography(
                      SliverMainAxisGroup(
                        slivers: [
                          if (_isLoadingDiscography)
                            SliverToBoxAdapter(
                              child: ArtistScreenSkeleton(
                                showCoverHeader:
                                    !isDesktopPlatform &&
                                    !context.isMornye &&
                                    (_headerImageUrl ??
                                            widget.headerImageUrl ??
                                            widget.coverUrl) ==
                                        null,
                                showPopularSection:
                                    !widget.artistId.startsWith('deezer:') &&
                                    !widget.artistId.startsWith('qobuz:') &&
                                    !widget.artistId.startsWith('tidal:'),
                              ),
                            ),
                          if (_error != null)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: ErrorCard(
                                  title: context.l10n.artistLoadFailedTitle,
                                  error: _error!,
                                  colorScheme: colorScheme,
                                  onRetry: _fetchDiscography,
                                ),
                              ),
                            ),
                          if (!_isLoadingDiscography && _error == null) ...[
                            if (_savedCopy)
                              SliverToBoxAdapter(
                                key: const ValueKey('artist-saved-copy'),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    0,
                                  ),
                                  child: Text(
                                    context.l10n.artistSavedCopyNotice,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ),
                            if (albumsFirst && albumsOnly.isNotEmpty)
                              // Ticks to select albums are on the shelf.
                              isSelectionMode
                                  ? albumShelf()
                                  : SliverToBoxAdapter(
                                      key: const ValueKey(
                                        'artist-album-carousel',
                                      ),
                                      child: _buildAlbumCarousel(
                                        context,
                                        albumsOnly,
                                      ),
                                    ),
                            if (isDesktopPlatform && context.isMornye)
                              if (albums.isNotEmpty ||
                                  (_topTracks?.isNotEmpty ?? false))
                                SliverToBoxAdapter(
                                  child: _buildMornyeDesktopHighlights(
                                    context,
                                    colorScheme,
                                    isSelectionMode ? null : albums.firstOrNull,
                                  ),
                                )
                              else
                                const SliverToBoxAdapter()
                            else ...[
                              if (context.isMornye &&
                                  albums.isNotEmpty &&
                                  !isSelectionMode)
                                SliverToBoxAdapter(
                                  child: ArtistFeaturedAlbumCard(
                                    album: albums.first,
                                    onTap: () => _navigateToAlbum(albums.first),
                                    onDownload: () => _downloadAlbums(context, [
                                      albums.first,
                                    ]),
                                    loadMetadata: _albumMetadataLoader(
                                      albums.first,
                                    ),
                                  ),
                                ),
                              if (_topTracks != null && _topTracks!.isNotEmpty)
                                // Keyed: the featured card above comes and goes
                                // with selection, and a rebuilt pager resets.
                                SliverToBoxAdapter(
                                  key: const ValueKey('artist-popular'),
                                  child: _buildPopularSection(
                                    context,
                                    colorScheme,
                                  ),
                                ),
                            ],
                            if (releases.isNotEmpty)
                              _ArtistShelfSliver(
                                key: const ValueKey('artist-releases'),
                                builder: (context, ready) => _buildAlbumSection(
                                  context,
                                  context.l10n.artistReleases,
                                  releases,
                                  colorScheme,
                                  showTiles: ready,
                                  listing: () =>
                                      _releases ?? const <ArtistAlbum>[],
                                ),
                              ),
                            if (!albumsFirst && albumsOnly.isNotEmpty)
                              albumShelf(),
                            if (singles.isNotEmpty)
                              _ArtistShelfSliver(
                                key: const ValueKey('artist-singles'),
                                builder: (context, ready) => _buildAlbumSection(
                                  context,
                                  context.l10n.artistSingles,
                                  singles,
                                  colorScheme,
                                  showTiles: ready,
                                  listing: _bucket(() => _singlesBucket),
                                  showTypeBadge: true,
                                ),
                              ),
                            if (compilations.isNotEmpty)
                              _ArtistShelfSliver(
                                key: const ValueKey('artist-compilations'),
                                builder: (context, ready) => _buildAlbumSection(
                                  context,
                                  context.l10n.artistCompilations,
                                  compilations,
                                  colorScheme,
                                  showTiles: ready,
                                  listing: _bucket(() => _compilationsBucket),
                                ),
                              ),
                            if (albums.isEmpty &&
                                releases.isEmpty &&
                                (_topTracks?.isEmpty ?? true))
                              SliverToBoxAdapter(
                                key: const ValueKey('artist-empty'),
                                child: EmptyState(
                                  icon: Icons.album_outlined,
                                  title: context.l10n.artistNoReleasesTitle,
                                  message: context.l10n.artistNoReleasesMessage,
                                ),
                              ),
                          ],
                          if (_albumsPageError != null &&
                              !_isLoadingMoreAlbums &&
                              materialRefreshedLayout(context))
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: ErrorCard(
                                  inline: true,
                                  title: context.l10n.artistMoreAlbumsFailed,
                                  error: _albumsPageError!,
                                  colorScheme: colorScheme,
                                  onRetry: _loadMoreAlbums,
                                ),
                              ),
                            )
                          else if (_isLoadingMoreAlbums ||
                              _albumsPageError != null)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    if (_albumsPageError != null)
                                      Text(
                                        _albumsPageError!,
                                        textAlign: TextAlign.center,
                                      ),
                                    if (_isLoadingMoreAlbums)
                                      const AppLoadingIndicator(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: isSelectionMode
                          ? 120
                          : isDesktopPlatform
                          ? desktopDetailBottomInset
                          : 32,
                    ),
                  ),
                  const NavBarSliverSpacer(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Every album card on the page once: the discography and the releases.
  List<ArtistAlbum> get _selectableAlbums {
    final ids = <String>{};
    return [
      for (final album in [...?_albums, ...?_releases])
        if (ids.add(album.id)) album,
    ];
  }

  void _syncSelectionOverlay({
    required List<ArtistAlbum> albums,
    required double bottomPadding,
  }) {
    if (!showsSelectionBar) {
      _selectionOverlay.hide();
      return;
    }
    _selectionOverlay.show(
      context,
      (overlayContext) => _buildSelectionBar(
        overlayContext,
        Theme.of(overlayContext).colorScheme,
        albums,
        bottomPadding,
      ),
    );
  }

  @override
  void exitSelectionMode() {
    HapticFeedback.lightImpact();
    super.exitSelectionMode();
  }

  @override
  void selectAll(Iterable<String> ids) {
    super.selectAll(ids);
    if (_hasMoreAlbums) unawaited(_selectRemainingAlbums());
  }

  /// Takes the albums of the pages still to come too, unless the selection
  /// changes meanwhile.
  Future<void> _selectRemainingAlbums() async {
    final chosen = {...selectedIds};
    bool changed() => !setEquals(chosen, selectedIds);
    await _loadRemainingAlbums(stopped: changed);
    if (mounted && !changed()) {
      super.selectAll(_selectableAlbums.map((album) => album.id));
    }
  }

  @override
  void toggleSelection(String itemId) {
    HapticFeedback.selectionClick();
    super.toggleSelection(itemId);
  }

  Widget _buildSelectionBar(
    BuildContext context,
    ColorScheme colorScheme,
    List<ArtistAlbum> allAlbums,
    double bottomPadding,
  ) {
    final selectedCount = selectedIds.length;
    final selectedAlbums = allAlbums
        .where((a) => selectedIds.contains(a.id))
        .toList();
    final totalTracks = selectedAlbums.fold<int>(
      0,
      (sum, a) => sum + a.totalTracks,
    );
    // Some sources list albums without a track count.
    final tracksLabel = totalTracks > 0
        ? context.l10n.tracksCount(totalTracks)
        : null;

    void addToPlaylist() {
      exitSelectionMode();
      _fetchAndQueueAlbums(
        selectedAlbums,
        ref.read(settingsProvider).defaultService,
        null,
        addToPlaylist: true,
      );
    }

    return buildSelectionBar(
      ids: [for (final album in allAlbums) album.id],
      onDeselectAll: () => setState(selectedIds.clear),
      bottomPadding: bottomPadding,
      allSelectedLabel: tracksLabel,
      tapToSelectLabel:
          tracksLabel ?? context.l10n.discographySelectAlbumsSubtitle,
      children: context.isMornye
          ? [
              SelectionActionButton(
                id: SelectionActionId.addToPlaylist,
                icon: Icons.playlist_add,
                label: context.l10n.collectionAddToPlaylist,
                onPressed: selectedCount > 0 && !_isFetchingDiscography
                    ? addToPlaylist
                    : null,
                colorScheme: colorScheme,
              ),
              SelectionActionButton(
                id: SelectionActionId.download,
                icon: Icons.download_rounded,
                label: context.l10n.dialogDownload,
                onPressed: selectedCount > 0
                    ? () => _downloadSelectedAlbums(context, selectedAlbums)
                    : null,
                colorScheme: colorScheme,
              ),
            ]
          : [
              SizedBox(
                width: double.infinity,
                child: ExpressiveButton(
                  onPressed: selectedCount > 0 && !_isFetchingDiscography
                      ? addToPlaylist
                      : null,
                  icon: const Icon(Icons.playlist_add),
                  child: Text(context.l10n.collectionAddToPlaylist),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ExpressiveButton(
                      onPressed: selectedCount > 0
                          ? () =>
                                _downloadSelectedAlbums(context, selectedAlbums)
                          : null,
                      icon: const Icon(Icons.download, size: 18),
                      child: Text(context.l10n.discographyDownloadSelected),
                    ),
                  ),
                ],
              ),
            ],
    );
  }

  Future<void> _toggleFavoriteArtist(BuildContext context) async {
    final providerId = _directMetadataProviderId();
    final imageUrl =
        _headerImageUrl ?? widget.headerImageUrl ?? widget.coverUrl;
    final artistId = _metadataResourceId(providerId ?? '');
    final collections = ref.read(libraryCollectionsProvider.notifier);
    final state = ref.read(libraryCollectionsProvider);
    // A star given in the Library stands for this artist too.
    final byName = state.favoriteArtistByName(widget.artistName);
    if (byName != null) await collections.removeFavoriteArtist(byName.key);
    final starred = state.isFavoriteArtist(
      artistId: artistId,
      providerId: providerId,
    );
    final added = byName != null && !starred
        ? false
        : await collections.toggleFavoriteArtist(
            artistId: artistId,
            providerId: providerId,
            name: widget.artistName,
            imageUrl: imageUrl,
          );
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(
        added
            ? context.l10n.collectionAddedToFavoriteArtists(widget.artistName)
            : context.l10n.collectionRemovedFromFavoriteArtists(
                widget.artistName,
              ),
      ),
    );
  }
}
