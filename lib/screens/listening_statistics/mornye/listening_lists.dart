import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/screens/listening_statistics/mornye/round_button.dart';
import 'package:mornye/screens/listening_statistics/moving_stack.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/played_song_menu.dart';
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';

/// A section's title, which can lead to all of it.
class ListeningHeading extends StatelessWidget {
  const ListeningHeading({
    super.key,
    required this.title,
    required this.look,
    this.onOpen,
  });

  final String title;
  final ListeningLook look;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleLarge?.copyWith(
        color: theme.colorScheme.onSurface,
        fontSize: look.headingSize,
        height: 28 / 22,
        letterSpacing: look.desk ? -.2 : -.4,
        fontWeight: FontWeight.w700,
      ),
    );
    if (onOpen == null) return Semantics(header: true, child: heading);
    return Semantics(
      header: true,
      button: true,
      label: title,
      onTap: onOpen,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: look.desk ? 32 : 44),
            child: Row(
              spacing: look.desk ? 1 : 3,
              children: [
                Flexible(child: heading),
                AppIcon.adaptive(
                  Icons.chevron_right,
                  size: look.desk ? 14 : 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Play and Save as playlist for [songs], beside their heading or in a bar.
class ListeningSongButtons extends StatelessWidget {
  const ListeningSongButtons({
    super.key,
    required this.songs,
    required this.playlist,
    required this.size,
  });

  final PlayedSongsList songs;

  /// The name a playlist of them starts with.
  final String playlist;
  final double size;

  @override
  Widget build(BuildContext context) => !songs.offered
      ? const SizedBox.shrink()
      : RoundButtons(
          children: [
            RoundButton(
              icon: Icons.play_arrow,
              label: context.l10n.tooltipPlay,
              size: size,
              // Not ready lasts for the moments of a lookup, which must not
              // blink.
              onPressed: () {
                if (songs.ready) unawaited(songs.playAll());
              },
            ),
            RoundButton(
              icon: Icons.add,
              label: context.l10n.homeMixSaveAsPlaylist,
              size: size,
              onPressed: () {
                if (songs.ready) unawaited(songs.save(context, playlist));
              },
            ),
          ],
        );
}

/// The songs heard longest, which change places as the choice changes.
class ListeningSongs extends ConsumerWidget {
  const ListeningSongs({
    super.key,
    required this.songs,
    required this.rows,
    required this.period,
    required this.stretch,
    required this.look,
    required this.words,
    required this.onOpenAll,
  });

  /// As many as a list plays or saves.
  static const int longList = 100;

  final List<ListeningTotal> songs;

  /// The rows it keeps room for.
  final int rows;

  /// The name of what they were heard in, for a playlist.
  final String period;

  /// The days they were heard in.
  final ListeningStretch stretch;
  final ListeningLook look;
  final ListeningWords words;
  final VoidCallback onOpenAll;

  /// The same with and without the buttons, which a day without music lacks.
  static double headingHeight(BuildContext context, ListeningLook look) =>
      math.max(
        look.desk ? 32 : 44,
        MediaQuery.textScalerOf(context).scale(look.headingSize) * 28 / 22,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final all = songs.length <= longList
        ? songs
        : songs.take(longList).toList();
    final list = PlayedSongsList.watch(ref, all);
    final shown = all.take(look.songs).toList();
    final row = ListeningSongRow.heightOf(context, look);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: headingHeight(context, look),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ListeningHeading(
                    title: l10n.listeningStatsTopTracks,
                    look: look,
                    onOpen: all.length > shown.length ? onOpenAll : null,
                  ),
                ),
              ),
              ListeningSongButtons(
                songs: list,
                playlist: '${l10n.listeningStatsTopTracks} · $period',
                size: look.buttonSize,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        RepaintBoundary(
          child: MovingStack(
            height: math.max(1, math.max(rows, shown.length)) * row,
            items: [
              if (shown.isEmpty)
                MovingItem(
                  id: _NoMusic,
                  start: 0,
                  top: 0,
                  height: row,
                  child: _NoMusic(look: look),
                ),
              for (final (index, total) in shown.indexed)
                MovingItem(
                  id: total.track.key,
                  start: 0,
                  top: index * row,
                  height: row,
                  child: ListeningSongRow(
                    total: total,
                    songs: list,
                    stretch: stretch,
                    look: look,
                    words: words,
                    last: index == shown.length - 1,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// In the place of a list of nothing.
class _NoMusic extends StatelessWidget {
  const _NoMusic({required this.look});

  final ListeningLook look;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      context.l10n.listeningStatsNoMusic,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(fontSize: look.bodySize),
    ),
  );
}

class ListeningSongRow extends ConsumerWidget {
  const ListeningSongRow({
    super.key,
    required this.total,
    required this.songs,
    required this.stretch,
    required this.look,
    required this.words,
    required this.last,
    this.onRemoved,
  });

  final ListeningTotal total;
  final PlayedSongsList songs;
  final ListeningStretch stretch;
  final ListeningLook look;
  final ListeningWords words;
  final bool last;

  /// Runs once its menu took it out of the record.
  final VoidCallback? onRemoved;

  /// Large text leaves no room for the time at the row's end.
  static bool _stacks(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 13.5;

  static double _cover(ListeningLook look) => look.desk ? 38 : 46;

  /// How far the light under a finger or a mouse reaches past the row.
  static const double _bleed = 8;

  static double heightOf(BuildContext context, ListeningLook look) =>
      (look.desk ? 50.0 : 62.0) +
      ListeningLook.grown(context, look.desk ? 32 : 44) +
      (_stacks(context)
          ? MediaQuery.textScalerOf(context).scale(look.desk ? 16 : 20)
          : 0);

  @override
  Widget build(BuildContext context, WidgetRef ref) => DesktopContextMenuRegion(
    touch: true,
    onContextMenu: (position) => showPlayedSongMenu(
      context,
      ref,
      position,
      songs: songs,
      track: total.track,
      stretch: stretch,
      onRemoved: onRemoved,
    ),
    child: Builder(builder: _row),
  );

  Widget _row(BuildContext context) {
    // Null when the song is no longer in the Library.
    final onTap = songs.playFrom(total.track);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final desk = look.desk;
    final cover = _cover(look);
    final gap = desk ? 12.0 : 14.0;
    final stacks = _stacks(context);
    final title = theme.textTheme.bodyLarge!.copyWith(
      fontSize: desk ? 13 : 17,
      height: desk ? 16 / 13 : 22 / 17,
      letterSpacing: desk ? 0 : -.4,
      fontWeight: desk ? FontWeight.w500 : FontWeight.w400,
    );
    final small = theme.textTheme.bodySmall!.copyWith(
      fontSize: desk ? 12 : 15,
      height: desk ? 15 / 12 : 20 / 15,
      letterSpacing: desk ? 0 : -.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final time = Text(
      words.time(total.milliseconds),
      maxLines: 1,
      style: small,
    );
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (!last)
              PositionedDirectional(
                start: cover + gap,
                end: 0,
                bottom: 0,
                height: .5,
                child: ColoredBox(
                  color: colors.onSurface.withValues(alpha: .16),
                ),
              ),
            Positioned.fill(
              left: -_bleed,
              right: -_bleed,
              top: 1,
              bottom: 1,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(desk ? 9 : 12),
                  hoverColor: colors.onSurface.withValues(alpha: .07),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _bleed),
                    child: Row(
                      children: [
                        ExcludeSemantics(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(desk ? 5 : 7),
                            child: SizedBox.square(
                              dimension: cover,
                              child: PlayerArtwork(
                                artUri: total.track.artwork,
                                colorScheme: colors,
                                cacheWidth:
                                    (cover *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .ceil(),
                                iconSize: cover * .45,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: gap),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                total.track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: title,
                              ),
                              const SizedBox(height: 1),
                              Text(
                                words.artist(total.track),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                              ),
                              if (stacks) time,
                            ],
                          ),
                        ),
                        if (!stacks) ...[const SizedBox(width: 12), time],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The artists heard longest, as a shelf of round pictures.
class ListeningArtists extends StatelessWidget {
  const ListeningArtists({
    super.key,
    required this.artists,
    required this.artwork,
    required this.look,
    required this.words,
  });

  static const int _most = 10;

  final List<MapEntry<String, int>> artists;

  /// A cover of each, for those without a picture.
  final Map<String, String> artwork;
  final ListeningLook look;
  final ListeningWords words;

  static double _size(ListeningLook look) => switch (look.form) {
    ListeningForm.phone => 104,
    ListeningForm.tablet => 128,
    ListeningForm.desk => 112,
  };

  static double _between(ListeningLook look) =>
      look.form == ListeningForm.phone ? 20 : 24;

  static TextStyle _name(BuildContext context, ListeningLook look) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontSize: look.desk ? 13 : 15,
        height: look.desk ? 17 / 13 : 20 / 15,
        letterSpacing: look.desk ? 0 : -.2,
        fontWeight: FontWeight.w500,
      );

  static double heightOf(BuildContext context, ListeningLook look) {
    final scaler = MediaQuery.textScalerOf(context);
    return _size(look) +
        8 +
        scaler.scale(look.desk ? 17 : 20).ceilToDouble() +
        scaler.scale(look.desk ? 16 : 19).ceilToDouble() +
        2;
  }

  @override
  Widget build(BuildContext context) {
    final shown = artists.take(_most).toList();
    final size = _size(look);
    final step = size + _between(look);
    final name = _name(context, look);
    final time = name.copyWith(
      fontSize: look.desk ? 12 : 14,
      height: look.desk ? 16 / 12 : 19 / 14,
      fontWeight: FontWeight.w400,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final height = heightOf(context, look);
    return SizedBox(
      height: height,
      child: DesktopScrollArrows(
        centerAt: size / 2,
        builder: (context, controller) => SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: look.edge),
          child: MovingStack(
            height: height,
            width: math.max(size, shown.length * step - _between(look)),
            items: [
              if (shown.isEmpty)
                MovingItem(
                  id: _NoMusic,
                  start: 0,
                  top: 0,
                  width: size,
                  height: size,
                  child: _NoMusic(look: look),
                ),
              for (final (index, artist) in shown.indexed)
                MovingItem(
                  id: artist.key,
                  start: index * step,
                  top: 0,
                  width: size,
                  height: height,
                  child: RepaintBoundary(
                    child: _Face(
                      artist: artist.key,
                      cover: artwork[artist.key],
                      size: size,
                      name: Text(
                        artist.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: name,
                      ),
                      time: Text(
                        words.time(artist.value),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: time,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face({
    required this.artist,
    required this.cover,
    required this.size,
    required this.name,
    required this.time,
  });

  final String artist;
  final String? cover;
  final double size;
  final Widget name;
  final Widget time;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: ShelfTileInk(
            onTap: () => openLibraryArtist(context, artist),
            borderRadius: BorderRadius.circular(size / 2),
            hoverColor: Colors.transparent,
            child: Column(
              children: [
                ExcludeSemantics(
                  child: ClipOval(
                    child: SizedBox.square(
                      dimension: size,
                      child: LibraryArtistPicture(
                        artist: artist,
                        cacheWidth: width,
                        fallback: (context) => cover == null
                            ? ColoredBox(
                                color: colors.surfaceContainerHighest,
                                child: AppIcon.adaptive(
                                  Icons.person,
                                  size: size * .42,
                                  color: colors.onSurfaceVariant,
                                ),
                              )
                            : PlayerArtwork(
                                artUri: cover,
                                colorScheme: colors,
                                cacheWidth: width,
                                iconSize: size * .4,
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                name,
                time,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
