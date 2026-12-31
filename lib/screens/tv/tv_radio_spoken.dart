import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcasts_screen.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/utils/spoken_time_left.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audiobooks/audiobook_add_folder.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart';
import 'package:mornye/widgets/podcasts/podcast_show_tiles.dart';
import 'package:mornye/widgets/tv/tv_art.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_controls.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';

/// What stands at the end of a row: how far it was heard, from 0 to 1, and
/// how much is left.
typedef _SpokenState = ({double? heard, String note});

/// An episode, a show or a book as a row of the Radio page.
class _SpokenRow {
  const _SpokenRow({
    required this.title,
    this.subtitle = '',
    this.cover,
    required this.art,
    this.playing,
    required this.state,
    required this.onOpen,
    this.onMenu,
  });

  final String title;
  final String subtitle;

  /// The picture the room takes its colour from.
  final String? cover;
  final Widget Function(BuildContext context, double size) art;

  /// The episode or book whose row marks the one in the player.
  final String? playing;
  final _SpokenState Function(BuildContext context, WidgetRef ref) state;
  final void Function(BuildContext cell) onOpen;
  final void Function(BuildContext cell, Offset position)? onMenu;
}

/// Whether the player has the episode or book with this id.
final _spokenCurrentProvider = Provider.autoDispose.family<bool, String>(
  (ref, id) => ref.watch(
    currentMediaItemProvider.select((state) {
      final item = state.value;
      return item != null &&
          !mediaKindOf(item).isSong &&
          (item.id == id || mediaCollectionOf(item) == id);
    }),
  ),
);

/// Starts [play] with the player over the page, or opens the player when it
/// already has [row].
void _playRow(
  BuildContext cell,
  WidgetRef ref,
  _SpokenRow row,
  Future<void> Function() play,
) {
  Rect? from() => tvPictureRect(cell);
  if (ref.read(_spokenCurrentProvider(row.playing!))) {
    openTvPlayer(cell, from: from);
    return;
  }
  openTvPlayer(
    cell,
    from: from,
    starting: play(),
    intro: (
      title: row.title,
      subtitle: row.subtitle,
      cover: row.cover,
      art: row.art,
      own: true,
    ),
  );
}

