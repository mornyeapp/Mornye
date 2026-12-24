import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_compact_bar.dart';
import 'package:mornye/widgets/player_fitted_pane.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_lyric_preview.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/mornye_player_favorite_button.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/playback_source_label.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_volume_control.dart';

/// Shortest side of a window that is a phone, held either way.
const double _phoneShortestSide = 600;

/// Height of the upright player column below which the volume row drops:
/// the controls with it take about 370 at the default text size, and the
/// cover or lyrics keep a strip. Larger text needs a taller column.
const double _volumeMinColumnHeight = 420;

/// Height of the upright column below which the compact player takes it:
/// the controls without the volume row take about 306 and keep a strip.
/// It is [materialPlayerFullMinHeight] less the header and footer.
const double _fullColumnMinHeight = 350;

/// Whether this is a phone in the Material style, held either way: its
/// player keeps the volume row off until chosen. Tablets, computers and the
/// Mornye style keep theirs.
bool materialPhone(BuildContext context) =>
    !context.isMornye &&
    !isDesktopPlatform &&
    MediaQuery.sizeOf(context).shortestSide < _phoneShortestSide;

/// Whether the Material player takes its phone form, on a [materialPhone]
/// held upright: plain transport and footer, a header without a title.
bool materialPhonePlayer(BuildContext context) =>
    materialPhone(context) && !playerLandscape(MediaQuery.sizeOf(context));

class MaterialPlayerLayout extends StatelessWidget {
  const MaterialPlayerLayout({
    super.key,
    required this.mediaItem,
    required this.metadata,
    required this.seekPreview,
    required this.colorScheme,
    required this.showLyrics,
    required this.lyricsBuilder,
    required this.onOpenQueue,
    this.onOpenLyrics,
    this.fullScreenArtwork = false,
    this.landscapeLyricsArtwork = false,
    this.immersive = false,
    this.compactPlayer = false,
    this.onCompactPlayerTouch,
    this.showSourceLabel = true,
  });

  /// False where the Playing on row names the song's source instead.
  final bool showSourceLabel;
  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final bool showLyrics;
  final WidgetBuilder lyricsBuilder;
  final VoidCallback onOpenQueue;
  final VoidCallback? onOpenLyrics;

  /// The page backdrop paints the cover; this area only keeps its gestures.
  final bool fullScreenArtwork;

  /// Replaces landscape track details with artwork alongside the lyrics.
  final bool landscapeLyricsArtwork;

  /// Lyrics left idle while playing: the title and controls fold away so
  /// the lyrics fill the column.
  final bool immersive;

  /// Immersive portrait lyrics shrink the title and controls to a smaller
  /// player instead of folding them away entirely.
  final bool compactPlayer;

  /// A touch landed on the compact player, before the page's own listener
  /// sees it.
  final VoidCallback? onCompactPlayerTouch;

