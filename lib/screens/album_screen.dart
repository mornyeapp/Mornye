import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/utils/album_track_metadata.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/collection_header_actions.dart';
import 'package:mornye/widgets/album_description.dart';
import 'package:mornye/utils/editorial_notes.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/provider_resource_ids.dart';
import 'package:mornye/utils/ttl_cache.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/cross_extension_share_sheet.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/track_list_tile.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/track_detail_actions.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/album_related_shelves.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/downloadable_cover.dart';
import 'package:mornye/widgets/disc_separator_chip.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';

typedef _CachedAlbum = ({
  List<Track> tracks,
  String? name,
  String? description,
});

class _AlbumCache {
  static final _cache = TtlCache<_CachedAlbum>(
    const Duration(minutes: 10),
    maxEntries: 40,
  );

  static _CachedAlbum? get(String key) => _cache.get(key);

  static void set(String key, _CachedAlbum album) => _cache.set(key, album);
}

class AlbumScreen extends ConsumerStatefulWidget implements WideContentPage {
  final String albumId;
  final String albumName;
  final String? coverUrl;

  /// The picture already shown by the card or loading header, kept until
  /// the larger cover has a frame and as a fallback if it fails.
  final LocalOrNetworkCoverImage? coverPreview;

  final String? headerVideoUrl;
  final String? headerImageUrl;
  final List<String>? audioTraits;
  final List<Track>? tracks;
  final String? extensionId;
  final String? artistId;
  final String? artistName;
  final String? description;

  const AlbumScreen({
    super.key,
    required this.albumId,
    required this.albumName,
    this.coverUrl,
    this.coverPreview,
    this.headerVideoUrl,
    this.headerImageUrl,
    this.audioTraits,
    this.tracks,
    this.extensionId,
    this.artistId,
    this.artistName,
    this.description,
  });

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen>
    with
        SelectionModeMixin<AlbumScreen>,
        CollapsingHeaderScrollMixin<AlbumScreen> {
  final _historySnapshot = TrackHistorySnapshot();
  final _backdrop = CollectionBackdrop();
  List<Track>? _tracks;
  String? _fetchedName;
  bool _isLoading = false;
  String? _error;
  String? _artistId;
  String? _albumType;
  int? _albumTotalTracks;
  String? _headerVideoUrl;
  String? _headerImageUrl;
  List<String> _audioTraits = const [];
  String? _description;
  List<Track>? _commonQualitySource;
  Track? _commonQualityCache;

  /// Whether the header shows the centered cover of a Mornye phone.
  bool _centeredCover = false;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  late final _selection = CatalogTrackSelection(_trackSelectionId);
  ValueChanged<int>? _activateDesktopRow;

  String get _cacheKey =>
      '${_effectiveMetadataProviderIdFromAlbumId()}:${widget.albumId}';

  String _effectiveMetadataProviderIdFromAlbumId() {
    if (widget.extensionId != null && widget.extensionId!.isNotEmpty) {
      return widget.extensionId!;
    }
    return resolveEffectiveMetadataProvider(
      legacyProviderIdFromResourceId(widget.albumId) ?? 'spotify',
      ref.read(extensionProvider),
    );
  }

  String? get _knownName =>
      normalizeOptionalString(widget.albumName) ?? _fetchedName;

  String get _albumName =>
      _knownName ?? (_isLoading ? '' : context.l10n.trackAlbum);

  void _recordAlbumAccess() {
    final name = _knownName;
    if (name == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final providerId = _effectiveMetadataProviderIdFromAlbumId();
      ref
          .read(recentAccessProvider.notifier)
          .recordAlbumAccess(
            id: widget.albumId,
            name: name,
            artistName:
                widget.artistName ??
                _tracks?.firstOrNull?.albumArtist ??
                _tracks?.firstOrNull?.artistName,
            imageUrl: widget.coverUrl,
            providerId: providerId,
          );
    });
  }

  @override
  void initState() {
    super.initState();
    final cached = _AlbumCache.get(_cacheKey);
    _fetchedName = cached?.name;
    _description = widget.description ?? cached?.description;
    if (widget.tracks != null && widget.tracks!.isNotEmpty) {
      _tracks = widget.tracks;
    } else {
      _tracks = cached?.tracks;
    }
    _artistId = widget.artistId;
    _albumType = _tracks?.firstOrNull?.albumType;
    _albumTotalTracks = _tracks?.firstOrNull?.totalTracks;
    _headerVideoUrl = widget.headerVideoUrl;
    _headerImageUrl = widget.headerImageUrl;
    _audioTraits = widget.audioTraits ?? const [];

    if (_tracks == null || _tracks!.isEmpty) {
      _fetchTracks();
    }
    _recordAlbumAccess();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    DetailPage.mark(
      context,
      DetailPage.album(widget.albumId, providerId: widget.extensionId),
    );
  }

