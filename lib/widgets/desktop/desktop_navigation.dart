import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart'
    show OverflowBoxFit, RenderAbstractViewport, RenderProxySliver;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playing_playlist_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_icon_mark.dart';
import 'package:mornye/widgets/app_snack_bar.dart'
    show messageLift, messagePane;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_row_ink.dart';
import 'package:mornye/widgets/desktop/desktop_sidebar_playlist_menu.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeGlassPanel;
import 'package:mornye/widgets/nav_destination_icons.dart';
import 'package:mornye/widgets/no_scrollbars.dart';
import 'package:mornye/widgets/opening/opening_places.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/player_look/look_dock.dart';
import 'package:mornye/widgets/player_look/look_page.dart';
import 'package:mornye/widgets/player_look/look_panel.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/navigation_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_timer_host.dart'
    show desktopSleepPillUp;

part 'desktop_rail.dart';
part 'desktop_small_window.dart';

/// Window width at which the Material rail shows labels beside its icons.
const double desktopExpandedRailBreakpoint = 1200;

/// A Library page or playlist in the Mornye sidebar.
class DesktopSidebarLink {
  const DesktopSidebarLink({
    required this.id,
    required this.icon,
    required this.label,
    this.watchCount,
  });

  /// Identifies the link to [DesktopShellLayout.onOpenLibraryLink] and
  /// [desktopSidebarLink]. Playlists use [playlistId].
  final String id;
  final IconData icon;
  final String label;
  final int Function(WidgetRef)? watchCount;

  /// The link id of the user playlist [id].
  static String playlistId(String id) => '$_playlist$id';
  static const _playlist = 'playlist:';

  /// The user playlist that the link [id] opens, or null for another page.
  static String? playlistOf(String? id) =>
      id != null && id.startsWith(_playlist)
      ? id.substring(_playlist.length)
      : null;

  /// The link id of the Home pin [key] in a tablet's sidebar.
  static String pinId(String key) => 'pin:$key';

  /// The link that opens the list of every playlist.
  static const allPlaylistsId = 'playlists';

  /// The link that opens the loved songs.
  static const lovedId = 'loved';

  /// The Library root, which the Material rail's Library destination opens
  /// while a link is open.
  static const libraryRootId = 'library';
}

/// The Library link open in the Mornye sidebar, or null for the Library
/// root, which the first Library link stands for.
final desktopSidebarLink = ValueNotifier<String?>(null);

/// The user's playlists listed in the sidebar, in their custom order while the
/// Library uses it.
final desktopSidebarPlaylistsProvider = Provider<List<UserPlaylistCollection>>((
  ref,
) {
  final playlists = ref.watch(
    libraryCollectionsProvider.select((s) => s.playlists),
  );
  final order = ref.watch(playlistOrderProvider);
  return order.sort == PlaylistSort.custom
      ? order.arrange(playlists)
      : playlists;
});

/// The profile in the Mornye sidebar's account row and on the Material
/// rail's Settings, once it has loaded.
final desktopSidebarProfileProvider = Provider<UserProfile?>((ref) {
  final profile = ref.watch(userProfileProvider).value;
  if (profile != null) return profile;
  final name = ref.watch(userProfileNameProvider);
  return name.isEmpty ? null : UserProfile(name: name);
});

/// A top-level desktop destination.
class DesktopDestination {
  const DesktopDestination({
    required this.tab,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.watchCount,
  });

  final ShellTab tab;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int Function(WidgetRef)? watchCount;

  /// Settings holds the profile, so on the Material rail it wears the
  /// profile's picture and name.
  bool get _wearsProfile => tab == ShellTab.settings;

  Widget _railIcon({required bool selected}) => _wearsProfile
      ? const _RailProfilePicture()
      : _barIcon(selected: selected);

  /// The icon with its count, as the bar of a narrow window shows it.
  Widget _barIcon({required bool selected}) {
    final child = AppIcon(selected ? selectedIcon : icon);
    final watch = watchCount;
    if (watch == null) return child;
    return NavigationBadge(watchCount: watch, animate: false, child: child);
  }
}

/// The profile picture on the rail's Settings, as large as the app's icon
/// at the other end of the rail.
class _RailProfilePicture extends ConsumerWidget {
  const _RailProfilePicture();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(desktopSidebarProfileProvider);
    return ProfileAvatar(
      name: profile?.name ?? '',
      photoPath: profile?.photoPath,
      shape: profile?.shape,
      size: 40,
    );
  }
}

/// The desktop shell: navigation on the leading edge, the content pane and
/// the trailing inspector.
///
/// Material uses [DesktopNavigationRail], Mornye [DesktopSidebar], both the
/// full height of the window. The player floats over the bottom of the
/// content pane, as a card or a glass capsule, and the pane pads its pages
/// so their last rows scroll clear of it.
///
/// On macOS the window content reaches under a transparent title bar
/// ([desktopTitleBarInContent]): the traffic lights sit over the top of the
/// navigation, and the top [desktopTitleBarHeight] of the content pane drags
/// the window.
///
/// Now Playing covers the whole window while [desktopNowPlayingOpen] is
/// set. Lyrics and Up Next ([desktopInspectorPanel]) sit beside the content
/// from [desktopInspectorBesideBreakpoint] and float over it below that.
class DesktopShellLayout extends ConsumerWidget {
  const DesktopShellLayout({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.body,
    this.libraryLinks = const [],
    this.onOpenLibraryLink,
    this.onOpenProfile,
    this.playerBar = const DesktopPlayerBar(),
    this.nowPlaying = const DesktopNowPlaying(),
  });

  /// Destinations in [desktopDestinationTabs] order; Cmd/Ctrl+1..6 follow it.
  final List<DesktopDestination> destinations;
  final ShellTab? selected;
  final ValueChanged<ShellTab> onSelected;
  final Widget body;

  /// Mornye: the Library pages listed under the sidebar's Library heading.
  /// The first stands for the Library destination itself.
  final List<DesktopSidebarLink> libraryLinks;

  /// Opens a Library link or a playlist from the Mornye sidebar, or a
  /// playlist from the expanded Material rail.
  final ValueChanged<String>? onOpenLibraryLink;

  /// Mornye: opens the profile from the sidebar's account row.
  final VoidCallback? onOpenProfile;
  final Widget playerBar;
  final Widget nowPlaying;

