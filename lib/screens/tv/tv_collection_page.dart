import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/tv/tv_collection.dart';
import 'package:mornye/screens/tv/tv_library_page.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_controls.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// Opens [collection] on its own page. [from] is where its cover is now.
TvPageRoute<void> openTvCollection(
  BuildContext context,
  TvCollection collection, [
  ValueGetter<Rect?>? from,
]) => pushTvPage<void>(
  context,
  (_) => TvCollectionPage(collection: collection),
  from: from,
);

/// The menu of [collection] where its cover stands in a list: play it, open
/// it, and what its own page has under More. [head] is what the list shows.
void showTvCollectionMenu(
  BuildContext cell,
  WidgetRef ref,
  TvCollection collection,
  TvCollectionHead head,
) {
  final l10n = cell.l10n;
  final page = Navigator.of(cell).context;
  Future<void> play({required bool shuffle}) async {
    try {
      await collection.play(page, ref, shuffle: shuffle);
    } catch (error) {
      if (page.mounted) showCannotOpenFileSnackBar(page, error);
    }
  }

  showContextMenu(
    cell,
    position: tvWindowRect(cell)?.center ?? Offset.zero,
    title: head.title,
    subtitle: head.subtitle,
    subject: _menuSubject(collection, head),
    groups: [
      [
        ContextMenuAction(
          icon: Icons.play_arrow,
          label: l10n.tooltipPlay,
          kind: MenuKind.play,
          onSelected: () => play(shuffle: false),
        ),
        ContextMenuAction(
          icon: Icons.shuffle,
          label: l10n.actionShuffle,
          kind: MenuKind.shuffle,
          onSelected: () => play(shuffle: true),
        ),
        ContextMenuAction(
          icon: Icons.open_in_new,
          label: l10n.desktopMenuOpen,
          onSelected: () => openTvCollection(page, collection),
        ),
      ],
      ...collection.more(page, ref),
    ],
  );
}

MenuSubject _menuSubject(TvCollection collection, TvCollectionHead head) =>
    MenuSubject(
      title: head.title,
      subtitle: head.subtitle,
      art: head.cover,
      icon: collection.round ? Icons.person_outline : Icons.album_outlined,
      round: collection.round,
    );

/// An album, a playlist, a mix or an artist: the cover at the left, and the
/// songs beside it.
class TvCollectionPage extends ConsumerStatefulWidget {
  const TvCollectionPage({super.key, required this.collection});

  final TvCollection collection;

  @override
  ConsumerState<TvCollectionPage> createState() => _TvCollectionPageState();
}

class _TvCollectionPageState extends ConsumerState<TvCollectionPage> {
  static const _coverSize = 280.0;

  /// The songs' left edge.
  static const _listStart = 338.0;
  final _cover = GlobalKey();

  /// The player holds the cover until it closes.
  bool _lent = false;

  /// What the page shows now, for its actions.
  late TvCollectionHead _head;
  List<TvSong>? _songs;

  TvCollection get _collection => widget.collection;

  @override
  void initState() {
    super.initState();
    unawaited(_collection.prepare(ref));
  }

  Rect? _coverRect() {
    final cover = _cover.currentContext;
    return cover == null ? null : tvWindowRect(cover);
  }

  void _play({int from = 0, bool shuffle = false}) {
    final page = Scaffold.of(context).context;
    final head = _head;
    final song = shuffle ? null : _songs?.elementAtOrNull(from);
    final route = openTvPlayer(
      context,
      from: _coverRect,
      starting: () async {
        try {
          await _collection.play(page, ref, from: from, shuffle: shuffle);
        } catch (error) {
          if (page.mounted) showCannotOpenFileSnackBar(page, error);
        }
      }(),
      intro: (
        title: song?.title ?? head.title,
        subtitle: song?.artist ?? head.subtitle,
        cover: head.cover,
        art: head.art,
        own: _collection is TvAlbumCollection,
      ),
    );
    if (route == null) return;
    setState(() => _lent = true);
    route.completed.whenComplete(() {
      if (mounted) setState(() => _lent = false);
    });
  }

  void _openSong(List<TvSong> songs, int index) =>
      ref.read(songs[index].playback).isCurrent
      ? openTvPlayer(context, from: _coverRect)
      : _play(from: index);

