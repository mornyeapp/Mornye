import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show pushViaPreferredNavigator;
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/animation_choice.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart'
    show calmAnimationsProvider;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/screens/lyrics_share_screen.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/services/playback_deck.dart' show playbackTempoSupport;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart' show CoverSourceColorBuilder;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart'
    show toggleDesktopMiniPlayer;
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/playing_song_file_actions.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/mini_player_glyph.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_moving_backdrop.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/no_scrollbars.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_collection_actions.dart';
import 'package:mornye/widgets/player_details_sheet.dart';
import 'package:mornye/widgets/player_hold.dart';
import 'package:mornye/widgets/player_kinds/player_kind_actions.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_page.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/player_next_artwork_prewarmer.dart';
import 'package:mornye/widgets/playback_source_label.dart';
import 'package:mornye/widgets/playback_gain_sheet.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/sleep_timer/desk/page_sleep_timer.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_timer_host.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_mixer/mixer_stage.dart';
import 'package:mornye/widgets/song_share_sheet.dart';

/// Now Playing covers the desktop window: cover, title and transport on the
/// leading side, lyrics or Up Next ([desktopInspectorPanel]) on the trailing
/// side, the volume at the top and the panel toggles at the bottom. With no
/// panel chosen, Material rests on the panel last shown (Up Next at first,
/// lyrics only while the song has them) until Up Next is hidden, and
/// Mornye's cover column stands alone in the middle. A Material window too
/// small for both panes shows one at a time. Close or Escape return to the
/// shell ([desktopNowPlayingOpen]).
class DesktopNowPlaying extends ConsumerStatefulWidget {
  const DesktopNowPlaying({super.key, this.metadataControllerFactory})
    : picture = null;

  /// As [NowPlayingScreen.picture].
  const DesktopNowPlaying.picture({
    super.key,
    required PlayerMetadataController metadata,
  }) : picture = metadata,
       metadataControllerFactory = null;

  final PlayerMetadataController? picture;
  final PlayerMetadataController Function()? metadataControllerFactory;

  static const _controlsStart = 20.0;
  static double _volumeEnd(bool mornye) => mornye ? 8.5 : 20;
  static double _volumeWidth(bool mornye) => mornye ? 179 : 260;

  /// Center the floating controls until they would overlap the volume.
  /// At the smallest sizes, fit them between the two player controls.
  static EdgeInsetsDirectional windowControlInsets(
    BuildContext context,
    double width,
  ) {
    final mornye = context.isMornye;
    final start = _controlsStart + (mornye ? 75 : 48);
    final end = _volumeEnd(mornye) + _volumeWidth(mornye);
    final remaining = MediaQuery.sizeOf(context).width - width - end;
    return EdgeInsetsDirectional.only(
      start: remaining.clamp(start, end),
      end: end,
    );
  }

  /// Forgets the panel last shown, for tests.
  @visibleForTesting
  static void debugResetRestingPanel() {
    _restingPanel.value = DesktopInspectorPanel.upNext;
    _upNextHidden.value = false;
    _previousPanel = desktopInspectorPanel.value;
    desktopShownPanel.value = null;
  }

  @override
  ConsumerState<DesktopNowPlaying> createState() => _DesktopNowPlayingState();
}

/// The panel a Material page rests on while none is chosen: the one last
/// shown, or Up next once the lyrics were hidden.
final _restingPanel = ValueNotifier(DesktopInspectorPanel.upNext);
DesktopInspectorPanel? _previousPanel;
bool _restingPanelBound = false;

/// Whether the person hid the Up Next a Material page rests on. It stays
/// hidden for the run until Up Next opens again; lyrics give it back.
final _upNextHidden = ValueNotifier(false);

/// Whether the open page rests on a panel while none is chosen: Material in
/// a window that holds both panes.
bool _pageRests = false;

void _bindRestingPanel() {
  if (_restingPanelBound) return;
  _restingPanelBound = true;
  _previousPanel = desktopInspectorPanel.value;
  if (_previousPanel case final panel?
      when panel != DesktopInspectorPanel.player) {
    _restingPanel.value = panel;
  }
  desktopInspectorPanel.addListener(_followInspectorPanel);
}

/// The panel open Now Playing shows beside its player, chosen or rested on;
/// null while it shows none.
final desktopShownPanel = ValueNotifier<DesktopInspectorPanel?>(null);

/// The panel on screen: open Now Playing's, otherwise the inspector's.
DesktopInspectorPanel? desktopPanelOnScreen() => desktopNowPlayingOpen.value
    ? desktopShownPanel.value
    : desktopInspectorPanel.value;

/// Shows or hides [panel] as its button does, against what is on screen.
void toggleDesktopPanel(DesktopInspectorPanel panel) {
  if (!desktopNowPlayingOpen.value) {
    toggleDesktopInspector(panel);
  } else if (panel == DesktopInspectorPanel.lyrics) {
    _toggleLyrics(desktopShownPanel.value);
  } else {
    _toggleUpNext(desktopShownPanel.value);
  }
}

/// Up Next on the page hides as it shows. A chosen one closes the inspector
/// as it always did; a resting one hides and returns on the page alone.
void _toggleUpNext(DesktopInspectorPanel? shown) {
  final chosen = desktopInspectorPanel.value;
  if (shown == DesktopInspectorPanel.upNext) {
    if (chosen == DesktopInspectorPanel.upNext) {
      desktopInspectorPanel.value = null;
    }
    if (_pageRests) _upNextHidden.value = true;
  } else if (_pageRests && chosen == null && _upNextHidden.value) {
    _upNextHidden.value = false;
  } else {
    toggleDesktopInspector(DesktopInspectorPanel.upNext);
  }
}

/// Lyrics the page rests on hide as chosen ones do, leaving the stored
/// choice alone.
void _toggleLyrics(DesktopInspectorPanel? shown) {
  if (shown == DesktopInspectorPanel.lyrics &&
      desktopInspectorPanel.value == null) {
    _restingPanel.value = DesktopInspectorPanel.upNext;
  } else {
    toggleDesktopInspector(DesktopInspectorPanel.lyrics);
  }
}

void _followInspectorPanel() {
  final panel = desktopInspectorPanel.value;
  final hidLyrics =
      panel == null && _previousPanel == DesktopInspectorPanel.lyrics;
  _previousPanel = panel;
  if (panel == DesktopInspectorPanel.upNext) _upNextHidden.value = false;
  if (panel == DesktopInspectorPanel.player) return;
  if (panel != null) {
    _restingPanel.value = panel;
  } else if (hidLyrics &&
      (desktopNowPlayingOpen.value || !desktopWindowFullScreen.value)) {
    // Closing the page in full screen drops the lyrics with it; only that
    // keeps them for the next opening.
    _restingPanel.value = DesktopInspectorPanel.upNext;
  }
}

class _DesktopNowPlayingState extends ConsumerState<DesktopNowPlaying> {
  late final _metadata =
      widget.picture ??
      widget.metadataControllerFactory?.call() ??
      PlayerMetadataController();
  bool get _isPicture => widget.picture != null;
  final _seekPreview = PlaybackSeekPreview();
  ProviderSubscription<AsyncValue<MediaItem?>>? _mediaItemSub;
  late final LyricsTranslationController _lyricsTranslation;

  /// The panel on the trailing side, kept while it animates closed.
  DesktopInspectorPanel? _lastPanel;

  /// The panel motion's value on its last frame, from 0 closed to 1 open.
  double? _panelProgress;

  _PlayerColumn? _column;

  /// Whether the song may have lyrics: true until its lyrics have loaded
  /// empty, so a page resting on lyrics does not leave them while they load.
  final _songMayHaveLyrics = ValueNotifier(true);

  /// Whether the running sleep timer's pill stands beside the buttons.
  final _sleepPillUp = ValueNotifier(false);

  /// The chosen panel and what the resting panel depends on.
  late final _panelChanges = Listenable.merge([
    desktopInspectorPanel,
    _restingPanel,
    _upNextHidden,
    _songMayHaveLyrics,
  ]);