  /// The mini player ([desktopMiniPlayerOpen]) replaces the whole window.
  /// The shell stays mounted behind it, in the same place in the tree and at
  /// the last full window size, so its pages keep their layout and state
  /// while the window is small.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(playerUiEnabledProvider);
    final hasTrack = ref.watch(
      currentMediaItemProvider.select((state) => state.value != null),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: desktopPlayerDismissed,
      builder: (context, dismissed, _) => _window(
        enabled && (!dismissed || hasTrack),
        playerAlone: enabled && hasTrack,
      ),
    );
  }

  static final Listenable _miniPlayerListenable = Listenable.merge([
    desktopMiniPlayerOpen,
    desktopMiniPlayerSettled,
  ]);

  /// Low windows turn into the player when there is a song ([playerAlone]);
  /// with none the page stays, as only it can start one.
  Widget _window(bool show, {required bool playerAlone}) => ListenableBuilder(
    listenable: _miniPlayerListenable,
    builder: (context, window) {
      final mini = desktopMiniPlayerOpen.value && show;
      final settled = mini && desktopMiniPlayerSettled.value;
      followDesktopMiniPlayerScale(AdaptiveUiScale.of(context));
      var mediaQuery = MediaQuery.of(context);
      // The pages' own bars are the window's top row.
      if (desktopOwnTitleBarPlatform) {
        mediaQuery = mediaQuery.removePadding(removeTop: true);
      }
      final low =
          !mini &&
          playerAlone &&
          mediaQuery.size.height < desktopLowWindowHeight;
      if (!mini && !low) {
        final size = mediaQuery.size;
        _fullWindowSize = Size(
          math.max(size.width, _smallestShell.width),
          math.max(size.height, _smallestShell.height),
        );
      } else if (low) {
        // The pages keep the last height that had room for them.
        _fullWindowSize = Size(
          math.max(mediaQuery.size.width, _smallestShell.width),
          math.max(_fullWindowSize?.height ?? 0, desktopLowWindowHeight),
        );
      }
      final full = mini || low || _fullWindowSize != mediaQuery.size
          ? _fullWindowSize
          : null;
      // Follow native resize frames instead of running a second animation
      // clock that could finish before AppKit or a slow Flutter frame.
      final span = full == null
          ? 0.0
          : full.width - desktopMiniPlayerSize.width;
      final progress = !mini
          ? 0.0
          : settled || span <= 0
          ? 1.0
          : ((full!.width - mediaQuery.size.width) / span).clamp(0.0, 1.0);
      final fade = Curves.easeInOut.transform(progress);
      final hidden = mini || low;
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Visibility(
              visible: progress < 1 && !low,
              maintainState: true,
              child: IgnorePointer(
                ignoring: hidden,
                child: ExcludeSemantics(
                  excluding: hidden,
                  child: Opacity(
                    key: const ValueKey('desktop-mini-player-shell-fade'),
                    opacity: 1 - fade,
                    child: RepaintBoundary(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: full?.width,
                        maxWidth: full?.width,
                        minHeight: full?.height,
                        maxHeight: full?.height,
                        child: MediaQuery(
                          data: full == null
                              ? mediaQuery
                              : mediaQuery.copyWith(size: full),
                          child: window!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (mini)
              IgnorePointer(
                ignoring: progress < 1,
                child: Opacity(
                  key: const ValueKey('desktop-mini-player-fade'),
                  opacity: fade,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: SizedBox(
                      width: settled
                          ? mediaQuery.size.width
                          : desktopMiniPlayerSize.width,
                      child: KeyedSubtree(
                        key: const ValueKey('desktop-mini-player'),
                        child: DesktopMiniPlayer(fills: settled),
                      ),
                    ),
                  ),
                ),
              ),
            if (low)
              const KeyedSubtree(
                key: ValueKey('desktop-low-window-player'),
                child: DesktopMiniPlayer(fills: true, windowed: true),
              ),
          ],
        ),
      );
    },
    child: Builder(builder: (context) => _nowPlayingOrShell(context, show)),
  );

  /// The window's size before the mini player shrank it.
  static Size? _fullWindowSize;

  /// Now Playing covers the whole window. The destinations keep their state
  /// underneath, but stop painting and ticking once it has opened.
  Widget _nowPlayingOrShell(BuildContext context, bool showPlayer) =>
      ValueListenableBuilder<bool>(
        valueListenable: desktopNowPlayingOpen,
        builder: (context, nowPlayingOpen, shell) => _NowPlayingTransition(
          open: nowPlayingOpen && showPlayer,
          shell: shell!,
          nowPlaying: MotionRegion(area: MotionArea.player, child: nowPlaying),
        ),
        child: _WindowBreakpoints(
          builder: (context, breakpoints) => _titleBarColored(
            context,
            _shell(context, showPlayer, breakpoints),
          ),
        ),
      );

  /// A native title bar takes the color it sits on: the Mornye sidebar's,
  /// or the window's around the Material rail. The app's own window buttons
  /// sit on the page, or on the sidebar in a right-to-left language.
  Widget _titleBarColored(BuildContext context, Widget shell) =>
      ValueListenableBuilder<Color?>(
        valueListenable: ShellNavigationService.chromeSurface,
        builder: (context, tint, shell) {
          final surface = Theme.of(context).colorScheme.surface;
          return PageGroundBuilder(
            surface: surface,
            builder: (context, ground, shell) => DesktopTitleBarColor(
              layer: 1,
              color: !context.isMornye
                  ? ground
                  : desktopOwnTitleBarFor(context) &&
                        !_underWindowButtons(context)
                  ? tint ?? surface
                  : DesktopSidebar.panelColor(context, tint),
              child: shell!,
            ),
            child: shell,
          );
        },
        child: shell,
      );

  Widget _shell(
    BuildContext context,
    bool showPlayer,
    _ShellBreakpoints breakpoints,
  ) {
    final narrow = breakpoints.narrow;
    final navigation = narrow
        ? _NarrowNavigation(
            destinations: destinations,
            selected: selected,
            onSelected: onSelected,
          )
        : null;
    if (context.isMornye) {
      Widget sidebar({bool icons = false}) {
        // A choice in the drawer closes it.
        void left() => desktopSidebarDrawerOpen.value = false;
        final openLink = onOpenLibraryLink;
        final openProfile = onOpenProfile;
        return DesktopSidebar(
          destinations: destinations,
          selected: selected,
          onSelected: (tab) {
            left();
            onSelected(tab);
          },
          libraryLinks: libraryLinks,
          onOpenLibraryLink: openLink == null
              ? null
              : (id) {
                  left();
                  openLink(id);
                },
          onOpenProfile: openProfile == null
              ? null
              : () {
                  left();
                  openProfile();
                },
          icons: icons,
        );
      }

      // The sidebar stands full height against the window's edges. A narrow
      // window opens it over the page.
      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (narrow)
                  const SizedBox.shrink()
                else
                  _SidebarRoom(
                    builder: ({required icons}) => sidebar(icons: icons),
                  ),
                Expanded(
                  key: const ValueKey('desktop-content'),
                  child: _DesktopContentArea(
                    inspectorFitsBeside: breakpoints.besideFits,
                    body: body,
                    player: MotionRegion(
                      area: MotionArea.player,
                      child: playerBar,
                    ),
                    showPlayer: showPlayer,
                    navigation: navigation,
                  ),
                ),
              ],
            ),
            if (narrow) _SidebarDrawer(child: sidebar()),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (narrow)
          const SizedBox.shrink()
        else
          // The page's own color, so the rail's panel floats on the window.
          PageGroundBuilder(
            surface: Theme.of(context).colorScheme.surface,
            builder: (_, color, child) =>
                ColoredBox(color: color, child: child),
            child: Column(
              children: [
                // The traffic lights sit above the rail, in at least the
                // window width the rail has at the default size.
                if (desktopTitleBarInContentFor(context))
                  SizedBox(
                    height: desktopTitleBarHeightFor(context),
                    width: math.max(
                      desktopWindowControlsWidthFor(context),
                      desktopCollapsedRailWidth / AdaptiveUiScale.of(context),
                    ),
                    child: const DesktopWindowDragArea(zoomOnDoubleClick: true),
                  )
                else if (_underWindowButtons(context))
                  SizedBox(height: desktopTitleBarHeightFor(context)),
                // Expanded by default and always collapsed below
                // [desktopExpandedRailBreakpoint]; the rail's menu button and
                // the sidebar shortcut toggle it in wider windows.
                Expanded(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: desktopSidebarCollapsed,
                    builder: (context, collapsed, _) {
                      final wide = breakpoints.wide;
                      return DesktopNavigationRail(
                        destinations: destinations,
                        selected: selected,
                        onSelected: onSelected,
                        extended: !collapsed && wide,
                        onToggleExtended: wide ? toggleDesktopSidebar : null,
                        onOpenLibraryLink: onOpenLibraryLink,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          key: const ValueKey('desktop-content'),
          child: _DesktopContentArea(
            inspectorFitsBeside: breakpoints.besideFits,
            body: DesktopPlayerTuck(page: selected, child: body),
            player: MotionRegion(area: MotionArea.player, child: playerBar),
            showPlayer: showPlayer,
            navigation: navigation,
          ),
        ),
      ],
    );
  }
}

/// Whether the navigation has the window buttons over it: they stay at the
/// window's right, where a right-to-left language puts the navigation.
bool _underWindowButtons(BuildContext context) =>
    desktopOwnTitleBarFor(context) &&
    Directionality.of(context) == TextDirection.rtl;

/// Tells messages how high to float over the pane's bottom edge, where it
/// lies, and how far the pane is from the window's sides.
class _MessageRoom extends StatefulWidget {
  const _MessageRoom({required this.lift, required this.end});

  /// The room the floating player and the window's bottom bar take.
  final double lift;

  /// What an inspector over the pane takes from the player.
  final double end;

  @override
  State<_MessageRoom> createState() => _MessageRoomState();
}

class _MessageRoomState extends State<_MessageRoom> {
  static const _wholeWindow = (start: 0.0, end: 0.0);

  /// The room that speaks now: one that leaves as the window changes its
  /// form must not clear what its successor said.
  static _MessageRoomState? _current;

  /// The pane's width as last measured.
  double? _width;

  @override
  void initState() {
    super.initState();
    _current = this;
    desktopNowPlayingOpen.addListener(_report);
    _report();
  }

  @override
  void didUpdateWidget(_MessageRoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lift != oldWidget.lift || widget.end != oldWidget.end) {
      _report();
    }
  }

  @override
  void dispose() {
    desktopNowPlayingOpen.removeListener(_report);
    if (_current == this) _current = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current != null) return;
      messageLift.value = 0;
      messagePane.value = _wholeWindow;
    });
    super.dispose();
  }

  /// After the frame, since a message on screen follows the value.
  void _report() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    // Now Playing covers the player with the rest of the window.
    final covered = desktopNowPlayingOpen.value;
    messageLift.value = covered ? 0 : widget.lift;
    messagePane.value = covered ? _wholeWindow : _paneInWindow();
  });

  /// The pane against the shell's Scaffold, which shows the messages.
  ({double start, double end}) _paneInWindow() {
    final pane = context.findRenderObject();
    final window = context
        .findAncestorStateOfType<ScaffoldState>()
        ?.context
        .findRenderObject();
    if (pane is! RenderBox || window is! RenderBox || !pane.hasSize) {
      return _wholeWindow;
    }
    final left = pane.localToGlobal(Offset.zero, ancestor: window).dx;
    final right = window.size.width - left - pane.size.width;
    return Directionality.of(context) == TextDirection.rtl
        ? (start: right, end: left + widget.end)
        : (start: left, end: right + widget.end);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth != _width) {
        _width = constraints.maxWidth;
        _report();
      }
      return const SizedBox.shrink();
    },
  );
}