  @override
  Widget build(BuildContext context) {
    // The footer folds away one frame at a time. Let the lyrics take that
    // room without rebuilding the lyrics, title and transport at each height.
    final lyrics = Builder(builder: lyricsBuilder);
    final landscape = playerLandscape(MediaQuery.sizeOf(context));
    final artworkBesideLyrics = landscapeLyricsArtwork && landscape;
    final landscapeHeader = artworkBesideLyrics
        ? _metadataAndControls(context, compact: true, showControls: false)
        : const <Widget>[];
    Widget column({required bool showVolume}) => Builder(
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: _metadataAndControls(context, showVolume: showVolume),
      ),
    );
    final withVolume = column(showVolume: true);
    final withoutVolume = column(showVolume: false);
    late final compactBar = PlayerCompactBar(
      mediaItem: mediaItem,
      seekPreview: seekPreview,
      colorScheme: colorScheme,
      onOpenQueue: onOpenQueue,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        Widget artworkAt(double artSize, {double? decodeSize}) =>
            fullScreenArtwork
            ? const PlayerArtworkDragRegion(
                child: ColoredBox(
                  color: Colors.transparent,
                  child: SizedBox.expand(),
                ),
              )
            : Center(
                child: PlayerArtworkDragRegion(
                  child: Hero(
                    tag: playerCoverHeroTag(context),
                    createRectTween: NowPlayingRoute.coverFlightOf(context),
                    // On the route's own time, as the surface moves.
                    curve: Curves.linear,
                    transitionOnUserGestures: true,
                    child: Consumer(
                      builder: (context, ref, artwork) {
                        final resting =
                            !ref.watch(playbackPlayingProvider) &&
                            !ref.watch(playbackLoadingProvider);
                        // Flying to or from a floating card, the cover takes
                        // its resting size on the way, so it fills the slot.
                        final flight = PlayerCoverFlight.toPlayerOf(context);
                        // Outside a flight the panel-sized cover follows
                        // the slow spatial spring.
                        final motion = flight != null
                            ? const AppMotionSpec(Duration.zero, Curves.linear)
                            : AppMotion.spatialSlow(
                                context,
                                const AppMotionSpec(
                                  Duration.zero,
                                  Curves.linear,
                                ),
                              );
                        final restingScale = resting ? 0.9 : 1.0;
                        return AnimatedScale(
                          scale: flight == null
                              ? restingScale
                              : 1 + (restingScale - 1) * flight,
                          duration: motion.duration,
                          curve: motion.curve,
                          // A phone's cover grows out of the mini player's
                          // in place, under the title.
                          child: PlayerMorphPart(
                            role: PlayerMorphRole.cover,
                            child: TweenAnimationBuilder<double>(
                              // The small cover of a short window keeps a
                              // corner in proportion.
                              tween: Tween(
                                end: artSize < 96
                                    ? (resting ? 16 : 12)
                                    : (resting ? 40 : 20),
                              ),
                              duration: motion.duration,
                              curve: motion.curve,
                              builder: (context, radius, artwork) => ClipRRect(
                                borderRadius: BorderRadius.circular(radius),
                                child: artwork,
                              ),
                              child: artwork,
                            ),
                          ),
                        );
                      },
                      child: SizedBox(
                        width: artSize,
                        height: artSize,
                        // A track change keeps the old cover until the new
                        // one has a frame. It then fades in on the effects
                        // spring and grows from 0.94 on the slow spatial
                        // spring.
                        child: PlayerArtwork(
                          artUri: mediaItem.artUri?.toString(),
                          trackAnimation:
                              mediaItem.extras?['trackArtworkAnimation']
                                  as String?,
                          colorScheme: colorScheme,
                          cacheWidth: math.max(
                            1,
                            ((decodeSize ?? artSize) * dpr).round(),
                          ),
                          crossfade: playerTrackChangeMotion(context),
                          crossfadeScale: AppMotion.spatialSlow(
                            context,
                            playerTrackChangeMotion(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );

        Widget cover() => LayoutBuilder(
          key: const ValueKey('material-player-cover'),
          builder: (context, area) => Consumer(
            builder: (context, ref, _) {
              final scale = ref.watch(
                settingsProvider.select((s) => s.playerCoverSize),
              );
              final width = math.min(
                playerCoverMaxSize(
                  MediaQuery.sizeOf(context),
                  userScale: AdaptiveUiScale.userOf(context),
                ),
                area.maxWidth - 64,
              );
              final side = math.max(0.0, math.min(width, area.maxHeight - 24));
              // Beside the lyrics the cover grows as the bars fold. Share
              // one decode at its widest size through the whole motion.
              return artworkAt(
                side * scale,
                decodeSize: artworkBesideLyrics ? width * scale : null,
              );
            },
          ),
        );

        // The cover and the lyrics crossfade on the effects spring.
        final crossfade = AppMotion.effects(
          context,
          const AppMotionSpec(Duration.zero, Curves.linear),
        );
        Widget visual() => AnimatedSwitcher(
          duration: crossfade.duration,
          switchInCurve: crossfade.curve,
          switchOutCurve: crossfade.leaving,
          child: showLyrics
              ? KeyedSubtree(
                  key: const ValueKey('material-player-lyrics'),
                  child: lyrics,
                )
              : cover(),
        );

        // Tablet/landscape: artwork pane left, metadata and controls right,
        // instead of one narrow column in a sea of empty space.
        // A phone on its side: the pane's controls shrink to fit and leave
        // the volume to the hardware buttons, as a short portrait phone does.
        final short = isShortWindow(MediaQuery.sizeOf(context));
        final twoPane =
            landscape ||
            (constraints.maxWidth >= 720 &&
                constraints.maxWidth > constraints.maxHeight);
        if (twoPane) {
          if (artworkBesideLyrics) {
            return Row(
              key: const ValueKey('material-landscape-artwork-lyrics'),
              children: [
                Expanded(child: cover()),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        ...landscapeHeader,
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: crossfade.duration,
                            switchInCurve: crossfade.curve,
                            switchOutCurve: crossfade.leaving,
                            child: showLyrics
                                ? KeyedSubtree(
                                    key: const ValueKey('landscape-lyrics'),
                                    child: lyrics,
                                  )
                                : short
                                ? PlayerFittedPane(
                                    key: const ValueKey('landscape-controls'),
                                    children: _metadataAndControls(
                                      context,
                                      compact: true,
                                      showMetadata: false,
                                      showVolume: false,
                                    ),
                                  )
                                : LayoutBuilder(
                                    key: const ValueKey('landscape-controls'),
                                    builder: (context, area) =>
                                        SingleChildScrollView(
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              minHeight: area.maxHeight,
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: _metadataAndControls(
                                                context,
                                                compact: true,
                                                showMetadata: false,
                                              ),
                                            ),
                                          ),
                                        ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: visual()),
              if (short)
                Expanded(
                  child: PlayerFittedPane(
                    children: _metadataAndControls(
                      context,
                      compact: true,
                      showVolume: false,
                    ),
                  ),
                )
              else
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight - 32,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: _metadataAndControls(context, compact: true),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        // A short window, as a flip phone's cover screen, has no room for a
        // cover over the controls: the compact player with a small cover
        // fills it, and the lyrics take all of it.
        if (materialPlayerShort(context) ||
            constraints.maxHeight < _fullColumnMinHeight) {
          return AnimatedSwitcher(
            duration: crossfade.duration,
            switchInCurve: crossfade.curve,
            switchOutCurve: crossfade.leaving,
            child: showLyrics
                ? KeyedSubtree(
                    key: const ValueKey('material-player-lyrics'),
                    child: lyrics,
                  )
                // Larger text than the window holds scrolls.
                : SingleChildScrollView(
                    key: const ValueKey('material-player-short'),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      // Not centred: the bar spreads spare height between
                      // its parts rather than above and below them.
                      child: PlayerQueueSwipeRegion(
                        onOpenQueue: onOpenQueue,
                        child: PlayerCompactBar(
                          mediaItem: mediaItem,
                          seekPreview: seekPreview,
                          colorScheme: colorScheme,
                          leading: SizedBox.square(
                            dimension: 48,
                            child: artworkAt(48),
                          ),
                        ),
                      ),
                    ),
                  ),
          );
        }

        // Every upright phone keeps the volume row at any Interface size.
        // Only a column too short for it leaves it to the keys.
        final showVolume =
            constraints.maxHeight >=
            MediaQuery.textScalerOf(context).scale(_volumeMinColumnHeight);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              Expanded(child: visual()),
              PlayerLyricsControlsCollapse(
                hidden: immersive && showLyrics,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: PlayerQueueSwipeRegion(
                    onOpenQueue: onOpenQueue,
                    child: showVolume ? withVolume : withoutVolume,
                  ),
                ),
              ),
              // Unfolds as the full controls fold, in the same motion. Its
              // timeline rests while folded, and touches on it keep it
              // compact instead of restoring the full player.
              if (compactPlayer)
                PlayerLyricsControlsCollapse(
                  hidden: !(immersive && showLyrics),
                  child: TickerMode(
                    enabled: immersive && showLyrics,
                    child: Listener(
                      onPointerDown: (_) => onCompactPlayerTouch?.call(),
                      child: PlayerQueueSwipeRegion(
                        onOpenQueue: onOpenQueue,
                        child: compactBar,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// [child] changing size on [motion]. Reduced motion takes no time, which
  /// `AnimatedSize` cannot lay out, so the child then resizes by itself.
  /// A phone's title, drawn at [fontSize], travels in from the mini player.
  static Widget _resized(
    AppMotionSpec motion,
    Widget child, {
    required double fontSize,
  }) => PlayerMorphPart(
    role: PlayerMorphRole.title,
    fontSize: fontSize,
    child: motion.duration == Duration.zero
        ? child
        : AnimatedSize(
            duration: motion.duration,
            curve: motion.curve,
            alignment: AlignmentDirectional.topStart,
            child: child,
          ),
  );

  /// Title/artist, seek slider, transport buttons and volume, shared by the
  /// portrait column and the landscape right pane.
  List<Widget> _metadataAndControls(
    BuildContext context, {
    bool compact = false,
    bool showVolume = true,
    bool showMetadata = true,
    bool showControls = true,
  }) {
    final titleResize = AppMotion.spatialSlow(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        Curves.easeInOutCubic,
      ),
    );
    final kind = mediaKindOf(mediaItem);
    final phone = materialPhonePlayer(context);
    // A phone's artist line stays quiet under the bold title.
    final subtitleStyle =
        (phone
                ? Theme.of(context).textTheme.bodyLarge
                : Theme.of(context).textTheme.titleMedium)
            ?.copyWith(color: colorScheme.onSurfaceVariant);
    final titleSize = MediaQuery.textScalerOf(context).scale(
      (compact
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.headlineSmall)
              ?.fontSize ??
          24,
    );
    // A phone names the source in its Audio info sheet instead.
    final sourceLabel = showSourceLabel && !phone
        ? PlaybackSourceLabel(
            item: mediaItem,
            color: colorScheme.onSurfaceVariant,
          )
        : null;
    return [
      if (showMetadata) ...[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: 28,
                end: kind.isSong ? 16 : 28,
              ),
              // Keep the heart outside QueuedTrackCrossfade so track changes
              // do not crossfade it, and inside PlayerMorphPart(title) so it
              // moves cleanly with the title during swipe-down dismissal.
              child: _resized(
                titleResize,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: QueuedTrackCrossfade(
                        trackKey: mediaItem.id,
                        alignment: AlignmentDirectional.topStart,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PlayerMetadataTitle(
                              mediaItem: mediaItem,
                              metadata: metadata,
                              style:
                                  (compact
                                          ? Theme.of(
                                              context,
                                            ).textTheme.titleLarge
                                          : Theme.of(
                                              context,
                                            ).textTheme.headlineSmall)
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: colorScheme.onSurface,
                                      ),
                              textAlign: TextAlign.start,
                              maxLines: compact ? 1 : 2,
                            ),
                            SizedBox(height: compact ? 4 : 6),
                            ?sourceLabel,
                            if (!kind.isSong)
                              PlayerKindSubtitle(
                                item: mediaItem,
                                style: subtitleStyle,
                                maxLines: kind.isLive ? 2 : 1,
                              )
                            else
                              Consumer(
                                builder: (context, ref, _) {
                                  final track = ref
                                      .watch(
                                        playerCollectionTrackProvider(
                                          mediaItem,
                                        ),
                                      )
                                      .value;
                                  // No extensionId: a downloaded track's
                                  // source is its download service, not a
                                  // metadata catalog.
                                  return ClickableArtistName(
                                    artistName: mediaItem.artist ?? '',
                                    artistId: track?.artistId,
                                    style: subtitleStyle,
                                    textAlign: TextAlign.start,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (kind.isSong) ...[
                      const SizedBox(width: 4),
                      _swipeHidingHeart(
                        context,
                        MornyePlayerFavoriteButton(mediaItem: mediaItem),
                      ),
                    ],
                  ],
                ),
                fontSize: titleSize,
              ),
            ),
            if (kind.isSpoken)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: _band(
                  PlayerSpokenDetails(
                    kind: kind,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            // Outside the crossfade: the line keeps its row from one
            // song to the next, so a skip moves nothing around it.
            if (kind.isSong && !showLyrics && !compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: _band(
                  PlayerLyricPreview(
                    metadata: metadata,
                    seekPreview: seekPreview,
                    colorScheme: colorScheme,
                    onTap: onOpenLyrics,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: compact ? 12 : 24),
      ],
      // They rise with a phone's surface as it opens.
      if (showControls)
        ...[
          PlayerPlaybackControls(
            key: ValueKey(mediaItem.id),
            mediaId: mediaItem.id,
            duration: mediaItem.duration ?? Duration.zero,
            seekPreview: seekPreview,
            colorScheme: colorScheme,
            metadata: metadata,
            compact: compact,
            // The footer's toolbar holds shuffle and repeat.
            showPlaybackModes: false,
            phoneLayout: phone && !compact,
            kind: kind,
          ),
          if (showVolume)
            // The player menu can hide it; the hardware buttons still apply.
            // The gap stays so the transport keeps its room above the
            // footer. A phone shows it only once chosen.
            Consumer(
              builder: (context, ref, _) => Padding(
                padding: EdgeInsets.only(top: compact ? 8 : 12),
                child:
                    ref.watch(
                      settingsProvider.select((s) => s.playerShowVolume),
                    )
                    ? const PlayerVolumeControl()
                    : null,
              ),
            ),
        ].map(_band),
    ];
  }

  /// Hides the Material heart the instant a swipe-down route drag begins,
  /// while keeping its layout space and state intact if the drag cancels.
  static Widget _swipeHidingHeart(BuildContext context, Widget child) {
    final route = NowPlayingRoute.routeOf(context);
    if (route is! NowPlayingRoute) return child;
    return AnimatedBuilder(
      animation: route.animation ?? kAlwaysCompleteAnimation,
      child: child,
      builder: (context, child) {
        final dragging =
            route.morphFrame != null ||
            (route.animation?.value ?? 1.0) < 0.999;
        return Visibility(
          visible: !dragging,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: child!,
        );
      },
    );
  }

  /// A part of the controls, which rise with a phone's surface.
  static Widget _band(Widget child) =>
      PlayerMorphPart(role: PlayerMorphRole.band, child: child);
}
