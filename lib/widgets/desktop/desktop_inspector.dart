import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart'
    show DesktopSidebar;
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show
        DesktopTitleBarColor,
        desktopTitleBarHeightFor,
        desktopWindowFullScreen;
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:mornye/widgets/player_queue_sheet.dart';
import 'package:mornye/widgets/no_scrollbars.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';

enum DesktopInspectorPanel {
  lyrics,
  upNext,

  /// The player itself, where people chose one that docks beside the pages.
  /// It shows the other two inside.
  player,
}

/// Width of the trailing inspector.
const double desktopInspectorWidth = 340;

/// Width of Mornye's floating glass inspector.
const double mornyeGlassInspectorWidth = 260;

/// Width of Mornye's inspector beside the content, a side panel in the
/// sidebar's material.
const double mornyeInspectorWidth = 258;

/// Window width from which the inspector sits beside the content pane.
/// Narrower windows show it as a panel over the content.
const double desktopInspectorBesideBreakpoint = 1200;

/// Whether Now Playing covers the desktop window, sidebar included.
final desktopNowPlayingOpen = ValueNotifier<bool>(false);

/// The panel shown in the trailing inspector, or null while it is closed.
final desktopInspectorPanel = ValueNotifier<DesktopInspectorPanel?>(null);

/// Shows [panel] in the inspector, or closes the inspector when it already
/// shows [panel].
void toggleDesktopInspector(DesktopInspectorPanel panel) {
  desktopInspectorPanel.value = desktopInspectorPanel.value == panel
      ? null
      : panel;
}

bool _playerDocks = false;

/// Records whether the computer's player docks beside the pages, as the
/// shell last built. An open Now Playing then moves there, and the panel
/// closes with a player that no longer docks.
void reportDesktopPlayerDocks(bool docks) {
  if (docks == _playerDocks) return;
  _playerDocks = docks;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_playerDocks) {
      if (!desktopNowPlayingOpen.value) return;
      desktopNowPlayingOpen.value = false;
      desktopInspectorPanel.value ??= DesktopInspectorPanel.player;
    } else if (desktopInspectorPanel.value == DesktopInspectorPanel.player) {
      desktopInspectorPanel.value = null;
    }
  });
}

/// Opens the computer's player: over the window, or beside the pages.
void openDesktopPlayer() => _playerDocks
    ? desktopInspectorPanel.value ??= DesktopInspectorPanel.player
    : desktopNowPlayingOpen.value = true;

/// [openDesktopPlayer], or back to the pages from there.
void toggleDesktopPlayer() {
  if (_playerDocks) {
    toggleDesktopInspector(
      desktopInspectorPanel.value ?? DesktopInspectorPanel.player,
    );
  } else {
    desktopNowPlayingOpen.value = !desktopNowPlayingOpen.value;
  }
}

bool _wasFullScreen = false;
DesktopInspectorPanel? _lastPanel;
bool _fullScreenLyricsBound = false;

/// Opens Now Playing when lyrics open in a full screen window, or when the
/// window enters full screen with lyrics open. Call once at startup.
void bindDesktopFullScreenLyrics() {
  if (_fullScreenLyricsBound) return;
  _fullScreenLyricsBound = true;
  desktopWindowFullScreen.addListener(_syncFullScreenLyrics);
  desktopInspectorPanel.addListener(_syncFullScreenLyrics);
  _syncFullScreenLyrics();
}

void _syncFullScreenLyrics() {
  final fullScreen = desktopWindowFullScreen.value;
  final panel = desktopInspectorPanel.value;
  final lyricsOpened =
      panel == DesktopInspectorPanel.lyrics &&
      (!_wasFullScreen || _lastPanel != DesktopInspectorPanel.lyrics);
  _wasFullScreen = fullScreen;
  _lastPanel = panel;
  if (fullScreen && lyricsOpened && !_playerDocks) {
    desktopNowPlayingOpen.value = true;
  }
}

/// Closes Now Playing back to the shell. In full screen the lyrics panel
/// closes with it, so the next lyrics toggle opens the player again rather
/// than a panel beside the content.
void closeDesktopNowPlaying() {
  desktopNowPlayingOpen.value = false;
  if (desktopWindowFullScreen.value) desktopInspectorPanel.value = null;
}

/// The narrowest page Material keeps beside its inspector; with less room
/// the inspector floats over the page as a side sheet.
const double desktopInspectorMinPaneWidth = 560;