/// The Material island over the bottom of the pane. It rises into place on
/// the surface spring and drops away on M3's standard accelerate curve.
class _IslandPresence extends StatefulWidget {
  const _IslandPresence({
    required this.shown,
    this.bottom = 0,
    required this.child,
  });

  final bool shown;

  /// What the window's bottom bar takes under the island.
  final double bottom;
  final Widget child;

  @override
  State<_IslandPresence> createState() => _IslandPresenceState();
}

class _IslandPresenceState extends State<_IslandPresence>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.shown ? 1 : 0,
  );

  @override
  void didUpdateWidget(_IslandPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown == oldWidget.shown) return;
    if (widget.shown) {
      final motion = AppMotion.surface(context);
      _controller.animateTo(1, duration: motion.duration, curve: motion.curve);
    } else if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0;
    } else {
      _controller.animateBack(
        0,
        duration: MotionPace.duration(const Duration(milliseconds: 200)),
        curve: Easing.standardAccelerate,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, island) {
      final value = _controller.value;
      if (value == 0) return const SizedBox.shrink();
      // It slides out past the window's edge, shadow and pill and all.
      return Transform.translate(
        offset: Offset(
          0,
          (1 - value) *
              (DesktopPlayerBar.insetOf(context) +
                  (desktopSleepPillUp.value
                      ? DesktopPlayerBar.sleepPillRoom
                      : 0) +
                  widget.bottom),
        ),
        child: island,
      );
    },
  );
}

/// How far the computer's Now Playing has opened, from 0 (closed) to 1
/// (open), so its own parts can move with the window's transition.
class DesktopNowPlayingProgress extends InheritedWidget {
  const DesktopNowPlayingProgress({
    super.key,
    required this.progress,
    required super.child,
  });

  final Animation<double> progress;

  /// The transition's progress, or null outside the shell.
  static Animation<double>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DesktopNowPlayingProgress>()
      ?.progress;

  @override
  bool updateShouldNotify(DesktopNowPlayingProgress oldWidget) =>
      progress != oldWidget.progress;
}

/// Opens and closes the full-window Now Playing over [shell]. Material fades
/// it in on the effects spring while it rises 24dp on the slow spatial
/// spring and exits with a shorter eased fade.
/// Mornye slides it, opaque, up from the window's bottom and back down, as
/// the reference app does. The shell keeps painting until the entrance ends and
/// Now Playing stays mounted until the exit ends, so either can reverse
/// midway (Esc during the entrance). Reduced motion swaps at once.
class _NowPlayingTransition extends StatefulWidget {
  const _NowPlayingTransition({
    required this.open,
    required this.shell,
    required this.nowPlaying,
  });

  final bool open;
  final Widget shell;
  final Widget nowPlaying;

  @override
  State<_NowPlayingTransition> createState() => _NowPlayingTransitionState();
}

