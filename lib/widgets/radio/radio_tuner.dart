import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show contextMenuOriginOf;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';

/// The stations of [stations] and the [guests] that are not among them, the
/// guests first: what the dial turns through.
List<RadioStation> radioDialOf(
  List<RadioStation> stations,
  List<RadioStation> guests,
) {
  final ids = <String>{};
  final listed = {for (final station in stations) station.id};
  return List.unmodifiable([
    for (final station in guests)
      if (!listed.contains(station.id) && ids.add(station.id)) station,
    for (final station in stations)
      if (ids.add(station.id)) station,
  ]);
}

/// The Radio page's tuner on phones and tablets: one large station logo
/// between its neighbours, its name and what it plays, and a dial under it.
/// Swiping the logos or the dial moves to another station, which tunes in
/// at once while radio already plays; else a tap on the logo starts it.
class RadioTuner extends ConsumerStatefulWidget {
  const RadioTuner({super.key, required this.stations});

  /// The stations on the dial. The one in the player joins them when it is
  /// not among them.
  final List<RadioStation> stations;

  /// Its size on a pane [width] wide, for the loading placeholder too.
  static double logoSize(double width) =>
      (width * 0.5).clamp(150.0, 240.0).roundToDouble();

  @override
  ConsumerState<RadioTuner> createState() => _RadioTunerState();
}

class _RadioTunerState extends ConsumerState<RadioTuner> {
  /// The dial turns round and round from this many stations: fewer would
  /// show one station at both sides.
  static const _loopFrom = 7;

  /// Turns below the first station, enough to never reach the end.
  static const _turnsBefore = 1000;

  /// Stations heard since the page opened that the lists do not hold.
  static const _maxGuests = 6;

  static const _tuneInDelay = Duration(milliseconds: 300);

  List<RadioStation> _dial = const [];
  final _guests = <RadioStation>[];
  PageController? _controller;
  double _fraction = 0;

  /// What stood by the needle, by its distance, as a new list came. The
  /// stations that take other places there fade in.
  Map<int, String>? _before;
  static const _besideReach = 3;

  /// The page nearest the needle.
  final _page = ValueNotifier<int>(0);

  /// A finger, or the spin it left behind, moves the dial.
  bool _turning = false;
  Timer? _tuneIn;

  /// The station this dial asked for last, so its arrival in the player
  /// does not move a dial that went on.
  String? _asked;

  bool get _loops => _dial.length >= _loopFrom;

  @override
  void dispose() {
    _tuneIn?.cancel();
    _controller?.dispose();
    _page.dispose();
    super.dispose();
  }

  RadioStation _stationAt(int page) => _dial[page % _dial.length];

  double get _position {
    final controller = _controller!;
    if (controller.hasClients && controller.position.hasContentDimensions) {
      return controller.page ?? _page.value.toDouble();
    }
    return _page.value.toDouble();
  }

