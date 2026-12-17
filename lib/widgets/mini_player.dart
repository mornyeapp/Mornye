import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart' show SpringSimulation, Tolerance;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:material_3_expressive/components/progress_indicators/components/m3e_linear_progress_painter.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/player_artwork_video_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_track_swipe.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/swipe_commit_haptic.dart';
import 'package:mornye/widgets/mini_player_hold_menu.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart' show mornyeMenuAnchor;
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_player_background.dart'
    show mornyePlayerGradient;

class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({
    super.key,
    this.compact = false,
    this.bottomPadding = 8,
    this.paintMaterialSurface = true,
    this.onGlassLiftChanged,
  });

  /// The bottom bar uses this to stop sharing the lift's backdrop while the
  /// menu shows its own copy of the player.
  final ValueChanged<bool>? onGlassLiftChanged;

  final bool compact;
  final double bottomPadding;

  /// The phone shell can paint one opaque fill behind both bars.
  final bool paintMaterialSurface;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  Uri? _warmedArtUri;
  (Uri, int)? _warmedTransition;

  @override
  void initState() {
    super.initState();
    RasterSnapshots.readiness.addListener(_warmCurrentArtwork);
    ref.listenManual(
      currentMediaItemProvider.select((item) => item.value?.artUri),
      (_, _) => _warmCurrentArtwork(),
    );
    ref.listenManual(
      settingsProvider.select((settings) => settings.playerCoverStyle),
      (_, _) => _warmCurrentArtwork(includeMini: false),
    );
  }

  @override
  void dispose() {
    RasterSnapshots.readiness.removeListener(_warmCurrentArtwork);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warmCurrentArtwork(includeMini: false);
  }

  // Playback can advance many tracks with the screen off. Only prepare the
  // current one when Android has a surface again.
  void _warmCurrentArtwork({bool includeMini = true}) {
    if (!RasterSnapshots.ready) return;
    final artUri = ref.read(currentMediaItemProvider).value?.artUri;
    _warmCoverColour(artUri);
    _warmFullScreenArtwork(artUri);
    if (includeMini) _warmMiniCover(artUri);
  }

  // This listener runs under the full player too, so a song changed there
  // has its cover ready when the player closes onto this bar.
  void _warmMiniCover(Uri? artUri) {
    final provider = coverImageProvider(
      artUri?.toString(),
      cacheWidth: PlayerArtwork.miniCacheWidth,
    );
    if (provider == null) return;
    unawaited(precacheImage(provider, context, onError: (_, _) {}));
  }

  void _warmFullScreenArtwork(Uri? artUri) {
    // Both Mornye cover styles open at this width, Material only its
    // full-screen one.
    if (isDesktopPlatform ||
        artUri == null ||
        (!context.isMornye &&
            ref.read(settingsProvider).playerCoverStyleFor(mornye: false) !=
                'fullscreen') ||
        MediaQuery.orientationOf(context) != Orientation.portrait) {
      _warmedTransition = null;
      return;
    }
    final width = PlayerArtwork.transitionCacheWidth(context);
    final inputs = (artUri, width);
    if (inputs == _warmedTransition) return;
    final provider = coverImageProvider(artUri.toString(), cacheWidth: width);
    if (provider == null) return;
    _warmedTransition = inputs;
    // Failed warm-up uses the artwork widget's existing placeholder.
    unawaited(precacheImage(provider, context, onError: (_, _) {}));
  }

  // The Mornye full player shades itself from the cover's source colour;
  // resolving it with the track lets the player open on its final colour.
  void _warmCoverColour(Uri? artUri) {
    if (!context.isMornye || artUri == _warmedArtUri) return;
    _warmedArtUri = artUri;
    final source = artUri?.toString();
    if (source != null && source.isNotEmpty) {
      unawaited(CoverPalette.resolveSourceColor(source));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(playerUiEnabledProvider)) return const SizedBox.shrink();
    final body = _MiniPlayerBody(
      compact: widget.compact,
      bottomPadding: widget.bottomPadding,
      paintMaterialSurface: widget.paintMaterialSurface,
      onGlassLiftChanged: widget.onGlassLiftChanged,
    );
    if (context.isMornye) return body;
    // Material takes the track's artwork scheme, like the full player.
    final artUri = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.artUri?.toString()),
    );
    // The phone shell already gives the whole bar this cover's scheme; a
    // second scope would only move the same scheme again.
    final enclosing = context
        .findAncestorWidgetOfExactType<PlayerArtworkTheme>();
    if (enclosing != null && enclosing.artUri == artUri) return body;
    return PlayerArtworkTheme(artUri: artUri, child: body);
  }
}

class _MiniPlayerBody extends ConsumerStatefulWidget {
  const _MiniPlayerBody({
    required this.compact,
    required this.bottomPadding,
    required this.paintMaterialSurface,
    required this.onGlassLiftChanged,
  });

  final bool compact;
  final double bottomPadding;
  final bool paintMaterialSurface;
  final ValueChanged<bool>? onGlassLiftChanged;

  @override
  ConsumerState<_MiniPlayerBody> createState() => _MiniPlayerBodyState();
}

