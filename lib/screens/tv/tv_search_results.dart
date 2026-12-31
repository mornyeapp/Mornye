import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/screens/tv/tv_collection.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/tv/tv_art.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// A row beside the letters.
sealed class _Row {
  const _Row();

  /// Tells it apart from the others, also after the list changed.
  Object get id;
  String get title;
}

/// Something of the Library.
class _Hit extends _Row {
  const _Hit(this.hit);

  final LibrarySearchHit hit;

  @override
  Object get id => (hit.kind, hit.source, hit.id);
  @override
  String get title => hit.title;
}

/// Something opened from a search before, to search for again.
class _Recent extends _Row {
  const _Recent(this.item);

  final RecentAccessItem item;

  @override
  Object get id => item.uniqueKey;
  @override
  String get title => item.name;
}

/// The way to the search beyond the Library.
class _Online extends _Row {
  const _Online(this.title);

  @override
  final String title;
  @override
  Object get id => _Online;
}

/// What the Library has for [query], or what was opened from a search
/// before while nothing is typed.
class TvSearchResults extends ConsumerStatefulWidget {
  const TvSearchResults({
    super.key,
    required this.query,
    required this.focusNode,
    required this.onSearch,
    required this.onOnline,
    required this.onLeave,
  });

  final String query;
  final FocusNode focusNode;

  /// Searches for a name of the list.
  final ValueChanged<String> onSearch;

  /// Searches online for [query].
  final VoidCallback onOnline;

  /// Left of the rows.
  final VoidCallback onLeave;

  @override
  ConsumerState<TvSearchResults> createState() => _TvSearchResultsState();
}

class _TvSearchResultsState extends ConsumerState<TvSearchResults> {
  static const _most = 12;

  /// In the order they are listed when they match equally well.
  static const _limits = {
    LibrarySearchKind.artists: 4,
    LibrarySearchKind.albums: 6,
    LibrarySearchKind.playlists: 3,
    LibrarySearchKind.songs: _most,
  };

  final _cells = GlobalKey<TvCellsState>();
  List<_Row> _rows = const [];

  /// The last answer. It stays while the next query is read.
  List<LibrarySearchHit> _hits = const [];

  LibrarySearchRequest _request(LibrarySearchKind kind) => (
    query: widget.query,
    kind: kind,
    limit: _limits[kind]!,
    offset: 0,
    source: null,
  );

  /// The matches of every kind, or null while they are read.
  List<LibrarySearchHit>? _read({bool typos = false}) {
    final found = <LibrarySearchHit>[];
    var reading = false;
    for (final kind in _limits.keys) {
      if (typos && !kind.supportsTypos) continue;
      final provider = typos
          ? libraryTypoSearchProvider
          : librarySearchProvider;
      final state = ref.watch(provider(_request(kind)));
      reading = reading || !state.hasValue && !state.hasError;
      found.addAll(state.value ?? const []);
    }
    return reading ? null : found;
  }

  /// Exact names first, then what starts with the query, then the rest. An
  /// album both scanned and downloaded opens one page, so it is one row.
  List<LibrarySearchHit> _ranked(List<LibrarySearchHit> hits) {
    final search = LibrarySearchQuery(widget.query);
    final seen = <Object>{};
    final groups = [
      <LibrarySearchHit>[],
      <LibrarySearchHit>[],
      <LibrarySearchHit>[],
    ];
    for (final hit in hits) {
      final id = hit.kind == LibrarySearchKind.songs
          ? (hit.kind, hit.source, hit.id)
          : (hit.kind, '', hit.id);
      if (!seen.add(id)) continue;
      groups[search.rank(hit.title).clamp(0, 2)].add(hit);
    }
    return groups.expand((group) => group).take(_most).toList();
  }

  List<_Row> _list(BuildContext context) {
    if (widget.query.isEmpty) {
      _hits = const [];
      return [
        for (final item
            in ref
                .watch(recentAccessProvider.select((state) => state.items))
                .take(_most))
          _Recent(item),
      ];
    }
    var found = _read();
    if (found != null &&
        found.isEmpty &&
        LibrarySearchQuery(widget.query).allowsTypos) {
      found = _read(typos: true);
    }
    if (found != null) _hits = _ranked(found);
    return [
      for (final hit in _hits) _Hit(hit),
      _Online(context.l10n.nowPlayingSearchLyricsOnline),
    ];
  }

