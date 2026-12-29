import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

/// The song as one block that rises and comes apart into its parts, each a
/// slider with the sound of that part in it. Fills the box it is given.
class SongMixerFaders extends ConsumerStatefulWidget {
  const SongMixerFaders({
    super.key,
    required this.style,
    this.showNames = true,
  });

  final MixerStyle style;
  final bool showNames;

  /// The height the names take under the sliders.
  static double namesHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(20) + 8;

  @override
  ConsumerState<SongMixerFaders> createState() => _SongMixerFadersState();
}

class _SongMixerFadersState extends ConsumerState<SongMixerFaders>
    with SingleTickerProviderStateMixin {
  final _scene = MixerScene();
  final _levels = MixerLevels();
  final _focus = {for (final part in SongPart.values) part: FocusNode()};
  late final SongPartsMeter _meter;
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _meter = ref.read(songPartsMeterProvider)..hold();
    _lifecycle = AppLifecycleListener(
      onHide: _meter.pause,
      onShow: _meter.resume,
    );
    _meter.state.addListener(_wake);
    _ticker = createTicker(_tick)..start();
    playbackSongLevels.addListener(_wake);
    for (final node in _focus.values) {
      node.addListener(_wake);
    }
    for (final part in SongPart.values) {
      _scene.of(part).level.jump(_levels.of(part));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scene.still = MediaQuery.disableAnimationsOf(context);
    _wake();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    playbackSongLevels.removeListener(_wake);
    _meter.state.removeListener(_wake);
    _meter.release();
    _ticker.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    _scene.dispose();
    super.dispose();
  }

  void _wake() {
    if (_ticker.isActive || !mounted) return;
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
    );
    if (_scene.apart != wasApart) setState(() {});
    if (_scene.settled) _ticker.stop();
  }

  void _set(SongPart part, double level) {
    final before = _levels.of(part);
    _levels
      ..set(part, level)
      ..keep(part, before);
  }

  KeyEventResult _key(SongPart part, KeyEvent event) {
    if (event is KeyUpEvent || !_scene.apart) return KeyEventResult.ignored;
    final level = _levels.of(part);
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _set(part, level + 0.05);
      case LogicalKeyboardKey.arrowDown:
        _set(part, level - 0.05);
      case LogicalKeyboardKey.home:
        _set(part, 0);
      case LogicalKeyboardKey.end:
        _set(part, 1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.select:
        if (event is KeyDownEvent) _levels.toggle(part);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackPlayingProvider, (_, _) => _wake());
    final l10n = context.l10n;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context).textTheme;
    final names = widget.showNames ? SongMixerFaders.namesHeight(context) : 0.0;
    final glyphs = {
      SongPart.vocals: mixerGlyph(context, Icons.mic),
      SongPart.music: mixerGlyph(context, Icons.music_note),
    };
    final labels = {
      SongPart.vocals: l10n.songPartVocals,
      SongPart.music: l10n.songPartMusic,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final block = Size(size.width, math.max(40, size.height - names));
        _scene.block = block;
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
                      painter: _FaderPainter(
                        scene: _scene,
                        meter: _meter,
                        focus: _focus,
                        style: widget.style,
                        glyphs: glyphs,
                        labels: widget.showNames ? labels : const {},
                        message: cannot
                            ? l10n.songMixerUnavailable
                            : l10n.songMixerPreparing,
                        cannot: cannot,
                        rtl: rtl,
                        scaler: MediaQuery.textScalerOf(context),
                        nameStyle: (theme.labelLarge ?? const TextStyle())
                            .copyWith(fontWeight: FontWeight.w600),
                        messageStyle: (theme.titleMedium ?? const TextStyle())
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
                if (_scene.apart)
                  for (final part in SongPart.values)
                    Positioned.fromRect(
                      rect: MixerScene.place(part, block, rtl).inflate(4),
                      child: _FaderTarget(
                        key: ValueKey('song-mixer-${part.name}'),
                        label: labels[part]!,
                        part: part,
                        scene: _scene,
                        levels: _levels,
                        focus: _focus[part]!,
                        onKey: (event) => _key(part, event),
                        onSet: (level) => _set(part, level),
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
    required this.part,
    required this.scene,
    required this.levels,
    required this.focus,
    required this.onKey,
    required this.onSet,
    required this.onChanged,
  });

  final String label;
  final SongPart part;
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

  MixerFader get _fader => widget.scene.of(widget.part);

  // The target reaches 4 past the block on every side.
  double _y(PointerEvent event) => event.localPosition.dy - 4;

  double _levelAt(double y) => widget.scene.levelAt(y - _grip);

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons & kSecondaryButton != 0) return;
    _pointer = event.pointer;
    final y = _y(event);
    _start = y;
    _from = widget.levels.of(widget.part);
    final handle = widget.scene.handleOf(widget.part);
    _grip = (y - handle).abs() < 22 ? y - handle : 0;
    // The mark mutes; anywhere else the slider comes to the finger.
    _moved = (y - _fader.markY).abs() >= 24;
    if (_moved) {
      _fader.held.target = 1;
      widget.levels.set(widget.part, _levelAt(y));
    }
    widget.onChanged();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final y = _y(event);
    if (!_moved && (y - _start).abs() > mixerSlop) {
      _moved = true;
      _grip = 0;
      _fader.held.target = 1;
    }
    if (_moved) widget.levels.set(widget.part, _levelAt(y));
  }

  void _end(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _fader.held.target = 0;
    if (!_moved && event is PointerUpEvent) {
      widget.levels.toggle(widget.part);
    } else {
      widget.levels.keep(widget.part, _from);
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
      final level = ((_wheel ?? widget.levels.of(widget.part)) - delta / 900)
          .clamp(0.0, 1.0);
      _wheel = level;
      widget.onSet(level);
    });
  }

  @override
  void dispose() {
    _fader.held.target = 0;
    super.dispose();
  }

  String _percent(double level) => '${(level.clamp(0, 1) * 100).round()}%';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: playbackSongLevels,
    builder: (context, levels, child) {
      final level = levels.of(widget.part);
      return Semantics(
        container: true,
        slider: true,
        label: widget.label,
        value: _percent(level),
        increasedValue: _percent(level + 0.1),
        decreasedValue: _percent(level - 0.1),
        onIncrease: () => widget.onSet(level + 0.1),
        onDecrease: () => widget.onSet(level - 0.1),
        onTap: () => widget.levels.toggle(widget.part),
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

/// One part as it is drawn now.
class MixerFader {
  final level = MixerSpring(1, 420, 1);
  final held = MixerSpring(0, 420, 0.8);

  /// 1 while the handle stands too low for the mark, which then waits over it.
  final low = MixerSpring(0, 300, 0.85);
  final off = MixerSpring(0, 260, 1);

  /// Where the mark was drawn.
  double markY = double.infinity;

  Iterable<MixerSpring> get springs => [level, held, low, off];
}

/// What the block looks like at this moment. It rises whole and comes apart
/// once the player has the song's parts.
class MixerScene extends ChangeNotifier {
  static const _gap = 10.0;
  static const _risen = 0.42;

  /// It does not wait longer than this for a song that can be taken apart.
  static const _patience = 1.6;

  final _faders = {for (final part in SongPart.values) part: MixerFader()};
  final rise = MixerSpring(0, 170, 0.8);
  final cut = MixerSpring(0, 230, 0.66);
  final alive = MixerSpring(0, 40, 1);
  final waiting = MixerSpring(0, 90, 1);

  /// Without motion: everything stands where it ends.
  bool still = false;
  Size block = Size.zero;
  double _age = 0;

  /// Runs with the music; the lines travel by it.
  double phase = 0;

  /// The sliders can be used.
  bool apart = false;
  bool settled = false;

  MixerFader of(SongPart part) => _faders[part]!;

  /// The slider of [part] once the block has come apart: the voice takes a
  /// quarter, the music the rest.
  static Rect place(SongPart part, Size block, bool rtl) {
    final quarter = (block.width - 3 * _gap) / 4;
    final rect = part == SongPart.vocals
        ? Rect.fromLTWH(0, 0, quarter, block.height)
        : Rect.fromLTRB(quarter + _gap, 0, block.width, block.height);
    return rtl
        ? Rect.fromLTRB(
            block.width - rect.right,
            0,
            block.width - rect.left,
            block.height,
          )
        : rect;
  }

  double handleOf(SongPart part) => handleAt(of(part).level.value);

  double handleAt(double level) =>
      block.height - 2 - (block.height - 4) * level.clamp(0.0, 1.0);

  double levelAt(double y) =>
      ((block.height - 2 - y) / (block.height - 4)).clamp(0.0, 1.0);

  void step(
    double seconds, {
    required bool playing,
    required SongPartsState state,
  }) {
    final paced = mixerPace(seconds);
    _age += paced;
    final cannot =
        state == SongPartsState.unavailable || state == SongPartsState.slow;
    rise.target = 1;
    if (cannot) {
      apart = false;
    } else if (!apart &&
        (still || _age > _risen) &&
        (state == SongPartsState.ready || _age > _patience)) {
      apart = true;
    }
    cut.target = apart ? 1 : 0;
    waiting.target = cannot || !apart && _age > _risen + 0.25 ? 1 : 0;
    alive.target = playing && !still ? 1 : 0;
    if (playing) phase += seconds;
    for (final part in SongPart.values) {
      final fader = of(part);
      final level = playbackSongLevels.value.of(part);
      fader.level.target = level;
      fader.low.target = fader.level.value * block.height < 58 ? 1 : 0;
      fader.off.target = level < 0.02 ? 1 : 0;
    }
    var moving = false;
    for (final spring in [
      rise,
      cut,
      waiting,
      for (final fader in _faders.values) ...fader.springs,
    ]) {
      still ? spring.jump(spring.target) : spring.step(paced);
      moving |= !spring.resting;
    }
    alive.step(seconds);
    moving |= !alive.resting;
    settled = !moving && !(playing && !still) && (apart || cannot);
    notifyListeners();
  }
}

class _FaderPainter extends CustomPainter {
  _FaderPainter({
    required this.scene,
    required this.meter,
    required this.focus,
    required this.style,
    required this.glyphs,
    required this.labels,
    required this.message,
    required this.cannot,
    required this.rtl,
    required this.scaler,
    required this.nameStyle,
    required this.messageStyle,
  }) : super(repaint: scene);

  final MixerScene scene;
  final SongPartsMeter meter;
  final Map<SongPart, FocusNode> focus;
  final MixerStyle style;
  final Map<SongPart, ({IconData icon, bool filled})> glyphs;
  final Map<SongPart, String> labels;
  final String message;
  final bool cannot;
  final bool rtl;
  final TextScaler scaler;
  final TextStyle nameStyle;
  final TextStyle messageStyle;

  static const _radius = 26.0;
  static const _markSize = 28.0;

  /// The mark's middle over the block's lower edge.
  static const _markBase = 32.0;

  /// With [fit] a text too wide for its place gets smaller, not longer.
  void _text(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style,
    Color color, {
    double maxWidth = double.infinity,
    bool scaled = true,
    bool fit = false,
  }) {
    if (color.a < 0.01 || maxWidth <= 0) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(color: color),
      ),
      textAlign: TextAlign.center,
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      textScaler: scaled ? scaler : TextScaler.noScaling,
      maxLines: fit ? 1 : 2,
      ellipsis: '\u2026',
    )..layout(maxWidth: fit ? double.infinity : maxWidth);
    final middle = Offset(painter.width / 2, painter.height / 2);
    if (painter.width <= maxWidth) {
      painter.paint(canvas, center - middle);
    } else {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..scale(maxWidth / painter.width);
      painter.paint(canvas, -middle);
      canvas.restore();
    }
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final block = scene.block;
    if (block.isEmpty) return;
    final cut = scene.cut.value;
    final shown = cut.clamp(0.0, 1.0);
    final quarter = block.width / 4;
    for (final part in SongPart.values) {
      final voice = part == SongPart.vocals;
      final end = MixerScene.place(part, block, false);
      final left = voice ? 0.0 : quarter + (end.left - quarter) * cut;
      final width = voice
          ? quarter + (end.width - quarter) * cut
          : block.width - left;
      final rect = Rect.fromLTWH(
        rtl ? block.width - left - math.max(8, width) : left,
        0,
        math.max(8, width),
        block.height,
      );
      _paintPart(canvas, part, rect, shown);
    }
    final wait = scene.waiting.value.clamp(0.0, 1.0) * (1 - shown);
    if (wait > 0.01) {
      _text(
        canvas,
        message,
        Offset(block.width / 2, block.height / 2),
        messageStyle,
        MixerStyle.pick(style.onFills, SongPart.vocals).withValues(alpha: wait),
        maxWidth: block.width - 48,
      );
    }
    // Over the neighbours, which it may reach into.
    if (!style.tiles) {
      for (final part in SongPart.values) {
        _paintBubble(canvas, part);
      }
    }
  }

  void _paintPart(Canvas canvas, SongPart part, Rect rect, double cut) {
    final fader = scene.of(part);
    // The side where the block comes apart.
    final innerLeft = (part == SongPart.music) != rtl;
    final outer = Radius.circular(math.min(_radius, rect.width / 2));
    final inner = Radius.circular(math.min(_radius * cut, rect.width / 2));
    final l = innerLeft ? inner : outer;
    final r = innerLeft ? outer : inner;
    final fill = MixerStyle.pick(style.fills, part);
    final track = MixerStyle.pick(style.tracks, part);
    final level =
        (1 + (fader.level.value.clamp(0.0, 1.0) - 1) * cut) *
        scene.rise.value.clamp(0.0, 1.0);
    final handle = scene.handleAt(level);
    final paint = Paint();
    // No hairline of the page between the halves of the whole block.
    final whole = cut < 1 && innerLeft
        ? Rect.fromLTRB(rect.left - 0.7 * (1 - cut), 0, rect.right, rect.bottom)
        : rect;
    if (style.tiles) {
      final tile = RRect.fromRectAndCorners(
        whole,
        topLeft: l,
        bottomLeft: l,
        topRight: r,
        bottomRight: r,
      );
      canvas
        ..drawRRect(tile, paint..color = track)
        ..save()
        ..clipRRect(tile)
        ..drawRect(
          Rect.fromLTRB(whole.left, handle, whole.right, whole.bottom),
          paint..color = fill,
        )
        ..restore();
    } else {
      final gap = 6 * mixerRamp(cut, 0.2, 0.9);
      final near = mixerRamp(cut, 0.1, 0.6);
      Radius edge(Radius corner) =>
          Radius.lerp(corner, const Radius.circular(3), near)!;
      void box(double from, double to, Color color, {required bool above}) {
        if (to - from < 1) return;
        final top = above ? (l, r) : (edge(l), edge(r));
        final bottom = above ? (edge(l), edge(r)) : (l, r);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(whole.left, from, whole.right, to),
            topLeft: top.$1,
            topRight: top.$2,
            bottomLeft: bottom.$1,
            bottomRight: bottom.$2,
          ),
          paint..color = color,
        );
      }

      box(0, handle - gap, track, above: true);
      box(math.min(rect.bottom, handle + gap), rect.bottom, fill, above: false);
      final bar = mixerRamp(cut, 0.25, 0.9);
      if (bar > 0.01) {
        final thick = 4 - 0.8 * fader.held.value;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              rect.left - 4 * cut,
              handle - thick / 2,
              rect.right + 4 * cut,
              handle + thick / 2,
            ),
            const Radius.circular(2),
          ),
          paint
            ..color = MixerStyle.pick(
              style.handles,
              part,
            ).withValues(alpha: bar),
        );
      }
    }
    _paintLines(canvas, part, rect, handle, cut);
    _paintMark(canvas, part, rect, handle, cut);
    _paintName(canvas, part, rect, cut);
    if (focus[part]!.hasFocus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.inflate(5),
          const Radius.circular(_radius + 5),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = style.scheme.onSurface,
      );
    }
  }

  void _paintLines(
    Canvas canvas,
    SongPart part,
    Rect rect,
    double handle,
    double cut,
  ) {
    final from = rect.bottom - _markBase - 22;
    final to = handle + (style.tiles ? 14 : 20);
    final length = from - to;
    if (length < 16) return;
    final fader = scene.of(part);
    final color = MixerStyle.pick(style.onFills, part);
    final alive = scene.alive.value.clamp(0.0, 1.0);
    final strength =
        (0.3 + 0.7 * fader.level.value.clamp(0.0, 1.0)) *
        alive *
        (rect.height > 240 ? 1.25 : 1);
    final phase = scene.phase;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(double x, double opacity, double Function(double along) swing) {
      if (opacity < 0.01) return;
      final path = Path()..moveTo(x, from);
      for (var along = 0.0; along <= length; along += 2) {
        final ends =
            mixerSmooth(along / 15) * mixerSmooth((length - along) / 15);
        path.lineTo(x + strength * ends * swing(along), from - along);
      }
      canvas.drawPath(
        path,
        paint..color = color.withValues(alpha: color.a * opacity),
      );
    }

    if (part == SongPart.vocals) {
      // The whole song is one line in the middle, which goes with the voice.
      final middle = scene.block.width / 2;
      line(
        middle + (rect.center.dx - middle) * cut,
        1,
        (along) => vocalSwing(meter, along, phase),
      );
      return;
    }
    final opacity = mixerSmooth(cut * 2);
    final loud = meter.loudness(SongPart.music);
    double at(int slot) => rect.left + rect.width * (2 * slot + 1) / 6;
    line(
      at(rtl ? 2 : 0),
      opacity,
      (along) =>
          25 *
          math.pow(meter.beat(along / 230), 1.15) *
          math.sin((along - phase * 230) / 11.5 * 2 * math.pi),
    );
    // A plucked string, with the space it swings in.
    final string = 15 * math.pow(loud, 0.8) * strength;
    final room = Path()..moveTo(at(1), from);
    for (var along = 0.0; along <= length; along += 4) {
      room.lineTo(
        at(1) + string * math.sin(math.pi * along / length),
        from - along,
      );
    }
    for (var along = length; along >= 0; along -= 4) {
      room.lineTo(
        at(1) - string * math.sin(math.pi * along / length),
        from - along,
      );
    }
    canvas.drawPath(
      room,
      Paint()..color = color.withValues(alpha: color.a * 0.17 * opacity),
    );
    line(
      at(1),
      opacity,
      (along) =>
          15 *
          math.pow(loud, 0.8) *
          math.sin(math.pi * along / length) *
          math.cos(phase * 27),
    );
    line(
      at(rtl ? 0 : 2),
      opacity,
      (along) =>
          9 *
          math.pow(meter.loudness(SongPart.music, along / 150), 0.8) *
          (math.sin(along / 23 * 2 * math.pi - phase * 2.2) +
              0.7 * math.sin(along / 38 * 2 * math.pi + phase * 1.4)),
    );
  }

  /// The mark stands at the foot of its slider. A handle on its way down
  /// wipes it away, and it comes back over the handle.
  void _paintMark(
    Canvas canvas,
    SongPart part,
    Rect rect,
    double handle,
    double cut,
  ) {
    if (cut < 0.02) return;
    final fader = scene.of(part);
    final glyph = glyphs[part]!;
    final gap = style.tiles ? 0.0 : 6.0;
    final foot = rect.bottom - _markBase;
    final low = fader.low.value.clamp(0.0, 1.0);
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(rect.left, handle + gap, rect.right, rect.bottom),
      );
    final onFill = MixerStyle.pick(style.onFills, part);
    paintMixerGlyph(
      canvas,
      glyph,
      Offset(rect.center.dx, foot),
      _markSize,
      onFill.withValues(alpha: onFill.a * cut * (1 - low)),
    );
    canvas.restore();
    final over = handle - gap - _markSize / 2 - 11;
    if (low > 0.01) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(rect.left, 0, rect.right, handle - gap));
      final track = MixerStyle.pick(style.tracks, part);
      paintMixerGlyph(
        canvas,
        glyph,
        Offset(rect.center.dx, over + (1 - low) * 8),
        _markSize,
        MixerStyle.pick(style.onTracks, part).withValues(alpha: cut * low),
        crossed: fader.off.value,
        behind: Color.alphaBlend(track, style.scheme.surface),
      );
      canvas.restore();
    }
    fader.markY = low > 0.5 ? over : foot;
  }

  void _paintName(Canvas canvas, SongPart part, Rect rect, double cut) {
    final label = labels[part];
    if (label == null) return;
    final fader = scene.of(part);
    final held = style.tiles ? fader.held.value.clamp(0.0, 1.0) : 0.0;
    final center = Offset(
      rect.center.dx,
      rect.bottom + 8 + scaler.scale(20) / 2,
    );
    final color = style.scheme.onSurface;
    final off = 1 - 0.45 * fader.off.value.clamp(0.0, 1.0);
    _text(
      canvas,
      label,
      center,
      nameStyle,
      color.withValues(alpha: off * cut * (1 - held)),
      maxWidth: rect.width + 8,
      fit: true,
    );
    _text(
      canvas,
      _percent(fader),
      center,
      nameStyle,
      color.withValues(alpha: cut * held),
      maxWidth: rect.width + 8,
      fit: true,
    );
  }

  static String _percent(MixerFader fader) =>
      '${(fader.level.value.clamp(0.0, 1.0) * 100).round()}%';

  /// The level over the handle, while a finger holds it.
  void _paintBubble(Canvas canvas, SongPart part) {
    final fader = scene.of(part);
    final held = fader.held.value;
    if (held < 0.02) return;
    final rect = MixerScene.place(part, scene.block, rtl);
    final scale = 0.6 + 0.4 * held;
    canvas
      ..save()
      ..translate(rect.center.dx, scene.handleOf(part) - 15)
      ..scale(scale);
    final alpha = held.clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-31, -36, 31, 0),
        const Radius.circular(18),
      ),
      Paint()..color = style.scheme.inverseSurface.withValues(alpha: alpha),
    );
    _text(
      canvas,
      _percent(fader),
      const Offset(0, -18),
      nameStyle.copyWith(fontSize: 16, height: 1.2),
      style.scheme.onInverseSurface.withValues(alpha: alpha),
      scaled: false,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FaderPainter old) =>
      old.style != style ||
      old.message != message ||
      old.cannot != cannot ||
      old.rtl != rtl ||
      old.scaler != scaler ||
      old.nameStyle != nameStyle ||
      old.labels.length != labels.length;
}
