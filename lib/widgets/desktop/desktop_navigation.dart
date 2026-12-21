import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderProxySliver;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_icon_mark.dart';
import 'package:mornye/widgets/app_snack_bar.dart' show messageLift;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_row_ink.dart';
import 'package:mornye/widgets/desktop/desktop_sidebar_playlist_menu.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/nav_destination_icons.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/no_scrollbars.dart';

/// Window width at which the Material rail shows labels beside its icons.
const double desktopExpandedRailBreakpoint = 1200;

/// Expanded Material rail width.
const double desktopSidebarWidth = 220;

/// Collapsed Material rail width.
const double desktopCollapsedRailWidth = 96;

/// Space between the expanded Material rail's destinations, so adjacent
/// 56dp indicators and hover layers never touch.
const double desktopRailItemGap = 8;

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
  static String playlistId(String id) => 'playlist:$id';

  /// The link that opens the list of every playlist.
  static const allPlaylistsId = 'playlists';

  /// The Library root, which the Material rail's Library destination opens
  /// while a link is open.
  static const libraryRootId = 'library';
}

/// The Library link open in the Mornye sidebar, or null for the Library
/// root, which the first Library link stands for.
final desktopSidebarLink = ValueNotifier<String?>(null);

/// The user's playlists listed in the Mornye sidebar.
final desktopSidebarPlaylistsProvider = Provider<List<UserPlaylistCollection>>(
  (ref) => ref.watch(libraryCollectionsProvider.select((s) => s.playlists)),
);

/// The profile in the Mornye sidebar's account row and on the Material
/// rail's Settings, once it has loaded.
final desktopSidebarProfileProvider = Provider<UserProfile?>(
  (ref) => ref.watch(userProfileProvider).value,
);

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

  Widget _railIcon({
    required bool selected,
    double pictureSize = _RailProfilePicture.size,
  }) {
    if (_wearsProfile) return _RailProfilePicture(diameter: pictureSize);
    final child = AppIcon(selected ? selectedIcon : icon);
    final watch = watchCount;
    if (watch == null) return child;
    return NavigationBadge(watchCount: watch, animate: false, child: child);
  }
}

/// The profile picture in a destination's 24dp icon slot. It reaches past
/// the slot, which keeps its centre in line with the glyphs above it.
class _RailProfilePicture extends ConsumerWidget {
  const _RailProfilePicture({required this.diameter});

  /// As large as the app's icon at the other end of the rail.
  static const double size = 40;

  final double diameter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(desktopSidebarProfileProvider);
    return SizedBox.square(
      dimension: 24,
      child: OverflowBox(
        maxWidth: diameter,
        maxHeight: diameter,
        child: ProfileAvatar(
          name: profile?.name ?? '',
          photoPath: profile?.photoPath,
          size: diameter,
        ),
      ),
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
      builder: (context, dismissed, _) =>
          _window(enabled && (!dismissed || hasTrack)),
    );
  }

  Widget _window(bool show) => ValueListenableBuilder<bool>(
    valueListenable: desktopMiniPlayerOpen,
    builder: (context, mini, window) {
      mini = mini && show;
      final mediaQuery = MediaQuery.of(context);
      if (!mini) _fullWindowSize = mediaQuery.size;
      final full = mini ? _fullWindowSize : null;
      // Follow native resize frames instead of running a second animation
      // clock that could finish before AppKit or a slow Flutter frame.
      final span = full == null
          ? 0.0
          : full.width - desktopMiniPlayerSize.width;
      final progress = !mini
          ? 0.0
          : span <= 0
          ? 1.0
          : ((full!.width - mediaQuery.size.width) / span).clamp(0.0, 1.0);
      final fade = Curves.easeInOut.transform(progress);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Visibility(
              visible: progress < 1,
              maintainState: true,
              child: IgnorePointer(
                ignoring: mini,
                child: ExcludeSemantics(
                  excluding: mini,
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
                      width: desktopMiniPlayerSize.width,
                      child: const KeyedSubtree(
                        key: ValueKey('desktop-mini-player'),
                        child: DesktopMiniPlayer(),
                      ),
                    ),
                  ),
                ),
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
          nowPlaying: nowPlaying,
        ),
        child: _WindowBreakpoints(
          builder: (context, breakpoints) => _titleBarColored(
            context,
            _shell(context, showPlayer, breakpoints),
          ),
        ),
      );

  /// A native title bar takes the navigation's color, so the two read as one
  /// frame around the content.
  Widget _titleBarColored(BuildContext context, Widget shell) =>
      ValueListenableBuilder<Color?>(
        valueListenable: ShellNavigationService.chromeSurface,
        builder: (context, tint, shell) => DesktopTitleBarColor(
          layer: 1,
          color: context.isMornye
              ? DesktopSidebar.panelColor(context, tint)
              : Theme.of(context).colorScheme.surfaceContainer,
          child: shell!,
        ),
        child: shell,
      );

  Widget _shell(
    BuildContext context,
    bool showPlayer,
    _ShellBreakpoints breakpoints,
  ) {
    if (context.isMornye) {
      // The sidebar always shows, full height against the window's edges.
      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SidebarRoom(
              child: DesktopSidebar(
                destinations: destinations,
                selected: selected,
                onSelected: onSelected,
                libraryLinks: libraryLinks,
                onOpenLibraryLink: onOpenLibraryLink,
                onOpenProfile: onOpenProfile,
              ),
            ),
            Expanded(
              key: const ValueKey('desktop-content'),
              child: _DesktopContentArea(
                inspectorFitsBeside: breakpoints.besideFits,
                body: body,
                player: playerBar,
                showPlayer: showPlayer,
              ),
            ),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: Column(
            children: [
              // The traffic lights sit above the rail, in at least the
              // window width the rail has at the default size.
              if (desktopTitleBarInContentFor(context))
                SizedBox(
                  height: desktopTitleBarHeightFor(context),
                  width: math.max(
                    desktopWindowControlsWidthFor(context),
                    (materialExpressiveEnabled(context)
                            ? desktopCollapsedRailWidth
                            : 80) /
                        AdaptiveUiScale.of(context),
                  ),
                  child: const DesktopWindowDragArea(zoomOnDoubleClick: true),
                ),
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
          child: _DesktopContentArea(
            inspectorFitsBeside: breakpoints.besideFits,
            body: DesktopPlayerTuck(page: selected, child: body),
            player: playerBar,
            showPlayer: showPlayer,
          ),
        ),
      ],
    );
  }
}