/// Followed podcasts: what is half heard, what is new, then the shows.
class TvPodcasts extends ConsumerWidget {
  const TvPodcasts({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (loaded, shows) = ref.watch(
      podcastsProvider.select((state) => (state.isLoaded, state.shows)),
    );
    final started = ref.watch(podcastInProgressProvider);
    final latest = shows.isEmpty ? null : ref.watch(podcastLatestProvider);
    bool reads(AsyncValue<Object?>? value) =>
        value != null && !value.hasValue && !value.hasError;
    if (!loaded || reads(started) || reads(latest)) return const _Reading();
    final icon = radioTabPageIcon(RadioTabPage.podcasts, mornye: false);
    void find() => pushPage<void>(context, (_) => const PodcastsScreen());
    final unfinished = started.value ?? const [];
    final ids = {for (final view in unfinished) view.id};
    final rows = [
      for (final view in [
        ...unfinished,
        for (final view in latest?.value ?? const <PodcastEpisodeView>[])
          if (!ids.contains(view.id)) view,
      ])
        _episode(ref, view, icon),
      for (final show in shows) _show(context, show, icon),
    ];
    if (rows.isEmpty) {
      return TvEntry(
        node: focusNode,
        child: TvRoomTint(
          cover: null,
          child: TvEmpty(
            icon: icon,
            title: l10n.podcastEmptyTitle,
            focusNode: focusNode,
            actions: [
              (
                icon: Icons.search,
                label: l10n.podcastToolbarSearchHint,
                onPressed: find,
              ),
            ],
          ),
        ),
      );
    }
    return _SpokenList(
      focusNode: focusNode,
      rows: [
        ...rows,
        _action(Icons.search, l10n.podcastToolbarSearchHint, find),
      ],
    );
  }

  _SpokenRow _episode(WidgetRef ref, PodcastEpisodeView view, IconData icon) {
    final cover = view.episode.imageUrl ?? view.show.imageUrl;
    late final _SpokenRow row;
    return row = _SpokenRow(
      title: view.episode.title,
      subtitle: view.show.title,
      cover: cover,
      art: (_, size) => TvArt(cover, size: size, icon: icon),
      playing: view.id,
      state: (context, _) {
        final progress = view.isInProgress ? view.progress : null;
        final length = view.episode.duration ?? Duration.zero;
        return (
          heard: progress?.fraction,
          note: progress != null && progress.duration > Duration.zero
              ? spokenTimeLeft(context.l10n, progress.remaining)
              : view.isPlayed
              ? context.l10n.podcastPlayed
              : length > Duration.zero
              ? spokenLength(context.l10n, length)
              : '',
        );
      },
      onOpen: (cell) => _playRow(
        cell,
        ref,
        row,
        () => playEpisode(ref, view.episode, view.show),
      ),
      onMenu: (cell, position) =>
          showPodcastEpisodeMenu(cell, ref, view, position: position),
    );
  }

  _SpokenRow _show(
    BuildContext context,
    PodcastShowSummary summary,
    IconData icon,
  ) {
    final show = summary.show;
    return _SpokenRow(
      title: show.title,
      subtitle: show.author,
      cover: show.imageUrl,
      art: (_, size) => TvArt(show.imageUrl, size: size, icon: icon),
      state: (context, _) => (
        heard: null,
        note: summary.newEpisodes > 0
            ? context.l10n.podcastNewCount(summary.newEpisodes)
            : summary.episodes > 0
            ? context.l10n.podcastEpisodeCount(summary.episodes)
            : '',
      ),
      onOpen: (_) => unawaited(openPodcastShow(context, show.feedUrl)),
    );
  }
}

/// The audiobooks of the device: the started ones, then the others.
class TvAudiobooks extends ConsumerWidget {
  const TvAudiobooks({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (loaded, scanning, hasFolders) = ref.watch(
      audiobooksProvider.select(
        (state) => (state.isLoaded, state.isScanning, state.folders.isNotEmpty),
      ),
    );
    final books = ref.watch(
      audiobooksSortedProvider(ref.watch(audiobookSortProvider)),
    );
    final started = ref.watch(audiobooksInProgressProvider);
    if (!loaded ||
        books.isEmpty && scanning ||
        !started.hasValue && !started.hasError) {
      return const _Reading();
    }
    void add() => unawaited(addAudiobookFolder(context, ref));
    if (books.isEmpty) {
      return TvEntry(
        node: focusNode,
        child: TvRoomTint(
          cover: null,
          child: TvEmpty(
            icon: audiobookIcon(mornye: false),
            title: hasFolders
                ? l10n.audiobookNoBooksTitle
                : l10n.audiobookEmptyTitle,
            message: hasFolders
                ? l10n.audiobookNoBooksMessage
                : l10n.audiobookEmptyMessage,
            focusNode: focusNode,
            actions: [
              if (hasFolders)
                (
                  icon: Icons.refresh,
                  label: l10n.audiobookRescan,
                  onPressed: () =>
                      unawaited(ref.read(audiobooksProvider.notifier).rescan()),
                ),
              (
                icon: Icons.create_new_folder_outlined,
                label: l10n.audiobookAddFolder,
                onPressed: add,
              ),
            ],
          ),
        ),
      );
    }
    final first = [...?started.value?.map((entry) => entry.book)];
    final ids = {for (final book in first) book.id};
    return _SpokenList(
      focusNode: focusNode,
      rows: [
        for (final book in first) _book(ref, book),
        for (final book in books)
          if (!ids.contains(book.id)) _book(ref, book),
        _action(Icons.create_new_folder_outlined, l10n.audiobookAddFolder, add),
      ],
    );
  }

  _SpokenRow _book(WidgetRef ref, Audiobook book) {
    late final _SpokenRow row;
    return row = _SpokenRow(
      title: book.title,
      subtitle: book.author,
      cover: book.coverPath,
      art: (_, size) => AudiobookCover(book: book, size: size, radius: 0),
      playing: book.id,
      state: (context, ref) {
        final progress = ref.watch(audiobookProgressProvider(book.id)).value;
        final left = progress != null && progress.inProgress;
        return (
          heard: left ? progress.fraction : null,
          note: left && progress.remaining > Duration.zero
              ? context.l10n.audiobookTimeLeft(
                  audiobookLength(context, progress.remaining),
                )
              : progress?.finished ?? false
              ? context.l10n.audiobookFinished
              : book.duration > Duration.zero
              ? audiobookLength(context, book.duration)
              : '',
        );
      },
      onOpen: (cell) => _playRow(cell, ref, row, () => playBook(ref, book)),
      onMenu: (cell, position) =>
          unawaited(showAudiobookMenu(cell, ref, book, position)),
    );
  }
}

/// The last row of a list: a way to more of what it holds.
_SpokenRow _action(IconData icon, String label, VoidCallback onPressed) =>
    _SpokenRow(
      title: label,
      art: (_, size) => TvArtIcon(icon, size: size),
      state: (_, _) => (heard: null, note: ''),
      onOpen: (_) => onPressed(),
    );

class _Reading extends StatelessWidget {
  const _Reading();