/// Whether Material's inspector, [width] wide, floats over a content area
/// [areaWidth] wide, so the page beside it is never narrower than
/// [desktopInspectorMinPaneWidth].
bool materialInspectorFloats(
  double areaWidth, {
  double width = desktopInspectorWidth,
}) => areaWidth - width < desktopInspectorMinPaneWidth;

/// Where the shell last laid the inspector: true over the content, null
/// until a shell lays it out.
bool? _inspectorFloats;

/// Records where the shell placed the inspector, for Escape and shelves.
void reportDesktopInspectorFloats(bool floats) => _inspectorFloats = floats;

/// Whether the inspector floats over the content: as the shell last laid
/// it out, or before that, in a window [windowWidth] narrower than
/// [desktopInspectorBesideBreakpoint].
bool desktopInspectorOverlays(double windowWidth) =>
    _inspectorFloats ?? windowWidth < desktopInspectorBesideBreakpoint;

/// Whether Escape or Back has a player layer to close in a window
/// [windowWidth] wide.
bool canDismissDesktopPlayerLayer(double windowWidth) =>
    desktopNowPlayingOpen.value ||
    (desktopInspectorPanel.value != null &&
        desktopInspectorOverlays(windowWidth));

/// Closes the top player layer: Now Playing, which covers the window, then
/// the inspector while it floats over the content. Returns whether a layer
/// closed.
bool dismissDesktopPlayerLayer(double windowWidth) {
  if (desktopNowPlayingOpen.value) {
    closeDesktopNowPlaying();
    return true;
  }
  if (desktopInspectorPanel.value != null &&
      desktopInspectorOverlays(windowWidth)) {
    desktopInspectorPanel.value = null;
    return true;
  }
  return false;
}

/// Returns from Now Playing to the content pane when a destination opens a
/// page, such as an album or artist opened from the player, so the page is
/// not hidden behind it.
class DesktopNowPlayingCloser extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null || route is! PageRoute<dynamic>) return;
    if (!desktopNowPlayingOpen.value) return;
    // A push can run during a build; close on the next frame instead.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => desktopNowPlayingOpen.value = false,
    );
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}

/// Lyrics or Up Next beside the content pane. [overlay] adds the elevation
/// of a panel that floats over the content in narrow windows.
class DesktopInspector extends ConsumerWidget {
  const DesktopInspector({
    super.key,
    required this.panel,
    this.overlay = false,
  });

  final DesktopInspectorPanel panel;
  final bool overlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mornye = context.isMornye;
    final glass = mornye && overlay;
    final l10n = context.l10n;
    final hasTrack = ref.watch(
      currentMediaItemProvider.select((s) => s.value != null),
    );
    final title = switch (panel) {
      DesktopInspectorPanel.lyrics =>
        ref.watch(playerMediaKindProvider).isSpoken
            ? l10n.nowPlayingTranscript
            : l10n.nowPlayingTabLyrics,
      DesktopInspectorPanel.upNext => l10n.nowPlayingUpNext,
      // A docked player has its own surface (LookSideDock).
      DesktopInspectorPanel.player => '',
    };

    // At the window's right edge the window buttons sit over the panel's top.
    final buttonRoom = DesktopWindowButtonRoom.trailingOf(context);