  /// Keeps the remote on its row while others come in around it, and lets
  /// a new list start at its top.
  void _keepPlace(List<_Row> rows) {
    final cells = _cells.currentState;
    if (cells == null || _rows.isEmpty) return;
    final kept = widget.focusNode.hasFocus
        ? _rows.elementAtOrNull(cells.at)?.id
        : null;
    final place = kept == null ? 0 : rows.indexWhere((row) => row.id == kept);
    if (place == cells.at) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _cells.currentState?.moveTo(place < 0 ? 0 : place, animate: false);
      }
    });
  }

  void _open(BuildContext cell, int index) {
    switch (_rows[index]) {
      case _Online():
        widget.onOnline();
      case _Recent(:final item):
        widget.onSearch(item.name);
      case _Hit(:final hit):
        if (_collectionOf(hit) case final collection?) {
          openTvCollection(cell, collection, () => tvPictureRect(cell));
        } else {
          _play(cell, hit);
        }
    }
  }

  /// Plays a song with the other found ones around it.
  void _play(BuildContext cell, LibrarySearchHit hit) {
    Rect? from() => tvPictureRect(cell);
    final song = _songOf(hit);
    if (song != null && ref.read(TvSong.library(song).playback).isCurrent) {
      openTvPlayer(cell, from: from);
      return;
    }
    final entry = _entryOf(hit);
    openTvPlayer(
      cell,
      from: from,
      starting: _start(hit),
      intro: (
        title: hit.title,
        subtitle: hit.artist,
        cover: tvEntryCover(entry),
        art: (_, size) => TvEntryArt(entry, size: size, icon: Icons.music_note),
        own: true,
      ),
    );
  }

  Future<void> _start(LibrarySearchHit chosen) async {
    final hits = [
      for (final hit in _hits)
        if (hit.kind == LibrarySearchKind.songs) hit,
    ];
    final songs = await Future.wait([
      for (final hit in hits)
        ref.read(
          librarySearchTrackProvider((source: hit.source, id: hit.id)).future,
        ),
    ]);
    if (!mounted) return;
    final song = songs[hits.indexOf(chosen)];
    if (song == null) return;
    final found = songs.nonNulls.toList();
    await playTvSongs(ref, found, from: found.indexOf(song));
  }

  void _menu(BuildContext cell, int index) {
    final position = tvWindowRect(cell)?.center ?? Offset.zero;
    if (_rows[index] case _Hit(:final hit)) {
      final collection = _collectionOf(hit);
      if (collection == null) {
        final song = _songOf(hit);
        if (song == null) return;
        TvSong.library(
          song,
        ).onMenu(cell, ref, position, () => _play(cell, hit));
        return;
      }
      showContextMenu(
        cell,
        position: position,
        title: hit.title,
        subtitle: hit.artist,
        subject: MenuSubject(
          title: hit.title,
          subtitle: hit.artist,
          art: hit.cover,
          icon: _iconOf(hit.kind),
          round: collection.round,
        ),
        groups: collection.more(context, ref),
      );
    }
  }

  /// The song's record, which its row has read.
  UnifiedLibraryItem? _songOf(LibrarySearchHit hit) => ref
      .read(librarySearchTrackProvider((source: hit.source, id: hit.id)))
      .value;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    widget.onLeave();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rows = _list(context);
    _keepPlace(rows);
    _rows = rows;
    if (rows.isEmpty) return const SizedBox.expand();
    return Stack(
      children: [
        if (widget.query.isEmpty)
          Positioned(
            left: 14,
            top: 0,
            child: Text(
              l10n.searchRecentlySearched,
              style: tvText(
                context,
                16,
                height: 21,
                weight: FontWeight.w600,
                color: TvInk.of(context).quiet,
              ),
            ),
          ),
        Positioned.fill(
          top: 20,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: TvBelowEdge(
              child: TvCells(
                key: _cells,
                count: rows.length,
                extent: 60,
                padding: const EdgeInsets.only(top: 8, bottom: 40),
                focusNode: widget.focusNode,
                labelOf: (index) => [
                  rows[index].title,
                  if (_noteOf(l10n, rows[index]) case final note
                      when note.isNotEmpty)
                    note,
                ].join(', '),
                onOpen: _open,
                onMenu: _menu,
                builder: (context, index, focused) => _ResultCell(
                  key: ValueKey(rows[index].id),
                  row: rows[index],
                  note: _noteOf(l10n, rows[index]),
                  focused: focused,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The line under a row's title.
  String _noteOf(AppLocalizations l10n, _Row row) => switch (row) {
    _Online() => widget.query,
    _Recent(:final item) => [
      switch (item.type) {
        RecentAccessType.artist => l10n.recentTypeArtist,
        RecentAccessType.album => l10n.recentTypeAlbum,
        RecentAccessType.track => l10n.recentTypeSong,
        RecentAccessType.playlist => l10n.recentTypePlaylist,
      },
      if (item.type != RecentAccessType.artist &&
          (item.subtitle?.isNotEmpty ?? false))
        item.subtitle!,
    ].join(' · '),
    _Hit(:final hit) => switch (hit.kind) {
      LibrarySearchKind.artists => l10n.recentTypeArtist,
      LibrarySearchKind.playlists => l10n.recentTypePlaylist,
      LibrarySearchKind.songs => hit.artist,
      LibrarySearchKind.albums => [
        l10n.recentTypeAlbum,
        if (hit.artist.isNotEmpty) hit.artist,
      ].join(' · '),
    },
  };
}

IconData _iconOf(LibrarySearchKind kind) => switch (kind) {
  LibrarySearchKind.songs => Icons.music_note,
  LibrarySearchKind.albums => Icons.album_outlined,
  LibrarySearchKind.artists => Icons.person_outline,
  LibrarySearchKind.playlists => Icons.queue_music,
};

LibraryBrowseEntry _entryOf(LibrarySearchHit hit) => LibraryBrowseEntry(
  source: hit.source,
  key: hit.id,
  name: hit.title,
  artist: hit.artist,
  cover: hit.cover,
  samplePath: hit.samplePath,
  trackCount: hit.trackCount,
);

/// The page of a match, or null for a song.
TvCollection? _collectionOf(LibrarySearchHit hit) => switch (hit.kind) {
  LibrarySearchKind.albums => TvAlbumCollection(_entryOf(hit)),
  LibrarySearchKind.artists => TvArtistCollection(_entryOf(hit)),
  LibrarySearchKind.playlists => TvPlaylistCollection(hit.id),
  LibrarySearchKind.songs => null,
};

class _ResultCell extends ConsumerWidget {
  const _ResultCell({
    super.key,
    required this.row,
    required this.note,
    required this.focused,
  });

  static const _cover = 40.0;

  final _Row row;
  final String note;
  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var round = false;
    var seconds = 0;
    var current = false;
    Widget? bars;
    final Widget art;
    switch (row) {
      case _Online():
        art = const TvArtIcon(Icons.travel_explore, size: _cover * 1.5);
      case _Recent(:final item):
        round = item.type == RecentAccessType.artist;
        art = TvArt(
          item.imageUrl,
          size: _cover,
          icon: switch (item.type) {
            RecentAccessType.artist => Icons.person_outline,
            RecentAccessType.album => Icons.album_outlined,
            RecentAccessType.track => Icons.music_note,
            RecentAccessType.playlist => Icons.queue_music,
          },
        );
      case _Hit(:final hit):
        round = hit.kind == LibrarySearchKind.artists;
        final icon = _iconOf(hit.kind);
        final playlist = hit.kind != LibrarySearchKind.playlists
            ? null
            : ref.watch(
                libraryCollectionsProvider.select(
                  (s) => s.playlistById(hit.id),
                ),
              );
        art = playlist != null
            ? PlaylistCover(playlist: playlist, size: _cover)
            : TvEntryArt(_entryOf(hit), size: _cover, icon: icon);
        if (hit.kind == LibrarySearchKind.songs) {
          final song = ref
              .watch(
                librarySearchTrackProvider((source: hit.source, id: hit.id)),
              )
              .value;
          if (song != null) {
            final shown = TvSong.library(song);
            final playback = ref.watch(shown.playback);
            seconds = shown.seconds;
            current = playback.isCurrent;
            if (current) {
              bars = TvPlayingBars(
                playing: playback.isPlaying,
                focused: focused,
              );
            }
          }
        }
    }
    return TvRowCell(
      focused: focused,
      accent: current,
      title: row.title,
      subtitle: note,
      end: bars,
      trailing: seconds > 0 ? formatClock(seconds) : '',
      padding: const EdgeInsets.fromLTRB(14, 0, 18, 0),
      // The highlight has the colour a missing cover's sign is drawn in.
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: focused ? TvInk.of(context).onFocus : null,
          borderRadius: BorderRadius.circular(round ? _cover / 2 : 8),
        ),
        child: TvPicture(size: _cover, round: round, radius: 8, child: art),
      ),
    );
  }
}
