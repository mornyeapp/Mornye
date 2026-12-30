import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/lock_player/lock_player_cover.dart';
import 'package:mornye/widgets/lock_player/lock_player_layout.dart';
import 'package:mornye/widgets/lock_player/lock_player_scene.dart';

/// What the page asks of the player. [value] is milliseconds for a seek, how
/// many songs a skip goes on or back, 1 or 0 for shuffle and the place of the
/// mode for repeat.
enum LockPlayerCommand {
  toggle,
  next,
  previous,
  skip,
  seek,
  favorite,
  shuffle,
  repeat,
}

/// A known skip includes the destination displayed to the user. Until the
/// player answers, a second press cannot rely on its current queue index.
typedef LockPlayerAction =
    void Function(
      LockPlayerCommand command, [
      int value,
      LockPlayerState? target,
    ]);

/// The words a screen reader says for the page.
@immutable
class LockPlayerLabels {
  const LockPlayerLabels({
    this.previous = 'Previous',
    this.play = 'Play',
    this.pause = 'Pause',
    this.next = 'Next',
    this.lyrics = 'Lyrics',
    this.favorite = 'Favorite',
    this.unfavorite = 'Remove from favorites',
    this.unlock = 'Unlock',
    this.position = 'Position',
    this.swipeUp = '',
  });

  final String previous;
  final String play;
  final String pause;
  final String next;
  final String lyrics;
  final String favorite;
  final String unfavorite;
  final String unlock;
  final String position;

  /// What the page in the Mornye style writes at its end.
  final String swipeUp;
}

/// The lock screen player: the time, the song and its controls on a page in
/// the colours of the cover. It fits any size, from a picture in Settings to
/// the screen of a computer left alone.
class LockPlayerView extends StatefulWidget {
  const LockPlayerView({
    super.key,
    required this.state,
    required this.style,
    this.mornye = false,
    this.lyrics = LockPlayerLyrics.none,
    this.light = false,
    this.awake = true,
    this.leftAlone = false,
    this.still = false,
    this.calm = false,
    this.swipeSkips = true,
    this.film,
    this.date,
    this.clock = DateTime.now,
    this.labels = const LockPlayerLabels(),
    this.onCommand,
    this.onUnlock,
    this.onAside,
    this.onCustomize,
  });

  final LockPlayerState state;
  final LockPlayerStyle style;

  /// The page in the Mornye style, of glass, instead of the Material one.
  final bool mornye;
  final LockPlayerLyrics lyrics;
  final bool light;

  /// Whether the display is on: the page comes up as it turns true.
  final bool awake;

  /// The page of a computer nobody uses, without buttons.
  final bool leftAlone;

  /// A picture of the page, for Settings.
  final bool still;

  /// Leaves out the motion that never ends.
  final bool calm;
  final bool swipeSkips;

  /// The cover's video, shown in the place of the cover while it is the
  /// whole picture.
  final Widget? film;

  /// The date as this language writes it.
  final String Function(DateTime day)? date;
  final DateTime Function() clock;
  final LockPlayerLabels labels;
  final LockPlayerAction? onCommand;

  /// The page was pushed up. It stays away until [LockPlayerViewState.settle].
  final VoidCallback? onUnlock;

  /// The page was pulled down, out of the way of what is under it.
  final VoidCallback? onAside;

  /// The page was held.
  final VoidCallback? onCustomize;

  @override
  State<LockPlayerView> createState() => LockPlayerViewState();
}

typedef _Touch = ({
  Offset start,
  double shift,
  Offset last,
  Offset speed,
  Duration at,
  LockTarget? target,
  Axis? axis,
});