    Widget content(BuildContext context) {
      final colorScheme = Theme.of(context).colorScheme;
      final close = AppIconButton(
        key: const ValueKey('desktop-inspector-close'),
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        color: colorScheme.onSurfaceVariant,
        icon: AppIcon(mornye ? CupertinoIcons.xmark : Icons.close),
        onPressed: () => desktopInspectorPanel.value = null,
      );
      final underButtons = buttonRoom > 0;
      final header = Padding(
        padding: underButtons
            ? EdgeInsetsDirectional.fromSTEB(
                8,
                4,
                buttonRoom,
                math.max(
                  4,
                  desktopTitleBarHeightFor(context) -
                      4 -
                      context.tokens.minTouchTarget,
                ),
              )
            : const EdgeInsetsDirectional.fromSTEB(20, 8, 8, 4),
        child: Row(
          children: [
            if (underButtons) ...[close, const SizedBox(width: 4)],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (!underButtons) close,
          ],
        ),
      );
      final Widget body;
      if (!hasTrack) {
        Widget note(Color color) => Text(
          l10n.nowPlayingNothingPlaying,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color),
        );
        body = Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            // Mornye's side pane takes the page's artwork tint.
            child: mornye && !glass
                ? ValueListenableBuilder<Color?>(
                    valueListenable: ShellNavigationService.chromeSurface,
                    builder: (context, tint, _) => note(
                      inspectorSecondaryTextOn(
                        colorScheme,
                        DesktopSidebar.panelColor(context, tint),
                      ),
                    ),
                  )
                : note(colorScheme.onSurfaceVariant),
          ),
        );
      } else {
        body = switch (panel) {
          DesktopInspectorPanel.lyrics => _InspectorLyrics(
            colorScheme: colorScheme,
          ),
          DesktopInspectorPanel.upNext =>
            mornye
                ? MornyePlayerQueue(
                    colorScheme: colorScheme,
                    foreground: colorScheme.onSurface,
                    panel: !glass,
                  )
                : DesktopMaterialQueue(colorScheme: colorScheme),
          DesktopInspectorPanel.player => const SizedBox.shrink(),
        };
      }
      // The player capsule's toggles close Mornye's panel, which has no
      // header. Beside the content, Up Next sets its mode buttons in the
      // title bar row and lyrics start under it. Window buttons in that row
      // move both under them.
      if (mornye) {
        final queue = panel == DesktopInspectorPanel.upNext && hasTrack;
        final top = underButtons
            ? desktopTitleBarHeightFor(context) + (queue ? 2 : 0)
            : glass
            ? 12.0
            : queue
            ? 8.0
            : desktopTitleBarHeightFor(context);
        return Padding(
          padding: EdgeInsets.only(top: top),
          child: body,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(child: body),
        ],
      );
    }

    Widget panelSurface;
    final mornyeContent = Material(
      type: MaterialType.transparency,
      child: Builder(builder: content),
    );
    if (glass) {
      // The floating glass keeps the full player's dark look, which draws
      // lyrics and Up Next in white.
      final blur = ref.watch(mornyeBlurEnabledProvider);
      panelSurface = Theme(
        data: MornyeTheme.fromContext(context, brightness: Brightness.dark),
        child: MornyeGlassPanel.overlay(
          radius: 0,
          blurEnabled: blur,
          tintColor: const Color(0xff363636),
          tintOpacity: blur ? 0.74 : 0.97,
          child: mornyeContent,
        ),
      );
      if (buttonRoom > 0) {
        // Light window buttons over the dark glass in either appearance.
        panelSurface = DesktopTitleBarColor(
          layer: 1,
          ownTitleBarOnly: true,
          color: const Color(0xff363636),
          child: panelSurface,
        );
      }
    } else if (mornye) {
      // Beside the content it is a side panel in the sidebar's material,
      // tinted with it.
      panelSurface = ValueListenableBuilder<Color?>(
        valueListenable: ShellNavigationService.chromeSurface,
        builder: (context, tint, child) => TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: DesktopSidebar.panelColor(context, tint)),
          duration: DesktopSidebar.tintCrossFade(context).duration,
          curve: DesktopSidebar.tintCrossFade(context).curve,
          child: child,
          builder: (context, color, child) =>
              ColoredBox(color: color!, child: child),
        ),
        child: mornyeContent,
      );
    } else {
      // Over the page it is a side sheet, a step up from the panel beside it.
      final colorScheme = Theme.of(context).colorScheme;
      panelSurface = Material(
        color: overlay
            ? colorScheme.surfaceContainer
            : colorScheme.surfaceContainerLow,
        child: Builder(builder: content),
      );
    }

    final towardPage = Offset(
      Directionality.of(context) == TextDirection.rtl ? 4 : -4,
      0,
    );
    if (!mornye) {
      // Beside the page the tone alone sets it apart; over the page its
      // leading corners round and a shadow falls on the page.
      final radius = Radius.circular(context.tokens.radiusSheet);
      return Semantics(
        container: true,
        explicitChildNodes: true,
        label: title,
        child: Container(
          key: ValueKey('desktop-inspector-${panel.name}'),
          width: desktopInspectorWidth,
          clipBehavior: Clip.antiAlias,
          decoration: overlay
              ? BoxDecoration(
                  borderRadius: BorderRadiusDirectional.horizontal(
                    start: radius,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(
                        context,
                      ).colorScheme.shadow.withValues(alpha: 0.2),
                      blurRadius: 24,
                      offset: towardPage,
                    ),
                  ],
                )
              : const BoxDecoration(),
          child: NoScrollbars(child: panelSurface),
        ),
      );
    }

    // Mornye's edge is one device pixel on a Retina screen, as measured.
    final divider = BorderSide(
      color: MornyeTheme.metadataDividerColor(context),
      width: 0.5,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: title,
      child: Container(
        key: ValueKey('desktop-inspector-${panel.name}'),
        width: glass ? mornyeGlassInspectorWidth : mornyeInspectorWidth,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: overlay
                ? BorderSide(color: Colors.white.withValues(alpha: 0.1))
                : divider,
          ),
          // The shadow falls toward the content the glass pane floats over.
          boxShadow: overlay
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 24,
                    offset: towardPage,
                  ),
                ]
              : null,
        ),
        // Lyrics and Up Next scroll without a bar, as in the full player.
        child: NoScrollbars(child: panelSurface),
      ),
    );
  }
}

