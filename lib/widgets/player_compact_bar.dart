import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/slider_hold.dart' show ScrubTime;

/// Material's compact player: idle lyrics shrink the full player to this
/// smaller one (title, timeline and transport, with the times beside the
/// transport) instead of hiding it, so the lyrics take the room the full
/// player leaves while skipping and seeking stay at hand. A tap elsewhere
/// brings the full player back.
/// The compact transport at rest: previous, play and next with their gaps.
const double _transportWidth = 56 + 80 + 56 + 2 * 8;

class PlayerCompactBar extends ConsumerWidget {
  const PlayerCompactBar({
    super.key,
    required this.mediaItem,
    required this.seekPreview,
    required this.colorScheme,
    this.onOpenQueue,
    this.leading,
  });

  final MediaItem mediaItem;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;

  /// The app bar's queue button fades with the full player, so the compact
  /// one carries its own. Null where the app bar stays, in a short window.
  final VoidCallback? onOpenQueue;

  /// The small cover before the title, where this is the whole player.
  final Widget? leading;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(musicPlayerControllerProvider);
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    final textTheme = Theme.of(context).textTheme;
    final duration = mediaItem.duration ?? Duration.zero;
    final timeStyle = textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final playTooltip = playing
        ? context.l10n.actionPause
        : context.l10n.tooltipPlay;
    final transport = materialExpressiveEnabled(context)
        ? ExpressivePlaybackTransport(
            colorScheme: colorScheme,
            playing: playing,
            loading: loading,
            compact: true,
            playTooltip: playTooltip,
            previousTooltip: context.l10n.nowPlayingPreviousTrack,
            nextTooltip: context.l10n.nowPlayingNextTrack,
            onPlayPause: () => controller.togglePlayPause(playing),
            onPrevious: controller.previous,
            onNext: controller.next,
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExpressiveIconButton(
                iconSize: 32,
                foregroundColor: colorScheme.onSurface,
                tooltip: context.l10n.nowPlayingPreviousTrack,
                icon: const Icon(Icons.skip_previous),
                onPressed: controller.previous,
              ),
              const SizedBox(width: 8),
              ExpressiveIconButton(
                size: 56,
                iconSize: 32,
                selected: playing,
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                tooltip: playTooltip,
                icon: loading
                    ? AppLoadingIndicator(color: colorScheme.onPrimary)
                    : Icon(playing ? Icons.pause : Icons.play_arrow),
                onPressed: loading
                    ? null
                    : () => controller.togglePlayPause(playing),
              ),
              const SizedBox(width: 8),
              ExpressiveIconButton(
                iconSize: 32,
                foregroundColor: colorScheme.onSurface,
                tooltip: context.l10n.nowPlayingNextTrack,
                icon: const Icon(Icons.skip_next),
                onPressed: controller.next,
              ),
            ],
          );
    final elapsed = RepaintBoundary(
      child: ValueListenableBuilder<Duration?>(
        valueListenable: seekPreview,
        builder: (context, preview, _) => Consumer(
          builder: (context, ref, _) {
            final visible = TickerMode.valuesOf(context).enabled;
            final seconds = preview != null
                ? preview.inSeconds
                : visible
                ? ref.watch(playbackPositionProvider.select((p) => p.inSeconds))
                : ref.read(playbackPositionProvider).inSeconds;
            return ScrubTime(
              formatClock(seconds),
              style: timeStyle,
              scrubbing: preview != null,
              alignment: Alignment.centerLeft,
            );
          },
        ),
      ),
    );
    final totalText = formatClock(duration.inSeconds);
    final total = ValueListenableBuilder<Duration?>(
      valueListenable: seekPreview,
      builder: (context, preview, _) => ScrubTime(
        totalText,
        style: timeStyle,
        scrubbing: preview != null,
        alignment: Alignment.centerRight,
      ),
    );
    final label = TextPainter(
      text: TextSpan(text: totalText, style: timeStyle),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final labelWidth = label.width;
    label.dispose();
    // The title keeps the page's direction inside the left-to-right times.
    final titleRow = Directionality(
      textDirection: Directionality.of(context),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 28, end: 16),
        child: Row(
          children: [
            if (leading case final leading?) ...[
              leading,
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExplicitTrackTitle(
                    title: mediaItem.title,
                    explicit:
                        parseExplicitFlag(mediaItem.extras?['explicit']) ==
                        true,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    mediaItem.artist ?? '',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            // The full player's format row folds away with it.
            PlaybackTempoBadge(colorScheme: colorScheme),
            if (onOpenQueue != null)
              AppIconButton(
                tooltip: context.l10n.nowPlayingUpNext,
                color: colorScheme.onSurfaceVariant,
                icon: const AppIcon(Icons.queue_music),
                onPressed: onOpenQueue,
              ),
          ],
        ),
      ),
    );
    // Position ticks repaint only the timeline and the elapsed time.
    final slider = RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            activeTrackColor: colorScheme.primary,
            inactiveTrackColor: colorScheme.secondaryContainer,
            thumbColor: colorScheme.primary,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
          ),
          child: Consumer(
            builder: (context, ref, _) {
              final visible = TickerMode.valuesOf(context).enabled;
              return PlaybackSeekSlider(
                key: ValueKey(mediaItem.id),
                position: visible
                    ? ref.watch(playbackPositionProvider)
                    : ref.read(playbackPositionProvider),
                duration: duration,
                onSeek: controller.seek,
                preview: seekPreview,
                playing: playing && !loading,
              );
            },
          ),
        ),
      ),
    );
    const timesInset = EdgeInsets.symmetric(horizontal: 28);
    // Time runs left to right in every language, as in the full player.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LayoutBuilder(
          builder: (context, bar) {
            // A narrow window sets the times under the timeline, as the
            // full player does, instead of squeezing them beside the
            // transport.
            final narrow =
                bar.maxWidth - timesInset.horizontal <
                _transportWidth + 2 * (labelWidth + 8);
            return Column(
              mainAxisSize: MainAxisSize.min,
              // A parent's minimum height spreads between the parts.
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                titleRow,
                if (narrow)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      slider,
                      Padding(
                        padding: timesInset,
                        child: Row(children: [elapsed, const Spacer(), total]),
                      ),
                      SizedBox(height: context.tokens.gapSm),
                    ],
                  )
                else
                  slider,
                Padding(
                  padding: timesInset,
                  child: narrow
                      ? transport
                      : Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: elapsed,
                              ),
                            ),
                            transport,
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: total,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
