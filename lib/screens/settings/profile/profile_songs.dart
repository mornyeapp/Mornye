import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_pictures.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/bar_back_button.dart' show barControlStyle;
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/soft_cover.dart';

/// The key of the song in the player, as [profileSongKey] writes it.
final _playingSongProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(
    currentMediaItemProvider.select((state) {
      final item = state.value;
      return item == null
          ? null
          : LibraryDatabase.matchKeyFor(item.title, item.artist ?? '');
    }),
  ),
);

// Edit may win before the next frame can cancel a held press.
VoidCallback? _songAction(ProfileMotion motion, VoidCallback? action) {
  if (action == null) return null;
  return () {
    if (motion.browsing) action();
  };
}

/// Play and Save as playlist, round, beside the heading of the songs.
class ProfileSongActions extends ConsumerWidget {
  const ProfileSongActions({
    super.key,
    required this.songs,
    required this.motion,
  });

  final PlayedSongsList songs;
  final ProfileMotion motion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final playing = ref.watch(_playingSongProvider);
    final here = songs.shown.any(
      (total) => profileSongKey(total.track) == playing,
    );
    final runs = here && ref.watch(playbackPlayingProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconButton.filledTonal(
          tooltip: l10n.homeMixSaveAsPlaylist,
          icon: const AppIcon(Icons.playlist_add),
          style: barControlStyle(scheme),
          onPressed: _songAction(
            motion,
            songs.ready
                ? () => songs.save(context, l10n.listeningStatsTopTracks)
                : null,
          ),
        ),
        const SizedBox(width: 4),
        AppIconButton.filled(
          tooltip: runs ? l10n.actionPause : l10n.tooltipPlay,
          isSelected: runs,
          icon: const AppIcon(Icons.play_arrow),
          selectedIcon: const AppIcon(Icons.pause),
          // The same button either way, so it keeps its color.
          style: ButtonStyle(
            backgroundColor: WidgetStatePropertyAll(scheme.primary),
            foregroundColor: WidgetStatePropertyAll(scheme.onPrimary),
          ),
          onPressed: _songAction(
            motion,
            here
                ? () => ref
                      .read(musicPlayerControllerProvider)
                      .togglePlayPause(runs)
                : songs.ready
                ? songs.playAll
                : null,
          ),
        ),
      ],
    );
  }
}

/// The most played songs, each over a bar as long as its plays. The one that
/// plays shows how far it is instead.
class ProfileSongs extends StatelessWidget {
  const ProfileSongs({
    super.key,
    required this.songs,
    required this.motion,
    required this.arrived,
    required this.rowHeight,
  });

  final PlayedSongsList songs;
  final ProfileMotion motion;

  /// Whether they were on the screen, which lets the bars grow.
  final bool arrived;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final shown = songs.shown;
    final most = shown.fold(1, (most, total) => math.max(most, total.plays));
    return Column(
      children: [
        for (final (i, total) in shown.indexed) ...[
          if (i > 0) const SizedBox(height: 3),
          _SongRow(
            songs: songs,
            motion: motion,
            total: total,
            share: arrived ? total.plays / most : 0,
            order: i,
            first: i == 0,
            last: i == shown.length - 1,
            height: rowHeight,
          ),
        ],
      ],
    );
  }
}

class _SongRow extends ConsumerWidget {
  const _SongRow({
    required this.songs,
    required this.motion,
    required this.total,
    required this.share,
    required this.order,
    required this.first,
    required this.last,
    required this.height,
  });

  final PlayedSongsList songs;
  final ProfileMotion motion;
  final ListeningTotal total;
  final double share;
  final int order;
  final bool first;
  final bool last;
  final double height;

  /// What stays free of the longest bar, for the number of plays.
  static const double _afterBar = 84;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final track = total.track;
    final playing = ref.watch(
      _playingSongProvider.select((key) => key == profileSongKey(track)),
    );
    final runs = playing && ref.watch(playbackPlayingProvider);
    final shift = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final page = settingsGroupColor(context);
    final onTap = _songAction(
      motion,
      playing
          ? () => ref.read(musicPlayerControllerProvider).togglePlayPause(runs)
          : songs.playFrom(track),
    );
    final artist = track.artist.trim();
    final size = math.min(46.0, height - 14);
    return TweenAnimationBuilder(
      tween: Tween(end: playing ? 1.0 : 0.0),
      duration: shift.duration,
      curve: shift.curve,
      builder: (context, along, child) {
        final clear = along.clamp(0.0, 1.0);
        final round = Radius.circular(height / 2);
        const outer = Radius.circular(24);
        const inner = Radius.circular(7);
        return Material(
          animationDuration: Duration.zero,
          color: page,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.lerp(first ? outer : inner, round, clear)!,
              bottom: Radius.lerp(last ? outer : inner, round, clear)!,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _Bar(
                    share: share,
                    order: order,
                    playing: playing,
                    along: clear,
                    after: _afterBar,
                    color: Color.lerp(
                      Color.lerp(page, scheme.secondaryContainer, .75),
                      scheme.primaryContainer,
                      clear,
                    )!,
                  ),
                ),
                child!,
              ],
            ),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 16, 6),
          child: Row(
            children: [
              SoftCover(
                radius: 11,
                outline: SoftShape.cookie9,
                shaped: playing,
                child: ProfileThumbnail(
                  dimension: size,
                  child: PlayerArtwork(
                    artUri: track.artwork,
                    colorScheme: scheme,
                    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                        .ceil(),
                    iconSize: size * .45,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge!.copyWith(
                        fontSize: 15.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      artist.isEmpty ? l10n.unknownArtist : artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        fontSize: 13.5,
                        height: 1.3,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (playing)
                NowPlayingIndicator(playing: runs)
              else if (total.plays > 0)
                Text(
                  l10n.listeningRewindPlays(total.plays),
                  style: theme.textTheme.labelLarge!.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar behind a song: its plays, or how far it is while it plays.
class _Bar extends ConsumerWidget {
  const _Bar({
    required this.share,
    required this.order,
    required this.playing,
    required this.along,
    required this.after,
    required this.color,
  });

  final double share;
  final int order;
  final bool playing;
  final double along;
  final double after;
  final Color color;

  double _progress(WidgetRef ref) {
    final length =
        ref
            .watch(
              currentMediaItemProvider.select((state) => state.value?.duration),
            )
            ?.inMilliseconds ??
        0;
    if (length <= 0) return 0;
    final position = ref.watch(playbackPositionProvider).inMilliseconds;
    return (position / length).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    // One after another.
    final wait = order * .07;
    final progress = playing ? _progress(ref) : 0.0;
    return TweenAnimationBuilder(
      tween: Tween(end: share),
      duration: motion.duration * (1 + wait * 2),
      curve: Interval(math.min(.6, wait), 1, curve: motion.curve),
      builder: (context, grown, _) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              width: math.max(
                0,
                mix((width - after) * grown, width * progress, along),
              ),
              height: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadiusDirectional.horizontal(
                    end: Radius.circular(14),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