/// Motion for opening the inspector: Material's expressive spatial spring,
/// or for Mornye a native split view's 250 ms ease in and out, both ways.
AppMotionSpec desktopInspectorMotion(BuildContext context) => context.isMornye
    ? AppMotionSpec(
        MotionPace.duration(const Duration(milliseconds: 250)),
        Curves.easeInOut,
      )
    : AppMotion.spatial(
        context,
        const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOutCubic),
      );

/// Material's [desktopInspectorMotion] spring, for an opening that goes on
/// from the pane's own velocity.
SpringDescription _inspectorSpring() =>
    MotionPace.spring(Springs.expressiveDefaultSpatial);

/// Opens and closes [panel] with motion, keeping the last panel on screen
/// while it leaves. Beside the content Mornye's pane grows from the trailing
/// edge and pushes the content aside, while Material's takes its width at
/// once and slides into it; as an [overlay] it slides in over the content.
/// Switching between panels cross-fades.
class DesktopInspectorTransition extends StatefulWidget {
  const DesktopInspectorTransition({
    super.key,
    required this.panel,
    this.elsewhere,
    required this.builder,
    this.overlay = false,
  });

  final DesktopInspectorPanel? panel;

  /// The panel while its other place, beside or over the page, shows it. A
  /// panel that only changes places is there at once, never in both.
  final DesktopInspectorPanel? elsewhere;

  /// Called once per panel shown; it must depend on nothing but the panel.
  final Widget Function(BuildContext context, DesktopInspectorPanel panel)
  builder;
  final bool overlay;

  @override
  State<DesktopInspectorTransition> createState() =>
      _DesktopInspectorTransitionState();
}

