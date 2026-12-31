import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/player_controls_idle_hide.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/animation_choice.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart' show playerCoverFadeStart;
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/link/features/link_save_offline.dart'
    show LinkOfflineSong;
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/screens/lyrics_share_screen.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/utils/synced_lyrics_scroll.dart';
import 'package:mornye/utils/view_display.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/audio_output_button.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show DesktopCommand, desktopTooltip;
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/playback_route_label.dart';
import 'package:mornye/widgets/playback_source_label.dart';
import 'package:mornye/widgets/playback_gain_sheet.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/lyrics_accessibility.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_options_activity.dart';
import 'package:mornye/widgets/lyrics_screen_awake.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_collection_actions.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_hold.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_dock.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/player_look/look_page.dart';
import 'package:mornye/widgets/player_look/look_panel.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_kinds/player_kind_actions.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_queue_sheet.dart';
import 'package:mornye/widgets/player_underlay.dart' show PageRecede;
import 'package:mornye/widgets/player_details_sheet.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/material_player_layout.dart';
import 'package:mornye/widgets/motion/arriving_row.dart' show rowRoomMotion;
import 'package:mornye/widgets/mornye_landscape_player.dart';
import 'package:mornye/widgets/mornye_player_layout.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/player_next_artwork_prewarmer.dart';
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:mornye/widgets/up_next/up_next_page.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction, contextMenuPositionBelow;
import 'package:mornye/widgets/sleep_timer/sleep_timer_dim.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/mornye_artwork_contrast.dart';
import 'package:mornye/widgets/mornye_player_actions_sheet.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_cover_glow.dart';
import 'package:mornye/widgets/mornye_motion_glow.dart';
import 'package:mornye/widgets/mornye_moving_backdrop.dart';
import 'package:mornye/widgets/mornye_player_artwork.dart';
import 'package:mornye/providers/player_artwork_video_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/services/app_status_bar.dart';
import 'package:mornye/services/motion_artwork_store.dart';
import 'package:mornye/services/playback_deck.dart' show playbackTempoSupport;

export 'package:mornye/routes/now_playing_route.dart';

final _log = AppLogger('NowPlaying');