/// The Material island over the bottom of the pane. It rises into place on
/// the surface spring and drops away on M3's standard accelerate curve, and
/// messages float above it meanwhile.
class _IslandPresence extends StatefulWidget {
  const _IslandPresence({required this.shown, required this.child});

  final bool shown;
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
  void initState() {
    super.initState();
    desktopNowPlayingOpen.addListener(_liftMessages);
    _liftMessages();
  }

  /// After the frame, since a message on screen follows the value.
  void _liftMessages() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    // Now Playing covers the island with the rest of the window.
    messageLift.value = widget.shown && !desktopNowPlayingOpen.value
        ? DesktopPlayerBar.insetOf(context)
        : 0;
  });

  @override
  void didUpdateWidget(_IslandPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown == oldWidget.shown) return;
    _liftMessages();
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
    desktopNowPlayingOpen.removeListener(_liftMessages);
    WidgetsBinding.instance.addPostFrameCallback((_) => messageLift.value = 0);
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
      // It slides out past the window's edge, shadow and all.
      return Transform.translate(
        offset: Offset(0, (1 - value) * DesktopPlayerBar.insetOf(context)),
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
/// spring, which is critically damped, and exits with a shorter eased fade.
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
      _fade = AppMotion.effects(context, _initialEntrance);
      _move = AppMotion.spatialSlow(context, _initialEntrance);
      _distance = materialExpressiveEnabled(context) ? _rise : 0;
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

  double _entranceOpacity(double t) =>
      _fade.curve.transform((t / _fadeEnd).clamp(0.0, 1.0));

  double _entranceOffset(double t) =>
      _distance * (1 - _move.curve.transform(t));

  Widget _movePlayer(BuildContext context, Widget? child) {
    final t = _controller.value;
    if (_slides) {
      return FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeInOut.transform(t)),
        child: child,
      );
    }
    final opacity = widget.open
        ? _entranceOpacity(t)
        : _exitFrom <= 0
        ? 0.0
        : _exitOpacity * (1 - _exitCurve.transform(1 - t / _exitFrom));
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

typedef _ShellBreakpoints = ({bool wide, bool besideFits});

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
class _DesktopContentArea extends StatelessWidget {
  const _DesktopContentArea({
    required this.inspectorFitsBeside,
    required this.body,
    required this.player,
    required this.showPlayer,
  });

  /// Whether the window is wide enough for the inspector beside the pane.
  final bool inspectorFitsBeside;
  final Widget body;

  /// Floats over the bottom of the pane while [showPlayer].
  final Widget player;
  final bool showPlayer;

  static final Listenable _chromeListenable = Listenable.merge([
    desktopInspectorPanel,
    desktopWindowFullScreen,
  ]);