class _DesktopInspectorTransitionState extends State<DesktopInspectorTransition>
    with TickerProviderStateMixin {
  // Created up front: a lazy controller first read when the panel opens
  // would start at the open value and skip the first opening. Its value is
  // the pane's openness on screen, which the open spring may carry past 1,
  // so a reversal always goes on from where the pane is.
  late final AnimationController _controller;
  late DesktopInspectorPanel? _shown = widget.panel;

  // Keep each pane through resize frames. During a switch the two panes
  // keep their paint order, even if the user switches back straight away.
  final _views = <DesktopInspectorPanel, Widget>{};
  AnimationController? _blend;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(
      vsync: this,
      value: widget.panel == null ? 0 : 1,
    );
  }

  // Now Playing can switch panels while the shell is hidden. Reveal the
  // selected panel immediately when the shell returns.
  bool get _still =>
      MaterialMotionScope.reduced(context) ||
      !TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still) {
      _controller.value = widget.panel == null ? 0 : 1;
      _shown = widget.panel;
      _settlePanels();
    }
  }

  void _settlePanels() {
    _views.removeWhere((panel, _) => panel != _shown);
    _blend?.value = 1;
  }

  void _show(DesktopInspectorPanel panel, {required bool immediate}) {
    if (panel == _shown) return;
    _shown = panel;
    if (immediate || _views.isEmpty || _controller.value <= 0) {
      return _settlePanels();
    }
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.effects,
    );
    if (fade.duration == Duration.zero) return _settlePanels();
    final blend = _blend ??=
        AnimationController(vsync: SteadyStartTicks(this, smoothGaps: true))
          ..addStatusListener((status) {
            if (status.isCompleted && _views.length > 1) {
              setState(() => _views.removeWhere((key, _) => key != _shown));
            }
          });
    // The outgoing opacity is exactly the complement of the incoming one.
    // Reversing a cross-fade must never start a fresh transparent pane.
    final from = _views.containsKey(panel) ? 1 - blend.value : 0.0;
    blend.value = from;
    blend.animateTo(1, duration: fade.duration * (1 - from), curve: fade.curve);
  }

  @override
  void didUpdateWidget(DesktopInspectorTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final panel = widget.panel;
    final moved =
        (panel == null ? widget.elsewhere : oldWidget.elsewhere) != null;
    final reduce = _still || moved;
    if (panel != null) _show(panel, immediate: reduce);
    if ((panel == null) == (oldWidget.panel == null)) return;
    // Mornye's pane takes its timed curve for the share of the way left.
    final mornye = desktopInspectorMotion(context);
    Duration mornyeTime(double distance) =>
        mornye.duration * distance.clamp(0.0, 1.0);
    if (panel != null) {
      if (reduce) {
        _controller.value = 1;
      } else if (context.isMornye) {
        _controller.animateTo(
          1,
          duration: mornyeTime(1 - _controller.value),
          curve: mornye.curve,
        );
      } else {
        // A pane closing when it opens again turns on its own velocity.
        _controller.animateWith(
          SpringSimulation(
            _inspectorSpring(),
            _controller.value,
            1,
            _controller.velocity,
            snapToEnd: true,
          ),
        );
      }
    } else {
      void finish() {
        if (mounted && widget.panel == null && _controller.value == 0) {
          setState(() {
            _shown = null;
            _settlePanels();
          });
        }
      }

      if (reduce) {
        _controller.value = 0;
        finish();
      } else if (context.isMornye) {
        _controller
            .animateBack(
              0,
              duration: mornyeTime(_controller.value),
              curve: mornye.curve,
            )
            .whenCompleteOrCancel(finish);
      } else {
        // Material exits on M3's standard accelerate curve with no overshoot.
        _controller
            .animateBack(
              0,
              duration: MotionPace.duration(const Duration(milliseconds: 220)),
              curve: Easing.standardAccelerate,
            )
            .whenCompleteOrCancel(finish);
      }
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _views.clear();
    _settlePanels();
  }

  @override
  void dispose() {
    _controller.dispose();
    _blend?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox.shrink();
    _views.putIfAbsent(shown, () => widget.builder(context, shown));
    final opacity = _blend ?? kAlwaysCompleteAnimation;
    // Until the pane has slid away it still shields the page beneath it,
    // just as it does before the incoming controls become visible.
    final input = widget.panel == null ? kAlwaysDismissedAnimation : opacity;
    final content = Stack(
      alignment: AlignmentDirectional.topStart,
      children: [
        for (final entry in _views.entries)
          _PaneInput(
            key: ValueKey(entry.key),
            opacity: entry.key == shown ? input : null,
            child: ExcludeFocus(
              excluding: entry.key != widget.panel,
              child: ExcludeSemantics(
                excluding: entry.key != widget.panel,
                child: FadeTransition(
                  opacity: entry.key == shown
                      ? opacity
                      : ReverseAnimation(opacity),
                  child: entry.value,
                ),
              ),
            ),
          ),
      ],
    );
    final pane = RepaintBoundary(child: content);
    final mornye = context.isMornye;
    if (!widget.overlay && mornye) {
      // Only Mornye's split pane changes the layout of its neighbour.
      return ClipRect(
        child: AnimatedBuilder(
          animation: _controller,
          child: pane,
          builder: (context, child) => Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: _controller.value.clamp(0.0, 1.0),
            child: child,
          ),
        ),
      );
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final slide = RepaintingSlideTransition(
      position: _controller.drive(
        Animatable<Offset>.fromCallback((spring) {
          // A floating pane can overshoot. The pane beside the content
          // stops at its width so it cannot cross a layout breakpoint.
          final value = widget.overlay
              ? math.max(0.0, spring)
              : spring.clamp(0.0, 1.0);
          return Offset((1 - value) * (rtl ? -1 : 1), 0);
        }),
      ),
      // An opacity layer would hide the backdrop from Mornye's glass.
      child: mornye
          ? pane
          : FadeTransition(
              opacity: _controller.drive(
                Animatable<double>.fromCallback((t) => t.clamp(0.0, 1.0)),
              ),
              child: pane,
            ),
    );
    return widget.overlay ? slide : ClipRect(child: slide);
  }
}

/// A departing pane is inert. While the incoming pane is still transparent,
/// a click belongs to neither its controls nor the scrim underneath.
class _PaneInput extends SingleChildRenderObjectWidget {
  const _PaneInput({super.key, required this.opacity, required super.child});

  final Animation<double>? opacity;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaneInput(opacity);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPaneInput renderObject,
  ) => renderObject.opacity = opacity;
}