class _MiniPlayerBodyState extends ConsumerState<_MiniPlayerBody>
    with SingleTickerProviderStateMixin {
  final _surfaceKey = GlobalKey();
  final _artworkKey = GlobalKey();

  /// The Mornye bar's glass, which its hold menu's card lifts out of.
  final _barKey = GlobalKey();

  Rect? _bounds(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final overlay = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay?.context.findRenderObject();
    // Where the bar is drawn this frame, also before its dip is laid out.
    return MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      Offset.zero & box.size,
    ).translate(0, NowPlayingRoute.landingDip.value - _drawnDip);
  }

  /// The landing dip the bar was last built with.
  double _drawnDip = 0;

  /// Upward travel of the current vertical drag, in logical pixels.
  double _dragUp = 0;
  bool _dragCancelled = false;
  final _openHaptic = SwipeCommitHaptic();

  /// Live 1:1 upward drag preview shown before committing [NowPlayingRoute],
  /// so the player surface tracks the finger immediately without triggering
  /// Navigator's active-pointer cancellation mid-drag.
  OverlayEntry? _dragOverlay;
  AnimationController? _dragController;
  final _draggingUp = ValueNotifier<bool>(false);
  late final _coverAway = Listenable.merge([
    NowPlayingRoute.coverLanding,
    _draggingUp,
  ]);

  /// Whether the bar is shown as the card of its hold menu instead.
  final _lifted = ValueNotifier<bool>(false);
  double _dragRange = 1;
  bool _dragHeldMoving = false;
  int _dragSettleGen = 0;

  static const _dragTolerance = Tolerance(distance: 0.002, velocity: 0.02);

  @override
  void dispose() {
    _removeDragPreview(resetMoving: true);
    _dragController?.dispose();
    _draggingUp.dispose();
    _lifted.dispose();
    super.dispose();
  }

  void _removeDragPreview({required bool resetMoving}) {
    _dragSettleGen++;
    _dragOverlay
      ?..remove()
      ..dispose();
    _dragOverlay = null;
    _dragController?.stop();
    if (_draggingUp.value) _draggingUp.value = false;
    if (_dragHeldMoving) {
      _dragHeldMoving = false;
      if (resetMoving) NowPlayingRoute.moving.value = false;
    }
  }

  /// Whether the Mornye player opens with its cover across the page, by the
  /// cover style or around the song's animated cover. No square cover rises
  /// out of the bar onto such a page.
  bool _opensFullBleed(MediaItem mediaItem) {
    final settings = ref.read(settingsProvider);
    if (settings.playerCoverStyleFor(mornye: true) == 'fullscreen') return true;
    return mediaKindOf(mediaItem).isSong &&
        mediaItem.extras?['trackArtwork'] != true &&
        settings.motionArtworkEnabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        ref.read(songMotionArtworkProvider(_motionSong(mediaItem))).value !=
            null;
  }

  NowPlayingRoute _createNowPlayingRoute({
    double initialOpenProgress = 0,
    double initialOpenVelocity = 0,
  }) {
    final mornye = context.isMornye;
    final mediaItem = ref.read(currentMediaItemProvider).value;
    final isPlaying = ref.read(playbackPlayingProvider);
    final isLoading = ref.read(playbackLoadingProvider);
    final remote = ref.read(activeRemotePlaybackProvider) != null;
    final colorScheme = Theme.of(context).colorScheme;
    final expressive = materialExpressiveEnabled(context);
    final coverSize = context.tokens.coverMini;
    return NowPlayingRoute(
      child: const NowPlayingScreen(),
      initialOpenProgress: initialOpenProgress,
      initialOpenVelocity: initialOpenVelocity,
      miniPlayerGeometry: () {
        if (!mounted) return null;
        final surface = _bounds(_surfaceKey);
        final artwork = _bounds(_artworkKey);
        if (surface == null || artwork == null) return null;
        return (surface: surface, artwork: artwork);
      },
      miniPlayerHeader: mornye || isDesktopPlatform || mediaItem == null
          ? null
          : (routeContext) => !mounted
                ? const SizedBox.shrink()
                : _buildHandoverHeader(
                    routeContext,
                    mediaItem: mediaItem,
                    colorScheme: colorScheme,
                    coverSize: coverSize,
                    isPlaying: isPlaying,
                    isLoading: isLoading,
                    remote: remote,
                    expressive: expressive,
                  ),
      openingCover: mornye && mediaItem != null && !_opensFullBleed(mediaItem)
          ? (routeContext) => PlayerArtwork(
              artUri: mediaItem.artUri?.toString(),
              colorScheme: colorScheme,
              // The decode the player shows next.
              cacheWidth: PlayerArtwork.transitionCacheWidth(routeContext),
              iconSize: 48,
              crossfade: null,
            )
          : null,
      // On a phone the player is the mini player expanded: it grows out of
      // this bar and shrinks back into it. Reduced motion opens at once.
      morph: isDesktopPlatform
          ? null
          : AppMotion.spatial(
              context,
              const AppMotionSpec(Duration.zero, Curves.linear),
              mornye: MornyeMotion.standard,
            ),
    );
  }

  Widget _buildHandoverHeader(
    BuildContext context, {
    required MediaItem mediaItem,
    required ColorScheme colorScheme,
    required double coverSize,
    required bool isPlaying,
    required bool isLoading,
    required bool remote,
    required bool expressive,
    bool includeArtwork = false,
  }) {
    final subtitle = remote
        ? context.l10n.linkPlayingOn(
            ref.read(activeRemotePlaybackProvider)?.name ?? '',
          )
        : playerSubtitle(context, ref, mediaItem);
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (includeArtwork)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox.square(
                  dimension: coverSize,
                  child: PlayerArtwork(
                    artUri: mediaItem.artUri?.toString(),
                    colorScheme: colorScheme,
                    cacheWidth: PlayerArtwork.miniCacheWidth,
                    iconSize: 22,
                    crossfade: null,
                  ),
                ),
              )
            else
              // Leave space for the flying Hero cover so two covers never stack.
              SizedBox.square(dimension: coverSize),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExplicitTrackTitle(
                    title: mediaItem.title,
                    explicit:
                        parseExplicitFlag(mediaItem.extras?['explicit']) ==
                        true,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: remote
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (expressive) ...[
              const SizedBox(width: 8),
              ExpressivePlaybackTransport(
                colorScheme: colorScheme,
                playing: isPlaying,
                loading: isLoading,
                mini: true,
                playTooltip: '',
                previousTooltip: '',
                nextTooltip: '',
                onPlayPause: () {},
                onPrevious: () {},
                onNext: () {},
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _ensureDragPreview() {
    if (_dragOverlay != null) return;
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    final mediaItem = ref.read(currentMediaItemProvider).value;
    if (overlay == null || mediaItem == null) return;
    final mornye = context.isMornye;
    final miniBounds = _bounds(_surfaceKey);
    final miniArtwork = _bounds(_artworkKey);
    final screenSize = MediaQuery.sizeOf(context);
    // The surface grows out of the bar, its top edge under the finger.
    _dragRange = miniBounds != null && miniBounds.top > 120
        ? miniBounds.top
        : math.max(240.0, screenSize.height * 0.75);
    final controller = _dragController ??= AnimationController.unbounded(
      vsync: this,
    );
    controller.stop();
    controller.value = 0;
    if (!NowPlayingRoute.moving.value) {
      NowPlayingRoute.moving.value = true;
      _dragHeldMoving = true;
    }
    final restingCover =
        mornye && miniArtwork != null && !_opensFullBleed(mediaItem)
        ? NowPlayingRoute.restingCoverFor(screenSize)
        : null;
    // The Material bar hides under its preview; Mornye's lends it its cover.
    if (miniBounds != null &&
        !miniBounds.isEmpty &&
        (!mornye || restingCover != null)) {
      _draggingUp.value = true;
    }
    final colorScheme = Theme.of(context).colorScheme;
    final isPlaying = ref.read(playbackPlayingProvider);
    final isLoading = ref.read(playbackLoadingProvider);
    final remote = ref.read(activeRemotePlaybackProvider) != null;
    final expressive = materialExpressiveEnabled(context);
    final coverSize = context.tokens.coverMini;
    final subtitle = remote
        ? context.l10n.linkPlayingOn(
            ref.read(activeRemotePlaybackProvider)?.name ?? '',
          )
        : playerSubtitle(context, ref, mediaItem);
    final artSource = mediaItem.artUri?.toString();
    final mornyeGradient = mornye
        ? mornyePlayerGradient(
            artSource == null || artSource.isEmpty
                ? null
                : CoverPalette.peekSourceColor(artSource),
            fullBleed: false,
          )
        : null;
    final entry = OverlayEntry(
      builder: (overlayContext) => IgnorePointer(
        // A stand-in for the bar and the player: neither is read out twice.
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final progress = controller.value.clamp(0.0, 1.0);
              final size = MediaQuery.sizeOf(context);
              if (!mornye && miniBounds != null && !miniBounds.isEmpty) {
                final bounds = Rect.lerp(
                  miniBounds,
                  Offset.zero & size,
                  progress,
                )!;
                final headerOpacity = NowPlayingRoute.handoverBarOpacity(
                  progress,
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.32 * progress),
                    ),
                    Positioned.fromRect(
                      rect: bounds,
                      child: ColoredBox(
                        key: const ValueKey('mini-player-drag-preview'),
                        color: colorScheme.surface,
                        child: headerOpacity > 0
                            ? Align(
                                alignment: Alignment.topCenter,
                                child: SizedBox(
                                  height: miniBounds.height,
                                  child: Opacity(
                                    opacity: headerOpacity,
                                    child: _buildHandoverHeader(
                                      context,
                                      mediaItem: mediaItem,
                                      colorScheme: colorScheme,
                                      coverSize: coverSize,
                                      isPlaying: isPlaying,
                                      isLoading: isLoading,
                                      remote: remote,
                                      expressive: expressive,
                                      includeArtwork: true,
                                    ),
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                );
              }
              // Mornye grows out of its capsule as the player then does.
              final grows = miniBounds != null && !miniBounds.isEmpty;
              if (grows && restingCover != null) {
                // The cover takes the path the player's own then takes on,
                // so letting go hands it over in place.
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fromRect(
                      rect: Rect.lerp(
                        miniBounds,
                        Offset.zero & size,
                        progress,
                      )!,
                      child: Opacity(
                        // Over the bar until it is solid.
                        opacity: (progress / 0.2).clamp(0.0, 1.0),
                        child: ClipRRect(
                          key: const ValueKey('mini-player-drag-preview'),
                          borderRadius: BorderRadius.circular(
                            32 * (1 - progress),
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(gradient: mornyeGradient),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: Rect.lerp(miniArtwork, restingCover, progress)!,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6 + 6 * progress),
                          boxShadow: [
                            BoxShadow.lerp(
                              null,
                              NowPlayingRoute.coverShadow,
                              progress,
                            )!,
                          ],
                        ),
                        child: ClipRRect(
                          key: const ValueKey('mini-player-drag-cover'),
                          borderRadius: BorderRadius.circular(6 + 6 * progress),
                          child: PlayerArtwork(
                            artUri: artSource,
                            colorScheme: colorScheme,
                            cacheWidth: PlayerArtwork.transitionCacheWidth(
                              context,
                            ),
                            iconSize: 48,
                            crossfade: null,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }
              final bounds = grows
                  ? Rect.lerp(miniBounds, Offset.zero & size, progress)!
                  : Rect.fromLTWH(
                      0,
                      size.height * (1 - progress),
                      size.width,
                      size.height,
                    );
              final cornerRadius = grows
                  ? 32 * (1 - progress)
                  : bounds.top.clamp(0.0, 32.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fromRect(
                    rect: bounds,
                    child: ClipRRect(
                      key: const ValueKey('mini-player-drag-preview'),
                      borderRadius: BorderRadius.circular(cornerRadius),
                      child: NowPlayingRoute.growingPage(
                        context: context,
                        size: size,
                        width: bounds.width,
                        child: DecoratedBox(
                          decoration: BoxDecoration(gradient: mornyeGradient),
                          child: Material(
                            type: MaterialType.transparency,
                            child: SafeArea(
                              bottom: false,
                              child: Column(
                                children: [
                                  const SizedBox(height: 10),
                                  Container(
                                    width: 36,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.36,
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  Flexible(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 32,
                                      ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 320,
                                          maxHeight: 320,
                                        ),
                                        child: AspectRatio(
                                          aspectRatio: 1,
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            child: PlayerArtwork(
                                              artUri: artSource,
                                              colorScheme: colorScheme,
                                              // The decode the player shows next.
                                              cacheWidth:
                                                  PlayerArtwork.transitionCacheWidth(
                                                    context,
                                                  ),
                                              iconSize: 48,
                                              crossfade: null,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                    ),
                                    child: Text(
                                      mediaItem.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                    ),
                                    child: Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            color: Colors.white.withValues(
                                              alpha: 0.72,
                                            ),
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    _dragOverlay = entry;
    overlay.insert(entry);
  }

  void _settleDragPreviewClosed({double velocity = 0}) {
    if (_dragOverlay == null) return;
    final controller = _dragController;
    if (controller == null || controller.value <= 0.002) {
      _removeDragPreview(resetMoving: true);
      return;
    }
    final gen = ++_dragSettleGen;
    final spring = context.isMornye
        ? MornyeMotion.standardSpring
        : MotionPace.spring(M3EMotion.spatialDefault.toDescription());
    controller
        .animateWith(
          SpringSimulation(
            spring,
            controller.value,
            0,
            velocity.clamp(-6.0, 2.0),
            tolerance: _dragTolerance,
            snapToEnd: true,
          ),
        )
        .whenCompleteOrCancel(() {
          if (gen != _dragSettleGen || !mounted) return;
          _removeDragPreview(resetMoving: true);
        });
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    _dragUp -= details.primaryDelta ?? 0;
    _openHaptic.update(_dragUp > 48);
    if (isDesktopPlatform || MediaQuery.disableAnimationsOf(context)) return;
    if (_dragUp > 0) {
      _dragSettleGen++;
      _ensureDragPreview();
      final controller = _dragController;
      if (controller != null) {
        controller.stop();
        controller.value = (_dragUp / _dragRange).clamp(
          0.0,
          NowPlayingRoute.maxHandoffProgress,
        );
      }
    } else if (_dragOverlay != null) {
      _dragController?.value = 0;
    }
  }

  void _openNowPlaying() {
    // A tap while a let-go preview still settles: the player opens alone.
    _removeDragPreview(resetMoving: false);
    Navigator.of(context, rootNavigator: true).push(_createNowPlayingRoute());
  }

  /// Takes the preview away one frame after the push. The pushed route is
  /// measured offstage for its first frame, where the page would show bare.
  void _handOffDragPreview() {
    if (_dragOverlay == null) return;
    final gen = ++_dragSettleGen;
    _dragController?.stop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (gen != _dragSettleGen || !mounted) return;
      _removeDragPreview(resetMoving: false);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final travel = _dragUp;
    _dragUp = 0;
    final velocity = -(details.primaryVelocity ?? 0);
    if (!_dragCancelled && (velocity > 300 || (velocity >= 0 && travel > 48))) {
      final progress = _dragOverlay != null
          ? (_dragController?.value ?? 0).clamp(
              0.0,
              NowPlayingRoute.maxHandoffProgress,
            )
          : 0.0;
      final handoffVelocity = _dragOverlay != null
          ? velocity / _dragRange
          : 0.0;
      Navigator.of(context, rootNavigator: true).push(
        _createNowPlayingRoute(
          initialOpenProgress: progress,
          initialOpenVelocity: handoffVelocity,
        ),
      );
      _handOffDragPreview();
      return;
    }
    _settleDragPreviewClosed(velocity: velocity / _dragRange);
  }

  void _onHorizontalRelease(DragEndDetails details, double travel) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dragCancelled ||
        (travel.abs() < PlayerTrackSwipe.followCommitDistance &&
            velocity.abs() < 550)) {
      return;
    }
    final direction = velocity.abs() >= 550 ? velocity : travel;
    final controller = ref.read(musicPlayerControllerProvider);
    if (!ref.read(playbackPlayingProvider) &&
        ref.read(activeRemotePlaybackProvider) == null) {
      if (!ref.read(playbackLoadingProvider)) unawaited(controller.dismiss());
      return;
    }
    if (direction < 0) {
      controller.next();
    } else {
      controller.previous();
    }
  }

  Widget _titles(
    BuildContext context,
    MediaItem mediaItem, {
    required bool remote,
    required int? marqueeCycles,
    required bool playing,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        OverflowMarquee(
          resetKey: (mediaItem.id, mediaItem.title),
          maxCycles: marqueeCycles,
          playing: playing,
          revealOverflowOnly: mornye,
          child: ExplicitTrackTitle(
            title: mediaItem.title,
            explicit: parseExplicitFlag(mediaItem.extras?['explicit']) == true,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // Where the music plays while the paired desktop plays in this
        // phone's place.
        if (remote)
          LinkPlayingOnText(
            key: const ValueKey('mini-player-playing-on'),
            color: colorScheme.primary,
            style: Theme.of(context).textTheme.bodySmall,
            glyphSize: 14,
          )
        else
          OverflowMarquee(
            resetKey: (mediaItem.id, mediaItem.artist),
            maxCycles: marqueeCycles,
            playing: playing,
            revealOverflowOnly: mornye,
            // A station's line is what is on air.
            child: Text(
              playerSubtitle(context, ref, mediaItem),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: mornye
                    ? Color.lerp(
                        colorScheme.onSurfaceVariant,
                        colorScheme.onSurface,
                        colorScheme.brightness == Brightness.dark ? 0.7 : 0.6,
                      )
                    : colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
    // A scrolling title only repaints the two text lines.
    return mornye ? RepaintBoundary(child: titles) : titles;
  }

  @override
  Widget build(BuildContext context) {
    final mediaItem = ref.watch(currentMediaItemProvider).value;
    if (mediaItem == null) return const SizedBox.shrink();

    final isPlaying = ref.watch(playbackPlayingProvider);
    final isLoading = ref.watch(playbackLoadingProvider);
    final remote = ref.watch(
      activeRemotePlaybackProvider.select((remote) => remote != null),
    );

    final controller = ref.read(musicPlayerControllerProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final expressive = materialExpressiveEnabled(context);
    // Talk skips back where a song has Next, as after a lapse of attention.
    final kind = mediaKindOf(mediaItem);
    final skipBack = kind.isSpoken ? watchSkipSeconds(ref).back : null;
    final nextTooltip = skipBack != null
        ? context.l10n.playerSkipBack(skipBack)
        : playerNextTooltip(context.l10n, kind);
    final VoidCallback onNext = skipBack != null
        ? controller.skipBack
        : controller.next;
    final compact = mornye && widget.compact;
    // Every marquee frame re-filters the glass chrome around it, so Mornye
    // stops the title after a few passes on every glass level.
    final marqueeCycles = mornye ? 2 : null;
    final surface = KeyedSubtree(
      key: _surfaceKey,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _openNowPlaying,
          // Mornye on touch: a hold shows what is playing over its menu.
          onLongPress: mornye && !isDesktopPlatform
              ? () {
                  final surface = _barKey.currentContext;
                  showMiniPlayerHoldMenu(
                    context,
                    ref,
                    mediaItem: mediaItem,
                    bounds: surface == null ? null : mornyeMenuAnchor(surface),
                    onOpenPlayer: _openNowPlaying,
                    onLift: (lifted) {
                      if (!mounted) return;
                      _lifted.value = lifted;
                      widget.onGlassLiftChanged?.call(lifted);
                    },
                  );
                }
              : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // A station has no progress; the empty line keeps the height.
              if (!mornye && kind.isLive)
                ExcludeSemantics(
                  child: TickerMode(
                    enabled: false,
                    child: Opacity(
                      opacity: 0,
                      child: _MiniPlayerProgress(
                        duration: Duration.zero,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        playing: false,
                      ),
                    ),
                  ),
                )
              else if (!mornye)
                _MiniPlayerProgress(
                  duration: mediaItem.duration ?? Duration.zero,
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  playing: isPlaying,
                ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 12,
                  vertical: mornye ? 0 : 8,
                ),
                child: Row(
                  children: [
                    Hero(
                      tag: kNowPlayingArtworkHeroTag,
                      // Back from the Material player the cover keeps step
                      // with the shrinking surface, on a back gesture too.
                      createRectTween: mornye || isDesktopPlatform
                          ? null
                          : NowPlayingRoute.landingFlight,
                      flightShuttleBuilder: mornye || isDesktopPlatform
                          ? null
                          : NowPlayingRoute.coverShuttle,
                      transitionOnUserGestures: !mornye && !isDesktopPlatform,
                      child: ClipRRect(
                        key: _artworkKey,
                        borderRadius: BorderRadius.circular(mornye ? 6 : 12),
                        child: SizedBox(
                          width: context.tokens.coverMini,
                          height: context.tokens.coverMini,
                          // A closing Mornye player lands its own cover here,
                          // and a drag up lifts one off; two would show.
                          child: ListenableBuilder(
                            listenable: _coverAway,
                            builder: (context, cover) => Opacity(
                              opacity:
                                  NowPlayingRoute.coverLanding.value ||
                                      _draggingUp.value
                                  ? 0
                                  : 1,
                              child: cover,
                            ),
                            child: _MiniPlayerCover(
                              mediaItem: mediaItem,
                              colorScheme: colorScheme,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: compact ? 8 : 12),
                    Expanded(
                      // The lines follow a sideways swipe; the cover stays.
                      child: PlayerTrackCrossfade(
                        trackKey: mediaItem.id,
                        child: PlayerTrackSwipeTitles(
                          current: mediaItem,
                          builder: (mediaItem) => _titles(
                            context,
                            mediaItem,
                            remote: remote,
                            marqueeCycles: marqueeCycles,
                            playing: isPlaying,
                          ),
                        ),
                      ),
                    ),
                    if (!compact && ref.watch(linkPhoneClientProvider) != null)
                      LinkDevicesButton(
                        color: mornye ? colorScheme.onSurface : null,
                      ),
                    if (expressive) ...[
                      const SizedBox(width: 8),
                      // The full player's transport, collapsed to play-pause
                      // and next.
                      ExpressivePlaybackTransport(
                        colorScheme: colorScheme,
                        playing: isPlaying,
                        loading: isLoading,
                        mini: true,
                        playTooltip: isPlaying
                            ? context.l10n.actionPause
                            : context.l10n.tooltipPlay,
                        previousTooltip: context.l10n.nowPlayingPreviousTrack,
                        nextTooltip: nextTooltip,
                        onPlayPause: () =>
                            controller.togglePlayPause(isPlaying),
                        onPrevious: controller.previous,
                        onNext: onNext,
                        nextIcon: skipBack == null
                            ? null
                            : SkipSecondsIcon(
                                seconds: skipBack,
                                forward: false,
                              ),
                      ),
                    ] else ...[
                      Row(
                        textDirection: TextDirection.ltr,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconButton(
                            color: mornye ? colorScheme.onSurface : null,
                            tooltip: isPlaying
                                ? context.l10n.actionPause
                                : context.l10n.tooltipPlay,
                            icon: isLoading
                                ? const AppLoadingIndicator(
                                    size: 20,
                                    strokeWidth: 2.5,
                                  )
                                : AppIcon(
                                    mornye
                                        ? (isPlaying
                                              ? CupertinoIcons.pause_fill
                                              : CupertinoIcons.play_fill)
                                        : (isPlaying
                                              ? Icons.pause
                                              : Icons.play_arrow),
                                  ),
                            onPressed: isLoading
                                ? null
                                : () => controller.togglePlayPause(isPlaying),
                          ),
                          if (!compact)
                            AppIconButton(
                              color: mornye ? colorScheme.onSurface : null,
                              tooltip: nextTooltip,
                              icon: skipBack != null
                                  ? SkipSecondsIcon(
                                      seconds: skipBack,
                                      forward: false,
                                    )
                                  : AppIcon(
                                      mornye
                                          ? CupertinoIcons.forward_fill
                                          : Icons.skip_next,
                                    ),
                              onPressed: onNext,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Swiping up opens the full player. Sideways swipes dismiss a paused
    // local player; otherwise they change tracks. The title lines
    // follow the finger and return to rest on release.
    // Desktop has no touch gestures: a click opens the player instead.
    final swipeable = isDesktopPlatform
        ? surface
        : PlayerTrackSwipe.follow(
            onRelease: _onHorizontalRelease,
            child: GestureDetector(
              // Measure from touch-down so the slop counts toward the swipe.
              dragStartBehavior: DragStartBehavior.down,
              onVerticalDragStart: (_) {
                _dragSettleGen++;
                // A preview still settling goes on from where it is drawn.
                final settling = _dragOverlay == null ? null : _dragController;
                settling?.stop();
                _dragUp = settling == null
                    ? 0
                    : settling.value.clamp(0.0, 1.0) * _dragRange;
                _openHaptic.update(false);
              },
              onVerticalDragUpdate: _onVerticalDragUpdate,
              onVerticalDragEnd: _onVerticalDragEnd,
              onVerticalDragCancel: () {
                _dragUp = 0;
                _settleDragPreviewClosed();
              },
              child: PlayerTrackSwipeRegion(
                child: Listener(
                  // Flutter ends an accepted drag even after a pointer cancel.
                  onPointerDown: (_) => _dragCancelled = false,
                  onPointerCancel: (_) => _dragCancelled = true,
                  child: surface,
                ),
              ),
            ),
          );
    return mornye
        ? Padding(
            padding: EdgeInsets.only(bottom: widget.bottomPadding),
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                // A player dragged shut lands on the bar, which gives a little.
                ValueListenableBuilder<double>(
                  valueListenable: NowPlayingRoute.landingDip,
                  builder: (context, dip, child) {
                    _drawnDip = dip;
                    final bar = Transform.translate(
                      offset: Offset(0, dip),
                      child: child,
                    );
                    if (widget.onGlassLiftChanged == null) return bar;
                    // The landing player can dip into the tabs below it.
                    return GlassBackdropGroup(
                      joinEnclosing: dip == 0,
                      child: bar,
                    );
                  },
                  // A held bar is up as its menu's card until that lands.
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _lifted,
                    builder: (context, lifted, child) {
                      if (widget.onGlassLiftChanged == null) {
                        return Opacity(opacity: lifted ? 0 : 1, child: child);
                      }
                      // Opacity opens its own render pass at intermediate
                      // values, so the glass renderer never groups it. This
                      // player only switches between shown and hidden.
                      return Visibility(
                        visible: !lifted,
                        maintainState: true,
                        maintainAnimation: true,
                        maintainSize: true,
                        maintainInteractivity: true,
                        child: child!,
                      );
                    },
                    child: MornyeGlassPress(
                      key: _barKey,
                      radius: 32,
                      child: MornyeGlass.navigation(
                        tintOpacity: MornyeTheme.chromeOpacity(context),
                        blurEnabled: ref.watch(mornyeBlurEnabledProvider),
                        child: swipeable,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        // A shell scope that moves only the surface fades this fill while
        // the rest of the scheme swaps at once.
        : ValueListenableBuilder<bool>(
            valueListenable: _draggingUp,
            // Opacity stays mounted so that hiding the bar under the drag
            // preview does not remount the swipe region mid-drag.
            builder: (context, dragging, child) =>
                Opacity(opacity: dragging ? 0 : 1, child: child),
            child: widget.paintMaterialSurface
                ? PlayerArtworkSurface(
                    surface: colorScheme.surface,
                    overlay: settingsGroupOverlay(context),
                    opacity: 0.72,
                    child: swipeable,
                  )
                : swipeable,
          );
  }
}

/// The song whose animated cover the player looks up for [mediaItem].
PlayerArtworkSong _motionSong(MediaItem mediaItem) => (
  album: mediaItem.album ?? '',
  artist: mediaItem.artist ?? '',
  source: mediaItem.extras?['source']?.toString() ?? '',
);

/// The bar's cover. Mornye plays a song's animated cover in it as the player
/// does, on the decoder the player then borrows: a closing player lands the
/// picture the bar goes on showing. A leaf of its own, so looking the clip
/// up does not rebuild the bar.
class _MiniPlayerCover extends ConsumerStatefulWidget {
  const _MiniPlayerCover({required this.mediaItem, required this.colorScheme});

  final MediaItem mediaItem;
  final ColorScheme colorScheme;

  @override
  ConsumerState<_MiniPlayerCover> createState() => _MiniPlayerCoverState();
}

class _MiniPlayerCoverState extends ConsumerState<_MiniPlayerCover> {
  final _shown = ShownArtworkVideo();

  @override
  Widget build(BuildContext context) {
    final mediaItem = widget.mediaItem;
    final cover = PlayerArtwork(
      artUri: mediaItem.artUri?.toString(),
      colorScheme: widget.colorScheme,
      cacheWidth: PlayerArtwork.miniCacheWidth,
      iconSize: 22,
      crossfade: playerTrackChangeMotion(context),
    );
    // Motion covers belong to songs' albums.
    if (mediaItem.extras?['trackArtwork'] == true ||
        !context.isMornye ||
        !mediaKindOf(mediaItem).isSong ||
        !ref.watch(settingsProvider.select((s) => s.motionArtworkEnabled)) ||
        MediaQuery.disableAnimationsOf(context)) {
      _shown.clear();
      return cover;
    }
    // Looked up on every device: the player opens around such a cover.
    final motion = ref.watch(songMotionArtworkProvider(_motionSong(mediaItem)));
    if (!ref.watch(miniPlayerMotionCoverProvider)) {
      _shown.clear();
      return cover;
    }
    // The outgoing clip stays until the next song's answer.
    _shown.watch(
      ref,
      motion.value?.source,
      resolving: motion.isLoading && !motion.hasValue,
    );
    final source = _shown.source;
    final controller = _shown.controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        cover,
        if (source != null && controller != null)
          MotionHeaderBanner(
            key: const ValueKey('mini-player-motion-cover'),
            videoUrl: source,
            fallback: const SizedBox.shrink(),
            controller: controller,
            fadeDuration: Duration.zero,
            // Hidden or covered while a player moves over the bar.
            keepsUnderlayLive: false,
          ),
      ],
    );
  }
}

class _MiniPlayerProgress extends StatelessWidget {
  final Duration duration;
  final Color backgroundColor;
  final bool playing;

  const _MiniPlayerProgress({
    required this.duration,
    required this.backgroundColor,
    required this.playing,
  });

  static double _progressFor(Duration position, Duration duration) {
    final durationMs = duration.inMilliseconds;
    return durationMs > 0
        ? (position.inMilliseconds / durationMs).clamp(0.0, 1.0)
        : 0.0;
  }

  // Playback progress fills left to right in right-to-left layouts too.
  @override
  Widget build(BuildContext context) {
    final visible = TickerMode.valuesOf(context).enabled;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: _buildProgress(context, visible),
    );
  }

  Widget _buildProgress(BuildContext context, bool visible) {
    if (!materialExpressiveEnabled(context)) {
      return Consumer(
        builder: (context, ref, _) {
          final position = visible
              ? ref.watch(playbackPositionProvider)
              : ref.read(playbackPositionProvider);
          return LinearProgressIndicator(
            value: _progressFor(position, duration),
            minHeight: 2,
            backgroundColor: backgroundColor,
          );
        },
      );
    }
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOut),
    );
    // The wave settles flat while paused and stops moving once flat.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: MaterialExpressiveScope(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: playing ? 1 : 0),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, amplitude, _) => Consumer(
            builder: (context, ref, _) {
              final position = visible
                  ? ref.watch(playbackPositionProvider)
                  : ref.read(playbackPositionProvider);
              return _MiniPlayerWave(
                progress: _progressFor(position, duration),
                trackColor: backgroundColor,
                amplitude: amplitude,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// `M3EProgressIndicator.linearWavy` at the small size, with the wave moved
/// by a [DecorativePhase] instead of a ticker on every display refresh.
class _MiniPlayerWave extends StatefulWidget {
  const _MiniPlayerWave({
    required this.progress,
    required this.trackColor,
    required this.amplitude,
  });

  final double progress;
  final Color trackColor;
  final double amplitude;

  @override
  State<_MiniPlayerWave> createState() => _MiniPlayerWaveState();
}

/// Paints [painterAt] for each value of [phase] as a repaint only, so the
/// wave's ticks rebuild no widget.
class MiniPlayerPhasePainter extends CustomPainter {
  MiniPlayerPhasePainter(this.phase, this.painterAt) : super(repaint: phase);

  final DecorativePhase phase;
  final CustomPainter Function(double phase) painterAt;

  @override
  void paint(Canvas canvas, Size size) =>
      painterAt(phase.value).paint(canvas, size);

  @override
  bool shouldRepaint(MiniPlayerPhasePainter oldDelegate) => true;
}

class _MiniPlayerWaveState extends State<_MiniPlayerWave>
    with WidgetsBindingObserver {
  // The package's wave travels one wavelength per second.
  final _phase = DecorativePhase(const Duration(seconds: 1));
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _sync();
  }

  @override
  void didUpdateWidget(_MiniPlayerWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final active =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    if (_visible && active && widget.amplitude > 0) {
      _phase.start();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final linear = theme.progressIndicatorTheme.linear;
    final layout = linear.resolveFlat(M3EProgressIndicatorSize.s);
    final progress = widget.progress;
    // Taper toward both ends instead of the theme's hard cutoff.
    final amplitude =
        (widget.amplitude *
                (math.min(progress, 1 - progress) / 0.05).clamp(0.0, 1.0))
            .clamp(0.0, 1.0);
    return Semantics(
      role: SemanticsRole.progressBar,
      minValue: '0',
      maxValue: '100',
      value: '${(progress * 100).round()}%',
      child: RepaintBoundary(
        child: SizedBox(
          height: math.max(
            layout.trackHeight + 2 * linear.waveAmplitude * amplitude,
            linear.wavyContainerHeight,
          ),
          width: double.infinity,
          child: CustomPaint(
            painter: MiniPlayerPhasePainter(
              _phase,
              (phase) => M3ELinearProgressPainter(
                value: progress,
                active: linear.activeColor(theme.colorScheme),
                track: widget.trackColor,
                strokeWidth: layout.trackHeight,
                trackStrokeWidth: layout.trackHeight,
                gap: layout.gap,
                stopSize: layout.dotDiameter,
                isWavy: true,
                waveAmplitude: linear.waveAmplitude,
                wavelength: linear.determinateWavelength,
                phase: phase * 2 * math.pi,
                amplitudeFactor: amplitude,
                trailingMargin: layout.trailingMargin,
                textDirection: Directionality.of(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