  /// A new controller at [page]; its page view starts there, with no frame
  /// of another station.
  void _startAt(int page) {
    final stale = _controller;
    _page.value = page;
    // Not kept: the stored place would be the page's own scroll offset.
    _controller = PageController(
      initialPage: page,
      keepPage: false,
      viewportFraction: _fraction,
    )..addListener(_follow);
    if (stale != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => stale.dispose());
    }
  }

  void _follow() {
    final page = _position.round();
    if (page == _page.value) return;
    _page.value = page;
    if (_turning) HapticFeedback.selectionClick();
  }

  /// Takes the stations as they are now, keeping the one at the needle.
  void _sync(RadioStation? lead, double fraction) {
    if (lead != null) {
      final known = _guests.indexOf(lead);
      if (known >= 0) {
        _guests[known] = lead;
      } else {
        _guests.insert(0, lead);
        if (_guests.length > _maxGuests) _guests.removeLast();
      }
    }
    final dial = radioDialOf(widget.stations, _guests);
    final sameStations = listEquals(dial, _dial);
    if (sameStations && fraction == _fraction && _controller != null) {
      // Renamed or retagged stations keep their ids and places.
      _dial = dial;
      return;
    }
    // A turning dial takes a new list once it rests.
    if (!sameStations && _turning && _dial.isNotEmpty) return;
    final kept = _dial.isEmpty || _controller == null
        ? lead
        : _stationAt(_page.value);
    _fraction = fraction;
    final before = _controller == null ? null : _beside();
    _dial = dial;
    if (dial.isEmpty) return;
    var index = kept == null ? -1 : dial.indexOf(kept);
    if (index < 0 && lead != null) index = dial.indexOf(lead);
    index = math.max(0, index);
    _startAt(_loops ? _turnsBefore * dial.length + index : index);
    _before = before;
    WidgetsBinding.instance.addPostFrameCallback((_) => _before = null);
  }

  Map<int, String> _beside() {
    final page = _page.value;
    return {
      for (var away = -_besideReach; away <= _besideReach; away++)
        if (_dial.isNotEmpty &&
            (_loops || (page + away >= 0 && page + away < _dial.length)))
          away: _stationAt(page + away).id,
    };
  }

  bool _comesNew(int page) => switch (_before) {
    null => false,
    final before => before[page - _page.value] != _stationAt(page).id,
  };

  /// Moves to [page] as a swipe would, from near it when it is far.
  void _turnTo(int page) {
    final controller = _controller;
    if (controller == null || !controller.hasClients || page == _page.value) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(page);
      return;
    }
    const near = 4;
    final distance = page - _page.value;
    if (distance.abs() > near) {
      controller.jumpToPage(page - near * distance.sign);
    }
    final motion = AppMotion.spatialSlow(
      context,
      const AppMotionSpec(Duration(milliseconds: 350), Curves.easeOutCubic),
    );
    unawaited(
      controller.animateToPage(
        page,
        duration: motion.duration,
        curve: motion.curve,
      ),
    );
  }

  /// Turns the short way round to [station], started somewhere else.
  void _showStation(RadioStation station) {
    final index = _dial.indexOf(station);
    if (index < 0 || _turning) return;
    final page = _page.value;
    var distance = index - page % _dial.length;
    if (_loops) {
      final half = _dial.length ~/ 2;
      if (distance > half) distance -= _dial.length;
      if (distance < -half) distance += _dial.length;
    }
    _turnTo(page + distance);
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _turning = true;
      _tuneIn?.cancel();
    } else if (notification is ScrollEndNotification && _turning) {
      _turning = false;
      _tuneIn?.cancel();
      _tuneIn = Timer(_tuneInDelay, _tuneInHere);
      // A list that arrived meanwhile may wait for its turn.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    return false;
  }

  /// Radio that plays follows the dial.
  void _tuneInHere() {
    if (!mounted || _turning || _dial.isEmpty) return;
    final station = _stationAt(_page.value);
    final current = ref.read(radioCurrentStationIdProvider);
    if (current == null || current == station.id) return;
    if (!ref.read(playbackPlayingProvider) &&
        !ref.read(playbackLoadingProvider)) {
      return;
    }
    _play(station, current: false);
  }

  void _play(RadioStation station, {required bool current}) {
    _tuneIn?.cancel();
    if (!current) _asked = station.id;
    unawaited(
      playOrToggleRadioStation(
        context,
        ref,
        station,
        among: _dial,
        current: current,
      ),
    );
  }

  void _menu(BuildContext logo, RadioStation station) => unawaited(
    showRadioStationMenu(
      context,
      ref,
      station,
      position: contextMenuOriginOf(logo) ?? Offset.zero,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final lead = ref.watch(radioLeadStationProvider);
    ref.listen(radioCurrentStationIdProvider, (_, current) {
      if (current == null) return;
      if (current == _asked) {
        _asked = null;
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(radioCurrentStationIdProvider) != current) {
          return;
        }
        for (final station in _dial) {
          if (station.id == current) return _showStation(station);
        }
      });
    });
    // The two providers settling reads need stay alive while it shows.
    ref.watch(radioCurrentStationIdProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final size = RadioTuner.logoSize(width);
        _sync(lead, (size + 2) / width);
        if (_dial.isEmpty) return const SizedBox.shrink();
        final controller = _controller!;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: size,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: ValueListenableBuilder<int>(
                  valueListenable: _page,
                  builder: (context, page, child) =>
                      _semantics(context, page, child!),
                  child: PageView.builder(
                    key: ObjectKey(controller),
                    controller: controller,
                    pageSnapping: false,
                    physics: const _DialPhysics(),
                    clipBehavior: Clip.none,
                    itemCount: _loops ? null : _dial.length,
                    itemBuilder: (context, page) => _DialLogo(
                      key: ValueKey(page),
                      station: _stationAt(page),
                      size: size,
                      comesNew: _comesNew(page),
                      away: () => (_position - page).abs(),
                      motion: controller,
                      onTap: (current) => page == _page.value
                          ? _play(_stationAt(page), current: current)
                          : _turnBy(page - _page.value),
                      onLongPress: (logo) => _menu(logo, _stationAt(page)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            ValueListenableBuilder<int>(
              valueListenable: _page,
              builder: (context, page, _) => _StationLines(
                station: _stationAt(page),
                // The lines give way to the next station's as it nears.
                slip: () => _position - page,
                motion: controller,
              ),
            ),
            const SizedBox(height: 10),
            _Dial(
              controller: controller,
              position: () => _position,
              size: size + 2,
              onTurnBy: _turnBy,
            ),
          ],
        );
      },
    );
  }

  /// Moves [stations] along the dial and, as a swipe does, tunes in there.
  void _turnBy(int stations) {
    final page = _page.value + stations;
    _turnTo(_loops ? page : page.clamp(0, _dial.length - 1));
    _tuneIn?.cancel();
    _tuneIn = Timer(_tuneInDelay + _tuneInDelay, _tuneInHere);
  }

  /// To a screen reader the tuner is one control that steps through the
  /// stations and plays the one at the needle.
  Widget _semantics(BuildContext context, int page, Widget child) {
    final station = _stationAt(page);
    final last = _dial.length - 1;
    String? name(int page) =>
        _loops || (page >= 0 && page <= last) ? _stationAt(page).name : null;
    final next = name(page + 1);
    final previous = name(page - 1);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: radioStationDetails(context, station),
      value: station.name,
      increasedValue: next,
      decreasedValue: previous,
      onIncrease: next == null ? null : () => _turnBy(1),
      onDecrease: previous == null ? null : () => _turnBy(-1),
      onTap: () => _play(
        station,
        current: ref.read(radioCurrentStationIdProvider) == station.id,
      ),
      onLongPress: () => _menu(context, station),
      child: child,
    );
  }
}