class _RenderPaneInput extends RenderProxyBox {
  _RenderPaneInput(this.opacity);

  Animation<double>? opacity;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final alpha = opacity?.value;
    if (alpha == null) return false;
    if (alpha < 0.5 / 255) return size.contains(position);
    return super.hitTest(result, position: position);
  }
}

/// [scheme]'s secondary text on [fill], moved toward its primary text where
/// a page's artwork tint on the side pane leaves it under 4.5:1.
@visibleForTesting
Color inspectorSecondaryTextOn(ColorScheme scheme, Color fill) {
  double contrast(Color text) {
    final x = text.computeLuminance();
    final y = fill.computeLuminance();
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  var text = scheme.onSurfaceVariant;
  for (var step = 1; step <= 10 && contrast(text) < 4.5; step++) {
    text = Color.lerp(scheme.onSurfaceVariant, scheme.onSurface, step / 10)!;
  }
  return text;
}

/// The current track's lyrics, loaded on their own so the inspector works
/// without the full player.
class _InspectorLyrics extends ConsumerStatefulWidget {
  const _InspectorLyrics({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  ConsumerState<_InspectorLyrics> createState() => _InspectorLyricsState();
}

/// The tags and lyrics the inspector's views share, so a view that takes
/// over from another has them from its first frame.
class _InspectorMetadata {
  static PlayerMetadataController? _shared;
  static int _views = 0;

  static PlayerMetadataController hold() {
    _views++;
    return _shared ??= PlayerMetadataController();
  }

  static void release() {
    if (--_views > 0) return;
    _shared?.dispose();
    _shared = null;
  }
}

class _InspectorLyricsState extends ConsumerState<_InspectorLyrics> {
  final _metadata = _InspectorMetadata.hold();
  final _seekPreview = PlaybackSeekPreview();
  final _mixer = SongMixerController();
  ProviderSubscription<AsyncValue<MediaItem?>>? _mediaItemSub;
  late final LyricsTranslationController _lyricsTranslation;

  @override
  void initState() {
    super.initState();
    desktopNowPlayingOpen.addListener(_covered);
    _lyricsTranslation = ref.read(lyricsTranslationProvider.notifier);
    _mediaItemSub = ref.listenManual<AsyncValue<MediaItem?>>(
      currentMediaItemProvider,
      (previous, next) {
        if (previous?.value?.id == next.value?.id) return;
        unawaited(
          _metadata.load(
            mediaKindOf(next.value).isSong ? next.value : null,
            inspectUnresolvedContentUri: true,
          ),
        );
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    desktopNowPlayingOpen.removeListener(_covered);
    _mediaItemSub?.close();
    _lyricsTranslation.cancel(owner: this);
    _InspectorMetadata.release();
    _seekPreview.dispose();
    _mixer.dispose();
    super.dispose();
  }

  /// Now Playing lies over the panel and has a mixer of its own.
  void _covered() {
    if (desktopNowPlayingOpen.value) _mixer.close();
  }

  @override
  Widget build(BuildContext context) =>
      ref.watch(playerMediaKindProvider).isSpoken
      ? PlayerTranscript(
          seekPreview: _seekPreview,
          colorScheme: widget.colorScheme,
          options: TranscriptOptionsButton(colorScheme: widget.colorScheme),
        )
      : SongMixerScope(
          controller: _mixer,
          child: SongMixerShelf(
            colorScheme: widget.colorScheme,
            child: PlayerLyricsSection(
              metadata: _metadata,
              seekPreview: _seekPreview,
              colorScheme: widget.colorScheme,
              isActive: true,
              options: LyricsOptionsButton(
                metadata: _metadata,
                colorScheme: widget.colorScheme,
                translationOwner: this,
              ),
            ),
          ),
        );
}

class DesktopMaterialQueue extends StatefulWidget {
  const DesktopMaterialQueue({
    super.key,
    required this.colorScheme,
    this.menuHeader = false,
  });

  final ColorScheme colorScheme;

  /// See [PlayerQueueSheet.menuHeader].
  final bool menuHeader;

  @override
  State<DesktopMaterialQueue> createState() => _DesktopMaterialQueueState();
}

class _DesktopMaterialQueueState extends State<DesktopMaterialQueue> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PlayerQueueSheet(
    colorScheme: widget.colorScheme,
    scrollController: _scrollController,
    embedded: true,
    menuHeader: widget.menuHeader,
  );
}