  Future<void> _fetchTracks() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final directProviderId = _directMetadataProviderId();
      if (directProviderId != null) {
        final metadata = await PlatformBridge.getProviderMetadata(
          directProviderId,
          'album',
          _metadataResourceId(directProviderId),
        );
        _applyAlbumMetadata(
          (metadata['track_list'] ?? metadata['tracks']) as List<dynamic>,
          metadata['album_info'] as Map<String, dynamic>? ?? metadata,
        );
        return;
      } else {
        final url = 'https://open.spotify.com/album/${widget.albumId}';
        final result = await PlatformBridge.handleURLWithExtension(url);
        if (result == null || result['tracks'] == null) {
          throw StateError('Failed to load album metadata from extension');
        }

        _applyAlbumMetadata(
          result['tracks'] as List<dynamic>,
          result['album'] as Map<String, dynamic>?,
          fallbackSource: result,
        );
        return;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = context.friendlyError(e);
          _isLoading = false;
        });
      }
    }
  }

  /// Parses tracks + header metadata from either the direct-provider payload
  /// (`albumInfo` only) or the extension payload (`albumInfo` falling back to
  /// top-level [fallbackSource] keys), then updates state and the TTL cache.
  void _applyAlbumMetadata(
    List<dynamic> trackList,
    Map<String, dynamic>? albumInfo, {
    Map<String, dynamic>? fallbackSource,
  }) {
    final artistId = (albumInfo?['artist_id'] ?? albumInfo?['artistId'])
        ?.toString();
    final albumType = normalizeOptionalString(
      albumInfo?['album_type']?.toString(),
    );
    final totalTracks = albumInfo?['total_tracks'] as int?;
    final headerVideo =
        (albumInfo?['header_video'] ?? fallbackSource?['header_video'])
            ?.toString();
    final headerImage =
        (albumInfo?['header_image'] ?? fallbackSource?['header_image'])
            ?.toString();
    final audioTraits =
        ((albumInfo?['audio_traits'] ?? fallbackSource?['audio_traits'])
                as List?)
            ?.map((e) => e.toString())
            .toList();
    final albumName = resolveCatalogAlbumName(
      albumId: widget.albumId,
      initialName: widget.albumName,
      albumInfo: albumInfo,
      tracks: trackList,
    );
    final tracks = trackList
        .map(
          (t) => _parseTrack(
            albumTrackMetadata(
              t as Map<String, dynamic>,
              albumName: albumName ?? '',
              albumId: widget.albumId,
              coverUrl:
                  normalizeCoverReference(
                    (albumInfo?['cover_url'] ?? albumInfo?['images'])
                        ?.toString(),
                  ) ??
                  widget.coverUrl,
              totalTracks: totalTracks,
            ),
            albumTypeFallback: albumType,
            totalTracksFallback: totalTracks,
          ).copyWith(headerVideoUrl: normalizeRemoteHttpUrl(headerVideo)),
        )
        .toList();

    final description =
        albumDescriptionFromMetadata(albumInfo) ??
        albumDescriptionFromMetadata(fallbackSource);
    _AlbumCache.set(_cacheKey, (
      tracks: tracks,
      name: albumName,
      description: description,
    ));

    if (mounted) {
      final waitingForName = _knownName == null;
      setState(() {
        _tracks = tracks;
        _fetchedName = albumName;
        _description = description;
        _artistId = artistId;
        _albumType = albumType;
        _albumTotalTracks = totalTracks;
        _headerVideoUrl = (headerVideo != null && headerVideo.isNotEmpty)
            ? headerVideo
            : _headerVideoUrl;
        _headerImageUrl = (headerImage != null && headerImage.isNotEmpty)
            ? headerImage
            : _headerImageUrl;
        _audioTraits = (audioTraits != null && audioTraits.isNotEmpty)
            ? audioTraits
            : _audioTraits;
        _error = tracks.isEmpty ? context.l10n.errorNoTracksFound : null;
        _isLoading = false;
      });
      if (waitingForName) _recordAlbumAccess();
    }
  }

  String? _directMetadataProviderId() {
    final providerId = _effectiveMetadataProviderIdFromAlbumId();
    return providerId.isEmpty ? null : providerId;
  }

  String _metadataResourceId(String providerId) {
    return stripPrefixedResourceId(widget.albumId);
  }

  static final _qualitySeparators = RegExp(r'[\s_-]+');
  static final _releaseYearPattern = RegExp(r'(\d{4})');

  static (String, bool?) _qualitySignature(Track track) => (
    (track.audioQuality ?? '').trim().toLowerCase().replaceAll(
      _qualitySeparators,
      '',
    ),
    (track.audioModes?.trim().isEmpty ?? true) ? null : track.isDolbyAtmos,
  );

  Track? _commonQualityTrack(List<Track> tracks) {
    if (identical(_commonQualitySource, tracks)) {
      return _commonQualityCache;
    }
    final counts = <(String, bool?), int>{};
    for (final track in tracks) {
      final signature = _qualitySignature(track);
      if (signature.$1.isEmpty && signature.$2 != true) continue;
      counts.update(signature, (count) => count + 1, ifAbsent: () => 1);
    }
    // A strict majority avoids choosing an arbitrary baseline for mixed albums.
    // Unknown metadata counts towards the total, but never implies a quality.
    Track? result;
    for (final track in tracks) {
      if ((counts[_qualitySignature(track)] ?? 0) > tracks.length / 2) {
        result = track;
        break;
      }
    }
    _commonQualitySource = tracks;
    _commonQualityCache = result;
    return result;
  }

  List<Widget> _audioTraitInline({Track? commonQualityTrack}) {
    final traits = _audioTraits
        .map((t) => t.toLowerCase().trim())
        .where((t) => t.isNotEmpty)
        .toSet();
    bool has(List<String> keys) => keys.any(traits.contains);

    final items = <Widget>[];
    if ((commonQualityTrack == null
            ? null
            : _qualitySignature(commonQualityTrack).$2) ??
        has(['atmos', 'dolby_atmos', 'dolby-atmos'])) {
      items.add(
        Builder(
          builder: (context) => DolbyAtmosLogo(
            color: HeaderPalette.of(context).onSurface,
            size: const Size(18, 12),
          ),
        ),
      );
    } else if (has(['spatial'])) {
      items.add(HeaderMetaItem('Spatial Audio', icon: Icons.surround_sound));
    }

    if (has(['hi-res-lossless', 'hi_res_lossless', 'hires-lossless'])) {
      items.add(HeaderMetaItem('Hi-Res Lossless', icon: Icons.graphic_eq));
    } else if (has(['lossless'])) {
      items.add(HeaderMetaItem('Lossless', icon: Icons.graphic_eq));
    }

    final quality = commonQualityTrack?.audioQuality?.trim();
    if (quality != null &&
        quality.isNotEmpty &&
        !items.whereType<HeaderMetaItem>().any(
          (item) => item.label.toLowerCase() == quality.toLowerCase(),
        )) {
      items.add(HeaderMetaItem(quality));
    }

    return items;
  }

  Widget _buildHeaderMeta(
    BuildContext context,
    String? releaseDate,
    Track? commonQualityTrack,
  ) {
    final items = <Widget>[];

    final genre = _tracks?.firstOrNull?.genre?.trim();
    if (context.isMornye && genre != null && genre.isNotEmpty) {
      items.add(HeaderMetaItem(genre));
    }
    final year = _releaseYear(releaseDate);
    if (year != null) items.add(HeaderMetaItem(year));
    items.addAll(_audioTraitInline(commonQualityTrack: commonQualityTrack));

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 20),
      child: HeaderMetaRow(items: items),
    );
  }

  String? _releaseYear(String? date) {
    if (date == null || date.isEmpty) return null;
    final match = _releaseYearPattern.firstMatch(date);
    return match?.group(1);
  }

  Track _parseTrack(
    Map<String, dynamic> data, {
    String? albumTypeFallback,
    int? totalTracksFallback,
  }) {
    return albumTrackFromMetadata(
      data,
      albumId: widget.albumId,
      artistId: _artistId,
      albumType: albumTypeFallback ?? _albumType,
      totalTracks: totalTracksFallback ?? _albumTotalTracks,
    );
  }

  String? _recommendedDownloadService() {
    return _directMetadataProviderId();
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      return MornyeArtistSurface(
        imageSource:
            widget.coverUrl ?? _headerImageUrl ?? widget.headerImageUrl,
        previewSource: widget.coverPreview?.url,
        neutralActions: true,
        child: Builder(builder: _buildPage),
      );
    }
    return _buildPage(context);
  }

  Widget _buildPage(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tracks = _tracks ?? const <Track>[];
    final commonQualityTrack = context.isMornye
        ? null
        : _commonQualityTrack(tracks);
    final pageBackgroundColor = colorScheme.surface;
    _selection.update(tracks);
    final ids = _selection.ids;
    slideSelectIds = ids;
    pruneSelection(_selection.validIds);
    _activateDesktopRow = null;

    final scaffold = CollectionScaffold(
      scrollController: scrollController,
      isSelectionMode: isSelectionMode,
      onExitSelectionMode: exitSelectionMode,
      backgroundColor: pageBackgroundColor,
      selectionBarBuilder: isSelectionMode
          ? _selectionBarBuilder(context, colorScheme, tracks, ids)
          : null,
      appBar: _buildAppBar(
        context,
        colorScheme,
        pageBackgroundColor,
        commonQualityTrack,
      ),
      slivers: [
        // A Mornye computer shows the notes in the header.
        if (_description != null && !(context.isMornye && isDesktopPlatform))
          SliverToBoxAdapter(
            child: AlbumDescription(
              title: _albumName,
              description: _description!,
              underSheetEdge: !context.isMornye && !isDesktopPlatform,
            ),
          ),
        if (_isLoading || (_error == null && tracks.isNotEmpty))
          // The desktop table fades in once over its skeleton's place;
          // phone rows stagger in on their own.
          LoadedSliverFadeIn(
            key: const ValueKey('album-tracks'),
            loading: _isLoading,
            enabled: isDesktopPlatform,
            sliver: _isLoading
                // The skeleton rows carry the list's own inset.
                ? const SliverToBoxAdapter(
                    child: AlbumTrackListSkeleton(itemCount: 10),
                  )
                : _buildTrackList(
                    context,
                    colorScheme,
                    tracks,
                    commonQualityTrack,
                  ),
          ),
        if (_error != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorCard(
                title: _error == context.l10n.errorNoTracksFound
                    ? null
                    : context.l10n.albumLoadFailedTitle,
                error: _error!,
                colorScheme: colorScheme,
                onRetry: _fetchTracks,
              ),
            ),
          ),
        if (!_isLoading && _error == null && tracks.isNotEmpty)
          CollectionEndSliver(
            key: ValueKey((widget.extensionId, widget.albumId)),
            builder: (context) => [
              _buildAlbumFooter(context, colorScheme, tracks),
              if (!isSelectionMode) ...[
                CollectionSuggestionsSliver(
                  collectionKey:
                      'album:${widget.extensionId}:${widget.albumId}',
                  tracks: tracks,
                  albumLayout: true,
                ),
                CatalogAlbumRelatedShelves(
                  albumId: widget.albumId,
                  albumName: _albumName,
                  providerId: _directMetadataProviderId(),
                  artistId: _artistId,
                  artistName:
                      widget.artistName ??
                      tracks.first.albumArtist ??
                      tracks.first.artistName,
                  extensionId: widget.extensionId,
                ),
              ],
            ],
          ),
      ],
    );
    return DesktopListScope(
      onSelectAll: ids.isEmpty ? null : () => selectAll(ids),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      onActivate: () {
        final anchor = selectionAnchorId;
        if (anchor == null) return;
        final index = ids.indexOf(anchor);
        if (index >= 0) _activateDesktopRow?.call(index);
      },
      child: scaffold,
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    Color pageBackgroundColor,
    Track? commonQualityTrack,
  ) {
    final tracks = _tracks ?? [];
    final artistName =
        widget.artistName ??
        (tracks.isNotEmpty
            ? (tracks.first.albumArtist ?? tracks.first.artistName)
            : null);
    final releaseDate = tracks.isNotEmpty ? tracks.first.releaseDate : null;

    final motionUrl = _headerVideoUrl ?? widget.headerVideoUrl;
    final hasMotion =
        motionUrl != null &&
        motionUrl.trim().isNotEmpty &&
        Uri.tryParse(motionUrl)?.hasAuthority == true;
    final coverThumbUrl = widget.coverUrl ?? _headerImageUrl;
    final showSquareCover = context.isMornye || !hasMotion;
    final expandedHeight = calculateExpandedHeight(context);
    final cacheWidth = detailHeaderCoverCacheWidth(context);
    final bgCacheWidth = !context.isMornye && showSquareCover
        ? metadataBackdropCacheExtent(context)
        : cacheWidth;
    final headerBgUrl =
        _headerImageUrl ?? widget.headerImageUrl ?? widget.coverUrl;
    final fullCoverUrl = highResCoverUrl(coverThumbUrl);
    final fullHeaderUrl = headerBgUrl == coverThumbUrl
        ? fullCoverUrl
        : highResCoverUrl(headerBgUrl);

    Widget missingCover(double iconSize) => ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.album,
        size: iconSize,
        color: colorScheme.onSurfaceVariant,
      ),
    );

    Widget artwork(String url, int decodeWidth, {double? size}) =>
        LocalOrNetworkCoverImage(
          url: url,
          width: size,
          height: size,
          networkCacheWidth: decodeWidth,
          localCacheWidth: decodeWidth,
          // A local file needs an explicit duration to show the preview
          // until its first frame. Web images use the normal cover fade.
          fadeInDuration: isHttpCoverUrl(url) ? null : Duration.zero,
          placeholder: (_) =>
              widget.coverPreview ??
              (size == null
                  ? ColoredBox(color: colorScheme.surface)
                  : missingCover(48)),
        );

    final headerImage = _backdrop.resolve(
      context,
      (fullHeaderUrl, bgCacheWidth, colorScheme, widget.coverPreview),
      () => fullHeaderUrl == null
          ? missingCover(80)
          : artwork(fullHeaderUrl, bgCacheWidth),
    );

    final Widget background = hasMotion
        ? MotionHeaderBanner(videoUrl: motionUrl, fallback: headerImage)
        : headerImage;

    // A Mornye album centers its cover; an animated cover or a service's own
    // banner fills the top.
    final immersive =
        context.isMornye && (hasMotion || headerBgUrl != coverThumbUrl);
    _centeredCover = context.isMornye && !immersive && !isDesktopPlatform;

    final albumName = _albumName;
    return AlbumDetailHeader(
      title: albumName,
      titlePlaceholder: albumName.isEmpty
          ? CollectionHeaderSkeletonRows.title(context)
          : null,
      immersive: immersive,
      squareArtwork: !hasMotion && headerBgUrl == coverThumbUrl,
      expandedHeight: expandedHeight,
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      backgroundColor: pageBackgroundColor,
      background: background,
      paletteSource: coverThumbUrl,
      previewSource: widget.coverPreview?.url,
      blurAndScrimBackground: showSquareCover,
      coverBuilder: showSquareCover
          ? (context, coverSize) => context.isMornye && hasMotion
                ? background
                : fullCoverUrl != null
                ? CoverViewerTap(
                    cover: fullCoverUrl,
                    title: albumName,
                    artist: artistName,
                    child: DownloadableCover(
                      coverUrl: fullCoverUrl,
                      baseName: [
                        if (artistName != null && artistName.isNotEmpty)
                          artistName,
                        albumName,
                      ].join(' - '),
                      child: artwork(fullCoverUrl, cacheWidth, size: coverSize),
                    ),
                  )
                : missingCover(48)
          : null,
      subtitle: (artistName != null && artistName.isNotEmpty)
          // Built inside the header, so desktop reads its artwork scheme.
          ? Builder(
              builder: (header) => ClickableArtistName(
                artistName: artistName,
                artistId: _artistId,
                coverUrl: widget.coverUrl,
                extensionId: widget.extensionId,
                style: isDesktopPlatform
                    ? desktopDetailSubtitleStyle(header)
                    : !context.isMornye
                    ? materialHeaderSubtitleStyle(header)
                    : TextStyle(
                        color: HeaderPalette.of(header).primary,
                        fontSize: context.tokens.headerSubtitleSize,
                        fontWeight: context.isMornye
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                textAlign: TextAlign.center,
              ),
            )
          : null,
      meta: _buildHeaderMeta(context, releaseDate, commonQualityTrack),
      desktopDescription: _description != null && context.isMornye
          ? AlbumDescription(
              title: albumName,
              description: _description!,
              inHeader: true,
            )
          : null,
      actions: isSelectionMode
          ? null
          : CollectionHeaderActions(
              tracks: tracks,
              onLoveAll: () => loveAllTracks(this.context, ref, tracks),
              downloadIcon: Icons.download,
              onDownloadAll: () => _downloadAll(context),
              downloadService: _recommendedDownloadService(),
              addToPlaylistIcon: Icons.add,
              onAddToPlaylist: () => showAddTracksToPlaylistSheet(
                context,
                ref,
                tracks,
                playlistNamePrefill: _playlistName(tracks, artistName),
              ),
            ),
      appBarTitle: isSelectionMode
          ? context.l10n.selectionSelected(selectedIds.length)
          : null,
      leading: isSelectionMode
          ? HeaderCircleButton(
              icon: Icons.close,
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: exitSelectionMode,
            )
          : null,
      appBarActions: isSelectionMode
          ? const []
          : [
              if (isDesktopPlatform)
                HeaderToolbarActions(
                  actions: (toolbar, ref) => [
                    ?_transferAlbum(tracks, artistName),
                    ?linkDownloadOnDesktopAction(
                      toolbar,
                      ref,
                      tracks,
                      service: _recommendedDownloadService(),
                    ),
                    ContextMenuAction(
                      icon: Icons.open_in_new_rounded,
                      label: context.l10n.openInOtherServices,
                      onSelected: () =>
                          _showShareSheet(context, tracks, artistName),
                    ),
                  ],
                )
              else
                // Share stays a button; the album's other actions share More.
                Consumer(
                  builder: (toolbar, ref, _) {
                    final onDesktop = linkDownloadOnDesktopAction(
                      toolbar,
                      ref,
                      tracks,
                      service: _recommendedDownloadService(),
                    );
                    return HeaderShareMore(
                      onShare: () => _shareAlbum(tracks, artistName),
                      onMore: (button) => _showAlbumMenu(
                        button,
                        tracks,
                        artistName,
                        onDesktop: onDesktop,
                      ),
                    );
                  },
                ),
            ],
    );
  }

  Widget _buildAlbumFooter(
    BuildContext context,
    ColorScheme colorScheme,
    List<Track> tracks,
  ) => buildTrackListFooter(
    context,
    colorScheme,
    tracks,
    albumLayout: context.isMornye,
  );

  Widget _buildTrackList(
    BuildContext context,
    ColorScheme colorScheme,
    List<Track> tracks,
    Track? commonQualityTrack,
  ) {
    final ids = _selection.ids;
    if (isDesktopPlatform) {
      _historySnapshot.update(tracks);
      final existingHistoryKeys = ref.watch(
        downloadHistoryVisibleBatchExistsProvider(_historySnapshot.request),
      );
      final inHistory = [
        for (final key in _historySnapshot.lookupKeys)
          existingHistoryKeys.contains(key),
      ];
      void activate(int index) => TrackListTile.activate(
        context,
        ref,
        tracks[index],
        isInHistory: inHistory[index],
        queue: tracks,
        queueIndex: index,
        onDownload: ({bool forceQualityPicker = false}) => _downloadTrack(
          context,
          tracks[index],
          forceQualityPicker: forceQualityPicker,
        ),
      );
      _activateDesktopRow = activate;
      return TrackListTable(
        tracks: tracks,
        ids: ids,
        isInHistory: inHistory,
        selectedIds: selectedIds,
        onSelect: applyDesktopClick,
        onActivate: activate,
        albumLayout: context.isMornye,
        albumArtist:
            widget.artistName ??
            (tracks.isEmpty
                ? null
                : (tracks.first.albumArtist ?? tracks.first.artistName)),
      );
    }
    final history = _historySnapshot.historyFor(tracks);
    int discNumber(Track track) {
      final number = track.discNumber ?? 1;
      return number > 0 ? number : 1;
    }

    final hasMultipleDiscs = tracks.any(
      (track) => discNumber(track) > 1 || (track.totalDiscs ?? 1) > 1,
    );
    final hasLosslessTrait = _audioTraits.any(
      (trait) => trait.toLowerCase().contains('lossless'),
    );
    return SliverPadding(
      // A disc label brings its own space above the first run.
      padding: EdgeInsets.symmetric(
        horizontal: wideListInset(context),
      ).copyWith(top: hasMultipleDiscs ? 0 : collectionRunTopGap(context)),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final track = tracks[index];
          final selectionId = ids[index];
          final disc = discNumber(track);
          final startsDisc =
              hasMultipleDiscs &&
              (index == 0 || discNumber(tracks[index - 1]) != disc);
          final endsDisc =
              hasMultipleDiscs &&
              index < tracks.length - 1 &&
              discNumber(tracks[index + 1]) != disc;
          // Material joins the rows of a disc into one connected list.
          final row = TrackCardSegment(
            key: ValueKey(selectionId),
            first: index == 0 || startsDisc,
            last: index == tracks.length - 1 || endsDisc,
            child: slideSelectRow(
              selectionId,
              StaggeredListItem(
                index: index,
                child: TrackListTile(
                  track: track,
                  history: history(index),
                  queue: tracks,
                  queueIndex: index,
                  albumArtist:
                      widget.artistName ??
                      tracks.first.albumArtist ??
                      tracks.first.artistName,
                  onDownload: ({bool forceQualityPicker = false}) =>
                      _downloadTrack(
                        context,
                        track,
                        forceQualityPicker: forceQualityPicker,
                      ),
                  clickableArtist: true,
                  showQualityBadges: context.isMornye
                      ? !hasLosslessTrait
                      : commonQualityTrack == null ||
                            _qualitySignature(track) !=
                                _qualitySignature(commonQualityTrack),
                  isSelectionMode: isSelectionMode,
                  isSelected: selectedIds.contains(selectionId),
                  onToggleSelection: () => toggleSelection(selectionId),
                  onEnterSelectionMode: () => holdToSelect(selectionId),
                  leadingWidth: 32,
                  leading: SizedBox(
                    width: 32,
                    child: Center(
                      child: Text(
                        (track.trackNumber ?? 0) > 0
                            ? '${track.trackNumber}'
                            : '-',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          if (startsDisc) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DiscSeparatorChip(discNumber: disc),
                row,
              ],
            );
          }
          return row;
        }, childCount: tracks.length),
      ),
    );
  }

  String _trackSelectionId(Track track, int index) =>
      '$index|${track.discNumber ?? 0}|${track.trackNumber ?? 0}|'
      '${track.id}|${track.name}';

  List<Track> _selectedTracks(List<Track> tracks) => [
    for (var index = 0; index < tracks.length; index++)
      if (selectedIds.contains(_trackSelectionId(tracks[index], index)))
        tracks[index],
  ];

  CollectionSelectionBarBuilder _selectionBarBuilder(
    BuildContext barContext,
    ColorScheme colorScheme,
    List<Track> tracks,
    List<String> ids,
  ) {
    final selectedCount = selectedIds.length;
    final transfer = selectedTracksTransferButton(
      barContext,
      ref,
      _selectedTracks(tracks),
      exitSelectionMode,
    );
    final addToPlaylist = SelectionActionButton(
      id: SelectionActionId.addToPlaylist,
      icon: Icons.playlist_add,
      label: barContext.l10n.collectionAddToPlaylist,
      colorScheme: colorScheme,
      onPressed: selectedCount == 0
          ? null
          : () {
              final selected = _selectedTracks(tracks);
              exitSelectionMode();
              showAddTracksToPlaylistSheet(context, ref, selected);
            },
    );
    final download = SelectionActionButton(
      id: SelectionActionId.download,
      icon: Icons.download_rounded,
      label: '${barContext.l10n.dialogDownload} ($selectedCount)',
      onPressed: selectedCount == 0
          ? null
          : () => _downloadSelected(context, tracks),
      colorScheme: colorScheme,
    );
    // Only the chosen songs go to the host that runs downloads.
    final onHost = linkDownloadToHostSelectionAction(
      barContext,
      ref,
      tracks: () => _selectedTracks(tracks),
      count: selectedCount,
      colorScheme: colorScheme,
      onDone: exitSelectionMode,
      service: _recommendedDownloadService(),
    );
    return (bottomPadding) => buildSelectionBar(
      ids: ids,
      bottomPadding: bottomPadding,
      // A Mornye computer lays the capsules in one row, as the Library's.
      children: barContext.isMornye && isDesktopPlatform
          ? [
              SelectionActionGrid(
                children: [addToPlaylist, ?transfer, download, ?onHost],
              ),
            ]
          : [
              SizedBox(width: double.infinity, child: addToPlaylist),
              if (transfer != null) ...[
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: transfer),
              ],
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: download),
              if (onHost != null) ...[
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: onHost),
              ],
            ],
    );
  }

  Future<void> _downloadSelected(
    BuildContext context,
    List<Track> tracks,
  ) async {
    final selectedTracks = _selectedTracks(tracks);
    if (selectedTracks.isEmpty) return;

    await queueTracksSkippingDownloaded(
      context,
      ref,
      selectedTracks,
      matchAlbum: true,
      artistNameForPicker: _albumName,
      recommendedService: _recommendedDownloadService(),
      forceQualityPicker: true,
      onQueued: exitSelectionMode,
    );
  }

  void _downloadTrack(
    BuildContext context,
    Track track, {
    bool forceQualityPicker = false,
  }) {
    downloadSingleTrack(
      context,
      ref,
      track,
      recommendedService: _recommendedDownloadService(),
      forceQualityPicker: forceQualityPicker,
    );
  }

  Future<void> _downloadAll(BuildContext context) async {
    final tracks = _tracks;
    if (tracks == null || tracks.isEmpty) return;
    await queueTracksSkippingDownloaded(
      context,
      ref,
      tracks,
      matchAlbum: true,
      artistNameForPicker: _albumName,
      recommendedService: _recommendedDownloadService(),
    );
  }

  String _albumArtists(List<Track> tracks, String? artistName) =>
      artistName ??
      tracks.firstOrNull?.albumArtist ??
      tracks.firstOrNull?.artistName ??
      '';

  /// The name a playlist made from this whole album starts with.
  String? _playlistName(List<Track> tracks, String? artistName) =>
      albumPlaylistName(
        album: _albumName,
        artist: _albumArtists(tracks, artistName),
      );

  ContextMenuAction? _transferAlbum(List<Track> tracks, String? artistName) =>
      collectionDeviceTransferAction(context, ref, tracks, (
        title: _playlistName(tracks, artistName) ?? _albumName,
        id: 'catalog-album:${widget.extensionId}:${widget.albumId}',
      ));

  void _shareAlbum(List<Track> tracks, String? artistName) => showSongShare(
    context,
    title: _albumName,
    artist: _albumArtists(tracks, artistName),
    album: true,
  );

  /// The More menu of a phone header: shortcuts for the album's main
  /// actions, then the rest. Queue rows show once a song has a file.
  Future<void> _showAlbumMenu(
    BuildContext button,
    List<Track> tracks,
    String? artistName, {
    ContextMenuAction? onDesktop,
  }) async {
    final media = ref.read(playerUiEnabledProvider) && tracks.isNotEmpty
        ? await resolveCollectionTrackFiles(
            ref.read(playbackProvider.notifier),
            tracks,
          ).catchError((Object _) => <PlayableMedia>[])
        : const <PlayableMedia>[];
    if (!mounted || !button.mounted) return;
    final l10n = context.l10n;
    final collections = ref.read(libraryCollectionsProvider);
    final allLoved = tracks.isNotEmpty && tracks.every(collections.isLoved);
    final enabled = tracks.isNotEmpty;
    void enqueue({required bool playNext}) => unawaited(
      ref
          .read(musicPlayerControllerProvider)
          .enqueueMedia(media, playNext: playNext),
    );
    await showHeaderMenu(
      button,
      quickActions: [
        ContextMenuAction(
          icon: Icons.download,
          label: l10n.dialogDownload,
          onSelected: enabled ? () => _downloadAll(context) : null,
        ),
        ContextMenuAction(
          icon: allLoved ? Icons.favorite : Icons.favorite_border,
          label: allLoved ? l10n.mornyeFavorited : l10n.mornyeFavorite,
          checked: allLoved,
          onSelected: enabled
              ? () => loveAllTracks(context, ref, tracks)
              : null,
        ),
        ContextMenuAction(
          icon: Icons.ios_share,
          label: l10n.trackMetadataShare,
          onSelected: () => _shareAlbum(tracks, artistName),
        ),
      ],
      groups: [
        [
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            onSelected: enabled
                ? () => showAddTracksToPlaylistSheet(
                    context,
                    ref,
                    tracks,
                    playlistNamePrefill: _playlistName(tracks, artistName),
                  )
                : null,
          ),
        ],
        if (media.isNotEmpty)
          [
            ContextMenuAction(
              icon: Icons.playlist_play,
              label: l10n.trackPlayNext,
              onSelected: () => enqueue(playNext: true),
            ),
            ContextMenuAction(
              icon: Icons.queue_music,
              label: l10n.trackAddToQueue,
              onSelected: () => enqueue(playNext: false),
            ),
          ],
        [
          ?onDesktop,
          ?_transferAlbum(tracks, artistName),
          ContextMenuAction(
            icon: Icons.open_in_new_rounded,
            label: l10n.openInOtherServices,
            onSelected: () => _showShareSheet(context, tracks, artistName),
          ),
        ],
      ],
    );
  }

  void _showShareSheet(
    BuildContext context,
    List<Track> tracks,
    String? artistName,
  ) {
    final sourceExtensionId = _directMetadataProviderId() ?? '';
    final resolvedArtists =
        artistName ??
        tracks.firstOrNull?.albumArtist ??
        tracks.firstOrNull?.artistName ??
        '';

    CrossExtensionShareSheet.show(
      context,
      name: _albumName,
      artists: resolvedArtists,
      type: 'album',
      sourceExtensionId: sourceExtensionId,
    );
  }
}
