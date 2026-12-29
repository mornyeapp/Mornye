import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/audio_output_button.dart';
import 'package:mornye/widgets/lyrics_accessibility.dart';
import 'package:mornye/widgets/mornye_player_background.dart'
    show mornyePlayerPanelMotion;
import 'package:mornye/widgets/player_fitted_pane.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_stage.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';

const _landscapeMargin = EdgeInsets.symmetric(horizontal: 16, vertical: 24);

/// Whether a tablet on its side has room for the whole player in one column,
/// which makes way for the lyrics or the queue.
bool mornyeTabletPlayer(Size size) =>
    !isAndroidTv &&
    !isDesktopPlatform &&
    size.width >= 840 &&
    size.height >= 600;

/// Landscape opens on the player. Lyrics can hide their bottom actions until
/// the user touches the player, while the cover and header stay in place.
///
/// A [tablet] has the cover, the title and the transport in one column in
/// the middle. It steps aside for the lyrics or the queue and stays in use
/// beside them, while the output, the lyrics and the queue have their
/// buttons in the corners of the screen.
class MornyeLandscapePlayer extends StatefulWidget {
  const MornyeLandscapePlayer({
    super.key,
    required this.artwork,
    required this.header,
    required this.lyrics,
    required this.queue,
    required this.controls,
    this.volume,
    required this.page,
    required this.isPlaying,
    required this.onPageChanged,
    this.lyricsOptions,
    this.controlsHeldOpen = false,
    this.autoHideLyricsControls = true,
    this.autoHideLyricsControlsWithAccessibility = false,
    this.leadingAction,
    this.tablet = false,
    this.roomBelow = const AlwaysStoppedAnimation(0),
    this.mediaItem,
    this.seekPreview,
    this.colorScheme,
  });

  /// See [mornyeTabletPlayer].
  final bool tablet;

  /// How far the screen goes on under this player, where the lyrics show
  /// once their actions hide.
  final ValueListenable<double> roomBelow;

  /// In place of the lyrics button, for an item without lyrics.
  final Widget? leadingAction;

  /// What the mixer needs, which opens over the cover; null without one.
  final MediaItem? mediaItem;
  final PlaybackSeekPreview? seekPreview;
  final ColorScheme? colorScheme;

  final Widget artwork;
  final Widget header;
  final Widget lyrics;
  final Widget queue;
  final Widget controls;

  /// Null when the person hid the volume from the player menu.
  final Widget? volume;
  final int page;
  final bool isPlaying;
  final bool controlsHeldOpen;
  final bool autoHideLyricsControls;
  final bool autoHideLyricsControlsWithAccessibility;
  final ValueChanged<int> onPageChanged;
  final Widget? lyricsOptions;

  @override
  State<MornyeLandscapePlayer> createState() => _MornyeLandscapePlayerState();
}

class _MornyeLandscapePlayerState extends State<MornyeLandscapePlayer> {
  /// The height a short window needs over its actions to keep the volume row
  /// under the transport: with less, the hardware buttons set the volume.
  static const double _volumeRoom = 160;

  Timer? _hideTimer;
  bool _actionsVisible = true;
  bool _audioOutputOpen = false;

