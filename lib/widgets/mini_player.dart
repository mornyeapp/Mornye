import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/physics.dart' show SpringSimulation, Tolerance;
import 'package:flutter/rendering.dart' show RenderParagraph;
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
import 'package:mornye/routes/player_morph.dart'
    show PlayerMorphCopy, playerMorphTitleStyle, playerMorphsParts;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/floating_chrome_row.dart' show PlayerBesideBar;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopSoftwareRenderingFor;
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_drag_region.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_look/look_dock.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_track_swipe.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/row_player_face.dart'
    show floatingCardRadius, floatingCoverRadius;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/swipe_commit_haptic.dart';
import 'package:mornye/widgets/mini_player_handoff.dart';
import 'package:mornye/widgets/mini_player_hold_menu.dart';
import 'package:mornye/widgets/motion/mornye_glyph_replace.dart';
import 'package:mornye/widgets/motion/place_glide.dart';
import 'package:mornye/widgets/motion/queue_added_nudge.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart' show mornyeMenuAnchor;
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_tablet_player.dart';
import 'package:mornye/widgets/mornye_player_background.dart'
    show mornyePlayerGradient;

class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({
    super.key,
    this.compact = false,
    this.bottomPadding = 8,
    this.onGlassLiftChanged,
    this.floating = false,
    this.beside,
    this.showNext = true,
    this.wide = false,
  });

  /// Mornye only: a tablet's capsule with every control.
  final bool wide;

  /// The bottom bar uses this to stop sharing the lift's backdrop while the
  /// menu shows its own copy of the player.
  final ValueChanged<bool>? onGlassLiftChanged;

  final bool compact;
  final double bottomPadding;

  /// A Material phone's card floating over the page in the app scheme, with
  /// play-pause and next only; [bottomPadding] is the gap under it.
  final bool floating;

  /// The bar on the same row, for a [floating] card that comes out from
  /// behind it instead of rising over it.
  final PlayerBesideBar? beside;

  /// False for a [floating] card too narrow for a second button; a swipe
  /// still changes the song.
  final bool showNext;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  Uri? _warmedArtUri;
  (Uri, int)? _warmedTransition;

  @override
  void initState() {
    super.initState();
    RasterSnapshots.readiness.addListener(_warmAgain);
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
    RasterSnapshots.readiness.removeListener(_warmAgain);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warmCurrentArtwork(includeMini: false);
  }

  // Leaving the app or many other covers can push the decode out of the
  // cache. Asking again costs nothing while it is still there.
  void _warmAgain() {
    _warmedTransition = null;
    _warmCurrentArtwork();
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
    final floating = widget.floating && !context.isMornye;
    final body = MotionRegion(
      area: MotionArea.player,
      child: Listener(
        onPointerDown: (_) => _warmAgain(),
        child: _MiniPlayerBody(
          compact: widget.compact,
          bottomPadding: widget.bottomPadding,
          onGlassLiftChanged: widget.onGlassLiftChanged,
          floating: floating,
          beside: floating ? widget.beside : null,
          showNext: widget.showNext,
          wide: widget.wide && context.isMornye,
        ),
      ),
    );
    // The floating card keeps the calm app scheme.
    if (context.isMornye || floating) return body;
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
    required this.onGlassLiftChanged,
    required this.floating,
    required this.beside,
    required this.showNext,
    required this.wide,
  });

  final bool compact;
  final double bottomPadding;
  final ValueChanged<bool>? onGlassLiftChanged;
  final bool floating;
  final PlayerBesideBar? beside;
  final bool showNext;
  final bool wide;

  @override
  ConsumerState<_MiniPlayerBody> createState() => _MiniPlayerBodyState();
}

