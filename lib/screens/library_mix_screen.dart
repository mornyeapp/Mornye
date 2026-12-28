import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_database_models.dart'
    show LocalLibraryItem;
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork, MornyeLibraryPage, MornyeLibraryScreen;
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/services/library_database.dart' show LibraryDatabase;
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/services/playable_media.dart' show PlayableMedia;
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/album_quality.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/string_utils.dart' show formatClock;
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_related_shelves.dart'
    show openLibraryAlbum;
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart'
    show CarouselAlbum;
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';
import 'package:mornye/widgets/collection_hero/hero_artist_portrait.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/song_columns.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart'
    show DesktopWindowButtonRoom;
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/library_mix_cover.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart'
    show mornyePicksInChrome;
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/row_player.dart' show RowPlayerHeroes;
import 'package:mornye/widgets/track_card.dart';

/// A mix's name: what it gathers, such as "Hip-Hop Mix".
String libraryMixTitle(AppLocalizations l10n, LibraryMix mix) =>
    switch (mix.kind) {
      LibraryMixKind.favorites => l10n.homeMixFavoritesTitle,
      LibraryMixKind.genre => l10n.homeMixGenreTitle(
        libraryGenreFamilyName(l10n, mix.key) ?? mix.label,
      ),
      LibraryMixKind.artist => l10n.homeMixArtistTitle(mix.label),
      LibraryMixKind.decade => l10n.homeMixDecadeTitle(mix.label),
      LibraryMixKind.fresh => l10n.homeMixFreshTitle,
      LibraryMixKind.rediscover => l10n.homeMixRediscoverTitle,
      LibraryMixKind.discover => l10n.homeMixDiscoverTitle,
      LibraryMixKind.year => l10n.homeMixYearTitle(mix.label),
      LibraryMixKind.deepCuts => l10n.homeMixDeepCutsTitle,
      LibraryMixKind.artistRadio => l10n.homeMixRadioTitle(mix.label),
    };

/// The translated name of a genre family; null for a tag outside the
/// families, which keeps its own spelling.
String? libraryGenreFamilyName(AppLocalizations l10n, String family) =>
    switch (family) {
      'hiphop' => l10n.homeMixGenreHipHop,
      'rnb' => l10n.homeMixGenreRnb,
      'pop' => l10n.homeMixGenrePop,
      'kpop' => l10n.homeMixGenreKpop,
      'jpop' => l10n.homeMixGenreJpop,
      'rock' => l10n.homeMixGenreRock,
      'metal' => l10n.homeMixGenreMetal,
      'punk' => l10n.homeMixGenrePunk,
      'indie' => l10n.homeMixGenreIndie,
      'electronic' => l10n.homeMixGenreElectronic,
      'chill' => l10n.homeMixGenreChill,
      'jazz' => l10n.homeMixGenreJazz,
      'blues' => l10n.homeMixGenreBlues,
      'classical' => l10n.homeMixGenreClassical,
      'soundtrack' => l10n.homeMixGenreSoundtrack,
      'country' => l10n.homeMixGenreCountry,
      'folk' => l10n.homeMixGenreFolk,
      'latin' => l10n.homeMixGenreLatin,
      'reggae' => l10n.homeMixGenreReggae,
      'afro' => l10n.homeMixGenreAfro,
      'gospel' => l10n.homeMixGenreGospel,
      'dangdut' => l10n.homeMixGenreDangdut,
      _ => null,
    };

/// The artists a mix is heard with, such as "Tyler, The Creator, Frank
/// Ocean and more". Translations set the punctuation and word order. A
/// station is named "Radio Station" instead.
String libraryMixSubtitle(
  AppLocalizations l10n,
  LibraryMix mix,
) => switch (mix.artists) {
  _ when mix.kind == LibraryMixKind.artistRadio => l10n.homeMixRadioSubtitle,
  [] => '',
  [final first] => l10n.homeMixArtistsOne(first),
  [final first, final second] => l10n.homeMixArtistsTwo(first, second),
  [final first, final second, ...] => l10n.homeMixArtistsMore(first, second),
};

/// The menu of one of an artist's albums: Open, the song actions and the pin.
void showArtistAlbumMenu(
  BuildContext context,
  WidgetRef ref,
  ArtistAlbumSection section,
  Offset? position, {
  required VoidCallback onPlay,
}) {
  final album = section.album;
  final groups = libraryTrackMenuGroups(
    context,
    ref,
    items: section.items,
    onPlay: onPlay,
    playlistName: album.name,
  );
  if (groups.isNotEmpty) {
    groups.first.add(
      homePinMenuAction(
        context,
        ref,
        homePinOfBrowseEntry(album, HomePinKind.album),
      ),
    );
  }
  showContextMenu(
    context,
    position: position ?? contextMenuOriginOf(context) ?? Offset.zero,
    title: album.name,
    subject: libraryTrackMenuSubject(
      context,
      section.items,
      title: album.name,
      subtitle: album.artist,
    ),
    groups: [
      [
        ContextMenuAction(
          icon: Icons.open_in_new,
          label: context.l10n.desktopMenuOpen,
          onSelected: () => openLibraryAlbum(context, album),
        ),
      ],
      ...groups,
    ],
  );
}

/// What an artist's page adds to its albums in
/// [LibraryMixScreen.artistAlbums].
@immutable
class ArtistAlbumsPart {
  const ArtistAlbumsPart({
    required this.sections,
    required this.lead,
    required this.foot,
    required this.album,
  });

  final List<ArtistAlbumSection> sections;

  /// Slivers over and under the albums.
  final List<Widget> lead;
  final List<Widget> foot;

  /// One album around its songs, a sliver. [onMenu] opens the album's menu
  /// under the button it is given, or at a position.
  final Widget Function(
    BuildContext context,
    ArtistAlbumSection section, {
    required Widget songs,
    required VoidCallback onPlay,
    required void Function(BuildContext button, Offset? position) onMenu,
  })
  album;
}

/// The list [LibraryMixScreen.artistSongs] shows.
@immutable
class ArtistSongsPart {
  const ArtistSongsPart({
    required this.title,
    required this.songs,
    this.picture,
    this.searching = false,
    this.selecting = false,
  });

  final String title;
  final List<UnifiedLibraryItem> songs;

  /// The artist's picture, which tints the page.
  final String? picture;

  /// Opens with the field focused, or ready to pick songs.
  final bool searching;
  final bool selecting;
}

/// A mix of the Library's own songs: its cover, Play, Shuffle, Save as
/// playlist and its songs in play order. [LibraryMixScreen.genre] shows the
/// songs of one Library genre the same way, under the genre's name, and
/// [LibraryMixScreen.artist] every song of one Library artist.
class LibraryMixScreen extends ConsumerStatefulWidget {
  const LibraryMixScreen({super.key, required LibraryMixView this.view})
    : album = null,
      genre = null,
      artist = null,
      toolbar = null,
      artistAlbums = null,
      artistSongs = null,
      toolbarSearch = null,
      allArtists = false,
      onOpenArtist = null;