  @override
  Widget build(BuildContext context) => const TvRoomTint(
    cover: null,
    child: Center(child: AppLoadingIndicator()),
  );
}

class _SpokenList extends StatefulWidget {
  const _SpokenList({required this.focusNode, required this.rows});

  final FocusNode focusNode;
  final List<_SpokenRow> rows;

  @override
  State<_SpokenList> createState() => _SpokenListState();
}

class _SpokenListState extends State<_SpokenList> {
  /// The row the room is lit by: the one the remote was on last.
  final _lit = ValueNotifier(0);

  @override
  void dispose() {
    _lit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    return TvEntry(
      node: widget.focusNode,
      child: ValueListenableBuilder(
        valueListenable: _lit,
        builder: (context, lit, child) =>
            TvRoomTint(cover: rows.elementAtOrNull(lit)?.cover, child: child!),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 88, 48, 0),
          child: TvBelowEdge(
            child: TvCells(
              count: rows.length,
              extent: 84,
              radius: 20,
              padding: const EdgeInsets.only(top: 8, bottom: 40),
              focusNode: widget.focusNode,
              labelOf: (index) => [
                rows[index].title,
                if (rows[index].subtitle.isNotEmpty) rows[index].subtitle,
              ].join(', '),
              onAt: (index) {
                if (index != null) _lit.value = index;
              },
              onOpen: (cell, index) => rows[index].onOpen(cell),
              onMenu: (cell, index) => rows[index].onMenu?.call(
                cell,
                tvWindowRect(cell)?.center ?? Offset.zero,
              ),
              builder: (context, index, focused) =>
                  _SpokenCell(row: rows[index], focused: focused),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpokenCell extends ConsumerWidget {
  const _SpokenCell({required this.row, required this.focused});

  static const _cover = 64.0;

  final _SpokenRow row;
  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = TvInk.of(context);
    final color = focused ? ink.onFocus : ink.on;
    final quiet = focused ? ink.onFocusQuiet : ink.quiet;
    final title = tvText(
      context,
      21,
      height: 27,
      weight: FontWeight.w600,
      color: color,
    );
    final current = switch (row.playing) {
      final id? => ref.watch(_spokenCurrentProvider(id)),
      null => false,
    };
    final (:heard, :note) = row.state(context, ref);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 18, 0),
      child: Row(
        children: [
          // The highlight has the colour a missing cover's sign is drawn in.
          DecoratedBox(
            decoration: BoxDecoration(
              color: focused ? ink.onFocus : null,
              borderRadius: BorderRadius.circular(12),
            ),
            child: TvPicture(
              size: _cover,
              radius: 12,
              child: row.art(context, _cover),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (current && !focused)
                  TvAccentText(row.title, style: title)
                else
                  Text(
                    row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: title,
                  ),
                if (row.subtitle.isNotEmpty)
                  Text(
                    row.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tvText(context, 16, height: 21, color: quiet),
                  ),
              ],
            ),
          ),
          if (current) ...[
            const SizedBox(width: 14),
            TvPlayingBars(
              playing: ref.watch(playbackPlayingProvider),
              focused: focused,
            ),
          ],
          if (heard != null) ...[
            const SizedBox(width: 14),
            _HeardBar(heard: heard, color: color),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(width: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 118, maxWidth: 190),
              child: Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: tvText(
                  context,
                  16,
                  weight: FontWeight.w600,
                  color: quiet,
                  figures: true,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How far an episode or a book was heard.
class _HeardBar extends StatelessWidget {
  const _HeardBar({required this.heard, required this.color});

  final double heard;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      width: 110,
      height: 5,
      child: ColoredBox(
        color: color.withValues(alpha: 0.24),
        child: FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: heard.clamp(0.02, 1.0),
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );
}
