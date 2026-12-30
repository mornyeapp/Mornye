import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/swipe_glyph.dart';
import 'package:mornye/widgets/swipe_progress_haptic.dart';

/// What a sideways swipe on a song row queues.
///
/// The swipe toward the end of the row (rightward in a left-to-right layout)
/// plays the song next and the swipe toward its start adds it to the end of
/// the queue, in both styles.
class QueueSwipeActions {
  const QueueSwipeActions(this.enqueue, {this.addToQueue = true});

  /// Queues the row's song next ([playNext]) or last. Resolves false when
  /// it found nothing to queue, so no confirmation shows.
  final Future<bool> Function({required bool playNext}) enqueue;

  /// False offers only the swipe toward the end (play next) and leaves the
  /// swipe toward the start to what encloses the row, such as the play
  /// queue's swipe to remove.
  final bool addToQueue;
}

/// Phones and tablets offer the swipe and its setting. Desktop and Android
/// TV keep their pointer and remote menus only.
bool get queueSwipeOffered => !isDesktopPlatform && !isAndroidTv;

/// Shared derived provider for whether song rows accept the queue swipe, so
/// scrolling row consumers share one subscription to [settingsProvider]
/// instead of registering a fresh selector closure per row.
final queueSwipeEnabledProvider = Provider<bool>(
  (ref) =>
      queueSwipeOffered &&
      ref.watch(settingsProvider.select((s) => s.swipeToQueue)) &&
      ref.watch(playerUiEnabledProvider),
);

/// Shared derived provider for whether play-queue rows accept the play-next
/// swipe.
final queueEntrySwipeEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(queueSwipeEnabledProvider) &&
      ref.watch(activeRemotePlaybackProvider) == null,
);

/// Whether song rows take the queue swipe: where it is offered, with the
/// setting on, while the menus offer Play next and Add to queue.
bool queueSwipeEnabled(WidgetRef ref) => ref.watch(queueSwipeEnabledProvider);

/// The swipe for a library song, running the menus' own queue actions.
QueueSwipeActions? libraryItemQueueSwipe(
  WidgetRef ref,
  UnifiedLibraryItem item,
) => resolvedLibraryItemQueueSwipe(ref, () async => item);

/// The swipe for a library song that a row resolves on demand, such as a
/// search result. Nothing queues when [resolve] finds no song.
QueueSwipeActions? resolvedLibraryItemQueueSwipe(
  WidgetRef ref,
  Future<UnifiedLibraryItem?> Function() resolve,
) {
  if (!queueSwipeEnabled(ref)) return null;
  final controller = ref.read(musicPlayerControllerProvider);
  return QueueSwipeActions(({required playNext}) async {
    final item = await resolve();
    if (item == null) return false;
    await controller.enqueueLibraryItems([item], playNext: playNext);
    return true;
  });
}

/// Whether the play queue's rows take the swipe to play a copy next: as
/// song rows do ([queueSwipeEnabled]), while this device plays the queue.
bool queueEntrySwipeEnabled(WidgetRef ref) =>
    ref.watch(queueEntrySwipeEnabledProvider);

/// The swipe for [item], an entry of the play queue: toward the end of the
/// row it queues a copy of the song right after the playing one, leaving
/// the entry in place. The swipe toward the start stays the queue's swipe
/// to remove.
QueueSwipeActions queueEntrySwipe(
  MusicPlayerController controller,
  MediaItem item,
) => QueueSwipeActions(
  ({required playNext}) => controller.playQueuedItemNext(item),
  addToQueue: false,
);

/// The swipe for a row whose files resolve on demand, such as a playlist
/// song matched to a download or a local file.
QueueSwipeActions? mediaQueueSwipe(
  WidgetRef ref,
  Future<List<PlayableMedia>> Function() resolve,
) {
  if (!queueSwipeEnabled(ref)) return null;
  final controller = ref.read(musicPlayerControllerProvider);
  return QueueSwipeActions(({required playNext}) async {
    final media = await resolve();
    if (media.isEmpty) return false;
    await controller.enqueueMedia(media, playNext: playNext);
    return true;
  });
}