class _NowPlayingTransitionState extends State<_NowPlayingTransition>
    with SingleTickerProviderStateMixin {
  static const double _rise = 24;

  /// The resting value of [_fade] and [_move] before the first entrance.
  /// The entrances themselves are the style's springs; reduced motion
  /// opens and closes at once.
  static const _initialEntrance = AppMotionSpec(
    Duration(milliseconds: 220),
    Curves.easeOutCubic,
  );

  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
  )..addStatusListener(_updateVisibility);

  // Only the endpoints hide the shell or unmount the player. Between them
  // the player's transform and fade can move without rebuilding focus.
  void _updateVisibility(AnimationStatus status) {
    if (status.isCompleted || status.isDismissed) setState(() {});
  }

  // The entrance in use: the fade covers the first [_fadeEnd] of it.
  AppMotionSpec _fade = _initialEntrance;
  AppMotionSpec _move = _initialEntrance;
  double _fadeEnd = 1;
  double _distance = 0;

  // Where the entrance started, so opening it during the exit goes on from
  // what is shown.
  double _enterFrom = 0;
  double _enterOpacity = 0;

  // Where the exit started, so Esc during the entrance fades out from
  // there instead of jumping to the exit's start.
  double _exitFrom = 1;
  double _exitOpacity = 1;
  double _exitOffset = 0;
  Curve _exitCurve = Easing.standardAccelerate;

  bool _slides = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _controller.isAnimating) {
      _controller.value = widget.open ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(_NowPlayingTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.open ? 1 : 0;
      return;
    }
    // Mornye slides the whole player up from the window's bottom and back
    // down, eased over 300 ms both ways, from where it is.
    _slides = context.isMornye;
    if (_slides) {
      final slide = MotionPace.duration(const Duration(milliseconds: 300));
      _controller.duration = slide;
      _controller.reverseDuration = slide;
      widget.open ? _controller.forward() : _controller.reverse();
      return;
    }
    if (widget.open) {
      final leaving = _controller.value > 0;
      _enterFrom = _controller.value;
      _enterOpacity = leaving ? _leavingOpacity(_enterFrom) : 0;
      _fade = AppMotion.effects(context, _initialEntrance);
      _move = AppMotion.spatialSlow(context, _initialEntrance);
      _distance = leaving
          ? _exitOffset
          : materialExpressiveEnabled(context)
          ? _rise
          : 0;
      // Mornye only fades, so its entrance ends with the fade.
      final entrance = _distance == 0 || _fade.duration > _move.duration
          ? _fade.duration
          : _move.duration;
      _fadeEnd = _fade.duration.inMicroseconds / entrance.inMicroseconds;
      _controller.duration = entrance;
      _controller.forward();
    } else {
      _exitFrom = _controller.value;
      _exitOpacity = _entranceOpacity(_exitFrom);
      _exitOffset = _entranceOffset(_exitFrom);
      _exitCurve = context.isMornye
          ? MornyeMotion.effectsFast.curve
          : Easing.standardAccelerate;
      _controller.reverseDuration = MotionPace.duration(
        context.isMornye
            ? const Duration(milliseconds: 160)
            : const Duration(milliseconds: 200),
      );
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _entered(double t) =>
      _enterFrom >= 1 ? 1 : (t - _enterFrom) / (1 - _enterFrom);

  double _entranceOpacity(double t) =>
      _enterOpacity +
      (1 - _enterOpacity) *
          _fade.curve.transform((_entered(t) / _fadeEnd).clamp(0.0, 1.0));

  double _entranceOffset(double t) =>
      _distance * (1 - _move.curve.transform(_entered(t).clamp(0.0, 1.0)));

  double _leavingOpacity(double t) => _exitFrom <= 0
      ? 0
      : _exitOpacity *
            (1 - _exitCurve.transform((1 - t / _exitFrom).clamp(0.0, 1.0)));

  Widget _movePlayer(BuildContext context, Widget? child) {
    final t = _controller.value;
    if (_slides) {
      return FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeInOut.transform(t)),
        child: child,
      );
    }
    final opacity = widget.open ? _entranceOpacity(t) : _leavingOpacity(t);
    return Transform.translate(
      offset: Offset(0, widget.open ? _entranceOffset(t) : _exitOffset),
      child: Opacity(
        key: const ValueKey('desktop-now-playing-fade'),
        opacity: opacity.clamp(0.0, 1.0),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shellChild = RepaintBoundary(
      child: IgnorePointer(
        ignoring: widget.open,
        child: ExcludeFocus(excluding: widget.open, child: widget.shell),
      ),
    );
    final nowPlayingChild = RepaintBoundary(
      child: KeyedSubtree(
        key: const ValueKey('desktop-now-playing'),
        child: DesktopNowPlayingProgress(
          progress: _controller,
          child: widget.nowPlaying,
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !widget.open || !_controller.isCompleted,
          maintainState: true,
          child: shellChild,
        ),
        // Focus leaves either surface as soon as the other opens, so a
        // field underneath cannot take Space while the player moves.
        if (widget.open || !_controller.isDismissed)
          IgnorePointer(
            ignoring: !widget.open,
            child: ExcludeFocus(
              excluding: !widget.open,
              child: AnimatedBuilder(
                animation: _controller,
                builder: _movePlayer,
                child: nowPlayingChild,
              ),
            ),
          ),
      ],
    );
  }
}

typedef _ShellBreakpoints = ({bool wide, bool besideFits, bool narrow});

/// Builds the shell again only when the window crosses a breakpoint, so a
/// resize frame does not build the sidebar, rail and inspectors again.
class _WindowBreakpoints extends StatefulWidget {
  const _WindowBreakpoints({required this.builder});

  final Widget Function(BuildContext context, _ShellBreakpoints breakpoints)
  builder;

  @override
  State<_WindowBreakpoints> createState() => _WindowBreakpointsState();
}

class _WindowBreakpointsState extends State<_WindowBreakpoints> {
  _ShellBreakpoints? _breakpoints;
  Widget? _shell;

  @override
  void didUpdateWidget(_WindowBreakpoints oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shell = null;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final breakpoints = (
      wide: width >= desktopExpandedRailBreakpoint,
      besideFits: width >= desktopInspectorBesideBreakpoint,
      narrow: width < desktopNarrowBreakpoint,
    );
    if (breakpoints != _breakpoints) {
      _breakpoints = breakpoints;
      _shell = null;
    }
    // A Builder of its own, so the shell's other dependencies rebuild it.
    return _shell ??= Builder(
      builder: (context) => widget.builder(context, breakpoints),
    );
  }
}

/// Gives [child] the size of the space it lays out in, so width-based layout
/// (centered columns, grids) measures the pane rather than the whole window.
/// [bottomInset] becomes the bottom padding, which pages add after their
/// last row ([NavBarInset]) so it scrolls clear of the floating player.
class _PaneMediaQuery extends StatelessWidget {
  const _PaneMediaQuery({required this.child, this.bottomInset = 0});

  final Widget child;
  final double bottomInset;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final mediaQuery = MediaQuery.of(context);
      final rtl = Directionality.of(context) == TextDirection.rtl;
      var data = mediaQuery
          .copyWith(size: Size(constraints.maxWidth, constraints.maxHeight))
          .removePadding(
            removeLeft: !rtl,
            removeRight: rtl,
            removeBottom: true,
          );
      if (bottomInset > 0) {
        data = data.copyWith(
          padding: data.padding.copyWith(bottom: bottomInset),
          viewPadding: data.viewPadding.copyWith(bottom: bottomInset),
        );
      }
      return MediaQuery(data: data, child: child);
    },
  );
}

/// The narrowest pane that fits the Mornye capsule beside the glass inspector.
const double _capsuleBesideInspectorWidth = mornyeGlassInspectorWidth + 520;

/// The content pane, the trailing inspector and the floating player. The top
/// of the pane is the window's title bar row, where a drag moves the window.
/// Pages bring their own search fields (Home, Library), so there is no shell
/// search bar above them.
class _DesktopContentArea extends ConsumerWidget {
  const _DesktopContentArea({
    required this.inspectorFitsBeside,
    required this.body,
    required this.player,
    required this.showPlayer,
    this.navigation,
  });

  /// Whether the window is wide enough for the inspector beside the pane.
  final bool inspectorFitsBeside;
  final Widget body;

  /// Floats over the bottom of the pane while [showPlayer].
  final Widget player;
  final bool showPlayer;

  /// The bar at the bottom of a narrow window, under the player.
  final Widget? navigation;

  static final Listenable _chromeListenable = Listenable.merge([
    desktopInspectorPanel,
    desktopWindowFullScreen,
  ]);

  double _navigationInset(BuildContext context) =>
      navigation == null ? 0 : _NarrowNavigation.insetOf(context);

