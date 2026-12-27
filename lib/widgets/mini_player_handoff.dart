import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Where the floating mini player's cover sits in the root overlay, null
/// while it is not shown, and the corner it is drawn with.
typedef MiniPlayerCoverSlot = ({Rect? Function() bounds, double radius});

/// Carries a card's cover down into the floating mini player as playback
/// starts from that card, on a Material phone.
///
/// Only the cover moves. It waits on its card until the mini player shows,
/// then travels on a spatial spring in the root overlay, so the card may
/// leave meanwhile. Touches pass through it and playback never
/// waits for it. It ends without landing when the page under it changes:
/// another tab or page, the player opening, or a start that failed.
class MiniPlayerHandoff extends ChangeNotifier {
  MiniPlayerHandoff._({
    required GlobalKey source,
    required RenderBox sourceBox,
    required double radius,
    required Widget cover,
    required AppMotionSpec motion,
    required RenderBox overlay,
    required ValueListenable<TickerModeData> shown,
    required List<(NavigatorState, bool)> navigators,
  }) : _source = source,
       _sourceBox = sourceBox,
       _sourceRadius = radius,
       _radius = radius,
       _cover = SizedBox.fromSize(size: sourceBox.size, child: cover),
       _motion = motion,
       _overlay = overlay,
       _shown = shown,
       _navigators = navigators {
    _from = _rect = _boundsOf(sourceBox);
  }

  /// While true the floating card leaves its own cover out: a carried one is
  /// on its way there.
  static final ValueNotifier<bool> coverAway = ValueNotifier(false);

  /// Material's standard slow spatial spring, about 390 ms: it stops in its
  /// slot, where the expressive one sinks 8 dp past it and creeps back.
  static final _spring = SpringCurve.standardSlow;

  /// How long a cover waits on its card for the mini player at most, and
  /// after a start that played.
  static const _holdLimit = Duration(seconds: 10);
  static const _settleLimit = Duration(seconds: 1);

  static Object? _slotOwner;
  static MiniPlayerCoverSlot? _slot;
  static MiniPlayerHandoff? _active;

  /// Whether the slot is a computer's player bar, which shows also while
  /// nothing plays.
  static bool _stays = false;

  /// The cover on its way or waiting on its card, if any.
  @visibleForTesting
  static MiniPlayerHandoff? get active => _active;

  /// Registers the floating card's cover slot, where carried covers land.
  /// One that [stays] on the screen only takes covers begun with `toBar`.
  static void attachSlot(
    Object owner,
    MiniPlayerCoverSlot slot, {
    bool stays = false,
  }) {
    _slotOwner = owner;
    _slot = slot;
    _stays = stays;
  }

  static void detachSlot(Object owner) {
    if (!identical(_slotOwner, owner)) return;
    _slotOwner = null;
    _slot = null;
    _active?._end();
  }

  /// The floating card's cover as it lies on the screen, null while there is
  /// none to land on.
  static ({Rect rect, double radius})? slotOnScreen() {
    final slot = _stays ? null : _slot;
    final rect = slot?.bounds();
    return slot == null || rect == null
        ? null
        : (rect: rect, radius: slot.radius);
  }

  /// The cover of a computer's player bar as it lies on the screen, null
  /// while none shows.
  static Rect? barCover() => _stays ? _slot?.bounds() : null;

  /// Lifts the cover under [source], with corner [radius], to carry [cover]
  /// down once the mini player shows. Null where nothing moves: off a
  /// Material phone, with reduced motion, without a floating card, or with
  /// one already showing.
  ///
  /// With [toBar] it goes to a computer's player bar instead, as soon as the
  /// start has answered with [settle].
  static MiniPlayerHandoff? begin(
    BuildContext context, {
    required GlobalKey source,
    required double radius,
    required Widget cover,
    bool toBar = false,
  }) {
    final slot = _slot;
    if (slot == null || _stays != toBar) return null;
    if (toBar == (slot.bounds() == null)) return null;
    if (!toBar && !materialPhoneLayout(context)) return null;
    if (MediaQuery.disableAnimationsOf(context)) return null;
    final motion = AppMotionSpec(
      MotionPace.duration(_spring.duration),
      _spring,
    );
    final overlay = Navigator.maybeOf(context, rootNavigator: true)?.overlay;
    final overlayBox = overlay?.context.findRenderObject();
    final sourceBox = source.currentContext?.findRenderObject();
    if (overlay == null ||
        overlayBox is! RenderBox ||
        sourceBox is! RenderBox ||
        !sourceBox.hasSize) {
      return null;
    }
    // A page pushed in any navigator above the card changes what can pop.
    final navigators = <(NavigatorState, bool)>[
      for (
        NavigatorState? at = Navigator.maybeOf(context);
        at != null;
        at = at.context.findAncestorStateOfType<NavigatorState>()
      )
        (at, at.canPop()),
    ];
    // Asked of the page that scrolls: a section still fading in has a ticker
    // mode of its own, which goes with the fade and then never changes.
    final page = context.findAncestorStateOfType<ScrollableState>()?.context;
    _active?._end();
    final handoff = MiniPlayerHandoff._(
      source: source,
      sourceBox: sourceBox,
      radius: radius,
      cover: cover,
      motion: motion,
      overlay: overlayBox,
      shown: TickerMode.getValuesNotifier(page ?? context),
      navigators: navigators,
    );
    _active = handoff;
    // A bar keeps the cover it has until the new one leaves for it.
    coverAway.value = !toBar;
    overlay.insert(handoff._entry);
    handoff._ticker.start();
    return handoff;
  }