  @override
  Widget build(BuildContext context) {
    final playerInset = showPlayer ? DesktopPlayerBar.insetOf(context) : 0.0;
    final mornye = context.isMornye;
    final pages = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A semantics container keeps the tab navigators'
        // modal barriers from hiding the sidebar.
        Expanded(
          key: const ValueKey('desktop-pages'),
          child: Semantics(
            container: true,
            child: _PaneMediaQuery(bottomInset: playerInset, child: body),
          ),
        ),
      ],
    );
    return ListenableBuilder(
      listenable: _chromeListenable,
      builder: (context, _) {
        final panel = showPlayer ? desktopInspectorPanel.value : null;
        // Material keeps the inspector beside a page with room left for it,
        // and floats it over the page as a side sheet otherwise.
        if (!mornye) {
          final panes = <bool, Widget>{};
          return LayoutBuilder(
            builder: (context, area) {
              final floats = materialInspectorFloats(area.maxWidth);
              reportDesktopInspectorFloats(floats);
              return panes[floats] ??= _pane(context, panel, pages, floats);
            },
          );
        }
        reportDesktopInspectorFloats(!inspectorFitsBeside);
        return _pane(context, panel, pages, !inspectorFitsBeside);
      },
    );
  }

  /// The pane with the inspector beside it or, when [overlayInspector],
  /// over it.
  Widget _pane(
    BuildContext context,
    DesktopInspectorPanel? panel,
    Widget pages,
    bool overlayInspector,
  ) {
    final playerInset = showPlayer ? DesktopPlayerBar.insetOf(context) : 0.0;
    final mornye = context.isMornye;
    Widget buildContent(bool beside) {
      final motion = desktopInspectorMotion(context);
      final stack = Stack(
        fit: StackFit.expand,
        children: [
          pages,
          if (mornye && showPlayer)
            Positioned(
              left: 0,
              right: 0,
              bottom: DesktopPlayerBar.floatingMargin,
              child: AnimatedPadding(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : motion.duration,
                curve: motion.curve,
                padding: EdgeInsetsDirectional.only(
                  end: beside && panel != null ? mornyeGlassInspectorWidth : 0,
                ),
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
              bottom: DesktopPlayerBar.islandMargin,
              height: DesktopPlayerBar.islandHeight,
              child: _IslandPresence(shown: showPlayer, child: player),
            ),
          ],
          // A narrow window's inspector floats above the player.
          PositionedDirectional(
            top: 0,
            bottom: beside ? 0 : playerInset,
            end: 0,
            width: mornye ? mornyeGlassInspectorWidth : desktopInspectorWidth,
            child: DesktopInspectorTransition(
              key: const ValueKey('desktop-inspector-overlay'),
              panel: overlayInspector ? panel : null,
              overlay: true,
              builder: (context, panel) =>
                  DesktopInspector(panel: panel, overlay: true),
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
      builder: (context, pane) =>
          mornye &&
              overlayInspector &&
              pane.maxWidth >= _capsuleBesideInspectorWidth
          ? (besideContent ??= buildContent(true))
          : (stackedContent ??= buildContent(false)),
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
          builder: (context, panel) => DesktopInspector(panel: panel),
        ),
      ],
    );
    if (!desktopTitleBarInContentFor(context)) return pane;
    // Pages keep their clicks in the title bar row; a drag that starts on
    // it moves the window.
    return Stack(
      fit: StackFit.expand,
      children: [
        pane,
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

/// Material 3 Expressive navigation rail for desktop windows: collapsed, or
/// expanded to [desktopSidebarWidth] when [extended], with the Store and
/// Settings anchored at the bottom. The app's icon on top toggles it when
/// [onToggleExtended] is set. Expanded, the user's playlists follow the
/// destinations when [onOpenLibraryLink] opens them.
class DesktopNavigationRail extends ConsumerWidget {
  const DesktopNavigationRail({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.extended,
    this.onToggleExtended,
    this.onOpenLibraryLink,
  });

  final List<DesktopDestination> destinations;
  final ShellTab? selected;
  final ValueChanged<ShellTab> onSelected;
  final bool extended;

  /// Collapses or expands the rail; null hides the app's icon that does it,
  /// as in windows too narrow for the expanded rail.
  final VoidCallback? onToggleExtended;

  /// Opens a playlist ([DesktopSidebarLink.playlistId]) or the list of them
  /// ([DesktopSidebarLink.allPlaylistsId]) in the Library tab.
  final ValueChanged<String>? onOpenLibraryLink;

  /// The side of the app's icon on top of the rail: its mark comes out as
  /// large as the destination glyphs below it.
  static const double _appIconSize = 40;

  Widget _menuButton(BuildContext context) {
    final toggle = onToggleExtended!;
    return AppIconButton(
      key: const ValueKey('desktop-rail-menu'),
      tooltip: desktopTooltip(
        context,
        context.l10n.desktopShortcutToggleSidebar,
        DesktopCommand.toggleSidebar,
      ),
      // A computer always wears the brand icon; hover frames it.
      style: IconButton.styleFrom(
        padding: const EdgeInsets.all(4),
        minimumSize: const Size.square(_appIconSize + 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            AppIconMark.cornerRadius(_appIconSize) + 4,
          ),
        ),
      ),
      icon: const AppIconMark(icon: AppIconVariant.brand, size: _appIconSize),
      onPressed: toggle,
    );
  }

  /// Library leaves an open playlist for the Library root, as the root link
  /// does in the Mornye sidebar; switching tabs alone would show the
  /// playlist again.
  void _select(ShellTab tab) {
    final openLink = onOpenLibraryLink;
    if (tab == ShellTab.library &&
        openLink != null &&
        desktopSidebarLink.value != null) {
      openLink(DesktopSidebarLink.libraryRootId);
    } else {
      onSelected(tab);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final background = colorScheme.surfaceContainer;
    final name = destinations.any((d) => d._wearsProfile)
        ? ref.watch(
                desktopSidebarProfileProvider.select((p) => p?.name.trim()),
              ) ??
              ''
        : '';
    // Without a name, Settings keeps its own.
    String labelOf(DesktopDestination destination) =>
        destination._wearsProfile && name.isNotEmpty ? name : destination.label;
    if (!materialExpressiveEnabled(context)) {
      // Reduced motion keeps Flutter's rail; Settings stays last. Its extend
      // controller follows the platform's reduced-motion flag, which cuts
      // the 200 ms to a single frame, and the rail stays the same element so
      // a focused destination keeps keyboard focus.
      final index = destinations.indexWhere((d) => d.tab == selected);
      return NavigationRail(
        extended: extended,
        minExtendedWidth: desktopSidebarWidth,
        // Collapsed, the rail shows icons alone.
        labelType: NavigationRailLabelType.none,
        backgroundColor: background,
        leading: onToggleExtended == null ? null : _menuButton(context),
        selectedIndex: index < 0 ? null : index,
        onDestinationSelected: (index) => _select(destinations[index].tab),
        destinations: [
          for (final destination in destinations)
            NavigationRailDestination(
              // Its fill is 32dp high for every destination.
              icon: destination._railIcon(selected: false, pictureSize: 28),
              selectedIcon: destination._railIcon(
                selected: true,
                pictureSize: 28,
              ),
              label: Text(labelOf(destination)),
            ),
        ],
      );
    }
    // The Store is set up once, so it waits at the bottom over Settings.
    const pinned = [ShellTab.repository, ShellTab.settings];
    final primary = [
      for (final destination in destinations)
        if (!pinned.contains(destination.tab)) destination,
    ];
    final bottom = [
      for (final tab in pinned)
        ...destinations.where((destination) => destination.tab == tab),
    ];
    // Shortcuts follow the original tab order and stay fixed as the rail
    // expands, so format them once outside the spring.
    final tooltips = {
      for (final (index, destination) in destinations.indexed)
        destination.tab: destination.tab == ShellTab.search
            ? desktopTooltip(context, destination.label, DesktopCommand.search)
            : desktopDestinationTooltip(
                context,
                labelOf(destination),
                index + 1,
              ),
    };
    // Only reached with expressive motion on; reduced motion takes the
    // static rail above, so the fallback never animates.
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final openLink = onOpenLibraryLink;
    // Centered over the collapsed rail, where it stays, in line with the
    // destination icons. Made once, outside the expansion spring.
    final menu = onToggleExtended == null
        ? null
        : SizedBox(
            width: desktopCollapsedRailWidth,
            height: 56,
            child: Center(child: _menuButton(context)),
          );
    return ValueListenableBuilder<String?>(
      valueListenable: desktopSidebarLink,
      builder: (context, openId, _) {
        // An open playlist takes the selection from Library, as a link
        // does in the Mornye sidebar.
        final linkId = openLink != null && selected == ShellTab.library
            ? openId
            : null;
        // One expansion value drives the width, every pill and every label,
        // so the rail morphs continuously instead of swapping layouts at the
        // end. The playlist rows are built once here and only fade.
        return TweenAnimationBuilder<double>(
          tween: Tween(end: extended ? 1 : 0),
          duration: motion.duration,
          curve: motion.curve,
          child: openLink == null
              ? null
              : _RailPlaylists(openId: linkId, onOpen: openLink),
          builder: (context, expansion, playlists) {
            Widget item(DesktopDestination destination) => _RailDestination(
              key: ValueKey('desktop-rail:${destination.tab.name}'),
              destination: destination,
              label: labelOf(destination),
              tooltip: tooltips[destination.tab]!,
              selected: destination.tab == selected && linkId == null,
              expansion: expansion,
              onTap: () => _select(destination.tab),
            );
            final gap = lerpDouble(4, desktopRailItemGap, expansion)!;
            final fills = _RailDestination.fills(expansion);
            // One fill per group travels between its destinations.
            Widget group(List<DesktopDestination> items) {
              final index = items.indexWhere(
                (destination) => destination.tab == selected,
              );
              return _RailSelection(
                selected: index < 0 || linkId != null ? null : index,
                extent: _RailDestination._height,
                gap: gap,
                insets: [
                  for (final destination in items)
                    destination._wearsProfile
                        ? _RailDestination._pictureInset
                        : _RailDestination._glyphInset,
                ],
                fills: fills,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, destination) in items.indexed) ...[
                      if (index > 0) SizedBox(height: gap),
                      item(destination),
                    ],
                  ],
                ),
              );
            }

            final playlistsShown = (expansion * 2 - 1).clamp(0.0, 1.0);
            return ColoredBox(
              color: background,
              child: SizedBox(
                // The width stops at its ends while the pills and labels keep
                // the spring: a rail growing past its width would narrow the
                // content below its final size and flip its breakpoints twice.
                width: lerpDouble(
                  desktopCollapsedRailWidth,
                  desktopSidebarWidth,
                  expansion.clamp(0.0, 1.0),
                ),
                child: ClipRect(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ?menu,
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.only(top: 8),
                              sliver: SliverToBoxAdapter(child: group(primary)),
                            ),
                            if (playlists != null && playlistsShown > 0)
                              SliverOpacity(
                                opacity: playlistsShown,
                                sliver: playlists,
                              ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 8),
                            ),
                          ],
                        ),
                      ),
                      if (bottom.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: group(bottom),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// The expanded Material rail's Playlists section: a heading, All Playlists
/// and the user's playlists as full-width 44dp rows, the desktop list
/// density, so the rail lists what it can open instead of leaving the space
/// under the destinations empty.
class _RailPlaylists extends ConsumerWidget {
  const _RailPlaylists({required this.openId, required this.onOpen});

  /// The open link, which shows as selected.
  final String? openId;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final playlists = ref.watch(desktopSidebarPlaylistsProvider);
    Key rowKey(String id) => ValueKey('desktop-rail-link:$id');
    Widget row(String id, IconData icon, String label) => _RailLinkRow(
      key: rowKey(id),
      icon: icon,
      label: label,
      selected: id == openId,
      onTap: () => onOpen(id),
    );
    // Resolve only as far as the selection and existing rows need. Their
    // keys keep keyboard focus on the same playlist after an insertion.
    final indices = {rowKey(DesktopSidebarLink.allPlaylistsId): 0};
    var next = 0;
    int? indexOf(Key key) {
      final known = indices[key];
      if (known != null) return known;
      while (next < playlists.length) {
        final id = DesktopSidebarLink.playlistId(playlists[next].id);
        final current = rowKey(id);
        indices[current] = ++next;
        if (current == key) return next;
      }
      return null;
    }

    final count = playlists.length + 1;
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          // The heading starts at the destination icons.
          padding: const EdgeInsetsDirectional.fromSTEB(
            _RailDestination._inset + 16,
            24,
            _RailDestination._inset,
            8,
          ),
          sliver: SliverToBoxAdapter(
            child: Semantics(
              header: true,
              child: Text(
                l10n.searchPlaylists,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        _RailRowsOverSelection(
          child: SliverFixedExtentList.builder(
            itemExtent: _RailLinkRow.height,
            itemCount: count,
            findChildIndexCallback: indexOf,
            addRepaintBoundaries: false,
            itemBuilder: (context, index) {
              if (index == 0) {
                return row(
                  DesktopSidebarLink.allPlaylistsId,
                  Icons.queue_music,
                  l10n.desktopAllPlaylists,
                );
              }
              final playlist = playlists[index - 1];
              return row(
                DesktopSidebarLink.playlistId(playlist.id),
                Icons.playlist_play,
                playlist.name,
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: _RailSelection(
            selected: openId == null ? null : indexOf(rowKey(openId!)),
            extent: _RailLinkRow.height,
            gap: 0,
            fills: (top, height, _, fill) => [
              PositionedDirectional(
                start: _RailDestination._inset,
                end: _RailDestination._inset,
                top: top,
                height: height,
                child: fill(1),
              ),
            ],
            child: SizedBox(height: count * _RailLinkRow.height),
          ),
        ),
      ],
    );
  }
}

/// The rows and the travelling fill occupy the same space. The sliver
/// group paints its first child on top, so the list keeps its normal paint
/// and hit testing while only the fill's box contributes scroll extent.
class _RailRowsOverSelection extends SingleChildRenderObjectWidget {
  const _RailRowsOverSelection({required super.child});

  @override
  RenderProxySliver createRenderObject(BuildContext context) =>
      _RenderRailRowsOverSelection();
}

class _RenderRailRowsOverSelection extends RenderProxySliver {
  @override
  void performLayout() {
    super.performLayout();
    final rows = geometry!;
    if (rows.scrollOffsetCorrection != null) return;
    geometry = rows.copyWith(scrollExtent: 0, layoutExtent: 0, cacheExtent: 0);
  }
}

/// Places a fill at [top], [height] high, across one group's rows; [fill]
/// makes it at an opacity. The collapsed fill keeps [inset] from both ends.
typedef _RailFills =
    List<Widget> Function(
      double top,
      double height,
      ({double top, double bottom}) inset,
      Widget Function(double opacity) fill,
    );

/// The Material rail's selection fill, a stadium in the
/// [navigationPillColors] fill behind one group of evenly spaced rows in
/// [child].
///
/// Within the group it travels as the phone bar's pill does: the edge in
/// front leads on the surface spring and the one behind trails on the
/// spatial spring. Entering the group it grows from its centre, half to full
/// width, on the fast spatial spring while it fades in on the fast effects
/// spring; leaving, it fades out on the effects spring at the width it had.
/// Nothing animates while it rests.
class _RailSelection extends StatefulWidget {
  const _RailSelection({
    required this.selected,
    required this.extent,
    required this.gap,
    this.insets = const [],
    required this.fills,
    required this.child,
  });

  /// The selected row's index in the group, or null.
  final int? selected;

  /// Each row's height, and the space between two rows.
  final double extent;
  final double gap;

  /// How far each row's collapsed fill stays from its top and bottom; none
  /// for rows without a collapsed state.
  final List<double> insets;
  final _RailFills fills;
  final Widget child;

  @override
  State<_RailSelection> createState() => _RailSelectionState();
}

class _RailSelectionState extends State<_RailSelection>
    with TickerProviderStateMixin {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);
  static const _rowsKey = ValueKey('rows');

  // Linear progress; the specs shape it when read, so a stopped grow keeps
  // the width it reached.
  late final AnimationController _travel = AnimationController(
    vsync: this,
    value: 1,
  );
  late final AnimationController _grow = AnimationController(
    vsync: this,
    value: 1,
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: widget.selected == null ? 0 : 1,
  );
  late final Listenable _motion = Listenable.merge([_travel, _grow, _fade]);

  /// The fill's top and bottom edges as row indices, where the move started
  /// and where it ends.
  late (double, double) _from = _row(widget.selected ?? 0);
  late (double, double) _to = _from;
  bool _movesDown = true;
  Curve _leadCurve = Curves.linear;
  Curve _trailCurve = Curves.linear;

  static (double, double) _row(int index) =>
      (index.toDouble(), index.toDouble());

  AppMotionSpec get _growSpec => AppMotion.spatialFast(
    context,
    const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOutCubic),
  );

  AppMotionSpec get _fadeSpec => AppMotion.effectsFast(
    context,
    const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
  );

  /// The fill's edges now.
  (double, double) get _edges {
    final lead = _leadCurve.transform(_travel.value);
    final trail = _trailCurve.transform(_travel.value);
    return (
      lerpDouble(_from.$1, _to.$1, _movesDown ? trail : lead)!,
      lerpDouble(_from.$2, _to.$2, _movesDown ? lead : trail)!,
    );
  }

  /// The inset at a row index, blended between two rows on the way.
  double _insetAt(double index) {
    final insets = widget.insets;
    if (insets.isEmpty) return 0;
    final at = index.clamp(0.0, insets.length - 1.0);
    return lerpDouble(insets[at.floor()], insets[at.ceil()], at % 1)!;
  }

  void _settleAt((double, double) edges) {
    _from = _to = edges;
    _travel.value = 1;
  }

  @override
  void didUpdateWidget(_RailSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.selected;
    if (selected == oldWidget.selected) return;
    _fade.duration = _fadeSpec.duration;
    if (selected == null) {
      // Leaving the group, it fades where it is at the width it has.
      _grow.stop();
      _settleAt(_edges);
      _fade.reverse();
      return;
    }
    final now = _edges;
    if (_fade.value == 0) {
      _settleAt(_row(selected));
      _grow.value = 0;
    } else if (now == _row(selected)) {
      // Back where it was while fading out: it only fades in again.
      _settleAt(now);
    } else {
      _from = now;
      _to = _row(selected);
      _movesDown = selected > (now.$1 + now.$2) / 2;
      final lead = AppMotion.surface(context);
      final trail = AppMotion.spatial(context, _still);
      final total = lead.duration > trail.duration
          ? lead.duration
          : trail.duration;
      if (total == Duration.zero) {
        _settleAt(_to);
      } else {
        double part(Duration duration) =>
            duration.inMicroseconds / total.inMicroseconds;
        _leadCurve = Interval(0, part(lead.duration), curve: lead.curve);
        _trailCurve = Interval(0, part(trail.duration), curve: trail.curve);
        _travel
          ..duration = total
          ..forward(from: 0);
      }
    }
    _grow
      ..duration = _growSpec.duration
      ..forward();
    _fade.forward();
  }

  @override
  void dispose() {
    _travel.dispose();
    _grow.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = navigationPillColors(Theme.of(context).colorScheme).fill;
    final growCurve = _growSpec.curve;
    final fadeCurve = _fadeSpec.curve;
    return AnimatedBuilder(
      animation: _motion,
      child: KeyedSubtree(key: _rowsKey, child: widget.child),
      builder: (context, rows) {
        final shown = fadeCurve.transform(_fade.value).clamp(0.0, 1.0);
        final grow = 0.5 + growCurve.transform(_grow.value) / 2;
        final step = widget.extent + widget.gap;
        final (top, bottom) = _edges;
        Widget fill(double opacity) => Center(
          child: FractionallySizedBox(
            widthFactor: grow,
            // Center loosens the height, which a childless box would take
            // as zero.
            heightFactor: 1,
            child: DecoratedBox(
              key: const ValueKey('desktop-rail-indicator'),
              decoration: ShapeDecoration(
                color: color.withValues(alpha: color.a * shown * opacity),
                shape: const StadiumBorder(),
              ),
            ),
          ),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (shown > 0)
              ...widget.fills(
                top * step,
                (bottom - top) * step + widget.extent,
                (top: _insetAt(top), bottom: _insetAt(bottom)),
                fill,
              ),
            rows!,
          ],
        );
      },
    );
  }
}

/// A row in the expanded Material rail's Playlists section: the icon in line
/// with the destination icons, a stadium hover layer and the selected
/// destination's fill.
class _RailLinkRow extends StatefulWidget {
  const _RailLinkRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  static const double height = 44;

  @override
  State<_RailLinkRow> createState() => _RailLinkRowState();
}

class _RailLinkRowState extends State<_RailLinkRow>
    with AutomaticKeepAliveClientMixin {
  bool _focused = false;

  @override
  bool get wantKeepAlive => _focused;

  // A wheel scroll can leave the focused row outside the sliver's cache.
  // Bring it back before Tab looks for its neighbours in the focus tree.
  KeyEventResult _tabAfterScroll(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.tab) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final reverse = keyboard.isShiftPressed;
    final tab = SingleActivator(LogicalKeyboardKey.tab, shift: reverse);
    if (!tab.accepts(event, keyboard)) return KeyEventResult.ignored;
    final row = context.findRenderObject()!;
    final position = Scrollable.of(context).position;
    final viewport = RenderAbstractViewport.of(row);
    final top = viewport.getOffsetToReveal(row, 0).offset - position.pixels;
    if (top < position.viewportDimension && top + _RailLinkRow.height > 0) {
      return KeyEventResult.ignored;
    }
    position.ensureVisible(row, alignment: 0.5);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !node.hasFocus) return;
      if (reverse) {
        node.previousFocus();
      } else {
        node.nextFocus();
      }
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Focus(
      canRequestFocus: false,
      includeSemantics: false,
      onFocusChange: (focused) {
        _focused = focused;
        updateKeepAlive();
      },
      onKeyEvent: _tabAfterScroll,
      child: _surface(context),
    );
  }

  Widget _surface(BuildContext context) {
    final selected = widget.selected;
    final label = widget.label;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final foreground = selected
        ? navigationPillColors(colorScheme).content
        : colorScheme.onSurfaceVariant;
    final press = desktopRowInk(context, content: foreground);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _RailDestination._inset),
      // Long playlist names are cut, so the tooltip shows them whole.
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 800),
        excludeFromSemantics: true,
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: PhonePressable(
            pressedGive: ExpressivePressable.defaultPressedGive,
            builder: (context, onPress) => Material(
              type: MaterialType.transparency,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onTap,
                onHighlightChanged: onPress,
                hoverColor: foreground.withValues(alpha: 0.08),
                splashFactory: press.splashFactory,
                highlightColor: press.highlightColor,
                child: SizedBox(
                  height: _RailLinkRow.height,
                  child: Row(
                    children: [
                      const SizedBox(width: 16),
                      AppIcon(widget.icon, size: 24, color: foreground),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: foreground,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One Material rail destination at [expansion] (0 collapsed, 1 expanded).
///
/// Collapsed, a 56x32 indicator holds the icon alone, named by a tooltip;
/// a desktop rail of three or four destinations reads better without
/// labels under the icons. Expanded, a 56dp row spans the rail with the
/// label beside the icon, as wide as the Playlists rows below (the owner's
/// call over M3 Expressive's pill that hugs its label). Both take the
/// Playlists rows' fill, hover and press, and in between they cross-fade
/// around a fixed icon while the row narrows with the rail, as the owner
/// preferred to a morphing pill. Only the row, or the whole 56dp square
/// while collapsed, takes clicks and hover.
class _RailDestination extends StatefulWidget {
  const _RailDestination({
    super.key,
    required this.destination,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.expansion,
    required this.onTap,
  });

  final DesktopDestination destination;

  /// The destination's label, or the profile's name on Settings.
  final String label;

  /// The collapsed icon's tooltip: the label and its shortcut.
  final String tooltip;
  final bool selected;
  final double expansion;
  final VoidCallback onTap;

  /// Distance from the rail's leading edge to the indicator, centering the
  /// 56dp collapsed indicator in the 96dp collapsed rail.
  static const double _inset = (desktopCollapsedRailWidth - 56) / 2;

  static const double _height = 56;

  /// The collapsed indicator's distance from the row's top and bottom: 32dp
  /// high around a glyph, 48dp around the profile picture.
  static const double _glyphInset = 12;
  static const double _pictureInset = 4;

  /// The expanded pill spans the rail like the Playlists rows below, so
  /// every fill and hover lines up at both edges.
  static const double _expandedPillWidth = desktopSidebarWidth - _inset * 2;

  // Like the Playlists rows, the expanded row narrows with the rail and
  // fades, and the collapsed indicator fades in where it ends. Neither
  // changes shape, so no long flat pill or edge crosses the label.
  static double _expandedOpacity(double t) => ((t - 0.4) / 0.6).clamp(0, 1);
  static double _collapsedOpacity(double t) => ((0.6 - t) / 0.6).clamp(0, 1);
  static double _rowWidth(double t) => lerpDouble(56, _expandedPillWidth, t)!;

  /// The selection fill behind the destinations at [expansion]: the
  /// collapsed 56x32 indicator and the expanded row, cross-fading as the
  /// rows' own layers do.
  static _RailFills fills(double expansion) {
    final t = expansion.clamp(0.0, 1.0);
    final collapsed = _collapsedOpacity(t);
    final expanded = _expandedOpacity(t);
    return (top, height, inset, fill) => [
      if (collapsed > 0)
        PositionedDirectional(
          start: _inset,
          top: top + inset.top,
          width: 56,
          height: height - inset.top - inset.bottom,
          child: fill(collapsed),
        ),
      if (expanded > 0)
        PositionedDirectional(
          start: _inset,
          top: top,
          width: _rowWidth(t),
          height: height,
          child: fill(expanded),
        ),
    ];
  }

  @override
  State<_RailDestination> createState() => _RailDestinationState();
}

class _RailDestinationState extends State<_RailDestination> {
  static const double _height = _RailDestination._height;

  /// The layers that do not move with the expansion, made once per
  /// selection and theme instead of on every frame of the rail's spring.
  Widget? _icon;
  final _collapsedLayers = <bool, Widget>{};
  final _expandedLayers = <bool, Widget>{};

  /// The press of the destination around the cached layers, which reach it
  /// through [_onHighlight].
  ValueChanged<bool>? _onPress;

  void _onTap() => widget.onTap();

  void _onHighlight(bool pressed) => _onPress?.call(pressed);

  void _forgetLayers() {
    _icon = null;
    _collapsedLayers.clear();
    _expandedLayers.clear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _forgetLayers();
  }

  @override
  void didUpdateWidget(_RailDestination oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected ||
        widget.destination != oldWidget.destination ||
        widget.label != oldWidget.label ||
        widget.tooltip != oldWidget.tooltip) {
      _forgetLayers();
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _forgetLayers();
  }

  Color _foreground(ColorScheme colorScheme) => widget.selected
      ? navigationPillColors(colorScheme).content
      : colorScheme.onSurfaceVariant;

  // A stadium with the hover and press layers of the Playlists rows; the
  // group's [_RailSelection] paints the selected fill under it.
  Widget _surface({required bool active, Widget? child}) {
    final foreground = _foreground(Theme.of(context).colorScheme);
    final press = desktopRowInk(context, content: foreground);
    return Material(
      type: MaterialType.transparency,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: active ? _onTap : null,
        onHighlightChanged: _onHighlight,
        canRequestFocus: active,
        hoverColor: foreground.withValues(alpha: 0.08),
        splashFactory: press.splashFactory,
        highlightColor: press.highlightColor,
        child: child ?? const SizedBox.expand(),
      ),
    );
  }

  // Names the icon while the label is hidden; the whole square around the
  // indicator takes the click.
  Widget _collapsedLayer(bool active) => Tooltip(
    message: widget.tooltip,
    excludeFromSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: widget.destination._wearsProfile
              ? _RailDestination._pictureInset
              : _RailDestination._glyphInset,
        ),
        child: _surface(active: active),
      ),
    ),
  );

  Widget _expandedLayer(bool active) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelLarge!.copyWith(
      fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
      color: _foreground(theme.colorScheme),
    );
    return _surface(
      active: active,
      child: Row(
        children: [
          // The icon is drawn once, above both states; the profile picture
          // reaches 8dp past its slot.
          SizedBox(
            width: 16 + 24 + (widget.destination._wearsProfile ? 8 + 10 : 8),
          ),
          Expanded(
            child: Text(
              widget.label,
              maxLines: 1,
              // A name can be longer than the row, a tab's label is not.
              overflow: widget.destination._wearsProfile
                  ? TextOverflow.fade
                  : TextOverflow.clip,
              softWrap: false,
              style: style,
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }

  Widget _iconLayer() {
    final destination = widget.destination;
    return PositionedDirectional(
      start: _RailDestination._inset + 16,
      top: (_height - 24) / 2,
      child: IgnorePointer(
        child: IconTheme.merge(
          data: IconThemeData(
            color: _foreground(Theme.of(context).colorScheme),
            size: 24,
          ),
          child: destination._railIcon(selected: widget.selected),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.expansion.clamp(0.0, 1.0);
    const inset = _RailDestination._inset;
    final expanded = _RailDestination._expandedOpacity(t);
    final collapsed = _RailDestination._collapsedOpacity(t);
    final rowWidth = _RailDestination._rowWidth(t);
    final collapsedActive = t < 0.5;

    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      // A name alone would not tell a screen reader where it leads.
      label: widget.label == widget.destination.label
          ? widget.label
          : '${widget.label}, ${widget.destination.label}',
      onTap: widget.onTap,
      // The icon gives with the row; the group's fill stays in place.
      child: PhonePressable(
        pressedGive: ExpressivePressable.defaultPressedGive,
        builder: (context, onPress) {
          _onPress = onPress;
          return SizedBox(
            height: _height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (collapsed > 0)
                  PositionedDirectional(
                    start: inset,
                    top: 0,
                    width: 56,
                    height: _height,
                    child: IgnorePointer(
                      ignoring: !collapsedActive,
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: collapsed,
                          child: _collapsedLayers[collapsedActive] ??=
                              _collapsedLayer(collapsedActive),
                        ),
                      ),
                    ),
                  ),
                if (expanded > 0)
                  PositionedDirectional(
                    start: inset,
                    top: 0,
                    width: rowWidth,
                    height: _height,
                    child: IgnorePointer(
                      ignoring: collapsedActive,
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: expanded,
                          child: _expandedLayers[!collapsedActive] ??=
                              _expandedLayer(!collapsedActive),
                        ),
                      ),
                    ),
                  ),
                _icon ??= _iconLayer(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Gives [DesktopSidebar] its width for the window, so a resize frame lays
/// the sidebar out again without building it.
class _SidebarRoom extends StatelessWidget {
  const _SidebarRoom({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: DesktopSidebar.widthFor(MediaQuery.sizeOf(context).width),
    child: child,
  );
}

/// The Mornye source-list sidebar: a rounded panel
/// inset from the window edges, with the window controls and the sidebar
/// button on top, then Search and the top-level destinations, the Library
/// pages and the user's playlists under section headings, and the account
/// row pinned at the bottom with Settings beside it and the Store over it.
/// The panel takes a tint
/// from the page's artwork color when the page sets one. The sidebar
/// button, View > Hide Sidebar and Control-Command-S hide it completely.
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
  });

  /// Width of the panel.
  static const double width = 208;

  /// The narrowest the panel gets, from a 652 dp window down.
  static const double narrowestWidth = 160;

  /// The panel's width in a window [windowWidth] dp wide. Under 700 dp,
  /// which only a larger Interface size reaches, it leaves the page room.
  static double widthFor(double windowWidth) =>
      (windowWidth - 492).clamp(narrowestWidth, width);

  final List<DesktopDestination> destinations;
  final ShellTab? selected;
  final ValueChanged<ShellTab> onSelected;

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
        onTap: search
            ? ShellNavigationService.requestSearch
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
        Widget linkRow(DesktopSidebarLink link) => _SidebarRow(
          icon: link.icon,
          label: link.label,
          watchCount: link.watchCount,
          selected: link.id == current,
          onTap: () => openLink!(link.id),
        );
        final navigationRows = [
          for (final destination in topLevel) destinationRow(destination),
          if (links.isNotEmpty) ...[
            _SidebarSectionHeader(l10n.navLibrary),
            for (final link in links) linkRow(link),
          ],
          if (openLink != null) ...[
            _SidebarSectionHeader(l10n.searchPlaylists),
            linkRow(
              DesktopSidebarLink(
                id: DesktopSidebarLink.allPlaylistsId,
                icon: CupertinoIcons.square_grid_2x2,
                label: l10n.desktopAllPlaylists,
              ),
            ),
          ],
        ];
        return NoScrollbars(
          child: ListView.builder(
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
                child: linkRow(
                  DesktopSidebarLink(
                    id: id,
                    icon: CupertinoIcons.music_note_list,
                    label: playlist.name,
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
                const _SidebarHeader(),
                Expanded(child: list),
                if (settings != null)
                  _SidebarAccountRow(
                    above: store == null ? null : destinationRow(store),
                    settings: settings,
                    settingsSelected: selected == ShellTab.settings,
                    settingsTooltip: desktopDestinationTooltip(
                      context,
                      settings.label,
                      _positionOf(destinations, ShellTab.settings),
                    ),
                    onOpenSettings: () => onSelected(ShellTab.settings),
                    onOpenProfile:
                        onOpenProfile ?? () => onSelected(ShellTab.settings),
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
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final sidebarWidth = DesktopSidebar.widthFor(window.width);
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
/// profile picture and name, which open the profile, then Settings.
class _SidebarAccountRow extends ConsumerWidget {
  const _SidebarAccountRow({
    this.above,
    required this.settings,
    required this.settingsSelected,
    required this.settingsTooltip,
    required this.onOpenSettings,
    required this.onOpenProfile,
  });

  /// A destination row pinned over the account row, under the same hairline.
  final Widget? above;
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
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: MornyeTheme.metadataDividerColor(context),
            width: 0.5,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 5, 10, 12),
        child: _withAbove(
          Row(
            children: [
              Expanded(
                child: Semantics(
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
                        children: [
                          const SizedBox(width: 8),
                          SizedBox.square(
                            dimension: 28,
                            child: ProfileAvatar(
                              name: name,
                              photoPath: profile?.photoPath,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              label,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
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
                  icon: AppIcon(
                    settingsSelected ? settings.selectedIcon : settings.icon,
                  ),
                  onPressed: onOpenSettings,
                ),
              ),
            ],
          ),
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
/// where the traffic lights sit and a drag moves the window.
class _SidebarHeader extends StatelessWidget {
  const _SidebarHeader();

  /// Height without a title bar in the content (Windows, Linux).
  static const double height = 44;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: desktopTitleBarInContentFor(context)
        ? desktopTitleBarHeightFor(context)
        : height,
    child: const DesktopWindowDragArea(
      zoomOnDoubleClick: true,
      child: SizedBox.expand(),
    ),
  );
}

/// A sidebar section heading, in the small bold secondary style of macOS
/// source lists.
class _SidebarSectionHeader extends StatelessWidget {
  const _SidebarSectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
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
/// selected row gets a rounded translucent fill and a semibold label.
class _SidebarRow extends ConsumerWidget {
  const _SidebarRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.watchCount,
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

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int Function(WidgetRef)? watchCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final borderRadius = BorderRadius.circular(radius);
    final badgeCount = watchCount?.call(ref) ?? 0;
    final badge = badgeCount > 0 ? '$badgeCount' : null;
    // The row names itself, so it has no tooltip, as in the reference app.
    return Semantics(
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
              child: Row(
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
                        fontFeatures: const [FontFeature.tabularFigures()],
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
  }
}