/// Portrait's "Playing on" row, kept while empty.
/// Light bar icons over the player. `SystemUiOverlayStyle.light` would also
/// paint Android's navigation bar black, cutting the background off above it.
const _overCoverBars = SystemUiOverlayStyle(
  statusBarBrightness: Brightness.dark,
  statusBarIconBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

const _playingOnRowHeight = 36.0;

/// The room of a "Playing on" row that comes and goes: in Material it opens
/// and closes as a row's does, elsewhere it jumps.
class _PlayingOnRoom extends StatelessWidget {
  const _PlayingOnRoom({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = rowRoomMotion(context);
    if (!materialRefreshedLayout(context) || room.duration == Duration.zero) {
      return child;
    }
    return AnimatedSize(
      duration: room.duration,
      curve: room.curve,
      child: child,
    );
  }
}

/// Screens shorter than this keep Mornye's volume row clear by leaving the
/// empty row out; its cover and controls need the height.
const _mornyePlayingOnMinScreenHeight = 720.0;

/// What Mornye holds back above its volume row, which puts play and pause
/// where the reference phone has them.
const _mornyeControlsHeadroom = 6.0;

/// How much of an iPhone's home indicator inset stays under that row. The
/// indicator sits in the screen's bottom 13pt, and the label's text ends 8pt
/// above the row's bottom, so it still clears the indicator.
const _homeIndicatorBelowRow = 12.0;

/// One row of the Material player's More menu; [value] is what it returns.
class _MoreRow {
  const _MoreRow(
    this.value,
    this.icon,
    this.title, {
    this.subtitle,
    this.iconColor,
    this.trailing,
    this.arrow = true,
  });

  final String value;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColor;
  final Widget? trailing;

  /// Whether the larger screens' list shows a page arrow: not for a row that
  /// acts at once.
  final bool arrow;
}

/// AppBar wrapper that fades with the route transition (see contentOpacity
/// in [_NowPlayingScreenState.build]).
class _FadingAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Animation<double> opacity;
  final AppBar child;

  /// Material's immersive lyrics fade the bar's buttons away too.
  final bool hidden;

  const _FadingAppBar({
    required this.opacity,
    required this.child,
    this.hidden = false,
  });

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) => PlayerMorphPart(
    role: PlayerMorphRole.topBar,
    child: RepaintBoundary(
      child: FadeTransition(
        opacity: opacity,
        child: PlayerLyricsControlsVisibility(hidden: hidden, child: child),
      ),
    ),
  );
}

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({
    super.key,
    this.metadataControllerFactory,
    this.initialPage = 0,
    this.embedded = false,
    this.docked,
  }) : picture = null;

  /// The page as a picture of itself, for the list of players: what reads
  /// the song's tags and lyrics belongs to its host.
  const NowPlayingScreen.picture({
    super.key,
    required PlayerMetadataController metadata,
  }) : picture = metadata,
       metadataControllerFactory = null,
       initialPage = 0,
       embedded = false,
       docked = null;

  final PlayerMetadataController? picture;
  final PlayerMetadataController Function()? metadataControllerFactory;

  /// The page shown first: 0 is the player, 1 the lyrics and 2 Up Next
  /// (Mornye only).
  final int initialPage;

  /// Shown in the desktop content pane rather than as a route. Minimizing
  /// returns to the content, and lyrics and Up Next open in the desktop
  /// inspector beside the player instead of replacing it.
  final bool embedded;

  /// The docked player beside the app's pages, or along their bottom for
  /// [LookForm.phone], instead of a page of its own.
  final LookForm? docked;

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  ProviderSubscription<AsyncValue<MediaItem?>>? _mediaItemSub;
  ProviderSubscription<bool>? _lyricsPlayingSub;
  ProviderSubscription<(bool, bool)>? _lyricsAutoHideSub;
  ProviderSubscription<bool>? _lyricsLayoutSub;
  ProviderSubscription<String?>? _nextColoursSub;
  Timer? _nextColoursTimer;
  ProviderSubscription<bool>? _lyricLineSub;

  /// Whether to read the song file itself, even an SAF document playback
  /// plays directly (it publishes no resolved copy then): only while lyrics
  /// show, on the lyrics page or in the lyric line under the title. A player
  /// of one's own may show them anywhere.
  bool get _readsSongFile =>
      _currentPage == 1 ||
      ref.read(settingsProvider).playerShowLyricSnippet ||
      ref.read(shownPlayerLookProvider) != null;
  late final _trackMetadata =
      widget.picture ??
      widget.metadataControllerFactory?.call() ??
      PlayerMetadataController();
  bool get _isPicture => widget.picture != null;
  late final LyricsTranslationController _lyricsTranslation;
  late int _currentPage = widget.initialPage;
  bool _landscape = false;
  // A window too short for the full cover: the small cover on every page.
  bool _short = false;
  bool _queueSheetShowing = false;

  /// The page the phone player folds into.
  final _upNext = GlobalKey<UpNextHostState>();
  String? _measuredMotionSource;
  double? _motionAspectRatio;
  String? _failedMotionSource;

  /// The motion artwork last shown, kept while the next song's is looked up,
  /// and the shape its layout used.
  MotionArtwork? _shownMotionArtwork;
  double? _shownMotionRatio;
  bool _lyricsControlsHidden = false;

  /// How far the screen goes on under Mornye's portrait layout: its footer
  /// and the inset below, where the lyrics show while the controls hide.
  final _lyricsRoomBelow = ValueNotifier<double>(0);
  bool _lyricsControlsHiddenManually = false;
  bool _lyricsOptionsOpen = false;
  bool _audioOutputOpen = false;

  /// Shown in place of the controls or the cover, beside the lyrics.
  final _mixer = SongMixerController();

  /// Whether an animated cover may fill the screen, as the last build found.
  bool _coverMayFill = false;
  bool _statusBarHidden = false;
  late final _coverControls = PlayerControlsIdleHide(
    available: () => mounted && _coverMayFill,
    // A screen reader's user finds the controls where they were.
    autoHides: () =>
        mounted &&
        ref.read(playbackPlayingProvider) &&
        !MediaQuery.accessibleNavigationOf(context),
    blocked: () =>
        _audioOutputOpen ||
        _seekPreview.value != null ||
        !TickerMode.valuesOf(context).enabled ||
        NowPlayingRoute.routeOf(context)?.isCurrent == false,
  )..addListener(_onCoverControlsChanged);
  bool _sharingLyrics = false;
  double _lyricsScrollDistance = 0;
  Timer? _lyricsIdleTimer;
  String? _lastLyricsControlsStatus;
  final _lyricsPointers = <int, Offset>{};
  bool _lyricsPointerMoved = false;
  // Skipping, seeking or opening the queue from the compact player keeps it
  // compact; only a touch elsewhere restores the full player.
  bool _compactPlayerTouched = false;
  final _artworkHeaderKey = GlobalKey();
  final _artworkControlsKey = GlobalKey();
  final _artworkVolumeKey = GlobalKey();
  final _expandedArtworkKey = GlobalKey();
  final _compactArtworkKey = GlobalKey();
  final _motionArtworkKey = GlobalKey();
  final _artworkDim = ValueNotifier(0.0);

  /// Where the title of the Material player starts on the page.
  final _titleTop = ValueNotifier<double?>(null);

  /// The still cover [_artworkDim] belongs to, and what was read for the
  /// covers shown before: a cover seen again starts with its layer, so the
  /// player does not open bright and darken once the first reading lands.
  String? _artworkDimCover;
  static final _coverDim = <String, double>{};
  final _seekPreview = PlaybackSeekPreview();
  NowPlayingRoute? _artworkRoute;

  @override
  void initState() {
    super.initState();
    _lyricsTranslation = ref.read(lyricsTranslationProvider.notifier);
    _mixer.addListener(_onMixerChanged);
    if (_isPicture) return;
    if (widget.embedded) desktopInspectorPanel.addListener(_onInspectorChanged);
    _mediaItemSub = ref.listenManual<AsyncValue<MediaItem?>>(
      currentMediaItemProvider,
      (previous, next) {
        if (previous?.value?.id != next.value?.id) _seekPreview.reset();
        if (mediaKindOf(next.value).isLive && _currentPage == 1) {
          setState(() => _currentPage = 0);
        }
        unawaited(
          _loadMetadata(
            next.value,
            inspectUnresolvedContentUri: _readsSongFile,
          ),
        );
      },
    );
    if (mediaKindOf(ref.read(currentMediaItemProvider).value).isLive &&
        _currentPage == 1) {
      _currentPage = 0;
    }
    _lyricLineSub = ref.listenManual<bool>(
      settingsProvider.select((settings) => settings.playerShowLyricSnippet),
      (_, enabled) {
        if (!enabled) return;
        unawaited(
          _loadMetadata(
            ref.read(currentMediaItemProvider).value,
            inspectUnresolvedContentUri: true,
          ),
        );
      },
    );
    ref.listenManual<bool>(
      shownPlayerLookProvider.select((look) => look != null),
      (_, own) {
        if (!own) return;
        unawaited(
          _loadMetadata(
            ref.read(currentMediaItemProvider).value,
            inspectUnresolvedContentUri: true,
          ),
        );
      },
    );
    _lyricsPlayingSub = ref.listenManual<bool>(playbackPlayingProvider, (
      previous,
      playing,
    ) {
      if (!playing && _lyricsControlsHidden) {
        setState(_showLyricsControls);
      }
      _scheduleLyricsControlsHide();
      // A pause from outside the app leaves no button to resume with.
      if (playing) {
        _coverControls.refresh();
      } else {
        _coverControls.show();
      }
    });
    _lyricsAutoHideSub = ref.listenManual<(bool, bool)>(
      settingsProvider.select(
        (settings) => (
          settings.autoHideLyricsControls,
          settings.autoHideLyricsControlsWithAccessibility,
        ),
      ),
      (_, _) {
        if (!_lyricsAutoHideEnabled) {
          _lyricsPointers.clear();
          _lyricsScrollDistance = 0;
          if (_lyricsControlsHidden) {
            setState(_showLyricsControls);
          }
        }
        _scheduleLyricsControlsHide();
      },
    );
    _lyricsLayoutSub = ref.listenManual<bool>(
      settingsProvider.select((settings) => settings.landscapeLyricsArtwork),
      (_, _) {
        if (!_lyricsAutoHideLayout && _lyricsControlsHidden) {
          setState(_showLyricsControls);
        }
        _scheduleLyricsControlsHide(restart: false);
      },
    );
    // The next song's colours are ready when it starts, so they move with
    // its cover instead of rebuilding the player again a moment later.
    RasterSnapshots.readiness.addListener(_warmNextColours);
    _nextColoursSub = ref.listenManual<String?>(nextQueueArtUriProvider, (
      _,
      next,
    ) {
      _nextColoursTimer?.cancel();
      if (next != null) _warmNextColoursSoon();
    });
    // Not while the player still opens: the colours are worked out here.
    _warmNextColoursSoon();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        _loadMetadata(
          ref.read(currentMediaItemProvider).value,
          inspectUnresolvedContentUri: _readsSongFile,
        ),
      );
    });
  }

  /// Reads a song's file tags, lyrics and format. A station or talk has none
  /// to show, and its stream is not probed.
  Future<void> _loadMetadata(
    MediaItem? item, {
    required bool inspectUnresolvedContentUri,
  }) => _trackMetadata.load(
    mediaKindOf(item).isSong ? item : null,
    inspectUnresolvedContentUri: inspectUnresolvedContentUri,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    _landscape = context.isMornye && playerLandscape(size);
    _short = context.isMornye && playerShort(size);
    if (!_lyricsAutoHideLayout ||
        (!_lyricsAutoHideEnabled && !_lyricsControlsHiddenManually)) {
      _showLyricsControls();
    }
    _scheduleLyricsControlsHide(restart: false);
  }

  void _onInspectorChanged() {
    if (mounted) setState(() {});
  }

  void _warmNextColoursSoon() {
    _nextColoursTimer = Timer(
      PlayerNextArtworkPrewarmer.settle,
      _warmNextColours,
    );
  }

  void _warmNextColours() {
    if (!mounted || !RasterSnapshots.ready) return;
    final artUri = ref.read(nextQueueArtUriProvider);
    if (artUri == null) return;
    if (context.isMornye) {
      unawaited(CoverPalette.resolveSourceColor(artUri));
    } else {
      PlayerArtworkTheme.warm(artUri, Theme.of(context).brightness);
    }
  }

  /// Whether the lyrics (1) or Up Next (2) toggle shows as selected. The
  /// embedded player shows them in the desktop inspector instead.
  bool _showsPage(int page) => widget.embedded
      ? desktopInspectorPanel.value ==
            (page == 1
                ? DesktopInspectorPanel.lyrics
                : DesktopInspectorPanel.upNext)
      : _currentPage == page;

  /// Opens lyrics (1) or Up Next (2) in the desktop inspector when embedded.
  /// Returns false when the player should switch pages itself.
  bool _toggleInspector(int page) {
    if (!widget.embedded) return false;
    if (page == 1 || page == 2) {
      toggleDesktopInspector(
        page == 1 ? DesktopInspectorPanel.lyrics : DesktopInspectorPanel.upNext,
      );
    }
    return true;
  }

  String _minimizeTooltip(BuildContext context) => desktopTooltip(
    context,
    context.l10n.nowPlayingMinimize,
    DesktopCommand.dismiss,
  );

  void _minimize() {
    if (widget.embedded) {
      desktopNowPlayingOpen.value = false;
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  @override
  void dispose() {
    RasterSnapshots.readiness.removeListener(_warmNextColours);
    if (widget.embedded) {
      desktopInspectorPanel.removeListener(_onInspectorChanged);
    }
    _artworkRoute?.readArtwork = null;
    _lyricsIdleTimer?.cancel();
    _lyricsRoomBelow.dispose();
    _mixer.dispose();
    _coverControls.dispose();
    if (_statusBarHidden) AppStatusBar.release();
    _mediaItemSub?.close();
    _lyricsPlayingSub?.close();
    _lyricsAutoHideSub?.close();
    _lyricsLayoutSub?.close();
    _nextColoursSub?.close();
    _nextColoursTimer?.cancel();
    _lyricLineSub?.close();
    _lyricsTranslation.cancel(owner: this);
    if (!_isPicture) _trackMetadata.dispose();
    _artworkDim.dispose();
    _titleTop.dispose();
    _seekPreview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SongMixerScope(controller: _mixer, child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    if (widget.docked case final form?) return _dockedPlayer(context, form);
    if (!_isPicture && !ref.watch(playerUiEnabledProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).maybePop();
        }
      });
      return const SizedBox.shrink();
    }
    final mediaItem =
        ref.watch(currentMediaItemProvider).value ??
        (_isPicture ? lookSampleSong(context) : null);
    final mornye = context.isMornye;
    final fullScreenCover = ref.watch(
      settingsProvider.select(
        (s) => s.playerCoverStyleFor(mornye: mornye) == 'fullscreen',
      ),
    );
    final coverFade = ref.watch(
      settingsProvider.select((s) => s.playerCoverFade),
    );
    final wholeCover = ref.watch(
      settingsProvider.select((s) => s.playerCoverWhole),
    );
    // The desktop pane keeps a still background.
    final movingBackground =
        !widget.embedded &&
        ref.watch(settingsProvider.select((s) => s.playerMovingBackground));
    final look = _isPicture || widget.embedded || mediaItem == null
        ? null
        : watchShownLook(context, ref);
    final app = Theme.of(context).colorScheme;
    Widget player(BuildContext context) => _buildPlayer(
      context,
      mediaItem,
      fullScreenCover: fullScreenCover,
      coverFade: coverFade,
      wholeCover: wholeCover,
      movingBackground: movingBackground,
    );
    return LyricsScreenAwake(
      visible: _currentPage == 1 && mediaItem != null,
      child: mornye
          ? player(context)
          // Material takes the track's artwork scheme. The providers it needs
          // are read above, so the scoped builder reads none. A skip moves
          // only the page background, so the whole player is not rebuilt
          // on every frame of the colour change.
          : PlayerArtworkTheme(
              artUri: mediaItem?.artUri?.toString(),
              fadesSurfaceOnly: true,
              child: Builder(
                builder: (context) => look != null
                    ? _lookPlayer(
                        context,
                        mediaItem!,
                        look,
                        app: app,
                        lyrics: player,
                      )
                    : PlayerHoldStage(
                        onHeld:
                            _isPicture ||
                                widget.embedded ||
                                isAndroidTv ||
                                !mediaKindOf(mediaItem).isSong
                            ? null
                            : _openHeldLooks,
                        child: UpNextHost(
                          key: _upNext,
                          // A very short window keeps the sheet.
                          enabled:
                              mediaItem != null &&
                              !_isPicture &&
                              !widget.embedded &&
                              materialPhonePlayer(context) &&
                              !materialPlayerShort(context),
                          hints: _currentPage == 0,
                          onActivityChanged: _onQueueActivityChanged,
                          child: Builder(builder: player),
                        ),
                      ),
              ),
            ),
    );
  }

  /// The player people put together, with the app's own lyrics page over it
  /// in the same colors.
  Widget _lookPlayer(
    BuildContext context,
    MediaItem mediaItem,
    PlayerLook look, {
    required ColorScheme app,
    required WidgetBuilder lyrics,
  }) => LookThemed(
    look: look,
    app: app,
    builder: (context, cover) {
      final scheme = Theme.of(context).colorScheme;
      final route = NowPlayingRoute.routeOf(context);
      final page = OwnPlayerPage(
        look: look,
        cover: cover,
        computer: isDesktopPlatform,
        insets: MediaQuery.viewPaddingOf(context),
        header: LookHeader(
          leading: AppIconButton(
            key: const ValueKey('now-playing-minimize'),
            tooltip: _minimizeTooltip(context),
            icon: const AppIcon(Icons.keyboard_arrow_down),
            onPressed: _minimize,
          ),
          trailing: [
            SleepTimerPill(colorScheme: scheme),
            _lookMoreButton(context, mediaItem, scheme),
          ],
        ),
      );
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: lookBars(Theme.of(context)),
        child: PlayerHoldStage(
          onHeld: _openHeldLooks,
          child: ColoredBox(
            color: scheme.surface,
            child: FadeTransition(
              opacity: _materialContentOpacity(context, route),
              child: PlayerMorphPart(
                role: PlayerMorphRole.page,
                child: PlayerMovesWhole(
                  child: LookCovered(
                    covered: _currentPage == 1,
                    over: lyrics,
                    page: PageRecede(
                      child: SleepTimerDim(
                        child: _lookHost(
                          context,
                          mediaItem,
                          scheme,
                          onLyrics: _toggleMaterialLyrics,
                          onQueue: () => _showQueueSheet(context, scheme),
                          onCustomize: _openLooks,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const PlayerNextArtworkPrewarmer(),
                              page,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  /// The page where the player is chosen and changed. One that docks beside
  /// the pages then takes this page's place.
  Future<void> _openLooks({bool held = false}) async {
    final docked = widget.docked != null;
    final before = ref.read(dockedPlayerLookProvider);
    await openPlayerLooks(
      context,
      fromPlayer: !docked,
      held: held,
      // On a phone the page first shows the new player, then makes way.
      onGone: () {
        if (mounted && !docked && before == null && LookDock.openBelow()) {
          _minimize();
        }
      },
    );
    if (mounted && !docked && LookDock.openBeside()) _minimize();
  }

  Future<void> _openHeldLooks() => _openLooks(held: true);

  /// The running sleep timer in the bar, or else its [title]. The timer has
  /// one place on the screen, which a picture must not take.
  Widget? _timerPill(ColorScheme colorScheme, {Widget? title}) => _isPicture
      ? title
      : SleepTimerPill(colorScheme: colorScheme, title: title);

  Widget _lookMoreButton(
    BuildContext context,
    MediaItem mediaItem,
    ColorScheme scheme,
  ) => Builder(
    builder: (button) => AppIconButton(
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      icon: const AppIcon(Icons.more_vert),
      onPressed: () => _openLookMenu(button, mediaItem, scheme),
    ),
  );

  void _openLookMenu(
    BuildContext button,
    MediaItem mediaItem,
    ColorScheme scheme,
  ) => unawaited(
    _showMoreActions(
      context: button,
      mediaItem: mediaItem,
      source: mediaItem.extras?['source']?.toString() ?? '',
      colorScheme: scheme,
      at: contextMenuPositionBelow(button),
    ),
  );

  /// What the parts of a put-together player play and open.
  Widget _lookHost(
    BuildContext context,
    MediaItem mediaItem,
    ColorScheme scheme, {
    required VoidCallback onLyrics,
    required VoidCallback onQueue,
    required VoidCallback onCustomize,
    bool lyricsOpen = false,
    bool queueOpen = false,
    required Widget child,
  }) => LookPlaybackScope(
    metadata: _trackMetadata,
    seekPreview: _seekPreview,
    child: LookHost(
      onLyrics: onLyrics,
      lyricsOpen: lyricsOpen,
      onQueue: onQueue,
      queueOpen: queueOpen,
      onSleepTimer: () => unawaited(
        _showSleepTimerSheet(
          context,
          ref.read(musicPlayerControllerProvider),
          scheme,
        ),
      ),
      onSpeed: () => unawaited(showPlaybackTempoSheet(context)),
      onGain: () => unawaited(showPlaybackGainSheet(context)),
      onArtist: () => unawaited(_goToCurrentArtist(mediaItem)),
      onQuality: () => unawaited(
        showPlayerDetailsSheet(
          context,
          scheme,
          metadata: _trackMetadata,
          mediaItem: mediaItem,
        ),
      ),
      onCustomize: onCustomize,
      child: child,
    ),
  );

  /// The docked player. Beside the pages it shows the lyrics and Up Next in
  /// itself ([desktopInspectorPanel]); along the bottom it opens them as the
  /// large player does.
  Widget _dockedPlayer(BuildContext context, LookForm form) {
    final mediaItem = ref.watch(currentMediaItemProvider).value;
    final look = ref.watch(dockedPlayerLookProvider);
    if (mediaItem == null ||
        look == null ||
        !ref.watch(playerUiEnabledProvider)) {
      return const SizedBox.shrink();
    }
    final app = Theme.of(context).colorScheme;
    final phone = form == LookForm.phone;
    void show(DesktopInspectorPanel panel) =>
        desktopInspectorPanel.value = desktopInspectorPanel.value == panel
        ? DesktopInspectorPanel.player
        : panel;
    return PlayerArtworkTheme(
      artUri: mediaItem.artUri?.toString(),
      child: LookThemed(
        look: look,
        app: app,
        builder: (context, cover) {
          final scheme = Theme.of(context).colorScheme;
          return ValueListenableBuilder(
            valueListenable: desktopInspectorPanel,
            builder: (context, panel, _) {
              final lyrics = !phone && panel == DesktopInspectorPanel.lyrics;
              final queue = !phone && panel == DesktopInspectorPanel.upNext;
              return LyricsScreenAwake(
                visible: lyrics,
                child: _lookHost(
                  context,
                  mediaItem,
                  scheme,
                  onLyrics: phone
                      ? () => LookDock.openPage(context, page: 1)
                      : () => show(DesktopInspectorPanel.lyrics),
                  lyricsOpen: lyrics,
                  onQueue: phone
                      ? () => _showQueueSheet(context, scheme)
                      : () => show(DesktopInspectorPanel.upNext),
                  queueOpen: queue,
                  onCustomize: _openLooks,
                  child: LookPanel(
                    look: look,
                    form: form,
                    cover: cover,
                    bottom: phone
                        ? MediaQuery.viewPaddingOf(context).bottom
                        : 0,
                    onMore: (button) =>
                        _openLookMenu(button, mediaItem, scheme),
                    onClose: phone
                        ? null
                        : () => desktopInspectorPanel.value = null,
                    inside: lyrics
                        ? KeyedSubtree(
                            key: const ValueKey('look-panel-lyrics'),
                            child: SongMixerShelf(
                              colorScheme: scheme,
                              child: _lyricsSection(scheme, isActive: true),
                            ),
                          )
                        : queue
                        ? DesktopMaterialQueue(
                            key: const ValueKey('look-panel-queue'),
                            colorScheme: scheme,
                            menuHeader: true,
                          )
                        : null,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  static final _contentFade = CurveTween(
    curve: const Interval(0.4, 1.0, curve: Curves.easeOut),
  );

  /// How much of a Material page's content shows while its route moves.
  Animation<double> _materialContentOpacity(
    BuildContext context,
    ModalRoute<Object?>? route,
  ) {
    if (_isPicture) return kAlwaysCompleteAnimation;
    if (route is! NowPlayingRoute) {
      return (route?.animation ?? kAlwaysCompleteAnimation).drive(_contentFade);
    }
    // A phone's parts come and go on their own ([PlayerMorphPart]).
    if (!widget.embedded && route.morphsParts(context)) {
      return kAlwaysCompleteAnimation;
    }
    // Follows the surface of a player that grows out of the mini player.
    return route.contentOpacity(_contentFade);
  }

  Widget _buildPlayer(
    BuildContext context,
    MediaItem? mediaItem, {
    required bool fullScreenCover,
    required String coverFade,
    required bool wholeCover,
    required bool movingBackground,
  }) {
    final mornye = context.isMornye;
    // The desktop pane keeps the larger screens' form.
    final materialPhone = !widget.embedded && materialPhonePlayer(context);
    final kind = mediaKindOf(mediaItem);
    final colorScheme = mornye
        ? MornyeTheme.fromContext(
            context,
            brightness: Brightness.dark,
          ).colorScheme
        : Theme.of(context).colorScheme;
    // The footer's pills, in the phone transport's veils.
    final footerScheme = materialPhone
        ? playerControlScheme(colorScheme)
        : colorScheme;

    if (mediaItem == null) {
      return Scaffold(
        appBar: AppBar(
          leading: AppIconButton(
            tooltip: _minimizeTooltip(context),
            icon: const AppIcon(Icons.keyboard_arrow_down),
            onPressed: _minimize,
          ),
        ),
        body: Center(child: Text(context.l10n.nowPlayingNothingPlaying)),
      );
    }

    final source = mediaItem.extras?['source']?.toString() ?? '';
    // A short window has no room for a cover that fills the screen: it keeps
    // the card style's surface and its small cover.
    final materialBackdrop =
        !mornye && fullScreenCover && !materialPlayerShort(context);
    // Two-pane landscape keeps its side-by-side cover over the blurred surface.
    final materialFullScreen = materialBackdrop && !_twoPane;
    final motionSong = (
      album: mediaItem.album ?? '',
      artist: mediaItem.artist ?? '',
      source: source,
    );
    // Material plays motion artwork only as the full-screen cover, which its
    // backdrop looks up itself; the card cover stays still.
    final customCover = mediaItem.extras?['trackArtwork'] == true;
    final motion = mornye && !customCover
        ? _watchShownMotion(context, ref, motionSong)
        : (artwork: _shownMotion(null), resolving: false);
    final motionArtwork = motion.artwork;
    final motionRatio = motionArtwork == null
        ? null
        : motionArtwork.aspectRatio ??
              (_measuredMotionSource == motionArtwork.source
                  ? _motionAspectRatio
                  : null) ??
              // The outgoing video stays on screen until the next one
              // measures itself, so its shape keeps the layout until then.
              _shownMotionRatio;
    _shownMotionRatio = motionRatio;
    final squareArtwork =
        motionArtwork == null || (motionRatio != null && motionRatio >= 0.95);
    // Motion artwork is always full-bleed in Mornye; still covers follow the
    // cover style setting through the same layout, as a square video would.
    final fullBleed =
        mornye && !_short && (motionArtwork != null || fullScreenCover);
    final screen = MediaQuery.sizeOf(context);
    // A still cover is cropped at the sides to reach down to the title, as
    // in the Material full-screen style; landscape keeps the square card,
    // and so does the whole cover setting.
    final stillFullBleed = fullBleed && motionArtwork == null;
    final artworkRatio = stillFullBleed
        ? _landscape || wholeCover || screen.height <= 0
              ? 1.0
              : (screen.width / (screen.height * 0.56)).clamp(0.5, 1.0)
        : motionRatio;
    // A song's animated cover may fill the screen on the portrait player
    // page. The desktop panel has no screen to fill.
    final coverMayFill =
        fullBleed &&
        motionArtwork != null &&
        !_landscape &&
        !widget.embedded &&
        kind.isSong &&
        _currentPage == 0 &&
        ref.watch(settingsProvider.select((s) => s.fullScreenMotionArtwork));
    if (coverMayFill != _coverMayFill) {
      _coverMayFill = coverMayFill;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _coverControls.refresh();
      });
    }
    // Read with this build's answer: a song without an animated cover shows
    // its controls at once, not a frame later.
    final coverFills = _coverFills;
    final hideStatusBar =
        coverFills &&
        ref.watch(
          settingsProvider.select((s) => s.hideStatusBarInFullScreenMotion),
        );
    if (hideStatusBar != _statusBarHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncStatusBar(hideStatusBar);
      });
    }
    final overCover = materialFullScreen && _currentPage != 1;
    // Portrait keeps the "Playing on" row while empty, so the controls stay
    // put when a computer takes over playback. On an iPhone the row reaches
    // into the home indicator's inset rather than stacking a second empty
    // band on top of it.
    // A phone names only a route away from itself, and keeps the row only
    // while a computer is paired, the one route that moves the controls.
    final reservesPlayingOnRow =
        !_twoPane &&
        screen.height >= (mornye ? _mornyePlayingOnMinScreenHeight : 640) &&
        (!materialPhone || ref.watch(linkPhoneClientProvider) != null);
    final playingOnColor = mornye ? Colors.white : colorScheme.primary;
    final playingOnStyle = mornye
        ? Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)
        : Theme.of(context).textTheme.labelLarge;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final homeIndicatorBelowRow =
        reservesPlayingOnRow && Theme.of(context).platform == TargetPlatform.iOS
        ? bottomInset.clamp(0.0, _homeIndicatorBelowRow)
        : null;
    // Labels stay white. Moving artwork is always dimmed behind them; a still
    // cover is sampled to decide by how much.
    final samplesArtwork = fullBleed && motionArtwork == null;
    final dimCover = samplesArtwork ? mediaItem.artUri?.toString() : null;
    if (!samplesArtwork) {
      _artworkDim.value = 0;
    } else if (dimCover != _artworkDimCover) {
      // An unread cover keeps the layer it follows until its reading.
      _artworkDim.value = _coverDim[dimCover] ?? _artworkDim.value;
    }
    _artworkDimCover = dimCover;
    // On the page the next song's cover fades in on the motion its glow,
    // gradient and shade change on; cut in, it sits on the old ones.
    Widget artwork({bool onPage = true}) => MornyePlayerArtwork(
      mediaItem: mediaItem,
      videoUrl: motionArtwork?.source,
      resolvingVideo: motion.resolving,
      crossfade: onPage ? mornyePlayerPanelMotion(context) : null,
      onAspectRatioChanged: (ratio) {
        // A saved ratio already shapes the layout; the measured one is unused.
        if (!mounted ||
            motionArtwork?.aspectRatio != null ||
            (_measuredMotionSource == motionArtwork?.source &&
                _motionAspectRatio == ratio)) {
          return;
        }
        setState(() {
          _measuredMotionSource = motionArtwork?.source;
          _motionAspectRatio = ratio;
        });
      },
      onError: () {
        // Every artwork placement reports the same failure.
        if (mounted && _failedMotionSource != motionArtwork?.source) {
          setState(() => _failedMotionSource = motionArtwork?.source);
        }
      },
    );

    // The Mornye route moves the entire player together. A second,
    // delayed content fade would make dismissal appear to pause partway down.
    final route = NowPlayingRoute.routeOf(context);
    if (_artworkRoute != route) {
      _artworkRoute?.readArtwork = null;
      _artworkRoute = null;
    }
    if (mornye && route is NowPlayingRoute) {
      _artworkRoute = route;
      route.readArtwork = () {
        final key = _landscape
            ? _expandedArtworkKey
            : _currentPage != 0 || _short
            ? _compactArtworkKey
            : fullBleed
            ? _motionArtworkKey
            : _expandedArtworkKey;
        final box = key.currentContext?.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) return null;
        final overlay = route.navigator?.overlay?.context.findRenderObject();
        final still = PlayerArtwork(
          artUri: mediaItem.artUri?.toString(),
          colorScheme: colorScheme,
          cacheWidth: PlayerArtwork.transitionCacheWidth(context),
        );
        final compact = key == _compactArtworkKey;
        // The small cover of the lyrics and queue pages stays still, and the
        // bar plays the animated one only where it can. A cover that lands
        // as the other kind turns into the bar's on the way.
        final pagePlays = !compact && motionArtwork != null;
        final barPlays =
            motionArtwork != null &&
            kind.isSong &&
            ref.read(miniPlayerMotionCoverProvider);
        final cover = compact ? still : artwork(onPage: false);
        return (
          bounds: MatrixUtils.transformRect(
            box.getTransformTo(overlay),
            Offset.zero & box.size,
          ),
          fullBleed: key == _motionArtworkKey,
          child: Theme(
            data: MornyeTheme.fromContext(context, brightness: Brightness.dark),
            child: pagePlays == barPlays
                ? cover
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      cover,
                      FadeTransition(
                        key: const ValueKey('player-landing-cover-turn'),
                        opacity: route.landingProgress.drive(_landingCoverTurn),
                        child: barPlays ? artwork(onPage: false) : still,
                      ),
                    ],
                  ),
          ),
        );
      };
    }
    final contentOpacity = mornye
        ? route is NowPlayingRoute
              ? route.handoffContentOpacity
              : kAlwaysCompleteAnimation
        : _materialContentOpacity(context, route);

    // The embedded desktop player keeps a toolbar for its minimize button,
    // which a route reaches by swiping down instead. Landscape and short
    // windows have no height for the handle, except on a tablet.
    final tabletPlayer =
        mornye && mornyeTabletPlayer(MediaQuery.sizeOf(context));
    final double? mornyeToolbarHeight = !mornye
        ? null
        : widget.embedded
        ? 48
        : tabletPlayer
        ? 40
        : _twoPane || _short
        ? 0
        : 36;
    final materialLandscapeArtwork =
        !mornye &&
        !widget.embedded &&
        _twoPane &&
        ref.watch(settingsProvider.select((s) => s.landscapeLyricsArtwork));
    // Lyrics run under the clear bar to the top of the screen; the layout
    // keeps the rest of the player below it.
    final materialUnderBar = !mornye && !widget.embedded;
    final materialBarHeight = materialUnderBar && !materialLandscapeArtwork
        ? MediaQuery.paddingOf(context).top + kToolbarHeight
        : 0.0;
    // The Material page background is painted below the scaffold, where it
    // moves to the next track's colour on its own.
    final player = Scaffold(
      extendBodyBehindAppBar: materialUnderBar,
      backgroundColor: Colors.transparent,
      appBar: _FadingAppBar(
        opacity: contentOpacity,
        hidden: !mornye && _lyricsImmersive,
        child: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: overCover ? Colors.white : colorScheme.onSurface,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: mornye
              ? _overCoverBars
              : overCover
              // The Material player ends on the app's surface, which can be
              // light, while its status bar stays over the cover.
              ? _overCoverBars.copyWith(
                  systemNavigationBarIconBrightness:
                      colorScheme.brightness == Brightness.dark
                      ? Brightness.light
                      : Brightness.dark,
                )
              : null,
          toolbarHeight: mornyeToolbarHeight ?? kToolbarHeight,
          automaticallyImplyLeading: false,
          title: mornye
              ? _twoPane && !tabletPlayer || _short || widget.embedded
                    ? null
                    : PlayerLyricsControlsVisibility(
                        hidden: coverFills,
                        child: IconButton(
                          tooltip: context.l10n.nowPlayingMinimize,
                          onPressed: _minimize,
                          icon: Container(
                            width: 36,
                            height: 5,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      )
              : _timerPill(
                  colorScheme,
                  // A phone's page needs no name: the cover and title say it.
                  title: materialPhone
                      ? null
                      : Semantics(
                          header: true,
                          // As the bar names its page on each platform.
                          namesRoute: switch (Theme.of(context).platform) {
                            TargetPlatform.iOS || TargetPlatform.macOS => null,
                            _ => true,
                          },
                          child: Text(
                            context.l10n.nowPlayingTitle,
                            // The app theme's title style carries its own
                            // colour.
                            style: overCover
                                ? const TextStyle(color: Colors.white)
                                : null,
                          ),
                        ),
                ),
          centerTitle: true,
          // The title says it is one; the sleep timer's pill is a button.
          excludeHeaderSemantics: !mornye,
          leading: mornye && !widget.embedded
              ? null
              : AppIconButton(
                  key: const ValueKey('now-playing-minimize'),
                  tooltip: _minimizeTooltip(context),
                  color: overCover || mornye ? Colors.white : null,
                  icon: const AppIcon(Icons.keyboard_arrow_down),
                  onPressed: _minimize,
                ),
          actions: mornye
              ? null
              : [
                  // A phone reaches the paired computer from its output
                  // button and its queue with a swipe up or from More.
                  if (!materialPhone) ...[
                    LinkDevicesButton(color: overCover ? Colors.white : null),
                    AppIconButton(
                      tooltip: context.l10n.nowPlayingUpNext,
                      color: overCover ? Colors.white : null,
                      icon: const AppIcon(Icons.queue_music),
                      onPressed: () => _showQueueSheet(context, colorScheme),
                    ),
                  ],
                  Builder(
                    builder: (button) => AppIconButton(
                      color: overCover ? Colors.white : null,
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).moreButtonTooltip,
                      icon: const AppIcon(Icons.more_vert),
                      onPressed: () => _showMoreActions(
                        context: context,
                        mediaItem: mediaItem,
                        source: source,
                        colorScheme: colorScheme,
                        at: contextMenuPositionBelow(button),
                      ),
                    ),
                  ),
                ],
        ),
      ),
      body: FadeTransition(
        opacity: contentOpacity,
        child: SafeArea(
          top: !materialUnderBar,
          bottom: homeIndicatorBelowRow == null,
          child: Column(
            children: [
              // The desktop inspector's cover is small and stays still.
              if (!widget.embedded && !_isPicture)
                PlayerNextArtworkPrewarmer(
                  coverWidth: mornye || materialFullScreen
                      ? PlayerArtwork.transitionCacheWidth(context)
                      : null,
                  motion: mornye,
                ),
              if (materialLandscapeArtwork) ...[
                SizedBox(height: MediaQuery.viewPaddingOf(context).top),
                PlayerLyricsControlsCollapse(
                  key: const ValueKey('material-landscape-toolbar-space'),
                  hidden: _lyricsImmersive,
                  child: const SizedBox(height: kToolbarHeight),
                ),
              ],
              Expanded(
                child: mornye
                    ? NotificationListener<ScrollUpdateNotification>(
                        onNotification: _onLyricsScroll,
                        child: MornyePlayerLayout(
                          mediaItem: mediaItem,
                          showSourceLabel: !reservesPlayingOnRow,
                          metadata: _trackMetadata,
                          seekPreview: _seekPreview,
                          colorScheme: colorScheme,
                          page: _currentPage,
                          motionArtwork: artwork(),
                          artworkAspectRatio: artworkRatio,
                          controlsHeadroom: reservesPlayingOnRow
                              ? _mornyeControlsHeadroom
                              : 0,
                          lyricsRoomBelow: _lyricsRoomBelow,
                          coverControlsHidden: coverFills,
                          onToggleCoverControls: coverMayFill
                              ? _coverControls.toggle
                              : null,
                          insetArtwork: !fullBleed,
                          artworkTopInset:
                              MediaQuery.paddingOf(context).top +
                              (widget.embedded ? mornyeToolbarHeight! : 36),
                          artworkKeys: (
                            header: _artworkHeaderKey,
                            controls: _artworkControlsKey,
                            volume: _artworkVolumeKey,
                            expanded: _expandedArtworkKey,
                            compact: _compactArtworkKey,
                          ),
                          lyricsControlsHidden: _lyricsControlsHidden,
                          lyricsOptionsOpen: _lyricsOptionsOpen || _mixer.open,
                          lyricsBuilder: (showOptions) => kind.isSpoken
                              ? _currentPage == 1
                                    ? PlayerTranscript(
                                        seekPreview: _seekPreview,
                                        colorScheme: colorScheme,
                                      )
                                    : const SizedBox.shrink()
                              : _lyricsSection(
                                  colorScheme,
                                  isActive: _currentPage == 1,
                                  showOptions: showOptions,
                                ),
                          lyricsOptions: kind.isSong
                              ? _lyricsOptionsButton(colorScheme)
                              : kind.isSpoken
                              ? _transcriptOptionsButton(colorScheme)
                              : null,
                          onPageChanged: _setMornyePage,
                          onTrackNavigation: (context, item) {
                            // The menu may lead to another page, which
                            // wants its status bar.
                            _coverControls.show();
                            return _showTrackNavigationMenu(context, item);
                          },
                          onMoreActions: (buttonContext, item, anchor) =>
                              _showMoreActions(
                                context: buttonContext,
                                mediaItem: item,
                                source:
                                    item.extras?['source']?.toString() ?? '',
                                colorScheme: colorScheme,
                                anchor: anchor,
                              ),
                        ),
                      )
                    : MaterialPlayerLayout(
                        mediaItem: mediaItem,
                        showSourceLabel: !reservesPlayingOnRow,
                        metadata: _trackMetadata,
                        seekPreview: _seekPreview,
                        colorScheme: colorScheme,
                        showLyrics: !kind.isLive && _currentPage == 1,
                        immersive: _lyricsImmersive,
                        compactPlayer: ref.watch(
                          settingsProvider.select((s) => s.compactPlayer),
                        ),
                        onCompactPlayerTouch: () =>
                            _compactPlayerTouched = true,
                        fullScreenArtwork: materialFullScreen,
                        titleTop: _titleTop,
                        above: materialUnderBar
                            ? 0
                            : MediaQuery.paddingOf(context).top +
                                  kToolbarHeight,
                        landscapeLyricsArtwork: ref.watch(
                          settingsProvider.select(
                            (s) => s.landscapeLyricsArtwork,
                          ),
                        ),
                        barHeight: materialBarHeight,
                        lyricsBuilder: (_) {
                          final lyrics = kind.isSpoken
                              ? PlayerTranscript(
                                  seekPreview: _seekPreview,
                                  colorScheme: colorScheme,
                                  options: _landscape
                                      ? null
                                      : _autoHidingLyricsControls(
                                          _transcriptOptionsButton(colorScheme),
                                        ),
                                )
                              : _lyricsSection(colorScheme, isActive: true);
                          return NotificationListener<ScrollUpdateNotification>(
                            onNotification: _onLyricsScroll,
                            child: lyrics,
                          );
                        },
                        onOpenLyrics: _toggleMaterialLyrics,
                        onOpenQueue: () =>
                            _showQueueSheet(context, colorScheme),
                      ),
              ),
              _autoHidingLyricsControls(
                SongMixerFold(
                  // Beside a second pane the mixer leaves the buttons alone,
                  // but a phone on its side has no height to spare.
                  enabled:
                      !playerLandscape(MediaQuery.sizeOf(context)) ||
                      !mornye && MediaQuery.heightOf(context) < 480,
                  child: PlayerQueueSwipeRegion(
                    onOpenQueue: () => _showQueueSheet(context, colorScheme),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (mornye && !_landscape)
                          FractionallySizedBox(
                            widthFactor: kind.isSpoken ? 0.92 : 0.72,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (!kind.isSong)
                                  PlayerSleepButton(colorScheme: colorScheme),
                                if (!kind.isLive)
                                  IconButton(
                                    tooltip: _currentPage == 1
                                        ? context.l10n.nowPlayingTabPlayer
                                        : kind.isSpoken
                                        ? context.l10n.nowPlayingTranscript
                                        : context.l10n.nowPlayingTabLyrics,
                                    isSelected: _showsPage(1),
                                    color: Colors.white,
                                    style: IconButton.styleFrom(
                                      backgroundColor: _showsPage(1)
                                          ? Colors.white.withValues(alpha: 0.16)
                                          : Colors.transparent,
                                    ),
                                    icon: const AppIcon(
                                      CupertinoIcons.quote_bubble,
                                    ),
                                    onPressed: _toggleMornyeLyrics,
                                  ),
                                AudioOutputButton(
                                  color: Colors.white,
                                  onPickerChanged: (open) {
                                    if (!mounted) return;
                                    setState(() => _audioOutputOpen = open);
                                    _scheduleLyricsControlsHide();
                                    if (!open) _coverControls.restart();
                                  },
                                ),
                                // The row spreads its buttons apart, so the
                                // Devices entry only takes a slot when paired.
                                if (ref.watch(linkPhoneClientProvider) != null)
                                  const LinkDevicesButton(color: Colors.white),
                                IconButton(
                                  tooltip: context.l10n.nowPlayingUpNext,
                                  color: Colors.white,
                                  isSelected: _showsPage(2),
                                  style: IconButton.styleFrom(
                                    backgroundColor: _showsPage(2)
                                        ? Colors.white.withValues(alpha: 0.16)
                                        : Colors.transparent,
                                  ),
                                  icon: const AppIcon(
                                    CupertinoIcons.list_bullet,
                                  ),
                                  onPressed: () =>
                                      _setMornyePage(_currentPage == 2 ? 0 : 2),
                                ),
                              ],
                            ),
                          )
                        else if (!mornye)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: LayoutBuilder(
                              builder: (context, footer) {
                                // Four segments and their gaps; a narrow phone
                                // narrows them evenly instead of overflowing.
                                final segment = math.min(
                                  PlayerPlaybackModeToolbar.segmentWidth,
                                  (footer.maxWidth - 3 * context.tokens.gapSm) /
                                      4,
                                );
                                return Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    // A station keeps a place among its stations
                                    // and a sleep timer here; talk its sleep timer.
                                    if (kind.isLive) ...[
                                      PlayerStationFavoriteButton(
                                        mediaItem: mediaItem,
                                        width: segment,
                                        color: colorScheme.onSurfaceVariant,
                                        pillScheme: footerScheme,
                                      ),
                                      PlayerSleepButton(
                                        colorScheme: colorScheme,
                                        width: segment,
                                        pillScheme: footerScheme,
                                      ),
                                    ] else if (kind.isSpoken) ...[
                                      PlayerSleepButton(
                                        colorScheme: colorScheme,
                                        width: segment,
                                        pillScheme: footerScheme,
                                      ),
                                      // A pill like the lyrics toggle of a song.
                                      ExpressiveIconButton(
                                        key: const ValueKey(
                                          'material-transcript-toggle',
                                        ),
                                        tooltip: _currentPage == 1
                                            ? context.l10n.nowPlayingTabPlayer
                                            : context.l10n.nowPlayingTranscript,
                                        selected: _showsPage(1),
                                        width: segment,
                                        foregroundColor: _showsPage(1)
                                            ? footerScheme.onPrimaryContainer
                                            : colorScheme.onSurfaceVariant,
                                        backgroundColor: _showsPage(1)
                                            ? footerScheme.primaryContainer
                                            : footerScheme.surfaceContainerHigh,
                                        icon: const AppIcon(
                                          Icons.subtitles_outlined,
                                        ),
                                        onPressed: _toggleMaterialLyrics,
                                      ),
                                    ] else ...[
                                      // Filled pills like the shuffle and repeat
                                      // segments between them.
                                      ExpressiveIconButton(
                                        key: const ValueKey(
                                          'material-lyrics-toggle',
                                        ),
                                        tooltip: _currentPage == 1
                                            ? context.l10n.nowPlayingTabPlayer
                                            : context.l10n.nowPlayingTabLyrics,
                                        selected: _showsPage(1),
                                        width: segment,
                                        foregroundColor: _showsPage(1)
                                            ? footerScheme.onPrimaryContainer
                                            : colorScheme.onSurfaceVariant,
                                        backgroundColor: _showsPage(1)
                                            ? footerScheme.primaryContainer
                                            : footerScheme.surfaceContainerHigh,
                                        icon: const AppIcon(
                                          Icons.lyrics_outlined,
                                        ),
                                        onPressed: _toggleMaterialLyrics,
                                      ),
                                      UpNextPart(
                                        role: UpNextPartRole.modes,
                                        child: PlayerPlaybackModeToolbar(
                                          colorScheme: footerScheme,
                                          width: segment,
                                        ),
                                      ),
                                    ],
                                    AudioOutputButton(
                                      color: colorScheme.onSurfaceVariant,
                                      backgroundColor:
                                          footerScheme.surfaceContainerHigh,
                                      width: segment,
                                      // A phone's header has no Devices button.
                                      linkDevices: materialPhone,
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        // Landscape has no row to spare; the toolbar's devices
                        // button shows the device there. Short phones' lyrics
                        // keep the room an empty row would take.
                        if (!_twoPane) ...[
                          if (materialPhone && !reservesPlayingOnRow) ...[
                            // Only while the sound goes elsewhere: nothing
                            // waits empty under the footer.
                            _PlayingOnRoom(
                              child: LinkPlayingOnLabel(
                                height: _playingOnRowHeight,
                                idle: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: PlaybackRouteLabel(
                                    color: playingOnColor,
                                    style: playingOnStyle,
                                    height: _playingOnRowHeight,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ] else if (!reservesPlayingOnRow) ...[
                            LinkPlayingOnLabel(
                              color: mornye ? Colors.white : null,
                            ),
                            const SizedBox(height: 8),
                          ] else
                            SizedBox(
                              key: const ValueKey('link-playing-on-row'),
                              height: _playingOnRowHeight,
                              child: Center(
                                child: LinkPlayingOnLabel(
                                  color: mornye ? Colors.white : null,
                                  height: _playingOnRowHeight,
                                  // Where the music plays and where it comes
                                  // from read from one place: a receiver or
                                  // a wireless speaker first, then the source.
                                  idle: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: PlaybackRouteLabel(
                                      color: playingOnColor,
                                      style: playingOnStyle,
                                      glyphSize: mornye ? 13 : 16,
                                      // A phone names the source in its Audio
                                      // info sheet instead.
                                      idle: materialPhone
                                          ? null
                                          : PlaybackSourceLabel(
                                              item: mediaItem,
                                              color: playingOnColor,
                                              style: playingOnStyle,
                                              padding: EdgeInsets.zero,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                collapse: true,
                roomBelow: homeIndicatorBelowRow ?? bottomInset,
                morphs: true,
              ),
              if (homeIndicatorBelowRow != null)
                SizedBox(height: homeIndicatorBelowRow),
            ],
          ),
        ),
      ),
    );
    if (!mornye) {
      // Under a phone sheet the player recedes on its own background.
      final receding = PageRecede(child: SleepTimerDim(child: player));
      if (!materialBackdrop) {
        if (!movingBackground) {
          return _lyricsPointerListener(
            PlayerArtworkSurface(surface: colorScheme.surface, child: receding),
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: MaterialMovingBackdrop(
                artUri: mediaItem.artUri?.toString(),
                surface: colorScheme.surface,
              ),
            ),
            _lyricsPointerListener(receding),
          ],
        );
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            // Its answer, a few frames into the open or a song, rebuilds
            // only the backdrop.
            child: Consumer(
              builder: (context, ref, _) {
                final state = materialFullScreen && !customCover
                    ? _watchMotionArtwork(context, ref, motionSong)
                    : null;
                final motionArtwork = _shownMotion(state);
                return MaterialPlayerBackdrop(
                  mediaItem: mediaItem,
                  colorScheme: colorScheme,
                  showArtwork: materialFullScreen && _currentPage != 1,
                  fadeStart: playerCoverFadeStart(
                    MaterialPlayerBackdrop.mediumFadeStart,
                    coverFade,
                  ),
                  wholeCover: wholeCover,
                  titleTop: _titleTop,
                  movingBackground: movingBackground,
                  playsMotionArtwork: true,
                  videoUrl: motionArtwork?.source,
                  resolvingVideo: state?.isLoading == true,
                  onVideoError: () {
                    if (mounted) {
                      setState(
                        () => _failedMotionSource = motionArtwork?.source,
                      );
                    }
                  },
                );
              },
            ),
          ),
          _lyricsPointerListener(receding),
        ],
      );
    }
    final showsFullArtwork = fullBleed && !_landscape && _currentPage == 0;
    final fadeStart = playerCoverFadeStart(
      stillFullBleed ? 0.72 : 0.58,
      coverFade,
    );
    final hasGlow = stillFullBleed
        ? mediaItem.artUri != null
        : motionArtwork != null && ref.watch(mornyeLiquidGlassProvider);
    // Immersion changes the cover's bounds and the video fade. Keep the
    // artwork, still glow and optional moving background through that resize.
    final fullArtwork = showsFullArtwork
        ? PlayerTransitionArtwork(
            artworkKey: _motionArtworkKey,
            child: Hero(tag: kNowPlayingArtworkHeroTag, child: artwork()),
          )
        : null;
    final coverGlow = MornyeCoverGlow(
      artUri: mediaItem.artUri?.toString(),
      visible: showsFullArtwork && stillFullBleed,
      preload: stillFullBleed && !_landscape,
      squareArtwork: squareArtwork,
      artworkAspectRatio: artworkRatio,
      fadeStart: fadeStart,
    );
    // Watch here so play and pause only update the backdrop.
    final movingBackdrop = Consumer(
      builder: (context, ref, _) =>
          widget.embedded ||
              !ref.watch(
                settingsProvider.select((s) => s.playerMovingBackground),
              )
          ? const SizedBox.shrink()
          : MornyeMovingBackdrop(
              artUri: mediaItem.artUri?.toString(),
              visible: !showsFullArtwork,
              moving:
                  ref.watch(playbackPlayingProvider) &&
                  !ref.watch(calmAnimationsProvider(MotionArea.player)),
            ),
    );
    return HeroMode(
      // A route Hero renders outside the panel's gradient and slide, briefly
      // exposing a detached rectangle. Keep Mornye artwork inside its panel.
      enabled: false,
      child: Theme(
        data: MornyeTheme.fromContext(context, brightness: Brightness.dark),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Only the layers behind the player follow the cover as it grows
            // over the screen.
            MornyeCoverImmersion(
              immersive: coverFills,
              builder: (context, immersion) {
                final coverFade = lerpDouble(
                  fadeStart,
                  _fullScreenCoverFadeStart,
                  immersion,
                )!;
                // Tinting the sharp art under a growing blur makes it darken
                // and then brighten again. Wait until the blur is opaque.
                final backgroundFadeStart = hasGlow
                    ? lerpDouble(coverFade, 1, MornyeMotionGlow.colourStart)!
                    : fadeStart;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    MornyeArtworkContrast(
                      artUri: mediaItem.artUri,
                      enabled:
                          samplesArtwork && !_landscape && _currentPage == 0,
                      targets: {
                        'header': _artworkHeaderKey,
                        'controls': _artworkControlsKey,
                        'volume': _artworkVolumeKey,
                      },
                      onDim: (dim) {
                        if (!mounted) return;
                        _artworkDim.value = dim;
                        final cover = _artworkDimCover;
                        if (cover == null) return;
                        if (_coverDim.length >= 64 &&
                            !_coverDim.containsKey(cover)) {
                          _coverDim.remove(_coverDim.keys.first);
                        }
                        _coverDim[cover] = dim;
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MornyePlayerBackground(
                            artUri: mediaItem.artUri,
                            squareArtwork: squareArtwork,
                            artworkAspectRatio: artworkRatio,
                            fadeStart: backgroundFadeStart,
                            immersion: immersion,
                            artwork: fullArtwork,
                          ),
                          // Inside the sample: the labels sit on its colour.
                          coverGlow,
                          movingBackdrop,
                        ],
                      ),
                    ),
                    MornyeMotionGlow(
                      videoUrl: motionArtwork?.source,
                      visible: showsFullArtwork,
                      resolvingVideo: motion.resolving,
                      squareArtwork: squareArtwork,
                      artworkAspectRatio: artworkRatio,
                      fadeStart: coverFade,
                      immersion: immersion,
                    ),
                    ValueListenableBuilder<double>(
                      valueListenable: _artworkDim,
                      builder: (context, dim, _) => MornyeControlsDim(
                        strength: !showsFullArtwork
                            ? 0
                            : motionArtwork != null
                            ? 1
                            : dim,
                        squareArtwork: squareArtwork,
                        artworkAspectRatio: artworkRatio,
                        fadeStart: coverFade,
                        immersion: immersion,
                      ),
                    ),
                  ],
                );
              },
            ),
            _lyricsPointerListener(player),
          ],
        ),
      ),
    );
  }

  /// Where the blur and the shade start under a cover that fills the screen,
  /// as a fraction of its height: the song's bar sits below it.
  static const _fullScreenCoverFadeStart = 0.6;

  /// Where a landing cover turns into the kind the mini player shows.
  static final _landingCoverTurn = CurveTween(curve: const Interval(0.4, 0.8));

  static AsyncValue<MotionArtwork?>? _watchMotionArtwork(
    BuildContext context,
    WidgetRef ref,
    PlayerArtworkSong song,
  ) =>
      ref.watch(settingsProvider.select((s) => s.motionArtworkEnabled)) &&
          !MediaQuery.disableAnimationsOf(context)
      ? ref.watch(songMotionArtworkProvider(song))
      : null;

  /// The Mornye player's motion cover, as [_shownMotion] picks it, and
  /// whether the next one is still looked up. An answer that changes
  /// neither, as for most songs, does not rebuild the player.
  ({MotionArtwork? artwork, bool resolving}) _watchShownMotion(
    BuildContext context,
    WidgetRef ref,
    PlayerArtworkSong song,
  ) {
    if (!ref.watch(settingsProvider.select((s) => s.motionArtworkEnabled)) ||
        MediaQuery.disableAnimationsOf(context)) {
      return (artwork: _shownMotion(null), resolving: false);
    }
    final shown = _shownMotionArtwork;
    final (:artwork, :resolving) = ref.watch(
      songMotionArtworkProvider(song).select((state) {
        final lookingUp = state.isLoading && !state.hasValue;
        final artwork = lookingUp ? shown : state.value;
        // A lookup only holds a video that is on screen, and only matters
        // while no usable video shows, so the same video again is no change.
        final usable = artwork != null && artwork.source != _failedMotionSource;
        return (
          artwork: artwork,
          resolving: !usable && shown != null && state.isLoading,
        );
      }),
    );
    _shownMotionArtwork = artwork;
    return (
      artwork: artwork?.source == _failedMotionSource ? null : artwork,
      resolving: resolving,
    );
  }

  /// A new song looks up its artwork for a few frames. The outgoing motion
  /// cover keeps its layout meanwhile, so the gradient and its fade do not
  /// drop to the still cover's layout and come back.
  MotionArtwork? _shownMotion(AsyncValue<MotionArtwork?>? state) {
    final lookingUp = state != null && state.isLoading && !state.hasValue;
    final resolved = lookingUp ? _shownMotionArtwork : state?.value;
    _shownMotionArtwork = resolved;
    return resolved?.source == _failedMotionSource ? null : resolved;
  }

  /// A touch on the lyrics page holds the controls; a tap brings hidden
  /// ones back.
  Widget _lyricsPointerListener(Widget child) => LyricsOptionsActivity(
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        // A finger on the player keeps its controls over the cover.
        _coverControls.touchDown(event.pointer);
        if (_currentPage != 1 || !_lyricsAutoHideLayout) return;
        if (_lyricsPointers.isEmpty) {
          _lyricsPointerMoved = false;
          _lyricsScrollDistance = 0;
        }
        _lyricsPointers[event.pointer] = event.position;
        _lyricsIdleTimer?.cancel();
        if (!_lyricsControlsHidden) _logLyricsAutoHideBlockers();
      },
      onPointerMove: (event) {
        final origin = _lyricsPointers[event.pointer];
        if (origin != null && (event.position - origin).distance > 12) {
          _lyricsPointerMoved = true;
        }
      },
      onPointerUp: (event) {
        _coverControls.touchUp(event.pointer);
        _endLyricsInteraction(event.pointer);
      },
      onPointerCancel: (event) {
        _coverControls.touchUp(event.pointer);
        _endLyricsInteraction(event.pointer, cancelled: true);
      },
      child: child,
    ),
  );

  void _toggleMaterialLyrics() {
    if (_toggleInspector(1)) return;
    _mixer.close();
    setState(() {
      _currentPage = _currentPage == 1 ? 0 : 1;
      _showLyricsControls();
      _lastLyricsControlsStatus = null;
    });
    _scheduleLyricsControlsHide();
    if (_currentPage == 1 && ref.read(playerMediaKindProvider).isSong) {
      _logLyricsAutoHideBlockers();
      unawaited(
        _trackMetadata.load(
          ref.read(currentMediaItemProvider).value,
          inspectUnresolvedContentUri: true,
        ),
      );
    }
  }

  void _toggleMornyeLyrics() {
    _setMornyePage(_currentPage == 1 ? 0 : 1);
  }

  void _setMornyePage(int page) {
    if (_toggleInspector(page)) return;
    _mixer.close();
    setState(() {
      _currentPage = page;
      _showLyricsControls();
      _lastLyricsControlsStatus = null;
      _lyricsScrollDistance = 0;
    });
    _scheduleLyricsControlsHide();
    if (_currentPage == 1 && ref.read(playerMediaKindProvider).isSong) {
      _logLyricsAutoHideBlockers();
      unawaited(
        _trackMetadata.load(
          ref.read(currentMediaItemProvider).value,
          inspectUnresolvedContentUri: true,
        ),
      );
    }
  }

  /// Lyrics fill the column, so idle controls can hide: Mornye in portrait
  /// (its landscape player hides its own actions), and Material's portrait
  /// column or its landscape artwork beside lyrics, which shows no transport
  /// either, like Mornye's. Two plain panes keep the transport beside the
  /// lyrics, and the desktop opens lyrics in the inspector.
  /// The cover beside the controls, in either style.
  bool get _twoPane => playerLandscape(MediaQuery.sizeOf(context));

  bool get _lyricsAutoHideLayout => context.isMornye
      ? !_landscape
      : !widget.embedded &&
            (!_twoPane || ref.read(settingsProvider).landscapeLyricsArtwork);

  bool get _lyricsAutoHideEnabled => ref
      .read(settingsProvider)
      .shouldAutoHideLyricsControls(
        accessibleNavigation: LyricsAccessibility.accessibleNavigationOf(
          context,
        ),
      );

  void _onQueueActivityChanged() {
    if (_currentPage == 1) _scheduleLyricsControlsHide(restart: false);
  }

  bool get _canAutoHideLyricsControls =>
      _lyricsAutoHideLayout &&
      _lyricsAutoHideEnabled &&
      _currentPage == 1 &&
      !(_upNext.currentState?.stage.awake.value ?? false) &&
      !_mixer.open &&
      ref.read(playbackPlayingProvider);

  /// Names what keeps the controls from hiding when lyrics open, so a log
  /// from a device where automatic fullscreen lyrics never starts says why.
  void _logLyricsAutoHideBlockers() {
    // The desktop player has no automatic fullscreen lyrics.
    if (widget.embedded) return;
    final size = MediaQuery.sizeOf(context);
    final blockers = [
      if (!_lyricsAutoHideLayout)
        'layout ${size.width.round()}x${size.height.round()}',
      if (!ref.read(settingsProvider).autoHideLyricsControls) 'setting off',
      if (!ref.read(playbackPlayingProvider)) 'not playing',
      if (LyricsAccessibility.accessibleNavigationOf(context) &&
          !ref.read(settingsProvider).autoHideLyricsControlsWithAccessibility)
        'accessible navigation',
      if (_lyricsPointers.isNotEmpty) 'touch held',
      if (_upNext.currentState?.stage.awake.value ?? false) 'up next open',
      if (_lyricsOptionsOpen) 'lyrics menu open',
      if (_mixer.open) 'mixer open',
      if (_audioOutputOpen) 'audio output menu open',
    ];
    if (blockers.isEmpty) return;
    _logLyricsControlsStatus(
      'Lyrics controls stay visible: ${blockers.join(', ')}',
    );
  }

  void _logLyricsControlsStatus(String status) {
    if (_lastLyricsControlsStatus == status) return;
    _lastLyricsControlsStatus = status;
    _log.i(status);
  }

  void _scheduleLyricsControlsHide({bool restart = true}) {
    if (!_canAutoHideLyricsControls ||
        _lyricsOptionsOpen ||
        _audioOutputOpen ||
        _lyricsControlsHidden ||
        _lyricsPointers.isNotEmpty ||
        !TickerMode.valuesOf(context).enabled) {
      _lyricsIdleTimer?.cancel();
      if (_currentPage == 1 && !_lyricsControlsHidden) {
        _logLyricsAutoHideBlockers();
      }
      return;
    }
    // Viewport and inherited-widget updates are not user activity. Keep an
    // eligible countdown running while system chrome or window metrics change.
    if (!restart && (_lyricsIdleTimer?.isActive ?? false)) return;
    _lyricsIdleTimer?.cancel();
    _lyricsIdleTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      if (!TickerMode.valuesOf(context).enabled) return;
      if (!_canAutoHideLyricsControls) {
        _logLyricsAutoHideBlockers();
        return;
      }
      if (NowPlayingRoute.routeOf(context)?.isCurrent == false) {
        _logLyricsControlsStatus(
          'Lyrics controls stay visible: another route is active',
        );
        _scheduleLyricsControlsHide();
        return;
      }
      setState(() {
        _lyricsControlsHidden = true;
        _lyricsControlsHiddenManually = false;
      });
      _logLyricsControlsStatus('Lyrics controls hidden automatically');
    });
    _logLyricsControlsStatus(
      'Lyrics controls auto-hide timer started: 5 seconds',
    );
  }

  void _endLyricsInteraction(int pointer, {bool cancelled = false}) {
    if (_lyricsPointers.remove(pointer) == null || _lyricsPointers.isNotEmpty) {
      return;
    }
    final compactTouch = _compactPlayerTouched;
    _compactPlayerTouched = false;
    if (!cancelled &&
        !_lyricsPointerMoved &&
        !compactTouch &&
        _lyricsControlsHidden) {
      setState(_showLyricsControls);
    }
    _scheduleLyricsControlsHide();
  }

  bool _onLyricsScroll(ScrollUpdateNotification notification) {
    if (_currentPage != 1 ||
        !_lyricsAutoHideLayout ||
        _mixer.open ||
        notification.dragDetails == null ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta.sign != _lyricsScrollDistance.sign) _lyricsScrollDistance = 0;
    _lyricsScrollDistance += delta;
    if (_lyricsScrollDistance.abs() >= 16) {
      final hidden = _lyricsScrollDistance > 0;
      if (hidden != _lyricsControlsHidden) {
        setState(() {
          _lyricsControlsHidden = hidden;
          _lyricsControlsHiddenManually = hidden;
        });
        _logLyricsControlsStatus(
          'Lyrics controls ${hidden ? 'hidden' : 'shown'} by scrolling',
        );
      }
      _lyricsScrollDistance = 0;
    }
    return false;
  }

  void _showLyricsControls() {
    _lyricsControlsHidden = false;
    _lyricsControlsHiddenManually = false;
  }

  bool get _lyricsImmersive =>
      _currentPage == 1 && _lyricsControlsHidden && _lyricsAutoHideLayout;

  /// Mornye fades the controls in place; Material folds a [collapse] row
  /// away so the lyrics take its room. Mornye folds that row too once an
  /// animated cover fills the screen, and the song's bar takes its room.
  /// Its lyrics run behind the faded row and the [roomBelow] it, to the
  /// edge of the screen.
  Widget _autoHidingLyricsControls(
    Widget child, {
    bool collapse = false,
    double roomBelow = 0,
    bool morphs = false,
  }) {
    // The footer rises with a phone's controls as the player opens.
    if (morphs) {
      child = PlayerMorphPart(
        role: PlayerMorphRole.band,
        // Keep the same parent when rotating with the output picker open.
        child: materialPhoneLayout(context)
            ? RepaintBoundary(child: child)
            : child,
      );
    }
    if (!context.isMornye) {
      return collapse
          ? PlayerLyricsControlsCollapse(hidden: _lyricsImmersive, child: child)
          : PlayerLyricsControlsVisibility(
              hidden: _lyricsImmersive,
              child: child,
            );
    }
    final fading = PlayerLyricsControlsVisibility(
      hidden: _lyricsImmersive,
      child: child,
    );
    return collapse
        ? PlayerLyricsControlsCollapse(
            hidden: _coverFills,
            child: PlayerFooterExtent(
              extent: _lyricsRoomBelow,
              below: roomBelow,
              child: fading,
            ),
          )
        : fading;
  }

  bool get _coverFills => _coverMayFill && _coverControls.hidden;

  void _onCoverControlsChanged() {
    if (mounted) setState(() {});
  }

  void _syncStatusBar(bool hide) {
    if (_statusBarHidden == hide) return;
    _statusBarHidden = hide;
    hide ? AppStatusBar.hold() : AppStatusBar.release();
  }

  Widget _lyricsSection(
    ColorScheme colorScheme, {
    required bool isActive,
    bool showOptions = true,
  }) => PlayerLyricsSection(
    metadata: _trackMetadata,
    seekPreview: _seekPreview,
    colorScheme: colorScheme,
    isActive: isActive,
    options: showOptions && isActive && !_landscape
        ? _autoHidingLyricsControls(_lyricsOptionsButton(colorScheme))
        : null,
    onShareLyrics: _shareLyrics,
  );

  Future<void> _shareLyrics([LyricLine? line]) async {
    if (_sharingLyrics) return;
    final mediaItem = ref.read(currentMediaItemProvider).value;
    if (mediaItem == null) return;
    _sharingLyrics = true;
    try {
      // The menu offers sharing before the lyrics page has read the file, so
      // read it now (including an unresolved document) and wait for parsing.
      if (_trackMetadata.lyrics.isEmpty) {
        await _trackMetadata.load(mediaItem, inspectUnresolvedContentUri: true);
        await _untilMetadataLoaded();
      }
      if (!mounted ||
          ref.read(currentMediaItemProvider).value?.id != mediaItem.id) {
        return;
      }
      if (_trackMetadata.lyrics.isEmpty) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.nowPlayingNoLyrics),
        );
        return;
      }
      await openLyricsShare(
        context,
        mediaItem: mediaItem,
        lyrics: _trackMetadata.lyrics,
        initial: line,
        position: line == null ? _lyricsDrawnPosition() : null,
        offset: Duration(
          milliseconds: ref.read(
            lyricsOffsetMsForSongProvider(songLyricsOffsetKeyOf(mediaItem)),
          ),
        ),
      );
    } finally {
      _sharingLyrics = false;
    }
  }

  /// The position synced lyrics are drawn for, as [SyncedLyricsView] reads
  /// it: the scrub preview, else the audio position plus the display lead
  /// while playing. Null while Mornye shows no line yet (loading, or not
  /// started), so sharing then opens with nothing selected.
  Duration? _lyricsDrawnPosition() {
    final preview = _seekPreview.value;
    if (preview != null) return preview;
    final state = ref.read(playbackStateProvider).value;
    if (state == null) return null;
    final loading =
        state.processingState == AudioProcessingState.loading ||
        state.processingState == AudioProcessingState.buffering;
    if (context.isMornye &&
        (loading || (!state.playing && state.position <= Duration.zero))) {
      return null;
    }
    if (!state.playing ||
        loading ||
        !state.speed.isFinite ||
        state.speed <= 0) {
      return state.position;
    }
    final lead = lyricsDisplayLead(
      displayOf(View.maybeOf(context))?.refreshRate,
    );
    return state.position + lead * state.speed;
  }

  /// Completes once a load already in flight (started elsewhere) finishes.
  Future<void> _untilMetadataLoaded() {
    if (!_trackMetadata.loading) return Future.value();
    final done = Completer<void>();
    void listener() {
      if (_trackMetadata.loading || done.isCompleted) return;
      _trackMetadata.removeListener(listener);
      done.complete();
    }

    _trackMetadata.addListener(listener);
    return done.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => _trackMetadata.removeListener(listener),
    );
  }

  Widget _lyricsOptionsButton(ColorScheme colorScheme) => LyricsOptionsButton(
    metadata: _trackMetadata,
    colorScheme: colorScheme,
    translationOwner: this,
    onOpenChanged: _onLyricsOptionsOpenChanged,
  );

  Widget _transcriptOptionsButton(ColorScheme colorScheme) =>
      TranscriptOptionsButton(
        colorScheme: colorScheme,
        onOpenChanged: _onLyricsOptionsOpenChanged,
      );

  void _onLyricsOptionsOpenChanged(bool open) {
    if (!mounted) return;
    if (open) _lyricsIdleTimer?.cancel();
    setState(() => _lyricsOptionsOpen = open);
    if (!open) _scheduleLyricsControlsHide();
  }

  void _onMixerChanged() {
    if (!mounted) return;
    setState(_mixer.open ? _showLyricsControls : () {});
    _scheduleLyricsControlsHide();
  }

  Future<void> _openExternally(String source) async {
    if (source.isEmpty) return;
    try {
      await openFile(source);
    } catch (e) {
      if (!mounted) return;
      showCannotOpenFileSnackBar(context, e);
    }
  }

  Future<void> _showTrackNavigationMenu(
    BuildContext titleContext,
    MediaItem mediaItem,
  ) async {
    // An episode's title opens its show, a book file's its book.
    switch (mediaKindOf(mediaItem)) {
      case MediaKind.episode:
        return openPlayerShow(titleContext, ref, mediaItem);
      case MediaKind.book:
        return openPlayerBook(titleContext, ref, mediaItem);
      case MediaKind.radio:
        return;
      case MediaKind.song:
        break;
    }
    final action = await showMornyeContextMenu<String>(
      context: titleContext,
      preferAbove: true,
      maxWidth: 280,
      builder: (_) => MornyePlayerNavigationMenu(mediaItem: mediaItem),
    );
    if (!mounted) return;
    if (action == 'album') {
      await _goToCurrentAlbum(
        mediaItem: mediaItem,
        source: mediaItem.extras?['source']?.toString() ?? '',
      );
    } else if (action == 'artist') {
      await _goToCurrentArtist(mediaItem);
    }
  }

  Future<void> _goToCurrentArtist(MediaItem mediaItem) =>
      openPlayingArtist(context, ref, mediaItem);

  Future<void> _showMoreActions({
    required BuildContext context,
    required MediaItem mediaItem,
    required String source,
    required ColorScheme colorScheme,
    Rect? anchor,
    Offset? at,
  }) async {
    final controller = ref.read(musicPlayerControllerProvider);
    final sleepTimerSubtitle = _sleepTimerSubtitle(context, controller);
    final settings = ref.read(settingsProvider);
    final volumeShown = settings.playerShowVolume;
    final kind = mediaKindOf(mediaItem);
    final tempoSubtitle = kind.isSpoken
        ? spokenTempoSummary(context.l10n, support: playbackTempoSupport.value)
        : playbackTempoSettingsSummary(
            context.l10n,
            settings,
            support: playbackTempoSupport.value,
            own: ref.read(playerSongTempoProvider),
          );
    final linkClient = ref.read(linkPhoneClientProvider);
    // Only songs move between paired devices.
    final transfer = kind.isSong
        ? await linkTransferSongsOfPlaying(
            ref,
            mediaId: mediaItem.id,
            source: source,
          )
        : null;
    if (!mounted || !context.mounted) return;
    // The Loved row names what a tap does, so it waits for the song's
    // identity, which the page has usually resolved already.
    var loved = false;
    if (kind.isSong) {
      try {
        final track = await ref.read(
          playerCollectionTrackProvider(mediaItem).future,
        );
        if (!mounted || !context.mounted) return;
        loved = ref.read(libraryCollectionsProvider).isLoved(track);
      } catch (_) {
        // The row offers Add, and picking it reports the error.
        if (!mounted || !context.mounted) return;
      }
    }
    final sendToDesktop =
        transfer == null || transfer.phone.isEmpty || linkClient == null
        ? null
        : linkDesktopName(linkClient);
    final saveToPhone = transfer?.desktop.isNotEmpty ?? false;
    Future<void> run(String? action) => _runMoreAction(
      context,
      action,
      mediaItem: mediaItem,
      source: source,
      colorScheme: colorScheme,
      transfer: transfer,
    );
    if (!widget.embedded && materialRefreshedLayout(context)) {
      final cover = _currentPage != 0
          ? _compactArtworkKey
          : _expandedArtworkKey;
      await showSongMenu(
        context,
        at: at,
        from: cover.currentContext,
        lifts: cover.currentContext != null,
        menu: (sheet, sheetRef) {
          final settings = sheetRef.watch(settingsProvider);
          // Both change on a page of this sheet or behind it.
          final sleepTimerSubtitle = _sleepTimerSubtitle(sheet, controller);
          final tempoSubtitle = kind.isSpoken
              ? spokenTempoSummary(
                  sheet.l10n,
                  support: playbackTempoSupport.value,
                )
              : playbackTempoSettingsSummary(
                  sheet.l10n,
                  settings,
                  support: playbackTempoSupport.value,
                  own: sheetRef.watch(playerSongTempoProvider),
                );
          final rows = kind.isSong
              ? _songMoreRows(
                  sheet,
                  mediaItem,
                  source: source,
                  loved: watchPlayerItemLoved(sheetRef, mediaItem),
                  sendToDesktop: sendToDesktop,
                  sendIcon: linkClient == null
                      ? null
                      : linkSendToHostIcon(linkClient),
                  saveToPhone: saveToPhone,
                  sleepTimerSubtitle: sleepTimerSubtitle,
                  tempoSubtitle: tempoSubtitle,
                  volumeShown: settings.playerShowVolume,
                )
              : _kindMoreActions(
                  sheet,
                  mediaItem,
                  kind,
                  sleepTimerSubtitle: sleepTimerSubtitle,
                  tempoSubtitle: tempoSubtitle,
                  volumeShown: settings.playerShowVolume,
                  menuRef: sheetRef,
                );
          return SongMenu(
            subject: MenuSubject(
              title: mediaItem.title,
              subtitle: playerSubtitle(sheet, sheetRef, mediaItem),
              art: mediaItem.artUri?.toString(),
              icon: kind.isLive ? Icons.radio : Icons.music_note,
            ),
            groups: [
              for (final group in rows)
                [
                  for (final row in group)
                    _menuMoreAction(sheet, sheetRef, row, run),
                ],
            ],
          );
        },
      );
      return;
    }
    final action = context.isMornye
        ? await showMornyeContextMenu<String>(
            context: context,
            anchor: anchor,
            preferAbove: true,
            maxWidth: 280,
            builder: (_) => MornyePlayerActionsSheet(
              mediaItem: mediaItem,
              sleepTimerSubtitle: sleepTimerSubtitle,
              tempoSubtitle: tempoSubtitle,
              volumeShown: volumeShown,
              sendToDesktop: sendToDesktop,
              sendToPhoneHost: linkClient?.server.isPhone ?? false,
              saveToPhone: saveToPhone,
            ),
          )
        : await showAppBottomSheet<String>(
            context: context,
            useRootNavigator: true,
            backgroundColor: colorScheme.surfaceContainerHigh,
            title: mediaItem.title,
            subtitle: playerSubtitle(context, ref, mediaItem, listen: false),
            maxHeightFactor: 0.85,
            // The list scrolls under its fixed title on a short screen.
            builder: (sheetContext) {
              final groups = kind.isSong
                  ? _songMoreRows(
                      sheetContext,
                      mediaItem,
                      source: source,
                      loved: loved,
                      sendToDesktop: linkClient == null ? null : sendToDesktop,
                      sendIcon: linkClient == null
                          ? null
                          : linkSendToHostIcon(linkClient),
                      saveToPhone: saveToPhone,
                      sleepTimerSubtitle: sleepTimerSubtitle,
                      tempoSubtitle: tempoSubtitle,
                      volumeShown: volumeShown,
                    )
                  : _kindMoreActions(
                      sheetContext,
                      mediaItem,
                      kind,
                      sleepTimerSubtitle: sleepTimerSubtitle,
                      tempoSubtitle: tempoSubtitle,
                      volumeShown: volumeShown,
                    );
              void pick(String value) => Navigator.of(sheetContext).pop(value);
              return SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: _flatMoreRows(groups, pick, songs: kind.isSong),
              );
            },
          );
    await run(action);
  }

  /// What a row of the player's menu does, by its name.
  Future<void> _runMoreAction(
    BuildContext context,
    String? action, {
    required MediaItem mediaItem,
    required String source,
    required ColorScheme colorScheme,
    required ({List<LinkOfflineSong> desktop, List<UnifiedLibraryItem> phone})?
    transfer,
  }) async {
    if (!mounted || !context.mounted) return;
    switch (action) {
      case 'stationFavorite':
        await togglePlayerStationFavorite(context, ref, mediaItem);
        break;
      case 'chapters':
        await showPlayerChaptersSheet(context);
        break;
      case 'bookmark':
        await addPlayerBookmark(context, ref, mediaItem);
        break;
      case 'markPlayed':
        await markPlayerEpisodePlayed(context, ref, mediaItem);
        break;
      case 'show':
        await openPlayerShow(context, ref, mediaItem);
        break;
      case 'book':
        openPlayerBook(context, ref, mediaItem);
        break;
      case 'favorite':
        await togglePlayerItemLoved(this.context, ref, mediaItem);
        break;
      case 'playlist':
        await addPlayerItemToPlaylist(this.context, ref, mediaItem);
        break;
      case 'artist':
        await _goToCurrentArtist(mediaItem);
        break;
      case 'share':
        await showSongShare(
          context,
          title: mediaItem.title,
          artist: mediaItem.artist ?? '',
        );
        break;
      case 'album':
        await _goToCurrentAlbum(mediaItem: mediaItem, source: source);
        break;
      case 'shareLyrics':
        await _shareLyrics();
        break;
      case 'linkSend':
        if (transfer != null) {
          await linkSendSongsToDesktop(context, ref, transfer.phone);
        }
        break;
      case 'linkSave':
        if (transfer != null) {
          linkSaveSongsToPhone(context, ref, transfer.desktop);
        }
        break;
      case 'networkOffline':
        await savePlayingNetworkOffline(context, ref, mediaItem);
        break;
      case 'details':
        await showPlayerDetailsSheet(
          context,
          colorScheme,
          metadata: _trackMetadata,
          mediaItem: ref.read(currentMediaItemProvider).value,
        );
        break;
      case 'viewCover':
        await openPlayingCoverViewer(context, mediaItem);
        break;
      case 'queue':
        _showQueueSheet(context, colorScheme);
        break;
      case 'sleepTimer':
        await _showSleepTimerSheet(
          context,
          ref.read(musicPlayerControllerProvider),
          colorScheme,
        );
        break;
      case 'equalizer':
        await pushPage<void>(context, (_) => const EqualizerScreen());
        break;
      case 'tempo':
        await showPlaybackTempoSheet(context);
        break;
      case 'gain':
        await showPlaybackGainSheet(context);
        break;
      case 'design':
        await _openLooks();
        break;
      case 'volume':
        ref
            .read(settingsProvider.notifier)
            .setPlayerShowVolume(!ref.read(settingsProvider).playerShowVolume);
        break;
      case 'external':
        await _openExternally(source);
        break;
    }
  }

  /// The Material player menu of a song, in runs by kind: the song, ways to
  /// view it, moving it between devices, playback tools, another app.
  List<List<_MoreRow>> _songMoreRows(
    BuildContext sheetContext,
    MediaItem mediaItem, {
    required String source,
    required bool loved,
    required String? sendToDesktop,
    required IconData? sendIcon,
    required bool saveToPhone,
    required String? sleepTimerSubtitle,
    required String? tempoSubtitle,
    required bool volumeShown,
  }) {
    final l10n = sheetContext.l10n;
    return [
      [
        // Both act at once or open a sheet: no page arrow.
        _MoreRow(
          'favorite',
          loved ? Icons.favorite : Icons.favorite_border,
          loved ? l10n.trackOptionRemoveFromLoved : l10n.trackOptionAddToLoved,
          iconColor: loved ? Theme.of(sheetContext).colorScheme.error : null,
          arrow: false,
        ),
        _MoreRow(
          'playlist',
          Icons.playlist_add,
          l10n.collectionAddToPlaylist,
          arrow: false,
        ),
        if ((mediaItem.album ?? '').trim().isNotEmpty)
          _MoreRow('album', Icons.album_outlined, l10n.homeGoToAlbum),
        _MoreRow('share', Icons.share_outlined, l10n.trackMetadataShare),
      ],
      [
        _MoreRow('details', Icons.info_outline, l10n.nowPlayingDetails),
        if (mediaItem.artUri != null)
          _MoreRow('viewCover', Icons.image_outlined, l10n.coverViewerOpen),
        _MoreRow(
          'shareLyrics',
          Icons.format_quote_outlined,
          l10n.lyricsShareTitle,
        ),
      ],
      [
        // Each acts at once and opens nothing: no page arrow.
        if ((sendToDesktop, sendIcon) case (final name?, final icon?))
          _MoreRow(
            'linkSend',
            icon,
            l10n.linkSendToDesktop(name),
            arrow: false,
          ),
        if (saveToPhone)
          _MoreRow(
            'linkSave',
            Icons.phone_android,
            l10n.linkSaveToPhone,
            arrow: false,
          ),
        if (!saveToPhone && canSaveNetworkOfflineSource(source))
          _MoreRow(
            'networkOffline',
            Icons.download_for_offline_outlined,
            l10n.offlineSave,
            arrow: false,
          ),
      ],
      _playbackMoreRows(
        l10n,
        sleepTimerSubtitle: sleepTimerSubtitle,
        tempo: (l10n.playbackTempoTitle, tempoSubtitle),
        volumeShown: volumeShown,
        design: !widget.embedded && !context.isMornye && !isAndroidTv,
      ),
      [
        _MoreRow(
          'external',
          Icons.open_in_new,
          l10n.nowPlayingOpenInExternalPlayer,
          trailing: AppIcon(
            Icons.open_in_new,
            size: 18,
            color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ];
  }

  /// The Material player menu of a station, episode or audiobook file: its
  /// own actions, then the playback ones that apply to it.
  List<List<_MoreRow>> _kindMoreActions(
    BuildContext sheetContext,
    MediaItem mediaItem,
    MediaKind kind, {
    required String? sleepTimerSubtitle,
    required String? tempoSubtitle,
    required bool volumeShown,
    WidgetRef? menuRef,
  }) {
    final l10n = sheetContext.l10n;
    final saved =
        kind.isLive &&
        switch (playerStationFavoriteProvider(
          mediaCollectionOf(mediaItem) ?? mediaItem.id,
        )) {
          final favorite => menuRef?.watch(favorite) ?? ref.read(favorite),
        };
    return [
      [
        if (kind.isLive)
          _MoreRow(
            'stationFavorite',
            saved ? Icons.favorite : Icons.favorite_border,
            saved ? l10n.playerStationRemove : l10n.playerStationAdd,
            arrow: false,
          ),
        if (kind == MediaKind.book) ...[
          _MoreRow(
            'bookmark',
            Icons.bookmark_outline,
            l10n.playerAddBookmark,
            arrow: false,
          ),
          _MoreRow('book', Icons.menu_book, l10n.playerGoToBook),
        ],
        // The song menu has room for it beside the others.
        if (kind.isSpoken &&
            !widget.embedded &&
            materialRefreshedLayout(context) &&
            ref.read(playerChaptersProvider).isNotEmpty)
          _MoreRow('chapters', Icons.format_list_numbered, l10n.playerChapters),
        if (kind == MediaKind.episode) ...[
          _MoreRow(
            'markPlayed',
            Icons.check_circle_outline,
            l10n.playerMarkPlayed,
            arrow: false,
          ),
          _MoreRow('show', Icons.podcasts, l10n.playerGoToShow),
        ],
      ],
      _playbackMoreRows(
        l10n,
        sleepTimerSubtitle: sleepTimerSubtitle,
        tempo: kind.isSpoken ? (l10n.playbackTempoSpeed, tempoSubtitle) : null,
        volumeShown: volumeShown,
      ),
    ];
  }

  /// Sleep timer, equalizer, the [tempo] row's title and value when it
  /// applies, the gain, the volume row's switch, and the player's [design].
  List<_MoreRow> _playbackMoreRows(
    AppLocalizations l10n, {
    required String? sleepTimerSubtitle,
    required (String, String?)? tempo,
    required bool volumeShown,
    bool design = false,
  }) => [
    // A phone's header has no button for it.
    if (!widget.embedded && materialPhonePlayer(context))
      _MoreRow('queue', Icons.queue_music, l10n.nowPlayingUpNext),
    if (ref.read(sleepTimerAvailableProvider))
      _MoreRow(
        'sleepTimer',
        Icons.bedtime_outlined,
        l10n.nowPlayingSleepTimer,
        subtitle: sleepTimerSubtitle,
      ),
    _MoreRow('equalizer', Icons.equalizer, l10n.equalizerTitle),
    if (tempo case (final title, final value))
      _MoreRow('tempo', Icons.speed, title, subtitle: value),
    _MoreRow(
      'gain',
      Icons.trending_up,
      l10n.playbackGainTitle,
      subtitle: playbackGainSummary(
        l10n,
        ref.read(settingsProvider),
        own: ref.read(playerOwnGainProvider),
      ),
    ),
    // A player of one's own has its volume bar among its parts.
    if (!design || ref.read(shownPlayerLookProvider) == null)
      _MoreRow(
        'volume',
        volumeShown ? Icons.volume_off_outlined : Icons.volume_up_outlined,
        volumeShown ? l10n.nowPlayingHideVolume : l10n.nowPlayingShowVolume,
        arrow: false,
      ),
    if (design)
      _MoreRow('design', Icons.palette_outlined, l10n.playerLookDesign),
  ];

  /// [row] in its place on a song menu, with what it is set to.
  ContextMenuAction _menuMoreAction(
    BuildContext sheet,
    WidgetRef ref,
    _MoreRow row,
    Future<void> Function(String action) run,
  ) {
    final l10n = sheet.l10n;
    final off = l10n.audioInfoOff;
    final (MenuKind? kind, String? value) = switch (row.value) {
      'favorite' || 'stationFavorite' => (MenuKind.love, null),
      'playlist' => (MenuKind.addToPlaylist, null),
      'share' => (MenuKind.share, null),
      'shareLyrics' => (MenuKind.shareLyrics, null),
      'linkSend' || 'linkSave' => (MenuKind.send, null),
      'bookmark' => (MenuKind.bookmark, null),
      'chapters' => (MenuKind.chapters, null),
      'markPlayed' => (MenuKind.markPlayed, null),
      'book' || 'show' => (MenuKind.openShow, null),
      'queue' => (
        MenuKind.value,
        // The songs still to come, as Up next counts them.
        l10n.tracksCount(
          (ref.watch(playQueueProvider).value ?? const [])
              .skip(ref.watch(currentQueueIndexProvider) + 1)
              .length,
        ),
      ),
      'sleepTimer' => (MenuKind.hostedValue, row.subtitle ?? off),
      'equalizer' => (
        MenuKind.value,
        ref.watch(equalizerProvider.select((eq) => eq.settings.enabled))
            ? l10n.audioInfoOn
            : off,
      ),
      'tempo' => (
        MenuKind.hostedValue,
        row.subtitle ?? playbackSpeedLabel(l10n, 1),
      ),
      'gain' => (
        MenuKind.hostedValue,
        playbackGainSummary(
              l10n,
              ref.watch(settingsProvider),
              own: ref.watch(playerOwnGainProvider),
            ) ??
            playbackGainLabel(l10n, 0),
      ),
      'details' => (MenuKind.asks, null),
      'design' => (
        MenuKind.value,
        l10n.lookName(ref.watch(playerLooksProvider).look),
      ),
      _ => (null, null),
    };
    return ContextMenuAction(
      icon: row.icon,
      label: row.title,
      kind: kind,
      // Their sheets are pages of the menu too.
      hosted: row.value == 'chapters' || row.value == 'share' ? true : null,
      value: value ?? row.subtitle,
      // The heart fills in place.
      stays: kind == MenuKind.love,
      checked: kind == MenuKind.love && row.icon == Icons.favorite,
      onSelected: () => run(row.value),
    );
  }

  /// The larger screens' menu: one group in the order it always had, with
  /// Share beside Share lyrics.
  Widget _flatMoreRows(
    List<List<_MoreRow>> groups,
    ValueChanged<String> pick, {
    required bool songs,
  }) {
    final rows = [for (final group in groups) ...group];
    if (songs) {
      final share = rows.removeAt(
        rows.indexWhere((row) => row.value == 'share'),
      );
      rows.insert(rows.indexWhere((row) => row.value == 'shareLyrics'), share);
    }
    return SettingsGroup(
      children: [
        for (final (index, row) in rows.indexed)
          SettingsItem(
            icon: row.icon,
            iconColor: row.iconColor,
            title: row.title,
            subtitle: row.subtitle,
            trailing:
                row.trailing ?? (row.arrow ? null : const SizedBox.shrink()),
            showDivider: index < rows.length - 1,
            onTap: () => pick(row.value),
          ),
      ],
    );
  }

  /// When a running sleep timer stops playback, or null without one.
  String? _sleepTimerSubtitle(
    BuildContext context,
    MusicPlayerController controller,
  ) => playerSleepTimerSubtitle(
    context,
    controller,
    kind: ref.read(playerMediaKindProvider),
  );

  /// The sleep timer choices that fit what plays.
  Future<void> _showSleepTimerSheet(
    BuildContext context,
    MusicPlayerController controller,
    ColorScheme colorScheme,
  ) => showPlayerSleepTimerSheet(
    context,
    controller,
    colorScheme,
    kind: ref.read(playerMediaKindProvider),
    chapters: ref.read(playerChaptersProvider).isNotEmpty,
  );

  Future<void> _goToCurrentAlbum({
    required MediaItem mediaItem,
    required String source,
  }) => openPlayingAlbum(context, ref, mediaItem: mediaItem, source: source);

  /// Opens Up Next. The Material sheet captures the theme of [context], the
  /// player's artwork scope.
  void _showQueueSheet(BuildContext context, ColorScheme colorScheme) {
    if (_toggleInspector(2)) return;
    if (context.isMornye) {
      _setMornyePage(2);
      return;
    }
    if (_upNext.currentState?.open() ?? false) return;
    if (_queueSheetShowing) return;
    _queueSheetShowing = true;
    showPlayerQueueSheet(
      context,
      colorScheme,
      menuHeader: !widget.embedded && materialPhonePlayer(context),
    ).whenComplete(() => _queueSheetShowing = false);
  }
}
