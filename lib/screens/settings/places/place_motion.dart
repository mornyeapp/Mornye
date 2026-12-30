import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/places/pictures/place_pictures.dart';
import 'package:mornye/screens/settings/places/place_facts.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/decorative_phase.dart';

/// The pictures of Settings and the time they keep, shared by the tiles
/// and the open place so that a picture goes on where the other left it.
final placeMotionProvider = Provider.autoDispose<PlaceMotion>((ref) {
  final motion = PlaceMotion();
  ref.onDispose(motion.dispose);
  return motion;
});

/// Moves the pictures on while somebody uses the page: at every frame while
/// one settles, calmly otherwise, and not at all once nobody touches it.
class PlaceMotion extends ChangeNotifier with WidgetsBindingObserver {
  PlaceMotion() {
    WidgetsBinding.instance.addObserver(this);
    RasterSnapshots.readiness.addListener(_surface);
  }

  final PlacePictures pictures = PlacePictures();

  /// How long the pictures drift after the last touch or change, and how
  /// long they take to come to rest.
  static const double awakeSeconds = 12;
  static const double _easeSeconds = 2;

  // A setting that just changed can use every display frame. Pictures
  // drifting by themselves share the decoration clock, including its pauses.
  late final _calm = DecorativeFrameTicker(_tick);
  late final Ticker _ticker = Ticker(_tick, debugLabel: 'settings pictures');
  final _viewers = <Object>{};
  Duration? _lastFrame;
  double _awake = 0;
  bool _canDrift = true;

  @visibleForTesting
  bool get isMoving => _ticker.isActive || _calm.isActive;

  /// [viewer] shows pictures, or no longer does.
  void show(Object viewer, bool visible) {
    if (visible ? !_viewers.add(viewer) : !_viewers.remove(viewer)) return;
    if (visible) {
      // An arriving viewer has a frame of its own. Count from that frame,
      // even if the first idle tick is delayed.
      _lastFrame ??= SchedulerBinding.instance.currentSystemFrameTimeStamp;
      wake(changed: !_canDrift);
    } else {
      _sync();
    }
  }

  // Even a still picture may have waited to draw a low-resolution cover.
  void _surface() {
    if (RasterSnapshots.ready) notifyListeners();
  }

  void _sync() {
    // The provider can close while the grid and page are both unmounting.
    if (_disposed) return;
    final moving = _viewers.isNotEmpty && !pictures.look.still;
    final settling = moving && pictures.isSettling;
    // A lyric line starting its own spring during drift must not bring
    // the entire grid back up to the display rate.
    if (settling && !_calm.isActive) {
      if (!_ticker.isActive) _ticker.start();
      return;
    }
    _ticker.stop();
    if (moving && (_awake > 0 || settling)) {
      _calm.start();
    } else {
      _calm.stop();
      _lastFrame = null;
    }
  }

  /// Sets what the pictures are drawn from. A new value moves them.
  void update({PictureLook? look, PictureFacts? facts, bool drift = true}) {
    var changed = drift != _canDrift;
    _canDrift = drift;
    if (look != null && look != pictures.look) {
      pictures.look = look;
      changed = true;
    }
    if (facts != null && facts != pictures.facts) {
      pictures.facts = facts;
      changed = true;
    }
    if (!changed) return;
    if (pictures.look.still) {
      pictures.step(double.infinity, drift: 0);
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    }
    _calm.stop();
    wake();
  }

  /// Lets the pictures move again, as a touch does.
  void wake({bool changed = false}) {
    if (changed && !pictures.look.still) {
      pictures.watchNextPaint();
      _calm.stop();
    }
    _awake = _canDrift ? awakeSeconds : 0;
    _sync();
  }

  /// Scrolling can resize the picture and give its springs new targets
  /// during paint, even after the pictures have come to rest. Start only
  /// the frames those springs need, without waking the drift.
  void painted() {
    if (!_ticker.isActive && !_calm.isActive && !pictures.look.still) {
      _sync();
    }
  }

  /// A growing or shrinking card already paints on every route frame.
  /// Let its contents follow the same clock without waking the other tiles.
  void followCard() {
    if (_calm.isActive &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      _sample();
    }
  }

  void _tick(Duration _) {
    _sample();
    notifyListeners();
    _sync();
  }

  void _sample() {
    // The shared decoration tick and a moving card can use the same frame.
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final last = _lastFrame;
    if (now == last) return;
    _lastFrame = now;
    final elapsed = last == null || last == Duration.zero || now < last
        ? 0.0
        : (now - last).inMicroseconds / 1e6;
    final seconds = math.min(elapsed, .05);
    _awake = math.max(0, _awake - elapsed);
    pictures.step(seconds, drift: math.min(1, _awake / _easeSeconds));
  }

  bool _disposed = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!SchedulerBinding.instance.framesEnabled) _lastFrame = null;
  }

  @override
  void didHaveMemoryPressure() => pictures.clearTextCache();

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _viewers.clear();
    RasterSnapshots.readiness.removeListener(_surface);
    _ticker.dispose();
    _calm.dispose();
    pictures.dispose();
    super.dispose();
  }
}

/// Keeps the pictures moving while [child], which shows some of them, is on
/// screen, and lets a finger or a pointer on it wake them.
class PlaceViewer extends ConsumerStatefulWidget {
  const PlaceViewer({
    super.key,
    this.enabled = true,
    required this.look,
    required this.child,
  });

  final bool enabled;
  final PictureLook look;
  final Widget child;

  @override
  ConsumerState<PlaceViewer> createState() => _PlaceViewerState();
}

class _PlaceViewerState extends ConsumerState<PlaceViewer> {
  late final PlaceMotion _motion = ref.read(placeMotionProvider);

  @override
  void dispose() {
    _motion.show(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watched, so that it lives as long as a page that shows it.
    ref.watch(placeMotionProvider);
    final facts = ref.watch(placedFactsProvider);
    final drift = MaterialMotionScope.allows(
      context,
      MaterialMotionTier.high,
      MotionArea.pictures,
    );
    _motion.update(
      look: widget.look,
      facts: facts.copyWith(words: PictureWords.of(context.l10n)),
      drift: drift,
    );
    final visible = widget.enabled && TickerMode.valuesOf(context).enabled;
    _motion.show(this, visible);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: visible && drift ? (_) => _motion.wake() : null,
      onPointerSignal: visible && drift ? (_) => _motion.wake() : null,
      child: widget.child,
    );
  }
}