  final GlobalKey _source;
  final double _sourceRadius;
  final Widget _cover;
  final AppMotionSpec _motion;
  final RenderBox _overlay;

  /// The card's tab is the one shown.
  final ValueListenable<TickerModeData> _shown;
  final List<(NavigatorState, bool)> _navigators;
  late final _ticker = Ticker(_tick, debugLabel: 'MiniPlayerHandoff');
  late final _entry = OverlayEntry(builder: _build);

  RenderBox? _sourceBox;
  late Rect _from;
  late Rect _rect;
  double _radius;
  Duration? _flightStart;
  bool _settled = false;
  Duration? _settledAt;
  bool _ended = false;

  /// Whether the cover has left its card for the mini player.
  @visibleForTesting
  bool get flying => _flightStart != null;

  /// Where the cover is drawn, in the root overlay.
  @visibleForTesting
  Rect get rect => _rect;

  /// The start this cover waits on has answered. One that failed ends the
  /// hand-off; one that played leaves the mini player a moment to show.
  void settle({required bool started}) {
    if (_ended || flying) return;
    if (started) {
      _settled = true;
    } else {
      _end();
    }
  }

  /// Takes the cover away at once, its slot's own cover shown again.
  void cancel() => _end();

  Rect _boundsOf(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(_overlay),
    Offset.zero & box.size,
  );

  bool _leftPage() =>
      !_shown.value.enabled ||
      NowPlayingRoute.moving.value ||
      _navigators.any(
        (entry) => !entry.$1.mounted || entry.$1.canPop() != entry.$2,
      );

  void _tick(Duration elapsed) {
    if (_leftPage()) {
      _end();
      return;
    }
    final slot = _slot;
    final target = slot?.bounds();
    if (!flying) {
      final box = _source.currentContext?.findRenderObject();
      _sourceBox = box is RenderBox && box.attached && box.hasSize ? box : null;
      if (_sourceBox case final box?) _from = _rect = _boundsOf(box);
      if (_settled) _settledAt ??= elapsed;
      if (target != null && (!_stays || _settled)) {
        _flightStart = elapsed;
        coverAway.value = true;
      } else {
        if (_sourceBox == null ||
            elapsed > _holdLimit ||
            (_settledAt != null && elapsed - _settledAt! > _settleLimit)) {
          _end();
        } else {
          // Asked again at paint: the card may leave in this frame's build.
          notifyListeners();
        }
        return;
      }
    }
    final t =
        (elapsed - _flightStart!).inMicroseconds /
        _motion.duration.inMicroseconds;
    if (t >= 1 || slot == null || target == null) {
      _end();
      return;
    }
    final value = _motion.curve.transform(t);
    _rect = Rect.lerp(_from, target, value)!;
    _radius = lerpDouble(_sourceRadius, slot.radius, value)!;
    notifyListeners();
  }

  void _end() {
    if (_ended) return;
    _ended = true;
    if (identical(_active, this)) {
      _active = null;
      coverAway.value = false;
    }
    _ticker.dispose();
    _entry
      ..remove()
      ..dispose();
    dispose();
  }

  /// Drawn while it flies, or once its card has left and the card's own
  /// cover is gone.
  bool _drawn() => flying || !(_sourceBox?.attached ?? false);

  Widget _build(BuildContext context) => ListenableBuilder(
    listenable: this,
    builder: (context, cover) => Positioned.fromRect(
      rect: _rect,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: RepaintBoundary(
            child: _PaintWhen(
              shows: _drawn,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_radius),
                child: FittedBox(fit: BoxFit.fill, child: cover),
              ),
            ),
          ),
        ),
      ),
    ),
    child: _cover,
  );
}

/// Paints its child only while [shows] says so, asked at each paint.
class _PaintWhen extends SingleChildRenderObjectWidget {
  const _PaintWhen({required this.shows, super.child});

  final bool Function() shows;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaintWhen(shows);

  @override
  void updateRenderObject(BuildContext context, _RenderPaintWhen renderObject) {
    renderObject
      ..shows = shows
      ..markNeedsPaint();
  }
}

class _RenderPaintWhen extends RenderProxyBox {
  _RenderPaintWhen(this.shows);

  bool Function() shows;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (shows()) super.paint(context, offset);
  }
}
