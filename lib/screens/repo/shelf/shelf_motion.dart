import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_icons.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_picture.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';

/// The living picture and the time it keeps, shared by the page and by the
/// extension that is open, so that one goes on where the other left it.
final shelfMotionProvider = Provider.autoDispose<ShelfMotion>((ref) {
  final motion = ShelfMotion(ref.watch(shelfIconsProvider));
  ref
    ..listen(
      shelfItemsProvider,
      (_, items) => motion.take(items),
      fireImmediately: true,
    )
    ..onDispose(motion.dispose);
  return motion;
});

/// Moves the picture on while somebody uses the page: at every frame while
/// cards fly, calmly while they drift, and not at all once nobody touches it.
class ShelfMotion extends ChangeNotifier {
  ShelfMotion(this.icons) {
    icons.addListener(_iconsCame);
    _calm.addListener(_drift);
    unawaited(covers.load().then((_) => _tell()));
  }

  final ShelfIcons icons;
  final covers = ShelfCovers();
  late final picture = ShelfPicture(icons: icons, covers: covers);

  /// What the picture shows now; null for the icons.
  final shown = ValueNotifier<ExtensionAbility?>(null);

  /// How long the picture drifts after the last touch or change.
  static const double awakeSeconds = 24;
  static const double _easeSeconds = 2;

  /// How long each ability of an open extension stays, and how long the one
  /// somebody chose does.
  static const double _turn = 7;
  static const double _chosen = 12;

  final _calm = DecorativePhase(const Duration(minutes: 1));
  late final Ticker _ticker = Ticker(_tick, debugLabel: 'extensions picture');
  final _viewers = <Object>{};
  Duration _last = Duration.zero;
  double _phase = 0;
  double _awake = awakeSeconds;
  bool _still = false;
  bool _drifts = true;
  bool _disposed = false;

  List<ExtensionAbility> _cycle = const [];
  double _untilNext = _turn;

  @visibleForTesting
  bool get isMoving => _ticker.isActive || _calm.isRunning;

  /// [viewer] shows the picture, or no longer does.
  void view(Object viewer, bool visible) {
    if (visible ? !_viewers.add(viewer) : !_viewers.remove(viewer)) return;
    visible ? wake() : _sync();
  }

  /// Sets how the picture may move and what it is written with.
  void dress(BuildContext context) {
    final theme = Theme.of(context);
    final wasStill = _still, drifted = _drifts;
    _still = !MaterialMotionScope.allows(
      context,
      MaterialMotionTier.mid,
      MotionArea.pictures,
    );
    _drifts = MaterialMotionScope.allows(
      context,
      MaterialMotionTier.high,
      MotionArea.pictures,
    );
    picture.dress(
      fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      still: _still,
      drifts: _drifts,
      scheme: theme.colorScheme,
    );
    if (wasStill != _still || drifted != _drifts) _changed();
  }

  void take(List<ShelfItem> items) {
    if (picture.show(items)) _changed();
  }

  void _iconsCame() {
    picture.refresh();
    _changed();
  }

  /// Draws in the colours of [scheme] on a page whose rows are [row].
  void paintWith(ColorScheme scheme, Color row) {
    if (picture.paintWith(scheme, row)) _changed();
  }

  /// Shows [ability] of everything, or of the extension called [only]. With
  /// [others] the picture goes on to those by itself.
  void arrange(
    ExtensionAbility? ability, {
    String? only,
    List<ExtensionAbility> others = const [],
    bool chosen = false,
  }) {
    _cycle = others;
    _untilNext = chosen ? _chosen : _turn;
    if (!picture.arrange(ability, only: only)) return wake();
    _announce(ability);
    _changed();
  }