  double _bottomInset(BuildContext context, {required bool bar}) =>
      _navigationInset(context) + (bar ? DesktopPlayerBar.insetOf(context) : 0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docks = watchDockedLook(context, ref) != null;
    reportDesktopPlayerDocks(docks);
    final mornye = context.isMornye;
    Widget pagesOver(double playerInset) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A semantics container keeps the tab navigators'
        // modal barriers from hiding the sidebar.
        Expanded(
          key: const ValueKey('desktop-pages'),
          child: Semantics(
            container: true,
            child: _WithSleepPill(
              child: body,
              builder: (context, room, body) => _PaneMediaQuery(
                bottomInset: playerInset + room,
                child: body!,
              ),
            ),
          ),
        ),
      ],
    );
    // One for each bottom inset, so a panel's own changes leave them be.
    final pages = <bool, Widget>{};
    return ListenableBuilder(
      listenable: _chromeListenable,
      builder: (context, _) {
        final chosen = showPlayer ? desktopInspectorPanel.value : null;
        // A docked player shows the lyrics and Up Next in itself.
        final panel = chosen == null
            ? null
            : docks
            ? DesktopInspectorPanel.player
            : chosen == DesktopInspectorPanel.player
            ? null
            : chosen;
        // It stands in for the bar at the bottom of the page.
        final bar = showPlayer && panel != DesktopInspectorPanel.player;
        final page = pages[bar] ??= pagesOver(_bottomInset(context, bar: bar));
        // Material keeps the inspector beside a page with room left for it,
        // and floats it over the page as a side sheet otherwise.
        if (!mornye) {
          final panes = <bool, Widget>{};
          return LayoutBuilder(
            builder: (context, area) {
              final floats = materialInspectorFloats(
                area.maxWidth,
                width: docks ? lookDockWidth : desktopInspectorWidth,
              );
              reportDesktopInspectorFloats(floats);
              return panes[floats] ??= _pane(
                context,
                panel,
                page,
                floats,
                bar: bar,
              );
            },
          );
        }
        reportDesktopInspectorFloats(!inspectorFitsBeside);
        return _pane(context, panel, page, !inspectorFitsBeside, bar: bar);
      },
    );
  }

  static Widget _inspector(
    BuildContext context,
    DesktopInspectorPanel panel, {
    bool overlay = false,
  }) => panel == DesktopInspectorPanel.player
      ? LookSideDock(
          top:
              desktopTitleBarInContentFor(context) || desktopOwnTitleBarPlatform
              ? desktopTitleBarHeightFor(context) - LookPanel.room
              : 0,
        )
      : DesktopInspector(panel: panel, overlay: overlay);

  /// The pane with the inspector beside it or, when [overlayInspector],
  /// over it.
  Widget _pane(
    BuildContext context,
    DesktopInspectorPanel? panel,
    Widget pages,
    bool overlayInspector, {
    required bool bar,
  }) {
    final playerInset = _bottomInset(context, bar: bar);
    final navigationInset = _navigationInset(context);
    final mornye = context.isMornye;
    Widget buildContent(bool beside) {
      final inspectorRoom = mornye && beside && panel != null
          ? mornyeGlassInspectorWidth
          : 0.0;
      final stack = Stack(
        fit: StackFit.expand,
        children: [
          pages,
          // The page ends under the player and the bar, not between them, and
          // under the sleep timer's pill.
          if (navigation != null)
            _WithSleepPill(
              child: const FloatingChromeFade(),
              builder: (context, room, fade) {
                final motion = AppMotion.surface(context);
                return AnimatedPositioned(
                  key: const ValueKey('desktop-narrow-fade'),
                  duration: motion.duration,
                  curve: motion.curve,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: playerInset + room,
                  child: fade!,
                );
              },
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 0,
            child: _WithSleepPill(
              builder: (context, room, _) =>
                  _MessageRoom(lift: playerInset + room, end: inspectorRoom),
            ),
          ),
          if (mornye && showPlayer)
            Positioned(
              left: 0,
              right: 0,
              bottom: navigation == null
                  ? DesktopPlayerBar.floatingMargin
                  : navigationInset + 8,
              child: _CapsuleRoom(
                end: inspectorRoom,
                floats: overlayInspector,
                child: LayoutBuilder(
                  builder: (context, constraints) => Center(
                    child: SizedBox(
                      width: DesktopPlayerBar.floatingWidth(
                        constraints.maxWidth,
                      ),
                      child: player,
                    ),
                  ),
                ),
              ),
            ),
          if (!mornye) ...[
            Positioned.fill(
              child: _InspectorScrim(open: overlayInspector && panel != null),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: navigation == null
                  ? DesktopPlayerBar.islandMargin
                  : navigationInset + 8,
              height:
                  DesktopPlayerBar.islandHeight +
                  DesktopPlayerBar.sleepPillRoom,
              child: _IslandPresence(
                shown: bar,
                bottom: navigationInset,
                child: player,
              ),
            ),
          ],
          if (navigation != null)
            Positioned(
              key: const ValueKey('desktop-narrow-navigation'),
              left: _NarrowNavigation._margin,
              right: _NarrowNavigation._margin,
              bottom: _NarrowNavigation._margin,
              height: navigationInset - _NarrowNavigation._margin,
              child: navigation!,
            ),
          // A narrow window's inspector floats above the player.
          PositionedDirectional(
            top: 0,
            bottom: beside ? 0 : playerInset,
            end: 0,
            width: mornye
                ? mornyeGlassInspectorWidth
                : panel == DesktopInspectorPanel.player
                ? lookDockWidth
                : desktopInspectorWidth,
            child: _WithSleepPill(
              builder: (context, room, inspector) {
                final motion = AppMotion.surface(context);
                return AnimatedPadding(
                  padding: EdgeInsets.only(bottom: room),
                  duration: motion.duration,
                  curve: motion.curve,
                  child: inspector,
                );
              },
              child: DesktopInspectorTransition(
                key: const ValueKey('desktop-inspector-overlay'),
                panel: overlayInspector ? panel : null,
                elsewhere: overlayInspector ? null : panel,
                overlay: true,
                builder: (context, panel) =>
                    _inspector(context, panel, overlay: true),
              ),
            ),
          ),
        ],
      );
      return stack;
    }

    // Mornye's glass runs the window's height and the capsule moves
    // beside it, while the pane has room for the two.
    Widget? besideContent;
    Widget? stackedContent;
    final content = LayoutBuilder(
      builder: (context, pane) {
        final content =
            mornye &&
                overlayInspector &&
                pane.maxWidth >= _capsuleBesideInspectorWidth
            ? (besideContent ??= buildContent(true))
            : (stackedContent ??= buildContent(false));
        return desktopOwnTitleBarPlatform
            ? DesktopWindowButtonRoom(
                rightInset: _AreaWidth.rightInsetOf(context, pane.maxWidth),
                child: content,
              )
            : content;
      },
    );
    // One structure for every state, so opening the inspector never
    // remounts the destinations.
    final pane = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: content),
        DesktopInspectorTransition(
          key: const ValueKey('desktop-inspector-beside'),
          panel: overlayInspector ? null : panel,
          elsewhere: overlayInspector ? panel : null,
          builder: _inspector,
        ),
      ],
    );
    if (desktopOwnTitleBarPlatform) {
      return LayoutBuilder(
        builder: (context, area) =>
            _AreaWidth(width: area.maxWidth, child: pane),
      );
    }
    if (!desktopTitleBarInContentFor(context)) return pane;
    // Pages keep their clicks in the title bar row; a drag that starts on
    // it moves the window.
    return Stack(
      fit: StackFit.expand,
      children: [
        // Without a sidebar under them the traffic lights get a row of their
        // own over the page, in the page's colour.
        if (navigation != null && !mornye)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: desktopTitleBarHeightFor(context) - 8,
            child: PageGroundBuilder(
              surface: Theme.of(context).colorScheme.surface,
              builder: (_, ground, _) => ColoredBox(color: ground),
            ),
          ),
        Padding(
          key: const ValueKey('desktop-pane'),
          padding: EdgeInsets.only(
            top: navigation == null ? 0 : desktopTitleBarHeightFor(context) - 8,
          ),
          child: pane,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: desktopTitleBarHeightFor(context),
          child: const DesktopWindowDragArea(),
        ),
      ],
    );
  }
}

/// Builds with the room the running sleep timer's pill takes over the
/// player, 0 while there is none.
class _WithSleepPill extends StatelessWidget {
  const _WithSleepPill({required this.builder, this.child});

  final Widget Function(BuildContext context, double room, Widget? child)
  builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: desktopSleepPillUp,
    child: child,
    builder: (context, up, child) =>
        builder(context, up ? DesktopPlayerBar.sleepPillRoom : 0, child),
  );
}

/// Keeps the Mornye capsule clear of the glass inspector over its pane. It
/// eases aside as the inspector opens; one that only starts or stops
/// floating leaves the capsule where it is.
class _CapsuleRoom extends StatefulWidget {
  const _CapsuleRoom({
    required this.end,
    required this.floats,
    required this.child,
  });

  final double end;

  /// Whether an inspector floats over the pane in this window.
  final bool floats;
  final Widget child;

  @override
  State<_CapsuleRoom> createState() => _CapsuleRoomState();
}

class _CapsuleRoomState extends State<_CapsuleRoom> {
  bool _still = false;