  bool get _accessibilityBlocksAutoHide =>
      LyricsAccessibility.accessibleNavigationOf(context) &&
      !widget.autoHideLyricsControlsWithAccessibility;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.autoHideLyricsControls ||
        isAndroidTv ||
        _accessibilityBlocksAutoHide) {
      _actionsVisible = true;
      _hideTimer?.cancel();
    } else {
      _scheduleHide();
    }
  }

  @override
  void didUpdateWidget(MornyeLandscapePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page ||
        oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.autoHideLyricsControls != widget.autoHideLyricsControls ||
        oldWidget.autoHideLyricsControlsWithAccessibility !=
            widget.autoHideLyricsControlsWithAccessibility) {
      _actionsVisible = true;
      _scheduleHide();
    } else if (oldWidget.controlsHeldOpen != widget.controlsHeldOpen) {
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (widget.page != 1 ||
        !widget.autoHideLyricsControls ||
        isAndroidTv ||
        !widget.isPlaying ||
        widget.controlsHeldOpen ||
        !_actionsVisible ||
        _audioOutputOpen ||
        _accessibilityBlocksAutoHide ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      if (!TickerMode.valuesOf(context).enabled) return;
      if (ModalRoute.of(context)?.isCurrent == false) {
        _scheduleHide();
        return;
      }
      setState(() => _actionsVisible = false);
    });
  }

  void _reveal() {
    if (!_actionsVisible) setState(() => _actionsVisible = true);
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  // Pages dissolve on Mornye's effects spring and the actions on its fast
  // one; reduced motion cuts.
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);
  AppMotionSpec get _pageFade =>
      MediaQuery.disableAnimationsOf(context) ? _still : MornyeMotion.effects;
  AppMotionSpec get _actionsFade => MediaQuery.disableAnimationsOf(context)
      ? _still
      : MornyeMotion.effectsFast;

  /// A page's button, lit while its page is open: a tablet's as a white disc,
  /// a phone's under a veil.
  Widget _pageButton(int page, IconData icon, String tooltip) {
    final open = widget.page == page;
    final disc = open && widget.tablet;
    return IconButton(
      tooltip: tooltip,
      isSelected: open,
      color: disc ? const Color(0xB3000000) : Colors.white,
      style: IconButton.styleFrom(
        backgroundColor: open
            ? Colors.white.withValues(alpha: disc ? 0.7 : 0.16)
            : Colors.transparent,
        // The disc is smaller than the 48 dp the button keeps for a finger.
        fixedSize: widget.tablet ? const Size.square(38) : null,
        minimumSize: widget.tablet ? const Size.square(38) : null,
        padding: widget.tablet ? EdgeInsets.zero : null,
      ),
      icon: Icon(icon, size: widget.tablet ? 23 : null),
      onPressed: () => widget.onPageChanged(open ? 0 : page),
    );
  }

  Widget get _lyricsButton =>
      widget.leadingAction ??
      _pageButton(
        1,
        CupertinoIcons.quote_bubble,
        widget.page == 1
            ? context.l10n.nowPlayingTabPlayer
            : context.l10n.nowPlayingTabLyrics,
      );

  Widget get _queueButton =>
      _pageButton(2, CupertinoIcons.list_bullet, context.l10n.nowPlayingUpNext);

  Widget get _outputButton => AudioOutputButton(
    color: Colors.white,
    onPickerChanged: (open) {
      if (!mounted) return;
      setState(() => _audioOutputOpen = open);
      _scheduleHide();
    },
  );

  Widget _actionsRow() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [_lyricsButton, _outputButton, _queueButton],
  );

  Widget _lyricsPane({double? optionsTop, double? optionsBottom}) => Stack(
    fit: StackFit.expand,
    children: [
      Padding(
        padding: EdgeInsetsDirectional.only(
          end: widget.tablet ? _lyricsEnd(MediaQuery.widthOf(context)) : 0,
        ),
        child: _LandscapeLyricsViewport(
          // A tablet's corner buttons never hide.
          controlsVisible: _actionsVisible || widget.tablet,
          margin: widget.tablet ? 0 : _landscapeMargin.bottom,
          actions: widget.tablet ? _cornerRow : 48,
          roomBelow: widget.roomBelow,
          child: widget.lyrics,
        ),
      ),
      if (widget.lyricsOptions != null)
        PositionedDirectional(
          end: widget.tablet ? _cornerEnd : 20,
          top: optionsTop,
          bottom: optionsBottom,
          child: IgnorePointer(
            ignoring: !_actionsVisible,
            child: AnimatedOpacity(
              opacity: _actionsVisible ? 1 : 0,
              duration: _actionsFade.duration,
              curve: _actionsFade.curve,
              child: widget.lyricsOptions!,
            ),
          ),
        ),
    ],
  );

  /// Keeps the page on its way out under the one coming in.
  static Widget _stackPages(Widget? current, List<Widget> previous) => Stack(
    fit: StackFit.expand,
    children: [
      for (final child in [...previous, ?current])
        IgnorePointer(
          key: child.key,
          ignoring: child != current,
          child: ExcludeSemantics(excluding: child != current, child: child),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) =>
      widget.tablet ? _buildTablet(context) : _buildPhone(context);

  // The tablet's measures are those of the system's own player on an 11 inch
  // screen of 1210x834.

  /// What the controls keep free at both sides of the column: the cover, the
  /// title and the timeline share these edges.
  static const double _columnInset = mornyeLyricsContentInset;

  /// The height under the cover down to the corner buttons at the usual text
  /// size, with the title's two lines counted apart as they grow with it.
  static const double _underCover = 142;
  static const double _titleLines = 50;
  static const double _volumeRow = 44;

  /// The room the corner buttons take at the bottom.
  static const double _cornerRow = 56;

  /// Where the corner buttons stand from the sides: their glyphs share the
  /// column's edge at the start.
  static const double _cornerStart = 43;
  static const double _cornerEnd = 47;

  /// The least a column leaves free beside the lyrics or the queue.
  static const double _columnMargin = 55;

  /// Where the lyrics start, as a share of the width.
  static const double _paneAt = 0.475;

  /// What the lines leave free for the lyrics menu at their end.
  static double _lyricsEnd(double width) => width * 0.1;

  Widget _buildTablet(BuildContext context) {
    final open = widget.page != 0;
    final motion = mornyePlayerPanelMotion(context);
    final titleLines = MediaQuery.textScalerOf(context).scale(_titleLines);
    return Listener(
      onPointerDown: (_) => _hideTimer?.cancel(),
      onPointerUp: (_) => _scheduleHide(),
      onPointerCancel: (_) => _scheduleHide(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          // The lines and the rows bring the same inset themselves.
          final paneStart = size.width * _paneAt;
          final cover =
              (size.height -
                      _underCover -
                      titleLines -
                      (widget.volume == null ? 0 : _volumeRow) -
                      _cornerRow)
                  .clamp(120.0, paneStart - 2 * _columnMargin);
          // A small cover leaves the title and the transport their room.
          final column = math.max(cover, 300.0) + 2 * _columnInset;
          final asideAt =
              2 * ((paneStart - column) / 2) / (size.width - column) - 1;
          return Stack(
            fit: StackFit.expand,
            children: [
              PositionedDirectional(
                start: paneStart - _columnInset,
                end: 0,
                top: 0,
                bottom: 0,
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) {
                    if (!_actionsVisible) {
                      setState(() => _actionsVisible = true);
                    }
                  },
                  child: AnimatedSwitcher(
                    duration: motion.duration,
                    // The column leaves the pane's room before it fills.
                    switchInCurve: const Interval(0.3, 1),
                    switchOutCurve: const Interval(0.5, 1),
                    layoutBuilder: _stackPages,
                    child: switch (widget.page) {
                      1 => KeyedSubtree(
                        key: const ValueKey(1),
                        child: _lyricsPane(optionsTop: 34),
                      ),
                      2 => Padding(
                        key: const ValueKey(2),
                        padding: const EdgeInsetsDirectional.only(
                          end: _columnMargin - _columnInset,
                          bottom: _cornerRow,
                        ),
                        child: widget.queue,
                      ),
                      _ => null,
                    },
                  ),
                ),
              ),
              AnimatedAlign(
                key: const ValueKey('tablet-player-column'),
                duration: motion.duration,
                curve: motion.curve,
                alignment: AlignmentDirectional(open ? asideAt : 0, -1),
                child: SizedBox(
                  width: column,
                  height: size.height - _cornerRow,
                  // Room left over stays mostly under the column.
                  child: Align(
                    alignment: const Alignment(0, -0.4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: SongMixerStage(
                            mediaItem: widget.mediaItem,
                            colorScheme:
                                widget.colorScheme ??
                                Theme.of(context).colorScheme,
                            side: cover,
                            gap: 20,
                            centered: true,
                            inset: _columnInset,
                            cover: (_) => widget.artwork,
                            title: Padding(
                              // The dots end over the timeline's end.
                              padding: const EdgeInsetsDirectional.only(
                                start: _columnInset,
                                end: _columnInset - 12,
                              ),
                              child: widget.header,
                            ),
                          ),
                        ),
                        widget.controls,
                        if (widget.volume case final volume?)
                          Padding(
                            // Its own 28 pt leave it wider than the timeline.
                            padding: const EdgeInsets.symmetric(
                              horizontal: _columnInset - 28,
                            ),
                            child: volume,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: _cornerStart,
                bottom: _cornerRow - 48,
                child: _outputButton,
              ),
              PositionedDirectional(
                end: _cornerEnd,
                bottom: _cornerRow - 48,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [_lyricsButton, _queueButton],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The cover, over which the mixer opens beside the lyrics.
  Widget _phoneArtwork() {
    final item = widget.mediaItem;
    final preview = widget.seekPreview;
    final scheme = widget.colorScheme;
    if (item == null || preview == null || scheme == null) {
      return widget.artwork;
    }
    return SongMixerDock(
      mediaItem: item,
      seekPreview: preview,
      colorScheme: scheme,
      fill: true,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: widget.artwork,
    );
  }

  Widget _buildPhone(BuildContext context) => Listener(
    onPointerDown: (_) => _hideTimer?.cancel(),
    onPointerUp: (_) => _scheduleHide(),
    onPointerCancel: (_) => _scheduleHide(),
    child: Padding(
      padding: _landscapeMargin,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap:
                  widget.page == 1 &&
                      !widget.controlsHeldOpen &&
                      !isAndroidTv &&
                      !_accessibilityBlocksAutoHide
                  ? () {
                      setState(() => _actionsVisible = !_actionsVisible);
                      _scheduleHide();
                    }
                  : null,
              child: _phoneArtwork(),
            ),
          ),
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) {
                if (!_actionsVisible) {
                  setState(() => _actionsVisible = true);
                }
              },
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: widget.header,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedSwitcher(
                            duration: _pageFade.duration,
                            switchInCurve: _pageFade.curve,
                            switchOutCurve: _pageFade.leaving,
                            layoutBuilder: _stackPages,
                            // A phone on its side: the controls shrink to fit
                            // over the actions. The volume row stays only
                            // where it leaves the transport near full size.
                            child:
                                widget.page == 0 &&
                                    isShortWindow(MediaQuery.sizeOf(context))
                                ? Padding(
                                    key: const ValueKey('landscape-controls'),
                                    padding: const EdgeInsets.only(bottom: 48),
                                    child: PlayerFittedPane(
                                      children: [
                                        widget.controls,
                                        if (constraints.maxHeight - 48 >=
                                            _volumeRoom)
                                          ?widget.volume,
                                      ],
                                    ),
                                  )
                                : widget.page == 0
                                ? SingleChildScrollView(
                                    key: const ValueKey('landscape-controls'),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: constraints.maxHeight,
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceEvenly,
                                        children: [
                                          widget.controls,
                                          ?widget.volume,
                                          const SizedBox(height: 48),
                                        ],
                                      ),
                                    ),
                                  )
                                : Padding(
                                    key: ValueKey(widget.page),
                                    padding: EdgeInsets.only(
                                      bottom: widget.page == 2 ? 48 : 0,
                                    ),
                                    child: widget.page == 2
                                        ? widget.queue
                                        : _lyricsPane(optionsBottom: 52),
                                  ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 48,
                            child: GestureDetector(
                              key: const ValueKey('landscape-actions-reveal'),
                              behavior: HitTestBehavior.opaque,
                              onTap: _reveal,
                              child: IgnorePointer(
                                ignoring: !_actionsVisible,
                                child: ExcludeSemantics(
                                  excluding: !_actionsVisible,
                                  child: AnimatedOpacity(
                                    opacity: _actionsVisible ? 1 : 0,
                                    duration: _actionsFade.duration,
                                    curve: _actionsFade.curve,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      child: _actionsRow(),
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
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Let lyrics pass behind the footer without leaving readable text underneath
/// its controls. A single opacity mask recedes when those controls hide.
class _LandscapeLyricsViewport extends ConsumerWidget {
  const _LandscapeLyricsViewport({
    required this.controlsVisible,
    required this.roomBelow,
    required this.margin,
    required this.actions,
    required this.child,
  });

  final bool controlsVisible;

  /// What the player keeps free under itself.
  final double margin;

  /// The height of the actions at its bottom.
  final double actions;
  final ValueListenable<double> roomBelow;
  final Widget child;

  // The lyrics go on under the player's own margin and the room below it,
  // to the edge of the screen, where they show once the actions hide.
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ValueListenableBuilder<double>(
        valueListenable: roomBelow,
        builder: (context, room, _) => _viewport(context, margin + room),
      );

  Widget _viewport(BuildContext context, double below) {
    return ClipRect(
      key: const ValueKey('landscape-lyrics-viewport'),
      clipper: _LyricsRoomBelowClipper(below),
      child: LayoutBuilder(
        builder: (context, constraints) => OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: constraints.maxHeight + below,
          maxHeight: constraints.maxHeight + below,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: controlsVisible ? 1 : 0),
            // Follows the actions it makes room for.
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : MornyeMotion.effectsFast.duration,
            curve: MornyeMotion.effectsFast.curve,
            child: child,
            builder: (context, progress, child) => MornyeLyricsFadeMask(
              opaque: progress == 0,
              maskKey: (progress, below),
              // Nothing shows under the actions' row while it is up.
              clipBottom: progress == 1
                  ? constraints.maxHeight - actions
                  : null,
              shaderCallback: (bounds) {
                final height = bounds.height.clamp(1.0, double.infinity);
                // The actions' row, which ends where the margin starts.
                final end = (height - below - actions).clamp(0.0, height);
                final start = (end - 64).clamp(0.0, end);
                final under = Colors.white.withValues(alpha: 1 - progress);
                return LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.white, under, under],
                  stops: [0, start / height, end / height, 1],
                ).createShader(bounds);
              },
              child: LyricsMaskEdgeClip(child: child!),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clips to the box and the room [below] it.
class _LyricsRoomBelowClipper extends CustomClipper<Rect> {
  const _LyricsRoomBelowClipper(this.below);

  final double below;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width, size.height + below);

  @override
  bool shouldReclip(_LyricsRoomBelowClipper oldClipper) =>
      below != oldClipper.below;
}

/// A lyrics fade that paints its child directly while [opaque] says the
/// whole gradient is opaque, which [BlendMode.dstIn] leaves unchanged. It
/// stays in the tree in both states, so the lyric list never remounts.
class MornyeLyricsFadeMask extends ShaderMask {
  const MornyeLyricsFadeMask({
    super.key,
    required this.opaque,
    this.maskKey,
    this.clipBottom,
    required super.shaderCallback,
    super.child,
  }) : super(blendMode: BlendMode.dstIn);

  final bool opaque;

  /// When provided, unchanged rebuilds with a fresh [shaderCallback] closure
  /// keep the retained shader layer instead of marking the mask dirty.
  final Object? maskKey;

  /// Caps the offscreen mask height when everything below [clipBottom] is
  /// fully transparent, shrinking the [ShaderMaskLayer] render target.
  final double? clipBottom;

  @override
  RenderShaderMask createRenderObject(BuildContext context) =>
      _RenderLyricsFadeMask(
        opaque: opaque,
        maskKey: maskKey,
        clipBottom: clipBottom,
        shaderCallback: shaderCallback,
      );

  @override
  void updateRenderObject(BuildContext context, RenderShaderMask renderObject) {
    final mask = renderObject as _RenderLyricsFadeMask;
    mask
      ..opaque = opaque
      ..clipBottom = clipBottom
      ..blendMode = blendMode
      ..updateShader(shaderCallback, maskKey: maskKey);
  }
}

class _RenderLyricsFadeMask extends RenderShaderMask {
  _RenderLyricsFadeMask({
    required bool opaque,
    required Object? maskKey,
    required double? clipBottom,
    required super.shaderCallback,
  }) : _opaque = opaque,
       _maskKey = maskKey,
       _clipBottom = clipBottom,
       super(blendMode: BlendMode.dstIn);

  bool _opaque;
  Object? _maskKey;
  double? _clipBottom;
  final _clip = LayerHandle<ClipRectLayer>();

  set opaque(bool value) {
    if (_opaque == value) return;
    _opaque = value;
    markNeedsPaint();
  }

  set clipBottom(double? value) {
    if (_clipBottom == value) return;
    _clipBottom = value;
    markNeedsPaint();
  }

  void updateShader(ShaderCallback callback, {Object? maskKey}) {
    if (maskKey != null && _maskKey == maskKey) return;
    _maskKey = maskKey;
    shaderCallback = callback;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final lyrics = child;
    if (_opaque && lyrics != null) {
      // Drop the layer retained from a frame that faded the lyrics.
      layer = null;
      _clip.layer = null;
      context.paintChild(lyrics, offset);
      return;
    }
    final clipBottom = _clipBottom;
    if (lyrics == null || clipBottom == null || clipBottom >= size.height) {
      _clip.layer = null;
      super.paint(context, offset);
      return;
    }
    final visible = Rect.fromLTWH(
      0,
      0,
      size.width,
      clipBottom.clamp(0.0, size.height),
    );
    layer = (layer ?? ShaderMaskLayer())
      ..shader = shaderCallback(Offset.zero & size)
      ..maskRect = visible.shift(offset)
      ..blendMode = blendMode;
    context.pushLayer(layer!, (context, offset) {
      _clip.layer = context.pushClipRect(
        lyrics.needsCompositing,
        offset,
        visible,
        (context, offset) => context.paintChild(lyrics, offset),
        oldLayer: _clip.layer,
      );
    }, offset);
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}