/// A pager whose pages list song rows that swipe to the queue.
///
/// A row keeps the first half of a pull. Where a page lies that way, a pull
/// past [QueueSwipe.pageDistance] lets the row go and carries the page along,
/// and a flick turns the page at once.
class QueueSwipePager extends InheritedWidget {
  const QueueSwipePager({
    super.key,
    required this.controller,
    required super.child,
  });

  /// The controller of the pager in [child].
  final PageController controller;

  static PageController? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<QueueSwipePager>()?.controller;

  // Rows read it when a finger moves; none is built from it.
  @override
  bool updateShouldNotify(QueueSwipePager oldWidget) => false;
}

/// A partial sideways swipe on a song row that plays the song next or adds
/// it to the queue, then springs back; the row is never removed.
///
/// The row slides over a strip that names the action. Letting go past
/// [commitDistance], or flinging past half of it, runs the action and
/// confirms it with a snackbar. Soft ticks grow on the way and a strong
/// pulse marks the point where letting go would commit
/// ([SwipeProgressHaptic]). The drag must be clearly sideways, so vertical
/// scrolling keeps every diagonal drag, and touches that start at a screen
/// edge stay with the system and the iOS back swipe. Rows inside a sideways
/// scroller the user can drag (a carousel, a pager) skip the swipe so it
/// never fights the page swipe; in a [QueueSwipePager] the two share the
/// finger. A [QueueSwipeSemantics] inside the row offers both actions to
/// screen readers; the row's menus keep them reachable without a swipe.
class QueueSwipe extends StatefulWidget {
  const QueueSwipe({
    super.key,
    required this.actions,
    required this.child,
    this.enabled = true,
    this.margin = EdgeInsets.zero,
    this.borderRadius = BorderRadius.zero,
  });

  /// Null leaves the row without the swipe.
  final QueueSwipeActions? actions;

  /// Turns the swipe off (selection mode) without rebuilding [child].
  final bool enabled;

  /// The row's outer margin, which the Material strip stays inside.
  final EdgeInsetsGeometry margin;

  /// The row's corners, which the Material strip takes.
  final BorderRadius borderRadius;

  final Widget child;

  /// Travel that commits a swipe on a row [width] wide.
  static double commitDistance(double width) =>
      (width * 0.25).clamp(72.0, 128.0);

  /// Width at each screen edge where a touch never starts the swipe.
  static const edgeExclusion = 24.0;

  /// Release speed that commits a swipe past half of [commitDistance].
  static const flingVelocity = 700.0;

  /// Travel after which a pull belongs to the pager around the row: half a
  /// phone's width, where a page let go of would turn too.
  static double pageDistance(double width) => commitDistance(width) * 2;

  /// Release speed of a flick, which turns the page however short it was.
  static const pageVelocity = 900.0;

  @override
  State<QueueSwipe> createState() => _QueueSwipeState();
}

