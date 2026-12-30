import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show
        M3EButtonDecoration,
        M3EButtonGroup,
        M3EButtonGroupAction,
        M3EButtonGroupType,
        M3EButtonSize,
        M3EButtonStyle;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/song_mixer/mixer_faders.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';
import 'package:mornye/widgets/song_mixer/song_parts_sheet.dart';

/// The choices over the sliders, the sliders, and around them what of the
/// player stays in reach. [open] runs from 0 to 1 as they come in.
class SongMixerPane extends StatefulWidget {
  const SongMixerPane({
    super.key,
    required this.open,
    required this.colorScheme,
    this.heading,
    this.dock,
  });

  final double open;
  final ColorScheme colorScheme;

  /// The song beside its small cover, over the sliders.
  final MediaItem? heading;

  /// The play button and the timeline under them.
  final Widget? dock;

  /// The small cover beside the heading in a pane [height] tall; 0 where the
  /// sliders need the room.
  static double thumbFor(BuildContext context, double height) =>
      height - _needed(context, names: true) >= _thumb + _air ? _thumb : 0;

  static const _thumb = 60.0;
  static const _air = 16.0;
  static const _least = 110.0;

  /// The split button in a row of its own, in a slim panel.
  static const _splitRow = 52.0;

  static double _presets(BuildContext context) =>
      context.isMornye ? (isDesktopPlatform ? 48 : 72) : 60;

  static double _needed(BuildContext context, {required bool names}) =>
      _presets(context) +
      _least +
      (names ? SongMixerFaders.namesHeight(context) : 0);

  /// Whether a pane [width] wide has no room beside its choices.
  static bool isSlim(double width) => width < 260;

  /// The height of a pane where the page leaves it the choice.
  static double heightFor(
    BuildContext context, {
    bool dock = true,
    bool slim = false,
  }) {
    final sliders = (MediaQuery.heightOf(context) * 0.242).clamp(_least, 230.0);
    return _presets(context) +
        sliders +
        SongMixerFaders.namesHeight(context) +
        (dock ? SongMixerDock.rowHeight + _air : 0) +
        (slim ? _splitRow : 0);
  }

  @override
  State<SongMixerPane> createState() => _SongMixerPaneState();
}

/// Only the transforms, fades and travelling controls change on each tick.
/// Keep the same children through a reversal. They still see changes to
/// their own dependencies, including the language, direction and text size.
class _MixerControls {
  _MixerControls(this.style);

  final MixerStyle style;
  late final presets = _MixerPresets(style: style);
  late final split = _MixerSplitButton(style: style);
  late final wideSplit = _MixerSplitButton(style: style, wide: true);
  late final named = SongMixerFaders(style: style);
  late final plain = SongMixerFaders(style: style, showNames: false);
}

class _SongMixerPaneState extends State<SongMixerPane> {
  _MixerControls? _controls;