/// A turned dial spins on and comes to rest on a station.
class _DialPhysics extends ScrollPhysics {
  const _DialPhysics({super.parent});

  @override
  _DialPhysics applyTo(ScrollPhysics? ancestor) =>
      _DialPhysics(parent: buildParent(ancestor));

  @override
  bool get allowImplicitScrolling => false;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position is! PageMetrics) {
      return super.createBallisticSimulation(position, velocity);
    }
    // Past an end the platform's own edge brings it back.
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final step = position.viewportDimension * position.viewportFraction;
    final spin = super.createBallisticSimulation(position, velocity);
    final resting = spin == null ? position.pixels : spin.x(double.infinity);
    final here = position.pixels / step;
    var station = ((resting.isFinite ? resting : position.pixels) / step)
        .roundToDouble();
    // A flick moves on by one, however light.
    if (station == here.roundToDouble() &&
        velocity.abs() > minFlingVelocity * 2) {
      station = velocity > 0 ? here.ceilToDouble() : here.floorToDouble();
    }
    final target = (station * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final tolerance = toleranceFor(position);
    if ((target - position.pixels).abs() < tolerance.distance &&
        velocity.abs() < tolerance.velocity) {
      return null;
    }
    // Short of two stations it settles on a spring, past that it coasts.
    if ((target - position.pixels).abs() < step * 2 ||
        (target - position.pixels).sign != velocity.sign) {
      return ScrollSpringSimulation(
        Springs.standardDefaultSpatial,
        position.pixels,
        target,
        velocity,
        tolerance: tolerance,
      );
    }
    return FrictionSimulation.through(
      position.pixels,
      target,
      velocity,
      tolerance.velocity * velocity.sign,
    );
  }
}

/// How a [_DialFollower] shows its child: [dx] pixels aside, scaled about its
/// centre and faded.
typedef _DialPose = ({double opacity, double scale, double dx});