  void _lyricsChanged() =>
      _songMayHaveLyrics.value = _metadata.loading || !_metadata.lyrics.isEmpty;

  /// The panel a Material page rests on while none is chosen, if its window
  /// holds both panes.
  DesktopInspectorPanel? _restingFor(
    BuildContext context,
    MediaItem? mediaItem,
  ) {
    if (context.isMornye) return null;
    if (_restingPanel.value == DesktopInspectorPanel.lyrics &&
        mediaKindOf(mediaItem).isSong &&
        _songMayHaveLyrics.value) {
      return DesktopInspectorPanel.lyrics;
    }
    return _upNextHidden.value ? null : DesktopInspectorPanel.upNext;
  }

  /// The panel on show in a window of [window]: the chosen one, or the
  /// resting one while both panes fit.
  DesktopInspectorPanel? _shownPanel(
    BuildContext context,
    MediaItem? mediaItem,
    Size window,
  ) =>
      desktopInspectorPanel.value ??
      (_holdsBothPanes(window) ? _restingFor(context, mediaItem) : null);

  /// Tells the shortcuts and the local player API which panel shows, after
  /// the frame that lays it out.
  void _publishShown(DesktopInspectorPanel? panel) {
    if (_isPicture) return;
    _shownToPublish = panel;
    if (_publishing || desktopShownPanel.value == panel) return;
    _publishing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _publishing = false;
      if (mounted) desktopShownPanel.value = _shownToPublish;
    });
  }

  DesktopInspectorPanel? _shownToPublish;
  bool _publishing = false;

  /// Shown over the cover, or under the lyrics where they have the page to
  /// themselves.
  final _mixer = SongMixerController();

  @override
  void initState() {
    super.initState();
    _bindRestingPanel();
    _metadata.addListener(_lyricsChanged);
    _lyricsTranslation = ref.read(lyricsTranslationProvider.notifier);
    _mediaItemSub = ref.listenManual<AsyncValue<MediaItem?>>(
      currentMediaItemProvider,
      (previous, next) {
        if (previous?.value?.id != next.value?.id) {
          // Even the same item returning in one frame needs a fresh slider.
          _column = null;
          _seekPreview.reset();
        }
        if (previous?.value?.id == next.value?.id && previous != null) return;
        if (_isPicture) return;
        // A station or talk has no tags, lyrics or format to read.
        final item = next.value;
        unawaited(
          _metadata.load(
            mediaKindOf(item).isSong ? item : null,
            inspectUnresolvedContentUri: true,
          ),
        );
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _mediaItemSub?.close();
    _lyricsTranslation.cancel(owner: this);
    _metadata.removeListener(_lyricsChanged);
    _songMayHaveLyrics.dispose();
    _sleepPillUp.dispose();
    _seekPreview.dispose();
    _mixer.dispose();
    if (!_isPicture) {
      _metadata.dispose();
      desktopShownPanel.value = null;
      _pageRests = false;
    }
    super.dispose();
  }

  /// Centers the top buttons on the traffic lights' row.
  static double _controlsTop(BuildContext context) =>
      (desktopTitleBarHeightFor(context) - 36) / 2;

  /// Where a control starts at an end of the row: [edge] from the window's
  /// edge, or past the window buttons where they take [room].
  static double _besideWindowButtons(double room, double edge) =>
      room > 0 ? room + 8 : edge;

  static double _volumeEnd(BuildContext context) => _besideWindowButtons(
    DesktopWindowButtonRoom.trailingOf(context),
    DesktopNowPlaying._volumeEnd(context.isMornye),
  );

  /// The volume's width: what a narrow window leaves of it beside the close
  /// button, or 0 where the slider would be too short to set.
  static double _volumeWidth(BuildContext context) {
    final mornye = context.isMornye;
    final start =
        (desktopTitleBarInContentFor(context)
            ? desktopWindowControlsWidthFor(context) + 23
            : _besideWindowButtons(
                DesktopWindowButtonRoom.leadingOf(context),
                DesktopNowPlaying._controlsStart,
              )) +
        (mornye ? 75 : 48);
    final room =
        MediaQuery.sizeOf(context).width - start - 12 - _volumeEnd(context);
    return room < (mornye ? 120 : 190)
        ? 0
        : math.min(room, DesktopNowPlaying._volumeWidth(mornye));
  }

  static Widget _closeButton(BuildContext context, bool mornye) => _RoundButton(
    key: const ValueKey('desktop-now-playing-close'),
    tooltip: desktopTooltip(
      context,
      MaterialLocalizations.of(context).closeButtonTooltip,
      DesktopCommand.dismiss,
    ),
    icon: mornye ? CupertinoIcons.xmark : Icons.close,
    onPressed: closeDesktopNowPlaying,
  );

  /// The mixer belongs to the lyrics and leaves with them.
  void _mixerFollows(DesktopInspectorPanel? panel) {
    if (panel == DesktopInspectorPanel.lyrics || !_mixer.open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _mixer.close());
  }

  @override
  Widget build(BuildContext context) =>
      SongMixerScope(controller: _mixer, child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    final mediaItem =
        ref.watch(currentMediaItemProvider).value ??
        (_isPicture ? lookSampleSong(context) : null);
    if (context.isMornye) {
      final player = _buildPlayer(context, mediaItem);
      if (!desktopTitleBarColorFollowed) return player;
      // The top of the window takes the color the page's gradient starts on.
      return CoverSourceColorBuilder(
        imageSource: mediaItem?.artUri?.toString(),
        keepsLast: true,
        builder: (context, sourceColor) => DesktopTitleBarColor(
          layer: 2,
          color: mornyePlayerGradient(
            sourceColor,
            fullBleed: false,
          ).colors.first,
          child: player,
        ),
      );
    }
    // Material takes the track's artwork scheme. Providers are read above,
    // so the scoped builder reads none. The scheme swaps in one step and
    // only the page background moves, as on the phone player.
    final look = _isPicture || mediaItem == null
        ? null
        : watchShownLook(context, ref);
    final app = Theme.of(context).colorScheme;
    return PlayerArtworkTheme(
      artUri: mediaItem?.artUri?.toString(),
      fadesSurfaceOnly: true,
      child: Builder(
        builder: (context) => look != null
            ? _ownPlayer(context, mediaItem!, look, app)
            : _isPicture
            ? _buildPlayer(context, mediaItem)
            : DesktopTitleBarColor(
                layer: 2,
                color: Theme.of(context).colorScheme.surface,
                child: _buildPlayer(context, mediaItem),
              ),
      ),
    );
  }

  /// The player people put together. It fills the window, and moves aside
  /// for the lyrics and Up Next once they are asked for.
  Widget _ownPlayer(
    BuildContext context,
    MediaItem mediaItem,
    PlayerLook look,
    ColorScheme app,
  ) {
    _pageRests = false;
    return LookThemed(
      look: look,
      app: app,
      builder: (context, cover) {
        final colorScheme = Theme.of(context).colorScheme;
        return DesktopTitleBarColor(
          layer: 2,
          color: colorScheme.surface,
          child: Material(
            color: colorScheme.surface,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const PlayerNextArtworkPrewarmer(),
                ListenableBuilder(
                  listenable: Listenable.merge([
                    desktopInspectorPanel,
                    desktopWindowFullScreen,
                  ]),
                  builder: (context, _) => _ownLayout(
                    context,
                    mediaItem,
                    look,
                    cover,
                    switch (desktopInspectorPanel.value) {
                      DesktopInspectorPanel.player => null,
                      final panel => panel,
                    },
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: desktopTitleBarHeightFor(context),
                  child: const DesktopWindowDragArea(),
                ),
                PositionedDirectional(
                  bottom: 20,
                  end: 20,
                  child: PageSleepTimer(
                    pillUp: _sleepPillUp,
                    above: false,
                    artUri: mediaItem.artUri?.toString(),
                    controls: const SizedBox(height: 40),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The least width a put-together player keeps beside a panel.
  static const _ownPlayerWidth = 560.0;

  Widget _ownLayout(
    BuildContext context,
    MediaItem mediaItem,
    PlayerLook look,
    ColorScheme cover,
    DesktopInspectorPanel? panel,
  ) {
    if (panel != null) _lastPanel = panel;
    _publishShown(panel);
    _mixerFollows(panel);
    final colorScheme = Theme.of(context).colorScheme;
    final motion = panel != null
        ? desktopInspectorMotion(context)
        : AppMotionSpec(
            MotionPace.duration(const Duration(milliseconds: 220)),
            Easing.standardAccelerate,
          );
    final panels = _panels(
      context,
      colorScheme,
      _panelProgress ?? (panel != null ? 1 : 0),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final panelWidth = math.min(520.0, width * .42);
        // A narrow window shows one at a time.
        final single = width - panelWidth < _ownPlayerWidth;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final lights =
            desktopTitleBarInContentFor(context) &&
                !desktopWindowFullScreen.value
            ? desktopWindowControlsWidthFor(context) + 8
            : 0.0;
        final start = math.max(
          lights,
          DesktopWindowButtonRoom.leadingOf(context),
        );
        final end = DesktopWindowButtonRoom.trailingOf(context);
        final header = LookHeader(
          height: 48,
          leading: single && panel != null
              ? _RoundButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: Icons.arrow_back,
                  onPressed: () => desktopInspectorPanel.value = null,
                )
              : _closeButton(context, false),
          trailing: [_OwnPlayerMenu(onDesign: _openLooks)],
        );
        return TweenAnimationBuilder<double>(
          tween: Tween(end: panel != null ? 1 : 0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : motion.duration,
          curve: motion.curve,
          onEnd: () {
            if (panel == null && mounted) setState(() => _lastPanel = null);
          },
          child: _panelRoom(colorScheme, panels, shelf: true),
          builder: (context, progress, panels) {
            _panelProgress = progress;
            final size = progress.clamp(0.0, 1.0);
            final aside = single ? 0.0 : panelWidth * size;
            // The window's buttons stand over the panel, not the player.
            final edge = math.max(0.0, end - aside);
            return Stack(
              children: [
                PositionedDirectional(
                  start: 0,
                  end: aside,
                  top: 0,
                  bottom: 0,
                  child: _ownHost(
                    context,
                    mediaItem,
                    panel,
                    child: OwnPlayerPage(
                      look: look,
                      cover: cover,
                      computer: true,
                      header: header,
                      insets: EdgeInsets.only(
                        left: rtl ? edge : start,
                        right: rtl ? start : edge,
                        top: math.max(
                          0,
                          (desktopTitleBarHeightFor(context) - 48) / 2,
                        ),
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  end: single ? 0 : aside - panelWidth,
                  width: single ? width : panelWidth,
                  top: single ? 56 : 0,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: size < .5,
                    child: ExcludeFocus(
                      excluding: size == 0,
                      child: Opacity(
                        opacity: size,
                        child: ColoredBox(
                          color: single
                              ? colorScheme.surface
                              : Colors.transparent,
                          child: panels,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _ownHost(
    BuildContext context,
    MediaItem mediaItem,
    DesktopInspectorPanel? panel, {
    required Widget child,
  }) => LookPlaybackScope(
    metadata: _metadata,
    seekPreview: _seekPreview,
    child: LookHost(
      onLyrics: () => toggleDesktopInspector(DesktopInspectorPanel.lyrics),
      lyricsOpen: panel == DesktopInspectorPanel.lyrics,
      onQueue: () => toggleDesktopInspector(DesktopInspectorPanel.upNext),
      queueOpen: panel == DesktopInspectorPanel.upNext,
      onSleepTimer: () => desktopSleepCard.value = SleepCardOrigin.page,
      onSpeed: () => showPlaybackTempoSheet(context),
      onGain: () => showPlaybackGainSheet(context),
      onArtist: () => unawaited(openPlayingArtist(context, ref, mediaItem)),
      onQuality: () => unawaited(
        showPlayerDetailsSheet(
          context,
          Theme.of(context).colorScheme,
          metadata: _metadata,
          mediaItem: mediaItem,
        ),
      ),
      onCustomize: _openLooks,
      child: child,
    ),
  );

  /// The page where the player is chosen and changed. The shell sleeps under
  /// this page, so a player that now docks is told to it from here.
  void _openLooks() => unawaited(
    openPlayerLooks(
      context,
      fromPlayer: true,
      onGone: () {
        if (!mounted) return;
        reportDesktopPlayerDocks(
          ref.read(dockedPlayerLookProvider) != null && lookFits(context),
        );
      },
    ),
  );

  Widget _buildPlayer(BuildContext context, MediaItem? mediaItem) {
    final mornye = context.isMornye;
    final theme = mornye
        ? MornyeTheme.fromContext(context, brightness: Brightness.dark)
        : Theme.of(context);
    final colorScheme = theme.colorScheme;
    DesktopInspectorPanel? shownPanel(BuildContext context) =>
        _shownPanel(context, mediaItem, MediaQuery.sizeOf(context));
    return Theme(
      data: theme,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (mornye) ...[
              MornyePlayerBackground(artUri: mediaItem?.artUri),
              // Opt-in, as on the phone; the reference app's page always
              // drifts. Watched here, so play and pause do not rebuild it.
              Consumer(
                builder: (context, ref, _) =>
                    !ref.watch(
                      settingsProvider.select((s) => s.playerMovingBackground),
                    )
                    ? const SizedBox.shrink()
                    : MornyeMovingBackdrop(
                        key: const ValueKey('desktop-now-playing-drift'),
                        artUri: mediaItem?.artUri?.toString(),
                        visible: true,
                        moving:
                            ref.watch(playbackPlayingProvider) &&
                            !ref.watch(
                              calmAnimationsProvider(MotionArea.player),
                            ),
                      ),
              ),
            ] else if (mediaItem != null)
              Consumer(
                builder: (context, ref, _) => MaterialPlayerBackdrop(
                  mediaItem: mediaItem,
                  colorScheme: colorScheme,
                  showArtwork: false,
                  movingBackground: ref.watch(
                    settingsProvider.select((s) => s.playerMovingBackground),
                  ),
                ),
              )
            else
              PlayerArtworkSurface(surface: colorScheme.surface),
            ListenableBuilder(
              listenable: _panelChanges,
              builder: (context, _) => mediaItem == null
                  ? Center(
                      child: Text(
                        context.l10n.nowPlayingNothingPlaying,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : _layout(
                      context,
                      mediaItem,
                      colorScheme,
                      desktopInspectorPanel.value,
                      _restingFor(context, mediaItem),
                    ),
            ),
            // The player covers the title bar row, so it drags the window.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: desktopTitleBarHeightFor(context),
              child: const DesktopWindowDragArea(zoomOnDoubleClick: true),
            ),
            // The close button follows the traffic lights, which hide in
            // full screen.
            ValueListenableBuilder<bool>(
              valueListenable: desktopWindowFullScreen,
              builder: (context, fullScreen, button) => PositionedDirectional(
                top: _controlsTop(context),
                start: desktopTitleBarInContentFor(context) && !fullScreen
                    ? desktopWindowControlsWidthFor(context) +
                          (mornye ? 23 : 12)
                    : _besideWindowButtons(
                        DesktopWindowButtonRoom.leadingOf(context),
                        DesktopNowPlaying._controlsStart,
                      ),
                child: button!,
              ),
              child: mornye
                  // As in the reference app, the mini player sits beside
                  // close in one capsule.
                  ? _Capsule(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _closeButton(context, mornye),
                          _RoundButton(
                            tooltip: desktopTooltip(
                              context,
                              context.l10n.desktopMenuMiniPlayer,
                              DesktopCommand.miniPlayer,
                            ),
                            icon: CupertinoIcons.rectangle_on_rectangle,
                            glyph: const MiniPlayerGlyph(
                              key: ValueKey('desktop-now-playing-mini-glyph'),
                            ),
                            onPressed: toggleDesktopMiniPlayer,
                          ),
                        ],
                      ),
                    )
                  : _closeButton(context, mornye),
            ),
            // Reads the window's width on its own, so a resize leaves the
            // rest of the page built.
            Builder(
              builder: (context) {
                final width = _volumeWidth(context);
                return PositionedDirectional(
                  top: _controlsTop(context),
                  end: _volumeEnd(context),
                  width: width,
                  child: width == 0
                      ? const SizedBox.shrink()
                      : _Capsule(
                          child: PlayerVolumeControl(
                            foreground: mornye
                                ? Colors.white
                                : colorScheme.onSurface,
                            compact: mornye,
                            // No room above the title bar row for the level.
                            levelBelow: true,
                          ),
                        ),
                );
              },
            ),
            PositionedDirectional(
              bottom: mornye ? 11 : 20,
              end: mornye ? 10 : 20,
              child: ListenableBuilder(
                listenable: _panelChanges,
                builder: (context, _) => _withSleepTimer(
                  context,
                  mediaItem,
                  child: Consumer(
                    builder: (context, ref, upNext) {
                      final kind = ref.watch(playerMediaKindProvider);
                      // The test [_shownPanel] makes, for the shortcuts.
                      if (!_isPicture) {
                        _pageRests =
                            !mornye &&
                            _holdsBothPanes(MediaQuery.sizeOf(context));
                      }
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!mornye && mediaItem != null)
                            PageSleepTimerButton(
                              pillUp: _sleepPillUp,
                              button: _RoundButton(
                                key: const ValueKey(
                                  'desktop-now-playing-sleep',
                                ),
                                tooltip: context.l10n.nowPlayingSleepTimer,
                                icon: Icons.bedtime_outlined,
                                onPressed: () => desktopSleepCard.value =
                                    SleepCardOrigin.page,
                              ),
                            ),
                          // Mornye reaches Speed and pitch from its More
                          // menu; the Material player has no More menu. A
                          // station has no speed to set.
                          if (!mornye && !kind.isLive) ...[
                            _RoundButton(
                              key: const ValueKey('desktop-now-playing-tempo'),
                              tooltip: context.l10n.playbackTempoTitle,
                              icon: Icons.speed,
                              // Also while the song keeps its own values.
                              selected: kind.isSpoken
                                  ? ref.watch(playerSpokenSpeedProvider) != 1
                                  : ref.watch(playerSongTempoProvider) !=
                                            null ||
                                        ref.watch(
                                          playerSongEffectiveTempoProvider
                                              .select(
                                                (tempo) =>
                                                    tempo.speed != 1 ||
                                                    tempo.pitch != 0,
                                              ),
                                        ),
                              onPressed: () => showPlaybackTempoSheet(context),
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (!mornye) ...[
                            _RoundButton(
                              key: const ValueKey('desktop-now-playing-gain'),
                              tooltip: context.l10n.playbackGainTitle,
                              icon: Icons.trending_up,
                              // Also while the song keeps its own value.
                              selected:
                                  ref.watch(playerOwnGainProvider) != null ||
                                  ref.watch(
                                    settingsProvider.select(
                                      (settings) => settings.playbackGain != 0,
                                    ),
                                  ),
                              onPressed: () => showPlaybackGainSheet(context),
                            ),
                            const SizedBox(width: 4),
                          ],
                          // The narrowest window has no room for one more;
                          // the player bar has it too.
                          if (mediaItem != null &&
                              kind.isSong &&
                              lookFits(context) &&
                              MediaQuery.sizeOf(context).width >= 400) ...[
                            _RoundButton(
                              key: const ValueKey('desktop-now-playing-design'),
                              tooltip: context.l10n.playerLookDesign,
                              icon: Icons.palette_outlined,
                              onPressed: _openLooks,
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (!kind.isLive) ...[
                            _RoundButton(
                              tooltip: kind.isSong
                                  ? desktopTooltip(
                                      context,
                                      context.l10n.nowPlayingTabLyrics,
                                      DesktopCommand.lyrics,
                                    )
                                  : context.l10n.nowPlayingTranscript,
                              icon: !kind.isSong
                                  ? (mornye
                                        ? CupertinoIcons.quote_bubble
                                        : Icons.subtitles_outlined)
                                  : mornye
                                  ? CupertinoIcons.quote_bubble
                                  : Icons.lyrics_outlined,
                              selected:
                                  shownPanel(context) ==
                                  DesktopInspectorPanel.lyrics,
                              onPressed: () =>
                                  _toggleLyrics(shownPanel(context)),
                            ),
                            SizedBox(width: mornye ? 1.5 : 4),
                          ],
                          upNext!,
                        ],
                      );
                    },
                    child: _RoundButton(
                      tooltip: desktopTooltip(
                        context,
                        context.l10n.nowPlayingUpNext,
                        DesktopCommand.upNext,
                      ),
                      icon: mornye
                          ? CupertinoIcons.list_bullet
                          : Icons.queue_music,
                      selected:
                          shownPanel(context) == DesktopInspectorPanel.upNext,
                      onPressed: () => _toggleUpNext(shownPanel(context)),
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

  /// The bottom row's [child] in its capsule, on a Material page with the
  /// sleep timer.
  Widget _withSleepTimer(
    BuildContext context,
    MediaItem? mediaItem, {
    required Widget child,
  }) {
    final controls = _Capsule(child: child);
    // The timer has one place on the screen, which a picture must not take.
    if (context.isMornye || mediaItem == null || _isPicture) return controls;
    final window = MediaQuery.sizeOf(context);
    // Beside a lone cover column the pill has no room next to the buttons.
    final side =
        (window.width -
            _columnWidthFor(
              BoxConstraints.tight(window),
              _largestColumnWidth,
            )) /
        2;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.max(0, window.width - 40)),
      child: PageSleepTimer(
        pillUp: _sleepPillUp,
        above:
            !_holdsBothPanes(window) &&
            side >= _panelButtonsWidth &&
            side < _panelButtonsWidth + 190,
        artUri: mediaItem.artUri?.toString(),
        controls: controls,
      ),
    );
  }

  /// Places the player beside the [chosen] panel, or on a Material page the
  /// [resting] one while the window holds both panes.
  Widget _layout(
    BuildContext context,
    MediaItem mediaItem,
    ColorScheme colorScheme,
    DesktopInspectorPanel? chosen,
    DesktopInspectorPanel? resting,
  ) {
    final candidate = chosen ?? resting;
    if (candidate != null) _lastPanel = candidate;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final mornye = context.isMornye;
    final panels = _panels(
      context,
      colorScheme,
      _panelProgress ?? (candidate != null ? 1 : 0),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // A window too small for both panes shows one at a time.
        final single = mornye
            ? constraints.maxWidth < desktopNarrowBreakpoint
            : !_holdsBothPanes(constraints.biggest);
        final panel = chosen ?? (single ? null : resting);
        _publishShown(panel);
        _mixerFollows(panel);
        // Opening follows the inspector's motion; closing matches its exit
        // (the same timed curve in Mornye, M3 accelerate in Material).
        final motion = panel != null || mornye
            ? desktopInspectorMotion(context)
            : AppMotionSpec(
                MotionPace.duration(const Duration(milliseconds: 220)),
                Easing.standardAccelerate,
              );
        final player = _playerColumn(
          mediaItem,
          colorScheme,
          // The cover decodes once at its largest size rather than on every
          // frame of the resize.
          _largestColumnWidth,
        );
        return TweenAnimationBuilder<double>(
          tween: Tween(end: panel != null ? 1 : 0),
          duration: reduce ? Duration.zero : motion.duration,
          curve: motion.curve,
          onEnd: () {
            if (candidate == null && mounted) {
              setState(() => _lastPanel = null);
            }
          },
          builder: (context, progress, panels) {
            _panelProgress = progress;
            return _sideLayout(
              context,
              constraints,
              SongMixerScope(controller: single ? null : _mixer, child: player),
              panels!,
              progress,
              single: single,
            );
          },
          child: _panelRoom(colorScheme, panels, shelf: single),
        );
      },
    );
  }

  /// The widest the cover column gets, in any window.
  static const _largestColumnWidth = 520.0;

  /// The cover column's width under [limit], leaving room beside it and for
  /// the title and transport below. It never drops under the transport's 48dp
  /// targets.
  static double _columnWidthFor(BoxConstraints constraints, double limit) =>
      math.max(
        _transportWidth,
        math.min(
          math.min(limit, constraints.maxWidth - 48),
          constraints.maxHeight - _detailsHeight,
        ),
      );

  /// The narrowest Material transport: three 48dp targets and the shuffle
  /// and repeat beside them.
  static const _transportWidth = 272.0;

  /// The height the page keeps under and around a Material cover.
  static const _detailsHeight = 340.0;

  /// The Material panel buttons' card with its margins.
  static const _panelButtonsWidth = 280.0;

  /// Whether a Material window holds the player and a panel side by side; a
  /// smaller one shows one at a time and rests on the player.
  static bool _holdsBothPanes(Size window) =>
      window.width * 6 / 11 - 48 >= 340 &&
      window.height - _detailsHeight >= 160;

  /// The same column while its inputs stay the same, so the panel motion and
  /// a window resize do not build it again.
  _PlayerColumn _playerColumn(
    MediaItem mediaItem,
    ColorScheme colorScheme,
    double decodeSize,
  ) {
    final column = _column;
    if (column != null &&
        identical(column.mediaItem, mediaItem) &&
        column.colorScheme == colorScheme &&
        column.decodeSize == decodeSize) {
      return column;
    }
    return _column = _PlayerColumn(
      mediaItem: mediaItem,
      metadata: _metadata,
      seekPreview: _seekPreview,
      colorScheme: colorScheme,
      decodeSize: decodeSize,
      onHeld: _isPicture || context.isMornye || !mediaKindOf(mediaItem).isSong
          ? null
          : _openLooks,
    );
  }

  /// The cover column moves from the middle to the leading 5/11 of the
  /// window as [progress] goes from 0 to 1, while [panels] fade in on the
  /// trailing 6/11. Both are built once and only placed here. A [single]
  /// pane window fades the column out under panels that take the page.
  Widget _sideLayout(
    BuildContext context,
    BoxConstraints constraints,
    Widget player,
    Widget panels,
    double progress, {
    required bool single,
  }) {
    final width = constraints.maxWidth;
    final size = progress.clamp(0.0, 1.0);
    final mornye = context.isMornye;
    // Mornye keeps the reference app's column: 28% of the window, at least
    // 360, and beside the trailing half 20 in from each side of its own.
    final mornyeColumn = math.min(
      math.max(360.0, width * 0.28),
      math.max(0.0, width - 40),
    );
    final restingColumnWidth = _columnWidthFor(
      constraints,
      _largestColumnWidth,
    );
    final openColumnWidth = single
        ? restingColumnWidth
        : _columnWidthFor(constraints, math.min(440.0, width * 0.34));
    final columnWidth = mornye
        ? lerpDouble(
            mornyeColumn,
            single ? mornyeColumn : math.min(mornyeColumn, width / 2 - 40),
            size,
          )!
        : lerpDouble(restingColumnWidth, openColumnWidth, size)!;
    // A narrow window gives the panel less, never the column's margins.
    final leading = single
        ? (mornye ? 0.0 : 48.0)
        : mornye
        ? width / 2
        : math.max(width * 5 / 11, openColumnWidth + 48);
    final centerX = single
        ? width / 2
        : lerpDouble(width / 2, leading / 2, progress)!;
    // Without room at its side the panel buttons stand under the transport,
    // which moves up a little for them.
    final overButtons =
        !mornye && single && (width - columnWidth) / 2 < _panelButtonsWidth;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Whole device pixels, so the fading lyrics never land between pixels
    // and shimmer as they slide.
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final slide = ((1 - size) * 48 * pixelRatio).roundToDouble() / pixelRatio;
    return Stack(
      children: [
        Positioned.directional(
          textDirection: Directionality.of(context),
          start: centerX - columnWidth / 2,
          top: overButtons ? 40 : 0,
          // Clear of the buttons, except where a low window has no room for it.
          bottom: overButtons
              ? (constraints.maxHeight - 430).clamp(32.0, 52.0)
              : 0,
          width: columnWidth,
          child: IgnorePointer(
            ignoring: single && size >= 0.5,
            child: ExcludeFocus(
              excluding: single && size == 1,
              child: Opacity(
                opacity: single ? 1 - size : 1,
                child: Center(
                  child: SizedBox(width: columnWidth, child: player),
                ),
              ),
            ),
          ),
        ),
        PositionedDirectional(
          start: leading,
          end: 0,
          top: 0,
          bottom: 0,
          // A leaving panel stops taking clicks once it is mostly gone.
          child: IgnorePointer(
            ignoring: size < 0.5,
            child: ExcludeFocus(
              excluding: size == 0,
              child: Opacity(
                opacity: size,
                child: Transform.translate(
                  offset: Offset(slide * (rtl ? -1 : 1), 0),
                  child: RepaintBoundary(child: panels),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// [panels] with the room the page keeps around them, and with [shelf]
  /// the mixer under the lyrics.
  Widget _panelRoom(
    ColorScheme colorScheme,
    Widget panels, {
    required bool shelf,
  }) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(0, 72, 48, 80),
    child: SongMixerShelf(
      colorScheme: colorScheme,
      enabled: shelf,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: panels,
    ),
  );

  /// Lyrics and Up Next for the last panel, built while the panel motion
  /// stands at [progress].
  Widget _panels(
    BuildContext context,
    ColorScheme colorScheme,
    double progress,
  ) {
    final panel = _lastPanel;
    final showsLyrics = panel == DesktopInspectorPanel.lyrics;
    // Panels cross-fade on the effects spring only when one replaces
    // another; a panel that opens shows at once and fades with the panel
    // side.
    final crossFade = progress < 0.5
        ? const AppMotionSpec(Duration.zero, Curves.linear)
        : AppMotion.effects(
            context,
            const AppMotionSpec(Duration.zero, Curves.linear),
            mornye: MornyeMotion.effects,
          );
    final switchDuration = crossFade.duration;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Hidden lyrics follow line positions so they reopen centered,
        // without running word animations off screen.
        IgnorePointer(
          key: const ValueKey('desktop-now-playing-lyrics'),
          ignoring: !showsLyrics,
          child: ExcludeFocus(
            excluding: !showsLyrics,
            child: AnimatedOpacity(
              opacity: showsLyrics ? 1 : 0,
              duration: switchDuration,
              curve: crossFade.curve,
              child: NoScrollbars(
                child: Consumer(
                  builder: (context, ref, lyrics) =>
                      ref.watch(playerMediaKindProvider).isSpoken
                      ? showsLyrics
                            ? PlayerTranscript(
                                seekPreview: _seekPreview,
                                colorScheme: colorScheme,
                                options: TranscriptOptionsButton(
                                  colorScheme: colorScheme,
                                ),
                              )
                            : const SizedBox.shrink()
                      : lyrics!,
                  child: PlayerLyricsSection(
                    metadata: _metadata,
                    seekPreview: _seekPreview,
                    colorScheme: colorScheme,
                    isActive: true,
                    animateWords: showsLyrics,
                    options: LyricsOptionsButton(
                      metadata: _metadata,
                      colorScheme: colorScheme,
                      translationOwner: this,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // A closed panel drops the queue at once rather than fading it
        // out behind the panel side that already has.
        if (panel != null)
          AnimatedSwitcher(
            duration: switchDuration,
            switchInCurve: crossFade.curve,
            switchOutCurve: crossFade.leaving,
            child: panel == DesktopInspectorPanel.upNext
                ? KeyedSubtree(
                    key: const ValueKey('desktop-now-playing-upNext'),
                    child: NoScrollbars(
                      child: context.isMornye
                          // The reference app's mode buttons start 89.5
                          // pt down, 70 pt in from the window's end.
                          ? Padding(
                              padding: const EdgeInsetsDirectional.only(
                                top: 17.5,
                                end: 12,
                              ),
                              child: MornyePlayerQueue(
                                colorScheme: colorScheme,
                                panel: true,
                                modeLabels: true,
                              ),
                            )
                          : DesktopMaterialQueue(colorScheme: colorScheme),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

enum _OwnPlayerAction { lyrics, upNext, sleep, tempo, gain, design }

/// More on a put-together player: all a player may have left out.
class _OwnPlayerMenu extends ConsumerWidget {
  const _OwnPlayerMenu({required this.onDesign});

  final VoidCallback onDesign;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _RoundButton(
    key: const ValueKey('desktop-now-playing-more'),
    tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
    icon: Icons.more_vert,
    onPressed: () => unawaited(_open(context, ref)),
  );

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final panel = desktopInspectorPanel.value;
    AppMenuItem<_OwnPlayerAction> item(
      _OwnPlayerAction action,
      String label,
      IconData icon, {
      bool on = false,
    }) => AppMenuItem(
      value: action,
      label: label,
      leading: AppIcon(icon),
      selected: on ? true : null,
    );
    final picked = await showAppMenuPopup<_OwnPlayerAction>(
      context: context,
      items: [
        item(
          _OwnPlayerAction.lyrics,
          l10n.nowPlayingTabLyrics,
          Icons.lyrics_outlined,
          on: panel == DesktopInspectorPanel.lyrics,
        ),
        item(
          _OwnPlayerAction.upNext,
          l10n.nowPlayingUpNext,
          Icons.queue_music,
          on: panel == DesktopInspectorPanel.upNext,
        ),
        if (ref.read(sleepTimerAvailableProvider))
          item(
            _OwnPlayerAction.sleep,
            l10n.nowPlayingSleepTimer,
            Icons.bedtime_outlined,
          ),
        item(_OwnPlayerAction.tempo, l10n.playbackTempoTitle, Icons.speed),
        item(_OwnPlayerAction.gain, l10n.playbackGainTitle, Icons.trending_up),
        item(
          _OwnPlayerAction.design,
          l10n.playerLookDesign,
          Icons.palette_outlined,
        ),
      ],
    );
    if (picked == null || !context.mounted) return;
    switch (picked) {
      case _OwnPlayerAction.lyrics:
        toggleDesktopInspector(DesktopInspectorPanel.lyrics);
      case _OwnPlayerAction.upNext:
        toggleDesktopInspector(DesktopInspectorPanel.upNext);
      case _OwnPlayerAction.sleep:
        desktopSleepCard.value = SleepCardOrigin.page;
      case _OwnPlayerAction.tempo:
        showPlaybackTempoSheet(context);
      case _OwnPlayerAction.gain:
        showPlaybackGainSheet(context);
      case _OwnPlayerAction.design:
        onDesign();
    }
  }
}

class _PlayerColumn extends StatelessWidget {
  const _PlayerColumn({
    required this.mediaItem,
    required this.metadata,
    required this.seekPreview,
    required this.colorScheme,
    required this.decodeSize,
    this.onHeld,
  });

  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;

  /// The width the cover is decoded at, at least the column's width.
  final double decodeSize;

  /// Holding the cover opens the player's designs.
  final VoidCallback? onHeld;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final coverWidth = (decodeSize * MediaQuery.devicePixelRatioOf(context))
        .round();
    final artwork = PlayerArtwork(
      artUri: mediaItem.artUri?.toString(),
      trackAnimation: mediaItem.extras?['trackArtworkAnimation'] as String?,
      colorScheme: colorScheme,
      iconSize: 96,
      cacheWidth: coverWidth,
      crossfade: playerTrackChangeMotion(context),
    );
    // The mixer makes it small, with corners and a shadow to match.
    Widget cover(double mixer) {
      final small = mixer.clamp(0.0, 1.0);
      final corners = BorderRadius.circular(
        mornye ? lerpDouble(12, 8, small)! : lerpDouble(28, 14, small)!,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corners,
          boxShadow: [
            BoxShadow(
              color: const Color(0x40000000),
              blurRadius: lerpDouble(28, 8, small)!,
              offset: Offset(0, lerpDouble(16, 3, small)!),
            ),
          ],
        ),
        child: mornye
            ? ClipRSuperellipse(borderRadius: corners, child: artwork)
            : PlayerHold(
                otherwise: onHeld,
                child: ClipRRect(borderRadius: corners, child: artwork),
              ),
      );
    }

    final title = _title(context);
    // Unkeyed, as in the phone player.
    final controls = PlayerPlaybackControls(
      mediaId: mediaItem.id,
      duration: mediaItem.duration ?? Duration.zero,
      seekPreview: seekPreview,
      colorScheme: colorScheme,
      metadata: metadata,
      compact: true,
      edgeAligned: true,
      kind: mediaKindOf(mediaItem),
    );
    Widget column(
      double side,
      Widget Function(double mixer) cover, {
      double mixerTop = 0,
    }) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SongMixerStage(
          mediaItem: mediaItem,
          colorScheme: colorScheme,
          side: side,
          gap: mornye ? 19 : 28,
          centered: mornye,
          top: mixerTop,
          cover: cover,
          title: title,
        ),
        PlayerNextArtworkPrewarmer(coverWidth: coverWidth),
        controls,
      ],
    );
    if (!mornye) {
      // A short window shrinks the cover inside the column, which keeps the
      // transport's width, on the title's leading edge.
      return LayoutBuilder(
        builder: (context, constraints) {
          final side = math.min(
            constraints.maxWidth,
            math.max(
              120.0,
              constraints.maxHeight - _DesktopNowPlayingState._detailsHeight,
            ),
          );
          // A tall cover reaches under the close button, which the mixer's
          // small one would vanish behind.
          final under =
              (constraints.maxHeight -
                  side -
                  (_DesktopNowPlayingState._detailsHeight - 72)) /
              2;
          return column(
            side,
            cover,
            mixerTop: math.max(
              0,
              desktopTitleBarHeightFor(context) + 6 - under,
            ),
          );
        },
      );
    }
    Widget scaled(double mixer) =>
        _MornyeCoverScale(mixer: mixer, child: cover(mixer));
    // A short window shrinks the cover, not the column, keeping room for
    // the title and transport below. The rest is built once, outside.
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.max(
          120.0,
          math.min(constraints.maxWidth, constraints.maxHeight - 296),
        );
        return column(side, scaled);
      },
    );
  }

  /// The title row under the cover.
  Widget _title(BuildContext context) {
    final mornye = context.isMornye;
    final textTheme = Theme.of(context).textTheme;
    final kind = mediaKindOf(mediaItem);
    final subtitle = [
      mediaItem.artist,
      mediaItem.album,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' · ');
    // Mornye's title is fully white and its subtitle white at 56%, as the
    // reference app's measure over the artwork.
    final subtitleStyle = mornye
        ? textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            color: colorScheme.onSurface.withValues(alpha: 0.56),
          )
        : textTheme.titleSmall?.copyWith(color: colorScheme.onSurfaceVariant);
    return Row(
      children: [
        Expanded(
          child: PlayerTrackCrossfade(
            trackKey: mediaItem.id,
            alignment: AlignmentDirectional.topStart,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PlayerMetadataTitle(
                  mediaItem: mediaItem,
                  metadata: metadata,
                  style:
                      (mornye
                              ? textTheme.titleMedium?.copyWith(fontSize: 15)
                              : textTheme.titleLarge)
                          ?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface.withValues(alpha: 1),
                          ),
                  maxLines: 1,
                ),
                if (!kind.isSong)
                  PlayerKindSubtitle(item: mediaItem, style: subtitleStyle)
                else if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: subtitleStyle,
                  ),
                PlaybackSourceLabel(
                  item: mediaItem,
                  color: colorScheme.onSurfaceVariant,
                ),
                PlayerSpokenDetails(
                  kind: kind,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (mornye) ...[
          // Talk has no star to give.
          if (!kind.isSpoken) ...[
            const SizedBox(width: 8),
            _ActionDisc(
              child: PlayerFavoriteSlot(
                mediaItem: mediaItem,
                color: colorScheme.onSurface,
                iconSize: _actionIconSize,
                padding: _actionPadding,
              ),
            ),
          ],
          const SizedBox(width: 8),
          _ActionDisc(
            child: _PlayerMoreButton(
              mediaItem: mediaItem,
              metadata: metadata,
              colorScheme: colorScheme,
            ),
          ),
        ],
      ],
    );
  }
}

const _actionIconSize = 14.0;
const _actionPadding = EdgeInsets.all(6);

/// Mornye's cover steps back while paused, as the reference app's does,
/// and springs on from where it is when playback flips.
class _MornyeCoverScale extends ConsumerStatefulWidget {
  const _MornyeCoverScale({required this.mixer, required this.child});

  /// The small cover beside the open mixer (1) keeps its size.
  final double mixer;

  final Widget child;

  @override
  ConsumerState<_MornyeCoverScale> createState() => _MornyeCoverScaleState();
}

class _MornyeCoverScaleState extends ConsumerState<_MornyeCoverScale>
    with SingleTickerProviderStateMixin {
  static const _pausedScale = 0.73;

  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: ref.read(playbackPlayingProvider) ? 1 : _pausedScale,
  );

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(playbackPlayingProvider, (_, playing) {
      final target = playing ? 1.0 : _pausedScale;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scale.value = target;
        return;
      }
      _scale.animateWith(
        SpringSimulation(
          MornyeMotion.slowSpring,
          _scale.value,
          target,
          _scale.velocity,
        ),
      );
    });
    return AnimatedBuilder(
      animation: _scale,
      builder: (context, cover) => Transform.scale(
        scale: lerpDouble(_scale.value, 1, widget.mixer),
        child: cover,
      ),
      child: widget.child,
    );
  }
}

/// The translucent disc behind the Favorite and More buttons.
class _ActionDisc extends StatelessWidget {
  const _ActionDisc({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 26,
    child: ClipOval(
      child: ColoredBox(
        color: Colors.white.withValues(alpha: 0.14),
        child: child,
      ),
    ),
  );
}

/// A row the player bar adds at the end of the playing song's menu.
class DesktopPlayerMenuExtra {
  const DesktopPlayerMenuExtra(this.label, this.onSelected);

  final String label;
  final VoidCallback onSelected;
}

/// Opens the playing song's actions, including the desktop Equalizer entry,
/// above the button at [context] or [anchor]; [extras] end the menu.
/// Opens the lyric card page for the playing song, with the line being sung
/// selected. Reads the lyrics first when no lyrics panel has.
Future<void> _sharePlayingLyrics(
  BuildContext context,
  WidgetRef ref,
  MediaItem mediaItem,
  PlayerMetadataController metadata,
) async {
  if (metadata.lyrics.isEmpty) {
    await metadata.load(mediaItem, inspectUnresolvedContentUri: true);
    if (metadata.loading) {
      final loaded = Completer<void>();
      void listener() {
        if (metadata.loading || loaded.isCompleted) return;
        loaded.complete();
      }

      metadata.addListener(listener);
      await loaded.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () {},
      );
      metadata.removeListener(listener);
    }
  }
  if (!context.mounted ||
      ref.read(currentMediaItemProvider).value?.id != mediaItem.id) {
    return;
  }
  if (metadata.lyrics.isEmpty) {
    showAppSnackBar(context, content: Text(context.l10n.nowPlayingNoLyrics));
    return;
  }
  await openLyricsShare(
    context,
    mediaItem: mediaItem,
    lyrics: metadata.lyrics,
    position: ref.read(playbackStateProvider).value?.position,
    offset: Duration(
      milliseconds: ref.read(
        lyricsOffsetMsForSongProvider(songLyricsOffsetKeyOf(mediaItem)),
      ),
    ),
  );
}

Future<void> showDesktopPlayerMoreMenu(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem mediaItem,
  required PlayerMetadataController metadata,
  required ColorScheme colorScheme,
  Rect? anchor,
  List<DesktopPlayerMenuExtra> extras = const [],
}) async {
  final l10n = context.l10n;
  final loved = readPlayerItemLoved(ref, mediaItem);
  BuildContext? menu;
  MornyeMenuAction row(
    BuildContext menuContext,
    String value,
    String label, {
    IconData? icon,
    String? subtitle,
    bool disclosure = false,
    bool selected = false,
    bool destructive = false,
  }) {
    menu = menuContext;
    return MornyeMenuAction(
      icon: icon,
      label: label,
      subtitle: subtitle,
      disclosure: disclosure,
      selected: selected,
      destructive: destructive,
      onPressed: () => Navigator.of(menuContext).pop(value),
    );
  }

  final menuAnchor = anchor ?? mornyeMenuAnchor(context);
  // Its actions name this song, so the menu closes when the song changes.
  final songChange = ref.listenManual(currentMediaItemProvider, (_, next) {
    final menuContext = menu;
    if (next.value?.id == mediaItem.id || menuContext == null) return;
    menu = null;
    if (menuContext.mounted && ModalRoute.of(menuContext)?.isCurrent == true) {
      Navigator.of(menuContext).pop();
    }
  });
  final kind = mediaKindOf(mediaItem);
  // The song's own file, when it is a plain file on this computer.
  final songFile = kind.isSong ? playingSongFile(mediaItem) : null;
  final stationSaved =
      kind.isLive &&
      ref.read(
        playerStationFavoriteProvider(
          mediaCollectionOf(mediaItem) ?? mediaItem.id,
        ),
      );
  final player = ref.read(musicPlayerControllerProvider);
  final sleepAvailable = ref.read(sleepTimerAvailableProvider);
  // The sleep timer, with when it stops playback while one runs.
  MornyeMenuAction sleepRow(BuildContext menuContext) => row(
    menuContext,
    'sleep',
    l10n.nowPlayingSleepTimer,
    subtitle: playerSleepTimerSubtitle(context, player, kind: kind),
  );
  MornyeMenuAction gainRow(BuildContext menuContext) => row(
    menuContext,
    'gain',
    l10n.playbackGainTitle,
    subtitle: playbackGainSummary(
      l10n,
      ref.read(settingsProvider),
      own: ref.read(playerOwnGainProvider),
    ),
  );
  List<MornyeMenuAction> extraGroup(BuildContext menuContext) => [
    for (final (index, extra) in extras.indexed)
      row(menuContext, 'extra:$index', extra.label),
  ];
  // A station, episode or book file: its own actions and the playback
  // ones that apply, none of a song's.
  List<List<MornyeMenuAction>> kindGroups(BuildContext menuContext) => [
    [
      if (kind.isLive)
        row(
          menuContext,
          'stationFavorite',
          stationSaved ? l10n.playerStationRemove : l10n.playerStationAdd,
          selected: stationSaved,
        ),
      if (kind == MediaKind.book) ...[
        row(menuContext, 'bookmark', l10n.playerAddBookmark),
        row(menuContext, 'book', l10n.playerGoToBook),
      ],
      if (kind == MediaKind.episode) ...[
        row(menuContext, 'markPlayed', l10n.playerMarkPlayed),
        row(menuContext, 'show', l10n.playerGoToShow),
      ],
    ],
    [
      row(menuContext, 'equalizer', l10n.equalizerTitle),
      if (sleepAvailable) sleepRow(menuContext),
      if (kind.isSpoken)
        row(
          menuContext,
          'tempo',
          l10n.playbackTempoSpeed,
          subtitle: spokenTempoSummary(
            l10n,
            support: playbackTempoSupport.value,
          ),
        ),
      gainRow(menuContext),
    ],
    if (extras.isNotEmpty) extraGroup(menuContext),
  ];
  final action = await showMornyeContextMenu<String>(
    context: context,
    anchor: menuAnchor,
    preferAbove: true,
    maxWidth: 240,
    builder: (menuContext) => MornyeContextMenu(
      dense: true,
      groups: !kind.isSong
          ? kindGroups(menuContext)
          : [
              [
                row(
                  menuContext,
                  'playlist',
                  l10n.collectionAddToPlaylist,
                  disclosure: true,
                ),
              ],
              [
                row(menuContext, 'details', l10n.mornyeGetInfo),
                if (mediaItem.artUri != null)
                  row(menuContext, 'viewCover', l10n.coverViewerOpen),
                row(
                  menuContext,
                  'favorite',
                  loved ? l10n.mornyeFavorited : l10n.mornyeFavorite,
                  selected: loved,
                ),
                row(menuContext, 'equalizer', l10n.equalizerTitle),
                row(
                  menuContext,
                  'tempo',
                  l10n.playbackTempoTitle,
                  subtitle: playbackTempoSettingsSummary(
                    l10n,
                    ref.read(settingsProvider),
                    support: playbackTempoSupport.value,
                    own: ref.read(playerSongTempoProvider),
                  ),
                ),
                gainRow(menuContext),
                if (sleepAvailable) sleepRow(menuContext),
              ],
              [
                if ((mediaItem.album ?? '').trim().isNotEmpty)
                  row(menuContext, 'album', l10n.homeGoToAlbum),
                if ((mediaItem.artist ?? '').trim().isNotEmpty)
                  row(menuContext, 'artist', l10n.mornyeGoToArtist),
              ],
              [
                row(
                  menuContext,
                  'share',
                  l10n.trackMetadataShare,
                  icon: CupertinoIcons.share,
                  disclosure: true,
                ),
                row(menuContext, 'shareLyrics', l10n.lyricsShareTitle),
                if (songFile != null && playerFileShareSupported)
                  row(
                    menuContext,
                    'shareFile',
                    l10n.playerShareFile,
                    icon: CupertinoIcons.doc,
                  ),
              ],
              // The extras end the menu, below the one destructive row.
              if (songFile != null)
                [
                  row(
                    menuContext,
                    'delete',
                    l10n.playerDeleteSong,
                    icon: CupertinoIcons.trash,
                    destructive: true,
                  ),
                ],
              if (extras.isNotEmpty) extraGroup(menuContext),
            ],
    ),
  );
  songChange.close();
  if (action == null || !context.mounted) return;
  if (action.startsWith('extra:')) {
    extras[int.parse(action.substring('extra:'.length))].onSelected();
    return;
  }
  switch (action) {
    case 'stationFavorite':
      await togglePlayerStationFavorite(context, ref, mediaItem);
    case 'bookmark':
      await addPlayerBookmark(context, ref, mediaItem);
    case 'markPlayed':
      await markPlayerEpisodePlayed(context, ref, mediaItem);
    case 'show':
      await openPlayerShow(context, ref, mediaItem);
    case 'book':
      openPlayerBook(context, ref, mediaItem);
    case 'playlist':
      await addPlayerItemToPlaylist(context, ref, mediaItem);
    case 'favorite':
      await togglePlayerItemLoved(context, ref, mediaItem);
    case 'details':
      unawaited(
        showPlayerDetailsSheet(
          context,
          colorScheme,
          metadata: metadata,
          mediaItem: mediaItem,
        ),
      );
    case 'viewCover':
      await openPlayingCoverViewer(context, mediaItem);
    case 'equalizer':
      // In the content pane, beside the sidebar, as the album page opens.
      pushViaPreferredNavigator(context, (_) => const EqualizerScreen());
    case 'tempo':
      await showPlaybackTempoSheet(context);
    case 'gain':
      await showPlaybackGainSheet(context);
    case 'sleep':
      await showPlayerSleepTimerSheet(
        context,
        player,
        colorScheme,
        kind: kind,
        chapters: ref.read(playerChaptersProvider).isNotEmpty,
      );
    case 'album':
      await openPlayingAlbum(
        context,
        ref,
        mediaItem: mediaItem,
        source: mediaItem.extras?['source']?.toString() ?? '',
      );
    case 'artist':
      await openPlayingArtist(context, ref, mediaItem);
    case 'share':
      await showSongShare(
        context,
        title: mediaItem.title,
        artist: mediaItem.artist ?? '',
      );
    case 'shareLyrics':
      await _sharePlayingLyrics(context, ref, mediaItem, metadata);
    case 'shareFile':
      if (songFile != null) {
        await sharePlayingSongFile(context, mediaItem, songFile);
      }
    case 'delete':
      if (songFile != null) {
        await deletePlayingSong(context, mediaItem, songFile);
      }
  }
}

/// The Favorite disc's neighbour: the playing song's actions.
class _PlayerMoreButton extends ConsumerWidget {
  const _PlayerMoreButton({
    required this.mediaItem,
    required this.metadata,
    required this.colorScheme,
  });

  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Builder(
    builder: (buttonContext) => MornyePlaybackButton(
      icon: CupertinoIcons.ellipsis,
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      color: colorScheme.onSurface,
      iconSize: _actionIconSize,
      padding: _actionPadding,
      onPressed: () => showDesktopPlayerMoreMenu(
        buttonContext,
        ref,
        mediaItem: mediaItem,
        metadata: metadata,
        colorScheme: colorScheme,
      ),
    ),
  );
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final fill = mornye
        ? Colors.white.withValues(alpha: 0.14)
        : scheme.surfaceContainerHigh.withValues(alpha: 0.72);
    // Mornye's capsule is 36 pt tall with a glass rim, its buttons plain
    // glyphs 35 pt apart.
    final capsule = DecoratedBox(
      decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
      child: Padding(
        padding: mornye
            ? const EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5)
            : const EdgeInsets.all(4),
        child: child,
      ),
    );
    return mornye
        ? CustomPaint(
            foregroundPainter: const _GlassRimPainter(),
            child: capsule,
          )
        : capsule;
  }
}

/// The reference app's glass capsule edge: a bright hairline along the top
/// and bottom with a soft glow inside it, and a dark one down the sides.
class _GlassRimPainter extends CustomPainter {
  const _GlassRimPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    LinearGradient vertical(List<Color> colors, List<double> stops) =>
        LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: stops,
        );
    const light = Color(0xd4ffffff);
    const dark = Color(0x9c000000);
    const clear = Color(0x00ffffff);
    final radius = Radius.circular(rect.height / 2);
    // The inside brightens toward both edges, then a glow under the rim.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, radius),
      Paint()
        ..shader = vertical(
          const [Color(0x1affffff), clear, clear, Color(0x1fffffff)],
          const [0, 0.25, 0.75, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.75), radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..shader = vertical(
          const [Color(0x73ffffff), clear, clear, Color(0x73ffffff)],
          const [0, 0.1, 0.9, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.25), radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..shader = vertical(
          const [light, dark, dark, light],
          const [0.02, 0.3, 0.7, 0.98],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassRimPainter oldDelegate) => false;
}

/// A round icon button over the artwork backdrop; [selected] fills it.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selected = false,
    this.glyph,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool selected;

  /// Mornye only: a drawn glyph in place of [icon].
  final Widget? glyph;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (context.isMornye) {
      return Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          selected: selected,
          child: CupertinoButton(
            minimumSize: const Size.square(35),
            padding: EdgeInsets.zero,
            borderRadius: BorderRadius.circular(17.5),
            color: selected ? Colors.white.withValues(alpha: 0.9) : null,
            onPressed: onPressed,
            child: IconTheme.merge(
              data: IconThemeData(
                color: selected ? Colors.black : Colors.white,
              ),
              child: glyph ?? AppIcon(icon, size: 18),
            ),
          ),
        ),
      );
    }
    return IconButton(
      tooltip: tooltip,
      isSelected: selected,
      style: IconButton.styleFrom(
        backgroundColor: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHighest,
        foregroundColor: selected
            ? scheme.onSecondaryContainer
            : scheme.onSurfaceVariant,
      ),
      icon: AppIcon(icon),
      onPressed: onPressed,
    );
  }
}
