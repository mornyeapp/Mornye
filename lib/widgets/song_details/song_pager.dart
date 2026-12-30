import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/player_drag_region.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/song_details/fact_tile.dart';

/// Carries a song's cover aside, with the neighbours' covers next to it, and
/// lets the page turn to one of them.
class SongPull {
  SongPull({required TickerProvider vsync, required this.turn})
    : _offset = AnimationController.unbounded(vsync: vsync, value: 0),
      _words = AnimationController.unbounded(vsync: vsync) {
    _offset.addListener(_followCovers);
  }

  /// The space between two covers.
  static const gap = 12.0;
  static final _settle = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 230,
    ratio: 0.82,
  );
  static const _farthest = 0.24;
  static const _fling = 520.0;
  static const _wordsBack = Duration(milliseconds: 220);

  /// Shows the song [step] places away, or returns false where none is.
  final bool Function(int step, {required bool ask}) turn;

  final AnimationController _offset;

  // The title returns independently. Turning a page moves the strip by
  // one whole cover, but the title must not jump by that distance.
  final AnimationController _words;
  final _beyond = ValueNotifier(0);
  bool _held = false;
  double _caught = 0;
  double _carried = 0;
  double _passed = 0;
  bool _far = false;

  /// The width of the cover, set by the page's header.
  double side = 360;

  /// How far aside the cover is, in pixels.
  Animation<double> get offset => _offset;

  /// How far a wheel under the covers has rolled, in radians.
  double get roll => (_passed - _offset.value) / 58;

  /// How far aside the cover's words follow it, in pixels of the cover.
  double get words => _words.value;

  late final _shift = Animation<double>.fromValueListenable(
    _words,
    transformer: (x) => x * .22,
  );
  late final _opacity = Animation<double>.fromValueListenable(
    _words,
    transformer: (x) =>
        1 - math.min(1, x.abs() / math.max(1, side) * 1.5) * .75,
  );

  // Two quick taps can leave a cover more than one song away on screen.
  // Only change the set of children when crossing a whole cover.
  void _followCovers() {
    final steps = -_offset.value / (side + gap);
    _beyond.value = steps.abs() <= 1
        ? 0
        : steps > 0
        ? steps.ceil()
        : steps.floor();
  }

  void start(DragStartDetails details) {
    _offset.stop();
    _words.stop();
    _caught = _offset.value;
    _carried = _caught;
    if (_caught != 0 && !turn(_caught < 0 ? 1 : -1, ask: true)) {
      // The edge already resisted the first pull.
      _carried *= 4;
    }
    _far = false;
    _held = true;
  }

  void update(DragUpdateDetails details) {
    if (!_held) return;
    _carried += details.delta.dx;
    final blocked = !turn(_carried < 0 ? 1 : -1, ask: true);
    final previous = _offset.value;
    final limit = math.max(_caught.abs(), side + gap);
    _carried = _carried.clamp(-limit, limit);
    _offset.value = blocked ? _carried * 0.25 : _carried;
    _words.value += _offset.value - previous;
    final far = _travel.abs() > side * _farthest;
    if (far == _far) return;
    _far = far;
    if (far) unawaited(HapticFeedback.selectionClick());
  }

  // A spring returning under the finger is not another swipe. Count
  // only the part of the new pull away from the current song.
  double get _travel {
    final x = _offset.value;
    if (x.sign != _caught.sign) return x;
    return x.abs() > _caught.abs() ? x - _caught : 0;
  }

  void end(DragEndDetails details, {required bool still}) {
    if (!_held) return;
    final velocity = details.velocity.pixelsPerSecond.dx;
    final x = _travel;
    _letGo(still: still);
    final flung = velocity.abs() > _fling && velocity.sign == x.sign;
    if (x != 0 && (x.abs() > side * _farthest || flung)) {
      go(x < 0 ? 1 : -1, velocity: velocity, still: still);
      return;
    }
    _release(velocity, still: still);
  }

  void cancel({required bool still}) {
    if (!_held) return;
    _letGo(still: still);
    _release(0, still: still);
  }

  void _letGo({required bool still}) {
    _held = false;
    if (still) {
      _words.value = 0;
    } else if (words != 0) {
      unawaited(
        _words.animateTo(
          0,
          curve: const FlippedCurve(MotionCubic(Curves.easeInCubic)),
          duration: MotionPace.duration(_wordsBack),
        ),
      );
    }
  }

  /// Turns the page by [step]. At the last song the cover only leans.
  void go(int step, {double? velocity, required bool still}) {
    // An arrow key or a second hand may turn the page during a pull.
    if (_held) _letGo(still: still);
    if (!turn(step, ask: false)) {
      _release((velocity ?? 0) - step * 900, still: still);
      return;
    }
    final width = side + gap;
    _passed += step * width;
    final speed = velocity ?? _offset.velocity;
    _offset.value += step * width;
    _release(speed.clamp(-2600.0, 2600.0), still: still);
  }

  void _release(double velocity, {required bool still}) {
    if (still) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(
        MotionPace.spring(_settle),
        _offset.value,
        0,
        velocity,
        snapToEnd: true,
      ),
    );
  }

  void dispose() {
    _held = false;
    _offset.dispose();
    _words.dispose();
    _beyond.dispose();
  }
}