class LockPlayerViewState extends State<LockPlayerView>
    with SingleTickerProviderStateMixin {
  late LockPlayerScene _scene;
  @visibleForTesting
  LockPlayerScene get debugScene => _scene;

  // The painters listen to the scene directly. A position report should
  // not replace them or reconnect their listeners.
  late List<Widget> _belowFilm;
  late List<Widget> _aboveFilm;

  late final Ticker _ticker;
  late final DecorativeFrameTicker _slow;
  Duration? _last;
  Timer? _minute;
  Timer? _progress;
  Timer? _leaving;
  Timer? _hold;

  /// The song the page went to by itself, until the player plays it.
  String? _ahead;
  Timer? _late;

  late LockPlayerState _state = widget.state;
  bool? _wantsLyrics;
  Size? _page;
  EdgeInsets _padding = EdgeInsets.zero;
  double _text = 1;

  /// The look on the page, which moves what a screen reader finds.
  final _look = ValueNotifier<LockPlayerStyle?>(null);
  LockPlayerStyle? get _shown => _look.value;

  final _covers =
      <String, ({LockCover cover, int side, bool light, bool mornye})>{};
  final _unreadable = <String>{};
  bool _readingCovers = false;

  int? _pointer;
  _Touch? _touch;

  /// Whether the video covers the picture, and whether the status bar's
  /// icons are dark.
  final _over = ValueNotifier<({bool film, bool darkIcons})>((
    film: false,
    darkIcons: false,
  ));

  int get _now => widget.clock().millisecondsSinceEpoch;
  bool _visible = true;
  bool get _active => _visible && widget.awake && !widget.still;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _slow = DecorativeFrameTicker(_slowTick);
    _scene = _newScene();
    if (widget.still) return;
    _scene.sleep();
    if (widget.awake) _scene.wake();
  }

  LockPlayerScene _newScene() {
    final scene = widget.mornye ? LockPlayerScene.mornye() : LockPlayerScene();
    _belowFilm = scene.under.map(_layer).toList();
    _aboveFilm = scene.over.map(_layer).toList();
    return scene
      ..holdsStill = widget.still
      ..calm = widget.calm
      ..hint = widget.onUnlock == null ? '' : widget.labels.swipeUp
      ..onChange = _drive
      ..setLight(widget.light)
      ..setState(_state, seconds: _seconds)
      ..setLyrics(widget.lyrics, on: false);
  }

  /// The page in the other style, as it stands.
  void _changeScene() {
    _endTouch();
    final old = _scene;
    _scene = _newScene();
    _readMedia();
    _setTime();
    if (!widget.still && !widget.awake) _scene.sleep();
    if (_shown != null) _setStyle(jump: true);
    // The layers on the page still listen to the old one until they are built.
    SchedulerBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    if (!_visible) _endTouch();
    _readMedia();
    _setTime();
    _drive();
  }

  void _readMedia() {
    final media = MediaQuery.of(context);
    _scene
      ..reduced = media.disableAnimations || media.reduceMotion
      ..pixelRatio = media.devicePixelRatio;
  }

  @override
  void didUpdateWidget(LockPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.mornye != widget.mornye) _changeScene();
    _scene
      ..holdsStill = widget.still
      ..calm = widget.calm
      ..hint = widget.onUnlock == null ? '' : widget.labels.swipeUp
      ..setLight(widget.light);
    if (old.calm != widget.calm || old.still != widget.still) {
      _scene.markAll();
    } else if ((old.onUnlock == null) != (widget.onUnlock == null) ||
        old.labels.swipeUp != widget.labels.swipeUp) {
      _scene.buttons.mark();
    }
    var covers = old.light != widget.light || old.still != widget.still;
    if (old.state != widget.state) {
      final ahead = _ahead;
      if (ahead == null || widget.state.song?.id == ahead) {
        _ahead = null;
        _state = widget.state;
        covers = _scene.setState(_state, seconds: _seconds) || covers;
      }
    }
    if (old.lyrics != widget.lyrics) {
      _scene.setLyrics(
        widget.lyrics,
        on: _shown == LockPlayerStyle.lyrics,
        seconds: _seconds,
      );
    }
    if (old.style != widget.style) _wantsLyrics = null;
    if (old.awake != widget.awake) {
      _endTouch();
      _leaving?.cancel();
      if (widget.awake) {
        _setTime();
        _scene.wake();
      } else {
        _minute?.cancel();
        _wantsLyrics = null;
        _scene.sleep();
      }
    }
    if (old.date != widget.date) _setTime();
    _setStyle();
    if (covers) unawaited(_readCovers());
    _drive();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _slow.dispose();
    _minute?.cancel();
    _progress?.cancel();
    _leaving?.cancel();
    _late?.cancel();
    _hold?.cancel();
    _scene.dispose();
    for (final known in _covers.values) {
      known.cover.dispose();
    }
    _over.dispose();
    _look.dispose();
    super.dispose();
  }

  /// Brings the page back after an unlock that was given up.
  void settle() {
    _leaving?.cancel();
    _scene.releasePull();
    _drive();
  }

  // ---- time and motion

  double get _seconds => _state.secondsAt(_now);

  void _setTime() {
    final now = widget.clock();
    final whole = MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? true;
    final hour = whole ? now.hour : (now.hour + 11) % 12 + 1;
    _scene.setTime(
      hour.toString().padLeft(whole ? 2 : 1, '0'),
      now.minute.toString().padLeft(2, '0'),
      widget.date?.call(now) ?? '',
    );
    _minute?.cancel();
    if (!_active) return;
    _minute = Timer(
      Duration(milliseconds: 60020 - now.second * 1000 - now.millisecond),
      () {
        _setTime();
        _drive();
      },
    );
  }

  bool get _flows => _state.playing && _active && !_scene.reduced;

  /// Runs at the display's pace while something moves, slower for the wave,
  /// and four times a second when only the song goes on.
  void _drive() {
    if (!mounted) return;
    final moves = _active && _scene.moves;
    if (moves && !_ticker.isActive) {
      _last = null;
      _slow.stop();
      _ticker.start();
    } else if (!moves && _ticker.isActive) {
      _ticker.stop();
    }
    final sings = _shown == LockPlayerStyle.lyrics;
    if (!moves && _flows && (!widget.calm || sings)) {
      if (!_slow.isActive) {
        _last = null;
        _slow.start();
      }
    } else {
      _slow.stop();
    }
    if (_state.playing && _active && !_ticker.isActive && !_slow.isActive) {
      _progress ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _scene.step(0, _seconds),
      );
    } else {
      _progress?.cancel();
      _progress = null;
    }
    _report();
  }

  void _tick(Duration elapsed) {
    _frame(elapsed);
    if (!_scene.moves) _drive();
  }

  void _slowTick(Duration elapsed) {
    _frame(elapsed);
    if (_scene.moves) _drive();
  }

  void _frame(Duration elapsed) {
    final last = _last;
    _last = elapsed;
    // The first frame, or one after a pause, moves on by a usual frame.
    final passed = last == null ? .008 : (elapsed - last).inMicroseconds / 1e6;
    _scene.step(passed.clamp(0, .05), _seconds);
    _report();
  }

  void _report() {
    final over = (
      film: widget.film != null && _scene.pictureRests,
      darkIcons: _scene.darkIcons,
    );
    if (_over.value != over) _over.value = over;
  }

  // ---- looks and covers

  void _setStyle({bool jump = false}) {
    final page = _page;
    if (page == null) return;
    // Lyrics on their way do not change the look back and forth.
    final waits =
        widget.lyrics.id != (_state.song?.id ?? '') &&
        _shown == LockPlayerStyle.lyrics;
    final sings =
        (_wantsLyrics ?? widget.style == LockPlayerStyle.lyrics) &&
        (_scene.hasLyrics || waits);
    final style = sings
        ? LockPlayerStyle.lyrics
        : widget.style == LockPlayerStyle.lyrics
        ? LockPlayerStyle.clock
        : widget.style;
    if (style == _shown && !jump) return;
    final first = _shown == null;
    _look.value = style;
    _scene
      ..setLayout(
        _scene.layoutOf(
          page: page,
          style: style,
          padding: _padding,
          text: _text,
          leftAlone: widget.leftAlone,
        ),
        jump: jump || first || widget.still,
      )
      ..lyricsOn = sings;
    if (first || jump) _scene.step(0, _seconds);
    unawaited(_readCovers());
  }

  void _setPage(Size page, EdgeInsets padding, double text) {
    if (page.isEmpty) return;
    if (page == _page && padding == _padding && text == _text) return;
    _page = page;
    _padding = padding;
    _text = text;
    _setStyle(jump: true);
    SchedulerBinding.instance.addPostFrameCallback((_) => _drive());
  }

  int get _coverSide {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final layout = _scene.layout!;
    final cover = _scene.coverLength(layout) * layout.scale * dpr;
    // What the time shows of it is always large.
    return cover.clamp(widget.still ? 256 : 512, 1400).ceil();
  }

  /// Reads the covers that are missing, one after the other.
  Future<void> _readCovers() async {
    if (_readingCovers || _page == null) return;
    _readingCovers = true;
    try {
      while (mounted) {
        final side = _coverSide;
        final wanted = _scene.coverFiles.toList();
        final file = wanted
            .where(
              (file) => switch (_covers[file]) {
                null => !_unreadable.contains(file),
                final known =>
                  known.mornye != widget.mornye ||
                      !known.mornye && known.light != widget.light ||
                      known.side < side * .8,
              },
            )
            .firstOrNull;
        _give(wanted);
        if (file == null) return;
        final light = widget.light;
        final mornye = widget.mornye;
        final cover = await LockCover.read(
          file,
          side: side,
          light: light,
          mornye: mornye,
        );
        if (cover == null) {
          _unreadable.add(file);
          continue;
        }
        if (!mounted) return cover.dispose();
        final old = _covers[file];
        _covers[file] = (
          cover: cover,
          side: side,
          light: light,
          mornye: mornye,
        );
        _give(_scene.coverFiles.toList());
        old?.cover.dispose();
      }
    } finally {
      _readingCovers = false;
    }
  }

  void _give(List<String> wanted) {
    _scene.setCovers({
      for (final file in wanted)
        if (_unreadable.contains(file)) file: null,
      for (final MapEntry(:key, :value) in _covers.entries)
        // A cover read for the other style is on its way in this one.
        if (value.mornye == widget.mornye) key: value.cover,
    });
    _covers.removeWhere((file, known) {
      if (wanted.contains(file)) return false;
      known.cover.dispose();
      return true;
    });
    _drive();
  }

  // ---- touch

  Offset _unit(Offset point) => point / (_scene.layout?.scale ?? 1);

  // The pointer listener stays still while the painted page moves.
  Offset _onPage(Offset point) {
    final shift = _scene.shift.value;
    if (shift == 0) return point;
    final size = _scene.layout!.size;
    final center = size.center(Offset.zero);
    final at = point - Offset(0, shift * size.height * 1.02);
    return center + (at - center) / _pageScale(shift);
  }

  double _pageScale(double shift) => 1 - .05 * math.min(1, shift.abs() * 4);

  void _down(PointerDownEvent event) {
    if (!_active || _pointer != null || _scene.layout == null) return;
    if (_scene.rise.target != 0 || _scene.fall.target != 0) return;
    _pointer = event.pointer;
    final point = _unit(event.localPosition);
    _scene.holdPage();
    final onPage = _onPage(point);
    final target = _scene.targetAt(onPage);
    _touch = (
      start: point,
      shift: _scene.shift.value,
      last: point,
      speed: Offset.zero,
      at: event.timeStamp,
      target: target,
      axis: null,
    );
    if (target == LockTarget.line) {
      _scene.scrubTo(_scene.partAt(onPage));
    } else if (target != null) {
      _scene.press(target);
    } else if (widget.onCustomize != null) {
      _hold = Timer(kLongPressTimeout, _held);
    }
    _drive();
  }

  void _held() {
    if (!mounted || _touch == null) return;
    _endTouch();
    _drive();
    unawaited(HapticFeedback.mediumImpact());
    widget.onCustomize?.call();
  }

  void _move(PointerMoveEvent event) {
    final touch = _touch;
    if (event.pointer != _pointer || touch == null) return;
    final point = _unit(event.localPosition);
    if (touch.target == LockTarget.line) {
      _scene.scrubTo(_scene.partAt(_onPage(point)));
      if (!_ticker.isActive) _scene.step(0, _seconds);
      return;
    }
    final way = point - touch.start;
    var target = touch.target;
    if (target != null) {
      if (way.distance < 14) return;
      _scene.press(null);
      target = null;
    }
    final axis =
        touch.axis ??
        (way.distance > 8
            ? (way.dx.abs() > way.dy.abs() ? Axis.horizontal : Axis.vertical)
            : null);
    if (axis != null) _hold?.cancel();
    final seconds = math.max(
      .004,
      (event.timeStamp - touch.at).inMicroseconds / 1e6,
    );
    _touch = (
      start: touch.start,
      shift: touch.shift,
      last: point,
      speed: Offset.lerp(touch.speed, (point - touch.last) / seconds, .4)!,
      at: event.timeStamp,
      target: target,
      axis: axis,
    );
    final size = _scene.layout!.size;
    if (axis == Axis.horizontal && widget.swipeSkips) {
      final page = size.width * (size.width > size.height ? .5 : .9);
      _scene.drag(-way.dx / page);
    } else if (axis == Axis.vertical) {
      final push = touch.shift + way.dy / size.height * .9;
      _scene.rise.jump(push < 0 && widget.onUnlock != null ? -push : 0);
      _scene.fall.jump(push > 0 && widget.onAside != null ? push : 0);
      _scene
        ..shift.value = _scene.fall.value - _scene.rise.value
        ..buttons.mark();
    }
  }

  void _up(PointerUpEvent event) {
    final touch = _touch;
    if (event.pointer != _pointer || touch == null) return;
    final scrub = _scene.scrub;
    // A finger that rested before it left has no speed.
    final rested =
        event.timeStamp - touch.at > const Duration(milliseconds: 90);
    final speed = rested ? Offset.zero : touch.speed;
    _endTouch(released: true);
    if (touch.target == LockTarget.line && scrub != null) {
      _seek(scrub);
    } else if (touch.axis == Axis.horizontal && widget.swipeSkips) {
      final way = _scene.release(-speed.dx / 400, at: _now);
      if (way != 0) _skipped(way);
    } else if (touch.axis == Axis.vertical) {
      final distance =
          (touch.last.dy - touch.start.dy) / _scene.layout!.size.height * .9;
      _leave(speed.dy / 900, distance);
    } else if (touch.target case final target?) {
      _activate(target);
    }
    _drive();
  }

  void _endTouch({bool released = false}) {
    final touch = _touch;
    _pointer = null;
    _touch = null;
    _hold?.cancel();
    if (touch == null) return;
    _scene
      ..press(null)
      ..scrubTo(null);
    if (!released || touch.axis != Axis.horizontal || !widget.swipeSkips) {
      _scene.cancelDrag();
    }
    if (!released || touch.axis != Axis.vertical) _scene.releasePull();
  }

  /// Goes up to unlock or down out of the way, or comes back.
  void _leave(double speed, double distance) {
    final up = _scene.rise.value > 0;
    final spring = up ? _scene.rise : _scene.fall;
    final along = up ? -speed : speed;
    final fresh = math.min(spring.value, up ? -distance : distance);
    final goes = fresh > .2 || fresh > .02 && along > .6;
    spring
      ..target = goes ? 1 : 0
      ..speed = goes ? math.max(0, along) : 0;
    if (_scene.reduced) _scene.finishPull();
    if (!goes) return;
    unawaited(HapticFeedback.lightImpact());
    if (up) {
      widget.onUnlock?.call();
    } else {
      _leaving?.cancel();
      _leaving = Timer(
        Duration(milliseconds: _scene.reduced ? 0 : 200),
        () => widget.onAside?.call(),
      );
    }
  }

  void _activate(LockTarget target) {
    switch (target) {
      case LockTarget.previous:
        if (_state.previous == null) {
          widget.onCommand?.call(LockPlayerCommand.previous);
        } else if (_seconds <= 3 && _scene.skip(-1, at: _now)) {
          _skipped(-1);
        } else {
          _seek(0);
        }
      case LockTarget.next:
        if (_scene.skip(1, at: _now)) {
          _skipped(1);
        } else {
          widget.onCommand?.call(LockPlayerCommand.next);
        }
      case LockTarget.play:
        _change(_state.changed(playing: !_state.playing, at: _now));
        widget.onCommand?.call(LockPlayerCommand.toggle);
      case LockTarget.favorite:
        _change(_state.changed(loved: !_state.loved, at: _now));
        widget.onCommand?.call(LockPlayerCommand.favorite);
      case LockTarget.lyrics:
        _wantsLyrics = _shown != LockPlayerStyle.lyrics;
        _setStyle();
      case LockTarget.line:
        break;
    }
    _drive();
  }

  /// The page has gone [way]. Until the player is there too, what it tells
  /// about the song before is late.
  void _skipped(int way) {
    setState(() => _state = _scene.state);
    _ahead = _state.song?.id;
    _late?.cancel();
    _late = Timer(const Duration(seconds: 4), () {
      if (_ahead == null) return;
      _ahead = null;
      _change(widget.state);
      _drive();
    });
    widget.onCommand?.call(LockPlayerCommand.skip, way, _state);
    unawaited(_readCovers());
  }

  void _seek(double seconds) {
    final position = Duration(milliseconds: (seconds * 1000).round());
    _change(_state.changed(position: position, at: _now));
    widget.onCommand?.call(LockPlayerCommand.seek, position.inMilliseconds);
  }

  void _change(LockPlayerState state) {
    setState(() => _state = state);
    if (_scene.setState(state, seconds: _seconds)) unawaited(_readCovers());
  }

  // ---- widgets

  Widget _layer(LockPainting painting) {
    final (layer, paint) = painting;
    return Positioned.fill(
      child: RepaintBoundary(child: CustomPaint(painter: _Layer(layer, paint))),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context);
      final size = constraints.biggest;
      _setPage(
        size,
        widget.still ? EdgeInsets.zero : media.viewPadding,
        widget.still ? 1 : media.textScaler.scale(16) / 16,
      );
      final layout = _scene.layout;
      if (layout == null) return const SizedBox.expand();
      Widget page = Stack(
        children: [
          ..._belowFilm,
          if (widget.film case final film? when layout.edge == 1)
            _filmPlace(
              layout,
              ValueListenableBuilder(
                valueListenable: _over,
                builder: (context, over, child) => AnimatedOpacity(
                  opacity: over.film ? 1 : 0,
                  duration: Duration(milliseconds: over.film ? 260 : 90),
                  child: child,
                ),
                child: film,
              ),
            ),
          ..._aboveFilm,
        ],
      );
      if (widget.still) {
        return ExcludeSemantics(child: IgnorePointer(child: page));
      }
      page = ValueListenableBuilder(
        valueListenable: _scene.shift,
        builder: (context, shift, child) {
          final away = shift.abs();
          return Transform.translate(
            offset: Offset(0, shift * size.height * 1.02),
            child: Transform.scale(
              scale: _pageScale(shift),
              child: ClipRRect(
                clipBehavior: away == 0 ? Clip.none : Clip.antiAlias,
                borderRadius: BorderRadius.circular(40 * math.min(1, away * 8)),
                child: child,
              ),
            ),
          );
        },
        child: page,
      );
      if (widget.leftAlone) return page;
      return ColoredBox(
        color: const Color(0xff000000),
        child: ValueListenableBuilder(
          valueListenable: _over,
          builder: (context, over, child) =>
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: const Color(0x00000000),
                  systemNavigationBarColor: const Color(0x00000000),
                  systemNavigationBarContrastEnforced: false,
                  statusBarIconBrightness: over.darkIcons
                      ? Brightness.dark
                      : Brightness.light,
                  systemNavigationBarIconBrightness: _scene.darkEnd
                      ? Brightness.dark
                      : Brightness.light,
                ),
                child: child!,
              ),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: (event) {
              if (event.pointer != _pointer) return;
              _endTouch();
              _drive();
            },
            child: Stack(
              children: [
                page,
                Positioned.fill(
                  child: ValueListenableBuilder(
                    valueListenable: _look,
                    builder: (_, _, _) =>
                        Stack(children: [..._spoken(_scene.layout!)]),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _filmPlace(LockPlayerLayout layout, Widget film) {
    final (rect, radius) = _scene.filmPlace(layout);
    return Positioned.fromRect(
      rect: Rect.fromLTRB(
        rect.left * layout.scale,
        rect.top * layout.scale,
        rect.right * layout.scale,
        rect.bottom * layout.scale,
      ),
      child: radius == 0
          ? film
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius * layout.scale),
              child: film,
            ),
    );
  }

  /// The parts of the page for a screen reader, where they are drawn.
  Iterable<Widget> _spoken(LockPlayerLayout layout) sync* {
    final labels = widget.labels;
    Widget at(Rect rect, Widget child) => Positioned.fromRect(
      rect: Rect.fromLTRB(
        rect.left * layout.scale,
        rect.top * layout.scale,
        rect.right * layout.scale,
        rect.bottom * layout.scale,
      ),
      child: child,
    );
    Widget button(
      LockTarget target,
      Rect rect,
      String label, {
      bool? on,
      bool enabled = true,
    }) => at(
      LockPlayerScene.touchArea(layout, rect),
      Semantics(
        button: true,
        enabled: enabled,
        toggled: on,
        label: label,
        onTap: enabled ? () => _activate(target) : null,
      ),
    );
    final song = _state.song;
    if (song != null) {
      yield at(
        Rect.fromLTWH(
          layout.title.x,
          layout.title.y,
          layout.title.width,
          layout.artist.y + layout.artist.size * 1.3 - layout.title.y,
        ),
        Semantics(
          label: song.artist.isEmpty
              ? song.title
              : '${song.title}, ${song.artist}',
        ),
      );
      final length = song.length.inMilliseconds / 1000;
      if (length > 0) {
        yield at(
          LockPlayerScene.lineArea(layout),
          Semantics(
            slider: true,
            label: labels.position,
            value: '${(_seconds / length * 100).round()}%',
            increasedValue:
                '${(math.min(length, _seconds + 10) / length * 100).round()}%',
            decreasedValue:
                '${(math.max(0, _seconds - 10) / length * 100).round()}%',
            onIncrease: () => _seek(math.min(length, _seconds + 10)),
            onDecrease: () => _seek(math.max(0, _seconds - 10)),
          ),
        );
      }
    }
    yield button(LockTarget.previous, layout.previous, labels.previous);
    yield button(
      LockTarget.play,
      layout.play,
      _state.playing ? labels.pause : labels.play,
    );
    yield button(LockTarget.next, layout.next, labels.next);
    yield button(
      LockTarget.lyrics,
      layout.lyrics,
      labels.lyrics,
      on: _shown == LockPlayerStyle.lyrics,
      enabled: _scene.hasLyrics,
    );
    if (_state.canLove) {
      yield button(
        LockTarget.favorite,
        layout.favorite,
        _state.loved ? labels.unfavorite : labels.favorite,
      );
    }
    if (widget.onUnlock case final unlock?) {
      yield at(
        Rect.fromCircle(center: layout.lock, radius: 24),
        Semantics(button: true, label: labels.unlock, onTap: unlock),
      );
    }
  }
}

class _Layer extends CustomPainter {
  _Layer(LockLayer layer, this.draw) : super(repaint: layer);

  final void Function(Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);

  @override
  bool shouldRepaint(_Layer oldDelegate) => draw != oldDelegate.draw;
}