  void _announce(ExtensionAbility? ability) {
    if (_buildsNow) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) shown.value = picture.ability;
      });
    } else {
      shown.value = ability;
    }
  }

  /// The icon of [key] comes forward under a pointer.
  void hover(String? key) {
    if (picture.hovered == key) return;
    picture.hovered = key;
    _changed();
  }

  /// Lets the picture move again, as a touch does.
  void wake() {
    _awake = awakeSeconds;
    _sync();
  }

  void _changed() {
    if (_still) {
      picture.step(double.infinity, drift: 0);
      _tell();
    } else {
      // Even a frame that nothing moves in may have a new colour.
      _tell();
      _calm.stop();
    }
    wake();
  }

  static bool get _buildsNow =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  void _tell() {
    if (_disposed) return;
    if (_buildsNow) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  void _sync() {
    if (_disposed) return;
    final visible = _viewers.isNotEmpty && !_still;
    if (visible && picture.isSettling) {
      _calm.stop();
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
      return;
    }
    _ticker.stop();
    final goes =
        visible &&
        (picture.isFilling || _drifts && (_awake > 0 || !picture.mayRest));
    if (goes && !_calm.isRunning) {
      _phase = _calm.value;
      _calm.start();
    } else if (!goes) {
      _calm.stop();
    }
  }

  void _drift() {
    final elapsed = (_calm.value - _phase) % 1 * _calm.loop.inSeconds;
    _phase = _calm.value;
    _advance(elapsed);
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _advance(passed);
  }

  void _advance(double elapsed) {
    final seconds = math.min(elapsed, .05);
    _awake = math.max(0, _awake - elapsed);
    picture.step(
      seconds,
      // What has no good place to stop comes to rest slowly.
      drift: !_drifts
          ? 0
          : picture.mayRest
          ? math.min(1, _awake / _easeSeconds)
          : 1,
    );
    if (_drifts && _cycle.length > 1 && _awake > 0) {
      _untilNext -= seconds;
      if (_untilNext <= 0) {
        _untilNext = _turn;
        final at = _cycle.indexOf(picture.ability ?? _cycle.first);
        final next = _cycle[(at + 1) % _cycle.length];
        if (picture.arrange(next, only: picture.only)) _announce(next);
      }
    }
    notifyListeners();
    _sync();
  }

  @override
  void dispose() {
    _disposed = true;
    icons.removeListener(_iconsCame);
    _ticker.dispose();
    _calm.dispose();
    covers.dispose();
    shown.dispose();
    super.dispose();
  }
}

/// A touch anywhere on the page can wake its picture. Only a visible
/// [ShelfCanvas] keeps the clock running.
class ShelfViewer extends ConsumerWidget {
  const ShelfViewer({super.key, this.enabled = true, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motion = ref.watch(shelfMotionProvider)..dress(context);
    final visible = enabled && TickerMode.valuesOf(context).enabled;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: visible ? (_) => motion.wake() : null,
      onPointerSignal: visible ? (_) => motion.wake() : null,
      child: child,
    );
  }
}

/// The picture itself. Its corners, and how much of it stays free of cards,
/// come from where it stands.
class ShelfCanvas extends ConsumerStatefulWidget {
  const ShelfCanvas({
    super.key,
    required this.corners,
    this.head = 0,
    this.foot = 0,
    this.aside = 0,
    this.visible = true,
    this.onTap,
  });

  final BorderRadius corners;
  final double head;
  final double foot;

  /// The room of a button at its top left corner.
  final double aside;

  /// The canvas keeps its bounds under a folded bar for the return trip.
  final bool visible;

  /// Called with the extension whose icon was tapped.
  final ValueChanged<String>? onTap;

  @override
  ConsumerState<ShelfCanvas> createState() => _ShelfCanvasState();
}

class _ShelfCanvasState extends ConsumerState<ShelfCanvas> {
  ShelfMotion? _motion;

  @override
  void dispose() {
    _motion?.view(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = ref.watch(shelfMotionProvider);
    if (_motion != motion) {
      _motion?.view(this, false);
      _motion = motion;
    }
    motion.view(this, widget.visible && TickerMode.valuesOf(context).enabled);
    final canvas = RepaintBoundary(
      child: CustomPaint(
        painter: _ShelfPainter(
          motion,
          widget.corners,
          widget.head,
          widget.foot,
          widget.aside,
        ),
        size: Size.infinite,
      ),
    );
    final onTap = widget.onTap;
    if (onTap == null) return ExcludeSemantics(child: canvas);
    // The rows say the same to a screen reader.
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final key = motion.picture.keyAt(details.localPosition);
          if (key != null) onTap(key);
        },
        child: canvas,
      ),
    );
  }
}

class _ShelfPainter extends CustomPainter {
  _ShelfPainter(this.motion, this.corners, this.head, this.foot, this.aside)
    : super(repaint: motion);

  final ShelfMotion motion;
  final BorderRadius corners;
  final double head, foot, aside;

  @override
  void paint(Canvas canvas, Size size) => motion.picture.paint(
    canvas,
    size,
    corners: corners,
    head: head,
    foot: foot,
    aside: aside,
  );

  @override
  bool shouldRepaint(_ShelfPainter old) =>
      old.motion != motion ||
      old.corners != corners ||
      old.head != head ||
      old.foot != foot ||
      old.aside != aside;
}
