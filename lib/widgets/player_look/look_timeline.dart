import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/player_look/look_curve_painter.dart';
import 'package:mornye/widgets/player_look/look_near_hit.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/progress_wave.dart';

String _clock(Duration at) => formatClock(at.inSeconds);

/// A player's timeline in the size of its box: a line with the times under
/// it, a large bar, either one standing, or a line along [curve].
class LookTimeline extends ConsumerStatefulWidget {
  const LookTimeline({
    super.key,
    required this.line,
    required this.size,
    this.curve,
    this.quality,
    this.times = true,
    this.timeSide = 1,
    this.inset = 0,
    this.sample = false,
  });

  final LookLine line;
  final Size size;

  /// The way around the cover; null for a straight one. Such a timeline is
  /// [outset] larger than [size] on every side, for the fingers.
  final LookCurve? curve;
  static const outset = 28.0;

  /// Stands between the two times.
  final Widget? quality;

  /// False where the times stand elsewhere on the page.
  final bool times;

  /// Where the time opens beside a standing line: 1 right, -1 left.
  final double timeSide;

  /// How far the times under a line keep from its ends.
  final double inset;

  /// A still picture of its style, with a wave also while nothing plays.
  final bool sample;

  /// From here on a lying one is a large bar.
  static const large = 62.0;

  /// The room a straight one in [item] takes with its times.
  static LookItem withTimes(LookItem item, double letters) {
    final upright = item.h > item.w;
    if (!upright && item.h > large) return item;
    final below = upright
        ? 8 + 20 * letters
        : math.max(0.0, 44 - item.h / 2 + (letters - 1) * 16);
    return item.copyWith(cy: item.cy + below / 2, h: item.h + below);
  }

  @override
  ConsumerState<LookTimeline> createState() => _LookTimelineState();
}

