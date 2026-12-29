import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';

/// Where [key]'s box is on the screen.
Rect? globalRectOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

/// The songs about to be put in a pocket, held where a menu shows its cover:
/// a small fan, the first song in front.
class PocketHand extends StatelessWidget {
  const PocketHand({super.key, required this.songs, required this.gives});

  final List<Track> songs;

  /// See [HandGive].
  final Listenable gives;

  static const double size = 48;
  static const most = 5;

  static double widthOf(int songs) =>
      size * (1 + _step * (math.min(songs, most) - 1));

  static const _step = .155;

  /// Where the cover at [index] of [count] is while the hand is at [hand],
  /// and how far it is turned, in degrees.
  static (Rect, double) place(Rect hand, int index, int count) {
    final shown = math.min(count, most);
    final off = math.min(index, shown - 1) - (shown - 1) / 2;
    final side = hand.height;
    return (
      Rect.fromCenter(
        center: hand.center.translate(
          off * side * _step,
          off.abs() * side * .02,
        ),
        width: side,
        height: side,
      ),
      shown > 1 ? off * 5 : 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = math.min(songs.length, most);
    final hand = Rect.fromLTWH(0, 0, widthOf(count), size);
    return ExcludeSemantics(
      child: HandGive(
        gives: gives,
        child: SizedBox.fromSize(
          size: hand.size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = count - 1; i >= 0; i--)
                if (place(hand, i, count) case (final rect, final turn))
                  Positioned.fromRect(
                    rect: rect,
                    child: Transform.rotate(
                      angle: turn * math.pi / 180,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(size * 16 / 84),
                          boxShadow: count > 1
                              ? const [
                                  BoxShadow(
                                    color: Color(0x33000000),
                                    blurRadius: 4,
                                  ),
                                ]
                              : null,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(size * 16 / 84),
                          child: PocketSongCover(
                            song: songs[i],
                            side: flyingCoverSide,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets [child] give a little each time a cover leaves it or comes back,
/// which [gives] tells.
class HandGive extends StatefulWidget {
  const HandGive({super.key, required this.gives, required this.child});

  final Listenable gives;
  final Widget child;

  @override
  State<HandGive> createState() => _HandGiveState();
}

class _HandGiveState extends State<HandGive>
    with SingleTickerProviderStateMixin {
  late final _give = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void initState() {
    super.initState();
    widget.gives.addListener(_run);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_give.isAnimating &&
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _give.value = 1;
    }
  }

  @override
  void didUpdateWidget(HandGive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.gives, widget.gives)) return;
    oldWidget.gives.removeListener(_run);
    widget.gives.addListener(_run);
  }

  @override
  void dispose() {
    widget.gives.removeListener(_run);
    _give.dispose();
    super.dispose();
  }

  void _run() {
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) return;
    _give.value = .9;
    _give.animateWith(
      SpringSimulation(
        MotionPace.spring(
          SpringDescription.withDampingRatio(
            mass: 1,
            stiffness: 380,
            ratio: .5,
          ),
        ),
        .9,
        1,
        0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _give, child: widget.child);
}

/// The covers on their way between the hand and the pockets, over everything
/// on the screen.
class PocketFlights extends StatefulWidget {
  const PocketFlights({super.key, required this.child});

  final Widget child;

  @override
  State<PocketFlights> createState() => PocketFlightsState();
}

class _Flight {
  _Flight({
    required this.song,
    required this.from,
    required this.turn,
    required this.to,
    required this.motion,
    required this.wait,
    required this.length,
    required this.onLanded,
  });

  final Track song;
  final Rect from;
  final double turn;

  /// Read on every frame: a pocket moves as its page scrolls.
  final Rect? Function() to;

  /// The pocket it goes into; null for one that goes back to the hand.
  final PocketMotion? motion;
  double wait;
  final double length;
  final VoidCallback onLanded;

  double time = 0;
  Offset? centre;
  Offset velocity = Offset.zero;
  double side = 0;
  double angle = 0;
  double opacity = 1;

  late final Widget cover = PocketSongCover(song: song, side: flyingCoverSide);
}

class PocketFlightsState extends State<PocketFlights>
    with SingleTickerProviderStateMixin {
  final _above = OverlayPortalController();
  final _sky = GlobalKey();
  final _frame = ValueNotifier(0);
  final _flights = <_Flight>[];
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        MaterialMotionScope.allows(context, MaterialMotionTier.high) &&
        TickerMode.valuesOf(context).enabled;
    if (_enabled || _flights.isEmpty) return;
    // Landing also updates the count and releases the pocket for the next
    // tap. Finish even if the overlay has lost its ticker in mid-flight.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _enabled || _flights.isEmpty) return;
      _ticker.stop();
      _above.hide();
      final pending = _flights.toList();
      _flights.clear();
      for (final flight in pending) {
        flight.motion?.land(flight.song);
        flight.onLanded();
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// Sends the cover of [song] from [from] on the screen into the pocket at
  /// [to], which it falls into; [onLanded] runs as it does.
  void intoPocket(
    Track song, {
    required Rect? from,
    double turn = 0,
    required Rect? Function() to,
    required PocketMotion motion,
    double wait = 0,
    required VoidCallback onLanded,
  }) => _launch(song, from, turn, to, motion, wait, onLanded);

  /// Sends it back to the hand at [to], where it fades into the cover there.
  void toHand(
    Track song, {
    required Rect? from,
    double turn = 0,
    required Rect? Function() to,
    required VoidCallback onLanded,
  }) => _launch(song, from, turn, to, null, 0, onLanded);

  void _launch(
    Track song,
    Rect? from,
    double turn,
    Rect? Function() to,
    PocketMotion? motion,
    double wait,
    VoidCallback onLanded,
  ) {
    final target = _enabled && from != null ? to() : null;
    if (from == null || target == null) {
      motion?.land(song);
      onLanded();
      return;
    }
    _flights.add(
      _Flight(
        song: song,
        from: from,
        turn: turn,
        to: to,
        motion: motion,
        wait: wait,
        length: .3 + (target.center - from.center).distance / 3400,
        onLanded: onLanded,
      ),
    );
    _above.show();
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final seconds =
        math.min((elapsed - _last).inMicroseconds / 1e6, 0.05) /
        MotionPace.timeScale;
    _last = elapsed;
    for (final flight in [..._flights]) {
      if (flight.wait > 0) {
        flight.wait -= seconds;
        if (flight.wait > 0) continue;
      }
      flight.time += seconds;
      if (!_move(flight, seconds)) {
        _flights.remove(flight);
        flight.onLanded();
      }
    }
    if (_flights.isEmpty) {
      _ticker.stop();
      _above.hide();
    }
    _frame.value++;
  }

  /// Moves [flight] along its arc; false once it has arrived.
  bool _move(_Flight flight, double seconds) {
    final target = flight.to();
    final motion = flight.motion;
    // Its pocket left the page: it is in there all the same.
    if (target == null) {
      motion?.land(flight.song);
      return false;
    }
    final u = math.min(1.0, flight.time / flight.length);
    final along = motion != null
        ? math.pow(u, 1.45).toDouble()
        : smooth(u) * .6 + (1 - (1 - u) * (1 - u)) * .4;
    final unit = target.width / pocketUnits;
    final (end, side) = motion != null
        ? (target.topCenter.translate(0, -26 * unit), 104 * unit)
        : (target.center, target.width);
    final start = flight.from.center;
    final bend = Offset(
      (start.dx + end.dx) / 2,
      math.min(start.dy, end.dy) - 76,
    );
    final left = 1 - along;
    final centre =
        start * (left * left) + bend * (2 * left * along) + end * along * along;
    if (flight.centre case final was? when seconds > 0) {
      flight.velocity = (centre - was) / seconds;
    }
    flight
      ..centre = centre
      ..side = mix(flight.from.width, side, smooth(along))
      ..angle =
          mix(flight.turn, 0, along) +
          (flight.velocity.dx / 90).clamp(-9.0, 9.0) * math.sin(math.pi * u)
      ..opacity = motion != null ? 1 : ((1 - u) * 6).clamp(0.0, 1.0);
    if (u < 1) return true;
    if (motion != null) {
      final rest = PocketMotion.rest(0, motion.open.value);
      motion.land(
        flight.song,
        dx: (centre.dx - target.center.dx) / unit,
        dy: (centre.dy - target.top) / unit - (rest.side / 2 - rest.over),
        grow: flight.side / unit - rest.side,
        turn: flight.angle,
        vx: flight.velocity.dx / unit * .5,
        vy: flight.velocity.dy / unit * .6,
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _above,
    overlayChildBuilder: (context) => Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: ValueListenableBuilder(
            valueListenable: _frame,
            builder: (context, _, _) {
              final sky = _sky.currentContext?.findRenderObject();
              final origin = sky is RenderBox && sky.hasSize
                  ? sky.localToGlobal(Offset.zero)
                  : Offset.zero;
              return Stack(
                key: _sky,
                clipBehavior: Clip.none,
                children: [
                  for (final flight in _flights)
                    if (flight.centre case final centre?)
                      _cover(flight, centre - origin),
                ],
              );
            },
          ),
        ),
      ),
    ),
    child: widget.child,
  );

  Widget _cover(_Flight flight, Offset centre) {
    final side = flight.from.width;
    return Positioned(
      key: ObjectKey(flight),
      left: centre.dx - side / 2,
      top: centre.dy - side / 2,
      width: side,
      height: side,
      child: Transform.rotate(
        angle: flight.angle * math.pi / 180,
        child: Transform.scale(
          scale: flight.side / side,
          child: Opacity(
            opacity: flight.opacity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(side / 8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 14,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(side / 8),
                child: flight.cover,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