  void _showMore(BuildContext button) {
    final rect = tvWindowRect(button);
    final head = _head;
    showContextMenu(
      button,
      position: rect?.center ?? Offset.zero,
      title: head.title,
      subtitle: head.subtitle,
      subject: _menuSubject(_collection, head),
      groups: _collection.more(context, ref),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final head = _head = _collection.head(context, ref);
    final songs = _songs = _collection.songs(ref);
    final artist = _collection;
    return TvRoomTint(
      cover: head.cover,
      deep: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: tvContentStart,
            top: 92,
            child: Visibility.maintain(
              visible: !_lent,
              child: TvTravelCover(
                child: TvPicture(
                  key: _cover,
                  size: _coverSize,
                  round: _collection.round,
                  child: head.art(context, _coverSize),
                ),
              ),
            ),
          ),
          Positioned(
            left: tvContentStart,
            top: 390,
            width: 290,
            bottom: 0,
            child: TvArrive(
              shift: const Offset(0, 24),
              child: _Head(head: head, songs: songs),
            ),
          ),
          if (songs == null)
            const Positioned(
              left: _listStart,
              right: 48,
              top: 164,
              bottom: 0,
              child: Center(child: AppLoadingIndicator()),
            )
          else if (songs.isEmpty)
            Positioned(
              left: _listStart - 18,
              right: 0,
              top: 0,
              bottom: 0,
              child: TvEmpty(
                icon: Icons.music_note,
                title: l10n.libraryEmptySongsTitle,
              ),
            )
          else ...[
            Positioned(
              left: _listStart + 14,
              top: 92,
              right: 48,
              child: TvArrive(
                child: Row(
                  children: [
                    TvButton(
                      icon: Icons.play_arrow_rounded,
                      label: l10n.tooltipPlay,
                      tooltip: l10n.tooltipPlay,
                      autofocus: true,
                      onPressed: _play,
                    ),
                    const SizedBox(width: 12),
                    TvButton(
                      icon: Icons.shuffle,
                      label: l10n.actionShuffle,
                      tooltip: l10n.actionShuffle,
                      onPressed: () => _play(shuffle: true),
                    ),
                    if (artist is TvArtistCollection) ...[
                      const SizedBox(width: 12),
                      TvButton(
                        icon: Icons.album_outlined,
                        label: l10n.historyFilterAlbums,
                        tooltip: l10n.historyFilterAlbums,
                        onPressed: () => pushTvPage<void>(
                          context,
                          (_) => TvArtistAlbumsPage(artist: artist.artist.name),
                        ),
                      ),
                    ],
                    const SizedBox(width: 12),
                    Builder(
                      builder: (button) => TvButton(
                        icon: Icons.more_horiz,
                        tooltip: l10n.updateMore,
                        onPressed: () => _showMore(button),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: _listStart,
              right: 48,
              top: 156,
              bottom: 0,
              child: TvArrive(
                child: TvBelowEdge(
                  child: TvCells(
                    count: songs.length,
                    extent: 52,
                    padding: const EdgeInsets.only(top: 8, bottom: 40),
                    labelOf: (index) =>
                        '${songs[index].title}, ${songs[index].artist}',
                    onOpen: (_, index) => _openSong(songs, index),
                    onMenu: (cell, index) => songs[index].onMenu(
                      cell,
                      ref,
                      tvWindowRect(cell)?.center ?? Offset.zero,
                      () => _openSong(songs, index),
                    ),
                    builder: (context, index, focused) => _SongRow(
                      song: songs[index],
                      number: index + 1,
                      focused: focused,
                      subtitle: _collection is TvArtistCollection
                          ? songs[index].album
                          : songs[index].artist == head.subtitle
                          ? ''
                          : songs[index].artist,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.head, required this.songs});

  final TvCollectionHead head;
  final List<TvSong>? songs;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ink = TvInk.of(context);
    final songs = this.songs ?? const <TvSong>[];
    final minutes = songs.fold(0, (sum, song) => sum + song.seconds) ~/ 60;
    final facts = [
      ?head.year,
      if (songs.isNotEmpty) l10n.tracksCount(songs.length),
      if (minutes >= 60)
        l10n.podcastHoursMinutes(minutes ~/ 60, minutes % 60)
      else if (minutes > 0)
        l10n.listeningStatsMinutes(minutes),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          head.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: tvText(context, 28, height: 33, weight: FontWeight.w700),
        ),
        if (head.subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            head.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tvText(context, 19, height: 25),
          ),
        ],
        const SizedBox(height: 2),
        Text(
          facts,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: tvText(context, 16, height: 22, color: ink.quiet),
        ),
      ],
    );
  }
}

class _SongRow extends ConsumerWidget {
  const _SongRow({
    required this.song,
    required this.number,
    required this.focused,
    required this.subtitle,
  });

  final TvSong song;
  final int number;
  final bool focused;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = TvInk.of(context);
    final playback = ref.watch(song.playback);
    return TvRowCell(
      focused: focused,
      accent: playback.isCurrent,
      title: song.title,
      subtitle: subtitle,
      trailing: song.seconds > 0 ? formatClock(song.seconds) : '',
      leading: SizedBox(
        width: 28,
        child: Center(
          child: playback.isCurrent
              ? TvPlayingBars(playing: playback.isPlaying, focused: focused)
              : Text(
                  '$number',
                  style: tvText(
                    context,
                    16,
                    weight: FontWeight.w600,
                    figures: true,
                    color: focused ? ink.onFocusQuiet : ink.quiet,
                  ),
                ),
        ),
      ),
    );
  }
}

/// The moving bars at the song the player is on.
class TvPlayingBars extends StatelessWidget {
  const TvPlayingBars({
    super.key,
    required this.playing,
    required this.focused,
    this.size = 18,
  });

  final bool playing;
  final bool focused;
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TvRoom.toneOf(context),
    builder: (context, tone, _) => NowPlayingIndicator(
      playing: playing,
      size: size,
      color: focused ? TvInk.of(context).onFocus : tone.accent,
    ),
  );
}
