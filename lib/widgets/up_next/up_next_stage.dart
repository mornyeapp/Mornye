import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_title_shade.dart';

/// The parts of the open player that travel into the playing card of Up
/// next, where they show again.
enum UpNextPartRole { cover, title, artist, seek, play, modes }

/// Where a part of the player is, in the page's own coordinates, and how it
/// is drawn there.
typedef UpNextPartPlace = ({
  Rect rect,

  /// The first line's baseline and the size of its text.
  double baseline,
  double fontSize,
  TextStyle? style,
  double corner,

  /// Where a cover that fills the screen starts to fade out, or 1.
  double fadeStart,

  /// What keeps the title readable on that cover.
  PlayerTitleShade? shade,

  /// The width the cover was decoded at.
  int pictureWidth,
});

/// How far the player has folded into the first song of its queue, from the
/// player (0) to Up next (1), under a finger or on a spring.
class UpNextStage extends ChangeNotifier {
  UpNextStage(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  Duration? _last;
  final _open = StageSpring(0, stiffness: 150, damping: .84);
  bool _pulling = false;
  double _pulled = 0;
  double? _previewFrom;
  bool _disposed = false;

  /// Reduced motion: the two pages swap instead of folding.
  bool _still = false;
  bool get still => _still;
  set still(bool value) {
    if (_still == value) return;
    _still = value;
    // A fold already on its spring has a destination. A finger still
    // decides where to land on release.
    if (!value || _pulling || _open.isResting) return;
    _open.jump(_open.target);
    _publish();
    notifyListeners();
  }

  /// How far a finger moves for the whole way.
  double travel = 430;

  /// Whether Up next is, or is on its way to being, the page on screen.
  final opened = ValueNotifier<bool>(false);

  /// Whether any of Up next shows.
  final awake = ValueNotifier<bool>(false);

  /// Steps what else moves on the page and says whether it still does.
  bool Function(double seconds)? mover;

  /// Past the end the card keeps nearly its size.
  double get fold {
    final value = _open.value;
    return value > 1 ? 1 + (value - 1) * .08 : math.max(0, value);
  }

  bool get pulling => _pulling;

  /// How far the words of the hint that shows the swipe are in (0 to 1). They
  /// stand where shuffle and repeat pass, which make room for them.
  double get hint => _hint;
  double _hint = 0;
  set hint(double value) {
    if (_hint == value || _disposed) return;
    _hint = value;
    notifyListeners();
  }

  /// Runs when a finger, not a button, has opened Up next.
  VoidCallback? onSwipedOpen;

  /// Whether a pull has come back to where Up next is open.
  bool get pulledOut => _pulled >= 1;

  /// Whether Up next covers the whole player, which then need not draw.
  final covers = ValueNotifier<bool>(false);

  void open() => _settle(1, 0);

  void close() => _settle(0, 0);

  /// Puts Up next away at once, as when the window turns.
  void reset() {
    _pulling = false;
    _previewFrom = null;
    _open.jump(0);
    _publish();
  }

  void startPull() {
    if (_pulling) return;
    _pulling = true;
    _pulled = _open.value;
    _publish();
  }

  /// A finger moved by [delta], down being positive.
  void pull(double delta) {
    if (_previewFrom != null) return;
    if (!_pulling) startPull();
    _pulled = (_pulled - delta / travel).clamp(-.05, 1.06);
    if (!still) _open.jump(_pulled.clamp(0.0, 1.06));
    _publish();
    notifyListeners();
  }

  /// The finger let go at [velocity], in pixels a second, down positive.
  void release(double velocity) {
    if (!_pulling || _previewFrom != null) return;
    final speed = -velocity / travel;
    final opens = speed.abs() > 1 ? speed > 0 : _pulled > .5;
    if (opens) onSwipedOpen?.call();
    _settle(opens ? 1 : 0, speed.clamp(-6.0, 6.0));
  }

  /// Cancelling a pull on the list returns it to the open queue.
  void cancelListPull() {
    if (_pulling && _previewFrom == null) open();
  }

  /// Android's back gesture can take over a spring partway through its
  /// opening. Retracing the gesture should return to the same picture.
  void previewBack(double progress) {
    if (still) return;
    final from = _previewFrom ??= _open.value;
    _pulling = true;
    _pulled = from * (1 - .22 * progress);
    _open.jump(_pulled);
    _publish();
    notifyListeners();
  }

  void endPreview({required bool closes}) => _settle(closes ? 0 : 1, 0);

  void _settle(double target, double velocity) {
    if (_disposed) return;
    _pulling = false;
    _previewFrom = null;
    if (still) {
      _open.jump(target);
    } else {
      _open
        ..target = target
        ..velocity = velocity;
    }
    _publish();
    wake();
  }

  void _publish() {
    // A Back preview owns the queue's focus until the system commits it,
    // even when the opening spring had not yet crossed halfway.
    opened.value =
        _previewFrom != null || (_pulling ? _pulled > .5 : _open.target == 1);
    awake.value = _pulling || _open.value > 0 || _open.target == 1;
    covers.value = !_pulling && _open.isResting && _open.value == 1;
  }

  /// Starts the frames that move the page, for as long as something does.
  void wake() {
    if (_disposed || _ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final last = _last;
    _last = elapsed;
    // A frame that came late counts as a short one, so nothing jumps.
    final seconds = last == null
        ? 1 / 120
        : math.min((elapsed - last).inMicroseconds / 1e6, 1 / 20);
    final paced = seconds / MotionPace.timeScale;
    if (!_pulling) {
      _open.step(paced);
      // The player lands without a bounce.
      if (_open.target == 0 && _open.value <= 0) _open.jump(0);
    }
    final moves = mover?.call(paced) ?? false;
    _publish();
    notifyListeners();
    if (!moves && (_pulling || _open.isResting)) _ticker.stop();
  }

  final _parts = <RenderUpNextPart>{};

  /// Whether the player shows its cover full-screen, fading into the page.
  bool get coverFades => _parts.any(
    (part) =>
        part._look.shown &&
        part.role == UpNextPartRole.cover &&
        part._look.fadeStart < 1,
  );

  /// The player's [role] as it lies in [page]; null while it does not show.
  UpNextPartPlace? partOf(UpNextPartRole role, RenderBox page) {
    for (final part in _parts) {
      if (part.role != role ||
          !part._look.shown ||
          !part.hasSize ||
          part.size.isEmpty) {
        continue;
      }
      final toPage = part.getTransformTo(page);
      final rect = MatrixUtils.transformRect(toPage, Offset.zero & part.size);
      if (rect.isEmpty || !rect.overlaps(Offset.zero & page.size)) continue;
      return (
        rect: rect,
        baseline: MatrixUtils.transformPoint(
          toPage,
          Offset(0, part._baseline ?? part.size.height),
        ).dy,
        fontSize: part._look.fontSize,
        style: part._look.style,
        corner: part._look.corner,
        fadeStart: part._look.fadeStart,
        shade: part._look.shade,
        pictureWidth: part._look.pictureWidth,
      );
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    opened.dispose();
    awake.dispose();
    covers.dispose();
    super.dispose();
  }
}

/// Hands the player's parts and its swipes the stage of its Up next page.
class UpNextScope extends InheritedWidget {
  const UpNextScope({super.key, required this.stage, required super.child});

  /// Null where Up next opens as a sheet or a panel instead.
  final UpNextStage? stage;

  static UpNextStage? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UpNextScope>()?.stage;

  @override
  bool updateShouldNotify(UpNextScope oldWidget) => stage != oldWidget.stage;
}

/// How the player draws one of its parts.
typedef UpNextPartLook = ({
  bool shown,
  double fontSize,
  TextStyle? style,
  double corner,
  double fadeStart,
  PlayerTitleShade? shade,
  int pictureWidth,
});

/// A part of the player that Up next draws while it folds, and that is not
/// drawn here meanwhile.
class UpNextPart extends SingleChildRenderObjectWidget {
  const UpNextPart({
    super.key,
    required this.role,
    this.shown = true,
    this.fontSize = 0,
    this.style,
    this.corner = 0,
    this.fadeStart = 1,
    this.shade,
    this.pictureWidth = 0,
    super.child,
  });

  final UpNextPartRole role;

  /// False while the player keeps the part but hides it.
  final bool shown;
  final double fontSize;

  /// The style a text leaves the player with.
  final TextStyle? style;
  final double corner;
  final double fadeStart;
  final PlayerTitleShade? shade;
  final int pictureWidth;

  UpNextPartLook get _look => (
    shown: shown,
    fontSize: fontSize,
    style: style,
    corner: corner,
    fadeStart: fadeStart,
    shade: shade,
    pictureWidth: pictureWidth,
  );

  @override
  RenderUpNextPart createRenderObject(BuildContext context) =>
      RenderUpNextPart(role, _look, UpNextScope.maybeOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderUpNextPart renderObject,
  ) => renderObject
    ..role = role
    .._look = _look
    ..stage = UpNextScope.maybeOf(context);
}

class RenderUpNextPart extends RenderProxyBox {
  RenderUpNextPart(this.role, this._look, this._stage);

  UpNextPartRole role;
  UpNextPartLook _look;
  double? _baseline;

  UpNextStage? _stage;
  set stage(UpNextStage? value) {
    if (value == _stage) return;
    if (attached) _leave();
    _stage = value;
    if (attached) _join();
    markNeedsPaint();
  }

  bool _away = false;

  void _join() {
    _stage
      ?.._parts.add(this)
      ..addListener(_follow);
    // Without a stage, as after turning the phone, the part shows again.
    _follow();
  }

  void _leave() => _stage
    ?.._parts.remove(this)
    ..removeListener(_follow);

  void _follow() {
    final away = (_stage?.fold ?? 0) > 0;
    if (away == _away) return;
    _away = away;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _join();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _baseline = role == UpNextPartRole.title || role == UpNextPartRole.artist
        ? child?.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true)
        : null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_away) super.paint(context, offset);
  }
}

/// Draws Up next only while the player is folded. A finger can hold it at
/// the very start, where the player draws its own parts again.
class UpNextUnfolded extends SingleChildRenderObjectWidget {
  const UpNextUnfolded({super.key, required this.stage, super.child});

  final UpNextStage stage;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderUnfolded(stage);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderUnfolded).stage = stage;
}

class _RenderUnfolded extends RenderProxyBox {
  _RenderUnfolded(this._stage);

  UpNextStage _stage;
  set stage(UpNextStage value) {
    if (value == _stage) return;
    if (attached) _stage.removeListener(_follow);
    _stage = value;
    if (attached) _stage.addListener(_follow);
    _follow();
  }

  late bool _shown = _stage.fold > 0;

  void _follow() {
    final shown = _stage.fold > 0;
    if (shown == _shown) return;
    _shown = shown;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _stage.addListener(_follow);
    _follow();
  }

  @override
  void detach() {
    _stage.removeListener(_follow);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shown) super.paint(context, offset);
  }
}