  /// The songs of [genre], by title.
  const LibraryMixScreen.genre({
    super.key,
    required LibraryBrowseEntry this.genre,
  }) : album = null,
       view = null,
       artist = null,
       toolbar = null,
       artistAlbums = null,
       artistSongs = null,
       toolbarSearch = null,
       allArtists = false,
       onOpenArtist = null;

  /// The songs of the Library artist named [artist], by title, with
  /// [toolbar] above them.
  const LibraryMixScreen.artist({
    super.key,
    required String this.artist,
    this.toolbar,
  }) : album = null,
       view = null,
       genre = null,
       artistAlbums = null,
       artistSongs = null,
       toolbarSearch = null,
       allArtists = false,
       onOpenArtist = null;

  /// The albums of [artist] with their songs on Mornye's page of one artist
  /// on a computer, between the parts of the page's own.
  const LibraryMixScreen.artistAlbums({
    super.key,
    required String this.artist,
    required ArtistAlbumsPart this.artistAlbums,
  }) : album = null,
       view = null,
       genre = null,
       toolbar = null,
       artistSongs = null,
       toolbarSearch = null,
       allArtists = false,
       onOpenArtist = null;

  /// Every song of [artist] in the order of Mornye's page of one artist,
  /// which opens it.
  const LibraryMixScreen.artistSongs({
    super.key,
    required String this.artist,
    required ArtistSongsPart this.artistSongs,
  }) : album = null,
       view = null,
       genre = null,
       toolbar = null,
       artistAlbums = null,
       toolbarSearch = null,
       allArtists = false,
       onOpenArtist = null;

  /// Mornye desktop's All Artists beside the artist list: every artist's
  /// albums in turn, each under the artist's name. [onOpenArtist] shows one
  /// artist's own page.
  const LibraryMixScreen.allArtists({
    super.key,
    this.toolbarSearch,
    this.onOpenArtist,
  }) : album = null,
       view = null,
       genre = null,
       artist = null,
       toolbar = null,
       artistAlbums = null,
       artistSongs = null,
       allArtists = true;

  const LibraryMixScreen.album({
    super.key,
    required LibraryBrowseEntry this.album,
  }) : view = null,
       genre = null,
       artist = null,
       toolbar = null,
       artistAlbums = null,
       artistSongs = null,
       toolbarSearch = null,
       allArtists = false,
       onOpenArtist = null;

  final LibraryBrowseEntry? album;
  final LibraryMixView? view;
  final LibraryBrowseEntry? genre;
  final String? artist;
  final Widget? toolbar;
  final ArtistAlbumsPart? artistAlbums;
  final ArtistSongsPart? artistSongs;

  /// Ends the [allArtists] toolbar, such as the artist list's field.
  final Widget? toolbarSearch;

  /// Every artist's albums under their names: [LibraryMixScreen.allArtists].
  final bool allArtists;
  final ValueChanged<String>? onOpenArtist;

  /// Each album's cover beside its songs, on a Mornye computer.
  bool get albumSections => allArtists || artistAlbums != null;

  @override
  ConsumerState<LibraryMixScreen> createState() => _LibraryMixScreenState();
}