class _LookTimelineState extends ConsumerState<LookTimeline>
    with TickerProviderStateMixin {
  late final _hold = AnimationController(vsync: this);
  late final _swell = AnimationController(vsync: this);

  /// How far the line has bent into its new way.
  late final _bend = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) setState(() {});
    });
  Curve _bendCurve = Curves.linear;
  LookCurve? _from;
  bool _shown = false;
  bool _waving = false;
  Object? _seek;

  bool get _standing => widget.size.height > widget.size.width;
  double get _thick => _standing ? widget.size.width : widget.size.height;
  bool get _large => _thick > LookTimeline.large;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(LookTimeline old) {
    super.didUpdateWidget(old);
    _follow();
    if (old.curve?.path != widget.curve?.path) _bendFrom(_drawn(old));
  }

  LookCurve _wayOf(LookTimeline widget) =>
      widget.curve ??
      LookCurve.straight(
        widget.size,
        rtl: Directionality.of(context) == TextDirection.rtl,
      );

  /// The way as it is on the screen, while it bends as well.
  LookCurve _drawn(LookTimeline widget) {
    final to = _wayOf(widget);
    final from = _from;
    return from == null || !_bend.isAnimating
        ? to
        : LookCurve.lerp(from, to, _bendCurve.transform(_bend.value));
  }

  void _bendFrom(LookCurve from) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 420), Curves.easeOutCubic),
    );
    if (motion.duration == Duration.zero ||
        MaterialMotionScope.reduced(context)) {
      return;
    }
    _from = from;
    _bendCurve = motion.curve;
    _bend
      ..duration = motion.duration
      ..forward(from: 0);
  }

  ValueListenable<double> _placeIn(LookPlayback playback) =>
      widget.sample ? const AlwaysStoppedAnimation(.38) : playback.place;

  void _follow() {
    if (widget.sample) {
      _swell.value = 1;
      return;
    }
    final playback = LookPlayback.of(context);
    final moves =
        playback.playing &&
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.player,
        ) &&
        !ref.read(calmAnimationsProvider(MotionArea.player));
    final waves =
        moves &&
        LookStill.moves(context) &&
        (widget.line == LookLine.wave || widget.line == LookLine.sound);
    if (waves != _waving) {
      _waving = waves;
      waves
          ? PlayingPhase.retain(turn: false)
          : PlayingPhase.release(turn: false);
    }
    if (!_shown) {
      // A new line, also a still picture of one, has its wave at once.
      _shown = true;
      _swell.value = moves ? 1 : 0;
    } else {
      _to(_swell, moves ? 1 : 0, 420);
    }
  }

  void _to(AnimationController controller, double value, int milliseconds) {
    if (MaterialMotionScope.reduced(context)) {
      controller.value = value;
      return;
    }
    controller.animateTo(
      value,
      duration: Duration(milliseconds: milliseconds),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    if (_waving) PlayingPhase.release(turn: false);
    _hold.dispose();
    _swell.dispose();
    _bend.dispose();
    super.dispose();
  }

  double get _edge => LookLinePainter.edgeOf(widget.line, large: _large);

  double _placeOf(Offset at, double length) {
    final along = _standing ? at.dy : at.dx;
    var place = (along - _edge) / (length - _edge * 2);
    if (!_standing && Directionality.of(context) == TextDirection.rtl) {
      place = 1 - place;
    }
    return place.clamp(0.0, 1.0);
  }

  void _down(double place) {
    final playback = LookPlayback.of(context);
    if (playback.duration <= Duration.zero) return;
    _seek = playback.beginSeek();
    playback.seekTo(_seek, place);
    _to(_hold, 1, 220);
  }

  void _move(double place) => LookPlayback.of(context).seekTo(_seek, place);

  void _up({required bool keep}) {
    final playback = LookPlayback.of(context);
    unawaited(playback.endSeek(_seek, keep: keep));
    _seek = null;
    _to(_hold, 0, 320);
  }

  void _step(int seconds) {
    final playback = LookPlayback.of(context);
    final session = playback.beginSeek();
    final length = playback.duration.inMilliseconds;
    if (session == null || length <= 0) return;
    playback.seekTo(
      session,
      (playback.at.value.inMilliseconds + seconds * 1000) / length,
    );
    unawaited(playback.endSeek(session));
  }

  /// A finger finds a thin line with room around it.
  static double _touchOf(double thick) => math.max(52, thick + 16);

  Widget _bar(double length, double thick) {
    final scheme = Theme.of(context).colorScheme;
    final playback = LookPlayback.of(context);
    final touch = _touchOf(thick);
    return _control(
      placeOf: (at) => _placeOf(at, length),
      child: SizedBox(
        width: _standing ? touch : length,
        height: _standing ? length : touch,
        child: Center(
          child: _changing(
            large: _large,
            CustomPaint(
              size: _standing ? Size(thick, length) : Size(length, thick),
              painter: LookLinePainter(
                line: widget.line,
                place: _placeIn(playback),
                hold: _hold,
                swell: _swell,
                standing: _standing,
                large: _large,
                edge: _edge,
                room: thick,
                song: _song,
                strong: scheme.primary,
                quiet: scheme.secondaryContainer,
                rtl: Directionality.of(context) == TextDirection.rtl,
              ),
            ),
          ),
        ),
      ),
    );
  }

  int get _song => LookPlayback.of(context).item?.id.hashCode ?? 7;

  /// Fades from one style of the line to the next.
  Widget _changing(Widget painted, {bool large = false}) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.easeOut),
    );
    return AnimatedSwitcher(
      duration: motion.duration,
      child: RepaintBoundary(
        key: ValueKey((widget.line, large)),
        child: painted,
      ),
    );
  }

  /// Seeks with a finger, the arrow keys and a screen reader.
  Widget _control({
    required double Function(Offset at) placeOf,
    required Widget child,
  }) {
    final playback = LookPlayback.of(context);
    return ValueListenableBuilder(
      valueListenable: playback.at,
      builder: (context, at, child) => Semantics(
        slider: true,
        label: context.l10n.playbackSeekBar,
        value: '${_clock(at)} / ${_clock(playback.duration)}',
        increasedValue: _clock(at + const Duration(seconds: 5)),
        decreasedValue: _clock(
          at > const Duration(seconds: 5)
              ? at - const Duration(seconds: 5)
              : Duration.zero,
        ),
        onIncrease: () => _step(5),
        onDecrease: () => _step(-5),
        child: child,
      ),
      child: FocusableActionDetector(
        enabled: playback.item != null,
        actions: {
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (intent) {
              switch (intent.direction) {
                case TraversalDirection.right when !_standing:
                case TraversalDirection.down when _standing:
                  _step(5);
                case TraversalDirection.left when !_standing:
                case TraversalDirection.up when _standing:
                  _step(-5);
                case final other:
                  Focus.of(context).focusInDirection(other);
              }
              return null;
            },
          ),
        },
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowRight):
              DirectionalFocusIntent(TraversalDirection.right),
          SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(
            TraversalDirection.left,
          ),
          SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
            TraversalDirection.up,
          ),
          SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
            TraversalDirection.down,
          ),
        },
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: {
            _SeekDrag: GestureRecognizerFactoryWithHandlers<_SeekDrag>(
              _SeekDrag.new,
              (drag) => drag
                ..onStart = ((details) => _down(placeOf(details.localPosition)))
                ..onUpdate = ((details) =>
                    _move(placeOf(details.localPosition)))
                ..onEnd = ((_) => _up(keep: true))
                ..onCancel = (() => _up(keep: false)),
            ),
          },
          child: child,
        ),
      ),
    );
  }

  /// The line along its way, with its times past both of its ends. What lies
  /// inside of it keeps its own touches.
  Widget _curved() {
    final scheme = Theme.of(context).colorScheme;
    final playback = LookPlayback.of(context);
    final letters = LookTextScaler.of(context).letters;
    final size = widget.curve == null
        ? widget.size
        : Size(
            widget.size.width + LookTimeline.outset * 2,
            widget.size.height + LookTimeline.outset * 2,
          );
    final middle = size.center(Offset.zero);
    return AnimatedBuilder(
      animation: _bend,
      builder: (context, _) {
        final curve = _drawn(widget);
        Widget spot(Offset at, double width, Widget child) => Positioned(
          left: middle.dx + at.dx - width / 2,
          top: middle.dy + at.dy - 16 * letters,
          width: width,
          height: 32 * letters,
          // Text stays upright on a line that is turned.
          child: Transform.rotate(
            angle: -curve.turn,
            child: Opacity(
              opacity: _bend.value,
              child: Center(child: child),
            ),
          ),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: LookNearHit(
                near: (at) => curve.nearest(at - middle).$1 < 24,
                child: _control(
                  placeOf: (at) => curve.placeOf(
                    at - middle,
                    before: _seek == null ? null : playback.place.value,
                  ),
                  child: _changing(
                    CustomPaint(
                      size: size,
                      painter: LookCurvePainter(
                        line: widget.line,
                        curve: curve,
                        place: _placeIn(playback),
                        hold: _hold,
                        swell: _swell,
                        song: _song,
                        strong: scheme.primary,
                        quiet: scheme.secondaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.times && widget.curve != null) ...[
              spot(
                curve.timeAt(end: false),
                80 * letters,
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _hold,
                    builder: (context, _) => _at(_heldNumbers),
                  ),
                ),
              ),
              spot(
                curve.timeAt(end: true),
                80 * letters,
                IgnorePointer(
                  child: _whole(
                    _numbers(13, FontWeight.w500, scheme.onSurfaceVariant),
                  ),
                ),
              ),
              if (widget.quality case final quality?)
                if (curve.between case (final at, final width))
                  spot(at, width, quality),
            ],
          ],
        );
      },
    );
  }

  /// The time at the finger while it seeks.
  TextStyle get _heldNumbers {
    final scheme = Theme.of(context).colorScheme;
    final held = _hold.value;
    return _numbers(
      13 + 4 * held,
      held > .4 ? FontWeight.w700 : FontWeight.w500,
      held > .4 ? scheme.primary : scheme.onSurfaceVariant,
    );
  }

  /// A straight line that was bent before gets its times back softly.
  Widget _back(Widget times) => TweenAnimationBuilder<double>(
    tween: Tween(begin: _from == null ? 1 : 0, end: 1),
    duration: const Duration(milliseconds: 200),
    builder: (context, shown, child) => Opacity(opacity: shown, child: child),
    child: times,
  );

  TextStyle _numbers(double size, FontWeight weight, Color color) =>
      Theme.of(context).textTheme.labelLarge!.copyWith(
        fontSize: size,
        height: 1.2,
        letterSpacing: 0,
        fontWeight: weight,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  Widget _at(TextStyle style) => ValueListenableBuilder(
    valueListenable: LookPlayback.of(context).at,
    builder: (context, at, _) =>
        Text(_clock(at), style: style, maxLines: 1, softWrap: false),
  );

  Widget _whole(TextStyle style) => Text(
    _clock(LookPlayback.of(context).duration),
    style: style,
    maxLines: 1,
    softWrap: false,
  );

  Widget _lying() {
    final scheme = Theme.of(context).colorScheme;
    final width = widget.size.width;
    final height = widget.size.height;
    final letters = LookTextScaler.of(context).letters;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: (height - _touchOf(44)) / 2,
          child: _bar(width, 44),
        ),
        if (widget.times)
          Positioned(
            left: widget.inset,
            right: widget.inset,
            top: height / 2 + 20,
            height: 24 + (letters - 1) * 16,
            child: _back(
              AnimatedBuilder(
                animation: _hold,
                builder: (context, _) => Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _at(_heldNumbers),
                      ),
                    ),
                    Expanded(
                      flex: letters > 1.15 ? 3 : 4,
                      child: widget.quality ?? const SizedBox(),
                    ),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: _whole(
                          _numbers(
                            13,
                            FontWeight.w500,
                            scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The largest size, with its times inside the bar; the other styles have
  /// them below.
  Widget _slab() {
    final scheme = Theme.of(context).colorScheme;
    final playback = LookPlayback.of(context);
    final width = widget.size.width;
    final height = widget.size.height;
    // As large as it is drawn, since the room for the times follows from it.
    final fontSize = math.min(
      LookTextScaler.of(context).scale((height * .3).clamp(19.0, 36.0)),
      height * .42,
    );
    if (widget.line == LookLine.bar) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: -8,
            bottom: -8,
            child: Center(child: _bar(width, height)),
          ),
          if (widget.times)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder(
                  valueListenable: playback.place,
                  builder: (context, place, _) {
                    final at = _edge + (width - _edge * 2) * place;
                    final room = fontSize * 2.4;
                    final inside = at - 7 > room + 34;
                    return Stack(
                      children: [
                        PositionedDirectional(
                          start: inside
                              ? fontSize * .9
                              : at + 7 + fontSize * .7,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: _at(
                              _numbers(
                                fontSize,
                                FontWeight.w700,
                                inside
                                    ? scheme.onPrimary
                                    : scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                        if (width - at > room * 2 + 70)
                          PositionedDirectional(
                            end: fontSize * .9,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: _whole(
                                _numbers(
                                  fontSize,
                                  FontWeight.w600,
                                  scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 8,
          right: 8,
          top: height * .3 - _touchOf(height * .55) / 2,
          child: _bar(width - 16, height * .55),
        ),
        if (widget.times)
          Positioned(
            left: 8,
            right: 8,
            bottom: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _at(
                  _numbers(fontSize * .86, FontWeight.w700, scheme.onSurface),
                ),
                _whole(
                  _numbers(
                    fontSize * .86,
                    FontWeight.w600,
                    scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _upright() {
    final scheme = Theme.of(context).colorScheme;
    final playback = LookPlayback.of(context);
    final width = widget.size.width;
    final height = widget.size.height;
    final thick = !_large
        ? 44.0
        : widget.line == LookLine.bar
        ? width
        : width * .55;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          left: -26,
          right: -26,
          child: Center(child: _bar(height, thick)),
        ),
        // The time stands beside the finger while it seeks.
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: Listenable.merge([_hold, playback.place]),
              builder: (context, _) {
                if (_hold.value < .02) return const SizedBox();
                final at = _edge + (height - _edge * 2) * playback.place.value;
                final gap = _large ? width / 2 + 14 : 24.0;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: widget.timeSide > 0 ? width / 2 + gap : null,
                      right: widget.timeSide > 0 ? null : width / 2 + gap,
                      top: at - 20,
                      height: 40,
                      child: Opacity(
                        opacity: _hold.value.clamp(0, 1),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: scheme.primary,
                            shape: const StadiumBorder(),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            child: Center(
                              child: _at(
                                _numbers(20, FontWeight.w700, scheme.onPrimary),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        if (widget.times)
          Positioned(
            left: -30,
            right: -30,
            top: height + (_large ? 8 : 6),
            child: Center(
              child: _back(
                _at(
                  _numbers(
                    _large ? 17 : 13,
                    _large ? FontWeight.w600 : FontWeight.w500,
                    _large ? scheme.onSurface : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: widget.curve == null
        ? widget.size
        : widget.size + const Offset(1, 1) * (LookTimeline.outset * 2),
    child: LookTextScale(
      child: widget.curve != null || _bend.isAnimating
          ? _curved()
          : _standing
          ? _upright()
          : _large
          ? MediaQuery.withNoTextScaling(child: _back(_slab()))
          : _lying(),
    ),
  );
}

/// Takes the finger at once, so a tap seeks and no page moves with a drag.
class _SeekDrag extends PanGestureRecognizer {
  _SeekDrag() {
    dragStartBehavior = DragStartBehavior.down;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// A timeline that lies or stands straight.
class LookLinePainter extends CustomPainter {
  LookLinePainter({
    required this.line,
    required this.place,
    required this.hold,
    required this.swell,
    required this.standing,
    required this.large,
    required this.edge,
    required this.room,
    required this.song,
    required this.strong,
    required this.quiet,
    required this.rtl,
    this.phase,
  }) : super(
         repaint: Listenable.merge([
           place,
           hold,
           swell,
           if (line == LookLine.wave || line == LookLine.sound)
             PlayingPhase.wave,
         ]),
       );

  final LookLine line;
  final ValueListenable<double> place;
  final Animation<double> hold;
  final Animation<double> swell;
  final bool standing;
  final bool large;
  final double edge;

  /// How thick it may get.
  final double room;

  /// See [lookLoudness].
  final int song;
  final Color strong;
  final Color quiet;
  final bool rtl;

  /// How far its wave has moved, for one that is not on [PlayingPhase].
  final double? phase;

  /// What it leaves free at both ends.
  static double edgeOf(LookLine line, {required bool large}) =>
      line == LookLine.bar && large ? 26 : 3;

  double get _phase => (phase ?? PlayingPhase.wave.value) * math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final length = standing ? size.height : size.width;
    if (standing) {
      canvas
        ..translate(size.width / 2, 0)
        ..rotate(math.pi / 2);
    } else {
      canvas.translate(0, size.height / 2);
      if (rtl) {
        canvas
          ..translate(size.width, 0)
          ..scale(-1, 1);
      }
    }
    final at = edge + (length - edge * 2) * place.value.clamp(0.0, 1.0);
    switch (line) {
      case LookLine.wave:
        _line(canvas, length, at, (large ? 13 : 3.4) * swell.value);
      case LookLine.straight:
        _line(canvas, length, at, 0);
      case LookLine.bar:
        _bar(canvas, length, at);
      case LookLine.sound:
        _sound(canvas, length, at);
    }
  }

  double _mix(double from, double to) => from + (to - from) * hold.value;

  void _line(Canvas canvas, double length, double at, double wave) {
    final width = _mix(large ? 12 : 4.5, large ? 18 : 9);
    final gap = 7 + width / 2;
    final height = large ? _mix(room * .72, room) : _mix(22, 36);
    final swing = wave * (1 - hold.value);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width;
    if (at + gap < length - 2) {
      canvas.drawLine(
        Offset(at + gap, 0),
        Offset(length - width / 2, 0),
        paint..color = quiet,
      );
    }
    paint.color = strong;
    final end = at - gap;
    if (end > width / 2) {
      if (swing < .05) {
        canvas.drawLine(Offset(width / 2, 0), Offset(end, 0), paint);
      } else {
        final wavelength = large ? 74.0 : 38.0;
        final path = Path();
        for (var x = width / 2; x <= end; x += large ? 3 : 1.5) {
          final near = math.min(1.0, math.min((x - 2) / 14, (end - x) / 14));
          final y =
              math.sin(x / wavelength * math.pi * 2 - _phase) *
              swing *
              math.max(0, near);
          x == width / 2 ? path.moveTo(x, y) : path.lineTo(x, y);
        }
        canvas.drawPath(path, paint);
      }
    }
    canvas.drawLine(
      Offset(at, 2 - height / 2),
      Offset(at, height / 2 - 2),
      paint..strokeWidth = large ? 7 : 4,
    );
  }

  void _bar(Canvas canvas, double length, double at) {
    final height = large ? room : _mix(20, 28);
    final outer = Radius.circular(height * (large ? .32 : .5));
    final inner = Radius.circular(large ? 6 : 4);
    final gap = large ? 7.0 : 5.0;
    final handle = _mix(5, 3);
    final tall = height + _mix(large ? 10 : 12, large ? 22 : 18);
    final paint = Paint();
    if (at - gap > 1) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          0,
          -height / 2,
          at - gap,
          height / 2,
          topLeft: outer,
          bottomLeft: outer,
          topRight: inner,
          bottomRight: inner,
        ),
        paint..color = strong,
      );
    }
    if (length - at - gap > 1) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          at + gap,
          -height / 2,
          length,
          height / 2,
          topLeft: inner,
          bottomLeft: inner,
          topRight: outer,
          bottomRight: outer,
        ),
        paint..color = quiet,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(at, 0), width: handle, height: tall),
        const Radius.circular(3),
      ),
      paint..color = strong,
    );
  }

  void _sound(Canvas canvas, double length, double at) {
    final step = large ? 11.0 : 6.0;
    final width = large ? 7.0 : 3.4;
    final height = large ? room : 34.0;
    final count = ((length + step - width) / step).floor();
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final x = i * step;
      final away = (x + width / 2 - at).abs();
      final near = math.exp(-(away * away) / (large ? 1500 : 500));
      final tall =
          (lookLoudness(song, i) * (1 + near * .35 * hold.value) +
                  near * .1 * swell.value * math.sin(_phase + i))
              .clamp(.1, 1.08) *
          height;
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, -tall / 2, width, tall),
        Radius.circular(width / 2),
      );
      final heard = ((at - x) / width).clamp(0.0, 1.0);
      if (heard < 1) canvas.drawRRect(bar, paint..color = quiet);
      if (heard >= 1) {
        canvas.drawRRect(bar, paint..color = strong);
      } else if (heard > 0) {
        canvas
          ..save()
          ..clipRect(Rect.fromLTWH(x, -tall, width * heard, tall * 2))
          ..drawRRect(bar, paint..color = strong)
          ..restore();
      }
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(at, 0),
          width: large ? 5 : 3,
          height: height + 6,
        ),
        const Radius.circular(2),
      ),
      paint..color = strong,
    );
  }

  @override
  bool shouldRepaint(LookLinePainter old) =>
      old.line != line ||
      old.place != place ||
      old.standing != standing ||
      old.large != large ||
      old.edge != edge ||
      old.room != room ||
      old.song != song ||
      old.strong != strong ||
      old.quiet != quiet ||
      old.rtl != rtl;
}