class _MiniPlayerBodyState extends ConsumerState<_MiniPlayerBody>
    with SingleTickerProviderStateMixin
    implements RowPlayerDock {
  final _presenceKey = GlobalKey<_FloatingPresenceState>();
  final _surfaceKey = GlobalKey();
  final _artworkKey = GlobalKey();
  final _titlesKey = GlobalKey();

  /// The Mornye bar's glass, which its hold menu's card lifts out of.
  final _barKey = GlobalKey();

  /// The floating card's press response, handed over as the card builds.
  ValueChanged<bool>? _pressCard;

  /// The shell fills the root overlay. Measure inside it while it recedes:
  /// the player must land where the bar will be when the shell is whole.
  /// Changes to the bar itself still move the destination.
  @override
  RenderObject? get geometryRoot {
    if (widget.floating &&
        NowPlayingRoute.growth.value > 0 &&
        PlayerUnderlay.holds(context)) {
      final shell = Scaffold.maybeOf(context)?.context.findRenderObject();
      if (shell != null) return shell;
    }
    return Navigator.of(
      context,
      rootNavigator: true,
    ).overlay?.context.findRenderObject();
  }

  Rect? _bounds(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    // Where the bar is drawn this frame, also before its dip is laid out.
    return MatrixUtils.transformRect(
      box.getTransformTo(geometryRoot),
      Offset.zero & box.size,
    ).translate(0, NowPlayingRoute.landingDip.value - _drawnDip);
  }

  /// The landing dip the bar was last built with.
  double _drawnDip = 0;

  /// Whether the last build put a card in the tree. The chrome asks for its
  /// height while painting the frame that takes the card out.
  bool _hasCard = false;

  /// The floating card and the gap under it.
  double? get _slotHeight {
    if (!_hasCard) return null;
    final box = _surfaceKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.size.height + widget.bottomPadding
        : null;
  }

  /// A part of the floating card where it rests, while the card is out of
  /// place: still coming in, or away in a song's row.
  Rect? _restingBounds(GlobalKey key) {
    final slot = _slotHeight;
    if (!mounted || slot == null) return null;
    if (widget.beside case final beside?) {
      return _bounds(key)?.translate(-beside.offset, 0);
    }
    final away = 1 - RowPlayer.instance.dockShown.value;
    final open = _presenceKey.currentState?.open ?? 1;
    return _bounds(key)?.translate(0, (open - 1 - away) * slot);
  }

  @override
  Rect? get restingCard => _restingBounds(_surfaceKey);

  @override
  Rect? get restingTitles => _restingBounds(_titlesKey);

  // Beside the bar the card has no height of its own to give away.
  @override
  double get room => besideBar
      ? 0
      : (_slotHeight ?? 0) * (_presenceKey.currentState?.open ?? 1);

  @override
  bool get besideBar => widget.beside != null;

  // A docked player in the card's place has the song.
  @override
  bool get hasSong =>
      _lastShown != null && !(LookDock.maybeOf(context)?.isOpen ?? false);

  /// The docked player that comes up here instead of the page.
  LookDockState? get _lookDock {
    if (!widget.floating || !mounted) return null;
    final dock = LookDock.maybeOf(context);
    return dock != null && dock.docks ? dock : null;
  }

  @override
  void openPlayer() => _openNowPlaying();

  @override
  Widget buildCopy(BuildContext context) {
    final mediaItem = _lastShown;
    if (mediaItem == null) return const SizedBox.shrink();
    return Stack(
      children: [
        _handoverHeader(Theme.of(context).colorScheme),
        if (!mediaKindOf(mediaItem).isLive)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Opacity(
              opacity: PlayerMorphCopy.maybeOf(context)?.fading ?? 1,
              child: PlayerArtworkTheme(
                artUri: mediaItem.artUri?.toString(),
                animates: false,
                child: _FloatingProgress(
                  media: mediaItem.id,
                  duration: mediaItem.duration ?? Duration.zero,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Upward travel of the current vertical drag, in logical pixels.
  double _dragUp = 0;
  final _openHaptic = SwipeCommitHaptic();

  /// Live 1:1 upward drag preview shown before committing [NowPlayingRoute],
  /// so the player surface tracks the finger immediately without triggering
  /// Navigator's active-pointer cancellation mid-drag.
  OverlayEntry? _dragOverlay;
  AnimationController? _dragController;

  /// On a phone, the player the preview shows before it is pushed.
  NowPlayingRoute? _dragRoute;

  /// Whether [_dragRoute] was only built ahead, for a finger resting on the
  /// card: out of sight, and gone again unless that finger opens the player.
  bool _ahead = false;
  Offset _touchedAt = Offset.zero;

  /// The Mornye preview's own page, where no cover rises out of the bar.
  Widget? _dragPage;
  final _draggingUp = ValueNotifier<bool>(false);
  late final _coverAway = Listenable.merge([
    NowPlayingRoute.coverLanding,
    _draggingUp,
    MiniPlayerHandoff.coverAway,
  ]);

  /// Where a cover carried down from a Home card lands.
  late final MiniPlayerCoverSlot _handoffSlot = (
    bounds: () => mounted && _leaving == null ? _bounds(_artworkKey) : null,
    radius: floatingCoverRadius,
  );

  /// Whether the bar is shown as the card of its hold menu instead.
  final _lifted = ValueNotifier<bool>(false);
  double _dragRange = 1;
  bool _dragHeldMoving = false;

  /// The song a floating card goes on showing as it leaves, once playback
  /// is cleared, and the song it showed last.
  MediaItem? _leaving;
  MediaItem? _lastShown;
  bool _builtOnce = false;
  int _dragSettleGen = 0;

  static const _dragTolerance = Tolerance(distance: 0.002, velocity: 0.02);

  @override
  void initState() {
    super.initState();
    if (widget.floating) _attachFloating();
  }

  void _attachFloating() {
    MiniPlayerHandoff.attachSlot(this, _handoffSlot);
    RowPlayer.instance.attachDock(this);
  }

  void _detachFloating() {
    MiniPlayerHandoff.detachSlot(this);
    RowPlayer.instance.detachDock(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _followTickers();
    if (widget.floating) RowPlayer.instance.schedule();
  }

  @override
  void activate() {
    super.activate();
    _followTickers();
  }

  /// Back from under another page, a row may take the player again. Listened
  /// to, so that a closing player does not also build the whole bar again.
  ValueListenable<TickerModeData>? _tickers;

  void _followTickers() {
    final tickers = TickerMode.getValuesNotifier(context);
    if (identical(tickers, _tickers)) return;
    _tickers?.removeListener(_onTickers);
    _tickers = tickers..addListener(_onTickers);
  }

  void _onTickers() {
    if (mounted && widget.floating) RowPlayer.instance.schedule();
  }

  @override
  void didUpdateWidget(_MiniPlayerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.floating == oldWidget.floating) return;
    widget.floating ? _attachFloating() : _detachFloating();
  }

  @override
  void deactivate() {
    _hasCard = false;
    super.deactivate();
  }

  @override
  void dispose() {
    _tickers?.removeListener(_onTickers);
    _detachFloating();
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
    // A pushed player takes its page over as the preview leaves.
    final route = _dragRoute;
    final unseen = _ahead;
    _dragRoute = null;
    _dragPage = null;
    _ahead = false;
    if (route?.navigator != null) {
      route!.takePageFromPreview();
    } else if (!unseen) {
      // A preview let go short leaves the page behind it at rest.
      NowPlayingRoute.growth.value = 0;
    }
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

  /// The player's place in a song's row, while one holds it.
  RowPlayerCard? get _rowCard =>
      mounted && widget.floating ? RowPlayer.instance.card : null;

  NowPlayingRoute _createNowPlayingRoute({
    double initialOpenProgress = 0,
    double initialOpenVelocity = 0,
    Widget? dragPage,
    int page = 0,
  }) {
    final mornye = context.isMornye;
    final mediaItem = ref.read(currentMediaItemProvider).value;
    final colorScheme = Theme.of(context).colorScheme;
    return NowPlayingRoute(
      child: NowPlayingScreen(initialPage: page),
      initialOpenProgress: initialOpenProgress,
      initialOpenVelocity: initialOpenVelocity,
      dragPage: dragPage,
      miniPlayerGeometry: () {
        if (!mounted || _leaving != null) return null;
        // The page slides off a docked player that took this place.
        if (_lookDock?.isOpen ?? false) return null;
        if (_rowCard case final row?) {
          return (surface: row.surface, artwork: row.artwork);
        }
        final surface = _bounds(_surfaceKey);
        final artwork = _bounds(_artworkKey);
        if (surface == null || artwork == null) return null;
        return (surface: surface, artwork: artwork);
      },
      // The phone player's title comes out of this line and lands on it.
      miniPlayerTitle: mornye
          ? null
          : () {
              if (_rowCard case final row?) return row.title;
              final bounds = mounted ? _bounds(_titlesKey) : null;
              if (bounds == null) return null;
              final textTheme = Theme.of(context).textTheme;
              final style = widget.floating
                  ? _floatingTitleStyle(textTheme)
                  : textTheme.titleSmall;
              final scaler = MediaQuery.textScalerOf(context);
              final fontSize = scaler.scale(style?.fontSize ?? 16);
              final lines = _titleBaselines(bounds);
              // Another device's name stands where the artist was.
              final gap = ref.read(activeRemotePlaybackProvider) != null
                  ? null
                  : lines?.gap;
              return (
                bounds: bounds,
                fontSize: fontSize,
                baseline: lines?.title ?? fontSize,
                artist: gap == null
                    ? null
                    : (
                        fontSize: scaler.scale(
                          textTheme.bodyMedium?.fontSize ?? 14,
                        ),
                        gap: gap,
                      ),
              );
            },
      miniPlayerHeader: mornye || isDesktopPlatform || mediaItem == null
          ? null
          : widget.floating
          ? (_) => RowPlayerHandover(child: _handoverHeader(colorScheme))
          : (_) => _handoverHeader(colorScheme),
      openingCover: mornye && mediaItem != null && !_opensFullBleed(mediaItem)
          ? (_) => _dragPicture(colorScheme)
          : null,
      // The floating card's corner and fill are where the player starts and
      // ends; its cover lands in the card's cover slot.
      miniPlayerCard: widget.floating
          ? () =>
                _rowCard?.look ??
                (
                  radius: floatingCardRadius,
                  fill: colorScheme.surfaceContainerHigh,
                  coverRadius: floatingCoverRadius,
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

  /// How far below [bounds]' top the title's first baseline is drawn, and
  /// how far under it the next line's is laid out: the player's copy of the
  /// lines does not shrink with the page behind.
  ({double title, double? gap})? _titleBaselines(Rect bounds) {
    final root = _titlesKey.currentContext?.findRenderObject();
    if (root == null) return null;
    double? title;
    double? artist;
    void visit(RenderObject node) {
      if (artist != null) return;
      if (node is! RenderParagraph) {
        node.visitChildren(visit);
        return;
      }
      if (!node.hasSize) return;
      // The paragraph caches this until layout changes. Only its transform
      // needs to follow the moving bar on every frame of a close.
      final own = node.getDryBaseline(
        node.constraints,
        TextBaseline.alphabetic,
      );
      if (own == null) return;
      final drawn = MatrixUtils.transformPoint(
        node.getTransformTo(root),
        Offset(0, own),
      ).dy;
      if (title == null) {
        title = drawn;
      } else if (drawn > title! + 1) {
        artist = drawn;
      }
    }

    visit(root);
    final first = title;
    if (first == null) return null;
    final second = artist;
    // In the same space as [bounds], including while the shell recedes.
    final drawn = MatrixUtils.transformPoint(
      root.getTransformTo(geometryRoot),
      Offset(0, first),
    ).dy;
    return (
      title: drawn - bounds.top,
      gap: second == null ? null : second - first,
    );
  }

  // Playback may have changed since the player opened. Follow the same
  // song and buttons as the bar, independently of the surface's motion.
  Widget _handoverHeader(ColorScheme colorScheme, {bool preview = false}) =>
      Consumer(
        builder: (context, ref, _) =>
            _buildHandoverHeader(context, ref, colorScheme, preview: preview),
      );

  Widget _buildHandoverHeader(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colorScheme, {
    required bool preview,
  }) {
    if (!mounted) return const SizedBox.shrink();
    final mediaItem = ref.watch(currentMediaItemProvider).value;
    if (mediaItem == null) return const SizedBox.shrink();
    final isPlaying = ref.watch(playbackPlayingProvider);
    final isLoading = ref.watch(playbackLoadingProvider);
    final device = ref.watch(activeRemotePlaybackProvider);
    final remote = device != null;
    final coverSize = context.tokens.coverMini;
    // No Hero flies over the drag preview or a phone's parts.
    final parts = widget.floating && playerMorphsParts(context);
    final includeArtwork = preview || parts;
    late final subtitle = remote
        ? context.l10n.linkPlayingOn(device.name)
        : playerSubtitle(context, ref, mediaItem);
    if (widget.floating) {
      final textTheme = Theme.of(context).textTheme;
      // A phone's copy lands on the bar itself, so it draws the same lines,
      // held still.
      final stillTitles = parts
          ? _titles(
              context,
              ref,
              mediaItem,
              remote: remote,
              marqueeCycles: null,
              playing: false,
            )
          : null;
      // Only the opacity listens to the motion. The buttons fade while the
      // cover and lines stay whole until the player's own take over.
      Widget piece(Widget child, {bool fades = false}) => Builder(
        builder: (context) {
          final copy = PlayerMorphCopy.maybeOf(context);
          if (copy == null) return child;
          final opacity = fades ? copy.fading : copy.lines;
          return Opacity(opacity: opacity, child: child);
        },
      );
      return Material(
        type: MaterialType.transparency,
        child: _floatingRow(
          cover: includeArtwork
              ? piece(
                  ClipRRect(
                    borderRadius: BorderRadius.circular(floatingCoverRadius),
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
                  ),
                )
              // Leave space for the flying Hero cover.
              : SizedBox.square(dimension: coverSize),
          titles: piece(
            stillTitles ??
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExplicitTrackTitle(
                      title: mediaItem.title,
                      explicit:
                          parseExplicitFlag(mediaItem.extras?['explicit']) ==
                          true,
                      style: _floatingTitleStyle(
                        textTheme,
                      ).copyWith(color: colorScheme.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: textTheme.bodyMedium?.copyWith(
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
          buttons: piece(
            _floatingButtons(
              context,
              colorScheme: colorScheme,
              artUri: mediaItem.artUri?.toString(),
              playing: isPlaying,
              loading: isLoading,
              skipBack: mediaKindOf(mediaItem).isSpoken
                  ? ref.read(settingsProvider).skipBackSeconds
                  : null,
            ),
            fades: true,
          ),
        ),
      );
    }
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
            if (materialExpressiveEnabled(context)) ...[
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

  /// The floating card's row: cover, two lines, then play-pause and next.
  Widget _floatingRow({
    required Widget cover,
    required Widget titles,
    required Widget buttons,
  }) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: _floatingHeight),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 8),
      child: Row(
        children: [
          cover,
          const SizedBox(width: 12),
          Expanded(child: titles),
          const SizedBox(width: 4),
          buttons,
        ],
      ),
    ),
  );

  /// Play-pause and next (skip back for talk): the player's boxed pair in
  /// the colours of the cover at [artUri], or plain glyphs under reduced
  /// motion. Null callbacks draw a still copy, as the player's handover does.
  Widget _floatingButtons(
    BuildContext context, {
    required ColorScheme colorScheme,
    required String? artUri,
    required bool playing,
    required bool loading,
    required int? skipBack,
    String? playTooltip,
    String? nextTooltip,
    VoidCallback? onPlayPause,
    VoidCallback? onNext,
  }) {
    final color = colorScheme.onSurface;
    final live = onPlayPause != null;
    if (materialExpressiveEnabled(context)) {
      // Inset as far from the card's end as the cover is from its start.
      // The pair alone follows the cover; the card keeps the app scheme.
      return Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, end: 6),
        child: PlayerArtworkTheme(
          artUri: artUri,
          animates: live,
          child: Builder(
            builder: (context) => ExpressivePlaybackTransport(
              colorScheme: Theme.of(context).colorScheme,
              playing: playing,
              loading: loading,
              mini: true,
              showNext: widget.showNext,
              playTooltip: playTooltip ?? '',
              previousTooltip: '',
              nextTooltip: nextTooltip ?? '',
              onPlayPause: onPlayPause ?? () {},
              onPrevious: null,
              onNext: onNext ?? () {},
              nextIcon: skipBack == null
                  ? null
                  : SkipSecondsIcon(seconds: skipBack, forward: false),
            ),
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      children: [
        AppIconButton(
          key: live ? const ValueKey('mini-player-play-pause') : null,
          color: color,
          iconSize: 30,
          tooltip: playTooltip,
          onPressed: loading ? null : onPlayPause ?? () {},
          icon: loading
              ? const AppLoadingIndicator(size: 22, strokeWidth: 2.5)
              : _PlayPauseGlyph(playing: playing, animates: live),
        ),
        if (widget.showNext)
          AppIconButton(
            key: live ? const ValueKey('mini-player-next') : null,
            color: color,
            iconSize: 26,
            tooltip: nextTooltip,
            onPressed: onNext ?? () {},
            icon: skipBack != null
                ? SkipSecondsIcon(seconds: skipBack, forward: false)
                : const AppIcon(Icons.skip_next),
          ),
      ],
    );
  }

  static BoxDecoration _dragGround(String? source) => BoxDecoration(
    gradient: mornyePlayerGradient(
      source == null || source.isEmpty
          ? null
          : CoverPalette.peekSourceColor(source),
      fullBleed: false,
    ),
  );

  // A drag can outlast the song, even after it hands the cover or page
  // to the route. Keep the picture independent of the finger's updates.
  static Widget _dragPicture(ColorScheme colors, {bool page = false}) =>
      Consumer(
        builder: (context, ref, _) {
          final item = ref.watch(currentMediaItemProvider).value;
          if (item == null) return const SizedBox.shrink();
          final source = item.artUri?.toString();
          final artwork = PlayerArtwork(
            artUri: source,
            colorScheme: colors,
            cacheWidth: PlayerArtwork.transitionCacheWidth(context),
            iconSize: 48,
            crossfade: null,
          );
          if (!page) return artwork;
          final remote = ref.watch(activeRemotePlaybackProvider);
          return RepaintBoundary(
            child: DecoratedBox(
              decoration: context.isMornye
                  ? _dragGround(source)
                  : const BoxDecoration(),
              child: _DragPage(
                artwork: artwork,
                title: item.title,
                subtitle: remote != null
                    ? context.l10n.linkPlayingOn(remote.name)
                    : playerSubtitle(context, ref, item),
              ),
            ),
          );
        },
      );

  /// Builds the player while a finger rests on the card and nothing moves,
  /// so the first frames of its opening only have to show it.
  void _buildAhead() {
    if (_dragOverlay != null ||
        isDesktopPlatform ||
        NowPlayingRoute.moving.value ||
        _leaving != null ||
        _rowCard != null ||
        _lookDock != null ||
        MaterialMotionScope.reduced(context) ||
        ref.read(currentMediaItemProvider).value == null) {
      return;
    }
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    if (overlay == null) return;
    final controller = _dragController ??= AnimationController.unbounded(
      vsync: this,
    );
    controller
      ..stop()
      ..value = 0;
    final route = _createNowPlayingRoute();
    final preview = route.dragPreview(context, controller, ahead: true);
    if (preview == null) return;
    _ahead = true;
    _insertPlayer(overlay, route, preview);
  }

  void _insertPlayer(
    OverlayState overlay,
    NowPlayingRoute route,
    Widget preview,
  ) {
    _dragRoute = route;
    _dragOverlay = OverlayEntry(
      builder: (_) => ExcludeSemantics(child: preview),
    );
    overlay.insert(_dragOverlay!);
  }

  void _dropAhead() {
    if (mounted && _ahead) _removeDragPreview(resetMoving: false);
  }

  void _ensureDragPreview() {
    if (_ahead && !_dragRoute!.showPreview(context)) _dropAhead();
    if (_dragOverlay != null && !_ahead) return;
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
    final floating = widget.floating;
    // On a phone the preview is the player itself, growing under the finger.
    if (floating && !mornye) {
      if (_ahead) {
        _ahead = false;
        return;
      }
      final route = _createNowPlayingRoute();
      final preview = route.dragPreview(context, controller);
      if (preview != null) return _insertPlayer(overlay, route, preview);
    }
    final colorScheme = Theme.of(context).colorScheme;
    final grows = miniBounds != null && !miniBounds.isEmpty;
    // The drag and the release spring only move the preview. Keep its
    // image and labels mounted, following their own theme and size changes.
    late final ground = Consumer(
      builder: (_, ref, _) => DecoratedBox(
        decoration: _dragGround(
          ref.watch(
            currentMediaItemProvider.select(
              (item) => item.value?.artUri?.toString(),
            ),
          ),
        ),
      ),
    );
    final Widget content;
    if (!mornye && grows) {
      content = _handoverHeader(colorScheme, preview: true);
    } else if (grows && restingCover != null) {
      content = _dragPicture(colorScheme);
    } else {
      content = _dragPicture(colorScheme, page: true);
      if (mornye) _dragPage = content;
    }
    final entry = OverlayEntry(
      builder: (overlayContext) => _DragPreview(
        followsCover: floating && grows,
        // A stand-in for the bar and the player: neither is read out twice.
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: controller,
            child: content,
            builder: (context, child) {
              final progress = controller.value.clamp(0.0, 1.0);
              final size = MediaQuery.sizeOf(context);
              if (!mornye && grows) {
                final bounds = Rect.lerp(
                  miniBounds,
                  Offset.zero & size,
                  progress,
                )!;
                final headerOpacity = NowPlayingRoute.handoverBarOpacity(
                  progress,
                );
                // The floating card rounds off and fills into the page.
                Widget rounded(Widget child) => floating
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(
                          floatingCardRadius * (1 - progress),
                        ),
                        child: ColoredBox(
                          color: Color.lerp(
                            Theme.of(context).colorScheme.surface,
                            colorScheme.surfaceContainerHigh,
                            NowPlayingRoute.cardFill(progress),
                          )!,
                          child: child,
                        ),
                      )
                    : child;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.32 * progress),
                    ),
                    Positioned.fromRect(
                      rect: bounds,
                      child: rounded(
                        ColoredBox(
                          key: const ValueKey('mini-player-drag-preview'),
                          color: floating
                              ? Colors.transparent
                              : colorScheme.surface,
                          child: headerOpacity > 0
                              ? Align(
                                  alignment: Alignment.topCenter,
                                  child: SizedBox(
                                    height: miniBounds.height,
                                    child: Opacity(
                                      opacity: headerOpacity,
                                      child: child,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ],
                );
              }
              // Mornye grows out of its capsule as the player then does.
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
                          child: ground,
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
                          child: child,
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
                        child: child!,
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
        : AppMotion.returnSpring;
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
    if (_lookDock case final dock?) {
      return dock.pull(-(details.primaryDelta ?? 0));
    }
    if (isDesktopPlatform || MaterialMotionScope.reduced(context)) return;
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
    if (_lookDock case final dock?) return dock.open();
    // A tap can catch a returning preview. Keep the Material surface in
    // place, including the full player already mounted on a phone.
    if (_dragOverlay != null &&
        (context.isMornye || MaterialMotionScope.reduced(context))) {
      _removeDragPreview(resetMoving: false);
    }
    _pushPlayer(0);
  }

  /// Opens the full player on its lyrics (1) or Up Next (2).
  void _openPlayerPage(int page) {
    if (_dragRoute?.navigator != null) return;
    _removeDragPreview(resetMoving: false);
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(_createNowPlayingRoute(page: page));
  }

  /// Takes the preview away one frame after the push. The pushed route is
  /// measured offstage for its first frame, where the page would show bare.
  void _handOffDragPreview() {
    if (_dragOverlay == null) return;
    final gen = ++_dragSettleGen;
    _dragController?.stop();
    // The player's preview follows its route, which takes it away.
    if (_dragRoute != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (gen != _dragSettleGen || !mounted) return;
      _removeDragPreview(resetMoving: false);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final travel = _dragUp;
    _dragUp = 0;
    final velocity = -(details.primaryVelocity ?? 0);
    if (_lookDock case final dock?) return dock.release(velocity);
    if (velocity > NowPlayingRoute.flickSpeed ||
        (velocity >= 0 && travel > 48)) {
      _pushPlayer(velocity);
      return;
    }
    _settleDragPreviewClosed(velocity: velocity / _dragRange);
  }

  void _pushPlayer(double velocity) {
    if (_dragRoute?.navigator != null) return;
    if (_ahead && !_dragRoute!.morphsParts(context)) _dropAhead();
    _ahead = false;
    final preview = _dragOverlay != null;
    final progress = preview
        ? (_dragController?.value ?? 0).clamp(
            0.0,
            NowPlayingRoute.maxHandoffProgress,
          )
        : 0.0;
    final handoffVelocity = preview ? velocity / _dragRange : 0.0;
    final route = _dragRoute
      ?..continueFromDrag(
        progress: progress,
        velocity: handoffVelocity,
        onDone: () {
          if (mounted) _removeDragPreview(resetMoving: false);
        },
      );
    Navigator.of(context, rootNavigator: true).push(
      route ??
          _createNowPlayingRoute(
            initialOpenProgress: progress,
            initialOpenVelocity: handoffVelocity,
            dragPage: _dragPage,
          ),
    );
    _handOffDragPreview();
  }

  /// Skips or dismisses for a sideways swipe; true when another song comes.
  bool _onHorizontalRelease(DragEndDetails details, double travel) {
    final velocity = details.primaryVelocity ?? 0;
    if (travel.abs() < PlayerTrackSwipe.followCommitDistance &&
        velocity.abs() < 550) {
      return false;
    }
    final direction = velocity.abs() >= 550 ? velocity : travel;
    final controller = ref.read(musicPlayerControllerProvider);
    if (!ref.read(playbackPlayingProvider) &&
        ref.read(activeRemotePlaybackProvider) == null) {
      if (!ref.read(playbackLoadingProvider)) unawaited(controller.dismiss());
      return false;
    }
    if (direction < 0) {
      controller.next();
      return true;
    }
    // Past its first seconds, Previous starts this song over.
    final changes =
        ref.read(playbackPositionProvider) <= const Duration(seconds: 3);
    controller.previous();
    return changes;
  }

  Widget _titles(
    BuildContext context,
    WidgetRef ref,
    MediaItem mediaItem, {
    required bool remote,
    required int? marqueeCycles,
    required bool playing,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final mornye = context.isMornye;
    final floating = widget.floating;
    // Both lines of a tablet's capsule have one size.
    final subtitleStyle = floating
        ? textTheme.bodyMedium
        : widget.wide
        ? textTheme.bodySmall?.copyWith(fontSize: 15)
        : textTheme.bodySmall;
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        OverflowMarquee(
          resetKey: (mediaItem.id, mediaItem.title),
          maxCycles: marqueeCycles,
          playing: playing,
          revealOverflowOnly: mornye,
          softEnds: widget.wide,
          child: Builder(
            builder: (context) {
              final style = floating
                  ? _floatingTitleStyle(textTheme)
                  : textTheme.titleSmall?.copyWith(
                      fontSize: widget.wide ? 15 : null,
                      fontWeight: FontWeight.w600,
                    );
              // Over a growing player its letters turn into the page's.
              final copy = floating ? PlayerMorphCopy.maybeOf(context) : null;
              return ExplicitTrackTitle(
                title: mediaItem.title,
                explicit:
                    parseExplicitFlag(mediaItem.extras?['explicit']) == true,
                style: copy == null
                    ? style
                    : playerMorphTitleStyle(textTheme, style!, copy.fading),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
            },
          ),
        ),
        // Where the music plays while the paired desktop plays in this
        // phone's place; Material fades between it and the artist.
        _subtitle(
          context,
          remote: remote,
          child: remote
              ? LinkPlayingOnText(
                  key: const ValueKey('mini-player-playing-on'),
                  held: ref.watch(activeRemotePlaybackProvider),
                  color: colorScheme.primary,
                  style: subtitleStyle,
                  glyphSize: 14,
                )
              : OverflowMarquee(
                  resetKey: (mediaItem.id, mediaItem.artist),
                  maxCycles: marqueeCycles,
                  playing: playing,
                  revealOverflowOnly: mornye,
                  softEnds: widget.wide,
                  // A station's line is what is on air.
                  child: Text(
                    playerSubtitle(context, ref, mediaItem),
                    style: subtitleStyle?.copyWith(
                      color: mornye
                          ? Color.lerp(
                              colorScheme.onSurfaceVariant,
                              colorScheme.onSurface,
                              colorScheme.brightness == Brightness.dark
                                  ? 0.7
                                  : 0.6,
                            )
                          : colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
        ),
      ],
    );
    // A scrolling title only repaints the two text lines.
    return mornye ? RepaintBoundary(child: titles) : titles;
  }

  Widget _subtitle(
    BuildContext context, {
    required bool remote,
    required Widget child,
  }) {
    if (!materialRefreshedLayout(context)) return child;
    // The whole width, so a longer line leaving is not cut at a shorter one.
    return SizedBox(
      width: double.infinity,
      child: StepSwap(
        value: remote,
        step: 0,
        alignment: AlignmentDirectional.centerStart,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(currentMediaItemProvider).value;
    // A floating card rises in with the first song and sinks away with the
    // last one.
    final arriving = _builtOnce && _lastShown == null;
    if (live != null) {
      _leaving = null;
    } else if (_lastShown != null &&
        widget.floating &&
        !MaterialMotionScope.reduced(context)) {
      _leaving = _lastShown;
    }
    _builtOnce = true;
    if (widget.floating) {
      if (arriving && live != null) {
        RowPlayer.instance.dockArrives();
      } else if ((live == null) != (_lastShown == null)) {
        RowPlayer.instance.schedule();
      }
    }
    _lastShown = live;
    final mediaItem = live ?? _leaving;
    _hasCard = mediaItem != null;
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
    // stops the title after a few passes on every glass level. So does
    // Material where the display would never come to rest otherwise.
    final marqueeCycles =
        mornye ||
            !MaterialMotionScope.of(context).atLeast(MaterialMotionTier.high)
        ? 2
        : null;
    final floating = widget.floating;
    final cover = Hero(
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
        borderRadius: BorderRadius.circular(
          mornye
              ? 6
              : floating
              ? floatingCoverRadius
              : 12,
        ),
        child: SizedBox.square(
          dimension: widget.wide
              ? MornyeTabletPlayer.coverSide
              : context.tokens.coverMini,
          // A closing Mornye player lands its own cover here, a drag
          // up lifts one off and a Home card hands one down; two would show.
          child: ListenableBuilder(
            listenable: _coverAway,
            builder: (context, cover) => Opacity(
              opacity:
                  NowPlayingRoute.coverLanding.value ||
                      _draggingUp.value ||
                      floating && MiniPlayerHandoff.coverAway.value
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
    );
    // Songs put in the queue by hand lift the whole cover, clip and all;
    // at rest the scale is 1, so the Hero's rect is as without it.
    final nudged = QueueAddedNudge(
      // While a song's row holds the player, the row's cover flies.
      child: ValueListenableBuilder(
        valueListenable: RowPlayer.instance.holder,
        builder: (context, holder, child) =>
            HeroMode(enabled: holder == null, child: child!),
        child: cover,
      ),
    );
    // The lines follow a sideways swipe; the cover stays.
    final titles = QueuedTrackCrossfade(
      key: _titlesKey,
      trackKey: mediaItem.id,
      clip: true,
      child: PlayerTrackSwipeTitles(
        current: mediaItem,
        builder: (mediaItem) => _titles(
          context,
          ref,
          mediaItem,
          remote: remote,
          marqueeCycles: marqueeCycles,
          playing: isPlaying,
        ),
      ),
    );
    final surface = KeyedSubtree(
      key: _surfaceKey,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _openNowPlaying,
          // The Mornye bar gives as glass does; its page grows out of it.
          splashFactory: mornye ? NoSplash.splashFactory : null,
          onHighlightChanged: floating
              ? (pressed) => _pressCard?.call(pressed)
              : null,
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
          child: floating
              ? Stack(
                  children: [
                    _floatingRow(
                      cover: nudged,
                      // The marquee scrolls itself. Its viewport is not a
                      // button and the whole title belongs to the card.
                      titles: IgnorePointer(child: titles),
                      buttons: _floatingButtons(
                        context,
                        colorScheme: colorScheme,
                        artUri: mediaItem.artUri?.toString(),
                        playing: isPlaying,
                        loading: isLoading,
                        skipBack: skipBack,
                        playTooltip: isPlaying
                            ? context.l10n.actionPause
                            : context.l10n.tooltipPlay,
                        nextTooltip: nextTooltip,
                        onPlayPause: () =>
                            controller.togglePlayPause(isPlaying),
                        onNext: onNext,
                      ),
                    ),
                    // A station has no progress to show.
                    if (!kind.isLive)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        // The line follows the cover as the buttons do.
                        child: PlayerArtworkTheme(
                          artUri: mediaItem.artUri?.toString(),
                          child: _FloatingProgress(
                            media: mediaItem.id,
                            duration: mediaItem.duration ?? Duration.zero,
                          ),
                        ),
                      ),
                  ],
                )
              : widget.wide
              ? MornyeTabletPlayer(
                  cover: nudged,
                  titles: titles,
                  onMore: (button) => showMiniPlayerHoldMenu(
                    context,
                    ref,
                    mediaItem: mediaItem,
                    bounds: mornyeMenuAnchor(button),
                    onOpenPlayer: _openNowPlaying,
                    preview: false,
                  ),
                  onOpenPage: _openPlayerPage,
                )
              : Column(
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
                              backgroundColor:
                                  colorScheme.surfaceContainerHighest,
                              playing: false,
                            ),
                          ),
                        ),
                      )
                    else if (!mornye)
                      _MiniPlayerProgress(
                        duration: mediaItem.duration ?? Duration.zero,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        playing: isPlaying && !isLoading,
                      ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 8 : 12,
                        vertical: mornye ? 0 : 8,
                      ),
                      child: Row(
                        children: [
                          nudged,
                          SizedBox(width: compact ? 8 : 12),
                          Expanded(child: titles),
                          if (!compact &&
                              ref.watch(linkPhoneClientProvider) != null)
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
                              previousTooltip:
                                  context.l10n.nowPlayingPreviousTrack,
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
                                  icon: mornye
                                      ? MornyeTransportGlyph(
                                          loading: isLoading,
                                          spinner: const AppLoadingIndicator(
                                            size: 20,
                                            strokeWidth: 2.5,
                                          ),
                                          glyph: AppIcon(
                                            isPlaying
                                                ? CupertinoIcons.pause_fill
                                                : CupertinoIcons.play_fill,
                                            key: ValueKey(isPlaying),
                                            color: colorScheme.onSurface,
                                          ),
                                        )
                                      : isLoading
                                      ? const AppLoadingIndicator(
                                          size: 20,
                                          strokeWidth: 2.5,
                                        )
                                      : AppIcon(
                                          isPlaying
                                              ? Icons.pause
                                              : Icons.play_arrow,
                                        ),
                                  onPressed: isLoading
                                      ? null
                                      : () => controller.togglePlayPause(
                                          isPlaying,
                                        ),
                                ),
                                if (!compact)
                                  AppIconButton(
                                    color: mornye
                                        ? colorScheme.onSurface
                                        : null,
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
            trackId: live?.id,
            onRelease: (details, travel) =>
                live != null &&
                ref.read(currentMediaItemProvider).value?.id == live.id &&
                _onHorizontalRelease(details, travel),
            child: PlayerDragRegion(
              axis: Axis.vertical,
              onStart: (_) {
                _dragSettleGen++;
                // A preview still settling goes on from where it is drawn.
                final settling = _dragOverlay == null ? null : _dragController;
                settling?.stop();
                _dragUp = settling == null
                    ? 0
                    : settling.value.clamp(0.0, 1.0) * _dragRange;
                _openHaptic.update(false);
              },
              onUpdate: _onVerticalDragUpdate,
              onEnd: _onVerticalDragEnd,
              onCancel: () {
                // A tap ends this drag too, and takes the page built ahead.
                if (!mounted || _ahead) return;
                _dragUp = 0;
                if (_lookDock case final dock?) return dock.release(-1);
                _settleDragPreviewClosed();
              },
              child: PlayerTrackSwipeRegion(
                // The two drag recognizers can delay InkWell's highlight.
                // Let the card give on contact, leaving Play and Next alone.
                child: floating
                    ? Listener(
                        onPointerDown: (event) => _touchedAt = event.position,
                        onPointerMove: (event) {
                          // A sideways swipe changes the song instead.
                          final by = event.position - _touchedAt;
                          if (by.dx.abs() > kTouchSlop &&
                              by.dx.abs() > by.dy.abs()) {
                            _dropAhead();
                          }
                        },
                        // Once the tap this may be has opened the player.
                        onPointerUp: (_) => scheduleMicrotask(_dropAhead),
                        onPointerCancel: (_) => scheduleMicrotask(_dropAhead),
                        child: PressTracker(
                          yieldToInnerControls: true,
                          onHighlightChanged: (down) {
                            _pressCard?.call(down);
                            if (down) _buildAhead();
                          },
                          child: surface,
                        ),
                      )
                    : surface,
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
                      radius: widget.wide ? MornyeTabletPlayer.height / 2 : 32,
                      child: MornyeGlass.navigation(
                        radius: widget.wide
                            ? MornyeTabletPlayer.height / 2
                            : 32,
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
            child: floating
                ? _FloatingPresence(
                    key: _presenceKey,
                    shown: live != null,
                    arriving: arriving,
                    behindBar: widget.bottomPadding > 0,
                    beside: widget.beside,
                    onGone: () {
                      if (mounted) setState(() => _leaving = null);
                    },
                    child: RowPlayerDockSlot(
                      besideBar: besideBar,
                      child: Padding(
                        padding: besideBar
                            ? EdgeInsets.zero
                            : EdgeInsets.fromLTRB(
                                FloatingChrome.sideMargin,
                                0,
                                FloatingChrome.sideMargin,
                                widget.bottomPadding,
                              ),
                        // The card gives under a held press. A tap opens the
                        // player over it at once, so it does not bounce.
                        child: ExpressivePressable.builder(
                          tapBounce: false,
                          builder: (context, onHighlightChanged) {
                            _pressCard = onHighlightChanged;
                            // Holiday snow settles on the card's top edge.
                            return ValueListenableBuilder(
                              valueListenable: RowPlayer.instance.holder,
                              child: FloatingChromeSurface(
                                borderRadius: BorderRadius.circular(
                                  floatingCardRadius,
                                ),
                                blur: ref.watch(backdropBlurEnabledProvider),
                                child: swipeable,
                              ),
                              builder: (context, row, card) => SnowLedge(
                                radius: floatingCardRadius,
                                open: live != null && row == null,
                                child: card!,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  )
                : PlayerArtworkSurface(
                    surface: colorScheme.surface,
                    overlay: settingsGroupOverlay(context),
                    opacity: 0.72,
                    child: swipeable,
                  ),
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

const double _floatingHeight = 64;

TextStyle _floatingTitleStyle(TextTheme textTheme) =>
    textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.w600);

/// The floating card as it comes and goes: the chrome opens room for it
/// as it rises from behind the bar's edge, or the window's beside a rail,
/// and closes it as it sinks back, on the player's grow and shrink springs.
class _FloatingPresence extends StatefulWidget {
  const _FloatingPresence({
    super.key,
    required this.shown,
    required this.arriving,
    required this.behindBar,
    required this.beside,
    required this.onGone,
    required this.child,
  });

  /// False while the card leaves.
  final bool shown;

  /// Whether the card is first built on its way in.
  final bool arriving;

  /// Whether a bar under the card hides where its room is cut; without one
  /// nothing but the window cuts the card.
  final bool behindBar;

  /// The bar on the same row: the card grows out of its end instead.
  final PlayerBesideBar? beside;

  /// Called once a leaving card is out of sight.
  final VoidCallback onGone;

  final Widget child;

  @override
  State<_FloatingPresence> createState() => _FloatingPresenceState();
}

class _FloatingPresenceState extends State<_FloatingPresence>
    with SingleTickerProviderStateMixin {
  /// The share of its room in which the card fades: it is solid once it
  /// has risen this far, and fades over the last of it as it sinks.
  static const _fadeBy = 0.3;

  /// How much of the card's room, the card and the gap under it, is open.
  /// The card rides the room's top.
  late final _room = AnimationController(vsync: this, value: 1)
    ..addListener(_tellBar);
  bool _started = false;

  /// The share of the card's room that is open.
  double get open => _room.value.clamp(0.0, 1.0);

  void _tellBar() => widget.beside?.open.value = open;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      if (_room.isAnimating && MaterialMotionScope.reduced(context)) _move();
      return;
    }
    _started = true;
    if (widget.arriving) {
      _room.value = 0;
      _move();
    }
    _tellBar();
  }

  @override
  void didUpdateWidget(_FloatingPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown != oldWidget.shown) _move();
  }

  @override
  void dispose() {
    widget.beside?.open.value = 0;
    _room.dispose();
    super.dispose();
  }

  /// Opens as the player grows, shuts as it shrinks, from where it stands
  /// and at its speed when it turns back.
  void _move() {
    final shown = widget.shown;
    if (MaterialMotionScope.reduced(context)) {
      _room.value = shown ? 1 : 0;
      if (!shown) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !widget.shown) widget.onGone();
        });
      }
      return;
    }
    final spring = SpringSimulation(
      shown ? AppMotion.growSpring : AppMotion.shrinkSpring,
      _room.value,
      shown ? 1 : 0,
      _room.velocity,
      // Done as the player's surface is: within a fraction of a pixel.
      tolerance: const Tolerance(distance: 0.002, velocity: 0.02),
      snapToEnd: true,
    );
    _room.animateWith(spring).then((_) {
      if (mounted && !widget.shown) widget.onGone();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.beside == null
        ? _room
        : Listenable.merge([_room, RowPlayer.instance.dockShown]),
    child: IgnorePointer(
      ignoring: !widget.shown,
      child: ExcludeSemantics(excluding: !widget.shown, child: widget.child),
    ),
    builder: (context, child) {
      final room = _room.value.clamp(0.0, 1.0);
      if (widget.beside != null) {
        final out = room * RowPlayer.instance.dockShown.value;
        return ClipRRect(
          clipBehavior: out < 1 ? Clip.antiAlias : Clip.none,
          clipper: _BesideClip(out, Directionality.of(context)),
          child: Opacity(
            // Solid by the time it has left the bar.
            opacity: (out * 5).clamp(0.0, 1.0),
            child: child,
          ),
        );
      }
      return ClipRect(
        clipBehavior: room < 1 && widget.behindBar ? Clip.hardEdge : Clip.none,
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: room,
          child: Opacity(
            opacity: (room / _fadeBy).clamp(0.0, 1.0),
            child: child,
          ),
        ),
      );
    },
  );
}

/// The part of a card beside the bar that is out: its cover first, then the
/// rest of it, towards the window's edge.
class _BesideClip extends CustomClipper<RRect> {
  _BesideClip(this.out, this.direction);

  final double out;
  final TextDirection direction;

  @override
  RRect getClip(Size size) {
    final least = math.min(size.width, size.height);
    final width = least + (size.width - least) * out;
    return RRect.fromRectAndRadius(
      Rect.fromLTWH(
        direction == TextDirection.rtl ? size.width - width : 0,
        0,
        width,
        size.height,
      ),
      const Radius.circular(floatingCardRadius),
    );
  }

  @override
  bool shouldReclip(_BesideClip oldClipper) =>
      out != oldClipper.out || direction != oldClipper.direction;
}

/// Full-size preview when the rising cover has no known destination.
class _DragPage extends StatelessWidget {
  const _DragPage({
    required this.artwork,
    required this.title,
    required this.subtitle,
  });

  final Widget artwork;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const inset = EdgeInsets.symmetric(horizontal: 32);
    return Material(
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
                color: Colors.white.withValues(alpha: 0.36),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 24),
            Flexible(
              child: Padding(
                padding: inset,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 320,
                    maxHeight: 320,
                  ),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: artwork,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: inset,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: inset,
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Follow a new song while the card is held, without rebuilding the
/// artwork theme for every movement of the finger.
class _DragPreview extends ConsumerWidget {
  const _DragPreview({required this.followsCover, required this.child});

  final bool followsCover;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IgnorePointer(
    child: followsCover
        ? PlayerArtworkTheme(
            artUri: ref.watch(
              currentMediaItemProvider.select(
                (item) => item.value?.artUri?.toString(),
              ),
            ),
            animates: false,
            child: child,
          )
        : child,
  );
}

/// Play or pause, the new glyph popping in from smaller as it fades in.
class _PlayPauseGlyph extends StatelessWidget {
  const _PlayPauseGlyph({required this.playing, required this.animates});

  final bool playing;
  final bool animates;

  @override
  Widget build(BuildContext context) {
    final glyph = AppIcon(
      playing ? Icons.pause : Icons.play_arrow,
      key: ValueKey(playing),
    );
    if (!animates) return glyph;
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: glyph,
    );
  }
}

/// The floating card's 2 dp progress line along its bottom edge, filling
/// left to right in right-to-left layouts too.
class _FloatingProgress extends ConsumerStatefulWidget {
  const _FloatingProgress({required this.media, required this.duration});

  final String media;
  final Duration duration;

  @override
  ConsumerState<_FloatingProgress> createState() => _FloatingProgressState();
}

class _FloatingProgressState extends ConsumerState<_FloatingProgress>
    with SingleTickerProviderStateMixin {
  final _fill = ValueNotifier(0.0);
  final _percent = ValueNotifier(0);
  late final PlaceGlide _place;

  @override
  void initState() {
    super.initState();
    _place = PlaceGlide(this)..addListener(_fillToPlace);
  }

  void _fillToPlace() => _fill.value = _place.value;

  void _show(Duration position) {
    _place.follow(
      context,
      media: widget.media,
      position: position,
      duration: widget.duration,
    );
    _fillToPlace();
    _percent.value =
        (_MiniPlayerProgress._progressFor(position, widget.duration) * 100)
            .round();
  }

  @override
  void dispose() {
    _place.dispose();
    _fill.dispose();
    _percent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _show(ref.read(playbackPositionProvider));
    if (TickerMode.valuesOf(context).enabled &&
        widget.duration > Duration.zero) {
      ref.listen(playbackPositionProvider, (_, next) => _show(next));
    }
    // Report whole percentages to accessibility. Between them the fill
    // advances by paint alone, without laying out the card or its line.
    return ValueListenableBuilder(
      valueListenable: _percent,
      builder: (context, percent, child) => Semantics(
        role: SemanticsRole.progressBar,
        minValue: '0',
        maxValue: '100',
        value: '$percent%',
        child: child,
      ),
      child: RepaintBoundary(
        child: SizedBox(
          key: const ValueKey('mini-player-progress-line'),
          height: 2,
          child: ColoredBox(
            color: scheme.onSurface.withValues(alpha: 0.08),
            child: CustomPaint(painter: _ProgressFill(_fill, scheme.primary)),
          ),
        ),
      ),
    );
  }
}

class _ProgressFill extends CustomPainter {
  _ProgressFill(this.fill, Color color)
    : _paint = Paint()..color = color,
      super(repaint: fill);

  final ValueNotifier<double> fill;
  final Paint _paint;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * fill.value, size.height),
      _paint,
    );
  }

  @override
  bool shouldRepaint(_ProgressFill oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate._paint.color != _paint.color;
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
    _visible =
        TickerMode.valuesOf(context).enabled &&
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        !desktopSoftwareRenderingFor(context);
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

  // Taper toward both ends and stop the clock once the wave is flat.
  double get _amplitude {
    final progress = widget.progress;
    return (widget.amplitude *
            (math.min(progress, 1 - progress) / 0.05).clamp(0.0, 1.0))
        .clamp(0.0, 1.0);
  }

  void _sync() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final active =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    if (_visible && active && _amplitude > 0) {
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
    final amplitude = _amplitude;
    final direction = Directionality.of(context);
    final active = linear.activeColor(theme.colorScheme);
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
                active: active,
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
                textDirection: direction,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