class _QueueSwipeState extends State<QueueSwipe>
    with SingleTickerProviderStateMixin {
  /// Critically damped, so the row never passes its rest position and
  /// flashes the other action. Mornye returns on its standard spring, which
  /// has no bounce either.
  static final _returnSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: Springs.expressiveFastSpatial.stiffness,
    ratio: 1,
  );

  // A vertical scroll mounts many rows without ever swiping them. Only a
  // winning horizontal drag needs a ticker and a haptic clock.
  AnimationController? _offset;
  int _side = 0;
  bool _armed = false;
  late final _haptic = SwipeProgressHaptic();
  static const _resistance = 0.3;
  // An action left exposed by a returning row is not a fresh swipe.
  double _caughtSide = 0;
  double _drag = 0;
  double _width = 0;
  bool? _insidePager;

  /// Whether the pull went on to the next page. [_page] is the pager's own
  /// drag meanwhile, null once something else moved the pager.
  bool _turning = false;
  Drag? _page;

  /// Where the row was when the pager took over, and how far the pager has
  /// come since.
  double _leftAt = 0;
  double _turned = 0;

  /// The finger's speed over its last few moves.
  double _speed = 0;
  Duration? _movedAt;

  /// Runs out once a fast finger holds still, which sends no more moves.
  Timer? _stopping;

  /// Least speed that sends a page on or back, whatever its position.
  static const _turnVelocity = 60.0;

  bool get _active =>
      widget.enabled && widget.actions != null && !(_insidePager ?? false);

  double get _threshold => QueueSwipe.commitDistance(_width);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _insidePager ??= _insideSidewaysScroller(context);
  }

  @override
  void didUpdateWidget(QueueSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_active && (_drag != 0 || (_offset?.value ?? 0) != 0)) _reset();
  }

  @override
  void dispose() {
    _stopping?.cancel();
    // A row gone from under the finger must not leave the page half turned.
    if (_page != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _page?.cancel());
    }
    _offset?.dispose();
    super.dispose();
  }

  /// A row inside a horizontal scroller that the user can drag: its page
  /// swipe wins, unless it is the [QueueSwipePager]'s. Ancestors do not
  /// change while the row is mounted.
  static bool _insideSidewaysScroller(BuildContext context) {
    final pager = QueueSwipePager._of(context);
    var found = false;
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is Scrollable &&
          axisDirectionToAxis(widget.axisDirection) == Axis.horizontal &&
          _userScrollable(widget.physics)) {
        found = pager == null || widget.controller != pager;
        return false;
      }
      return true;
    });
    return found;
  }

  static bool _userScrollable(ScrollPhysics? physics) {
    for (var p = physics; p != null; p = p.parent) {
      if (p is NeverScrollableScrollPhysics) return false;
    }
    return true;
  }

  bool _allowStart(Offset position) {
    // Read without registering a permanent MediaQuery dependency from an
    // imperative gesture callback.
    final media = context.getInheritedWidgetOfExactType<MediaQuery>()?.data;
    if (media == null) return true;
    final left = math.max(
      QueueSwipe.edgeExclusion,
      math.max(media.systemGestureInsets.left, media.padding.left),
    );
    final right = math.max(
      QueueSwipe.edgeExclusion,
      math.max(media.systemGestureInsets.right, media.padding.right),
    );
    // The pointer is in window pixels, the insets and width in layout units.
    final x = AdaptiveUiScale.fromWindow(context, position).dx;
    return x >= left && x <= media.size.width - right;
  }

  /// Whether a drag of [drag] logical pixels (positive is rightward) plays
  /// next: the swipe toward the end of the row.
  bool _playsNext(double drag) =>
      Directionality.of(context) == TextDirection.rtl ? drag < 0 : drag > 0;

  /// Whether a drag of [drag] runs one of the row's actions. Without
  /// [QueueSwipeActions.addToQueue] the swipe toward the start is not ours.
  bool _offers(double drag) =>
      (widget.actions?.addToQueue ?? true) || _playsNext(drag);

  /// The row follows the finger up to the threshold and with resistance
  /// beyond, never further than half its width.
  double _visualOffset(double drag) {
    final threshold = _threshold;
    final distance = drag.abs();
    final travel = distance <= threshold
        ? distance
        : threshold + (distance - threshold) * _resistance;
    return drag.sign * math.min(travel, _width / 2);
  }

  /// The pager around the row, when it has another page the way a pull of
  /// [drag] goes.
  ScrollPosition? _pageBeyond(double drag) {
    final controller = QueueSwipePager._of(context);
    if (drag == 0 || controller == null || controller.positions.length != 1) {
      return null;
    }
    final position = controller.position;
    if (!position.hasContentDimensions) return null;
    final back = (drag > 0) == (position.axisDirection == AxisDirection.right);
    return (back ? position.extentBefore : position.extentAfter) > 1
        ? position
        : null;
  }

  /// Whether letting go now would turn the page rather than run the action.
  bool get _flicking =>
      _speed >= QueueSwipe.pageVelocity && _pageBeyond(_drag) != null;

  void _measureSpeed(DragUpdateDetails details) {
    final now = details.sourceTimeStamp;
    final before = _movedAt;
    _movedAt = now;
    if (now == null || before == null || now <= before) return;
    final seconds =
        (now - before).inMicroseconds / Duration.microsecondsPerSecond;
    final speed = (details.primaryDelta ?? 0).abs() / seconds;
    _speed += (speed - _speed) * 0.4;
  }

  void _onStart(DragStartDetails details) {
    if (_offset == null) {
      setState(
        () => _offset = AnimationController.unbounded(vsync: this)
          ..addListener(_turnPage)
          ..addListener(_syncStrip),
      );
    }
    final controller = _offset!..stop();
    _width = context.size?.width ?? 0;
    // Undo the resistance once. Applying it to the displayed offset again
    // would jump toward rest on the first move after catching the spring.
    final offset = controller.value;
    final excess = offset.abs() - _threshold;
    _caughtSide = excess >= 0 ? offset.sign : 0;
    _drag = excess > 0
        ? offset.sign * (_threshold + excess / _resistance)
        : offset;
    _speed = 0;
    _movedAt = details.sourceTimeStamp;
  }

  void _onUpdate(DragUpdateDetails details) {
    _drag += details.primaryDelta ?? 0;
    if (_turning) {
      // The page stays on the side it was pulled to.
      if (_drag.sign == -_leftAt.sign) _drag = 0;
      _turnPage();
      return;
    }
    // Dragging back past the start stops there rather than turning into
    // a swipe the row does not offer.
    if (_drag != 0 && !_offers(_drag)) _drag = 0;
    _measureSpeed(details);
    if (_drag * _caughtSide < _threshold) _caughtSide = 0;
    _offset!.value = _visualOffset(_drag);
    if (_caughtSide != 0) return;
    if (_drag.abs() >= QueueSwipe.pageDistance(_width)) {
      if (_pageBeyond(_drag) case final position?) {
        _haptic.letGo();
        _handOver(position);
        return;
      }
    }
    _stopping?.cancel();
    if (!_flicking) {
      _haptic.update(_drag / _threshold);
      return;
    }
    // A flick runs no action, so it announces none until the finger stops.
    _stopping = Timer(const Duration(milliseconds: 50), () {
      _speed = 0;
      _syncStrip();
      _haptic.update(_drag / _threshold);
    });
  }

  // Movement itself only updates the translation, clip and glyph. Rebuild
  // when another action comes into view or its colour changes.
  void _syncStrip() {
    final side = _offset!.value.sign.toInt();
    final armed =
        !_turning &&
        _caughtSide == 0 &&
        _drag.abs() >= _threshold &&
        !_flicking;
    if (side == _side && armed == _armed) return;
    setState(() {
      _side = side;
      _armed = armed;
    });
  }

  /// Lets the row go and gives the pull to the pager at [position].
  void _handOver(ScrollPosition position) {
    _stopping?.cancel();
    _turning = true;
    _leftAt = _offset!.value;
    _turned = 0;
    _page = position.drag(DragStartDetails(), () => _page = null);
    _springBack();
  }

  /// Brings the page to the finger as the row goes back, so the row held
  /// moves on without a jump while its neighbours join it.
  void _turnPage() {
    final page = _page;
    if (page == null) return;
    final free = _leftAt == 0
        ? 1.0
        : (1 - _offset!.value / _leftAt).clamp(0.0, 1.0);
    _movePage(page, _drag * free - _turned);
  }

  void _movePage(Drag page, double step) {
    if (step == 0) return;
    _turned += step;
    page.update(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: Offset(step, 0),
        primaryDelta: step,
      ),
    );
  }

  /// Lets the page go at [velocity]: on to the next one, or back when the
  /// finger returned.
  void _letPageGo(double velocity) {
    final page = _page;
    final side = _leftAt.sign;
    final toward = velocity * side;
    final far = _drag.abs() >= QueueSwipe.pageDistance(_width) * 0.8;
    final onward = toward >= _turnVelocity || (far && toward > -_turnVelocity);
    _turning = false;
    _drag = 0;
    if (page == null) return;
    // From exactly on a page, the pager would round a turn back to it.
    if (onward && _turned.abs() < 1) _movePage(page, side - _turned);
    final speed =
        side *
        (onward ? math.max(toward, _turnVelocity) : math.min(toward, 0.0));
    page.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(speed, 0)),
        primaryVelocity: speed,
      ),
    );
    _page = null;
  }

  void _onEnd(DragEndDetails details) {
    final drag = _drag;
    final velocity = details.primaryVelocity ?? 0;
    if (_caughtSide != 0) {
      _settle(_rowVelocity(drag, velocity));
      return;
    }
    if (_turning) {
      _letPageGo(velocity);
      return;
    }
    // A flick too short for the row's action turns the page as well.
    final flick = drag.abs() < _threshold / 2
        ? QueueSwipe.flingVelocity
        : QueueSwipe.pageVelocity;
    if (velocity.abs() >= flick && velocity.sign == drag.sign) {
      if (_pageBeyond(drag) case final position?) {
        _haptic.reset();
        _handOver(position);
        _letPageGo(velocity);
        return;
      }
    }
    final commit =
        drag.abs() >= _threshold ||
        (velocity.abs() >= QueueSwipe.flingVelocity &&
            velocity.sign == drag.sign &&
            drag.abs() >= _threshold / 2);
    _settle(_rowVelocity(drag, velocity));
    if (commit && drag != 0) _run(playNext: _playsNext(drag));
  }

  /// How fast the row moves for a finger moving at [velocity] at [drag]:
  /// one to one up to the threshold, with the resistance beyond it, and not
  /// at all against its stop.
  double _rowVelocity(double drag, double velocity) {
    final distance = drag.abs();
    if (distance <= _threshold) return velocity;
    return _visualOffset(drag).abs() < _width / 2 ? velocity * _resistance : 0;
  }

  void _cancel() {
    if (_turning) {
      // Return even after passing the halfway point. A cancelled pointer
      // carries no intention to turn the page.
      if (_turned == 0) {
        _page?.cancel();
        _page = null;
      }
      _letPageGo(-_leftAt.sign * _turnVelocity);
    } else {
      _settle();
    }
  }

  /// Returns the row to rest from the [velocity] it had when the finger let
  /// go, in pixels a second. A flick back toward rest is capped where the
  /// critically damped spring would carry the row past it.
  void _settle([double velocity = 0]) {
    _stopping?.cancel();
    // Losing the gesture arena to the list also calls onCancel. Leave a
    // previous swipe's return spring alone when that happens.
    final controller = _offset;
    if (controller == null || controller.isAnimating || !mounted) return;
    _haptic.reset();
    _caughtSide = 0;
    _drag = 0;
    _syncStrip();
    _springBack(velocity);
  }

  void _springBack([double velocity = 0]) {
    final controller = _offset!;
    final offset = controller.value;
    if (offset == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 0;
      return;
    }
    final spring = context.isMornye
        ? MornyeMotion.standardSpring
        : MotionPace.spring(_returnSpring);
    final limit = math.sqrt(spring.stiffness / spring.mass) * offset.abs();
    final start = velocity.sign == offset.sign
        ? velocity
        : velocity.clamp(-limit, limit);
    // The spring stops within half a pixel; land exactly on rest unless a
    // new drag took the row over.
    controller
        .animateWith(
          SpringSimulation(
            spring,
            offset,
            0,
            start,
            tolerance: const Tolerance(distance: 0.5, velocity: 10),
          ),
        )
        .then((_) {
          if (mounted && (_drag == 0 || _turning)) controller.value = 0;
        });
  }

  void _reset() {
    _stopping?.cancel();
    _haptic.reset();
    if (_turning) _cancel();
    _caughtSide = 0;
    _drag = 0;
    _offset?.value = 0;
  }

  Future<void> _run({required bool playNext}) async {
    final actions = widget.actions;
    if (actions == null) return;
    try {
      final queued = await actions.enqueue(playNext: playNext);
      if (!queued || !mounted) return;
      showAppSnackBar(
        context,
        content: Text(
          playNext
              ? context.l10n.snackbarPlayingNext
              : context.l10n.snackbarAddedToQueueGeneric,
        ),
      );
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final paged = active && QueueSwipePager._of(context) != null;
    return _QueueSwipeScope(
      run: active ? _run : null,
      addToQueue: widget.actions?.addToQueue ?? true,
      child: RawGestureDetector(
        gestures: active
            ? {
                SidewaysDragRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      SidewaysDragRecognizer
                    >(
                      () => SidewaysDragRecognizer(debugOwner: this),
                      (recognizer) => recognizer
                        // The pager takes any drag wider than tall after the
                        // device's own slop (8 on Android). On a row those
                        // begin as the row's swipe, never as a page.
                        ..slope = paged ? 1 : 2
                        ..gestureSettings = paged
                            ? MediaQuery.maybeGestureSettingsOf(context)
                            : null
                        ..allowStart = _allowStart
                        ..allowTravel = _offers
                        ..onStart = _onStart
                        ..onUpdate = _onUpdate
                        ..onEnd = (details) {
                          if (recognizer._cancelled) {
                            _cancel();
                          } else {
                            _onEnd(details);
                          }
                        }
                        ..onCancel = _cancel,
                    ),
              }
            : const {},
        child: Stack(
          children: [
            if (_side != 0)
              Positioned.fill(child: ExcludeSemantics(child: _strip(context))),
            RepaintingTranslation(
              direction: AxisDirection.right,
              distance: _offset,
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }

  /// The strip the row uncovers: it fills the gap between the row's edge
  /// and where the row now starts, and names the action.
  Widget _strip(BuildContext context) {
    final playNext = _playsNext(_side.toDouble());
    final reached = _armed;
    final fromLeft = _side > 0;
    final label = playNext
        ? context.l10n.trackPlayNext
        : context.l10n.trackAddToQueue;
    final icon = playNext ? Icons.playlist_play : Icons.queue_music;
    final align = fromLeft ? Alignment.centerLeft : Alignment.centerRight;

    if (context.isMornye) {
      // Mornye follows the iOS row actions: a full-height system colour
      // with a white symbol over its title.
      final color = CupertinoDynamicColor.resolve(
        playNext ? CupertinoColors.systemIndigo : CupertinoColors.systemOrange,
        context,
      );
      return ClipRRect(
        clipBehavior: Clip.hardEdge,
        clipper: _StripClip(_offset!, BorderRadius.zero),
        child: ColoredBox(
          color: color,
          child: OverflowBox(
            minWidth: 0,
            maxWidth: double.infinity,
            alignment: align,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIcon.adaptive(icon, color: CupertinoColors.white),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Material: a tonal strip in the row's own shape, inside its margin.
    // With expressive motion the icon grows with the swipe and the fill
    // deepens once letting go would commit.
    final colorScheme = Theme.of(context).colorScheme;
    final expressive = materialExpressiveEnabled(context);
    final fill = playNext
        ? (reached ? colorScheme.primary : colorScheme.primaryContainer)
        : (reached ? colorScheme.tertiary : colorScheme.tertiaryContainer);
    final onFill = playNext
        ? (reached ? colorScheme.onPrimary : colorScheme.onPrimaryContainer)
        : (reached ? colorScheme.onTertiary : colorScheme.onTertiaryContainer);
    final scale = expressive
        ? SwipeGlyph.growth(_offset!, _threshold)
        : kAlwaysCompleteAnimation;
    // The fill deepens on the fast effects spring.
    final deepen = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Padding(
      padding: widget.margin,
      child: ClipRRect(
        clipper: _StripClip(_offset!, widget.borderRadius),
        child: AnimatedContainer(
          duration: deepen.duration,
          curve: deepen.curve,
          color: fill,
          child: OverflowBox(
            minWidth: 0,
            maxWidth: double.infinity,
            alignment: align,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwipeGlyph(
                    scale: scale,
                    armed: reached,
                    child: AppIcon(icon, color: onFill),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(
                      context,
                    ).textTheme.labelLarge?.copyWith(color: onFill),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StripClip extends CustomClipper<RRect> {
  _StripClip(this.offset, this.corners) : super(reclip: offset);

  final Animation<double> offset;
  final BorderRadius corners;

  @override
  RRect getClip(Size size) {
    final distance = offset.value;
    final width = math.min(size.width, distance.abs());
    final left = distance > 0 ? 0.0 : size.width - width;
    return corners.toRRect(Rect.fromLTWH(left, 0, width, size.height));
  }

  @override
  bool shouldReclip(_StripClip oldClipper) =>
      oldClipper.offset != offset || oldClipper.corners != corners;
}

class _QueueSwipeScope extends InheritedWidget {
  const _QueueSwipeScope({
    required this.run,
    required this.addToQueue,
    required super.child,
  });

  /// Runs an action with the swipe's confirmation; null while inactive.
  final Future<void> Function({required bool playNext})? run;

  /// See [QueueSwipeActions.addToQueue].
  final bool addToQueue;

  @override
  bool updateShouldNotify(_QueueSwipeScope oldWidget) =>
      (run == null) != (oldWidget.run == null) ||
      addToQueue != oldWidget.addToQueue;
}

/// Offers the enclosing [QueueSwipe]'s actions to screen readers as custom
/// actions. Place it inside the row's own semantics node (inside its card,
/// filling it), so the actions join the row rather than the list around it.
class QueueSwipeSemantics extends StatelessWidget {
  const QueueSwipeSemantics({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_QueueSwipeScope>();
    final run = scope?.run;
    final l10n = context.l10n;
    return Semantics(
      customSemanticsActions: run == null
          ? null
          : {
              CustomSemanticsAction(label: l10n.trackPlayNext): () =>
                  run(playNext: true),
              if (scope!.addToQueue)
                CustomSemanticsAction(label: l10n.trackAddToQueue): () =>
                    run(playNext: false),
            },
      child: const SizedBox.expand(),
    );
  }
}

/// A horizontal drag that only wins a clearly sideways movement (at least
/// [slope] times as wide as it is tall) and ignores touches that start where
/// [allowStart] says no. Mice and trackpads never start it.
class SidewaysDragRecognizer extends HorizontalDragGestureRecognizer {
  SidewaysDragRecognizer({super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      );

  double slope = 2;

  bool Function(Offset position)? allowStart;

  /// Whether a sideways travel of this many logical pixels (positive is
  /// rightward) is a swipe to win; one it refuses goes to what encloses
  /// the row.
  bool Function(double dx)? allowTravel;
  final _origins = <int, Offset>{};
  Offset _travel = Offset.zero;
  bool _cancelled = false;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      (allowStart?.call(event.position) ?? true) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _origins[event.pointer] = event.position;
    _travel = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    // Once accepted, Flutter reports even a cancelled pointer as onEnd.
    _cancelled = event is PointerCancelEvent;
    if (event is PointerMoveEvent) {
      if (_origins[event.pointer] case final origin?) {
        _travel = event.position - origin;
      }
    }
    super.handleEvent(event);
  }

  @override
  void stopTrackingPointer(int pointer) {
    // When a vertical scroll wins, the row stops receiving pointer events
    // before the finger lifts.
    _origins.remove(pointer);
    super.stopTrackingPointer(pointer);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      ) &&
      _travel.dx.abs() >= _travel.dy.abs() * slope &&
      (allowTravel?.call(_travel.dx) ?? true);
}
