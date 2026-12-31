import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/folder_playlist_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/tv/tv_collection.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/add_library_folder.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/library_mix_cover.dart';
import 'package:mornye/widgets/tv/tv_art.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_controls.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';

/// Where the covers and rows of the Library start, under its tabs.
const double _listTop = 82;

/// The Library on a television in the Material style: its albums, artists,
/// playlists and songs, one part at a time.
class TvLibraryPage extends ConsumerStatefulWidget {
  const TvLibraryPage({super.key});

  @override
  ConsumerState<TvLibraryPage> createState() => _TvLibraryPageState();
}

class _TvLibraryPageState extends ConsumerState<TvLibraryPage> {
  final _tabs = FocusNode(debugLabel: 'TV Library tabs');
  final _cells = FocusNode(debugLabel: 'TV Library');

  /// The cover the remote is on, which lights the room.
  final _cover = ValueNotifier<String?>(null);
  int _part = 0;
  bool _inCells = false;

  @override
  void initState() {
    super.initState();
    _cells.addListener(_cellsChanged);
  }

  void _cellsChanged() {
    if (_cells.hasFocus != _inCells) {
      setState(() => _inCells = _cells.hasFocus);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _cells.dispose();
    _cover.dispose();
    super.dispose();
  }

  void _light(String? cover) {
    if (cover != null) _cover.value = cover;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      // Back in the covers returns to the tabs first.
      canPop: !_inCells,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _tabs.requestFocus();
      },
      child: TvEntry(
        node: _tabs,
        child: ValueListenableBuilder(
          valueListenable: _cover,
          builder: (context, cover, child) =>
              TvRoomTint(cover: cover, child: child!),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: _listTop,
                bottom: 0,
                child: switch (_part) {
                  0 => _EntryGrid(
                    key: const ValueKey('albums'),
                    artist: null,
                    artists: false,
                    focusNode: _cells,
                    onLight: _light,
                  ),
                  1 => _EntryGrid(
                    key: const ValueKey('artists'),
                    artist: null,
                    artists: true,
                    focusNode: _cells,
                    onLight: _light,
                  ),
                  2 => _PlaylistGrid(focusNode: _cells, onLight: _light),
                  _ => _SongList(focusNode: _cells, onLight: _light),
                },
              ),
              Positioned(
                left: 14,
                top: 26,
                child: Row(
                  children: [
                    TvTabs(
                      focusNode: _tabs,
                      selected: _part,
                      onSelected: (part) => setState(() => _part = part),
                      labels: [
                        l10n.historyFilterAlbums,
                        l10n.searchArtists,
                        l10n.searchPlaylists,
                        l10n.searchSongs,
                      ],
                    ),
                    TvButton(
                      icon: Icons.download_outlined,
                      tooltip: l10n.libraryDownloads,
                      filled: false,
                      size: const Size(48, 44),
                      onPressed: () => pushPage<void>(
                        context,
                        (_) => const Scaffold(
                          body: QueueTab(librarySection: 'downloads'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The albums of one artist.
class TvArtistAlbumsPage extends StatefulWidget {
  const TvArtistAlbumsPage({super.key, required this.artist});

  final String artist;

  @override
  State<TvArtistAlbumsPage> createState() => _TvArtistAlbumsPageState();
}

class _TvArtistAlbumsPageState extends State<TvArtistAlbumsPage> {
  final _cells = FocusNode(debugLabel: 'TV artist albums');
  final _cover = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _cells.dispose();
    _cover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _cover,
    builder: (context, cover, child) => TvRoomTint(cover: cover, child: child!),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: _listTop,
          bottom: 0,
          child: _EntryGrid(
            artist: widget.artist,
            artists: false,
            focusNode: _cells,
            autofocus: true,
            onLight: (cover) {
              if (cover != null) _cover.value = cover;
            },
          ),
        ),
        Positioned(
          left: tvContentStart,
          top: 28,
          // The song that plays stands at the end of the line.
          width: 500,
          child: Text(
            widget.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tvText(context, 28, height: 40, weight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// The covers of a part of the Library, five in a row.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.count,
    required this.focusNode,
    this.autofocus = false,
    required this.title,
    required this.subtitle,
    required this.art,
    this.round = false,
    required this.onAt,
    required this.onOpen,
    this.onMenu,
    this.onNearEnd,
    this.letterOf,
  });

  static const coverSize = 142.0;

  final int count;
  final FocusNode focusNode;
  final bool autofocus;
  final String Function(int index) title;
  final String Function(int index) subtitle;
  final Widget Function(BuildContext context, int index) art;
  final bool round;
  final ValueChanged<int> onAt;
  final void Function(int index, ValueGetter<Rect?> from) onOpen;
  final void Function(BuildContext cell, int index)? onMenu;
  final VoidCallback? onNearEnd;
  final String Function(int index)? letterOf;

  @override
  Widget build(BuildContext context) => TvBelowEdge(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: tvContentStart),
      // Five covers and the space between them.
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(
          width: 790,
          child: TvCells(
            focusNode: focusNode,
            autofocus: autofocus,
            count: count,
            columns: 5,
            gap: 20,
            extent: 212,
            highlight: false,
            padding: const EdgeInsets.only(top: 16, bottom: 27),
            labelOf: (index) => '${title(index)}, ${subtitle(index)}',
            onAt: (index) {
              if (index != null) onAt(index);
            },
            onNearEnd: onNearEnd,
            letterOf: letterOf,
            onOpen: (cell, index) => onOpen(index, () => tvPictureRect(cell)),
            onMenu: onMenu,
            builder: (context, index, focused) => TvCoverCell(
              size: coverSize,
              focused: focused,
              round: round,
              title: title(index),
              subtitle: subtitle(index),
              art: art(context, index),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The first letter a name is filed under.
String _letterOf(String name) {
  final letter = name.trim().characters.firstOrNull?.toUpperCase() ?? '';
  return RegExp(r'\p{L}', unicode: true).hasMatch(letter) ? letter : '#';
}

/// The albums or the artists of the Library, read page by page.
class _EntryGrid extends ConsumerWidget {
  const _EntryGrid({
    super.key,
    required this.artist,
    required this.artists,
    required this.focusNode,
    this.autofocus = false,
    required this.onLight,
  });

  /// The one whose albums these are, null for all of them.
  final String? artist;
  final bool artists;
  final FocusNode focusNode;
  final bool autofocus;
  final ValueChanged<String?> onLight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sort = ref.watch(
      settingsProvider.select(
        (s) => artists
            ? s.libraryArtistSort
            : artist != null
            ? s.libraryArtistAlbumSort
            : s.libraryAlbumSortMode,
      ),
    );
    final provider = libraryBrowseProvider((
      artists: artists,
      artist: artist,
      search: '',
      sort: sort,
      limit: 40,
      completeness: null,
      source: null,
    ));
    final state = ref.watch(provider);
    final entries = state.value?.entries;
    if (entries == null) {
      return state.hasError
          ? TvEmpty(icon: Icons.error_outline, title: l10n.errorStateTitle)
          : const _Reading();
    }
    if (entries.isEmpty) return _Empty(focusNode: focusNode);
    String title(int index) =>
        entries[index].name.isEmpty ? l10n.unknownTitle : entries[index].name;
    TvCollection collection(int index) => artists
        ? TvArtistCollection(entries[index])
        : TvAlbumCollection(entries[index]);
    return _Grid(
      count: entries.length,
      focusNode: focusNode,
      autofocus: autofocus,
      round: artists,
      title: title,
      subtitle: (index) {
        final entry = entries[index];
        if (artists) return l10n.tracksCount(entry.trackCount);
        return artist == null
            ? entry.artist
            : entry.year?.toString() ?? l10n.tracksCount(entry.trackCount);
      },
      art: (_, index) => TvEntryArt(
        entries[index],
        size: _Grid.coverSize,
        icon: artists ? Icons.person_outline : Icons.album_outlined,
      ),
      letterOf: sort == 'a-z' ? (index) => _letterOf(title(index)) : null,
      onAt: (index) => onLight(tvEntryCover(entries[index])),
      onNearEnd: state.value!.hasMore
          ? () => unawaited(ref.read(provider.notifier).loadMore())
          : null,
      onOpen: (index, from) =>
          openTvCollection(context, collection(index), from),
      onMenu: (cell, index) => showTvCollectionMenu(
        cell,
        ref,
        collection(index),
        collection(index).head(cell, ref),
      ),
    );
  }
}

/// A playlist as a cover of the grid. One without a page of the television
/// has [open] in place of [collection].
typedef _Playlist = ({
  TvCollectionHead head,
  int? count,
  TvCollection? collection,
  VoidCallback? open,
});

class _PlaylistGrid extends ConsumerWidget {
  const _PlaylistGrid({required this.focusNode, required this.onLight});

  final FocusNode focusNode;
  final ValueChanged<String?> onLight;

  _Playlist _collection(
    BuildContext context,
    WidgetRef ref,
    TvCollection collection,
    int count,
  ) => (
    head: collection.head(context, ref),
    count: count,
    collection: collection,
    open: null,
  );

  _Playlist _page(
    BuildContext context,
    WidgetBuilder page, {
    required String title,
    String subtitle = '',
    int? count,
    required IconData icon,
  }) => (
    head: (
      title: title,
      subtitle: subtitle,
      year: null,
      cover: null,
      art: (_, size) => TvArtIcon(icon, size: size),
    ),
    count: count,
    collection: null,
    open: () => pushPage<void>(context, page),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (loaded, loved, wishlist, playlists) = ref.watch(
      libraryCollectionsProvider.select(
        (s) => (s.isLoaded, s.lovedCount, s.wishlistCount, s.playlists),
      ),
    );
    final folders = ref.watch(folderPlaylistsProvider).value ?? const [];
    if (!loaded) return const _Reading();
    final items = <_Playlist>[
      if (loved > 0)
        _collection(context, ref, const TvPlaylistCollection.loved(), loved),
      for (final playlist in sortPlaylists(
        playlists,
        ref.watch(playlistSortProvider),
        ref.watch(playlistOrderProvider),
      ))
        _collection(
          context,
          ref,
          TvPlaylistCollection(playlist.id),
          playlist.trackCount,
        ),
      if (wishlist > 0)
        _page(
          context,
          (_) => const LibraryTracksFolderScreen(
            mode: LibraryTracksFolderMode.wishlist,
          ),
          title: l10n.collectionWishlist,
          count: wishlist,
          icon: Icons.bookmark_outline,
        ),
      for (final file in folders)
        _page(
          context,
          (_) => FolderPlaylistScreen(playlist: file),
          title: file.name,
          subtitle: file.source.displayName,
          icon: Icons.folder_outlined,
        ),
    ];
    if (items.isEmpty) {
      return TvEmpty(
        icon: Icons.queue_music,
        title: l10n.collectionNoPlaylistsYet,
      );
    }
    return _Grid(
      count: items.length,
      focusNode: focusNode,
      title: (index) => items[index].head.title,
      subtitle: (index) => switch (items[index].count) {
        final count? => l10n.collectionPlaylistTracks(count),
        null => items[index].head.subtitle,
      },
      art: (context, index) => items[index].head.art(context, _Grid.coverSize),
      onAt: (index) => onLight(items[index].head.cover),
      onOpen: (index, from) {
        if (items[index].collection case final collection?) {
          openTvCollection(context, collection, from);
        } else {
          items[index].open?.call();
        }
      },
      onMenu: (cell, index) {
        if (items[index].collection case final collection?) {
          showTvCollectionMenu(cell, ref, collection, items[index].head);
        }
      },
    );
  }
}

/// Every song of the Library by its name. OK plays on from there.
class _SongList extends ConsumerWidget {
  const _SongList({required this.focusNode, required this.onLight});

  final FocusNode focusNode;
  final ValueChanged<String?> onLight;

  void _open(
    BuildContext context,
    WidgetRef ref,
    List<UnifiedLibraryItem> songs,
    int index,
    BuildContext cell,
  ) {
    final song = songs[index];
    Rect? from() => tvPictureRect(cell);
    if (ref.read(TvSong.library(song).playback).isCurrent) {
      openTvPlayer(context, from: from);
      return;
    }
    openTvPlayer(
      context,
      from: from,
      starting: () async {
        try {
          await playTvSongs(ref, songs, from: index);
        } catch (error) {
          if (context.mounted) showCannotOpenFileSnackBar(context, error);
        }
      }(),
      intro: (
        title: song.trackName,
        subtitle: song.artistName,
        cover: tvSongCover(song),
        art: (_, size) =>
            LibraryItemArtwork(item: song, size: size, iconSize: 96),
        own: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(libraryAllSongsProvider);
    final songs = state.value;
    if (songs == null) {
      return state.hasError
          ? TvEmpty(
              icon: Icons.error_outline,
              title: context.l10n.errorStateTitle,
            )
          : const _Reading();
    }
    if (songs.isEmpty) return _Empty(focusNode: focusNode);
    return Padding(
      padding: const EdgeInsets.only(left: tvContentStart - 14, right: 48),
      child: TvBelowEdge(
        child: TvCells(
          focusNode: focusNode,
          count: songs.length,
          extent: 56,
          padding: const EdgeInsets.only(top: 10, bottom: 27),
          labelOf: (index) =>
              '${songs[index].trackName}, ${songs[index].artistName}',
          letterOf: (index) => _letterOf(songs[index].trackName),
          onAt: (index) {
            if (index != null) onLight(tvSongCover(songs[index]));
          },
          onOpen: (cell, index) => _open(context, ref, songs, index, cell),
          onMenu: (cell, index) => TvSong.library(songs[index]).onMenu(
            cell,
            ref,
            tvWindowRect(cell)?.center ?? Offset.zero,
            () => _open(context, ref, songs, index, cell),
          ),
          builder: (context, index, focused) =>
              _SongRow(song: songs[index], focused: focused),
        ),
      ),
    );
  }
}

class _SongRow extends ConsumerWidget {
  const _SongRow({required this.song, required this.focused});

  final UnifiedLibraryItem song;
  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = TvSong.library(song);
    final playback = ref.watch(row.playback);
    return TvRowCell(
      focused: focused,
      accent: playback.isCurrent,
      title: row.title,
      subtitle: row.artist,
      trailing: row.seconds > 0 ? formatClock(row.seconds) : '',
      end: playback.isCurrent
          ? TvPlayingBars(playing: playback.isPlaying, focused: focused)
          : null,
      leading: TvPicture(
        size: 40,
        radius: 8,
        child: LibraryItemArtwork(item: song, size: 40, iconSize: 20),
      ),
    );
  }
}

/// A Library without songs, and how to fill it.
class _Empty extends ConsumerWidget {
  const _Empty({required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return TvEmpty(
      icon: Icons.library_music_outlined,
      title: l10n.libraryEmptySongsTitle,
      message: l10n.libraryEmptySongsMessage,
      focusNode: focusNode,
      autofocus: false,
      actions: [
        (
          icon: Icons.create_new_folder_outlined,
          label: l10n.homeFirstAddFolder,
          onPressed: () => addLibraryFolder(context, ref),
        ),
      ],
    );
  }
}

/// Shown only once a part takes noticeably long to read.
class _Reading extends StatefulWidget {
  const _Reading();

  @override
  State<_Reading> createState() => _ReadingState();
}

class _ReadingState extends State<_Reading> {
  bool _late = false;
  late final Timer _wait;

  @override
  void initState() {
    super.initState();
    _wait = Timer(
      const Duration(milliseconds: 600),
      () => setState(() => _late = true),
    );
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _late
      ? const Center(child: AppLoadingIndicator())
      : const SizedBox.shrink();
}