/// Moves, scales and fades its child as [motion] runs, in paint alone. A
/// rebuild inside the tuner's [LayoutBuilder] would lay out and repaint the
/// whole page on every frame of a turn.
class _DialFollower extends SingleChildRenderObjectWidget {
  const _DialFollower({
    required this.motion,
    required this.pose,
    required Widget super.child,
  });

  final Listenable motion;
  final _DialPose Function() pose;

  @override
  _RenderDialFollower createRenderObject(BuildContext context) =>
      _RenderDialFollower(motion, pose);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDialFollower renderObject,
  ) => renderObject
    ..motion = motion
    ..pose = pose;
}

class _RenderDialFollower extends RenderProxyBox {
  _RenderDialFollower(this._motion, this._pose);

  final _fade = LayerHandle<OpacityLayer>();

  Listenable _motion;
  set motion(Listenable value) {
    if (identical(value, _motion)) return;
    if (attached) {
      _motion.removeListener(_follow);
      value.addListener(_follow);
    }
    _motion = value;
  }

  _DialPose Function() _pose;
  set pose(_DialPose Function() value) {
    _pose = value;
    _follow();
  }

  void _follow() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  Matrix4 _transform(_DialPose pose) {
    final centre = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(centre.dx + pose.dx, centre.dy, 0, 1)
      ..scaleByDouble(pose.scale, pose.scale, 1, 1)
      ..translateByDouble(-centre.dx, -centre.dy, 0, 1);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(_follow);
  }

  @override
  void detach() {
    _motion.removeListener(_follow);
    super.detach();
  }

  @override
  void dispose() {
    _fade.layer = null;
    super.dispose();
  }

  // The fade is a layer in every pose.
  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final pose = _pose();
    final alpha = Color.getAlphaFromOpacity(pose.opacity);
    if (child == null || alpha == 0) {
      layer = null;
      _fade.layer = null;
      return;
    }
    void faded(PaintingContext context, Offset offset) => _fade.layer = context
        .pushOpacity(offset, alpha, super.paint, oldLayer: _fade.layer);
    if (pose.scale == 1) {
      layer = null;
      faded(context, offset + Offset(pose.dx, 0));
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform(pose),
      faded,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      hitTestChildren(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _transform(_pose()),
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_transform(_pose()));

  // As [Opacity] does: what is wholly faded is not spoken.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (Color.getAlphaFromOpacity(_pose().opacity) > 0) {
      super.visitChildrenForSemantics(visitor);
    }
  }
}

/// One station of the carousel: whole at the needle, smaller and dimmer
/// beside it.
class _DialLogo extends ConsumerWidget {
  const _DialLogo({
    super.key,
    required this.station,
    required this.size,
    required this.comesNew,
    required this.away,
    required this.motion,
    required this.onTap,
    required this.onLongPress,
  });

  final RadioStation station;
  final double size;

  /// Whether it fades in, on its first build.
  final bool comesNew;

  /// How many stations it stands from the needle.
  final double Function() away;
  final Listenable motion;
  final void Function(bool current) onTap;
  final void Function(BuildContext logo) onLongPress;