class _LibraryMixScreenState extends ConsumerState<LibraryMixScreen>
    with
        SelectionModeMixin<LibraryMixScreen>,
        CollapsingHeaderScrollMixin<LibraryMixScreen> {
  /// The songs, less those deleted from this page.
  late List<UnifiedLibraryItem> _items =
      widget.view?.items ??
      widget.artistSongs?.songs ??
      _songsOf(widget.artistAlbums) ??
      const [];

  static List<UnifiedLibraryItem>? _songsOf(ArtistAlbumsPart? albums) =>
      albums == null
      ? null
      : [for (final section in albums.sections) ...section.items];

  /// Where a genre's or an artist's songs come from; null for a mix and
  /// where the page brings them.
  late final _songsProvider = switch (widget) {
    LibraryMixScreen(albumSections: true, artist: _?) ||
    LibraryMixScreen(artistSongs: _?) => null,
    LibraryMixScreen(:final album?) => libraryAlbumSongsProvider(album.key),
    LibraryMixScreen(:final genre?) => libraryGenreSongsProvider(genre.key),
    LibraryMixScreen(:final artist?) => libraryArtistSongsProvider(artist),
    LibraryMixScreen(allArtists: true) => libraryAllSongsProvider,
    _ => null,
  };

  /// A genre's or an artist's songs as they load; null for a mix.
  AsyncValue<List<UnifiedLibraryItem>>? _genreSongs;
  List<UnifiedLibraryItem>? _loadedGenreSongs;

  /// The songs in the order shown, which playback follows.
  List<UnifiedLibraryItem> _shown = const [];

  /// Inputs to the displayed order. Selecting a row or resizing the page
  /// keeps the same playback order and desktop table rows.
  List<UnifiedLibraryItem>? _orderedItems;
  String? _orderedSort;
  LibraryArtistGrouping? _orderedGrouping;
  Set<String>? _validIds;
  final _desktopRows =
      Map<List<UnifiedLibraryItem>, List<TrackTableRow>>.identity();

  /// The [LibraryMixScreen.albumSections] albums.
  List<ArtistAlbumSection> _sections = const [];

  /// The [LibraryMixScreen.allArtists] artists, each with its albums.
  List<ArtistAlbumGroup> _groups = const [];

  /// Where each of [_sections] starts in [_shown]. All Artists lists an
  /// album credited to two artists under both, so an id can show twice.
  final _sectionStarts = Map<ArtistAlbumSection, int>.identity();

  /// The row a click marked, shared by every album's songs.
  final _markedRow = ValueNotifier<String?>(null);

  /// The [LibraryMixScreen.artistSongs] search, and songs deleted there.
  final _search = TextEditingController();
  final _deleted = <String>{};

  /// "Select Songs" opened the page, and no song is picked yet.
  late bool _awaitsPick = widget.artistSongs?.selecting ?? false;

  @override
  void initState() {
    super.initState();
    isSelectionMode = _awaitsPick;
  }

  @override
  void didUpdateWidget(LibraryMixScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(
      widget.artistAlbums?.sections,
      oldWidget.artistAlbums?.sections,
    )) {
      _items = _songsOf(widget.artistAlbums) ?? const [];
    }
  }

  @override
  void dispose() {
    _markedRow.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Narrows the artist's songs to those the search names.
  void _findSongs() {
    final query = LibraryDatabase.normalizeLookupText(_search.text);
    bool names(String text) =>
        LibraryDatabase.normalizeLookupText(text).contains(query);
    setState(() {
      _items = [
        for (final item in widget.artistSongs!.songs)
          if (!_deleted.contains(item.id) &&
              (query.isEmpty ||
                  names(item.trackName) ||
                  names(item.albumName) ||
                  names(item.artistName)))
            item,
      ];
    });
  }

  List<UnifiedLibraryItem> get _selectedItems => [
    for (final item in _items)
      if (selectedIds.contains(item.id)) item,
  ];

  /// The page's songs by id, kept while the list stays the same.
  (List<UnifiedLibraryItem>, Map<String, UnifiedLibraryItem>)? _itemsById;

  SongDrag<UnifiedLibraryItem>? _songDrag(String id) {
    var cached = _itemsById;
    if (cached == null || !identical(cached.$1, _items)) {
      cached = _itemsById = (
        _items,
        {for (final item in _items) item.id: item},
      );
    }
    return SongDrag.libraryRow(id, songs: cached.$2, selectedIds: selectedIds);
  }

  /// The [_artistPage] albums, for the songs they were grouped from.
  List<UnifiedLibraryItem>? _albumsFrom;
  LibraryArtistGrouping? _albumsGrouping;
  List<ArtistAlbumSection> _artistAlbums = const [];

  /// The wide header's covers, for the songs they were picked from.
  List<UnifiedLibraryItem>? _collagedFrom;
  List<UnifiedLibraryItem> _collagePicks = const [];
  UnifiedLibraryItem? _collageLead;

  ({String? cover, int minutes})? _headerSummary;
  late final _playbackRows = PlaybackRowIndex(_rowKey);
  final _details = AlbumDetailsCache();

  ({String? cover, int minutes}) get _summary {
    if (_headerSummary case final summary?) return summary;
    String? cover;
    var seconds = 0;
    for (final item in _items) {
      final source = item.localCoverPath ?? item.coverUrl;
      if (cover == null && source != null && source.trim().isNotEmpty) {
        cover = source;
      }
      seconds += max(0, _durationSeconds(item) ?? 0);
    }
    return _headerSummary = (cover: cover, minutes: seconds ~/ 60);
  }

  String _title(AppLocalizations l10n) =>
      widget.artistSongs?.title ??
      (widget.album == null
          ? null
          : libraryAlbumTitle(context, widget.album!.name)) ??
      widget.genre?.name ??
      widget.artist ??
      (widget.allArtists
          ? l10n.libraryAllArtists
          : libraryMixTitle(l10n, widget.view!.mix));

  @override
  Widget build(BuildContext context) {
    final grouping = widget.allArtists
        ? ref.watch(settingsProvider.select((s) => s.libraryArtistGrouping))
        : null;
    if (_songsProvider case final provider?) {
      final songs = ref.watch(provider);
      _genreSongs = songs;
      // A new read replaces the list; songs deleted here stay out until then.
      if (songs.value case final items?
          when !identical(items, _loadedGenreSongs)) {
        _loadedGenreSongs = items;
        _items = items;
      }
    }
    _updateSongOrder(
      widget.allArtists
          ? ref.watch(settingsProvider.select((s) => s.libraryAlbumSortMode))
          : null,
      grouping,
    );
    if (widget.artistSongs case final part? when !isDesktopPlatform) {
      return MornyeArtistSurface(
        imageSource: part.picture ?? _summary.cover,
        child: Builder(builder: _buildPage),
      );
    }
    // The album layout keeps the page's own gray, as the album grid did.
    if (context.isMornye &&
        !widget.albumSections &&
        widget.artistSongs == null) {
      return MornyeArtistSurface(
        imageSource: _summary.cover,
        neutralActions: true,
        child: Builder(builder: _buildPage),
      );
    }
    return _buildPage(context);
  }

  void _updateSongOrder(String? sort, LibraryArtistGrouping? grouping) {
    if (identical(_items, _orderedItems) &&
        sort == _orderedSort &&
        grouping == _orderedGrouping) {
      return;
    }
    _orderedGrouping = grouping;
    _headerSummary = null;
    _orderedItems = _items;
    _orderedSort = sort;
    _desktopRows.clear();
    _sectionStarts.clear();
    if (!widget.albumSections) {
      _shown = _items;
    } else {
      if (widget.artistAlbums case final part?) {
        _sections = part.sections;
      } else {
        _groups = artistAlbumGroups(_items, sort: sort!, grouping: grouping!);
        _sections = [for (final group in _groups) ...group.sections];
      }
      final shown = <UnifiedLibraryItem>[];
      for (final section in _sections) {
        _sectionStarts[section] = shown.length;
        shown.addAll(section.items);
      }
      _shown = shown;
    }
    // Selection counts each song once, wherever it shows.
    slideSelectIds = {for (final item in _shown) item.id}.toList();
    _validIds = null;
  }

  /// The place in [_shown] of the row [id] of [section].
  int _shownIndex(ArtistAlbumSection section, String id) =>
      (_sectionStarts[section] ?? 0) +
      max(0, section.items.indexWhere((item) => item.id == id));

  Widget _buildPage(BuildContext context) {
    final sectioned = widget.albumSections;
    final ids = slideSelectIds;
    final mixSongs = _genreSongs;
    final loadingSongs =
        mixSongs != null && !mixSongs.hasValue && !mixSongs.hasError;
    if (isSelectionMode || selectedIds.isNotEmpty) {
      if (selectedIds.isNotEmpty) _awaitsPick = false;
      pruneSelectionBy(
        (_validIds ??= ids.toSet()).contains,
        exitIfEmpty: !_awaitsPick,
      );
    }
    final showsBar = showsSelectionBar && !_awaitsPick;
    final artistAlbums = widget.artistAlbums;
    return DesktopListScope(
      onSelectAll: ids.isEmpty ? null : () => selectAll(ids),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      onDelete: isSelectionMode ? _deleteSelected : null,
      onActivate: () {
        final anchor = selectionAnchorId;
        final index = _shown.indexWhere((item) => item.id == anchor);
        if (index >= 0) _play(index);
      },
      child: CollectionScaffold(
        scrollController: scrollController,
        isSelectionMode: showsBar,
        onExitSelectionMode: exitSelectionMode,
        rowsHoldPlayer: true,
        loading: loadingSongs,
        // The artist's page paints its picture and ground behind the albums.
        backgroundColor: artistAlbums == null ? null : Colors.transparent,
        appBar: artistAlbums != null
            ? const SliverToBoxAdapter()
            : sectioned
            ? _buildSectionsToolbar(context)
            : widget.artistSongs != null
            ? _buildSongsToolbar(context)
            : _buildHeader(context),
        slivers: [
          ...?artistAlbums?.lead,
          if (widget.toolbar case final toolbar?)
            SliverToBoxAdapter(child: toolbar),
          if (widget.artistSongs != null && !isDesktopPlatform)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _buildSongsSearch(context),
              ),
            ),
          ...fadeLoadedState(
            context,
            loading: loadingSongs,
            key: const ValueKey('library-mix-state'),
            [
              if (_genreSongs case final songs? when !songs.hasValue)
                songs.hasError
                    ? SliverToBoxAdapter(
                        child: Center(
                          child: ExpressiveButton(
                            text: true,
                            icon: const Icon(Icons.refresh),
                            onPressed: () => ref.invalidate(_songsProvider!),
                            child: Text(context.l10n.dialogRetry),
                          ),
                        ),
                      )
                    : SliverToBoxAdapter(
                        child: TrackListSkeleton(
                          itemCount: min(widget.genre?.trackCount ?? 8, 8),
                        ),
                      )
              else if (artistAlbums != null)
                for (final section in _sections)
                  artistAlbums.album(
                    context,
                    section,
                    songs: _buildAlbumTable(
                      context,
                      section,
                      albumArtist: widget.artist,
                      striped: true,
                    ),
                    onPlay: () => _playAlbum(section),
                    onMenu: (button, position) => _showAlbumMenu(
                      button,
                      section,
                      position ?? contextMenuPositionBelow(button),
                    ),
                  )
              else if (_items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _search.text.trim().isEmpty
                      ? EmptyState(
                          icon: Icons.music_note_outlined,
                          title: context.l10n.libraryMixEmpty,
                        )
                      : EmptyState(
                          icon: Icons.search,
                          title: context.l10n.libraryBrowseNoMatches,
                          message: context.l10n.searchEmptyResultSubtitle,
                        ),
                )
              else if (widget.allArtists)
                // A whole Library is long: each part builds as it comes near.
                for (final (index, group) in _groups.indexed) ...[
                  DesktopLazySliver(
                    key: ValueKey('all-artists:${group.name}'),
                    estimate: desktopAllArtistsHeaderExtent(first: index == 0),
                    builder: (context) => SliverToBoxAdapter(
                      child: _buildGroupHeader(
                        context,
                        group,
                        first: index == 0,
                      ),
                    ),
                  ),
                  for (final section in group.sections)
                    DesktopLazySliver(
                      key: ValueKey(
                        'all-artists:${group.name}:'
                        '${section.album.source}:${section.album.key}',
                      ),
                      estimate: desktopArtistAlbumEstimate(section),
                      builder: (context) => _buildAlbumSection(
                        context,
                        section,
                        albumArtist: group.name,
                      ),
                    ),
                ]
              else ...[
                if (_artistPage(context)) ..._buildArtistAlbums(context),
                if (isDesktopPlatform)
                  _buildDesktopTable(context, ids)
                else
                  RowPlayerHeroes(child: _buildTrackList(context)),
              ],
            ],
          ),
          ...?artistAlbums?.foot,
        ],
        selectionBarBuilder: showsBar
            ? _selectionBarBuilder(context, ids)
            : null,
      ),
    );
  }

  /// The Library selection bar of the album pages: playback, FLAC upgrade,
  /// re-enrich, convert, ReplayGain and delete.
  CollectionSelectionBarBuilder _selectionBarBuilder(
    BuildContext context,
    List<String> ids,
  ) {
    final items = _selectedItems;
    final allSelected = ids.isNotEmpty && selectedIds.length == ids.length;
    final flacEligible = items.every((item) => item.localItem != null)
        ? [
            for (final item in items)
              if (LocalTrackRedownloadService.isFlacUpgradeEligible(
                item.localItem!,
              ))
                item.localItem!,
          ]
        : const <LocalLibraryItem>[];
    return (bottomPadding) => LibraryTrackSelectionBar(
      selectedCount: selectedIds.length,
      allSelected: allSelected,
      onClose: exitSelectionMode,
      onToggleSelectAll: allSelected ? deselectAll : () => selectAll(ids),
      bottomPadding: bottomPadding,
      covers: menuCoversOf(items),
      playbackActions: LibrarySelectionPlaybackActions(
        items: items,
        onClose: exitSelectionMode,
      ),
      flacEligibleCount: flacEligible.length,
      onQueueFlac: () => queueLocalTracksAsFlac(
        context,
        ref,
        flacEligible,
        isActive: () => mounted,
        onComplete: exitSelectionMode,
      ),
      onReEnrich: _reEnrichSelected,
      onConvert: () => _convertSelected(context),
      onReplayGain: ({required remove}) => runBatchReplayGain(
        context,
        items,
        remove: remove,
        onExitSelectionMode: exitSelectionMode,
      ),
      onDelete: _deleteSelected,
    );
  }

  Future<void> _reEnrichSelected(ReEnrichTask task) => reEnrichLibraryTracks(
    context,
    ref,
    _selectedItems,
    task: task,
    isActive: () => mounted,
    onSelectionHide: () async {
      // The sheet rises over Mornye's bar, a part of the shell.
      if (mornyePicksInChrome(context)) return;
      setState(() => isSelectionMode = false);
      // Allow the selection bar's 250 ms slide-out to finish.
      await Future<void>.delayed(const Duration(milliseconds: 300));
    },
    onSelectionRestore: () => setState(() => isSelectionMode = true),
    onComplete: exitSelectionMode,
  );

  Future<void> _convertSelected(BuildContext context) => showBatchConvertSheet(
    context,
    ref,
    _selectedItems,
    onExitSelectionMode: exitSelectionMode,
  );

  /// Deletes the selected songs' files, and drops those gone from the mix.
  Future<void> _deleteSelected() async {
    final selected = _selectedItems;
    await deleteLibraryTracks(
      context,
      ref,
      selected,
      isActive: () => mounted,
      onComplete: exitSelectionMode,
    );
    final present = await Future.wait([
      for (final item in selected) fileExists(item.filePath),
    ]);
    final gone = {
      for (final (index, item) in selected.indexed)
        if (!present[index]) item.id,
    };
    if (gone.isEmpty || !mounted) return;
    _deleted.addAll(gone);
    setState(() {
      _items = [
        for (final item in _items)
          if (!gone.contains(item.id)) item,
      ];
    });
  }

  Widget _buildHeader(BuildContext context) {
    final l10n = context.l10n;
    final mix = widget.view?.mix;
    final colorScheme = Theme.of(context).colorScheme;
    final title = _title(l10n);
    // A genre counts its songs from the list until they load; an artist's
    // count is known only then.
    final count = _songsProvider != null && _loadedGenreSongs == null
        ? widget.album?.trackCount ?? widget.genre?.trackCount
        : _items.length;
    // A page left with no songs has nothing to play or save.
    final empty = count == 0;
    final (:cover, :minutes) = _summary;
    final quality = widget.album == null
        ? null
        : _details
              .read(
                _items,
                ref.watch(
                  settingsProvider.select((s) => s.libraryQualityLabelMode),
                ),
              )
              .quality;
    Widget artwork(double size) => switch (widget.album) {
      final album? => SizedBox.square(
        dimension: size,
        child: LibraryBrowseArtwork(entry: album),
      ),
      null => LibraryMixCover(items: _items, size: size),
    };
    final artist = _artistPage(context) ? widget.artist : null;
    final collage =
        widget.album == null &&
            widget.artist == null &&
            collectionHeroLayout(context)
        ? _collage()
        : null;
    // The page waits for the portrait's colours rather than taking a cover's
    // first.
    final portrait = artist == null
        ? null
        : ref.watch(libraryArtistPictureProvider(artist));
    final wide = wideCollection(context);
    List<List<ContextMenuAction>> menu() => [
      if (artist != null) [_artistPageAction(context, artist)],
      ..._moreMenuGroups(context),
      if (artist != null) artistPictureMenuActions(context, ref, artist),
    ];
    return AlbumDetailHeader(
      title: title,
      immersive: context.isMornye,
      expandedHeight: calculateExpandedHeight(context),
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: artwork(400),
      paletteSource: collage != null
          ? collage.tint
          : portrait == null
          ? cover
          : portrait.value?.uri ?? (portrait.isLoading ? null : cover),
      blurAndScrimBackground: cover != null,
      hero: widget.artist != null
          ? HeroPictureKind.portrait
          : collage != null
          ? HeroPictureKind.collage
          : HeroPictureKind.cover,
      heroPicture: artist != null
          ? (context, side) => LibraryArtistPicture(
              artist: artist,
              cacheWidth: detailHeaderCoverCacheWidth(context),
              fallback: (_) => artwork(side),
            )
          : collage != null
          ? (_, side) => LibraryItemCollage(
              picks: collage.picks,
              lead: collage.lead,
              size: side,
              onPlay: (item) => _play(max(0, _items.indexOf(item))),
            )
          : null,
      heroPortrait: switch (widget.album) {
        final album? => HeroArtistPortrait(artist: album.artist),
        null => null,
      },
      coverBuilder: (context, coverSize) => artwork(coverSize),
      // Built inside the header, so desktop reads its artwork scheme.
      subtitle: mix == null
          ? (widget.album == null ? null : Text(widget.album!.artist))
          : Builder(
              builder: (header) => Text(
                libraryMixSubtitle(l10n, mix),
                style: isDesktopPlatform
                    ? desktopDetailSubtitleStyle(header)
                    : !context.isMornye
                    ? materialHeaderSubtitleStyle(header)
                    : TextStyle(
                        color: context.isMornye
                            ? colorScheme.primary
                            : HeaderPalette.of(header).onSurfaceVariant,
                        fontSize: context.tokens.headerSubtitleSize,
                        fontWeight: context.isMornye
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                textAlign: HeaderBeside.textAlignOf(header),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      meta: HeaderMetaRow(
        items: [
          if (artist != null && _albums.isNotEmpty)
            HeaderMetaItem(
              l10n.libraryArtistAlbumsAndSongs(_albums.length, _items.length),
            )
          else if (count != null && !empty)
            HeaderMetaItem(l10n.tracksCount(count)),
          if (minutes > 0) HeaderMetaItem(l10n.listeningStatsMinutes(minutes)),
          if (quality != null) AlbumQualityMeta(quality),
          if (mix != null) HeaderMetaItem(l10n.homeMixUpdatedDaily),
        ],
      ),
      // Phones save from the toolbar; a wide header has its own "+".
      appBarActions: isDesktopPlatform || empty
          ? null
          : [
              HeaderToolbarGroup(
                children: [
                  if (!wide)
                    HeaderCircleButton(
                      icon: Icons.playlist_add,
                      tooltip: l10n.homeMixSaveAsPlaylist,
                      onPressed: () => _saveAsPlaylist(context),
                    ),
                  if (artist != null || wide)
                    HeaderMoreButton(
                      subject: libraryTrackMenuSubject(
                        context,
                        _items,
                        title: artist ?? title,
                      ),
                      groups: menu,
                    ),
                ],
              ),
            ],
      columnNames: isDesktopPlatform && artist == null,
      actions: empty
          ? null
          : Consumer(
              builder: (context, ref, _) {
                final isCurrent = ref.watch(
                  currentMediaItemProvider.select(
                    (state) => _playbackRows.contains(_items, state.value),
                  ),
                );
                final isPlaying =
                    isCurrent && ref.watch(playbackPlayingProvider);
                return AlbumPlayActions(
                  isPlaying: isPlaying,
                  playLabel: isPlaying ? l10n.actionPause : l10n.tooltipPlay,
                  shuffleTooltip: l10n.actionShuffle,
                  onPlay: isCurrent
                      ? () => ref
                            .read(musicPlayerControllerProvider)
                            .togglePlayPause(isPlaying)
                      : () => _play(0),
                  onShuffle: _shuffle,
                  showShuffle: ref.watch(playerUiEnabledProvider),
                  onAddToPlaylist: () => _saveAsPlaylist(context),
                  heroAction: artist == null
                      ? null
                      : HeroRowButton(
                          icon: Icons.person_outline,
                          label: l10n.libraryArtistPage,
                          onPressed: () => _openArtistPage(context, artist),
                        ),
                );
              },
            ),
      moreMenu: empty ? null : menu,
    );
  }

  /// Whether this is a Library artist's one page in the refreshed Material
  /// look, with the albums above the songs.
  bool _artistPage(BuildContext context) =>
      widget.artist != null &&
      !widget.albumSections &&
      materialRefreshedLayout(context);

  // This page is the offline fallback: it never opens itself.
  void _openArtistPage(BuildContext context, String artist) =>
      navigateToArtist(context, artistName: artist, libraryFallback: false);

  ContextMenuAction _artistPageAction(BuildContext context, String artist) =>
      ContextMenuAction(
        icon: Icons.person_outline,
        label: context.l10n.libraryArtistPage,
        onSelected: () => _openArtistPage(context, artist),
      );

  /// The albums of [_artistPage], newest first. Songs with a guest credit
  /// are listed under them, their albums are not.
  List<ArtistAlbumSection> get _albums {
    final grouping = ref.read(settingsProvider).libraryArtistGrouping;
    if (identical(_items, _albumsFrom) && grouping == _albumsGrouping) {
      return _artistAlbums;
    }
    _albumsFrom = _items;
    _albumsGrouping = grouping;
    final key = libraryArtistKey(widget.artist);
    return _artistAlbums = artistAlbumSections([
      for (final item in _items)
        if (item.albumName.trim().isNotEmpty &&
            libraryArtistCredits(
              item.historyItem?.albumArtist ?? item.localItem?.albumArtist,
              item.artistName,
              grouping: grouping,
            ).containsKey(key))
          item,
    ], sort: 'year-desc');
  }

  List<Widget> _buildArtistAlbums(BuildContext context) {
    final l10n = context.l10n;
    final artist = widget.artist!;
    return [
      if (_albums.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: CollectionSectionTitle(
            l10n.searchAlbums,
            // A few are all in view already.
            onShowAll: _albums.length > 3 && !isSelectionMode
                ? () => pushPage<void>(
                    context,
                    (_) => Scaffold(
                      body: MornyeLibraryScreen(
                        page: MornyeLibraryPage.albums,
                        artist: artist,
                        onOpenSection: (_) {},
                      ),
                    ),
                  )
                : null,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: context.tokens.gapSm),
            child: ArtistAlbumStrip(
              enabled: !isSelectionMode,
              albums: [
                for (final section in _albums)
                  CarouselAlbum(
                    id: '${section.album.source}:${section.album.key}',
                    title: section.album.name,
                    details: [
                      ?section.year?.toString(),
                      l10n.tracksCount(section.items.length),
                    ].join(' · '),
                    cover: (context, size) => LibraryBrowseArtwork(
                      entry: section.album,
                      cacheWidth:
                          (size * MediaQuery.devicePixelRatioOf(context))
                              .round(),
                    ),
                    onOpen: () => openLibraryAlbum(context, section.album),
                    onMenu: (position) =>
                        _showAlbumMenu(context, section, position),
                  ),
              ],
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(child: CollectionSectionTitle(l10n.searchSongs)),
    ];
  }

  void _showAlbumMenu(
    BuildContext context,
    ArtistAlbumSection section,
    Offset? position,
  ) => showArtistAlbumMenu(
    context,
    ref,
    section,
    position,
    onPlay: () => _playAlbum(section),
  );

  Future<void> _playAlbum(ArtistAlbumSection section) async {
    final songs = [for (final song in await _playable(section.items)) song.$2];
    if (!mounted) return;
    if (songs.isEmpty) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.collectionNothingPlayable),
      );
      return;
    }
    await ref.read(musicPlayerControllerProvider).setShuffle(false);
    await _queue(songs, 0);
  }

  /// The covers of a mix's wide header and the song that leads them, or
  /// null while it spans too few albums for a collage.
  ({List<UnifiedLibraryItem> picks, UnifiedLibraryItem? lead, String? tint})?
  _collage() {
    if (!identical(_items, _collagedFrom)) {
      _collagedFrom = _items;
      _collageLead = null;
      _collagePicks = collagePicks(
        _items,
        album: collageItemKey,
        hasCover: (item) => _coverOf(item) != null,
      );
    }
    final picks = _collagePicks;
    if (picks.length < CoverCollage.fewest) return null;
    final playing = ref.watch(
      currentMediaItemProvider.select(
        (state) => state.value == null
            ? -1
            : _items.indexWhere(
                (item) => mediaItemPlaysRow(state.value, _rowKey(item)),
              ),
      ),
    );
    // The last song to play here keeps its place once the music moves on.
    if (playing >= 0) _collageLead = _items[playing];
    final lead = _collageLead;
    return (
      picks: picks,
      lead: lead,
      tint: (lead == null ? null : _coverOf(lead)) ?? _summary.cover,
    );
  }

  static String? _coverOf(UnifiedLibraryItem item) {
    final cover = (item.localCoverPath ?? item.coverUrl)?.trim();
    return cover == null || cover.isEmpty ? null : cover;
  }

  /// The header's More menu: the Library song actions for every song, with
  /// the Home pin.
  List<List<ContextMenuAction>> _moreMenuGroups(BuildContext context) {
    final groups = libraryTrackMenuGroups(
      context,
      ref,
      items: _items,
      onPlay: () => _play(0),
    );
    final pin = switch (widget) {
      LibraryMixScreen(:final genre?) => homePinOfBrowseEntry(
        genre,
        HomePinKind.genre,
      ),
      LibraryMixScreen(:final artist?) => HomePin.artist(
        name: artist,
        cover: _summary.cover,
      ),
      _ => null,
    };
    if (pin != null && groups.isNotEmpty) {
      groups.first.add(homePinMenuAction(context, ref, pin));
    }
    return groups;
  }

  /// The [LibraryMixScreen.artistSongs] bar: Shuffle and the song actions,
  /// with the field at its end on a computer.
  Widget _buildSongsToolbar(BuildContext context) {
    final l10n = context.l10n;
    final desktop = isDesktopPlatform;
    return AppSliverHeader.page(
      title: _title(l10n),
      actions: [
        if (ref.watch(playerUiEnabledProvider))
          IconButton(
            tooltip: l10n.actionShuffle,
            icon: const Icon(Icons.shuffle),
            onPressed: _items.isEmpty ? null : _shuffle,
          ),
        Builder(
          builder: (button) => IconButton(
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            icon: const Icon(CupertinoIcons.ellipsis),
            onPressed: _items.isEmpty
                ? null
                : () => showHeaderMenu(
                    button,
                    subject: libraryTrackMenuSubject(
                      context,
                      _items,
                      title: _title(l10n),
                    ),
                    groups: _moreMenuGroups(context),
                  ),
          ),
        ),
        if (desktop)
          SizedBox(
            width: DesktopWindowButtonRoom.searchWidth(context, buttons: 3),
            child: _buildSongsSearch(context),
          ),
      ],
    );
  }

  Widget _buildSongsSearch(BuildContext context) => AppSearchField(
    key: const ValueKey('artist-songs-search'),
    controller: _search,
    compact: isDesktopPlatform,
    autofocus: widget.artistSongs!.searching,
    hintText: context.l10n.libraryFindIn(widget.artist!),
    clearTooltip: context.l10n.dialogClear,
    samplesBackdrop: false,
    onChanged: (_) => _findSongs(),
    onClear: () {
      _search.clear();
      _findSongs();
    },
  );

  /// The [LibraryMixScreen.allArtists] toolbar: no title, the album sort
  /// and the [LibraryMixScreen.toolbarSearch] field.
  Widget _buildSectionsToolbar(BuildContext context) => AppSliverHeader.page(
    title: '',
    actions: [
      Builder(
        builder: (buttonContext) => IconButton(
          tooltip: context.l10n.searchSortTitle,
          icon: Icon(context.adaptiveIcon(Icons.sort)),
          onPressed: () => _chooseSectionSort(buttonContext),
        ),
      ),
      ?widget.toolbarSearch,
    ],
  );

  /// Orders the albums as the Library's album grid can, sharing its choice.
  void _chooseSectionSort(BuildContext buttonContext) {
    final l10n = context.l10n;
    final position = contextMenuPositionBelow(buttonContext);
    if (position == null) return;
    final current = ref.read(settingsProvider).libraryAlbumSortMode;
    showContextMenu(
      buttonContext,
      position: position,
      groups: [
        [
          for (final (mode, label, icon) in [
            ('a-z', l10n.searchSortTitleAZ, Icons.sort_by_alpha),
            ('latest', l10n.libraryRecentlyAdded, Icons.schedule),
            ('year-asc', l10n.libraryFilterSortYearAsc, Icons.event_outlined),
            ('year-desc', l10n.libraryFilterSortYearDesc, Icons.event_outlined),
          ])
            ContextMenuAction(
              icon: icon,
              label: label,
              checked: mode == current,
              onSelected: () => ref
                  .read(settingsProvider.notifier)
                  .setLibraryAlbumSortMode(mode),
            ),
        ],
      ],
    );
  }

  /// One All Artists artist: the name with Play, Shuffle and More, which
  /// play or open that artist alone.
  Widget _buildGroupHeader(
    BuildContext context,
    ArtistAlbumGroup group, {
    required bool first,
  }) {
    final l10n = context.l10n;
    final onOpen = widget.onOpenArtist;
    return DesktopArtistHeader.stacked(
      name: group.name,
      first: first,
      buttons: [
        DesktopArtistGlyphButton(
          icon: Icons.play_arrow_rounded,
          tooltip: l10n.tooltipPlay,
          onPressed: () => _playGroup(group, shuffle: false),
        ),
        if (ref.watch(playerUiEnabledProvider))
          DesktopArtistGlyphButton(
            icon: Icons.shuffle,
            tooltip: l10n.actionShuffle,
            onPressed: () => _playGroup(group, shuffle: true),
          ),
        if (onOpen != null)
          Builder(
            builder: (buttonContext) => DesktopArtistGlyphButton(
              icon: Icons.more_horiz,
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              onPressed: () {
                final position = contextMenuPositionBelow(buttonContext);
                if (position == null) return;
                showContextMenu(
                  context,
                  position: position,
                  title: group.name,
                  groups: [
                    [
                      ContextMenuAction(
                        icon: Icons.open_in_new,
                        label: l10n.desktopMenuOpen,
                        onSelected: () => onOpen(group.name),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  /// Plays one All Artists artist's songs in the order shown, or shuffled.
  Future<void> _playGroup(
    ArtistAlbumGroup group, {
    required bool shuffle,
  }) async {
    final songs = [for (final song in await _playable(group.items)) song.$2];
    if (!mounted) return;
    if (songs.isEmpty) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.collectionNothingPlayable),
      );
      return;
    }
    final controller = ref.read(musicPlayerControllerProvider);
    if (shuffle) {
      await _queue(songs, Random().nextInt(songs.length));
      await controller.setShuffle(true);
    } else {
      await controller.setShuffle(false);
      await _queue(songs, 0);
    }
  }

  /// One album: its cover and heading over the artist's songs on it, in the
  /// album page's rows.
  Widget _buildAlbumSection(
    BuildContext context,
    ArtistAlbumSection section, {
    required String albumArtist,
  }) {
    final album = section.album;
    return DesktopArtistAlbumSection(
      key: ValueKey('artist-album:${album.source}:${album.key}'),
      section: section,
      onOpen: () => openLibraryAlbum(context, album),
      buttons: [
        Builder(
          builder: (buttonContext) => DesktopArtistGlyphButton(
            icon: Icons.more_horiz,
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            onPressed: () {
              final position = contextMenuPositionBelow(buttonContext);
              if (position != null) _showAlbumMenu(context, section, position);
            },
          ),
        ),
      ],
      songs: _buildAlbumTable(context, section, albumArtist: albumArtist),
    );
  }

  /// An album's songs. A click marks one, a double click plays the artist's
  /// songs from it in the order shown.
  Widget _buildAlbumTable(
    BuildContext context,
    ArtistAlbumSection section, {
    required String? albumArtist,
    bool striped = false,
  }) => SliverTrackTable(
    rows: _desktopRows[section.items] ??= [
      for (final item in section.items)
        TrackTableRow(
          id: item.id,
          number: item.localItem?.trackNumber ?? item.historyItem?.trackNumber,
          disc: item.localItem?.discNumber ?? item.historyItem?.discNumber,
          title: item.trackName,
          artist: item.artistName,
          explicit:
              item.localItem?.explicit ?? item.historyItem?.explicit ?? false,
          duration: switch (_durationSeconds(item)) {
            final seconds? when seconds > 0 => Duration(seconds: seconds),
            _ => null,
          },
          playback: mediaItemPlaybackUiProvider(_rowKey(item)),
          favorite: libraryCollectionsProvider.select(
            (state) => state.containsLovedKey(item.collectionKey),
          ),
          onToggleFavorite: () => ref
              .read(libraryCollectionsProvider.notifier)
              .toggleLoved(item.toTrack()),
        ),
    ],
    columns: const [
      TrackTableColumn.number,
      TrackTableColumn.title,
      TrackTableColumn.duration,
    ],
    selectedIds: selectedIds,
    albumLayout: true,
    albumCompact: true,
    albumStriped: striped,
    // A song shows its artist only when it credits others too.
    albumArtist: albumArtist,
    markedRow: _markedRow,
    onSelect: applyDesktopClick,
    onActivate: (id) => _play(_shownIndex(section, id)),
    songDrag: _songDrag,
    onContextMenu: (id, position) {
      showSelectionMenu(
        id,
        () => showContextMenu(
          context,
          position: position,
          subject: libraryTrackMenuSubject(context, _selectedItems),
          groups: libraryTrackMenuGroups(
            context,
            ref,
            items: _selectedItems,
            onPlay: () => _play(_shownIndex(section, id)),
            onDone: exitSelectionMode,
            onReEnrich: _reEnrichSelected,
            onConvert: () => _convertSelected(this.context),
            onDelete: _deleteSelected,
          ),
        ),
      );
    },
  );

  Widget _buildTrackList(BuildContext context) {
    final tokens = context.tokens;
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: collectionListInset(context),
      ).copyWith(top: collectionSongsTopGap(context)),
      sliver: SliverList.builder(
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final item = _items[index];
          // Material joins the filled rows into one connected list.
          return TrackCardSegment.at(
            key: ValueKey(item.id),
            index: index,
            count: _items.length,
            child: slideSelectRow(
              item.id,
              Consumer(
                builder: (context, ref, _) {
                  final playback = ref.watch(
                    mediaItemPlaybackUiProvider(_rowKey(item)),
                  );
                  return TrackCard(
                    style: collectionTrackCardStyle(context),
                    leadingArtwork: true,
                    leadingWidth: tokens.coverCompact,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.radiusThumb),
                      child: LibraryItemArtwork(
                        item: item,
                        size: tokens.coverCompact,
                      ),
                    ),
                    title: item.trackName,
                    subtitle: Text(
                      item.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    columns: SongColumns.of(
                      context,
                      album: item.albumName,
                      time: switch (_durationSeconds(item)) {
                        final seconds? when seconds > 0 => formatClock(seconds),
                        _ => null,
                      },
                    ),
                    isCurrent: playback.isCurrent,
                    isPlaying: playback.isPlaying,
                    isSelectionMode: isSelectionMode,
                    isSelected: selectedIds.contains(item.id),
                    // A long press selects, as on the album pages.
                    onTap: isSelectionMode
                        ? () => toggleSelection(item.id)
                        : playback.isCurrent
                        ? () => ref
                              .read(musicPlayerControllerProvider)
                              .togglePlayPause(playback.isPlaying)
                        : () => _play(index),
                    onLongPress: () => holdToSelect(item.id),
                    queueSwipe: libraryItemQueueSwipe(ref, item),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  /// The desktop song table: a click selects, a double click plays from
  /// the song, a right click opens the Library song menu.
  Widget _buildDesktopTable(BuildContext context, List<String> ids) {
    final artistPage = _artistPage(context);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: collectionListInset(context)),
      sliver: SliverTrackTable(
        // The Songs heading stands for the columns' names.
        showHeader: !artistPage,
        rows: _desktopRows[_items] ??= [
          for (final (index, item) in _items.indexed)
            TrackTableRow(
              id: item.id,
              number: index + 1,
              title: item.trackName,
              artist: item.artistName,
              album: item.albumName,
              duration: switch (_durationSeconds(item)) {
                final seconds? when seconds > 0 => Duration(seconds: seconds),
                _ => null,
              },
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LibraryItemArtwork(item: item, size: 32, iconSize: 16),
              ),
              cover: collageItemKey(item),
              playback: mediaItemPlaybackUiProvider(_rowKey(item)),
            ),
        ],
        columns: [
          TrackTableColumn.number,
          TrackTableColumn.title,
          // Every song is this artist's, whoever else it credits.
          if (!artistPage) TrackTableColumn.artist,
          TrackTableColumn.album,
          TrackTableColumn.duration,
        ],
        // Every row has the same cover and one line of text.
        uniformRowHeight: true,
        selectedIds: selectedIds,
        onSelect: applyDesktopClick,
        onActivate: (id) => _play(ids.indexOf(id)),
        songDrag: _songDrag,
        onContextMenu: (id, position) {
          showSelectionMenu(
            id,
            () => showContextMenu(
              context,
              position: position,
              subject: libraryTrackMenuSubject(context, _selectedItems),
              groups: libraryTrackMenuGroups(
                context,
                ref,
                items: _selectedItems,
                onPlay: () => _play(ids.indexOf(id)),
                onDone: exitSelectionMode,
                onReEnrich: _reEnrichSelected,
                onConvert: () => _convertSelected(this.context),
                onDelete: _deleteSelected,
              ),
            ),
          );
        },
      ),
    );
  }

  PlaybackRowKey _rowKey(UnifiedLibraryItem item) => (
    id: item.localItem?.id ?? item.historyItem?.id ?? item.id,
    path: item.filePath,
  );

  static int? _durationSeconds(UnifiedLibraryItem item) =>
      item.historyItem?.duration ?? item.localItem?.duration;

  /// The mix's songs (or [items]) whose files can still play, each with its
  /// position in that list.
  Future<List<(int, PlayableMedia)>> _playable([
    List<UnifiedLibraryItem>? items,
  ]) async {
    final shown = items ?? _shown;
    final present = await Future.wait([
      for (final item in shown) fileExists(item.filePath),
    ]);
    return [
      for (final (index, item) in shown.indexed)
        if (present[index])
          if (item.localItem case final local?)
            (index, playableFromLocal(local))
          else if (item.historyItem case final history?)
            (index, playableFromHistory(history)),
    ];
  }

  /// [songs] of [_shown] with each song once: where it first shows from
  /// [from] on, else where it first shows.
  List<(int, PlayableMedia)> _onceEach(
    List<(int, PlayableMedia)> songs,
    int from,
  ) {
    final kept = <String, int>{};
    for (final (position, (index, _)) in songs.indexed) {
      final id = _shown[index].id;
      final previous = kept[id];
      if (previous == null || (songs[previous].$1 < from && index >= from)) {
        kept[id] = position;
      }
    }
    if (kept.length == songs.length) return songs;
    final keep = kept.values.toSet();
    return [
      for (final (position, song) in songs.indexed)
        if (keep.contains(position)) song,
    ];
  }

  /// Plays the mix as the queue, from the song at [index] or the nearest
  /// playable one after it.
  Future<void> _play(int index) async {
    final songs = _onceEach(await _playable(), index);
    if (!mounted) return;
    final start = songs.indexWhere((song) => song.$1 >= index);
    if (start < 0) {
      // Nothing from this song on can play; the list does not wrap around.
      showAppSnackBar(
        context,
        content: Text(
          songs.isEmpty
              ? context.l10n.collectionNothingPlayable
              : context.l10n.snackbarFileNotFound,
        ),
      );
      return;
    }
    final controller = ref.read(musicPlayerControllerProvider);
    await controller.setShuffle(false);
    await _queue([for (final song in songs) song.$2], start);
  }

  Future<void> _shuffle() async {
    final songs = _onceEach(await _playable(), 0);
    if (!mounted) return;
    if (songs.isEmpty) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.collectionNothingPlayable),
      );
      return;
    }
    final controller = ref.read(musicPlayerControllerProvider);
    await _queue([
      for (final song in songs) song.$2,
    ], Random().nextInt(songs.length));
    await controller.setShuffle(true);
  }

  /// Plays [songs] as the queue; a mix's queue counts how its songs go.
  Future<void> _queue(List<PlayableMedia> songs, int initialIndex) {
    final controller = ref.read(musicPlayerControllerProvider);
    return switch (widget.view?.mix) {
      final mix? => controller.playMix(
        mix.kind,
        songs,
        initialIndex: initialIndex,
      ),
      null => controller.playAll(songs, initialIndex: initialIndex),
    };
  }

  Future<void> _saveAsPlaylist(BuildContext context) =>
      showAddTracksToPlaylistSheet(
        Navigator.of(context, rootNavigator: true).context,
        ref,
        [for (final item in _items) item.toTrack()],
        playlistNamePrefill: _title(context.l10n),
      );
}
