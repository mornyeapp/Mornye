import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

/// The seconds the skip buttons of a spoken item jump, from the settings.
({int back, int forward}) watchSkipSeconds(WidgetRef ref) => ref.watch(
  settingsProvider.select(
    (s) => (back: s.skipBackSeconds, forward: s.skipForwardSeconds),
  ),
);

/// The previous button's name for [kind]: by chapter when there are
/// chapters, else by station, episode or part. Songs keep "Previous track".
String playerPreviousTooltip(
  AppLocalizations l10n,
  MediaKind kind, {
  bool chapters = false,
}) => switch (kind) {
  MediaKind.song => l10n.nowPlayingPreviousTrack,
  MediaKind.radio => l10n.playerPreviousStation,
  _ when chapters => l10n.playerPreviousChapter,
  MediaKind.episode => l10n.playerPreviousEpisode,
  MediaKind.book => l10n.playerPreviousPart,
};

/// The next button's name for [kind], as [playerPreviousTooltip].
String playerNextTooltip(
  AppLocalizations l10n,
  MediaKind kind, {
  bool chapters = false,
}) => switch (kind) {
  MediaKind.song => l10n.nowPlayingNextTrack,
  MediaKind.radio => l10n.playerNextStation,
  _ when chapters => l10n.playerNextChapter,
  MediaKind.episode => l10n.playerNextEpisode,
  MediaKind.book => l10n.playerNextPart,
};

/// The circular arrow of a skip by [seconds], with the number inside it in
/// Material. Mornye uses the system glyph that carries the number, where
/// one exists.
class SkipSecondsIcon extends StatelessWidget {
  const SkipSecondsIcon({
    super.key,
    required this.seconds,
    required this.forward,
    this.size,
    this.color,
  });

  final int seconds;
  final bool forward;
  final double? size;
  final Color? color;

  /// The Cupertino glyph for a skip by [seconds].
  static IconData cupertinoGlyph(int seconds, {required bool forward}) =>
      forward
      ? switch (seconds) {
          10 => CupertinoIcons.goforward_10,
          15 => CupertinoIcons.goforward_15,
          30 => CupertinoIcons.goforward_30,
          45 => CupertinoIcons.goforward_45,
          60 => CupertinoIcons.goforward_60,
          _ => CupertinoIcons.goforward,
        }
      : switch (seconds) {
          10 => CupertinoIcons.gobackward_10,
          15 => CupertinoIcons.gobackward_15,
          30 => CupertinoIcons.gobackward_30,
          45 => CupertinoIcons.gobackward_45,
          60 => CupertinoIcons.gobackward_60,
          _ => CupertinoIcons.gobackward,
        };

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final extent = size ?? iconTheme.size ?? 24;
    final tint = color ?? iconTheme.color;
    if (context.isMornye) {
      return Icon(
        cupertinoGlyph(seconds, forward: forward),
        size: extent,
        color: tint,
      );
    }
    final arrow = AppIcon(Icons.replay_rounded, size: extent, color: tint);
    final labelStyle = Theme.of(context).textTheme.labelSmall;
    return SizedBox.square(
      dimension: extent,
      child: Stack(
        alignment: Alignment.center,
        children: [
          forward ? Transform.flip(flipX: true, child: arrow) : arrow,
          Padding(
            padding: EdgeInsets.only(top: extent * 0.08),
            child: Text(
              '$seconds',
              textScaler: TextScaler.noScaling,
              style: labelStyle?.copyWith(
                fontFamily: labelStyle.fontFamily,
                fontSize: extent * 0.3,
                height: 1,
                fontWeight: FontWeight.w700,
                color: tint,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet "Live" mark for a station, where a song shows its timeline: a
/// still dot and the word. While the stream connects or buffers it shows
/// the app's loading indicator in place of the dot.
class PlayerLiveMark extends ConsumerWidget {
  const PlayerLiveMark({super.key, required this.color, this.style});

  final Color color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(playbackLoadingProvider);
    final l10n = context.l10n;
    final label = loading ? l10n.playerLiveConnecting : l10n.playerLiveBadge;
    final base = style ?? Theme.of(context).textTheme.labelMedium;
    return Semantics(
      key: const ValueKey('player-live-mark'),
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 12,
            child: Center(
              child: loading
                  ? AppLoadingIndicator(size: 12, strokeWidth: 2, color: color)
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.error,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 8),
                    ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: base?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// The speed a spoken item plays at, always shown beside its timeline: the
/// main users of speed reach it in one tap. Opens the Speed and pitch sheet.
class PlayerSpeedChip extends ConsumerWidget {
  const PlayerSpeedChip({super.key, required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final speed = playbackSpeedLabel(
      l10n,
      ref.watch(playerSpokenSpeedProvider),
    );
    final mornye = context.isMornye;
    final radius = BorderRadius.circular(20);
    final label = '${l10n.playbackTempoSpeed}, $speed';
    // Styled like the audio format label songs show here.
    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: mornye ? 8 : 10,
        vertical: mornye ? 2 : 5,
      ),
      decoration: mornye
          ? null
          : BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: radius,
            ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon.adaptive(
            Icons.speed,
            size: mornye ? 12 : 14,
            color: colorScheme.onSurfaceVariant,
          ),
          SizedBox(width: mornye ? 5 : 6),
          Text(
            speed,
            maxLines: 1,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: mornye ? 11 : 12,
              color: colorScheme.onSurfaceVariant,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          key: const ValueKey('player-speed-chip'),
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: () => showPlaybackTempoSheet(context),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: mornye ? 44 : 48,
                minWidth: mornye ? 44 : 48,
              ),
              child: Center(widthFactor: 1, child: pill),
            ),
          ),
        ),
      ),
    );
  }
}

/// The playing chapter's title under the title of an episode or audiobook
/// file with chapters; a tap opens the chapter list. Nothing without.
class PlayerChapterLine extends ConsumerWidget {
  const PlayerChapterLine({super.key, required this.color, this.style});

  final Color color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chapters = ref.watch(playerChaptersProvider);
    if (chapters.isEmpty) return const SizedBox.shrink();
    final index = ref.watch(playerChapterIndexProvider);
    final l10n = context.l10n;
    final title = index < 0
        ? l10n.playerChapters
        : playerChapterTitle(l10n, chapters[index], index);
    final mornye = context.isMornye;
    return Semantics(
      key: const ValueKey('player-chapter-line'),
      button: true,
      label: title,
      hint: l10n.playerShowChapters,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showPlayerChaptersSheet(context),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: mornye ? 44 : 48),
          child: Row(
            children: [
              AppIcon.adaptive(Icons.toc, size: 18, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (style ?? Theme.of(context).textTheme.bodyMedium)
                      ?.copyWith(color: color),
                ),
              ),
              AppIcon.adaptive(Icons.chevron_right, size: 18, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Part 3 of 12" for an audiobook file, when the queue is that one book.
class PlayerBookPartLabel extends ConsumerWidget {
  const PlayerBookPartLabel({super.key, required this.color, this.style});

  final Color color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final part = ref.watch(playerBookPartProvider);
    if (part == null) return const SizedBox.shrink();
    return Text(
      context.l10n.playerPartOf(part.part, part.count),
      key: const ValueKey('player-book-part'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (style ?? Theme.of(context).textTheme.bodySmall)?.copyWith(
        color: color,
      ),
    );
  }
}