  @override
  Widget build(BuildContext context) {
    final open = widget.open;
    final colorScheme = widget.colorScheme;
    final style = MixerStyle.of(context, colorScheme);
    if (_controls?.style != style) _controls = _MixerControls(style);
    final controls = _controls!;
    final controller = SongMixerScope.maybeOf(context);
    final shown = mixerRamp(open, 0.42, 0.86);
    Widget arriving(Widget child, {double shift = 34, double? opacity}) =>
        Transform.translate(
          offset: Offset(0, (1 - open.clamp(0.0, 1.0)) * shift),
          child: Opacity(opacity: opacity ?? shown, child: child),
        );
    final done = Opacity(
      opacity: mixerRamp(open, 0.45, 0.95),
      child: AppIconButton.filledTonal(
        key: const ValueKey('song-mixer-done'),
        tooltip: context.l10n.dialogDone,
        style: IconButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          backgroundColor: style.rest,
        ),
        icon: const AppIcon(Icons.check),
        onPressed: controller?.close,
      ),
    );
    final heading = widget.heading;
    final dock = widget.dock;
    return IgnorePointer(
      ignoring: !(controller?.open ?? false),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): ?controller?.close,
        },
        child: Theme(
          data: Theme.of(context).copyWith(colorScheme: colorScheme),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // A slim side panel leaves its button to close the mixer.
              final slim = SongMixerPane.isSlim(constraints.maxWidth);
              const air = SongMixerPane._air;
              const extra = SongMixerPane._splitRow;
              var height =
                  constraints.maxHeight -
                  (dock == null ? 0 : SongMixerDock.rowHeight + air);
              final needed = SongMixerPane._needed(context, names: true);
              final splitRow = slim && height - extra >= needed;
              if (splitRow) height -= extra;
              final thumb = heading == null
                  ? 0.0
                  : SongMixerPane.thumbFor(context, height);
              final names = height - thumb >= needed;
              final theme = Theme.of(context).textTheme;
              // The rows over the sliders have one height at every text size.
              Widget row(Widget child) => MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: child,
              );
              return Column(
                children: [
                  if (thumb > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: air),
                      child: SizedBox(
                        height: thumb,
                        child: row(
                          Row(
                            children: [
                              SizedBox(width: thumb + 14),
                              Expanded(
                                child: Opacity(
                                  opacity: mixerRamp(open, 0.62, 0.95),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        heading!.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: colorScheme.onSurface,
                                        ),
                                      ),
                                      if (heading.artist case final artist?)
                                        Text(
                                          artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.bodyMedium?.copyWith(
                                            color: context.isMornye
                                                ? colorScheme.onSurface
                                                      .withValues(alpha: 0.72)
                                                : colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              done,
                            ],
                          ),
                        ),
                      ),
                    ),
                  arriving(
                    shift: 16,
                    opacity: mixerRamp(open, 0.45, 0.95),
                    SizedBox(
                      height: SongMixerPane._presets(context),
                      child: Row(
                        crossAxisAlignment: context.isMornye
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.start,
                        children: [
                          Expanded(child: row(controls.presets)),
                          if (!slim) controls.split,
                          if (thumb == 0 && dock == null && !slim) ...[
                            const SizedBox(width: 8),
                            done,
                          ],
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: arriving(names ? controls.named : controls.plain),
                  ),
                  if (splitRow) arriving(row(controls.wideSplit)),
                  if (dock != null)
                    Padding(
                      padding: const EdgeInsets.only(top: air),
                      child: SizedBox(
                        height: SongMixerDock.rowHeight,
                        child: Row(
                          children: [
                            Expanded(child: dock),
                            const SizedBox(width: 12),
                            done,
                          ],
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
  }
}

/// The whole song, only the music or only the voice, in one tap.
class _MixerPresets extends StatelessWidget {
  const _MixerPresets({required this.style});

  final MixerStyle style;

  static const _choices = [
    SongLevels.whole,
    SongLevels.musicOnly,
    SongLevels.vocalsOnly,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = [
      l10n.songMixerWhole,
      l10n.songMixerMusicOnly,
      l10n.songMixerVocalsOnly,
    ];
    void choose(int index) => playbackSongLevels.value = _choices[index];
    return MixerLevelBuilder<int>(
      select: _choices.indexOf,
      builder: (context, chosen, _) {
        if (style.tiles) {
          return MornyeSegmentedControl(
            labels: labels,
            selectedIndex: chosen,
            onChanged: choose,
            samplesBackdrop: false,
            compact: isDesktopPlatform,
            shrinksLabels: true,
          );
        }
        final colors = style.scheme;
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 4) / 3;
            Widget label(String text) => SizedBox(
              width: math.max(0, width - 20),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(text, maxLines: 1),
              ),
            );
            Color at(Set<WidgetState> states, Color on, Color off) =>
                states.contains(WidgetState.selected) ? on : off;
            return MaterialExpressiveScope(
              skipAutofocus: true,
              child: M3EButtonGroup(
                type: M3EButtonGroupType.connected,
                style: M3EButtonStyle.filled,
                spacing: 2,
                size: M3EButtonSize.sm.copyWith(height: 48, hPadding: 10),
                decoration: M3EButtonDecoration(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => at(states, colors.onSurface, style.rest),
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => at(states, colors.surface, colors.onSurface),
                  ),
                ),
                selectedIndex: chosen < 0 ? null : chosen,
                selectionRequired: true,
                onSelectedIndexChanged: (index) {
                  if (index != null) choose(index);
                },
                actions: [
                  for (final text in labels)
                    M3EButtonGroupAction(
                      minWidth: width,
                      semanticLabel: text,
                      label: label(text),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Gives the music one slider or one for each of its parts, which may take
/// the model first. Only where the device can use it.
class _MixerSplitButton extends ConsumerWidget {
  const _MixerSplitButton({required this.style, this.wide = false});

  final MixerStyle style;

  /// As wide as its place, with its words in sight.
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(songPartsModelProvider);
    if (!model.fits) return const SizedBox.shrink();
    final split = ref.watch(songMixerSplitProvider);
    final l10n = context.l10n;
    Future<void> press() async {
      final settings = ref.read(settingsProvider.notifier);
      if (split) return settings.setSongMixerSplit(false);
      if (!model.isHere && !await offerSongPartsModel(context, ref)) return;
      settings
        ..setSongMixerModel(true)
        ..setSongMixerSplit(true);
    }

    final text = split ? l10n.songMixerJoin : l10n.songMixerSplit;
    final icon = model.isOnItsWay
        ? SizedBox.square(
            dimension: 20,
            child: AppProgressIndicator.circular(
              value: model.progress,
              color: style.scheme.onSurface,
              strokeWidth: 2.5,
              wavy: false,
            ),
          )
        : const AppIcon.adaptive(Icons.call_split);
    if (wide) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SizedBox(
          width: double.infinity,
          height: 40,
          child: FilledButton.tonal(
            key: const ValueKey('song-mixer-split'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: Theme.of(context).textTheme.labelMedium,
              foregroundColor: style.scheme.onSurface,
              backgroundColor: style.rest,
            ),
            onPressed: () => unawaited(press()),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  IconTheme.merge(
                    data: const IconThemeData(size: 18),
                    child: icon,
                  ),
                  const SizedBox(width: 8),
                  Text(text, maxLines: 1),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: AppIconButton.filledTonal(
        key: const ValueKey('song-mixer-split'),
        tooltip: text,
        isSelected: split,
        style: IconButton.styleFrom(
          foregroundColor: split
              ? style.scheme.surface
              : style.scheme.onSurface,
          backgroundColor: split ? style.scheme.onSurface : style.rest,
        ),
        icon: icon,
        onPressed: () => unawaited(press()),
      ),
    );
  }
}

/// The player's controls, which make way for the mixer: the play button and
/// the timeline slide into one row under the sliders, the rest leaves.
///
/// In an upright player it stands at the foot of the page and takes the
/// height it needs. With [fill] it stays in the box it is given.
class SongMixerDock extends StatefulWidget {
  const SongMixerDock({
    super.key,
    required this.mediaItem,
    required this.seekPreview,
    required this.colorScheme,
    required this.child,
    this.fill = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 24),
  });

  final MediaItem mediaItem;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;
  final Widget child;
  final bool fill;
  final EdgeInsets padding;

  static const rowHeight = 56.0;

  @override
  State<SongMixerDock> createState() => _SongMixerDockState();
}

class _SongMixerDockState extends State<SongMixerDock> {
  final _parts = SongMixerParts();
  bool _away = false;

  /// The sizes of the controls as they set off.
  final _from = <SongMixerPartRole, Size>{};

  void _follow(double open) {
    final away = open > 0;
    if (away == _away) return;
    _away = away;
    if (!away) return;
    for (final role in SongMixerPartRole.values) {
      final size = _parts.originOf(role)?.size;
      size == null ? _from.remove(role) : _from[role] = size;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (SongMixerScope.maybeOf(context) == null) return widget.child;
    late final play = _DockPlayButton(colorScheme: widget.colorScheme);
    late final timeline = _DockTimeline(
      mediaItem: widget.mediaItem,
      seekPreview: widget.seekPreview,
      colorScheme: widget.colorScheme,
    );
    return SongMixerMotion(
      builder: (context, open) {
        _follow(open);
        final leaving = 1 - mixerRamp(open, 0, 0.42);
        final own = IgnorePointer(
          ignoring: open > 0,
          child: ExcludeFocus(
            excluding: open > 0,
            child: ExcludeSemantics(
              excluding: open > 0,
              child: Transform.translate(
                offset: Offset(0, 26 * (1 - leaving)),
                child: Opacity(
                  opacity: leaving,
                  child: TickerMode(
                    enabled: leaving > 0,
                    child: SongMixerPartsScope(
                      parts: _parts,
                      away: _away,
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final pane = open <= 0
            ? null
            : Padding(
                padding: widget.padding.copyWith(bottom: 8),
                child: SongMixerPane(
                  open: open,
                  colorScheme: widget.colorScheme,
                  dock: _row(open, play, timeline),
                ),
              );
        if (widget.fill) {
          return Stack(fit: StackFit.expand, children: [own, ?pane]);
        }
        return _DockBox(
          open: open,
          paneHeight: SongMixerPane.heightFor(context) + 8,
          children: [own, ?pane],
        );
      },
    );
  }

  Widget _row(double open, Widget play, Widget timeline) => Row(
    children: [
      _travel(SongMixerPartRole.play, open, const Size(64, 56), play),
      const SizedBox(width: 8),
      Expanded(
        child: _travel(
          SongMixerPartRole.seek,
          open,
          const Size(double.infinity, 48),
          timeline,
        ),
      ),
    ],
  );

  Widget _travel(SongMixerPartRole role, double open, Size to, Widget child) =>
      _from[role] == null
      // Nothing to leave from, as in a page without the full controls.
      ? SizedBox(
          width: to.width.isFinite ? to.width : null,
          height: to.height,
          child: Opacity(opacity: mixerRamp(open, 0.45, 0.95), child: child),
        )
      : _Travel(
          open: open,
          from: _from[role]!,
          to: to,
          origin: () => _parts.originOf(role),
          child: child,
        );
}

class _DockPlayButton extends ConsumerWidget {
  const _DockPlayButton({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    final mornye = context.isMornye;
    final controller = ref.read(musicPlayerControllerProvider);
    return LayoutBuilder(
      builder: (context, constraints) => IconButton(
        tooltip: playing ? context.l10n.actionPause : context.l10n.tooltipPlay,
        onPressed: loading ? null : () => controller.togglePlayPause(playing),
        style: IconButton.styleFrom(
          fixedSize: constraints.biggest,
          minimumSize: Size.zero,
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(28)),
          ),
          foregroundColor: mornye
              ? colorScheme.onSurface
              : colorScheme.onPrimary,
          backgroundColor: mornye ? Colors.transparent : colorScheme.primary,
          disabledForegroundColor: mornye
              ? colorScheme.onSurface
              : colorScheme.onPrimary,
          disabledBackgroundColor: mornye
              ? Colors.transparent
              : colorScheme.primary,
        ),
        icon: loading
            ? AppLoadingIndicator(
                color: mornye ? colorScheme.onSurface : colorScheme.onPrimary,
              )
            : GlyphSwap(
                value: playing,
                child: AppIcon(
                  playing ? Icons.pause : Icons.play_arrow,
                  size: constraints.maxHeight * (mornye ? 0.72 : 0.5),
                ),
              ),
      ),
    );
  }
}

class _DockTimeline extends StatelessWidget {
  const _DockTimeline({
    required this.mediaItem,
    required this.seekPreview,
    required this.colorScheme,
  });

  final MediaItem mediaItem;
  final PlaybackSeekPreview seekPreview;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    return RepaintBoundary(
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 4,
          activeTrackColor: mornye
              ? colorScheme.onSurface.withValues(alpha: 0.7)
              : colorScheme.primary,
          inactiveTrackColor: mornye
              ? colorScheme.onSurface.withValues(alpha: 0.18)
              : colorScheme.secondaryContainer,
          thumbColor: mornye ? colorScheme.onSurface : colorScheme.primary,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
        ),
        // Time runs left to right in every language.
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: playerSeekSlider(
            mediaId: mediaItem.id,
            duration: mediaItem.duration ?? Duration.zero,
            preview: seekPreview,
          ),
        ),
      ),
    );
  }
}

/// Lays its child out between the size it had in the player and the size it
/// has here, and draws it on its way from there.
class _Travel extends SingleChildRenderObjectWidget {
  const _Travel({
    required this.open,
    required this.from,
    required this.to,
    required this.origin,
    required Widget super.child,
  });

  final double open;
  final Size from;
  final Size to;
  final RenderBox? Function() origin;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTravel(open, from, to, origin);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTravel).update(open, from, to, origin);
}

class _RenderTravel extends RenderProxyBox {
  _RenderTravel(this._open, this._from, this._to, this._origin);

  double _open;
  Size _from;
  Size _to;
  RenderBox? Function() _origin;
  Offset _shift = Offset.zero;

  void update(double open, Size from, Size to, RenderBox? Function() origin) {
    _origin = origin;
    if (_open == open && _from == from && _to == to) return;
    _open = open;
    _from = from;
    _to = to;
    markNeedsLayout();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_to);

  @override
  void performLayout() {
    size = constraints.constrain(_to);
    child!.layout(BoxConstraints.tight(Size.lerp(_from, size, _open)!));
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child!;
    final own = size.center(Offset.zero);
    var center = own;
    if (_open < 1) {
      final origin = _origin();
      if (origin != null) {
        center = Offset.lerp(
          globalToLocal(origin.localToGlobal(origin.size.center(Offset.zero))),
          own,
          _open,
        )!;
      }
    }
    _shift = center - child.size.center(Offset.zero);
    context.paintChild(child, offset + _shift);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);
}

/// The controls and the pane share one foot; the height goes from the one's
/// to the other's.
class _DockBox extends MultiChildRenderObjectWidget {
  const _DockBox({
    required this.open,
    required this.paneHeight,
    required super.children,
  });

  final double open;
  final double paneHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDockBox(open, paneHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderDockBox)
        ..open = open
        ..paneHeight = paneHeight;
}

class _DockParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderDockBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DockParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DockParentData> {
  _RenderDockBox(this._open, this._paneHeight);

  double _open;
  set open(double value) {
    if (_open == value) return;
    _open = value;
    markNeedsLayout();
  }

  double _paneHeight;
  set paneHeight(double value) {
    if (_paneHeight == value) return;
    _paneHeight = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DockParentData) {
      child.parentData = _DockParentData();
    }
  }

  @override
  void performLayout() {
    final width = BoxConstraints.tightFor(width: constraints.maxWidth);
    final controls = firstChild!;
    controls.layout(width, parentUsesSize: true);
    final pane = childAfter(controls);
    var height = controls.size.height;
    if (pane != null) {
      pane.layout(width.tighten(height: _paneHeight));
      height += (_paneHeight - height) * _open;
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
    (controls.parentData! as _DockParentData).offset = Offset(
      0,
      size.height - controls.size.height,
    );
    if (pane != null) {
      (pane.parentData! as _DockParentData).offset = Offset(
        0,
        size.height - _paneHeight,
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Lyrics in a panel of their own, which make room for the mixer under them.
class SongMixerShelf extends StatelessWidget {
  const SongMixerShelf({
    super.key,
    required this.colorScheme,
    required this.child,
    this.enabled = true,
    this.padding = const EdgeInsets.fromLTRB(24, 8, 24, 16),
  });

  final ColorScheme colorScheme;
  final Widget child;

  /// False where the mixer opens in another place.
  final bool enabled;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SongMixerScope.maybeOf(context) == null
      ? child
      : LayoutBuilder(
          builder: (context, constraints) {
            final height = math.min(
              constraints.maxHeight * 0.62,
              SongMixerPane.heightFor(
                    context,
                    dock: false,
                    slim: SongMixerPane.isSlim(
                      constraints.maxWidth - padding.horizontal,
                    ),
                  ) +
                  padding.vertical,
            );
            return SongMixerMotion(
              builder: (context, open) => Column(
                children: [
                  Expanded(child: child),
                  if (open > 0 && enabled)
                    ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: open.clamp(0.0, 1.0),
                        child: SizedBox(
                          height: height,
                          child: Padding(
                            padding: padding,
                            child: SongMixerPane(
                              open: open,
                              colorScheme: colorScheme,
                            ),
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

/// Folds away what stands below the player's controls while the mixer has
/// their place.
class SongMixerFold extends StatelessWidget {
  const SongMixerFold({super.key, required this.child, this.enabled = true});

  final Widget child;

  /// False where the mixer has a pane beside it.
  final bool enabled;

  @override
  Widget build(BuildContext context) => SongMixerScope.maybeOf(context) == null
      ? child
      : SongMixerMotion(
          builder: (context, opened) {
            final open = enabled ? opened : 0.0;
            final shown = 1 - open.clamp(0.0, 1.0);
            return IgnorePointer(
              ignoring: open > 0,
              child: ExcludeFocus(
                excluding: open > 0,
                child: ExcludeSemantics(
                  excluding: open > 0,
                  child: ClipRect(
                    clipBehavior: open > 0 ? Clip.hardEdge : Clip.none,
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: shown,
                      child: Opacity(
                        opacity: 1 - mixerRamp(open, 0, 0.42),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
}
