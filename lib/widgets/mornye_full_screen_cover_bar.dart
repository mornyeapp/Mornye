import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/mornye_player_favorite_button.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_lyric_preview.dart';
import 'package:mornye/widgets/player_playback_controls.dart'
    show playerTimelineClocks;
import 'package:mornye/widgets/player_track_swipe.dart';

/// What stays of the Mornye player while an animated cover fills the screen:
/// the song, its lyric line and the timeline along the lower edge. A tap
/// anywhere else brings the controls back.
class MornyeFullScreenCoverBar extends ConsumerWidget {
  const MornyeFullScreenCoverBar({
    super.key,
    required this.mediaItem,
    required this.metadata,
    required this.seekPreview,
    required this.colorScheme,
    required this.onShowControls,
    required this.onOpenLyrics,
    required this.onTrackNavigation,
  });

  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final VoidCallback onShowControls;
  final VoidCallback onOpenLyrics;
  final Future<void> Function(BuildContext, MediaItem) onTrackNavigation;

  static const _coverSize = 48.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlaying = ref.watch(playbackPlayingProvider);
    final duration = mediaItem.duration ?? Duration.zero;
    final timeStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurface.withValues(alpha: 0.72),
    );
    final showLyricLine = ref.watch(
      settingsProvider.select((s) => s.playerShowLyricSnippet),
    );
    final artist = mediaItem.artist ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: context.l10n.nowPlayingShowControls,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onShowControls,
            child: const PlayerTrackSwipeRegion(child: SizedBox.expand()),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showLyricLine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: PlayerLyricPreview(
                        metadata: metadata,
                        seekPreview: seekPreview,
                        colorScheme: colorScheme,
                        onTap: onOpenLyrics,
                      ),
                    ),
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox.square(
                          dimension: _coverSize,
                          child: PlayerArtwork(
                            artUri: mediaItem.artUri?.toString(),
                            colorScheme: colorScheme,
                            iconSize: 24,
                            cacheWidth:
                                (_coverSize *
                                        MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onTrackNavigation(context, mediaItem),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OverflowMarquee(
                                resetKey: mediaItem.id,
                                playing: isPlaying,
                                child: Text(
                                  mediaItem.title,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              if (artist.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                OverflowMarquee(
                                  resetKey: mediaItem.id,
                                  playing: isPlaying,
                                  child: Text(
                                    artist,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: colorScheme.onSurface.withValues(
                                        alpha: 0.72,
                                      ),
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      MornyePlayerFavoriteButton(mediaItem: mediaItem),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Time runs left to right in every language.
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: RepaintBoundary(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SliderTheme(
                            data: SliderThemeData(
                              activeTrackColor: colorScheme.onSurface
                                  .withValues(alpha: 0.7),
                              inactiveTrackColor: colorScheme.onSurface
                                  .withValues(alpha: 0.18),
                            ),
                            child: playerSeekSlider(
                              mediaId: mediaItem.id,
                              duration: duration,
                              preview: seekPreview,
                            ),
                          ),
                          const SizedBox(height: 4),
                          playerTimelineClocks(
                            mediaId: mediaItem.id,
                            duration: duration,
                            seekPreview: seekPreview,
                            style: timeStyle,
                            heldColor: colorScheme.onSurface,
                            mornye: true,
                            plain: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
