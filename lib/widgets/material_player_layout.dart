import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/material_wide_player.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_compact_bar.dart';
import 'package:mornye/widgets/player_fitted_pane.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_lyric_preview.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/player_panel_transition.dart';
import 'package:mornye/widgets/playback_source_label.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_title_shade.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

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
    this.titleTop,
    this.above = 0,
    this.landscapeLyricsArtwork = false,
    this.barHeight = 0,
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

  /// Told where the title starts on the page, for the shade behind it on a
  /// [fullScreenArtwork] cover.
  final ValueNotifier<double?>? titleTop;

  /// How far below the top of the page this layout starts.
  final double above;

  /// How much of the top the page's own bar covers. The lyrics pass under
  /// it to the top of the screen; everything else stays below.
  final double barHeight;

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
  Widget build(BuildContext context) => MediaQuery.removePadding(
    context: context,
    removeTop: barHeight > 0,
    child: Builder(builder: _build),
  );

  Widget _belowBar(Widget child) => Padding(
    padding: EdgeInsets.only(top: barHeight),
    child: child,
  );

  /// [lyrics] running on under the page's bar, softened there by the same
  /// frost as other pages' bars, or fading out behind it without blur. Once
  /// the bar's buttons hide, the lines stay clear up to the status bar,
  /// which keeps a thin blur.
  Widget _underBar(Widget lyrics) => Consumer(
    builder: (context, ref, lyrics) {
      final blur = ref.watch(backdropBlurEnabledProvider);
      // In step with the buttons it is there for.
      return PlayerPanelTransition.sampled(
        open: immersive,
        motion: PlayerLyricsControlsVisibility.motion(context),
        child: lyrics,
        builder: (context, hidden, lyrics) {
          final bar = barHeight - kToolbarHeight * hidden;
          double toward(double shown, double thin) =>
              shown + (thin - shown) * hidden;
          return LyricsRoomAbove(
            height: barHeight,
            fade: blur
                ? LyricsRoomAbove.noFade
                // Nearly gone where they reach the bar's buttons.
                : (clear: toward(barHeight - 36, 0), whole: bar),
            child: Stack(
              fit: StackFit.expand,
              children: [
                lyrics!,
                if (blur)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: bar,
                    child: TopBarFrost(
                      color: Colors.transparent,
                      sigma: toward(TopBarFrost.blurSigma, 5),
                      feather: toward(TopBarFrost.featherBelow, 8),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
    child: lyrics,
  );

  Widget _build(BuildContext context) {
    // The footer folds away one frame at a time. Let the lyrics take that
    // room without rebuilding the lyrics, title and transport at each height.
    final plainLyrics = Builder(builder: lyricsBuilder);
    final lyrics = barHeight > 0 ? _underBar(plainLyrics) : plainLyrics;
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
        final height = constraints.maxHeight - barHeight;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        int decodeWidth(double size) => math.max(1, (size * dpr).round());
        late final change = playerTrackChangeMotion(context);
        late final scale = AppMotion.spatialSlow(context, change);
        // A track change keeps the old cover until the new one has a frame.
        PlayerArtwork picture(MediaItem item, double decodeSize) =>
            PlayerArtwork(
              artUri: item.artUri?.toString(),
              trackAnimation: item.extras?['trackArtworkAnimation'] as String?,
              colorScheme: colorScheme,
              cacheWidth: decodeWidth(decodeSize),
              crossfade: change,
              crossfadeScale: scale,
            );

        // [restAt] is the part of a paused cover that stays as it shrinks.
        Widget artworkAt(
          double artSize, {
          double? decodeSize,
          PlayerArtwork? still,
          Alignment restAt = Alignment.center,
        }) => fullScreenArtwork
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
                        final restingScale = resting ? 0.9 : 1.0;
                        // The small cover of a short window keeps a
                        // corner in proportion.
                        final radius = artSize < 96
                            ? (resting ? 16.0 : 12.0)
                            : (resting ? 40.0 : 20.0);
                        // Flutter keeps a Hero's original child throughout
                        // a flight. A held drag can outlast that song.
                        final flying = PlayerCoverFlight.active(context);
                        final item = flying
                            ? ref.watch(currentMediaItemProvider).value
                            : null;
                        final image = RepaintBoundary(
                          child: item == null || identical(item, mediaItem)
                              ? artwork
                              : SizedBox.square(
                                  dimension: artSize,
                                  child: picture(item, decodeSize ?? artSize),
                                ),
                        );
                        if (flying) {
                          // Only a paused cover changes scale inside the slot.
                          final cover = ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: image,
                          );
                          return Builder(
                            builder: (context) {
                              final progress = resting
                                  ? PlayerCoverFlight.toPlayerOf(context)!
                                  : 0.0;
                              return Transform.scale(
                                scale: 1 + (restingScale - 1) * progress,
                                alignment: restAt,
                                child: cover,
                              );
                            },
                          );
                        }
                        // Outside a flight the panel-sized cover follows
                        // the slow spatial spring.
                        final motion = AppMotion.spatialSlow(
                          context,
                          const AppMotionSpec(Duration.zero, Curves.linear),
                        );
                        return AnimatedScale(
                          scale: restingScale,
                          alignment: restAt,
                          duration: motion.duration,
                          curve: motion.curve,
                          // A phone's cover grows out of the mini player's
                          // in place, under the title.
                          child: UpNextPart(
                            role: UpNextPartRole.cover,
                            corner: radius,
                            pictureWidth: decodeWidth(decodeSize ?? artSize),
                            child: PlayerMorphPart(
                              role: PlayerMorphRole.cover,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(end: radius),
                                duration: motion.duration,
                                curve: motion.curve,
                                builder: (context, radius, artwork) =>
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        radius,
                                      ),
                                      child: artwork,
                                    ),
                                child: image,
                              ),
                            ),
                          ),
                        );
                      },
                      child: SizedBox.square(
                        dimension: artSize,
                        child:
                            still ?? picture(mediaItem, decodeSize ?? artSize),
                      ),
                    ),
                  ),
                ),
              );

        // The card's widest side in [room], and the side its height allows.
        ({double width, double side}) cardIn(BuildContext context, Size room) {
          final width = math.min(
            playerCoverMaxSize(
              MediaQuery.sizeOf(context),
              userScale: AdaptiveUiScale.userOf(context),
            ),
            room.width - 64,
          );
          return (
            width: width,
            side: math.max(0.0, math.min(width, room.height - 24)),
          );
        }

        Widget cover() => LayoutBuilder(
          key: const ValueKey('material-player-cover'),
          builder: (context, area) => Consumer(
            builder: (context, ref, _) {
              final scale = ref.watch(
                settingsProvider.select((s) => s.playerCoverSize),
              );
              final card = cardIn(context, area.biggest);
              // Beside the lyrics the cover grows as the bars fold. Share
              // one decode at its widest size through the whole motion.
              return artworkAt(
                card.side * scale,
                decodeSize: artworkBesideLyrics ? card.width * scale : null,
              );
            },
          ),
        );

        Widget lyricsPanel() => KeyedSubtree(
          key: const ValueKey('material-player-lyrics'),
          child: lyrics,
        );

        Widget visual() => _PlayerPanels(
          mediaId: mediaItem.id,
          lyrics: showLyrics,
          child: showLyrics ? lyricsPanel() : _belowBar(cover()),
        );

        // Tablet/landscape: artwork pane left, metadata and controls right,
        // instead of one narrow column in a sea of empty space.
        // A phone on its side: the pane's controls shrink to fit and leave
        // the volume to the hardware buttons, as a short portrait phone does.
        final short = isShortWindow(MediaQuery.sizeOf(context));
        final twoPane =
            landscape ||
            (constraints.maxWidth >= 720 && constraints.maxWidth > height);
        if (twoPane) {
          if (artworkBesideLyrics) {
            return Row(
              key: const ValueKey('material-landscape-artwork-lyrics'),
              children: [
                Expanded(
                  child: _mixerOver(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 16,
                    ),
                    cover(),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        ...landscapeHeader,
                        Expanded(
                          child: _PlayerPanels(
                            mediaId: mediaItem.id,
                            lyrics: showLyrics,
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
          if (!short &&
              !fullScreenArtwork &&
              MaterialWidePlayer.fits(context, height)) {
            final pane = Size(constraints.maxWidth / 2, height);
            return Consumer(
              builder: (context, ref, _) {
                final side =
                    cardIn(context, pane).side *
                    ref.watch(
                      settingsProvider.select((s) => s.playerCoverSize),
                    );
                // The slot moves and resizes. Its image and decode stay at
                // the full size, even when the direction changes.
                final still = picture(mediaItem, side);
                return MaterialWidePlayer(
                  lyricsOpen: showLyrics,
                  top: barHeight,
                  lyrics: _PlayerPanels(
                    mediaId: mediaItem.id,
                    lyrics: showLyrics,
                    child: showLyrics ? lyricsPanel() : const SizedBox.expand(),
                  ),
                  coverSide: side,
                  coverBuilder: (current, open) => KeyedSubtree(
                    key: const ValueKey('material-player-cover'),
                    child: artworkAt(
                      current,
                      decodeSize: side,
                      still: still,
                      // Over the title a paused cover keeps the edge and
                      // the air they share.
                      restAt: Alignment.lerp(
                        Alignment.center,
                        AlignmentDirectional.bottomStart.resolve(
                          Directionality.of(context),
                        ),
                        open,
                      )!,
                    ),
                  ),
                  mediaItem: mediaItem,
                  colorScheme: colorScheme,
                  title: _metadataAndControls(
                    context,
                    compact: true,
                    showControls: false,
                  ),
                  controls: _metadataAndControls(
                    context,
                    compact: true,
                    showMetadata: false,
                    foldVolume:
                        showLyrics &&
                        MaterialWidePlayer.foldsVolume(context, height),
                  ),
                );
              },
            );
          }
          return Row(
            children: [
              Expanded(child: visual()),
              if (short)
                Expanded(
                  child: _belowBar(
                    _mixerOver(
                      PlayerFittedPane(
                        children: _metadataAndControls(
                          context,
                          compact: true,
                          showVolume: false,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: _belowBar(
                    _mixerOver(
                      SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: height - 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: _metadataAndControls(
                              context,
                              compact: true,
                            ),
                          ),
                        ),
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
        if (materialPlayerShort(context) || height < _fullColumnMinHeight) {
          return _PlayerPanels(
            mediaId: mediaItem.id,
            lyrics: showLyrics,
            child: showLyrics
                ? KeyedSubtree(
                    key: const ValueKey('material-player-lyrics'),
                    child: _mixerOver(
                      padding: EdgeInsets.fromLTRB(24, barHeight, 24, 0),
                      lyrics,
                    ),
                  )
                // Larger text than the window holds scrolls.
                : _belowBar(
                    SingleChildScrollView(
                      key: const ValueKey('material-player-short'),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height),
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
                  ),
          );
        }

        // Every upright phone keeps the volume row at any Interface size.
        // Only a column too short for it leaves it to the keys.
        final showVolume =
            height >=
            MediaQuery.textScalerOf(context).scale(_volumeMinColumnHeight);
        const titleGap = 12.0;
        final titleTop = fullScreenArtwork ? this.titleTop : null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              Expanded(
                child: titleTop == null
                    ? visual()
                    : PlayerTitleTopFinder(
                        titleTop: titleTop,
                        above: above,
                        gap: titleGap,
                        child: visual(),
                      ),
              ),
              PlayerLyricsControlsCollapse(
                hidden: immersive && showLyrics,
                child: SongMixerDock(
                  mediaItem: mediaItem,
                  seekPreview: seekPreview,
                  colorScheme: colorScheme,
                  child: Padding(
                    padding: const EdgeInsets.only(top: titleGap),
                    child: PlayerQueueSwipeRegion(
                      onOpenQueue: onOpenQueue,
                      child: showVolume ? withVolume : withoutVolume,
                    ),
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

  /// [child], which makes way for the mixer in its own room.
  Widget _mixerOver(
    Widget child, {
    EdgeInsets padding = const EdgeInsets.fromLTRB(28, 8, 28, 0),
  }) => SongMixerDock(
    mediaItem: mediaItem,
    seekPreview: seekPreview,
    colorScheme: colorScheme,
    fill: true,
    padding: padding,
    child: child,
  );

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
    child: RepaintBoundary(
      child: motion.duration == Duration.zero
          ? child
          : AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: AlignmentDirectional.topStart,
              child: child,
            ),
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
    bool foldVolume = false,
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
    final titleStyle =
        (compact
                ? Theme.of(context).textTheme.titleLarge
                : Theme.of(context).textTheme.headlineSmall)
            ?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            );
    final titleSize = MediaQuery.textScalerOf(context).scale(
      (compact
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.headlineSmall)
              ?.fontSize ??
          24,
    );
    final subtitleSize = MediaQuery.textScalerOf(
      context,
    ).scale(subtitleStyle?.fontSize ?? 16);
    // A phone names the source in its Audio info sheet instead.
    final sourceLabel = showSourceLabel && !phone
        ? PlaybackSourceLabel(
            item: mediaItem,
            color: colorScheme.onSurfaceVariant,
          )
        : null;
    return [
      if (showMetadata) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A skip the app started crossfades in place. When the next
              // title takes another number of lines, the block resizes
              // on the slow spatial spring as the old title leaves.
              _resized(
                titleResize,
                QueuedTrackCrossfade(
                  trackKey: mediaItem.id,
                  alignment: AlignmentDirectional.topStart,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PlayerMorphPart(
                              role: PlayerMorphRole.titleLines,
                              fontSize: titleSize,
                              child: UpNextPart(
                                role: UpNextPartRole.title,
                                fontSize: titleSize,
                                style: titleStyle,
                                child: PlayerMetadataTitle(
                                  mediaItem: mediaItem,
                                  metadata: metadata,
                                  style: titleStyle,
                                  textAlign: TextAlign.start,
                                  maxLines: compact ? 1 : 2,
                                ),
                              ),
                            ),
                            SizedBox(height: compact ? 4 : 6),
                            ?sourceLabel,
                            PlayerMorphPart(
                              role: PlayerMorphRole.artist,
                              fontSize: subtitleSize,
                              child: UpNextPart(
                                role: UpNextPartRole.artist,
                                fontSize: subtitleSize,
                                style: subtitleStyle,
                                child: !kind.isSong
                                    ? PlayerKindSubtitle(
                                        item: mediaItem,
                                        style: subtitleStyle,
                                        maxLines: kind.isLive ? 2 : 1,
                                      )
                                    : Consumer(
                                        builder: (context, ref, _) {
                                          final track = ref
                                              .watch(
                                                playerCollectionTrackProvider(
                                                  mediaItem,
                                                ),
                                              )
                                              .value;
                                          // No extensionId: a downloaded track's
                                          // source is its download service, not
                                          // a metadata catalog.
                                          return ClickableArtistName(
                                            artistName: mediaItem.artist ?? '',
                                            artistId: track?.artistId,
                                            style: subtitleStyle,
                                            textAlign: TextAlign.start,
                                          );
                                        },
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                fontSize: titleSize,
              ),
              if (kind.isSpoken)
                _band(
                  PlayerSpokenDetails(
                    kind: kind,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              // Outside the crossfade: the line keeps its row from one
              // song to the next, so a skip moves nothing around it.
              if (kind.isSong && !showLyrics && !compact)
                _band(
                  PlayerLyricPreview(
                    metadata: metadata,
                    seekPreview: seekPreview,
                    colorScheme: colorScheme,
                    onTap: onOpenLyrics,
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: compact ? 12 : 24),
      ],
      // They rise with a phone's surface as it opens.
      if (showControls)
        ...[
          // Unkeyed: a skip keeps the pressed button, and the line glides
          // back from where it was.
          PlayerPlaybackControls(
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
            PlayerLyricsControlsCollapse(
              hidden: foldVolume,
              child: Consumer(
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
            )
          else if (compact)
            // A phone on its side: the wide transport ends right over the
            // footer's buttons.
            const SizedBox(height: 12),
        ].map(_band),
    ];
  }

  /// A part of the controls, which rise with a phone's surface. Its picture
  /// only moves, so the buttons are not painted again on every frame.
  static Widget _band(Widget child) => PlayerMorphPart(
    role: PlayerMorphRole.band,
    child: RepaintBoundary(child: child),
  );
}

/// The player has just two panels. Reversing their fade can keep the same
/// lyric scroll position and artwork, even through several quick taps.
class _PlayerPanels extends StatefulWidget {
  const _PlayerPanels({
    required this.mediaId,
    required this.lyrics,
    required this.child,
  });

  final String mediaId;
  final bool lyrics;
  final Widget child;

  @override
  State<_PlayerPanels> createState() => _PlayerPanelsState();
}

class _PlayerPanelsState extends State<_PlayerPanels>
    with SingleTickerProviderStateMixin {
  late final _lyrics = AnimationController(
    vsync: this,
    value: widget.lyrics ? 1 : 0,
  )..addStatusListener(_settled);
  late final _other = ReverseAnimation(_lyrics);
  Widget? _leaving;
  bool _lyricsOnTop = false;

  bool get _moves =>
      MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
      TickerMode.valuesOf(context).enabled;

  void _settled(AnimationStatus status) {
    if (_leaving != null && !status.isAnimating) {
      setState(() => _leaving = null);
    }
  }

  void _finish() {
    _leaving = null;
    _lyrics.value = widget.lyrics ? 1 : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_leaving != null && !_moves) _finish();
  }

  @override
  void didUpdateWidget(_PlayerPanels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId) {
      if (_leaving != null || oldWidget.lyrics != widget.lyrics) _finish();
      return;
    }
    if (oldWidget.lyrics == widget.lyrics) return;
    if (!_moves) return _finish();
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    // Keep the paint order through a reversal. Even with unchanged opacity,
    // putting the other translucent layer in front would flash for a frame.
    if (_leaving == null) _lyricsOnTop = widget.lyrics;
    _leaving = oldWidget.child;
    _lyrics.duration = fade.duration;
    if (widget.lyrics) {
      _lyrics.animateTo(1, curve: fade.curve);
    } else {
      _lyrics.animateBack(0, curve: fade.curve);
    }
  }

  @override
  void dispose() {
    _lyrics.dispose();
    super.dispose();
  }

  // Both sides are still visible. Muting the outgoing side before it has
  // faded would replace a live cover with its poster and hide lyric dots.
  // Only the incoming side can receive input or fly back to the player bar.
  Widget _panel(bool lyrics, Widget child) {
    final active = widget.lyrics == lyrics;
    return FadeTransition(
      key: ValueKey(lyrics),
      opacity: lyrics ? _lyrics : _other,
      child: HeroMode(
        enabled: active,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: IgnorePointer(ignoring: !active, child: child),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _panel(widget.lyrics, widget.child);
    final old = _leaving;
    final leaving = old == null ? null : _panel(!widget.lyrics, old);
    return Stack(
      alignment: Alignment.center,
      children: leaving == null
          ? [current]
          : _lyricsOnTop == widget.lyrics
          ? [leaving, current]
          : [current, leaving],
    );
  }
}