/// Lets a sideways drag anywhere on [child] carry the cover. A computer's
/// mouse selects and clicks instead; touch, a pen and a trackpad still drag.
class SongPullArea extends StatelessWidget {
  const SongPullArea({super.key, required this.pull, required this.child});

  final SongPull pull;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return PlayerDragRegion(
      axis: Axis.horizontal,
      behavior: HitTestBehavior.translucent,
      supportedDevices: isDesktopPlatform
          ? const {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
            }
          : null,
      onStart: pull.start,
      onUpdate: pull.update,
      onEnd: (details) => pull.end(details, still: still),
      onCancel: () => pull.cancel(still: still),
      child: child,
    );
  }
}

/// The cover of the song at [index] with those beside it, moved by [pull].
class SongCovers extends StatelessWidget {
  const SongCovers({
    super.key,
    required this.pull,
    required this.index,
    required this.length,
    required this.side,
    required this.coverAt,
    required this.beside,
  });

  final SongPull pull;
  final int index;
  final int length;
  final double side;

  /// Builds the cover of a song by its place in the row.
  final Widget Function(BuildContext context, int index) coverAt;

  /// Whether the neighbours are there yet.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    pull.side = side;
    Widget cover(int place) {
      final origin = (place - index) * (side + SongPull.gap);
      return RepaintingTranslation(
        key: ValueKey(place),
        direction: AxisDirection.right,
        distance: Animation<double>.fromValueListenable(
          pull.offset,
          transformer: (x) => origin + x,
        ),
        child: RepaintBoundary(child: coverAt(context, place)),
      );
    }

    final nearby = [
      if (beside && index > 0) cover(index - 1),
      cover(index),
      if (beside && index + 1 < length) cover(index + 1),
    ];
    return ClipRect(
      child: ValueListenableBuilder<int>(
        valueListenable: pull._beyond,
        builder: (context, extra, _) => Stack(
          fit: StackFit.expand,
          children: [
            ...nearby,
            if (beside && extra != 0)
              for (final delta in [extra, extra - extra.sign])
                if (delta.abs() > 1 &&
                    index + delta >= 0 &&
                    index + delta < length)
                  cover(index + delta),
          ],
        ),
      ),
    );
  }
}

/// Moves and fades a header's words while its cover is dragged aside.
class PulledWords extends StatelessWidget {
  const PulledWords({super.key, required this.pull, required this.child});

  final SongPull pull;
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintingTranslation(
    direction: AxisDirection.right,
    distance: pull._shift,
    child: FadeTransition(opacity: pull._opacity, child: child),
  );
}

/// The way through a list of songs in the page's bar: the song before, the
/// place in the list and the next song, as one connected group.
class SongPlaceGroup extends StatelessWidget {
  const SongPlaceGroup({
    super.key,
    required this.index,
    required this.length,
    required this.onStep,
  });

  final int index;
  final int length;
  final ValueChanged<int> onStep;

  static const _height = 40.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final fill = FactTile.fill(context);
    const outer = Radius.circular(_height / 2);
    const inner = Radius.circular(6);
    Widget arrow(int step, IconData icon, String label) {
      final enabled = index + step >= 0 && index + step < length;
      return Tooltip(
        message: label,
        child: MergeSemantics(
          child: Semantics(
            button: true,
            enabled: enabled,
            child: ExpressivePressable(
              color: fill,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadiusDirectional.horizontal(
                  start: step < 0 ? outer : inner,
                  end: step < 0 ? inner : outer,
                ).resolve(Directionality.of(context)),
              ),
              pressedShape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(outer),
              ),
              onTap: enabled ? () => onStep(step) : null,
              child: SizedBox(
                width: 44,
                height: _height,
                child: AppIcon(
                  icon,
                  size: 22,
                  color: enabled
                      ? scheme.onSurface
                      : scheme.onSurface.withValues(alpha: 0.38),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        arrow(-1, Icons.chevron_left_rounded, l10n.nowPlayingPreviousTrack),
        Container(
          height: _height,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: const BorderRadius.all(inner),
          ),
          child: RollingWords(
            l10n.songNumberOfTotal('${index + 1}', '$length'),
            maxLines: 1,
            style: SongTextStyles.value(context).copyWith(
              fontSize: 14,
              height: 1.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        arrow(1, Icons.chevron_right_rounded, l10n.nowPlayingNextTrack),
      ],
    );
  }
}