  @override
  void didUpdateWidget(_CapsuleRoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.end != oldWidget.end) {
      _still = widget.floats != oldWidget.floats;
    }
  }

  @override
  Widget build(BuildContext context) {
    final motion = desktopInspectorMotion(context);
    return AnimatedPadding(
      duration: _still || MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : motion.duration,
      curve: motion.curve,
      padding: EdgeInsetsDirectional.only(end: widget.end),
      child: widget.child,
    );
  }
}

/// The width [_DesktopContentArea] has for its pane and the inspector.
class _AreaWidth extends InheritedWidget {
  const _AreaWidth({required this.width, required super.child});

  final double width;

  /// How far the right edge of a pane [pane] wide is from the window's: the
  /// inspector is between them, or a right-to-left window's navigation.
  static double rightInsetOf(BuildContext context, double pane) {
    final area = context
        .dependOnInheritedWidgetOfExactType<_AreaWidth>()!
        .width;
    return Directionality.of(context) == TextDirection.rtl
        ? math.max(0, MediaQuery.sizeOf(context).width - area)
        : area - pane;
  }

  @override
  bool updateShouldNotify(_AreaWidth oldWidget) => width != oldWidget.width;
}

/// Material's scrim while the inspector floats over the page as a side
/// sheet: a click on the page closes the sheet rather than reaching it.
class _InspectorScrim extends StatelessWidget {
  const _InspectorScrim({required this.open});

  final bool open;

  static void _close() => desktopInspectorPanel.value = null;

  @override
  Widget build(BuildContext context) {
    final motion = desktopInspectorMotion(context);
    return IgnorePointer(
      ignoring: !open,
      child: Semantics(
        label: open
            ? MaterialLocalizations.of(context).modalBarrierDismissLabel
            : null,
        onTap: open ? _close : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _close,
          child: AnimatedOpacity(
            opacity: open ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : motion.duration,
            curve: motion.curve,
            child: ColoredBox(
              color: Theme.of(
                context,
              ).colorScheme.scrim.withValues(alpha: 0.12),
            ),
          ),
        ),
      ),
    );
  }
}

int _positionOf(List<DesktopDestination> destinations, ShellTab tab) =>
    destinations.indexWhere((destination) => destination.tab == tab) + 1;