  static const _besideScale = 0.55;
  static const _besideOpacity = 0.55;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final radius = BorderRadius.circular(
      size * (context.isMornye ? 0.1 : 0.235),
    );
    final logo = PhonePressable(
      builder: (context, pressed) => ShelfTileInk(
        onHighlightChanged: pressed,
        borderRadius: radius,
        onTap: () => onTap(playback.isCurrent),
        onLongPress: () => onLongPress(context),
        child: RadioStationArtwork(
          station: station,
          size: size,
          borderRadius: radius,
        ),
      ),
    );
    final badge = _PlayBadge(
      playing: playback.isCurrent && playback.isPlaying && !playback.isLoading,
      loading: playback.isCurrent && playback.isLoading,
    );
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    // Only its first build reads where it begins.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: comesNew ? 0 : 1, end: 1),
      duration: fade.duration,
      curve: fade.curve,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
      child: Center(
        child: SizedBox.square(
          dimension: size,
          child: _DialFollower(
            motion: motion,
            pose: () {
              final near = 1 - away().clamp(0.0, 1.0);
              return (
                opacity: _besideOpacity + (1 - _besideOpacity) * near,
                scale: _besideScale + (1 - _besideScale) * near,
                dx: 0,
              );
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(child: logo),
                // Only the station at the needle offers Play.
                PositionedDirectional(
                  end: size * 0.07,
                  bottom: size * 0.07,
                  child: _DialFollower(
                    motion: motion,
                    pose: () => (
                      opacity: (1 - away() * 3).clamp(0.0, 1.0),
                      scale: 1,
                      dx: 0,
                    ),
                    child: RepaintBoundary(child: badge),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Play mark in a logo's corner. It leaves while its station plays: the
/// player's own buttons are on screen then.
class _PlayBadge extends StatelessWidget {
  const _PlayBadge({required this.playing, required this.loading});

  final bool playing;
  final bool loading;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final foreground = mornye ? Colors.white : colors.onPrimaryContainer;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    return IgnorePointer(
      child: AnimatedScale(
        scale: playing ? 0 : 1,
        duration: motion.duration,
        curve: playing ? motion.leaving : motion.curve,
        child: Container(
          width: _size,
          height: _size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: mornye
                ? Colors.black.withValues(alpha: 0.55)
                : colors.primaryContainer,
            borderRadius: BorderRadius.circular(mornye ? _size / 2 : 16),
          ),
          child: loading
              ? AppLoadingIndicator(size: 24, color: foreground)
              : AppIcon.adaptive(
                  // What it turned into, while it leaves.
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: mornye ? 22 : 28,
                  color: foreground,
                ),
        ),
      ),
    );
  }
}

/// The name of the station at the needle with its heart, and under it the
/// song on air or where the station is from.
class _StationLines extends ConsumerWidget {
  const _StationLines({
    required this.station,
    required this.slip,
    required this.motion,
  });

  final RadioStation station;

  /// How far the station is from the needle, -0.5 to 0.5.
  final double Function() slip;
  final Listenable motion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final favorite = ref.watch(
      radioProvider.select((state) => state.isFavorite(station.id)),
    );
    final onAir = playback.isCurrent
        ? ref.watch(radioOnAirTitleProvider)
        : null;
    final lit = playback.isCurrent && (playback.isPlaying || onAir != null);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final line = playback.isCurrent && playback.isLoading
        ? l10n.playerLiveConnecting
        : onAir ?? radioStationDetails(context, station);
    final name = theme.textTheme.headlineSmall?.copyWith(
      fontSize: mornye ? 24 : 26,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: colors.onSurface,
    );
    final detail = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 15,
      height: 1.3,
      color: lit ? colors.primary : colors.onSurfaceVariant,
    );
    final lines = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FittedLine(station.name, style: name!, floor: 19),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (lit) ...[
              NowPlayingIndicator(
                playing: playback.isPlaying,
                color: colors.primary,
                size: 14,
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: detail,
              ),
            ),
          ],
        ),
      ],
    );
    return Container(
      // On a tablet the heart stays by the name.
      constraints: const BoxConstraints(maxWidth: 480),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: _DialFollower(
        motion: motion,
        pose: () {
          final slip = this.slip().clamp(-0.5, 0.5);
          return (
            opacity: 1 - 2 * slip.abs(),
            scale: 1,
            dx: (rtl ? 1 : -1) * slip * 72,
          );
        },
        child: RepaintBoundary(
          child: Row(
            children: [
              // As wide as the heart, so the name stands in the middle.
              const SizedBox(width: 48),
              Expanded(child: lines),
              AppIconButton(
                key: ValueKey('radio-tuner-heart:${station.id}'),
                tooltip: favorite
                    ? l10n.radioRemoveFavorite
                    : l10n.radioAddFavorite,
                isSelected: favorite,
                icon: const AppIcon.adaptive(Icons.favorite_border),
                selectedIcon: const AppIcon.adaptive(Icons.favorite),
                selectedSwap: GlyphSwapKind.love,
                onPressed: () => toggleRadioFavorite(context, ref, station),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One centered line that shrinks to [floor] before it ellipsizes. Its box
/// keeps the full size's height, so nothing under it moves.
class _FittedLine extends StatelessWidget {
  const _FittedLine(this.text, {required this.style, required this.floor});

  final String text;
  final TextStyle style;
  final double floor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      final height = painter.height;
      painter.dispose();
      final size = style.fontSize!;
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: width > constraints.maxWidth
                ? style.copyWith(
                    fontSize: math.max(
                      floor,
                      (size * constraints.maxWidth / width).floorToDouble(),
                    ),
                  )
                : style,
          ),
        ),
      );
    },
  );
}

/// The scale under the tuner with a still needle. It moves with the logos,
/// and a drag on it runs through the stations faster than one on them.
class _Dial extends StatefulWidget {
  const _Dial({
    required this.controller,
    required this.position,
    required this.size,
    required this.onTurnBy,
  });

  final PageController controller;
  final double Function() position;

  /// The distance between two logos.
  final double size;
  final ValueChanged<int> onTurnBy;

  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> {
  Drag? _drag;

  /// How much further the logos move than the finger on the dial.
  double get _gear => widget.size / _DialPainter.stationStep;

  void _start(DragStartDetails details) {
    if (!widget.controller.hasClients) return;
    _drag = widget.controller.position.drag(details, () => _drag = null);
  }

  void _update(DragUpdateDetails details) {
    final delta = details.primaryDelta! * _gear;
    _drag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        globalPosition: details.globalPosition,
        delta: Offset(delta, 0),
        primaryDelta: delta,
      ),
    );
  }

  void _end(DragEndDetails details) {
    final velocity = (details.primaryVelocity ?? 0) * _gear;
    _drag?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(velocity, 0)),
        primaryVelocity: velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          key: const ValueKey('radio-dial'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _start,
          onHorizontalDragUpdate: _update,
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: () => _drag?.cancel(),
          onTapUp: (details) {
            final offset = details.localPosition.dx - constraints.maxWidth / 2;
            final stations = (offset / _DialPainter.stationStep).round();
            if (stations != 0) widget.onTurnBy(rtl ? -stations : stations);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(constraints.maxWidth, _DialPainter.height),
                painter: _DialPainter(
                  motion: widget.controller,
                  position: widget.position,
                  rtl: rtl,
                  tick: colors.outlineVariant,
                  needle: colors.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _drag?.cancel();
    super.dispose();
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.motion,
    required this.position,
    required this.rtl,
    required this.tick,
    required this.needle,
  }) : super(repaint: motion);

  final Listenable motion;
  final double Function() position;
  final bool rtl;
  final Color tick;
  final Color needle;

  static const height = 36.0;
  static const _ticksPerStation = 5;
  static const _tickStep = 8.0;
  static const stationStep = _ticksPerStation * _tickStep;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final turned = position() * _ticksPerStation;
    final reach = (middle / _tickStep).ceil();
    final paint = Paint()
      ..color = tick
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (
      var index = turned.floor() - reach;
      index <= turned.ceil() + reach;
      index++
    ) {
      final along = (index - turned) * _tickStep;
      final x = middle + (rtl ? -along : along);
      final tall = index % _ticksPerStation == 0;
      canvas.drawLine(
        Offset(x, size.height - 1),
        Offset(x, size.height - (tall ? 21 : 11)),
        paint,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(middle - 2.5, 0, middle + 2.5, size.height),
        const Radius.circular(2.5),
      ),
      Paint()..color = needle,
    );
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) =>
      oldDelegate.motion != motion ||
      oldDelegate.rtl != rtl ||
      oldDelegate.tick != tick ||
      oldDelegate.needle != needle;
}

/// The tuner's place while the stations load.
class RadioTunerSkeleton extends StatelessWidget {
  const RadioTunerSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = RadioTuner.logoSize(constraints.maxWidth);
      return ShimmerLoading(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SkeletonBox(
                width: size,
                height: size,
                borderRadius: size * (context.isMornye ? 0.1 : 0.235),
              ),
              const SizedBox(height: 20),
              const SkeletonBox(width: 180, height: 24, borderRadius: 8),
              const SizedBox(height: 12),
              const SkeletonBox(width: 120, height: 14, borderRadius: 6),
              const SizedBox(height: 60),
            ],
          ),
        ),
      );
    },
  );
}
