import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/song_mixer/mixer_marks.dart';
import 'package:mornye/widgets/song_mixer/mixer_painter.dart';
import 'package:mornye/widgets/song_mixer/mixer_rows.dart';
import 'package:mornye/widgets/song_mixer/mixer_scene.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

/// The song as one block that rises and comes apart into its parts, each a
/// slider with the sound of that part in it. Fills the box it is given. The
/// sliders lie on their sides unless Settings has them upright.
class SongMixerFaders extends ConsumerStatefulWidget {
  const SongMixerFaders({
    super.key,
    required this.style,
    this.showNames = true,
  });

  final MixerStyle style;
  final bool showNames;

  /// The height the names take under upright sliders. Those that lie have
  /// them inside and are that much thicker.
  static double namesHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(20) + 8;

  @override
  ConsumerState<SongMixerFaders> createState() => _SongMixerFadersState();
}

class _SongMixerFadersState extends ConsumerState<SongMixerFaders>
    with SingleTickerProviderStateMixin {
  final _scene = MixerScene();
  final _levels = MixerLevels();
  final _focus = {for (final track in MixerTrack.values) track: FocusNode()};
  late final SongPartsMeter _meter;
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  Duration _last = Duration.zero;
  bool _onStage = false;
  bool _visible = false;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    _meter = ref.read(songPartsMeterProvider);
    _hidden = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused => true,
      _ => false,
    };
    _lifecycle = AppLifecycleListener(
      onHide: () => _setHidden(true),
      onShow: () => _setHidden(false),
    );
    _meter.state.addListener(_wake);
    _ticker = createTicker(_tick);
    playbackSongLevels.addListener(_wake);
    for (final node in _focus.values) {
      node.addListener(_wake);
    }
    for (final part in SongPart.values) {
      _scene.of(part).level.jump(playbackSongLevels.value.of(part));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scene.still = MediaQuery.disableAnimationsOf(context);
    _onStage = TickerMode.valuesOf(context).enabled;
    _syncVisibility();
    _wake();
  }

  void _setHidden(bool hidden) {
    _hidden = hidden;
    _syncVisibility();
  }

  void _syncVisibility() {
    final visible = _onStage && !_hidden;
    if (visible == _visible) return;
    _visible = visible;
    if (visible) {
      _meter.hold();
      _wake();
    } else {
      _ticker.stop();
      _meter.release();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    playbackSongLevels.removeListener(_wake);
    _meter.state.removeListener(_wake);
    if (_visible) _meter.release();
    _ticker.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    _scene.dispose();
    super.dispose();
  }

  void _wake() {
    if (!_visible || _ticker.isActive || !mounted) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final wasApart = _scene.apart;
    _scene.step(
      math.max(0, seconds),
      playing: ref.read(playbackPlayingProvider),
      state: _meter.state.value,
      levels: playbackSongLevels.value,
    );
    if (_scene.apart != wasApart) setState(() {});
    if (_scene.settled) _ticker.stop();
  }

  void _set(MixerTrack track, double level) {
    final before = _levels.of(track);
    _levels
      ..set(track, level)
      ..keep(track, before);
  }

  KeyEventResult _key(MixerTrack track, KeyEvent event) {
    if (event is KeyUpEvent || !_scene.apart) return KeyEventResult.ignored;
    final level = _levels.of(track);
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _set(track, level + 0.05);
      case LogicalKeyboardKey.arrowDown:
        _set(track, level - 0.05);
      case LogicalKeyboardKey.arrowRight when _scene.rows != null:
        _set(track, level + (_scene.rtl ? -0.05 : 0.05));
      case LogicalKeyboardKey.arrowLeft when _scene.rows != null:
        _set(track, level + (_scene.rtl ? 0.05 : -0.05));
      case LogicalKeyboardKey.home:
        _set(track, 0);
      case LogicalKeyboardKey.end:
        _set(track, 1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.select:
        if (event is KeyDownEvent) _levels.toggle(track);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  MixerTrack? _focused() =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional
      ? MixerTrack.values.where((track) => _focus[track]!.hasFocus).firstOrNull
      : null;

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackPlayingProvider, (_, _) => _wake());
    final split = ref.watch(songMixerSplitProvider);
    if (_scene.split != split) {
      _scene.split = split;
      _wake();
    }
    final l10n = context.l10n;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _scene.rtl = rtl;
    final theme = Theme.of(context).textTheme;
    final upright = ref.watch(
      settingsProvider.select((s) => s.songMixerUpright),
    );
    // Under sliders that lie there is only a little air.
    final below = !widget.showNames
        ? 0.0
        : upright
        ? SongMixerFaders.namesHeight(context)
        : 6.0;
    final scaler = MediaQuery.textScalerOf(context);
    final nameStyle = (theme.labelLarge ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w600,
    );
    final labels = {
      for (final track in MixerTrack.values) track: mixerTrackName(l10n, track),
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final box = Size(size.width, math.max(40, size.height - below));
        _scene
          ..box = box
          ..rows = upright
              ? null
              : MixerRows(
                  slider: Size(box.width, (box.height - 24) / 4),
                  labels: labels,
                  style: nameStyle,
                  scaler: scaler,
                );
        return ValueListenableBuilder(
          valueListenable: _meter.state,
          builder: (context, state, painted) {
            final cannot =
                state == SongPartsState.unavailable ||
                state == SongPartsState.slow;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: MixerPainter(
                        scene: _scene,
                        sound: _meter.frame,
                        focused: _focused,
                        style: widget.style,
                        marks: MixerMarks(context, _scene),
                        labels: widget.showNames || !upright
                            ? labels
                            : const {},
                        message: cannot
                            ? l10n.songMixerUnavailable
                            : l10n.songMixerPreparing,
                        scaler: scaler,
                        nameStyle: nameStyle,
                        radius: upright ? 26 : 18,
                        messageStyle: (theme.titleMedium ?? const TextStyle())
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
                if (_scene.apart)
                  for (final track in MixerTrack.shown(split: split))
                    Positioned.fromRect(
                      key: ValueKey(track),
                      rect: _scene.place(track).inflate(4),
                      child: _FaderTarget(
                        key: ValueKey('song-mixer-${track.name}'),
                        label: labels[track]!,
                        track: track,
                        scene: _scene,
                        levels: _levels,
                        focus: _focus[track]!,
                        onKey: (event) => _key(track, event),
                        onSet: (level) => _set(track, level),
                        onChanged: _wake,
                      ),
                    )
                else if (cannot)
                  Positioned.fill(
                    child: Semantics(
                      liveRegion: true,
                      label: l10n.songMixerUnavailable,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// One slider's touch, wheel, keyboard and spoken form.
class _FaderTarget extends StatefulWidget {
  const _FaderTarget({
    super.key,
    required this.label,
    required this.track,
    required this.scene,
    required this.levels,
    required this.focus,
    required this.onKey,
    required this.onSet,
    required this.onChanged,
  });

  final String label;
  final MixerTrack track;
  final MixerScene scene;
  final MixerLevels levels;
  final FocusNode focus;
  final KeyEventResult Function(KeyEvent event) onKey;
  final ValueChanged<double> onSet;
  final VoidCallback onChanged;

  @override
  State<_FaderTarget> createState() => _FaderTargetState();
}

class _FaderTargetState extends State<_FaderTarget> {
  int? _pointer;
  double _start = 0;
  double _from = 1;

  /// Where the finger took hold of the handle, so it does not jump.
  double _grip = 0;
  bool _moved = false;
  double? _wheel;
  Duration _wheeled = Duration.zero;

  MixerFader get _fader => widget.scene.of(widget.track.lead);

  // From the loud end. The target reaches 4 past the block on every side.
  double _y(PointerEvent event) =>
      widget.scene.depthOf(event.localPosition - const Offset(4, 4));

  double _levelAt(double y) => widget.scene.levelAt(y - _grip);

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons & kSecondaryButton != 0) return;
    _pointer = event.pointer;
    final y = _y(event);
    _start = y;
    _from = widget.levels.of(widget.track);
    final handle = widget.scene.handleOf(widget.track);
    _grip = (y - handle).abs() < 22 ? y - handle : 0;
    // The mark mutes; anywhere else the slider comes to the finger.
    _moved = (y - _fader.markY).abs() >= 24;
    if (_moved) {
      widget.scene.hold(widget.track, true);
      widget.levels.set(widget.track, _levelAt(y));
    }
    widget.onChanged();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final y = _y(event);
    if (!_moved && (y - _start).abs() > mixerSlop) {
      _moved = true;
      _grip = 0;
      widget.scene.hold(widget.track, true);
    }
    if (_moved) widget.levels.set(widget.track, _levelAt(y));
  }

  void _end(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    widget.scene.hold(widget.track, false);
    if (!_moved && event is PointerUpEvent) {
      widget.levels.toggle(widget.track);
    } else {
      widget.levels.keep(widget.track, _from);
    }
    widget.onChanged();
  }

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final delta = (event as PointerScrollEvent).scrollDelta.dy;
      // The ends catch the slider, not the wheel's own count.
      if (event.timeStamp - _wheeled > const Duration(milliseconds: 600)) {
        _wheel = null;
      }
      _wheeled = event.timeStamp;
      final level = ((_wheel ?? widget.levels.of(widget.track)) - delta / 900)
          .clamp(0.0, 1.0);
      _wheel = level;
      widget.onSet(level);
    });
  }

  @override
  void dispose() {
    widget.scene.hold(widget.track, false);
    super.dispose();
  }

  String _percent(double level) => '${(level.clamp(0, 1) * 100).round()}%';

  @override
  Widget build(BuildContext context) => MixerLevelBuilder<double>(
    select: (levels) => levels.of(widget.track.lead),
    builder: (context, level, child) {
      return Semantics(
        container: true,
        slider: true,
        label: widget.label,
        value: _percent(level),
        increasedValue: _percent(level + 0.1),
        decreasedValue: _percent(level - 0.1),
        onIncrease: () => widget.onSet(level + 0.1),
        onDecrease: () => widget.onSet(level - 0.1),
        onTap: () => widget.levels.toggle(widget.track),
        child: child,
      );
    },
    child: Focus(
      focusNode: widget.focus,
      onKeyEvent: (_, event) => widget.onKey(event),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // The slider keeps the finger from the page's own swipes.
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: {
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new,
                  (_) {},
                ),
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _end,
            onPointerCancel: _end,
            onPointerSignal: _scroll,
          ),
        ),
      ),
    ),
  );
}