/// The Mornye source-list sidebar: a rounded panel
/// inset from the window edges, with the window controls on top, then Search
/// and the top-level destinations, the Library pages and the user's playlists
/// under section headings, and the account row pinned at the bottom with
/// Settings beside it and the Store over it. The panel takes a tint from the
/// page's artwork color when the page sets one. With [icons] it shows its
/// icons and the playlists' covers alone, named by tooltips.
///
/// Without [onOpenLibraryLink] it lists the destinations alone, Library
/// included.
class DesktopSidebar extends ConsumerWidget {
  const DesktopSidebar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    this.libraryLinks = const [],
    this.onOpenLibraryLink,
    this.onOpenProfile,
    this.icons = false,
  });

  /// Width of the panel until its edge is dragged.
  static const double width = 208;

  /// The narrowest the panel gets, from a 652 dp window down.
  static const double narrowestWidth = 160;

  /// The widest it can be dragged to.
  static const double widestWidth = 320;

  /// The panel's width in a window [windowWidth] dp wide. Under 700 dp,
  /// which only a larger Interface size reaches, it leaves the page room.
  static double widthFor(double windowWidth, {double? chosen}) =>
      (windowWidth - 492).clamp(narrowestWidth, chosen ?? width);

  /// The panel's width with its icons alone, which stay where the whole
  /// list has them. On macOS the traffic lights fit over it.
  static double iconsWidth(BuildContext context) =>
      desktopTitleBarInContentFor(context)
      ? math.max(75, desktopWindowControlsWidthFor(context))
      : 75;

  final List<DesktopDestination> destinations;
  final ShellTab? selected;
  final ValueChanged<ShellTab> onSelected;

  /// Whether only the icons show.
  final bool icons;

  /// The Library pages under the Library heading. The first stands for the
  /// Library destination and takes its place and shortcut.
  final List<DesktopSidebarLink> libraryLinks;

  /// Opens a Library link, All Playlists or a playlist by its link id.
  final ValueChanged<String>? onOpenLibraryLink;

  /// Opens the profile from the account row. Without it the row opens
  /// Settings.
  final VoidCallback? onOpenProfile;

  /// The panel fill: a step off the page background, tinted by the page's
  /// artwork color ([ShellNavigationService.chromeSurface]) when it has one.
  /// How the panel's tint follows a page's backdrop.
  static AppMotionSpec tintCrossFade(BuildContext context) =>
      _SidebarBackdrop.crossFade(context);

  static Color panelColor(BuildContext context, Color? tint) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    // Pure black keeps the sidebar gray it had before 5.5.
    final base = !dark
        ? const Color(0xffefeff3)
        : MornyeTheme.pureBlackOf(context)
        ? const Color(0xff1e1e20)
        : const Color(0xff282828);
    if (tint == null) return base;
    return Color.lerp(base, tint, dark ? 0.32 : 0.18)!;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final openLink = onOpenLibraryLink;
    final links = openLink == null
        ? const <DesktopSidebarLink>[]
        : libraryLinks;
    final playlists = openLink == null
        ? const <UserPlaylistCollection>[]
        : ref.watch(desktopSidebarPlaylistsProvider);
    Widget destinationRow(DesktopDestination destination) {
      final search = destination.tab == ShellTab.search;
      return _SidebarRow(
        // Search focuses its field, as Command-F does.
        key: search ? const ValueKey('desktop-sidebar-search') : null,
        icon: destination.icon,
        label: destination.label,
        watchCount: destination.watchCount,
        selected: destination.tab == selected,
        iconOnly: icons,
        onTap: search
            ? () {
                desktopSidebarDrawerOpen.value = false;
                ShellNavigationService.requestSearch();
              }
            : () => onSelected(destination.tab),
      );
    }

    // Search leads the list. The Store is set up once, so it waits at the
    // bottom with Settings.
    final topLevel = [
      for (final tab in [ShellTab.search, ShellTab.home, ShellTab.radio])
        ...destinations.where((destination) => destination.tab == tab),
      if (links.isEmpty)
        ...destinations.where(
          (destination) => destination.tab == ShellTab.library,
        ),
    ];
    final settings = destinations
        .where((destination) => destination.tab == ShellTab.settings)
        .firstOrNull;
    final store = destinations
        .where((destination) => destination.tab == ShellTab.repository)
        .firstOrNull;
    final list = ValueListenableBuilder<String?>(
      valueListenable: desktopSidebarLink,
      builder: (context, openId, _) {
        final current = selected == ShellTab.library
            ? openId ?? links.firstOrNull?.id
            : null;
        Widget linkRow(
          DesktopSidebarLink link, {
          UserPlaylistCollection? playlist,
        }) => _SidebarRow(
          icon: link.icon,
          label: link.label,
          watchCount: link.watchCount,
          selected: link.id == current,
          iconOnly: icons,
          playlist: playlist,
          onTap: () => openLink!(link.id),
        );
        final navigationRows = [
          for (final destination in topLevel) destinationRow(destination),
          if (links.isNotEmpty) ...[
            _SidebarSectionHeader(l10n.navLibrary, line: icons),
            for (final link in links) linkRow(link),
          ],
          if (openLink != null) ...[
            _SidebarSectionHeader(l10n.searchPlaylists, line: icons),
            linkRow(
              DesktopSidebarLink(
                id: DesktopSidebarLink.allPlaylistsId,
                icon: CupertinoIcons.square_grid_2x2,
                label: l10n.desktopAllPlaylists,
              ),
            ),
            linkRow(
              DesktopSidebarLink(
                id: DesktopSidebarLink.lovedId,
                icon: CupertinoIcons.star,
                label: l10n.collectionLoved,
              ),
            ),
          ],
        ];
        return NoScrollbars(
          child: ListView.builder(
            // The list and its icons scroll as one.
            key: const PageStorageKey('desktop-sidebar-list'),
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            itemCount: navigationRows.length + playlists.length,
            itemBuilder: (_, index) {
              if (index < navigationRows.length) return navigationRows[index];
              final playlist = playlists[index - navigationRows.length];
              final id = DesktopSidebarLink.playlistId(playlist.id);
              return DesktopContextMenuRegion(
                onContextMenu: (position) => showSidebarPlaylistMenu(
                  context,
                  ref,
                  playlist,
                  position,
                  onOpen: () => openLink!(id),
                  onDeleted: () {
                    if (desktopSidebarLink.value == id) {
                      openLink!(DesktopSidebarLink.allPlaylistsId);
                    }
                  },
                ),
                child: PlaylistDropTarget(
                  playlist: playlist,
                  radius: _SidebarRow.radius,
                  child: linkRow(
                    DesktopSidebarLink(
                      id: id,
                      icon: CupertinoIcons.music_note_list,
                      label: playlist.name,
                    ),
                    playlist: playlist,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    final panel = ValueListenableBuilder<Color?>(
      valueListenable: ShellNavigationService.chromeSurface,
      // The tint follows the backdrop's crossfade instead of landing in one
      // frame.
      builder: (context, tint, child) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: panelColor(context, tint)),
        duration: _SidebarBackdrop.crossFade(context).duration,
        curve: _SidebarBackdrop.crossFade(context).curve,
        child: child,
        builder: (context, color, child) => DecoratedBox(
          // One piece with the window: only a hairline parts it
          // from the content, and the window's own corners are its corners.
          decoration: BoxDecoration(
            color: color,
            border: BorderDirectional(
              end: BorderSide(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.1),
                width: 0.5,
              ),
            ),
          ),
          child: child,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const _SidebarBackdrop(),
          Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SidebarHeader(icons: icons),
                Expanded(
                  child: _SidebarContent(icons: icons, child: list),
                ),
                if (settings != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: MornyeTheme.metadataDividerColor(context),
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: _SidebarContent(
                      icons: icons,
                      fills: false,
                      child: _SidebarAccountRow(
                        above: store == null ? null : destinationRow(store),
                        icons: icons,
                        settings: settings,
                        settingsSelected: selected == ShellTab.settings,
                        settingsTooltip: desktopDestinationTooltip(
                          context,
                          settings.label,
                          _positionOf(destinations, ShellTab.settings),
                        ),
                        onOpenSettings: () => onSelected(ShellTab.settings),
                        onOpenProfile:
                            onOpenProfile ??
                            () => onSelected(ShellTab.settings),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return SizedBox(width: width, child: panel);
  }
}

/// Extends the page's hero beneath the sidebar's backdrop blur.
///
/// The sidebar and the page are separate panes, so this paints the artwork
/// again rather than sampling the page: a tiny decode, enlarged and mirrored
/// at the seam. The enlargement is the blur, with no filter to rerun on each
/// scroll frame, and the mirror meets the hero's edge with the same colors.
class _SidebarBackdrop extends StatelessWidget {
  const _SidebarBackdrop();

  /// Decoded width; the fewer pixels, the softer the enlarged image.
  static const int _decodeWidth = 48;

  /// The artwork's crossfade, which the panel's tint follows: Mornye's
  /// effects spring, or a cut with reduced motion.
  static AppMotionSpec crossFade(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? const AppMotionSpec(Duration.zero, Curves.linear)
      : MornyeMotion.effects;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: ShellNavigationService.chromeBackdrop,
    builder: (context, source, _) {
      final image = source == null
          ? null
          : coverImageProvider(source, cacheWidth: _decodeWidth);
      final fade = crossFade(context);
      return AnimatedSwitcher(
        duration: fade.duration,
        switchInCurve: fade.curve,
        switchOutCurve: fade.leaving,
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: image == null
            ? const SizedBox.expand()
            : ClipRect(
                key: ValueKey(source),
                child: _SidebarArtwork(image: image),
              ),
      );
    },
  );
}

class _SidebarArtwork extends StatelessWidget {
  const _SidebarArtwork({required this.image});

  final ImageProvider image;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _build(context, sidebarWidth: constraints.maxWidth),
  );

  Widget _build(BuildContext context, {required double sidebarWidth}) {
    final window = MediaQuery.sizeOf(context);
    final hero = Size(
      window.width - sidebarWidth,
      // MornyeArtistHeader's hero height on the desktop.
      (window.height * 0.82).clamp(420.0, 820.0),
    );
    return ValueListenableBuilder<Color?>(
      valueListenable: ShellNavigationService.chromeSurface,
      builder: (context, tint, _) {
        final fill = DesktopSidebar.panelColor(context, tint);
        return AnimatedBuilder(
          animation: ShellNavigationService.chromeBackdropOffset,
          builder: (context, child) => Transform.translate(
            offset: Offset(
              0,
              -ShellNavigationService.chromeBackdropOffset.value,
            ),
            child: child,
          ),
          child: RepaintBoundary(
            child: SizedBox(
              width: sidebarWidth,
              height: hero.height,
              child: ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.topEnd,
                  minWidth: hero.width,
                  maxWidth: hero.width,
                  minHeight: hero.height,
                  maxHeight: hero.height,
                  child: Stack(
                    key: const ValueKey('desktop-sidebar-backdrop'),
                    fit: StackFit.expand,
                    children: [
                      Transform.flip(
                        flipX: true,
                        child: Image(
                          image: image,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          filterQuality: FilterQuality.high,
                          gaplessPlayback: true,
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      // The sidebar glass fades out where the hero ends.
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0, 0.6, 1],
                            colors: [
                              fill.withValues(alpha: 0.42),
                              fill.withValues(alpha: 0.62),
                              fill,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The account row pinned under the sidebar's list: the
/// profile picture and name, which open the profile, then Settings. With
/// [icons] the picture stands under the Settings button.
class _SidebarAccountRow extends ConsumerWidget {
  const _SidebarAccountRow({
    this.above,
    required this.icons,
    required this.settings,
    required this.settingsSelected,
    required this.settingsTooltip,
    required this.onOpenSettings,
    required this.onOpenProfile,
  });

  /// A destination row pinned over the account row, under the same hairline.
  final Widget? above;
  final bool icons;
  final DesktopDestination settings;
  final bool settingsSelected;
  final String settingsTooltip;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final profile = ref.watch(desktopSidebarProfileProvider);
    final name = profile?.name.trim() ?? '';
    // The sidebar is too narrow for the full invitation in long languages,
    // where it ellipsized mid-word; screen readers still hear all of it.
    final label = name.isEmpty ? context.l10n.profileTitle : name;
    final semanticLabel = name.isEmpty ? context.l10n.profileSetUp : name;
    final radius = BorderRadius.circular(_SidebarRow.radius);
    Widget account = Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('desktop-sidebar-account'),
        borderRadius: radius,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        onTap: onOpenProfile,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            mainAxisAlignment: icons
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              if (!icons) const SizedBox(width: 8),
              SizedBox.square(
                dimension: 28,
                child: ProfileAvatar(
                  name: name,
                  photoPath: profile?.photoPath,
                  size: 28,
                ),
              ),
              if (!icons) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (icons) {
      account = Tooltip(
        message: label,
        excludeFromSemantics: true,
        positionDelegate: _SidebarRow.beside(
          Directionality.of(context) == TextDirection.rtl,
        ),
        child: account,
      );
    }
    final settingsButton = Semantics(
      selected: settingsSelected,
      child: AppIconButton(
        key: const ValueKey('desktop-sidebar-settings'),
        tooltip: settingsTooltip,
        isSelected: settingsSelected,
        iconSize: 18,
        color: settingsSelected
            ? colorScheme.primary
            : colorScheme.onSurfaceVariant,
        // A fill marks Settings as open by more than its color.
        style: settingsSelected
            ? IconButton.styleFrom(
                backgroundColor: _SidebarRow.selectionFill(context),
              )
            : null,
        icon: AppIcon(settingsSelected ? settings.selectedIcon : settings.icon),
        onPressed: onOpenSettings,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 12),
      child: _withAbove(
        icons
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [settingsButton, account],
              )
            : Row(
                children: [
                  Expanded(child: account),
                  settingsButton,
                ],
              ),
      ),
    );
  }

  Widget _withAbove(Widget account) {
    final row = above;
    if (row == null) return account;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, const SizedBox(height: 2), account],
    );
  }
}

/// The top of the sidebar panel: on macOS the rest of the title bar row,
/// where the traffic lights sit and a drag moves the window. The button at
/// its end shows the icons alone, or the whole list again.
class _SidebarHeader extends StatelessWidget {
  const _SidebarHeader({required this.icons});

  final bool icons;

  /// Height without a title bar in the content (Windows, Linux).
  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    final shared =
        desktopTitleBarInContentFor(context) || _underWindowButtons(context);
    final row = shared ? desktopTitleBarHeightFor(context) : height;
    final button = AppIconButton(
      key: const ValueKey('desktop-sidebar-toggle'),
      tooltip: desktopTooltip(
        context,
        context.l10n.desktopShortcutToggleSidebar,
        DesktopCommand.toggleSidebar,
      ),
      iconSize: 18,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(30),
        padding: const EdgeInsets.all(5),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const AppIcon(CupertinoIcons.sidebar_left),
      onPressed: () => toggleMornyeSidebar(MediaQuery.sizeOf(context).width),
    );
    // The window's own buttons fill the row over the icons, so there it
    // comes under them.
    final below = icons && shared;
    // It moves there as the panel folds.
    final fold = _SidebarBackdrop.crossFade(context);
    return AnimatedContainer(
      duration: fold.duration,
      curve: fold.curve,
      height: row + (below ? 34 : 0),
      clipBehavior: Clip.none,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DesktopWindowDragArea(
            zoomOnDoubleClick: true,
            child: SizedBox.expand(),
          ),
          AnimatedPositionedDirectional(
            duration: fold.duration,
            curve: fold.curve,
            top: below ? row : 0,
            bottom: 0,
            end: icons ? (DesktopSidebar.iconsWidth(context) - 30) / 2 : 8,
            width: 30,
            child: Center(child: button),
          ),
        ],
      ),
    );
  }
}

/// A sidebar section heading, in the small bold secondary style of macOS
/// source lists. Over icons alone it is a [line] of the same height.
class _SidebarSectionHeader extends StatelessWidget {
  const _SidebarSectionHeader(this.label, {this.line = false});

  final String label;
  final bool line;

  @override
  Widget build(BuildContext context) => line
      ? Stack(
          alignment: Alignment.center,
          children: [
            Visibility.maintain(visible: false, child: _heading(context)),
            Divider(
              height: 1,
              thickness: 0.5,
              indent: 12,
              endIndent: 12,
              color: MornyeTheme.metadataDividerColor(context),
            ),
          ],
        )
      : _heading(context);

  Widget _heading(BuildContext context) => Padding(
    // Measured on the reference: the heading's ink starts 38pt under the
    // row above's and 25.75pt over the row below's.
    padding: const EdgeInsetsDirectional.fromSTEB(6, 14.5, 10, 1),
    child: Semantics(
      header: true,
      child: ValueListenableBuilder<bool>(
        valueListenable: desktopWindowActive,
        builder: (context, active, _) {
          final style = Theme.of(context).textTheme.labelSmall;
          return Text(
            label,
            style: style?.copyWith(
              fontWeight: FontWeight.w600,
              // The Mac's tracking at 11pt, as the reference's headings.
              letterSpacing: 0.06,
              color: active
                  ? null
                  : style.color?.withValues(
                      alpha: (style.color?.a ?? 1) * 0.65,
                    ),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        },
      ),
    ),
  );
}

/// One source-list row: a 32pt row inset 6pt from the
/// panel, an 18pt accent icon and a 13pt label, and an optional count. The
/// selected row gets a rounded translucent fill and a semibold label. With
/// [iconOnly] a tooltip names it and a playlist wears its cover.
class _SidebarRow extends ConsumerWidget {
  const _SidebarRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.watchCount,
    this.iconOnly = false,
    this.playlist,
  });

  /// Row height at the default text size; larger text grows the row.
  static const double height = 32;

  /// Corner radius of the selection fill.
  static const double radius = 8;

  /// The selected row's fill.
  static Color selectionFill(BuildContext context, {bool active = true}) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.onSurface.withValues(
      alpha:
          (scheme.brightness == Brightness.dark ? 0.12 : 0.08) *
          (active ? 1 : 0.5),
    );
  }

  /// Where the tooltips of icons alone stand: beside the sidebar.
  static Offset Function(TooltipPositionContext) beside(bool rtl) => (tip) {
    final reach = tip.targetSize.width / 2 + 14;
    return Offset(
      rtl
          ? tip.target.dx - reach - tip.tooltipSize.width
          : tip.target.dx + reach,
      tip.target.dy - tip.tooltipSize.height / 2,
    );
  };

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int Function(WidgetRef)? watchCount;
  final bool iconOnly;
  final UserPlaylistCollection? playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final borderRadius = BorderRadius.circular(radius);
    final badgeCount = watchCount?.call(ref) ?? 0;
    final badge = badgeCount > 0 ? '$badgeCount' : null;
    final cover = iconOnly ? playlist : null;
    // A row with its label names itself, so it has no tooltip, as in the
    // reference app.
    final row = Semantics(
      button: true,
      selected: selected,
      label: badge == null ? label : '$label, $badge',
      excludeSemantics: true,
      // Source list rows show no hover or press fill; the selection moves
      // on release, in one frame.
      child: InkWell(
        borderRadius: borderRadius,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        onTap: onTap,
        // An inactive window grays the icons, dims the labels and halves
        // the selection, as a native source list does.
        child: ValueListenableBuilder<bool>(
          valueListenable: desktopWindowActive,
          builder: (context, active, _) => Ink(
            decoration: BoxDecoration(
              color: selected ? selectionFill(context, active: active) : null,
              borderRadius: borderRadius,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: height),
              child: iconOnly
                  ? Center(
                      child: Badge(
                        isLabelVisible: badge != null,
                        backgroundColor: colorScheme.primary,
                        smallSize: 6,
                        child: cover != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: SizedBox.square(
                                  dimension: 26,
                                  child: PlaylistCover(
                                    playlist: cover,
                                    size: 26,
                                  ),
                                ),
                              )
                            : AppIcon(
                                icon,
                                size: 19.5,
                                color: active
                                    ? colorScheme.primary
                                    : colorScheme.onSurface.withValues(
                                        alpha: 0.18,
                                      ),
                              ),
                      ),
                    )
                  : Row(
                      children: [
                        // Measured on the reference: icon ink about 16pt,
                        // centered at 37.5pt, and the label at 55pt from the
                        // panel edge.
                        const SizedBox(width: 17.75),
                        AppIcon(
                          icon,
                          size: 19.5,
                          color: active
                              ? colorScheme.primary
                              : colorScheme.onSurface.withValues(alpha: 0.18),
                        ),
                        const SizedBox(width: 7.75),
                        Expanded(
                          child: Text(
                            label,
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: active ? 1 : 0.5,
                              ),
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (badge != null)
                          Text(
                            badge,
                            style: textTheme.labelSmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        const SizedBox(width: 10),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
    if (!iconOnly) return row;
    return Tooltip(
      message: label,
      positionDelegate: beside(Directionality.of(context) == TextDirection.rtl),
      excludeFromSemantics: true,
      child: row,
    );
  }
}
