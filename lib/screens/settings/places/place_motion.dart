import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/places/pictures/place_pictures.dart';
import 'package:mornye/screens/settings/places/place_facts.dart';

/// The pictures of Settings and the time they keep, shared by the tiles
/// and the open place so that a picture goes on where the other left it.
final placeMotionProvider = Provider.autoDispose<PlaceMotion>((ref) {
  final motion = PlaceMotion();
  ref.onDispose(motion.dispose);
  return motion;
});

/// Moves the pictures on while somebody uses the page: at every frame while
/// one settles, calmly otherwise, and not at all once nobody touches it.
class PlaceMotion extends ChangeNotifier {
  final PlacePictures pictures = PlacePictures();

  /// How long the pictures drift after the last touch or change, and how
  /// long they take to come to rest.
  static const double awakeSeconds = 12;
  static const double _easeSeconds = 2;

  /// The most often a picture that only drifts is drawn.
  static const double _calmInterval = 1 / 31;

  late final Ticker _ticker = Ticker(_tick, debugLabel: 'settings pictures');
  final _viewers = <Object>{};
  Duration _last = Duration.zero;
  double _due = 0;
  double _awake = 0;
  bool _still = false;

  @visibleForTesting
  bool get isMoving => _ticker.isActive;

  /// [viewer] shows pictures, or no longer does.
  void show(Object viewer, bool visible) {
    if (visible ? !_viewers.add(viewer) : !_viewers.remove(viewer)) return;
    visible ? wake() : _pauseIfUnseen();
  }

  void _pauseIfUnseen() {
    if (_viewers.isEmpty && _ticker.isActive) _ticker.stop();
  }

  /// Sets what the pictures are drawn from. A new value moves them.
  void update({PictureLook? look, PictureFacts? facts}) {
    var changed = false;
    if (look != null) {
      changed = look != pictures.look;
      _still = look.still;
      pictures.look = look;
    }
    if (facts != null && facts != pictures.facts) {
      pictures.facts = facts;
      changed = true;
    }
    if (changed) wake();
  }

  /// Lets the pictures move again, as a touch does.
  void wake() {
    if (_still) {
      pictures.step(double.infinity, drift: 0);
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
      return;
    }
    _awake = awakeSeconds;
    if (_viewers.isEmpty || _ticker.isActive) return;
    _last = Duration.zero;
    _due = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _due += math.min(passed, .1);
    final settling = pictures.isSettling;
    if (!settling && _due < _calmInterval) return;
    final seconds = math.min(_due, .05);
    _awake = math.max(0, _awake - _due);
    _due = 0;
    pictures.step(seconds, drift: math.min(1, _awake / _easeSeconds));
    notifyListeners();
    if (_awake == 0 && !pictures.isSettling) _ticker.stop();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    pictures.dispose();
    super.dispose();
  }
}

/// Keeps the pictures moving while [child], which shows some of them, is on
/// screen, and lets a finger or a pointer on it wake them.
class PlaceViewer extends ConsumerStatefulWidget {
  const PlaceViewer({super.key, required this.look, required this.child});

  final PictureLook look;
  final Widget child;

  @override
  ConsumerState<PlaceViewer> createState() => _PlaceViewerState();
}

class _PlaceViewerState extends ConsumerState<PlaceViewer> {
  late final PlaceMotion _motion = ref.read(placeMotionProvider);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.show(this, TickerMode.valuesOf(context).enabled);
  }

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
    _motion.update(
      look: widget.look,
      facts: facts.copyWith(words: PictureWords.of(context.l10n)),
    );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _motion.wake(),
      onPointerSignal: (_) => _motion.wake(),
      child: widget.child,
    );
  }
}
